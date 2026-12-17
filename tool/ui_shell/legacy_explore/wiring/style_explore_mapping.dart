import 'dart:io';

import 'package:flutter/widgets.dart';

import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/utils/pill_roll_engine.dart';
import 'package:nai_launcher/data/models/prompt_block/pill_document.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block.dart';
import 'package:nai_launcher/data/models/style_explore/explore_run.dart' as domain;
import 'package:nai_launcher/presentation/providers/generation/generation_models.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/style_explore/explore_manual_capture.dart';
import 'package:nai_launcher/presentation/providers/style_explore/explore_run_runner.dart';
import 'package:nai_launcher/presentation/providers/style_explore/explore_run_provider.dart';
import 'package:nai_launcher/presentation/utils/explore_display_data.dart';
import '../ui/explore_contract.dart' as ui;
import 'package:nai_launcher/presentation/widgets/prompt/blocks/prompt_block_colors.dart';

ImageProvider? styleExploreImage(String? path, {bool thumbnail = false}) {
  if (path == null || path.isEmpty) return null;
  final image = FileImage(File(path));
  return thumbnail
      ? ResizeImage(
          image,
          width: 400,
          height: 400,
          policy: ResizeImagePolicy.fit,
          allowUpscaling: false,
        )
      : image;
}

class _ExploreRunIndex {
  _ExploreRunIndex(this.run, PromptBlockLibraryState? library)
    : roundsById = {for (final r in run.rounds) r.id: r},
      parentSetsById = {for (final s in run.parentSets) s.id: s},
      familiesById = {for (final f in run.families) f.id: f},
      candidatesById = {for (final c in run.candidates) c.id: c},
      candidatePosById = {
        for (var i = 0; i < run.candidates.length; i++) run.candidates[i].id: i,
      },
      inEvolutionIds = {
        for (final set in run.parentSets)
          for (final parent in set.parents)
            if (parent.sourceCandidateId case final sourceId?) sourceId,
      },
      blocksById = library == null
          ? const {}
          : {for (final b in library.blocks) b.id: b};

  final domain.ExploreRun run;
  final Map<String, domain.ExploreRound> roundsById;
  final Map<String, domain.ExploreParentSet> parentSetsById;
  final Map<String, domain.ExploreFamily> familiesById;
  final Map<String, domain.ExploreCandidate> candidatesById;
  final Map<String, int> candidatePosById;
  final Set<String> inEvolutionIds;
  final Map<String, PromptBlock> blocksById;

  Color colorFor(String blockId) =>
      promptBlockColorFromString(blocksById[blockId]?.color ?? '#FF607D8B');
}

List<MapEntry<String, PillInstance>> styleExploreVariableInstances(
  PillDocument document,
) =>
    document.instances.entries
        .where(
          (entry) =>
              entry.value.enabled &&
              !entry.value.temporary &&
              entry.value.settings.hasRoll &&
              document.text.contains(entry.key),
        )
        .toList()
      ..sort(
        (a, b) => document.text
            .indexOf(a.key)
            .compareTo(document.text.indexOf(b.key)),
      );

List<ui.ExploreVariable> styleExploreVariables(
  PillDocument document,
  PromptBlockLibraryState? library, {
  required String missingLabel,
}) {
  final blocksById = library == null
      ? const <String, PromptBlock>{}
      : {for (final b in library.blocks) b.id: b};
  return [
    for (final entry in styleExploreVariableInstances(document))
      (() {
        final block = blocksById[entry.value.blockId];
        return ui.ExploreVariable(
          title: block?.displayTitle ?? missingLabel,
          color: promptBlockColorFromString(block?.color ?? '#FF607D8B'),
          icon: block?.iconName,
          poolSize: block?.atomsOrSplit.length,
          evolution: entry.value.evolutionEnabled,
          missing: block == null,
        );
      })(),
  ];
}

ui.ExploreCandidate styleExploreCandidate(
  domain.ExploreRun run,
  domain.ExploreCandidate candidate, {
  PromptBlockLibraryState? library,
  String? runningId,
}) => _styleExploreCandidateIndexed(
  _ExploreRunIndex(run, library),
  candidate,
  runningId: runningId,
);

