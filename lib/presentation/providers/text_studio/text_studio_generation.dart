part of 'text_studio_provider.dart';

extension TextStudioGeneration on TextStudioController {
  /// 提交用户输入并流式调用文本模型生成下一段。
  Future<void> submitAndGenerate({
    String rawInput = '',
    String? attachmentId,
  }) => _submitTurn(rawInput, attachmentId);

  Future<void> _submitTurn(
    String rawInput,
    String? attachmentId, {
    _FailedTextRequest? retry,
  }) async {
    if (_current.generating) {
      stopGeneration();
      return;
    }
    syncStoryClock();
    final story = _current.activeStory;
    if (story == null) return;

    final trimmed = rawInput.trim();
    // A retry belongs to the original channel, not the current draft.
    final mode =
        retry?.inputMode ?? story.composerModeFor(_current.composerMode);
    final isThirdPartyOoc =
        story.isThirdPartyEngine && mode == TextComposerMode.ooc;

    // 第三方「幕后」为纯戏外双边沟通频道：空输入不发请求
    if (isThirdPartyOoc && trimmed.isEmpty) return;
    if (!isThirdPartyOoc && story.rp.closed) {
      _current = _current.copyWith(
        noticeMessage: '${currentL10n.rpwEnding} · ${story.rp.ending['name']}',
      );
      return;
    }

    // 若玩家正处于点击历史台词后的回看状态，发新消息前自动恢复最新舞台以免新演出叠在旧画面上
    if (!isThirdPartyOoc && _current.visualStageRewinding) {
      _syncVisualStageForActiveStory();
    }

    _beginWorldTurn(story);
    final stagedActions = isThirdPartyOoc
        ? const <TextInvokedActionRef>[]
        : retry?.invokedActions ??
              List<TextInvokedActionRef>.unmodifiable(
                _current.activeStagedDeckActions,
              );
    final discardedActions = isThirdPartyOoc
        ? const <TextDiscardedActionRef>[]
        : retry?.discardedActions ??
              List<TextDiscardedActionRef>.unmodifiable(
                _current.activePendingDeckDiscards,
              );
    final hasDeckActions =
        stagedActions.isNotEmpty || discardedActions.isNotEmpty;

    // 任意戏内新发言都会解除未回复连发计数、重置冷场计时、清理随输入作废的预约事件与未投掷检定
    if (!isThirdPartyOoc) {
      if (story.isThirdPartyEngine) {
        _idleElapsedSeconds = 0;
        _idleFiredSinceLastInput = false;
        final keptEvents = story.scheduledEvents
            .where((e) => !e.cancelOnUserInput)
            .toList(growable: false);
        if (story.proactiveBurstCount != 0 ||
            keptEvents.length != story.scheduledEvents.length ||
            story.pendingRollCheck != null) {
          _updateActiveStory(
            (s) => s.copyWith(
              proactiveBurstCount: 0,
              scheduledEvents: List.unmodifiable(keptEvents),
              clearPendingRollCheck: true,
            ),
          );
        }
        _syncProactiveTicker();
      } else if (story.pendingRollCheck != null) {
        _updateActiveStory((s) => s.copyWith(clearPendingRollCheck: true));
      }
      if (hasDeckActions && retry == null) {
        _clearComposerDeckTransient(story.id);
      }
    }

    String? steering;
    String userInputText = '';
    String? playerBlockId;
    TextComposerMode? inputMode;
    final latestBeforePlayer = _current.activeStory ?? story;
    final playerDeckSnapshot = _snapshotDeckForBlock(latestBeforePlayer);

    if (trimmed.isNotEmpty) {
      if (isThirdPartyOoc) {
        userInputText = trimmed;
        inputMode = TextComposerMode.ooc;
        final oocUserBlock = TextStoryBlock(
          id: 'blk_${_uuid.v4()}',
          source: TextBlockSource.oocUser,
          attachmentId: attachmentId,
          branches: [trimmed],
          createdAt: DateTime.now(),
        );
        playerBlockId = oocUserBlock.id;
        _updateActiveStory(
          (s) => s.copyWith(
            blocks: List.unmodifiable([...s.blocks, oocUserBlock]),
          ),
        );
      } else if (mode == TextComposerMode.ooc ||
          mode == TextComposerMode.instruct) {
        steering = trimmed;
      } else {
        inputMode = mode;
        final formatted = formatAdventurePlayerInput(
          mode,
          trimmed,
          isThirdParty: story.isThirdPartyEngine,
        );
        userInputText = formatted;
        final source = switch (mode) {
          TextComposerMode.doAction => TextBlockSource.doAction,
          TextComposerMode.sayAction => TextBlockSource.sayAction,
          _ => TextBlockSource.user,
        };
        final playerBlock = TextStoryBlock(
          id: 'blk_${_uuid.v4()}',
          source: source,
          branches: [formatted],
          attachmentId: attachmentId,
          invokedActions: stagedActions,
          discardedActions: discardedActions,
          deckSnapshotAfter: playerDeckSnapshot,
          createdAt: DateTime.now(),
        );
        playerBlockId = playerBlock.id;
        _updateActiveStory(
          (s) =>
              s.copyWith(blocks: List.unmodifiable([...s.blocks, playerBlock])),
        );
      }
    } else if (!isThirdPartyOoc && hasDeckActions) {
      // 挂载了交互盒出牌或 2A 丢弃胶囊时，允许玩家不打字直接发送本轮行动
      inputMode =
          mode == TextComposerMode.ooc || mode == TextComposerMode.instruct
          ? TextComposerMode.doAction
          : mode;
      final source = story.mode == TextStoryMode.adventure
          ? TextBlockSource.doAction
          : TextBlockSource.user;
      final playerBlock = TextStoryBlock(
        id: 'blk_${_uuid.v4()}',
        source: source,
        branches: const [''],
        invokedActions: stagedActions,
        discardedActions: discardedActions,
        deckSnapshotAfter: playerDeckSnapshot,
        createdAt: DateTime.now(),
      );
      playerBlockId = playerBlock.id;
      _updateActiveStory(
        (s) =>
            s.copyWith(blocks: List.unmodifiable([...s.blocks, playerBlock])),
      );
    }

    _lastFailedRequest = null;
    final targetSource = isThirdPartyOoc
        ? TextBlockSource.oocAi
        : TextBlockSource.ai;
    // 防卫性清理末尾残留的空白 AI 占位块，避免叠加多个空蓝框
    final latestBeforeAi = _current.activeStory;
    if (latestBeforeAi != null &&
        latestBeforeAi.blocks.isNotEmpty &&
        latestBeforeAi.blocks.last.source == targetSource &&
        latestBeforeAi.blocks.last.activeText.trim().isEmpty) {
      final reusable = latestBeforeAi.blocks.last;
      await _runStreamingIntoBlock(
        targetBlockId: reusable.id,
        branchIndex: reusable.branchIndex,
        steeringInstruction: steering,
        userInputText: userInputText,
        playerBlockId: playerBlockId,
        isOocChat: isThirdPartyOoc,
        inputMode: inputMode,
        invokedActions: stagedActions,
        discardedActions: discardedActions,
      );
      return;
    }

    final aiBlock = TextStoryBlock(
      id: 'blk_${_uuid.v4()}',
      source: targetSource,
      branches: const [''],
      createdAt: DateTime.now(),
    );
    _updateActiveStory(
      (s) => s.copyWith(blocks: List.unmodifiable([...s.blocks, aiBlock])),
    );

    await _runStreamingIntoBlock(
      targetBlockId: aiBlock.id,
      branchIndex: 0,
      steeringInstruction: steering,
      userInputText: userInputText,
      playerBlockId: playerBlockId,
      isOocChat: isThirdPartyOoc,
      inputMode: inputMode,
      invokedActions: stagedActions,
      discardedActions: discardedActions,
    );
  }

