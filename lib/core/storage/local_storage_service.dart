import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../constants/storage_keys.dart';

part 'local_storage_service.g.dart';

/// 本地存储服务 - 存储非敏感配置数据
class LocalStorageService {
  /// 获取已打开的 settings box (在 main.dart 中预先打开)
  Box get _settingsBox => Hive.box(StorageKeys.settingsBox);

  /// 获取已打开的 history box (在 main.dart 中预先打开)
  Box get _historyBox => Hive.box(StorageKeys.historyBox);

  /// 初始化存储 (boxes 已在 main.dart 中打开，此方法保留兼容性)
  Future<void> init() async {
    // Boxes 已在 main.dart 中预先打开
  }

  // ==================== Settings ====================

  /// 获取设置值
  T? getSetting<T>(String key, {T? defaultValue}) {
    if (!Hive.isBoxOpen(StorageKeys.settingsBox)) {
      return defaultValue;
    }
    return _settingsBox.get(key, defaultValue: defaultValue) as T?;
  }

  /// 保存设置值
  Future<void> setSetting<T>(String key, T value) async {
    await _settingsBox.put(key, value);
  }

  /// 删除设置
  Future<void> deleteSetting(String key) async {
    await _settingsBox.delete(key);
  }

  // ==================== Theme ====================

  /// Follow the system until explicitly chosen; legacy indices stay untouched.
  String getStudioThemeMode() =>
      getSetting<String>(StorageKeys.studioThemeMode, defaultValue: 'system') ??
      'system';

  Future<void> setStudioThemeMode(String mode) =>
      setSetting(StorageKeys.studioThemeMode, mode);

  /// 获取风格类型索引
  int getThemeIndex() {
    // 默认值 0 对应 AppStyle.grungeCollage (拼贴朋克风格)
    return getSetting<int>(StorageKeys.themeType, defaultValue: 0) ?? 0;
  }

  /// 保存主题类型索引
  Future<void> setThemeIndex(int index) async {
    await setSetting(StorageKeys.themeType, index);
  }

  // ==================== Font ====================

  /// 获取字体名称
  String getFontFamily() {
    return getSetting<String>(StorageKeys.fontFamily, defaultValue: 'system') ??
        'system';
  }

  /// 保存字体名称
  Future<void> setFontFamily(String fontFamily) async {
    await setSetting(StorageKeys.fontFamily, fontFamily);
  }

  /// 获取字体缩放比例 (默认 1.0)
  double getFontScale() {
    final value = getSetting(StorageKeys.fontScale);
    if (value == null) return 1.0;
    // 处理可能存储为 int 的情况
    if (value is int) return value.toDouble();
    if (value is double) return value;
    return 1.0;
  }

  /// 保存字体缩放比例
  Future<void> setFontScale(double scale) async {
    await setSetting(StorageKeys.fontScale, scale);
  }

  // ==================== Locale ====================

  /// 获取语言代码
  String getLocaleCode() {
    return getSetting<String>(StorageKeys.locale, defaultValue: 'zh') ?? 'zh';
  }

  /// 保存语言代码
  Future<void> setLocaleCode(String code) async {
    await setSetting(StorageKeys.locale, code);
  }

  // ==================== Navigation ====================

  /// 获取桌面主导航栏展开状态（默认收起）
  bool getMainNavRailExpanded() {
    return getSetting<bool>(
          StorageKeys.mainNavRailExpanded,
          defaultValue: false,
        ) ??
        false;
  }

  /// 保存桌面主导航栏展开状态
  Future<void> setMainNavRailExpanded(bool expanded) async {
    await setSetting(StorageKeys.mainNavRailExpanded, expanded);
  }

  List<String> getMainNavHiddenBranches() =>
      (getSetting<List<dynamic>>(StorageKeys.mainNavHiddenBranches) ?? const [])
          .whereType<String>()
          .toList(growable: false);

  Future<void> setMainNavHiddenBranches(List<String> branches) =>
      setSetting(StorageKeys.mainNavHiddenBranches, branches);

  bool getMainNavCtrlNumbers() =>
      getSetting<bool>(StorageKeys.mainNavCtrlNumbers, defaultValue: true) ??
      true;

  Future<void> setMainNavCtrlNumbers(bool enabled) =>
      setSetting(StorageKeys.mainNavCtrlNumbers, enabled);