ui.ExploreCandidate _styleExploreCandidateIndexed(
  _ExploreRunIndex index,
  domain.ExploreCandidate candidate, {
  String? runningId,
}) {
  final run = index.run;
  final snapshot = candidate.rollSnapshot;
  final params = candidate.paramsSnapshot ?? run.paramsSnapshot;
  final round = index.roundsById[candidate.roundId];
  final set = round?.parentSetId == null
      ? null
      : index.parentSetsById[round!.parentSetId!];
  final familyId = set?.familyId ?? round?.familyId;
  final family = familyId == null ? null : index.familiesById[familyId];
  final posRolls = snapshot == null
      ? const <domain.ExploreInstanceRoll>[]
      : [
          for (final roll in snapshot.instanceRolls)
            if (roll.lane == 'pos') roll,
        ];
  return ui.ExploreCandidate(
    key: candidate.id,
    number: candidate.number > 0
        ? candidate.number
        : (index.candidatePosById[candidate.id] ?? 0) + 1,
    state:
        candidate.id == runningId &&
            candidate.generation.status ==
                domain.ExploreCandidateGenerationStatus.pending
        ? ui.ExploreCandidateState.running
        : switch (candidate.generation.status) {
            domain.ExploreCandidateGenerationStatus.pending =>
              ui.ExploreCandidateState.pending,
            domain.ExploreCandidateGenerationStatus.done =>
              ui.ExploreCandidateState.done,
            domain.ExploreCandidateGenerationStatus.failed =>
              ui.ExploreCandidateState.failed,
          },
    image: styleExploreImage(candidate.generation.filePath),
    thumb: styleExploreImage(candidate.generation.filePath, thumbnail: true),
    width: params.width,
    height: params.height,
    favorite: candidate.review.heart,
    groupId: candidate.folderId,
    draws: [
      for (final roll in posRolls)
        ui.ExploreDraw(
          title: roll.blockTitle,
          color: index.colorFor(roll.blockId),
          icon: index.blocksById[roll.blockId]?.iconName,
          evolution: true,
          atoms: [
            for (final atom in PillRollEngine.splitTopLevelAtoms(
              roll.rolledText,
            ))
              ui.ExploreAtom.parse(atom),
          ],
        ),
    ],
    prompt: snapshot?.positive ?? '',
    negative: snapshot?.negative ?? '',
    hits: [
      if (snapshot != null)
        for (final hit in explorePromptMatches(snapshot))
          ui.ExploreHit(
            start: hit.start,
            end: hit.end,
            color: index.colorFor(hit.blockId),
          ),
    ],
    seed: candidate.generation.seed,
    elapsed: candidate.generation.elapsedMs == null
        ? null
        : Duration(milliseconds: candidate.generation.elapsedMs!),
    model: ImageModels.modelDisplayNames[params.model] ?? params.model,
    steps: params.steps,
    scale: params.scale,
    sampler: Samplers.samplerDisplayNames[params.sampler] ?? params.sampler,
    createdAt: candidate.createdAt ?? round?.createdAt ?? run.createdAt,
    error: candidate.generation.error,
    op: switch (candidate.lineage.operation) {
      domain.ExploreLineageOperation.mutation => ui.ExploreOp.mutation,
      domain.ExploreLineageOperation.crossover => ui.ExploreOp.crossover,
      domain.ExploreLineageOperation.injection => ui.ExploreOp.injection,
      _ => null,
    },
    lineId: family?.id,
    generation: set?.generation,
    parentKeys: candidate.lineage.parentCandidateIds,
    changedAtoms: exploreHasLineage(candidate)
        ? [
            for (final atom in exploreNewLineageAtoms(
              run,
              candidate,
              candidatesById: index.candidatesById,
              parentSet: set,
            ))
              ui.ExploreAtom.parse(atom),
          ]
        : const [],
    removedAtoms: exploreHasLineage(candidate)
        ? [
            for (final atom in exploreRemovedLineageAtoms(
              run,
              candidate,
              candidatesById: index.candidatesById,
              parentSet: set,
            ))
              ui.ExploreAtom.parse(atom),
          ]
        : const [],
    inEvolution: index.inEvolutionIds.contains(candidate.id),
  );
}

String? styleExploreRunningCandidate(
  domain.ExploreRun run,
  ExploreRunRunnerState runner,
  ExploreManualCaptureState capture,
) {
  if (runner.isRunning && runner.runId == run.id) {
    return run.pendingCandidates.firstOrNull?.id;
  }
  if (capture.armed && capture.runId == run.id) {
    return capture.candidateIds
        .where(
          (id) =>
              run.candidateById(id)?.generation.status ==
              domain.ExploreCandidateGenerationStatus.pending,
        )
        .firstOrNull;
  }
  return null;
}

