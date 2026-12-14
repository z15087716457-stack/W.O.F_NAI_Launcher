part of 'text_studio_provider.dart';

extension TextStudioLorebooks on TextStudioController {
  // ==================== LOREBOOK & SHARED GROUPS ====================
  void updateStoryLoreSettings({
    String? storyId,
    int? tokenBudget,
    int? scanDepth,
    bool? recursiveScanning,
  }) {
    final targetId = storyId ?? _current.activeStory?.id;
    if (targetId == null) return;
    updateStoryById(
      targetId,
      (s) => s.copyWith(
        loreTokenBudget: tokenBudget?.clamp(0, 65536),
        loreScanDepth: scanDepth?.clamp(1, 30),
        loreRecursiveScanning: recursiveScanning,
      ),
      touchUpdatedAt: false,
    );
  }

  TextLorebookEntry addLorebook({
    required String name,
    required List<String> keys,
    required String content,
    String? storyId,
    String? groupId,
    bool enabled = true,
    String category = LorebookCategories.uncategorized,
    String? iconName,
    LorebookTriggerMode triggerMode = LorebookTriggerMode.keyword,
    List<String> secondaryKeys = const [],
    LorebookSelectiveLogic selectiveLogic = LorebookSelectiveLogic.andAny,
    bool caseSensitive = false,
    bool matchWholeWords = false,
    bool useRegex = false,
    int priority = 100,
    int sticky = 0,
    int cooldown = 0,
    int delay = 0,
    bool excludeRecursion = false,
    bool preventRecursion = false,
    bool delayUntilRecursion = false,
    bool? highlightInProse,
  }) {
    final normalizedGroup = groupId?.trim().isNotEmpty == true ? groupId : null;
    final normalizedStory =
        normalizedGroup == null && storyId?.trim().isNotEmpty == true
        ? storyId
        : null;
    final entry = TextLorebookEntry(
      id: 'lore_${_uuid.v4()}',
      name: name.trim().isEmpty ? 'Untitled' : name.trim(),
      keys: List.unmodifiable(
        keys.map((k) => k.trim()).where((k) => k.isNotEmpty),
      ),
      content: content.trim(),
      enabled: enabled,
      storyId: normalizedStory,
      groupId: normalizedGroup,
      category: LorebookCategories.normalize(category),
      iconName: (iconName != null && iconName.trim().isNotEmpty)
          ? iconName.trim()
          : null,
      triggerMode: triggerMode,
      secondaryKeys: List.unmodifiable(
        secondaryKeys.map((k) => k.trim()).where((k) => k.isNotEmpty),
      ),
      selectiveLogic: selectiveLogic,
      caseSensitive: caseSensitive,
      matchWholeWords: matchWholeWords,
      useRegex: useRegex,
      priority: priority,
      sticky: sticky.clamp(0, 99),
      cooldown: cooldown.clamp(0, 99),
      delay: delay.clamp(0, 999),
      excludeRecursion: excludeRecursion,
      preventRecursion: preventRecursion,
      delayUntilRecursion: delayUntilRecursion,
      highlightInProse: highlightInProse,
    );
    final next = [entry, ..._current.lorebooks];
    _current = _current.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
    _ensureCategoryRegistered(
      storyId: normalizedStory,
      groupId: normalizedGroup,
      category: entry.category,
    );
    return entry;
  }

