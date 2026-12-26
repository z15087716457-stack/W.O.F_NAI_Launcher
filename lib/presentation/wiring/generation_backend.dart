import 'dart:async';
import 'dart:typed_data';
import '../../core/network/nai_api_endpoint_service.dart';
import '../../data/models/image/image_params.dart';
import '../ui/gen/creator_sequence_controller.dart';
import '../../core/storage/generation_draft_backup.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:nai_launcher/core/utils/app_support_directory.dart';

import '../../core/services/anlas_calculator.dart';
import '../../core/utils/localization_extension.dart';
import '../../data/models/prompt_block/pill_document.dart';
import '../../data/providers/auth_provider.dart';
import '../providers/character_prompt_provider.dart';
import '../providers/cost_estimate_provider.dart';
import '../providers/subscription_provider.dart';
import '../providers/generation/image_workflow_controller.dart';
import '../providers/generation/local_upscale_provider.dart';
import '../providers/image_generation_provider.dart';
import '../providers/krita/bridge_draft_snapshot.dart';
import '../providers/krita/krita_bridge_notifier.dart';
import '../providers/pill_roll_coordinator.dart';
import '../providers/pill_workspace_provider.dart';
import '../providers/prompt_block_library_provider.dart';
import '../ui/gen/gen_contract.dart';
import '../../core/utils/pill_document_editor.dart';

part 'creator_sequence.dart';

final generationPlatformProvider = Provider<GenerationPlatform>(
  (ref) => const GenerationPlatform(),
);
final generationBackendProvider = Provider<GenerationBackend>(
  GenerationBackend.new,
);
final generationNegativeTabProvider = StateProvider<bool>((ref) => false);
final generationEncodingReferencesProvider = StateProvider<Set<String>>(
  (ref) => const {},
);

class GenerationPlatform {
  const GenerationPlatform();

  Future<void> backupDraft(Map<String, dynamic> snapshot) async {
    final root = await getApplicationSupportDirectory();
    final directoryPath = p.join(
      root.path,
      GenerationDraftBackup.directoryName,
    );
    await writeDraftBackupInBackground(directoryPath, snapshot);
  }
}

class GenerationPromptUndo {
  const GenerationPromptUndo({
    required this.scope,
    required this.before,
    required this.after,
    required this.ticket,
    required this.accountRevision,
    this.characterId,
    required this.negative,
  });
  final String scope;
  final PillDocument before;
  final PillDocument after;
  final int ticket;
  final int accountRevision;
  final String? characterId;
  final bool negative;
}

class GenerationBackend {
  GenerationBackend(this.ref) {
    ref.onDispose(() => _disposed = true);
    ref.listen(imagesPerRequestProvider, (_, _) => _intentRevision++);
    ref.listen(generationImg2ImgEnabledProvider, (_, _) => _intentRevision++);
    ref.listen(imageWorkflowControllerProvider, (_, _) => _intentRevision++);
    ref.listen(
      generationEncodingReferencesProvider,
      (_, _) => _encodingRevision++,
    );
    ref.listen(
      authNotifierProvider.select((state) => (state.accountId, state.status)),
      (_, _) {
        _intentRevision++;
        _accountRevision++;
        if (ref.read(authNotifierProvider).generationRequestRejected) return;
        if (ref.read(imageGenerationNotifierProvider).isGenerating) {
          ref.read(imageGenerationNotifierProvider.notifier).cancel();
        }
        if (_styleBusy) ref.read(styleGenerationProvider.notifier).cancel();
      },
    );
    ref.listen(
      imageGenerationNotifierProvider.select(
        (state) => (state.generationRunId, state.status),
      ),
      (_, _) => _intentRevision++,
    );
  }
  final Ref ref;
  Future<void>? _queue;
  bool _writing = false;
  bool _launching = false;
  _CreatorSession? _series;
  bool _disposed = false;
  int _intentRevision = 0;
  int _encodingRevision = 0;
  int _accountRevision = 0;
  int _nextPromptTicket = 0;
  final _promptTickets = <String, int>{};

  bool get _styleBusy =>
      ref.exists(styleGenerationProvider) &&
      ref.read(styleGenerationProvider).isGenerating;

  bool get busy =>
      _disposed ||
      ref.read(imageGenerationNotifierProvider).isGenerating ||
      ref.read(imageWorkflowControllerProvider).isToolRunning ||
      (ref.exists(kritaBridgeNotifierProvider) &&
          ref.read(kritaBridgeNotifierProvider).isBridgeGenerating) ||
      (ref.exists(localUpscaleTaskProvider) &&
          ref.read(localUpscaleTaskProvider).running);

