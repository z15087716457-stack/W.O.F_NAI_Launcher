import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../data/models/game_project.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_slider.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
import '../text_studio/text_studio_visual_stage.dart';
import 'node_workshop_pages.dart';

/* ==========================================================================
   Shared 5-Layer Visual Stage Adapter (Directly Reuses text_studio Stage!)
   ========================================================================== */

class NodeVisualStageCanvas extends StatelessWidget {
  const NodeVisualStageCanvas({
    super.key,
    required this.project,
    required this.bgPath,
    required this.sprites,
    required this.artwork,
    this.bgTransition = 'fade',
    this.ambient = 'none',
    this.shader = 'none',
    this.bgDim = 0.24,
    this.composerHeight = 148,
    this.fxSeq = 0,
    this.overlay,
  });

  final GameProject project;
  final String bgPath;
  final List<GameStageSprite> sprites;
  final ImageProvider Function(String) artwork;
  final String bgTransition;
  final String ambient;
  final String shader;
  final double bgDim;
  final double composerHeight;
  final int fxSeq;
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final engine = project.nodeEngine!;
    final tint = NodeWorkshopPalette.projectTint(project, c);

    // Build TextStageBackdropAsset list + lookup map
    final backdrops = <TextStageBackdropAsset>[];
    final bgFileMap = <String, String>{};
    String activeBgId = '';
    for (final s in engine.assets.scenes) {
      backdrops.add(
        TextStageBackdropAsset(
          id: s.id,
          name: s.name,
          note: s.note,
          fileName: s.artwork,
        ),
      );
      bgFileMap[s.artwork] = s.artwork;
      if (s.artwork == bgPath || s.id == bgPath) {
        activeBgId = s.id;
      }
    }
    if (activeBgId.isEmpty && bgPath.isNotEmpty) {
      activeBgId = 'bg_inline';
      backdrops.add(
        TextStageBackdropAsset(
          id: activeBgId,
          name: '当前背景',
          fileName: bgPath,
        ),
      );
      bgFileMap[bgPath] = bgPath;
    }

    // Build TextStageEntity list from preset characters
    final entities = <TextStageEntity>[];
    for (final ch in engine.assets.chars) {
      entities.add(
        TextStageEntity(
          id: ch.charId,
          name: ch.name,
          defaultSlot: TextStageSlot.fromName(ch.defaultSlot),
          defaultExprId: 'default',
          variants: [
            TextStageSpriteVariant(
              id: 'default',
              label: ch.name,
              fileName: ch.artwork,
            ),
          ],
        ),
      );
    }

    // Map GameStageSprite -> TextStageEntityPlacement
    final placements = <TextStageEntityPlacement>[];
    for (var i = 0; i < sprites.length; i++) {
      final sp = sprites[i];
      if (!entities.any((e) => e.id == sp.charId)) continue;
      placements.add(
        TextStageEntityPlacement(
          entityId: sp.charId,
          exprId: 'default',
          slot: TextStageSlot.fromName(sp.slot),
          flip: sp.flip,
          speaking: sp.speaking,
          orderSeq: sp.speaking ? 20 + i : i,
          kine: TextStageBodyKine.fromName(sp.kinematic),
          style: TextStageSpriteStyle.fromName(sp.material),
          fx: TextStageSpriteFx.fromName(sp.fx),
          fxSeq: sp.fx.isNotEmpty ? math.max(1, fxSeq) : 0,
        ),
      );
    }

    final snapshot = TextStageVisualSnapshot(
      bgId: activeBgId,
      bgBlur: bgTransition == 'blur',
      bgTransition: TextStageBgTransition.fromName(bgTransition),
      placements: placements,
    );

    ImageProvider? resolver(String storyId, String fileName) =>
        NodeWorkshopPalette.resolveImage(fileName, artwork);

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        color: c.dark ? const Color(0xFF0E0F12) : const Color(0xFFEAE7E1),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Z0 Backdrop Layer (direct reuse of text_studio!)
            TextStudioVisualBackdropLayer(
              storyId: project.id,
              snapshot: snapshot,
              backdrops: backdrops,
              displayMode: TextStageVisualDisplayMode.sixSlot,
              bgDim: bgDim,
              imageResolver: resolver,
            ),
            // Optional GLSL-style atmospheric shader tint wash
            if (shader != 'none' && shader.isNotEmpty)
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0.0, -0.35),
                      radius: 1.15,
                      colors: [
                        _shaderColor(shader, tint).withValues(alpha: 0.18),
                        Colors.transparent,
                        _shaderColor(shader, tint).withValues(alpha: 0.12),
                      ],
                    ),
                  ),
                ),
              ),
            // Z1 Ambient Weather Layer (rain / snow / embers)
            if (ambient != 'none' && ambient.isNotEmpty)
              IgnorePointer(
                child: CustomPaint(
                  painter: _AmbientWeatherPainter(
                    mode: ambient,
                    tint: tint,
                  ),
                ),
              ),
            // Z2 6+1 Transparent PNG Sprite Stage (direct reuse of text_studio!)
            TextStudioVisualSpritesLayer(
              storyId: project.id,
              snapshot: snapshot,
              entities: entities,
              backdrops: backdrops,
              displayMode: TextStageVisualDisplayMode.sixSlot,
              livingMotion: true,
              composerHeight: composerHeight,
              imageResolver: resolver,
            ),
            // Z3 + Z4 Overlay (Dialogue / QTE / Controls)
            if (overlay != null) overlay!,
          ],
        ),
      ),
    );
  }

  static Color _shaderColor(String shader, Color fallback) => switch (shader) {
    'searail' => const Color(0xFF6BA6D9),
    'lanterndrift' => const Color(0xFFF0B265),
    'nuclear_winter' => const Color(0xFF8AB4D8),
    'tidal_atrium' => const Color(0xFF56C2B5),
    _ => fallback,
  };
}

