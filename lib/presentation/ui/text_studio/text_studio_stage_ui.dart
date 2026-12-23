import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../data/models/text_studio/text_narrative_stage_parser.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/app_visibility_scope.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_text.dart';
import 'text_pixel_icon.dart';
import 'text_studio_markdown.dart';

/// 将 `<tx font="...">` 映射到项目现有 6 套零额外包体字体栈（`#9`）。
TextStyle resolveStageFontStyle(TextStyle base, TextStageFont? font) {
  switch (font) {
    case null:
    case TextStageFont.sans:
      return base;
    case TextStageFont.serif:
      return base.copyWith(
        fontFamily: 'Georgia',
        fontFamilyFallback: const [
          'Noto Serif SC',
          'Source Han Serif SC',
          'Noto Serif CJK SC',
          'STSong',
          'Songti SC',
          'SimSun',
          'HarmonyOS Sans SC',
        ],
      );
    case TextStageFont.mono:
      return base.copyWith(
        fontFamily: 'Geist Mono',
        fontFamilyFallback: const ['HarmonyOS Sans SC', 'Consolas', 'monospace'],
        fontFeatures: const [FontFeature.tabularFigures()],
      );
    case TextStageFont.kai:
      return base.copyWith(
        fontFamily: 'KaiTi',
        fontFamilyFallback: const [
          'LXGW WenKai',
          'STKaiti',
          'FangSong',
          'Georgia',
          'HarmonyOS Sans SC',
        ],
      );
    case TextStageFont.pixel:
      return base.copyWith(
        fontFamily: 'Geist Pixel Square',
        fontFamilyFallback: const ['Geist Mono', 'HarmonyOS Sans SC'],
        letterSpacing: 0.7,
      );
    case TextStageFont.display:
      return base.copyWith(
        fontFamily: 'HarmonyOS Sans SC',
        fontWeight: FontWeight.w800,
        letterSpacing: -0.25,
      );
  }
}

/// 结合深浅主题对比度保护解析剧场文字与角色主色。
Color resolveStageColor(UiColors c, String rawColor, {bool deepenInLight = true}) {
  final base = resolveNarrativeToneColor(c, rawColor);
  if (!c.dark && deepenInLight) {
    final lum = base.computeLuminance();
    if (lum > 0.36) {
      return Color.lerp(base, const Color(0xFF141414), 0.24) ?? base;
    }
  }
  return base;
}

/// 流式剧场正文主渲染组件（`#8`–`#11` + 02 沉浸声场流式卡点与段落重演）：
/// - 历史段打开即静帧完整呈现，零定时器开销，绝不自动重播旧音效；
/// - 仅当前正在生成的流式末段或用户显式点击「重演」时激活 `RevealQueue`，严格遵守 `<pace>`、`<pause/>`、`<amb/>`、`<sfx/>`；
/// - 玩家点击正在吐字的段落或「跳过重演」可瞬间全显并平滑落定声场；关闭 `enableStageFx` 时退化为纯净书页。
class TextStudioStageProseView extends StatefulWidget {
  const TextStudioStageProseView({
    super.key,
    required this.rawText,
    required this.baseStyle,
    this.isStreaming = false,
    this.revealSpeed = TextRevealSpeed.normal,
    this.enableStageFx = true,
    this.replayToken = 0,
    this.skipReplayToken = 0,
    this.onReplayActiveChanged,
    this.onStageAudioCue,
    this.hasVisualAssets = false,
    this.onStageVisualCue,
    this.onInspectVisualOp,
    this.trailingCaret,
    this.activeLorebooks = const [],
    this.onTapLoreKeyword,
  });

  final String rawText;
  final TextStyle baseStyle;
  final bool isStreaming;
  final TextRevealSpeed revealSpeed;
  final bool enableStageFx;
  final int replayToken;
  final int skipReplayToken;
  final ValueChanged<bool>? onReplayActiveChanged;
  final void Function(TextStageAudioOp op, {required bool isReplay})?
  onStageAudioCue;
  final bool hasVisualAssets;
  final void Function(TextStageVisualOp op, {required bool isReplay})?
  onStageVisualCue;
  final ValueChanged<int>? onInspectVisualOp;
  final Widget? trailingCaret;
  final List<TextLorebookEntry> activeLorebooks;
  final ValueChanged<TextLorebookEntry>? onTapLoreKeyword;

  @override
  State<TextStudioStageProseView> createState() =>
      _TextStudioStageProseViewState();
}

class _TextStudioStageProseViewState extends State<TextStudioStageProseView> {
  Timer? _revealTimer;
  int _revealedRunes = 0;
  bool _activelyRevealing = false;
  bool _isUserReplay = false;
  bool _skippedByUser = false;
  final Set<int> _consumedPauses = <int>{};
  final Set<int> _consumedAudioOps = <int>{};
  final Set<int> _consumedVisualOps = <int>{};
  late TextStageDocument _doc;

  TextRevealSpeed get _effectiveRevealSpeed =>
      _isUserReplay && widget.revealSpeed == TextRevealSpeed.instant
          ? TextRevealSpeed.normal
          : widget.revealSpeed;

