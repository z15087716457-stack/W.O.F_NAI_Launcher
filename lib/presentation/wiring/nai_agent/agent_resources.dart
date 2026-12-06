import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;

import '../../../core/nai_agent/attachment_image.dart';
import '../../../core/nai_agent/prompt_set_tools.dart';
import '../../../core/utils/nai_resolution_adapter.dart';
import '../../../data/services/nai_agent/agent_workspace_files.dart';
import '../../../data/services/nai_agent/agent_workspace_store.dart' as store;

/// Local, bounded resources only. Never lets a model-written artifact/backup
/// path bypass the workspace/symlink checks. Failures are cached, not retried
/// on every streaming frame.
class AgentResources {
  AgentResources(this.changed, {this.onRulesChanged});
  final void Function() changed;
  final void Function()? onRulesChanged;

  /// Injected native gallery loader, not a model/image_read invocation.
  Future<Uint8List?> Function(String id)? galleryLoader;
  final _gallery = <String, MemoryImage?>{};
  Future<void> _galleryTail = Future.value();
  final _images = <String, MemoryImage?>{};
  final _inlineImages = <String, ({String data, MemoryImage? image})>{};
  final _promptSets = <String, Map<String, dynamic>?>{};
  final _setRevisions = <String, int>{};
  final _promptSetRequired = <String, int>{};
  final _promptSetLoaded = <String, int>{};
  var _promptSetVersion = 0;
  var _promptSetAllRequired = 0;
  final _setWatchers = <String, StreamSubscription<FileSystemEvent>>{};
  final _snapshots = <String, Map<String, dynamic>?>{};
  final _rules = <String, String>{};
  final _files = <String, (String, int)?>{};
  final _pending = <String, Future<void>>{};
  bool _disposed = false;
  int revision = 0;
  int rulesRevision = 0;

  static const int _maxConcurrentVisualDecodes = 2;
  int _activeVisualDecodes = 0;
  final _visualWaiters = <Completer<void>>[];

  Future<T?> _withVisualSlot<T>(Future<T> Function() action) async {
    if (_disposed) return null;
    if (_activeVisualDecodes >= _maxConcurrentVisualDecodes) {
      final waiter = Completer<void>();
      _visualWaiters.add(waiter);
      await waiter.future;
      if (_disposed) return null;
    }
    _activeVisualDecodes++;
    try {
      return await action();
    } finally {
      _activeVisualDecodes--;
      if (_visualWaiters.isNotEmpty) {
        _visualWaiters.removeAt(0).complete();
      }
    }
  }

  void dispose() {
    _disposed = true;
    while (_visualWaiters.isNotEmpty) {
      _visualWaiters.removeAt(0).complete();
    }
    for (final watcher in _setWatchers.values) {
      unawaited(watcher.cancel());
    }
  }

  Directory _promptSetDir(store.AgentWorkspace workspace) =>
      Directory(p.join(workspace.agentDirectory.path, 'prompt-sets'));

  String _promptSetKey(Directory dir, String setId) =>
      p.join(dir.path, '$setId.json');

  void refreshPromptSets() {
    revision++;
    _promptSetAllRequired = ++_promptSetVersion;
  }

  void refreshPromptSet(store.AgentWorkspace workspace, String setId) {
    if (!NaiAgentPromptSets.idPattern.hasMatch(setId)) return;
    final key = _promptSetKey(_promptSetDir(workspace), setId);
    revision++;
    _promptSetRequired[key] = ++_promptSetVersion;
  }

  Future<void> reloadPromptSet(
    store.AgentWorkspace workspace,
    String setId,
  ) async {
    if (!NaiAgentPromptSets.idPattern.hasMatch(setId) || _disposed) return;
    final key = _promptSetKey(_promptSetDir(workspace), setId);
    final started = ++_promptSetVersion;
    _promptSetRequired[key] = started;
    try {
      final value = await NaiAgentPromptSets(
        workspace.agentDirectory,
      ).read(setId);
      if (_disposed) return;
      _promptSets[key] = value;
      _promptSetLoaded[key] = started;
      revision++;
    } catch (_) {
      // Next promptSet() call can retry if the write was still settling.
    }
  }

