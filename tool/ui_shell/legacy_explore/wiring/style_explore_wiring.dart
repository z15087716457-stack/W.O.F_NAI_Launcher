// Archived generation-based UI for historical tests and captures only.
// The live application opens StyleLabWiring.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/data/models/style_explore/explore_run.dart'
    show ExploreRun, ExploreRunStatus, ExploreCandidateGenerationStatus;
import 'package:nai_launcher/core/utils/localization_extension.dart';
import 'package:nai_launcher/presentation/providers/cost_estimate_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/generation/local_upscale_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_notifier.dart';
import 'package:nai_launcher/presentation/providers/layout_state_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_window_controller.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/style_explore/explore_manual_capture.dart';
import 'package:nai_launcher/presentation/providers/style_explore/explore_run_provider.dart';
import 'package:nai_launcher/presentation/providers/style_explore/explore_run_runner.dart';
import 'package:nai_launcher/presentation/providers/style_explore_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/generation_controls/generation_controls.dart';
import 'package:nai_launcher/presentation/utils/explore_auto_run_name.dart';
import 'package:nai_launcher/presentation/utils/explore_display_data.dart';
import 'package:nai_launcher/presentation/ui/blocks/blocks_contract.dart';
import '../legacy_l10n.dart';
import '../ui/explore_contract.dart';
import '../ui/explore_page.dart';
import 'package:nai_launcher/presentation/utils/asset_protection_guard.dart';
import 'package:nai_launcher/presentation/widgets/common/app_toast.dart';
import 'package:nai_launcher/presentation/widgets/common/themed_confirm_dialog.dart';
import 'package:nai_launcher/presentation/widgets/navigation/integrated_title_bar.dart';
import 'package:nai_launcher/presentation/wiring/blocks_dock_wiring.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent_generation_host.dart';
import 'style_explore_backend.dart';
import 'style_explore_blocks_wiring.dart';
import 'style_explore_editor_wiring.dart';
import 'style_explore_mapping.dart';
import 'package:nai_launcher/presentation/wiring/style_explore_platform.dart';

class StyleExploreWiring extends ConsumerStatefulWidget {
  const StyleExploreWiring({super.key, this.editor, this.generationController});
  final ExploreEditorBuilder? editor;
  final GenerationControlsController? generationController;

  @override
  ConsumerState<StyleExploreWiring> createState() => _StyleExploreWiringState();
}

class _StyleExploreWiringState extends ConsumerState<StyleExploreWiring> {
  late final _generation =
      widget.generationController ?? GenerationControlsController();
  late final StyleExploreWindow _window;
  late final ExploreManualCaptureNotifier _capture;
  final _owner = Object();
  late final StateController<Object?> _windowOwner;
  late final StateController<({bool fullscreen, bool captionOverStage})>
  _windowState;
  bool _generating = false;
  String? _manualRunId;
  String _manualRunName = '';
  bool Function()? _manualGuard;

  // 缓存映射结果：打字和调参数等高频重建不再反复 O(C) 重建全部 Run 与候选。
  List<ExploreRun>? _lastRunsInput;
  ExploreRunRunnerState? _lastSummariesRunner;
  ExploreManualCaptureState? _lastSummariesCapture;
  List<ExploreRunSummary> _cachedSummaries = const [];

  ExploreRun? _lastRunInput;
  PromptBlockLibraryState? _lastRunLibrary;
  ExploreRunRunnerState? _lastRunRunner;
  ExploreManualCaptureState? _lastRunCapture;
  ExploreRunView? _cachedRunView;

