import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'channel_contract.dart';
import 'channel_palette.dart';

/// 实时着色器世界的后处理管线类型。
enum ChannelShaderPipeline {
  /// 真 PS1 260p 像素 3D（Bayer 1.30 / 14 色阶 / PVM 微光栅 / 光学辉光）
  ps1,

  /// 清透原生高分辨率动画（≤ 640p FBO + 三环光学泛光 + 保色相高光滚降）
  anime,

  /// 精绘 260p 鲜明像素 3D（水淹废都：260p 像素格 + 1.12 饱和度 + Bayer + 选择性高光泛光）
  pixelVivid,
}

/// 场景着色器的 Uniform 布局分类（与 impellerc 反射槽位 1:1 严格对齐）。
enum ChannelUniformLayout {
  /// uRes(0..1), uTime(2), uMouse(3..4), uScroll(5), uPulse(6), uPulsePos(7..8)
  legacyPulse,

  /// uRes(0..1), uTime(2), uFlow(3), uMouse(4..5), uScroll(6), uW0(7..10), uW1(11..14), uW2(15..18), uEnergy(19)
  multiWave,

  /// uRes(0..1), uTime(2), uMouse(3..4), uPitch(5), uYaw(6), uFlow(7), uEnergy(8), uW0(9..12), uW1(13..16), uW2(17..20)
  oneill,