  Map<String, dynamic>? promptSet(
    store.AgentWorkspace workspace,
    String setId, {
    int? revision,
  }) {
    if (!NaiAgentPromptSets.idPattern.hasMatch(setId)) return null;
    final dir = _promptSetDir(workspace);
    final key = _promptSetKey(dir, setId);
    if (revision != null && _setRevisions[key] != revision) {
      _setRevisions[key] = revision;
      _promptSetRequired[key] = ++_promptSetVersion;
    }
    final required = math.max(
      _promptSetAllRequired,
      _promptSetRequired[key] ?? 0,
    );
    final needsLoad =
        !_promptSets.containsKey(key) ||
        (_promptSetLoaded[key] ?? -1) < required;
    if (needsLoad) {
      // Preserve any previously loaded card while re-reading from disk so
      // stacked cards never collapse to missing placeholders mid-scroll.
      _promptSets.putIfAbsent(key, () => null);
      _load('set/$key', () async {
        final started = _promptSetVersion;
        try {
          _promptSets[key] = await NaiAgentPromptSets(
            workspace.agentDirectory,
          ).read(setId);
        } finally {
          _promptSetLoaded[key] = started;
        }
        if (!_setWatchers.containsKey(dir.path) &&
            await dir.exists() &&
            !_disposed) {
          _setWatchers[dir.path] = dir.watch().listen(
            (event) {
              final moved = event is FileSystemMoveEvent
                  ? event.destination
                  : null;
              final paths = [event.path, if (moved != null) moved];
              final jsonPaths = paths
                  .where((item) => item.endsWith('.json'))
                  .toList();
              if (jsonPaths.isEmpty) return;
              final next = ++_promptSetVersion;
              var targeted = false;
              for (final path in jsonPaths) {
                final changedId = p.basenameWithoutExtension(path);
                if (NaiAgentPromptSets.idPattern.hasMatch(changedId)) {
                  _promptSetRequired[_promptSetKey(dir, changedId)] = next;
                  targeted = true;
                }
              }
              if (!targeted) _promptSetAllRequired = next;
              this.revision++;
              if (!_disposed) changed();
            },
            onError: (Object _) {
              /* Explicit tool/action refresh remains available. */
            },
          );
        }
      });
    }
    return _promptSets[key];
  }

  Future<void> settle() async {
    while (_pending.isNotEmpty) {
      await Future.wait(_pending.values.toList());
    }
  }

  void _load(String key, Future<void> Function() action) {
    if (_pending.containsKey(key) || _disposed) return;
    _pending[key] = Future<void>.microtask(action)
        .catchError((Object _) {
          // Corrupt/missing resources must not take down an entire conversation.
        })
        .whenComplete(() {
          _pending.remove(key);
          revision++;
          if (!_disposed) changed();
        });
  }

  MemoryImage? image(store.AgentWorkspace workspace, String relative) {
    final key = '${workspace.directory.path}/$relative';
    if (!_images.containsKey(key)) {
      _images[key] = null;
      _load(key, () async {
        final raw = await AgentWorkspaceFiles(
          workspace.directory,
        ).read(relative);
        final decoded = await _withVisualSlot(() => visual(raw));
        if (decoded != null) _images[key] = decoded;
      });
    }
    return _images[key];
  }

  MemoryImage? attachment(
    store.AgentWorkspaceStore storage,
    store.AgentWorkspace workspace,
    store.AgentAttachment attachment,
  ) {
    final key = '${workspace.id}/attachment/${attachment.id}';
    if (!_images.containsKey(key)) {
      _images[key] = null;
      _load(key, () async {
        final raw = await storage.readAttachment(workspace.id, attachment);
        final decoded = await _withVisualSlot(() => visual(raw));
        if (decoded != null) _images[key] = decoded;
      });
    }
    return _images[key];
  }