  void _notifyReplayState(bool active) {
    final cb = widget.onReplayActiveChanged;
    if (cb == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) cb(active);
    });
  }

  void _flushDueAudioOps({
    required bool isReplay,
    bool ambOnly = false,
  }) {
    if (!widget.enableStageFx || !_doc.hasAudioMarkup) return;
    final cb = widget.onStageAudioCue;
    if (cb == null) return;
    final due = TextNarrativeStageParser.collectDueAudioOps(
      _doc,
      revealedRunes: _revealedRunes,
      consumedAudioOps: _consumedAudioOps,
    );
    for (final op in due) {
      _consumedAudioOps.add(op.opIndex);
      if (ambOnly && op is! TextStageAmbOp) continue;
      cb(op, isReplay: isReplay);
    }
  }

  void _flushDueVisualOps({
    required bool isReplay,
    bool suppressFx = false,
  }) {
    if (!widget.enableStageFx || !_doc.hasVisualMarkup) return;
    final cb = widget.onStageVisualCue;
    if (cb == null) return;
    final due = TextNarrativeStageParser.collectDueVisualOps(
      _doc,
      revealedRunes: _revealedRunes,
      consumedVisualOps: _consumedVisualOps,
    );
    for (final op in due) {
      _consumedVisualOps.add(op.opIndex);
      if (suppressFx && op is TextStageCueOp && op.fx != null) {
        cb(
          TextStageCueOp(
            opIndex: op.opIndex,
            id: op.id,
            pose: op.pose,
            expr: op.expr,
            slot: op.slot,
            scale: op.scale,
            flip: op.flip,
            glow: op.glow,
            hasGlowAttr: op.hasGlowAttr,
            style: op.style,
            kine: op.kine,
            fx: null,
            solo: op.solo,
            isLeave: op.isLeave,
            isClearAll: op.isClearAll,
            fromSay: op.fromSay,
          ),
          isReplay: isReplay,
        );
      } else {
        cb(op, isReplay: isReplay);
      }
    }
  }

  void _startUserReplay() {
    _cancelTimer();
    _consumedPauses.clear();
    _consumedAudioOps.clear();
    _consumedVisualOps.clear();
    _skippedByUser = false;
    _isUserReplay = true;
    _activelyRevealing = true;
    _revealedRunes = 0;
    _notifyReplayState(true);
    _flushDueAudioOps(isReplay: true);
    _flushDueVisualOps(isReplay: true);
    _scheduleNextTick();
  }

  @override
  void initState() {
    super.initState();
    _doc = TextNarrativeStageParser.parse(
      widget.rawText,
      streaming: widget.isStreaming,
    );
    if (widget.isStreaming && widget.enableStageFx) {
      if (widget.revealSpeed != TextRevealSpeed.instant) {
        _activelyRevealing = true;
        _revealedRunes = 0;
        _flushDueAudioOps(isReplay: false);
        _flushDueVisualOps(isReplay: false);
        _scheduleNextTick();
      } else {
        _revealedRunes = _doc.totalVisibleRunes;
        _activelyRevealing = false;
        _flushDueAudioOps(isReplay: false, ambOnly: true);
        _flushDueVisualOps(isReplay: false, suppressFx: true);
      }
    } else {
      _revealedRunes = _doc.totalVisibleRunes;
      _activelyRevealing = false;
    }
  }

  @override
  void didUpdateWidget(covariant TextStudioStageProseView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final rawChanged = oldWidget.rawText != widget.rawText;
    final streamChanged = oldWidget.isStreaming != widget.isStreaming;
    if (rawChanged || streamChanged) {
      _doc = TextNarrativeStageParser.parse(
        widget.rawText,
        streaming: widget.isStreaming,
      );
      if ((!widget.isStreaming && rawChanged) ||
          widget.rawText.length < oldWidget.rawText.length) {
        // 切换任意分支、编辑文本或重生成：清空旧游标并终止未完重演
        _cancelTimer();
        final wasReplay = _isUserReplay;
        _consumedPauses.clear();
        _consumedAudioOps.clear();
        _consumedVisualOps.clear();
        _skippedByUser = false;
        _isUserReplay = false;
        _activelyRevealing = false;
        _revealedRunes = widget.isStreaming ? 0 : _doc.totalVisibleRunes;
        if (wasReplay) _notifyReplayState(false);
      }
    }

    if (widget.replayToken != oldWidget.replayToken &&
        widget.replayToken > 0 &&
        !widget.isStreaming &&
        widget.enableStageFx) {
      _startUserReplay();
      return;
    }

    if (widget.skipReplayToken != oldWidget.skipReplayToken &&
        widget.skipReplayToken > 0) {
      _skipToFull(inDidUpdate: true);
      return;
    }

    if (!widget.enableStageFx ||
        (!_isUserReplay && widget.revealSpeed == TextRevealSpeed.instant)) {
      _cancelTimer();
      final wasReplay = _isUserReplay;
      _activelyRevealing = false;
      _isUserReplay = false;
      _revealedRunes = _doc.totalVisibleRunes;
      if (widget.isStreaming && widget.enableStageFx) {
        _flushDueAudioOps(isReplay: false, ambOnly: true);
        _flushDueVisualOps(isReplay: false, suppressFx: true);
      }
      if (wasReplay) _notifyReplayState(false);
      return;
    }

    if (widget.isStreaming && !_skippedByUser) {
      _activelyRevealing = true;
      _flushDueAudioOps(isReplay: false);
      _flushDueVisualOps(isReplay: false);
      if (_revealTimer == null && _revealedRunes < _doc.totalVisibleRunes) {
        _scheduleNextTick();
      }
    } else if (_activelyRevealing && !_skippedByUser) {
      // 流刚结束或重演进行中：平滑播完余下字数（玩家可点击瞬间全显）
      if (_revealedRunes >= _doc.totalVisibleRunes) {
        _flushDueAudioOps(isReplay: _isUserReplay);
        _flushDueVisualOps(isReplay: _isUserReplay);
        _cancelTimer();
        final wasReplay = _isUserReplay;
        _activelyRevealing = false;
        _isUserReplay = false;
        if (wasReplay) _notifyReplayState(false);
      } else if (_revealTimer == null) {
        _scheduleNextTick();
      }
    } else {
      _cancelTimer();
      _revealedRunes = _doc.totalVisibleRunes;
    }
  }

  @override
  void dispose() {
    _cancelTimer();
    super.dispose();
  }

  void _cancelTimer() {
    _revealTimer?.cancel();
    _revealTimer = null;
  }

  void _skipToFull({bool inDidUpdate = false}) {
    final wasReplay = _isUserReplay;
    if (!_activelyRevealing && _revealedRunes >= _doc.totalVisibleRunes) {
      if (wasReplay) {
        _isUserReplay = false;
        _notifyReplayState(false);
      }
      return;
    }
    _cancelTimer();
    void applySkip() {
      _skippedByUser = true;
      _activelyRevealing = false;
      _isUserReplay = false;
      _revealedRunes = _doc.totalVisibleRunes;
    }

    if (inDidUpdate) {
      applySkip();
    } else {
      setState(applySkip);
    }
    _flushDueAudioOps(isReplay: wasReplay, ambOnly: true);
    _flushDueVisualOps(isReplay: wasReplay, suppressFx: true);
    if (wasReplay) _notifyReplayState(false);
  }

  void _scheduleNextTick() {
    _cancelTimer();
    if (!mounted) return;
    _flushDueAudioOps(isReplay: _isUserReplay);
    _flushDueVisualOps(isReplay: _isUserReplay);
    final step = TextNarrativeStageParser.nextRevealStep(
      _doc,
      revealedRunes: _revealedRunes,
      consumedPauses: _consumedPauses,
      speed: _effectiveRevealSpeed,
    );
    if (step == null) {
      if (!widget.isStreaming && _activelyRevealing) {
        final wasReplay = _isUserReplay;
        setState(() {
          _activelyRevealing = false;
          _isUserReplay = false;
        });
        if (wasReplay) _notifyReplayState(false);
      }
      return;
    }
    if (step.delayMs <= 0) {
      final wasReplay = _isUserReplay;
      var endedReplay = false;
      setState(() {
        if (step.consumedPauseIndex != null) {
          _consumedPauses.add(step.consumedPauseIndex!);
        }
        _revealedRunes = step.nextVisibleRunes;
        if (!widget.isStreaming && _revealedRunes >= _doc.totalVisibleRunes) {
          _activelyRevealing = false;
          _isUserReplay = false;
          endedReplay = wasReplay;
        }
      });
      _flushDueAudioOps(isReplay: wasReplay);
      _flushDueVisualOps(isReplay: wasReplay);
      if (endedReplay) _notifyReplayState(false);
      if (_revealedRunes < _doc.totalVisibleRunes) {
        _scheduleNextTick();
      }
      return;
    }
    _revealTimer = Timer(Duration(milliseconds: step.delayMs), () {
      if (!mounted) return;
      _revealTimer = null;
      final wasReplay = _isUserReplay;
      var endedReplay = false;
      setState(() {
        if (step.consumedPauseIndex != null) {
          _consumedPauses.add(step.consumedPauseIndex!);
        }
        _revealedRunes = step.nextVisibleRunes;
        if (!widget.isStreaming && _revealedRunes >= _doc.totalVisibleRunes) {
          _activelyRevealing = false;
          _isUserReplay = false;
          endedReplay = wasReplay;
        }
      });
      _flushDueAudioOps(isReplay: wasReplay);
      _flushDueVisualOps(isReplay: wasReplay);
      if (endedReplay) _notifyReplayState(false);
      if (_revealedRunes < _doc.totalVisibleRunes) {
        _scheduleNextTick();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final fxLive = widget.enableStageFx && !reducedMotion;

    // 1. 玩家关闭演出总开关：洁净纯文本书页直出
    if (!widget.enableStageFx) {
      return TextStudioProseMarkdown(
        rawText: TextNarrativeStageParser.stripNarrativeStageMarkup(
          widget.rawText,
        ),
        baseStyle: widget.baseStyle,
        activeLorebooks: widget.activeLorebooks,
        onTapLoreKeyword: widget.onTapLoreKeyword ?? (_) {},
        trailingCaret: widget.trailingCaret,
      );
    }

    // 2. 零开销快路径：历史静帧且不含任何白名单标签时直走原有 GFM Markdown 渲染
    final stillRevealing =
        !reducedMotion &&
        _activelyRevealing &&
        _revealedRunes < _doc.totalVisibleRunes;
    if (!_doc.hasStageMarkup && !stillRevealing && !widget.isStreaming) {
      return TextStudioProseMarkdown(
        rawText: TextNarrativeStageParser.stripHallucinatedXmlShells(
          widget.rawText,
        ),
        baseStyle: widget.baseStyle,
        activeLorebooks: widget.activeLorebooks,
        onTapLoreKeyword: widget.onTapLoreKeyword ?? (_) {},
        trailingCaret: widget.trailingCaret,
      );
    }

    final budget = (reducedMotion || !_activelyRevealing)
        ? _doc.totalVisibleRunes
        : _revealedRunes.clamp(0, _doc.totalVisibleRunes);

    // 若文本尚为空但处于流式生成，展示尾部闪烁光标
    if (_doc.blocks.isEmpty) {
      if (widget.trailingCaret == null) return const SizedBox.shrink();
      return Text.rich(
        TextSpan(
          style: widget.baseStyle,
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: widget.trailingCaret!,
            ),
          ],
        ),
        strutStyle: StrutStyle.fromTextStyle(
          widget.baseStyle,
          forceStrutHeight: true,
        ),
      );
    }

    final rendered = <Widget>[];
    var remaining = budget;
    var caretPlaced = false;

    for (var i = 0; i < _doc.blocks.length; i++) {
      final blk = _doc.blocks[i];
      final blkTotal = blk.ops.whereType<TextStageTextOp>().fold<int>(
        0,
        (sum, op) => sum + op.runeLength,
      );
      if (remaining <= 0 && i > 0) break;

      final take = math.min(remaining, blkTotal);
      final isTipBlock =
          (remaining <= blkTotal) || (i == _doc.blocks.length - 1);
      final showCaretHere =
          !caretPlaced &&
          isTipBlock &&
          (widget.trailingCaret != null || stillRevealing);
      final effectiveCaret = showCaretHere
          ? (widget.trailingCaret ?? _StageTypingCaret(color: c.accent))
          : null;
      if (showCaretHere) caretPlaced = true;

      final slicedOps = _sliceOps(blk.ops, take);
      final inspectOpCb =
          (widget.hasVisualAssets &&
              !widget.isStreaming &&
              !stillRevealing &&
              widget.onInspectVisualOp != null)
          ? widget.onInspectVisualOp
          : null;
      if (blk is TextStageSayBlock) {
        final followedByProse =
            i + 1 < _doc.blocks.length &&
            _doc.blocks[i + 1] is TextStageProseBlock;
        final showClosingLine =
            followedByProse && blk.isClosed && take >= blkTotal;
        rendered.add(
          TextStageCharacterSayBlock(
            block: blk,
            ops: slicedOps,
            baseStyle: widget.baseStyle,
            fxEnabled: fxLive,
            trailingCaret: effectiveCaret,
            hasClosingLine: followedByProse,
            showClosingLine: showClosingLine,
            onInspectVisualOp: inspectOpCb,
          ),
        );
      } else if (blk is TextStageProseBlock) {
        final hasVisualCueLink =
            inspectOpCb != null &&
            slicedOps.any((op) => op.visualOpIndex != null);
        final isPlainProse = slicedOps.every((op) => op.style.isPlain);
        if (isPlainProse && !_doc.hasStageMarkup && !hasVisualCueLink) {
          final visibleText = slicedOps.map((e) => e.text).join();
          rendered.add(
            TextStudioProseMarkdown(
              rawText: visibleText,
              baseStyle: widget.baseStyle,
              activeLorebooks: widget.activeLorebooks,
              onTapLoreKeyword: widget.onTapLoreKeyword ?? (_) {},
              trailingCaret: effectiveCaret,
            ),
          );
        } else {
          rendered.add(
            _StageOpsParagraphs(
              ops: slicedOps,
              baseStyle: widget.baseStyle,
              fxEnabled: fxLive,
              trailingCaret: effectiveCaret,
              onInspectVisualOp: inspectOpCb,
            ),
          );
        }
      }
      remaining = math.max(0, remaining - blkTotal);
    }

    final body = rendered.length == 1
        ? rendered.first
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: rendered,
          );

    final content = (widget.isStreaming || stillRevealing)
        ? GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _skipToFull,
            child: body,
          )
        : SelectionArea(child: body);

    return content;
  }

  List<TextStageTextOp> _sliceOps(List<TextStageInlineOp> ops, int runeLimit) {
    final out = <TextStageTextOp>[];
    var left = runeLimit;
    for (final op in ops) {
      if (op is! TextStageTextOp) continue;
      if (left <= 0) break;
      final runes = op.text.runes;
      if (runes.length <= left) {
        out.add(op);
        left -= runes.length;
      } else {
        out.add(
          TextStageTextOp(
            text: String.fromCharCodes(runes.take(left)),
            style: op.style,
            pace: op.pace,
            visualOpIndex: op.visualOpIndex,
          ),
        );
        left = 0;
        break;
      }
    }
    return out;
  }
}

