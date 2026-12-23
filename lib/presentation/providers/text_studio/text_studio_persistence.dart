part of 'text_studio_provider.dart';

extension TextStudioPersistence on TextStudioController {
  String? get _readFailureMessage => _storage.unreadableFiles.isEmpty
      ? null
      : '${currentL10n.textStudio_storageReadFailed} ${_storage.unreadableFiles}';

  Future<void> ensureLoaded() async {
    if (_current.loaded || _current.loading) return;
    _current = _current.copyWith(loading: true, clearError: true);
    try {
      final snap = await _storage.loadAll();
      if (snap.failedStores.contains('stories')) {
        _current = _current.copyWith(
          loading: false,
          errorMessage: currentL10n.textStudio_storyReadFailed,
        );
        return;
      }
      final rootPath = await _storage.resolveRootDirPath();
      final activeId =
          snap.stories.any((s) => s.id == snap.lastActiveStoryId)
          ? snap.lastActiveStoryId
          : (snap.stories.isNotEmpty ? snap.stories.first.id : null);
      final active = snap.stories
          .where((s) => s.id == activeId)
          .firstOrNull;
      _current = _current.copyWith(
        loaded: true,
        loading: false,
        stories: snap.stories,
        folders: snap.folders,
        codexFolders: snap.codexFolders,
        lorebooks: snap.lorebooks,
        lorebookGroups: snap.lorebookGroups,
        generalAssets: snap.generalAssets,
        personas: snap.personas,
        regexRules: snap.regexRules,
        directorMacros: snap.directorMacros,
        customPresets: snap.customPresets,
        customScenarios: snap.customScenarios,
        activeStoryId: activeId,
        readingPrefs: snap.readingPrefs,
        composerMode: active?.mode == TextStoryMode.story
            ? TextComposerMode.story
            : TextComposerMode.doAction,
        visualStageRewinding: false,
        storageRootPath: rootPath,
        errorMessage: _readFailureMessage,
      );
      _syncVisualStageForActiveStory();
      _soundscape?.syncGlobalSoundLibrary(snap.generalAssets);
      _soundscape?.applyPreferences(
        muted: snap.readingPrefs.soundscapeMuted,
        bgmVolume: snap.readingPrefs.bgmVolume,
        ambVolume: snap.readingPrefs.ambVolume,
        sfxVolume: snap.readingPrefs.sfxVolume,
        voiceVolume: snap.readingPrefs.voiceVolume,
      );
      _syncSoundscapeForActiveStory(forceRestore: true);
      _syncProactiveTicker();
      if (_enableExternalWatch) {
        unawaited(_startExternalWatcher());
      }
    } catch (e, s) {
      AppLogger.e('TextStudio load failed', e, s);
      _current = _current.copyWith(
        loaded: false,
        loading: false,
        errorMessage: e.toString(),
      );
    }
  }

  static const Set<String> _watchedImageExts = {'.png', '.jpg', '.jpeg', '.webp'};
  static const Set<String> _watchedAudioExts = {'.mp3', '.ogg', '.wav', '.flac', '.m4a'};

  Future<void> _startExternalWatcher() async {
    if (!mounted || _externalWatchSub != null) return;
    try {
      final stream = await _storage.watchRootDirectory();
      if (!mounted) return;
      _externalWatchSub = stream.listen(
        _handleExternalFsEvent,
        onError: (Object e) {
          AppLogger.w('TextStudio external watcher error: $e', 'TEXT_STUDIO');
        },
        cancelOnError: false,
      );
    } catch (e) {
      AppLogger.w('TextStudio external watcher unavailable: $e', 'TEXT_STUDIO');
    }
  }

  void _handleExternalFsEvent(FileSystemEvent event) {
    if (!mounted) return;
    final rawPath = event.path;
    if (rawPath.isEmpty) return;
    final lower = rawPath.toLowerCase();
    if (lower.endsWith('.tmp') || lower.endsWith('.jsonl')) return;
    final norm = rawPath.replaceAll('\\', '/');
    if (norm.contains('/workspace/') || norm.contains('/sessions/')) return;

    final baseName = p.basename(rawPath).toLowerCase();
    final ext = p.extension(rawPath).toLowerCase();
    var relevant = false;
    if (TextStudioStorageService.watchedJsonFiles.contains(baseName)) {
      _pendingExternalJsonCheck = true;
      relevant = true;
    } else if (_watchedImageExts.contains(ext)) {
      _pendingChangedImagePaths.add(rawPath);
      relevant = true;
    } else if (_watchedAudioExts.contains(ext)) {
      _pendingChangedAudioPaths.add(rawPath);
      _pendingExternalAudioRefresh = true;
      relevant = true;
    }
    if (!relevant) return;

    _externalWatchDebounce?.cancel();
    _externalWatchDebounce = Timer(_externalWatchDebounceDuration, () {
      if (!mounted) return;
      unawaited(_processExternalWatchChanges());
    });
  }

