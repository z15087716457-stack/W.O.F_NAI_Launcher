import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/services/desktop_app_shutdown_service.dart';
import '../../data/models/character/character_prompt.dart';
import '../../data/repositories/character_prompt_repository.dart';
import 'pill_workspace_provider.dart';

part 'character_prompt_provider.g.dart';

/// 多角色提示词状态管理 Provider
///
/// 管理多角色提示词配置，包括添加、删除、更新、重排序等操作。
/// 数据自动持久化到本地存储。
///
/// Requirements: 1.4
@Riverpod(keepAlive: true)
class CharacterPromptNotifier extends _$CharacterPromptNotifier {
  late CharacterPromptRepository _repository;
  Future<void>? _saveInFlight;
  int _saveGeneration = 0;
  bool _isDisposed = false;

  @override
  CharacterPromptConfig build() {
    _isDisposed = false;
    _repository = ref.read(characterPromptRepositoryProvider);
    final unregisterShutdown = DesktopAppShutdownService.registerCleanup(
      flushPendingSave,
      name: 'Character prompt',
    );
    ref.onDispose(() {
      _isDisposed = true;
      unregisterShutdown();
    });
    // 同步加载配置（应用启动时 Hive box 已打开）
    final loaded = _repository.load();
    final normalized = loaded.normalizeCustomPositions();
    if (normalized != loaded) {
      unawaited(_enqueueSave(normalized));
    }
    return normalized;
  }

  /// 串行保存配置到本地存储：合并被取代的中间快照，避免慢写覆盖新状态。
  Future<void> _enqueueSave(CharacterPromptConfig snapshot) {
    final generation = ++_saveGeneration;
    final previous = _saveInFlight;
    Future<void> run() async {
      if (_saveGeneration != generation) return;
      await _repository.save(snapshot);
    }

    final next =
        (previous == null
                ? run()
                : previous.catchError((Object _) {}).then((_) => run()))
            .catchError((Object _) {});
    _saveInFlight = next;
    next.whenComplete(() {
      if (identical(_saveInFlight, next)) {
        _saveInFlight = null;
      }
    });
    return next;
  }

  /// 保存配置到本地存储
  Future<void> _saveConfig() => _enqueueSave(state);

  /// 等待在途角色配置写盘完成（供退出/重启前收尾调用，不重复发起写入）。
  Future<void> flushPendingSave() async {
    while (true) {
      final pending = _saveInFlight;
      if (pending != null) {
        await pending;
        continue;
      }
      if (!_isDisposed && ref.exists(pillWorkspaceStorageProvider)) {
        await ref.read(pillWorkspaceStorageProvider).flush();
        if (_saveInFlight != null) continue;
      }
      return;
    }
  }

  /// 添加新角色
  ///
  /// [gender] 角色性别
  /// [name] 用户角色名称；未指定时保留空值，界面显示占位序号
  /// [prompt] 正向提示词，为空时根据性别生成默认值
  /// [thumbnailPath] 缩略图路径（词库导入时）
  ///
  /// Requirements: 1.2, 1.3
  void addCharacter(
    CharacterGender gender, {
    String? name,
    String? prompt,
    String? thumbnailPath,
  }) {
    state = state.addCharacter(
      gender: gender,
      name: name,
      prompt: prompt,
      thumbnailPath: thumbnailPath,
    );
    _saveConfig();
  }

  /// 移除角色
  ///
  /// [id] 要移除的角色ID
  ///
  /// Requirements: 4.2
  void removeCharacter(String id) {
    state = state.removeCharacter(id);
    _saveConfig();
    _deletePillLanes({id});
  }