/// 渲染一组带局部染色 / 字号 / 字体 / 震颤 / 故障 / 柔光微效的段落，
/// 并在存在视觉舞台资产时为关联分镜句提供极轻中性单色 hover 回看（默认零蓝框零胶囊零痕迹）。
Widget stageLineText(
  List<TextStageTextOp> ops,
  TextStyle style,
  bool effects,
) => _StageOpsParagraphs(ops: ops, baseStyle: style, fxEnabled: effects);

class _StageOpsParagraphs extends StatefulWidget {
  const _StageOpsParagraphs({
    required this.ops,
    required this.baseStyle,
    required this.fxEnabled,
    this.trailingCaret,
    this.onInspectVisualOp,
  });

  final List<TextStageTextOp> ops;
  final TextStyle baseStyle;
  final bool fxEnabled;
  final Widget? trailingCaret;
  final ValueChanged<int>? onInspectVisualOp;

  @override
  State<_StageOpsParagraphs> createState() => _StageOpsParagraphsState();
}

class _StageOpsParagraphsState extends State<_StageOpsParagraphs> {
  int? _hoveredVisualOp;
  final Map<int, TapGestureRecognizer> _tapRecognizers = {};

  TapGestureRecognizer _recognizerFor(int opIndex) {
    return _tapRecognizers.putIfAbsent(opIndex, () {
      return TapGestureRecognizer()
        ..onTap = () => widget.onInspectVisualOp?.call(opIndex);
    });
  }

