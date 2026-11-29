import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_contract.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_geometry.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_layer.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_scene.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_settings.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_shader_worlds.dart';

Future<ui.Image> _renderWorldOffscreen(
  ChannelTheme theme,
  Size size, {
  bool altView = false,
}) async {
  await ChannelShaderEngine.instance.ensureLoaded(theme);
  expect(
    ChannelShaderEngine.instance.isReady(theme),
    isTrue,
    reason: 'Shader should compile and load for ${theme.name}',
  );
  final state = ChannelShaderInteractionState()
    ..resetForScene(altView: altView);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  ui.Image? retained;
  paintChannelScene(
    canvas,
    size,
    ChannelSceneSpec(
      env: ChannelEnv.single(theme),
      camera: const ChannelCamera(offset: Offset.zero, scale: 1.0),
      dark: true,
      base: const Color(0xFF0A0D12),
      level: ChannelLevel.strong.factor,
      seed: 7,
      names: const {},
      t: 0,
      altView: altView,
      shaderState: state,
      retainFboImage: (img) => retained = img,
    ),
  );
  final pic = recorder.endRecording();
  final out = pic.toImageSync(size.width.round(), size.height.round());
  pic.dispose();
  retained?.dispose();
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('paused shader frame is reused until scene inputs change', (
    t,
  ) async {
    final cache = ChannelShaderFrameCache();
    addTearDown(cache.dispose);
    var renders = 0;
    ui.Image render() {
      renders++;
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawPaint(Paint()..color = const Color(0xff717171));
      final picture = recorder.endRecording();
      final result = picture.toImageSync(8, 8);
      picture.dispose();
      return result;
    }

    final first = cache.imageFor((640, 0.25), render);
    expect(cache.imageFor((640, 0.25), render), same(first));
    expect(renders, 1);
    expect(cache.imageFor((640, 0.283), render), isNot(same(first)));
    expect(renders, 2);
  });

  testWidgets(
    'ChannelThemePreview renders all 14 worlds via static assets with zero shader compile',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Wrap(
              children: [
                for (final theme in ChannelSettings.shaderWorlds)
                  SizedBox(
                    width: 96,
                    height: 54,
                    child: ChannelThemePreview(
                      theme: theme,
                      seed: 7,
                      dark: true,
                      base: const Color(0xFF0A0D12),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      await t.pump();
      expect(
        find.byType(Image),
        findsNWidgets(ChannelSettings.shaderWorlds.length),
      );
      for (final theme in ChannelSettings.shaderWorlds) {
        expect(
          ChannelShaderEngine.instance.isReady(theme),
          isFalse,
          reason:
              'Rendering ChannelThemePreview must never compile ${theme.name}',
        );
      }
    },
  );

  test(
    'all 14 pre-baked static thumbnails decode cleanly without loading shaders',
    () async {
      for (final theme in ChannelSettings.shaderWorlds) {
        final asset = ChannelShaderWorldSpec.thumbnailAsset(theme);
        final data = await rootBundle.load(asset);
        expect(
          data.lengthInBytes,
          greaterThan(1024),
          reason: 'Static thumbnail missing or too small: $asset',
        );
        final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
        final frame = await codec.getNextFrame();
        expect(frame.image.width, 320);
        expect(frame.image.height, 180);
        frame.image.dispose();
        codec.dispose();
      }
      // Opening static preview cards must never load or compile any shaders!
      for (final theme in ChannelSettings.shaderWorlds) {
        expect(
          ChannelShaderEngine.instance.isReady(theme),
          isFalse,
          reason:
              'Thumbnail verification must not trigger shader load for ${theme.name}',
        );
      }
    },
  );

  test('warmupWorld loads and warms only the single requested world', () async {
    await ChannelShaderEngine.instance.warmupWorld(ChannelTheme.level0);
    expect(ChannelShaderEngine.instance.isReady(ChannelTheme.level0), isTrue);
    expect(
      ChannelShaderEngine.instance.isReady(ChannelTheme.sunkenMegacity),
      isFalse,
    );
  });

  test(
    'all 14 GPU shader worlds load, bind uniforms, and render non-flat frames',
    () async {
      final captureDir = Platform.environment['CAPTURE_SHADER_VERIFY'];
      if (captureDir != null && captureDir.isNotEmpty) {
        await Directory(captureDir).create(recursive: true);
      }

      for (final theme in ChannelSettings.shaderWorlds) {
        final img = await _renderWorldOffscreen(theme, const Size(480, 270));
        final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        expect(bd, isNotNull, reason: 'rgba bytes missing for ${theme.name}');
        final bytes = bd!.buffer.asUint8List();
        expect(bytes.length, 480 * 270 * 4);

        // Verify frame has real visual variance (not flat solid black/fallback)
        var minR = 255, maxR = 0, minG = 255, maxG = 0, minB = 255, maxB = 0;
        for (var i = 0; i < bytes.length; i += 64) {
          final r = bytes[i];
          final g = bytes[i + 1];
          final b = bytes[i + 2];
          if (r < minR) minR = r;
          if (r > maxR) maxR = r;
          if (g < minG) minG = g;
          if (g > maxG) maxG = g;
          if (b < minB) minB = b;
          if (b > maxB) maxB = b;
        }
        final spread = (maxR - minR) + (maxG - minG) + (maxB - minB);
        expect(
          spread,
          greaterThan(60),
          reason:
              'Shader output for ${theme.name} looks unexpectedly flat (spread=$spread)',
        );

        if (captureDir != null && captureDir.isNotEmpty) {
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          if (png != null) {
            await File(
              '$captureDir/${theme.name}.png',
            ).writeAsBytes(png.buffer.asUint8List());
          }
        }
        img.dispose();
      }
    },
  );

  testWidgets(
    'shifted ChannelBackdrop renders shader right-side-up under DPR and left offset',
    (t) async {
      final captureDir = Platform.environment['CAPTURE_SHADER_VERIFY'];
      t.view.devicePixelRatio = 1.5;
      t.view.physicalSize = const Size(900, 540);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      await t.runAsync(() async {
        await ChannelShaderEngine.instance.ensureLoaded(
          ChannelTheme.oneillColony,
        );
        await ChannelShaderEngine.instance.ensureLoaded(
          ChannelTheme.sunkenMegacity,
        );
      });

      final key = GlobalKey();
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Row(
              children: [
                // Simulate the 56px navigation rail on the left of GenerationPage
                const SizedBox(width: 56, height: double.infinity),
                Expanded(
                  child: RepaintBoundary(
                    key: key,
                    child: ChannelBackdrop(
                      data: ChannelViewData(
                        settings: const ChannelSettings(
                          mode: ChannelMode.fixed,
                          fixed: ChannelTheme.oneillColony,
                          motion: false,
                        ),
                        camera: const ChannelCamera(
                          offset: Offset.zero,
                          scale: 1.0,
                        ),
                        now: DateTime(2026, 11, 27),
                        welcome: true,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await t.pump();
      expect(t.takeException(), isNull);

      if (captureDir != null && captureDir.isNotEmpty) {
        await t.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await boundary.toImage(pixelRatio: 1.0);
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          if (png != null) {
            await Directory(captureDir).create(recursive: true);
            await File(
              '$captureDir/shifted_oneill_dpr15.png',
            ).writeAsBytes(png.buffer.asUint8List());
          }
          img.dispose();
        });
      }
    },
  );

  Future<void> pumpBackdrop(
    WidgetTester tester, {
    required ChannelTheme theme,
    bool welcome = false,
    double offsetY = 0,
  }) => tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SizedBox(
          width: 360,
          height: 216,
          child: ChannelBackdrop(
            data: ChannelViewData(
              settings: ChannelSettings(mode: ChannelMode.fixed, fixed: theme),
              camera: ChannelCamera(offset: Offset(0, offsetY), scale: 1),
              now: DateTime(2026, 11, 28),
              welcome: welcome,
            ),
          ),
        ),
      ),
    ),
  );

  ChannelBackdropPainter backdropPainter(WidgetTester tester) =>
      tester
              .widget<CustomPaint>(find.byKey(const Key('channel-backdrop')))
              .painter!
          as ChannelBackdropPainter;

  testWidgets('mouse parallax returns to neutral as the welcome logo leaves', (
    tester,
  ) async {
    const theme = ChannelTheme.level0;
    await pumpBackdrop(tester, theme: theme, welcome: true);
    final state = backdropPainter(tester).shaderState!;
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(180, 108));
    await mouse.moveTo(const Offset(300, 48));
    await tester.pump(const Duration(milliseconds: 198));
    final before = state.mouseX;
    expect(before, greaterThan(0.3));
    expect(state.mouseY, lessThan(-0.2));

    await pumpBackdrop(tester, theme: theme);
    await mouse.moveTo(const Offset(80, 160));
    expect(state.targetMouseX, 0);
    expect(state.targetMouseY, 0);
    await tester.pump(const Duration(milliseconds: 99));
    expect(state.mouseX, allOf(greaterThan(0), lessThan(before)));
    await tester.pump(const Duration(seconds: 2));
    expect(state.mouseX, closeTo(0, 0.001));
    expect(state.mouseY, closeTo(0, 0.001));

    await mouse.down(const Offset(180, 108));
    expect(state.pulseT, 0);
    await mouse.up();
    await pumpBackdrop(tester, theme: theme, welcome: true);
    await mouse.moveTo(const Offset(60, 176));
    await tester.pump(const Duration(milliseconds: 198));
    expect(state.mouseX, lessThan(-0.3));
    expect(state.mouseY, greaterThan(0.2));
    await mouse.removePointer();
  });

  testWidgets('stationary worlds ignore canvas travel and keep animating', (
    tester,
  ) async {
    for (final theme in [ChannelTheme.leviathanWall, ChannelTheme.fogbound]) {
      await pumpBackdrop(tester, theme: ChannelTheme.level0, offsetY: 4200);
      await tester.pump(const Duration(milliseconds: 198));
      final state = backdropPainter(tester).shaderState!;
      expect(state.scrollTarget, -3);
      expect(state.scrollVal, lessThan(-1));

      await pumpBackdrop(tester, theme: theme, offsetY: 4200);
      expect(state.scrollTarget, 0);
      expect(state.scrollVal, 0);
      final before = backdropPainter(tester).time.value;
      await pumpBackdrop(tester, theme: theme, offsetY: -4200);
      await tester.pump(const Duration(milliseconds: 198));
      expect(state.scrollTarget, 0);
      expect(state.scrollVal, 0);
      expect(backdropPainter(tester).time.value, greaterThan(before));
    }
  });

  test(
    'interaction state steps smoothly and 3-slot waves throttle cleanly',
    () {
      final st = ChannelShaderInteractionState()..resetForScene(altView: false);
      final spec = ChannelShaderWorldSpec.of(ChannelTheme.sunkenMegacity)!;
      st.setMouseTarget(0.8, -0.5);
      st.triggerPulse(0.2, -0.3, 1000);
      st.triggerPulse(
        -0.2,
        0.4,
        1050,
      ); // within 180ms throttle → energy lifts, wave throttled
      st.triggerPulse(0.5, 0.1, 1300); // outside 180ms → spawns 2nd slot
      for (var i = 0; i < 15; i++) {
        st.step(0.033, spec, altView: false, animate: true);
      }
      expect(st.mouseX, greaterThan(0.5));
      expect(st.mouseY, lessThan(-0.3));
      expect(st.energy, greaterThan(0.1));
      expect(st.flow, greaterThan(4.9));
      expect(st.sunkenRoam, closeTo(1.0, 0.01));

      // Toggle to Hover Lock
      for (var i = 0; i < 40; i++) {
        st.step(0.033, spec, altView: true, animate: true);
      }
      expect(st.sunkenRoam, lessThan(0.1));
    },
  );
}