  void _ensureCategoryRegistered({
    String? storyId,
    String? groupId,
    required String category,
  }) {
    final norm = LorebookCategories.normalize(category);
    if (norm.isEmpty) return;
    if (groupId != null && groupId.isNotEmpty) {
      final group = _current.lorebookGroups
          .where((g) => g.id == groupId)
          .firstOrNull;
      if (group != null && !group.lorebookCategories.contains(norm)) {
        updateLorebookGroup(
          group.copyWith(
            lorebookCategories: List.unmodifiable([
              ...group.lorebookCategories,
              norm,
            ]),
          ),
        );
      }
      return;
    }
    if (storyId != null && storyId.isNotEmpty) {
      final story = _current.stories.where((s) => s.id == storyId).firstOrNull;
      if (story != null && !story.lorebookCategories.contains(norm)) {
        updateStoryById(
          storyId,
          (s) => s.copyWith(
            lorebookCategories: List.unmodifiable([
              ...s.lorebookCategories,
              norm,
            ]),
          ),
          touchUpdatedAt: false,
        );
      }
      return;
    }
    // 通用素材库（无 storyId 且无 groupId）
    if (!_current.generalAssets.lorebookCategories.contains(norm)) {
      _updateGeneralAssets(
        _current.generalAssets.copyWith(
          lorebookCategories: List.unmodifiable([
            ..._current.generalAssets.lorebookCategories,
            norm,
          ]),
        ),
      );
    }
  }

  /// 更新指定故事或共享世界观组的自由分类清单与分类图标，并同步应用重命名（更新词条分类）与删除（词条平滑回落未分类）。
  void updateLorebookCategories({
    String? storyId,
    String? groupId,
    required List<String> categories,
    Map<String, String>? categoryIcons,
    Map<String, String> renames = const {},
    Set<String> deleted = const {},
  }) {
    final normalizedCats = LorebookCategories.normalizeList(categories);
    final hasGroup = groupId != null && groupId.trim().isNotEmpty;
    final hasStory = !hasGroup && storyId != null && storyId.trim().isNotEmpty;

    Map<String, String> mergeIcons(Map<String, String> existing) {
      if (categoryIcons != null) {
        return LorebookCategories.normalizeIconMap(categoryIcons);
      }
      if (existing.isEmpty || (renames.isEmpty && deleted.isEmpty)) {
        return existing;
      }
      final next = <String, String>{};
      for (final entry in existing.entries) {
        if (deleted.contains(entry.key)) continue;
        final targetKey = renames[entry.key] ?? entry.key;
        final normKey = LorebookCategories.normalize(targetKey);
        if (normKey.isNotEmpty && entry.value.trim().isNotEmpty) {
          next[normKey] = entry.value.trim();
        }
      }
      return Map.unmodifiable(next);
    }

    if (hasGroup) {
      final group = _current.lorebookGroups
          .where((g) => g.id == groupId)
          .firstOrNull;
      if (group != null) {
        updateLorebookGroup(
          group.copyWith(
            lorebookCategories: normalizedCats,
            lorebookCategoryIcons: mergeIcons(group.lorebookCategoryIcons),
          ),
        );
      }
    } else if (hasStory) {
      updateStoryById(
        storyId,
        (s) => s.copyWith(
          lorebookCategories: normalizedCats,
          lorebookCategoryIcons: mergeIcons(s.lorebookCategoryIcons),
        ),
        touchUpdatedAt: false,
      );
    } else {
      _updateGeneralAssets(
        _current.generalAssets.copyWith(
          lorebookCategories: normalizedCats,
          lorebookCategoryIcons: mergeIcons(
            _current.generalAssets.lorebookCategoryIcons,
          ),
        ),
      );
    }

    if (renames.isEmpty && deleted.isEmpty) return;
    var changed = false;
    final nextLore = [
      for (final e in _current.lorebooks)
        () {
          final inScope = hasGroup
              ? e.groupId == groupId
              : (hasStory ? e.storyId == storyId : e.isUnassigned);
          if (!inScope || e.category.isEmpty) return e;
          if (renames.containsKey(e.category)) {
            final target = LorebookCategories.normalize(renames[e.category]);
            if (target != e.category) {
              changed = true;
              return e.copyWith(category: target);
            }
          } else if (deleted.contains(e.category)) {
            changed = true;
            return e.copyWith(category: LorebookCategories.uncategorized);
          }
          return e;
        }(),
    ];
    if (changed) {
      _current = _current.copyWith(lorebooks: List.unmodifiable(nextLore));
      unawaited(_storage.saveLorebooks(nextLore));
    }
  }

