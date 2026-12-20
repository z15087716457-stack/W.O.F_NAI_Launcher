import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_contract.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_layer.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_shader_worlds.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_scale.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const theme = ChannelTheme.lanterndrift;
  final hd = ChannelShaderEngine.instance;
  final eco = ChannelShaderEngine.forQuality(highDefinition: false);

  testWidgets(
    'physical pixels include DPR and UI zoom, and both tiers detach',
    (t) async {
      t.view.physicalSize = const Size(1600, 900);
      t.view.devicePixelRatio = 1.6;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      Future<ChannelBackdropPainter> show(bool quality, double zoom) async {
        final engine = quality ? hd : eco;
        await t.runAsync(() => engine.ensureLoaded(theme));
        expect(engine.isReady(theme), isTrue);
        await t.pumpWidget(
          MaterialApp(
            home: UiScale(
              scale: zoom,
              child: ChannelBackdrop(
                data: ChannelViewData(
                  settings: ChannelSettings(
                    mode: ChannelMode.fixed,
                    fixed: theme,
                    highDefinition: quality,
                    motion: false,
                  ),
                  camera: const ChannelCamera(offset: Offset.zero, scale: 1),
                  now: DateTime(2026),
                ),
              ),
            ),
          ),
        );
        await t.pump();
        return t
                .widget<CustomPaint>(find.byKey(const Key('channel-backdrop')))
                .painter!
            as ChannelBackdropPainter;
      }

      final first = await show(true, 1.25);
      expect(first.pixelRatio, 2);
      expect(first.frameCache!.frameSize, const Size(1600, 900));
      final economy = await show(false, 1.25);
      expect(economy.frameCache!.frameSize, const Size(1138, 640));
      expect(hd.isReady(theme), isFalse);
      expect(economy.shaderState, same(first.shaderState));
      final back = await show(true, 1);
      expect(back.frameCache!.frameSize, const Size(1600, 900));
      expect(eco.isReady(theme), isFalse);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      expect(hd.isReady(theme), isFalse);
      expect(back.frameCache!.frameSize, isNull);
    },
  );

  test(
    'switching quality holds the same view and invalidates a paused frame even at identical size',
    () async {
      final cache = ChannelShaderFrameCache();
      addTearDown(cache.dispose);
      for (final e in [hd, eco]) {
        e.retainAtlas(theme);
        addTearDown(() => e.releaseAtlas(theme));
      }
      await hd.ensureLoaded(theme);
      expect(eco.isReady(theme), isFalse);
      Future<List<int>> draw(ChannelShaderEngine e) async {
        final r = ui.PictureRecorder();
        final painted = e.paintWorld(
          canvas: Canvas(r),
          size: const Size(800, 400),
          theme: theme,
          t: 0,
          state: ChannelShaderInteractionState(),
          dark: true,
          base: Colors.black,
          level: ChannelLevel.strong.factor,
          altView: false,
          frameCache: cache,
          retainFboImage: (_) => fail('Frame must be owned by the cache'),
        );
        expect(painted, isTrue);
        final p = r.endRecording();
        final img = await p.toImage(800, 400);
        final bytes = (await img.toByteData())!.buffer.asUint8List();
        img.dispose();
        p.dispose();
        return bytes;
      }

      final before = await draw(hd);
      expect(await draw(eco), orderedEquals(before));
      await eco.ensureLoaded(theme);
      final after = await draw(eco);
      var delta = 0;
      for (int i = 0; i < after.length; i += 4) {
        delta += (before[i] - after[i]).abs();
      }
      expect(delta, greaterThan(100000));
      expect(delta, lessThan(320000 * 24));
    },
  );

  test(
    'native 2K and 4K, portrait, ultrawide and a bounded oversized surface',
    () async {
      hd.retainAtlas(theme);
      addTearDown(() => hd.releaseAtlas(theme));
      await hd.ensureLoaded(theme);
      for (final (width, height, ratio, expected) in [
        (1391, 696, 2.0, const Size(2782, 1392)),
        (1920, 1080, 2.0, const Size(3840, 2160)),
        (1080, 1920, 2.0, const Size(2160, 3840)),
        (1720, 720, 2.0, const Size(3440, 1440)),
        (3840, 1080, 2.0, const Size(4096, 1152)),
        (3200, 3200, 1.0, const Size(2974, 2974)),
      ]) {
        ui.Image? fbo;
        final recorder = ui.PictureRecorder();
        hd.paintWorld(
          canvas: Canvas(recorder),
          size: Size(width.toDouble(), height.toDouble()),
          pixelRatio: ratio,
          theme: theme,
          t: 0,
          state: ChannelShaderInteractionState(),
          dark: true,
          base: Colors.black,
          level: 1,
          altView: false,
          retainFboImage: (img) => fbo = img,
        );
        recorder.endRecording().dispose();
        expect(fbo!.width, expected.width);
        expect(fbo!.height, expected.height);
        fbo!.dispose();
      }
    },
  );
}