  /// 清理被移除角色的药丸 lane 存档（P3：正/负两个 scope）。
  void _deletePillLanes(Set<String> characterIds) {
    if (characterIds.isEmpty) return;
    final storage = ref.read(pillWorkspaceStorageProvider);
    for (final id in characterIds) {
      unawaited(storage.deleteScope(PillScopes.charPos(id)));
      unawaited(storage.deleteScope(PillScopes.charNeg(id)));
      // 同步摘除活跃 lane 注册表，roll 协调器不再枚举已删角色
      PillWorkspaceNotifier.forgetScope(PillScopes.charPos(id));
      PillWorkspaceNotifier.forgetScope(PillScopes.charNeg(id));
    }
  }

  /// 同步外部角色正文更新到已挂载或磁盘已有存档的药丸 lane：
  /// - 仅在正向或负向正文实际变化时触发，单纯改名/启用/性别/位置变更绝不触碰药丸文档；
  /// - 走 `syncFromPlainText`：投影等价时完整保留结构化文档并清空过期待同步标记，
  ///   防止失焦微任务或重启重挂编辑器时旧投影反覆写外部编辑。
  void _syncCharacterPillLanes(
    CharacterPrompt? previous,
    CharacterPrompt next,
  ) {
    final posChanged = previous == null || previous.prompt != next.prompt;
    final negChanged =
        previous == null || previous.negativePrompt != next.negativePrompt;
    if (!posChanged && !negChanged) return;
    if (posChanged) {
      _syncPillLaneIfTracked(PillScopes.charPos(next.id), next.prompt);
    }
    if (negChanged) {
      _syncPillLaneIfTracked(PillScopes.charNeg(next.id), next.negativePrompt);
    }
  }

  void _syncPillLaneIfTracked(String scope, String text) {
    final provider = pillWorkspaceProvider(scope);
    if (ref.exists(provider)) {
      ref.read(provider.notifier).syncFromPlainText(text);
      return;
    }
    final storage = ref.read(pillWorkspaceStorageProvider);
    if (storage.tryLoadSync(scope) == null) return;
    ref.read(provider.notifier).syncFromPlainText(text);
  }

  /// 更新角色
  ///
  /// [character] 更新后的角色数据
  /// [syncPillLanes] 外部修改角色正文时同步药丸 lane；来自药丸投影回写时传 false 避免回环。
  ///
  /// Requirements: 2.2, 2.3, 2.4, 2.5
  void updateCharacter(CharacterPrompt character, {bool syncPillLanes = true}) {
    final previous = state.findCharacterById(character.id);
    state = state.updateCharacter(character).normalizeCustomPositions();
    _saveConfig();
    if (syncPillLanes && previous != null) {
      final updated = state.findCharacterById(character.id);
      if (updated != null) {
        _syncCharacterPillLanes(previous, updated);
      }
    }
  }

  /// 重新排序角色
  ///
  /// [oldIndex] 原位置索引
  /// [newIndex] 新位置索引
  ///
  /// Requirements: 4.1, 4.3
  void reorderCharacters(int oldIndex, int newIndex) {
    state = state.reorderCharacters(oldIndex, newIndex);
    _saveConfig();
  }

  /// 设置全局AI选择位置
  ///
  /// [value] 是否启用全局AI选择
  ///
  /// Requirements: 3.4
  void setGlobalAiChoice(bool value) {
    var newState = state.copyWith(globalAiChoice: value);

    // 当关闭全局AI选择时，为未设置位置的角色智能分配位置
    if (!value) {
      newState = newState.normalizeCustomPositions();
    }

    state = newState;
    _saveConfig();
  }

  /// 清空所有角色
  ///
  /// Requirements: 4.4
  void clearAllCharacters() {
    final removedIds = state.characters.map((c) => c.id).toSet();
    state = state.clearAllCharacters();
    _saveConfig();
    _deletePillLanes(removedIds);
  }

  /// 清空所有角色（别名）
  void clearAll() => clearAllCharacters();

  /// 替换所有角色
  ///
  /// 用于随机生成时一次性设置所有角色
  void replaceAll(List<CharacterPrompt> characters) {
    final previousById = {for (final c in state.characters) c.id: c};
    final removedIds = previousById.keys.toSet()
      ..removeAll(characters.map((c) => c.id));
    state = CharacterPromptConfig(
      characters: characters,
      globalAiChoice: state.globalAiChoice,
    ).normalizeCustomPositions();
    _saveConfig();
    _deletePillLanes(removedIds);
    for (final next in state.characters) {
      _syncCharacterPillLanes(previousById[next.id], next);
    }
  }

