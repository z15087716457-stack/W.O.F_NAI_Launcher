import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data' show Uint16List;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'channel_backrooms.dart';
import 'channel_contract.dart';
import 'channel_dam.dart';
import 'channel_foundry.dart';
import 'channel_hanging_city.dart';
import 'channel_oneill.dart';
import 'channel_palette.dart';
import 'channel_searail.dart';

part 'channel_after_the_ebb.dart';
part 'channel_eighth_afternoon.dart';
part 'channel_glass_age.dart';
part 'channel_lantern.dart';
part 'channel_north_coast.dart';
part 'channel_ring_sea.dart';
part 'channel_sea_wall.dart';
part 'channel_sleeping_harbor.dart';
part 'channel_tide_bells.dart';

/// 实时着色器世界的后处理管线类型。
enum ChannelShaderPipeline {
  /// 真 PS1 260p 像素 3D（Bayer 1.30 / 14 色阶 / PVM 微光栅 / 光学辉光）
  ps1,

  /// 高清场景（按窗口物理像素渲染，低负载档保留 640p 上限）
  anime,
}

/// 场景着色器的 Uniform 布局分类（与 impellerc 反射槽位 1:1 严格对齐）。
enum ChannelUniformLayout {
  /// uRes(0..1), uTime(2), uMouse(3..4)
  parallax,

  /// Camera (0..7), parallax (8..9), circuits (10..12), seat patch (13..18).
  powerCut,

  /// uRes(0..1), uTime(2), uFlow(3), uMouse(4..5), uScroll(6), uW0(7..10), uW1(11..14), uW2(15..18), uEnergy(19)
  multiWave,

  /// uRes(0..1), uTime(2), uLens(3..6). Single fixed camera.
  fixedLens,

  /// uRes(0..1), uTime(2), uLens(3..6), uAlternate(7)
  dualView,

  /// The dual-view camera with an extra independent foreground offset.
  dualViewParallax,

  /// Dual view and foreground parallax, followed by weather or discharge intensity (10).
  dualViewSurge,

  /// Shared lens, alternate view, bell glow, two boats and an oar pose.
  tideBells,

  /// uRes(0..1), uTime(2), uLens(3..6), uMouse(7..8)
  lensParallax,
}

/// 单个实时着色器世界的参数元数据。
@immutable
class ChannelShaderWorldSpec {
  const ChannelShaderWorldSpec({
    required this.asset,
    required this.pipeline,
    required this.layout,
    required this.crtAmt,
    required this.bloomGain,
    required this.pulseSpeed,
    this.atlas,
    this.glitchKick = 0.0,
    this.heroTime = 4.2,
    this.followsCanvasScroll = true,
    this.framesCanvas = false,
    this.brightenOnPulse = true,
  });

  final String asset;
  final String? atlas;
  final ChannelShaderPipeline pipeline;
  final ChannelUniformLayout layout;
  final double crtAmt;
  final double bloomGain;
  final double pulseSpeed;
  final double glitchKick;
  final double heroTime;
  final bool followsCanvasScroll;

  /// 使用两侧面板之间的可见区域确定取景范围。
  final bool framesCanvas;

  /// 点击仅影响局部时，保持全景的泛光强度不变。
  final bool brightenOnPulse;

  bool get acceptsPulse => pulseSpeed > 0;

  static ChannelShaderWorldSpec? of(ChannelTheme theme) => _specs[theme];

  /// 预烘焙静态缩略图资源路径（设置页与显示弹层零编译瞬时加载）。
  static String thumbnailAsset(ChannelTheme theme) =>
      'assets/channel_thumbs/${theme.name}.webp';

