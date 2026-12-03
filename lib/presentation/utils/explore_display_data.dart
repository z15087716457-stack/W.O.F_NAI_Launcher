import '../../core/utils/explore_mutation_engine.dart';
import '../../core/utils/pill_roll_engine.dart';
import '../../data/models/style_explore/explore_run.dart';

typedef ExploreArtistAtom = ({String? weight, String text});
final RegExp _artistAtomRe = RegExp(
  r'^([+-]?(?:\d+(?:\.\d*)?|\.\d+))::(.*)::$',
  dotAll: true,
);

ExploreArtistAtom parseExploreArtistAtom(String value) {
  final trimmed = value.trim();
  final match = _artistAtomRe.firstMatch(trimmed);
  final text = (match?.group(2) ?? trimmed).trim();
  return (
    weight: match?.group(1),
    text: text.startsWith('artist:') ? text.substring(7) : text,
  );
}

List<ExploreInstanceRoll> _positiveRolls(ExploreRollSnapshot snapshot) => [
  for (final roll in snapshot.instanceRolls)
    if (roll.lane == 'pos') roll,
];

List<String> exploreRawArtistAtoms(ExploreCandidate candidate) {
  final snapshot = candidate.rollSnapshot;
  if (snapshot == null) return const [];
  final pos = _positiveRolls(snapshot);
  if (pos.isEmpty) {
    return PillRollEngine.splitTopLevelAtoms(snapshot.positive);
  }
  return [
    for (final roll in pos) ...PillRollEngine.splitTopLevelAtoms(roll.rolledText),
  ];
}

List<String> exploreMergedArtistAtoms(Iterable<ExploreCandidate> candidates) =>
    {
      for (final candidate in candidates) ...exploreRawArtistAtoms(candidate),
    }.toList();

String exploreInspectorArtists(ExploreCandidate candidate) {
  final snapshot = candidate.rollSnapshot;
  if (snapshot == null) return '';
  final pos = _positiveRolls(snapshot);
  if (pos.isNotEmpty) {
    return pos
        .map((r) => r.rolledText)
        .where((s) => s.trim().isNotEmpty)
        .join(', ');
  }
  return snapshot.positive;
}

bool exploreHasLineage(ExploreCandidate c) => switch (c.lineage.operation) {
  ExploreLineageOperation.crossover ||
  ExploreLineageOperation.mutation ||
  ExploreLineageOperation.injection => true,
  _ => false,
};

List<String> exploreNewLineageAtoms(
  ExploreRun run,
  ExploreCandidate candidate, {
  Map<String, ExploreCandidate>? candidatesById,
  ExploreParentSet? parentSet,
}) {
  final parentAtoms = <String>{
    for (final id in candidate.lineage.parentCandidateIds)
      if ((candidatesById?[id] ?? run.candidateById(id)) case final p?)
        ...PillRollEngine.splitTopLevelAtoms(
          p.lineage.mutatedText ?? exploreInspectorArtists(p),
        ),
  };
  if (parentAtoms.isEmpty && parentSet != null) {
    for (final parent in parentSet.parents) {
      parentAtoms.addAll(PillRollEngine.splitTopLevelAtoms(parent.artistString));
    }
  }
  return PillRollEngine.splitTopLevelAtoms(
    candidate.lineage.mutatedText ?? exploreInspectorArtists(candidate),
  ).where((a) => !parentAtoms.contains(a)).toSet().toList();
}

/// 相比父本被删除或替换掉的原子（仅对单父本变异/注入展示，交叉重组不做误报）。
List<String> exploreRemovedLineageAtoms(
  ExploreRun run,
  ExploreCandidate candidate, {
  Map<String, ExploreCandidate>? candidatesById,
  ExploreParentSet? parentSet,
}) {
  if (candidate.lineage.operation != ExploreLineageOperation.mutation &&
      candidate.lineage.operation != ExploreLineageOperation.injection) {
    return const [];
  }
  final parentAtoms = <String>[];
  final seenParentKeys = <String>{};
  for (final id in candidate.lineage.parentCandidateIds) {
    final p = candidatesById?[id] ?? run.candidateById(id);
    if (p == null) continue;
    for (final atom in PillRollEngine.splitTopLevelAtoms(
      p.lineage.mutatedText ?? exploreInspectorArtists(p),
    )) {
      if (seenParentKeys.add(ExploreMutationEngine.baseAtomKey(atom))) {
        parentAtoms.add(atom);
      }
    }
  }
  if (parentAtoms.isEmpty &&
      parentSet != null &&
      parentSet.parents.length == 1) {
    for (final atom in PillRollEngine.splitTopLevelAtoms(
      parentSet.parents.first.artistString,
    )) {
      if (seenParentKeys.add(ExploreMutationEngine.baseAtomKey(atom))) {
        parentAtoms.add(atom);
      }
    }
  }
  if (parentAtoms.isEmpty) return const [];
  final childKeys = {
    for (final atom in PillRollEngine.splitTopLevelAtoms(
      candidate.lineage.mutatedText ?? exploreInspectorArtists(candidate),
    ))
      ExploreMutationEngine.baseAtomKey(atom),
  };
  return [
    for (final atom in parentAtoms)
      if (!childKeys.contains(ExploreMutationEngine.baseAtomKey(atom))) atom,
  ];
}

bool _isPromptBoundary(String text, int index) {
  if (index < 0 || index >= text.length) return true;
  final ch = text[index];
  return ch == ',' ||
      ch == '，' ||
      ch == '\n' ||
      ch == '\r' ||
      ch == '\t' ||
      ch == ' ';
}

List<({int start, int end, String blockId})> explorePromptMatches(
  ExploreRollSnapshot snapshot,
) {
  final matches = <({int start, int end, String blockId})>[];
  for (final roll in snapshot.instanceRolls) {
    if (roll.lane != 'pos' || roll.rolledText.isEmpty) continue;
    var from = 0;
    while (from < snapshot.positive.length) {
      final start = snapshot.positive.indexOf(roll.rolledText, from);
      if (start < 0) break;
      final end = start + roll.rolledText.length;
      if (_isPromptBoundary(snapshot.positive, start - 1) &&
          _isPromptBoundary(snapshot.positive, end)) {
        matches.add((start: start, end: end, blockId: roll.blockId));
        from = end;
      } else {
        from = start + 1;
      }
    }
  }
  matches.sort((a, b) => a.start.compareTo(b.start));
  final kept = <({int start, int end, String blockId})>[];
  for (final match in matches) {
    if (kept.isEmpty || match.start >= kept.last.end) kept.add(match);
  }
  return kept;
}
