import 'package:flutter/foundation.dart';

import 'text_soundscape_models.dart';
import 'text_stage_visual_models.dart';

/// 全局基础吐字速度偏好（`#8`）。
enum TextRevealSpeed {
  slow,
  normal,
  fast,
  instant;

  double get multiplier => switch (this) {
    TextRevealSpeed.slow => 1.55,
    TextRevealSpeed.normal => 1.0,
    TextRevealSpeed.fast => 0.5,
    TextRevealSpeed.instant => 0.0,
  };

  static TextRevealSpeed fromName(String? raw) {
    for (final v in values) {
      if (v.name == raw?.trim().toLowerCase()) return v;
    }
    return TextRevealSpeed.normal;
  }
}

/// 局部 `<pace v="...">` 吐字节奏档位（`#8`）。
enum TextStagePace {
  slow,
  normal,
  fast,
  instant;

  int get baseMsPerChar => switch (this) {
    TextStagePace.slow => 92,
    TextStagePace.normal => 26,
    TextStagePace.fast => 10,
    TextStagePace.instant => 0,
  };

  static TextStagePace fromName(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'slow':
        return TextStagePace.slow;
      case 'fast':
        return TextStagePace.fast;
      case 'instant':
        return TextStagePace.instant;
      default:
        return TextStagePace.normal;
    }
  }
}

/// 局部 `<tx size="...">` 字号倍率（钳位 0.85x–1.42x，防止撑爆排版）。
enum TextStageSize {
  xs,
  sm,
  md,
  lg,
  xl;

  double get scale => switch (this) {
    TextStageSize.xs => 0.84,
    TextStageSize.sm => 0.92,
    TextStageSize.md => 1.0,
    TextStageSize.lg => 1.18,
    TextStageSize.xl => 1.42,
  };

  static TextStageSize? tryParse(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'xs':
        return TextStageSize.xs;
      case 'sm':
        return TextStageSize.sm;
      case 'md':
        return TextStageSize.md;
      case 'lg':
        return TextStageSize.lg;
      case 'xl':
        return TextStageSize.xl;
      default:
        return null;
    }
  }
}

/// 局部 `<tx font="...">` 6 套零额外包体叙事字体键（`#9`）。
enum TextStageFont {
  sans,
  serif,
  mono,
  kai,
  pixel,
  display;

  static TextStageFont? tryParse(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'sans':
        return TextStageFont.sans;
      case 'serif':
        return TextStageFont.serif;
      case 'mono':
        return TextStageFont.mono;
      case 'kai':
        return TextStageFont.kai;
      case 'pixel':
        return TextStageFont.pixel;
      case 'display':
        return TextStageFont.display;
      default:
        return null;
    }
  }
}

/// 局部 `<tx fx="...">` 文字微效（`#9`）。
enum TextStageTextFx {
  none,
  whisper,
  tremor,
  glitch,
  glow;

  static TextStageTextFx? tryParse(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'none':
        return TextStageTextFx.none;
      case 'whisper':
        return TextStageTextFx.whisper;
      case 'tremor':
        return TextStageTextFx.tremor;
      case 'glitch':
        return TextStageTextFx.glitch;
      case 'glow':
        return TextStageTextFx.glow;
      default:
        return null;
    }
  }
}

/// 角色名后特效 `<say fx="...">`（`#10` + `#11`）。
enum TextStageSayFx {
  none,
  glow,
  mist,
  flicker;

  static TextStageSayFx fromName(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'glow':
        return TextStageSayFx.glow;
      case 'mist':
        return TextStageSayFx.mist;
      case 'flicker':
        return TextStageSayFx.flicker;
      default:
        return TextStageSayFx.none;
    }
  }
}

@immutable
class TextStageInlineStyle {
  const TextStageInlineStyle({
    this.color = '',
    this.size,
    this.font,
    this.fx = TextStageTextFx.none,
    this.bold = false,
    this.italic = false,
    this.strike = false,
  });

  final String color;
  final TextStageSize? size;
  final TextStageFont? font;
  final TextStageTextFx fx;
  final bool bold;
  final bool italic;
  final bool strike;

  bool get isPlain =>
      color.isEmpty &&
      size == null &&
      font == null &&
      fx == TextStageTextFx.none &&
      !bold &&
      !italic &&
      !strike;

  TextStageInlineStyle merge(TextStageInlineStyle other) =>
      TextStageInlineStyle(
        color: other.color.isNotEmpty ? other.color : color,
        size: other.size ?? size,
        font: other.font ?? font,
        fx: other.fx != TextStageTextFx.none ? other.fx : fx,
        bold: bold || other.bold,
        italic: italic || other.italic,
        strike: strike || other.strike,
      );

  TextStageInlineStyle copyWith({
    String? color,
    TextStageSize? size,
    TextStageFont? font,
    TextStageTextFx? fx,
    bool? bold,
    bool? italic,
    bool? strike,
  }) => TextStageInlineStyle(
    color: color ?? this.color,
    size: size ?? this.size,
    font: font ?? this.font,
    fx: fx ?? this.fx,
    bold: bold ?? this.bold,
    italic: italic ?? this.italic,
    strike: strike ?? this.strike,
  );
}

sealed class TextStageInlineOp {
  const TextStageInlineOp();
}

@immutable
class TextStageTextOp extends TextStageInlineOp {
  const TextStageTextOp({
    required this.text,
    this.style = const TextStageInlineStyle(),
    this.pace = TextStagePace.normal,
    this.visualOpIndex,
  });

  final String text;
  final TextStageInlineStyle style;
  final TextStagePace pace;

  /// 该段文字关联的视觉舞台指令序号（用于点击历史台词/节点精确还原当时画面；无视觉节点时为 null）。
  final int? visualOpIndex;

  int get runeLength => text.runes.length;
}

@immutable
class TextStagePauseOp extends TextStageInlineOp {
  const TextStagePauseOp({required this.ms, required this.pauseIndex});

  final int ms;
  final int pauseIndex;
}