  bool getMainNavCtrlHintSeen() =>
      getSetting<bool>(StorageKeys.mainNavCtrlHintSeen, defaultValue: false) ??
      false;

  Future<void> setMainNavCtrlHintSeen(bool seen) =>
      setSetting(StorageKeys.mainNavCtrlHintSeen, seen);

  // ==================== Diagnostics ====================

  /// 获取是否记录文件日志 (默认关闭)
  bool getFileLoggingEnabled() {
    return getSetting<bool>(
          StorageKeys.fileLoggingEnabled,
          defaultValue: false,
        ) ??
        false;
  }

  /// 保存是否记录文件日志
  Future<void> setFileLoggingEnabled(bool value) async {
    await setSetting(StorageKeys.fileLoggingEnabled, value);
  }

  // ==================== Default Generation Params ====================

  /// 获取默认模型
  String getDefaultModel() {
    return getSetting<String>(
          StorageKeys.defaultModel,
          defaultValue: 'nai-diffusion-4-5-full',
        ) ??
        'nai-diffusion-4-5-full';
  }

  /// 保存默认模型
  Future<void> setDefaultModel(String model) async {
    await setSetting(StorageKeys.defaultModel, model);
  }

  /// 获取模型模式（false=Anime, true=Furry；官网 modelMode）
  bool getDefaultModelMode() {
    return getSetting<bool>(
          StorageKeys.defaultModelMode,
          defaultValue: false,
        ) ??
        false;
  }

  /// 保存模型模式
  Future<void> setDefaultModelMode(bool furry) async {
    await setSetting(StorageKeys.defaultModelMode, furry);
  }

  /// 获取默认采样器
  String getDefaultSampler() {
    return getSetting<String>(
          StorageKeys.defaultSampler,
          defaultValue: 'k_euler_ancestral',
        ) ??
        'k_euler_ancestral';
  }

  /// 保存默认采样器
  Future<void> setDefaultSampler(String sampler) async {
    await setSetting(StorageKeys.defaultSampler, sampler);
  }

  /// 获取默认步数
  int getDefaultSteps() {
    return getSetting<int>(StorageKeys.defaultSteps, defaultValue: 28) ?? 28;
  }

  /// 保存默认步数
  Future<void> setDefaultSteps(int steps) async {
    await setSetting(StorageKeys.defaultSteps, steps);
  }

  /// 获取默认 Scale
  double getDefaultScale() {
    final value = getSetting(StorageKeys.defaultScale);
    if (value == null) return 5.0;
    // 处理可能存储为 int 的情况
    if (value is int) return value.toDouble();
    if (value is double) return value;
    return 5.0;
  }

  /// 保存默认 Scale
  Future<void> setDefaultScale(double scale) async {
    await setSetting(StorageKeys.defaultScale, scale);
  }

  /// 获取默认宽度
  int getDefaultWidth() {
    return getSetting<int>(StorageKeys.defaultWidth, defaultValue: 832) ?? 832;
  }

  /// 保存默认宽度
  Future<void> setDefaultWidth(int width) async {
    await setSetting(StorageKeys.defaultWidth, width);
  }

  /// 获取默认高度
  int getDefaultHeight() {
    return getSetting<int>(StorageKeys.defaultHeight, defaultValue: 1216) ??
        1216;
  }

  /// 保存默认高度
  Future<void> setDefaultHeight(int height) async {
    await setSetting(StorageKeys.defaultHeight, height);
  }

  /// 获取选中的分辨率预设 ID
  String? getSelectedResolutionPresetId() {
    return getSetting<String>(StorageKeys.selectedResolutionPresetId);
  }

  /// 保存选中的分辨率预设 ID
  Future<void> setSelectedResolutionPresetId(String? presetId) async {
    if (presetId != null) {
      await setSetting(StorageKeys.selectedResolutionPresetId, presetId);
    } else {
      await deleteSetting(StorageKeys.selectedResolutionPresetId);
    }
  }

  // ==================== Image Save ====================

  /// 获取图片保存路径
  String? getImageSavePath() {
    return getSetting<String>(StorageKeys.imageSavePath);
  }

  /// 保存图片保存路径
  Future<void> setImageSavePath(String path) async {
    await setSetting(StorageKeys.imageSavePath, path);
  }