  /// Reserve the shared submit gate while a cloud cost dialog or draft
  /// backup is outstanding, including submissions from other workspace routes.
  Future<void> submitUpscale({
    required bool Function() valid,
    required Future<bool> Function() confirm,
    required void Function() start,
  }) async {
    if (_disposed ||
        _launching ||
        _series != null ||
        busy ||
        _styleBusy ||
        !valid()) {
      return;
    }
    final endpoint = ref.read(naiApiEndpointServiceProvider).current;
    _launching = true;
    try {
      final write = captureDraft(
        alive: () =>
            valid() &&
            endpoint == ref.read(naiApiEndpointServiceProvider).current,
      );
      if (!await confirm() || _disposed || !valid() || _styleBusy) return;
      await write(start);
    } finally {
      _launching = false;
    }
  }

  Future<void> mutate(
    void Function() write, {
    bool Function()? alive,
    bool nextRequest = false,
  }) {
    final operation = (_queue ?? Future<void>.value()).then(
      (_) => captureDraft(alive: alive, nextRequest: nextRequest)(write),
    );
    final tail = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _queue = tail;
    unawaited(
      tail.then((_) {
        if (identical(_queue, tail)) _queue = null;
      }),
    );
    return operation;
  }

  Future<void> Function(void Function()) captureDraft({
    bool Function()? alive,
    bool nextRequest = false,
  }) {
    if (_disposed) throw StateError(currentL10n.bridge_conflict);
    final intent = _intentRevision;
    final count = ref.read(imagesPerRequestProvider);
    final account = _accountRevision;
    final params = ref.read(generationParamsNotifierProvider);
    final version = ref.read(bridgeDraftVersionProvider);
    final workflow = ref.read(imageWorkflowControllerProvider);
    final auth = ref.read(authNotifierProvider);
    void check() {
      if (_disposed ||
          alive?.call() == false ||
          (!nextRequest && intent != _intentRevision) ||
          count != ref.read(imagesPerRequestProvider) ||
          account != _accountRevision ||
          params != ref.read(generationParamsNotifierProvider) ||
          version != ref.read(bridgeDraftVersionProvider) ||
          !identical(workflow, ref.read(imageWorkflowControllerProvider)) ||
          auth.accountId != ref.read(authNotifierProvider).accountId ||
          auth.status != ref.read(authNotifierProvider).status) {
        throw StateError(currentL10n.bridge_conflict);
      }
      // Prompts and generation settings edit the next request. Operations on
      // active resources still need an idle worker.
      if (!nextRequest && busy) {
        throw StateError(currentL10n.kritaBridge_busyGenerating);
      }
    }

    check();
    final snapshot = _snapshot();
    return (write) async {
      if (_writing) throw StateError(currentL10n.bridge_conflict);
      _writing = true;
      try {
        check();
        await ref.read(generationPlatformProvider).backupDraft(snapshot);
        check();
        write();
      } finally {
        _writing = false;
      }
    };
  }

  bool Function() captureAccount() {
    final revision = _accountRevision;
    return () => !_disposed && revision == _accountRevision;
  }

  /// Drains queued draft edits and pushes all active or persisted pill lane
  /// projections synchronously into generation/character state so backup,
  /// quote and outbound request observe the same latest snapshot.
  void _syncPendingPills() {
    if (_disposed) return;

    final coordinator = ref.read(pillRollCoordinatorProvider);
    final params = ref.read(generationParamsNotifierProvider);
    final characters = ref.read(characterPromptNotifierProvider).characters;

    String? projectionFor(String scope) {
      final provider = pillWorkspaceProvider(scope);
      if (ref.exists(provider)) {
        if (ref.read(provider.notifier).hasUnresolvedLibraryBlocks) {
          return null;
        }
        return ref.read(provider).projection;
      }
      final stored = ref.read(pillWorkspaceStorageProvider).tryLoadSync(scope);
      if (stored == null) return null;
      final library = stored.instances.isEmpty
          ? null
          : ref.read(promptBlockLibraryNotifierProvider).valueOrNull;
      if (stored.instances.values.any(
            (instance) =>
                instance.enabled &&
                !instance.temporary &&
                instance.translation == null &&
                !(instance.settings.hasRoll && instance.currentRoll != null),
          ) &&
          library == null) {
        return null;
      }
      return PillDocumentEditor.project(stored, (instance) {
        if (instance.temporary) return instance.tempProjection;
        if (instance.translation case final translation?) {
          return translation.source;
        }
        if (instance.settings.hasRoll) return instance.currentRoll;
        final block = library?.blockById(instance.blockId);
        return instance.useNegativeContent
            ? block?.negativeContent
            : block?.content;
      });
    }

    final mainProjection = projectionFor(PillScopes.main);
    if (mainProjection != null && mainProjection != params.prompt) {
      coordinator.syncLaneProjection(
        PillScopes.main,
        mainProjection,
        immediate: true,
      );
    }
    final negativeProjection = projectionFor(PillScopes.negative);
    if (negativeProjection != null &&
        negativeProjection != params.negativePrompt) {
      coordinator.syncLaneProjection(
        PillScopes.negative,
        negativeProjection,
        immediate: true,
      );
    }
    for (final character in characters) {
      final posScope = PillScopes.charPos(character.id);
      final posProjection = projectionFor(posScope);
      if (posProjection != null && posProjection != character.prompt) {
        coordinator.syncLaneProjection(
          posScope,
          posProjection,
          immediate: true,
        );
      }
      final negScope = PillScopes.charNeg(character.id);
      final negProjection = projectionFor(negScope);
      if (negProjection != null && negProjection != character.negativePrompt) {
        coordinator.syncLaneProjection(
          negScope,
          negProjection,
          immediate: true,
        );
      }
    }
  }

