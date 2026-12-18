import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import 'agent_tool.dart';

const studioOutcomes = {
  'ok',
  'partial',
  'blocked',
  'cancelled',
  'failed',
  'unknown',
};

String studioOutcome(Map data, {bool statusQuery = false}) {
  if (studioOutcomes.contains(data['outcome'])) {
    return data['outcome'] as String;
  }
  if (statusQuery && data['ok'] != false) return 'ok';
  final status = data['status'];
  final delivered =
      [
        'images',
        'applied_fields',
        'applied',
        'imported_blocks',
      ].any((key) => data[key] is List && (data[key] as List).isNotEmpty) ||
      data['draft_written'] == true ||
      data['file_written'] == true ||
      data['completed'] is Map && (data['completed']['count'] ?? 0) != 0;
  if (data['partial'] == true ||
      data['library_usage_recorded'] == false ||
      data['history_registered'] == false ||
      status == 'partial') {
    return 'partial';
  }
  if ({'interrupted', 'unknown'}.contains(status)) {
    return delivered ? 'partial' : 'unknown';
  }
  if (data['cancelled'] == true ||
      status == 'cancelled' ||
      data['code'] == 'cancelled') {
    return delivered ? 'partial' : 'cancelled';
  }
  if ({
    'disabled',
    'busy',
    'not_indexed',
    'unavailable',
    'blocked',
  }.contains(status)) {
    return 'blocked';
  }
  if (data['ok'] == false || {'error', 'failed'}.contains(status)) {
    return delivered ? 'partial' : 'failed';
  }
  return 'ok';
}

/// Only structured recovery facts cross the host boundary.
Map<String, dynamic> studioError(NaiAgentToolError error) {
  final facts = error.details;
  final code = switch (error.code) {
    'pill_conflict' => 'block_overwrite_risk',
    'draft_conflict' ||
    'settings_conflict' ||
    'image_conflict' ||
    'entry_conflict' ||
    'library_conflict' ||
    'revision_conflict' ||
    'category_version_conflict' ||
    'category_conflict' ||
    'block_conflict' ||
    'collection_conflict' ||
    'folder_conflict' =>
      facts.containsKey('missing_fields')
          ? 'missing_expected_version'
          : 'version_conflict',
    _ => error.code,
  };
  final outcome = studioOutcomes.contains(facts['outcome'])
      ? facts['outcome']
      : switch (code) {
          'cancelled' || 'rejected' || 'user_cancelled' => 'cancelled',
          'result_unknown' || 'submission_unknown' => 'unknown',
          _ when code.endsWith('_failed') => 'failed',
          _ => 'blocked',
        };
  return {
    'outcome': outcome,
    'code': code,
    'message': error.message,
    for (final key in [
      'available_icons',
      'matches',
      'hint',
      'resource',
      'missing_fields',
      'conflict_fields',
      'invalid_fields',
      'field',
      'scope',
      'action',
      'max_images_per_request',
      'backup_created',
      'draft_written',
      'imported_blocks',
      'file_written',
      'job_id',
      'run_id',
      'image_id',
      'reason',
      'index_status',
      'applied_count',
      'saved_count',
      'current_version',
      'expected_field',
    ])
      if (facts.containsKey(key)) key: facts[key],
    if (code == 'block_overwrite_risk')
      'hint':
          'Use block_manage with text_replace for surrounding text or instance_* for the block.',
    if (outcome == 'unknown' && !facts.containsKey('hint'))
      'hint': 'Check the original target or job before any new submission.',
  };
}

Map<String, dynamic> studioReply(
  String name,
  Map params,
  Map<String, dynamic> result,
  StudioResultPages pages,
) {
  final native = Map<String, dynamic>.from(result['details'] as Map);
  final outcome = studioOutcome(
    native,
    statusQuery: params['action'] == 'status',
  );
  native['outcome'] = outcome;
  final exposed = Map<String, dynamic>.of(native)
    ..remove('ok')
    ..remove('before')
    ..remove('backup_path')
    ..remove('undo');
  for (final key in [
    'backup_path',
    'backups',
    'backup',
    'request_backup',
    'image_backups',
  ]) {
    if (native[key] != null) exposed['backup_created'] = true;
    exposed.remove(key);
  }
  if (native['completed'] is Map) {
    final done = Map<String, dynamic>.from(native['completed'] as Map);
    for (final key in ['backups', 'backup', 'image_backups']) {
      if (done.remove(key) != null) exposed['backup_created'] = true;
    }
    exposed['completed'] = done;
  }
  if (name.startsWith('block_') && name != 'block_query') {
    exposed.remove('draft');
  }
  if (exposed['error'] is String && outcome != 'ok') {
    final error = exposed.remove('error') as String;
    if (RegExp(r'^[a-z_0-9]{1,80}$').hasMatch(error)) {
      exposed.putIfAbsent('code', () => error);
    }
  }
  if (name == 'prompt_update' &&
          !(params['include'] as List? ?? const []).contains('draft') ||
      name == 'snapshot' && params['action'] == 'load') {
    exposed.remove('draft');
  }
  if (name == 'settings_update') exposed.remove('values');
  if (native['library_usage_recorded'] == false) {
    exposed['hint'] =
        'References were appended. Do not apply them again to repair statistics.';
  }
  if (outcome == 'unknown') {
    exposed.putIfAbsent(
      'hint',
      () => 'Verify the original task before considering a new operation.',
    );
  }
  final page = params['scope'] == 'continuation' && name == 'studio_context'
      ? exposed
      : pages.start(name, exposed);
  return {
    'details': native,
    'structuredContent': page,
    'content': [
      {'type': 'text', 'text': jsonEncode(page)},
      for (final part in result['content'] as List)
        if (part['type'] != 'text') part,
    ],
    if ({'blocked', 'failed', 'unknown'}.contains(outcome)) 'isError': true,
  };
}