  void moveLorebook(String entryId, {String? storyId, String? groupId}) =>
      batchMoveLorebooks([entryId], storyId: storyId, groupId: groupId);

  void batchMoveLorebooks(
    Iterable<String> entryIds, {
    String? storyId,
    String? groupId,
  }) {
    final targets = entryIds.toSet();
    if (targets.isEmpty) return;
    final normalizedGroup = groupId?.trim().isNotEmpty == true ? groupId : null;
    final normalizedStory =
        normalizedGroup == null && storyId?.trim().isNotEmpty == true
        ? storyId
        : null;
    final next = [
      for (final e in _current.lorebooks)
        if (targets.contains(e.id))
          e.copyWith(
            storyId: normalizedStory,
            clearStoryId: normalizedStory == null,
            groupId: normalizedGroup,
            clearGroupId: normalizedGroup == null,
          )
        else
          e,
    ];
    _current = _current.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
  }

  TextLorebookGroup addLorebookGroup({
    required String name,
    String description = '',
    TextCodexPackKind kind = TextCodexPackKind.project,
    String? folderId,
  }) {
    final maxOrder = _current.lorebookGroups.fold<int>(
      -1,
      (m, g) => g.order > m ? g.order : m,
    );
    final group = TextLorebookGroup(
      id: 'lgrp_${_uuid.v4()}',
      name: name.trim().isEmpty ? 'Untitled Group' : name.trim(),
      description: description.trim(),
      kind: kind,
      folderId: (folderId != null && folderId.trim().isNotEmpty)
          ? folderId.trim()
          : null,
      order: maxOrder + 1,
      createdAt: DateTime.now(),
    );
    final next = [..._current.lorebookGroups, group];
    _current = _current.copyWith(lorebookGroups: List.unmodifiable(next));
    unawaited(_storage.saveLorebookGroups(next));
    return group;
  }

  /// 将「轻量世界书」无损升级为「完整设定项目」（解锁场景背景/音频/关联角色模块）。
  void saveLooseWorld(GameWorld book) {
    updateLorebookCategories(
      categories: book.labels,
      categoryIcons: book.icons,
    );
    final next = [
      ...book.entries,
      for (final entry in _current.lorebooks)
        if (!entry.isUnassigned) entry,
    ];
    _current = _current.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
  }

  TextLorebookGroup saveWorldBook(
    String name,
    GameWorld source, {
    String? original,
  }) {
    final shared = original != null
        ? _current.lorebookGroups.firstWhere((g) => g.id == original)
        : addLorebookGroup(name: name, kind: TextCodexPackKind.lorebook);
    final updated = shared.copyWith(
      lorebookCategories: source.labels,
      lorebookCategoryIcons: {...source.icons},
    );
    updateLorebookGroup(updated);
    final entries = [
      for (final e in source.resolved)
        e.copyWith(
          id: original == null ? 'lore_${_uuid.v4()}' : e.id,
          groupId: shared.id,
        ),
      for (final e in _current.lorebooks)
        if (e.groupId != shared.id) e,
    ];
    _current = _current.copyWith(lorebooks: List.unmodifiable(entries));
    unawaited(_storage.saveLorebooks(entries));
    return updated;
  }

  void upgradeLorebookGroupToProject(String groupId) {
    final group = _current.lorebookGroups
        .where((g) => g.id == groupId)
        .firstOrNull;
    if (group == null || group.isFullProject) return;
    updateLorebookGroup(group.copyWith(kind: TextCodexPackKind.project));
  }

  void setWorldGroupDefaultBackdrop(String groupId, String? backdropId) {
    final group = _current.lorebookGroups
        .where((g) => g.id == groupId)
        .firstOrNull;
    if (group == null) return;
    final clean = backdropId?.trim();
    updateLorebookGroup(
      group.copyWith(
        defaultBackdropId: clean,
        clearDefaultBackdropId: clean == null || clean.isEmpty,
      ),
    );
    if (_current.activeStory?.attachedLoreGroupIds.contains(groupId) == true) {
      _syncVisualStageForActiveStory();
    }
  }

