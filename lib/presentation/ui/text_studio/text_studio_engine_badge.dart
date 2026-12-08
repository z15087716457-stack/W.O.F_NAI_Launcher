import 'package:flutter/material.dart';

import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_svg_icon.dart';

/// 解析指定故事对应的品牌模型配置（用于 T3 Code 风格角标和顶栏图标）。
TextModelOption? resolveModelOptionForStory(
  TextStory story,
  List<TextModelOption> availableModels,
) {
  for (final m in availableModels) {
    if (story.isOfficialEngine && m.isOfficialNai && m.modelId == story.modelId) {
      return m;
    }
    if (story.isThirdPartyEngine &&
        !m.isOfficialNai &&
        m.providerId == story.providerId &&
        m.modelId == story.modelId) {
      return m;
    }
  }
  for (final m in availableModels) {
    if (m.engine == story.engine) return m;
  }
  return null;
}

/// 根据模型 ID 快速兜底推导常见第三方品牌图标（当配置已被移除或测试仅传 Story 时）。
String? inferProviderLogoAssetFromModelId(String modelId) {
  final lower = modelId.toLowerCase();
  if (lower.contains('claude')) return 'claude-color';
  if (lower.contains('gemini') || lower.contains('gemma')) return 'gemini-color';
  if (lower.contains('deepseek')) return 'deepseek-color';
  if (RegExp(r'(^|[/:\-_])(gpt|o1|o3|o4|chatgpt)').hasMatch(lower)) {
    return 'openai';
  }
  if (lower.contains('glm') || lower.contains('chatglm') || lower.contains('zhipu')) {
    return 'zhipu-color';
  }
  if (lower.contains('kimi') || lower.contains('moonshot')) return 'kimi-color';
  if (lower.contains('qwen') || lower.contains('qwq')) return 'qwen-color';
  if (lower.contains('minimax')) return 'minimax-color';
  if (lower.contains('grok')) return 'grok';
  if (lower.contains('llama')) return 'meta-color';
  return null;
}

/// 双引擎与模型品牌小徽标（T3 Code 风格）：
/// - NovelAI 官方引擎：雅致暖金羽毛笔 `assets/icons/novelai-icon.svg`
/// - 第三方 Pi 引擎：
///   - `forcePiIcon: true`（如「新建本地故事」引擎选择器）或无匹配品牌图标时，
///     渲染官方 `pi.dev` 几何徽标 `assets/icons/pi-icon.svg`
///   - 具体故事卡片与设定集侧栏优先渲染对应模型厂商彩色 SVG
class TextStoryEngineBadge extends StatelessWidget {
  const TextStoryEngineBadge({
    super.key,
    required this.engine,
    this.modelOption,
    this.modelId = '',
    this.size = 15,
    this.monochromeOfficial = false,
    this.forcePiIcon = false,
  });

  final TextStoryEngine engine;
  final TextModelOption? modelOption;
  final String modelId;
  final double size;
  final bool monochromeOfficial;
  final bool forcePiIcon;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    if (engine == TextStoryEngine.officialNai) {
      final naiColor = monochromeOfficial
          ? c.ink
          : (c.dark ? const Color(0xFFF1C773) : const Color(0xFFC2871E));
      return UiSvgIcon.asset(
        'assets/icons/novelai-icon.svg',
        size: size,
        colorFilter: ColorFilter.mode(naiColor, BlendMode.srcIn),
        excludeFromSemantics: true,
      );
    }

    if (!forcePiIcon) {
      final asset =
          modelOption?.logoAsset ??
          inferProviderLogoAssetFromModelId(
            modelOption?.modelId ?? modelId,
          );
      if (asset != null && asset.isNotEmpty) {
        final isColor = asset.endsWith('-color');
        return UiSvgIcon.asset(
          'assets/icons/providers/$asset.svg',
          size: size,
          colorFilter: isColor
              ? null
              : ColorFilter.mode(c.ink.withValues(alpha: .88), BlendMode.srcIn),
          excludeFromSemantics: true,
        );
      }
    }

    // 官方 pi.dev 几何徽标（第三方引擎选择器及未匹配品牌模型的统一兜底）
    return UiSvgIcon.asset(
      'assets/icons/pi-icon.svg',
      size: size,
      colorFilter: ColorFilter.mode(c.accent, BlendMode.srcIn),
      excludeFromSemantics: true,
    );
  }
}