  /// uRes(0..1), uTime(2), uFlow(3), uMouse(4..5), uRoam(6), uEnergy(7), uW0(8..11), uW1(12..15), uW2(16..19)
  sunken,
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
    this.glitchKick = 0.0,
    this.heroTime = 4.2,
    this.followsCanvasScroll = true,
  });

  final String asset;
  final ChannelShaderPipeline pipeline;
  final ChannelUniformLayout layout;
  final double crtAmt;
  final double bloomGain;
  final double pulseSpeed;
  final double glitchKick;
  final double heroTime;
  final bool followsCanvasScroll;

  static ChannelShaderWorldSpec? of(ChannelTheme theme) => _specs[theme];

  /// 预烘焙静态缩略图资源路径（设置页与显示弹层零编译瞬时加载）。
  static String thumbnailAsset(ChannelTheme theme) =>
      'assets/channel_thumbs/${theme.name}.webp';

  static const Map<ChannelTheme, ChannelShaderWorldSpec> _specs = {
    ChannelTheme.level0: ChannelShaderWorldSpec(
      asset: 'shaders/channel/level0.frag',
      pipeline: ChannelShaderPipeline.ps1,
      layout: ChannelUniformLayout.legacyPulse,
      crtAmt: 0.52,
      bloomGain: 0.38,
      pulseSpeed: 0.52,
      glitchKick: 0.30,
    ),
    ChannelTheme.fogbound: ChannelShaderWorldSpec(
      asset: 'shaders/channel/fogbound.frag',
      pipeline: ChannelShaderPipeline.ps1,
      layout: ChannelUniformLayout.legacyPulse,
      crtAmt: 0.46,
      bloomGain: 0.52,
      pulseSpeed: 0.42,
      followsCanvasScroll: false,
    ),
    ChannelTheme.conservatory: ChannelShaderWorldSpec(
      asset: 'shaders/channel/conservatory.frag',
      pipeline: ChannelShaderPipeline.ps1,
      layout: ChannelUniformLayout.legacyPulse,
      crtAmt: 0.32,
      bloomGain: 0.46,
      pulseSpeed: 0.42,
    ),
    ChannelTheme.analog0333: ChannelShaderWorldSpec(
      asset: 'shaders/channel/analog0333.frag',
      pipeline: ChannelShaderPipeline.ps1,
      layout: ChannelUniformLayout.legacyPulse,
      crtAmt: 0.78,
      bloomGain: 0.42,
      pulseSpeed: 0.48,
      glitchKick: 0.85,
    ),
    ChannelTheme.eldritchgaze: ChannelShaderWorldSpec(
      asset: 'shaders/channel/eldritchgaze.frag',
      pipeline: ChannelShaderPipeline.ps1,
      layout: ChannelUniformLayout.legacyPulse,
      crtAmt: 0.44,
      bloomGain: 0.50,
      pulseSpeed: 0.45,
    ),
    ChannelTheme.leviathanWall: ChannelShaderWorldSpec(
      asset: 'shaders/channel/leviathan_wall.frag',
      pipeline: ChannelShaderPipeline.ps1,
      layout: ChannelUniformLayout.legacyPulse,
      crtAmt: 0.50,
      bloomGain: 0.42,
      pulseSpeed: 0.34,
      followsCanvasScroll: false,
    ),
    ChannelTheme.searail: ChannelShaderWorldSpec(
      asset: 'shaders/channel/searail.frag',
      pipeline: ChannelShaderPipeline.ps1,
      layout: ChannelUniformLayout.multiWave,
      crtAmt: 0.24,
      bloomGain: 0.32,
      pulseSpeed: 0.34,
    ),
    ChannelTheme.lanterndrift: ChannelShaderWorldSpec(
      asset: 'shaders/channel/lanterndrift.frag',
      pipeline: ChannelShaderPipeline.ps1,
      layout: ChannelUniformLayout.multiWave,
      crtAmt: 0.30,
      bloomGain: 0.50,
      pulseSpeed: 0.32,
    ),
    ChannelTheme.moonmeadow: ChannelShaderWorldSpec(
      asset: 'shaders/channel/moonmeadow.frag',
      pipeline: ChannelShaderPipeline.ps1,
      layout: ChannelUniformLayout.multiWave,
      crtAmt: 0.28,
      bloomGain: 0.24,
      pulseSpeed: 0.36,
    ),
    ChannelTheme.nuclearWinter: ChannelShaderWorldSpec(
      asset: 'shaders/channel/nuclear_winter.frag',
      pipeline: ChannelShaderPipeline.ps1,
      layout: ChannelUniformLayout.multiWave,
      crtAmt: 0.42,
      bloomGain: 0.36,
      pulseSpeed: 0.36,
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
      pipeline: ChannelShaderPipeline.ps1,
      layout: ChannelUniformLayout.multiWave,
      crtAmt: 0.40,
      bloomGain: 0.36,
      pulseSpeed: 0.34,
    ),
    ChannelTheme.oneillColony: ChannelShaderWorldSpec(
      asset: 'shaders/channel/oneill_colony.frag',
      pipeline: ChannelShaderPipeline.anime,
      layout: ChannelUniformLayout.oneill,
      crtAmt: 0.0,
      bloomGain: 0.36,
      pulseSpeed: 0.24,
    ),
    ChannelTheme.sunkenMegacity: ChannelShaderWorldSpec(
      asset: 'shaders/channel/sunken_megacity.frag',
      pipeline: ChannelShaderPipeline.pixelVivid,
      layout: ChannelUniformLayout.sunken,
      crtAmt: 0.38,
      bloomGain: 0.38,
      pulseSpeed: 0.30,
    ),
  };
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
  double pulseX = 0.0;
  double pulseY = 0.0;
  bool _pulsePending = false;
  double _pendingX = 0.0;
  double _pendingY = 0.0;

  final List<_WaveSlot> _waves = [_WaveSlot(), _WaveSlot(), _WaveSlot()];
  int _lastSpawnMs = 0;

  double energy = 0.0;
  double _energyTarget = 0.0;
  double flow = 4.5;

  double oneillPitch = 0.42;
  double oneillYaw = 0.0;
  double sunkenRoam = 1.0;

  Object get _sceneInputs => (
    mouseX,
    mouseY,
    scrollVal,
    pulseT,
    pulseX,
    pulseY,
    energy,
    flow,
    oneillPitch,
    oneillYaw,
    sunkenRoam,
    (_waves[0].x, _waves[0].y, _waves[0].age),
    (_waves[1].x, _waves[1].y, _waves[1].age),
    (_waves[2].x, _waves[2].y, _waves[2].age),
  );

  void resetForScene({required bool altView}) {
    pulseT = 1.0;
    _pulsePending = false;
    pulseX = 0.0;
    pulseY = 0.0;
    for (final w in _waves) {
      w.age = 1.0;
    }
    energy = 0.0;
    _energyTarget = 0.0;
    oneillPitch = altView ? 0.98 : 0.42;
    oneillYaw = altView ? -0.14 : 0.0;
    sunkenRoam = altView ? 0.0 : 1.0;
  }

  void setMouseTarget(double nx, double ny) {
    targetMouseX = nx.clamp(-1.0, 1.0);
    targetMouseY = ny.clamp(-1.0, 1.0);
  }

  void setScrollTarget(double value, {bool immediate = false}) {
    scrollTarget = value.clamp(-4.0, 4.0);
    if (immediate) scrollVal = scrollTarget;
  }

  void triggerPulse(double nx, double ny, int nowMs) {
    final cx = nx.clamp(-1.0, 1.0);
    final cy = ny.clamp(-1.0, 1.0);
    if (pulseT >= 0.58) {
      pulseT = 0.0;
      pulseX = cx;
      pulseY = cy;
      _pulsePending = false;
    } else {
      _pulsePending = true;
      _pendingX = cx;
      _pendingY = cy;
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

  void step(
    double dt,
    ChannelShaderWorldSpec spec, {
    required bool altView,
    required bool animate,
  }) {
    final clampedDt = dt.clamp(0.0, 0.05);
    mouseX += (targetMouseX - mouseX) * math.min(1.0, clampedDt * 5.5);
    mouseY += (targetMouseY - mouseY) * math.min(1.0, clampedDt * 5.5);
    scrollVal += (scrollTarget - scrollVal) * math.min(1.0, clampedDt * 6.0);

    final myUp = -mouseY;
    final bPitch = altView ? 0.98 : 0.42;
    final bYaw = altView ? -0.14 : 0.0;
    final upSpan = altView ? 0.22 : (myUp >= 0 ? 0.54 : 0.18);
    final ySpan = altView ? 0.28 : 0.32;
    final tp = (bPitch + myUp * upSpan).clamp(0.24, 1.20);
    final ty = bYaw + mouseX * ySpan;
    final kCam = 1.0 - math.exp(-clampedDt * 4.2);
    oneillPitch += (tp - oneillPitch) * kCam;
    oneillYaw += (ty - oneillYaw) * kCam;

    final roamTarget = altView ? 0.0 : 1.0;
    sunkenRoam += (roamTarget - sunkenRoam) * math.min(1.0, clampedDt * 2.4);

    if (!animate) return;
    final spd = spec.pulseSpeed;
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
        pulseX = _pendingX;
        pulseY = _pendingY;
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
/// - 帧渲染使用双通道 GPU 纹理（Pass 1 恒定低分辨率 FBO → Pass 2 全屏精绘像素/泛光后处理）。
class ChannelShaderEngine extends ChangeNotifier {
  ChannelShaderEngine._();

  static final ChannelShaderEngine instance = ChannelShaderEngine._();

  /// PS1 / 精绘像素 3D 甜点参数（用户实机验证 144 fps · 0.0 ms 最舒适档位）。
  static const double defaultVirtH = 260.0;
  static const double defaultDitherAmt = 1.30;
  static const double defaultColorSteps = 14.0;
  static const double maxAnimeFboH = 640.0;

  static const _postAssets = <ChannelShaderPipeline, String>{
    ChannelShaderPipeline.ps1: 'shaders/channel/post_pixel.frag',
    ChannelShaderPipeline.anime: 'shaders/channel/post_anime.frag',
    ChannelShaderPipeline.pixelVivid: 'shaders/channel/post_pixel_vivid.frag',
  };

  final Map<ChannelShaderPipeline, ui.FragmentProgram> _postPrograms = {};
  final Map<ChannelShaderPipeline, Future<void>> _postLoading = {};
  final Map<ChannelTheme, ui.FragmentProgram> _scenePrograms = {};
  final Map<ChannelTheme, Future<void>> _sceneLoading = {};
  final Set<ChannelTheme> _warmedThemes = {};
  final Map<ChannelTheme, Future<void>> _warming = {};
  final Set<ChannelTheme> _failedThemes = {};
  final Set<ChannelShaderPipeline> _failedPipelines = {};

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
    await Future.wait([
      _loadPost(spec.pipeline),
      _loadScene(theme, spec.asset),
    ]);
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

  Future<void> _loadScene(ChannelTheme theme, String asset) {
    if (_scenePrograms.containsKey(theme) || _failedThemes.contains(theme)) {
      return Future.value();
    }
    return _sceneLoading.putIfAbsent(theme, () async {
      try {
        final prog = await ui.FragmentProgram.fromAsset(asset);
        _scenePrograms[theme] = prog;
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
        final state = ChannelShaderInteractionState()
          ..resetForScene(altView: false);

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
    required void Function(ui.Image fboImage) retainFboImage,
    ChannelShaderFrameCache? frameCache,
  }) {
    if (size.isEmpty) return false;
    final spec = ChannelShaderWorldSpec.of(theme);
    if (spec == null) return false;

    final sceneProg = _scenePrograms[theme];
    final postProg = _postPrograms[spec.pipeline];
    if (sceneProg == null ||
        postProg == null ||
        !_warmedThemes.contains(theme)) {
      unawaited(ensureLoaded(theme));
      _paintFallbackGradient(canvas, size, theme, dark, base, level);
      return false;
    }

    final aspect = size.width / math.max(1.0, size.height);
    final int fboH;
    final int fboW;
    if (thumb) {
      fboH = spec.pipeline == ChannelShaderPipeline.anime ? 90 : 96;
      fboW = (fboH * aspect).round().clamp(96, 200);
    } else if (spec.pipeline == ChannelShaderPipeline.anime) {
      fboH = size.height.round().clamp(240, maxAnimeFboH.toInt());
      fboW = (fboH * aspect).round().clamp(160, 1280);
    } else {
      fboH = defaultVirtH.round();
      fboW = (fboH * aspect).round().clamp(140, 760);
    }

    // ── Pass 1：离屏渲染恒定低分辨率 3D 场景到 GPU 纹理 ──
    ui.Image renderScene() {
      final sceneShader = sceneProg.fragmentShader();
      _bindSceneUniforms(
        sceneShader,
        spec,
        fboW.toDouble(),
        fboH.toDouble(),
        t,
        state,
      );
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        Rect.fromLTWH(0, 0, fboW.toDouble(), fboH.toDouble()),
        Paint()..shader = sceneShader,
      );
      final picture = recorder.endRecording();
      final image = picture.toImageSync(fboW, fboH);
      picture.dispose();
      return image;
    }

    final fboImage = frameCache == null
        ? renderScene()
        : frameCache.imageFor((
            theme,
            fboW,
            fboH,
            t,
            state._sceneInputs,
          ), renderScene);
    if (frameCache == null) retainFboImage(fboImage);

    // ── Pass 2：全屏后处理（真 PS1 像素格 + Bayer 抖动 / 清透光学泛光 / 精绘像素 3D）──
    final postShader = postProg.fragmentShader();
    postShader.setImageSampler(0, fboImage);
    _bindPostUniforms(
      postShader,
      spec,
      size.width,
      size.height,
      fboW.toDouble(),
      fboH.toDouble(),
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

  static void _bindSceneUniforms(
    ui.FragmentShader s,
    ChannelShaderWorldSpec spec,
    double w,
    double h,
    double t,
    ChannelShaderInteractionState st,
  ) {
    switch (spec.layout) {
      case ChannelUniformLayout.legacyPulse:
        // uRes@0(2f), uTime@2(1f), uMouse@3(2f), uScroll@5(1f), uPulse@6(1f), uPulsePos@7(2f)
        s
          ..setFloat(0, w)
          ..setFloat(1, h)
          ..setFloat(2, t)
          ..setFloat(3, st.mouseX)
          ..setFloat(4, st.mouseY)
          ..setFloat(5, st.scrollVal)
          ..setFloat(6, st.pulseT)
          ..setFloat(7, st.pulseX)
          ..setFloat(8, st.pulseY);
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
      case ChannelUniformLayout.oneill:
        // uRes@0(2f), uTime@2(1f), uMouse@3(2f), uPitch@5(1f), uYaw@6(1f),
        // uFlow@7(1f), uEnergy@8(1f), uW0@9(4f), uW1@13(4f), uW2@17(4f)
        final w0 = st._waves[0];
        final w1 = st._waves[1];
        final w2 = st._waves[2];
        s
          ..setFloat(0, w)
          ..setFloat(1, h)
          ..setFloat(2, t)
          ..setFloat(3, st.mouseX)
          ..setFloat(4, st.mouseY)
          ..setFloat(5, st.oneillPitch)
          ..setFloat(6, st.oneillYaw)
          ..setFloat(7, st.flow)
          ..setFloat(8, st.energy)
          ..setFloat(9, w0.x)
          ..setFloat(10, w0.y)
          ..setFloat(11, w0.age)
          ..setFloat(12, w0.env())
          ..setFloat(13, w1.x)
          ..setFloat(14, w1.y)
          ..setFloat(15, w1.age)
          ..setFloat(16, w1.env())
          ..setFloat(17, w2.x)
          ..setFloat(18, w2.y)
          ..setFloat(19, w2.age)
          ..setFloat(20, w2.env());
      case ChannelUniformLayout.sunken:
        // uRes@0(2f), uTime@2(1f), uFlow@3(1f), uMouse@4(2f), uRoam@6(1f),
        // uEnergy@7(1f), uW0@8(4f), uW1@12(4f), uW2@16(4f)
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
          ..setFloat(6, st.sunkenRoam)
          ..setFloat(7, st.energy)
          ..setFloat(8, w0.x)
          ..setFloat(9, w0.y)
          ..setFloat(10, w0.age)
          ..setFloat(11, w0.env())
          ..setFloat(12, w1.x)
          ..setFloat(13, w1.y)
          ..setFloat(14, w1.age)
          ..setFloat(15, w1.env())
          ..setFloat(16, w2.x)
          ..setFloat(17, w2.y)
          ..setFloat(18, w2.age)
          ..setFloat(19, w2.env());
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
          ..setFloat(4, st.energy);
      case ChannelShaderPipeline.pixelVivid:
        // uRes@0(2f), uFboRes@2(2f), uDitherAmt@4(1f), uColorSteps@5(1f), uCrtAmt@6(1f), uEnergy@7(1f)
        s
          ..setFloat(0, outW)
          ..setFloat(1, outH)
          ..setFloat(2, fboW)
          ..setFloat(3, fboH)
          ..setFloat(4, thumb ? 0.85 : defaultDitherAmt * 0.94)
          ..setFloat(5, math.max(12.0, defaultColorSteps + 1.0))
          ..setFloat(6, thumb ? spec.crtAmt * 0.40 : spec.crtAmt)
          ..setFloat(7, st.energy);
    }
  }
}
