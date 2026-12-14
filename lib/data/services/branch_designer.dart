part of 'game_designer.dart';

/// One isolated request. Only the player saw and authorized this body.
/// The resulting playthrough remains disposable through the entire preview.
Future<GameSession> commissionBranch({
  required BranchScope scope,
  required String brief,
  required GameTaskModel model,
  required GameTaskRunner run,
  required GameRehearsal rehearse,
  required NaiAgentCancellation stop,
}) async {
  if (!scope.available || brief.trim().isEmpty) {
    throw const FormatException('No branch permission or goal');
  }
  stop.check();
  final result = await run(model, _branchPrompt, scope.request(brief), stop);
  stop.check();
  final source = result.text.trim();
  final fenced = RegExp(
    r'^```(?:json)?\s*([\s\S]+?)\s*```$',
  ).firstMatch(source);
  final session = scope.preview(fenced?.group(1) ?? source);
  if (session.project.program case final player?) {
    final report = await rehearse(player, const [], stop);
    stop.check();
    if (report['played'] != true) throw const FormatException('Preview failed');
  }
  return session;
}

const _branchPrompt =
    '''Design one offline mechanic for this route in the player's language. Respond with a single JSON object, no prose. You receive a brief and optionally existing shared stats (initial means current value). No other data is available. Never request tools, assets, credentials or external services.
Prefer {"title":"...","description":"...","stats":[{"id":"new","name":"...","initial":0,"min":0}],"panels":[{"id":"counter","title":"...","body":"...","fields":["new"],"choices":[{"label":"...","target":"","command":"...","quick":true,"rule":{"effects":[{"stat":"new","delta":1}]}}]}]}. Choose unique, descriptive ids. Do not redeclare existing stats. Reuse their ids in fields and effects. Each effect supports min/max conditions on the prior value, delta or set. Use one effect per stat. No time changes, automated actions or scene transitions. Include an actionable rule, show balances and protect against insufficient funds.
Only when existing is absent, a custom interface may instead return {"title":"...","program":{"settings":{},"initial":{},"player":["..."]}}. player is a synchronous JS function body split into lines. Offline only, no DOM, no external content. On action===null return HTML with inline CSS and data-action buttons. Use escape(text), dark, state, settings. Otherwise read action.id and action.fields, return {label,state} with a complete JSON state and short public state.summary, or {error:reason}. Validate all trades. Do not mix these two formats.''';
