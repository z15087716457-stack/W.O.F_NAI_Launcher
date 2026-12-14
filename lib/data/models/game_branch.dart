part of 'game_project.dart';

/// A temporary designer sees one brief and the fields the author opened.
/// The result is a candidate playthrough, never a workshop draft.
class BranchScope {
  BranchScope(this.current);
  final GameSession? current;

  List<GameStat> get shared => [
    if (current case final active?)
      for (final stat in active.project.stats)
        if (stat.allowBranch && !stat.hidden)
          stat.withInitial(active.visit(active.head).frame.values[stat.id]!),
  ];

  bool get available {
    final game = current;
    return game == null ||
        (game.project.program == null &&
            shared.isNotEmpty &&
            !game.project.isEnding(game.at(game.head)));
  }

  String request(String brief) => jsonEncode({
    'brief': brief.trim(),
    if (current != null) 'existing': shared,
  });

  GameSession preview(String source) {
    if (!available) throw const FormatException('This game has no open fields');
    final raw = jsonDecode(source);
    if (raw is! ProgramState ||
        raw.keys.any(
          (k) => !const {
            'title',
            'description',
            'stats',
            'panels',
            'program',
          }.contains(k),
        )) {
      throw const FormatException('Expected a branch design');
    }
    final GameProject patch;
    try {
      patch = GameProject.fromJson({
        'format': 1,
        'id': const Uuid().v4(),
        'entry': '',
        'description': '',
        'scenes': [],
        ...raw,
      });
    } on TypeError {
      throw const FormatException('Invalid branch data');
    } on ArgumentError {
      throw const FormatException('Unknown control type');
    }
    final active = current;
    // Check the addition in isolation. A reference to an unshared stat,
    // even one whose ID happens to exist on the player, must not resolve.
    final added = patch.stats.toList();
    patch.stats.addAll(shared);
    if (!patch.playable ||
        patch.artworkIds.isNotEmpty ||
        added.any((s) => s.allowBranch || s.id.isEmpty) ||
        patch.stats.map((s) => s.name).toSet().length != patch.stats.length ||
        (patch.program != null && (active != null || added.isNotEmpty)) ||
        patch.panels.any(
          (p) =>
              p.id.isEmpty ||
              p.hasAudio ||
              p.choices.any((c) => c.autoAt != null || c.rule.minutes != 0),
        )) {
      throw const FormatException('Invalid branch controls');
    }
    // An existing phrase must continue to resolve to the same action.
    final phrases = {
      for (final page in active?.project.pages ?? const <GameScene>[])
        for (final pick in page.choices)
          if (pick.command.isNotEmpty) pick.command.toLowerCase(),
    };
    for (final panel in patch.panels) {
      for (final pick in panel.choices) {
        final command = pick.command.trim().toLowerCase();
        if (command.isNotEmpty && !phrases.add(command)) {
          throw const FormatException('Conflicting command');
        }
      }
    }
    if (active == null) return GameSession.preview(patch);

    final spec = GameProject.decode(active.project.encode());
    final step = active.visit(active.head);
    final frame = step.frame;
    // Never turn a terminal scene into an unfinished one.
    final scenes = spec.scenes
        .where((s) => !spec.isEnding(s))
        .map((s) => s.id)
        .toList();
    for (final panel in patch.panels) {
      panel.visibleIn.addAll(scenes);
    }
    spec.stats.addAll(added);
    spec.panels.addAll(patch.panels);
    if (!spec.playable) throw const FormatException('Conflicting branch IDs');

    return active._commit(
      active.head,
      step.scene,
      patch.title,
      GameFrame(
        seed: frame.seed,
        minute: frame.minute,
        events: frame.events,
        rolls: frame.rolls,
        values: {...frame.values, for (final s in added) s.id: s.initial},
      ),
      (_, _, _) => active.visits.length,
      extension: spec,
    );
  }
}
