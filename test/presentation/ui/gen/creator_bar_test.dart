import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/ui/gen/creator_bar.dart';
import 'package:nai_launcher/presentation/ui/gen/creator_sequence_controller.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_fixture.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_fixture_editor.dart';

import '../../../helpers/studio_capture_fonts.dart';
import 'gen_test_harness.dart';

class _Session implements CreatorSession {
  final work = <Completer<void>>[];
  int closed = 0;
  @override
  Future<void> next(bool Function() active) {
    if (!active()) throw StateError('Cancelled frame submitted');
    work.add(Completer<void>());
    return work.last.future;
  }

  @override
  void close() {
    closed++;
  }
}

Future<void> _capture(WidgetTester t, String name) async {
  final dir = Platform.environment['CREATOR_SHOTS'];
  if (dir == null) return;
  await t.runAsync(() async {
    final box = t.renderObject<RenderRepaintBoundary>(
      find.byKey(const Key('gen-capture')),
    );
    final image = await box.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(loadStudioCaptureFonts);

  test('inclusive jitter range and nonpositive gap rejection', () {
    final rng = Random(4);
    const plan = CreatorPlan();
    expect(
      {for (var i = 0; i < 1000; i++) plan.sample(rng)},
      {for (var i = 25; i <= 35; i++) i},
    );
    expect(const CreatorPlan(delay: 5, spread: 5).valid, isFalse);
    expect(const CreatorPlan(count: 0).valid, isFalse);
  });

  testWidgets(
    'serialize, wait after save, pause and stop without reviving stale frames',
    (t) async {
      final session = _Session();
      final c = CreatorSequenceController();
      c.start(const CreatorPlan(count: 3, delay: 3, spread: 0), session);
      await t.pump(const Duration(minutes: 1));
      expect(session.work.length, 1);
      c.togglePause();
      session.work.first.complete();
      await t.pump();
      expect(c.done, 1);
      await t.pump(const Duration(seconds: 20));
      expect(c.seconds, 3);
      c.togglePause();
      await t.pump(const Duration(seconds: 2));
      expect(c.seconds, 1);
      await t.pump(const Duration(seconds: 1));
      expect(c.error, isNull);
      expect(session.work.length, 2);
      session.work.last.completeError(StateError('429'));
      await t.pump();
      expect(c.paused, true);
      expect(c.error, '429');
      await t.pump(const Duration(minutes: 3));
      expect(session.work.length, 2);
      c.togglePause();
      expect(session.work.length, 3);
      c.stop();
      expect(session.closed, 1);
      final fresh = _Session();
      c.start(const CreatorPlan(count: 1), fresh);
      session.work.last.complete();
      await t.pump();
      expect(c.done, 0);
      fresh.work.single.complete();
      await t.pump();
      expect(c.running, false);
      expect(fresh.closed, 1);
      c.dispose();
    },
  );

  for (final locale in ['zh', 'en', 'ja', 'ko', 'zh_TW']) {
    testWidgets('creator popover and in-place progress $locale', (t) async {
      final session = _Session();
      final dark = locale != 'en';
      CreatorPlan? plan;
      await pumpGen(
        t,
        data: GenFixture.view(
          dark: dark,
          layout: const GenLayout(leftWidth: 352),
        ),
        slots: GenSlots(
          editor: GenFixtureEditor.builder,
          generateControl: CreatorBar(
            unitCost: 0,
            open: (p, alive) async {
              expect(alive(), isTrue);
              plan = p;
              return session;
            },
          ),
        ),
        window: 1260,
        height: 820,
        locale: locale,
        dark: dark,
      );
      Finder key(String label) => find.byKey(Key(label));
      Future<void> tap(String label) async {
        await t.tap(key(label));
        await t.pump();
        await t.pump(const Duration(milliseconds: 180));
      }

      await tap('creator-sequence-trigger');
      expect(key('creator-sequence-options'), findsOneWidget);
      if (locale == 'zh' || locale == 'en') {
        await _capture(t, 'creator-$locale');
      }
      await t.enterText(key('creator-field-1'), '4');
      await t.pump();
      await tap('creator-start');
      expect(plan, isNull);
      await t.enterText(key('creator-field-1'), '30');
      await tap('creator-0-1');
      await tap('creator-start');
      expect(plan!.count, 21);
      expect(session.work.length, 1);
      session.work.single.complete();
      await t.pump();
      await t.pump(const Duration(milliseconds: 260));
      expect(key('creator-sequence-live'), findsOneWidget);
      if (locale == 'zh') await _capture(t, 'creator-running');
      await tap('creator-pause');
      await t.pump(const Duration(minutes: 2));
      expect(session.work.length, 1);
      await tap('creator-pause');
      if (locale == 'zh') {
        await t.pump(const Duration(seconds: 36));
        expect(session.work, hasLength(2));
        await tap('creator-pause');
        session.work.last.completeError(const CreatorSaveFailure('disk full'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 320));
        expect(find.text('重试保存'), findsOneWidget);
        expect(find.text('已保存 1 / 21'), findsOneWidget);
        await _capture(t, 'creator-retry-save');
      }
      await tap('creator-stop');
      expect(session.closed, 1);
      expect(key('creator-sequence-trigger'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