  static const Map<ChannelTheme, ChannelShaderWorldSpec> _specs = {
    ChannelTheme.level0: ChannelShaderWorldSpec(
      asset: 'shaders/channel/level0.frag',
      atlas: 'assets/channel_worlds/level0.webp',
      framesCanvas: true,
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.powerCut,
      crtAmt: 0,
      bloomGain: 0.36,
      pulseSpeed: 1 / ChannelBackrooms.duration,
      heroTime: 0,
      followsCanvasScroll: false,
      brightenOnPulse: false,
    ),
    ChannelTheme.leviathanWall: ChannelShaderWorldSpec(
      asset: 'shaders/channel/leviathan_wall.frag',
      atlas: 'assets/channel_worlds/leviathan_wall.webp',
      framesCanvas: true,
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.parallax,
      crtAmt: 0.0,
      bloomGain: 0.36,
      pulseSpeed: 0.0,
      heroTime: 0.0,
      followsCanvasScroll: false,
    ),
    ChannelTheme.searail: ChannelShaderWorldSpec(
      asset: 'shaders/channel/searail.frag',
      atlas: 'assets/channel_worlds/searail.webp',
      framesCanvas: true,
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.lensParallax,
      crtAmt: 0,
      bloomGain: 0.36,
      pulseSpeed: 0,
      heroTime: 0,
      followsCanvasScroll: false,
    ),
    ChannelTheme.lanterndrift: ChannelShaderWorldSpec(
      asset: 'shaders/channel/lanterndrift.frag',
      atlas: 'assets/channel_worlds/lanterndrift.webp',
      framesCanvas: true,
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.dualViewParallax,
      crtAmt: 0,
      bloomGain: 0.36,
      pulseSpeed: 0.19,
      heroTime: 0,
      followsCanvasScroll: false,
    ),
    ChannelTheme.nuclearWinter: ChannelShaderWorldSpec(
      asset: 'shaders/channel/nuclear_winter.frag',
      atlas: 'assets/channel_worlds/nuclear_winter.webp',
      framesCanvas: true,
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.dualViewSurge,
      crtAmt: 0,
      bloomGain: 0.36,
      pulseSpeed: 1 / 6,
      heroTime: 0,
      followsCanvasScroll: false,
    ),
    ChannelTheme.subterraneanCistern: ChannelShaderWorldSpec(
      asset: 'shaders/channel/subterranean_cistern.frag',
      pipeline: ChannelShaderPipeline.ps1,
      layout: ChannelUniformLayout.multiWave,
      crtAmt: 0.36,
      bloomGain: 0.42,
      pulseSpeed: 0.34,
    ),
    ChannelTheme.brutalistDam: ChannelShaderWorldSpec(
      asset: 'shaders/channel/brutalist_dam.frag',
      atlas: 'assets/channel_worlds/brutalist_dam.webp',
      brightenOnPulse: false,
      framesCanvas: true,
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.dualViewSurge,
      crtAmt: 0,
      bloomGain: 0.36,
      pulseSpeed: 1 / 6,
      heroTime: 0,
      followsCanvasScroll: false,
    ),
    ChannelTheme.oneillColony: ChannelShaderWorldSpec(
      asset: 'shaders/channel/oneill_colony.frag',
      atlas: 'assets/channel_worlds/oneill_colony.webp',
      framesCanvas: true,
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.dualView,
      crtAmt: 0.0,
      bloomGain: 0.36,
      pulseSpeed: 0.0,
      heroTime: 0.0,
      followsCanvasScroll: false,
    ),
    ChannelTheme.glassAge: ChannelShaderWorldSpec(
      asset: 'shaders/channel/glass_age.frag',
      atlas: 'assets/channel_worlds/glass_age.webp',
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.dualView,
      crtAmt: 0,
      bloomGain: 0.24,
      pulseSpeed: 0,
      heroTime: 0,
      followsCanvasScroll: false,
      brightenOnPulse: false,
    ),
    ChannelTheme.seaWall: ChannelShaderWorldSpec(
      asset: 'shaders/channel/sea_wall.frag',
      atlas: 'assets/channel_worlds/sea_wall.webp',
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.dualView,
      crtAmt: 0,
      bloomGain: 0.24,
      pulseSpeed: 0,
      heroTime: 0,
      followsCanvasScroll: false,
      brightenOnPulse: false,
    ),
    ChannelTheme.warmBed: ChannelShaderWorldSpec(
      asset: 'shaders/channel/warm_bed.frag',
      atlas: 'assets/channel_worlds/warm_bed.webp',
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.dualView,
      crtAmt: 0,
      bloomGain: 0,
      pulseSpeed: 0,
      heroTime: 0,
      followsCanvasScroll: false,
      brightenOnPulse: false,
    ),
    ChannelTheme.deepBlue: ChannelShaderWorldSpec(
      asset: 'shaders/channel/deep_blue.frag',
      atlas: 'assets/channel_worlds/deep_blue.webp',
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.fixedLens,
      crtAmt: 0,
      bloomGain: 0.36,
      pulseSpeed: 0,
      heroTime: 0,
      followsCanvasScroll: false,
      brightenOnPulse: false,
    ),
    ChannelTheme.northCoast: ChannelShaderWorldSpec(
      asset: 'shaders/channel/north_coast.frag',
      atlas: 'assets/channel_worlds/north_coast.webp',
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.fixedLens,
      crtAmt: 0,
      bloomGain: 0.36,
      pulseSpeed: 0,
      heroTime: 0,
      followsCanvasScroll: false,
      brightenOnPulse: false,
    ),
    ChannelTheme.ringSea: ChannelShaderWorldSpec(
      asset: 'shaders/channel/ring_sea.frag',
      atlas: 'assets/channel_worlds/ring_sea.webp',
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.fixedLens,
      crtAmt: 0,
      bloomGain: 0.36,
      pulseSpeed: 0,
      heroTime: 0,
      followsCanvasScroll: false,
      brightenOnPulse: false,
    ),
    ChannelTheme.afterTheEbb: ChannelShaderWorldSpec(
      asset: 'shaders/channel/after_the_ebb.frag',
      atlas: 'assets/channel_worlds/after_the_ebb.webp',
      framesCanvas: true,
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.dualView,
      crtAmt: 0,
      bloomGain: 0.36,
      pulseSpeed: 0,
      heroTime: 0,
      followsCanvasScroll: false,
      brightenOnPulse: false,
    ),
    ChannelTheme.eighthAfternoon: ChannelShaderWorldSpec(
      asset: 'shaders/channel/eighth_afternoon.frag',
      atlas: 'assets/channel_worlds/eighth_afternoon.webp',
      framesCanvas: true,
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.dualViewParallax,
      crtAmt: 0,
      bloomGain: 0.36,
      pulseSpeed: 0,
      heroTime: 0,
      followsCanvasScroll: false,
      brightenOnPulse: false,
    ),
    ChannelTheme.sleepingHarbor: ChannelShaderWorldSpec(
      asset: 'shaders/channel/sleeping_harbor.frag',
      atlas: 'assets/channel_worlds/sleeping_harbor.webp',
      framesCanvas: true,
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.dualView,
      crtAmt: 0,
      bloomGain: 0.36,
      pulseSpeed: 0,
      heroTime: 0,
      followsCanvasScroll: false,
      brightenOnPulse: false,
    ),
    ChannelTheme.tideBells: ChannelShaderWorldSpec(
      asset: 'shaders/channel/tide_bells.frag',
      atlas: 'assets/channel_worlds/tide_bells.webp',
      framesCanvas: true,
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.tideBells,
      crtAmt: 0,
      bloomGain: 0.36,
      pulseSpeed: 1 / _TideBells.duration,
      heroTime: 0,
      followsCanvasScroll: false,
      brightenOnPulse: false,
    ),
    ChannelTheme.whiteFoundry: ChannelShaderWorldSpec(
      asset: 'shaders/channel/white_foundry.frag',
      atlas: 'assets/channel_worlds/white_foundry.webp',
      framesCanvas: true,
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.dualView,
      crtAmt: 0,
      bloomGain: 0.36,
      pulseSpeed: 0,
      heroTime: 0,
      followsCanvasScroll: false,
    ),
    ChannelTheme.tidalAtrium: ChannelShaderWorldSpec(
      asset: 'shaders/channel/tidal_atrium.frag',
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.parallax,
      crtAmt: 0.0,
      bloomGain: 0.36,
      pulseSpeed: 0.0,
      heroTime: 0.0,
      followsCanvasScroll: false,
    ),
    ChannelTheme.districtZero: ChannelShaderWorldSpec(
      asset: 'shaders/channel/district_zero.frag',
      atlas: 'assets/channel_worlds/district_zero.webp',
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.parallax,
      crtAmt: 0.0,
      bloomGain: 0.36,
      pulseSpeed: 0.0,
      heroTime: 0.0,
      followsCanvasScroll: false,
    ),
    ChannelTheme.hangingCity: ChannelShaderWorldSpec(
      asset: 'shaders/channel/hanging_city.frag',
      atlas: 'assets/channel_worlds/hanging_city.webp',
      framesCanvas: true,
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.lensParallax,
      crtAmt: 0.0,
      bloomGain: 0.36,
      pulseSpeed: 0.0,
      heroTime: 0.0,
      followsCanvasScroll: false,
    ),
  };
}

