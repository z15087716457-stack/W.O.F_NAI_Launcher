import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/app_visibility_scope.dart';
import '../kit/ui_colors.dart';
import 'text_studio_stage_ui.dart';
import 'stage_world.dart';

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
    this.cinematic = false,
    this.motion = true,
    this.mediaRevision = 0,
    this.imageResolver,
  });

  final String storyId;
  final TextStageVisualSnapshot snapshot;
  final List<TextStageBackdropAsset> backdrops;
  final TextStageVisualDisplayMode displayMode;
  final double bgDim;
  final bool cinematic, motion;
  final int mediaRevision;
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
    if (widget.displayMode == TextStageVisualDisplayMode.off) {
      return const SizedBox.shrink();
    }
    final activeId = _displayedBgId;
    final asset = activeId.isEmpty
        ? null
        : widget.backdrops.where((b) => b.id == activeId).firstOrNull;
    final provider = asset == null
        ? null
        : widget.imageResolver?.call(widget.storyId, asset.fileName);
    final present =
        provider != null ||
        asset != null && StageWorld.theme(asset.world) != null;

    final blackAnimating = _blackCutCtrl?.isAnimating == true;
    if (!present && !blackAnimating) {
      return const SizedBox.shrink();
    }

    final c = context.ui;
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final dim = widget.bgDim.clamp(0.15, 0.88).toDouble();
    final targetBlur = widget.snapshot.bgBlur ? 9.0 : 0.0;

    // 黑场切入中段瞬间切换底图，避免散黑时旧背景残留重影
    final Widget imageLayer = TweenAnimationBuilder<double>(
      tween: Tween<double>(end: targetBlur),
      duration: reduced ? Duration.zero : const Duration(milliseconds: 380),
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
        child: !present
            ? const SizedBox.expand(key: ValueKey('stage-bg-none'))
            : KeyedSubtree(
                key: ValueKey(
                  'stage-bg-${widget.storyId}-${asset!.id}-${asset.world}-r${widget.mediaRevision}',
                ),
                child: StageWorld.background(
                  asset.world,
                  motion: widget.motion,
                  fallback: provider == null
                      ? const SizedBox.expand()
                      : Image(
                          image: provider,
                          fit: BoxFit.cover,
                          alignment: Alignment.center,
                          filterQuality: FilterQuality.medium,
                          gaplessPlayback: true,
                          errorBuilder: (_, _, _) => const SizedBox.expand(),
                        ),
                ),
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
            if (present && widget.cinematic)
              ColoredBox(
                color: Colors.black.withValues(
                  alpha: (dim - .54).clamp(0.0, .52),
                ),
              ),
            if (present && !widget.cinematic) ...[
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
                      veilColor.withValues(
                        alpha: (dim * 0.42).clamp(0.06, 0.45),
                      ),
                      Colors.transparent,
                      veilColor.withValues(
                        alpha: (dim * 0.65).clamp(0.12, 0.62),
                      ),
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

/// 场景背景图主光色板（由当前活动背景图的 16×9 缩略图异步饱和度加权采样生成，供自动环境微融色与逆光/剪影轮廓边光共享）。
@immutable
class _StageEnvPalette {
  const _StageEnvPalette({
    required this.tint,
    required this.rim,
    required this.rimSoft,
    required this.fromBackdrop,
  });

  static const _StageEnvPalette neutral = _StageEnvPalette(
    tint: Color(0xFF8894A8),
    rim: Color(0xFFD2DDF0),
    rimSoft: Color(0xFF9EB0CC),
    fromBackdrop: false,
  );

  final Color tint;
  final Color rim;
  final Color rimSoft;
  final bool fromBackdrop;
}

final Map<String, _StageEnvPalette> _envPaletteCache = {};

Future<_StageEnvPalette> _samplePaletteFromImage(ui.Image src) async {
  const sampleW = 16;
  const sampleH = 9;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawImageRect(
    src,
    Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
    const Rect.fromLTWH(0, 0, sampleW * 1.0, sampleH * 1.0),
    Paint()..filterQuality = FilterQuality.low,
  );
  final pic = recorder.endRecording();
  ui.Image? thumb;
  try {
    thumb = await pic.toImage(sampleW, sampleH);
    final bytes = await thumb.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bytes == null) return _StageEnvPalette.neutral;
    final data = bytes.buffer.asUint8List();

    double sumR = 0;
    double sumG = 0;
    double sumB = 0;
    double sumW = 0;
    for (var i = 0; i + 3 < data.length; i += 4) {
      final a = data[i + 3] / 255.0;
      if (a < 0.2) continue;
      final r = data[i] / 255.0;
      final g = data[i + 1] / 255.0;
      final b = data[i + 2] / 255.0;
      final maxC = math.max(r, math.max(g, b));
      final minC = math.min(r, math.min(g, b));
      final sat = maxC > 0.001 ? (maxC - minC) / maxC : 0.0;
      final weight = (sat * sat * 2.6 + 0.06) * (0.35 + maxC * 0.65) * a;
      sumR += r * weight;
      sumG += g * weight;
      sumB += b * weight;
      sumW += weight;
    }
    if (sumW <= 0.001) return _StageEnvPalette.neutral;

    final avgColor = Color.fromARGB(
      255,
      ((sumR / sumW).clamp(0.0, 1.0) * 255).round(),
      ((sumG / sumW).clamp(0.0, 1.0) * 255).round(),
      ((sumB / sumW).clamp(0.0, 1.0) * 255).round(),
    );
    final hsl = HSLColor.fromColor(avgColor);
    final tintSat = hsl.saturation.clamp(0.18, 0.72);
    final tintColor = hsl
        .withSaturation(tintSat)
        .withLightness(hsl.lightness.clamp(0.42, 0.58))
        .toColor();
    final rimColor = hsl
        .withSaturation((tintSat + 0.14).clamp(0.22, 0.88))
        .withLightness(0.76)
        .toColor();
    final rimSoftColor = hsl
        .withSaturation(tintSat)
        .withLightness(0.58)
        .toColor();

    return _StageEnvPalette(
      tint: tintColor,
      rim: rimColor,
      rimSoft: rimSoftColor,
      fromBackdrop: true,
    );
  } catch (_) {
    return _StageEnvPalette.neutral;
  } finally {
    thumb?.dispose();
    pic.dispose();
  }
}

/// 暂存通过 `<cue id="..." fx="dissolve" leave="true"/>` 消散离场的瞬态幽灵条目。
class _DissolvingGhost {
  const _DissolvingGhost({
    required this.entity,
    required this.placement,
    required this.isPrimaryInWing,
    required this.seq,
  });

  final TextStageEntity entity;
  final TextStageEntityPlacement placement;
  final bool isPrimaryInWing;
  final int seq;
}

/// Z2 通用透明 PNG 视觉实体舞台层：
/// - 严格位于 Z3 正文与 Z4 磨砂悬浮输入框之下，全程 `IgnorePointer` + `Clip.none`；
/// - 6+1 槽自由调度（左三 `lt/lm/lb` + 右三 `rt/rm/rb` + 中央位 `center`）；
/// - `lb`/`rb` 下翼支持同侧双人前景/后景景深错位与说话平滑换前；大倍率实体贴边铺展在正文底层；
/// - 支持单图差分与身体(`pose`)+头部(`expr`) 1:1 分层叠加、水平镜像 `flip`、六大持续视觉材质
///   (`silhouette`/`comms`/`glitch`/`memory`/`backlight`)、场景主光自动环境微融色以及八类一次性演出反馈；
/// - 严格克制审美：默认无背光、静止不漂浮、全部材质与闪白严格限制在透明 PNG 轮廓内，零方框裁切。
class TextStudioVisualSpritesLayer extends StatefulWidget {
  const TextStudioVisualSpritesLayer({
    super.key,
    required this.storyId,
    required this.snapshot,
    required this.entities,
    this.backdrops = const [],
    required this.displayMode,
    required this.livingMotion,
    this.envTintStrength = 0.12,
    this.mediaRevision = 0,
    required this.composerHeight,
    this.cinematic = false,
    this.deciding = false,
    this.onSelectActor,
    this.imageResolver,
  });

  final String storyId;
  final TextStageVisualSnapshot snapshot;
  final List<TextStageEntity> entities;
  final List<TextStageBackdropAsset> backdrops;
  final TextStageVisualDisplayMode displayMode;
  final bool livingMotion;
  final double envTintStrength;
  final int mediaRevision;
  final double composerHeight;
  final bool cinematic, deciding;
  final ValueChanged<String>? onSelectActor;
  final TextStageImageResolver? imageResolver;

  // The reader and the portrait must use the same width at each breakpoint.
  static const cornerInset = 14.0;
  static double cornerSize(double width, TextStageVisualDisplayMode mode) {
    if (mode == TextStageVisualDisplayMode.off ||
        (mode != TextStageVisualDisplayMode.singleCorner && width >= 1060)) {
      return 0;
    }
    return math.min(200.0, width * .24);
  }

  @override
  State<TextStudioVisualSpritesLayer> createState() =>
      _TextStudioVisualSpritesLayerState();
}

class _TextStudioVisualSpritesLayerState
    extends State<TextStudioVisualSpritesLayer> {
  _StageEnvPalette _envPalette = _StageEnvPalette.neutral;
  String _sampledBgKey = '';
  ImageStream? _bgStream;
  ImageStreamListener? _bgStreamListener;

  Widget _selectable(_StageSpriteActor actor) {
    final onTap = widget.onSelectActor;
    if (onTap == null || actor.isExitingDissolve) return actor;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => onTap(actor.entity.id),
        child: actor,
      ),
    );
  }

  final Map<String, _DissolvingGhost> _dissolvingGhosts = {};
  final Map<String, Timer> _dissolveTimers = {};
  int _lastHandledDissolveSeq = 0;

  @override
  void initState() {
    super.initState();
    _lastHandledDissolveSeq = widget.snapshot.lastDissolveSeq;
    _syncBackdropPalette();
  }

  @override
  void didUpdateWidget(covariant TextStudioVisualSpritesLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.storyId != oldWidget.storyId) {
      _clearDissolveGhosts();
      _lastHandledDissolveSeq = widget.snapshot.lastDissolveSeq;
    } else if (!widget.livingMotion) {
      _clearDissolveGhosts();
      _lastHandledDissolveSeq = widget.snapshot.lastDissolveSeq;
    } else {
      _checkDissolveExit(oldWidget);
    }
    if (widget.mediaRevision != oldWidget.mediaRevision) {
      _envPaletteCache.clear();
      _sampledBgKey = '';
      _syncBackdropPalette();
    } else if (widget.storyId != oldWidget.storyId ||
        widget.snapshot.bgId != oldWidget.snapshot.bgId ||
        widget.backdrops != oldWidget.backdrops ||
        widget.imageResolver != oldWidget.imageResolver) {
      _syncBackdropPalette();
    }
  }

  void _checkDissolveExit(TextStudioVisualSpritesLayer oldWidget) {
    final dissolveId = widget.snapshot.lastDissolveEntityId;
    final dissolveSeq = widget.snapshot.lastDissolveSeq;
    if (dissolveId.isEmpty ||
        dissolveSeq <= 0 ||
        dissolveSeq == _lastHandledDissolveSeq) {
      return;
    }
    _lastHandledDissolveSeq = dissolveSeq;

    if (!widget.livingMotion) return;
    // 若该实体仍在新快照中，则走原地溶解而非离场幽灵
    if (widget.snapshot.placements.any((p) => p.entityId == dissolveId)) {
      return;
    }
    final oldPlacement = oldWidget.snapshot.placements
        .where((p) => p.entityId == dissolveId)
        .firstOrNull;
    final entity = oldWidget.entities
        .where((e) => e.id == dissolveId)
        .firstOrNull;
    if (oldPlacement == null || entity == null) return;

    final oldSameWing =
        oldWidget.snapshot.placements
        .where((p) => p.slot == oldPlacement.slot)
        .toList()
      ..sort((a, b) => a.orderSeq.compareTo(b.orderSeq));
    final isPrimary =
        oldSameWing.isEmpty || oldSameWing.last.entityId == dissolveId;

    _dissolveTimers[dissolveId]?.cancel();
    _dissolvingGhosts[dissolveId] = _DissolvingGhost(
      entity: entity,
      placement: oldPlacement.copyWith(
        fx: TextStageSpriteFx.dissolve,
        fxSeq: dissolveSeq,
      ),
      isPrimaryInWing: isPrimary,
      seq: dissolveSeq,
    );
    _dissolveTimers[dissolveId] = Timer(const Duration(milliseconds: 660), () {
      if (!mounted) return;
      setState(() {
        _dissolvingGhosts.remove(dissolveId);
        _dissolveTimers.remove(dissolveId);
      });
    });
  }

  void _clearDissolveGhosts() {
    for (final t in _dissolveTimers.values) {
      t.cancel();
    }
    _dissolveTimers.clear();
    _dissolvingGhosts.clear();
  }

  void _detachBgStream() {
    if (_bgStream != null && _bgStreamListener != null) {
      _bgStream!.removeListener(_bgStreamListener!);
    }
    _bgStream = null;
    _bgStreamListener = null;
  }

  void _syncBackdropPalette() {
    final bgId = widget.snapshot.bgId;
    if (bgId.isEmpty || widget.imageResolver == null) {
      _detachBgStream();
      _sampledBgKey = '';
      if (_envPalette != _StageEnvPalette.neutral) {
        _envPalette = _StageEnvPalette.neutral;
      }
      return;
    }
    final asset = widget.backdrops.where((b) => b.id == bgId).firstOrNull;
    if (asset == null) {
      _detachBgStream();
      _sampledBgKey = '';
      _envPalette = _StageEnvPalette.neutral;
      return;
    }

    final cacheKey =
        '${widget.storyId}:${asset.fileName}:r${widget.mediaRevision}';
    if (cacheKey == _sampledBgKey) return;
    _sampledBgKey = cacheKey;

    final cached = _envPaletteCache[cacheKey];
    if (cached != null) {
      _detachBgStream();
      _envPalette = cached;
      return;
    }

    final provider = widget.imageResolver!(widget.storyId, asset.fileName);
    if (provider == null) {
      _detachBgStream();
      _envPalette = _StageEnvPalette.neutral;
      return;
    }

    _detachBgStream();
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool _) {
        _detachBgStream();
        final capturedKey = cacheKey;
        unawaited(
          _samplePaletteFromImage(info.image)
              .then((palette) {
                if (_envPaletteCache.length >= 32) {
                  _envPaletteCache.remove(_envPaletteCache.keys.first);
                }
                _envPaletteCache[capturedKey] = palette;
                if (mounted && _sampledBgKey == capturedKey) {
                  setState(() => _envPalette = palette);
                }
              })
              .whenComplete(info.dispose),
        );
      },
      onError: (_, _) {
        _detachBgStream();
      },
    );
    _bgStream = stream;
    _bgStreamListener = listener;
    stream.addListener(listener);
  }

  @override
  void dispose() {
    _detachBgStream();
    _clearDissolveGhosts();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.displayMode == TextStageVisualDisplayMode.off ||
        widget.imageResolver == null) {
      return const SizedBox.shrink();
    }

    final entityMap = <String, TextStageEntity>{
      for (final e in widget.entities) e.id: e,
    };
    final validPlacements = widget.snapshot.placements
        .where((p) => entityMap.containsKey(p.entityId))
        .toList(growable: false);

    // 若已重新上台，移除同 ID 的残余离场溶解幽灵
    for (final p in validPlacements) {
      if (_dissolvingGhosts.containsKey(p.entityId)) {
        _dissolveTimers.remove(p.entityId)?.cancel();
        _dissolvingGhosts.remove(p.entityId);
      }
    }

    if (validPlacements.isEmpty && _dissolvingGhosts.isEmpty) {
      return const SizedBox.shrink();
    }

    final effectiveEnvTint = _envPalette.fromBackdrop
        ? widget.envTintStrength.clamp(0.0, 0.28).toDouble()
        : 0.0;

    return IgnorePointer(
      ignoring: widget.onSelectActor == null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          if (w <= 0 || h <= 0) return const SizedBox.shrink();

          final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
          final boxSize =
              widget.cinematic &&
                  widget.displayMode == TextStageVisualDisplayMode.sixSlot
              ? 0.0
              : TextStudioVisualSpritesLayer.cornerSize(w, widget.displayMode);
          if (boxSize > 0) {
            final bottomOffset = math.max(16.0, widget.composerHeight + 12.0);
            if (validPlacements.isEmpty) {
              if (_dissolvingGhosts.isEmpty) return const SizedBox.shrink();
              final ghost = _dissolvingGhosts.values.last;

              return Stack(
                key: const Key('text-studio-visual-stage-single-corner'),
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    key: ValueKey(
                      'stage-dissolve-${ghost.entity.id}-${ghost.seq}',
                    ),
                    right: TextStudioVisualSpritesLayer.cornerInset,
                    bottom: bottomOffset,
                    width: boxSize,
                    height: boxSize * 1.15,
                    child: _selectable(
                      _StageSpriteActor(
                      storyId: widget.storyId,
                      entity: ghost.entity,
                      placement: ghost.placement,
                      isBustFramed:
                          ghost.entity.kind == TextStageEntityKind.person,
                      isPrimaryInWing: true,
                      livingMotion: widget.livingMotion && !reduced,
                      envPalette: _envPalette,
                      envTintStrength: effectiveEnvTint,
                      mediaRevision: widget.mediaRevision,
                      isExitingDissolve: true,
                      imageResolver: widget.imageResolver!,
                      ),
                    ),
                  ),
                ],
              );
            }
            final focus = _pickCornerFocus(validPlacements, entityMap);
            final entity = entityMap[focus.entityId]!;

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
                  right: TextStudioVisualSpritesLayer.cornerInset,
                  bottom: bottomOffset,
                  width: boxSize,
                  height: boxSize * 1.15,
                  child: _selectable(
                    _StageSpriteActor(
                    storyId: widget.storyId,
                    entity: entity,
                    placement: focus,
                    isBustFramed: entity.kind == TextStageEntityKind.person,
                    isPrimaryInWing: true,
                    livingMotion: widget.livingMotion && !reduced,
                    envPalette: _envPalette,
                    envTintStrength: effectiveEnvTint,
                    mediaRevision: widget.mediaRevision,
                    imageResolver: widget.imageResolver!,
                    ),
                  ),
                ),
              ],
            );
          }

          // 完整 6+1 槽排序：
          // 1. 中央位 / 宽幅实体最先绘制（最底层）
          // 2. 同侧后景次要实体次之
          // 3. 上/中侧槽位与前景主讲者最后绘制
          final hasLeftBottom = validPlacements.any(
            (p) => p.slot == TextStageSlot.lb,
          );
          final hasRightBottom = validPlacements.any(
            (p) => p.slot == TextStageSlot.rb,
          );

          final lbList =
              validPlacements.where((p) => p.slot == TextStageSlot.lb).toList()
            ..sort((a, b) => a.orderSeq.compareTo(b.orderSeq));
          final rbList =
              validPlacements.where((p) => p.slot == TextStageSlot.rb).toList()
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
                child: _selectable(
                  _StageSpriteActor(
                  storyId: widget.storyId,
                  entity: entity,
                  placement: placement,
                  isBustFramed: isBustFramed,
                  isPrimaryInWing: isPrimaryInWing,
                  livingMotion: widget.livingMotion && !reduced,
                  envPalette: _envPalette,
                  envTintStrength: effectiveEnvTint,
                  mediaRevision: widget.mediaRevision,
                  imageResolver: widget.imageResolver!,
                  ),
                ),
              ),
            );
          }

          // 瞬态信号消散离场幽灵（仅在 <cue fx="dissolve" leave="true"/> 后的 660ms 内存在）
          for (final ghost in _dissolvingGhosts.values) {
            final p = ghost.placement;
            final entity = ghost.entity;
            final isGiant =
                entity.kind == TextStageEntityKind.giant || p.scale >= 1.35;
            final rect = _computeSlotRect(
              canvasWidth: w,
              canvasHeight: h,
              slot: p.slot,
              scale: p.scale,
              kind: entity.kind,
              isGiant: isGiant,
              isPrimaryInWing: ghost.isPrimaryInWing,
              hasSameSideBottom: p.slot.isLeft ? hasLeftBottom : hasRightBottom,
            );
            final isBustFramed =
                p.slot.isUpperOrMidSide &&
                entity.kind == TextStageEntityKind.person;
            children.add(
              Positioned(
                key: ValueKey('stage-dissolve-${entity.id}-${ghost.seq}'),
                left: rect.left,
                top: rect.top,
                width: rect.width,
                height: rect.height,
                child: _selectable(
                  _StageSpriteActor(
                  storyId: widget.storyId,
                  entity: entity,
                  placement: p,
                  isBustFramed: isBustFramed,
                  isPrimaryInWing: ghost.isPrimaryInWing,
                  livingMotion: widget.livingMotion && !reduced,
                  envPalette: _envPalette,
                  envTintStrength: effectiveEnvTint,
                  mediaRevision: widget.mediaRevision,
                  isExitingDissolve: true,
                  imageResolver: widget.imageResolver!,
                  ),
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

    if (widget.cinematic &&
        kind == TextStageEntityKind.person &&
        !slot.isUpperOrMidSide) {
      final center = slot == TextStageSlot.center;
      final portrait = canvasWidth < canvasHeight * 1.12;
      final focus = widget.deciding;
      // Broad hair or clothing can extend past a portrait viewport. Fitting
      // the entire texture to its width would put the face under the choices.
      final high = canvasHeight * .97 * safeScale * (isPrimaryInWing ? 1 : .87);
      final wide = portrait
          ? high * 1.04
          : math.min(high * .92, canvasWidth * .76);
      final distance = portrait ? (focus ? .23 : .17) : (focus ? .32 : .24);
      final anchor = center
          ? (focus && !portrait ? .82 : .50)
          : .5 +
                (slot.isLeft ? -1 : 1) *
                    (isPrimaryInWing ? distance : distance + .12);
      return Rect.fromLTWH(
        canvasWidth * anchor - wide / 2,
        canvasHeight - high,
        wide,
        high,
      );
    }
    // 中央通用演出位：居中锚定底边，向后贯通正文与底部磨砂输入框
    if (slot == TextStageSlot.center) {
      final baseH =
          (canvasHeight * 0.88).clamp(420.0, 860.0) * math.min(safeScale, 1.35);
      final baseW = math.min(canvasWidth * 0.72, baseH * 1.15);
      return Rect.fromLTWH(
        (canvasWidth - baseW) / 2,
        canvasHeight - baseH,
        baseW,
        baseH,
      );
    }

    // 半屏侧面宽幅实体（占据左半屏或右半屏底层的超大型 PNG，无裁剪透在正文下方）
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
      final baseH =
          (isProp
              ? (canvasHeight * 0.34).clamp(180.0, 320.0)
              : (canvasHeight * 0.64).clamp(340.0, 600.0)) *
          safeScale *
          depthScale;
      final baseW = (isProp ? baseH * 0.95 : baseH * 0.66).clamp(160.0, 480.0);
      final sideInset = isPrimaryInWing ? 10.0 : 54.0;
      final bottomLift = isProp
          ? math.max(120.0, widget.composerHeight + 18.0)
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
    final left = slot.isLeft ? sideMargin : canvasWidth - boxW - sideMargin;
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
/// 胸像共享焦点裁切（`focusY`/`focusZoom`）、六大持续视觉材质、自动环境融色、持续体态 `kine` 与一次性动作 `fx`。
class _StageSpriteActor extends StatefulWidget {
  const _StageSpriteActor({
    required this.storyId,
    required this.entity,
    required this.placement,
    required this.isBustFramed,
    required this.isPrimaryInWing,
    required this.livingMotion,
    required this.envPalette,
    required this.envTintStrength,
    this.mediaRevision = 0,
    this.isExitingDissolve = false,
    required this.imageResolver,
  });

  final String storyId;
  final TextStageEntity entity;
  final TextStageEntityPlacement placement;
  final bool isBustFramed;
  final bool isPrimaryInWing;
  final bool livingMotion;
  final _StageEnvPalette envPalette;
  final double envTintStrength;
  final int mediaRevision;
  final bool isExitingDissolve;
  final TextStageImageResolver imageResolver;

  @override
  State<_StageSpriteActor> createState() => _StageSpriteActorState();
}

class _StageSpriteActorState extends State<_StageSpriteActor>
    with TickerProviderStateMixin {
  AnimationController? _fxCtrl;
  AnimationController? _kineCtrl;
  AnimationController? _styleLoopCtrl;
  AnimationController? _revealCtrl;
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

  bool get _needsStyleLoop =>
      widget.placement.style == TextStageSpriteStyle.comms ||
      widget.placement.style == TextStageSpriteStyle.glitch;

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
    _syncStyleLoopController();
    if (widget.livingMotion &&
        widget.placement.fx != TextStageSpriteFx.none &&
        (widget.placement.fxSeq > 0 || widget.isExitingDissolve)) {
      _fireSpriteFx(widget.placement.fx);
    }
  }

  @override
  void didUpdateWidget(covariant _StageSpriteActor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.livingMotion != widget.livingMotion ||
        oldWidget.placement.style != widget.placement.style) {
      _syncStyleLoopController();
    }

    if (!widget.livingMotion) {
      if (_fxCtrl != null) {
        _fxCtrl!.dispose();
        _fxCtrl = null;
        _activeFx = TextStageSpriteFx.none;
      }
      if (_revealCtrl != null) {
        _revealCtrl!.dispose();
        _revealCtrl = null;
      }
    }

    // 剪影平滑揭晓真容（silhouette -> none）；切到其他任意材质时立即取消未结束的揭晓动画
    if (oldWidget.placement.style == TextStageSpriteStyle.silhouette &&
        widget.placement.style == TextStageSpriteStyle.none &&
        widget.livingMotion) {
      _fireRevealTransition();
    } else if (widget.placement.style != TextStageSpriteStyle.none) {
      _revealCtrl?.dispose();
      _revealCtrl = null;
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

  void _syncStyleLoopController() {
    if (_needsStyleLoop && widget.livingMotion) {
      final dur = widget.placement.style == TextStageSpriteStyle.comms
          ? const Duration(milliseconds: 4200)
          : const Duration(milliseconds: 2800);
      if (_styleLoopCtrl == null) {
        _styleLoopCtrl = AnimationController(vsync: this, duration: dur);
      } else if (_styleLoopCtrl!.duration != dur) {
        _styleLoopCtrl!.duration = dur;
      }
    } else {
      _styleLoopCtrl?.dispose();
      _styleLoopCtrl = null;
    }
  }

  void _fireRevealTransition() {
    _revealCtrl?.dispose();
    final ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 760),
    );
    _revealCtrl = ctrl;
    ctrl.forward().whenComplete(() {
      if (!mounted || !identical(_revealCtrl, ctrl)) return;
      ctrl.dispose();
      setState(() => _revealCtrl = null);
    });
  }

  void _fireSpriteFx(TextStageSpriteFx fx) {
    final duration = switch (fx) {
      TextStageSpriteFx.recoil => const Duration(milliseconds: 440),
      TextStageSpriteFx.nod => const Duration(milliseconds: 380),
      TextStageSpriteFx.tense => const Duration(milliseconds: 420),
      TextStageSpriteFx.loom => const Duration(milliseconds: 560),
      TextStageSpriteFx.hit => const Duration(milliseconds: 360),
      TextStageSpriteFx.startle => const Duration(milliseconds: 280),
      TextStageSpriteFx.flashIn => const Duration(milliseconds: 260),
      TextStageSpriteFx.dissolve => const Duration(milliseconds: 620),
      TextStageSpriteFx.none => const Duration(milliseconds: 200),
    };
    _fxCtrl?.dispose();
    final ctrl = AnimationController(vsync: this, duration: duration);
    _fxCtrl = ctrl;
    setState(() => _activeFx = fx);
    ctrl.forward().whenComplete(() {
      if (!mounted || !identical(_fxCtrl, ctrl)) return;
      // 离场溶解在播放完后保持透明等待父层移除；原地触发则恢复常态
      if (widget.isExitingDissolve && fx == TextStageSpriteFx.dissolve) {
        return;
      }
      ctrl.dispose();
      _fxCtrl = null;
      setState(() => _activeFx = TextStageSpriteFx.none);
    });
  }

  @override
  void dispose() {
    _fxCtrl?.dispose();
    _kineCtrl?.dispose();
    _styleLoopCtrl?.dispose();
    _revealCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final visible =
        (AppVisibilityScope.maybeOf(context)?.value ?? true) &&
        TickerMode.valuesOf(context).enabled;

    if (_styleLoopCtrl != null) {
      if (visible && widget.livingMotion && !_styleLoopCtrl!.isAnimating) {
        _styleLoopCtrl!.repeat();
      } else if ((!visible || !widget.livingMotion) &&
          _styleLoopCtrl!.isAnimating) {
        _styleLoopCtrl!.stop();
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

    // 1. 构建 1:1 分层叠加图像（主前景含平滑切换，鬼影轮廓层用无切换静图避免重复状态开销）
    Widget buildFramedSprite({required bool animated}) {
      Widget w = _buildLayeredArtwork(
        bodyProvider: bodyProvider,
        headProvider: headProvider,
        bodyKey:
            '${widget.storyId}-${widget.entity.id}-body-${files.bodyFile}-r${widget.mediaRevision}',
        headKey:
            '${widget.storyId}-${widget.entity.id}-head-${files.headFile}-r${widget.mediaRevision}',
        animated: animated,
      );
      // 水平镜像朝向（例如侧面立绘互相对指）
      if (p.flip) {
        w = Transform.flip(flipX: true, child: w);
      }
      // 中/上槽或单角胸像模式：按共享 focusY / focusZoom 自动取胸像并柔化底部边缘
      if (widget.isBustFramed) {
        final zoom = widget.entity.focusZoom.clamp(1.0, 3.0);
        final alignY = ((widget.entity.focusY.clamp(0.0, 0.85)) * 2.0 - 1.0)
            .clamp(-1.0, 0.7);
        w = ShaderMask(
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
              child: w,
            ),
          ),
        );
      }
      return w;
    }

    Widget spriteContent = buildFramedSprite(animated: true);
    final needsGhostLayer =
        p.style == TextStageSpriteStyle.silhouette ||
        p.style == TextStageSpriteStyle.backlight ||
        p.style == TextStageSpriteStyle.comms ||
        p.style == TextStageSpriteStyle.glitch ||
        _revealCtrl != null;
    final Widget? staticGhostSprite = needsGhostLayer
        ? buildFramedSprite(animated: false)
        : null;

    // 4. 后景倾听者暗度
    final rearDim = !widget.isPrimaryInWing;
    final targetOpacity = rearDim
        ? 0.74
        : (p.kine == TextStageBodyKine.turnAway
              ? 0.88
              : (isGiant && p.slot == TextStageSlot.center ? 0.92 : 1.0));
    if (rearDim) {
      spriteContent = ColorFiltered(
        colorFilter: const ColorFilter.matrix(<double>[
          0.66,
          0,
          0,
          0,
          0,
          0,
          0.66,
          0,
          0,
          0,
          0,
          0,
          0.72,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ]),
        child: spriteContent,
      );
    }

    // 5. 持续视觉材质 + 自动环境微融色 + 瞬发演出动效合成
    final towardCenter = p.slot.isLeft ? 1.0 : (p.slot.isRight ? -1.0 : 0.0);
    final listenables = <Listenable>[
      if (_fxCtrl != null) _fxCtrl!,
      if (_kineCtrl != null) _kineCtrl!,
      if (_styleLoopCtrl != null) _styleLoopCtrl!,
      if (_revealCtrl != null) _revealCtrl!,
    ];

    Widget buildComposedFrame(Widget artwork) {
      final k = _currentKineValues();
      var dx = k.dx;
      var dy = k.dy;
      var angle = k.angle;
      var sx = k.scale;
      var sy = k.scale;
      var hitFlashAlpha = 0.0;
      var flashInOpacity = 1.0;
      var dissolveProgress = 0.0;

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
          case TextStageSpriteFx.hit:
            final decay = math.pow(1.0 - t, 1.4).toDouble();
            dx += math.sin(t * math.pi * 5.0) * 14.0 * decay;
            dy += 2.5 * math.sin(t * math.pi) * decay;
            angle += math.sin(t * math.pi * 5.0) * 0.024 * decay;
            hitFlashAlpha = ((1.0 - t * 2.5).clamp(0.0, 1.0)) * 0.88;
          case TextStageSpriteFx.startle:
            final hop = math.pow(math.sin(t * math.pi).clamp(0.0, 1.0), 0.82);
            dy += -16.0 * hop;
            sx *= 1.0 + 0.018 * hop;
            sy *= 1.0 + 0.018 * hop;
          case TextStageSpriteFx.flashIn:
            if (t < 0.25) {
              dx += -6.0;
              flashInOpacity = 0.25;
              sx *= 1.03;
              sy *= 1.03;
            } else if (t < 0.58) {
              dx += 4.0;
              flashInOpacity = 1.0;
              hitFlashAlpha = 0.34;
              sx *= 1.01;
              sy *= 1.01;
            } else if (t < 0.82) {
              dx += -2.0;
              flashInOpacity = 0.76;
            } else {
              flashInOpacity = 1.0;
            }
          case TextStageSpriteFx.dissolve:
            dissolveProgress = Curves.easeOutCubic.transform(t);
          case TextStageSpriteFx.none:
            break;
        }
      }

      final revealProgress = _revealCtrl == null
          ? 1.0
          : Curves.easeOutCubic.transform(_revealCtrl!.value);
      final loopPhase = _styleLoopCtrl?.value ?? 0.0;

      final Widget styledArtwork = _SpriteMaterialEffect(
        key: Key('stage-style-${widget.entity.id}-${p.style.wireName}'),
        style: p.style,
        revealProgress: revealProgress,
        loopPhase: loopPhase,
        envPalette: widget.envPalette,
        envTintStrength: widget.envTintStrength,
        hitFlashAlpha: hitFlashAlpha,
        dissolveProgress: dissolveProgress,
        ghostArtwork: staticGhostSprite,
        child: artwork,
      );

      final Widget withOptionalGlow = Stack(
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
          styledArtwork,
        ],
      );

      final Widget transformed = _applyTransforms(
        withOptionalGlow,
        dx: dx,
        dy: dy,
        angle: angle,
        scaleX: sx,
        scaleY: sy,
      );

      if (flashInOpacity < 0.999) {
        return Opacity(
          opacity: flashInOpacity.clamp(0.0, 1.0),
          child: transformed,
        );
      }
      return transformed;
    }

    final Widget animatedActor = listenables.isEmpty
        ? buildComposedFrame(spriteContent)
        : AnimatedBuilder(
            animation: Listenable.merge(listenables),
            builder: (_, child) => buildComposedFrame(child!),
            child: spriteContent,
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
    bool animated = true,
  }) {
    const fit = BoxFit.contain;
    final align =
        widget.placement.slot.isBottom ||
            widget.placement.slot == TextStageSlot.center
        ? Alignment.bottomCenter
        : Alignment.center;

    Widget buildLayerImage(ImageProvider provider, String keyStr) => Image(
      key: ValueKey(animated ? keyStr : 'ghost-$keyStr'),
      image: provider,
      fit: fit,
      alignment: align,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );

    if (headProvider == null) {
      final img = bodyProvider == null
          ? const SizedBox.shrink()
          : buildLayerImage(bodyProvider, bodyKey);
      if (!animated) return img;
      return AnimatedSwitcher(
        duration: widget.livingMotion
            ? const Duration(milliseconds: 190)
            : Duration.zero,
        layoutBuilder: (cur, prev) => Stack(
          fit: StackFit.expand,
          children: [...prev, if (cur != null) cur],
        ),
        child: img,
      );
    }

    if (!animated) {
      return Stack(
        fit: StackFit.expand,
        children: [
          if (bodyProvider != null) buildLayerImage(bodyProvider, bodyKey),
          buildLayerImage(headProvider, headKey),
        ],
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

/// GPU Compositor-原生 Alpha 精确立绘视觉材质与瞬发合成层：
/// - 全部材质（剪影边光 / 远程通讯扫描线 / 异常色散切片 / 回忆羽化 / 电影逆光）、
///   自动环境微融色与受击闪白均通过 Flutter 原生合成层（`ColorFiltered` / `ImageFiltered` /
///   `ShaderMask(BlendMode.srcATop|dstIn)` / `ClipRect`）严格限制在透明 PNG 轮廓内，
///   完全兼容 `AnimatedSwitcher` 内部合成层与身体+头分层立绘，零方框裁切。
class _SpriteMaterialEffect extends StatelessWidget {
  const _SpriteMaterialEffect({
    super.key,
    required this.style,
    required this.revealProgress,
    required this.loopPhase,
    required this.envPalette,
    required this.envTintStrength,
    required this.hitFlashAlpha,
    required this.dissolveProgress,
    this.ghostArtwork,
    required this.child,
  });

  final TextStageSpriteStyle style;
  final double revealProgress;
  final double loopPhase;
  final _StageEnvPalette envPalette;
  final double envTintStrength;
  final double hitFlashAlpha;
  final double dissolveProgress;
  final Widget? ghostArtwork;
  final Widget child;

  static const ColorFilter _commsColorFilter = ColorFilter.matrix(<double>[
    0.34,
    0.36,
    0.16,
    0,
    -6,
    0.20,
    0.56,
    0.34,
    0,
    8,
    0.16,
    0.38,
    0.68,
    0,
    22,
    0,
    0,
    0,
    1,
    0,
  ]);

  static const ColorFilter _memoryColorFilter = ColorFilter.matrix(<double>[
    0.34,
    0.50,
    0.16,
    0,
    8,
    0.24,
    0.62,
    0.18,
    0,
    10,
    0.20,
    0.50,
    0.42,
    0,
    18,
    0,
    0,
    0,
    1,
    0,
  ]);

  static const ColorFilter _backlightDarkFilter = ColorFilter.matrix(<double>[
    0.62,
    -0.02,
    -0.02,
    0,
    -10,
    -0.02,
    0.60,
    -0.02,
    0,
    -10,
    -0.02,
    -0.02,
    0.64,
    0,
    -6,
    0,
    0,
    0,
    1,
    0,
  ]);

  static const ColorFilter _glitchBaseFilter = ColorFilter.matrix(<double>[
    1.08,
    0,
    0,
    0,
    -6,
    0,
    1.06,
    0,
    0,
    -6,
    0,
    0,
    1.08,
    0,
    -4,
    0,
    0,
    0,
    1,
    0,
  ]);

  Widget _applyEnvTint(Widget target, {required double strength}) {
    final s = strength.clamp(0.0, 0.28);
    if (s <= 0.005 || !envPalette.fromBackdrop) return target;
    final tintAlpha = (s * 0.78).clamp(0.0, 0.24);
    final rimAlpha = (s * 0.46).clamp(0.0, 0.14);
    final shadowAlpha = (s * 0.95).clamp(0.0, 0.24);
    final cTop = Color.alphaBlend(
      envPalette.rim.withValues(alpha: rimAlpha),
      envPalette.tint.withValues(alpha: tintAlpha),
    );
    final cMid = envPalette.tint.withValues(alpha: tintAlpha);
    final cBot = Color.alphaBlend(
      const Color(0xFF06070A).withValues(alpha: shadowAlpha),
      envPalette.tint.withValues(alpha: tintAlpha),
    );
    return ShaderMask(
      blendMode: BlendMode.srcATop,
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [cTop, cMid, cBot],
        stops: const [0.0, 0.50, 1.0],
      ).createShader(bounds),
      child: target,
    );
  }

  Widget _applyHitFlash(Widget target) {
    final a = hitFlashAlpha.clamp(0.0, 1.0);
    if (a <= 0.005) return target;
    final flash = Colors.white.withValues(alpha: a);
    return ShaderMask(
      blendMode: BlendMode.srcATop,
      shaderCallback: (bounds) =>
          LinearGradient(colors: [flash, flash]).createShader(bounds),
      child: target,
    );
  }

  Widget _buildStyledCore() {
    final hasReveal = revealProgress < 0.999;
    final hasEnv =
        envTintStrength > 0.005 &&
        envPalette.fromBackdrop &&
        style != TextStageSpriteStyle.silhouette &&
        style != TextStageSpriteStyle.comms;
    final hasFlash = hitFlashAlpha > 0.005;

    // 零特效快速直通路径（0 额外离屏图层开销）
    if (style == TextStageSpriteStyle.none &&
        !hasReveal &&
        !hasEnv &&
        !hasFlash) {
      return child;
    }

    final ghost = ghostArtwork ?? child;

    // 1. 黑影剪影 或 剪影平滑揭晓过渡（仅在目标为 none 时续播揭晓，不劫持切往 comms/backlight 等新材质）
    if (style == TextStageSpriteStyle.silhouette ||
        (style == TextStageSpriteStyle.none && hasReveal)) {
      final silFactor = style == TextStageSpriteStyle.silhouette
          ? 1.0
          : (1.0 - revealProgress).clamp(0.0, 1.0);
      final k = ui.lerpDouble(1.0, 0.055, silFactor)!;
      Widget body = ColorFiltered(
        colorFilter: ColorFilter.matrix(<double>[
          k,
          0,
          0,
          0,
          0,
          0,
          k,
          0,
          0,
          0,
          0,
          0,
          k,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ]),
        child: child,
      );
      if (hasEnv && silFactor < 0.6) {
        body = _applyEnvTint(
          body,
          strength: envTintStrength * (1.0 - silFactor),
        );
      }
      body = _applyHitFlash(body);
      if (silFactor <= 0.01) return body;

      return Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 7.0, sigmaY: 7.0),
            child: ColorFiltered(
              colorFilter: ColorFilter.mode(
                envPalette.rim.withValues(alpha: 0.28 * silFactor),
                BlendMode.srcIn,
              ),
              child: ghost,
            ),
          ),
          Transform.translate(
            offset: const Offset(-1.8, -1.1),
            child: ColorFiltered(
              colorFilter: ColorFilter.mode(
                envPalette.rim.withValues(alpha: 0.82 * silFactor),
                BlendMode.srcIn,
              ),
              child: ghost,
            ),
          ),
          Transform.translate(
            offset: const Offset(1.5, -0.5),
            child: ColorFiltered(
              colorFilter: ColorFilter.mode(
                envPalette.rimSoft.withValues(alpha: 0.36 * silFactor),
                BlendMode.srcIn,
              ),
              child: ghost,
            ),
          ),
          body,
        ],
      );
    }

    // 2. 电影逆光暗面（正面压暗 + 清晰方向逆光轮廓边）
    if (style == TextStageSpriteStyle.backlight) {
      Widget front = ColorFiltered(
        colorFilter: _backlightDarkFilter,
        child: child,
      );
      if (hasEnv) front = _applyEnvTint(front, strength: envTintStrength);
      front = _applyHitFlash(front);

      return Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 8.5, sigmaY: 8.5),
            child: ColorFiltered(
              colorFilter: ColorFilter.mode(
                envPalette.rim.withValues(alpha: 0.26),
                BlendMode.srcIn,
              ),
              child: ghost,
            ),
          ),
          Transform.translate(
            offset: const Offset(-2.3, -1.5),
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 0.7, sigmaY: 0.7),
              child: ColorFiltered(
                colorFilter: ColorFilter.mode(
                  envPalette.rim.withValues(alpha: 0.92),
                  BlendMode.srcIn,
                ),
                child: ghost,
              ),
            ),
          ),
          Transform.translate(
            offset: const Offset(1.2, -0.9),
            child: ColorFiltered(
              colorFilter: ColorFilter.mode(
                envPalette.rimSoft.withValues(alpha: 0.44),
                BlendMode.srcIn,
              ),
              child: ghost,
            ),
          ),
          front,
        ],
      );
    }

    // 3. 远程通讯 / 全息扫描线（GPU TileMode.repeated 扫描线与光带严格裁剪在透明 PNG 轮廓内）
    if (style == TextStageSpriteStyle.comms) {
      final flickerOpacity = _computeCommsFlicker(loopPhase);
      Widget core = ColorFiltered(colorFilter: _commsColorFilter, child: child);
      // 硬件重复 4px CRT 扫描线（BlendMode.srcATop 严格遵循 PNG 透明轮廓）
      core = ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (bounds) {
          final h = math.max(1.0, bounds.height);
          final periodY = (-1.0 + (8.0 / h)).clamp(-0.999, 1.0);
          return LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment(0.0, periodY),
            tileMode: TileMode.repeated,
            colors: const [
              Color(0x62081B2C),
              Color(0x62081B2C),
              Colors.transparent,
              Colors.transparent,
            ],
            stops: const [0.0, 0.38, 0.39, 1.0],
          ).createShader(bounds);
        },
        child: core,
      );
      // 缓慢下行的高亮扫描带
      core = ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (bounds) {
          final center = (loopPhase * 1.35) - 0.18;
          return LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [
              Color(0x007DD3FC),
              Color(0x467DD3FC),
              Color(0x6CE0F2FE),
              Color(0x287DD3FC),
              Color(0x007DD3FC),
            ],
            stops: [
              (center - 0.12).clamp(0.0, 1.0),
              (center - 0.04).clamp(0.0, 1.0),
              center.clamp(0.0, 1.0),
              (center + 0.04).clamp(0.0, 1.0),
              (center + 0.12).clamp(0.0, 1.0),
            ],
          ).createShader(bounds);
        },
        child: core,
      );
      core = _applyHitFlash(core);

      return Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 5.5, sigmaY: 5.5),
            child: ColorFiltered(
              colorFilter: ColorFilter.mode(
                const Color(0xFF38BDF8).withValues(alpha: 0.24),
                BlendMode.srcIn,
              ),
              child: ghost,
            ),
          ),
          Opacity(opacity: flickerOpacity, child: core),
        ],
      );
    }

    // 4. 异常畸变 / 认知污染间歇红蓝切片
    if (style == TextStageSpriteStyle.glitch) {
      Widget base = ColorFiltered(colorFilter: _glitchBaseFilter, child: child);
      if (hasEnv) base = _applyEnvTint(base, strength: envTintStrength);
      base = _applyHitFlash(base);

      if (loopPhase < 0.74 || loopPhase > 0.88) {
        return base;
      }

      final step = ((loopPhase - 0.74) / 0.035).floor().clamp(0, 3);
      const redBands = [
        (0.16, 0.42, -7.0, 0.0),
        (0.48, 0.72, -4.5, 1.0),
        (0.22, 0.54, -9.0, -1.0),
        (0.66, 0.88, -3.5, 0.0),
      ];
      const cyanBands = [
        (0.20, 0.48, 7.0, 0.0),
        (0.56, 0.78, 5.0, -1.0),
        (0.10, 0.36, 8.5, 1.0),
        (0.38, 0.60, 4.0, 0.0),
      ];
      final rb = redBands[step];
      final cb = cyanBands[step];

      return Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          base,
          ClipRect(
            clipper: _HorizontalBandClipper(rb.$1, rb.$2),
            child: Transform.translate(
              offset: Offset(rb.$3, rb.$4),
              child: ColorFiltered(
                colorFilter: const ColorFilter.mode(
                  Color(0xCCFF3355),
                  BlendMode.modulate,
                ),
                child: ghost,
              ),
            ),
          ),
          ClipRect(
            clipper: _HorizontalBandClipper(cb.$1, cb.$2),
            child: Transform.translate(
              offset: Offset(cb.$3, cb.$4),
              child: ColorFiltered(
                colorFilter: const ColorFilter.mode(
                  Color(0xC238BDF8),
                  BlendMode.modulate,
                ),
                child: ghost,
              ),
            ),
          ),
        ],
      );
    }

    // 5. 回忆褪色 / 幻影虚化（低饱和 + 半透明 + 下半身渐隐羽化）
    if (style == TextStageSpriteStyle.memory) {
      Widget mem = ColorFiltered(colorFilter: _memoryColorFilter, child: child);
      if (hasEnv) {
        mem = _applyEnvTint(mem, strength: envTintStrength * 0.45);
      }
      mem = _applyHitFlash(mem);
      return Opacity(
        opacity: 0.74,
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white,
              Colors.white,
              Color(0x58FFFFFF),
              Colors.transparent,
            ],
            stops: [0.0, 0.50, 0.78, 0.98],
          ).createShader(bounds),
          child: mem,
        ),
      );
    }

    // 6. 原图 + 自动环境微融色 / 受击闪白
    Widget plain = child;
    if (hasEnv) plain = _applyEnvTint(plain, strength: envTintStrength);
    plain = _applyHitFlash(plain);
    return plain;
  }

  @override
  Widget build(BuildContext context) {
    Widget result = _buildStyledCore();
    if (dissolveProgress > 0.001) {
      final p = dissolveProgress.clamp(0.0, 1.0);
      final opacity = (1.0 - p).clamp(0.0, 1.0);
      final shiftX = math.sin(p * math.pi * 4.0) * 6.0 * p;
      final topRatio = p * 0.36;
      final bottomRatio = math.max(topRatio + 0.02, 1.0 - p * 0.40);
      if (p > 0.35) {
        final sigma = (p - 0.35) * 3.8;
        result = ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: result,
        );
      }
      result = ClipRect(
        clipper: _HorizontalBandClipper(topRatio, bottomRatio),
        child: Transform.translate(
          offset: Offset(shiftX, 0),
          child: Opacity(opacity: opacity, child: result),
        ),
      );
    }
    return result;
  }

  double _computeCommsFlicker(double phase) {
    if (phase >= 0.91 && phase < 0.925) return 0.78;
    if (phase >= 0.925 && phase < 0.94) return 0.94;
    if (phase >= 0.94 && phase < 0.952) return 0.82;
    return 0.90;
  }
}

class _HorizontalBandClipper extends CustomClipper<Rect> {
  const _HorizontalBandClipper(this.topRatio, this.bottomRatio);

  final double topRatio;
  final double bottomRatio;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    -24.0,
    size.height * topRatio,
    size.width + 24.0,
    size.height * bottomRatio,
  );

  @override
  bool shouldReclip(covariant _HorizontalBandClipper oldClipper) =>
      oldClipper.topRatio != topRatio || oldClipper.bottomRatio != bottomRatio;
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
