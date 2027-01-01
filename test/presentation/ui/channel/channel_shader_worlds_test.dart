import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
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
import 'package:nai_launcher/presentation/ui/kit/app_visibility_scope.dart';

Future<ui.Image> _renderWorldOffscreen(
  ChannelTheme theme,
  Size size, {
  bool altView = false,
  bool dark = true,
  ChannelLevel level = ChannelLevel.strong,
  ChannelShaderInteractionState? interaction,
  double time = 0,
  Rect? canvasViewport,
  ChannelShaderFrameCache? frameCache,
}) async {
  await ChannelShaderEngine.instance.ensureLoaded(theme);
  expect(
    ChannelShaderEngine.instance.isReady(theme),
    isTrue,
    reason: 'Shader should compile and load for ${theme.name}',
  );
  final state = interaction ?? ChannelShaderInteractionState();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  ui.Image? retained;
  paintChannelScene(
    canvas,
    size,
    ChannelSceneSpec(
      env: ChannelEnv.single(theme),
      camera: const ChannelCamera(offset: Offset.zero, scale: 1.0),
      dark: dark,
      base: dark ? const Color(0xFF0A0D12) : const Color(0xFFFFFFFF),
      level: level.factor,
      seed: 7,
      names: const {},
      t: time,
      altView: altView,
      shaderState: state,
      canvasViewport: canvasViewport,
      frameCache: frameCache,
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
    'ChannelThemePreview renders all 22 worlds via static assets with zero shader compile',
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
    'all 22 pre-baked static thumbnails decode cleanly without loading shaders',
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
      ChannelShaderEngine.instance.isReady(ChannelTheme.tidalAtrium),
      isFalse,
    );
  });

  for (final theme in [
    ChannelTheme.ringSea,
    ChannelTheme.northCoast,
    ChannelTheme.deepBlue,
  ]) {
    test(
      '${theme.name} keeps a fixed lens, expands sideways and animates',
      () async {
        final spec = ChannelShaderWorldSpec.of(theme)!;
        expect(theme.hasAltView, isFalse);
        expect(spec.acceptsPulse, isFalse);
        expect(spec.followsCanvasScroll, isFalse);
        Future<List<int>> frame(
          int width,
          double time, {
          bool moved = false,
        }) async {
          final image = await _renderWorldOffscreen(
            theme,
            Size(width.toDouble(), 360),
            interaction: ChannelShaderInteractionState()
              ..mouseX = moved ? 1 : 0
              ..mouseY = moved ? -1 : 0,
            canvasViewport: moved
                ? Rect.fromLTWH(120, 0, width - 185, 360)
                : null,
            time: time,
          );
          final bytes = (await image.toByteData())!.buffer.asUint8List();
          image.dispose();
          return bytes;
        }

        final normal = await frame(640, 0);
        final pointer = await frame(640, 0, moved: true);
        expect(listEquals(normal, pointer), isTrue);
        for (final width in [860, 1280]) {
          final wide = await frame(width, 0);
          var delta = 0;
          var samples = 0;
          for (var y = 10; y < 350; y += 3) {
            for (var x = 20; x < 620; x += 3) {
              final a = (y * 640 + x) * 4;
              final b = (y * width + (width - 640) ~/ 2 + x) * 4;
              delta += (normal[a + 1] - wide[b + 1]).abs();
              samples++;
            }
          }
          expect(
            delta / samples,
            lessThan(3),
            reason: 'same central view at width $width',
          );
        }
        final later = await frame(640, 3);
        int changes(int left, int top, int right, int bottom) {
          var moving = 0;
          for (var y = top; y < bottom; y++) {
            for (var x = left; x < right; x++) {
              final i = 4 * (640 * y + x);
              if ((normal[i + 1] - later[i + 1]).abs() > 9) moving++;
            }
          }
          return moving;
        }

        if (theme == ChannelTheme.ringSea) {
          expect(
            changes(170, 235, 410, 350),
            greaterThan(1200),
            reason: 'moving waves on the beach',
          );
        } else if (theme == ChannelTheme.deepBlue) {
          expect(
            changes(232, 119, 338, 153),
            greaterThan(70),
            reason: 'empty trains crossing the flooded street',
          );
          expect(
            changes(166, 8, 221, 74),
            greaterThan(30),
            reason: 'sluice gates',
          );
          expect(
            changes(324, 154, 371, 222),
            greaterThan(12),
            reason: 'maintenance launch and its wake',
          );
        } else {
          expect(
            changes(98, 289, 387, 340),
            greaterThan(16),
            reason: 'trains on the foreground viaduct',
          );
          expect(
            changes(0, 0, 120, 85),
            greaterThan(60),
            reason: 'cloud drifting over the coast',
          );
          expect(
            changes(409, 145, 562, 269),
            greaterThan(6),
            reason: 'canal traffic and water',
          );
        }
      },
    );
  }

  test(
    'Warm Bed keeps both cameras on one 18-second pulse, with a delayed surface wave',
    () async {
      const theme = ChannelTheme.warmBed;
      final spec = ChannelShaderWorldSpec.of(theme)!;
      expect(theme.hasAltView, isTrue);
      expect(spec.acceptsPulse, isFalse);
      expect(spec.followsCanvasScroll, isFalse);
      final cache = ChannelShaderFrameCache();
      addTearDown(cache.dispose);
      Future<List<int>> frame(
        double time, {
        bool close = false,
        bool moved = false,
      }) async {
        final image = await _renderWorldOffscreen(
          theme,
          const Size(1000, 500),
          interaction: ChannelShaderInteractionState()
            ..mouseX = moved ? 1 : 0
            ..mouseY = moved ? -1 : 0,
          altView: close,
          time: time,
          frameCache: cache,
        );
        final bytes = (await image.toByteData())!.buffer.asUint8List();
        image.dispose();
        return bytes;
      }

      int changed(List<int> a, List<int> b, Rect area) {
        var count = 0;
        for (var y = area.top.toInt(); y < area.bottom; y++) {
          for (var x = area.left.toInt(); x < area.right; x++) {
            final k = (y * 1000 + x) * 4;
            if ((a[k] - b[k]).abs() > 12 || (a[k + 1] - b[k + 1]).abs() > 12) {
              count++;
            }
          }
        }
        return count;
      }

      final start = await frame(0);
      final bloom = await frame(5.1);
      final near = await frame(5.1, close: true);
      expect(listEquals(bloom, near), isFalse);
      expect(listEquals(bloom, await frame(5.1, moved: true)), isTrue);
      expect(
        changed(start, bloom, const Rect.fromLTRB(440, 85, 847, 170)),
        greaterThan(900),
      );
      expect(
        changed(
          near,
          await frame(0, close: true),
          const Rect.fromLTRB(160, 10, 610, 184),
        ),
        greaterThan(950),
      );
      // The wave reaches the foreground of the distant view after the crown opens.
      const plain = Rect.fromLTRB(160, 409, 800, 480);
      final wave = await frame(14.1);
      expect(
        changed(start, wave, plain),
        greaterThan(changed(start, bloom, plain)),
      );
      expect(
        changed(start, await frame(18), const Rect.fromLTWH(0, 0, 1000, 500)),
        lessThan(10),
      );
    },
  );

  test(
    'Below Sea Level keeps the street grid fixed and shares the harbour clock between views',
    () async {
      const theme = ChannelTheme.seaWall;
      final spec = ChannelShaderWorldSpec.of(theme)!;
      expect(theme.hasAltView, isTrue);
      expect(spec.acceptsPulse, isFalse);
      expect(spec.followsCanvasScroll, isFalse);
      final cache = ChannelShaderFrameCache();
      addTearDown(cache.dispose);
      Future<List<int>> frame(
        bool roof,
        double time, {
        bool moved = false,
      }) async {
        final image = await _renderWorldOffscreen(
          theme,
          const Size(1000, 500),
          interaction: ChannelShaderInteractionState()
            ..mouseX = moved ? 1 : 0
            ..mouseY = moved ? -1 : 0,
          altView: roof,
          time: time,
          frameCache: cache,
        );
        final bytes = (await image.toByteData())!.buffer.asUint8List();
        image.dispose();
        return bytes;
      }

      int delta(List<int> a, List<int> b, Rect region) {
        var n = 0;
        for (var y = region.top.toInt(); y < region.bottom; y++) {
          for (var x = region.left.toInt(); x < region.right; x++) {
            final k = (y * 1000 + x) * 4 + 1;
            if ((a[k] - b[k]).abs() > 9) n++;
          }
        }
        return n;
      }

      final coast = await frame(false, 0);
      final roof = await frame(true, 0);
      expect(listEquals(coast, roof), isFalse);
      expect(listEquals(coast, await frame(false, 0, moved: true)), isTrue);
      final later = await frame(false, 5);
      expect(
        delta(coast, later, const Rect.fromLTRB(340, 52, 590, 120)),
        greaterThan(70),
      );
      expect(
        delta(coast, later, const Rect.fromLTRB(296, 264, 602, 288)),
        greaterThan(50),
      );
      // The two roads below the elevated highway are part of the stationary plate.
      expect(delta(coast, later, const Rect.fromLTRB(290, 466, 373, 498)), 0);
      expect(delta(coast, later, const Rect.fromLTRB(621, 436, 760, 498)), 0);
      final evening = await frame(true, 5);
      expect(
        delta(roof, evening, const Rect.fromLTRB(422, 67, 630, 135)),
        greaterThan(35),
      );
      expect(
        delta(roof, evening, const Rect.fromLTRB(637, 320, 755, 422)),
        greaterThan(80),
      );
    },
  );

  test(
    'Glass Age keeps both cameras fixed and animates each view on the shared clock',
    () async {
      const theme = ChannelTheme.glassAge;
      final spec = ChannelShaderWorldSpec.of(theme)!;
      expect(theme.hasAltView, isTrue);
      expect(spec.acceptsPulse, isFalse);
      expect(spec.followsCanvasScroll, isFalse);
      final cache = ChannelShaderFrameCache();
      addTearDown(cache.dispose);

      Future<List<int>> frame(
        bool bedroom,
        double time, {
        bool moved = false,
      }) async {
        final image = await _renderWorldOffscreen(
          theme,
          const Size(1000, 500),
          interaction: ChannelShaderInteractionState()
            ..mouseX = moved ? 1 : 0
            ..mouseY = moved ? -1 : 0,
          altView: bedroom,
          time: time,
          frameCache: cache,
        );
        final bytes = (await image.toByteData())!.buffer.asUint8List();
        image.dispose();
        return bytes;
      }

      final living = await frame(false, 0);
      final bedroom = await frame(true, 0);
      expect(listEquals(living, bedroom), isFalse);
      for (final alt in [false, true]) {
        final still = alt ? bedroom : living;
        expect(listEquals(still, await frame(alt, 0, moved: true)), isTrue);
        final later = await frame(alt, 3);
        // 只看客厅大风机和卧室玻璃弯折处，避免室内光照变化掩盖窗外静止。
        final region = alt
            ? const Rect.fromLTRB(300, 269, 437, 327)
            : const Rect.fromLTRB(418, 291, 456, 327);
        var changed = 0;
        for (var y = region.top.toInt(); y < region.bottom; y++) {
          for (var x = region.left.toInt(); x < region.right; x++) {
            final k = (y * 1000 + x) * 4 + 1;
            if ((later[k] - still[k]).abs() > 9) changed++;
          }
        }
        expect(
          changed,
          greaterThan(20),
          reason: alt ? 'glass' : 'wind turbine',
        );
      }
    },
  );

  test(
    'After the Ebb animates the buoy and chandelier independently of the camera',
    () async {
      const theme = ChannelTheme.afterTheEbb;
      final spec = ChannelShaderWorldSpec.of(theme)!;
      expect(theme.hasAltView, isTrue);
      expect(spec.acceptsPulse, isFalse);
      expect(spec.brightenOnPulse, isFalse);
      final cache = ChannelShaderFrameCache();
      addTearDown(cache.dispose);

      Future<List<int>> frame(bool salon, double time) async {
        final image = await _renderWorldOffscreen(
          theme,
          const Size(1000, 500),
          altView: salon,
          time: time,
          frameCache: cache,
        );
        final bytes = (await image.toByteData())!.buffer.asUint8List();
        image.dispose();
        return bytes;
      }

      double markerY(List<int> pixels) {
        int count = 0, sum = 0;
        for (var y = 362; y < 437; y++) {
          for (var x = 681; x < 795; x++) {
            final k = 4 * (1000 * y + x);
            if (pixels[k] > 109 &&
                pixels[k + 1] * 2.1 < pixels[k] &&
                pixels[k + 2] < 60) {
              count++;
              sum += y;
            }
          }
        }
        expect(count, greaterThan(370), reason: 'red buoy above the dune');
        return sum / count;
      }

      final first = await frame(false, 0);
      final trough = await frame(false, 3);
      expect(markerY(trough) - markerY(first), greaterThan(3));
      final salon = await frame(true, 0);
      final swing = await frame(true, 3);
      var sparkling = 0, changed = 0;
      for (var y = 68; y < 155; y++) {
        for (var x = 340; x < 457; x++) {
          final k = (y * 1000 + x) * 4;
          if (salon[k] > 204 && salon[k + 1] > 139) sparkling++;
          if ((salon[k + 1] - swing[k + 1]).abs() > 46) changed++;
        }
      }
      expect(
        sparkling,
        greaterThan(280),
        reason: 'sunlight on the crystal drops',
      );
      expect(
        changed,
        greaterThan(550),
        reason: 'chandelier swings in the salon',
      );
      // Returning to the same point in time must restore the exact exterior.
      expect(listEquals(first, await frame(false, 0)), isTrue);
    },
  );

  test(
    'Eighth Afternoon keeps moonlight and a gentle breeze without a tap effect',
    () async {
      const theme = ChannelTheme.eighthAfternoon;
      final spec = ChannelShaderWorldSpec.of(theme)!;
      expect(theme.hasAltView, isTrue);
      expect(spec.acceptsPulse, isFalse);
      expect(spec.brightenOnPulse, isFalse);

      Future<List<int>> frame(
        bool hall,
        double time, {
        bool tap = false,
      }) async {
        final state = ChannelShaderInteractionState();
        if (tap) {
          state.triggerPulse(-.22, -.23, 2000);
          state.pulseT = .27;
        }
        final image = await _renderWorldOffscreen(
          theme,
          const Size(1000, 500),
          time: time,
          altView: hall,
          interaction: state,
        );
        final data = (await image.toByteData())!.buffer.asUint8List();
        image.dispose();
        return data;
      }

      for (final hall in [false, true]) {
        final first = await frame(hall, 0);
        expect(listEquals(first, await frame(hall, 0, tap: true)), isTrue);
        final later = await frame(hall, 2.4);
        // A short interval should move the foreground but not shake the room.
        final next = await frame(hall, 1 / 24);
        var change = 0, moving = 0, moon = 0, lights = 0, red = 0;
        for (var y = 0; y < 500; y++) {
          for (var x = 0; x < 1000; x++) {
            final p = 4 * (y * 1000 + x);
            final r = first[p], g = first[p + 1], b = first[p + 2];
            if (x > 360 && x < 426 && y > 97 && y < 239) {
              if (r > 183 && g > 180 && b > 175) moon++;
              if (r > 207 && g > 180 && b < 130) lights++;
            }
            if (x > 545 &&
                x < 660 &&
                y > 199 &&
                y < 307 &&
                r > 110 &&
                r > g * 1.5 &&
                r > b * 1.4) {
              red++;
            }
            if (y >= 370 && x >= 400 && x < 750) {
              change += (next[p + 1] - g).abs();
              if ((later[p + 1] - g).abs() > 3) moving++;
            }
          }
        }
        expect(moving, greaterThan(1500));
        expect(change / (130 * 350), lessThan(2.0));
        if (hall) {
          expect(red, greaterThan(200));
        } else {
          expect(moon, greaterThan(240));
          expect(lights, 0);
        }
      }
    },
  );

  test(
    'Sleeping Harbor stays dark in both moving views, even with a pending pulse',
    () async {
      const theme = ChannelTheme.sleepingHarbor;
      final spec = ChannelShaderWorldSpec.of(theme)!;
      expect(theme.hasAltView, isTrue);
      expect(spec.acceptsPulse, isFalse);
      expect(spec.brightenOnPulse, isFalse);
      Future<List<int>> frame(
        bool inside,
        double t, {
        bool pulse = false,
      }) async {
        final state = ChannelShaderInteractionState();
        if (pulse) {
          state.triggerPulse(.05, .1, 2000);
          state.pulseT = .5;
        }
        final img = await _renderWorldOffscreen(
          theme,
          const Size(840, 420),
          altView: inside,
          time: t,
          interaction: state,
        );
        final rgba = (await img.toByteData())!.buffer.asUint8List();
        img.dispose();
        // The buoy, windows, drone and their reflections must not emit warm light.
        var lit = 0;
        for (var i = 0; i < rgba.length; i += 4) {
          if (rgba[i] > 170 && rgba[i] - rgba[i + 2] > 45) lit++;
        }
        expect(lit, 0);
        return rgba;
      }

      final sea = await frame(false, 0);
      final canal = await frame(true, 0);
      expect(listEquals(sea, canal), isFalse);
      for (final inside in [false, true]) {
        final initial = inside ? canal : sea;
        expect(
          listEquals(initial, await frame(inside, 0, pulse: true)),
          isTrue,
        );
        final later = await frame(inside, 3.4);
        var changed = 0;
        for (var k = 4 * 840 * 330; k < later.length; k += 4) {
          if ((initial[k + 2] - later[k + 2]).abs() > 6) changed++;
        }
        expect(changed, greaterThan(1200));
      }
    },
  );

  test(
    'Tide Bells lights the clock or the corrected lamp, starts a flock and keeps the pier in front of the boat',
    () async {
      const theme = ChannelTheme.tideBells;
      final spec = ChannelShaderWorldSpec.of(theme)!;
      expect(theme.hasAltView, isTrue);
      expect(spec.acceptsPulse, isTrue);
      expect(spec.framesCanvas, isTrue);
      Future<List<int>> pixels(
        bool harbor,
        double t, {
        double progress = 1,
      }) async {
        final image = await _renderWorldOffscreen(
          theme,
          const Size(1024, 512),
          altView: harbor,
          time: t,
          interaction: ChannelShaderInteractionState()..pulseT = progress,
        );
        final rgba = (await image.toByteData())!.buffer.asUint8List();
        image.dispose();
        return rgba;
      }

      double delta(List<int> a, List<int> b, int x, int y, int w, int h) {
        var sum = 0;
        for (var j = y; j < y + h; j++) {
          for (var i = x; i < x + w; i++) {
            final k = 4 * (j * 1024 + i);
            sum += (a[k] - b[k]).abs();
          }
        }
        return sum / (w * h);
      }

      for (final harbor in [false, true]) {
        final base = await pixels(harbor, 0);
        final flash = await pixels(harbor, 0, progress: 0);
        final moving = await pixels(harbor, 2);
        final flock = await pixels(harbor, 2, progress: 2 / 12);
        expect(
          delta(base, flash, harbor ? 251 : 695, harbor ? 269 : 245, 17, 17),
          greaterThan(105),
        );
        expect(delta(base, flash, 60, 84, 90, 60), lessThan(1));
        expect(
          delta(base, moving, harbor ? 633 : 430, harbor ? 377 : 442, 126, 57),
          greaterThan(7),
        );
        // Compare at identical ambient times. At 2s the flock is still
        // around the bridge. At 3.8s it has risen into the open sky.
        final sky = await pixels(harbor, 3.8);
        final airborne = await pixels(harbor, 3.8, progress: 3.8 / 12);
        expect(delta(moving, flock, 0, 200, 1024, 120), greaterThan(.2));
        final rise = delta(sky, airborne, 0, 0, 1024, 200);
        expect(rise, greaterThan(.15));
        expect(rise, greaterThan(delta(moving, flock, 0, 0, 1024, 200)));
        if (harbor) {
          final passing = await pixels(true, 60.3);
          expect(delta(base, passing, 445, 390, 141, 41), greaterThan(12));
          expect(delta(base, passing, 256, 338, 5, 55), lessThan(10));
        }
      }
    },
  );

  test(
    'both rooms go opaque black through the chair change at every intensity',
    () async {
      const theme = ChannelTheme.level0;
      final spec = ChannelShaderWorldSpec.of(theme)!;
      final state = ChannelShaderInteractionState()..cutPower(animate: true);
      for (var frame = 1; frame <= 49; frame++) {
        state.step(1 / 24, spec, animate: true);
        // Every 24 Hz sample between 1.42 and 2.08 seconds.
        if (frame < 35) continue;
        for (final alt in [false, true]) {
          for (final dark in [false, true]) {
            for (final level in ChannelLevel.values) {
              final image = await _renderWorldOffscreen(
                theme,
                const Size(160, 80),
                altView: alt,
                time: frame / 24,
                interaction: state,
                dark: dark,
                level: level,
              );
              final rgba = (await image.toByteData())!.buffer.asUint8List();
              image.dispose();
              for (var i = 0; i < rgba.length; i += 4) {
                if (rgba[i] != 0 ||
                    rgba[i + 1] != 0 ||
                    rgba[i + 2] != 0 ||
                    rgba[i + 3] != 255) {
                  fail(
                    'Light leak at pixel ${i ~/ 4}, frame $frame, $alt, $dark, $level',
                  );
                }
              }
            }
          }
        }
      }
    },
  );

  test(
    'a full outage moves one chair in both rooms and refreshes a paused frame',
    () async {
      const theme = ChannelTheme.level0;
      final spec = ChannelShaderWorldSpec.of(theme)!;
      final state = ChannelShaderInteractionState();
      final cache = ChannelShaderFrameCache();
      addTearDown(cache.dispose);

      // Count red upholstery, excluding the amber lights on the atrium's left wall.
      Future<double?> seat(bool alternate) async {
        final image = await _renderWorldOffscreen(
          theme,
          const Size(800, 400),
          altView: alternate,
          interaction: state,
          frameCache: cache,
        );
        final rgba = (await image.toByteData())!.buffer.asUint8List();
        image.dispose();
        var count = 0, totalX = 0;
        for (var i = 0; i < rgba.length; i += 4) {
          final x = i ~/ 4 % 800;
          if (x > 160 &&
              rgba[i] > 65 &&
              rgba[i] > 1.65 * rgba[i + 1] &&
              rgba[i] > 1.7 * rgba[i + 2]) {
            totalX += x;
            count++;
          }
        }
        return count < 100 ? null : totalX / count;
      }

      for (final alt in [false, true]) {
        state.resetForScene();
        final initial = (await seat(alt))!;
        expect(initial, closeTo(alt ? 615 : 488, 12));
        state.cutPower(animate: true);
        for (var i = 0; i < 92; i++) {
          state.step(1 / 24, spec, animate: true);
        }
        expect(state.pulseT, 1);
        // The far seat is across the void in the atrium.
        expect(await seat(alt), alt ? isNull : closeTo(306, 12));
        state.cutPower(animate: false);
        expect(await seat(alt), closeTo(alt ? 657 : 213, 12));
        state.cutPower(animate: false);
        expect(await seat(alt), initial);
      }
    },
  );

  test('returning to the lanterns during decode retains the atlas', () async {
    const city = ChannelTheme.lanterndrift;
    final engine = ChannelShaderEngine.instance;
    expect(engine.isReady(city), isFalse);
    engine.retainAtlas(city);
    final first = engine.ensureLoaded(city);
    final detach = engine.releaseAtlas(city);
    engine.retainAtlas(city);
    await Future.wait([first, detach, engine.ensureLoaded(city)]);
    expect(engine.isReady(city), isTrue);
    await engine.releaseAtlas(city);
    expect(engine.isReady(city), isFalse);
  });

  test(
    'all 22 GPU shader worlds load, bind uniforms, and render non-flat frames',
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

  test(
    'sea rail keeps the train, reflected tail lights and shallow water in motion',
    () async {
      const theme = ChannelTheme.searail;
      const size = Size(1024, 542);
      final spec = ChannelShaderWorldSpec.of(theme)!;
      expect(spec.framesCanvas, isTrue);
      expect(spec.acceptsPulse, isFalse);
      Future<List<int>> frame(double t) async {
        final image = await _renderWorldOffscreen(theme, size, time: t);
        addTearDown(image.dispose);
        return (await image.toByteData())!.buffer.asUint8List();
      }

      final first = await frame(0);
      final moving = await frame(8);
      final clear = await frame(59);
      // The red tail lights are the only warm points in the blue scene.
      // Count both the source and the reflection independently.
      int lights(List<int> pixels, int x0, int y0, int width, int height) {
        var count = 0;
        for (var y = y0; y < y0 + height; y++) {
          for (var x = x0; x < x0 + width; x++) {
            final i = 4 * (y * 1024 + x);
            if (pixels[i] > pixels[i + 1] + 44 &&
                pixels[i] > pixels[i + 2] + 26) {
              count++;
            }
          }
        }
        return count;
      }

      expect(lights(first, 760, 341, 53, 31), greaterThan(10));
      expect(lights(first, 760, 397, 53, 38), greaterThan(4));
      expect(lights(moving, 611, 341, 50, 31), greaterThan(8));
      expect(lights(moving, 611, 397, 50, 38), greaterThan(1));
      expect(lights(moving, 760, 341, 53, 94), 0);
      expect(lights(clear, 0, 325, 1024, 136), 0);
      var waterDelta = 0;
      for (var y = 417; y < 540; y++) {
        for (var x = 55; x < 333; x++) {
          final i = (y * 1024 + x) * 4 + 1;
          waterDelta += (first[i] - moving[i]).abs();
        }
      }
      expect(waterDelta / (123 * 278), greaterThan(5));
    },
  );

  test(
    'sea rail keeps open water clear to the left of the vanishing point',
    () async {
      final image = await _renderWorldOffscreen(
        ChannelTheme.searail,
        const Size(1400, 500),
        interaction: ChannelShaderInteractionState()
          ..mouseX = -1
          ..mouseY = 1,
      );
      addTearDown(image.dispose);
      final pixels = (await image.toByteData())!.buffer.asUint8List();
      // In overscan a negative offset from the track used to collapse the
      // foam width to zero and draw a black column through the shallows.
      var minGreen = 255;
      for (var y = 400; y < 500; y++) {
        for (var x = 0; x < 300; x++) {
          final green = pixels[(y * 1400 + x) * 4 + 1];
          if (green < minGreen) minGreen = green;
        }
      }
      expect(minGreen, greaterThan(64));
    },
  );

  test(
    'hanging city keeps its skyline, pulse, ground motion and depth',
    () async {
      const theme = ChannelTheme.hangingCity;
      final spec = ChannelShaderWorldSpec.of(theme)!;
      expect(theme.hasAltView, isFalse);
      expect(spec.framesCanvas, isTrue);
      expect(spec.acceptsPulse, isFalse);
      const size = Size(1024, 576);
      final captureDir = Platform.environment['CAPTURE_SHADER_VERIFY'];
      Future<List<int>> render(
        String name,
        double time, {
        double mouse = 0,
        bool altView = false,
        Size viewport = size,
      }) async {
        final state = ChannelShaderInteractionState()..mouseX = mouse;
        final frame = await _renderWorldOffscreen(
          theme,
          viewport,
          altView: altView,
          interaction: state,
          time: time,
        );
        addTearDown(frame.dispose);
        if (captureDir != null && captureDir.isNotEmpty) {
          await Directory(captureDir).create(recursive: true);
          final png = await frame.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '$captureDir/$name.png',
          ).writeAsBytes(png!.buffer.asUint8List());
        }
        return (await frame.toByteData())!.buffer.asUint8List();
      }

      final still = await render('citadel', 0);
      final lit = await render('citadel-lit', 3.2);
      final shifted = await render('citadel-shift', 0, mouse: 1);
      final narrow = await render(
        'citadel-narrow',
        0,
        viewport: const Size(400, 600),
      );
      final wide = await render(
        'citadel-wide',
        0,
        viewport: const Size(1280, 480),
      );
      // An old alternate-camera preference must not select the view from below.
      expect(
        listEquals(still, await render('citadel-single', 0, altView: true)),
        isTrue,
      );

      double meanRed(List<int> pixels, int x, int y, {int width = 1024}) {
        var sum = 0;
        for (var j = y; j < y + 36; j++) {
          for (var i = x; i < x + 30; i++) {
            sum += pixels[(j * width + i) * 4];
          }
        }
        return sum / (30 * 36);
      }

      // Both halves contrast with the sky. The rift brightens at the beat.
      expect(
        meanRed(still, 530, 215),
        greaterThan(meanRed(still, 210, 215) + 60),
      );
      expect(
        meanRed(still, 678, 215),
        greaterThan(meanRed(still, 210, 215) + 60),
      );
      expect(
        meanRed(lit, 611, 203),
        greaterThan(meanRed(still, 611, 203) + 12),
      );
      expect(meanRed(narrow, 130, 230, width: 400), greaterThan(95));
      expect(meanRed(narrow, 246, 230, width: 400), greaterThan(95));

      double difference(List<int> other, int x, int y) {
        var delta = 0;
        for (var j = y; j < y + 90; j++) {
          for (var i = x; i < x + 120; i++) {
            final k = (j * 1024 + i) * 4;
            delta += (still[k] - other[k]).abs();
          }
        }
        return delta / (90 * 120);
      }

      // On an ultrawide screen, keep the crown, the first pylon and its
      // contrast against the bright horizon. These are separate atlas layers.
      expect(meanRed(wide, 782, 67, width: 1280), greaterThan(96));
      int steel = 0;
      for (var y = 382; y < 414; y++) {
        for (var x = 370; x < 397; x++) {
          if (wide[4 * (y * 1280 + x)] < 100) steel++;
        }
      }
      expect(steel, greaterThan(18));
      expect(meanRed(wide, 325, 370, width: 1280), greaterThan(147));
      expect(difference(lit, 250, 438), greaterThan(4));
      expect(difference(shifted, 518, 192), greaterThan(6));
      expect(
        difference(shifted, 518, 192),
        greaterThan(difference(shifted, 100, 190) * 3),
      );
    },
  );

  for (final theme in [ChannelTheme.brutalistDam, ChannelTheme.nuclearWinter]) {
    final isDam = theme == ChannelTheme.brutalistDam;
    test(
      isDam
          ? 'the train follows the crest and both views share a spillway surge'
          : 'the same blizzard obscures both towers but stops at the glass',
      () async {
        final spec = ChannelShaderWorldSpec.of(theme)!;
        expect(theme.hasAltView, isTrue);
        expect(spec.framesCanvas, isTrue);
        expect(spec.acceptsPulse, isTrue);
        final state = ChannelShaderInteractionState();
        final cache = ChannelShaderFrameCache();
        addTearDown(cache.dispose);
        Future<Uint8List> frame(bool inside, [double time = 0]) async {
          final image = await _renderWorldOffscreen(
            theme,
            const Size(800, 400),
            altView: inside,
            time: time,
            interaction: state,
            frameCache: cache,
          );
          final data = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          image.dispose();
          return data!.buffer.asUint8List();
        }

        // Sample the same region before and after a gust with time held still.
        double red(Uint8List pixels, Rect area, {Uint8List? differenceFrom}) {
          var total = 0;
          for (var y = area.top.toInt(); y < area.bottom; y++) {
            for (var x = area.left.toInt(); x < area.right; x++) {
              final i = 4 * (800 * y + x);
              total += (pixels[i] - (differenceFrom?[i] ?? 0)).abs();
            }
          }
          return total / (area.width * area.height);
        }

        if (isDam) {
          // The train approaches the left edge. The orange cab must enter
          // the second patch without changing the position of the track.
          int orange(Uint8List pixels, int left, int top) {
            var count = 0;
            for (var y = top; y < top + 37; y++) {
              for (var x = left; x < left + 48; x++) {
                final k = 4 * (y * 800 + x);
                if (pixels[k] > 189 &&
                    pixels[k + 1] < 200 &&
                    pixels[k] - pixels[k + 2] > 87) {
                  count++;
                }
              }
            }
            return count;
          }

          final crest = await frame(false);
          final moving = await frame(false, 3.8);
          expect(orange(crest, 120, 255), greaterThan(95));
          expect(orange(crest, 78, 269), lessThan(20));
          expect(orange(moving, 78, 269), greaterThan(115));
          const surface = Rect.fromLTRB(18, 196, 89, 253);
          expect(red(moving, surface, differenceFrom: crest), greaterThan(2));
          final station = await frame(true);
          const light = Rect.fromLTRB(161, 120, 175, 144);
          const plume = Rect.fromLTRB(380, 146, 463, 232);
          const cloud = Rect.fromLTRB(366, 277, 540, 337);
          expect(red(station, light), greaterThan(236));
          expect(red(station, light), greaterThan(red(crest, light) + 20));
          expect(
            red(await frame(true, 3.8), plume, differenceFrom: station),
            greaterThan(6),
          );
          state.triggerPulse(0, 0, 1200);
          for (var i = 0; i < 72; i++) {
            state.step(1 / 24, spec, animate: true);
          }
          final high = await frame(false);
          final low = await frame(true);
          expect(red(high, cloud), greaterThan(red(crest, cloud) + 8));
          expect(red(low, plume), greaterThan(red(station, plume) + 15));
          expect(red(low, light, differenceFrom: station), lessThan(2));
          // The scheduled release reaches the same strength as a tap.
          final peak = await frame(false, 14);
          state.resetForScene();
          expect(listEquals(await frame(false, 14), peak), isTrue);
          expect(listEquals(await frame(false), crest), isTrue);
          return;
        }
        const tower = Rect.fromLTRB(512, 64, 600, 156);
        const window = Rect.fromLTRB(408, 80, 450, 132);
        const furniture = Rect.fromLTRB(560, 288, 744, 365);
        const lamp = Rect.fromLTRB(660, 154, 696, 181);
        final roof = await frame(false);
        final room = await frame(true);
        expect(red(room, lamp), greaterThan(225));
        expect(red(roof, lamp), lessThan(190));
        expect(
          red(await frame(false, 3.8), tower, differenceFrom: roof),
          greaterThan(3),
        );
        expect(
          red(await frame(false, 14), tower),
          greaterThan(red(roof, tower) + 32),
        );

        state.triggerPulse(0, 0, 1200);
        for (var i = 0; i < 72; i++) {
          state.step(1 / 24, spec, animate: true);
        }
        final whiteout = await frame(false);
        final indoors = await frame(true);
        expect(red(whiteout, tower), greaterThan(red(roof, tower) + 32));
        expect(red(indoors, window), greaterThan(red(room, window) + 20));
        expect(red(indoors, furniture, differenceFrom: room), lessThan(1));
      },
    );
  }

  test(
    'Lantern Drift separates moving sky lanterns from the rainy gallery',
    () async {
      const theme = ChannelTheme.lanterndrift;
      final spec = ChannelShaderWorldSpec.of(theme)!;
      expect(theme.hasAltView, isTrue);
      expect(spec.acceptsPulse, isTrue);
      expect(spec.framesCanvas, isTrue);
      final state = ChannelShaderInteractionState();
      final cache = ChannelShaderFrameCache();
      addTearDown(cache.dispose);
      Future<Uint8List> render(bool gallery, [double time = 0]) async {
        final image = await _renderWorldOffscreen(
          theme,
          const Size(1024, 512),
          altView: gallery,
          time: time,
          interaction: state,
          frameCache: cache,
        );
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        return data!.buffer.asUint8List();
      }

      int amber(Uint8List pixels, int x0, int y0, int w, int h) {
        var count = 0;
        for (int y = y0; y < y0 + h; y++) {
          for (int x = x0; x < x0 + w; x++) {
            final i = 4 * (1024 * y + x);
            if (pixels[i] > 190 && pixels[i] - pixels[i + 2] > 92) count++;
          }
        }
        return count;
      }

      final valley = await render(false);
      final gallery = await render(true);
      expect(listEquals(await render(false), valley), isTrue);
      // The near lamp rises clear of the tower. The hanging silk lamp stays put.
      expect(amber(valley, 727, 173, 43, 59), greaterThan(1350));
      expect(amber(await render(false, 3.8), 727, 173, 43, 59), lessThan(460));
      expect(amber(valley, 212, 79, 85, 74), lessThan(500));
      expect(amber(gallery, 212, 79, 85, 74), greaterThan(5500));
      final rain = await render(true, .79);
      expect(amber(rain, 212, 79, 85, 74), greaterThan(5500));
      var drops = 0;
      for (int y = 215; y < 305; y++) {
        for (int x = 340; x < 493; x++) {
          final i = 4 * (1024 * y + x) + 2;
          if ((gallery[i] - rain[i]).abs() > 16) drops++;
        }
      }
      expect(drops, greaterThan(150));
      // Keep the scene time fixed to isolate the click from natural drift.
      state.triggerPulse(0, 0, 1200);
      for (int i = 0; i < 22; i++) {
        state.step(1 / 24, spec, animate: true);
      }
      final release = await render(false);
      expect(
        amber(release, 448, 192, 141, 76),
        greaterThan(amber(valley, 448, 192, 141, 76) + 120),
      );
      final underRoof = await render(true);
      expect(
        amber(underRoof, 418, 185, 92, 76),
        greaterThan(amber(gallery, 418, 185, 92, 76) + 15),
      );
    },
  );

  test(
    'White Foundry changes cached views and animates both waterfronts',
    () async {
      const theme = ChannelTheme.whiteFoundry;
      final spec = ChannelShaderWorldSpec.of(theme)!;
      expect(theme.hasAltView, isTrue);
      expect(spec.acceptsPulse, isFalse);
      expect(spec.framesCanvas, isTrue);
      final cache = ChannelShaderFrameCache();
      addTearDown(cache.dispose);
      final state = ChannelShaderInteractionState();
      Future<Uint8List> pixels(bool inside, [double time = 0]) async {
        final image = await _renderWorldOffscreen(
          theme,
          const Size(1024, 512),
          altView: inside,
          time: time,
          interaction: state,
          frameCache: cache,
        );
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        return bytes!.buffer.asUint8List();
      }

      final sea = await pixels(false);
      final factory = await pixels(true);
      expect(listEquals(sea, await pixels(false)), isTrue);
      expect(listEquals(sea, factory), isFalse);

      int orange(Uint8List rgba, int x0, int y0, int x1, int y1) {
        var count = 0;
        for (var y = y0; y < y1; y++) {
          for (var x = x0; x < x1; x++) {
            final i = 4 * (y * 1024 + x);
            if (rgba[i] > 110 && rgba[i] - rgba[i + 2] > 55) count++;
          }
        }
        return count;
      }

      final laterSea = await pixels(false, 15.8);
      final laterFactory = await pixels(true, 15.8);
      // The exterior has no vessel lights. In the factory, the orange
      // hoist clamps and train leave their starting positions independently.
      for (final frame in [sea, laterSea]) {
        expect(orange(frame, 0, 365, 1024, 512), 0);
      }
      expect(orange(factory, 578, 202, 673, 241), greaterThan(60));
      expect(orange(laterFactory, 578, 202, 673, 241), lessThan(30));
      expect(orange(factory, 296, 310, 450, 321), greaterThan(60));
      expect(orange(laterFactory, 296, 310, 450, 321), lessThan(30));

      for (final (first, later) in [(sea, laterSea), (factory, laterFactory)]) {
        var changes = 0;
        for (var i = 412 * 1024 * 4 + 1; i < first.length; i += 4) {
          if ((first[i] - later[i]).abs() > 9) changes++;
        }
        expect(changes, greaterThan(20000), reason: 'Water should keep moving');
      }
    },
  );

  test('Meridian switches cameras even on a paused, cached frame', () async {
    const theme = ChannelTheme.oneillColony;
    final spec = ChannelShaderWorldSpec.of(theme)!;
    expect(spec.acceptsPulse, isFalse);
    expect(spec.framesCanvas, isTrue);
    final cache = ChannelShaderFrameCache();
    addTearDown(cache.dispose);
    final state = ChannelShaderInteractionState();
    Future<Uint8List> pixels({
      bool zenith = false,
      double time = 0,
      Size size = const Size(1024, 512),
    }) async {
      final image = await _renderWorldOffscreen(
        theme,
        size,
        interaction: state,
        altView: zenith,
        time: time,
        frameCache: cache,
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return bytes!.buffer.asUint8List();
    }

    final day = await pixels();
    final night = await pixels(zenith: true);
    expect(listEquals(day, await pixels()), isTrue);

    // The daylight sky is substantially brighter than the same region
    // looking up at night. Reusing the previous texture would fail here.
    double red(Uint8List frame) {
      var sum = 0;
      for (var i = 0; i < frame.length; i += 4) {
        sum += frame[i];
      }
      return sum * 4 / frame.length;
    }

    expect(red(day), greaterThan(red(night) + 35));

    // The red stripe leaves the near end of the viaduct. It must remain
    // visible below the central port on a 2.8:1 display as well.
    int train(Uint8List frame, int width, int height) {
      var count = 0;
      for (var y = (height * .84).round(); y < height; y++) {
        for (var x = width ~/ 6; x < width ~/ 2; x++) {
          final i = 4 * (y * width + x);
          if (frame[i] > 95 && frame[i] - frame[i + 2] > 57) count++;
        }
      }
      return count;
    }

    expect(train(day, 1024, 512), greaterThan(450));
    expect(train(await pixels(time: 7), 1024, 512), lessThan(100));
    expect(
      train(await pixels(size: const Size(1400, 500)), 1400, 500),
      greaterThan(450),
    );

    // A crossing aircraft moves over the clouds in each projection.
    for (final zenith in [false, true]) {
      final first = zenith ? night : day;
      final later = await pixels(zenith: zenith, time: 3.8);
      final top = zenith ? 180 : 215;
      var moving = 0;
      for (var y = top; y < top + 40; y++) {
        for (var x = 612; x < 690; x++) {
          final i = 4 * (y * 1024 + x);
          if ((later[i] - first[i]).abs() > 70) moving++;
        }
      }
      expect(moving, greaterThan(10), reason: 'Zenith: $zenith');
    }

    state.setMouseTarget(.9, -.8);
    for (var i = 0; i < 15; i++) {
      state.step(1 / 24, spec, animate: true);
    }
    expect(listEquals(night, await pixels(zenith: true)), isFalse);
    expect(state.mouseX, greaterThan(.8));
    expect(state.mouseY, lessThan(-.7));
  });

  test(
    'Leviathan breathes without click effects and keeps its boat in view',
    () async {
      const scene = ChannelTheme.leviathanWall;
      final spec = ChannelShaderWorldSpec.of(scene)!;
      expect(spec.acceptsPulse, isFalse);
      expect(spec.followsCanvasScroll, isFalse);
      final cache = ChannelShaderFrameCache();
      addTearDown(cache.dispose);
      Future<Uint8List> pixels(
        double time, {
        Rect? viewport,
        bool click = false,
      }) async {
        final state = ChannelShaderInteractionState();
        if (click) state.triggerPulse(.14, -.42, 1200);
        final image = await _renderWorldOffscreen(
          scene,
          const Size(1024, 512),
          time: time,
          canvasViewport: viewport,
          interaction: state,
          frameCache: cache,
        );
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        return data!.buffer.asUint8List();
      }

      final first = await pixels(0);
      expect(listEquals(first, await pixels(0, click: true)), isTrue);
      final later = await pixels(3.8);
      double delta(int left, int top, int w, int h) {
        var sum = 0;
        for (var y = top; y < top + h; y++) {
          for (var x = left; x < left + w; x++) {
            final i = (1024 * y + x) * 4;
            sum += (first[i] - later[i]).abs();
          }
        }
        return sum / (w * h);
      }

      expect(delta(530, 95, 164, 110), greaterThan(8)); // gills
      expect(delta(375, 269, 350, 51), greaterThan(4)); // tendrils
      expect(delta(314, 393, 532, 108), greaterThan(10)); // moving reflections
      expect(delta(113, 166, 161, 120), lessThan(4)); // stable sky

      int warmPixels(Uint8List frame, int x0, int y0, int threshold) {
        var count = 0;
        for (var y = y0; y < y0 + 39; y++) {
          for (var x = x0; x < x0 + 72; x++) {
            final i = (1024 * y + x) * 4;
            if (frame[i] - frame[i + 2] > threshold) count++;
          }
        }
        return count;
      }

      // The upper gills reach the top edge when the back is out of frame.
      expect(warmPixels(first, 702, 0, 32), greaterThan(80));

      // A sidebar can open while motion is paused. The cached frame must
      // follow the new viewport, including the small patch of cabin lights.
      int lights(Uint8List frame, int x) => warmPixels(frame, x, 373, 95);
      final framed = await pixels(
        3.8,
        viewport: const Rect.fromLTWH(320, 0, 480, 512),
      );
      expect(lights(later, 190), greaterThan(20));
      expect(lights(framed, 190), 0);
      expect(lights(framed, 390), greaterThan(20));
      expect(listEquals(later, await pixels(3.8)), isTrue);
    },
  );

  test(
    'District Zero lights the lobby, animates the rain and keeps the camera independent',
    () async {
      const scene = ChannelTheme.districtZero;
      final spec = ChannelShaderWorldSpec.of(scene)!;
      expect(spec.acceptsPulse, isFalse);
      expect(spec.followsCanvasScroll, isFalse);
      Future<Uint8List> pixels(double t, {double look = 0}) async {
        final image = await _renderWorldOffscreen(
          scene,
          const Size(1024, 512),
          time: t,
          interaction: ChannelShaderInteractionState()..mouseX = look,
        );
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        return data!.buffer.asUint8List();
      }

      final first = await pixels(0);
      final next = await pixels(1 / 24);
      final later = await pixels(3.8);
      final turn = await pixels(0, look: -1);
      // Regional deltas distinguish the moving highlights from a global fade.
      double red(int x, int y, int w, int h, [Uint8List? compare]) {
        var sum = 0;
        for (var j = y; j < y + h; j++) {
          for (var i = x; i < x + w; i++) {
            final index = (j * 1024 + i) * 4;
            sum += (first[index] - (compare?[index] ?? 0)).abs();
          }
        }
        return sum / (w * h);
      }

      expect(red(346, 38, 87, 120), lessThan(12)); // dark mass of the building
      expect(red(657, 309, 130, 61), greaterThan(155)); // lobby
      expect(red(547, 363, 20, 30), lessThan(145)); // recessed door
      expect(red(657, 309, 130, 61, next), greaterThan(.24)); // passing drops
      expect(red(583, 170, 247, 64, later), greaterThan(3)); // gallery lights
      expect(red(315, 345, 134, 42, later), greaterThan(3)); // ground mist
      expect(red(525, 425, 420, 78, later), greaterThan(2)); // wet slabs
      expect(red(547, 363, 20, 30, turn), greaterThan(15)); // parallax
      expect(red(346, 38, 87, 120, turn), lessThan(3));
      expect(listEquals(first, await pixels(0)), isTrue);
    },
  );

  test(
    'atlas survives shared use and is released on the last detach',
    () async {
      const city = ChannelTheme.hangingCity;
      final engine = ChannelShaderEngine.instance;
      engine.retainAtlas(city);
      engine.retainAtlas(city);
      await engine.ensureLoaded(city);
      await engine.releaseAtlas(city);
      expect(engine.isReady(city), isTrue);
      await engine.releaseAtlas(city);
      expect(engine.isReady(city), isFalse);
      engine.retainAtlas(city);
      final pending = engine.ensureLoaded(city);
      await engine.releaseAtlas(city);
      await pending;
      expect(engine.isReady(city), isFalse);
      await engine.ensureLoaded(city);
      expect(engine.isReady(city), isTrue);
    },
  );

  test(
    'the atrium keeps its shallow shelf and moving deep water without click ripples',
    () async {
      const theme = ChannelTheme.tidalAtrium;
      const size = Size(1024, 576);
      final idle = await _renderWorldOffscreen(theme, size);
      addTearDown(idle.dispose);
      final pixels = (await idle.toByteData())!.buffer.asUint8List();
      double green(int x0) {
        var sum = 0;
        for (var y = 390; y < 458; y++) {
          for (var x = x0; x < x0 + 84; x++) {
            sum += pixels[(y * 1024 + x) * 4 + 1];
          }
        }
        return sum / (68 * 84);
      }

      expect(green(306), greaterThan(green(732) + 35));
      final state = ChannelShaderInteractionState()..resetForScene();
      final control = ChannelShaderInteractionState()..resetForScene();
      state.triggerPulse(.42, .47, 1000);
      final spec = ChannelShaderWorldSpec.of(theme)!;
      for (var k = 0; k < 12; k++) {
        state.step(1 / 24, spec, animate: true);
        control.step(1 / 24, spec, animate: true);
      }
      final active = await _renderWorldOffscreen(
        theme,
        size,
        interaction: state,
        time: .5,
      );
      addTearDown(active.dispose);
      final captureDir = Platform.environment['CAPTURE_SHADER_VERIFY'];
      if (captureDir != null && captureDir.isNotEmpty) {
        await Directory(captureDir).create(recursive: true);
        for (final e in {'atrium': idle, 'touched': active}.entries) {
          final png = await e.value.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '$captureDir/${e.key}.png',
          ).writeAsBytes(png!.buffer.asUint8List());
        }
      }
      final untouched = await _renderWorldOffscreen(
        theme,
        size,
        interaction: control,
        time: .5,
      );
      addTearDown(untouched.dispose);
      final a = (await active.toByteData())!.buffer.asUint8List();
      final b = (await untouched.toByteData())!.buffer.asUint8List();
      expect(
        listEquals(a, b),
        isTrue,
        reason: 'A pulse must not change any pixel',
      );

      // The water should still move between t=0 and t=0.5.
      var waterDelta = 0;
      for (var y = 310; y < 470; y++) {
        for (var x = 544; x < 902; x++) {
          final k = (y * 1024 + x) * 4 + 1;
          waterDelta += (b[k] - pixels[k]).abs();
        }
      }
      expect(waterDelta, greaterThan(80000));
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
          ChannelTheme.tidalAtrium,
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
    bool altView = false,
    bool motion = true,
    Rect? interactiveRect,
    double offsetY = 0,
    ValueNotifier<bool>? visibility,
  }) => tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: visibility == null
          ? null
          : (context, child) =>
                AppVisibilityScope(visibility: visibility, child: child!),
      home: Scaffold(
        body: SizedBox(
          width: 360,
          height: 216,
          child: ChannelBackdrop(
            data: ChannelViewData(
              settings: ChannelSettings(
                mode: ChannelMode.fixed,
                fixed: theme,
                altView: altView,
                motion: motion,
              ),
              camera: ChannelCamera(offset: Offset(0, offsetY), scale: 1),
              now: DateTime(2026, 11, 28),
              welcome: welcome,
              interactiveRect: interactiveRect,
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

  for (final scene in [
    ChannelTheme.level0,
    ChannelTheme.lanterndrift,
    ChannelTheme.nuclearWinter,
    ChannelTheme.brutalistDam,
    ChannelTheme.searail,
    ChannelTheme.districtZero,
    ChannelTheme.leviathanWall,
    ChannelTheme.oneillColony,
    ChannelTheme.whiteFoundry,
    ChannelTheme.tideBells,
    ChannelTheme.sleepingHarbor,
    ChannelTheme.eighthAfternoon,
    ChannelTheme.afterTheEbb,
    ChannelTheme.glassAge,
    ChannelTheme.seaWall,
    ChannelTheme.warmBed,
    ChannelTheme.ringSea,
    ChannelTheme.northCoast,
    ChannelTheme.deepBlue,
  ]) {
    testWidgets(
      '${scene.name} stops offscreen, resumes at 24 Hz and releases its atlas',
      (tester) async {
        final engine = ChannelShaderEngine.instance;
        final visible = ValueNotifier(true);
        addTearDown(visible.dispose);
        await tester.runAsync(() => engine.ensureLoaded(scene));
        await pumpBackdrop(tester, theme: scene, visibility: visible);
        expect(engine.isReady(scene), isTrue);
        final time = backdropPainter(tester).time;
        await tester.pump(const Duration(milliseconds: 41));
        expect(time.value, 0);
        await tester.pump(const Duration(milliseconds: 1));
        expect(time.value, closeTo(1 / 24, .00001));
        visible.value = false;
        await tester.pump();
        await tester.pump(const Duration(seconds: 5));
        expect(time.value, closeTo(1 / 24, .00001));
        visible.value = true;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 42));
        expect(time.value, closeTo(2 / 24, .00001));
        await pumpBackdrop(
          tester,
          theme: scene,
          motion: false,
          visibility: visible,
        );
        await tester.pump(const Duration(seconds: 1));
        expect(time.value, closeTo(2 / 24, .00001));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(engine.isReady(scene), isFalse);
      },
    );
  }

  testWidgets(
    'Tide Bells shares the flock across views, respects the click zone and stops on motion off',
    (tester) async {
      const theme = ChannelTheme.tideBells;
      await tester.runAsync(
        () => ChannelShaderEngine.instance.ensureLoaded(theme),
      );
      await pumpBackdrop(
        tester,
        theme: theme,
        interactiveRect: const Rect.fromLTWH(72, 0, 216, 216),
      );
      final state = backdropPainter(tester).shaderState!;
      await tester.tapAt(const Offset(18, 102));
      expect(state.pulseT, 1);
      await tester.tapAt(const Offset(180, 102));
      expect(state.pulseT, 0);
      await tester.pump(const Duration(milliseconds: 900));
      final progress = state.pulseT;
      expect(progress, closeTo(.075, .005));
      await pumpBackdrop(tester, theme: theme, altView: true);
      expect(backdropPainter(tester).shaderState, same(state));
      expect(state.pulseT, progress);
      await tester.tapAt(const Offset(180, 102));
      expect(state.pulseT, progress);
      await tester.pump(const Duration(milliseconds: 800));
      await tester.tapAt(const Offset(180, 102));
      expect(state.pulseT, 0);
      await pumpBackdrop(tester, theme: theme, altView: true, motion: false);
      expect(state.pulseT, 1);
      await tester.tapAt(const Offset(180, 102));
      expect(state.pulseT, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final theme in [ChannelTheme.nuclearWinter, ChannelTheme.brutalistDam]) {
    testWidgets(
      '${theme.name} keeps the surge and ignores a repeat tap when switching views',
      (tester) async {
        await tester.runAsync(
          () => ChannelShaderEngine.instance.ensureLoaded(theme),
        );
        await pumpBackdrop(tester, theme: theme, welcome: true);
        final state = backdropPainter(tester).shaderState!;
        await tester.tapAt(const Offset(180, 108));
        expect(state.pulseT, 0);
        await tester.pump(const Duration(seconds: 4));
        final progress = state.pulseT;
        final elapsed = backdropPainter(tester).time.value;
        expect(progress, inExclusiveRange(.58, .8));

        await pumpBackdrop(tester, theme: theme, welcome: true, altView: true);
        expect(backdropPainter(tester).shaderState, same(state));
        expect(backdropPainter(tester).time.value, elapsed);
        expect(state.pulseT, progress);
        await tester.tapAt(const Offset(180, 108));
        expect(state.pulseT, progress);
        await tester.pump(const Duration(seconds: 3));
        expect(state.pulseT, 1);
        await tester.tapAt(const Offset(180, 108));
        expect(state.pulseT, 0);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'a power cut survives a view change and cannot be restarted or frozen black',
    (tester) async {
      const theme = ChannelTheme.level0;
      await tester.runAsync(
        () => ChannelShaderEngine.instance.ensureLoaded(theme),
      );
      await pumpBackdrop(
        tester,
        theme: theme,
        interactiveRect: const Rect.fromLTWH(100, 0, 150, 216),
      );
      final state = backdropPainter(tester).shaderState!;
      await tester.tapAt(const Offset(40, 108));
      expect(state.pulseT, 1);
      const point = Offset(180, 108);
      await tester.tapAt(point);
      expect(state.pulseT, 0);
      await tester.pump(const Duration(milliseconds: 2450));
      final progress = state.pulseT;
      expect(progress, inExclusiveRange(.58, .7));
      await pumpBackdrop(tester, theme: theme, altView: true);
      await tester.tapAt(point);
      expect(backdropPainter(tester).shaderState, same(state));
      expect(state.pulseT, progress);
      await tester.pump(const Duration(seconds: 2));
      await tester.tapAt(point);
      await tester.pump(const Duration(milliseconds: 1800));
      expect(state.pulseT, inExclusiveRange(.44, .5));
      await pumpBackdrop(tester, theme: theme, motion: false);
      expect(state.pulseT, 1);
      final revision = backdropPainter(tester).shaderRevision;
      await tester.tapAt(point);
      await tester.pump();
      expect(state.pulseT, 1);
      expect(backdropPainter(tester).shaderRevision, revision + 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('city timer pauses and its atlas leaves with the backdrop', (
    tester,
  ) async {
    const theme = ChannelTheme.hangingCity;
    final engine = ChannelShaderEngine.instance;
    await tester.runAsync(() => engine.ensureLoaded(theme));
    await pumpBackdrop(tester, theme: theme, welcome: true);
    expect(engine.isReady(theme), isTrue);
    final time = backdropPainter(tester).time;
    await tester.pump(const Duration(milliseconds: 41));
    expect(time.value, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(time.value, closeTo(1 / 24, .00001));
    await pumpBackdrop(tester, theme: theme, motion: false);
    await tester.pump(const Duration(seconds: 1));
    expect(time.value, closeTo(1 / 24, .00001));
    await pumpBackdrop(tester, theme: ChannelTheme.subterraneanCistern);
    await tester.pump(const Duration(milliseconds: 33));
    expect(time.value, closeTo(1 / 24 + .033, .00001));
    expect(engine.isReady(theme), isFalse);
  });

  testWidgets('mouse parallax returns to neutral as the welcome logo leaves', (
    tester,
  ) async {
    const theme = ChannelTheme.level0;
    await tester.runAsync(
      () => ChannelShaderEngine.instance.ensureLoaded(theme),
    );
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

  testWidgets(
    'atrium and sea rail keep parallax but only lanterns accept clicks',
    (tester) async {
      const point = Offset(300, 168);
      await pumpBackdrop(
        tester,
        theme: ChannelTheme.tidalAtrium,
        welcome: true,
      );
      final state = backdropPainter(tester).shaderState!;
      final mouse = await tester.createGesture(
        kind: ui.PointerDeviceKind.mouse,
      );
      await mouse.addPointer(location: const Offset(180, 108));
      await mouse.moveTo(point);
      await tester.pump(const Duration(milliseconds: 210));
      expect(state.mouseX, greaterThan(0.3));
      expect(state.mouseY, greaterThan(0.2));
      await mouse.down(point);
      expect(state.pulseT, 1);
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 210));
      expect(state.energy, 0);

      await pumpBackdrop(tester, theme: ChannelTheme.searail, welcome: true);
      await mouse.moveTo(const Offset(304, 172));
      await tester.pump(const Duration(milliseconds: 210));
      expect(state.mouseX, greaterThan(0.3));
      expect(state.mouseY, greaterThan(0.2));
      await mouse.down(point);
      expect(state.pulseT, 1);
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 210));
      expect(state.energy, 0);

      await pumpBackdrop(
        tester,
        theme: ChannelTheme.lanterndrift,
        welcome: true,
      );
      await mouse.down(point);
      expect(backdropPainter(tester).shaderState!.pulseT, 0);
      await mouse.up();
      await mouse.removePointer();
    },
  );

  testWidgets('stationary worlds ignore canvas travel and keep animating', (
    tester,
  ) async {
    for (final theme in [
      ChannelTheme.level0,
      ChannelTheme.leviathanWall,
      ChannelTheme.oneillColony,
      ChannelTheme.tidalAtrium,
      ChannelTheme.lanterndrift,
      ChannelTheme.nuclearWinter,
      ChannelTheme.brutalistDam,
      ChannelTheme.searail,
      ChannelTheme.hangingCity,
      ChannelTheme.districtZero,
      ChannelTheme.whiteFoundry,
      ChannelTheme.tideBells,
      ChannelTheme.sleepingHarbor,
      ChannelTheme.eighthAfternoon,
      ChannelTheme.afterTheEbb,
      ChannelTheme.glassAge,
      ChannelTheme.seaWall,
      ChannelTheme.warmBed,
      ChannelTheme.ringSea,
      ChannelTheme.northCoast,
      ChannelTheme.deepBlue,
    ]) {
      await pumpBackdrop(
        tester,
        theme: ChannelTheme.subterraneanCistern,
        offsetY: 4200,
      );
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
      final st = ChannelShaderInteractionState()..resetForScene();
      final spec = ChannelShaderWorldSpec.of(ChannelTheme.lanterndrift)!;
      st.setMouseTarget(0.8, -0.5);
      st.triggerPulse(0.2, -0.3, 1000);
      st.triggerPulse(
        -0.2,
        0.4,
        1050,
      ); // within 180ms throttle → energy lifts, wave throttled
      st.triggerPulse(0.5, 0.1, 1300); // outside 180ms → spawns 2nd slot
      for (var i = 0; i < 15; i++) {
        st.step(0.033, spec, animate: true);
      }
      expect(st.mouseX, greaterThan(0.5));
      expect(st.mouseY, lessThan(-0.3));
      expect(st.energy, greaterThan(0.1));
      expect(st.flow, greaterThan(4.9));
    },
  );
}
