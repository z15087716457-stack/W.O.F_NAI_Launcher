import 'dart:convert';
import '../../data/services/nai_agent/agent_workspace_store.dart';
import '../../core/utils/localization_extension.dart';
import '../../data/models/rp_project.dart';
import '../../data/models/text_studio/text_studio_models.dart';
import '../../data/models/text_studio/text_narrative_stage_parser.dart';
import '../../data/services/work_library_service.dart';
import '../../data/services/rp_manual.dart';
import '../providers/text_studio/text_story_pi_bridge.dart';

RpMap rpNextGm(RpSession session, String input) {
  final story = session.story;
  final persona = session.lore
      .where((e) => e.id == story.personaId)
      .firstOrNull;
  final books = session.lore.where((e) => e.id != story.personaId).toList();
  final profile = persona?.playerProfile(story.createdAt, story.updatedAt);
  final payload = TextStoryPiBridge.buildTurnUserPayloadWithDelta(
    story: story,
    persona: profile,
    availableLorebooks: books,
    userInputText: input,
    isOpeningSeed: false,
    previousContextDigests: const {},
  );
  return {
    'system': TextStoryPiBridge.buildSystemPrompt(
      story: story,
      textAgentSettings: const AgentSettings(),
      persona: profile,
    ),
    'payload': payload.payload,
    'fullSnapshot': true,
  };
}

/// Isolated, no store, no Pi session and no user credentials or private global
/// instructions. The same project projection and payload builder as a playthrough.
Map<String, String> rpPreview(
  RpProject source,
  int i,
  String input,
  RpMap overrides,
  String role,
) {
  final l = currentL10n;
  final doc = source.resolveOpening(i);
  final session = buildRpSession(
    doc,
    i,
    (work: 'rp_trial_${doc.id}', edition: 0),
    'preview',
    null,
    'preview',
    overrides: overrides,
  );
  final s = session.story;
  if (role == 'player') {
    return {
      l.rpwPlayer: TextNarrativeStageParser.stripNarrativeStageMarkup(
        s.blocks.first.activeText,
      ),
      l.stageRpPanels: s.boardCards.map((c) => c.title).join(' · '),
      l.stageRpAction: s.actionDeck?.toContextSummary() ?? '—',
      l.rpwGoal: rpRows(s.rp.data['goals'])
          .where((e) => e['visibility'] == 'public')
          .map((e) => e['name'])
          .join('\n'),
    };
  }
  if (role != 'gm') {
    final a = doc.actors.where((a) => a.id == role).first;
    return {
      l.rpwNpc: a.name,
      l.stageRpCast: doc.profiles[role] ?? '',
      l.rpwKnowledge: jsonEncode(rpMap(doc.rules['knowledge'])[role] ?? []),
      l.rpwJournal: jsonEncode(s.rp.forNpc(a.name)),
    };
  }
  final persona = session.lore.where((e) => e.id == s.personaId).firstOrNull;
  final profile = persona?.playerProfile(s.createdAt, s.updatedAt);
  final available = session.lore.where((e) => e.id != persona?.id).toList();
  final eval = TextLorebookEvaluator.evaluate(
    story: s,
    persona: profile,
    availableLorebooks: available,
    extraScanText: input,
  );
  final msg = TextStoryPiBridge.buildTurnUserPayloadWithDelta(
    story: s,
    persona: profile,
    availableLorebooks: available,
    userInputText: input,
    isOpeningSeed: true,
    previousContextDigests: const {},
  );
  final delta = TextStoryPiBridge.buildTurnUserPayloadWithDelta(
    story: s,
    persona: profile,
    availableLorebooks: available,
    userInputText: input,
    isOpeningSeed: false,
    previousContextDigests: msg.nextDigests,
  );
  final system = TextStoryPiBridge.buildSystemPrompt(
    story: s,
    textAgentSettings: const AgentSettings(),
    persona: profile,
  );
  int estimate(String s) =>
      s.runes.fold<int>(0, (n, r) => n + (r > 127 ? 4 : 1)) ~/ 4;
  return {
    l.rpwInspect: rpDiagnostics(source)
        .map(
          (e) =>
              "${switch (e['severity']) {
                'warning' => l.rpwSimWarn,
                'suggestion' => l.rpwSimTip,
                _ => l.common_error,
              }} ${e['path']} · ${e['message']}",
        )
        .join('\n'),
    l.rpwPreview:
        '≈ ${estimate(system) + estimate(msg.payload)} tokens · System ≈ ${estimate(system)} · Δ ≈ ${estimate(delta.payload)}',
    l.gwWorldBooks: [
      for (final a in eval.active)
        '✓ ${a.entry.name} · ${a.reason.name} ${a.matchedKey ?? ''} (${a.tokens})',
      for (final a in eval.skipped) '– ${a.entry.name} · ${a.reason.name}',
      for (final a in available)
        if (!eval.skipped.any((m) => m.entry.id == a.id) &&
            !eval.active.any((m) => m.entry.id == a.id))
          '– ${a.name}',
    ].join('\n'),
    l.rpwConditions: [
      for (final kind in ['events', 'actions', 'endings'])
        for (final e in rpRows(doc.rules[kind]))
          '${s.rp.allows(e) ? "✓" : "–"} ${e['name']}',
    ].join('\n'),
    l.rpwBindings: s.rp.links.entries
        .map(
          (e) =>
              '${Uri.decodeComponent(e.key)} → ${rpMap(s.rp.specs[e.value])['name'] ?? e.value} · ${s.rp.values[e.value]}',
        )
        .join('\n'),
    'GM · ${l.rpwSource}': msg.payload,
    'Δ · ${l.rpwSource}': delta.payload,
    'System · ${l.common_default}': system,
  };
}