  /// 对最后一段 AI 续写或最近一次失败请求发起重试，保留旧分支且不重复插入玩家消息。
  Future<void> retryLastBlock() async {
    if (_current.generating) return;
    final story = _current.activeStory;
    if (story == null) return;

    final failed = _lastFailedRequest;
    if (failed != null && failed.storyId == story.id) {
      _lastFailedRequest = null;
      _current = _current.copyWith(clearGenerationError: true);
      if (failed.playerBlockId != null &&
          !story.blocks.any((b) => b.id == failed.playerBlockId)) {
        await _submitTurn(
          failed.userInputText,
          failed.attachmentId,
          retry: failed,
        );
        return;
      }
      if (!failed.hadPartialContent) {
        await _startFreshAiContinuation(
          steeringInstruction: failed.steeringInstruction,
          userInputText: failed.userInputText,
          playerBlockId: failed.playerBlockId,
          isOocChat: failed.isOocChat,
          inputMode: failed.inputMode,
          invokedActions: failed.invokedActions,
          discardedActions: failed.discardedActions,
          rollResultTrigger: failed.rollResultTrigger,
        );
        return;
      }
      if (story.blocks.isNotEmpty &&
          (story.blocks.last.source == TextBlockSource.ai ||
              story.blocks.last.source == TextBlockSource.oocAi)) {
        final last = story.blocks.last;
        final nextBranchIdx = last.branches.length;
        final updatedLast = last.copyWith(
          branches: List.unmodifiable([...last.branches, '']),
          branchIndex: nextBranchIdx,
        );
        final nextBlocks = [
          ...story.blocks.sublist(0, story.blocks.length - 1),
          updatedLast,
        ];
        _updateActiveStory(
          (s) => s.copyWith(blocks: List.unmodifiable(nextBlocks)),
        );
        if (!failed.isOocChat && _current.hasVisualStageAssetsFor(story)) {
          _turnBackdropUpdatedByToolStories.remove(story.id);
          _turnBgmClearedByToolStories.remove(story.id);
          final beforeSnap = story.blocks.length >= 2
              ? resolveStoryVisualSnapshot(
                  story,
                  upToBlockIndex: story.blocks.length - 2,
                )
              : TextStageVisualSnapshot.empty;
          _current = _current.copyWith(
            visualStageLive: beforeSnap,
            visualStageRewinding: false,
          );
        }
        await _runStreamingIntoBlock(
          targetBlockId: updatedLast.id,
          previousBranchIndex: last.branchIndex,
          branchIndex: nextBranchIdx,
          steeringInstruction: failed.steeringInstruction,
          excludeBlockId: updatedLast.id,
          isRetry: true,
          userInputText: failed.userInputText,
          playerBlockId: failed.playerBlockId,
          isOocChat: failed.isOocChat,
          inputMode: failed.inputMode,
          invokedActions: failed.invokedActions,
          discardedActions: failed.discardedActions,
          rollResultTrigger: failed.rollResultTrigger,
        );
        return;
      }
    }

    _current = _current.copyWith(clearGenerationError: true);
    if (story.blocks.isEmpty ||
        (story.blocks.last.source != TextBlockSource.ai &&
            story.blocks.last.source != TextBlockSource.oocAi)) {
      await _startFreshAiContinuation();
      return;
    }
    final last = story.blocks.last;
    _beginWorldTurn(story);
    final retryIsOoc = last.source == TextBlockSource.oocAi;
    if (!retryIsOoc && story.rp.data.isNotEmpty && last.activeText.isNotEmpty) {
      final prior = story.blocks.reversed
          .skip(1)
          .where((b) => story.timeline.frames.containsKey(TextWorldline.key(b)))
          .firstOrNull;
      final restored = prior == null
          ? null
          : story.timeline.restore(story, prior)?.story;
      if (restored != null) {
        _updateActiveStory(
          (s) => s.copyWith(
            rp: restored.rp,
            boardCards: restored.boardCards,
            actionDeck: restored.actionDeck,
            clearActionDeck: restored.actionDeck == null,
          ),
        );
      }
    }
    // 若最后一块本身为空占位块，直接复用而不追加第二条空分支
    if (last.activeText.trim().isEmpty) {
      await _runStreamingIntoBlock(
        targetBlockId: last.id,
        branchIndex: last.branchIndex,
        excludeBlockId: last.id,
        isRetry: true,
        isOocChat: retryIsOoc,
      );
      return;
    }
    final nextBranchIdx = last.branches.length;
    final updatedLast = last.copyWith(
      branches: List.unmodifiable([...last.branches, '']),
      branchIndex: nextBranchIdx,
    );
    final nextBlocks = [
      ...story.blocks.sublist(0, story.blocks.length - 1),
      updatedLast,
    ];
    _updateActiveStory(
      (s) => s.copyWith(blocks: List.unmodifiable(nextBlocks)),
    );
    if (!retryIsOoc && _current.hasVisualStageAssetsFor(story)) {
      _turnBackdropUpdatedByToolStories.remove(story.id);
      _turnBgmClearedByToolStories.remove(story.id);
      final beforeSnap = story.blocks.length >= 2
          ? resolveStoryVisualSnapshot(
              story,
              upToBlockIndex: story.blocks.length - 2,
            )
          : TextStageVisualSnapshot.empty;
      _current = _current.copyWith(
        visualStageLive: beforeSnap,
        visualStageRewinding: false,
      );
    }
    await _runStreamingIntoBlock(
      targetBlockId: updatedLast.id,
      previousBranchIndex: last.branchIndex,
      branchIndex: nextBranchIdx,
      excludeBlockId: updatedLast.id,
      isRetry: true,
      isOocChat: retryIsOoc,
    );
  }