  void _disposeRecognizers() {
    for (final r in _tapRecognizers.values) {
      r.dispose();
    }
    _tapRecognizers.clear();
  }

  @override
  void didUpdateWidget(covariant _StageOpsParagraphs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onInspectVisualOp == null && _tapRecognizers.isNotEmpty) {
      _disposeRecognizers();
      _hoveredVisualOp = null;
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final strut = StrutStyle.fromTextStyle(
      widget.baseStyle,
      forceStrutHeight: true,
    );
    // 按两个及以上连续换行（含空行间空格）分拆段落，合并多余空行，避免流式吐字时 `\n` -> `\n\n` 来回撑高回弹。
    final paragraphs = <List<TextStageTextOp>>[<TextStageTextOp>[]];
    final paraBreakRe = RegExp(r'(?:\r?\n[ \t]*){2,}');
    final leadingNlRe = RegExp(r'^(?:[ \t]*\r?\n)+');
    final trailingNlRe = RegExp(r'(?:\r?\n[ \t]*)+$');

    for (final op in widget.ops) {
      final parts = op.text.split(paraBreakRe);
      for (var i = 0; i < parts.length; i++) {
        if (i > 0) paragraphs.add(<TextStageTextOp>[]);
        var segment = parts[i];
        // 若上一 op 以单个换行结尾且本段以换行开头，视为跨 op 段落分隔
        if (i == 0 &&
            paragraphs.last.isNotEmpty &&
            segment.startsWith(RegExp(r'\r?\n')) &&
            paragraphs.last.last.text.endsWith('\n')) {
          final prev = paragraphs.last.removeLast();
          final trimmedPrev = prev.text.replaceFirst(trailingNlRe, '');
          if (trimmedPrev.isNotEmpty) {
            paragraphs.last.add(
              TextStageTextOp(
                text: trimmedPrev,
                style: prev.style,
                pace: prev.pace,
                visualOpIndex: prev.visualOpIndex,
              ),
            );
          }
          paragraphs.add(<TextStageTextOp>[]);
          segment = segment.replaceFirst(leadingNlRe, '');
        }
        if (paragraphs.last.isEmpty) {
          segment = segment.replaceFirst(leadingNlRe, '');
        }
        if (segment.isNotEmpty) {
          paragraphs.last.add(
            TextStageTextOp(
              text: segment,
              style: op.style,
              pace: op.pace,
              visualOpIndex: op.visualOpIndex,
            ),
          );
        }
      }
    }

    // 剥离每段首尾悬空换行（流式刚吐到单个 `\n` 时不临时撑出空白行再缩回）
    final nonEmpty = <List<TextStageTextOp>>[];
    for (final para in paragraphs) {
      if (para.isEmpty) continue;
      final cleaned = List<TextStageTextOp>.from(para);
      while (cleaned.isNotEmpty) {
        final first = cleaned.first;
        final stripped = first.text.replaceFirst(leadingNlRe, '');
        if (stripped.isEmpty) {
          cleaned.removeAt(0);
        } else {
          if (stripped != first.text) {
            cleaned[0] = TextStageTextOp(
              text: stripped,
              style: first.style,
              pace: first.pace,
              visualOpIndex: first.visualOpIndex,
            );
          }
          break;
        }
      }
      while (cleaned.isNotEmpty) {
        final last = cleaned.last;
        final stripped = last.text.replaceFirst(trailingNlRe, '');
        if (stripped.isEmpty) {
          cleaned.removeLast();
        } else {
          if (stripped != last.text) {
            cleaned[cleaned.length - 1] = TextStageTextOp(
              text: stripped,
              style: last.style,
              pace: last.pace,
              visualOpIndex: last.visualOpIndex,
            );
          }
          break;
        }
      }
      if (cleaned.isNotEmpty) nonEmpty.add(cleaned);
    }

    if (nonEmpty.isEmpty) {
      if (widget.trailingCaret == null) return const SizedBox.shrink();
      return Text.rich(
        TextSpan(
          style: widget.baseStyle,
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: widget.trailingCaret!,
            ),
          ],
        ),
        strutStyle: strut,
      );
    }

    final widgets = <Widget>[];
    for (var i = 0; i < nonEmpty.length; i++) {
      final isLast = i == nonEmpty.length - 1;
      final spans = <InlineSpan>[];
      for (final op in nonEmpty[i]) {
        spans.addAll(_buildOpSpans(c, op));
      }
      if (isLast && widget.trailingCaret != null) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: widget.trailingCaret!,
          ),
        );
      }
      widgets.add(
        Text.rich(
          TextSpan(style: widget.baseStyle, children: spans),
          strutStyle: strut,
        ),
      );
    }

    return widgets.length == 1
        ? widgets.first
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: widgets,
          );
  }

  TextSpan _buildInteractiveSpan(
    UiColors c,
    String text,
    TextStyle style,
    int? visualOpIndex,
  ) {
    final inspectCb = widget.onInspectVisualOp;
    if (inspectCb == null || visualOpIndex == null) {
      return TextSpan(text: text, style: style);
    }
    final hovered = _hoveredVisualOp == visualOpIndex;
    final effectiveStyle = hovered
        ? style.copyWith(
            backgroundColor: c.ink.withValues(alpha: c.dark ? 0.085 : 0.065),
          )
        : style;
    return TextSpan(
      text: text,
      style: effectiveStyle,
      mouseCursor: SystemMouseCursors.click,
      recognizer: _recognizerFor(visualOpIndex),
      onEnter: (_) {
        if (_hoveredVisualOp != visualOpIndex && mounted) {
          setState(() => _hoveredVisualOp = visualOpIndex);
        }
      },
      onExit: (_) {
        if (_hoveredVisualOp == visualOpIndex && mounted) {
          setState(() => _hoveredVisualOp = null);
        }
      },
    );
  }

  List<InlineSpan> _buildOpSpans(UiColors c, TextStageTextOp op) {
    final st = op.style;
    var style = resolveStageFontStyle(widget.baseStyle, st.font);
    if (st.size != null) {
      final baseSize = widget.baseStyle.fontSize ?? 15.5;
      style = style.copyWith(
        fontSize: (baseSize * st.size!.scale).clamp(11.5, 28.0),
        height: st.size == TextStageSize.xl
            ? 1.40
            : (st.size == TextStageSize.lg ? 1.55 : widget.baseStyle.height),
      );
    }
    if (st.bold) style = style.copyWith(fontWeight: FontWeight.w700);
    if (st.italic) style = style.copyWith(fontStyle: FontStyle.italic);
    if (st.strike) {
      style = style.copyWith(decoration: TextDecoration.lineThrough);
    }
    if (st.color.isNotEmpty) {
      style = style.copyWith(color: resolveStageColor(c, st.color));
    }

    final fx = st.fx;
    if (fx == TextStageTextFx.whisper) {
      final baseColor = style.color ?? c.ink;
      style = style.copyWith(
        color: baseColor.withValues(alpha: 0.56),
        letterSpacing: (style.letterSpacing ?? 0) + 0.6,
      );
      return [_buildInteractiveSpan(c, op.text, style, op.visualOpIndex)];
    }
    if (fx == TextStageTextFx.glow) {
      final glowColor = style.color ?? c.ink;
      style = style.copyWith(
        shadows: [
          Shadow(
            color: glowColor.withValues(alpha: c.dark ? 0.65 : 0.30),
            blurRadius: 12,
          ),
          Shadow(
            color: glowColor.withValues(alpha: c.dark ? 0.32 : 0.14),
            blurRadius: 24,
          ),
        ],
      );
      return [_buildInteractiveSpan(c, op.text, style, op.visualOpIndex)];
    }
    if (widget.fxEnabled &&
        (fx == TextStageTextFx.tremor || fx == TextStageTextFx.glitch)) {
      // 长句自动按短簇切分，既能自然随行折行、不产生整块踢行空白，又带有更真实的有机微颤节奏
      final runes = op.text.runes.toList();
      if (runes.length <= 10) {
        return [
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: _StageAnimatedTextSpan(
              text: op.text,
              style: style,
              fx: fx,
            ),
          ),
        ];
      }
      final spans = <InlineSpan>[];
      const chunkSize = 4;
      for (var i = 0; i < runes.length; i += chunkSize) {
        final end = math.min(i + chunkSize, runes.length);
        final piece = String.fromCharCodes(runes.sublist(i, end));
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: _StageAnimatedTextSpan(
              text: piece,
              style: style,
              fx: fx,
              phaseOffset: (i * 0.17) % 1.0,
            ),
          ),
        );
      }
      return spans;
    }
    return [_buildInteractiveSpan(c, op.text, style, op.visualOpIndex)];
  }
}