ui.ExploreProgress? styleExploreProgress(
  domain.ExploreRun run,
  ExploreRunRunnerState runner,
  ExploreManualCaptureState capture,
) {
  int completed(List<String> ids) => ids
      .where(
        (id) =>
            run.candidateById(id)?.generation.status !=
            domain.ExploreCandidateGenerationStatus.pending,
      )
      .length;

  if (capture.armed && capture.runId == run.id) {
    final ids = capture.candidateIds;
    if (ids.isEmpty) return null;
    return ui.ExploreProgress(done: completed(ids), total: ids.length);
  }

  final running = runner.isRunning && runner.runId == run.id;
  if (!running && run.status != domain.ExploreRunStatus.paused) return null;
  final pending = run.pendingCandidates;
  final current = pending.firstOrNull;
  if (current == null) return null;
  final round = run.roundById(current.roundId);
  final set = run.parentSetById(round?.parentSetId ?? '');
  final family = run.familyById(set?.familyId ?? round?.familyId ?? '');
  final ids = round?.candidateIds ?? const [];
  return ui.ExploreProgress(
    done: running ? runner.processedCount : completed(ids),
    total: running
        ? runner.totalCount
        : round?.candidateIds.length ?? pending.length,
    lineId: family?.id,
    lineName: family?.name,
    generation: set?.generation,
    paused: !running,
  );
}

ui.ExploreRunView styleExploreRunView(
  domain.ExploreRun run, {
  PromptBlockLibraryState? library,
  ExploreRunRunnerState runner = const ExploreRunRunnerState(),
  ExploreManualCaptureState capture = const ExploreManualCaptureState(),
}) {
  final index = _ExploreRunIndex(run, library);
  final runningId = styleExploreRunningCandidate(run, runner, capture);
  return ui.ExploreRunView(
    id: run.id,
    name: run.displayName,
    createdAt: run.createdAt,
    candidates: [
      for (final candidate in run.candidates)
        _styleExploreCandidateIndexed(index, candidate, runningId: runningId),
    ],
    groups: [
      for (final folder in run.folders)
        ui.ExploreGroup(id: folder.id, name: folder.name),
    ],
    lines: [
      for (final family in run.families)
        if (run.parentSets.any((set) => set.familyId == family.id))
          (() {
            final gens = exploreFamilyGenerations(run, family);
            return ui.ExploreLine(
              id: family.id,
              name: family.name,
              generations: [
                for (var i = 0; i < gens.length; i++)
                  (() {
                    final generation = gens[i];
                    final prev = i > 0 ? gens[i - 1] : null;
                    final prevChildIds = prev == null
                        ? const <String>{}
                        : {for (final c in prev.pile) c.id};
                    final prevParentStrings = prev == null
                        ? const <String>{}
                        : {
                            for (final p in prev.parentSet.parents)
                              p.artistString,
                          };
                    final earlierChildIds = <String>{
                      for (var j = 0; j < i - 1; j++)
                        for (final c in gens[j].pile) c.id,
                    };
                    final earlierParentStrings = <String>{
                      for (var j = 0; j < i - 1; j++)
                        for (final p in gens[j].parentSet.parents)
                          p.artistString,
                    };
                    var pickedCount = 0;
                    var retainedCount = 0;
                    var crossGenCount = 0;
                    if (generation.parentSet.generation == 1) {
                      pickedCount = generation.parentSet.parents
                          .where((p) => p.sourceCandidateId != null)
                          .length;
                    } else {
                      for (final p in generation.parentSet.parents) {
                        final src = p.sourceCandidateId;
                        if (src != null && prevChildIds.contains(src)) {
                          pickedCount++;
                        } else if (prevParentStrings.contains(p.artistString)) {
                          retainedCount++;
                        } else if ((src != null &&
                                earlierChildIds.contains(src)) ||
                            earlierParentStrings.contains(p.artistString)) {
                          crossGenCount++;
                        }
                      }
                    }
                    return ui.ExploreGeneration(
                      id: generation.parentSet.id,
                      number: generation.parentSet.generation,
                      parents: [
                        for (final parent in generation.parentSet.parents)
                          (() {
                            final srcPath = parent.sourceCandidateId == null
                                ? null
                                : index
                                      .candidatesById[parent.sourceCandidateId!]
                                      ?.generation
                                      .filePath;
                            return ui.ExploreParent(
                              id: parent.id,
                              candidateKey: parent.sourceCandidateId,
                              atoms: [
                                for (final atom
                                    in PillRollEngine.splitTopLevelAtoms(
                                      parent.artistString,
                                    ))
                                  ui.ExploreAtom.parse(atom),
                              ],
                              image: styleExploreImage(
                                srcPath,
                                thumbnail: true,
                              ),
                            );
                          })(),
                      ],
                      childKeys: generation.pile
                          .map((candidate) => candidate.id)
                          .toList(),
                      fromGeneration: generation.parentSet.generation == 1
                          ? null
                          : generation.parentSet.generation - 1,
                      picked: pickedCount,
                      retainedCount: retainedCount,
                      crossGenCount: crossGenCount,
                      pinnedGenes: generation.parentSet.pinnedGenes.toSet(),
                      excludedGenes: generation.parentSet.excludedGenes.toSet(),
                    );
                  })(),
              ],
            );
          })(),
    ],
    progress: styleExploreProgress(run, runner, capture),
  );
}

