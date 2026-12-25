import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/datasources/gallery_data_source.dart';
import '../../core/database/datasources/gallery_stack_index.dart';
import '../../core/utils/app_logger.dart';
import '../../core/utils/undo_redo_history.dart';
import '../../core/utils/gallery_path_utils.dart';
import '../../data/services/gallery/gallery_recipe.dart';
import '../../data/services/gallery/unified_gallery_service.dart'
    show GalleryTimelineEntry, LocalGalleryServiceImpl;

final galleryStacksProvider = ChangeNotifierProvider<GalleryStacks>(
  (ref) => GalleryStacks(),
);

class GalleryStackBook {
  GalleryStackBook(List<StackRow> rows, {Iterable<String>? tracked}) {
    final allowed = rows.isEmpty
        ? null
        : tracked?.map(galleryFilePathKey).toSet();
    for (final row in rows) {
      final key = galleryFilePathKey(row['file_path'] as String);
      if (allowed != null && !allowed.contains(key)) continue;
      if (ids.containsKey(key)) continue;
      final id = row['stack'] as String;
      ids[key] = id;
      sizes[id] = (sizes[id] ?? 0) + 1;
      if (row['pinned'] == 1) pins[id] = key;
    }
    sizes.removeWhere((_, n) => n < 2);
    ids.removeWhere((_, id) => !sizes.containsKey(id));
    pins.removeWhere((id, _) => !sizes.containsKey(id));
  }

  final ids = <String, String>{};
  final sizes = <String, int>{};
  final pins = <String, String>{};
  String? idFor(String path) => ids[galleryFilePathKey(path)];

  /// Only visible matches can be browsed, selected, dragged or disbanded.
  Map<String, GalleryStack> project(List<GalleryTimelineEntry> entries) {
    if (ids.isEmpty) return const {};
    final buckets = <String, List<GalleryTimelineEntry>>{};
    for (final e in entries) {
      final id = idFor(e.path);
      if (id != null) (buckets[id] ??= []).add(e);
    }
    return {
      for (final b in buckets.entries)
        if (b.value.length > 1)
          b.key: GalleryStack(b.key, b.value, pins[b.key], sizes[b.key]!),
    };
  }
}

class GalleryStack {
  GalleryStack(this.id, this.members, String? pin, this.total) {
    newest = members.reduce(
      (a, b) => b.modifiedAt.isAfter(a.modifiedAt) ? b : a,
    );
    cover = pin == null
        ? newest
        : members.where((e) => galleryFilePathKey(e.path) == pin).firstOrNull ??
              newest;
  }
  final String id;
  final int total;
  final List<GalleryTimelineEntry> members;
  late final GalleryTimelineEntry cover, newest;
  late final List<String> paths = members.map((e) => e.path).toList();
  bool get partial => members.length < total;
}