  /// 获取是否自动保存图片
  bool getAutoSaveImages() {
    return getSetting<bool>(StorageKeys.autoSaveImages, defaultValue: true) ??
        true;
  }

  /// 保存是否自动保存图片
  Future<void> setAutoSaveImages(bool value) async {
    await setSetting(StorageKeys.autoSaveImages, value);
  }

  // ==================== Quality Tags ====================

  /// 获取是否添加质量标签 (默认开启)
  bool getAddQualityTags() {
    return getSetting<bool>(StorageKeys.addQualityTags, defaultValue: true) ??
        true;
  }

  /// 保存是否添加质量标签
  Future<void> setAddQualityTags(bool value) async {
    await setSetting(StorageKeys.addQualityTags, value);
  }

  // ==================== UC Preset ====================

  /// 获取 UC 预设类型 (默认 0 = Heavy)
  int getUcPresetType() {
    return getSetting<int>(StorageKeys.ucPresetType, defaultValue: 0) ?? 0;
  }

  /// 保存 UC 预设类型
  Future<void> setUcPresetType(int value) async {
    await setSetting(StorageKeys.ucPresetType, value);
  }

  /// 获取 UC 预设自定义条目 ID
  String? getUcPresetCustomId() {
    return getSetting<String>(StorageKeys.ucPresetCustomId);
  }

  /// 保存 UC 预设自定义条目 ID
  Future<void> setUcPresetCustomId(String? value) async {
    if (value != null) {
      await setSetting(StorageKeys.ucPresetCustomId, value);
    } else {
      await deleteSetting(StorageKeys.ucPresetCustomId);
    }
  }

  /// 获取 UC 预设自定义条目 ID 列表
  List<String> getUcPresetCustomIds() {
    final data = getSetting<List<dynamic>>(StorageKeys.ucPresetCustomIds);
    return data?.cast<String>() ?? [];
  }

  /// 保存 UC 预设自定义条目 ID 列表
  Future<void> setUcPresetCustomIds(List<String> ids) async {
    await setSetting(StorageKeys.ucPresetCustomIds, ids);
  }

  /// 获取本地画廊分类树已展开的分类/收藏集文件夹 id 列表
  List<String> getGalleryCategoryTreeExpandedIds() {
    final data = getSetting<List<dynamic>>(
      StorageKeys.galleryCategoryTreeExpandedIds,
    );
    return data?.cast<String>() ?? [];
  }

  /// 保存本地画廊分类树已展开的分类/收藏集文件夹 id 列表
  Future<void> setGalleryCategoryTreeExpandedIds(List<String> ids) async {
    // 与 getSetting 同款守卫：box 未打开（如 widget 测试环境）直接跳过
    if (!Hive.isBoxOpen(StorageKeys.settingsBox)) return;
    await setSetting(StorageKeys.galleryCategoryTreeExpandedIds, ids);
  }

  /// 获取本地画廊侧栏已收起的分组 id（collections / folders / dateFolders）
  Set<String> getGallerySidebarCollapsedSections() {
    final data = getSetting<List<dynamic>>(
      StorageKeys.gallerySidebarCollapsedSections,
    );
    return data?.whereType<String>().toSet() ?? <String>{};
  }

  /// 保存本地画廊侧栏已收起的分组 id
  Future<void> setGallerySidebarCollapsedSections(Set<String> ids) async {
    // 与 getSetting 同款守卫：box 未打开（如 widget 测试环境）直接跳过
    if (!Hive.isBoxOpen(StorageKeys.settingsBox)) return;
    await setSetting(
      StorageKeys.gallerySidebarCollapsedSections,
      ids.toList()..sort(),
    );
  }

  /// 获取块库侧栏收藏区与文件夹区的高度分割比例 (0.0~1.0，默认 0.4)
  double getPromptBlockSidebarFavoritesSplit() {
    final value = getSetting(StorageKeys.promptBlockSidebarFavoritesSplit);
    if (value is num) {
      return value.toDouble().clamp(0.0, 1.0);
    }
    return 0.4;
  }