  @override
  void initState() {
    super.initState();
    _window = StyleExploreWindow(ref.read(styleExplorePlatformProvider));
    _capture = ref.read(exploreManualCaptureProvider.notifier);
    _windowState = ref.read(styleExploreWindowProvider.notifier);
    _windowOwner = ref.read(styleExploreWindowOwnerProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _windowOwner.state = _owner;
        _windowState.state = (fullscreen: false, captionOverStage: false);
      }
    });
  }

  @override
  void dispose() {
    if (widget.generationController == null) _generation.dispose();
    unawaited(
      _window
          .restore()
          .then((_) {
            if (_windowOwner.mounted &&
                _windowState.mounted &&
                identical(_windowOwner.state, _owner)) {
              _windowOwner.state = null;
              _windowState.state = (fullscreen: false, captionOverStage: false);
            }
          })
          .catchError((Object error, StackTrace stack) {
            AppLogger.e(
              'Restore explore window failed',
              error,
              stack,
              'StyleExplore',
            );
          }),
    );
    super.dispose();
  }

  Future<void> _run(FutureOr<void> Function() action) async {
    try {
      await action();
    } catch (error, stack) {
      AppLogger.e('Explore action failed', error, stack, 'StyleExplore');
      if (mounted) {
        AppToast.error(context, context.l10n.styleExplore_operationFailed);
      }
    }
  }

  Future<void> _generate(String? id) async {
    if (_generating) return;
    final backend = ref.read(styleExploreBackendProvider);
    if (backend.busy) return;
    _generating = true;
    _manualRunId = id;
    _manualRunName = exploreAutoRunName(
      document: ref.read(pillWorkspaceProvider(PillScopes.main)).document,
      library: ref.read(promptBlockLibraryNotifierProvider).valueOrNull,
      l10n: context.l10n,
    );
    try {
      _manualGuard = backend.captureGeneration(id, alive: () => mounted);
      if (id != null) await backend.run(id);
      if (_manualGuard!()) await _generation.generate();
    } finally {
      _generating = false;
    }
  }

  Future<void> _batch(GenerationBatchEvent event) => _capture.handleBatchEvent(
    event,
    autoRunName: _manualRunName,
    activeRunId: _manualRunId,
  );

  Future<void> _children(
    String id,
    String lineId,
    {
    ExploreEvolutionMode mode = ExploreEvolutionMode.balanced,
    String? generationId,
  }) async {
    if (_generating) return;
    final backend = ref.read(styleExploreBackendProvider);
    if (backend.busy) {
      throw StateError(context.l10n.legacy.styleExplore_runBusy);
    }
    _generating = true;
    final l10n = context.l10n;
    try {
      final valid = backend.captureGeneration(id, alive: () => mounted);
      final original = await backend.run(id);
      if (!mounted) return;
      final family = original.familyById(lineId);
      final targetSetId = (generationId == null || generationId.isEmpty)
          ? family?.activeParentSetId
          : generationId;
      final parentSet = targetSetId == null
          ? null
          : original.parentSetById(targetSetId);
      final cost = ref.read(styleExploreCostForCountProvider(1));
      final confirmed = await AssetProtectionGuard.confirmHighAnlasCost(
        context: context,
        ref: ref,
        cost: cost,
        model: ref.read(generationParamsNotifierProvider).model,
      );
      if (!confirmed || !mounted) return;
      final latest = await backend.run(id);
      if (!valid() ||
          latest.familyById(lineId) != family ||
          (targetSetId != null &&
              latest.parentSetById(targetSetId) != parentSet) ||
          ref.read(styleExploreCostForCountProvider(1)) != cost) {
        throw StateError(l10n.bridge_conflict);
      }
      await backend.generateChildren(
        id,
        lineId,
        mode: mode,
        parentSetId: targetSetId,
      );
    } finally {
      _generating = false;
    }
  }

  Future<void> _retry(String id, {bool resume = false}) async {
    final backend = ref.read(styleExploreBackendProvider);
    if (_generating || backend.busy) return;
    _generating = true;
    final l10n = context.l10n;
    try {
      final runner = ref.read(exploreRunRunnerProvider.notifier);
      await runner.ready;
      if (!mounted) return;
      final valid = backend.captureGeneration(id, alive: () => mounted);
      final original = await backend.run(id);
      if (!mounted) return;
      final targets = resume
          ? original.pendingCandidates
          : original.candidates
                .where(
                  (candidate) =>
                      candidate.generation.status ==
                      ExploreCandidateGenerationStatus.failed,
                )
                .toList();
      if (targets.isEmpty ||
          (resume && original.status != ExploreRunStatus.paused)) {
        return;
      }
      // retryFailed 会把失败候选重置为 pending 并连同已有 pending 一并跑完，报价按实际总数核算。
      final billedCount = resume
          ? targets.length
          : targets.length + original.pendingCandidates.length;
      final cost = ref.read(styleExploreCostForCountProvider(billedCount));
      final confirmed = await AssetProtectionGuard.confirmHighAnlasCost(
        context: context,
        ref: ref,
        cost: cost,
        model: ref.read(generationParamsNotifierProvider).model,
      );
      if (!confirmed || !mounted) return;
      final latest = await backend.run(id);
      if (!valid() ||
          latest.status != original.status ||
          !targets.every(
            (candidate) => latest.candidateById(candidate.id) == candidate,
          ) ||
          ref.read(styleExploreCostForCountProvider(billedCount)) != cost) {
        throw StateError(l10n.bridge_conflict);
      }
      final started = await (resume
          ? runner.start(id)
          : runner.retryFailed(id));
      if (!started && mounted) {
        AppToast.info(context, context.l10n.legacy.styleExplore_runBusy);
      }
    } finally {
      _generating = false;
    }
  }

  Future<void> _apply(String id, String key) async {
    final backend = ref.read(styleExploreBackendProvider);
    final original = await backend.run(id);
    if (!mounted) return;
    final snapshot = original.candidateById(key)?.rollSnapshot;
    final write = backend.captureDraft(
      alive: () =>
          mounted &&
          ref.read(exploreActiveRunIdProvider) == id &&
          ref
                  .read(exploreActiveRunProvider)
                  ?.candidateById(key)
                  ?.rollSnapshot ==
              snapshot,
    );
    if (ref.read(styleExploreNeedsOverwriteConfirmProvider)) {
      final confirmed = await ThemedConfirmDialog.show(
        context: context,
        title: context.l10n.styleExplore_discardChangesTitle,
        content: context.l10n.styleExplore_discardChangesMessage,
        confirmText: context.l10n.legacy.styleExplore_discardChangesConfirm,
        cancelText: context.l10n.common_cancel,
      );
      if (!confirmed || !mounted) return;
    }
    await backend.applyCandidate(id, key, write);
    if (mounted) {
      AppToast.success(
        context,
        context.l10n.legacy.styleExplore_appliedToEditor,
      );
    }
  }

  Future<void> _fullscreen(bool value) async {
    await _window.change(value);
    if (mounted) {
      _windowState.state = (fullscreen: value, captionOverStage: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(exploreRunListNotifierProvider);
    final current = ref.watch(exploreActiveRunProvider);
    final library = ref.watch(promptBlockLibraryNotifierProvider).valueOrNull;
    final runner = ref.watch(exploreRunRunnerProvider);
    final capture = ref.watch(exploreManualCaptureProvider);
    // 收窄高频订阅：流式预览帧与打字不再触发整个探索页重建。
    final genSnap = ref.watch(
      imageGenerationNotifierProvider.select(
        (s) => (
          status: s.status,
          currentImage: s.currentImage,
          totalImages: s.totalImages,
        ),
      ),
    );
    final layoutSnap = ref.watch(
      layoutStateNotifierProvider.select(
        (l) => (
          inspectorVisible: l.styleExploreInspectorVisible,
          editorWidth: l.styleExploreEditorWidth,
          dockExpanded: l.blockLibraryPanelExpanded,
        ),
      ),
    );
    final window = ref.watch(styleExploreWindowProvider);
    final agentExpanded =
        NaiAgentIntegrationScope.activeOf(context) &&
        (ref.watch(
              naiAgentWindowControllerProvider.select(
                (s) => s.presentationExpanded,
              ),
            ) ??
            ref.watch(
              naiAgentUiPreferencesProvider.select(
                (s) => s.settings.panelExpanded,
              ),
            ));
    final backend = ref.read(styleExploreBackendProvider);
    final undo = current == null
        ? null
        : list.valueOrNull?.undoForRun(current.id);
    final runId = current?.id;
    void withRun(FutureOr<void> Function(String id) action) {
      if (runId != null) unawaited(_run(() => action(runId)));
    }

    final runsRaw = list.valueOrNull?.runs ?? const <ExploreRun>[];
    if (!identical(_lastRunsInput, runsRaw) ||
        _lastSummariesRunner != runner ||
        _lastSummariesCapture != capture) {
      _lastRunsInput = runsRaw;
      _lastSummariesRunner = runner;
      _lastSummariesCapture = capture;
      _cachedSummaries = [
        for (final run in runsRaw)
          styleExploreRunSummary(run, runner: runner, capture: capture),
      ];
    }

    if (current == null) {
      _lastRunInput = null;
      _cachedRunView = null;
    } else if (!identical(_lastRunInput, current) ||
        !identical(_lastRunLibrary, library) ||
        _lastRunRunner != runner ||
        _lastRunCapture != capture) {
      _lastRunInput = current;
      _lastRunLibrary = library;
      _lastRunRunner = runner;
      _lastRunCapture = capture;
      _cachedRunView = styleExploreRunView(
        current,
        library: library,
        runner: runner,
        capture: capture,
      );
    }

    final otherBusy =
        ref.watch(localUpscaleTaskProvider.select((s) => s.running)) ||
        ref.watch(
          imageWorkflowControllerProvider.select((s) => s.isToolRunning),
        ) ||
        ref.watch(
          kritaBridgeNotifierProvider.select((s) => s.isBridgeGenerating),
        );

    final data = ExploreViewData(
      now: DateTime.now(),
      loading: list.isLoading && !list.hasValue,
      runs: _cachedSummaries,
      run: _cachedRunView,
      variables: styleExploreVariables(
        ref.watch(
          pillWorkspaceProvider(PillScopes.main).select((s) => s.document),
        ),
        library,
        missingLabel: context.l10n.blocks_missing,
      ),
      generate: styleExploreGenerate(
        cost: ref.watch(estimatedCostForBatchSizeProvider(1)),
        balance: ref.watch(anlasBalanceProvider),
        generation: ImageGenerationState(
          status: genSnap.status,
          currentImage: genSnap.currentImage,
          totalImages: genSnap.totalImages,
        ),
        runner: runner,
        capture: capture,
        activeRunId: runId,
        otherBusy: otherBusy,
      ),
      cardSize: ref.watch(styleExploreCardSizeProvider),
      inspectorOpen: layoutSnap.inspectorVisible ?? true,
      editorWidth: layoutSnap.editorWidth,
      blockFolders: styleExploreBlockFolders(
        library,
        context.l10n.legacy.promptBlockLibrary_title,
      ),
      undo: undo == null
          ? null
          : ExploreUndo(id: undo.id, count: undo.candidateIds.length),
      fullscreen: window.fullscreen,
    );
    final actions = ExploreActions(
      onOpenRun: (id) {
        ref.read(exploreRunSelectionEpochProvider.notifier).state++;
        ref.read(exploreActiveRunIdProvider.notifier).state = id;
      },
      onNewRun: () {
        ref.read(exploreRunSelectionEpochProvider.notifier).state++;
        ref.read(exploreActiveRunIdProvider.notifier).state = null;
      },
      onRenameRun: (id, name) => unawaited(
        _run(() async {
          await backend.notifier.rename(id, name);
        }),
      ),
      onDeleteRun: (id) => unawaited(_run(() => backend.deleteRun(id))),
      onGenerate: () => unawaited(_run(() => _generate(runId))),
      onStop: () => unawaited(
        _run(
          () => backend.stop(
            runId,
            runnerOwnerId: runner.ownerId,
            captureSessionId: capture.sessionId,
          ),
        ),
      ),
      onPause: () {
        final latest = ref.read(exploreRunRunnerProvider);
        if (latest.runId == runId &&
            latest.isRunning &&
            latest.ownerId == runner.ownerId) {
          ref.read(exploreRunRunnerProvider.notifier).pause();
        }
      },
      onResume: () => withRun((id) => _retry(id, resume: true)),
      onRetryFailed: () => withRun(_retry),
      onSetFavorite: (keys, value) =>
          withRun((id) => backend.setFavorite(id, keys, value)),
      onAssignGroup: (keys, group) => withRun((id) async {
        if (keys.isNotEmpty) {
          await backend.notifier.assignCandidatesFolder(
            id,
            keys.toSet().toList(),
            group,
          );
        }
      }),
      onCreateGroup: (name, keys) =>
          withRun((id) => backend.createGroup(id, name, keys)),
      onRenameGroup: (group, name) => withRun((id) async {
        await backend.notifier.renameFolder(id, group, name);
      }),
      onDeleteGroup: (group) => withRun((id) async {
        await backend.notifier.deleteFolder(id, group);
      }),
      onDeleteCandidates: (keys) =>
          withRun((id) => backend.deleteCandidates(id, keys)),
      onUndoDelete: () {
        if (undo != null) {
          unawaited(
            _run(() => backend.notifier.undoCandidateDeletion(undo.id)),
          );
        }
      },
      onDismissUndo: () {
        if (undo != null) {
          unawaited(
            _run(() => backend.notifier.dismissCandidateDeletion(undo.id)),
          );
        }
      },
      onCopyArtists: (keys) => withRun((id) async {
        final run = await backend.run(id);
        await Clipboard.setData(
          ClipboardData(
            text: exploreMergedArtistAtoms([
              for (final key in keys)
                if (run.candidateById(key) case final candidate?) candidate,
            ]).join(', '),
          ),
        );
      }),
      onApplyToEditor: (key) => withRun((id) => _apply(id, key)),
      onSaveBlock: (draft) => unawaited(
        _run(() async {
          await backend.saveBlock(draft);
          if (context.mounted) {
            AppToast.success(
              context,
              context.l10n.legacy.styleExplore_adoptBlockSaved(draft.title),
            );
          }
        }),
      ),
      onStartEvolution: (plan) => withRun((id) async {
        final line = await backend.startEvolution(id, plan);
        if (plan.generate != null && mounted) {
          await _children(id, line, mode: plan.mode);
        }
      }),
      onBreed: (line, keys, retainedParentIds) => withRun(
        (id) =>
            backend.breed(id, line, keys, retainedParentIds: retainedParentIds),
      ),
      onPromoteToCurrentGen: (line, keys, parentIds) => withRun(
        (id) =>
            backend.promoteToCurrentGen(id, line, keys, parentIds: parentIds),
      ),
      onGenerateChildren: (line, mode, {generationId}) => withRun(
        (id) =>
            _children(id, line, mode: mode, generationId: generationId),
      ),
      onRemoveParent: (line, parentId) =>
          withRun((id) => backend.removeParent(id, line, parentId)),
      onAddCustomParent: (line, text) =>
          withRun((id) => backend.addCustomParent(id, line, text)),
      onUndoGeneration: (line) =>
          withRun((id) => backend.undoGeneration(id, line)),
      onSetGeneState: (line, geneKey, state, {generationId}) => withRun(
        (id) => backend.setGeneState(
          id,
          line,
          geneKey,
          state,
          parentSetId: generationId,
        ),
      ),
      onRenameLine: (line, name) => withRun((id) async {
        await backend.notifier.renameFamily(id, line, name);
      }),
      onDeleteLine: (line) => withRun((id) => backend.deleteLine(id, line)),
      onOpenVariable: (index) =>
          unawaited(_run(() => openStyleExploreVariable(context, ref, index))),
      onToggleVariableEvolution: (index) => unawaited(
        _run(() => toggleStyleExploreVariableEvolution(context, ref, index)),
      ),
      onOpenBlockLibrary: () => unawaited(
        _run(
          () => ref
              .read(layoutStateNotifierProvider.notifier)
              .setBlockLibraryPanelExpanded(true),
        ),
      ),
      onCardSizeChanged: (value) =>
          unawaited(_run(() => backend.setCardSize(value))),
      onInspectorChanged: (value) => unawaited(
        _run(
          () => ref
              .read(layoutStateNotifierProvider.notifier)
              .setStyleExploreInspectorVisible(value),
        ),
      ),
      onEditorWidthChanged: (value) => unawaited(
        _run(
          () => ref
              .read(layoutStateNotifierProvider.notifier)
              .setStyleExploreEditorWidth(value),
        ),
      ),
      onFullscreenChanged: (value) => unawaited(_run(() => _fullscreen(value))),
      onCaptionOverStage: (value) {
        if (mounted && identical(_windowOwner.state, _owner)) {
          final latest = _windowState.state;
          _windowState.state = (
            fullscreen: latest.fullscreen,
            captionOverStage: value && !latest.fullscreen,
          );
        }
      },
    );
    return Material(
      type: MaterialType.transparency,
      child: WindowChromePage(
        captionHeight: agentExpanded ? null : 61,
        hideCaptions: window.fullscreen,
        captionTheme: window.captionOverStage && !agentExpanded
            ? Theme.of(context).copyWith(
                colorScheme: Theme.of(context).colorScheme.copyWith(
                  brightness: Brightness.dark,
                  surface: const Color(0xff0b0b0b),
                  onSurface: Colors.white,
                ),
              )
            : null,
        child: NaiAgentGenerationHost(
          minimumPageWidth:
              StyleExplorePage.minEditor + StyleExplorePage.minStage,
          child: StyleExplorePage(
            data: data,
            actions: actions,
            dock: layoutSnap.dockExpanded
                ? BlocksDockWiring(
                    onInsertWithMode: (id, mode) async {
                      await insertStyleExploreBlock(
                        context,
                        ref,
                        id,
                        asText: mode == BlockInsertMode.text,
                      );
                    },
                  )
                : null,
            editor:
                widget.editor ??
                (context, parts) => StyleExploreEditorWiring(
                  parts: parts,
                  controller: _generation,
                  onBatchEvent: _batch,
                  canGenerate: () => _manualGuard?.call() ?? false,
                ),
          ),
        ),
      ),
    );
  }
}
