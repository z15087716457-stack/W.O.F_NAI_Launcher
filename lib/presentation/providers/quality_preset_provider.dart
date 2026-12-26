import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/constants/api_constants.dart';
import '../../core/enums/quality_tag_preset.dart';
import '../../core/storage/local_storage_service.dart';
import '../../data/models/prompt/prompt_preset_mode.dart';
import '../../data/models/prompt_block/prompt_block.dart';
import 'prompt_block_library_provider.dart';

part 'quality_preset_provider.g.dart';

/// 质量词预设状态
class QualityPresetState {
  /// 当前预设模式
  final PromptPresetMode mode;

  /// 当前选中的自定义条目 ID（mode 为 custom 时有效）
  final String? customEntryId;

  /// 所有已添加的自定义条目 ID 列表（持久化保存）
  final List<String> customEntryIds;

  const QualityPresetState({
    this.mode = PromptPresetMode.naiDefault,
    this.customEntryId,
    this.customEntryIds = const [],
  });

  QualityPresetState copyWith({
    PromptPresetMode? mode,
    String? customEntryId,
    bool clearCustomEntryId = false,
    List<String>? customEntryIds,
  }) {
    return QualityPresetState(
      mode: mode ?? this.mode,
      customEntryId: clearCustomEntryId
          ? null
          : (customEntryId ?? this.customEntryId),
      customEntryIds: customEntryIds ?? this.customEntryIds,
    );
  }

  /// 是否使用自定义条目
  bool get isCustom => mode == PromptPresetMode.custom && customEntryId != null;

  /// 是否启用质量词（非 none 模式）
  bool get isEnabled => mode != PromptPresetMode.none;

  /// 当前原生质量词档位；自定义词只显式拼接，因此等效 None。
  QualityTagPreset get nativePreset => switch (mode) {
    PromptPresetMode.naiDefault => QualityTagPreset.standard,
    PromptPresetMode.naiLight => QualityTagPreset.light,
    PromptPresetMode.none || PromptPresetMode.custom => QualityTagPreset.none,
  };

  bool get usesNativePreset =>
      mode == PromptPresetMode.naiDefault || mode == PromptPresetMode.naiLight;

  /// 是否有已添加的自定义条目
  bool get hasCustomEntries => customEntryIds.isNotEmpty;
}

/// 质量词预设 Provider
@Riverpod(keepAlive: true)
class QualityPresetNotifier extends _$QualityPresetNotifier {
  LocalStorageService get _storage => ref.read(localStorageServiceProvider);
  ProviderSubscription<AsyncValue<PromptBlockLibraryState>>? _librarySub;

  void _ensureLibraryListener() {
    if (_librarySub != null) return;
    _librarySub = ref.listen<AsyncValue<PromptBlockLibraryState>>(
      promptBlockLibraryNotifierProvider,
      (_, next) {
        final library = next.valueOrNull;
        if (library == null) return;
        _pruneMissingCustomEntries(library);
      },
    );
  }

  @override
  QualityPresetState build() {
    ref.onDispose(() {
      _librarySub?.close();
      _librarySub = null;
    });
    final customIds = _storage.getQualityPresetCustomIds();
    final modeIndex = _storage.getQualityPresetMode();
    final customId = _storage.getQualityPresetCustomId();
    if (customIds.isNotEmpty || customId != null) {
      _ensureLibraryListener();
    }

    if (modeIndex > 0 || customId != null) {
      final safeIndex = modeIndex.clamp(0, PromptPresetMode.values.length - 1);
      return QualityPresetState(
        mode: PromptPresetMode.values[safeIndex],
        customEntryId: customId,
        customEntryIds: customIds,
      );
    }

    // 兼容旧格式：从 addQualityTags 布尔值迁移为 Standard/None。
    final oldEnabled = _storage.getAddQualityTags();
    return QualityPresetState(
      mode: oldEnabled ? PromptPresetMode.naiDefault : PromptPresetMode.none,
      customEntryIds: customIds,
    );
  }

