import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../kit/app_visibility_scope.dart';
import '../kit/ui_colors.dart';
import 'channel_contract.dart';
import 'channel_format.dart';
import 'channel_geometry.dart';
import 'channel_scene.dart';
import 'channel_shader_worlds.dart';

/// 标记宿主页面已在最底层挂载贯通全窗口的统一动态通道背景。
///
/// 命中时，中央画布内的 [ChannelBackdrop] 仅绘制前景图片光台与时间刻度，
/// 不再重复绘制或遮挡底层全窗口动态场景。
class ChannelHostBackdropScope extends InheritedWidget {
  const ChannelHostBackdropScope({
    super.key,
    required this.active,
    required super.child,
  });

  final bool active;

  static bool activeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<ChannelHostBackdropScope>()
          ?.active ??
      false;

  @override
  bool updateShouldNotify(ChannelHostBackdropScope oldWidget) =>
      active != oldWidget.active;
}

/// 画在图块**下面**的通道层：实时着色器世界或字符艺术舞台。
///
/// 接线：放在画布引擎世界层（`CanvasWorldViewport`）的下面、铺满视口，传当前相机即可；
/// 本层通过全局只读指针观察提供欢迎页鼠标视差与画布点击互动。
/// 空闲微动以约 30 帧节拍推进，系统“减少动态效果”、设置关掉微动、窗口收起或模式为“关闭”时自动暂停。
class ChannelBackdrop extends StatefulWidget {
  const ChannelBackdrop({super.key, required this.data, this.pass});
  final ChannelViewData data;

  /// 指定固定绘制通道（`scene` 或 `annotations`）；留空时按需自动拆分。
  final ChannelPaintPass? pass;

  @override
  State<ChannelBackdrop> createState() => _ChannelBackdropState();
}

class _ChannelBackdropState extends State<ChannelBackdrop> {
  static const _frameInterval = Duration(milliseconds: 33);
  final _time = ValueNotifier<double>(0);
  final _shaderState = ChannelShaderInteractionState();
  Timer? _timer;
  ValueListenable<bool>? _visibility;
  bool _tickersEnabled = true;
  bool _reduceMotion = false;
  bool _pointerRouteAttached = false;
  bool _engineListening = false;
  int _shaderRevision = 0;
  ChannelTheme? _lastTheme;
  ui.Image? _retainedFboImage;

  Object? _annotationKey;
  List<String?> _labels = const [];
  List<String?> _days = const [];
  Locale? _namesLocale;
  Map<ChannelTheme, String> _names = const {};

  ChannelTheme get _activeTheme =>
      ChannelEnv.of(widget.data.settings).activeTheme;

  bool get _isActiveShaderWorld =>
      widget.pass != ChannelPaintPass.annotations &&
      widget.data.settings.mode != ChannelMode.off &&
      _activeTheme.isShaderWorld;

  bool get _motion {
    if (widget.pass == ChannelPaintPass.annotations) return false;
    final d = widget.data;
    return d.settings.motion &&
        d.settings.mode != ChannelMode.off &&
        !_reduceMotion;
  }

  void _retainFboImage(ui.Image next) {
    final prev = _retainedFboImage;
    _retainedFboImage = next;
    prev?.dispose();
  }

  void _onEngineChanged() {
    if (!mounted || !_isActiveShaderWorld) return;
    setState(() => _shaderRevision++);
  }

  void _syncEngineListener() {
    final need = _isActiveShaderWorld;
    if (need && !_engineListening) {
      ChannelShaderEngine.instance.addListener(_onEngineChanged);
      _engineListening = true;
    } else if (!need && _engineListening) {
      ChannelShaderEngine.instance.removeListener(_onEngineChanged);
      _engineListening = false;
    }
    if (need) {
      unawaited(ChannelShaderEngine.instance.ensureLoaded(_activeTheme));
    }
  }