// Publish the program and its material together, including during warmup.
class _SceneProgram {
  const _SceneProgram(this.program, this.atlas, this.highDefinition);

  final bool highDefinition;

  final ui.FragmentProgram program;
  final ui.Image? atlas;

  ui.FragmentShader fragmentShader() {
    final shader = program.fragmentShader();
    final image = atlas;
    if (image != null) {
      shader.setImageSampler(0, image, filterQuality: FilterQuality.low);
    }
    return shader;
  }
}

class _WaveSlot {
  double x = 0.0;
  double y = 0.0;
  double age = 1.0;

  double env() {
    if (age >= 1.0) return 0.0;
    final aIn = math.min(1.0, age / 0.14);
    final sIn = aIn * aIn * (3.0 - 2.0 * aIn);
    final aOut = ((age - 0.58) / 0.42).clamp(0.0, 1.0);
    final sOut = 1.0 - aOut * aOut * (3.0 - 2.0 * aOut);
    return sIn * sOut;
  }
}

/// Keeps the exact last scene texture across a paused branch or an unrelated
/// repaint. The post pass still uses the live viewport and appearance.
class ChannelShaderFrameCache {
  Object? _key;
  ui.Image? _image;
  (ChannelTheme, bool)? _view;

  @visibleForTesting
  Size? get frameSize {
    final frame = _image;
    return frame == null
        ? null
        : Size(frame.width.toDouble(), frame.height.toDouble());
  }

  ui.Image imageFor(Object key, ui.Image Function() render) {
    if (_key == key) return _image!;
    final next = render();
    _image?.dispose();
    _image = next;
    _key = key;
    return next;
  }

  void dispose() {
    _image?.dispose();
    _image = null;
    _key = null;
    _view = null;
  }
}

/// 单个实时画布实例的连续交互与平滑阻尼状态（零抽搐 3 槽波纹 + 鼠标云台 + 滚动平移）。
class ChannelShaderInteractionState {
  double mouseX = 0.0;
  double mouseY = 0.0;
  double targetMouseX = 0.0;
  double targetMouseY = 0.0;

  double scrollVal = 0.0;
  double scrollTarget = 0.0;

  double pulseT = 1.0;
  int _chair = 0;
  bool _pulsePending = false;

  static const _waveCount = 3;
  final _waves = List.generate(_waveCount, (_) => _WaveSlot(), growable: false);
  int _lastSpawnMs = 0;

  double energy = 0.0;
  double _energyTarget = 0.0;
  double flow = 4.5;

  Object get _sceneInputs => (
    mouseX,
    mouseY,
    scrollVal,
    pulseT,
    _chair,
    energy,
    flow,
    (_waves[0].x, _waves[0].y, _waves[0].age),
    (_waves[1].x, _waves[1].y, _waves[1].age),
    (_waves[2].x, _waves[2].y, _waves[2].age),
  );

  void resetForScene() {
    pulseT = 1.0;
    _pulsePending = false;
    _chair = 0;
    for (final w in _waves) {
      w.age = 1.0;
    }
    energy = 0.0;
    _energyTarget = 0.0;
  }

  void setMouseTarget(double nx, double ny) {
    targetMouseX = nx.clamp(-1.0, 1.0);
    targetMouseY = ny.clamp(-1.0, 1.0);
  }

  void setScrollTarget(double value, {bool immediate = false}) {
    scrollTarget = value.clamp(-4.0, 4.0);
    if (immediate) scrollVal = scrollTarget;
  }

  void _moveChair() => _chair = (_chair + 1) % ChannelBackrooms.chairCount;

  void ringTideBell() {
    if (pulseT * _TideBells.duration > _TideBells.retrigger) pulseT = 0;
  }

  void cutPower({required bool animate}) {
    if (pulseT < 1) return;
    if (animate) {
      pulseT = 0;
    } else {
      _moveChair();
    }
  }

