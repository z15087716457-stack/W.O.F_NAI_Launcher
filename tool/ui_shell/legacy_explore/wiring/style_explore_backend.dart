import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/utils/explore_mutation_engine.dart' as engine;
import 'package:nai_launcher/core/utils/localization_extension.dart';
import 'package:nai_launcher/data/models/style_explore/explore_run.dart' as domain;
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/generation/local_upscale_provider.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/bridge_draft_snapshot.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_notifier.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/style_explore/explore_manual_capture.dart';
import 'package:nai_launcher/presentation/providers/style_explore/explore_roll_capture.dart';
import 'package:nai_launcher/presentation/providers/style_explore/explore_run_provider.dart';
import 'package:nai_launcher/presentation/providers/style_explore/explore_run_runner.dart';
import '../legacy_l10n.dart';
import '../ui/explore_contract.dart' as ui;
import 'package:nai_launcher/presentation/wiring/style_explore_platform.dart';

final styleExploreBackendProvider = Provider<StyleExploreBackend>(
  (ref) => StyleExploreBackend(ref),
);
final styleExploreCardSizeProvider = StateProvider<ui.ExploreCardSize>(
  (ref) =>
      ref
              .read(localStorageServiceProvider)
              .getSetting<String>('style_explore_card_size') ==
          'small'
      ? ui.ExploreCardSize.small
      : ui.ExploreCardSize.large,
);

class StyleExploreBackend {
  StyleExploreBackend(this.ref);
  final Ref ref;
  bool _writing = false;

  ExploreRunListNotifier get notifier =>
      ref.read(exploreRunListNotifierProvider.notifier);

  Future<domain.ExploreRun> run(String id) async {
    final current = await ref
        .read(styleExploreRunRepositoryProvider)
        .getRun(id);
    if (current == null) {
      throw StateError(currentL10n.styleExplore_operationFailed);
    }
    return current;
  }

  Future<void> setFavorite(String id, List<String> keys, bool value) async {
    if (keys.isEmpty) return;
    await notifier.updateReviews(id, keys, heart: value);
  }

  Future<void> createGroup(String id, String name, List<String> keys) async {
    final group = await notifier.createFolder(id, name);
    if (keys.isNotEmpty) {
      await notifier.assignCandidatesFolder(id, keys, group.id);
    }
  }

  Future<void> deleteCandidates(String id, List<String> keys) async {
    final deletion = await notifier.softDeleteCandidates(id, keys);
    final previous = (await ref.read(exploreRunListNotifierProvider.future))
        .deletions
        .where((entry) => entry.before.id == id && entry.id != deletion.id)
        .toList();
    for (final entry in previous) {
      await notifier.dismissCandidateDeletion(entry.id);
    }
  }

  Future<void> saveBlock(ui.ExploreBlockDraft draft) async {
    if (draft.title.trim().isEmpty ||
        (draft.fullText ?? draft.atoms.join(', ')).trim().isEmpty) {
      throw StateError(currentL10n.legacy.styleExplore_adoptBlockEmpty);
    }
    await ref
        .read(promptBlockLibraryNotifierProvider.notifier)
        .createBlock(
          title: draft.title,
          content: draft.fullText ?? draft.atoms.join(', '),
          atoms: draft.fullText == null ? draft.atoms : null,
          folderId: draft.folderId,
          color:
              '#${draft.color.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}',
        );
  }

  Future<String> startEvolution(String id, ui.ExploreEvolutionPlan plan) async {
    final current = await run(id);
    final parents = <({String? sourceCandidateId, String artistString})>[];
    for (final key in plan.candidateKeys.toSet()) {
      final candidate = current.candidateById(key);
      if (candidate == null ||
          candidate.generation.status !=
              domain.ExploreCandidateGenerationStatus.done) {
        throw StateError(currentL10n.styleExplore_operationFailed);
      }
      parents.add((
        sourceCandidateId: key,
        artistString: exploreParentStringFor(candidate),
      ));
    }
    parents.addAll(
      plan.customParents.map(
        (text) => (sourceCandidateId: null, artistString: text),
      ),
    );
    if (plan.joinLineId != null) {
      await notifier.addParentsToActiveSet(
        id,
        familyId: plan.joinLineId!,
        parents: parents,
      );
      return plan.joinLineId!;
    }
    final family = await notifier.createFamily(
      id,
      name: plan.newLineName ?? '',
      parents: parents,
    );
    return family.id;
  }