class GalleryStacks extends ChangeNotifier {
  GalleryStacks({GalleryStackBook? initial})
    : book = initial ?? GalleryStackBook([]);
  final _source = GalleryDataSource();
  GalleryStackBook book;
  Set<String> open = const {};
  bool enabled = true, paused = false, failed = false;
  int total = 0, remaining = 0;
  bool _closed = false,
      _working = false,
      _again = false,
      _initialized = false,
      _reset = false;
  int _serial = 0;
  static const _modeKey = 'gallery.stack.enabled',
      _pauseKey = 'gallery.stack.paused';

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }

  void _publish() {
    if (!_closed) notifyListeners();
  }

  bool Function(String id)? _isPanelPredicate;

  /// 由时间线视图同步当前视口宽度与卡片尺寸下的“下侧大抽屉”判定。
  void setPanelPredicate(bool Function(String id)? predicate) {
    _isPanelPredicate = predicate;
  }

  /// 判断图组 [id] 当前是否以“下侧全宽抽屉”形式展开（否则为行内展开）。
  bool isPanel(String id) {
    final predicate = _isPanelPredicate;
    if (predicate != null) return predicate(id);
    return (book.sizes[id] ?? 0) > 6;
  }

  /// 仅当视口变窄导致多个已展开小图组转为下侧抽屉时，收敛为只保留最近打开的一个抽屉。
  bool enforceSinglePanel({bool notify = true}) {
    String? latestPanel;
    var panelCount = 0;
    for (final id in open) {
      if (isPanel(id)) {
        panelCount++;
        latestPanel = id;
      }
    }
    if (panelCount <= 1) return false;
    open = {
      for (final id in open)
        if (!isPanel(id) || id == latestPanel) id,
    };
    if (notify) _publish();
    return true;
  }

  void toggle(String id) {
    if (open.contains(id)) {
      open = {...open}..remove(id);
    } else if (isPanel(id)) {
      // 下侧大抽屉互斥：同一时间只保留一组大抽屉，已打开的行内小图组保持不变。
      open = {
        for (final other in open)
          if (!isPanel(other)) other,
        id,
      };
    } else {
      open = {...open, id};
    }
    _publish();
  }

  void collapse() {
    open = const {};
    _publish();
  }

  Future<void> enable(bool value) async {
    enabled = value;
    collapse();
    await (await SharedPreferences.getInstance()).setBool(_modeKey, value);
  }

  Future<void> pause(bool value) async {
    paused = value;
    _publish();
    if (!paused) refresh();
    await (await SharedPreferences.getInstance()).setBool(_pauseKey, value);
  }

  void rebuild() {
    _reset = true;
    unawaited(pause(false));
  }

  LocalGalleryServiceImpl? _library;
  void refresh({LocalGalleryServiceImpl? library}) {
    if (library != null) _library = library;
    if (_closed || !_source.isInitialized) return;
    _again = true;
    if (!_working) unawaited(_run());
  }

  Future<void> _load() async {
    final serial = ++_serial;
    final rows = await _source.execute(
      'stackMembers',
      GalleryStackIndex.members,
    );
    if (_closed || serial != _serial) return;
    final next = GalleryStackBook(rows, tracked: _library?.trackedImagePaths);
    if (!mapEquals(next.ids, book.ids) || !mapEquals(next.pins, book.pins)) {
      book = next;
      open = open.intersection(book.sizes.keys.toSet());
    }
    _publish();
  }

  Future<void> _progress() async {
    final (size, todo) = await _source.execute(
      'stackProgress',
      GalleryStackIndex.progress,
    );
    total = size;
    remaining = todo;
  }

  Future<void> _run() async {
    _working = true;
    try {
      if (!_initialized) {
        final prefs = await SharedPreferences.getInstance();
        enabled = prefs.getBool(_modeKey) ?? true;
        paused = prefs.getBool(_pauseKey) ?? false;
        _initialized = true;
      }
      while (_again && !_closed) {
        _again = false;
        failed = false;
        if (_reset) {
          _reset = false;
          await _source.executeWrite(
            'rebuildStacks',
            (db) => db.rawUpdate(
              'UPDATE gallery_stack_index SET pending=1,revision=revision+1',
            ),
          );
        }
        await _progress();
        if (remaining > 0 && (paused || remaining > 128)) await _load();
        while (remaining > 0 && !paused && !_closed && !_reset) {
          final rows = await _source.execute(
            'stackBatch',
            GalleryStackIndex.batch,
          );
          if (rows.isEmpty) {
            remaining = 0;
            break;
          }
          final keys = await compute(galleryRecipeBatch, rows);
          if (_closed) return;
          await _source.executeWrite(
            'stackCommit',
            (db) => GalleryStackIndex.commit(db, rows, keys),
          );
          remaining = (remaining - rows.length).clamp(0, total);
          _publish();
          if (remaining == 0) {
            await _progress();
          }
          await Future<void>.delayed(const Duration(milliseconds: 8));
        }
        if (!_closed) await _load();
      }
    } catch (e, s) {
      failed = true;
      AppLogger.e('Stack indexing failed', e, s, 'GalleryStacks');
      _publish();
    } finally {
      _working = false;
    }
  }

  GalleryStackEdit merge(
    Set<String> paths,
    String? cover, {
    String? destination,
  }) {
    if (paths.length < 2 ||
        (cover != null &&
            !paths.any((path) => galleryFilePathsEqual(path, cover)))) {
      throw ArgumentError('Invalid stack');
    }
    final key = destination ?? 'm:${const Uuid().v4()}';
    // An existing group's visible cover can be a filtered fallback. Only
    // an explicit drop onto a single image creates a new fixed cover.
    final pin = destination == null && cover != null;
    return GalleryStackEdit(
      this,
      paths,
      assign: key,
      group: pin ? key : null,
      cover: pin ? cover : null,
    );
  }

  GalleryStackEdit detach(Set<String> paths) =>
      GalleryStackEdit(this, paths, assign: '');
  GalleryStackEdit pin(String group, String path) =>
      GalleryStackEdit(this, {path}, group: group, cover: path);
}

class GalleryStackEdit extends HistoryCommand {
  GalleryStackEdit(
    this.owner,
    this.paths, {
    this.assign,
    this.group,
    this.cover,
  }) : super('Gallery stack');
  final GalleryStacks owner;
  final Set<String> paths;
  final String? assign, group, cover;
  StackUndo? _previous;

  @override
  Future<void> execute() async {
    _previous = await owner._source.executeWrite(
      'editStack',
      (db) => GalleryStackIndex.edit(
        db,
        paths: paths,
        targets: _previous?.targets,
        assign: assign,
        group: group,
        cover: cover,
      ),
    );
    await owner._load();
  }

  @override
  Future<void> undo() async {
    await owner._source.executeWrite(
      'undoStack',
      (db) => GalleryStackIndex.undo(db, _previous!),
    );
    await owner._load();
  }
}