ui.ExploreRunSummary styleExploreRunSummary(
  domain.ExploreRun run, {
  ExploreRunRunnerState runner = const ExploreRunRunnerState(),
  ExploreManualCaptureState capture = const ExploreManualCaptureState(),
}) {
  var basicCount = 0;
  var favoriteCount = 0;
  for (final candidate in run.candidates) {
    if (!exploreHasLineage(candidate)) basicCount++;
    if (candidate.review.heart) favoriteCount++;
  }
  final latest = [...run.candidates]
    ..sort((a, b) => b.number.compareTo(a.number));
  final thumbs = <ImageProvider?>[];
  final seen = <String>{};
  for (final candidate in [
    ...latest.where((candidate) => candidate.review.heart),
    ...latest,
  ]) {
    if (!seen.add(candidate.id)) continue;
    final image = styleExploreImage(
      candidate.generation.filePath,
      thumbnail: true,
    );
    if (image != null) thumbs.add(image);
    if (thumbs.length == 3) break;
  }
  final progress = styleExploreProgress(run, runner, capture);
  return ui.ExploreRunSummary(
    id: run.id,
    name: run.displayName,
    updatedAt: run.updatedAt,
    total: basicCount,
    favorites: favoriteCount,
    lines: run.families.length,
    thumbs: thumbs,
    state:
        runner.isRunning && runner.runId == run.id ||
            capture.armed && capture.runId == run.id
        ? ui.ExploreRunState.running
        : run.status == domain.ExploreRunStatus.paused
        ? ui.ExploreRunState.paused
        : run.failedCount > 0
        ? ui.ExploreRunState.failed
        : ui.ExploreRunState.idle,
    done: progress?.done ?? 0,
    target: progress?.total ?? 0,
    failed: run.failedCount,
  );
}

List<ui.ExploreBlockFolder> styleExploreBlockFolders(
  PromptBlockLibraryState? library,
  String rootName,
) {
  final result = <ui.ExploreBlockFolder>[
    ui.ExploreBlockFolder(id: null, name: rootName),
  ];
  final visited = <String>{};
  void visit(String? parentId, int depth) {
    for (final folder in library?.foldersIn(parentId) ?? []) {
      if (!visited.add(folder.id)) continue;
      result.add(
        ui.ExploreBlockFolder(id: folder.id, name: folder.name, depth: depth),
      );
      visit(folder.id, depth + 1);
    }
  }

  visit(null, 0);
  return result;
}

ui.ExploreGenerate styleExploreGenerate({
  required int cost,
  required int? balance,
  required ImageGenerationState generation,
  required ExploreRunRunnerState runner,
  required ExploreManualCaptureState capture,
  required String? activeRunId,
  bool otherBusy = false,
}) => ui.ExploreGenerate(
  cost: cost,
  insufficient: balance != null && balance < cost,
  phase: capture.armed && capture.runId == activeRunId
      ? ui.ExploreGeneratePhase.running
      : generation.isGenerating || runner.isRunning || otherBusy
      ? ui.ExploreGeneratePhase.busy
      : ui.ExploreGeneratePhase.ready,
);
