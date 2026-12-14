part of 'game_project.dart';

/// Reusable authoring definition. Only this panel and the names of its ports
/// travel with it. A session's values and the rest of the source stay behind.
class GamePanelTemplate {
  const GamePanelTemplate._(this.id, this.panel, this.values, this.scenes);
  final String id;
  final GameScene panel;
  final Map<String, String> values, scenes;

  factory GamePanelTemplate.capture(GameProject source, GameScene page) {
    final copy = GameScene.decode(jsonDecode(jsonEncode(page.encode(false))));
    final fields = {
      ...copy.fields,
      if (copy.control case final key?) key,
      for (final choice in copy.choices)
        for (final effect in choice.rule.effects) effect.stat,
    };
    final destinations = {
      ...copy.visibleIn,
      for (final c in copy.choices)
        if (c.target.isNotEmpty) c.target,
    };
    return GamePanelTemplate._(
      const Uuid().v4(),
      copy,
      {for (final key in fields) key: source.stat(key).name},
      {for (final key in destinations) key: source.scene(key)!.name},
    );
  }

  String encode() => jsonEncode({
    'panel': panel.encode(false),
    'values': values,
    'scenes': scenes,
  });
  factory GamePanelTemplate.decode(String id, String source) {
    final data = jsonDecode(source);
    return GamePanelTemplate._(
      id,
      GameScene.decode(data['panel']),
      Map<String, String>.from(data['values']),
      Map<String, String>.from(data['scenes']),
    );
  }

  bool accepts(String port, GameStat stat) =>
      port != panel.control || stat.divisions > 0;

  GameScene? bind(
    GameProject game,
    Map<String, String> fields,
    Map<String, String> targets,
  ) {
    if (values.keys.any(
          (k) => !game.stats.any((s) => s.id == fields[k] && accepts(k, s)),
        ) ||
        values.keys.map((k) => fields[k]).toSet().length != values.length ||
        scenes.keys.any((k) => !game.scenes.any((s) => s.id == targets[k]))) {
      return null;
    }
    final page = GameScene.decode(
      jsonDecode(jsonEncode(panel.encode(false)))..['id'] = const Uuid().v4(),
    );
    page.control = fields[page.control];
    page.fields.setAll(0, panel.fields.map((k) => fields[k]!));
    page.visibleIn.setAll(0, panel.visibleIn.map((k) => targets[k]!));
    for (final choice in page.choices) {
      if (choice.target.isNotEmpty) choice.target = targets[choice.target]!;
      if (choice.rule.effects.isNotEmpty) {
        choice.rule = GameRule(
          minutes: choice.rule.minutes,
          effects: [
            for (final effect in choice.rule.effects)
              GameEffect.fromJson({
                ...effect.toJson(),
                'stat': fields[effect.stat],
              }),
          ],
        );
      }
    }
    return page;
  }
}