  // ==================== CODEX FOLDERS & PACK ORDERING (#11) ====================

  TextCodexFolder createCodexFolder(String name) {
    final maxOrder = _current.codexFolders.fold<int>(
      -1,
      (m, f) => f.order > m ? f.order : m,
    );
    final folder = TextCodexFolder(
      id: 'cfld_${_uuid.v4()}',
      name: name.trim().isEmpty ? '新文件夹' : name.trim(),
      order: maxOrder + 1,
      createdAt: DateTime.now(),
    );
    final next = [..._current.codexFolders, folder];
    _current = _current.copyWith(codexFolders: List.unmodifiable(next));
    unawaited(_storage.saveCodexFolders(next));
    return folder;
  }

  void updateCodexFolder(String folderId, {String? name, bool? collapsed}) {
    final next = [
      for (final f in _current.codexFolders)
        if (f.id == folderId)
          f.copyWith(
            name: (name != null && name.trim().isNotEmpty)
                ? name.trim()
                : f.name,
            collapsed: collapsed ?? f.collapsed,
          )
        else
          f,
    ];
    _current = _current.copyWith(codexFolders: List.unmodifiable(next));
    unawaited(_storage.saveCodexFolders(next));
  }

  void deleteCodexFolder(String folderId) {
    final nextFolders = _current.codexFolders
        .where((f) => f.id != folderId)
        .toList();
    var groupsChanged = false;
    final nextGroups = [
      for (final g in _current.lorebookGroups)
        if (g.folderId == folderId)
          (() {
            groupsChanged = true;
            return g.copyWith(clearFolderId: true);
          })()
        else
          g,
    ];
    _current = _current.copyWith(
      codexFolders: List.unmodifiable(nextFolders),
      lorebookGroups: groupsChanged
          ? List.unmodifiable(nextGroups)
          : _current.lorebookGroups,
    );
    unawaited(_storage.saveCodexFolders(nextFolders));
    if (groupsChanged) {
      unawaited(_storage.saveLorebookGroups(nextGroups));
    }
  }

  void moveLorebookGroupToFolder(String groupId, String? folderId) {
    final cleanFolder =
        (folderId != null &&
            folderId.trim().isNotEmpty &&
            _current.codexFolders.any((f) => f.id == folderId.trim()))
        ? folderId.trim()
        : null;
    final next = [
      for (final g in _current.lorebookGroups)
        if (g.id == groupId)
          g.copyWith(folderId: cleanFolder, clearFolderId: cleanFolder == null)
        else
          g,
    ];
    _current = _current.copyWith(lorebookGroups: List.unmodifiable(next));
    unawaited(_storage.saveLorebookGroups(next));
  }

  /// 按指定 ID 顺序重排设定包（可选同步设置拖放后的目标文件夹）。
  void reorderLorebookGroups(
    List<String> orderedGroupIds, {
    String? movedGroupId,
    String? targetFolderId,
    bool updateMovedFolder = false,
  }) {
    final byId = {for (final g in _current.lorebookGroups) g.id: g};
    final result = <TextLorebookGroup>[];
    final seen = <String>{};
    for (final id in orderedGroupIds) {
      final g = byId[id];
      if (g == null || !seen.add(id)) continue;
      final adjusted = (updateMovedFolder && id == movedGroupId)
          ? g.copyWith(
              folderId: targetFolderId,
              clearFolderId: targetFolderId == null || targetFolderId.isEmpty,
            )
          : g;
      result.add(adjusted.copyWith(order: result.length));
    }
    for (final g in _current.lorebookGroups) {
      if (seen.add(g.id)) {
        result.add(g.copyWith(order: result.length));
      }
    }
    _current = _current.copyWith(lorebookGroups: List.unmodifiable(result));
    unawaited(_storage.saveLorebookGroups(result));
  }