  Future<void> generateChildren(
    String id,
    String lineId,
    {
    ui.ExploreEvolutionMode mode = ui.ExploreEvolutionMode.balanced,
    String? parentSetId,
  }) async {
    final runner = ref.read(exploreRunRunnerProvider.notifier);
    await runner.ready;
    final current = await run(id);
    final family = current.familyById(lineId);
    if (family == null) {
      throw StateError(currentL10n.styleExplore_operationFailed);
    }
    final resolvedSetId = (parentSetId == null || parentSetId.isEmpty)
        ? family.activeParentSetId
        : parentSetId;
    final targetSet = current.parentSetById(resolvedSetId);
    if (targetSet == null || targetSet.familyId != family.id) {
      throw StateError(currentL10n.styleExplore_operationFailed);
    }
    final started = await runner.startDeepRound(
      id,
      familyId: lineId,
      parentSetId: targetSet.id,
      count: 1,
      mode: engine.ExploreEvolutionMode.values.byName(mode.name),
    );
    if (!started) throw StateError(currentL10n.legacy.styleExplore_runBusy);
  }

  Future<domain.ExploreParentSet> breed(
    String id,
    String lineId,
    List<String> keys, {
    List<String> retainedParentIds = const [],
  }) {
    return notifier.createBranch(
      id,
      familyId: lineId,
      selectedCandidateIds: keys.toSet().toList(),
      retainedParentIds: retainedParentIds.toSet().toList(),
    );
  }

  Future<domain.ExploreParentSet> promoteToCurrentGen(
    String id,
    String lineId,
    List<String> keys, {
    List<String> parentIds = const [],
  }) {
    return notifier.promoteToActiveSet(
      id,
      familyId: lineId,
      candidateIds: keys.toSet().toList(),
      parentIds: parentIds.toSet().toList(),
    );
  }

  Future<domain.ExploreParentSet> removeParent(
    String id,
    String lineId,
    String parentId,
  ) {
    return notifier.removeParentFromActiveSet(
      id,
      familyId: lineId,
      parentId: parentId,
    );
  }

  Future<domain.ExploreParentSet> addCustomParent(
    String id,
    String lineId,
    String text,
  ) {
    return notifier.addParentsToActiveSet(
      id,
      familyId: lineId,
      parents: [(sourceCandidateId: null, artistString: text)],
    );
  }

  Future<domain.ExploreParentSet> undoGeneration(String id, String lineId) {
    return notifier.undoEmptyGeneration(id, familyId: lineId);
  }

  Future<domain.ExploreParentSet> setGeneState(
    String id,
    String lineId,
    String geneKey,
    ui.ExploreGeneState next, {
    String? parentSetId,
  }) {
    return notifier.setParentSetGeneState(
      id,
      familyId: lineId,
      parentSetId: parentSetId,
      geneKey: geneKey,
      pinned: next == ui.ExploreGeneState.pinned,
      excluded: next == ui.ExploreGeneState.excluded,
    );
  }

  Future<void> deleteRun(String id) async {
    await ref.read(exploreRunRunnerProvider.notifier).cancelAndWait(id);
    final capture = ref.read(exploreManualCaptureProvider);
    if (capture.armed && capture.runId == id) {
      final generation = ref.read(imageGenerationNotifierProvider);
      if (generation.isGenerating &&
          generation.generationRunId == capture.generationRunId) {
        ref.read(imageGenerationNotifierProvider.notifier).cancel();
      }
      await ref.read(exploreManualCaptureProvider.notifier).cancelAndWait();
    }
    final deletions = (await ref.read(
      exploreRunListNotifierProvider.future,
    )).deletions.where((entry) => entry.before.id == id).toList();
    for (final deletion in deletions) {
      await notifier.dismissCandidateDeletion(deletion.id);
    }
    await notifier.delete(id);
    if (ref.read(exploreActiveRunIdProvider) == id) {
      ref.read(exploreActiveRunIdProvider.notifier).state = null;
    }
  }