/// 零宽度隐形剧场音频指令基类（正文绝不渲染任何文字、图标或药丸）。
sealed class TextStageAudioOp extends TextStageInlineOp {
  const TextStageAudioOp({required this.opIndex});

  final int opIndex;
}

/// 持续声场指令 `<amb id="..." vol="..." fade="..." filter="..." pan="..." pitch="..." off="true"/>`。
@immutable
class TextStageAmbOp extends TextStageAudioOp {
  const TextStageAmbOp({
    required super.opIndex,
    required this.id,
    this.vol = 0.60,
    this.fadeMs = 900,
    this.filter = TextAudioFilter.none,
    this.pan = 0.0,
    this.pitch = 1.0,
    this.off = false,
  });

  final String id;
  final double vol;
  final int fadeMs;
  final TextAudioFilter filter;
  final double pan;
  final double pitch;
  final bool off;

  bool get isStopAll => id == 'off';
}

/// 背景音乐指令 `<bgm id="..." vol="..." fade="..." off="true"/>`（单轨互斥自动交叉淡入淡出）。
@immutable
class TextStageBgmOp extends TextStageAudioOp {
  const TextStageBgmOp({
    required super.opIndex,
    required this.id,
    this.vol = 0.65,
    this.fadeMs = 1200,
    this.off = false,
  });

  final String id;
  final double vol;
  final int fadeMs;
  final bool off;

  bool get isStop => off || id == 'off';
}

/// 瞬发音效指令 `<sfx id="..." vol="..." filter="..." pan="..." pitch="..."/>`。
@immutable
class TextStageSfxOp extends TextStageAudioOp {
  const TextStageSfxOp({
    required super.opIndex,
    required this.id,
    this.vol = 0.85,
    this.filter = TextAudioFilter.none,
    this.pan = 0.0,
    this.pitch = 1.0,
  });

  final String id;
  final double vol;
  final TextAudioFilter filter;
  final double pan;
  final double pitch;
}

/// 零宽度隐形视觉舞台指令基类（正文绝不渲染任何标签或表情胶囊）。
sealed class TextStageVisualOp extends TextStageInlineOp {
  const TextStageVisualOp({required this.opIndex});

  final int opIndex;
}

/// 场景背景图流式指令 `<bg id="..." transition="fade|black" blur="true|false"/>`。
@immutable
class TextStageBgOp extends TextStageVisualOp {
  const TextStageBgOp({
    required super.opIndex,
    this.id,
    this.transition,
    this.blur,
  });

  final String? id;
  final TextStageBgTransition? transition;
  final bool? blur;
}

/// 实体上台 / 换槽 / 换身体 / 切表情 / 水平镜像 / 动作 / 退场流式指令（来自 `<cue/>`、`<expr/>` 或 `<say>`）。
@immutable
class TextStageCueOp extends TextStageVisualOp {
  const TextStageCueOp({
    required super.opIndex,
    required this.id,
    this.pose,
    this.expr,
    this.slot,
    this.scale,
    this.flip,
    this.glow,
    this.hasGlowAttr = false,
    this.style,
    this.kine,
    this.fx,
    this.solo = false,
    this.isLeave = false,
    this.isClearAll = false,
    this.fromSay = false,
  });

  final String id;
  final String? pose;
  final String? expr;
  final TextStageSlot? slot;
  final double? scale;
  final bool? flip;
  final String? glow;
  final bool hasGlowAttr;
  final TextStageSpriteStyle? style;
  final TextStageBodyKine? kine;
  final TextStageSpriteFx? fx;
  final bool solo;
  final bool isLeave;
  final bool isClearAll;
  final bool fromSay;
}

sealed class TextStageBlock {
  const TextStageBlock({required this.ops});

  final List<TextStageInlineOp> ops;
}

@immutable
class TextStageProseBlock extends TextStageBlock {
  const TextStageProseBlock({required this.rawText, required super.ops});

  final String rawText;
}

@immutable
class TextStageSayBlock extends TextStageBlock {
  const TextStageSayBlock({
    required this.name,
    this.tone = '',
    this.fx = TextStageSayFx.none,
    this.sub = '',
    this.icon = '',
    this.tintSpeech = false,
    this.isClosed = true,
    this.entryVisualOpIndex,
    required super.ops,
  });

  final String name;
  final String tone;
  final TextStageSayFx fx;
  final String sub;
  final String icon;
  final bool tintSpeech;
  final bool isClosed;

  /// 该 `<say>` 块开场对应的视觉舞台指令序号（点击角色名或台词可回看当时舞台）。
  final int? entryVisualOpIndex;
}

@immutable
class TextStageDocument {
  const TextStageDocument({
    required this.blocks,
    required this.totalVisibleRunes,
    required this.hasStageMarkup,
    required this.hasAudioMarkup,
    this.hasVisualMarkup = false,
    required this.hasUnclosedTail,
  });

  final List<TextStageBlock> blocks;
  final int totalVisibleRunes;
  final bool hasStageMarkup;
  final bool hasAudioMarkup;
  final bool hasVisualMarkup;
  final bool hasUnclosedTail;

  bool get hasBgmMarkup {
    if (!hasAudioMarkup) return false;
    for (final b in blocks) {
      if (b.ops.any((op) => op is TextStageBgmOp)) return true;
    }
    return false;
  }
}

@immutable
class TextStageRevealStep {
  const TextStageRevealStep({
    required this.nextVisibleRunes,
    required this.delayMs,
    this.consumedPauseIndex,
    this.activePace = TextStagePace.normal,
    this.isPause = false,
  });

  final int nextVisibleRunes;
  final int delayMs;
  final int? consumedPauseIndex;
  final TextStagePace activePace;
  final bool isPause;
}