  Future<void> _startFreshAiContinuation({
    String? steeringInstruction,
    String userInputText = '',
    String? playerBlockId,
    bool isOocChat = false,
    TextComposerMode? inputMode,
    List<TextInvokedActionRef> invokedActions = const [],
    List<TextDiscardedActionRef> discardedActions = const [],
    TextRollCheckResult? rollResultTrigger,
  }) async {
    final story = _current.activeStory;
    if (story == null) return;
    final targetSource = isOocChat ? TextBlockSource.oocAi : TextBlockSource.ai;
    if (story.blocks.isNotEmpty &&
        story.blocks.last.source == targetSource &&
        story.blocks.last.activeText.trim().isEmpty) {
      final reusable = story.blocks.last;
      await _runStreamingIntoBlock(
        targetBlockId: reusable.id,
        branchIndex: reusable.branchIndex,
        steeringInstruction: steeringInstruction,
        userInputText: userInputText,
        playerBlockId: playerBlockId,
        isOocChat: isOocChat,
        inputMode: inputMode,
        invokedActions: invokedActions,
        discardedActions: discardedActions,
        rollResultTrigger: rollResultTrigger,
      );
      return;
    }
    final aiBlock = TextStoryBlock(
      id: 'blk_${_uuid.v4()}',
      source: targetSource,
      branches: const [''],
      rollChecks: rollResultTrigger != null
          ? List.unmodifiable([rollResultTrigger])
          : const [],
      createdAt: DateTime.now(),
    );
    _updateActiveStory(
      (s) => s.copyWith(blocks: List.unmodifiable([...s.blocks, aiBlock])),
    );
    await _runStreamingIntoBlock(
      targetBlockId: aiBlock.id,
      branchIndex: 0,
      steeringInstruction: steeringInstruction,
      userInputText: userInputText,
      playerBlockId: playerBlockId,
      isOocChat: isOocChat,
      inputMode: inputMode,
      invokedActions: invokedActions,
      discardedActions: discardedActions,
      rollResultTrigger: rollResultTrigger,
    );
  }

  Future<void> _runStreamingIntoBlock({
    required String targetBlockId,
    required int branchIndex,
    int? previousBranchIndex,
    String? steeringInstruction,
    String? excludeBlockId,
    bool isRetry = false,
    String userInputText = '',
    String? playerBlockId,
    bool isOocChat = false,
    TextComposerMode? inputMode,
    List<TextInvokedActionRef> invokedActions = const [],
    List<TextDiscardedActionRef> discardedActions = const [],
    TextRollCheckResult? rollResultTrigger,
  }) async {
    final story = _current.activeStory;
    if (story == null) return;

    if (story.isThirdPartyEngine && _piBridge != null) {
      await _runPiTurnIntoBlock(
        story: story,
        targetBlockId: targetBlockId,
        branchIndex: branchIndex,
        previousBranchIndex: previousBranchIndex,
        steeringInstruction: steeringInstruction,
        isRetry: isRetry,
        userInputText: userInputText,
        playerBlockId: playerBlockId,
        isOocChat: isOocChat,
        inputMode: inputMode,
        invokedActions: invokedActions,
        discardedActions: discardedActions,
        rollResultTrigger: rollResultTrigger,
      );
      return;
    }

    final model = resolveModelOption(story);
    final contextStory = story.copyWith(
      blocks: story.blocks
          .where((b) => b.id != targetBlockId && b.id != excludeBlockId)
          .toList(growable: false),
    );
    final assembly = TextContextAssembly.assemble(
      story: contextStory,
      availableLorebooks: _current.lorebooks,
      contextBudget: model.contextLimit,
      steeringInstruction: steeringInstruction,
      persona: _current.resolvePersonaFor(story),
    );

    Future<
      ({
        String? apiKey,
        Map<String, String> headers,
        Map<String, dynamic> bodyOverrides,
      })
    >
    loadExternalConfig(TextModelOption target) async {
      if (target.isOfficialNai || target.providerId == null) {
        return (
          apiKey: null,
          headers: const <String, String>{},
          bodyOverrides: const <String, dynamic>{},
        );
      }
      final pid = target.providerId!;
      final apiKey = await _readExternalApiKey(pid);
      final providerHeaders =
          await _readExternalHeaders?.call(pid) ?? const <String, String>{};
      final overrides = await _readModelRequestOverrides?.call(
        pid,
        target.modelId,
      );
      final mergedHeaders = <String, String>{...providerHeaders};
      if (overrides != null && overrides.headers.isNotEmpty) {
        for (final entry in overrides.headers.entries) {
          mergedHeaders.removeWhere(
            (existing, _) => existing.toLowerCase() == entry.key.toLowerCase(),
          );
          mergedHeaders[entry.key] = entry.value;
        }
      }
      return (
        apiKey: apiKey,
        headers: mergedHeaders,
        bodyOverrides: overrides?.body ?? const <String, dynamic>{},
      );
    }

    final cancelToken = CancelToken();
    StreamSubscription<TextStreamChunk>? subscription;
    var hasContent = false;
    final buffer = StringBuffer();
    final thinkingBuffer = StringBuffer();
    final completer = Completer<void>();

    void finish({String? error, bool stopped = false}) {
      if (completer.isCompleted) return;
      completer.complete();
      _stopTextStream = null;
      final rawGenerated = buffer.toString().trim();
      final cleanedGenerated = story.isThirdPartyEngine
          ? TextRegexApplier.apply(
              rawGenerated,
              _current.regexRules,
              stage: TextRegexStage.onCommit,
              storyId: story.id,
            ).trim()
          : rawGenerated;
      final generatedText = cleanedGenerated.isNotEmpty
          ? cleanedGenerated
          : rawGenerated;
      // 如果未生成任何内容就报错或取消，清理空白占位分支
      if (generatedText.isEmpty) {
        _cleanupEmptyBranch(targetBlockId, branchIndex, previousBranchIndex);
      } else {
        final finalThinking = thinkingBuffer.toString().trim();
        if (finalThinking.isNotEmpty) {
          _writeBlockBranchOutcome(
            storyId: story.id,
            blockId: targetBlockId,
            branchIndex: branchIndex,
            text: generatedText,
            thinking: finalThinking,
            toolSteps: const [],
          );
        } else {
          _writeBlockBranchText(
            targetBlockId,
            branchIndex,
            generatedText,
            persist: true,
          );
        }
      }
      if (error != null) {
        _lastFailedRequest = (
          attachmentId: null,
          storyId: story.id,
          steeringInstruction: steeringInstruction,
          hadPartialContent: generatedText.isNotEmpty,
          userInputText: userInputText,
          playerBlockId: playerBlockId,
          isOocChat: isOocChat,
          inputMode: inputMode,
          invokedActions: invokedActions,
          discardedActions: discardedActions,
          rollResultTrigger: rollResultTrigger,
        );
      } else {
        _lastFailedRequest = null;
      }
      if (mounted) {
        _current = _current.copyWith(
          generating: false,
          tokensPerSecond: 0,
          thinkingText: '',
          thinkingCompleted: false,
          generationError: error,
          clearGenerationError: error == null,
        );
        final latest = _current.activeStory;
        if (!stopped &&
            error == null &&
            generatedText.trim().isNotEmpty &&
            latest != null &&
            latest.isThirdPartyEngine &&
            latest.mode == TextStoryMode.adventure &&
            _current.readingPrefs.showSuggestions) {
          unawaited(refreshSuggestions());
        }
      }
    }

    // Cancelling a subscription skips onDone. Settle the same buffers on
    // stop, even while credentials are loading or before the first token.
    _stopTextStream = () {
      cancelToken.cancel('user_stopped');
      unawaited(subscription?.cancel());
      finish(stopped: true);
    };
    _cancelSuggestionsRefresh();
    _current = _current.copyWith(
      generating: true,
      clearRetryProgress: true,
      tokensPerSecond: 0,
      thinkingText: '',
      thinkingCompleted: false,
      clearGenerationError: true,
      clearError: true,
    );

    Future<void> start() async {
      try {
        final externalConfig = await loadExternalConfig(model);
        if (completer.isCompleted) return;
        final stream = _api.generateStream(
          TextGenerationRequest(
            model: model,
            assembly: assembly,
            params: story.params,
            externalApiKey: externalConfig.apiKey,
            sessionId: 'text-studio-${story.id}',
            externalHeaders: externalConfig.headers,
            externalBodyOverrides: externalConfig.bodyOverrides,
          ),
          cancelToken: cancelToken,
        );
        subscription = stream.listen(
          (chunk) {
            if (completer.isCompleted) return;
            if (chunk.reasoningDelta.isNotEmpty) {
              thinkingBuffer.write(chunk.reasoningDelta);
            }
            if (chunk.delta.isNotEmpty) {
              buffer.write(chunk.delta);
              final display = buffer.toString().replaceFirst(
                RegExp(r'^[\r\n]+'),
                '',
              );
              if (display.trim().isNotEmpty) {
                hasContent = true;
              }
              _writeBlockBranchText(
                targetBlockId,
                branchIndex,
                display,
                persist: false,
              );
            }
            if (mounted) {
              _current = _current.copyWith(
                tokensPerSecond: chunk.tokensPerSecond,
                thinkingText: chunk.reasoningDelta.isNotEmpty
                    ? thinkingBuffer.toString()
                    : _current.thinkingText,
                thinkingCompleted: _current.thinkingCompleted || hasContent,
              );
            }
          },
          onError: (Object err, StackTrace st) {
            if (err is DioException && CancelToken.isCancel(err)) {
              finish();
              return;
            }
            AppLogger.e('TextStudio stream failed', err, st);
            finish(error: _formatError(err));
          },
          onDone: () => finish(),
          cancelOnError: true,
        );
      } catch (e, s) {
        AppLogger.e('TextStudio start stream failed', e, s);
        finish(error: _formatError(e));
      }
    }

    unawaited(start());
    return completer.future;
  }

