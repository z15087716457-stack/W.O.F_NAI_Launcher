import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/services/anlas_calculator.dart';
import 'package:nai_launcher/core/utils/editor_compression_utils.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/tools/tools_contract.dart';
import 'package:nai_launcher/presentation/ui/tools/tools_editor.dart';
import 'package:nai_launcher/presentation/ui/tools/tools_parts.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/core/edit_image_actions.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/core/editor_state.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/core/history_manager.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/core/input_handler.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/export/image_exporter_new.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/layers/layer.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/layers/layer_manager.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/tools/fill_tool.dart';
import 'package:nai_launcher/presentation/wiring/tools_editor_layer_actions.dart';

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

Widget _toolsApp(Widget child) => MaterialApp(
  theme: GeistTheme.light,
  locale: const Locale('en'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: Scaffold(body: child),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('C04 (#57): straight/premultiplied RGBA and locked layer guard', () {
    test(
      'premultiplyRgbaBytes preserves opaque and zeroes transparent RGB',
      () {
        final input = Uint8List.fromList([
          240, 80, 40, 255, // opaque
          200, 100, 50, 128, // semi-transparent
          123, 45, 67, 0, // transparent
        ]);
        final out = premultiplyRgbaBytes(input);
        expect(out.sublist(0, 4), [240, 80, 40, 255]);
        expect(out[4], (200 * 128 + 127) ~/ 255);
        expect(out[5], (100 * 128 + 127) ~/ 255);
        expect(out[6], (50 * 128 + 127) ~/ 255);
        expect(out[7], 128);
        expect(out.sublist(8, 12), [0, 0, 0, 0]);
      },
    );

    test(
      'exportMergedRgba + PNG encode twice keeps semi-transparent RGB straight',
      () async {
        final manager = LayerManager();
        final layer = manager.addLayer(name: 'semi');
        final straight = Uint8List.fromList([240, 80, 40, 128]);
        layer.setBaseImageSync(await _decodeRgba(straight, 1, 1), null);

        final raw1 = await ImageExporterNew.exportMergedRgba(
          manager,
          const Size(1, 1),
          transparentBackground: true,
        );
        final png1 = await EditorCompressionEncoder.encodeRgbaPngAsync(
          raw1,
          targetWidth: 1,
          targetHeight: 1,
        );
        final decoded1 = img.decodePng(png1)!;
        final p1 = decoded1.getPixel(0, 0);
        expect((p1.r.toInt() - 240).abs(), lessThanOrEqualTo(2));
        expect((p1.g.toInt() - 80).abs(), lessThanOrEqualTo(2));
        expect((p1.b.toInt() - 40).abs(), lessThanOrEqualTo(2));
        expect(p1.a.toInt(), 128);

        // Re-import and export a second time; RGB must not halve toward zero.
        final layer2 = Layer(name: 'semi2');
        await layer2.setBaseImage(png1);
        final manager2 = LayerManager();
        final added = manager2.addLayer(name: 'semi2');
        added.setBaseImageSync(layer2.baseImage!.clone(), png1);
        layer2.dispose();
        final raw2 = await ImageExporterNew.exportMergedRgba(
          manager2,
          const Size(1, 1),
          transparentBackground: true,
        );
        final png2 = await EditorCompressionEncoder.encodeRgbaPngAsync(
          raw2,
          targetWidth: 1,
          targetHeight: 1,
        );
        final decoded2 = img.decodePng(png2)!;
        final p2 = decoded2.getPixel(0, 0);
        expect((p2.r.toInt() - 240).abs(), lessThanOrEqualTo(4));
        expect((p2.g.toInt() - 80).abs(), lessThanOrEqualTo(4));
        expect((p2.b.toInt() - 40).abs(), lessThanOrEqualTo(4));
        expect(p2.a.toInt(), 128);

        manager.dispose();
        manager2.dispose();
      },
    );

    test(
      'FillTool preserves untouched semi-transparent pixels and respects locked source layer',
      () async {
        final state = EditorState(inpaint: false);
        state.initNewCanvas(const Size(2, 1));
        final layer = state.layerManager.activeLayer!;
        final initial = Uint8List.fromList([
          200, 100, 50, 128, // left (untouched)
          10, 20, 30, 255, // right (filled)
        ]);
        layer.setBaseImageSync(await _decodeRgba(initial, 2, 1), null);
        state.setForegroundColor(const Color(0xFF00FF00));

        // Locked source layer rejects both ReplaceEditRasterAction and FillTool.
        state.lockedSourceLayerId = layer.id;
        final fill = FillTool();
        fill.onPointerDown(
          const PointerDownEvent(position: Offset(1.5, 0.5)),
          state,
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(state.historyManager.canUndo, isFalse);

        final replacement = await _decodeRgba(
          Uint8List.fromList([0, 0, 0, 255, 0, 0, 0, 255]),
          2,
          1,
        );
        ReplaceEditRasterAction(
          layerId: layer.id,
          image: replacement,
          description: 'blocked',
        ).execute(state);
        expect(state.layerManager.activeLayer!.baseImage, isNotNull);

        // Unlock and fill only right pixel; left pixel stays intact.
        state.lockedSourceLayerId = null;
        fill.onPointerDown(
          const PointerDownEvent(position: Offset(1.5, 0.5)),
          state,
        );
        for (var i = 0; i < 40 && !state.historyManager.canUndo; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(state.historyManager.canUndo, isTrue);
        final after = await state.layerManager.activeLayer!.baseImage!
            .toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        final px = after!.buffer.asUint8List();
        expect((px[0] - 200).abs(), lessThanOrEqualTo(2));
        expect((px[1] - 100).abs(), lessThanOrEqualTo(2));
        expect((px[2] - 50).abs(), lessThanOrEqualTo(2));
        expect(px[3], 128);
        expect(px.sublist(4, 8), [0, 255, 0, 255]);

        state.dispose();
      },
    );
  });

  group('C05 (#58): mask merge preserves boundary bytes for FillTool', () {
    test(
      'toolsMergeLayers writes mask baseImageBytes and blocks invalid merges',
      () async {
        final state = EditorState(inpaint: true);
        state.initNewCanvas(const Size(10, 10));
        final bottom = state.layerManager.activeLayer!;
        bottom.inpaintMask = true;
        final top = state.layerManager.addLayer(name: 'mask2');
        top.inpaintMask = true;

        final imgA = img.Image(width: 10, height: 10, numChannels: 4);
        for (var x = 0; x < 10; x++) {
          imgA.setPixelRgba(x, 5, 255, 255, 255, 255);
        }
        final bytesA = Uint8List.fromList(img.encodePng(imgA));
        await bottom.setBaseImage(bytesA);

        final imgB = img.Image(width: 10, height: 10, numChannels: 4);
        for (var y = 0; y < 10; y++) {
          imgB.setPixelRgba(5, y, 255, 255, 255, 255);
        }
        final bytesB = Uint8List.fromList(img.encodePng(imgB));
        await top.setBaseImage(bytesB);

        // Cross-type merge rejected.
        top.inpaintMask = false;
        expect(toolsMergeLayers(state, top, bottom), isFalse);
        expect(state.layerManager.layerCount, 2);

        // Matching mask merge writes readable baseImageBytes containing both.
        top.inpaintMask = true;
        expect(toolsMergeLayers(state, top, bottom), isTrue);
        expect(state.layerManager.layerCount, 1);
        expect(bottom.baseImageBytes, isNotNull);
        final hardMask = bottom.toHardEdgeBaseMask();
        expect(hardMask, isNotNull);
        final decoded = img.decodePng(hardMask!.bytes)!;
        expect(decoded.getPixel(2, 5).a.toInt(), greaterThan(8));
        expect(decoded.getPixel(5, 2).a.toInt(), greaterThan(8));
        expect(decoded.getPixel(1, 1).a.toInt(), 0);

        // Unreadable mask layer fails closed.
        final broken = state.layerManager.addLayer(name: 'broken');
        broken.inpaintMask = true;
        broken.setBaseImageSync(
          await _decodeRgba(Uint8List(10 * 10 * 4), 10, 10),
          null,
        );
        expect(toolsMergeLayers(state, broken, bottom), isFalse);
        expect(state.layerManager.layerCount, 2);

        state.dispose();
      },
    );
  });

  group('C06 (#59): shared bottom-to-top compositing layer order', () {
    test('compositingImageLayers excludes hidden and mask layers in order', () {
      final manager = LayerManager();
      final source = manager.addLayer(name: 'source');
      final modelA = manager.addLayer(name: '3d-blue');
      final hidden = manager.addLayer(name: '3d-hidden')..visible = false;
      final mask = manager.addLayer(name: 'mask')..inpaintMask = true;
      final modelB = manager.addLayer(name: '3d-green');

      expect(manager.compositingImageLayers().map((l) => l.id).toList(), [
        source.id,
        modelA.id,
        modelB.id,
      ]);
      expect(hidden.visible, isFalse);
      expect(mask.inpaintMask, isTrue);
      manager.dispose();
    });
  });

  group('C03 (#61): clearing focus region is undoable and redoable', () {
    test('SetInpaintFocusAction and Esc handler record undo/redo history', () {
      final state = EditorState(inpaint: true);
      state.initNewCanvas(const Size(512, 512));
      const region = Rect.fromLTWH(64, 96, 256, 192);
      state.setInpaintFocusRegion(region);
      expect(state.inpaintFocusRegion, region);

      state.historyManager.execute(
        SetInpaintFocusAction(before: region, after: null),
        state,
      );
      expect(state.inpaintFocusRegion, isNull);
      expect(state.historyManager.canUndo, isTrue);

      state.historyManager.undo(state);
      expect(state.inpaintFocusRegion, region);
      expect(state.historyManager.canRedo, isTrue);

      state.historyManager.redo(state);
      expect(state.inpaintFocusRegion, isNull);

      // Esc path records undoable action too.
      state.historyManager.undo(state);
      expect(state.inpaintFocusRegion, region);
      final focusNode = FocusNode();
      final input = InputHandler(
        state: state,
        focusNode: focusNode,
        onStateChanged: () {},
      );
      final result = input.handleKeyEvent(
        focusNode,
        const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.escape,
          logicalKey: LogicalKeyboardKey.escape,
          timeStamp: Duration.zero,
        ),
      );
      expect(result, KeyEventResult.handled);
      expect(state.inpaintFocusRegion, isNull);
      state.historyManager.undo(state);
      expect(state.inpaintFocusRegion, region);

      focusNode.dispose();
      state.dispose();
    });
  });

  group('B02 (#62): outpaint preview size and negative cost guard', () {
    testWidgets('ToolsPrice and ToolsButtonCost never show negative cost', (
      t,
    ) async {
      await t.pumpWidget(
        _toolsApp(
          const Column(
            children: [
              ToolsPrice(cost: AnlasCalculator.invalidCost),
              ToolsButtonCost(AnlasCalculator.invalidCost),
            ],
          ),
        ),
      );
      expect(find.textContaining('-3'), findsNothing);
      expect(find.text('—'), findsNWidgets(2));
      expect(
        const ToolsInpaintInfo(
          hasEffectiveMask: true,
          costInvalid: true,
        ).canApplyAndGenerate,
        isFalse,
      );
    });

    testWidgets(
      'expand bar displays adapted request size and ratio only when scaled',
      (t) async {
        const scaled = ToolsEditorData(
          mode: ToolsEditorMode.inpaint,
          width: 1024,
          height: 1024,
          expanding: true,
          expand: ToolsExpand(right: 1024, bottom: 1024),
          inpaint: ToolsInpaintInfo(requestWidth: 896, requestHeight: 896),
        );
        await t.pumpWidget(
          _toolsApp(
            ToolsEditorPage(
              data: scaled,
              actions: ToolsEditorActions.logging((_) {}),
              slots: ToolsEditorSlots(canvas: (_) => const SizedBox()),
            ),
          ),
        );
        expect(
          find.text('1024×1024 → 2048×2048 → 896×896 (44%)'),
          findsOneWidget,
        );

        const compatible = ToolsEditorData(
          mode: ToolsEditorMode.inpaint,
          width: 1024,
          height: 1024,
          expanding: true,
          expand: ToolsExpand(right: 512),
          inpaint: ToolsInpaintInfo(requestWidth: 1536, requestHeight: 1024),
        );
        await t.pumpWidget(
          _toolsApp(
            ToolsEditorPage(
              data: compatible,
              actions: ToolsEditorActions.logging((_) {}),
              slots: ToolsEditorSlots(canvas: (_) => const SizedBox()),
            ),
          ),
        );
        expect(find.text('1024×1024 → 1536×1024'), findsOneWidget);
      },
    );
  });
}