/// 零 Flutter 依赖的流式安全正文剧场演出解析器（`#8`–`#11` + 02 三轨音频 + 05 通用视觉舞台）：
/// - 白名单仅放行 10 个极简语义标签：`<pace>`、`<pause/>`、`<tx>`、`<say>`、`<bgm/>`、`<amb/>`、`<sfx/>`、`<bg/>`、`<cue/>`、`<expr/>`；
/// - `<bgm/>`、`<amb/>`、`<sfx/>`、`<bg/>`、`<cue/>`、`<expr/>` 正文 100% 隐形，仅在吐字游标首次跨过或用户主动「重演」时按精准位置触发声画卡点；
/// - 绝不放行任意 HTML/CSS/JS；非白名单尖括号原样作为普通文本展示；
/// - 流式接收期间自动暂留末尾 <= 224 字符的未闭合半截白名单标签，彻底杜绝长属性 `<cue>`/`<say>` 标签闪露，超长自动回退原样输出永不卡死；
/// - 支持未闭合 `<say>` 块在流式输出期间即刻展开角色名、名后特效与渐隐细线，台词实时逐字吐出。
class TextNarrativeStageParser {
  const TextNarrativeStageParser._();

  static const int maxUnclosedTagTailLength = 224;
  static const int minPauseMs = 150;
  static const int maxPauseMs = 2000;
  static const int defaultPauseMs = 450;

  static final RegExp _whitelistProbeRe = RegExp(
    r'<(?:\/?(?:say|pace|tx|amb|sfx|bgm|bg|cue|expr)|pause)\b',
    caseSensitive: false,
  );

  /// 匹配模型误造的非白名单**纯英文小写成对 XML 标签**（如 `<tone>...</tone>`、`<note>...</note>`）。
  /// 严格排除白名单标签，不碰全大写终端码（`<ERR_13F>`）、中文尖括号（`<未识别>`）与数学不等号（`a < b`）。
  static final RegExp _hallucinatedPairedXmlRe = RegExp(
    r'<((?!say\b|pace\b|tx\b|pause\b|amb\b|sfx\b|bgm\b|bg\b|cue\b|expr\b)[a-z][a-z0-9_-]{0,15})(?:\s+[^<>]{0,80})?>([\s\S]*?)<\/\1>',
  );

  /// 匹配末尾可能是半截白名单标签（如 `<`、`</s`、`<tx color="#DC`、`<pause ms="50`、`<amb id="ra`、`<bgm id="pi`、`<sfx id="kn`、`<bg id="co`、`<cue id="ah`、`<expr id="sh`）。
  static final RegExp _partialTailTagRe = RegExp(
    r'<(?:\/?(?:s(?:a(?:y)?|f(?:x)?)?|a(?:m(?:b)?)?|p(?:a(?:c(?:e)?|u(?:s(?:e)?)?)?)?|t(?:x)?|b(?:g(?:m)?)?|c(?:u(?:e)?)?|e(?:x(?:p(?:r)?)?)?)?(?:[\s\/][^>]*)?)?$',
    caseSensitive: false,
  );

  static final RegExp _attrRe = RegExp(
    r'''([a-zA-Z][a-zA-Z0-9_-]*)\s*=\s*(?:"([^"]*)"|'([^']*)')''',
  );

  static final RegExp _topSayTagRe = RegExp(
    r'<(\/?)say\b([^>]*)>',
    caseSensitive: false,
  );

  static final RegExp _inlineTokenRe = RegExp(
    r'<pause\b([^>]*?)\/?>|<amb\b([^>]*?)\/?>|<\/amb\s*>|<sfx\b([^>]*?)\/?>|<\/sfx\s*>|<bg\b([^>]*?)\/?>|<\/bg\s*>|<cue\b([^>]*?)\/?>|<\/cue\s*>|<expr\b([^>]*?)\/?>|<\/expr\s*>|<(\/?)(pace|tx)\b([^>]*)>|\*\*((?:(?!\*\*).)+?)\*\*|~~((?:(?!~~).)+?)~~|\*((?:(?!\*|\n).)+?)\*|<bgm\b([^>]*?)\/?>|<\/bgm\s*>',
    caseSensitive: false,
    dotAll: true,
  );

  static bool containsStageMarkup(String raw) =>
      raw.contains('<') && _whitelistProbeRe.hasMatch(raw);

  /// 该段正文是否包含适合「重演」的剧场节奏/音频/视觉演出标签。
  static bool hasReplayableStagePerformance(String raw) =>
      containsStageMarkup(raw);

  /// 静默剥离模型自造的非白名单纯英文小写成对标签外壳，原样保留内部正文。
  /// 仅放行 10 个白名单标签（`<pace>`、`<pause/>`、`<tx>`、`<say>`、`<bgm/>`、`<amb/>`、`<sfx/>`、`<bg/>`、`<cue/>`、`<expr/>`），不引入隐藏别名。
  static String stripHallucinatedXmlShells(String raw) {
    if (!raw.contains('<') || !raw.contains('</')) return raw;
    var current = raw;
    for (var pass = 0; pass < 3; pass++) {
      final next = current.replaceAllMapped(
        _hallucinatedPairedXmlRe,
        (m) => m.group(2)!,
      );
      if (next == current) break;
      current = next;
    }
    return current;
  }

  /// 流式接收时剥离末尾尚未闭合的白名单半截标签（超 224 字符或非白名单前缀则保留原样）。
  static ({String safeText, bool withheldTail}) stripUnclosedStreamingTail(
    String raw,
  ) {
    final lastLt = raw.lastIndexOf('<');
    if (lastLt < 0) return (safeText: raw, withheldTail: false);
    final lastGt = raw.lastIndexOf('>');
    if (lastGt > lastLt) return (safeText: raw, withheldTail: false);
    final tail = raw.substring(lastLt);
    if (tail.length > maxUnclosedTagTailLength) {
      return (safeText: raw, withheldTail: false);
    }
    if (_partialTailTagRe.hasMatch(tail)) {
      return (safeText: raw.substring(0, lastLt), withheldTail: true);
    }
    return (safeText: raw, withheldTail: false);
  }

  static Map<String, String> parseAttributes(String raw) {
    final out = <String, String>{};
    for (final m in _attrRe.allMatches(raw)) {
      final k = m.group(1)!.toLowerCase();
      final v = (m.group(2) ?? m.group(3) ?? '').trim();
      out[k] = v;
    }
    return out;
  }

