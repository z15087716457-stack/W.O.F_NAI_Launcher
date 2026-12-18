import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'agent_tool.dart';
import 'studio_result.dart';

String _digest(Object? value) =>
    sha256.convert(utf8.encode(jsonEncode(value))).toString();
Object? _canonical(Object? value) {
  if (value is List) return value.map(_canonical).toList();
  if (value is Map) {
    return {
      for (final key in value.keys.cast<String>().toList()..sort())
        key: _canonical(value[key]),
    };
  }
  return value;
}

/// High-consequence creations and appends without an equivalent durable
/// receipt. Versioned edits still use the native compare-and-write path.
const _actions = <String, Set<String>>{
  'prompt_set': {'create'},
  'snapshot': {'save', 'load'},
  'block_manage': {
    'insert',
    'instance_create',
    'instance_convert',
    'instance_update',
    'instance_promote',
  },
  'block_library': {'create', 'update'},
  'block_organize': {'folder_create', 'collection_create'},
  'gallery_manage': {'export'},
  'gallery_files': {'copy_file', 'move_file', 'folder_create'},
  'gallery_collections': {'collection_create'},
  'online_gallery': {'download'},
  'reference_manage': {'add_precise', 'add_vibe'},
  'reference_library': {'apply', 'save', 'import', 'export', 'category_create'},
  'image_local': {'pixel_snap', 'upscale'},
  'image_cloud': {'run'},
  'image_generate': {'run', 'cancel'},
  'generation_run': {'run'},
  'generation_cancel': {'cancel'},
};

/// The registration file is created exclusively and flushed before dispatch.
/// It contains opaque digests, outcomes and restricted task facts only.
class StudioOperations {
  StudioOperations(
    this.data,
    this.workspace,
    this.chat, {
    this.account,
    this.clock = DateTime.now,
  });
  final Directory data;
  final String workspace, chat;
  final DateTime Function() clock;
  final String? Function()? account;
  static const retention = Duration(days: 7);
  static final _pending =
      <String, ({String signature, Future<Map<String, dynamic>> result})>{};
  static final _temporary = RegExp(r'^[a-f0-9-]{36}\.pending$');
  static final _name = RegExp(r'^[a-f0-9]{64}\.json$');
  static final _ref = RegExp(r'^(?:gallery:)?[A-Za-z0-9_-]{1,128}$');
  static final _id = RegExp(r'^[a-zA-Z0-9_-]{1,128}$');

  Directory get directory =>
      Directory(p.join(data.path, 'ui', 'receipts', chat));
  static Future<void> _guard(Directory dir) async {
    final type = await FileSystemEntity.type(dir.path, followLinks: false);
    if (type != FileSystemEntityType.directory &&
        type != FileSystemEntityType.notFound) {
      throw const FileSystemException('Invalid receipt directory');
    }
  }

  Future<void> _ensure() async {
    if (!_id.hasMatch(chat)) {
      throw const FileSystemException('Invalid receipt owner');
    }
    for (final dir in [
      data,
      directory.parent.parent,
      directory.parent,
      directory,
    ]) {
      await _guard(dir);
      if (!await dir.exists()) await dir.create();
    }
  }

  static Future<void> clean(Directory data, {DateTime? now}) async {
    final root = Directory(p.join(data.path, 'ui', 'receipts'));
    try {
      await _guard(data);
      await _guard(root.parent);
      await _guard(root);
      if (!await root.exists()) return;
      await for (final folder in root.list(followLinks: false)) {
        if (folder is Directory && _id.hasMatch(p.basename(folder.path))) {
          await _cleanFolder(folder, now ?? DateTime.now());
        }
      }
    } on FileSystemException {
      /* Retry on next workspace open or dispatch. */
    }
  }

  static Future<void> _cleanFolder(Directory dir, DateTime now) async {
    await for (final file in dir.list(followLinks: false)) {
      if (file is! File ||
          !_name.hasMatch(p.basename(file.path)) &&
              !_temporary.hasMatch(p.basename(file.path)) ||
          _pending.containsKey(file.path)) {
        continue;
      }
      if (now.difference(await file.lastModified()) >= retention) {
        await file.delete();
      }
    }
  }