  void reorderCodexFolders(List<String> orderedFolderIds) {
    final byId = {for (final f in _current.codexFolders) f.id: f};
    final result = <TextCodexFolder>[];
    final seen = <String>{};
    for (final id in orderedFolderIds) {
      final f = byId[id];
      if (f == null || !seen.add(id)) continue;
      result.add(f.copyWith(order: result.length));
    }
    for (final f in _current.codexFolders) {
      if (seen.add(f.id)) {
        result.add(f.copyWith(order: result.length));
      }
    }
    _current = _current.copyWith(codexFolders: List.unmodifiable(result));
    unawaited(_storage.saveCodexFolders(result));
  }

  /// 本会话局部排除/恢复某个已挂载设定包中的单项素材（#8：不污染设定库母包）。
  void toggleStoryGroupExclusion(
    String storyId,
    String groupId, {
    String? backdropId,
    String? audioId,
    String? personaId,
    String? lorebookId,
  }) {
    updateStoryById(storyId, (s) {
      final cur = s.exclusionsForGroup(groupId);
      Set<String> toggle(Set<String> base, String? id) {
        if (id == null || id.isEmpty) return base;
        final copy = {...base};
        if (!copy.remove(id)) copy.add(id);
        return Set.unmodifiable(copy);
      }

      final nextExcl = cur.copyWith(
        backdropIds: toggle(cur.backdropIds, backdropId),
        audioIds: toggle(cur.audioIds, audioId),
        personaIds: toggle(cur.personaIds, personaId),
        lorebookIds: toggle(cur.lorebookIds, lorebookId),
      );
      final map = Map<String, TextStoryPackExclusions>.from(
        s.attachedGroupExclusions,
      );
      if (nextExcl.isEmpty) {
        map.remove(groupId);
      } else {
        map[groupId] = nextExcl;
      }
      return s.copyWith(attachedGroupExclusions: Map.unmodifiable(map));
    });
    if (storyId == _current.activeStoryId) {
      _syncSoundscapeForActiveStory(forceRestore: false);
      _syncVisualStageForActiveStory();
    }
  }

  void resetStoryGroupExclusions(String storyId, String groupId) {
    updateStoryById(storyId, (s) {
      if (!s.attachedGroupExclusions.containsKey(groupId)) return s;
      final map = Map<String, TextStoryPackExclusions>.from(
        s.attachedGroupExclusions,
      )..remove(groupId);
      return s.copyWith(attachedGroupExclusions: Map.unmodifiable(map));
    });
    if (storyId == _current.activeStoryId) {
      _syncSoundscapeForActiveStory(forceRestore: false);
      _syncVisualStageForActiveStory();
    }
  }

  void updateLorebookGroup(TextLorebookGroup updated) {
    final next = [
      for (final g in _current.lorebookGroups) g.id == updated.id ? updated : g,
    ];
    _current = _current.copyWith(lorebookGroups: List.unmodifiable(next));
    unawaited(_storage.saveLorebookGroups(next));
  }