  MemoryImage? inline(String id, String data) {
    final existing = _inlineImages[id];
    if (existing != null) {
      if (identical(existing.data, data)) return existing.image;
      if (existing.data.length == data.length && existing.data == data) {
        // Refresh the stored reference so subsequent builds hit identical() in O(1).
        _inlineImages[id] = (data: data, image: existing.image);
        return existing.image;
      }
    }
    _inlineImages[id] = (data: data, image: null);
    final loadKey = 'inline/$id/${identityHashCode(data)}/${data.length}';
    _load(loadKey, () async {
      if (data.length > agentAttachmentMaxBytes * 4 ~/ 3 + 4) return;
      final image = await _withVisualSlot(() async {
        final bytes = await _decodeBase64(data);
        return visual(bytes);
      });
      if (image == null) return;
      final current = _inlineImages[id];
      // A second event can refresh the reference while decoding the same image.
      if (current != null && current.data == data) {
        _inlineImages[id] = (data: current.data, image: image);
      }
    });
    return null;
  }

  MemoryImage? gallery(String id) {
    if (!RegExp(r'^gallery:[1-9]\d*$').hasMatch(id) || galleryLoader == null) {
      return null;
    }
    if (!_gallery.containsKey(id)) {
      // A conversation can reference arbitrarily many images. Keep at most 64
      // small previews (including failed lookups) and avoid streaming reloads.
      if (_gallery.length >= 64) return null;
      _gallery[id] = null;
      final loader = galleryLoader!;
      _load('gallery/$id', () {
        final task = _galleryTail.then((_) async {
          if (_disposed) return;
          final bytes = await loader(id);
          if (bytes == null || bytes.length > 64 * 1024 * 1024) return;
          final size = NaiResolutionAdapter.readImageSize(bytes);
          if (size == null || size.$1 * size.$2 > agentAttachmentMaxPixels) {
            return;
          }
          final preview = await _galleryVisual(bytes);
          if (preview != null) _gallery[id] = MemoryImage(preview);
        });
        _galleryTail = task.catchError((Object _) {});
        return task;
      });
    }
    return _gallery[id];
  }

  Map<String, dynamic>? snapshot(store.AgentWorkspace workspace, String path) {
    final key = '${workspace.directory.path}/backup/$path';
    if (!_snapshots.containsKey(key)) {
      _snapshots[key] = null;
      _load(key, () async {
        _snapshots[key] = await readAgentDraftBackup(workspace, path);
      });
    }
    return _snapshots[key];
  }

  String rules(store.AgentWorkspace workspace) {
    final key = '${workspace.directory.path}/AGENTS.md';
    if (!_rules.containsKey(key)) {
      _rules[key] = '';
      _loadRules(workspace, key);
    }
    return _rules[key]!;
  }

  void _loadRules(store.AgentWorkspace workspace, String key) {
    final loadKey = 'rules/$key';
    if (_pending.containsKey(loadKey) || _disposed) return;
    _pending[loadKey] = Future<void>.microtask(() async {
      var next = '';
      try {
        final bytes = await AgentWorkspaceFiles(
          workspace.directory,
        ).read('AGENTS.md');
        next = utf8.decode(bytes);
      } catch (_) {
        // Missing or unreadable AGENTS.md leaves project rules empty.
      }
      if (_disposed) return;
      final previous = _rules[key];
      _rules[key] = next;
      if (previous != next) {
        rulesRevision++;
        (onRulesChanged ?? changed)();
      }
    }).whenComplete(() {
      _pending.remove(loadKey);
    });
  }