  /// 解析完整或流式进行中的叙事文本。
  static TextStageDocument parse(String raw, {bool streaming = false}) {
    final trimmedStart = raw.replaceFirst(RegExp(r'^[\r\n]+'), '');
    final tailResult = streaming
        ? stripUnclosedStreamingTail(trimmedStart)
        : (safeText: trimmedStart, withheldTail: false);
    final source = stripHallucinatedXmlShells(tailResult.safeText);
    final hasMarkup = containsStageMarkup(source);

    if (!hasMarkup) {
      final ops = source.isEmpty
          ? const <TextStageInlineOp>[]
          : <TextStageInlineOp>[TextStageTextOp(text: source)];
      return TextStageDocument(
        blocks: source.isEmpty
            ? const []
            : [TextStageProseBlock(rawText: source, ops: ops)],
        totalVisibleRunes: source.runes.length,
        hasStageMarkup: false,
        hasAudioMarkup: false,
        hasUnclosedTail: tailResult.withheldTail,
      );
    }

    final blocks = <TextStageBlock>[];
    var pauseCounter = 0;
    var audioCounter = 0;
    var visualCounter = 0;
    var cursor = 0;
    Map<String, String>? openSayAttrs;
    int? openSayContentStart;

    void emitProse(String rawSegment) {
      final cleaned = _trimOuterBlankLines(rawSegment);
      if (cleaned.isEmpty) return;
      final res = _tokenizeInline(
        cleaned,
        pauseCounter,
        audioCounter,
        visualCounter,
      );
      pauseCounter = res.nextPauseIndex;
      audioCounter = res.nextAudioIndex;
      visualCounter = res.nextVisualIndex;
      if (res.ops.isEmpty) return;
      blocks.add(TextStageProseBlock(rawText: cleaned, ops: res.ops));
    }

    void emitSay(
      Map<String, String> attrs,
      String rawContent, {
      bool isClosed = true,
    }) {
      final cleaned = _trimOuterBlankLines(rawContent);
      final name = (attrs['name'] ?? '').trim();
      final rawFx = (attrs['fx'] ?? '').trim();
      final fx = TextStageSayFx.fromName(rawFx);
      final tintRaw = (attrs['tintspeech'] ?? attrs['tint'] ?? '')
          .toLowerCase();
      final tintSpeech = tintRaw == 'true' || tintRaw == '1' || tintRaw == 'yes';

      final preOps = <TextStageInlineOp>[];
      int? entryVisualOpIndex;
      final visualTarget = (attrs['id'] ?? attrs['actor'] ?? name).trim();
      if (visualTarget.isNotEmpty) {
        final spriteMotion =
            TextStageSpriteFx.tryParse(
              attrs['motion'] ??
                  attrs['sprite_fx'] ??
                  attrs['spritefx'] ??
                  attrs['enter'],
            ) ??
            (fx == TextStageSayFx.none
                ? TextStageSpriteFx.tryParse(rawFx)
                : null);
        entryVisualOpIndex = visualCounter++;
        preOps.add(
          TextStageCueOp(
            opIndex: entryVisualOpIndex,
            id: visualTarget,
            pose: _nonEmpty(attrs['pose'] ?? attrs['body']),
            expr: _nonEmpty(attrs['expr'] ?? attrs['state']),
            slot: TextStageSlot.tryParse(attrs['slot']),
            scale: _tryParseScale(attrs['scale']),
            flip: _tryParseBool(attrs['flip']),
            glow: attrs['glow'],
            hasGlowAttr: attrs.containsKey('glow'),
            style: TextStageSpriteStyle.tryParse(
              attrs['style'] ?? attrs['vfx'] ?? attrs['visual_fx'],
            ),
            kine: TextStageBodyKine.tryParse(attrs['kine']),
            fx: spriteMotion,
            solo: _parseBoolFlag(attrs['solo']),
            fromSay: true,
          ),
        );
      }

      final res = _tokenizeInline(
        cleaned,
        pauseCounter,
        audioCounter,
        visualCounter,
        defaultVisualActor: visualTarget.isNotEmpty ? visualTarget : null,
        initialVisualOpIndex: entryVisualOpIndex,
      );
      pauseCounter = res.nextPauseIndex;
      audioCounter = res.nextAudioIndex;
      visualCounter = res.nextVisualIndex;
      blocks.add(
        TextStageSayBlock(
          name: name.isEmpty ? '???' : name,
          tone: (attrs['tone'] ?? attrs['color'] ?? '').trim(),
          fx: fx,
          sub: (attrs['sub'] ?? '').trim(),
          icon: (attrs['icon'] ?? '').trim(),
          tintSpeech: tintSpeech,
          isClosed: isClosed,
          entryVisualOpIndex: entryVisualOpIndex,
          ops: List.unmodifiable([...preOps, ...res.ops]),
        ),
      );
    }

    for (final m in _topSayTagRe.allMatches(source)) {
      final isClosing = m.group(1) == '/';
      if (!isClosing) {
        if (openSayAttrs == null) {
          if (m.start > cursor) {
            emitProse(source.substring(cursor, m.start));
          }
          openSayAttrs = parseAttributes(m.group(2) ?? '');
          openSayContentStart = m.end;
          cursor = m.end;
        } else {
          // 容错：模型忘记写前一个 </say> 就直接开了新 <say>，自动闭合前一块
          emitSay(openSayAttrs, source.substring(openSayContentStart!, m.start));
          openSayAttrs = parseAttributes(m.group(2) ?? '');
          openSayContentStart = m.end;
          cursor = m.end;
        }
      } else {
        if (openSayAttrs != null) {
          emitSay(openSayAttrs, source.substring(openSayContentStart!, m.start));
          openSayAttrs = null;
          openSayContentStart = null;
          cursor = m.end;
        } else {
          // 孤立的 </say>，忽略其标签文本，保留前文
          if (m.start > cursor) {
            emitProse(source.substring(cursor, m.start));
          }
          cursor = m.end;
        }
      }
    }

    if (openSayAttrs != null) {
      // 流式输出中尚未收到 </say>：直接展开当前角色块并实时渲染已到达台词（未闭合时暂不显示底部收尾线）
      emitSay(
        openSayAttrs,
        source.substring(openSayContentStart!),
        isClosed: !streaming,
      );
    } else if (cursor < source.length) {
      emitProse(source.substring(cursor));
    }

    var totalRunes = 0;
    for (final b in blocks) {
      for (final op in b.ops) {
        if (op is TextStageTextOp) totalRunes += op.runeLength;
      }
    }

    return TextStageDocument(
      blocks: List.unmodifiable(blocks),
      totalVisibleRunes: totalRunes,
      hasStageMarkup: true,
      hasAudioMarkup: audioCounter > 0,
      hasVisualMarkup: visualCounter > 0,
      hasUnclosedTail: tailResult.withheldTail,
    );
  }