  void deleteLorebookGroup(String groupId) {
    final removedGroup = _current.lorebookGroups
        .where((g) => g.id == groupId)
        .firstOrNull;
    final nextGroups = _current.lorebookGroups
        .where((g) => g.id != groupId)
        .toList();
    final removedAudioIds = <String>{
      if (removedGroup != null)
        for (final a in removedGroup.customAudioEntries) ...[a.id, a.customRef],
    };
    // 解除故事挂载、排除项与引用资产并将该组词条退回未归类池，防止遗留悬空引用
    final nextStories = [
      for (final s in _current.stories)
        if (s.attachedLoreGroupIds.contains(groupId) ||
            s.attachedGroupExclusions.containsKey(groupId)) ...[
          () {
            final nextAttached = s.attachedLoreGroupIds
                .where((id) => id != groupId)
                .toList(growable: false);
            final nextExclusions = Map<String, TextStoryPackExclusions>.from(
              s.attachedGroupExclusions,
            )..remove(groupId);
            final stripped = s.copyWith(
              attachedLoreGroupIds: List.unmodifiable(nextAttached),
              attachedGroupExclusions: Map.unmodifiable(nextExclusions),
            );
            final remainingBackdrops = stripped.resolveEffectiveBackdrops(
              lorebookGroups: nextGroups,
              generalAssets: _current.generalAssets,
            );
            final remainingEntities = stripped.resolveEffectiveStageEntities(
              _current.personas,
              lorebookGroups: nextGroups,
            );
            final remainingAudio = {
              for (final a in stripped.resolveEffectiveAudioEntries(
                lorebookGroups: nextGroups,
                generalAssets: _current.generalAssets,
              )) ...[a.id, a.customRef],
            };
            final staleAudio = removedAudioIds.difference(remainingAudio);
            final clearDefBg =
                stripped.defaultBackdropId != null &&
                !remainingBackdrops.any(
                  (b) => b.id == stripped.defaultBackdropId,
                );
            final nextAmb = staleAudio.isEmpty
                ? stripped.stageState.ambLayers
                : stripped.stageState.ambLayers
                      .where((l) => !staleAudio.contains(l.id))
                      .toList(growable: false);
            final clearBgm =
                stripped.stageState.activeBgm != null &&
                staleAudio.contains(stripped.stageState.activeBgm!.id);
            return stripped.copyWith(
              clearDefaultBackdropId: clearDefBg,
              stageState: stripped.stageState.copyWith(
                ambLayers: List.unmodifiable(nextAmb),
                clearActiveBgm: clearBgm,
                visualStage: stripped.stageState.visualStage.pruneMissingAssets(
                  entities: remainingEntities,
                  backdrops: remainingBackdrops,
                ),
              ),
            );
          }(),
        ] else
          s,
    ];
    final nextLore = [
      for (final e in _current.lorebooks)
        e.groupId == groupId ? e.copyWith(clearGroupId: true) : e,
    ];
    var scenariosChanged = false;
    final nextScenarios = [
      for (final scn in _current.customScenarios)
        if (scn.linkedLoreGroupId == groupId) ...[
          () {
            scenariosChanged = true;
            return scn.copyWith(clearLinkedLoreGroupId: true);
          }(),
        ] else
          scn,
    ];
    _current = _current.copyWith(
      lorebookGroups: List.unmodifiable(nextGroups),
      stories: List.unmodifiable(nextStories),
      lorebooks: List.unmodifiable(nextLore),
      customScenarios: scenariosChanged
          ? List.unmodifiable(nextScenarios)
          : _current.customScenarios,
    );
    unawaited(_storage.saveLorebookGroups(nextGroups));
    unawaited(
      _storage.saveStories(
        nextStories,
        lastActiveStoryId: _current.activeStoryId,
      ),
    );
    unawaited(_storage.saveLorebooks(nextLore));
    if (scenariosChanged) {
      unawaited(_storage.saveCustomScenarios(nextScenarios));
    }
    unawaited(_storage.deleteWorldGroupAssetsDir(groupId));
    unawaited(_soundscape?.stopPreview());
    _syncSoundscapeForActiveStory(forceRestore: true);
    _syncVisualStageForActiveStory();
  }

  void toggleStoryAttachedLoreGroup(String storyId, String groupId) {
    updateStoryById(storyId, (s) {
      final attached = s.attachedLoreGroupIds.contains(groupId);
      final next = attached
          ? s.attachedLoreGroupIds.where((id) => id != groupId).toList()
          : [...s.attachedLoreGroupIds, groupId];
      return s.copyWith(attachedLoreGroupIds: List.unmodifiable(next));
    });
    if (storyId == _current.activeStoryId) {
      _syncSoundscapeForActiveStory(forceRestore: false);
      _syncVisualStageForActiveStory();
    }
  }