  Future<void> generate({
    required Future<bool> Function(int cost) confirm,
    bool Function()? alive,
    void Function()? onStarted,
  }) async {
    if (_series != null ||
        _launching ||
        _styleBusy ||
        ref.read(generationEncodingReferencesProvider).isNotEmpty ||
        busy ||
        alive?.call() == false) {
      return;
    }
    _launching = true;
    try {
      while (_queue != null) {
        await _queue!;
        if (_disposed || alive?.call() == false) return;
      }
      _syncPendingPills();
      if (_disposed ||
          _series != null ||
          _styleBusy ||
          ref.read(generationEncodingReferencesProvider).isNotEmpty ||
          busy ||
          alive?.call() == false) {
        return;
      }
      final request = ref.read(generationRequestParamsProvider);
      if (request.prompt.trim().isEmpty) return;
      final version = ref.read(bridgeDraftVersionProvider);
      final workflow = ref.read(imageWorkflowControllerProvider);
      final tools = ref.read(imageWorkflowControllerProvider.notifier);
      final enhanceToken = tools.captureTemporaryEnhanceToken();
      final auth = ref.read(authNotifierProvider);
      final requested = ref.read(imagesPerRequestProvider);
      final count = AnlasCalculator.batchSizeFor(request, requested);
      int quote() => generationRequestCost(
        request,
        workflow,
        ref.read(subscriptionNotifierProvider).subscription,
        count,
      );
      final cost = quote();
      final endpoint = ref.read(naiApiEndpointServiceProvider).current;
      final intent = _intentRevision;
      final encodingRevision = _encodingRevision;
      bool validState() =>
          !_disposed &&
          alive?.call() != false &&
          endpoint == ref.read(naiApiEndpointServiceProvider).current &&
          encodingRevision == _encodingRevision &&
          ref.read(generationEncodingReferencesProvider).isEmpty &&
          intent == _intentRevision &&
          !busy &&
          !_styleBusy &&
          request == ref.read(generationRequestParamsProvider) &&
          version == ref.read(bridgeDraftVersionProvider) &&
          identical(workflow, ref.read(imageWorkflowControllerProvider)) &&
          auth.accountId == ref.read(authNotifierProvider).accountId &&
          auth.status == ref.read(authNotifierProvider).status &&
          requested == ref.read(imagesPerRequestProvider) &&
          cost == quote();
      if (!await confirm(cost) ||
          cost == AnlasCalculator.invalidCost ||
          !validState()) {
        return;
      }
      await ref.read(generationPlatformProvider).backupDraft(_snapshot());
      if (!validState()) return;
      // Admission has frozen both pixels and tool settings. Only detach
      // the canvas session that supplied this request, never a later tool.
      if (enhanceToken != null) tools.releaseTemporaryEnhance(enhanceToken);
      onStarted?.call();
      await ref
          .read(imageGenerationNotifierProvider.notifier)
          .generate(
            request,
            imagesPerRequestOverride: count,
            workflowOverride: workflow,
          );
    } finally {
      _launching = false;
    }
  }