/// 局部动态微效文本（`tremor` 恐怖微颤 / `glitch` 色散故障），失焦自动停帧。
class _StageAnimatedTextSpan extends StatefulWidget {
  const _StageAnimatedTextSpan({
    required this.text,
    required this.style,
    required this.fx,
    this.phaseOffset = 0.0,
  });

  final String text;
  final TextStyle style;
  final TextStageTextFx fx;
  final double phaseOffset;

  @override
  State<_StageAnimatedTextSpan> createState() => _StageAnimatedTextSpanState();
}

class _StageAnimatedTextSpanState extends State<_StageAnimatedTextSpan>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: widget.fx == TextStageTextFx.tremor
          ? const Duration(milliseconds: 220)
          : const Duration(milliseconds: 2100),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visible =
        (AppVisibilityScope.maybeOf(context)?.value ?? true) &&
        TickerMode.valuesOf(context).enabled;
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final active = visible && !reduced;
    if (active && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!active && _ctrl.isAnimating) {
      _ctrl.stop();
    }

    if (!active) {
      return Text(widget.text, style: widget.style);
    }

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final v = (_ctrl.value + widget.phaseOffset) % 1.0;
        if (widget.fx == TextStageTextFx.tremor) {
          final dx = math.sin(v * math.pi * 4) * 0.85;
          final dy = math.cos(v * math.pi * 6) * 0.55;
          return Transform.translate(offset: Offset(dx, dy), child: child);
        }
        // glitch: calm 86% of cycle, sharp chromatic burst near end
        final burstA = v >= 0.86 && v < 0.90;
        final burstB = v >= 0.90 && v < 0.94;
        if (!burstA && !burstB) return child!;
        final shift = burstA ? 1.2 : -1.2;
        return Transform.translate(
          offset: Offset(shift, 0),
          child: Text(
            widget.text,
            style: widget.style.copyWith(
              shadows: [
                Shadow(
                  color: const Color(0xD9FF285A),
                  offset: Offset(-shift * 1.3, 0),
                ),
                Shadow(
                  color: const Color(0xD900DCFF),
                  offset: Offset(shift * 1.3, 0),
                ),
              ],
            ),
          ),
        );
      },
      child: Text(widget.text, style: widget.style),
    );
  }
}