  /// Restores metadata and global coordinate mode as well as character text.
  /// Call only after the complete snapshot has been validated and backed up.
  void restoreAgentSnapshot(CharacterPromptConfig config) {
    final previousById = {for (final c in state.characters) c.id: c};
    final removedIds = previousById.keys.toSet()
      ..removeAll(config.characters.map((c) => c.id));
    state = config;
    _saveConfig();
    _deletePillLanes(removedIds);
    for (final next in state.characters) {
      _syncCharacterPillLanes(previousById[next.id], next);
    }
  }

  /// 追加多个角色并保留现有角色及其位置设置。
  void appendAll(List<CharacterPrompt> characters) {
    if (characters.isEmpty) return;
    final previousById = {for (final c in state.characters) c.id: c};
    state = state.copyWith(characters: [...state.characters, ...characters]);
    _saveConfig();
    for (final next in characters) {
      _syncCharacterPillLanes(previousById[next.id], next);
    }
  }

  /// 向上移动角色
  ///
  /// [index] 当前位置索引
  void moveCharacterUp(int index) {
    if (index > 0) {
      reorderCharacters(index, index - 1);
    }
  }

  /// 向下移动角色
  ///
  /// [index] 当前位置索引
  void moveCharacterDown(int index) {
    if (index < state.characters.length - 1) {
      reorderCharacters(index, index + 2);
    }
  }

  /// 切换角色启用状态
  ///
  /// [id] 角色ID
  void toggleCharacterEnabled(String id) {
    final character = state.findCharacterById(id);
    if (character != null) {
      updateCharacter(character.copyWith(enabled: !character.enabled));
    }
  }
}

/// 当前选中的角色ID Provider
///
/// 用于跟踪编辑器中当前选中的角色
///
/// Requirements: 2.1
@riverpod
class SelectedCharacterId extends _$SelectedCharacterId {
  @override
  String? build() => null;

  /// 选择角色
  void select(String? id) {
    state = id;
  }

  /// 清除选择
  void clear() {
    state = null;
  }
}

/// 便捷 Provider：获取角色列表
@riverpod
List<CharacterPrompt> characterList(Ref ref) {
  final config = ref.watch(characterPromptNotifierProvider);
  return config.characters;
}

/// 便捷 Provider：获取角色数量
@riverpod
int characterCount(Ref ref) {
  final config = ref.watch(characterPromptNotifierProvider);
  return config.characters.length;
}

/// 便捷 Provider：获取启用的角色数量
@riverpod
int enabledCharacterCount(Ref ref) {
  final config = ref.watch(characterPromptNotifierProvider);
  return config.characters.where((c) => c.enabled).length;
}

/// 便捷 Provider：获取当前选中的角色
@riverpod
CharacterPrompt? selectedCharacter(Ref ref) {
  final config = ref.watch(characterPromptNotifierProvider);
  final selectedId = ref.watch(selectedCharacterIdProvider);

  if (selectedId == null) return null;
  return config.findCharacterById(selectedId);
}

/// 便捷 Provider：获取全局AI选择状态
@riverpod
bool globalAiChoice(Ref ref) {
  final config = ref.watch(characterPromptNotifierProvider);
  return config.globalAiChoice;
}

/// 便捷 Provider：生成NAI格式提示词
@riverpod
String characterNaiPrompt(Ref ref) {
  final config = ref.watch(characterPromptNotifierProvider);
  return config.toNaiPrompt();
}

/// 便捷 Provider：检查是否有角色
@riverpod
bool hasCharacters(Ref ref) {
  final config = ref.watch(characterPromptNotifierProvider);
  return config.characters.isNotEmpty;
}