class _AmbientWeatherPainter extends CustomPainter {
  const _AmbientWeatherPainter({required this.mode, required this.tint});

  final String mode;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = math.Random(42);
    if (mode == 'rain') {
      final paint = Paint()
        ..color = Colors.white.withValues(alpha: 0.22)
        ..strokeWidth = 1.1
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 42; i++) {
        final x = rng.nextDouble() * size.width;
        final y = rng.nextDouble() * size.height;
        final len = 14 + rng.nextDouble() * 18;
        canvas.drawLine(Offset(x, y), Offset(x - 4, y + len), paint);
      }
    } else if (mode == 'snow') {
      final paint = Paint()..color = Colors.white.withValues(alpha: 0.42);
      for (var i = 0; i < 38; i++) {
        final x = rng.nextDouble() * size.width;
        final y = rng.nextDouble() * size.height;
        final r = 1.2 + rng.nextDouble() * 2.4;
        canvas.drawCircle(Offset(x, y), r, paint);
      }
    } else if (mode == 'embers') {
      final paint = Paint()..color = tint.withValues(alpha: 0.48);
      for (var i = 0; i < 28; i++) {
        final x = rng.nextDouble() * size.width;
        final y = rng.nextDouble() * size.height;
        final r = 1.5 + rng.nextDouble() * 2.8;
        canvas.drawCircle(Offset(x, y), r, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AmbientWeatherPainter oldDelegate) =>
      oldDelegate.mode != mode || oldDelegate.tint != tint;
}

/* ==========================================================================
   Unified Multi-Genre Live Runtime Surface (Gal / SLG / AVG / TRPG)
   ========================================================================== */

class NodeLiveRuntimeSurface extends StatefulWidget {
  const NodeLiveRuntimeSurface({
    super.key,
    required this.session,
    required this.artwork,
    required this.onChanged,
    this.onOpenWorldline,
    this.compact = false,
  });

  final GameNodeSession session;
  final ImageProvider Function(String) artwork;
  final VoidCallback onChanged;
  final VoidCallback? onOpenWorldline;
  final bool compact;

  @override
  State<NodeLiveRuntimeSurface> createState() => _NodeLiveRuntimeSurfaceState();
}

class _NodeLiveRuntimeSurfaceState extends State<NodeLiveRuntimeSurface>
    with SingleTickerProviderStateMixin {
  Ticker? _qteTicker;
  double _qteCursor = 18.0;
  double _qteDir = 1.0;
  Duration _lastTick = Duration.zero;
  Timer? _autoTimer;
  String _trpgDeckTab = 'strategy';
  (int, int)? _slgHoverTile;

  GameNodeSession get s => widget.session;
  GameProject get p => s.project;
  GameNodeEngine get e => s.engine;

  @override
  void initState() {
    super.initState();
    _syncQteTicker();
  }

  @override
  void didUpdateWidget(covariant NodeLiveRuntimeSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncQteTicker();
  }

  void _syncQteTicker() {
    if (s.galQteActive) {
      _qteTicker ??= createTicker((elapsed) {
        if (!mounted || !s.galQteActive) return;
        final dt = _lastTick == Duration.zero
            ? 0.016
            : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.0, 0.05);
        _lastTick = elapsed;
        setState(() {
          _qteCursor += _qteDir * dt * 86.0;
          if (_qteCursor >= 98.0) {
            _qteCursor = 98.0;
            _qteDir = -1.0;
          } else if (_qteCursor <= 2.0) {
            _qteCursor = 2.0;
            _qteDir = 1.0;
          }
        });
      });
      if (!_qteTicker!.isActive) {
        _lastTick = Duration.zero;
        _qteTicker!.start();
      }
    } else {
      _qteTicker?.stop();
    }
  }

  void _syncAutoTimer() {
    _autoTimer?.cancel();
    if (!s.galAuto && !s.galSkip) return;
    final delay = s.galSkip
        ? const Duration(milliseconds: 220)
        : const Duration(milliseconds: 1800);
    _autoTimer = Timer.periodic(delay, (_) {
      if (!mounted) {
        _autoTimer?.cancel();
        return;
      }
      final line = s.currentGalLine;
      if (line == null ||
          line.choices.isNotEmpty ||
          line.isEnding ||
          s.galQteActive) {
        setState(() {
          s.galAuto = false;
          s.galSkip = false;
        });
        _autoTimer?.cancel();
        return;
      }
      setState(() {
        s.galAdvance();
        _syncQteTicker();
      });
      widget.onChanged();
    });
  }

  @override
  void dispose() {
    _qteTicker?.dispose();
    _autoTimer?.cancel();
    super.dispose();
  }

  void _act(VoidCallback fn) {
    setState(() {
      fn();
      _syncQteTicker();
    });
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) => switch (e.genre) {
    GameGenrePreset.gal || GameGenrePreset.custom => _buildGal(context),
    GameGenrePreset.slg => _buildSlg(context),
    GameGenrePreset.avg => _buildAvg(context),
    GameGenrePreset.trpg => _buildTrpg(context),
  };

  /* -------------------- Galgame Runtime -------------------- */

  Widget _buildGal(BuildContext context) {
    final c = context.ui;
    final tint = NodeWorkshopPalette.projectTint(p, c);
    final line = s.currentGalLine;
    if (line == null) {
      return Center(
        child: Text(
          '暂无剧情段落，请在「剧情与台本」中添加。',
          style: UiText.sans(13, color: c.muted),
        ),
      );
    }

    return NodeVisualStageCanvas(
      project: p,
      bgPath: line.bg,
      bgTransition: line.bgTransition,
      ambient: line.ambient,
      shader: line.shader,
      sprites: line.sprites,
      artwork: widget.artwork,
      composerHeight: widget.compact ? 110 : 148,
      overlay: Stack(
        children: [
          // Top minimal stat & scene bar
          if (!s.galHideUi)
            Positioned(
              left: 12,
              right: 12,
              top: 12,
              child: Row(
                spacing: 8,
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.56),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: tint.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 72),
                            child: Text(
                              line.id,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.mono(
                                11,
                                color: tint,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Flexible(
                            child: Text(
                              line.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.sans(
                                12,
                                color: Colors.white.withValues(alpha: 0.92),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  if (!widget.compact) ...[
                    _hudStatPill('好感', '${s.galResources['affinity'] ?? 0}', tint),
                    _hudStatPill('决心', '${s.galResources['resolve'] ?? 0}', Colors.white70),
                  ],
                ],
              ),
            ),

          // Local 60fps QTE Overlay
          if (s.galQteActive)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xEB121318),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: c.goldInk.withValues(alpha: 0.65)),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x80000000),
                      blurRadius: 24,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    Row(
                      children: [
                        UiGlyph(UiGlyphs.bolt, size: 15, color: c.goldInk),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '60fps 局部 QTE：趁海风吹走前按住伞骨旧车票！',
                            style: UiText.sans(
                              13,
                              color: Colors.white,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    GestureDetector(
                      onTap: () => _act(() => s.galResolveQte(_qteCursor)),
                      child: SizedBox(
                        height: 28,
                        child: LayoutBuilder(
                          builder: (_, box) => Stack(
                            children: [
                              Container(
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              Positioned(
                                left: box.maxWidth * 0.40,
                                width: box.maxWidth * 0.24,
                                top: 0,
                                bottom: 0,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF3DD68C)
                                        .withValues(alpha: 0.36),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: const Color(0xFF3DD68C),
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                left: (box.maxWidth * (_qteCursor / 100.0) - 4)
                                    .clamp(0.0, math.max(0.0, box.maxWidth - 8)),
                                top: 2,
                                bottom: 2,
                                child: Container(
                                  width: 8,
                                  decoration: BoxDecoration(
                                    color: c.goldInk,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            '光标 ${_qteCursor.toStringAsFixed(0)}% · 绿区 40%~64%',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.mono(11, color: Colors.white70),
                          ),
                        ),
                        UiBtn(
                          key: const Key('gal-qte-commit'),
                          tone: UiBtnTone.solid,
                          size: UiBtnSize.small,
                          onTap: () => _act(() => s.galResolveQte(_qteCursor)),
                          children: const [Text('立即判定')],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
                ),
              ),
            ),

          // Branch choices floating above dialogue box
          if (!s.galHideUi && !s.galQteActive && line.choices.isNotEmpty)
            Positioned(
              left: 18,
              right: 18,
              bottom: widget.compact ? 128 : 162,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [
                      for (var i = 0; i < line.choices.length; i++)
                        _choiceButton(line.choices[i], i, tint),
                    ],
                  ),
                ),
              ),
            ),

          // Bottom Dialogue Box & Galgame Control Strip
          if (!s.galHideUi)
            Positioned(
              left: 14,
              right: 14,
              bottom: 12,
              child: GestureDetector(
                onTap: line.choices.isEmpty && !line.isEnding
                    ? () => _act(s.galAdvance)
                    : null,
                child: Container(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    widget.compact ? 10 : 13,
                    16,
                    10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xD9111216),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.14),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      Row(
                        children: [
                          if (line.speaker.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: tint.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: tint.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Text(
                                line.speaker,
                                style: UiText.sans(
                                  12,
                                  color: tint,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                          if (line.isEnding) ...[
                            const SizedBox(width: 8),
                            NodeTagPill(
                              label: line.endingTitle!,
                              color: c.goldInk,
                            ),
                          ],
                          const Spacer(),
                          if (line.choices.isEmpty && !line.isEnding)
                            Text(
                              '点击继续 ▸',
                              style: UiText.sans(11, color: Colors.white54),
                            ),
                        ],
                      ),
                      Text(
                        line.text,
                        maxLines: widget.compact ? 2 : 3,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          widget.compact ? 12.5 : 14,
                          color: Colors.white.withValues(alpha: 0.94),
                          height: 1.55,
                        ),
                      ),
                      // Galgame bottom controls
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _galMiniCtrl(
                            'Auto',
                            active: s.galAuto,
                            onTap: () => _act(() {
                              s.galAuto = !s.galAuto;
                              if (s.galAuto) s.galSkip = false;
                              _syncAutoTimer();
                            }),
                          ),
                          _galMiniCtrl(
                            'Skip',
                            active: s.galSkip,
                            onTap: () => _act(() {
                              s.galSkip = !s.galSkip;
                              if (s.galSkip) s.galAuto = false;
                              _syncAutoTimer();
                            }),
                          ),
                          _galMiniCtrl(
                            '回看(${s.galBacklog.length})',
                            onTap: _showBacklogDialog,
                          ),
                          _galMiniCtrl(
                            '隐藏UI',
                            onTap: () => _act(() => s.galHideUi = true),
                          ),
                          _galMiniCtrl('Q.Save', onTap: () => _act(s.galQuickSave)),
                          _galMiniCtrl('Q.Load', onTap: () => _act(s.galQuickLoad)),
                          if (widget.onOpenWorldline != null)
                            _galMiniCtrl('世界线', onTap: widget.onOpenWorldline!),
                          _galMiniCtrl('重开', onTap: () => _act(s.galRestart)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            Positioned(
              right: 14,
              bottom: 14,
              child: UiBtn(
                tone: UiBtnTone.solid,
                size: UiBtnSize.small,
                onTap: () => _act(() => s.galHideUi = false),
                children: const [UiGlyph(UiGlyphs.eye, size: 13), Text('恢复界面')],
              ),
            ),
        ],
      ),
    );
  }

  Widget _hudStatPill(String label, String val, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.56),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        Text(label, style: UiText.sans(11, color: Colors.white60)),
        Text(
          val,
          style: UiText.mono(11.5, color: color, weight: FontWeight.w600),
        ),
      ],
    ),
  );

  Widget _choiceButton(GameScriptChoice choice, int index, Color tint) {
    final available = choice.isAvailable(s.galResources, s.galFlags);
    return UiPressable(
      key: ValueKey('gal-choice-$index'),
      onTap: available ? () => _act(() => s.galChoose(index)) : null,
      builder: (_, hover) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: available
              ? (hover ? const Color(0xF022201C) : const Color(0xE014151A))
              : const Color(0xB814151A),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: available
                ? (hover
                      ? tint.withValues(alpha: 0.85)
                      : Colors.white.withValues(alpha: 0.22))
                : Colors.white.withValues(alpha: 0.10),
          ),
        ),
        child: Row(
          spacing: 10,
          children: [
            UiGlyph(
              available ? UiGlyphs.chevronRight : UiGlyphs.lock,
              size: 14,
              color: available ? tint : Colors.white38,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    choice.label,
                    style: UiText.sans(
                      13,
                      color: available ? Colors.white : Colors.white54,
                      weight: FontWeight.w500,
                    ),
                  ),
                  if (!available && choice.reqText.isNotEmpty)
                    Text(
                      choice.reqText,
                      style: UiText.sans(11, color: const Color(0xFFF5B546)),
                    ),
                ],
              ),
            ),
            if (choice.tag.isNotEmpty)
              NodeTagPill(label: choice.tag, color: available ? tint : Colors.white38),
          ],
        ),
      ),
    );
  }

  Widget _galMiniCtrl(
    String label, {
    bool active = false,
    required VoidCallback onTap,
  }) =>
      UiPressable(
        onTap: onTap,
        builder: (_, hover) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: active
                ? context.ui.goldInk.withValues(alpha: 0.22)
                : hover
                ? Colors.white.withValues(alpha: 0.12)
                : Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: active
                  ? context.ui.goldInk.withValues(alpha: 0.65)
                  : Colors.white.withValues(alpha: 0.12),
            ),
          ),
          child: Text(
            label,
            style: UiText.sans(
              11,
              color: active ? context.ui.goldInk : Colors.white70,
              weight: active ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      );

  Future<void> _showBacklogDialog() async {
    await showStudioDialog<void>(
      context: context,
      builder: (ctx) => StudioDialogFrame(
        title: '剧情回看 (Backlog)',
        subtitle: '共记录 ${s.galBacklog.length} 句已读台词',
        glyph: UiGlyphs.book,
        width: 520,
        body: SizedBox(
          height: 320,
          child: s.galBacklog.isEmpty
              ? Center(
                  child: Text(
                    '暂无历史台词',
                    style: UiText.sans(13, color: ctx.ui.muted),
                  ),
                )
              : ListView.separated(
                  itemCount: s.galBacklog.length,
                  separatorBuilder: (_, _) => Divider(color: ctx.ui.line),
                  itemBuilder: (_, i) {
                    final item = s.galBacklog[i];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 3,
                        children: [
                          Text(
                            '${item.lineId} · ${item.speaker.isEmpty ? "旁白" : item.speaker}',
                            style: UiText.sans(
                              12,
                              color: ctx.ui.goldInk,
                              weight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            item.text,
                            style: UiText.sans(13, color: ctx.ui.ink, height: 1.5),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }

  /* -------------------- SLG 7x5 Tactical Grid Runtime -------------------- */

  Widget _buildSlg(BuildContext context) {
    final c = context.ui;
    final tint = NodeWorkshopPalette.projectTint(p, c);
    final selected = s.slgSelectedUnit;
    final moveTiles = selected == null
        ? const <(int, int)>{}
        : s.slgReachableTiles(selected);
    final atkTiles = selected == null
        ? const <(int, int)>{}
        : s.slgAttackableTiles(selected);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  NodeTagPill(label: '第 ${s.slgTurn} 回合', color: c.goldInk, mono: true),
                  NodeTagPill(label: '军费 ${s.slgGold}', color: tint, mono: true),
                  NodeTagPill(label: '粮草 ${s.slgFood}', color: c.ok, mono: true),
                  NodeTagPill(label: '士气 ${s.slgMorale}', color: c.ink, mono: true),
                  if (s.slgBlizzardOn)
                    NodeTagPill(label: '暴雪 · 移动-1', color: c.warn),
                  if (s.slgOutcome != null)
                    NodeTagPill(
                      label: s.slgOutcome == 'victory' ? '胜利' : '战败',
                      color: s.slgOutcome == 'victory' ? c.ok : c.error,
                    ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  UiBtn(
                    key: const Key('slg-end-turn'),
                    tone: UiBtnTone.solid,
                    size: UiBtnSize.small,
                    onTap: () => _act(s.slgEndTurn),
                    children: const [UiGlyph(UiGlyphs.skip, size: 13), Text('结束回合')],
                  ),
                  UiBtn(
                    tone: UiBtnTone.ghost,
                    size: UiBtnSize.small,
                    onTap: () => _act(s.slgReset),
                    children: const [UiGlyph(UiGlyphs.retry, size: 13), Text('重置')],
                  ),
                ],
              ),
            ],
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (_, box) {
                return GridView.builder(
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: GameNodeSession.slgCols,
                    crossAxisSpacing: 4,
                    mainAxisSpacing: 4,
                    childAspectRatio: math.max(
                      0.85,
                      (box.maxWidth / GameNodeSession.slgCols) /
                          math.max(42, box.maxHeight / GameNodeSession.slgRows),
                    ),
                  ),
                  itemCount: GameNodeSession.slgRows * GameNodeSession.slgCols,
                  itemBuilder: (_, idx) {
                    final r = idx ~/ GameNodeSession.slgCols;
                    final col = idx % GameNodeSession.slgCols;
                    final terrain = s.slgTerrain[r][col];
                    final unit = s.slgUnitAt(r, col);
                    final isSel = selected != null && selected.r == r && selected.c == col;
                    final canMove = moveTiles.contains((r, col));
                    final canAtk = atkTiles.contains((r, col));
                    final isHover = _slgHoverTile == (r, col);

                    return MouseRegion(
                      onEnter: (_) => setState(() => _slgHoverTile = (r, col)),
                      onExit: (_) => setState(() {
                        if (_slgHoverTile == (r, col)) _slgHoverTile = null;
                      }),
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        key: ValueKey('slg-tile-$r-$col'),
                        onTap: () => _act(() => s.slgSelectTile(r, col)),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: _slgTerrainColor(terrain, c, tint, canMove, canAtk),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              width: isSel || canAtk ? 1.8 : 1.0,
                              color: isSel
                                  ? tint
                                  : canAtk
                                  ? c.error
                                  : canMove
                                  ? c.ok.withValues(alpha: 0.72)
                                  : terrain == SlgTerrain.fort
                                  ? tint.withValues(alpha: 0.48)
                                  : c.line.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Stack(
                            children: [
                              if (isHover || terrain == SlgTerrain.fort)
                                Positioned(
                                  left: 2,
                                  top: 1,
                                  child: Text(
                                    isHover ? '${terrain.label} $r,$col' : '据点',
                                    style: UiText.mono(
                                      9.5,
                                      color: terrain == SlgTerrain.fort
                                          ? tint
                                          : c.muted,
                                    ),
                                  ),
                                ),
                              if (unit != null)
                                Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: (c.dark
                                              ? const Color(0xD815171D)
                                              : Colors.white.withValues(alpha: 0.92))
                                          .withValues(alpha: unit.acted ? 0.55 : 0.94),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border(
                                        left: BorderSide(
                                          width: 3,
                                          color: unit.team == 'ally'
                                              ? const Color(0xFF4F9CF9)
                                              : const Color(0xFFE55353),
                                        ),
                                      ),
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          unit.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: UiText.sans(
                                            10.5,
                                            color: c.ink,
                                            weight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          'HP ${unit.hp} · ATK ${unit.atk}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: UiText.mono(9.5, color: c.muted),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Color _slgTerrainColor(
    SlgTerrain t,
    UiColors c,
    Color tint,
    bool canMove,
    bool canAtk,
  ) {
    if (canAtk) return c.error.withValues(alpha: c.dark ? 0.24 : 0.16);
    if (canMove) return c.ok.withValues(alpha: c.dark ? 0.20 : 0.14);
    return switch (t) {
      SlgTerrain.plain => c.dark ? const Color(0xFF191C22) : const Color(0xFFF3F5F8),
      SlgTerrain.forest => c.dark ? const Color(0xFF17241E) : const Color(0xFFE7F2EC),
      SlgTerrain.road => c.dark ? const Color(0xFF23201C) : const Color(0xFFF3ECE2),
      SlgTerrain.mountain => c.dark ? const Color(0xFF26262C) : const Color(0xFFDFDFE6),
      SlgTerrain.fort => tint.withValues(alpha: c.dark ? 0.18 : 0.12),
    };
  }

  /* -------------------- AVG Mystery Radio & Clues Runtime -------------------- */

  Widget _buildAvg(BuildContext context) {
    final c = context.ui;
    final tint = NodeWorkshopPalette.projectTint(p, c);
    final diff = (s.avgRadioMhz - s.avgTargetMhz).abs();
    final signal = (1.0 - (diff / 6.0)).clamp(0.05, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Expanded(
          flex: 5,
          child: NodeVisualStageCanvas(
            project: p,
            bgPath: s.avgTruthUnlocked
                ? 'assets/works/lift.png'
                : 'assets/works/hall.png',
            sprites: [
              GameStageSprite(
                slot: 'rb',
                charId: 'lin',
                speaking: s.avgLocked,
                material: s.avgTruthUnlocked
                    ? 'none'
                    : (s.avgLocked ? 'comms' : 'silhouette'),
              ),
            ],
            artwork: widget.artwork,
            composerHeight: 80,
            overlay: Positioned(
              left: 14,
              right: 14,
              bottom: 12,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xDE111216),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: s.avgTruthUnlocked
                        ? c.ok.withValues(alpha: 0.65)
                        : tint.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  s.avgTruthUnlocked
                      ? '【真相已解开】对讲机里的敲门声是前任管理员录下的延时回声，旧铜匙正好能打开 96 号电梯机房。'
                      : s.avgLocked
                      ? '【频段 ${s.avgRadioMhz.toStringAsFixed(1)} MHz 已锁定】滋啦……「把抽屉里的旧铜匙收好，午夜后千万别直接开门……」'
                      : '【十三楼值班室 · 00:12】对讲机持续传出白噪。转动下方调频旋钮寻找隐藏频道，并搜查值班室暗格。',
                  style: UiText.sans(13, color: Colors.white.withValues(alpha: 0.92), height: 1.5),
                ),
              ),
            ),
          ),
        ),
        NodeSectionCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Row(
                children: [
                  Text(
                    '收音调频旋钮',
                    style: UiText.sans(13, color: c.ink, weight: FontWeight.w600),
                  ),
                  const SizedBox(width: 8),
                  NodeTagPill(
                    label: '${s.avgRadioMhz.toStringAsFixed(1)} MHz',
                    color: s.avgLocked ? c.ok : tint,
                    mono: true,
                  ),
                  const Spacer(),
                  Text(
                    '信号 ${(signal * 100).round()}% · 理智 ${s.avgSanity}',
                    style: UiText.mono(11.5, color: c.muted),
                  ),
                ],
              ),
              UiSlider(
                value: ((s.avgRadioMhz - 88.0) / 20.0).clamp(0.0, 1.0),
                divisions: 200,
                onChanged: (t) => _act(() => s.avgSetFrequency(88.0 + t * 20.0)),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final clue in s.avgClues)
                        NodeTagPill(label: clue, color: tint, mono: true),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      UiBtn(
                        key: const Key('avg-search-drawer'),
                        tone: UiBtnTone.ghost,
                        size: UiBtnSize.small,
                        onTap: () => _act(s.avgSearchDrawer),
                        children: [
                          const UiGlyph(UiGlyphs.search, size: 13),
                          Text(s.avgDrawerSearched ? '已搜查抽屉' : '搜查暗格抽屉'),
                        ],
                      ),
                      UiBtn(
                        key: const Key('avg-deduce'),
                        tone: UiBtnTone.solid,
                        size: UiBtnSize.small,
                        onTap: () => _act(s.avgDeduce),
                        children: const [
                          UiGlyph(UiGlyphs.spark, size: 13),
                          Text('交叉推理'),
                        ],
                      ),
                      UiBtn(
                        tone: UiBtnTone.ghost,
                        size: UiBtnSize.small,
                        onTap: () => _act(s.avgReset),
                        children: const [UiGlyph(UiGlyphs.retry, size: 13)],
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  /* -------------------- TRPG Dice + ActionDeck Runtime -------------------- */

  Widget _buildTrpg(BuildContext context) {
    final c = context.ui;
    final tint = NodeWorkshopPalette.projectTint(p, c);
    final pending = s.trpgBuildPendingCheck();
    final winPct = (s.trpgWinProbability * 100).round();
    final cards = s.trpgCards.where((card) => card.tab == _trpgDeckTab).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        // Stage + Narrative + Resource HUD
        NodeSectionCard(
          padding: const EdgeInsets.all(14),
          borderColor: tint.withValues(alpha: 0.35),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  NodeTagPill(label: '银币 ${s.trpgSilver}', color: tint, mono: true),
                  NodeTagPill(label: '体力 ${s.trpgStamina}', color: c.ok, mono: true),
                  NodeTagPill(label: '声望 ${s.trpgTrust}', color: c.ink, mono: true),
                  NodeTagPill(label: '当前 DC ${s.trpgDc}', color: c.goldInk, mono: true),
                  UiBtn(
                    tone: UiBtnTone.ghost,
                    size: UiBtnSize.small,
                    onTap: () => _act(s.trpgAiGmEvent),
                    children: const [
                      UiGlyph(UiGlyphs.spark, size: 13),
                      Text('AI-GM 商路事件'),
                    ],
                  ),
                  UiBtn(
                    tone: UiBtnTone.ghost,
                    size: UiBtnSize.small,
                    onTap: () => _act(s.trpgReset),
                    children: const [UiGlyph(UiGlyphs.retry, size: 13)],
                  ),
                ],
              ),
              Text(
                s.trpgNarrative,
                style: UiText.sans(13, color: c.ink, height: 1.55),
              ),
            ],
          ),
        ),

        // Horizon-style TextDiceEngine Probability & Roll Strip
        NodeSectionCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Row(
                children: [
                  UiGlyph(UiGlyphs.dice, size: 16, color: tint),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${pending.label} · 1d20 ${pending.modifierSum >= 0 ? "+" : ""}${pending.modifierSum} >= ${pending.dc}',
                      style: UiText.sans(13, color: c.ink, weight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    '预估胜率 $winPct%',
                    style: UiText.mono(12, color: tint, weight: FontWeight.w600),
                  ),
                ],
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  height: 8,
                  child: Row(
                    children: [
                      Flexible(
                        flex: math.max(1, 100 - winPct),
                        child: Container(color: c.control),
                      ),
                      Flexible(
                        flex: math.max(1, winPct),
                        child: Container(color: tint),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                spacing: 8,
                children: [
                  if (s.trpgLastRoll case final r?)
                    Expanded(
                      child: Row(
                        spacing: 8,
                        children: [
                          NodeTagPill(
                            label: _verdictLabel(r.verdict),
                            color: r.verdict.isPass ? c.ok : c.error,
                          ),
                          Expanded(
                            child: Text(
                              '投出 ${r.rawSum} + 修正 ${r.total - r.rawSum} = ${r.total} (DC ${r.dc})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: UiText.mono(11.5, color: c.muted),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Expanded(
                      child: Text(
                        '已装配 ${s.trpgStagedCardIds.length}/3 张手牌加成',
                        style: UiText.sans(12, color: c.muted),
                      ),
                    ),
                  UiBtn(
                    key: const Key('trpg-roll-btn'),
                    tone: UiBtnTone.solid,
                    size: UiBtnSize.small,
                    onTap: () => _act(s.trpgRollCheck),
                    children: const [
                      UiGlyph(UiGlyphs.dice, size: 14),
                      Text('掷出 1d20 检定'),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),

        // Player ActionDeck (Strategy / Skill / Shop)
        Expanded(
          child: NodeSectionCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Row(
                  children: [
                    Text(
                      '玩家交互盒',
                      style: UiText.sans(13, color: c.ink, weight: FontWeight.w600),
                    ),
                    const Spacer(),
                    UiSegmented<String>(
                      values: const ['strategy', 'skill', 'shop'],
                      selected: _trpgDeckTab,
                      labelOf: (v) => switch (v) {
                        'strategy' => '策略手牌',
                        'skill' => '技能',
                        _ => '商店',
                      },
                      onChanged: (v) => setState(() => _trpgDeckTab = v),
                      height: 28,
                    ),
                  ],
                ),
                Expanded(
                  child: ListView.separated(
                    itemCount: cards.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (_, i) {
                      final card = cards[i];
                      final staged = s.trpgStagedCardIds.contains(card.id);
                      return UiPressable(
                        key: ValueKey('trpg-card-${card.id}'),
                        onTap: () => _act(() {
                          if (!card.owned) {
                            s.trpgBuyItem(card.id);
                          } else {
                            s.trpgToggleStageCard(card.id);
                          }
                        }),
                        builder: (_, hover) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: staged
                                ? NodeWorkshopPalette.shellGoldBg(c)
                                : hover
                                ? c.hover
                                : c.panel,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: staged ? c.goldInk : c.line,
                            ),
                          ),
                          child: Row(
                            spacing: 10,
                            children: [
                              if (card.icon.isNotEmpty)
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: Image(
                                    image: AssetImage(card.icon),
                                    width: 32,
                                    height: 32,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) =>
                                        UiGlyph(UiGlyphs.box, color: c.muted),
                                  ),
                                ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 2,
                                  children: [
                                    Text(
                                      card.name,
                                      style: UiText.sans(
                                        12.5,
                                        color: c.ink,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      card.desc,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: UiText.sans(11.5, color: c.muted),
                                    ),
                                  ],
                                ),
                              ),
                              NodeTagPill(
                                label: !card.owned
                                    ? '购买 ${card.buyPrice} 银币'
                                    : (staged ? '已装配 +${card.bonus}' : '+${card.bonus}'),
                                color: !card.owned
                                    ? tint
                                    : (staged ? c.goldInk : c.ok),
                                mono: true,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static String _verdictLabel(TextRollVerdict v) => switch (v) {
    TextRollVerdict.critSuccess => '大成功',
    TextRollVerdict.extremeSuccess => '极难成功',
    TextRollVerdict.hardSuccess => '困难成功',
    TextRollVerdict.success => '检定成功',
    TextRollVerdict.partialSuccess => '部分成功',
    TextRollVerdict.failure => '检定失败',
    TextRollVerdict.critFailure => '大失败',
    TextRollVerdict.raw => '点数结果',
  };
}

/* ==========================================================================
   Dedicated Stage & 4-Bus Soundscape Lab Page (`舞台与声场`)
   ========================================================================== */

class NodeStageLabView extends StatefulWidget {
  const NodeStageLabView({
    super.key,
    required this.project,
    required this.artwork,
    required this.onMutate,
  });

  final GameProject project;
  final ImageProvider Function(String) artwork;
  final VoidCallback onMutate;

  @override
  State<NodeStageLabView> createState() => _NodeStageLabViewState();
}

class _NodeStageLabViewState extends State<NodeStageLabView> {
  int _fxSeq = 1;

  GameNodeEngine get e => widget.project.nodeEngine!;
  GameStageLabState get lab => e.stageLab;

  GameStageSprite? get _activeSprite => lab.slots[lab.activeSlot];

  void _updateLab(VoidCallback fn) {
    setState(fn);
    widget.onMutate();
  }

  void _applyToCurrentLine() {
    final line = e.assets.lineById(e.activeLineId) ??
        e.assets.scriptLines.firstOrNull;
    if (line == null) return;
    _updateLab(() {
      line.bg = lab.bg;
      line.bgTransition = lab.bgTransition;
      line.ambient = lab.ambient;
      line.shader = lab.shader;
      line.sprites
        ..clear()
        ..addAll([for (final sp in lab.slots.values) sp.copy()]);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final active = _activeSprite;

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NodePageHeader(
            title: '舞台与声场实验室',
            subtitle: '直接复用 text_studio 6+1 槽位立绘、6 种轮廓材质、8 类一次性反馈与 4 轨音频总线',
            trailing: [
              if (e.assets.scriptLines.isNotEmpty)
                UiBtn(
                  tone: UiBtnTone.solid,
                  size: UiBtnSize.small,
                  onTap: _applyToCurrentLine,
                  children: const [
                    UiGlyph(UiGlyphs.check, size: 13),
                    Text('应用到当前段落'),
                  ],
                ),
            ],
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (_, box) {
                final wide = box.maxWidth >= 900;
                final stageBox = SizedBox(
                  height: wide ? double.infinity : 300,
                  child: NodeVisualStageCanvas(
                    project: widget.project,
                    bgPath: lab.bg,
                    bgTransition: lab.bgTransition,
                    ambient: lab.ambient,
                    shader: lab.shader,
                    sprites: lab.slots.values.toList(),
                    artwork: widget.artwork,
                    composerHeight: 40,
                    fxSeq: _fxSeq,
                  ),
                );
                final controls = SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      _slotMatrixCard(c),
                      _slotInspectorCard(c, active),
                      _soundscapeCard(c),
                    ],
                  ),
                );
                if (wide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 16,
                    children: [
                      Expanded(flex: 6, child: stageBox),
                      SizedBox(width: 370, child: controls),
                    ],
                  );
                }
                return ListView(
                  children: [
                    stageBox,
                    const SizedBox(height: 14),
                    controls,
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _slotMatrixCard(UiColors c) {
    Widget cell(String slotId, String label, {double height = 42}) {
      final selected = lab.activeSlot == slotId;
      final occupied = lab.slots[slotId];
      final charName = occupied == null
          ? '空槽'
          : (e.assets.charById(occupied.charId)?.name ?? occupied.charId);
      return UiPressable(
        onTap: () => _updateLab(() => lab.activeSlot = slotId),
        builder: (_, hover) => Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: selected
                ? NodeWorkshopPalette.shellGoldBg(c)
                : hover
                ? c.hover
                : c.panel,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected
                  ? c.goldInk
                  : occupied != null
                  ? c.strong
                  : c.line,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: UiText.sans(
                  11,
                  color: selected ? c.goldInk : c.muted,
                  weight: FontWeight.w600,
                ),
              ),
              Text(
                charName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(
                  11,
                  color: occupied != null ? c.ink : c.faint,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return NodeSectionCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            '6+1 空间槽位矩阵',
            style: UiText.sans(13, color: c.ink, weight: FontWeight.w600),
          ),
          Row(
            spacing: 6,
            children: [
              Expanded(
                child: Column(
                  spacing: 6,
                  children: [
                    cell('lt', '左上 lt'),
                    cell('lm', '左中 lm'),
                    cell('lb', '左下 lb'),
                  ],
                ),
              ),
              Expanded(child: cell('center', '中央 center', height: 138)),
              Expanded(
                child: Column(
                  spacing: 6,
                  children: [
                    cell('rt', '右上 rt'),
                    cell('rm', '右中 rm'),
                    cell('rb', '右下 rb'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _slotInspectorCard(UiColors c, GameStageSprite? active) {
    return NodeSectionCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Row(
            children: [
              Text(
                '当前槽位：${lab.activeSlot}',
                style: UiText.sans(13, color: c.ink, weight: FontWeight.w600),
              ),
              const Spacer(),
              if (active != null)
                UiBtn(
                  tone: UiBtnTone.ghost,
                  size: UiBtnSize.small,
                  onTap: () => _updateLab(() => lab.slots.remove(lab.activeSlot)),
                  children: const [UiGlyph(UiGlyphs.trash, size: 12), Text('清槽')],
                ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final ch in e.assets.chars)
                UiBtn(
                  tone: active?.charId == ch.charId
                      ? UiBtnTone.solid
                      : UiBtnTone.ghost,
                  size: UiBtnSize.small,
                  onTap: () => _updateLab(() {
                    lab.slots[lab.activeSlot] = GameStageSprite(
                      slot: lab.activeSlot,
                      charId: ch.charId,
                      speaking: active?.speaking ?? true,
                      flip: active?.flip ?? false,
                      kinematic: active?.kinematic ?? 'none',
                      material: active?.material ?? 'none',
                    );
                  }),
                  children: [Text(ch.name)],
                ),
            ],
          ),
          if (active != null) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                UiBtn(
                  tone: active.speaking ? UiBtnTone.solid : UiBtnTone.ghost,
                  size: UiBtnSize.small,
                  onTap: () => _updateLab(() => active.speaking = !active.speaking),
                  children: const [Text('说话高亮')],
                ),
                UiBtn(
                  tone: active.flip ? UiBtnTone.solid : UiBtnTone.ghost,
                  size: UiBtnSize.small,
                  onTap: () => _updateLab(() => active.flip = !active.flip),
                  children: const [Text('水平镜像')],
                ),
              ],
            ),
            Text('持续轮廓材质（透明 PNG 生效）', style: UiText.sans(11.5, color: c.muted)),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final style in TextStageSpriteStyle.values)
                  UiBtn(
                    tone: active.material == style.wireName
                        ? UiBtnTone.solid
                        : UiBtnTone.ghost,
                    size: UiBtnSize.small,
                    onTap: () => _updateLab(() => active.material = style.wireName),
                    children: [Text(style.labelZh)],
                  ),
              ],
            ),
            Text('一次性瞬发反馈（8 类）', style: UiText.sans(11.5, color: c.muted)),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final fx in TextStageSpriteFx.values)
                  if (fx != TextStageSpriteFx.none)
                    UiBtn(
                      tone: UiBtnTone.ghost,
                      size: UiBtnSize.small,
                      onTap: () => _updateLab(() {
                        active.fx = fx.wireName;
                        _fxSeq++;
                      }),
                      children: [Text(fx.labelZh)],
                    ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _soundscapeCard(UiColors c) {
    const buses = [
      ('music', '音乐轨 BGM'),
      ('ambient', '环境声场'),
      ('sfx', '交互音效 SFX'),
      ('voice', '角色语音 VOX'),
    ];
    return NodeSectionCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            '4 轨声场混音台与 DSP 滤波',
            style: UiText.sans(13, color: c.ink, weight: FontWeight.w600),
          ),
          UiSegmented<String>(
            values: const ['none', 'muffled', 'radio', 'echo'],
            selected: lab.audioFilter,
            expand: true,
            labelOf: (v) => switch (v) {
              'muffled' => '闷音',
              'radio' => '电台',
              'echo' => '回声',
              _ => '自然',
            },
            onChanged: (v) => _updateLab(() => lab.audioFilter = v),
            height: 28,
          ),
          for (final (key, label) in buses)
            Row(
              spacing: 8,
              children: [
                SizedBox(
                  width: 82,
                  child: Text(label, style: UiText.sans(11.5, color: c.muted)),
                ),
                Expanded(
                  child: UiSlider(
                    value: ((lab.busVolumes[key] ?? 75) / 100.0).clamp(0.0, 1.0),
                    divisions: 100,
                    onChanged: (t) =>
                        _updateLab(() => lab.busVolumes[key] = (t * 100).round()),
                  ),
                ),
                SizedBox(
                  width: 34,
                  child: Text(
                    '${lab.busVolumes[key] ?? 75}%',
                    textAlign: TextAlign.right,
                    style: UiText.mono(11, color: c.ink),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