  Future<void> _processExternalWatchChanges() async {
    if (!mounted || !_current.loaded) return;
    if (_current.generating || _current.compacting) {
      _deferredExternalReload = true;
      return;
    }
    final checkJson = _pendingExternalJsonCheck;
    final refreshAudio = _pendingExternalAudioRefresh;
    final changedImages = _pendingChangedImagePaths.toList(growable: false);
    final changedAudio = _pendingChangedAudioPaths.toList(growable: false);
    _pendingExternalJsonCheck = false;
    _pendingExternalAudioRefresh = false;
    _pendingChangedImagePaths.clear();
    _pendingChangedAudioPaths.clear();

    for (final audioPath in changedAudio) {
      _soundscape?.evictCachedFile(audioPath);
    }

    var jsonReloaded = false;
    if (checkJson) {
      jsonReloaded = await reloadFromDisk();
    }
    if (!mounted) return;
    if (changedImages.isNotEmpty) {
      _current = _current.copyWith(
        mediaRevision: _current.mediaRevision + 1,
        lastEvictedImagePaths: List.unmodifiable(changedImages),
      );
    }
    if (!jsonReloaded && (refreshAudio || changedAudio.isNotEmpty)) {
      _syncSoundscapeForActiveStory(forceRestore: changedAudio.isNotEmpty);
    }
  }