  /// 保存块库侧栏收藏区与文件夹区的高度分割比例
  Future<void> setPromptBlockSidebarFavoritesSplit(double ratio) async {
    // 与 getSetting 同款守卫：box 未打开（如 widget 测试环境）直接跳过
    if (!Hive.isBoxOpen(StorageKeys.settingsBox)) return;
    await setSetting(
      StorageKeys.promptBlockSidebarFavoritesSplit,
      ratio.clamp(0.0, 1.0),
    );
  }

  // ==================== Quality Preset (新版) ====================

  /// 获取质量词预设模式 (默认 0 = naiDefault)
  int getQualityPresetMode() {
    return getSetting<int>(StorageKeys.qualityPresetMode, defaultValue: 0) ?? 0;
  }

  /// 保存质量词预设模式
  Future<void> setQualityPresetMode(int value) async {
    await setSetting(StorageKeys.qualityPresetMode, value);
  }

  /// 获取质量词预设自定义条目 ID
  String? getQualityPresetCustomId() {
    return getSetting<String>(StorageKeys.qualityPresetCustomId);
  }

  /// 保存质量词预设自定义条目 ID
  Future<void> setQualityPresetCustomId(String? value) async {
    if (value != null) {
      await setSetting(StorageKeys.qualityPresetCustomId, value);
    } else {
      await deleteSetting(StorageKeys.qualityPresetCustomId);
    }
  }

  /// 获取质量词自定义条目 ID 列表
  List<String> getQualityPresetCustomIds() {
    final data = getSetting<List<dynamic>>(StorageKeys.qualityPresetCustomIds);
    return data?.cast<String>() ?? [];
  }

  /// 保存质量词自定义条目 ID 列表
  Future<void> setQualityPresetCustomIds(List<String> ids) async {
    await setSetting(StorageKeys.qualityPresetCustomIds, ids);
  }

  /// 获取每次请求生成的图片数量 (默认1，最大6，运行时按分辨率对齐)
  int getImagesPerRequest() {
    return (getSetting<int>(StorageKeys.imagesPerRequest, defaultValue: 1) ?? 1)
        .clamp(1, 6);
  }

  /// 保存每次请求生成的图片数量
  Future<void> setImagesPerRequest(int value) async {
    await setSetting(StorageKeys.imagesPerRequest, value.clamp(1, 6));
  }

  // ==================== Autocomplete ====================

  /// 获取是否启用自动补全 (默认开启)
  bool getEnableAutocomplete() {
    return getSetting<bool>(
          StorageKeys.enableAutocomplete,
          defaultValue: true,
        ) ??
        true;
  }

  /// 保存是否启用自动补全
  Future<void> setEnableAutocomplete(bool value) async {
    await setSetting(StorageKeys.enableAutocomplete, value);
  }

  // ==================== Auto Format ====================

  /// 获取是否启用自动格式化 (默认开启)
  bool getAutoFormatPrompt() {
    return getSetting<bool>(StorageKeys.autoFormatPrompt, defaultValue: true) ??
        true;
  }

  /// 保存是否启用自动格式化
  Future<void> setAutoFormatPrompt(bool value) async {
    await setSetting(StorageKeys.autoFormatPrompt, value);
  }

  /// 获取是否启用高亮强调 (默认开启)
  bool getHighlightEmphasis() {
    return getSetting<bool>(
          StorageKeys.highlightEmphasis,
          defaultValue: true,
        ) ??
        true;
  }

  /// 保存是否启用高亮强调
  Future<void> setHighlightEmphasis(bool value) async {
    await setSetting(StorageKeys.highlightEmphasis, value);
  }

  // ==================== SD Syntax Auto Convert ====================

  /// 获取是否启用SD语法自动转换 (默认关闭)
  bool getSdSyntaxAutoConvert() {
    return getSetting<bool>(
          StorageKeys.sdSyntaxAutoConvert,
          defaultValue: false,
        ) ??
        false;
  }

  /// 保存是否启用SD语法自动转换
  Future<void> setSdSyntaxAutoConvert(bool value) async {
    await setSetting(StorageKeys.sdSyntaxAutoConvert, value);
  }

  // ==================== Prompt Weight Scroll ====================

  /// 获取是否启用滚轮调整提示词权重（默认开启）
  bool getEnablePromptWeightScroll() {
    return getSetting<bool>(
          StorageKeys.enablePromptWeightScroll,
          defaultValue: true,
        ) ??
        true;
  }

