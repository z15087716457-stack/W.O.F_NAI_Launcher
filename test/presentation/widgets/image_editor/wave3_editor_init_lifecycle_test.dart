import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/app_theme.dart';
import 'package:nai_launcher/presentation/ui/tools/tools_editor.dart';
import 'package:nai_launcher/core/utils/editor_compression_utils.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/core/edit_image_actions.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/core/editor_state.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/export/image_exporter_new.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/image_editor_screen.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/layers/layer.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/layers/layer_manager.dart';
import 'package:nai_launcher/presentation/wiring/tools_editor_layer_actions.dart';

import '../../../helpers/studio_capture_fonts.dart';

Future<ui.Image> _decodeRgba(Uint8List straightBytes, int w, int h) {
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    premultiplyRgbaBytes(straightBytes),
    w,
    h,
    ui.PixelFormat.rgba8888,
    c.complete,
  );
  return c.future;
}

Uint8List _solidPng(int width, int height, int r, int g, int b, int a) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(r, g, b, a));
  return Uint8List.fromList(img.encodePng(image));
}

Future<void> _step(WidgetTester t) async {
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 14)),
  );
  await t.pump(const Duration(milliseconds: 25));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Uint8List largePng;
  late Uint8List smallPngA;
  late Uint8List smallPngB;

  setUpAll(() async {
    await loadStudioCaptureFonts();
    root = await Directory.systemTemp.createTemp('wave3-c11-c06-');
    Hive.init(root.path);
    await Hive.openBox(StorageKeys.settingsBox);
    largePng = _solidPng(1536, 1536, 10, 150, 210, 255);
    smallPngA = _solidPng(128, 128, 220, 40, 30, 255);
    smallPngB = _solidPng(128, 128, 30, 200, 90, 255);
  });

  tearDownAll(() async {
    await Hive.close();
    if (root.existsSync()) {
      await root.delete(recursive: true);
    }
  });

  group('C11 (#79): ImageEditorScreen async decode lifecycle & disposal', () {
    for (final timing in ['firstframe', 'back', 'replace', 'corrupt-back']) {
      testWidgets('exiting during async decode ($timing) throws no errors', (
        t,
      ) async {
        t.view.physicalSize = const Size(1440, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        final nav = GlobalKey<NavigatorState>();
        await t.pumpWidget(
          MaterialApp(
            navigatorKey: nav,
            theme: AppTheme.getTheme(AppStyle.geist, Brightness.light),
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const SizedBox(),
          ),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 20));

        final initial = timing == 'corrupt-back'
            ? Uint8List.fromList([1, 2, 3, 4, 5])
            : largePng;
        nav.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => ImageEditorScreen(
              initialImage: initial,
              mode: ImageEditorMode.edit,
              debugDisableDropRegion: true,
            ),
          ),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 20));

        if (timing == 'back' || timing == 'corrupt-back') {
          await t.binding.handlePopRoute();
        } else if (timing == 'replace') {
          nav.currentState!.pushReplacement(
            MaterialPageRoute<void>(
              builder: (_) => ImageEditorScreen(
                key: const ValueKey('second-editor'),
                initialImage: smallPngB,
                mode: ImageEditorMode.edit,
                debugDisableDropRegion: true,
              ),
            ),
          );
        } else {
          await t.pumpWidget(const SizedBox.shrink());
        }

        for (var i = 0; i < 40; i++) {
          await _step(t);
        }

        expect(
          t.takeException(),
          isNull,
          reason:
              'stale async decode callbacks must not mutate disposed editors',
        );
        if (timing == 'replace') {
          expect(find.byKey(const ValueKey('second-editor')), findsOneWidget);
          expect(find.byType(ToolsEditorPage), findsOneWidget);
        }
      });
    }

    test(
      'LayerManager.addLayerFromImage aborts without mutating when invalidated or disposed',
      () async {
        final manager = LayerManager();
        var alive = false;
        final skipped = await manager.addLayerFromImage(
          smallPngA,
          name: 'stale',
          isAlive: () => alive,
        );
        expect(skipped, isNull);
        expect(manager.layerCount, 0);

        alive = true;
        final kept = await manager.addLayerFromImage(
          smallPngA,
          name: 'active',
          isAlive: () => alive,
        );
        expect(kept, isNotNull);
        expect(manager.layerCount, 1);

        var notifications = 0;
        manager.addListener(() => notifications++);
        manager.dispose();
        final afterDispose = await manager.addLayerFromImage(
          smallPngB,
          name: 'after-dispose',
        );
        expect(afterDispose, isNull);
        expect(notifications, 0);
      },
    );
  });

  group('C06 (#59): pixel-level preview vs export compositing parity', () {
    test(
      'compositingImageLayers produces identical pixels for preview and export with overlapping semi-transparent and hidden layers',
      () async {
        const size = Size(4, 4);
        final manager = LayerManager();

        // Layer 0 (bottom): opaque red source
        final source = manager.addLayer(name: 'source');
        source.setBaseImageSync(
          await _decodeRgba(
            Uint8List.fromList(
              List.filled(16, [220, 40, 30, 255]).expand((e) => e).toList(),
            ),
            4,
            4,
          ),
          null,
        );

        // Layer 1 (middle): semi-transparent blue covering entire 4x4
        final modelBlue = manager.addLayer(name: '3d-blue');
        modelBlue.setBaseImageSync(
          await _decodeRgba(
            Uint8List.fromList(
              List.filled(16, [20, 60, 230, 128]).expand((e) => e).toList(),
            ),
            4,
            4,
          ),
          null,
        );

        // Layer 2 (top): opaque green covering bottom-right 2x2 only
        final greenBuf = Uint8List(4 * 4 * 4);
        for (var y = 2; y < 4; y++) {
          for (var x = 2; x < 4; x++) {
            final i = (y * 4 + x) * 4;
            greenBuf[i] = 30;
            greenBuf[i + 1] = 200;
            greenBuf[i + 2] = 60;
            greenBuf[i + 3] = 255;
          }
        }
        final modelGreen = manager.addLayer(name: '3d-green');
        modelGreen.setBaseImageSync(await _decodeRgba(greenBuf, 4, 4), null);

        // Hidden yellow layer (must never appear in either pass)
        final hidden = manager.addLayer(name: '3d-hidden')..visible = false;
        hidden.setBaseImageSync(
          await _decodeRgba(
            Uint8List.fromList(
              List.filled(16, [250, 230, 20, 255]).expand((e) => e).toList(),
            ),
            4,
            4,
          ),
          null,
        );

        // Mask layer (must never appear in compositingImageLayers)
        final mask = manager.addLayer(name: 'mask')..inpaintMask = true;
        mask.setBaseImageSync(
          await _decodeRgba(
            Uint8List.fromList(
              List.filled(16, [255, 255, 255, 255]).expand((e) => e).toList(),
            ),
            4,
            4,
          ),
          null,
        );

        Future<Uint8List> renderPass({required bool withCache}) async {
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          for (final layer in manager.compositingImageLayers()) {
            if (withCache) {
              layer.renderWithCache(
                canvas,
                size,
                filterQuality: FilterQuality.none,
              );
            } else {
              layer.render(canvas, size, filterQuality: FilterQuality.none);
            }
          }
          final picture = recorder.endRecording();
          final image = await picture.toImage(4, 4);
          picture.dispose();
          final data = await image.toByteData(
            format: ui.ImageByteFormat.rawStraightRgba,
          );
          image.dispose();
          return data!.buffer.asUint8List();
        }

        final previewPixels = await renderPass(withCache: true);
        final exportPixels = await renderPass(withCache: false);

        expect(previewPixels, exportPixels);

        // Overlap pixel (3,3) must be top green layer (not blue or red or yellow)
        const overlap = (3 * 4 + 3) * 4;
        expect(exportPixels.sublist(overlap, overlap + 4), [30, 200, 60, 255]);

        // Non-overlap pixel (0,0) must be semi-transparent blue blended over red
        expect(exportPixels[0], lessThan(130)); // blended down from 220
        expect(exportPixels[2], greaterThan(100)); // blended up from 30
        expect(exportPixels[3], 255);

        manager.dispose();
      },
    );

    test(
      'toolsMergeLayers preserves top/bottom opacity and blendMode and matches export PNG bytes',
      () async {
        const size = Size(4, 4);
        final state = EditorState(inpaint: false);
        state.initNewCanvas(size);

        final bottom = state.layerManager.activeLayer!;
        bottom
          ..opacity = 0.8
          ..blendMode = LayerBlendMode.normal;
        bottom.setBaseImageSync(
          await _decodeRgba(
            Uint8List.fromList(
              List.filled(16, [220, 80, 40, 255]).expand((e) => e).toList(),
            ),
            4,
            4,
          ),
          null,
        );

        final top = state.layerManager.addLayer(name: '3d-ref-top')
          ..opacity = 0.5
          ..blendMode = LayerBlendMode.multiply;
        final topPixels = Uint8List(4 * 4 * 4);
        for (var y = 0; y < 4; y++) {
          for (var x = 0; x < 4; x++) {
            final i = (y * 4 + x) * 4;
            if (x >= 2 && y >= 2) {
              topPixels[i] = 60;
              topPixels[i + 1] = 200;
              topPixels[i + 2] = 180;
              topPixels[i + 3] = 255;
            }
          }
        }
        top.setBaseImageSync(await _decodeRgba(topPixels, 4, 4), null);

        Future<Uint8List> exportPngStraight() async {
          final raw = await ImageExporterNew.exportMergedRgba(
            state.layerManager,
            size,
            transparentBackground: true,
          );
          final png = await EditorCompressionEncoder.encodeRgbaPngAsync(
            raw,
            targetWidth: 4,
            targetHeight: 4,
          );
          final decoded = img.decodePng(png)!;
          final out = Uint8List(4 * 4 * 4);
          var idx = 0;
          for (var y = 0; y < 4; y++) {
            for (var x = 0; x < 4; x++) {
              final p = decoded.getPixel(x, y);
              out[idx++] = p.r.toInt();
              out[idx++] = p.g.toInt();
              out[idx++] = p.b.toInt();
              out[idx++] = p.a.toInt();
            }
          }
          return out;
        }

        final beforeMerge = await exportPngStraight();

        final action = ToolsEditorLayerAction(
          (s) => expect(toolsMergeLayers(s, top, bottom), isTrue),
          description: 'Merge 3D layers',
        );
        state.historyManager.execute(action, state);

        expect(state.layerManager.layerCount, 1);
        final mergedLayer = state.layerManager.activeLayer!;
        expect(mergedLayer.opacity, 1.0);
        expect(mergedLayer.blendMode, LayerBlendMode.normal);

        final afterMerge = await exportPngStraight();
        for (var i = 0; i < beforeMerge.length; i++) {
          expect(
            (afterMerge[i] - beforeMerge[i]).abs(),
            lessThanOrEqualTo(2),
            reason: 'byte mismatch at index $i after merge',
          );
        }

        // Undo restores both layers along with original opacity and blendMode.
        state.historyManager.undo(state);
        expect(state.layerManager.layerCount, 2);
        expect(state.layerManager.layers[0].opacity, 0.8);
        expect(state.layerManager.layers[1].opacity, 0.5);
        expect(state.layerManager.layers[1].blendMode, LayerBlendMode.multiply);

        final afterUndo = await exportPngStraight();
        expect(afterUndo, beforeMerge);

        state.dispose();
      },
    );
  });
}