  /// 检查磁盘是否被外部进程（外部 Agent / 脚本 / 跨设备同步）修改，并在安全时机无感热重载。
  /// 返回 `true` 表示确实发生了外部数据重载；Studio 自身落盘或无变化时返回 `false` 零抖动。
  Future<bool> reloadFromDisk({bool force = false}) async {
    if (!mounted) return false;
    if (!_current.loaded) {
      await ensureLoaded();
      return mounted && _current.loaded;
    }
    if (_current.generating || _current.compacting) {
      _pendingExternalJsonCheck = true;
      _deferredExternalReload = true;
      return false;
    }
    final existing = _inFlightReload;
    if (existing != null) {
      final prevResult = await existing;
      if (!mounted || !_current.loaded) return prevResult;
      if (!force && !await _storage.hasExternalJsonChanges()) {
        return prevResult;
      }
    }
    final future = _runReloadFromDisk(force: force);
    _inFlightReload = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightReload, future)) {
        _inFlightReload = null;
      }
      if (_pendingExternalJsonCheck &&
          mounted &&
          !_current.generating &&
          !_current.compacting) {
        unawaited(Future.microtask(_processExternalWatchChanges));
      }
    }
  }

  Future<bool> _runReloadFromDisk({required bool force}) async {
    try {
      if (!force) {
        final changed = await _storage.hasExternalJsonChanges();
        if (!changed || !mounted) return false;
      } else {
        await _storage.flush();
        _soundscape?.evictAllCachedFiles();
      }
      final previousReadError = _readFailureMessage;
      final snap = await _storage.loadAll(allowSeedStarterStories: false);
      if (!mounted) return false;
      if (_current.generating || _current.compacting) {
        _pendingExternalJsonCheck = true;
        _deferredExternalReload = true;
        return false;
      }
      final failed = snap.failedStores;
      final nextStories = failed.contains('stories')
          ? _current.stories
          : snap.stories;
      final nextFolders = failed.contains('folders')
          ? _current.folders
          : snap.folders;
      final nextCodexFolders = failed.contains('codex_folders')
          ? _current.codexFolders
          : snap.codexFolders;
      final nextLorebooks = failed.contains('lorebooks')
          ? _current.lorebooks
          : snap.lorebooks;
      final nextLorebookGroups = failed.contains('lorebook_groups')
          ? _current.lorebookGroups
          : snap.lorebookGroups;
      final nextGeneralAssets = failed.contains('general_assets')
          ? _current.generalAssets
          : snap.generalAssets;
      final nextPersonas = failed.contains('personas')
          ? _current.personas
          : snap.personas;
      final nextRegexRules = failed.contains('regex_rules')
          ? _current.regexRules
          : snap.regexRules;
      final nextMacros = failed.contains('macros')
          ? _current.directorMacros
          : snap.directorMacros;
      final nextPresets = failed.contains('presets')
          ? _current.customPresets
          : snap.customPresets;
      final nextScenarios = failed.contains('scenarios')
          ? _current.customScenarios
          : snap.customScenarios;
      final nextPrefs = failed.contains('prefs')
          ? _current.readingPrefs
          : snap.readingPrefs;

      final currentActiveId = _current.activeStoryId;
      final prevActive = _current.activeStory;
      final nextActiveId =
          currentActiveId != null &&
              nextStories.any((s) => s.id == currentActiveId)
          ? currentActiveId
          : (nextStories.any((s) => s.id == snap.lastActiveStoryId)
                ? snap.lastActiveStoryId
                : (nextStories.isNotEmpty ? nextStories.first.id : null));
      final nextActive = nextStories
          .where((s) => s.id == nextActiveId)
          .firstOrNull;
      final activeStoryChanged =
          nextActiveId != currentActiveId ||
          (prevActive != null &&
              nextActive != null &&
              prevActive.blocks.length != nextActive.blocks.length);
      if (activeStoryChanged && nextActiveId != null) {
        _pendingBlockEdits.remove(nextActiveId);
      }
      final composerAllowed = nextActive != null
          ? TextComposerMode.forStoryMode(
              nextActive.mode,
              isThirdParty: nextActive.isThirdPartyEngine,
            )
          : const [TextComposerMode.doAction];
      final nextComposer = composerAllowed.contains(_current.composerMode)
          ? _current.composerMode
          : composerAllowed.first;

      _current = _current.copyWith(
        errorMessage: _readFailureMessage,
        clearError: failed.isEmpty && _current.errorMessage == previousReadError,
        stories: nextStories,
        folders: nextFolders,
        codexFolders: nextCodexFolders,
        lorebooks: nextLorebooks,
        lorebookGroups: nextLorebookGroups,
        generalAssets: nextGeneralAssets,
        personas: nextPersonas,
        regexRules: nextRegexRules,
        directorMacros: nextMacros,
        customPresets: nextPresets,
        customScenarios: nextScenarios,
        activeStoryId: nextActiveId,
        clearActiveStoryId: nextActiveId == null,
        readingPrefs: nextPrefs,
        composerMode: nextComposer,
        clearPiContextUsage: activeStoryChanged,
        mediaRevision: _current.mediaRevision + 1,
      );
      _syncVisualStageForActiveStory();
      _soundscape?.syncGlobalSoundLibrary(nextGeneralAssets);
      _soundscape?.applyPreferences(
        muted: nextPrefs.soundscapeMuted,
        bgmVolume: nextPrefs.bgmVolume,
        ambVolume: nextPrefs.ambVolume,
        sfxVolume: nextPrefs.sfxVolume,
        voiceVolume: nextPrefs.voiceVolume,
      );
      _syncSoundscapeForActiveStory(forceRestore: true);
      _syncProactiveTicker();
      return true;
    } catch (e, s) {
      AppLogger.w('TextStudio external reload skipped: $e', 'TEXT_STUDIO');
      AppLogger.d('$s');
      return false;
    }
  }

  /// 为 Text Agent / 协作工具提供：按故事 ID 替换并落盘。
  void updateStoryById(
    String storyId,
    TextStory Function(TextStory current) transform, {
    bool touchUpdatedAt = true,
    bool independentOfTurn = false,
  }) {
    final target = _current.stories.where((s) => s.id == storyId).firstOrNull;
    if (target == null) return;
    final updated = transform(
      target,
    ).copyWith(updatedAt: touchUpdatedAt ? DateTime.now() : target.updatedAt);
    // Apply an independent, pure settings patch to both versions. Never copy
    // uncommitted blocks, GM state or lore into the rollback snapshot.
    final pending = _storage.pendingWorldTurn;
    if (independentOfTurn && pending != null && pending.story.id == storyId) {
      _storage.pendingWorldTurn = (
        story: transform(pending.story).copyWith(updatedAt: updated.updatedAt),
        lore: pending.lore,
      );
    }
    final nextStories = [
      for (final s in _current.stories) s.id == storyId ? updated : s,
    ];
    final modeChanged =
        storyId == _current.activeStoryId && target.mode != updated.mode;
    _current = _current.copyWith(
      stories: List.unmodifiable(nextStories),
      composerMode: modeChanged
          ? updated.composerModeFor(_current.composerMode)
          : null,
    );
    unawaited(
      _storage.saveStories(
        nextStories,
        lastActiveStoryId: _current.activeStoryId,
      ),
    );
  }
}