  /// 保存是否启用滚轮调整提示词权重
  Future<void> setEnablePromptWeightScroll(bool value) async {
    await setSetting(StorageKeys.enablePromptWeightScroll, value);
  }

  /// 获取滚轮调权重所需修饰键（默认 alt；none = 旧行为选中即吞滚轮）
  String getPromptWeightScrollModifier() {
    return getSetting<String>(
          StorageKeys.promptWeightScrollModifier,
          defaultValue: 'alt',
        ) ??
        'alt';
  }

  /// 保存滚轮调权重修饰键（none/alt/ctrl/shift）
  Future<void> setPromptWeightScrollModifier(String value) async {
    await setSetting(StorageKeys.promptWeightScrollModifier, value);
  }

  // ==================== Cooccurrence Recommendation ====================

  /// 获取是否启用共现推荐 (默认开启)
  bool getEnableCooccurrenceRecommendation() {
    return getSetting<bool>(
          StorageKeys.enableCooccurrenceRecommendation,
          defaultValue: true,
        ) ??
        true;
  }

  /// 保存是否启用共现推荐
  Future<void> setEnableCooccurrenceRecommendation(bool value) async {
    await setSetting(StorageKeys.enableCooccurrenceRecommendation, value);
  }

  // ==================== Last Generation Params ====================

  /// 获取上次的正向提示词
  String getLastPrompt() {
    return getSetting<String>(StorageKeys.lastPrompt, defaultValue: '') ?? '';
  }

  /// 保存正向提示词
  Future<void> setLastPrompt(String prompt) async {
    await setSetting(StorageKeys.lastPrompt, prompt);
  }

  /// 获取上次的负向提示词
  String getLastNegativePrompt() {
    return getSetting<String>(
          StorageKeys.lastNegativePrompt,
          defaultValue: '',
        ) ??
        '';
  }

  /// 保存负向提示词
  Future<void> setLastNegativePrompt(String negativePrompt) async {
    await setSetting(StorageKeys.lastNegativePrompt, negativePrompt);
  }

  /// 获取上次的 SMEA 设置
  bool getLastSmea() {
    return getSetting<bool>(StorageKeys.lastSmea, defaultValue: true) ?? true;
  }

  /// 保存 SMEA 设置
  Future<void> setLastSmea(bool smea) async {
    await setSetting(StorageKeys.lastSmea, smea);
  }

  /// 获取上次的 SMEA DYN 设置
  bool getLastSmeaDyn() {
    return getSetting<bool>(StorageKeys.lastSmeaDyn, defaultValue: false) ??
        false;
  }

  /// 保存 SMEA DYN 设置
  Future<void> setLastSmeaDyn(bool smeaDyn) async {
    await setSetting(StorageKeys.lastSmeaDyn, smeaDyn);
  }

  /// 获取上次的 CFG Rescale 值
  double getLastCfgRescale() {
    return getSetting<double>(StorageKeys.lastCfgRescale, defaultValue: 0.0) ??
        0.0;
  }

  /// 保存 CFG Rescale 值
  Future<void> setLastCfgRescale(double cfgRescale) async {
    await setSetting(StorageKeys.lastCfgRescale, cfgRescale);
  }

  /// 获取上次的噪声计划
  String getLastNoiseSchedule() {
    return getSetting<String>(
          StorageKeys.lastNoiseSchedule,
          defaultValue: 'native',
        ) ??
        'native';
  }

  /// 保存噪声计划
  Future<void> setLastNoiseSchedule(String noiseSchedule) async {
    await setSetting(StorageKeys.lastNoiseSchedule, noiseSchedule);
  }

  /// 获取上次的 Variety+ 设置
  bool getLastVarietyPlus() {
    return getSetting<bool>(StorageKeys.lastVarietyPlus, defaultValue: false) ??
        false;
  }

  /// 保存 Variety+ 设置
  Future<void> setLastVarietyPlus(bool value) async {
    await setSetting(StorageKeys.lastVarietyPlus, value);
  }

  bool getLastTransparentBackground() =>
      getSetting<bool>(StorageKeys.lastTransparentBackground) ?? false;

  Future<void> setLastTransparentBackground(bool value) =>
      setSetting(StorageKeys.lastTransparentBackground, value);

  // ==================== UI Layout State ====================