  (String, int)? file(store.AgentWorkspace workspace, String path) {
    final key = '${workspace.directory.path}/file/$path';
    if (!_files.containsKey(key)) {
      _files[key] = null;
      _load(key, () async {
        final root = await workspace.directory.resolveSymbolicLinks();
        final candidate = p.isAbsolute(path) ? path : p.join(root, path);
        final canonical = await File(candidate).resolveSymbolicLinks();
        if (!p.isWithin(root, canonical)) return;
        final file = File(canonical);
        if (!await file.exists()) return;
        _files[key] = (p.relative(canonical, from: root), await file.length());
      });
    }
    return _files[key];
  }

  /// Refresh on returning from settings or another window (AGENTS.md may have
  /// changed). Re-reads asynchronously without clearing cached rules or
  /// triggering a full thread rebuild unless the file actually changed.
  void refreshRules([store.AgentWorkspace? workspace]) {
    if (workspace == null) {
      _rules.clear();
      return;
    }
    final key = '${workspace.directory.path}/AGENTS.md';
    _loadRules(workspace, key);
  }

  // Top-level/static boundary keeps the resource cache out of Isolate closures.
  static Future<Uint8List> _decodeBase64(String data) => data.length < 65536
      ? Future<Uint8List>.value(base64Decode(data))
      : Isolate.run(() => _decodeBase64Sync(data));

  // Static boundary keeps the resource cache and its pending Futures out of
  // the isolate closure's captured context.
  static Future<Uint8List?> _galleryVisual(Uint8List bytes) => Isolate.run(() {
    final decoded = img.decodeImage(bytes, frame: 0);
    if (decoded == null) return null;
    final small = decoded.width <= 320 && decoded.height <= 320
        ? decoded
        : img.copyResize(
            decoded,
            width: decoded.width >= decoded.height ? 320 : null,
            height: decoded.height > decoded.width ? 320 : null,
          );
    return Uint8List.fromList(img.encodePng(small));
  });

  static Future<MemoryImage> visual(Uint8List bytes) async {
    final size = NaiResolutionAdapter.readImageSize(bytes);
    final mime = agentImageMime(bytes);
    if (mime == null ||
        bytes.length > agentAttachmentMaxBytes ||
        size == null ||
        size.$1 * size.$2 > agentAttachmentMaxPixels) {
      throw const FormatException('Invalid or oversized Agent image');
    }
    // Validate the full payload before the UI's zoom viewer (which deliberately
    // has no provider/error handling). A valid header alone is not an image.
    final valid = await Isolate.run(
      () => img.decodeImage(bytes, frame: 0) != null,
    );
    if (!valid) throw const FormatException('Corrupt Agent image');
    return MemoryImage(await agentAttachmentVisualBytes(bytes, mime));
  }
}

Uint8List _decodeBase64Sync(String data) => base64Decode(data);

Future<Map<String, dynamic>> readAgentDraftBackup(
  store.AgentWorkspace workspace,
  String path,
) async {
  final candidate = p.normalize(p.absolute(path));
  final roots = [
    p.join(workspace.agentDirectory.path, 'draft-backups'),
    p.join(workspace.directory.path, 'draft-backups'),
  ];
  for (final root in roots) {
    if (!p.isWithin(p.normalize(p.absolute(root)), candidate)) continue;
    final canonicalRoot = await Directory(root).resolveSymbolicLinks();
    final canonicalFile = await File(candidate).resolveSymbolicLinks();
    final workspaceRoot = await workspace.directory.resolveSymbolicLinks();
    if (!p.isWithin(workspaceRoot, canonicalRoot) ||
        !p.isWithin(canonicalRoot, canonicalFile)) {
      break;
    }
    final value = jsonDecode(
      utf8.decode(await AgentWorkspaceFiles.readBounded(File(canonicalFile))),
    );
    if (value is Map<String, dynamic> && value['fields'] is Map) return value;
    throw const FormatException('Invalid draft backup');
  }
  throw const FileSystemException('Draft backup leaves workspace');
}