  void _pruneMissingCustomEntries(PromptBlockLibraryState library) {
    final existingIds = state.customEntryIds
        .where((id) => library.blockById(id) != null)
        .toList();
    final activeMissing =
        state.customEntryId != null &&
        library.blockById(state.customEntryId!) == null;
    if (!activeMissing && existingIds.length == state.customEntryIds.length) {
      return;
    }
    state = activeMissing
        ? QualityPresetState(
            mode: PromptPresetMode.naiDefault,
            customEntryIds: existingIds,
          )
        : state.copyWith(customEntryIds: existingIds);
    _save();
  }

  /// 设置为 NAI Standard。
  void setNaiDefault() {
    state = state.copyWith(
      mode: PromptPresetMode.naiDefault,
      clearCustomEntryId: true,
    );
    _save();
  }

  /// 设置为 NAI Light。
  void setNaiLight() {
    state = state.copyWith(
      mode: PromptPresetMode.naiLight,
      clearCustomEntryId: true,
    );
    _save();
  }

  /// 设置为无
  void setNone() {
    state = state.copyWith(
      mode: PromptPresetMode.none,
      clearCustomEntryId: true,
    );
    _save();
  }

  /// 设置为自定义条目
  void setCustomEntry(String entryId) {
    final newIds = List<String>.from(state.customEntryIds);
    if (!newIds.contains(entryId)) {
      newIds.add(entryId);
    }

    state = QualityPresetState(
      mode: PromptPresetMode.custom,
      customEntryId: entryId,
      customEntryIds: newIds,
    );
    _save();
    _ensureLibraryListener();

    ref
        .read(promptBlockLibraryNotifierProvider.notifier)
        .incrementUseCount(entryId);
  }

  /// 切换到已添加的自定义条目
  void selectCustomEntry(String entryId) {
    if (!state.customEntryIds.contains(entryId)) return;
    state = state.copyWith(
      mode: PromptPresetMode.custom,
      customEntryId: entryId,
    );
    _save();
  }

  /// 从列表中删除自定义条目
  void removeCustomEntry(String entryId) {
    final newIds = List<String>.from(state.customEntryIds)..remove(entryId);

    if (state.customEntryId == entryId) {
      state = QualityPresetState(
        mode: PromptPresetMode.naiDefault,
        customEntryIds: newIds,
      );
    } else {
      state = state.copyWith(customEntryIds: newIds);
    }
    _save();
  }

  /// 保存到本地存储
  void _save() {
    _storage.setQualityPresetMode(state.mode.index);
    _storage.setQualityPresetCustomId(state.customEntryId);
    _storage.setQualityPresetCustomIds(state.customEntryIds);

    // 同步更新旧格式（Light/自定义在旧客户端中仍视为“已开启”）。
    _storage.setAddQualityTags(state.mode != PromptPresetMode.none);
  }

  /// 获取实际应用的质量词内容
  ///
  /// [model] 当前选择的模型
  /// 返回 null 表示不添加质量词
  String? getEffectiveContent(String model) {
    switch (state.mode) {
      case PromptPresetMode.naiDefault:
        return QualityTags.getQualityTags(model);
      case PromptPresetMode.naiLight:
        return QualityTags.getQualityTags(
          model,
          preset: QualityTagPreset.light,
        );
      case PromptPresetMode.none:
        return null;
      case PromptPresetMode.custom:
        if (state.customEntryId == null) return null;
        return ref
            .read(promptBlockLibraryNotifierProvider)
            .valueOrNull
            ?.blockById(state.customEntryId!)
            ?.content;
    }
  }
}

/// 当前选择的质量词自定义条目（块库中的对应块；旧词库条目带原 ID 迁入）
@riverpod
PromptBlock? currentQualityEntry(Ref ref) {
  final config = ref.watch(qualityPresetNotifierProvider);
  if (!config.isCustom) return null;

  return ref
      .watch(promptBlockLibraryNotifierProvider)
      .valueOrNull
      ?.blockById(config.customEntryId!);
}

/// 所有已添加的质量词自定义条目列表
@riverpod
List<PromptBlock> qualityCustomEntries(Ref ref) {
  final config = ref.watch(qualityPresetNotifierProvider);
  final library = ref.watch(promptBlockLibraryNotifierProvider).valueOrNull;
  if (library == null) return const [];

  return config.customEntryIds
      .map(library.blockById)
      .whereType<PromptBlock>()
      .toList();
}