/// `#10` + `#11` 流式角色对话块：
/// - 角色名（可选 204 像素图标 + 极轻副注）+ 名后定制特效（`glow` 特莉波卡猩红径向泛光 / `mist` 流动薄雾 / `flicker` 电流闪烁）
/// - 标志性向右渐隐 1px 主题色细线 + 多行台词（支持任意 `<tx>` / `<pace>` / `<pause/>` 与柔光着色）。
class TextStageCharacterSayBlock extends StatefulWidget {
  const TextStageCharacterSayBlock({
    super.key,
    required this.block,
    required this.ops,
    required this.baseStyle,
    required this.fxEnabled,
    this.trailingCaret,
    this.hasClosingLine = false,
    this.showClosingLine = false,
    this.onInspectVisualOp,
  });

  final TextStageSayBlock block;
  final List<TextStageTextOp> ops;
  final TextStyle baseStyle;
  final bool fxEnabled;
  final Widget? trailingCaret;
  final bool hasClosingLine;
  final bool showClosingLine;
  final ValueChanged<int>? onInspectVisualOp;

  @override
  State<TextStageCharacterSayBlock> createState() =>
      _TextStageCharacterSayBlockState();
}

class _TextStageCharacterSayBlockState extends State<TextStageCharacterSayBlock>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;

  bool get _needsTicker =>
      widget.fxEnabled && widget.block.fx != TextStageSayFx.none;

  @override
  void initState() {
    super.initState();
    _syncController();
  }

  @override
  void didUpdateWidget(covariant TextStageCharacterSayBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.block.fx != widget.block.fx ||
        oldWidget.fxEnabled != widget.fxEnabled) {
      _syncController();
    }
  }

  void _syncController() {
    if (_needsTicker) {
      final duration = switch (widget.block.fx) {
        TextStageSayFx.glow => const Duration(milliseconds: 3600),
        TextStageSayFx.mist => const Duration(milliseconds: 5400),
        TextStageSayFx.flicker => const Duration(milliseconds: 2800),
        TextStageSayFx.none => const Duration(milliseconds: 3000),
      };
      if (_ctrl == null) {
        _ctrl = AnimationController(vsync: this, duration: duration)..repeat();
      } else {
        _ctrl!.duration = duration;
        if (!_ctrl!.isAnimating) _ctrl!.repeat();
      }
    } else {
      _ctrl?.dispose();
      _ctrl = null;
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final blk = widget.block;
    final visible =
        (AppVisibilityScope.maybeOf(context)?.value ?? true) &&
        TickerMode.valuesOf(context).enabled;
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final animate = _needsTicker && visible && !reduced;

    if (_ctrl != null) {
      if (animate && !_ctrl!.isAnimating) {
        _ctrl!.repeat();
      } else if (!animate && _ctrl!.isAnimating) {
        _ctrl!.stop();
      }
    }

    final tone = blk.tone.isNotEmpty
        ? resolveStageColor(c, blk.tone, deepenInLight: false)
        : c.accent;
    final readableTone = resolveStageColor(c, blk.tone.isNotEmpty ? blk.tone : 'accent');
    final isGlow = blk.fx == TextStageSayFx.glow;
    final nameColor = isGlow
        ? (c.dark
              ? const Color(0xFFF8FAFC)
              : (Color.lerp(tone, const Color(0xFF111111), 0.24) ?? readableTone))
        : readableTone;

    Widget buildHeader(double phase) {
      var nameOpacity = 1.0;
      var jitterX = 0.0;
      if (blk.fx == TextStageSayFx.flicker && animate) {
        if ((phase >= 0.72 && phase < 0.74) || (phase >= 0.79 && phase < 0.81)) {
          nameOpacity = 0.54;
          jitterX = -1.2;
        }
      }

      final nameText = Text(
        blk.name,
        style: UiText.sans(
          isGlow ? 16 : 15,
          weight: FontWeight.w700,
          color: nameColor.withValues(alpha: nameOpacity),
        ).copyWith(
          letterSpacing: 0.3,
          shadows: isGlow
              ? [
                  Shadow(
                    color: tone.withValues(alpha: c.dark ? 0.78 : 0.32),
                    blurRadius: c.dark ? 16 : 10,
                  ),
                ]
              : (blk.fx == TextStageSayFx.flicker
                    ? [
                        Shadow(
                          color: tone.withValues(alpha: c.dark ? 0.55 : 0.24),
                          blurRadius: 8,
                        ),
                      ]
                    : null),
        ),
      );

      final headerRow = Padding(
        padding: const EdgeInsets.fromLTRB(0, 2, 10, 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          spacing: 7,
          children: [
            if (blk.icon.isNotEmpty)
              TextPixelIcon(iconKey: blk.icon, size: 14, color: readableTone),
            jitterX == 0
                ? nameText
                : Transform.translate(offset: Offset(jitterX, 0), child: nameText),
            if (blk.sub.isNotEmpty)
              Text(
                blk.sub,
                style: UiText.sans(11, color: c.faint),
              ),
          ],
        ),
      );

      if (blk.fx == TextStageSayFx.none) {
        return headerRow;
      }

      return CustomPaint(
        painter: _SayNameAuraPainter(
          fx: blk.fx,
          tone: tone,
          dark: c.dark,
          phase: phase,
        ),
        child: headerRow,
      );
    }

    final headerWidget = _ctrl != null
        ? AnimatedBuilder(
            animation: _ctrl!,
            builder: (_, _) => buildHeader(_ctrl!.value),
          )
        : buildHeader(0.35);

    final clickableHeader =
        widget.onInspectVisualOp != null && blk.entryVisualOpIndex != null
        ? MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onInspectVisualOp!(blk.entryVisualOpIndex!),
              child: headerWidget,
            ),
          )
        : headerWidget;

    // 标志性向右渐隐 1px 细线 + 随渐变同步衰减的柔光晕（不拖出等宽矩形阴影）
    final hairline = Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SizedBox(
          width: double.infinity,
          height: 1,
          child: CustomPaint(
            painter: _SayHairlinePainter(
              tone: tone,
              dark: c.dark,
              glow: isGlow,
            ),
          ),
        ),
      ),
    );

    var speechBaseStyle = widget.baseStyle;
    if (blk.tintSpeech) {
      final speechColor = c.dark
          ? tone
          : (Color.lerp(tone, const Color(0xFF111111), 0.24) ?? readableTone);
      speechBaseStyle = speechBaseStyle.copyWith(
        color: speechColor,
        shadows: isGlow
            ? [
                Shadow(
                  color: tone.withValues(alpha: c.dark ? 0.42 : 0.18),
                  blurRadius: 10,
                ),
              ]
            : null,
      );
    }

    // 底部收尾细线（上长下短、左对齐、向右渐隐）：仅在紧接非对话旁白时渲染（连续对话与回合末段保持干净无底线）
    final closingHairline = widget.hasClosingLine
        ? Padding(
            padding: const EdgeInsets.only(top: 9),
            child: AnimatedOpacity(
              key: Key('text-studio-say-closing-line-${blk.name}'),
              opacity: widget.showClosingLine ? 1.0 : 0.0,
              duration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              child: Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 180),
                  child: SizedBox(
                    width: double.infinity,
                    height: 1,
                    child: CustomPaint(
                      painter: _SayClosingHairlinePainter(
                        tone: tone,
                        dark: c.dark,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          )
        : null;

    return Padding(
      key: Key('text-studio-say-block-${blk.name}'),
      padding: widget.hasClosingLine
          ? const EdgeInsets.fromLTRB(0, 4, 0, 2)
          : const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          clickableHeader,
          hairline,
          Padding(
            padding: const EdgeInsets.only(left: 2),
            child: _StageOpsParagraphs(
              ops: widget.ops,
              baseStyle: speechBaseStyle,
              fxEnabled: widget.fxEnabled,
              trailingCaret: widget.trailingCaret,
              onInspectVisualOp: widget.onInspectVisualOp,
            ),
          ),
          if (closingHairline != null) closingHairline,
        ],
      ),
    );
  }
}

