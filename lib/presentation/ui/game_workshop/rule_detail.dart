import '../../../data/models/game_project.dart';

/// Drafts show requirements and effects. Players only see public changes.
String ruleDetail(GameProject project, GameRule rule, {bool author = false}) {
  final values = <String>[if (rule.minutes > 0) '+${gameClock(rule.minutes)}'];
  for (final change in rule.effects) {
    final stat = project.stat(change.stat);
    if (!author && stat.hidden) continue;
    final parts = [
      if (author && change.minimum != null && change.minimum == change.maximum)
        '=${change.minimum}'
      else if (author) ...[
        if (change.minimum != null) '≥${change.minimum}',
        if (change.maximum != null) '≤${change.maximum}',
      ],
      if (change.set != null) '→${change.set}',
      if (change.delta != 0) '${change.delta > 0 ? "+" : ""}${change.delta}',
      if (change.die > 0) '+d${change.die}',
    ];
    if (parts.isNotEmpty) values.add('${stat.name} ${parts.join(' ')}');
  }
  return values.join('  ·  ');
}