  Future<void> _runPiTurnIntoBlock({
    required TextStory story,
    required String targetBlockId,
    required int branchIndex,
    int? previousBranchIndex,
    String? steeringInstruction,
    required bool isRetry,
    required String userInputText,
    String? playerBlockId,
    bool isOocChat = false,
    TextComposerMode? inputMode,
    TextProactiveTurnTrigger? proactiveTrigger,
    List<TextInvokedActionRef> invokedActions = const [],
    List<TextDiscardedActionRef> discardedActions = const [],
    TextRollCheckResult? rollResultTrigger,
  }) async {
    final bridge = _piBridge!;

    // 可选高水位自动压缩（仅第三方引擎，开启 autoCompact 后发新回合前自动沿用当前前缀压缩）
    if (story.params.autoCompact &&
        !isRetry &&
        !isOocChat &&
        !_current.compacting &&
        _current.piContextTokens != null &&
        _current.piContextWindow != null &&
        _current.piContextWindow! > 0 &&
        (_current.piContextTokens! / _current.piContextWindow!) >=
            story.params.autoCompactThreshold &&
        story.blocks.length >= 4) {
      try {
        await compactActiveStory(silentIfSmall: true);
      } catch (e) {
        AppLogger.w('Auto-compact skipped: $e', 'TEXT_STORY_PI');
      }
    }

    final latestStory = _current.activeStory;
    if (latestStory == null || latestStory.id != story.id) return;
    final model = resolveModelOption(latestStory);

    // 解析重试分支的父节点与实际用户输入
    var effectiveInput = userInputText;
    var effectivePlayerBlockId = playerBlockId;
    var effectiveInputMode = inputMode;
    final base = _storage.pendingWorldTurn?.story;
    var branchBeforeRun = base?.piSessionFile?.isNotEmpty == true;
    String? branchParentEntryId = base == null
        ? null
        : TextStoryHistory.take(base, base.blocks.length).piLeaf;

    final targetIdx = latestStory.blocks.indexWhere(
      (b) => b.id == targetBlockId,
    );
    if (isRetry && targetIdx >= 0) {
      var searchEnd = targetIdx - 1;
      if (searchEnd >= 0) {
        final prev = latestStory.blocks[searchEnd];
        if (prev.source == TextBlockSource.doAction ||
            prev.source == TextBlockSource.sayAction ||
            prev.source == TextBlockSource.user ||
            prev.source == TextBlockSource.oocUser) {
          if (effectiveInput.trim().isEmpty) {
            effectiveInput = prev.activeText;
          }
          effectiveInputMode ??= switch (prev.source) {
            TextBlockSource.doAction => TextComposerMode.doAction,
            TextBlockSource.sayAction => TextComposerMode.sayAction,
            TextBlockSource.oocUser => TextComposerMode.ooc,
            _ => null,
          };
          effectivePlayerBlockId ??= prev.id;
          // Pi 单轮由 [user -> assistant] 组成；重试时退到该 user 之前的父节点以派生干净兄弟分支
          if (prev.piUserEntryId != null && prev.piUserEntryId!.isNotEmpty) {
            searchEnd -= 1;
          }
        }
      }
      branchParentEntryId = TextStoryHistory.take(
        latestStory,
        searchEnd + 1,
      ).piLeaf;
      if (latestStory.piSessionFile != null &&
          latestStory.piSessionFile!.isNotEmpty) {
        branchBeforeRun = true;
      }
    }

    final isOpeningSeed =
        latestStory.piSessionFile == null ||
        latestStory.piSessionFile!.trim().isEmpty;

    final pendingEdits = List<String>.unmodifiable(
      _pendingBlockEdits[latestStory.id] ?? const <String>[],
    );

    final path = List<TextStoryBlock>.unmodifiable(
      latestStory.blocks.where((b) => b.id != targetBlockId),
    );
    final contextStory = latestStory.copyWith(
      timeline: latestStory.timeline.forGm(path),
      blocks: path,
      piSentContextDigests: branchBeforeRun
          ? const {}
          : latestStory.piSentContextDigests,
    );

    _activeTargetBlockId = targetBlockId;
    _activeTargetBranchIndex = branchIndex;
    _activePreviousBranchIndex = previousBranchIndex;
    _activeHasWrittenContent = false;
    _activePiStoryId = latestStory.id;
    // Retrying a stopped reply can reuse both block id and variant index.
    final turn = _piTurn = Object();
    _turnAutoRolls.remove(latestStory.id);
    _turnCuratedChoicesStories.remove(latestStory.id);
    _cancelSuggestionsRefresh();

    _current = _current.copyWith(
      generating: true,
      clearRetryProgress: true,
      tokensPerSecond: 0,
      thinkingText: '',
      thinkingCompleted: false,
      activeToolSteps: const [],
      clearGenerationError: true,
      clearError: true,
    );

    final textBuffer = StringBuffer();
    final thinkingBuffer = StringBuffer();
    var latestToolSteps = const <TextStoryToolStep>[];

    try {
      String? request = steeringInstruction;
      _acceptGameBrief =
          !isOocChat &&
          effectiveInput.trim().isNotEmpty &&
          latestStory.mode == TextStoryMode.adventure;
      if (!isOocChat && contextStory.timeline.receipt(contextStory) != null) {
        final before = latestStory.copyWith(blocks: path);
        final session = before.timeline.game(before);
        final commands =
            session != null &&
            session.project.program == null &&
            effectiveInput.trim().isNotEmpty &&
            session.options(session.head).any((c) => c.command.isNotEmpty);
        if (commands) _turnGame = session;
        final guide = await _direct(
          before,
          session,
          model,
          effectiveInput,
          turn,
        );
        if (!mounted || _piTurn != turn) return;
        if (guide != null || commands) {
          request = [
            if (guide != null) guide,
            if (commands)
              'Local actions available via deck_manage(action="commands"). For a requested action, use action="perform" with its exact command before narrating the result. Only the confirmed local outcome changes state.',
            if (steeringInstruction != null) steeringInstruction,
          ].join('\n');
        }
      }
      final result = await bridge.runTurn(
        story: contextStory,
        model: model,
        availableLorebooks: _current.lorebooks,
        userInputText: effectiveInput,
        isOpeningSeed: isOpeningSeed,
        persona: _current.resolvePersonaFor(contextStory),
        mountedCast: _current.resolveMountedCastFor(contextStory),
        steeringInstruction: request,
        isOocChat: isOocChat,
        inputMode: effectiveInputMode,
        proactiveTrigger: proactiveTrigger,
        invokedActions: invokedActions,
        discardedActions: discardedActions,
        rollResultTrigger: rollResultTrigger,
        pendingEdits: pendingEdits,
        branchBeforeRun: branchBeforeRun,
        branchParentEntryId: branchParentEntryId,
        onEvent: (ev) {
          if (!mounted || _piTurn != turn) return;
          if (ev.thinkingDelta.isNotEmpty) {
            thinkingBuffer.write(ev.thinkingDelta);
          }
          if (ev.textDelta.isNotEmpty) {
            textBuffer.write(ev.textDelta);
            final display = RpReply.visible(
              textBuffer.toString(),
            ).replaceFirst(RegExp(r'^[\r\n]+'), '');
            if (display.trim().isNotEmpty) {
              _activeHasWrittenContent = true;
            }
            _writeBlockBranchText(
              targetBlockId,
              branchIndex,
              display,
              persist: false,
            );
          }
          if (ev.toolSteps != null) {
            latestToolSteps = ev.toolSteps!;
          }
          if (mounted) {
            _current = _current.copyWith(
              tokensPerSecond: ev.tokensPerSecond ?? _current.tokensPerSecond,
              thinkingText: ev.thinkingDelta.isNotEmpty
                  ? thinkingBuffer.toString()
                  : _current.thinkingText,
              thinkingCompleted:
                  _current.thinkingCompleted || _activeHasWrittenContent,
              activeToolSteps: ev.toolSteps ?? _current.activeToolSteps,
              retryProgress: ev.retryProgress,
              clearRetryProgress: ev.clearRetryProgress,
              piContextTokens: ev.contextTokens ?? _current.piContextTokens,
              piContextWindow: ev.contextWindow ?? _current.piContextWindow,
            );
          }
        },
      );

      if (!mounted || _piTurn != turn) return;
      final fullReply = result.text.trim().isNotEmpty
          ? result.text.trim()
          : textBuffer.toString().trim();
      final useRp = !isOocChat && latestStory.mode == TextStoryMode.adventure;
      final rawFinalText = useRp ? RpReply.visible(fullReply) : fullReply;
      final cleanedFinalText = isOocChat
          ? rawFinalText
          : TextRegexApplier.apply(
              rawFinalText,
              _current.regexRules,
              stage: TextRegexStage.onCommit,
              storyId: latestStory.id,
            ).trim();
      var finalText = cleanedFinalText.isNotEmpty
          ? cleanedFinalText
          : rawFinalText;
      final finalThinking = result.thinking.trim().isNotEmpty
          ? result.thinking.trim()
          : thinkingBuffer.toString().trim();
      final finalTools = result.toolSteps.isNotEmpty
          ? result.toolSteps
          : latestToolSteps;

      final collectedRolls = <TextRollCheckResult>[
        if (rollResultTrigger != null) rollResultTrigger,
        ...?_turnAutoRolls.remove(latestStory.id),
      ];

      if (finalText.isEmpty) {
        _clearPiTurn();
        _cleanupEmptyBranch(targetBlockId, branchIndex, previousBranchIndex);
        _rollbackWorldTurn();
        if (proactiveTrigger != null) {
          _rollbackProactiveBurst(latestStory.id);
        }
        _lastFailedRequest = (
          storyId: latestStory.id,
          steeringInstruction: steeringInstruction,
          hadPartialContent: false,
          attachmentId: contextStory.blocks.lastOrNull?.attachmentId,
          userInputText: effectiveInput,
          playerBlockId: effectivePlayerBlockId,
          isOocChat: isOocChat,
          inputMode: effectiveInputMode,
          invokedActions: invokedActions,
          discardedActions: discardedActions,
          rollResultTrigger: rollResultTrigger,
        );
        if (mounted) {
          _current = _current.copyWith(
            generating: false,
            tokensPerSecond: 0,
            thinkingText: '',
            thinkingCompleted: false,
            activeToolSteps: const [],
            generationError: 'Model returned an empty response.',
          );
        }
        return;
      }

      if (useRp) {
        final change = RpReply.read(fullReply);
        updateStoryById(latestStory.id, (s) {
          final next = s.rp.conclude(change, '$targetBlockId:$branchIndex');
          if (next.ending.isNotEmpty && s.rp.ending.isEmpty) {
            final finale = next.ending;
            final script = finale['script'] as String? ?? '';
            finalText = [
              if (script.isEmpty || finale['scriptOnly'] != true) finalText,
              if (script.isNotEmpty) script,
              '— ${finale['name']} —',
            ].join('\n\n');
          }
          final projected = next.project(s);
          return _turnCuratedChoicesStories.contains(s.id)
              ? projected
              : projected.copyWith(suggestions: const []);
        }, touchUpdatedAt: false);
      }
      _writeBlockBranchOutcome(
        storyId: latestStory.id,
        blockId: targetBlockId,
        branchIndex: branchIndex,
        text: finalText,
        thinking: finalThinking,
        toolSteps: finalTools,
        rollChecks: collectedRolls,
        assistantPiEntryId: result.assistantEntryId,
        playerBlockId: effectivePlayerBlockId,
        userPiEntryId: result.userEntryId,
        sessionFile: result.sessionFile,
      );
      if (result.nextContextDigests != null ||
          (!isOocChat && latestStory.initialBoardBlueprint.isNotEmpty)) {
        updateStoryById(
          latestStory.id,
          (s) => s.copyWith(
            piSentContextDigests:
                result.nextContextDigests ?? s.piSentContextDigests,
            initialBoardBlueprint: (!isOocChat || s.boardCards.isNotEmpty)
                ? ''
                : s.initialBoardBlueprint,
          ),
          touchUpdatedAt: false,
        );
      }
      _finishWorldTurn(latestStory.id);
      recordRpProgress();
      _clearPiTurn();
      _lastFailedRequest = null;
      if (pendingEdits.isNotEmpty) {
        _pendingBlockEdits.remove(latestStory.id);
      }

      if (mounted) {
        _current = _current.copyWith(
          generating: false,
          tokensPerSecond: 0,
          thinkingText: '',
          thinkingCompleted: false,
          activeToolSteps: const [],
          piContextTokens: result.contextTokens ?? _current.piContextTokens,
          piContextWindow: result.contextWindow ?? _current.piContextWindow,
          clearGenerationError: true,
        );
        final active = _current.activeStory;
        final gmCuratedChoices = _turnCuratedChoicesStories.remove(
          latestStory.id,
        );
        if (!isOocChat &&
            !gmCuratedChoices &&
            active?.rp.closed != true &&
            active != null &&
            active.mode == TextStoryMode.adventure &&
            _current.readingPrefs.showSuggestions) {
          unawaited(refreshSuggestions());
        }
        _syncProactiveTicker();
      }
    } catch (e, s) {
      if (!mounted || _piTurn != turn) return;
      _clearPiTurn();
      _turnAutoRolls.remove(latestStory.id);
      _turnCuratedChoicesStories.remove(latestStory.id);

      final partial = RpReply.visible(textBuffer.toString()).trim();
      if (partial.isEmpty) {
        _cleanupEmptyBranch(targetBlockId, branchIndex, previousBranchIndex);
        if (proactiveTrigger != null) {
          _rollbackProactiveBurst(latestStory.id);
        }
      } else {
        _writeBlockBranchText(
          targetBlockId,
          branchIndex,
          partial,
          persist: true,
        );
      }
      _rollbackWorldTurn();
      AppLogger.e('TextStudio Pi turn failed', e, s);
      _lastFailedRequest = (
        storyId: latestStory.id,
        steeringInstruction: steeringInstruction,
        hadPartialContent: partial.isNotEmpty,
        attachmentId: contextStory.blocks.lastOrNull?.attachmentId,
        userInputText: effectiveInput,
        playerBlockId: effectivePlayerBlockId,
        isOocChat: isOocChat,
        inputMode: effectiveInputMode,
        invokedActions: invokedActions,
        discardedActions: discardedActions,
        rollResultTrigger: rollResultTrigger,
      );
      if (mounted) {
        _current = _current.copyWith(
          generating: false,
          tokensPerSecond: 0,
          thinkingText: '',
          thinkingCompleted: false,
          activeToolSteps: const [],
          generationError: _formatError(e),
        );
      }
    }
  }