  Future<void> retry({
    required Future<bool> Function(int cost) confirm,
    bool Function()? alive,
  }) async {
    if (_series != null ||
        _launching ||
        _styleBusy ||
        busy ||
        alive?.call() == false ||
        ref.read(generationEncodingReferencesProvider).isNotEmpty) {
      return;
    }
    final notifier = ref.read(imageGenerationNotifierProvider.notifier);
    final request = notifier.lastRequest;
    if (request == null ||
        request.accountId != ref.read(authNotifierProvider).accountId ||
        ref.read(imageGenerationNotifierProvider).status !=
            GenerationStatus.error) {
      return;
    }
    final account = _accountRevision;
    final intent = _intentRevision;
    final encoding = _encodingRevision;
    final params = ref.read(generationParamsNotifierProvider);
    final version = ref.read(bridgeDraftVersionProvider);
    int cost() => generationRequestCost(
      request.params,
      request.workflow,
      ref.read(subscriptionNotifierProvider).subscription,
      request.count,
    );
    final quoted = cost();
    final endpoint = ref.read(naiApiEndpointServiceProvider).current;
    bool validState() =>
        !_disposed &&
        alive?.call() != false &&
        !busy &&
        !_styleBusy &&
        account == _accountRevision &&
        endpoint == ref.read(naiApiEndpointServiceProvider).current &&
        intent == _intentRevision &&
        encoding == _encodingRevision &&
        params == ref.read(generationParamsNotifierProvider) &&
        version == ref.read(bridgeDraftVersionProvider) &&
        identical(notifier.lastRequest, request) &&
        quoted == cost();
    _launching = true;
    try {
      if (!await confirm(quoted) ||
          quoted == AnlasCalculator.invalidCost ||
          !validState()) {
        return;
      }
      final write = captureDraft();
      await write(() {});
      if (validState()) await notifier.retry(request);
    } finally {
      _launching = false;
    }
  }

  Future<GenerationPromptUndo?> clearPrompt(
    GenEditorTarget target, {
    bool Function()? alive,
  }) async {
    final characters = ref.read(characterPromptNotifierProvider).characters;
    final index = target.character;
    if (index != null && (index < 0 || index >= characters.length)) return null;
    final character = index == null ? null : characters[index];
    final scope = character == null
        ? target.negative
              ? PillScopes.negative
              : PillScopes.main
        : target.negative
        ? PillScopes.charNeg(character.id)
        : PillScopes.charPos(character.id);
    final raw = character == null
        ? target.negative
              ? ref.read(generationParamsNotifierProvider).negativePrompt
              : ref.read(generationParamsNotifierProvider).prompt
        : target.negative
        ? character.negativePrompt
        : character.prompt;
    final before = _document(scope, raw);
    if (before.text.isEmpty &&
        before.instances.isEmpty &&
        before.sections.isEmpty &&
        raw.isEmpty) {
      return null;
    }
    final write = captureDraft(alive: alive, nextRequest: true);
    late GenerationPromptUndo undo;
    await write(() {
      final accountRevision = _accountRevision;
      _writePrompt(scope, character?.id, target.negative, PillDocument.empty());
      final ticket = ++_nextPromptTicket;
      _promptTickets[scope] = ticket;
      undo = GenerationPromptUndo(
        scope: scope,
        before: before,
        after: ref.read(pillWorkspaceProvider(scope)).document,
        ticket: ticket,
        accountRevision: accountRevision,
        characterId: character?.id,
        negative: target.negative,
      );
    });
    return undo;
  }

  Future<void> undoPrompt(
    GenerationPromptUndo undo, {
    bool Function()? alive,
  }) async {
    void check() {
      if (_disposed ||
          _accountRevision != undo.accountRevision ||
          _promptTickets[undo.scope] != undo.ticket ||
          !identical(_document(undo.scope, ''), undo.after)) {
        throw StateError(currentL10n.bridge_conflict);
      }
      final character = undo.characterId == null
          ? null
          : ref
                .read(characterPromptNotifierProvider)
                .findCharacterById(undo.characterId!);
      final raw = undo.characterId == null
          ? undo.negative
                ? ref.read(generationParamsNotifierProvider).negativePrompt
                : ref.read(generationParamsNotifierProvider).prompt
          : undo.negative
          ? character?.negativePrompt
          : character?.prompt;
      if (raw != '') throw StateError(currentL10n.bridge_conflict);
    }

    check();
    await captureDraft(alive: alive, nextRequest: true)(() {
      check();
      _writePrompt(undo.scope, undo.characterId, undo.negative, undo.before);
      _promptTickets[undo.scope] = ++_nextPromptTicket;
    });
  }

  PillDocument _document(String scope, String fallback) =>
      ref.exists(pillWorkspaceProvider(scope))
      ? ref.read(pillWorkspaceProvider(scope)).document
      : ref.read(pillWorkspaceStorageProvider).tryLoadSync(scope) ??
            PillDocument(text: fallback, instances: const {});

