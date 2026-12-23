part of 'text_studio_provider.dart';

extension TextStudioWorldline on TextStudioController {
  void viewWorldline(bool open) {
    if (!mounted) return;
    _viewingWorldline = open;
    if (open) {
      _cancelSuggestionsRefresh();
      _flushProactiveRemainingToDisk();
    }
    _syncProactiveTicker();
  }

  // Pin each receipt to the exact branch the player was viewing. A new
  // action must point to the new head, so a repeated callback does nothing.
  TextStory? playOnBranch(
    TextStory seen,
    String label,
    GameSession? game, {
    bool director = false,
  }) {
    if (!mounted || _current.generating || _current.compacting) return null;
    final story = _current.activeStory;
    if (story == null ||
        !story.isThirdPartyEngine ||
        story.mode != TextStoryMode.adventure ||
        story.id != seen.id ||
        seen.blocks.isEmpty ||
        story.blocks.isEmpty ||
        TextWorldline.key(story.blocks.last) !=
            TextWorldline.key(seen.blocks.last) ||
        label.trim().isEmpty ||
        game?.project.playable == false) {
      return null;
    }
    final opening = stageGameWorld(story, _current.lorebooks, game);
    final next = story.timeline.play(
      story,
      _current.lorebooks,
      'blk_${_uuid.v4()}',
      label,
      game,
      opening: opening,
      director: director ? resolveModelOption(story).selectionKey : null,
    );
    if (opening == null) {
      _updateActiveStory((_) => next);
    } else {
      _applyWorld((
        story: next.copyWith(updatedAt: DateTime.now()),
        lore: opening.lore,
      ));
    }
    return _current.activeStory;
  }

  void markWorldline(
    String storyId,
    TextStoryBlock point,
    String note, {
    bool route = false,
  }) {
    if (!mounted) return;
    final story = _current.stories.where((s) => s.id == storyId).firstOrNull;
    if (story == null || _current.generating || _current.compacting) return;
    final graph = story.timeline.edges(story);
    if (!graph.containsKey(point.id)) return;
    final held = route
        ? story.timeline
        : story.timeline.capture(story, _current.lorebooks);
    // A note made in the library must not activate the story or its soundscape.
    _storeStory(story.copyWith(timeline: held.mark(point, note, route: route)));
  }

  // A preview does not take this path. Move the Pi cursor first so a missing
  // leaf cannot replace the working story with a guessed historical state.
  Future<bool> continueWorldline(String storyId, TextStoryBlock target) async {
    final active = _current.activeStoryId;
    final story = _current.stories.where((s) => s.id == storyId).firstOrNull;
    final bridge = _piBridge;
    if (story == null || _current.generating || _current.compacting) {
      return false;
    }
    final held = story.timeline.capture(story, _current.lorebooks);
    final result = held.restore(story, target);
    if (result == null) return false;
    final history = TextStoryHistory.take(
      result.story,
      result.story.blocks.length,
    );
    final local =
        held.isGameAction(target) ||
        story.blocks.isNotEmpty && held.isGameAction(story.blocks.last);
    final sameFile = story.piSessionFile == result.story.piSessionFile;
    final sameLeaf =
        local &&
        sameFile &&
        history.piLeaf ==
            TextStoryHistory.take(story, story.blocks.length).piLeaf;
    if (!sameLeaf) {
      if (bridge == null) return false;
      final beforeFirstReply =
          (held.isGameAction(target) || held.isStageOpening(target)) &&
          result.story.piSessionFile == null;
      if (history.piLeaf == null && !beforeFirstReply) return false;
      try {
        if (!sameFile || beforeFirstReply) {
          await bridge.closeStorySession(storyId);
        }
        if (history.piLeaf != null) {
          await bridge.branchTo(
            story: result.story.copyWith(timeline: const TextWorldline()),
            model: resolveModelOption(result.story),
            entryId: history.piLeaf,
          );
        }
      } on Object catch (e) {
        AppLogger.w(
          'Unable to resume the selected Pi entry: $e',
          'TEXT_STORY_PI',
        );
        return false;
      }
    }
    if (!mounted ||
        _current.activeStoryId != active ||
        !_current.stories.contains(story)) {
      return false;
    }
    if (active != storyId) selectStory(storyId);
    _resumeWorld(result);
    await _storage.flush();
    return true;
  }

  void _resumeWorld(WorldRestore result) {
    final story = result.story;
    _pendingBlockEdits.remove(story.id);
    _clearComposerDeckTransient(story.id);
    if (story.id == _current.activeStoryId) {
      _lastFailedRequest = null;
      _idleElapsedSeconds = 0;
      _idleFiredSinceLastInput = false;
      _lastDeadlineTickSecond.clear();
    }
    _applyWorld(result);
  }