  void _writeBlockBranchOutcome({
    required String storyId,
    required String blockId,
    required int branchIndex,
    required String text,
    required String thinking,
    required List<TextStoryToolStep> toolSteps,
    List<TextRollCheckResult> rollChecks = const [],
    String? assistantPiEntryId,
    String? playerBlockId,
    String? userPiEntryId,
    String? sessionFile,
  }) {
    List<TextSoundAmbLayer>? committedAmbLayers;
    TextSoundBgmState? committedBgm;
    var committedBgmPresent = false;
    TextStageVisualSnapshot? committedVisualSnap;
    final toolUpdatedBackdrop = _turnBackdropUpdatedByToolStories.remove(
      storyId,
    );
    final toolClearedBgm = _turnBgmClearedByToolStories.remove(storyId);
    updateStoryById(storyId, (current) {
      final deckSnap = _snapshotDeckForBlock(current);
      final targetIdx = current.blocks.indexWhere((b) => b.id == blockId);
      final targetBlock = targetIdx >= 0 ? current.blocks[targetIdx] : null;
      final isNarrativeAi =
          targetBlock != null &&
          targetBlock.source == TextBlockSource.ai &&
          !targetBlock.source.isOoc;
      final nextAmb = isNarrativeAi
          ? List<TextSoundAmbLayer>.unmodifiable(
              TextNarrativeStageParser.extractFinalAmbSnapshot(
                text,
                baseLayers: current.stageState.ambLayers,
              ),
            )
          : null;
      committedAmbLayers = nextAmb;

      TextSoundBgmState? nextBgm;
      if (isNarrativeAi) {
        final doc = TextNarrativeStageParser.parse(text);
        final hasBgmOp = doc.hasBgmMarkup;
        nextBgm = TextNarrativeStageParser.extractFinalBgm(
          text,
          baseBgm: current.stageState.activeBgm,
        );
        if (hasBgmOp ||
            toolClearedBgm ||
            current.stageState.activeBgm != null) {
          committedBgmPresent = true;
          committedBgm = nextBgm;
        }
      }

      TextStageVisualSnapshot? nextVisual;
      if (isNarrativeAi && _current.hasVisualStageAssetsFor(current)) {
        var baseVisual = targetIdx > 0
            ? resolveStoryVisualSnapshot(current, upToBlockIndex: targetIdx - 1)
            : TextStageVisualSnapshot.empty;
        if (toolUpdatedBackdrop) {
          baseVisual = baseVisual.copyWith(
            bgId: current.stageState.visualStage.bgId,
            bgBlur: current.stageState.visualStage.bgBlur,
            bgTransition: current.stageState.visualStage.bgTransition,
          );
        }
        nextVisual = TextNarrativeStageParser.extractFinalVisualSnapshot(
          text,
          baseSnapshot: baseVisual,
          entities: _current.resolveStageEntitiesFor(current),
          backdrops: _current.resolveBackdropsFor(current),
        );
        committedVisualSnap = nextVisual;
      }

      final nextBlocks = [
        for (final b in current.blocks)
          if (b.id == blockId && branchIndex < b.branches.length)
            b.copyWith(
              branches: List.unmodifiable([
                for (var i = 0; i < b.branches.length; i++)
                  i == branchIndex ? text : b.branches[i],
              ]),
              branchIndex: branchIndex,
              branchThinkings: List.unmodifiable([
                for (var i = 0; i < b.branches.length; i++)
                  i == branchIndex
                      ? thinking
                      : (i < b.branchThinkings.length
                            ? b.branchThinkings[i]
                            : ''),
              ]),
              branchToolSteps: List.unmodifiable([
                for (var i = 0; i < b.branches.length; i++)
                  i == branchIndex
                      ? List<TextStoryToolStep>.unmodifiable(toolSteps)
                      : (i < b.branchToolSteps.length
                            ? b.branchToolSteps[i]
                            : const <TextStoryToolStep>[]),
              ]),
              branchPiEntryIds: List.unmodifiable([
                for (var i = 0; i < b.branches.length; i++)
                  i == branchIndex
                      ? assistantPiEntryId
                      : (i < b.branchPiEntryIds.length
                            ? b.branchPiEntryIds[i]
                            : null),
              ]),
              rollChecks: rollChecks.isNotEmpty
                  ? List.unmodifiable(rollChecks)
                  : b.rollChecks,
              deckSnapshotAfter: deckSnap,
              soundscapeSnapshotAfter: nextAmb ?? b.soundscapeSnapshotAfter,
              bgmSnapshotAfter: committedBgmPresent
                  ? nextBgm
                  : b.bgmSnapshotAfter,
              clearBgmSnapshotAfter: committedBgmPresent && nextBgm == null,
              bgmCleared: committedBgmPresent
                  ? (nextBgm == null)
                  : b.bgmCleared,
              stageVisualSnapshotAfter:
                  nextVisual ?? b.stageVisualSnapshotAfter,
            )
          else if (playerBlockId != null &&
              b.id == playerBlockId &&
              userPiEntryId != null &&
              userPiEntryId.isNotEmpty)
            b.copyWith(piUserEntryId: userPiEntryId)
          else
            b,
      ];
      var nextStageState = current.stageState;
      if (nextAmb != null) {
        nextStageState = nextStageState.copyWith(ambLayers: nextAmb);
      }
      if (committedBgmPresent) {
        nextStageState = nextStageState.copyWith(
          activeBgm: nextBgm,
          clearActiveBgm: nextBgm == null,
        );
      }
      if (nextVisual != null) {
        nextStageState = nextStageState.copyWith(visualStage: nextVisual);
      }
      return current.copyWith(
        blocks: List.unmodifiable(nextBlocks),
        stageState: nextStageState,
        piSessionFile: (sessionFile != null && sessionFile.isNotEmpty)
            ? sessionFile
            : current.piSessionFile,
      );
    });
    // The stage player owns the displayed frame. Keep the committed outcome
    // above for storage without jumping ahead of unread dialogue.
    if (_current.readingPrefs.plays(_current.activeStory)) return;
    if (storyId == _current.activeStoryId && _soundscape != null) {
      if (committedAmbLayers != null) {
        unawaited(
          _soundscape.applyAmbSnapshot(committedAmbLayers!, fadeMs: 650),
        );
      }
      if (committedBgmPresent) {
        unawaited(_soundscape.applyBgmSnapshot(committedBgm, fadeMs: 900));
      }
    }
    if (committedVisualSnap != null && storyId == _current.activeStoryId) {
      _current = _current.copyWith(
        visualStageLive: committedVisualSnap,
        visualStageRewinding: false,
      );
    }
  }