  void _syncPointerRoute() {
    final need =
        _isActiveShaderWorld &&
        _motion &&
        _tickersEnabled &&
        _visibility?.value != false;
    if (need && !_pointerRouteAttached) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_onGlobalPointer);
      _pointerRouteAttached = true;
    } else if (!need && _pointerRouteAttached) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_onGlobalPointer);
      _pointerRouteAttached = false;
    }
  }

  void _onGlobalPointer(PointerEvent event) {
    if (!mounted || !_isActiveShaderWorld) return;
    final renderObj = context.findRenderObject();
    if (renderObj is! RenderBox || !renderObj.hasSize) return;
    final size = renderObj.size;
    if (size.isEmpty) return;
    final local = renderObj.globalToLocal(event.position);
    if (local.dx < 0 ||
        local.dy < 0 ||
        local.dx > size.width ||
        local.dy > size.height) {
      return;
    }
    final nx = (local.dx / size.width - 0.5) * 2.0;
    final ny = (local.dy / size.height - 0.5) * 2.0;

    if (event is PointerHoverEvent || event is PointerMoveEvent) {
      if (widget.data.mouseParallax) _shaderState.setMouseTarget(nx, ny);
    } else if (event is PointerDownEvent && event.buttons == kPrimaryButton) {
      // 仅当指针落在开放画布区域且当前路由在顶层时触发互动脉冲，避免点击侧栏或弹窗误触
      final routeCurrent = ModalRoute.of(context)?.isCurrent ?? true;
      if (!routeCurrent) return;
      final hitZone = widget.data.interactiveRect;
      if (hitZone != null && !hitZone.contains(local)) return;
      _shaderState.triggerPulse(
        nx,
        ny,
        DateTime.now().millisecondsSinceEpoch,
      );
    }
  }

  void _syncScrollAndScene() {
    final theme = _activeTheme;
    final altView = widget.data.settings.altView;
    if (_lastTheme != theme) {
      _lastTheme = theme;
      _shaderState.resetForScene(altView: altView);
    }
    final spec = ChannelShaderWorldSpec.of(theme);
    if (spec == null) return;

    if (!widget.data.mouseParallax) _shaderState.setMouseTarget(0, 0);
    final followsScroll = spec.followsCanvasScroll;
    final scroll = widget.data.welcome || !followsScroll
        ? 0.0
        : -widget.data.camera.offset.dy / 1400.0;
    _shaderState.setScrollTarget(scroll, immediate: !followsScroll);
  }

  void _sync() {
    _syncScrollAndScene();
    _syncEngineListener();
    _syncPointerRoute();
    if (!_tickersEnabled || _visibility?.value == false || !_motion) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    final base = _time.value;
    _timer ??= Timer.periodic(_frameInterval, (timer) {
      final dt = _frameInterval.inMilliseconds / 1000.0;
      if (_isActiveShaderWorld) {
        final spec = ChannelShaderWorldSpec.of(_activeTheme);
        if (spec != null) {
          _shaderState.step(
            dt,
            spec,
            altView: widget.data.settings.altView,
            animate: true,
          );
        }
      }
      _time.value = base + timer.tick * dt;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visibility = AppVisibilityScope.maybeOf(context);
    if (_visibility != visibility) {
      _visibility?.removeListener(_sync);
      _visibility = visibility;
      visibility?.addListener(_sync);
    }
    _tickersEnabled = TickerMode.valuesOf(context).enabled;
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(ChannelBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    if (_pointerRouteAttached) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_onGlobalPointer);
      _pointerRouteAttached = false;
    }
    if (_engineListening) {
      ChannelShaderEngine.instance.removeListener(_onEngineChanged);
      _engineListening = false;
    }
    _visibility?.removeListener(_sync);
    _timer?.cancel();
    _time.dispose();
    _retainedFboImage?.dispose();
    _retainedFboImage = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final c = context.ui;
    final batches = d.batches;
    final locale = Localizations.localeOf(context);
    final annotationKey = (
      batches,
      d.settings.ruler,
      locale,
      d.now.year,
      d.now.month,
      d.now.day,
    );
    if (_annotationKey != annotationKey) {
      _annotationKey = annotationKey;
      _labels = const [];
      _days = const [];
      if (d.settings.ruler) {
        _labels = [
          for (final (i, b) in batches.indexed)
            ChannelFormat.batch(context, b, newest: i == 0),
        ];
        _days = [
          for (final (i, b) in batches.indexed)
            if (b.time != null &&
                (i == 0 ||
                    batches[i - 1].time == null ||
                    !ChannelFormat.sameDay(batches[i - 1].time!, b.time!)))
              ChannelFormat.day(context, b.time!, d.now)
            else
              null,
        ];
      }
    }
    if (_namesLocale != locale) {
      _namesLocale = locale;
      _names = ChannelFormat.names(context);
    }
    final motion = _motion;
    final fixedPass = widget.pass;
    final split = fixedPass == null && motion && batches.isNotEmpty;
    Widget layer(Key key, ChannelPaintPass pass) => RepaintBoundary(
      child: CustomPaint(
        key: key,
        size: Size.infinite,
        painter: ChannelBackdropPainter(
          data: d,
          colors: c,
          names: _names,
          labels: _labels,
          days: _days,
          motion: motion,
          time: _time,
          pass: pass,
          shaderState: _shaderState,
          shaderRevision: _shaderRevision,
          retainFboImage: _retainFboImage,
        ),
      ),
    );
    final primaryKey = fixedPass == ChannelPaintPass.annotations
        ? const Key('channel-annotations')
        : const Key('channel-backdrop');
    final primaryPass =
        fixedPass ?? (split ? ChannelPaintPass.scene : ChannelPaintPass.all);
    final scene = layer(primaryKey, primaryPass);
    return IgnorePointer(
      child: split
          ? Stack(
              fit: StackFit.expand,
              children: [
                scene,
                layer(
                  const Key('channel-annotations'),
                  ChannelPaintPass.annotations,
                ),
              ],
            )
          : scene,
    );
  }
}