  void triggerPulse(double nx, double ny, int nowMs) {
    final cx = nx.clamp(-1.0, 1.0);
    final cy = ny.clamp(-1.0, 1.0);
    if (pulseT >= 0.58) {
      pulseT = 0.0;
      _pulsePending = false;
    } else {
      _pulsePending = true;
    }
    _energyTarget = math.min(1.45, _energyTarget + 0.48);
    if (nowMs - _lastSpawnMs >= 180) {
      _lastSpawnMs = nowMs;
      var pick = 0;
      for (var i = 1; i < _waves.length; i++) {
        if (_waves[i].age > _waves[pick].age) pick = i;
      }
      _waves[pick]
        ..x = cx
        ..y = cy
        ..age = 0.0;
    }
  }

  void step(double dt, ChannelShaderWorldSpec spec, {required bool animate}) {
    final clampedDt = dt.clamp(0.0, 0.05);
    mouseX += (targetMouseX - mouseX) * math.min(1.0, clampedDt * 5.5);
    mouseY += (targetMouseY - mouseY) * math.min(1.0, clampedDt * 5.5);
    scrollVal += (scrollTarget - scrollVal) * math.min(1.0, clampedDt * 6.0);

    if (!spec.acceptsPulse || !animate) return;
    final spd = spec.pulseSpeed;
    if (spec.layout == ChannelUniformLayout.tideBells) {
      pulseT = math.min(1.0, pulseT + clampedDt * spd);
      return;
    }
    if (spec.layout == ChannelUniformLayout.powerCut) {
      final previous = pulseT;
      pulseT = math.min(1.0, previous + clampedDt * spd);
      if (previous < ChannelBackrooms.chairChange &&
          pulseT >= ChannelBackrooms.chairChange) {
        _moveChair();
      }
      return;
    }
    energy += (_energyTarget - energy) * math.min(1.0, clampedDt * 5.5);
    _energyTarget *= math.exp(-clampedDt * 1.15);
    flow += clampedDt * (1.0 + energy * 1.15);
    for (final w in _waves) {
      if (w.age < 1.0) w.age = math.min(1.0, w.age + clampedDt * spd);
    }
    if (pulseT < 1.0) {
      pulseT = math.min(
        1.0,
        pulseT + clampedDt * spd * (_pulsePending ? 1.45 : 1.0),
      );
      if (_pulsePending && pulseT >= 0.96) {
        pulseT = 0.0;
        _pulsePending = false;
      }
    }
  }
}

/// 全局实时世界着色器注册表与 GPU 预热器（纯 dart:ui，零状态管理耦合）。
///
/// - 缩略图使用 `assets/channel_thumbs/*.webp` 预烘焙静态图，进入设置页/显示弹层零着色器编译；
/// - 实机只按需加载当前展示的 1 个世界 + 对应后处理管线，并通过异步 16×9 预热完成
///   Windows ANGLE/FXC 编译后再切入实绘，彻底避免首帧冻结或切换卡顿；
/// - 帧渲染使用双通道 GPU 纹理（Pass 1 按画质选择分辨率 → Pass 2 全屏精绘像素/泛光后处理）。
class ChannelShaderEngine extends ChangeNotifier {
  ChannelShaderEngine._(this._highDefinition);

  // Keep the reference counts and pending decodes distinct while two surfaces
  // change quality. Neither tier loads textures until a scene is requested.
  final bool _highDefinition;
  static final instance = ChannelShaderEngine._(true);
  static final _economy = ChannelShaderEngine._(false);
  static ChannelShaderEngine forQuality({required bool highDefinition}) =>
      highDefinition ? instance : _economy;

  /// PS1 3D 甜点参数（用户实机验证 144 fps · 0.0 ms 最舒适档位）。
  static const double defaultVirtH = 260.0;
  static const double defaultDitherAmt = 1.30;
  static const double defaultColorSteps = 14.0;
  // Bound the long side and the pixel count, not the aspect ratio. A native
  // 3840 × 2160 window and a rotated 4K panel both fit the same budget.
  static (int, int) _scenePixels(Size size, double pixelRatio, bool hd) {
    final w = size.width * pixelRatio;
    final h = size.height * pixelRatio;
    final limit = hd
        ? math.min(4096 / math.max(w, h), math.sqrt((4096 * 2160) / (w * h)))
        : math.min(1280 / w, 640 / h);
    final scale = math.min(1.0, limit);
    return (math.max(1, (w * scale).round()), math.max(1, (h * scale).round()));
  }

  static const _postAssets = <ChannelShaderPipeline, String>{
    ChannelShaderPipeline.ps1: 'shaders/channel/post_pixel.frag',
    ChannelShaderPipeline.anime: 'shaders/channel/post_anime.frag',
  };

  static final Map<ChannelShaderPipeline, ui.FragmentProgram> _postPrograms =
      {};
  static final Map<ChannelShaderPipeline, Future<void>> _postLoading = {};
  final Map<ChannelTheme, _SceneProgram> _scenePrograms = {};
  final Map<ChannelTheme, int> _atlasUsers = {};
  final Map<ChannelTheme, Future<void>> _sceneLoading = {};
  final Set<ChannelTheme> _warmedThemes = {};
  final Map<ChannelTheme, Future<void>> _warming = {};
  final Set<ChannelTheme> _failedThemes = {};
  static final Set<ChannelShaderPipeline> _failedPipelines = {};

  // A scene can be visible in multiple backdrops. Keep its decoded atlas
  // until the last one switches away, even if a switch occurs mid-decode.
  void retainAtlas(ChannelTheme theme) {
    _atlasUsers[theme] = (_atlasUsers[theme] ?? 0) + 1;
  }