  /// 获取右侧面板展开状态 (默认展开)
  bool getRightPanelExpanded() {
    return getSetting<bool>(
          StorageKeys.rightPanelExpanded,
          defaultValue: true,
        ) ??
        true;
  }

  /// 保存右侧面板展开状态
  Future<void> setRightPanelExpanded(bool expanded) async {
    await setSetting(StorageKeys.rightPanelExpanded, expanded);
  }

  /// 获取右侧面板宽度 (默认280, 使用 historyPanelWidth key)
  double getRightPanelWidth() {
    return getSetting<double>(
          StorageKeys.historyPanelWidth,
          defaultValue: 280.0,
        ) ??
        280.0;
  }

  /// 保存右侧面板宽度 (使用 historyPanelWidth key)
  Future<void> setRightPanelWidth(double width) async {
    await setSetting(StorageKeys.historyPanelWidth, width);
  }

  /// 获取提示区域最大化状态 (默认关闭)
  bool getPromptMaximized() {
    return getSetting<bool>(StorageKeys.promptMaximized, defaultValue: false) ??
        false;
  }

  /// 保存提示区域最大化状态
  Future<void> setPromptMaximized(bool maximized) async {
    await setSetting(StorageKeys.promptMaximized, maximized);
  }

  /// 获取历史记录点击行为，默认联动预览。
  String getHistoryClickBehavior() =>
      getSetting<String>(StorageKeys.historyClickBehavior) ?? 'select_preview';

  /// 保存历史记录点击行为
  Future<void> setHistoryClickBehavior(String behavior) async {
    await setSetting(StorageKeys.historyClickBehavior, behavior);
  }

  /// 获取输出查看器模式（true=简单经典视图，false=NAI5 自由画布）
  bool getSimpleOutputViewer() {
    return getSetting<bool>(
          StorageKeys.simpleOutputViewer,
          defaultValue: false,
        ) ??
        false;
  }

  /// 保存输出查看器模式
  Future<void> setSimpleOutputViewer(bool simple) async {
    await setSetting(StorageKeys.simpleOutputViewer, simple);
  }

  /// 获取画布锁相机设置（true=禁用一切手动相机输入；官网 `canvasLockCamera`）
  bool getCanvasLockCamera() {
    return getSetting<bool>(
          StorageKeys.canvasLockCamera,
          defaultValue: false,
        ) ??
        false;
  }

  /// 保存画布锁相机设置
  Future<void> setCanvasLockCamera(bool locked) async {
    await setSetting(StorageKeys.canvasLockCamera, locked);
  }

  /// 获取画布减动效设置（true=飞行/缩放/惯性全部瞬移；官网 `canvasReducedMotion`）
  bool getCanvasReducedMotion() {
    return getSetting<bool>(
          StorageKeys.canvasReducedMotion,
          defaultValue: false,
        ) ??
        false;
  }

  /// 保存画布减动效设置
  Future<void> setCanvasReducedMotion(bool reduced) async {
    await setSetting(StorageKeys.canvasReducedMotion, reduced);
  }

  /// 画布钉板（官网 save.pin / Pins）：被钉住的图像 id 集合持久化。
  /// 钉住的组不参与「相机停稳自动选中最近组」。
  Set<String> getCanvasPinnedImages() {
    final list = getSetting<List<dynamic>>(
      StorageKeys.canvasPinnedImages,
      defaultValue: const [],
    );
    return list?.map((e) => e.toString()).toSet() ?? <String>{};
  }

  /// 保存画布钉板集合
  Future<void> setCanvasPinnedImages(Set<String> ids) async {
    await setSetting(StorageKeys.canvasPinnedImages, ids.toList());
  }

  /// 获取官网式布局左栏宽度 (默认400)
  double getWebLeftPanelWidth() {
    return getSetting<double>(
          StorageKeys.webLeftPanelWidth,
          defaultValue: 400.0,
        ) ??
        400.0;
  }

  /// 保存官网式布局左栏宽度
  Future<void> setWebLeftPanelWidth(double width) async {
    await setSetting(StorageKeys.webLeftPanelWidth, width);
  }

  /// 获取官网式布局左栏展开状态 (默认展开)
  bool getWebLeftPanelExpanded() {
    return getSetting<bool>(
          StorageKeys.webLeftPanelExpanded,
          defaultValue: true,
        ) ??
        true;
  }

