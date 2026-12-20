import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'channel_ascii_themes.dart';
import 'channel_contract.dart';
import 'channel_geometry.dart';
import 'channel_palette.dart';
import 'channel_shader_worlds.dart';

/// 一帧通道场景的输入（不含图片光台和时间刻度）。
class ChannelSceneSpec {
  const ChannelSceneSpec({
    required this.env,
    required this.camera,
    required this.dark,
    required this.base,
    required this.level,
    required this.seed,
    required this.names,
    this.t = 0,
    this.motion = false,
    this.thumb = false,
    this.welcome = false,
    this.altView = false,
    this.highDefinition = true,
    this.pixelRatio = 1,
    this.pinboard,
    this.stageCenterX,
    this.canvasViewport,
    this.shaderState,
    this.retainFboImage,
    this.frameCache,
  });

  final ChannelEnv env;

  /// 世界相机（同画布引擎）。
  final ChannelCamera camera;
  final bool dark;

  /// 画布原本的底色（无主题处）。
  final Color base;
  final double level;
  final int seed;

  /// 主题名。
  final Map<ChannelTheme, String> names;
  final double t;
  final bool motion;

  /// 设置卡片缩略图：直接以标志性构图渲染完整主题。
  final bool thumb;

  /// 空画布欢迎态。
  final bool welcome;

  /// 当前场景采用第二视角。
  final bool altView;
  final bool highDefinition;
  final double pixelRatio;
  final Rect? pinboard;

  /// 全窗口模式下的主舞台水平中心（通常为中央画布中轴）。
  final double? stageCenterX;

  /// 两侧面板之间不受遮挡的画布区域，使用窗口局部坐标。
  final Rect? canvasViewport;

  /// GPU 实时世界连续交互状态（留空时使用默认静止英雄姿态）。
  final ChannelShaderInteractionState? shaderState;

  /// 帧级 FBO 图像延迟释放回调（避免活跃纹理被过早销毁或泄露）。
  final void Function(ui.Image fboImage)? retainFboImage;
  final ChannelShaderFrameCache? frameCache;

  double get decorScale => camera.scale * ChannelGeo.decorScale;

  Color tint(double decorY) =>
      ChannelPalette.tint(env, decorY, base, dark, level);
}

/// 英雄初始相位（秒）：让静止帧与首帧默认处于最具美感的构图姿态。
const double _heroBaseTime = 3.4;

/// 绘制实时着色器世界或字符艺术主题。“关闭”时什么都不画（下面是生图页原来的底纹）。
void paintChannelScene(Canvas canvas, Size size, ChannelSceneSpec o) {
  if (o.env.off || size.isEmpty) return;

  final theme = o.env.activeTheme;

  // 1. 缩略图模式：实时世界走缓存真实着色器图，字符艺术直接绘制标志性全景
  if (o.thumb) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    if (theme.isShaderWorld) {
      ChannelShaderEngine.instance.paintThumbnail(
        canvas,
        size,
        theme,
        dark: o.dark,
        base: o.base,
      );
    } else {
      paintAsciiTheme(
        theme,
        ChannelAsciiFrame(
          canvas: canvas,
          size: size,
          dark: o.dark,
          level: o.level,
          t: _heroBaseTime + o.t,
          scrollX: 0,
          scrollY: 0,
          seed: o.seed,
          zoneAlpha: 1.0,
          corridorCenterX: size.width * 0.5,
          corridorHalfW: 0,
          hasCorridor: false,
          pinboardScreen: null,
          stageCenterX: size.width * 0.5,
          thumb: true,
        ),
      );
    }
    canvas.restore();
    return;
  }

  // 2. 实时着色器世界（13 景）：恒定 O(1) GPU 双通道渲染，不随生图张数膨胀
  if (theme.isShaderWorld) {
    final spec = ChannelShaderWorldSpec.of(theme);
    final heroBase = spec?.heroTime ?? 4.2;
    final state = o.shaderState ?? ChannelShaderInteractionState();
    ui.Image? transientFbo;
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    ChannelShaderEngine.forQuality(highDefinition: o.highDefinition).paintWorld(
      canvas: canvas,
      size: size,
      theme: theme,
      t: heroBase + o.t,
      state: state,
      dark: o.dark,
      base: o.base,
      level: o.level,
      altView: o.altView,
      pixelRatio: o.pixelRatio,
      retainFboImage: o.retainFboImage ?? (img) => transientFbo = img,
      frameCache: o.frameCache,
      canvasViewport: o.canvasViewport,
    );
    canvas.restore();
    transientFbo?.dispose();
    return;
  }

  // 3. 字符艺术主题（5 景）：保留既有高精细度 1:1 字形图集渲染（随机与固定均锁定单景贯穿会话）
  const k = ChannelGeo.decorScale;
  final view = o.camera.visibleWorldRect(size);
  final vy0 = view.top / k;
  final vy1 = view.bottom / k;
  final det = ChannelGeo.detail(o.camera.scale);

  canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, size.height),
        [for (var i = 0; i <= 16; i++) o.tint(lerpD(vy0, vy1, i / 16))],
        [for (var i = 0; i <= 16; i++) i / 16],
      ),
  );

  // 空画布 welcome 态与最新首图焦点态（世界 y≈608）归零为视差基点，避免初始构图偏上裁切
  final scrollY = o.welcome ? 0.0 : view.center.dy - 608.0;
  final scrollX = o.welcome ? 0.0 : view.center.dx;
  final corridorCenterX = o.camera.worldToScreen(Offset.zero).dx;
  final corridorHalfW = 416.0 * o.camera.scale;
  final stageCenterX = o.stageCenterX ?? size.width * 0.5;
  final pinScreen = o.pinboard == null
      ? null
      : Rect.fromPoints(
          o.camera.worldToScreen(o.pinboard!.topLeft),
          o.camera.worldToScreen(o.pinboard!.bottomRight),
        ).inflate(28.0);

  if (det > 0) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    paintAsciiTheme(
      theme,
      ChannelAsciiFrame(
        canvas: canvas,
        size: size,
        dark: o.dark,
        level: o.level,
        t: _heroBaseTime + o.t,
        scrollX: scrollX,
        scrollY: scrollY,
        seed: o.seed,
        zoneAlpha: det,
        corridorCenterX: corridorCenterX,
        corridorHalfW: corridorHalfW,
        hasCorridor: false,
        pinboardScreen: pinScreen,
        stageCenterX: stageCenterX,
        thumb: false,
      ),
    );
    canvas.restore();
  }
}
