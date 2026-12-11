import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/app_visibility_scope.dart';
import '../kit/ui_colors.dart';
import 'text_studio_stage_ui.dart';

/// 解析故事视觉舞台本地图片资产的纯 Flutter 回调类型（隔离 `dart:io` 与存储服务，保持 `lib/presentation/ui` 零后端依赖）。
typedef TextStageImageResolver =
    ImageProvider? Function(String storyId, String fileName);

/// Z0 场景背景图层：
/// - 严格位于 Z1 氛围粒子、Z2 透明 PNG 实体、Z3 正文与 Z4 底部磨砂输入框之下；
/// - 支持 `fade` 交叉淡入淡出与 `black` 电影黑场硬切，以及 `blur` 微虚化焦点模式；
/// - 内置可调阅读保护暗幕（`bgDim`），中央正文区保护最强、边缘透出画面细节；
/// - 关闭舞台或无背景时返回零开销空组件。
class TextStudioVisualBackdropLayer extends StatefulWidget {
  const TextStudioVisualBackdropLayer({
    super.key,
    required this.storyId,
    required this.snapshot,
    required this.backdrops,
    required this.displayMode,
    required this.bgDim,
    this.imageResolver,
  });

  final String storyId;
  final TextStageVisualSnapshot snapshot;
  final List<TextStageBackdropAsset> backdrops;
  final TextStageVisualDisplayMode displayMode;
  final double bgDim;
  final TextStageImageResolver? imageResolver;

  @override
  State<TextStudioVisualBackdropLayer> createState() =>
      _TextStudioVisualBackdropLayerState();
}