  Future<void> releaseAtlas(ChannelTheme theme) async {
    final count = _atlasUsers[theme]!;
    if (count > 1) {
      _atlasUsers[theme] = count - 1;
      return;
    }
    _atlasUsers.remove(theme);
    await _sceneLoading[theme];
    await _warming[theme];
    if (_atlasUsers.containsKey(theme)) return;
    _scenePrograms.remove(theme)?.atlas?.dispose();
    _warmedThemes.remove(theme);
  }

  bool isReady(ChannelTheme theme) {
    final spec = ChannelShaderWorldSpec.of(theme);
    if (spec == null) return false;
    return _scenePrograms.containsKey(theme) &&
        _postPrograms.containsKey(spec.pipeline) &&
        _warmedThemes.contains(theme);
  }

  /// 启动预热或按需切换入口：异步加载当前世界着色器并完成一次 16×9 GPU 管线预热。
  Future<void> warmupWorld(ChannelTheme theme) => ensureLoaded(theme);

  /// 异步确保该主题的场景与后处理着色器已加载并完成 GPU 编译预热；就绪后通知监听者重绘。
  Future<void> ensureLoaded(ChannelTheme theme) async {
    final spec = ChannelShaderWorldSpec.of(theme);
    if (spec == null) return;
    if (isReady(theme)) return;
    if (_failedThemes.contains(theme) ||
        _failedPipelines.contains(spec.pipeline)) {
      return;
    }
    await Future.wait([_loadPost(spec.pipeline), _loadScene(theme, spec)]);
    if (!_scenePrograms.containsKey(theme) ||
        !_postPrograms.containsKey(spec.pipeline)) {
      return;
    }
    await _warmGpuPipeline(theme, spec);
    if (isReady(theme)) notifyListeners();
  }

  Future<void> _loadPost(ChannelShaderPipeline pipeline) {
    if (_postPrograms.containsKey(pipeline) ||
        _failedPipelines.contains(pipeline)) {
      return Future.value();
    }
    return _postLoading.putIfAbsent(pipeline, () async {
      try {
        final prog = await ui.FragmentProgram.fromAsset(_postAssets[pipeline]!);
        _postPrograms[pipeline] = prog;
      } catch (e) {
        _failedPipelines.add(pipeline);
        debugPrint('ChannelShaderEngine post load failed ($pipeline): $e');
      } finally {
        _postLoading.remove(pipeline);
      }
    });
  }

  static Future<ui.Image> _decode(String path) async {
    final buffer = await rootBundle.loadBuffer(path);
    final codec = await ui.instantiateImageCodecFromBuffer(buffer);
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  Future<void> _loadScene(ChannelTheme theme, ChannelShaderWorldSpec spec) {
    if (_scenePrograms.containsKey(theme) || _failedThemes.contains(theme)) {
      return Future.value();
    }
    return _sceneLoading.putIfAbsent(theme, () async {
      try {
        final prog = await ui.FragmentProgram.fromAsset(spec.asset);
        final atlas = spec.atlas;
        ui.Image? image;
        var hd = _highDefinition;
        if (atlas != null) {
          if (hd) {
            try {
              image = await _decode(
                'assets/channel_worlds/hd/${atlas.split('/').last}',
              );
            } catch (e) {
              debugPrint('HD atlas unavailable ($theme), using standard: $e');
              hd = false;
            }
          }
          image ??= await _decode(atlas);
        }
        _scenePrograms[theme] = _SceneProgram(prog, image, hd);
      } catch (e) {
        _failedThemes.add(theme);
        debugPrint('ChannelShaderEngine scene load failed ($theme): $e');
      } finally {
        _sceneLoading.remove(theme);
      }
    });
  }

  /// 用极小 16×9 离屏图异步触发 Pass 1 + Pass 2 GPU 着色器编译与缓存。
  ///
  /// `uRes`/`uFboRes` 均为动态 uniform，16×9 编译出的 GPU 管线与全屏实绘完全共用，
  /// 既能把 Windows ANGLE/FXC 编译安全消化在启动载入页或后台异步阶段，又不浪费像素着色时间。
  Future<void> _warmGpuPipeline(
    ChannelTheme theme,
    ChannelShaderWorldSpec spec,
  ) {
    if (_warmedThemes.contains(theme) || _failedThemes.contains(theme)) {
      return Future.value();
    }
    return _warming.putIfAbsent(theme, () async {
      const w = 16;
      const h = 9;
      ui.Picture? p1;
      ui.Picture? p2;
      ui.Image? img1;
      ui.Image? img2;
      try {
        final sceneProg = _scenePrograms[theme];
        final postProg = _postPrograms[spec.pipeline];
        if (sceneProg == null || postProg == null) return;
        final state = ChannelShaderInteractionState()..resetForScene();

        final sceneShader = sceneProg.fragmentShader();
        _bindSceneUniforms(
          sceneShader,
          spec,
          w.toDouble(),
          h.toDouble(),
          spec.heroTime,
          state,
        );
        final r1 = ui.PictureRecorder();
        Canvas(r1).drawRect(
          const Rect.fromLTWH(0, 0, 16, 9),
          Paint()..shader = sceneShader,
        );
        p1 = r1.endRecording();
        img1 = await p1.toImage(w, h);

        final postShader = postProg.fragmentShader();
        postShader.setImageSampler(0, img1);
        _bindPostUniforms(
          postShader,
          spec,
          w.toDouble(),
          h.toDouble(),
          w.toDouble(),
          h.toDouble(),
          spec.heroTime,
          state,
          thumb: true,
        );
        final r2 = ui.PictureRecorder();
        Canvas(r2).drawRect(
          const Rect.fromLTWH(0, 0, 16, 9),
          Paint()..shader = postShader,
        );
        p2 = r2.endRecording();
        img2 = await p2.toImage(w, h);

        _warmedThemes.add(theme);
      } catch (e) {
        _failedThemes.add(theme);
        debugPrint('ChannelShaderEngine GPU warmup failed ($theme): $e');
      } finally {
        img2?.dispose();
        p2?.dispose();
        img1?.dispose();
        p1?.dispose();
        _warming.remove(theme);
      }
    });
  }

  /// 双通道绘制一帧实时世界；若着色器尚未就绪或仍在 GPU 预热则回退到对应渐变底色并触发异步加载。
  bool paintWorld({
    required Canvas canvas,
    required Size size,
    required ChannelTheme theme,
    required double t,
    required ChannelShaderInteractionState state,
    required bool dark,
    required Color base,
    required double level,
    required bool altView,
    bool thumb = false,
    double pixelRatio = 1,
    required void Function(ui.Image fboImage) retainFboImage,
    ChannelShaderFrameCache? frameCache,
    Rect? canvasViewport,
  }) {
    if (size.isEmpty) return false;
    final spec = ChannelShaderWorldSpec.of(theme);
    if (spec == null) return false;

    // Black is the final background color, including in a light UI. Skip both
    // GPU passes while out, without touching the canvas items above this layer.
    final blackout = spec.layout == ChannelUniformLayout.powerCut
        ? ChannelBackrooms.blackout(state.pulseT)
        : 0.0;
    if (blackout >= 1) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = const Color(0xFF000000),
      );
      return true;
    }

