import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/game_project.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_canvas_notice.dart';
import 'package:nai_launcher/presentation/ui/game_workshop/art_desk.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_canvas.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_fixture.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_fixture_editor.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_page.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_glyph.dart';

import '../../../helpers/studio_capture_fonts.dart';
import 'gen_test_harness.dart';

class _FakeDesk {
  _FakeDesk({required this.projects, required this.briefs});

  final Map<String, GameProject> projects;
  final List<GameArtBrief> briefs;
  final _events = StreamController<String>.broadcast();
  final _image = GenFixture.images('canvas');

  ArtDesk toDesk({bool current = true}) => ArtDesk(
    events: _events.stream,
    read: () => List.unmodifiable(briefs),
    image: (_) => _image,
    project: (id) => projects[id],
    create: (b) {
      briefs.add(b);
      _events.add(b.id);
    },
    close: (b) {
      briefs.removeWhere((e) => e.id == b.id);
      _events.add(b.id);
    },
    change: (id, fn) {
      final job = briefs.firstWhere((e) => e.id == id);
      fn(job);
      _events.add(id);
    },
    deliver: (map) {
      for (final entry in map.entries) {
        final job = briefs.firstWhere((e) => e.id == entry.key);
        job.deliveries.add(entry.value);
      }
      _events.add('deliver');
    },
    pick: (job, _) async {
      job.offer('img-${job.id}');
      _events.add(job.id);
    },
    current: current,
    leave: (_) {},
  );

  void dispose() => _events.close();
}

bool _isMonochrome(Color color) {
  final r = (color.r * 255).round();
  final g = (color.g * 255).round();
  final b = (color.b * 255).round();
  return (r - g).abs() <= 4 && (g - b).abs() <= 4 && (r - b).abs() <= 4;
}