/// 纯 Flutter Canvas + `ui.ImageFilter.blur` 1:1 复刻原型 CSS `.say-aura` 的真高斯弥散光晕：
/// - 与浏览器底层使用同一套 Skia `SkImageFilters::Blur(sigma, sigma)`，彻底消除径向渐变边界
///   带来的硬轮廓椭圆观感；
/// - 盒域、椭圆中心、长短轴比例与透明度停靠点严格对齐 HTML 剧场原型。
class _SayNameAuraPainter extends CustomPainter {
  const _SayNameAuraPainter({
    required this.fx,
    required this.tone,
    required this.dark,
    required this.phase,
  });

  final TextStageSayFx fx;
  final Color tone;
  final bool dark;
  final double phase;

  void _drawEllipticalRadial(
    Canvas canvas, {
    required Offset center,
    required double rx,
    required double ry,
    required List<Color> colors,
    required List<double> stops,
  }) {
    if (rx <= 0 || ry <= 0) return;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(rx / ry, 1.0);
    final circle = Rect.fromCircle(center: Offset.zero, radius: ry);
    final paint = Paint()
      ..shader = RadialGradient(
        colors: colors,
        stops: stops,
      ).createShader(circle);
    canvas.drawCircle(Offset.zero, ry, paint);
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // 严格对应原型 `.say-aura { left: -24px; top: -18px; width: calc(100% + 76px); height: calc(100% + 40px); }`
    final box = Rect.fromLTWH(
      -24.0,
      -18.0,
      size.width + 76.0,
      size.height + 40.0,
    );

    final clipRRect = RRect.fromRectAndRadius(box, const Radius.circular(99));

    if (fx == TextStageSayFx.glow) {
      const sigma = 9.0;
      final wave = 0.5 + 0.5 * math.sin(phase * math.pi * 2);
      final breathe = 0.84 + 0.16 * wave;
      final scale = 1.0 + 0.06 * wave;
      final center = Offset(
        box.left + box.width * 0.36,
        box.top + box.height * 0.56,
      );
      final rx = box.width * 0.58 * 0.80 * scale;
      final ry = box.height * 0.64 * 0.80 * scale;

      canvas.saveLayer(
        box.inflate(sigma * 3.5),
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: sigma,
            sigmaY: sigma,
            tileMode: ui.TileMode.decal,
          ),
      );
      canvas.save();
      canvas.clipRRect(clipRRect);
      _drawEllipticalRadial(
        canvas,
        center: center,
        rx: rx,
        ry: ry,
        colors: dark
            ? [
                tone.withValues(alpha: 0.58 * breathe),
                tone.withValues(alpha: 0.24 * breathe),
                tone.withValues(alpha: 0.0),
              ]
            : [
                tone.withValues(alpha: 0.32 * breathe),
                tone.withValues(alpha: 0.11 * breathe),
                tone.withValues(alpha: 0.0),
              ],
        stops: dark ? const [0.0, 0.65, 1.0] : const [0.0, 0.6875, 1.0],
      );
      canvas.restore();
      canvas.restore();
    } else if (fx == TextStageSayFx.mist) {
      const sigma = 11.0;
      final wave = 0.5 + 0.5 * math.sin(phase * math.pi * 2);
      final drift = -8.0 + 22.0 * wave;
      final scaleX = 0.96 + 0.16 * wave;
      final opacity = 0.68 + 0.30 * wave;

      canvas.saveLayer(
        box.inflate(sigma * 3.5),
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: sigma,
            sigmaY: sigma,
            tileMode: ui.TileMode.decal,
          ),
      );
      canvas.save();
      canvas.clipRRect(clipRRect);
      _drawEllipticalRadial(
        canvas,
        center: Offset(
          box.left + box.width * 0.28 + drift,
          box.top + box.height * 0.58,
        ),
        rx: box.width * 0.46 * 0.72 * scaleX,
        ry: box.height * 0.68 * 0.72,
        colors: [
          tone.withValues(alpha: (dark ? 0.34 : 0.22) * opacity),
          tone.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 1.0],
      );
      _drawEllipticalRadial(
        canvas,
        center: Offset(
          box.left + box.width * 0.68 + drift,
          box.top + box.height * 0.48,
        ),
        rx: box.width * 0.52 * 0.74 * scaleX,
        ry: box.height * 0.54 * 0.74,
        colors: [
          tone.withValues(alpha: (dark ? 0.24 : 0.15) * opacity),
          tone.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 1.0],
      );
      canvas.restore();
      canvas.restore();
    } else if (fx == TextStageSayFx.flicker) {
      const sigma = 7.0;
      var opacity = 0.72;
      if (phase >= 0.72 && phase < 0.74) opacity = 0.14;
      if (phase >= 0.74 && phase < 0.76) opacity = 1.0;
      if (phase >= 0.79 && phase < 0.81) opacity = 0.25;

      canvas.saveLayer(
        box.inflate(sigma * 3.5),
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: sigma,
            sigmaY: sigma,
            tileMode: ui.TileMode.decal,
          ),
      );
      canvas.save();
      canvas.clipRRect(clipRRect);
      _drawEllipticalRadial(
        canvas,
        center: Offset(
          box.left + box.width * 0.38,
          box.top + box.height * 0.50,
        ),
        rx: box.width * 0.55 * 0.75,
        ry: box.height * 0.60 * 0.75,
        colors: [
          tone.withValues(alpha: (dark ? 0.40 : 0.24) * opacity),
          tone.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 1.0],
      );
      canvas.restore();
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _SayNameAuraPainter old) =>
      old.fx != fx || old.tone != tone || old.dark != dark || old.phase != phase;
}