  static String? _nonEmpty(String? s) {
    final v = s?.trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  static bool _parseBoolFlag(String? raw) {
    final s = (raw ?? '').trim().toLowerCase();
    return s == 'true' || s == '1' || s == 'yes';
  }

  static bool? _tryParseBool(String? raw) {
    if (raw == null) return null;
    final s = raw.trim().toLowerCase();
    if (s == 'true' || s == '1' || s == 'yes') return true;
    if (s == 'false' || s == '0' || s == 'no') return false;
    return null;
  }

  static double? _tryParseScale(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final v = double.tryParse(raw.trim());
    if (v == null || v.isNaN || v.isInfinite) return null;
    return v.clamp(0.4, 2.4).toDouble();
  }

  static ({
    List<TextStageInlineOp> ops,
    int nextPauseIndex,
    int nextAudioIndex,
    int nextVisualIndex,
  })
  _tokenizeInline(
    String text,
    int startPauseIndex,
    int startAudioIndex,
    int startVisualIndex, {
    String? defaultVisualActor,
    int? initialVisualOpIndex,
  }) {
    final ops = <TextStageInlineOp>[];
    final paceStack = <TextStagePace>[TextStagePace.normal];
    final styleStack = <TextStageInlineStyle>[const TextStageInlineStyle()];
    var pauseIdx = startPauseIndex;
    var audioIdx = startAudioIndex;
    var visualIdx = startVisualIndex;
    var activeVisualOpIndex = initialVisualOpIndex;
    var cursor = 0;

    TextStageInlineStyle currentStyle() {
      var acc = const TextStageInlineStyle();
      for (final s in styleStack) {
        acc = acc.merge(s);
      }
      return acc;
    }

    void pushText(String chunk, {TextStageInlineStyle? extraStyle}) {
      if (chunk.isEmpty) return;
      final merged = extraStyle == null
          ? currentStyle()
          : currentStyle().merge(extraStyle);
      ops.add(
        TextStageTextOp(
          text: chunk,
          style: merged,
          pace: paceStack.last,
          visualOpIndex: activeVisualOpIndex,
        ),
      );
    }

    for (final m in _inlineTokenRe.allMatches(text)) {
      if (m.start > cursor) {
        pushText(text.substring(cursor, m.start));
      }
      final full = m.group(0)!;
      final lower = full.toLowerCase();
      if (lower.startsWith('<pause')) {
        final attrs = parseAttributes(m.group(1) ?? '');
        final parsedMs = int.tryParse(attrs['ms'] ?? '') ?? defaultPauseMs;
        ops.add(
          TextStagePauseOp(
            ms: parsedMs.clamp(minPauseMs, maxPauseMs),
            pauseIndex: pauseIdx++,
          ),
        );
      } else if (lower.startsWith('<amb')) {
        final attrs = parseAttributes(m.group(2) ?? '');
        final resolved = TextSoundscapeCatalog.resolveAmbId(attrs['id']);
        if (resolved != null) {
          final vol = (double.tryParse(attrs['vol'] ?? '') ?? 0.60)
              .clamp(0.05, 1.0)
              .toDouble();
          final fade = (int.tryParse(attrs['fade'] ?? attrs['fadems'] ?? '') ?? 900)
              .clamp(60, 6000);
          final filter = TextAudioFilter.fromName(attrs['filter']);
          final pan = (double.tryParse(attrs['pan'] ?? '') ?? 0.0)
              .clamp(-1.0, 1.0)
              .toDouble();
          final pitch = (double.tryParse(attrs['pitch'] ?? '') ?? 1.0)
              .clamp(0.75, 1.30)
              .toDouble();
          final offRaw = (attrs['off'] ?? '').toLowerCase();
          final off = offRaw == 'true' || offRaw == '1' || offRaw == 'yes';
          ops.add(
            TextStageAmbOp(
              opIndex: audioIdx++,
              id: resolved,
              vol: vol,
              fadeMs: fade,
              filter: filter,
              pan: pan,
              pitch: pitch,
              off: off,
            ),
          );
        }
      } else if (lower.startsWith('</amb') ||
          lower.startsWith('</bgm') ||
          lower.startsWith('</sfx') ||
          lower.startsWith('</bg') ||
          lower.startsWith('</cue') ||
          lower.startsWith('</expr')) {
        // 静默忽略误写闭合尾标
      } else if (lower.startsWith('<bgm')) {
        final attrs = parseAttributes(m.group(13) ?? '');
        final offRaw = (attrs['off'] ?? '').toLowerCase();
        final off = offRaw == 'true' || offRaw == '1' || offRaw == 'yes';
        final resolved =
            TextSoundscapeCatalog.resolveBgmId(attrs['id']) ??
            (off ? 'off' : null);
        if (resolved != null) {
          final vol = (double.tryParse(attrs['vol'] ?? '') ?? 0.65)
              .clamp(0.05, 1.0)
              .toDouble();
          final fade =
              (int.tryParse(attrs['fade'] ?? attrs['fadems'] ?? '') ?? 1200)
                  .clamp(80, 6000);
          ops.add(
            TextStageBgmOp(
              opIndex: audioIdx++,
              id: resolved,
              vol: vol,
              fadeMs: fade,
              off: off,
            ),
          );
        }
      } else if (lower.startsWith('<sfx')) {
        final attrs = parseAttributes(m.group(3) ?? '');
        final resolved = TextSoundscapeCatalog.resolveSfxId(attrs['id']);
        if (resolved != null) {
          final vol = (double.tryParse(attrs['vol'] ?? '') ?? 0.85)
              .clamp(0.05, 1.0)
              .toDouble();
          final filter = TextAudioFilter.fromName(attrs['filter']);
          final pan = (double.tryParse(attrs['pan'] ?? '') ?? 0.0)
              .clamp(-1.0, 1.0)
              .toDouble();
          final pitch = (double.tryParse(attrs['pitch'] ?? '') ?? 1.0)
              .clamp(0.75, 1.30)
              .toDouble();
          ops.add(
            TextStageSfxOp(
              opIndex: audioIdx++,
              id: resolved,
              vol: vol,
              filter: filter,
              pan: pan,
              pitch: pitch,
            ),
          );
        }
      } else if (lower.startsWith('<bg')) {
        final attrs = parseAttributes(m.group(4) ?? '');
        final bgId = _nonEmpty(attrs['id'] ?? attrs['image']);
        final transitionRaw = _nonEmpty(attrs['transition'] ?? attrs['tr']);
        final transition = transitionRaw != null
            ? TextStageBgTransition.fromName(transitionRaw)
            : null;
        final blur = _tryParseBool(attrs['blur']);
        if (bgId != null || transition != null || blur != null) {
          final idx = visualIdx++;
          activeVisualOpIndex = idx;
          ops.add(
            TextStageBgOp(
              opIndex: idx,
              id: bgId,
              transition: transition,
              blur: blur,
            ),
          );
        }
      } else if (lower.startsWith('<cue')) {
        final attrs = parseAttributes(m.group(5) ?? '');
        final rawId = _nonEmpty(
          attrs['id'] ?? attrs['actor'] ?? attrs['entity'] ?? defaultVisualActor,
        );
        final isClearAll =
            _parseBoolFlag(attrs['clear']) ||
            (_parseBoolFlag(attrs['leave']) &&
                (rawId?.toLowerCase() == 'all' ||
                    (attrs['slot']?.trim().toLowerCase() == 'all')));
        final isLeave = _parseBoolFlag(attrs['leave']) || isClearAll;
        if (isClearAll || rawId != null) {
          final idx = visualIdx++;
          activeVisualOpIndex = idx;
          ops.add(
            TextStageCueOp(
              opIndex: idx,
              id: rawId ?? 'all',
              pose: _nonEmpty(attrs['pose'] ?? attrs['body']),
              expr: _nonEmpty(attrs['expr'] ?? attrs['state']),
              slot: TextStageSlot.tryParse(attrs['slot']),
              scale: _tryParseScale(attrs['scale']),
              flip: _tryParseBool(attrs['flip']),
              glow: attrs['glow'],
              hasGlowAttr: attrs.containsKey('glow'),
              style: TextStageSpriteStyle.tryParse(
                attrs['style'] ??
                    attrs['vfx'] ??
                    attrs['visual_fx'] ??
                    attrs['effect'],
              ),
              kine: TextStageBodyKine.tryParse(attrs['kine']),
              fx: TextStageSpriteFx.tryParse(
                attrs['fx'] ?? attrs['motion'] ?? attrs['enter'],
              ),
              solo: _parseBoolFlag(attrs['solo']),
              isLeave: isLeave,
              isClearAll: isClearAll,
            ),
          );
        }
      } else if (lower.startsWith('<expr')) {
        final attrs = parseAttributes(m.group(6) ?? '');
        final actor = _nonEmpty(
          attrs['actor'] ?? attrs['entity'] ?? attrs['who'] ?? defaultVisualActor,
        );
        final expr = _nonEmpty(attrs['id'] ?? attrs['expr'] ?? attrs['state']);
        final pose = _nonEmpty(attrs['pose'] ?? attrs['body']);
        final style = TextStageSpriteStyle.tryParse(
          attrs['style'] ??
              attrs['vfx'] ??
              attrs['visual_fx'] ??
              attrs['effect'],
        );
        final kine = TextStageBodyKine.tryParse(attrs['kine']);
        final fx = TextStageSpriteFx.tryParse(
          attrs['fx'] ?? attrs['motion'] ?? attrs['enter'],
        );
        final flip = _tryParseBool(attrs['flip']);
        final slot = TextStageSlot.tryParse(attrs['slot']);
        if (actor != null &&
            (expr != null ||
                pose != null ||
                style != null ||
                kine != null ||
                fx != null ||
                flip != null ||
                slot != null ||
                attrs.containsKey('glow'))) {
          final idx = visualIdx++;
          activeVisualOpIndex = idx;
          ops.add(
            TextStageCueOp(
              opIndex: idx,
              id: actor,
              pose: pose,
              expr: expr,
              slot: slot,
              scale: _tryParseScale(attrs['scale']),
              flip: flip,
              glow: attrs['glow'],
              hasGlowAttr: attrs.containsKey('glow'),
              style: style,
              kine: kine,
              fx: fx,
              fromSay: defaultVisualActor != null,
            ),
          );
        }
      } else if (m.group(8) != null) {
        final closing = m.group(7) == '/';
        final tag = m.group(8)!.toLowerCase();
        if (tag == 'pace') {
          if (closing) {
            if (paceStack.length > 1) paceStack.removeLast();
          } else {
            final attrs = parseAttributes(m.group(9) ?? '');
            paceStack.add(TextStagePace.fromName(attrs['v'] ?? attrs['speed']));
          }
        } else if (tag == 'tx') {
          if (closing) {
            if (styleStack.length > 1) styleStack.removeLast();
          } else {
            final attrs = parseAttributes(m.group(9) ?? '');
            styleStack.add(
              TextStageInlineStyle(
                color: (attrs['color'] ?? attrs['tone'] ?? '').trim(),
                size: TextStageSize.tryParse(attrs['size']),
                font: TextStageFont.tryParse(attrs['font']),
                fx: TextStageTextFx.tryParse(attrs['fx']) ?? TextStageTextFx.none,
              ),
            );
          }
        }
      } else if (m.group(10) != null) {
        // **bold**
        pushText(m.group(10)!, extraStyle: const TextStageInlineStyle(bold: true));
      } else if (m.group(11) != null) {
        // ~~strike~~
        pushText(
          m.group(11)!,
          extraStyle: const TextStageInlineStyle(strike: true),
        );
      } else if (m.group(12) != null) {
        // *italic*
        pushText(
          m.group(12)!,
          extraStyle: const TextStageInlineStyle(italic: true),
        );
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      pushText(text.substring(cursor));
    }

    return (
      ops: List.unmodifiable(ops),
      nextPauseIndex: pauseIdx,
      nextAudioIndex: audioIdx,
      nextVisualIndex: visualIdx,
    );
  }

  /// 收集截至 `revealedRunes`（含当前字符边界）尚未触发的全部音频指令，严格保持原文出现顺序。
  static List<TextStageAudioOp> collectDueAudioOps(
    TextStageDocument doc, {
    required int revealedRunes,
    required Set<int> consumedAudioOps,
  }) {
    if (!doc.hasAudioMarkup) return const [];
    final due = <TextStageAudioOp>[];
    var seenRunes = 0;
    for (final block in doc.blocks) {
      for (final op in block.ops) {
        if (op is TextStageAudioOp) {
          if (seenRunes <= revealedRunes &&
              !consumedAudioOps.contains(op.opIndex)) {
            due.add(op);
          }
        } else if (op is TextStageTextOp) {
          seenRunes += op.runeLength;
          if (seenRunes > revealedRunes) {
            return due;
          }
        }
      }
    }
    return due;
  }

  /// 模拟整段正文中的所有 `<amb/>` 指令，计算该段结束后的最终持续声场快照（供段落快照持久化与回档恢复）。
  static List<TextSoundAmbLayer> extractFinalAmbSnapshot(
    String raw, {
    List<TextSoundAmbLayer> baseLayers = const [],
    int maxLayers = 6,
  }) {
    final doc = parse(raw, streaming: false);
    if (!doc.hasAudioMarkup) return List.unmodifiable(baseLayers);
    final layers = [...baseLayers];
    for (final block in doc.blocks) {
      for (final op in block.ops) {
        if (op is! TextStageAmbOp) continue;
        if (op.isStopAll) {
          layers.clear();
          continue;
        }
        if (op.off) {
          layers.removeWhere((l) => l.id == op.id);
          continue;
        }
        final nextLayer = TextSoundAmbLayer(
          id: op.id,
          vol: op.vol,
          fadeMs: op.fadeMs,
          filter: op.filter,
          pan: op.pan,
          pitch: op.pitch,
        );
        final idx = layers.indexWhere((l) => l.id == op.id);
        if (idx >= 0) {
          layers[idx] = nextLayer;
        } else {
          while (layers.length >= maxLayers) {
            layers.removeAt(0);
          }
          layers.add(nextLayer);
        }
      }
    }
    return List.unmodifiable(layers);
  }

  /// 确定性折叠整段正文内的 `<bgm/>` 指令，算出该段结束时的单轨背景音乐状态（供快照、回档、切分支与重启恢复）。
  static TextSoundBgmState? extractFinalBgm(
    String raw, {
    TextSoundBgmState? baseBgm,
  }) {
    final doc = parse(raw, streaming: false);
    if (!doc.hasAudioMarkup) return baseBgm;
    var current = baseBgm;
    for (final block in doc.blocks) {
      for (final op in block.ops) {
        if (op is! TextStageBgmOp) continue;
        if (op.isStop) {
          current = null;
        } else {
          current = TextSoundBgmState(
            id: op.id,
            vol: op.vol,
            fadeMs: op.fadeMs,
          );
        }
      }
    }
    return current;
  }

  /// 收集截至 `revealedRunes`（含当前字符边界）尚未触发的全部视觉舞台指令，严格保持原文出现顺序。
  static List<TextStageVisualOp> collectDueVisualOps(
    TextStageDocument doc, {
    required int revealedRunes,
    required Set<int> consumedVisualOps,
  }) {
    if (!doc.hasVisualMarkup) return const [];
    final due = <TextStageVisualOp>[];
    var seenRunes = 0;
    for (final block in doc.blocks) {
      for (final op in block.ops) {
        if (op is TextStageVisualOp) {
          if (seenRunes <= revealedRunes &&
              !consumedVisualOps.contains(op.opIndex)) {
            due.add(op);
          }
        } else if (op is TextStageTextOp) {
          seenRunes += op.runeLength;
          if (seenRunes > revealedRunes) {
            return due;
          }
        }
      }
    }
    return due;
  }

  /// 将单条流式视觉指令归约到视觉舞台快照上。
  static TextStageVisualSnapshot applyVisualOp(
    TextStageVisualSnapshot snapshot,
    TextStageVisualOp op, {
    required List<TextStageEntity> entities,
    required List<TextStageBackdropAsset> backdrops,
    int fxSeq = 0,
  }) {
    if (op is TextStageBgOp) {
      return TextStageVisualReducer.applyBackdrop(
        snapshot,
        id: op.id,
        transition: op.transition,
        blur: op.blur,
        backdrops: backdrops,
      );
    }
    if (op is TextStageCueOp) {
      return TextStageVisualReducer.applyEntityCue(
        snapshot,
        rawId: op.id,
        pose: op.pose,
        expr: op.expr,
        slot: op.slot,
        scale: op.scale,
        flip: op.flip,
        glow: op.glow,
        hasGlowAttr: op.hasGlowAttr,
        style: op.style,
        kine: op.kine,
        fx: op.fx,
        solo: op.solo,
        isLeave: op.isLeave,
        isClearAll: op.isClearAll,
        fromSay: op.fromSay,
        fxSeq: fxSeq,
        entities: entities,
      );
    }
    return snapshot;
  }

  /// 确定性折叠整段正文内的全部视觉舞台指令（供段落落盘快照、回档、切分支与重启恢复）。
  static TextStageVisualSnapshot extractFinalVisualSnapshot(
    String raw, {
    TextStageVisualSnapshot baseSnapshot = TextStageVisualSnapshot.empty,
    required List<TextStageEntity> entities,
    required List<TextStageBackdropAsset> backdrops,
  }) {
    if (entities.isEmpty && backdrops.isEmpty) {
      return baseSnapshot.withoutTransientFx();
    }
    final doc = parse(raw, streaming: false);
    if (!doc.hasVisualMarkup) return baseSnapshot.withoutTransientFx();
    var acc = baseSnapshot.withoutTransientFx();
    for (final block in doc.blocks) {
      for (final op in block.ops) {
        if (op is TextStageVisualOp) {
          acc = applyVisualOp(acc, op, entities: entities, backdrops: backdrops);
        }
      }
    }
    return acc.withoutTransientFx();
  }

  /// 确定性折叠截至 `targetOpIndex`（含）的视觉舞台指令（点击历史台词/节点 100% 精确还原当时背景与立绘，绝不残留未来角色）。
  static TextStageVisualSnapshot extractVisualSnapshotAtOp(
    String raw, {
    required int targetOpIndex,
    TextStageVisualSnapshot baseSnapshot = TextStageVisualSnapshot.empty,
    required List<TextStageEntity> entities,
    required List<TextStageBackdropAsset> backdrops,
  }) {
    if (entities.isEmpty && backdrops.isEmpty) {
      return baseSnapshot.withoutTransientFx();
    }
    final doc = parse(raw, streaming: false);
    if (!doc.hasVisualMarkup) return baseSnapshot.withoutTransientFx();
    var acc = baseSnapshot.withoutTransientFx();
    for (final block in doc.blocks) {
      for (final op in block.ops) {
        if (op is TextStageVisualOp) {
          if (op.opIndex > targetOpIndex) {
            return acc.withoutTransientFx();
          }
          acc = applyVisualOp(acc, op, entities: entities, backdrops: backdrops);
        }
      }
    }
    return acc.withoutTransientFx();
  }

  /// 剥离所有剧场演出标签及误造小写成对标签，还原洁净可读纯文本（用于复制、导出、字数统计、摘要与检索）。
  static String stripNarrativeStageMarkup(String raw) {
    var out = stripHallucinatedXmlShells(raw);
    if (!containsStageMarkup(out)) return out;
    out = out.replaceAll(
      RegExp(
        r'<(?:pause|amb|bgm|sfx|bg|cue|expr)\b[^>]*?\/?>|<\/(?:amb|bgm|sfx|bg|cue|expr)\s*>',
        caseSensitive: false,
      ),
      '',
    );
    out = out.replaceAllMapped(
      RegExp(r'<say\b([^>]*)>', caseSensitive: false),
      (m) {
        final attrs = parseAttributes(m.group(1) ?? '');
        final name = (attrs['name'] ?? '').trim();
        return name.isNotEmpty ? '\n$name：\n' : '\n';
      },
    );
    out = out.replaceAll(
      RegExp(r'<\/?(?:say|pace|tx)\b[^>]*>', caseSensitive: false),
      '',
    );
    out = out.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return out.trim();
  }

  /// 计算流式吐字缓冲队列的下一步推进量与延时（纯函数，便于全覆盖单测）。
  static TextStageRevealStep? nextRevealStep(
    TextStageDocument doc, {
    required int revealedRunes,
    required Set<int> consumedPauses,
    required TextRevealSpeed speed,
  }) {
    if (revealedRunes >= doc.totalVisibleRunes) return null;
    if (speed == TextRevealSpeed.instant) {
      return TextStageRevealStep(
        nextVisibleRunes: doc.totalVisibleRunes,
        delayMs: 0,
        activePace: TextStagePace.instant,
      );
    }

    var seenRunes = 0;
    for (final block in doc.blocks) {
      for (final op in block.ops) {
        if (op is TextStagePauseOp) {
          if (seenRunes == revealedRunes &&
              !consumedPauses.contains(op.pauseIndex)) {
            final waitMs = (op.ms * speed.multiplier).round().clamp(60, 3100);
            return TextStageRevealStep(
              nextVisibleRunes: revealedRunes,
              delayMs: waitMs,
              consumedPauseIndex: op.pauseIndex,
              isPause: true,
            );
          }
          continue;
        }
        if (op is TextStageTextOp) {
          final endRunes = seenRunes + op.runeLength;
          if (revealedRunes < endRunes) {
            if (op.pace == TextStagePace.instant) {
              return TextStageRevealStep(
                nextVisibleRunes: endRunes,
                delayMs: 12,
                activePace: TextStagePace.instant,
              );
            }
            final delay = (op.pace.baseMsPerChar * speed.multiplier)
                .round()
                .clamp(6, 220);
            var advance = 1;
            final runes = op.text.runes.toList(growable: false);
            final localIdx = revealedRunes - seenRunes;
            if (localIdx < runes.length &&
                (runes[localIdx] == 0x0A || runes[localIdx] == 0x0D)) {
              var cursor = localIdx;
              while (cursor < runes.length &&
                  (runes[cursor] == 0x0A ||
                      runes[cursor] == 0x0D ||
                      runes[cursor] == 0x20 ||
                      runes[cursor] == 0x09)) {
                cursor++;
              }
              if (cursor < runes.length) {
                cursor++;
              }
              advance = cursor - localIdx;
            }
            return TextStageRevealStep(
              nextVisibleRunes: revealedRunes + advance,
              delayMs: delay,
              activePace: op.pace,
            );
          }
          seenRunes = endRunes;
        }
      }
    }
    return TextStageRevealStep(
      nextVisibleRunes: doc.totalVisibleRunes,
      delayMs: 0,
    );
  }

  static String _trimOuterBlankLines(String s) {
    var out = s;
    out = out.replaceFirst(RegExp(r'^(?:[ \t]*\r?\n)+'), '');
    out = out.replaceFirst(RegExp(r'(?:\r?\n[ \t]*)+$'), '');
    return out;
  }
}