  void _writeBlockBranchText(
    String blockId,
    int branchIndex,
    String text, {
    required bool persist,
  }) {
    final current = _current.activeStory;
    if (current == null) return;
    final nextBlocks = [
      for (final b in current.blocks)
        if (b.id == blockId && branchIndex < b.branches.length)
          b.copyWith(
            branches: List.unmodifiable([
              for (var i = 0; i < b.branches.length; i++)
                i == branchIndex ? text : b.branches[i],
            ]),
            branchIndex: branchIndex,
          )
        else
          b,
    ];
    final updated = current.copyWith(
      blocks: List.unmodifiable(nextBlocks),
      updatedAt: persist ? DateTime.now() : current.updatedAt,
    );
    final nextStories = [
      for (final s in _current.stories) s.id == current.id ? updated : s,
    ];
    if (mounted) {
      _current = _current.copyWith(stories: List.unmodifiable(nextStories));
    }
    if (persist) {
      unawaited(
        _storage.saveStories(
          nextStories,
          lastActiveStoryId: _current.activeStoryId,
        ),
      );
    }
  }

  void _cleanupEmptyBranch(
    String blockId,
    int branchIndex,
    int? previousBranchIndex,
  ) {
    final current = _current.activeStory;
    if (current == null) return;
    final nextBlocks = <TextStoryBlock>[];
    for (final b in current.blocks) {
      if (b.id != blockId) {
        nextBlocks.add(b);
        continue;
      }
      if (b.branches.length <= 1) {
        // 移除空块
        continue;
      }
      final kept = [
        for (var i = 0; i < b.branches.length; i++)
          if (i != branchIndex) b.branches[i],
      ];
      final keptThinkings = [
        for (var i = 0; i < b.branchThinkings.length; i++)
          if (i != branchIndex) b.branchThinkings[i],
      ];
      final keptToolSteps = [
        for (var i = 0; i < b.branchToolSteps.length; i++)
          if (i != branchIndex) b.branchToolSteps[i],
      ];
      final keptPiIds = [
        for (var i = 0; i < b.branchPiEntryIds.length; i++)
          if (i != branchIndex) b.branchPiEntryIds[i],
      ];
      nextBlocks.add(
        b.copyWith(
          branches: List.unmodifiable(kept),
          branchThinkings: List.unmodifiable(keptThinkings),
          branchToolSteps: List.unmodifiable(keptToolSteps),
          branchPiEntryIds: List.unmodifiable(keptPiIds),
          branchIndex: (previousBranchIndex ?? kept.length - 1).clamp(
            0,
            kept.length - 1,
          ),
        ),
      );
    }
    _updateActiveStory(
      (s) => s.copyWith(blocks: List.unmodifiable(nextBlocks)),
    );
    _syncVisualStageForActiveStory();
  }

