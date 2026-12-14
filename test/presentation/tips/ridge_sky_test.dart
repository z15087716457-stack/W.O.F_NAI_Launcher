import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/ui/kit/studio_engraving.dart';
import 'package:nai_launcher/presentation/ui/writing_studio/ridge_sky.dart';

void main() {
  test('time gates are local and the normal landscape is the default', () {
    expect(RidgeSky.choose(DateTime(2026, 4, 11, 13), 0), RidgeSky.clear);
    expect(RidgeSky.choose(DateTime(2026, 4, 11, 7), 2), RidgeSky.dawn);
    expect(RidgeSky.choose(DateTime(2026, 4, 11, 23), 2), RidgeSky.meteor);
    expect(RidgeSky.choose(DateTime(2026, 12, 11, 13), 2), RidgeSky.snow);
    expect(
      RidgeSky.choose(DateTime(2026, 12, 31, 23), 99),
      RidgeSky.celebration,
    );
    expect(RidgeSky.choose(DateTime(2026, 1, 2, 13), 99), RidgeSky.clear);
  });

  testWidgets(
    'sky effects settle, preserve layout and respect reduced motion',
    (tester) async {
      final boundary = GlobalKey();
      const ink = Color(0xffe2bc86);
      const asset = AssetImage('assets/images/writing_ridge_1.png');
      Widget demo(bool still) => MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: boundary,
              child: ColoredBox(
                color: const Color(0xff111111),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final sky in RidgeSky.values.skip(1))
                      RidgeSkyArt(
                        sky: sky,
                        color: ink,
                        child: const Image(
                          image: asset,
                          width: 410,
                          height: 125,
                          fit: BoxFit.contain,
                          color: ink,
                        ),
                      ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final subject in StudioEngraving.values)
                          for (final tier
                              in subject == StudioEngraving.portal
                                  ? [1]
                                  : [1, 2, 3])
                            StudioPrint(ink: ink, subject: subject, tier: tier),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(demo(true));
      await tester.runAsync(
        () => precacheImage(asset, boundary.currentContext!),
      );
      await tester.pumpAndSettle();
      final before = tester.getSize(find.byKey(boundary));
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpWidget(demo(false));
      await tester.pump(const Duration(milliseconds: 1290));
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      expect(tester.getSize(find.byKey(boundary)), before);
      if (Platform.environment['CAPTURE_TIPS'] == '1') {
        await tester.runAsync(() async {
          final obj =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await obj.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File('.dart_tool/tips-captures/sky.png');
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      await tester.pump(const Duration(seconds: 6));
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.takeException(), isNull);
    },
  );
}
