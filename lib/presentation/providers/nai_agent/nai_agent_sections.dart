part of 'nai_agent_block_binding.dart';

const _sectionActions = {'section_add', 'section_update', 'section_remove'};

PillDocument _editSections(
  Map<String, dynamic> params,
  PillDocument doc,
  String scope,
) {
  Never invalid() => throw const NaiAgentToolError(
    'invalid_arguments',
    'Use main/negative, ordered section titles and valid raw boundaries, or one current section_id. Keep markers in order.',
  );
  final action = params['action'];
  final allowed = {
    'scope',
    'action',
    'expected_draft_version',
    if (action == 'section_add') 'sections' else 'section_id',
    if (action == 'section_update') ...['text', 'enabled', 'position', 'title'],
  };
  if (![PillScopes.main, PillScopes.negative].contains(scope) ||
      params.keys.any((k) => !allowed.contains(k))) {
    invalid();
  }
  if (action == 'section_add') {
    final additions = params['sections'];
    if (additions is! List || additions.isEmpty || additions.length > 64) {
      invalid();
    }
    var next = doc, previous = -1;
    for (final raw in additions) {
      if (raw is! Map ||
          raw.keys.any(
            (k) => !const {'offset', 'anchor', 'title'}.contains(k),
          ) ||
          !validSectionTitle(raw['title'])) {
        invalid();
      }
      final pos = _insertionPosition(Map<String, dynamic>.from(raw), doc);
      if (pos <= previous ||
          !next.canSplit(pos) ||
          next.sections.any((s) => pos >= s.boundary && pos <= s.offset)) {
        invalid();
      }
      next = next.addSection(pos, raw['title'] as String);
      previous = next.sections.firstWhere((s) => s.offset >= pos).offset;
    }
    return next;
  }
  final id = params['section_id'];
  if (id is! String || id.isEmpty) invalid();
  final header = doc.body(id)?.header;
  if (header == null) invalid();
  if (action == 'section_remove') {
    if (!doc.canRemoveSection(id)) invalid();
    return doc.removeSection(id);
  }
  if (params.containsKey('title') && !validSectionTitle(params['title']) ||
      params.containsKey('enabled') && params['enabled'] is! bool) {
    invalid();
  }
  var next = doc.changeSection(
    header.copyWith(
      title: (params['title'] as String?)?.trim(),
      enabled: params['enabled'] as bool?,
    ),
  );
  if (params.containsKey('text')) {
    final value = params['text'];
    if (value is! String || !validSectionEdit(doc.body(id)!.text, value)) {
      invalid();
    }
    next = next.editBody(id, value);
  }
  if (params.containsKey('position')) {
    final position = params['position'];
    if (position is! int || position < 0 || position >= next.sections.length) {
      invalid();
    }
    next = next.moveSection(id, position);
  }
  if (next == doc) invalid();
  return next;
}