  String _formatError(Object err) {
    if (err is TextGenerationApiException) return err.message;
    if (err is StateError) return err.message;
    if (err is DioException) {
      final code = err.response?.statusCode;
      if (code != null) return 'HTTP $code: ${err.message ?? 'Request failed'}';
      return err.message ?? err.toString();
    }
    return err.toString();
  }

  void _cancelSuggestionsRefresh() {
    _suggestionsCancelToken?.cancel('superseded');
    _suggestionsCancelToken = null;
    if (mounted && _current.refreshingSuggestions) {
      _current = _current.copyWith(refreshingSuggestions: false);
    }
  }

  /// 调用当前模型根据最新剧情刷新冒险快捷建议。
  ///
  /// - [avoidCurrent] 为 true 时表示用户手动点“换一批”，会提示模型避开现有建议并在失败时反馈错误。
  /// - [targetMode] 指定时（`doAction` / `sayAction`）只定向刷新该模式并保留另一模式缓存；为 `null` 时一次产出双池。
  /// - 续写完成后的自动刷新走静默模式，失败不打断阅读与创作流。
  Future<void> refreshSuggestions({
    bool avoidCurrent = false,
    TextComposerMode? targetMode,
  }) async {
    if (_current.generating) return;
    final story = _current.activeStory;
    if (story == null ||
        !story.isThirdPartyEngine ||
        story.mode != TextStoryMode.adventure ||
        story.suggestions.any((s) => s.curated)) {
      return;
    }
    final scopedMode =
        (targetMode == TextComposerMode.doAction ||
            targetMode == TextComposerMode.sayAction)
        ? targetMode
        : null;

    _cancelSuggestionsRefresh();
    final token = CancelToken();
    _suggestionsCancelToken = token;
    final targetStoryId = story.id;
    final model = resolveSuggestionsModelOption(story);
    final effortSetting = _current.readingPrefs.suggestionsReasoningEffort;

    if (mounted) {
      _current = _current.copyWith(refreshingSuggestions: true);
    }

    try {
      String? externalKey;
      final mergedHeaders = <String, String>{};
      var bodyOverrides = const <String, dynamic>{};
      if (!model.isOfficialNai && model.providerId != null) {
        final pid = model.providerId!;
        externalKey = await _readExternalApiKey(pid);
        final providerHeaders =
            await _readExternalHeaders?.call(pid) ?? const <String, String>{};
        mergedHeaders.addAll(providerHeaders);
        final overrides = await _readModelRequestOverrides?.call(
          pid,
          model.modelId,
        );
        if (overrides != null) {
          for (final entry in overrides.headers.entries) {
            mergedHeaders.removeWhere(
              (existing, _) =>
                  existing.toLowerCase() == entry.key.toLowerCase(),
            );
            mergedHeaders[entry.key] = entry.value;
          }
          bodyOverrides = overrides.body;
        }
      }
      final avoidList = !avoidCurrent
          ? const <TextAdventureSuggestion>[]
          : (scopedMode == null
                ? story.suggestions
                : story.suggestions
                      .where((s) => s.mode == scopedMode)
                      .toList());
      final next = await _api.generateSuggestions(
        model: model,
        story: story,
        externalApiKey: externalKey,
        sessionId: 'text-studio-${story.id}',
        externalHeaders: mergedHeaders,
        externalBodyOverrides: bodyOverrides,
        avoidSuggestions: avoidList,
        reasoningEffort: effortSetting,
        targetMode: scopedMode,
        cancelToken: token,
      );
      if (!mounted || token.isCancelled) return;
      final active = _current.activeStory;
      final tail = story.blocks.lastOrNull;
      final now = active?.blocks.lastOrNull;
      if (active?.id != story.id ||
          active!.suggestions.any((s) => s.curated) ||
          tail?.id != now?.id ||
          tail?.branchIndex != now?.branchIndex ||
          tail?.activeText != now?.activeText) {
        _current = _current.copyWith(refreshingSuggestions: false);
        return;
      }
      if (next.isNotEmpty) {
        final nextStories = [
          for (final s in _current.stories)
            s.id == targetStoryId
                ? s.copyWith(
                    suggestions: List.unmodifiable(
                      scopedMode == null
                          ? next
                          : [
                              ...s.suggestions.where(
                                (old) => old.mode != scopedMode,
                              ),
                              ...next,
                            ],
                    ),
                  )
                : s,
        ];
        _current = _current.copyWith(
          stories: List.unmodifiable(nextStories),
          refreshingSuggestions: false,
        );
        unawaited(
          _storage.saveStories(
            nextStories,
            lastActiveStoryId: _current.activeStoryId,
          ),
        );
      } else {
        _current = _current.copyWith(
          refreshingSuggestions: false,
          errorMessage: avoidCurrent
              ? currentL10n.textStudio_suggestionsEmpty
              : _current.errorMessage,
        );
      }
    } catch (e, s) {
      if (e is DioException && CancelToken.isCancel(e)) {
        return;
      }
      AppLogger.w('TextStudio refreshSuggestions failed: $e', 'TEXT_STUDIO');
      if (avoidCurrent) {
        AppLogger.e('Manual refreshSuggestions failed', e, s);
      }
      if (mounted && identical(_suggestionsCancelToken, token)) {
        _current = _current.copyWith(
          refreshingSuggestions: false,
          errorMessage: avoidCurrent ? _formatError(e) : _current.errorMessage,
        );
      }
    } finally {
      if (identical(_suggestionsCancelToken, token)) {
        _suggestionsCancelToken = null;
      }
    }
  }