/// 角色名下方 1px 向右渐隐细线，开启 `glow` 时同步叠加向左浓、向右散的柔光带。
class _SayHairlinePainter extends CustomPainter {
  const _SayHairlinePainter({
    required this.tone,
    required this.dark,
    required this.glow,
  });

  final Color tone;
  final bool dark;
  final bool glow;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    if (glow) {
      final haloRect = Rect.fromLTWH(0, -3.0, w * 0.88, 7.0);
      final haloPaint = Paint()
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5)
        ..shader = LinearGradient(
          colors: [
            tone.withValues(alpha: dark ? 0.52 : 0.24),
            tone.withValues(alpha: dark ? 0.22 : 0.09),
            tone.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(haloRect);
      canvas.drawRect(haloRect, haloPaint);
    }
    final lineRect = Rect.fromLTWH(0, 0, w, 1.0);
    final linePaint = Paint()
      ..shader = LinearGradient(
        colors: [
          tone.withValues(alpha: dark ? 0.82 : 0.72),
          tone.withValues(alpha: dark ? 0.38 : 0.28),
          tone.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.54, 1.0],
      ).createShader(lineRect);
    canvas.drawRect(lineRect, linePaint);
  }

  @override
  bool shouldRepaint(covariant _SayHairlinePainter old) =>
      old.tone != tone || old.dark != dark || old.glow != glow;
}

/// 角色对话块末尾 1px 向右渐隐收尾细线：左对齐、比顶线更短（上长下短），透明度略轻一档且无光晕。
class _SayClosingHairlinePainter extends CustomPainter {
  const _SayClosingHairlinePainter({
    required this.tone,
    required this.dark,
  });

  final Color tone;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final lineRect = Rect.fromLTWH(0, 0, size.width, 1.0);
    final startAlpha = dark ? 0.58 : 0.48;
    final midAlpha = dark ? 0.26 : 0.21;
    final linePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          tone.withValues(alpha: startAlpha),
          tone.withValues(alpha: midAlpha),
          tone.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.54, 1.0],
      ).createShader(lineRect);
    canvas.drawRect(lineRect, linePaint);
  }

  @override
  bool shouldRepaint(covariant _SayClosingHairlinePainter old) =>
      old.tone != tone || old.dark != dark;
}

/// `#10` 玩家「对话」模式右侧对称角色抬头（人设短副标 + 人设名 + 贴合台词宽度的向左渐隐暖金细线）。
class TextPlayerSayHeader extends StatelessWidget {
  const TextPlayerSayHeader({
    super.key,
    required this.name,
    this.subtitle = '',
    this.lineWidth = 176,
  });

  final String name;
  final String subtitle;
  final double lineWidth;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Column(
      key: const Key('text-studio-player-say-header'),
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          spacing: 6,
          children: [
            if (subtitle.trim().isNotEmpty)
              Text(
                subtitle.trim(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(10.5, color: c.faint),
              ),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UiText.sans(12.5, weight: FontWeight.w600, color: c.warn),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Container(
          height: 1,
          width: lineWidth.clamp(160.0, 560.0),
          margin: const EdgeInsets.only(bottom: 7),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerRight,
              end: Alignment.centerLeft,
              colors: [
                c.warn.withValues(alpha: c.dark ? 0.68 : 0.58),
                c.warn.withValues(alpha: 0.0),
              ],
              stops: const [0.0, 0.92],
            ),
          ),
        ),
      ],
    );
  }
}

class _StageTypingCaret extends StatelessWidget {
  const _StageTypingCaret({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 2,
      height: 15,
      margin: const EdgeInsets.only(left: 2),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(1),
      ),
    );
  }
}