  /// 保存官网式布局左栏展开状态
  Future<void> setWebLeftPanelExpanded(bool expanded) async {
    await setSetting(StorageKeys.webLeftPanelExpanded, expanded);
  }

  /// 获取块库面板展开状态 (默认收起)
  bool getBlockLibraryPanelExpanded() {
    return getSetting<bool>(
          StorageKeys.blockLibraryPanelExpanded,
          defaultValue: false,
        ) ??
        false;
  }

  /// 保存块库面板展开状态
  Future<void> setBlockLibraryPanelExpanded(bool expanded) async {
    await setSetting(StorageKeys.blockLibraryPanelExpanded, expanded);
  }

  /// 获取积木工具钮钉住状态 (默认钉住)
  bool getBlockPaletteToolPinned() {
    return getSetting<bool>(
          StorageKeys.blockPaletteToolPinned,
          defaultValue: true,
        ) ??
        true;
  }

  /// 保存积木工具钮钉住状态
  Future<void> setBlockPaletteToolPinned(bool pinned) async {
    await setSetting(StorageKeys.blockPaletteToolPinned, pinned);
  }

  bool getTranslationToolPinned() =>
      getSetting<bool>(StorageKeys.translationToolPinned, defaultValue: true) ??
      true;

  bool getNaiAgentToolPinned() =>
      getSetting<bool>(StorageKeys.naiAgentToolPinned, defaultValue: true) ??
      true;

  Future<void> setNaiAgentToolPinned(bool pinned) async {
    await setSetting(StorageKeys.naiAgentToolPinned, pinned);
  }

  bool getNaiAgentOpenOnStartup() =>
      getSetting<bool>(StorageKeys.naiAgentOpenOnStartup) ?? false;

  Future<void> setNaiAgentOpenOnStartup(bool enabled) =>
      setSetting(StorageKeys.naiAgentOpenOnStartup, enabled);

  Future<void> setTranslationToolPinned(bool pinned) async {
    await setSetting(StorageKeys.translationToolPinned, pinned);
  }

  /// 获取块库面板图标钉住状态 (默认不钉——原来头部无此图标)
  bool getBlockLibraryPanelToolPinned() {
    return getSetting<bool>(
          StorageKeys.blockLibraryPanelToolPinned,
          defaultValue: false,
        ) ??
        false;
  }

  /// 保存块库面板图标钉住状态
  Future<void> setBlockLibraryPanelToolPinned(bool pinned) async {
    await setSetting(StorageKeys.blockLibraryPanelToolPinned, pinned);
  }

  /// 获取块库面板宽度 (默认320)
  double getBlockLibraryPanelWidth() {
    final value = getSetting(StorageKeys.blockLibraryPanelWidth);
    if (value is int) return value.toDouble();
    if (value is double) return value;
    return 320.0;
  }

  /// 保存块库面板宽度
  Future<void> setBlockLibraryPanelWidth(double width) async {
    await setSetting(StorageKeys.blockLibraryPanelWidth, width);
  }

  /// 获取块库面板上部块区的分割比例 (0.0~1.0；null = 未拖动过，走默认估算)
  double? getBlockLibraryPanelBlocksSplit() {
    final value = getSetting(StorageKeys.blockLibraryPanelBlocksSplit);
    if (value is num) return value.toDouble().clamp(0.0, 1.0);
    return null;
  }

  /// 保存块库面板上部块区的分割比例
  Future<void> setBlockLibraryPanelBlocksSplit(double ratio) async {
    // 与 getSetting 同款守卫：box 未打开（如 widget 测试环境）直接跳过
    if (!Hive.isBoxOpen(StorageKeys.settingsBox)) return;
    await setSetting(
      StorageKeys.blockLibraryPanelBlocksSplit,
      ratio.clamp(0.0, 1.0),
    );
  }

  double getStyleExploreEditorWidth() {
    final value = getSetting<num>(StorageKeys.styleExploreEditorWidth);
    return value != null && value.isFinite
        ? value.clamp(352.0, 560.0).toDouble()
        : 384.0;
  }

  Future<void> setStyleExploreEditorWidth(double width) async {
    await setSetting(
      StorageKeys.styleExploreEditorWidth,
      width.clamp(352.0, 560.0),
    );
  }