    void composite(ui.FragmentProgram postProg, ui.Image fboImage) {
      // ── Pass 2：全屏后处理（真 PS1 像素格 + Bayer 抖动 / 清透光学泛光）──
      final postShader = postProg.fragmentShader();
      postShader.setImageSampler(
        0,
        fboImage,
        filterQuality: spec.atlas == null
            ? FilterQuality.none
            : FilterQuality.low,
      );
      _bindPostUniforms(
        postShader,
        spec,
        size.width,
        size.height,
        fboImage.width.toDouble(),
        fboImage.height.toDouble(),
        t,
        state,
        thumb: thumb,
      );

      canvas.drawRect(Offset.zero & size, Paint()..shader = postShader);

      // ── 浓淡调节柔化膜（浓 = 100% 原汁原味；标准 = 轻柔收敛；淡 = 极简背景氛围）──
      if (!thumb) {
        final veilAlpha = _veilAlphaForLevel(level, dark: dark);
        if (veilAlpha > 0.005) {
          canvas.drawRect(
            Offset.zero & size,
            Paint()..color = base.withValues(alpha: veilAlpha),
          );
        }
      }
      if (blackout > 0) {
        canvas.drawRect(
          Offset.zero & size,
          Paint()..color = const Color(0xFF000000).withValues(alpha: blackout),
        );
      }
    }

    final sceneProg = _scenePrograms[theme];
    final postProg = _postPrograms[spec.pipeline];
    if (sceneProg == null ||
        postProg == null ||
        !_warmedThemes.contains(theme)) {
      unawaited(ensureLoaded(theme));
      // Keep only the last rendered frame while the new atlas decodes.
      // Never show a stale camera or another theme under the new controls.
      final previous = frameCache?._image;
      if (previous != null &&
          postProg != null &&
          frameCache?._view == (theme, altView)) {
        composite(postProg, previous);
        return true;
      }
      _paintFallbackGradient(canvas, size, theme, dark, base, level);
      return false;
    }

    final aspect = size.width / size.height;
    final int fboH;
    final int fboW;
    if (thumb) {
      fboH = spec.pipeline == ChannelShaderPipeline.anime ? 90 : 96;
      fboW = (fboH * aspect).round().clamp(96, 200);
    } else if (spec.pipeline == ChannelShaderPipeline.anime) {
      (fboW, fboH) = _scenePixels(size, pixelRatio, sceneProg.highDefinition);
    } else {
      fboH = defaultVirtH.round();
      fboW = (fboH * aspect).round().clamp(140, 760);
    }

    final visible = spec.framesCanvas
        ? canvasViewport?.intersect(Offset.zero & size)
        : null;
    final stage = visible == null || visible.isEmpty
        ? (left: 0.0, width: 1.0)
        : (left: visible.left / size.width, width: visible.width / size.width);

