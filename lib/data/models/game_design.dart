part of 'game_project.dart';

typedef DraftBinding = ({
  bool Function(String) flush,
  String? Function(String) focus,
  void Function(GameProject) replace,
  // A null destination means leaving the workshop for another page.
  bool Function(GameProject? next) navigate,
});

/// Private, stable page identities are independent of the layout and player rules.
abstract interface class WorkshopPage {
  String get id;
  String get name;
  set name(String value);
  bool get hidden;
  set hidden(bool value);
}

class GameEditor implements WorkshopPage {
  @override
  String get name => title;
  @override
  set name(String value) => title = value;
  GameEditor(
    this.id,
    this.title,
    this.code, {
    this.hidden = false,
    this.icon = 'file',
    this.badge = '',
  });
  @override
  final String id;
  final String code;
  String title, icon, badge;
  @override
  bool hidden;

  ProgramState toJson() => {
    'id': id,
    'title': title,
    if (icon != 'file') 'icon': icon,
    if (badge.isNotEmpty) 'badge': badge,
    'code': code.split('\n'),
    if (hidden) 'hidden': true,
  };
}

class GameDocument {
  GameDocument(this.id, this.path, {this.text = '', this.art});
  factory GameDocument.fromJson(ProgramState data) => GameDocument(
    data['id'],
    data['path'],
    text: data['text'] ?? '',
    art: data['art'],
  );
  final String id;
  String path, text;
  String? art;
  ProgramState toJson() => {
    'id': id,
    'path': path,
    'text': text,
    if (art != null) 'art': art,
  };
}

/// Graph reachability ignores conditions. A reachable node has not necessarily
/// been played, and a cycle or a story with no prescribed ending is valid.
class GameInspection {
  GameInspection(GameProject game) {
    if (game.nodeEngine case final ne?) {
      final report = GameNodeDiagnostics.analyze(game);
      if (!game.playable) blockers.add('incomplete');
      if (!report.canPublish) blockers.add('nodeEngine');
      for (final item in report.items) {
        if (item.level == GameDiagnosticLevel.error) {
          broken.add(item.nodeId ?? item.title);
        }
      }
      for (final n in ne.graph.nodes) {
        reachable.add(n.id);
      }
      for (final l in ne.assets.scriptLines) {
        if (l.isEnding) endings.add(l.id);
      }
      return;
    }
    if (!game.playable) blockers.add('incomplete');
    if (!game.rulesValid) blockers.add('rules');
    final byId = {for (final page in game.scenes) page.id: page};
    final open = <String>{if (game.scenes.isNotEmpty) game.entry};
    void visitChoices(GameScene page) {
      for (final choice in page.choices.where((e) => e.enabled)) {
        if (choice.target.isEmpty && game.panels.contains(page)) continue;
        if (!byId.containsKey(choice.target)) {
          broken.add(page.id);
        } else if (!reachable.contains(choice.target)) {
          open.add(choice.target);
        }
      }
    }

    if (game.rulesValid) {
      final mutable = {
        for (final page in game.panels)
          if (page.control != null) page.control!,
        for (final rule in [
          for (final page in game.pages)
            for (final choice in page.choices)
              if (choice.enabled) choice.rule,
          for (final event in game.events) event.rule,
        ])
          for (final effect in rule.effects)
            if (effect.set != null || effect.delta != 0 || effect.die != 0)
              effect.stat,
      };
      for (final page in game.pages) {
        for (final (i, choice) in page.choices.indexed) {
          if (!choice.enabled) continue;
          for (final e in choice.rule.effects) {
            final stat = game.stat(e.stat);
            final low = mutable.contains(e.stat) ? stat.floor : stat.initial;
            final high = mutable.contains(e.stat) ? stat.ceiling : stat.initial;
            if ((e.minimum != null && high != null && e.minimum! > high) ||
                (e.maximum != null && low != null && e.maximum! < low)) {
              impossible.add('${page.id}:$i');
            }
          }
        }
      }
    }
    final pendingPanels = game.panels.toSet();
    if (game.scenes.isEmpty) game.panelsAt('').forEach(visitChoices);
    while (open.isNotEmpty) {
      final key = open.first;
      open.remove(key);
      final page = byId[key];
      if (page != null && reachable.add(key)) {
        visitChoices(page);
        for (final panel in game.panelsAt(key)) {
          if (pendingPanels.remove(panel)) visitChoices(panel);
        }
      }
    }
    for (final page in game.scenes) {
      if (!reachable.contains(page.id)) unreachable.add(page.id);
      if (game.isEnding(page)) endings.add(page.id);
      if (page.choices.any((c) => c.enabled && !byId.containsKey(c.target))) {
        broken.add(page.id);
      }
    }
    if (broken.isNotEmpty) blockers.add('references');
  }
  final Set<String> impossible = {},
      blockers = {},
      broken = {},
      reachable = {},
      unreachable = {},
      endings = {};
  ProgramState toJson() => {
    'blockers': blockers.toList(),
    'broken': broken.toList(),
    'impossible': impossible.toList(),
    'reachable': reachable.toList(),
    'unreachable': unreachable.toList(),
    'endings': endings.toList(),
  };
}

typedef GameRevision = ({
  int revision,
  String reason,
  GameProject before,
  GameProject after,
});

extension GameDesign on GameProject {
  ProgramState get design => jsonDecode(encode(draft: true)) as ProgramState;

  /// Only keys the author explicitly puts in the project can be edited.
  /// Identity, collaboration preferences and revision are host-owned.
  static const editable = {
    'title',
    'description',
    'notes',
    'memory',
    'documents',
    'jacket',
    'entry',
    'stats',
    'events',
    'startMinute',
    'scenes',
    'panels',
    'layout',
    'direction',
    'world',
    'nodeEngine',
    'program',
  };

  Set<String> changesSince(GameProject old) {
    final prior = old.design, current = design;
    return {
      for (final name in editable)
        if (jsonEncode(prior[name]) != jsonEncode(current[name])) name,
    };
  }

  GameProject revised(ProgramState data) {
    // A draft always has its private notes key, even when notes are cleared.
    data['notes'] ??= '';
    final candidate = GameProject.decode(jsonEncode(data), revision: revision);
    void unique(Iterable<String> ids) {
      final seen = <String>{};
      for (final id in ids) {
        if (id.trim().isEmpty || !seen.add(id)) {
          throw const FormatException('Missing or duplicate id');
        }
      }
    }

    unique(candidate.pages.map((p) => p.id));
    unique(candidate.documents.map((d) => d.id));
    unique(candidate.stats.map((s) => s.id));
    if (candidate.program != null &&
        (candidate.pages.isNotEmpty ||
            candidate.stats.isNotEmpty ||
            candidate.usesTime ||
            candidate.entry.isNotEmpty)) {
      throw const FormatException(
        'Use a custom player or native pages in a draft, not both',
      );
    }
    if (!candidate.rulesValid) {
      throw const FormatException('Invalid rule, time or stat reference');
    }
    return candidate;
  }
}

typedef GameTaskModel = ({String provider, String id, String? effort});

/// Approval belongs to this running app and project, never a portable draft.
typedef GameGrant = ({GameTaskModel model, int requests, int parallel});
typedef GameMeter = ({
  GameGrant? grant,
  int remaining,
  int active,
  int sent,
  int failed,
  int tokens,
});