  double getStyleExploreInspectorWidth() {
    final value = getSetting<num>(StorageKeys.styleExploreInspectorWidth);
    return value != null && value.isFinite
        ? value.clamp(280.0, 420.0).toDouble()
        : 312.0;
  }

  Future<void> setStyleExploreInspectorWidth(double width) async {
    await setSetting(
      StorageKeys.styleExploreInspectorWidth,
      width.clamp(280.0, 420.0),
    );
  }

  bool? getStyleExploreInspectorVisible() =>
      getSetting<bool>(StorageKeys.styleExploreInspectorVisible);

  Future<void> setStyleExploreInspectorVisible(bool? visible) async {
    await setSetting<bool?>(StorageKeys.styleExploreInspectorVisible, visible);
  }

  // ==================== Lifecycle ====================

  /// 关闭存储
  Future<void> close() async {
    await _settingsBox.close();
    await _historyBox.close();
  }

  // ==================== Update Check (更新检查相关) ====================

  /// 获取上次更新检查时间
  DateTime? getLastUpdateCheckTime() {
    final timestamp = getSetting<int>(StorageKeys.lastUpdateCheckTime);
    if (timestamp == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(timestamp);
  }

  /// 保存上次成功完成更新检查的时间
  Future<void> setLastUpdateCheckTime(DateTime? time) async {
    if (time != null) {
      await setSetting(
        StorageKeys.lastUpdateCheckTime,
        time.millisecondsSinceEpoch,
      );
    } else {
      await deleteSetting(StorageKeys.lastUpdateCheckTime);
    }
  }

  /// 获取最近一次更新检查尝试时间
  DateTime? getLastUpdateCheckAttemptTime() {
    final timestamp = getSetting<int>(StorageKeys.lastUpdateCheckAttemptTime);
    if (timestamp == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(timestamp);
  }

  /// 保存最近一次更新检查尝试时间
  Future<void> setLastUpdateCheckAttemptTime(DateTime? time) async {
    if (time != null) {
      await setSetting(
        StorageKeys.lastUpdateCheckAttemptTime,
        time.millisecondsSinceEpoch,
      );
    } else {
      await deleteSetting(StorageKeys.lastUpdateCheckAttemptTime);
    }
  }

  /// 获取跳过的更新版本
  String? getSkippedUpdateVersion() {
    return getSetting<String>(StorageKeys.skippedUpdateVersion);
  }

  /// 保存跳过的更新版本
  Future<void> setSkippedUpdateVersion(String? version) async {
    if (version != null) {
      await setSetting(StorageKeys.skippedUpdateVersion, version);
    } else {
      await deleteSetting(StorageKeys.skippedUpdateVersion);
    }
  }

  /// 获取上次发现的新版本
  String? getLastKnownUpdateVersion() {
    return getSetting<String>(StorageKeys.lastKnownUpdateVersion);
  }

  /// 保存上次发现的新版本
  Future<void> setLastKnownUpdateVersion(String? version) async {
    if (version != null) {
      await setSetting(StorageKeys.lastKnownUpdateVersion, version);
    } else {
      await deleteSetting(StorageKeys.lastKnownUpdateVersion);
    }
  }

  /// 获取更新提示延后时间
  DateTime? getUpdateRemindAfter() {
    final timestamp = getSetting<int>(StorageKeys.updateRemindAfter);
    if (timestamp == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(timestamp);
  }

  /// 保存更新提示延后时间
  Future<void> setUpdateRemindAfter(DateTime? time) async {
    if (time != null) {
      await setSetting(
        StorageKeys.updateRemindAfter,
        time.millisecondsSinceEpoch,
      );
    } else {
      await deleteSetting(StorageKeys.updateRemindAfter);
    }
  }

  /// 获取是否包含预发布版本
  bool getIncludePrereleaseUpdates() {
    return getSetting<bool>(
          StorageKeys.includePrereleaseUpdates,
          defaultValue: false,
        ) ??
        false;
  }

  /// 保存是否包含预发布版本
  Future<void> setIncludePrereleaseUpdates(bool value) async {
    await setSetting(StorageKeys.includePrereleaseUpdates, value);
  }
}

/// LocalStorageService Provider
@riverpod
LocalStorageService localStorageService(Ref ref) {
  final service = LocalStorageService();
  // 注意：需要在应用启动时调用 init()
  return service;
}
