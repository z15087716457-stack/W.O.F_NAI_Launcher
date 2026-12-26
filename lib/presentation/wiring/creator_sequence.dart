part of 'generation_backend.dart';

/// Capture the same resolved request as the main button, but keep the prompt,
/// characters, references and settings fixed across all single-image calls.
extension CreatorGeneration on GenerationBackend {
  bool get hasActiveSeries => _series != null;

  int singleQuote() {
    return generationRequestCost(
      ref.read(generationRequestParamsProvider).copyWith(nSamples: 1),
      ref.read(imageWorkflowControllerProvider),
      ref.read(subscriptionNotifierProvider).subscription,
      1,
    );
  }

  Future<CreatorSession?> openSeries({
    required CreatorPlan plan,
    required int unitCost,
    required Future<bool> Function(int) confirm,
    required bool Function() alive,
  }) async {
    final l = currentL10n;
    if (!plan.valid || !alive() || _disposed) return null;
    if (_series != null || _launching || busy || _styleBusy) {
      throw StateError(l.kritaBridge_busyGenerating);
    }
    while (_queue != null) {
      await _queue!;
      if (!alive() || _disposed) return null;
      if (_series != null || _launching || busy || _styleBusy) {
        throw StateError(l.kritaBridge_busyGenerating);
      }
    }
    _syncPendingPills();
    final request = ref.read(generationRequestParamsProvider);
    final workflow = ref.read(imageWorkflowControllerProvider);
    final endpoint = ref.read(naiApiEndpointServiceProvider).current;
    final account = captureAccount();
    if (!ref.read(authNotifierProvider).isAuthenticated) {
      throw StateError(l.onlineGallery_pleaseLogin);
    }
    if (request.prompt.trim().isEmpty) {
      throw StateError(l.generation_pleaseInputPrompt);
    }
    if (workflow.mode != ImageWorkflowMode.base) {
      throw StateError(l.creatorBaseOnly);
    }
    if (ref.read(generationEncodingReferencesProvider).isNotEmpty) {
      throw StateError(l.kritaBridge_busyGenerating);
    }
    final version = ref.read(bridgeDraftVersionProvider);
    final revision = _intentRevision;
    final encoding = _encodingRevision;
    bool valid() =>
        alive() &&
        account() &&
        !busy &&
        !_styleBusy &&
        revision == _intentRevision &&
        encoding == _encodingRevision &&
        version == ref.read(bridgeDraftVersionProvider) &&
        request == ref.read(generationRequestParamsProvider) &&
        endpoint == ref.read(naiApiEndpointServiceProvider).current &&
        singleQuote() == unitCost;
    _launching = true;
    try {
      final params = ref
          .read(imageGenerationNotifierProvider.notifier)
          .preparePromptParams(
            request.copyWith(
              nSamples: 1,
              seed: -1,
              sourceImage: request.sourceImage == null
                  ? null
                  : Uint8List.fromList(request.sourceImage!),
              maskImage: request.maskImage == null
                  ? null
                  : Uint8List.fromList(request.maskImage!),
            ),
          );
      final cost = generationRequestCost(
        params,
        workflow,
        ref.read(subscriptionNotifierProvider).subscription,
        1,
      );
      if (cost < 0 || cost == AnlasCalculator.invalidCost || cost != unitCost) {
        throw StateError(l.generation_requestCostInvalid);
      }
      final budget = generationRequestCost(
        params,
        workflow,
        ref.read(subscriptionNotifierProvider).subscription,
        1,
        batchCountOverride: plan.count,
      );
      if (budget < 0 || budget == AnlasCalculator.invalidCost) {
        throw StateError(l.generation_requestCostInvalid);
      }
      if (!await confirm(budget)) return null;
      if (!valid()) return null;
      await ref.read(generationPlatformProvider).backupDraft(_snapshot());
      if (!valid()) return null;
      return _series = _CreatorSession(
        this,
        params,
        workflow,
        cost,
        budget,
        plan.count,
        () =>
            account() &&
            ref.read(naiApiEndpointServiceProvider).current == endpoint &&
            ref.read(authNotifierProvider).isAuthenticated,
      );
    } finally {
      _launching = false;
    }
  }
}