  Future<void> deleteLine(String id, String lineId) async {
    final current = await run(id);
    final sets = current.parentSets
        .where((set) => set.familyId == lineId)
        .map((set) => set.id)
        .toSet();
    final children = current.candidates
        .where(
          (candidate) =>
              sets.contains(current.roundById(candidate.roundId)?.parentSetId),
        )
        .map((candidate) => candidate.id)
        .toList();
    final deletion = children.isEmpty
        ? null
        : await notifier.softDeleteCandidates(id, children);
    try {
      await notifier.deleteFamily(id, lineId);
    } catch (_) {
      if (deletion != null) await notifier.undoCandidateDeletion(deletion.id);
      rethrow;
    }
    if (deletion != null) await notifier.dismissCandidateDeletion(deletion.id);
  }

  Future<void> stop(
    String? id, {
    String? runnerOwnerId,
    int? captureSessionId,
  }) async {
    final runner = ref.read(exploreRunRunnerProvider);
    if (runner.isRunning &&
        runner.runId == id &&
        (runnerOwnerId == null || runnerOwnerId == runner.ownerId)) {
      ref.read(exploreRunRunnerProvider.notifier).cancel();
      return;
    }
    final capture = ref.read(exploreManualCaptureProvider);
    if (capture.armed &&
        capture.runId == id &&
        (captureSessionId == null || captureSessionId == capture.sessionId)) {
      final generation = ref.read(imageGenerationNotifierProvider);
      if (generation.isGenerating &&
          generation.generationRunId == capture.generationRunId) {
        ref.read(imageGenerationNotifierProvider.notifier).cancel();
      }
      await ref
          .read(exploreManualCaptureProvider.notifier)
          .cancelAndWait(
            generationRunId: capture.generationRunId,
            sessionId: capture.sessionId,
          );
      return;
    }
    if (id != null &&
        (await ref.read(styleExploreRunRepositoryProvider).getRun(id))
                ?.status ==
            domain.ExploreRunStatus.paused) {
      await notifier.cancelPaused(id);
    }
  }

  bool Function() captureGeneration(
    String? id, {
    required bool Function() alive,
  }) {
    final params = ref.read(generationParamsNotifierProvider);
    final version = ref.read(bridgeDraftVersionProvider);
    final account = ref.read(authNotifierProvider).accountId;
    final selection = ref.read(exploreRunSelectionEpochProvider);
    return () =>
        alive() &&
        !busy &&
        ref.read(exploreActiveRunIdProvider) == id &&
        ref.read(exploreRunSelectionEpochProvider) == selection &&
        ref.read(generationParamsNotifierProvider) == params &&
        ref.read(bridgeDraftVersionProvider) == version &&
        ref.read(authNotifierProvider).accountId == account;
  }

  Future<void> setCardSize(ui.ExploreCardSize value) async {
    ref.read(styleExploreCardSizeProvider.notifier).state = value;
    await ref
        .read(localStorageServiceProvider)
        .setSetting<String>('style_explore_card_size', value.name);
  }

  bool get busy =>
      ref.read(exploreRunRunnerProvider).isRunning ||
      ref.read(imageGenerationNotifierProvider).isGenerating ||
      ref.read(imageWorkflowControllerProvider).isToolRunning ||
      (ref.exists(localUpscaleTaskProvider) &&
          ref.read(localUpscaleTaskProvider).running) ||
      (ref.exists(kritaBridgeNotifierProvider) &&
          ref.read(kritaBridgeNotifierProvider).isBridgeGenerating);