enum ChannelPaintPass { all, scene, annotations }

/// 通道层的画家（也给缩略图、测试直接用）。
class ChannelBackdropPainter extends CustomPainter {
  ChannelBackdropPainter({
    required this.data,
    required this.colors,
    required this.names,
    this.labels = const [],
    this.days = const [],
    this.motion = false,
    required this.time,
    this.pass = ChannelPaintPass.all,
    this.shaderState,
    this.shaderRevision = 0,
    this.retainFboImage,
  }) : env = ChannelEnv.of(data.settings),
       super(
         repaint: motion && pass != ChannelPaintPass.annotations ? time : null,
       );

  final ChannelViewData data;
  final UiColors colors;
  final Map<ChannelTheme, String> names;

  /// 和 [ChannelViewData.batches] 一一对应：左上角标签、上方换日分隔（null = 不画）。
  final List<String?> labels;
  final List<String?> days;
  final bool motion;
  final ValueNotifier<double> time;
  final ChannelEnv env;
  final ChannelPaintPass pass;
  final ChannelShaderInteractionState? shaderState;
  final int shaderRevision;
  final void Function(ui.Image fboImage)? retainFboImage;

  /// 日期分隔线离组顶边的世界距离（组间距 340 的一半）。
  static const dayGap = 170.0;

  @override
  void paint(Canvas canvas, Size size) {
    _paintFrame(canvas, size, data.camera);
  }

  void _paintFrame(Canvas canvas, Size size, ChannelCamera cam) {
    final s = data.settings;
    final spec = ChannelSceneSpec(
      env: env,
      camera: cam,
      dark: colors.dark,
      base: colors.bg,
      level: s.level.factor,
      seed: s.seed,
      names: names,
      t: time.value,
      motion: motion,
      welcome: data.welcome,
      altView: s.altView,
      pinboard: data.pinboard,
      stageCenterX: data.stageCenterX,
      shaderState: shaderState,
      retainFboImage: retainFboImage,
    );
    if (pass != ChannelPaintPass.annotations) {
      paintChannelScene(canvas, size, spec);
    }
  }

  @override
  bool shouldRepaint(ChannelBackdropPainter old) =>
      old.data != data ||
      old.colors != colors ||
      old.motion != motion ||
      old.pass != pass ||
      old.shaderRevision != shaderRevision ||
      !_listEq(old.labels, labels) ||
      !_listEq(old.days, days) ||
      !_mapEq(old.names, names);
}

bool _listEq(List<String?> a, List<String?> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _mapEq(Map<ChannelTheme, String> a, Map<ChannelTheme, String> b) =>
    a.length == b.length && a.keys.every((k) => a[k] == b[k]);