class _CreatorSession implements CreatorSession {
  _CreatorSession(
    this.backend,
    this.snapshot,
    this.workflow,
    this.limit,
    this._remainingBudget,
    this._remainingRequests,
    this.valid,
  ) : lastRun = backend.ref
          .read(imageGenerationNotifierProvider)
          .generationRunId;
  final GenerationBackend backend;
  ImageParams snapshot;
  final ImageWorkflowState workflow;
  final int limit;
  final bool Function() valid;
  int? lastRun;
  int? _owned;
  int? _previousBalance, _previousCost;
  int _remainingBudget;
  int _remainingRequests;
  CreatorFrame? _pendingSave;
  String? _terminalError;

  Future<void> _savePending() async {
    final frame = _pendingSave!;
    final saved = await backend.ref
        .read(imageGenerationNotifierProvider.notifier)
        .saveCreatorFrame(frame);
    if (saved.filePath == null) {
      // Preserve the first attempt's metadata and seed across local retries.
      // Closing the sequence during I/O must not resurrect its pending save.
      if (_pendingSave != null) {
        _pendingSave = (image: saved, params: frame.params);
      }
      throw CreatorSaveFailure(currentL10n.creatorSaveFailed);
    }
    _pendingSave = null;
    if (_terminalError != null) throw StateError(_terminalError!);
  }

  @override
  Future<void> next(bool Function() active) async {
    final ref = backend.ref;
    final l = currentL10n;
    void check() {
      if (!active()) throw const CreatorPausedBeforeSend();
      if (backend._series != this ||
          !valid() ||
          ref.read(imageGenerationNotifierProvider).generationRunId !=
              lastRun ||
          ref.read(imageWorkflowControllerProvider).mode !=
              ImageWorkflowMode.base) {
        throw StateError(l.bridge_conflict);
      }
      if (backend.busy ||
          backend._styleBusy ||
          ref.read(generationEncodingReferencesProvider).isNotEmpty) {
        throw StateError(l.kritaBridge_busyGenerating);
      }
    }

    check();
    // A save retry is local, even when the account has no remaining credit.
    if (_pendingSave != null) return _savePending();
    if (_terminalError != null) throw StateError(_terminalError!);
    if (_remainingRequests == 0) throw StateError(l.creatorCheckBilling);
    final ok = await ref
        .read(subscriptionNotifierProvider.notifier)
        .refreshBalance();
    check();
    final sub = ref.read(subscriptionNotifierProvider);
    final balance = sub.balance;
    final cost = generationRequestCost(snapshot, workflow, sub.subscription, 1);
    if (!ok ||
        balance == null ||
        cost < 0 ||
        cost == AnlasCalculator.invalidCost ||
        cost > limit ||
        cost > _remainingBudget ||
        (_previousBalance != null &&
            _previousBalance! - balance > _previousCost!)) {
      throw StateError(l.creatorCheckBilling);
    }
    if (balance < cost) throw StateError(l.gen_insufficient);
    _previousBalance = balance;
    _previousCost = cost;
    final notifier = ref.read(imageGenerationNotifierProvider.notifier);
    // Count even an ambiguous failure against the authorized request limit.
    _remainingRequests--;
    _remainingBudget -= cost;
    final result = notifier.generateCreatorFrame(snapshot);
    // The main notifier allocates its run synchronously, before its first await.
    final run = ref.read(imageGenerationNotifierProvider).generationRunId;
    if (run != lastRun) _owned = run;
    lastRun = run;
    try {
      final frame = await result;
      if (backend._series != this || !valid()) {
        throw StateError(l.bridge_conflict);
      }
      final current = ref.read(imageGenerationNotifierProvider);
      if (frame == null || current.generationRunId != run) {
        throw StateError(current.errorMessage ?? l.creatorInterrupted);
      }
      snapshot = snapshot.copyWith(
        vibeReferencesV4: frame.params.vibeReferencesV4,
      );
      if (current.status == GenerationStatus.error) {
        _terminalError = current.errorMessage ?? l.creatorInterrupted;
      }
      _pendingSave = frame;
      await _savePending();
    } finally {
      _owned = null;
    }
  }

  @override
  void close() {
    if (backend._series != this) return;
    backend._series = null;
    _pendingSave = null;
    if (backend._disposed || _owned == null) return;
    final state = backend.ref.read(imageGenerationNotifierProvider);
    if (state.isGenerating && state.generationRunId == _owned) {
      backend.ref.read(imageGenerationNotifierProvider.notifier).cancel();
    }
  }
}