    // ── Pass 1：离屏渲染场景到 GPU 纹理 ──
    ui.Image renderScene() {
      final sceneShader = sceneProg.fragmentShader();
      final camera = switch (theme) {
        ChannelTheme.lanterndrift => (
          _LanternDrift.lens,
          _LanternDrift(state, stage.width).paint,
        ),
        ChannelTheme.searail => (
          ChannelSearail.lens,
          ChannelSearail.paintGulls,
        ),
        ChannelTheme.oneillColony => (
          ChannelOneill.lens,
          ChannelOneill.paintTraffic,
        ),
        ChannelTheme.hangingCity => (
          ChannelHangingCity.lens,
          ChannelHangingCity.paintRain,
        ),
        ChannelTheme.brutalistDam => (ChannelDam.lens, ChannelDam.paintTraffic),
        ChannelTheme.ringSea => (_RingSea.lens, _RingSea.paint),
        ChannelTheme.northCoast => (_NorthCoast.lens, _NorthCoast.paint),
        ChannelTheme.glassAge => (_GlassAge.lens, _GlassAge.paint),
        ChannelTheme.seaWall => (_SeaWall.lens, _SeaWall.paint),
        ChannelTheme.afterTheEbb => (_AfterTheEbb.lens, _AfterTheEbb.paint),
        ChannelTheme.eighthAfternoon => (
          _EighthAfternoon.lens,
          _EighthAfternoon.paint,
        ),
        ChannelTheme.sleepingHarbor => (
          _SleepingHarbor.lens,
          _SleepingHarbor.paintDrone,
        ),
        ChannelTheme.tideBells => (
          _TideBells.lens,
          _TideBells(state.pulseT * _TideBells.duration).paint,
        ),
        ChannelTheme.whiteFoundry => (
          ChannelFoundry.lens,
          ChannelFoundry.paintTraffic,
        ),
        _ => null,
      };
      final lens = switch (theme) {
        ChannelTheme.nuclearWinter => _winterLens(
          fboW / fboH,
          stage,
          altView,
          state,
        ),
        ChannelTheme.warmBed => _warmBedLens(aspect, altView),
        _ => camera?.$1(aspect, stage, altView, state.mouseX, state.mouseY),
      };
      _bindSceneUniforms(
        sceneShader,
        spec,
        fboW.toDouble(),
        fboH.toDouble(),
        t,
        state,
        stage: stage,
        lens: lens,
        foreground: theme == ChannelTheme.brutalistDam && altView
            ? ChannelDam.deckOffset(
                lens!,
                stage.left,
                state.mouseX,
                state.mouseY,
              )
            : null,
        alternate: altView,
      );
      final recorder = ui.PictureRecorder();
      final target = Canvas(recorder);
      final resolution = Size(fboW.toDouble(), fboH.toDouble());
      target.drawRect(Offset.zero & resolution, Paint()..shader = sceneShader);
      if (camera != null && lens != null) {
        camera.$2(target, resolution, lens, sceneProg.atlas!, t, altView);
      }
      final picture = recorder.endRecording();
      final image = picture.toImageSync(fboW, fboH);
      picture.dispose();
      return image;
    }

    final fboImage = frameCache == null
        ? renderScene()
        : frameCache.imageFor((
            theme,
            sceneProg.highDefinition,
            fboW,
            fboH,
            t,
            state._sceneInputs,
            altView,
            stage,
          ), renderScene);
    if (frameCache == null) retainFboImage(fboImage);

