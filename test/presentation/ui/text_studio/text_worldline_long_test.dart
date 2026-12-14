import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/orbit_style.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/presentation/ui/game_workshop/orbit_map.dart';
import 'package:nai_launcher/presentation/ui/game_workshop/visit_tree.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_worldline_dialog.dart';

import '../../../fixtures/ash_sea.dart';
import '../../../helpers/studio_capture_fonts.dart';
import '../../../helpers/uiux_frontend_capture.dart';

void main() {
  setUpAll(() async {
    await loadStudioCaptureFonts();
    await (FontLoader(
      'Cormorant Garamond',
    )..addFont(rootBundle.load('assets/fonts/CormorantGaramond.ttf'))).load();
    await (FontLoader(
      'Noto Serif SC',
    )..addFont(rootBundle.load('assets/fonts/NotoSerifSC.ttf'))).load();
  });
  testWidgets(
    'A12 folded RP map finds, renames and compares a fork after a thousand turns',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final story = ashSeaWithForks();
      var saved = story.timeline;
      var style = const OrbitStyle();
      final resumed = <String>[];
      const canvas = Key('long-map');
      Future<void> open({bool light = false}) async {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: light ? GeistTheme.light : GeistTheme.dark,
            home: Scaffold(
              body: RepaintBoundary(
                key: canvas,
                child: Center(
                  child: TextWorldlineDialog(
                    story: story.copyWith(timeline: saved),
                    onMark: (b, s) => saved = saved.mark(b, s),
                    onRename: (b, s) => saved = saved.mark(b, s, route: true),
                    resume: (b) async {
                      resumed.add(b.id);
                      return false;
                    },
                    orbit: (
                      read: () => style,
                      save: (s) => style = s,
                      loadFile: () async => null,
                      saveFile: (s) async {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> snap(String name) => captureUiuxRegion(
        tester,
        find.byKey(canvas),
        name,
        Offset.zero & tester.view.physicalSize,
      );
      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      Finder input(Key k) => find.descendant(
        of: find.byKey(k),
        matching: find.byType(EditableText),
      );
      Future<void> search(String term) async {
        await tester.enterText(input(const Key('rp-search')), term);
        await tester.pumpAndSettle();
      }

      Finder node(int i) => find.byKey(ValueKey('orbit-node-a$i'));
      final nodes = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('orbit-node-'),
      );
      Finder result(String term) => find
          .descendant(
            of: find.byType(VisitTree<String>),
            matching: find.text(term),
          )
          .first;
      await open();
      expect(node(1000), findsOneWidget);
      expect(nodes.evaluate().length, lessThan(40));
      await snap('rp-long');
      final map = find.byType(OrbitMap<String>);
      final start = tester.getCenter(node(1000)).dx;
      await tester.dragFrom(
        tester.getCenter(map) + const Offset(0, 70),
        const Offset(-295, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getCenter(node(1000)).dx, lessThan(start - 210));
      tester.view.physicalSize = const Size(754, 641);
      await tester.pumpAndSettle();
      await snap('rp-map-resize');
      final chart = tester.getRect(map), current = tester.getRect(node(1000));
      expect(current.left, greaterThanOrEqualTo(chart.left));
      expect(current.right, lessThanOrEqualTo(chart.right));
      tester.view.physicalSize = const Size(1440, 900);
      await tester.pumpAndSettle();
      await tap(find.byTooltip('星轨外观'));
      await tap(find.byKey(const ValueKey('orbit-up')));
      await tap(find.text('应用'));
      expect(style.direction, OrbitDirection.up);
      await search('留在港口');
      await snap('rp-find');
      await tap(result('留在港口'));
      await snap('rp-fork');
      expect(
        (tester.getCenter(node(50)).dx - tester.getCenter(node(1050)).dx).abs(),
        lessThan(200),
      );
      expect(find.byKey(const ValueKey('memo-a50:0')), findsOneWidget);
      expect(node(50), findsOneWidget);
      await tap(node(1050));
      await tap(find.byTooltip('修改路线名'));
      await tester.enterText(input(const Key('route-name')), '守灯人');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(saved.routes, {'a1050': '守灯人'});
      await tap(find.text('对照'));
      await tap(find.byTooltip('回到分叉点'));
      expect(node(50), findsOneWidget);
      expect(find.text('守灯人'), findsWidgets);
      await snap('rp-dual');
      await tap(find.text('结束对照'));
      await tester.enterText(input(const ValueKey('memo-a50:0')), '');
      await tester.pumpAndSettle();
      expect(saved.notes, hasLength(3));
      expect(saved.frames, hasLength(1004));
      await tester.pumpWidget(const SizedBox.shrink());
      saved = TextWorldline.fromJson(jsonDecode(jsonEncode(saved)));
      await open(light: true);
      await search('守灯人');
      await tap(result('守灯人'));
      expect(find.byKey(const ValueKey('memo-a1050:0')), findsOneWidget);
      await tap(find.byTooltip('展开全部'));
      expect(nodes.evaluate().length, lessThan(40));
      await snap('rp-unfold');
      tester.view.physicalSize = const Size(385, 690);
      await tester.pumpAndSettle();
      await snap('rp-unfold-385');
      await tap(find.byTooltip('当前进度'));
      expect(node(1000), findsOneWidget);
      expect(story.blocks.last.id, 'a1000');
      expect(resumed, isEmpty);
    },
  );
}