  Future<void> Function(FutureOr<void> Function()) captureDraft({
    required bool Function() alive,
  }) {
    final params = ref.read(generationParamsNotifierProvider);
    final version = ref.read(bridgeDraftVersionProvider);
    final workflow = ref.read(imageWorkflowControllerProvider);
    void check() {
      if (!alive() ||
          ref.read(generationParamsNotifierProvider) != params ||
          ref.read(bridgeDraftVersionProvider) != version ||
          !identical(workflow, ref.read(imageWorkflowControllerProvider))) {
        throw StateError(currentL10n.bridge_conflict);
      }
      if (busy) throw StateError(currentL10n.legacy.styleExplore_runBusy);
    }

    check();
    final draft = readBridgeDraft(ref).toJson();
    final paramsJson = params.toJson();
    final sourceImage = params.sourceImage;
    final maskImage = params.maskImage;
    final vibesPayload = [
      for (final vibe in params.vibeReferencesV4)
        (
          json: vibe.toJson(),
          raw: vibe.rawImageData,
          thumb: vibe.thumbnail,
        ),
    ];
    final precisePayload = [
      for (final refItem in params.preciseReferences)
        (
          json: <String, dynamic>{
            'type': refItem.type.name,
            'preferSameOutfit': refItem.preferSameOutfit,
            'strength': refItem.strength,
            'fidelity': refItem.fidelity,
            'enabled': refItem.enabled,
          },
          bytes: refItem.image,
        ),
    ];
    return (write) async {
      if (_writing) throw StateError(currentL10n.bridge_conflict);
      _writing = true;
      try {
        check();
        final hasLargeBytes =
            (sourceImage?.length ?? 0) + (maskImage?.length ?? 0) >= 64 * 1024 ||
            vibesPayload.any(
              (v) => (v.raw?.length ?? 0) + (v.thumb?.length ?? 0) >= 64 * 1024,
            ) ||
            precisePayload.any((p) => p.bytes.length >= 64 * 1024);
        final payload = (
          draft: draft,
          generation: paramsJson,
          sourceImage: sourceImage,
          maskImage: maskImage,
          vibes: vibesPayload,
          precise: precisePayload,
        );
        final encoded = hasLargeBytes
            ? await Isolate.run(() => _encodeExploreDraftBackup(payload))
            : _encodeExploreDraftBackup(payload);
        await ref.read(styleExplorePlatformProvider).backupDraft(encoded);
        check();
        await write();
      } finally {
        _writing = false;
      }
    };
  }

  Future<void> applyCandidate(
    String id,
    String key,
    Future<void> Function(FutureOr<void> Function()) write,
  ) async {
    final current = await run(id);
    final candidate = current.candidateById(key);
    final positive = candidate?.rollSnapshot?.positive;
    if (positive == null) {
      throw StateError(currentL10n.styleExplore_operationFailed);
    }
    await write(() {
      ref
          .read(pillWorkspaceProvider(PillScopes.main).notifier)
          .replaceWithPlainText(positive);
      ref
          .read(generationParamsNotifierProvider.notifier)
          .updatePromptImmediately(
            ref.read(pillWorkspaceProvider(PillScopes.main)).projection,
          );
    });
  }
}

typedef _ExploreBackupPayload = ({
  Map<String, dynamic> draft,
  Map<String, dynamic> generation,
  Uint8List? sourceImage,
  Uint8List? maskImage,
  List<({Map<String, dynamic> json, Uint8List? raw, Uint8List? thumb})> vibes,
  List<({Map<String, dynamic> json, Uint8List bytes})> precise,
});

String _encodeExploreDraftBackup(_ExploreBackupPayload payload) {
  return jsonEncode({
    ...payload.draft,
    'generation': payload.generation,
    'sourceImage': payload.sourceImage == null
        ? null
        : base64Encode(payload.sourceImage!),
    'maskImage': payload.maskImage == null
        ? null
        : base64Encode(payload.maskImage!),
    'vibes': [
      for (final vibe in payload.vibes)
        {
          ...vibe.json,
          'rawImageData': vibe.raw == null ? null : base64Encode(vibe.raw!),
          'thumbnail': vibe.thumb == null ? null : base64Encode(vibe.thumb!),
        },
    ],
    'preciseReferences': [
      for (final refItem in payload.precise)
        {...refItem.json, 'image': base64Encode(refItem.bytes)},
    ],
  });
}