class _TextStudioVisualBackdropLayerState
    extends State<TextStudioVisualBackdropLayer>
    with SingleTickerProviderStateMixin {
  String _displayedBgId = '';
  AnimationController? _blackCutCtrl;
  bool _swappedAtMidpoint = false;
  String? _pendingBgId;

  @override
  void initState() {
    super.initState();
    _displayedBgId = widget.snapshot.bgId;
  }

  @override
  void didUpdateWidget(covariant TextStudioVisualBackdropLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextId = widget.snapshot.bgId;
    if (widget.storyId != oldWidget.storyId) {
      _blackCutCtrl?.reset();
      _pendingBgId = null;
      _swappedAtMidpoint = false;
      _displayedBgId = nextId;
      return;
    }
    if (nextId != _displayedBgId || _pendingBgId != null) {
      if (nextId == _displayedBgId) {
        _blackCutCtrl?.reset();
        _pendingBgId = null;
        _swappedAtMidpoint = false;
      } else if (nextId != _pendingBgId) {
        final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        if (!reduced &&
            widget.snapshot.bgTransition == TextStageBgTransition.black &&
            (_displayedBgId.isNotEmpty || nextId.isNotEmpty)) {
          _triggerBlackCut(nextId);
        } else {
          _blackCutCtrl?.reset();
          _pendingBgId = null;
          _swappedAtMidpoint = false;
          _displayedBgId = nextId;
        }
      }
    }
  }

  void _triggerBlackCut(String targetBgId) {
    _pendingBgId = targetBgId;
    _swappedAtMidpoint = false;
    _blackCutCtrl ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 680),
    )..addListener(_onBlackCutTick);
    _blackCutCtrl!
      ..reset()
      ..forward();
  }

  void _onBlackCutTick() {
    final ctrl = _blackCutCtrl;
    if (ctrl == null || !mounted) return;
    if (!_swappedAtMidpoint && ctrl.value >= 0.42 && _pendingBgId != null) {
      _swappedAtMidpoint = true;
      setState(() {
        _displayedBgId = _pendingBgId!;
        _pendingBgId = null;
      });
    }
  }

  @override
  void dispose() {
    _blackCutCtrl?.removeListener(_onBlackCutTick);
    _blackCutCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.displayMode == TextStageVisualDisplayMode.off ||
        widget.imageResolver == null) {
      return const SizedBox.shrink();
    }
    final activeId = _displayedBgId;
    final asset = activeId.isEmpty
        ? null
        : widget.backdrops.where((b) => b.id == activeId).firstOrNull;
    final provider = asset == null
        ? null
        : widget.imageResolver!(widget.storyId, asset.fileName);

    final blackAnimating = _blackCutCtrl?.isAnimating == true;
    if (provider == null && !blackAnimating) {
      return const SizedBox.shrink();
    }

    final c = context.ui;
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final dim = widget.bgDim.clamp(0.15, 0.88).toDouble();
    final targetBlur = widget.snapshot.bgBlur ? 9.0 : 0.0;

    // 黑场切入中段瞬间切换底图，避免散黑时旧背景残留重影
    final Widget imageLayer = TweenAnimationBuilder<double>(
      tween: Tween<double>(end: targetBlur),
      duration: reduced
          ? Duration.zero
          : const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
      builder: (_, sigma, child) {
        if (sigma <= 0.05) return child!;
        return ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: child,
        );
      },
      child: AnimatedSwitcher(
        duration: (reduced || blackAnimating)
            ? Duration.zero
            : const Duration(milliseconds: 680),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (currentChild, previousChildren) => Stack(
          fit: StackFit.expand,
          children: [
            ...previousChildren,
            if (currentChild != null) currentChild,
          ],
        ),
        child: provider == null
            ? const SizedBox.expand(key: ValueKey('stage-bg-none'))
            : Image(
                key: ValueKey('stage-bg-${widget.storyId}-${asset!.id}'),
                image: provider,
                fit: BoxFit.cover,
                alignment: Alignment.center,
                filterQuality: FilterQuality.medium,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const SizedBox.expand(),
              ),
      ),
    );

    // 居中阅读保护暗幕（保证正文永远高对比易读，同时两侧与四角保留背景氛围细节）
    final veilColor = c.dark ? const Color(0xFF0A0A0C) : c.page;
    final centerAlpha = (dim + 0.14).clamp(0.22, 0.94);
    final sideAlpha = (dim - 0.12).clamp(0.08, 0.80);

    return IgnorePointer(
      child: RepaintBoundary(
        key: Key('text-studio-visual-backdrop-${asset?.id ?? 'none'}'),
        child: Stack(
          fit: StackFit.expand,
          children: [
            imageLayer,
            if (provider != null) ...[
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      veilColor.withValues(alpha: sideAlpha),
                      veilColor.withValues(alpha: centerAlpha),
                      veilColor.withValues(alpha: centerAlpha),
                      veilColor.withValues(alpha: sideAlpha),
                    ],
                    stops: const [0.0, 0.24, 0.76, 1.0],
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      veilColor.withValues(alpha: (dim * 0.42).clamp(0.06, 0.45)),
                      Colors.transparent,
                      veilColor.withValues(alpha: (dim * 0.65).clamp(0.12, 0.62)),
                    ],
                    stops: const [0.0, 0.45, 1.0],
                  ),
                ),
              ),
            ],
            if (_blackCutCtrl != null)
              AnimatedBuilder(
                animation: _blackCutCtrl!,
                builder: (_, _) {
                  final v = _blackCutCtrl!.value;
                  if (v <= 0.001 || v >= 0.999) {
                    return const SizedBox.shrink();
                  }
                  final opacity = v < 0.42
                      ? Curves.easeIn.transform(v / 0.42)
                      : 1.0 - Curves.easeOut.transform((v - 0.42) / 0.58);
                  return ColoredBox(
                    color: Colors.black.withValues(
                      alpha: opacity.clamp(0.0, 1.0),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// Z2 通用透明 PNG 视觉实体舞台层：
/// - 严格位于 Z3 正文与 Z4 磨砂悬浮输入框之下，全程 `IgnorePointer` + `Clip.none`；
/// - 6+1 槽自由调度（左三 `lt/lm/lb` + 右三 `rt/rm/rb` + 中央巨物 `center`）；
/// - `lb`/`rb` 下翼支持同侧双人前景/后景景深错位与说话平滑换前；半屏巨物/大倍率实体贴边铺展在正文底层；
/// - 支持单图差分与 Galgame 身体(`pose`)+头部(`expr`) 1:1 分层叠加 + 水平镜像 `flip` + 活体呼吸/体态/瞬发动作；
/// - 严格克制审美：默认无背光（仅模型显式传入 `glow` 时开启且无方框裁切），游玩画面零名牌/表情胶囊噪音。
class TextStudioVisualSpritesLayer extends StatelessWidget {
  const TextStudioVisualSpritesLayer({
    super.key,
    required this.storyId,
    required this.snapshot,
    required this.entities,
    required this.displayMode,
    required this.livingMotion,
    required this.composerHeight,
    this.imageResolver,
  });

  final String storyId;
  final TextStageVisualSnapshot snapshot;
  final List<TextStageEntity> entities;
  final TextStageVisualDisplayMode displayMode;
  final bool livingMotion;
  final double composerHeight;
  final TextStageImageResolver? imageResolver;

  static const double _sixSlotMinWidth = 1060.0;

  @override
  Widget build(BuildContext context) {
    if (displayMode == TextStageVisualDisplayMode.off ||
        snapshot.placements.isEmpty ||
        entities.isEmpty ||
        imageResolver == null) {
      return const SizedBox.shrink();
    }

    final entityMap = <String, TextStageEntity>{
      for (final e in entities) e.id: e,
    };
    final validPlacements = snapshot.placements
        .where((p) => entityMap.containsKey(p.entityId))
        .toList(growable: false);
    if (validPlacements.isEmpty) {
      return const SizedBox.shrink();
    }

    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          if (w <= 0 || h <= 0) return const SizedBox.shrink();

          final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
          final compactCorner =
              displayMode == TextStageVisualDisplayMode.singleCorner ||
              w < _sixSlotMinWidth;

          if (compactCorner) {
            final focus = _pickCornerFocus(validPlacements, entityMap);
            final entity = entityMap[focus.entityId]!;
            final boxSize = math.min(200.0, math.max(132.0, w * 0.24));
            final bottomOffset = math.max(16.0, composerHeight + 12.0);
            return Stack(
              key: const Key('text-studio-visual-stage-single-corner'),
              clipBehavior: Clip.none,
              children: [
                AnimatedPositioned(
                  key: ValueKey('stage-corner-${focus.entityId}'),
                  duration: reduced
                      ? Duration.zero
                      : const Duration(milliseconds: 360),
                  curve: Curves.easeOutCubic,
                  right: 18,
                  bottom: bottomOffset,
                  width: boxSize,
                  height: boxSize * 1.15,
                  child: _StageSpriteActor(
                    storyId: storyId,
                    entity: entity,
                    placement: focus,
                    isBustFramed: entity.kind == TextStageEntityKind.person,
                    isPrimaryInWing: true,
                    livingMotion: livingMotion && !reduced,
                    imageResolver: imageResolver!,
                  ),
                ),
              ],
            );
          }

          // 完整 6+1 槽排序：
          // 1. 中央巨物 / 半屏巨物最先绘制（最底层）
          // 2. 同侧后景次要实体次之
          // 3. 上/中侧槽位与前景主讲者最后绘制
          final hasLeftBottom = validPlacements.any(
            (p) => p.slot == TextStageSlot.lb,
          );
          final hasRightBottom = validPlacements.any(
            (p) => p.slot == TextStageSlot.rb,
          );

          final lbList = validPlacements
              .where((p) => p.slot == TextStageSlot.lb)
              .toList()
            ..sort((a, b) => a.orderSeq.compareTo(b.orderSeq));
          final rbList = validPlacements
              .where((p) => p.slot == TextStageSlot.rb)
              .toList()
            ..sort((a, b) => a.orderSeq.compareTo(b.orderSeq));

          final lbPrimaryId = lbList.isEmpty ? null : lbList.last.entityId;
          final rbPrimaryId = rbList.isEmpty ? null : rbList.last.entityId;

          int zPriority(TextStageEntityPlacement p) {
            final entity = entityMap[p.entityId]!;
            final isGiant =
                entity.kind == TextStageEntityKind.giant || p.scale >= 1.35;
            if (p.slot == TextStageSlot.center) return 0;
            if (isGiant) return 1;
            if (p.slot == TextStageSlot.lb && p.entityId != lbPrimaryId) {
              return 2;
            }
            if (p.slot == TextStageSlot.rb && p.entityId != rbPrimaryId) {
              return 2;
            }
            if (p.slot.isUpperOrMidSide) return 3;
            return p.speaking ? 5 : 4;
          }

          final ordered = List<TextStageEntityPlacement>.of(validPlacements)
            ..sort((a, b) {
              final c = zPriority(a).compareTo(zPriority(b));
              return c != 0 ? c : a.orderSeq.compareTo(b.orderSeq);
            });

          final children = <Widget>[];
          for (final placement in ordered) {
            final entity = entityMap[placement.entityId]!;
            final isGiant =
                entity.kind == TextStageEntityKind.giant ||
                placement.scale >= 1.35;
            final isPrimaryInWing = switch (placement.slot) {
              TextStageSlot.lb =>
                lbPrimaryId == null || placement.entityId == lbPrimaryId,
              TextStageSlot.rb =>
                rbPrimaryId == null || placement.entityId == rbPrimaryId,
              _ => true,
            };

            final rect = _computeSlotRect(
              canvasWidth: w,
              canvasHeight: h,
              slot: placement.slot,
              scale: placement.scale,
              kind: entity.kind,
              isGiant: isGiant,
              isPrimaryInWing: isPrimaryInWing,
              hasSameSideBottom: placement.slot.isLeft
                  ? hasLeftBottom
                  : hasRightBottom,
            );

            final isBustFramed =
                placement.slot.isUpperOrMidSide &&
                entity.kind == TextStageEntityKind.person;

            children.add(
              AnimatedPositioned(
                key: ValueKey('stage-entity-${placement.entityId}'),
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 440),
                curve: Curves.easeOutCubic,
                left: rect.left,
                top: rect.top,
                width: rect.width,
                height: rect.height,
                child: _StageSpriteActor(
                  storyId: storyId,
                  entity: entity,
                  placement: placement,
                  isBustFramed: isBustFramed,
                  isPrimaryInWing: isPrimaryInWing,
                  livingMotion: livingMotion && !reduced,
                  imageResolver: imageResolver!,
                ),
              ),
            );
          }

          return Stack(
            key: const Key('text-studio-visual-stage-six-slot'),
            clipBehavior: Clip.none,
            children: children,
          );
        },
      ),
    );
  }

  TextStageEntityPlacement _pickCornerFocus(
    List<TextStageEntityPlacement> placements,
    Map<String, TextStageEntity> entityMap,
  ) {
    final speaking = placements.where((p) => p.speaking).toList();
    if (speaking.isNotEmpty) {
      speaking.sort((a, b) => b.orderSeq.compareTo(a.orderSeq));
      return speaking.first;
    }
    final sorted = List<TextStageEntityPlacement>.of(placements)
      ..sort((a, b) => b.orderSeq.compareTo(a.orderSeq));
    return sorted.first;
  }

  Rect _computeSlotRect({
    required double canvasWidth,
    required double canvasHeight,
    required TextStageSlot slot,
    required double scale,
    required TextStageEntityKind kind,
    required bool isGiant,
    required bool isPrimaryInWing,
    required bool hasSameSideBottom,
  }) {
    final safeScale = scale.clamp(0.45, 2.2).toDouble();

    // 中央巨物 / 压迫机甲：居中锚定底边，向后贯通正文与底部磨砂输入框
    if (slot == TextStageSlot.center) {
      final baseH = (canvasHeight * 0.88).clamp(420.0, 860.0) *
          math.min(safeScale, 1.35);
      final baseW = math.min(canvasWidth * 0.72, baseH * 1.15);
      return Rect.fromLTWH(
        (canvasWidth - baseW) / 2,
        canvasHeight - baseH,
        baseW,
        baseH,
      );
    }

    // 半屏侧面巨物（占据左半屏或右半屏底层的超大型 PNG，无裁剪透在正文下方）
    if (slot.isBottom && isGiant) {
      final giantH = (canvasHeight * 0.92).clamp(460.0, 920.0);
      final giantW = math.min(
        canvasWidth * 0.54,
        (giantH * 0.82 * (safeScale / 1.35)).clamp(360.0, 780.0),
      );
      final left = slot == TextStageSlot.lb
          ? -16.0
          : canvasWidth - giantW + 16.0;
      return Rect.fromLTWH(left, canvasHeight - giantH, giantW, giantH);
    }

    // 左右下翼（常规立绘 / 道具，同侧支持 2 位前景/后景错位）
    if (slot.isBottom) {
      final isProp = kind == TextStageEntityKind.prop;
      final depthScale = isPrimaryInWing ? 1.0 : 0.87;
      final baseH = (isProp
              ? (canvasHeight * 0.34).clamp(180.0, 320.0)
              : (canvasHeight * 0.64).clamp(340.0, 600.0)) *
          safeScale *
          depthScale;
      final baseW = (isProp ? baseH * 0.95 : baseH * 0.66).clamp(160.0, 480.0);
      final sideInset = isPrimaryInWing ? 10.0 : 54.0;
      final bottomLift = isProp
          ? math.max(120.0, composerHeight + 18.0)
          : (isPrimaryInWing ? 0.0 : 12.0);
      final left = slot == TextStageSlot.lb
          ? sideInset
          : canvasWidth - baseW - sideInset;
      return Rect.fromLTWH(
        left,
        canvasHeight - baseH - bottomLift,
        baseW,
        baseH,
      );
    }

    // 左右上槽 (`lt`/`rt`) 与左右中槽 (`lm`/`rm`)：严格 1 槽 1 实体
    final isProp = kind == TextStageEntityKind.prop;
    final boxW = (isProp ? 196.0 : 192.0) * safeScale.clamp(0.7, 1.35);
    final boxH = (isProp ? 210.0 : 216.0) * safeScale.clamp(0.7, 1.35);
    const sideMargin = 20.0;
    final left = slot.isLeft
        ? sideMargin
        : canvasWidth - boxW - sideMargin;
    double top;
    if (slot.isTop) {
      top = 56.0;
    } else {
      // 中槽智能避让：同侧下翼有人时自然抬升至立绘头顶上方，否则居中留白
      top = hasSameSideBottom
          ? (canvasHeight * 0.16).clamp(72.0, 168.0)
          : (canvasHeight * 0.34).clamp(140.0, 260.0);
    }
    return Rect.fromLTWH(left, top, boxW, boxH);
  }
}