  void _writePrompt(
    String scope,
    String? characterId,
    bool negative,
    PillDocument document,
  ) {
    if (characterId != null &&
        ref
                .read(characterPromptNotifierProvider)
                .findCharacterById(characterId) ==
            null) {
      throw StateError(currentL10n.bridge_conflict);
    }
    ref.read(pillWorkspaceProvider(scope).notifier).restoreDocument(document);
    final value = ref.read(pillWorkspaceProvider(scope)).projection;
    if (characterId == null) {
      final notifier = ref.read(generationParamsNotifierProvider.notifier);
      if (negative) {
        notifier.updateNegativePromptImmediately(value);
      } else {
        notifier.updatePromptImmediately(value);
      }
    } else {
      final character = ref
          .read(characterPromptNotifierProvider)
          .findCharacterById(characterId)!;
      ref
          .read(characterPromptNotifierProvider.notifier)
          .updateCharacter(
            negative
                ? character.copyWith(negativePrompt: value)
                : character.copyWith(prompt: value),
          );
    }
  }

  Map<String, dynamic> _snapshot() {
    final params = ref.read(generationParamsNotifierProvider);
    final workflow = ref.read(imageWorkflowControllerProvider);
    return {
      ...readBridgeDraft(ref).toJson(),
      'generation': params.toJson(),
      'imagesPerRequest': ref.read(imagesPerRequestProvider),
      'img2imgEnabled': ref.read(generationImg2ImgEnabledProvider),
      'sourceImage': params.sourceImage == null
          ? null
          : Uint8List.fromList(params.sourceImage!),
      'maskImage': params.maskImage == null
          ? null
          : Uint8List.fromList(params.maskImage!),
      'vibes': [
        for (final vibe in params.vibeReferencesV4)
          {
            ...vibe.toJson(),
            'rawImageData': vibe.rawImageData == null
                ? null
                : Uint8List.fromList(vibe.rawImageData!),
            'thumbnail': vibe.thumbnail == null
                ? null
                : Uint8List.fromList(vibe.thumbnail!),
          },
      ],
      'precise': [
        for (final reference in params.preciseReferences)
          {
            'image': Uint8List.fromList(reference.image),
            'type': reference.type.name,
            'strength': reference.strength,
            'fidelity': reference.fidelity,
            'enabled': reference.enabled,
          },
      ],
      'workflow': {
        'mode': workflow.mode.name,
        'sourceWidth': workflow.sourceWidth,
        'sourceHeight': workflow.sourceHeight,
        'sourceImageWidth': workflow.sourceImageWidth,
        'sourceImageHeight': workflow.sourceImageHeight,
        'baseWidth': workflow.baseWidth,
        'baseHeight': workflow.baseHeight,
        'baseStrength': workflow.baseStrength,
        'baseNoise': workflow.baseNoise,
        'isPanelExpanded': workflow.isPanelExpanded,
        'isOutpaint': workflow.isOutpaint,
        'temporaryEnhanceSource': workflow.temporaryEnhanceSource == null
            ? null
            : Uint8List.fromList(workflow.temporaryEnhanceSource!),
        'enhanceUsesGenerationSize': workflow.enhanceUsesGenerationSize,
        'enhance': {
          'magnitude': workflow.enhance.magnitude,
          'individualSettings': workflow.enhance.showIndividualSettings,
          'strength': workflow.enhance.strength,
          'noise': workflow.enhance.noise,
          'upscaleFactor': workflow.enhance.upscaleFactor,
          'maxUpscale': workflow.enhance.maxUpscale,
          'localUpscale': workflow.enhance.localUpscale,
        },
        'upscale': {
          'backend': workflow.upscale.backend.name,
          'localModel': workflow.upscale.localModel,
          'localScale': workflow.upscale.localScale,
          'localSeedvr2Model': workflow.upscale.localSeedvr2Model,
          'localSeedvr2Options': {
            for (final entry in workflow.upscale.localSeedvr2Options.entries)
              entry.key: entry.value.toJson(),
          },
          'comfyModule': workflow.upscale.comfyModule.name,
          'comfyScale': workflow.upscale.comfyScale,
          'comfyModel': workflow.upscale.comfyModel,
          'comfyRegularModel': workflow.upscale.comfyRegularModel,
          'comfySeedvr2Model': workflow.upscale.comfySeedvr2Model,
          'seedvr2VaeTileSize': workflow.upscale.seedvr2VaeTileSize,
          'seedvr2Tiled': workflow.upscale.seedvr2Tiled,
          'seedvr2TileSize': workflow.upscale.seedvr2TileSize,
          'seedvr2BlocksToSwap': workflow.upscale.seedvr2BlocksToSwap,
        },
      },
    };
  }
}