  /// 按故事显式勾选/取消启用全局「通用素材库」（场景背景 + 音乐音频；默认关闭避免跨题材串味）。
  void toggleStoryUseGeneralAssets(String storyId) {
    final target = _current.stories.where((s) => s.id == storyId).firstOrNull;
    if (target == null || target.isOfficialEngine) return;
    updateStoryById(
      storyId,
      (s) => s.copyWith(useGeneralAssets: !s.useGeneralAssets),
      touchUpdatedAt: false,
    );
    if (storyId == _current.activeStoryId) {
      _syncSoundscapeForActiveStory(forceRestore: false);
      _syncVisualStageForActiveStory();
    }
  }

  /// 设置或清除故事默认开场背景图 ID。
  void setStoryDefaultBackdrop(String storyId, String? backdropId) {
    final target = _current.stories.where((s) => s.id == storyId).firstOrNull;
    if (target == null || target.isOfficialEngine) return;
    final clean = backdropId?.trim();
    final clear =
        clean == null || clean.isEmpty || target.defaultBackdropId == clean;
    updateStoryById(
      storyId,
      (s) => s.copyWith(
        defaultBackdropId: clear ? null : clean,
        clearDefaultBackdropId: clear,
      ),
      touchUpdatedAt: false,
    );
    if (storyId == _current.activeStoryId) {
      _syncVisualStageForActiveStory();
    }
  }

  /// 切换共享世界观组的常驻角色 / 实体关联（挂载该世界观组的故事会自动带入这些角色）。
  void toggleWorldGroupPersona(String groupId, String personaId) {
    final group = _current.lorebookGroups
        .where((g) => g.id == groupId)
        .firstOrNull;
    if (group == null) return;
    final linked = group.linkedPersonaIds.contains(personaId);
    final nextIds = linked
        ? group.linkedPersonaIds.where((id) => id != personaId).toList()
        : [...group.linkedPersonaIds, personaId];
    updateLorebookGroup(
      group.copyWith(linkedPersonaIds: List.unmodifiable(nextIds)),
    );
    if (_current.activeStory?.attachedLoreGroupIds.contains(groupId) == true) {
      _syncVisualStageForActiveStory();
    }
  }

  void updateLorebook(TextLorebookEntry updated) {
    final normalized = updated.copyWith(
      category: LorebookCategories.normalize(updated.category),
    );
    final next = [
      for (final e in _current.lorebooks)
        e.id == normalized.id ? normalized : e,
    ];
    _current = _current.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
    _ensureCategoryRegistered(
      storyId: normalized.storyId,
      groupId: normalized.groupId,
      category: normalized.category,
    );
  }

  void toggleLorebook(String id) {
    final next = [
      for (final e in _current.lorebooks)
        e.id == id ? e.copyWith(enabled: !e.enabled) : e,
    ];
    _current = _current.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
  }

  /// 批量新增世界书词条（一次原子写盘，供 Text Agent 模组构筑使用）。
  List<TextLorebookEntry> batchAddLorebooks(
    List<
      ({
        String name,
        List<String> keys,
        String content,
        bool enabled,
        String? storyId,
        String? groupId,
      })
    >
    items,
  ) {
    final created = <TextLorebookEntry>[];
    for (final item in items) {
      final gid = item.groupId?.trim().isNotEmpty == true
          ? item.groupId!.trim()
          : null;
      final sid = gid == null && item.storyId?.trim().isNotEmpty == true
          ? item.storyId!.trim()
          : null;
      created.add(
        TextLorebookEntry(
          id: 'lore_${_uuid.v4()}',
          name: item.name.trim().isEmpty ? 'Untitled' : item.name.trim(),
          keys: List.unmodifiable(
            item.keys.map((k) => k.trim()).where((k) => k.isNotEmpty),
          ),
          content: item.content.trim(),
          enabled: item.enabled,
          storyId: sid,
          groupId: gid,
        ),
      );
    }
    if (created.isEmpty) return const [];
    final next = [...created, ..._current.lorebooks];
    _current = _current.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
    return List.unmodifiable(created);
  }

  void deleteLorebook(String id) {
    final next = _current.lorebooks.where((e) => e.id != id).toList();
    _current = _current.copyWith(lorebooks: List.unmodifiable(next));
    unawaited(_storage.saveLorebooks(next));
  }
}