  void _applyWorld(WorldRestore result) {
    final story = result.story;
    final active = story.id == _current.activeStoryId;
    final lore = result.withLocalLore(_current.lorebooks);
    _current = _current.copyWith(
      stories: List.unmodifiable([
        for (final s in _current.stories) s.id == story.id ? story : s,
      ]),
      lorebooks: List.unmodifiable(lore),
      activeToolSteps: active ? const [] : null,
      clearPiContextUsage: active,
      clearGenerationError: active,
    );
    unawaited(
      _storage.saveStories(
        _current.stories,
        lastActiveStoryId: _current.activeStoryId,
      ),
    );
    unawaited(_storage.saveLorebooks(lore));
    if (!active) return;
    _syncSoundscapeForActiveStory(forceRestore: true);
    _syncVisualStageForActiveStory();
    _syncProactiveTicker();
  }

  // Nothing is persisted until the matching GM response has committed.
  Future<String?> _direct(
    TextStory story,
    GameSession? game,
    TextModelOption model,
    String input,
    Object turn,
  ) async {
    if (game == null) return null;
    final direction = game.project.direction;
    if (direction == null) return null;
    _turnDirection = direction;
    var status = story.timeline.performance(story);
    _turnPerformance = status;
    final runner = _gameTask?.call(story.id);
    String? revealed;
    final point = game.visit(game.head);
    final cue = direction.cues.entries
        .where(
          (e) =>
              input.contains(e.key) &&
              !status.observations.containsKey(e.key) &&
              e.value.applies(point),
        )
        .firstOrNull;
    if (cue != null &&
        runner != null &&
        status.ending.isEmpty &&
        model.providerId != null &&
        status.authorized == model.selectionKey) {
      final stop = _directing = NaiAgentCancellation();
      GameTaskResult? result;
      String observation = '', memory = status.memory;
      try {
        result = await runner(
          (
            provider: model.providerId!,
            id: model.modelId,
            effort: story.params.reasoningEffort,
          ),
          'Work backstage. The trigger is only a candidate. Use the current action, prior facts and confirmed local result. Withhold the event if a prerequisite was removed, the action was negated, or the given witnesses were absent. Return only JSON {"memory":"private continuity for the next event","reveal":0}. Use 0 to withhold, or a 1-based index into allowed observations. No other output.',
          jsonEncode({
            'plan': direction.plan,
            'memory': status.memory,
            'event': cue.key,
            'input': input,
            'allowed': cue.value.lines,
            if (cue.value.witnesses.isNotEmpty)
              'witnesses': cue.value.witnesses,
            'history': status.observations,
            'receipt': story.timeline.receipt(story),
          }),
          stop,
        );
        if (jsonDecode(result.text) case {
          'memory': final String plan,
          'reveal': final int reveal,
        } when reveal >= 0 && reveal <= cue.value.lines.length) {
          memory = plan;
          if (reveal > 0) {
            observation = cue.value.lines[reveal - 1];
            revealed = cue.key;
          }
        } else {
          throw const FormatException('Invalid director output');
        }
      } on Object {
        if (!mounted || _piTurn != turn) return null;
        _current = _current.copyWith(
          noticeMessage: currentL10n.gwCueUnavailable,
        );
      }
      if (!mounted || _piTurn != turn) return null;
      _directing = null;
      status = GamePerformance(
        authorized: status.authorized,
        observations: {...status.observations, cue.key: observation},
        memory: memory,
        requests: status.requests + 1,
        tokens: status.tokens + (result?.tokens ?? 0),
      );
      _turnPerformance = status;
    }
    return direction.prompt(status, current: revealed);
  }

  // The proposal lives only for this reply. Cancel and retry drop it with
  // the rest of the pending turn. A repeated tool call gets the same result.
  Map<String, dynamic> gameAction(String id, String? command, int quantity) {
    final run = _turnGame;
    if (run == null ||
        _activePiStoryId != id ||
        _current.activeStory?.id != id) {
      return {'status': 'unavailable'};
    }
    final choices = run.options(0);
    if (command == null) {
      return {
        'actions': [
          for (final choice in choices)
            if (choice.command.isNotEmpty)
              {
                'command': choice.command,
                'label': choice.label,
                'quantity': choice.batch,
              },
        ],
      };
    }
    final index = run.commandAt(0, command);
    if (index == null) return {'status': 'unknown-command'};
    final choice = choices[index];
    if (!choice.accepts(quantity)) return {'status': 'invalid-quantity'};
    final request = '$_activeTargetBlockId/$index/$quantity';
    if (run.head != 0 && run.resultOf(request) == null) {
      return {'status': 'already-staged'};
    }
    if (run.head == 0) {
      final next = run.follow(
        0,
        index,
        (_, _, _) => 1,
        quantity: quantity,
        request: request,
      );
      if (identical(next, run)) {
        final block = run.evaluate(0, index, quantity: quantity).blocked!;
        return {
          'status': 'blocked',
          if (!block.stat.hidden)
            'condition':
                '${block.stat.name} ${block.below ? ">=" : "<="} ${block.limit}',
        };
      }
      _turnGame = next;
    }
    return {'status': 'staged', 'receipt': _turnGame!.receipt};
  }

