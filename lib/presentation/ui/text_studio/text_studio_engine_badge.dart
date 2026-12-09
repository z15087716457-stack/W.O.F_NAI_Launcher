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

/// 双引擎与模型徽标（纯单色 Geist 中性风格）：
/// - NovelAI 官方引擎：纯单色中性羽毛笔 `assets/icons/novelai-icon.svg`
/// - 第三方 Pi 引擎：
///   - `forcePiIcon: true`（新建故事、故事设定库、预设与剧本等框架徽标）或无匹配厂商图标时，
///     渲染纯单色中性官方 `pi.dev` 几何徽标 `assets/icons/pi-icon.svg`
///   - 具体故事列表卡片仍支持识别对应模型厂商 SVG，但统一以克制单色/低饱和中性色渲染，告别高饱和彩色杂音
class TextStoryEngineBadge extends StatelessWidget {
  const TextStoryEngineBadge({
    super.key,
    required this.engine,
    this.modelOption,
    this.modelId = '',
    this.size = 15,
    this.monochromeOfficial = true,
    this.forcePiIcon = false,
    this.color,
  });

  final TextStoryEngine engine;
  final TextModelOption? modelOption;
  final String modelId;
  final double size;
  final bool monochromeOfficial;
  final bool forcePiIcon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final mono = color ?? c.ink.withValues(alpha: c.dark ? .82 : .76);
    if (engine == TextStoryEngine.officialNai) {
      return UiSvgIcon.asset(
        'assets/icons/novelai-icon.svg',
        size: size,
        colorFilter: ColorFilter.mode(mono, BlendMode.srcIn),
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
        return UiSvgIcon.asset(
          'assets/icons/providers/$asset.svg',
          size: size,
          colorFilter: ColorFilter.mode(mono, BlendMode.srcIn),
          excludeFromSemantics: true,
        );
      }
    }

    // 官方 pi.dev 几何徽标（纯单色中性，全站统一）
    return UiSvgIcon.asset(
      'assets/icons/pi-icon.svg',
      size: size,
      colorFilter: ColorFilter.mode(mono, BlendMode.srcIn),
      excludeFromSemantics: true,
    );
  }
}