  void _clearPiTurn() {
    _directing?.cancel();
    _directing = null;
    _shot = null;
    _turnDirection = null;
    _turnPerformance = null;
    _turnGame = null;
    _turnBrief = null;
    _acceptGameBrief = false;
    _activeTargetBlockId = null;
    _activeTargetBranchIndex = null;
    _activePreviousBranchIndex = null;
    _activeHasWrittenContent = false;
    _activePiStoryId = null;
    _piTurn = null;
  }

  Future<void> retryGenerationNow(int waitId) async {
    final progress = _current.retryProgress;
    final storyId = _activePiStoryId;
    if (!_current.generating ||
        progress?.waitId != waitId ||
        storyId == null ||
        _piBridge == null) {
      return;
    }
    _current = _current.copyWith(
      retryProgress: (
        attempt: progress!.attempt,
        limit: progress.limit,
        waitId: null,
      ),
    );
    await _piBridge.retryNow(storyId, waitId);
  }

  void stopGeneration() {
    final stopStream = _stopTextStream;
    if (stopStream != null) {
      stopStream();
      return;
    }
    final previousBranchIndex = _activePreviousBranchIndex;
    final targetBlockId = _activeTargetBlockId;
    final targetBranchIndex = _activeTargetBranchIndex;
    final hasContent = _activeHasWrittenContent;
    final piStoryId = _activePiStoryId;
    _clearPiTurn();
    if (piStoryId != null && _piBridge != null) {
      unawaited(_piBridge.abort(piStoryId));
    }
    if (!hasContent && targetBlockId != null && targetBranchIndex != null) {
      _cleanupEmptyBranch(
        targetBlockId,
        targetBranchIndex,
        previousBranchIndex,
      );
    } else if (mounted && hasContent && _storage.pendingWorldTurn == null) {
      // Ordinary Pi turns retain partial prose. Provisional turns roll back.
      unawaited(
        _storage.saveStories(
          _current.stories,
          lastActiveStoryId: _current.activeStoryId,
        ),
      );
    }
    if (mounted) _rollbackWorldTurn();
    if (mounted && _current.generating) {
      _current = _current.copyWith(
        generating: false,
        tokensPerSecond: 0,
        thinkingText: '',
        thinkingCompleted: false,
        activeToolSteps: const [],
      );
    }
  }
}