  static Map<String, dynamic> _facts(Map data) {
    final result = <String, dynamic>{};
    for (final key in [
      'run_id',
      'job_id',
      'native_generation_id',
      'set_id',
      'entry_id',
      'block_id',
      'folder_id',
      'collection_id',
      'quote_id',
      'image_id',
      'snapshot_id',
      'loaded',
    ]) {
      final id = data[key];
      if (id is String && _ref.hasMatch(id)) result[key] = id;
    }
    for (final key in [
      'count',
      'revision',
      'applied_count',
      'saved_count',
      'imported_blocks',
      'file_written',
      'draft_written',
      'history_registered',
      'library_usage_recorded',
      'backup_created',
    ]) {
      if (data[key] is bool || data[key] is int) result[key] = data[key];
    }
    for (final key in [
      'items',
      'results',
      'files',
      'images',
      'artifacts',
      'pages',
    ]) {
      if (data['${key}_count'] is int) {
        result['${key}_count'] = data['${key}_count'];
      }
      if (data[key] is List) {
        final items = data[key] as List;
        result['${key}_count'] = items.length;
        final states = <Map<String, dynamic>>[];
        for (final item in items.whereType<Map>()) {
          final line = <String, dynamic>{};
          if (studioOutcomes.contains(item['outcome'])) {
            line['outcome'] = item['outcome'];
          }
          for (final field in [
            'file_written',
            'indexed',
            'saved',
            'index_pending',
          ]) {
            if (item[field] is bool) line[field] = item[field];
          }
          for (final field in [
            'source_image_id',
            'image_id',
            'target_image_id',
            'page_index',
            'page',
          ]) {
            final value = item[field];
            if (value is int || value is String && _ref.hasMatch(value)) {
              line[field] = value;
            }
          }
          if ({
            'saved',
            'copied',
            'moved',
            'unchanged',
            'failed',
            'unknown',
            'skipped',
          }.contains(item['file'])) {
            line['file'] = item['file'];
          }
          if ({
            'ready',
            'pending',
            'failed',
            'unknown',
          }.contains(item['index'])) {
            line['index'] = item['index'];
          }
          if (line.isNotEmpty) states.add(line);
        }
        if (states.isNotEmpty) result[key] = states;
      }
    }
    return result;
  }

  /// Only for a resumed user turn. Never enumerate unrelated sessions in a prompt.
  Future<List<Map<String, dynamic>>> related(NaiAgentCancellation token) async {
    if (!token.resuming ||
        token.requestId == null ||
        token.external ||
        !_id.hasMatch(chat)) {
      return const [];
    }
    final records = <Map<String, dynamic>>[];
    try {
      for (final dir in [
        data,
        directory.parent.parent,
        directory.parent,
        directory,
      ]) {
        await _guard(dir);
        if (!await dir.exists()) return const [];
      }
      await for (final entry in directory.list(followLinks: false)) {
        if (entry is! File || !_name.hasMatch(p.basename(entry.path))) continue;
        try {
          final record = await _read(entry);
          final tool = record['tool'];
          if (_actions[tool]?.contains(record['action']) != true) continue;
          final charged = {
            'generation_run',
            'image_cloud',
            'image_generate',
          }.contains(tool);
          final owner = _digest([
            workspace,
            chat,
            false,
            token.accessScope,
            if (charged) account?.call(),
          ]);
          if (record['request'] != _digest([owner, token.requestId])) continue;
          records.add({
            'tool': tool,
            'action': record['action'],
            'outcome': studioOutcomes.contains(record['outcome'])
                ? record['outcome']
                : 'unknown',
            ..._facts(
              record['facts'] is Map ? record['facts'] as Map : const {},
            ),
          });
        } on NaiAgentToolError {
          continue;
        }
      }
    } on FileSystemException {
      return const [];
    }
    return records;
  }

  Future<Map<String, dynamic>> execute(
    String tool,
    Map params,
    NaiAgentCancellation token,
    Future<Map<String, dynamic>> Function() run,
  ) async {
    final action = tool == 'generation_run'
        ? 'run'
        : tool == 'generation_cancel'
        ? 'cancel'
        : params['action'];
    if (_actions[tool]?.contains(action) != true) return run();
    if (tool == 'block_library' &&
        action == 'update' &&
        !params.values.whereType<Map>().any(
          (value) => value.containsKey('appendThumbnails'),
        )) {
      return run();
    }
    if (token.requestId == null || token.callId == null) {
      // Calls originating in the local UI have no transport retry identity.
      if (token.callId == null && !token.resuming) return run();
      throw const NaiAgentToolError(
        'operation_identity_missing',
        'Cannot verify the original request. Start a new request explicitly.',
      );
    }
    if (token.requestTime != null &&
        clock().difference(token.requestTime!) >= retention) {
      throw _unknown;
    }
    final charged =
        tool == 'generation_run' ||
        tool == 'image_cloud' ||
        tool == 'image_generate';
    final owner = _digest([
      workspace,
      chat,
      token.external,
      token.accessScope,
      if (charged) account?.call(),
    ]);
    final request = _digest([owner, token.requestId]);
    final signature = _digest([request, tool, action, _canonical(params)]);
    final operation = _digest([
      workspace,
      chat,
      token.external,
      token.requestId,
      token.callId,
    ]);
    final file = File(p.join(directory.path, '$operation.json'));
    final old = _pending[file.path];
    if (old != null) {
      if (old.signature != signature) throw _mismatch;
      await old.result;
      token.check();
      return _recover(await _read(file), signature);
    }
    final work = _execute(
      file,
      tool,
      action as String,
      owner,
      request,
      signature,
      token,
      run,
    );
    _pending[file.path] = (signature: signature, result: work);
    try {
      return await work;
    } finally {
      _pending.remove(file.path);
    }
  }