    frameCache?._view = (theme, altView);
    composite(postProg, fboImage);
    return true;
  }

  /// 兜底缩略图绘制（仅画调色板渐变，绝不触发实时着色器编译；界面卡片统一用预烘焙静态图）。
  void paintThumbnail(
    Canvas canvas,
    Size size,
    ChannelTheme theme, {
    required bool dark,
    required Color base,
  }) {
    _paintFallbackGradient(canvas, size, theme, dark, base, 1.36);
  }

  static double _veilAlphaForLevel(double level, {required bool dark}) {
    if (level >= 1.2) return 0.0; // ChannelLevel.strong → 100% 原始鲜明画质
    if (level >= 0.9) return dark ? 0.16 : 0.20; // ChannelLevel.standard
    return dark ? 0.40 : 0.46; // ChannelLevel.soft
  }

  static void _paintFallbackGradient(
    Canvas canvas,
    Size size,
    ChannelTheme theme,
    bool dark,
    Color base,
    double level,
  ) {
    final p = ChannelPalette.of(theme);
    final c0 = p.bgOf(dark);
    final c1 = p.bg2 != null ? (dark ? p.bg2!.$2 : p.bg2!.$1) : c0;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(size.width * 0.4, size.height),
          [c0, c1],
        ),
    );
    final veil = _veilAlphaForLevel(level, dark: dark);
    if (veil > 0.005) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = base.withValues(alpha: veil),
      );
    }
  }

  // The middle 1830 × 1000 is the original frame. Only narrow windows
  // need a shift towards the stalk. Motion stays in the fragment pass.
  static Rect _warmBedLens(double aspect, bool underCrown) {
    final narrow = (1.5 - aspect).clamp(0.0, 1.0);
    return Rect.fromCenter(
      center: Offset(.5 + (underCrown ? -.087 : .073) * narrow, .5),
      width: math.min(1.0, aspect / 3.6),
      height: math.min(1.0, 3.6 / aspect),
    );
  }

  // The snowline and the room share a 2:1 composition with overscan.
  // Keep the sun and cooling towers, or the mug and lamp, in the open bay.
  static Rect _winterLens(
    double aspect,
    ({double left, double width}) stage,
    bool inside,
    ChannelShaderInteractionState state,
  ) {
    final tight = ((1 - stage.width) / .53).clamp(0.0, 1.0);
    final zoom = .976 + .58 * tight;
    // The 16:9 thumbnail still includes the "17" on the stairwell.
    final width = math.min(
      1.32 + .24 * tight,
      math.min(aspect * .778, math.max(.976, aspect * zoom / 2)),
    );
    final height = width * 2 / aspect;
    final visible = width * stage.width;
    final focus = ((.976 - visible) / .426).clamp(0.0, 1.0);
    // In portrait a single landmark reads better than two clipped ones.
    final portrait = ((.51 - visible) / .21).clamp(0.0, 1.0);
    final center = inside
        ? .5 + .17 * focus + .13 * portrait
        : .5 + .01 * focus - .12 * portrait;
    final left = center - (stage.left + stage.width / 2) * width;
    return Rect.fromLTWH(
      (left + .008 * state.mouseX).clamp(-.285, 1.285 - width),
      (1 - height) * .5 + .006 * state.mouseY,
      width,
      height,
    );
  }

  static void _bindSceneUniforms(
    ui.FragmentShader s,
    ChannelShaderWorldSpec spec,
    double w,
    double h,
    double t,
    ChannelShaderInteractionState st, {
    ({double left, double width}) stage = (left: 0, width: 1),
    Rect? lens,
    Offset? foreground,
    bool alternate = false,
  }) {
    switch (spec.layout) {
      case ChannelUniformLayout.parallax:
        s
          ..setFloat(0, w)
          ..setFloat(1, h)
          ..setFloat(2, t)
          ..setFloat(3, st.mouseX)
          ..setFloat(4, st.mouseY);
        if (spec.framesCanvas) {
          s
            ..setFloat(5, stage.left)
            ..setFloat(6, stage.width);
        }
      case ChannelUniformLayout.powerCut:
        ChannelBackrooms.bind(
          s,
          w: w,
          h: h,
          t: t,
          stage: stage,
          atrium: alternate,
          mouseX: st.mouseX,
          mouseY: st.mouseY,
          chair: st._chair,
          progress: st.pulseT,
        );
      case ChannelUniformLayout.multiWave:
        // uRes@0(2f), uTime@2(1f), uFlow@3(1f), uMouse@4(2f), uScroll@6(1f),
        // uW0@7(4f), uW1@11(4f), uW2@15(4f), uEnergy@19(1f)
        final w0 = st._waves[0];
        final w1 = st._waves[1];
        final w2 = st._waves[2];
        s
          ..setFloat(0, w)
          ..setFloat(1, h)
          ..setFloat(2, t)
          ..setFloat(3, st.flow)
          ..setFloat(4, st.mouseX)
          ..setFloat(5, st.mouseY)
          ..setFloat(6, st.scrollVal)
          ..setFloat(7, w0.x)
          ..setFloat(8, w0.y)
          ..setFloat(9, w0.age)
          ..setFloat(10, w0.env())
          ..setFloat(11, w1.x)
          ..setFloat(12, w1.y)
          ..setFloat(13, w1.age)
          ..setFloat(14, w1.env())
          ..setFloat(15, w2.x)
          ..setFloat(16, w2.y)
          ..setFloat(17, w2.age)
          ..setFloat(18, w2.env())
          ..setFloat(19, st.energy);
      case ChannelUniformLayout.fixedLens ||
          ChannelUniformLayout.tideBells ||
          ChannelUniformLayout.dualView ||
          ChannelUniformLayout.dualViewParallax ||
          ChannelUniformLayout.dualViewSurge ||
          ChannelUniformLayout.lensParallax:
        final surge = spec.layout == ChannelUniformLayout.dualViewSurge;
        final crop = lens ?? const Rect.fromLTWH(0, 0, 1, 1);
        s
          ..setFloat(0, w)
          ..setFloat(1, h)
          ..setFloat(2, t)
          ..setFloat(3, crop.center.dx)
          ..setFloat(4, crop.center.dy)
          ..setFloat(5, crop.width)
          ..setFloat(6, crop.height);
        if (spec.layout == ChannelUniformLayout.fixedLens) break;
        if (spec.layout == ChannelUniformLayout.lensParallax) {
          s
            ..setFloat(7, st.mouseX)
            ..setFloat(8, st.mouseY);
        } else {
          s.setFloat(7, alternate ? 1 : 0);
          if (spec.layout == ChannelUniformLayout.tideBells) {
            _TideBells.bind(s, t, st.pulseT);
          }
          if (surge || spec.layout == ChannelUniformLayout.dualViewParallax) {
            s
              ..setFloat(8, foreground?.dx ?? st.mouseX)
              ..setFloat(9, foreground?.dy ?? st.mouseY);
          }
          if (surge) {
            // Both camera angles share one clock. A tap blends
            // into an approaching storm or spillway surge without stacking.
            final wind = (t % 33 - 14) / 2.31;
            final gust = math.sin(st.pulseT * math.pi);
            s.setFloat(10, math.max(math.exp(-wind * wind), gust * gust));
          }
        }
    }
  }

  static void _bindPostUniforms(
    ui.FragmentShader s,
    ChannelShaderWorldSpec spec,
    double outW,
    double outH,
    double fboW,
    double fboH,
    double t,
    ChannelShaderInteractionState st, {
    required bool thumb,
  }) {
    switch (spec.pipeline) {
      case ChannelShaderPipeline.ps1:
        // uRes@0(2f), uFboRes@2(2f), uTime@4(1f), uDitherAmt@5(1f),
        // uColorSteps@6(1f), uCrtAmt@7(1f), uBloomGain@8(1f), uPulse@9(1f), uGlitchKick@10(1f)
        s
          ..setFloat(0, outW)
          ..setFloat(1, outH)
          ..setFloat(2, fboW)
          ..setFloat(3, fboH)
          ..setFloat(4, t)
          ..setFloat(5, thumb ? 0.95 : defaultDitherAmt)
          ..setFloat(6, defaultColorSteps)
          ..setFloat(7, thumb ? spec.crtAmt * 0.45 : spec.crtAmt)
          ..setFloat(8, spec.bloomGain)
          ..setFloat(9, st.pulseT)
          ..setFloat(10, thumb ? 0.0 : spec.glitchKick);
      case ChannelShaderPipeline.anime:
        // uRes@0(2f), uFboRes@2(2f), uEnergy@4(1f)
        s
          ..setFloat(0, outW)
          ..setFloat(1, outH)
          ..setFloat(2, fboW)
          ..setFloat(3, fboH)
          ..setFloat(4, spec.brightenOnPulse ? st.energy : 0.0);
    }
  }
}
