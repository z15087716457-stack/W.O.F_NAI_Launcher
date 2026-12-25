import '../../ui/agent/agent_contract.dart';

const agentLookupTools = {
  'tag_query',
  'tag_related',
  'studio_search',
  'wiki_query',
};

String? _shortText(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  final runes = value.trim().runes.take(201).toList();
  return runes.length <= 200
      ? value.trim()
      : '${String.fromCharCodes(runes.take(200))}…';
}

List<String> _names(Object? values) => values is List
    ? values.map(_shortText).whereType<String>().take(20).toList()
    : const [];

String? agentLookupSubject(String tool, Map<String, dynamic> args) {
  if (tool != 'tag_related' && tool != 'wiki_query') return null;
  final names = _names(args['tags']);
  return names.isEmpty ? null : _shortText(names.join(' · '));
}

Object? _results(String tool, Map<String, dynamic> details) => switch (tool) {
  'tag_query' => details['tags'],
  'studio_search' || 'tag_related' => details['items'],
  'wiki_query' => details['pages'],
  _ => null,
};

AgentLookup? agentLookup(
  String tool,
  Map<String, dynamic> args,
  Map<String, dynamic> details,
  AgentStepStatus status, {
  Object? error,
}) {
  if (!agentLookupTools.contains(tool) ||
      (status != AgentStepStatus.done && status != AgentStepStatus.failed)) {
    return null;
  }
  final source = tool == 'studio_search'
      ? _shortText(args['source'] ?? details['source'])
      : null;
  final raw = _results(tool, details);
  final rows = raw is List ? raw.whereType<Map>() : const <Map>[];
  final code = details['code'];
  final state = details['status'] ?? details['reason'];
  final outcome = details['outcome'];
  final limit = args['limit'];
  final failed = status == AgentStepStatus.failed;
  final issue = switch (state) {
    'disabled' => AgentLookupIssue.disabled,
    'not_indexed' => AgentLookupIssue.noIndex,
    'busy' || 'warming' => AgentLookupIssue.busy,
    'error' => AgentLookupIssue.failed,
    _ when outcome == 'cancelled' || details['cancelled'] == true =>
      AgentLookupIssue.cancelled,
    _ when code == 'search_disabled' => AgentLookupIssue.disabled,
    _ when code == 'examples_unavailable' =>
      AgentLookupIssue.examplesUnavailable,
    _
        when failed &&
            tool == 'tag_related' &&
            limit is num &&
            (limit < 1 || limit > 50) =>
      AgentLookupIssue.relatedLimit,
    _
        when (code is String && code.startsWith('invalid_')) ||
            (failed &&
                error is String &&
                error.toLowerCase().contains('validation')) =>
      AgentLookupIssue.invalid,
    _ when outcome == 'blocked' => AgentLookupIssue.blocked,
    _ when failed => AgentLookupIssue.failed,
    _ when raw is! List => AgentLookupIssue.omitted,
    _ when outcome == 'partial' || details['partial'] == true =>
      AgentLookupIssue.partial,
    _ => null,
  };
  final docs = <({String title, String? summary})>[];
  if (!failed && const {'gallery', 'blocks', 'wiki'}.contains(source)) {
    for (final row in rows.take(24)) {
      final path = row['filename'] ?? row['file_path'] ?? row['path'];
      final title = source == 'gallery'
          ? _shortText(
                  path is String ? path.split(RegExp(r'[/\\]')).last : null,
                ) ??
                _shortText(row['image_id'])
          : _shortText(row['title']) ?? _shortText(row['id']);
      if (title != null && title.isNotEmpty) {
        docs.add((title: title, summary: _shortText(row['snippet'])));
      }
    }
  }
  return AgentLookup(
    source: source,
    total: failed || raw is! List
        ? null
        : details['result_count'] is int
        ? details['result_count'] as int
        : rows.where((r) => r['found'] != false).length,
    missing: tool == 'wiki_query'
        ? _names([
            for (final row in rows)
              if (row['found'] == false) row['tag'],
          ])
        : _names(details['unknown']),
    issue: issue,
    documents: docs,
  );
}

/// Literal matches use popularity, related and semantic searches keep relevance order.
List<AgentTagHit> agentTagHits(String tool, Map<String, dynamic> details) {
  final raw = _results(tool, details);
  if (raw is! List) return const [];
  final hits = <AgentTagHit>[];
  for (final row in raw.whereType<Map>()) {
    if (row['found'] == false) continue;
    if (tool == 'studio_search' && row['name'] is! String) continue;
    final tag = row[tool == 'studio_search' ? 'name' : 'tag'];
    if (tag is! String || tag.trim().isEmpty) continue;
    hits.add(
      AgentTagHit(
        tag: tag,
        category:
            AgentTagCategory.values
                .where((c) => c.name == row['category'])
                .firstOrNull ??
            AgentTagCategory.other,
        count: tool != 'wiki_query' && row['post_count'] is num
            ? (row['post_count'] as num).toInt()
            : null,
        translation: _shortText(row['zh'] ?? row['translation']),
        summary: _shortText(row[tool == 'wiki_query' ? 'body' : 'definition']),
        score: row['score'] is num ? (row['score'] as num).toDouble() : null,
        support: row['support'] is int ? row['support'] as int : null,
        sources: _names(row['sources']).take(4).toList(),
      ),
    );
  }
  if (tool == 'tag_query') {
    hits.sort((a, b) {
      if (a.count == null) return b.count == null ? a.tag.compareTo(b.tag) : 1;
      if (b.count == null) return -1;
      final count = b.count!.compareTo(a.count!);
      return count == 0 ? a.tag.compareTo(b.tag) : count;
    });
  }
  return hits.take(24).toList();
}