/// 单个舞台实体演员：负责 1:1 分层叠加（body + head）、水平镜像 `flip`、无裁切可选 `glow`、
/// 胸像共享焦点裁切（`focusY`/`focusZoom`）以及活体呼吸 + 持续体态 `kine` + 一次性动作 `fx`。
class _StageSpriteActor extends StatefulWidget {
  const _StageSpriteActor({
    required this.storyId,
    required this.entity,
    required this.placement,
    required this.isBustFramed,
    required this.isPrimaryInWing,
    required this.livingMotion,
    required this.imageResolver,
  });

  final String storyId;
  final TextStageEntity entity;
  final TextStageEntityPlacement placement;
  final bool isBustFramed;
  final bool isPrimaryInWing;
  final bool livingMotion;
  final TextStageImageResolver imageResolver;

  @override
  State<_StageSpriteActor> createState() => _StageSpriteActorState();
}

class _StageSpriteActorState extends State<_StageSpriteActor>
    with TickerProviderStateMixin {
  AnimationController? _breathCtrl;
  AnimationController? _fxCtrl;
  AnimationController? _kineCtrl;
  TextStageSpriteFx _activeFx = TextStageSpriteFx.none;
  int _lastFxSeq = 0;

  double _fromKineX = 0.0;
  double _fromKineY = 0.0;
  double _fromKineAngle = 0.0;
  double _fromKineScale = 1.0;
  double _toKineX = 0.0;
  double _toKineY = 0.0;
  double _toKineAngle = 0.0;
  double _toKineScale = 1.0;

  ({double dx, double dy, double angle, double scale}) _kineTarget(
    TextStageEntityPlacement p,
  ) {
    final towardCenter = p.slot.isLeft ? 1.0 : (p.slot.isRight ? -1.0 : 0.0);
    return (
      dx: switch (p.kine) {
        TextStageBodyKine.leanIn => towardCenter * 10.0,
        TextStageBodyKine.turnAway => -towardCenter * 10.0,
        _ => 0.0,
      },
      dy: switch (p.kine) {
        TextStageBodyKine.alert => -6.0,
        TextStageBodyKine.leanIn => -2.0,
        _ => 0.0,
      },
      angle: switch (p.kine) {
        TextStageBodyKine.leanIn => towardCenter * 0.036,
        TextStageBodyKine.turnAway => -towardCenter * 0.042,
        _ => 0.0,
      },
      scale: switch (p.kine) {
        TextStageBodyKine.leanIn => 1.03,
        TextStageBodyKine.turnAway => 0.96,
        TextStageBodyKine.alert => 1.02,
        TextStageBodyKine.none => 1.0,
      },
    );
  }

  ({double dx, double dy, double angle, double scale}) _currentKineValues() {
    final t = _kineCtrl == null
        ? 1.0
        : Curves.easeOutCubic.transform(_kineCtrl!.value);
    return (
      dx: ui.lerpDouble(_fromKineX, _toKineX, t) ?? _toKineX,
      dy: ui.lerpDouble(_fromKineY, _toKineY, t) ?? _toKineY,
      angle: ui.lerpDouble(_fromKineAngle, _toKineAngle, t) ?? _toKineAngle,
      scale: ui.lerpDouble(_fromKineScale, _toKineScale, t) ?? _toKineScale,
    );
  }

  @override
  void initState() {
    super.initState();
    _lastFxSeq = widget.placement.fxSeq;
    final initialKine = _kineTarget(widget.placement);
    _fromKineX = _toKineX = initialKine.dx;
    _fromKineY = _toKineY = initialKine.dy;
    _fromKineAngle = _toKineAngle = initialKine.angle;
    _fromKineScale = _toKineScale = initialKine.scale;
    _syncBreathController();
    if (widget.livingMotion &&
        widget.placement.fx != TextStageSpriteFx.none &&
        widget.placement.fxSeq > 0) {
      _fireSpriteFx(widget.placement.fx);
    }
  }

  @override
  void didUpdateWidget(covariant _StageSpriteActor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.livingMotion != widget.livingMotion ||
        oldWidget.entity.kind != widget.entity.kind) {
      _syncBreathController();
    }
    if (oldWidget.placement.kine != widget.placement.kine ||
        oldWidget.placement.slot != widget.placement.slot) {
      final cur = _currentKineValues();
      final next = _kineTarget(widget.placement);
      if (widget.livingMotion) {
        _fromKineX = cur.dx;
        _fromKineY = cur.dy;
        _fromKineAngle = cur.angle;
        _fromKineScale = cur.scale;
        _toKineX = next.dx;
        _toKineY = next.dy;
        _toKineAngle = next.angle;
        _toKineScale = next.scale;
        _kineCtrl ??= AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 340),
        );
        _kineCtrl!
          ..reset()
          ..forward();
      } else {
        _kineCtrl?.stop();
        _fromKineX = _toKineX = next.dx;
        _fromKineY = _toKineY = next.dy;
        _fromKineAngle = _toKineAngle = next.angle;
        _fromKineScale = _toKineScale = next.scale;
      }
    }
    final nextSeq = widget.placement.fxSeq;
    if (nextSeq > 0 && nextSeq != _lastFxSeq) {
      _lastFxSeq = nextSeq;
      if (widget.livingMotion &&
          widget.placement.fx != TextStageSpriteFx.none) {
        _fireSpriteFx(widget.placement.fx);
      }
    }
  }

  void _syncBreathController() {
    final needsBreath =
        widget.livingMotion && widget.entity.kind != TextStageEntityKind.prop;
    if (needsBreath) {
      _breathCtrl ??= AnimationController(
        vsync: this,
        duration: widget.entity.kind == TextStageEntityKind.giant
            ? const Duration(milliseconds: 5800)
            : const Duration(milliseconds: 4200),
      );
    } else {
      _breathCtrl?.dispose();
      _breathCtrl = null;
    }
  }

  void _fireSpriteFx(TextStageSpriteFx fx) {
    final duration = switch (fx) {
      TextStageSpriteFx.recoil => const Duration(milliseconds: 420),
      TextStageSpriteFx.nod => const Duration(milliseconds: 360),
      TextStageSpriteFx.tense => const Duration(milliseconds: 420),
      TextStageSpriteFx.loom => const Duration(milliseconds: 560),
      TextStageSpriteFx.none => const Duration(milliseconds: 200),
    };
    _fxCtrl?.dispose();
    final ctrl = AnimationController(vsync: this, duration: duration);
    _fxCtrl = ctrl;
    setState(() => _activeFx = fx);
    ctrl.forward().whenComplete(() {
      if (!mounted || !identical(_fxCtrl, ctrl)) return;
      ctrl.dispose();
      _fxCtrl = null;
      setState(() => _activeFx = TextStageSpriteFx.none);
    });
  }

  @override
  void dispose() {
    _breathCtrl?.dispose();
    _fxCtrl?.dispose();
    _kineCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final visible =
        (AppVisibilityScope.maybeOf(context)?.value ?? true) &&
        TickerMode.valuesOf(context).enabled;
    final animateBreath = visible && widget.livingMotion && _breathCtrl != null;

    if (_breathCtrl != null) {
      if (animateBreath && !_breathCtrl!.isAnimating) {
        _breathCtrl!.repeat();
      } else if (!animateBreath && _breathCtrl!.isAnimating) {
        _breathCtrl!.stop();
      }
    }

    final files = widget.entity.resolveRenderFiles(
      poseId: widget.placement.poseId,
      exprId: widget.placement.exprId,
    );
    final bodyProvider = files.bodyFile == null
        ? null
        : widget.imageResolver(widget.storyId, files.bodyFile!);
    final headProvider = files.headFile == null
        ? null
        : widget.imageResolver(widget.storyId, files.headFile!);

    if (bodyProvider == null && headProvider == null) {
      return const SizedBox.shrink();
    }

    final p = widget.placement;
    final isGiant =
        widget.entity.kind == TextStageEntityKind.giant || p.scale >= 1.35;

    // 1. 构建 1:1 分层叠加图像（body 底图 + head 头部表情叠层）
    Widget spriteContent = _buildLayeredArtwork(
      bodyProvider: bodyProvider,
      headProvider: headProvider,
      bodyKey: '${widget.storyId}-${widget.entity.id}-body-${files.bodyFile}',
      headKey: '${widget.storyId}-${widget.entity.id}-head-${files.headFile}',
    );

    // 2. 水平镜像朝向（例如侧面立绘法庭互相对指！）
    if (p.flip) {
      spriteContent = Transform.flip(flipX: true, child: spriteContent);
    }

    // 3. 中/上槽或单角胸像模式：按共享 focusY / focusZoom 自动取胸像并柔化底部边缘
    if (widget.isBustFramed) {
      final zoom = widget.entity.focusZoom.clamp(1.0, 3.0);
      final alignY = ((widget.entity.focusY.clamp(0.0, 0.85)) * 2.0 - 1.0)
          .clamp(-1.0, 0.7);
      spriteContent = ShaderMask(
        shaderCallback: (bounds) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Colors.white, Colors.transparent],
          stops: [0.0, 0.76, 1.0],
        ).createShader(bounds),
        blendMode: BlendMode.dstIn,
        child: ClipRect(
          child: Transform.scale(
            scale: zoom,
            alignment: Alignment(0.0, alignY),
            child: spriteContent,
          ),
        ),
      );
    }

    // 4. 后景倾听者暗度 / 巨物压迫感调色
    final rearDim = !widget.isPrimaryInWing;
    final targetOpacity = rearDim
        ? 0.74
        : (p.kine == TextStageBodyKine.turnAway
              ? 0.88
              : (isGiant && p.slot == TextStageSlot.center ? 0.92 : 1.0));
    if (rearDim) {
      spriteContent = ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          0.66, 0, 0, 0, 0,
          0, 0.66, 0, 0, 0,
          0, 0, 0.72, 0, 0,
          0, 0, 0, 1, 0,
        ]),
        child: spriteContent,
      );
    }

    // 5. 可选背光（严格默认关闭；仅模型显式传入 glow 时开启，且置于 Clip.none 外层绝无方框硬切）
    final Widget composed = Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        if (p.hasGlow)
          Positioned(
            left: -48,
            right: -48,
            top: -48,
            bottom: -48,
            child: _UnclippedStageGlowAura(
              key: Key('stage-glow-${widget.entity.id}-${p.glow}'),
              color: _resolveGlowColor(c, p.glow),
              dark: c.dark,
            ),
          ),
        spriteContent,
      ],
    );

    // 6. 持续体态姿势平滑插值 + 活体呼吸 + 一次性动作合成变换
    final towardCenter = p.slot.isLeft ? 1.0 : (p.slot.isRight ? -1.0 : 0.0);
    final listenables = <Listenable>[
      if (_breathCtrl != null) _breathCtrl!,
      if (_fxCtrl != null) _fxCtrl!,
      if (_kineCtrl != null) _kineCtrl!,
    ];

    final curKine = _currentKineValues();
    final Widget animatedActor = listenables.isEmpty
        ? _applyTransforms(
            composed,
            dx: curKine.dx,
            dy: curKine.dy,
            angle: curKine.angle,
            scaleX: curKine.scale,
            scaleY: curKine.scale,
          )
        : AnimatedBuilder(
            animation: Listenable.merge(listenables),
            builder: (_, child) {
              final k = _currentKineValues();
              var dx = k.dx;
              var dy = k.dy;
              var angle = k.angle;
              var sx = k.scale;
              var sy = k.scale;

              if (animateBreath && _breathCtrl != null) {
                final s = math.sin(_breathCtrl!.value * math.pi * 2);
                dy += -2.0 * s;
                sy *= 1.0 + 0.007 * s;
              }
              if (_fxCtrl != null && _activeFx != TextStageSpriteFx.none) {
                final t = _fxCtrl!.value;
                switch (_activeFx) {
                  case TextStageSpriteFx.recoil:
                    final kick = math.sin(t * math.pi) * (1.0 - t * 0.35);
                    dx += -towardCenter * 18.0 * kick;
                    dy += 5.0 * kick;
                    angle += -towardCenter * 0.06 * kick;
                  case TextStageSpriteFx.nod:
                    final dip = math.sin(t * math.pi);
                    dy += 11.0 * dip;
                  case TextStageSpriteFx.tense:
                    final decay = 1.0 - t;
                    dx += math.sin(t * math.pi * 10) * 5.0 * decay;
                  case TextStageSpriteFx.loom:
                    final surge = math.sin(t * math.pi);
                    sy *= 1.0 + 0.07 * surge;
                    sx *= 1.0 + 0.07 * surge;
                    dy += -12.0 * surge;
                  case TextStageSpriteFx.none:
                    break;
                }
              }
              return _applyTransforms(
                child!,
                dx: dx,
                dy: dy,
                angle: angle,
                scaleX: sx,
                scaleY: sy,
              );
            },
            child: composed,
          );

    return AnimatedOpacity(
      opacity: targetOpacity,
      duration: widget.livingMotion
          ? const Duration(milliseconds: 280)
          : Duration.zero,
      curve: Curves.easeOutCubic,
      child: animatedActor,
    );
  }

  Widget _buildLayeredArtwork({
    required ImageProvider? bodyProvider,
    required ImageProvider? headProvider,
    required String bodyKey,
    required String headKey,
  }) {
    const fit = BoxFit.contain;
    final align = widget.placement.slot.isBottom ||
            widget.placement.slot == TextStageSlot.center
        ? Alignment.bottomCenter
        : Alignment.center;

    Widget buildLayerImage(ImageProvider provider, String keyStr) => Image(
      key: ValueKey(keyStr),
      image: provider,
      fit: fit,
      alignment: align,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );

    if (headProvider == null) {
      return AnimatedSwitcher(
        duration: widget.livingMotion
            ? const Duration(milliseconds: 190)
            : Duration.zero,
        layoutBuilder: (cur, prev) => Stack(
          fit: StackFit.expand,
          children: [...prev, if (cur != null) cur],
        ),
        child: bodyProvider == null
            ? const SizedBox.shrink()
            : buildLayerImage(bodyProvider, bodyKey),
      );
    }

    return Stack(
      key: Key('stage-layered-${widget.entity.id}'),
      fit: StackFit.expand,
      children: [
        if (bodyProvider != null)
          AnimatedSwitcher(
            duration: widget.livingMotion
                ? const Duration(milliseconds: 220)
                : Duration.zero,
            layoutBuilder: (cur, prev) => Stack(
              fit: StackFit.expand,
              children: [...prev, if (cur != null) cur],
            ),
            child: buildLayerImage(bodyProvider, bodyKey),
          ),
        AnimatedSwitcher(
          duration: widget.livingMotion
              ? const Duration(milliseconds: 150)
              : Duration.zero,
          layoutBuilder: (cur, prev) => Stack(
            fit: StackFit.expand,
            children: [...prev, if (cur != null) cur],
          ),
          child: buildLayerImage(headProvider, headKey),
        ),
      ],
    );
  }

  Widget _applyTransforms(
    Widget child, {
    required double dx,
    required double dy,
    required double angle,
    required double scaleX,
    required double scaleY,
  }) {
    final m = Matrix4.identity()
      ..translateByDouble(dx, dy, 0.0, 1.0)
      ..rotateZ(angle)
      ..scaleByDouble(scaleX, scaleY, 1.0, 1.0);
    return Transform(
      alignment: Alignment.bottomCenter,
      transform: m,
      child: child,
    );
  }

  Color _resolveGlowColor(UiColors c, String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'amber':
      case 'gold':
      case 'warn':
        return const Color(0xFFF59E0B);
      case 'crimson':
      case 'danger':
      case 'red':
        return const Color(0xFFEF4444);
      case 'cyan':
      case 'accent':
      case 'blue':
        return const Color(0xFF38BDF8);
      case 'violet':
      case 'mystic':
      case 'purple':
        return const Color(0xFFA855F7);
      case 'emerald':
      case 'green':
        return const Color(0xFF10B981);
      case 'white':
        return const Color(0xFFF8FAFC);
      default:
        return resolveStageColor(c, raw, deepenInLight: false);
    }
  }
}

class _UnclippedStageGlowAura extends StatelessWidget {
  const _UnclippedStageGlowAura({
    super.key,
    required this.color,
    required this.dark,
  });

  final Color color;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final peak = dark ? 0.34 : 0.22;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment.center,
          radius: 0.72,
          colors: [
            color.withValues(alpha: peak),
            color.withValues(alpha: peak * 0.42),
            color.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.46, 1.0],
        ),
      ),
    );
  }
}