/// An immutable, session-bound response. Reading a page cannot repeat a write.
/// Path segments identify object keys and numeric array indexes.
class StudioResultPages {
  StudioResultPages({this.pageBytes = 24000});
  final int pageBytes;
  final _cache =
      <String, ({DateTime at, int size, List<Map<String, dynamic>> pages})>{};
  void _prune() {
    final now = DateTime.now();
    _cache.removeWhere(
      (_, entry) => now.difference(entry.at) > const Duration(minutes: 20),
    );
    var bytes = _cache.values.fold(0, (sum, item) => sum + item.size);
    while (_cache.length > 8 || bytes > 8 * 1024 * 1024 && _cache.length > 1) {
      bytes -= _cache.remove(_cache.keys.first)!.size;
    }
  }

  Map<String, dynamic> start(String tool, Map<String, dynamic> data) {
    _prune();
    final bytes = utf8.encode(jsonEncode(data));
    if (bytes.length <= pageBytes) return data;
    final id = const Uuid().v4();
    final version = sha256.convert(bytes).toString();
    final pages = <Map<String, dynamic>>[];
    var remaining = 0;
    void push(Map<String, dynamic> row) {
      final length = utf8.encode(jsonEncode(row)).length + 1;
      if (remaining < length) {
        pages.add({
          for (final key in [
            'outcome',
            'code',
            'action',
            'scope',
            'count',
            'total',
            'total_count',
            'draft_version',
            'run_id',
            'job_id',
            'set_id',
            'revision',
            'hint',
          ])
            if (data.containsKey(key)) key: data[key],
          'source_tool': tool,
          'result_version': version,
          'page': pages.length,
          'parts': <Map<String, dynamic>>[],
        });
        remaining = pageBytes - 1000;
      }
      (pages.last['parts'] as List).add(row);
      remaining -= length;
    }

    void split(List<Object> path, dynamic value) {
      if (utf8.encode(jsonEncode(value)).length <= pageBytes ~/ 2) {
        push({'path': path, 'value': value});
      } else if (value is Map) {
        for (final entry in value.entries) {
          split([...path, entry.key as String], entry.value);
        }
      } else if (value is List) {
        for (var i = 0; i < value.length; i++) {
          split([...path, i], value[i]);
        }
      } else if (value is String) {
        var start = 0;
        while (start < value.length) {
          var end = (start + pageBytes ~/ 8).clamp(0, value.length);
          if (end < value.length &&
              value.codeUnitAt(end - 1) & 0xfc00 == 0xd800) {
            end--;
          }
          push({
            'path': path,
            'offset_utf16': start,
            'length_utf16': value.length,
            'text': value.substring(start, end),
          });
          start = end;
        }
      }
    }

    split([], jsonDecode(utf8.decode(bytes)));
    for (var i = 0; i < pages.length; i++) {
      final more = i + 1 < pages.length;
      final next = i + 1;
      pages[i].addAll({
        'complete': !more,
        'next_cursor': more ? '$id.$next' : null,
      });
    }
    _cache[id] = (at: DateTime.now(), size: bytes.length, pages: pages);
    _prune();
    return pages.first;
  }

  Map<String, dynamic> read(Object? cursor) {
    _prune();
    final pair = cursor is String ? cursor.split('.') : const <String>[];
    final index = pair.length == 2 ? int.tryParse(pair.last) : null;
    final record = pair.isEmpty ? null : _cache[pair.first];
    if (index == null ||
        record == null ||
        index < 1 ||
        index >= record.pages.length) {
      throw const NaiAgentToolError(
        'invalid_cursor',
        'Result unavailable in this session. Read the current object without repeating a write.',
      );
    }
    final page = record.pages[index];
    return naiAgentTextResult({
      'original_outcome': page['outcome'],
      ...page,
      'outcome': 'ok',
    });
  }
}