void main() {
  setUpAll(loadStudioCaptureFonts);

  for (final dark in [true, false]) {
    testWidgets(
      'Proposal A floating ArtTray is monochrome and sits left of actions dark=$dark',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1040, 620);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final p1 = GameProject.blank('十三楼怪谈');
        final p2 = GameProject.blank('落雁渡夜航');
        final j1 = GameArtBrief(
          project: p1.id,
          name: '十三楼深夜走廊',
          role: ArtRole.backdrop,
          target: 'scene-1',
          width: 1216,
          height: 832,
          note: '暗红应急灯、空荡长廊与半掩铁门',
        )..offer('cand-1');
        final j2 = GameArtBrief(
          project: p1.id,
          name: '夜班管理员 · 警觉',
          role: ArtRole.portrait,
          target: 'char-1',
          width: 832,
          height: 1216,
          note: '风衣、手握对讲机、微侧眼神',
        );
        final j3 = GameArtBrief(
          project: p1.id,
          name: '值班室旧收音机',
          role: ArtRole.resource,
          width: 1024,
          height: 1024,
          note: '泛黄刻度盘与指示灯',
        )
          ..offer('cand-3')
          ..deliveries.add('cand-3');
        final j4 = GameArtBrief(
          project: p2.id,
          name: '落雁渡江雾栈桥',
          role: ArtRole.cover,
          width: 1216,
          height: 832,
        );
        final fake = _FakeDesk(
          projects: {p1.id: p1, p2.id: p2},
          briefs: [j1, j2, j3, j4],
        );
        addTearDown(fake.dispose);

        Future<void> capture(String name) async {
          await tester.runAsync(() async {
            final boundary =
                tester
                        .element(find.byKey(const Key('gen-capture')))
                        .findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await boundary.toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            image.dispose();
            final file = File(
              '.dart_tool/art-tray-floating-20261221/$name.png',
            );
            file.parent.createSync(recursive: true);
            file.writeAsBytesSync(bytes!.buffer.asUint8List());
          });
        }

        await tester.pumpWidget(
          genApp(
            GenHost(
              data: GenFixture.view(),
              actions: GenActions.logging((_) {}),
              slots: GenSlots(
                editor: GenFixtureEditor.builder,
                artTray: ArtTray(desk: fake.toDesk()),
              ),
              child: const GenCanvas(),
            ),
            dark: dark,
          ),
        );
        await precacheGen(tester, [
          for (final t in GenFixture.view().canvas.focus!.tiles) ...[
            ?t.image,
          ],
          fake._image,
        ]);

        final pill = find.byKey(const Key('art-tray'));
        final actions = find.byKey(const Key('gen-bar-actions'));
        expect(pill, findsOneWidget);
        expect(actions, findsOneWidget);
        expect(find.byKey(const Key('art-tray-panel')), findsNothing);
        expect(find.text('1 / 3'), findsOneWidget);

        // Verify trigger sits immediately to the left of actions bar, aligned.
        final pillRect = tester.getRect(pill);
        final actionsRect = tester.getRect(actions);
        expect(pillRect.right, lessThan(actionsRect.left));
        expect(pillRect.center.dy, closeTo(actionsRect.center.dy, 1.0));

        // Verify monochrome glyph on collapsed pill.
        final c = UiColors.of(tester.element(pill));
        for (final glyph in tester.widgetList<UiGlyph>(
          find.descendant(of: pill, matching: find.byType(UiGlyph)),
        )) {
          expect(
            _isMonochrome(glyph.color ?? c.ink),
            isTrue,
            reason: 'Expected monochrome pill glyph, got ${glyph.color}',
          );
        }

        await capture('collapsed-${dark ? 'dark' : 'light'}');

        // Expand tray and check floating geometry + batch highlight monochrome.
        await tapKey(tester, 'art-tray');
        final panel = find.byKey(const Key('art-tray-panel'));
        expect(panel, findsOneWidget);
        final panelRect = tester.getRect(panel);
        expect(panelRect.bottom, lessThanOrEqualTo(actionsRect.top - 7));

        await tapKey(tester, 'art-in-batch-${j1.id}');
        expect(find.byKey(const Key('art-batch')), findsOneWidget);

        for (final glyph in tester.widgetList<UiGlyph>(
          find.descendant(of: panel, matching: find.byType(UiGlyph)),
        )) {
          expect(
            _isMonochrome(glyph.color ?? c.ink),
            isTrue,
            reason: 'Expected monochrome panel glyph, got ${glyph.color}',
          );
        }

        await capture('expanded-${dark ? 'dark' : 'light'}');

        // Close via close button.
        await tapKey(tester, 'art-tray-close');
        expect(panel, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Empty canvas keeps ArtTray at bottom-right, avoids canvasNotice, and hides when TickerMode disabled',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(960, 560);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final p = GameProject.blank('十三楼怪谈');
      final j = GameArtBrief(
        project: p.id,
        name: '十三楼深夜走廊',
        role: ArtRole.backdrop,
        target: 'scene-1',
        width: 1216,
        height: 832,
      );
      final fake = _FakeDesk(projects: {p.id: p}, briefs: [j]);
      addTearDown(fake.dispose);
      final visible = ValueNotifier(true);
      addTearDown(visible.dispose);

      await tester.pumpWidget(
        genApp(
          ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (_, on, child) => TickerMode(enabled: on, child: child!),
            child: GenHost(
              data: GenFixture.empty(),
              actions: GenActions.logging((_) {}),
              slots: GenSlots(
                editor: GenFixtureEditor.builder,
                artTray: ArtTray(desk: fake.toDesk(current: false)),
                canvasNotice: AgentCanvasNotice(
                  id: 'empty-art',
                  at: DateTime.now(),
                  client: 'Studio',
                  title: '外部出图已就绪',
                  onView: () {},
                ),
              ),
              child: const GenCanvas(),
            ),
          ),
          dark: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('gen-bar-info')), findsNothing);
      expect(find.byKey(const Key('gen-bar-actions')), findsNothing);
      final pill = find.byKey(const Key('art-tray'));
      final notice = find.byKey(const Key('agent-canvas-notice'));
      expect(pill, findsOneWidget);
      expect(notice, findsOneWidget);
      expect(tester.getRect(pill).overlaps(tester.getRect(notice)), isFalse);
      expect(tester.getRect(pill).right, greaterThan(840));

      await tapKey(tester, 'art-tray');
      expect(find.byKey(const Key('art-tray-panel')), findsOneWidget);

      // Switching tabs / opening viewer sets TickerMode(enabled: false):
      visible.value = false;
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('art-tray-panel')), findsNothing);

      visible.value = true;
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('art-tray-panel')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