  bool proposeGame(String id, String brief) {
    final story = _current.activeStory;
    if (!_acceptGameBrief ||
        _activePiStoryId != id ||
        story == null ||
        story.id != id ||
        brief.trim().isEmpty ||
        !BranchScope(story.timeline.game(story)).available) {
      return false;
    }
    _turnBrief = brief.trim();
    return true;
  }

  void declineGame(TextStory seen) {
    final story = _current.activeStory;
    if (story == null ||
        story.id != seen.id ||
        story.blocks.isEmpty ||
        TextWorldline.key(story.blocks.last) !=
            TextWorldline.key(seen.blocks.last)) {
      return;
    }
    _updateActiveStory(
      (s) => s.copyWith(timeline: s.timeline.dismissBrief(s.blocks.last)),
      touchUpdatedAt: false,
    );
  }

  bool proposePicture(String id, String description) {
    if (_activePiStoryId != id ||
        description.trim().isEmpty ||
        _current.activeStory?.timeline.album.suggestions != true) {
      return false;
    }
    _shot = description.trim();
    return true;
  }

  bool proposeEnding(String id, String ending) {
    final status = _turnPerformance;
    if (_activePiStoryId != id ||
        status == null ||
        status.ending.isNotEmpty ||
        _turnDirection?.accepts(ending) != true) {
      return false;
    }
    _turnPerformance = status.conclude(ending);
    return true;
  }

  void _beginWorldTurn(TextStory story) {
    if (!story.isThirdPartyEngine ||
        story.mode != TextStoryMode.adventure ||
        _piBridge == null) {
      return;
    }
    final local = _current.lorebooks;
    final timeline = story.timeline.capture(story, local);
    final saved = story.copyWith(timeline: timeline);
    // Empty openings and a choice at a historical point stay off the shelf
    // until a complete response commits. Other turns retain partial recovery.
    final head = story.blocks.lastOrNull;
    if (story.stageRp ||
        story.rp.data.isNotEmpty ||
        timeline.parked.values.any((edge) => edge.parent == head?.id) ||
        !story.blocks.any(
          (b) =>
              b.source == TextBlockSource.ai && b.activeText.trim().isNotEmpty,
        )) {
      _storage.pendingWorldTurn = (
        story: saved,
        lore: [
          for (final e in local)
            if (e.storyId == story.id) e,
        ],
      );
    }
    if (timeline != story.timeline) {
      _updateActiveStory((_) => saved, touchUpdatedAt: false);
    }
  }

  void _rollbackWorldTurn() {
    final pending = _storage.pendingWorldTurn;
    if (pending == null) return;
    _storage.pendingWorldTurn = null;
    if (pending.story.piSessionFile == null) {
      unawaited(_piBridge?.closeStorySession(pending.story.id));
    }
    _turnAutoRolls.remove(pending.story.id);
    _turnCuratedChoicesStories.remove(pending.story.id);
    _applyWorld(pending);
  }

  void _finishWorldTurn(String storyId) {
    final pending = _storage.pendingWorldTurn;
    if (pending != null && pending.story.id == storyId) {
      _storage.pendingWorldTurn = null;
      unawaited(_storage.saveLorebooks(_current.lorebooks));
    }
    if (_current.activeStory?.mode != TextStoryMode.adventure) return;
    updateStoryById(storyId, (s) {
      final timeline = s.timeline.capture(
        s,
        _current.lorebooks,
        performance: _turnPerformance,
        settlement: _turnGame?.head == 1 ? _turnGame : null,
        brief: _turnBrief,
      );
      final block = s.blocks.lastOrNull;
      final note = _shot;
      if (note == null ||
          block == null ||
          block.source != TextBlockSource.ai ||
          !timeline.album.suggestions) {
        return s.copyWith(timeline: timeline);
      }
      final page = timeline.album.at(s, block);
      if (page.prompt.isNotEmpty || page.candidates.isNotEmpty) {
        return s.copyWith(timeline: timeline);
      }
      return s.copyWith(
        timeline: timeline.withAlbum(
          timeline.album.write(
            s.artPoint(block),
            page.copyWith(suggested: true, prompt: note),
          ),
        ),
      );
    }, touchUpdatedAt: false);
  }
}