  static const _mismatch = NaiAgentToolError(
    'operation_conflict',
    'The owner, action or parameters differ from the registered operation. Verify the original object.',
  );
  static const _unknown = NaiAgentToolError(
    'result_unknown',
    'The original result could not be verified. No new operation was started.',
  );
  Future<Map<String, dynamic>> _read(File file) async {
    try {
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
              FileSystemEntityType.file ||
          await file.length() > 1024 * 1024) {
        throw _unknown;
      }
      final saved =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      if (clock().millisecondsSinceEpoch - (saved['at'] as int) >=
          retention.inMilliseconds) {
        await file.delete();
        throw _unknown;
      }
      return saved;
    } catch (_) {
      throw _unknown;
    }
  }

  Map<String, dynamic> _recover(Map record, String signature) {
    if (record['signature'] != signature) throw _mismatch;
    final outcome = studioOutcomes.contains(record['outcome'])
        ? record['outcome']
        : 'unknown';
    return naiAgentTextResult({
      'outcome': outcome,
      'recovered': true,
      'executed_again': false,
      ..._facts(record['facts'] is Map ? record['facts'] as Map : const {}),
      'hint':
          'This is the original receipt. Check the original object for its current state. Do not repeat a write to expand this receipt.',
    });
  }

  Future<Map<String, dynamic>> _execute(
    File file,
    String tool,
    String action,
    String owner,
    String request,
    String signature,
    NaiAgentCancellation token,
    Future<Map<String, dynamic>> Function() run,
  ) async {
    final original = {
      'request': request,
      'owner': owner,
      'signature': signature,
      'tool': tool,
      'action': action,
      'at': clock().millisecondsSinceEpoch,
      'outcome': 'unknown',
    };
    try {
      await _ensure();
      if (await file.exists()) return _recover(await _read(file), signature);
      if (token.resuming) {
        final matches = <Map<String, dynamic>>[];
        await for (final entry in directory.list(followLinks: false)) {
          if (entry is! File || !_name.hasMatch(p.basename(entry.path))) {
            continue;
          }
          try {
            final prior = await _read(entry);
            if (prior['request'] == request &&
                prior['signature'] == signature) {
              matches.add(prior);
            }
          } on NaiAgentToolError {
            continue;
          }
        }
        if (matches.length == 1) return _recover(matches.single, signature);
        throw _unknown;
      }
      await _cleanFolder(directory, clock());
      token.check();
      await file.create(exclusive: true);
      await file.writeAsString(jsonEncode(original), flush: true);
    } on FileSystemException {
      if (await file.exists()) throw _unknown;
      throw const NaiAgentToolError(
        'registration_failed',
        'Local protection could not be registered. Nothing was submitted.',
      );
    }
    final facts = <String, dynamic>{};
    Future<void> persist(String outcome, Map data) async {
      facts.addAll(_facts(data));
      try {
        final fileName = const Uuid().v4();
        final tmp = File(p.join(directory.path, '$fileName.pending'));
        await tmp.create(exclusive: true);
        await tmp.writeAsString(
          jsonEncode({
            ...original,
            'outcome': outcome,
            'facts': facts,
            'at': clock().millisecondsSinceEpoch,
          }),
          flush: true,
        );
        await tmp.rename(file.path);
      } on FileSystemException {
        // An exclusive unknown marker remains. Never re-run work to fix a receipt.
      }
    }

    token.recordProgress = (data) =>
        persist(data['file_written'] == true ? 'partial' : 'unknown', data);
    try {
      token.check();
      final result = await run();
      final details = result['details'] as Map;
      await persist(studioOutcome(details), details);
      return result;
    } on NaiAgentToolError catch (e) {
      final failure = studioError(e);
      if (facts.containsKey('run_id') ||
          facts.containsKey('job_id') ||
          facts['file_written'] == true) {
        final changed = facts['file_written'] == true;
        if (!e.details.containsKey('outcome')) {
          final outcome = changed ? 'partial' : 'unknown';
          await persist(outcome, failure);
          throw NaiAgentToolError(e.code, e.message, {
            ...e.details,
            ...facts,
            'outcome': outcome,
          });
        }
      }
      await persist(failure['outcome'] as String, failure);
      rethrow;
    } catch (_) {
      final outcome = facts['file_written'] == true ? 'partial' : 'unknown';
      await persist(outcome, facts);
      throw NaiAgentToolError(
        'result_unknown',
        'Cannot confirm completion. Check the original operation.',
        {...facts, 'outcome': outcome},
      );
    } finally {
      token.recordProgress = null;
    }
  }
}
