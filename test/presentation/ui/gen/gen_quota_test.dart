import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_fixture.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_fixture_editor.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_page.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_battery.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/wiring/opus_battery_mapping.dart';

import '../../../helpers/studio_capture_fonts.dart';
import '../../../helpers/uiux_frontend_capture.dart';
import 'gen_test_harness.dart';

Future<TestGesture> _hover(WidgetTester t, Finder target) async {
  final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  await mouse.moveTo(t.getCenter(target));
  await t.pump(const Duration(milliseconds: 350));
  await t.pump(const Duration(milliseconds: 50));
  return mouse;
}

Future<void> _leave(WidgetTester t, TestGesture mouse) async {
  await mouse.moveTo(Offset.zero);
  await t.pump(const Duration(milliseconds: 200));
  await mouse.removePointer();
  await t.pumpAndSettle();
}

void main() {
  setUpAll(loadStudioCaptureFonts);
  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('relay estimate and unknown balance / $locale', (t) async {
      final l = lookupAppLocalizations(locale);
      await pumpGen(
        t,
        window: 1100,
        height: 700,
        locale: locale.toString(),
        data: GenFixture.empty().copyWith(
          quota: const GenQuota(),
          generate: const GenGenerateData(
            label: 'Generate',
            cost: 12,
            officialEstimate: true,
          ),
        ),
      );
      final quota = find.byKey(const Key('gen-quota'));
      expect(
        find.descendant(of: quota, matching: find.text(l.gen_balanceUnknown)),
        findsOneWidget,
      );
      expect(find.byKey(const Key('gen-quota-battery')), findsNothing);
      final mouse = await _hover(t, quota);
      final card = find.byKey(const Key('gen-quota-card'));
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text(l.gen_balanceUnknown)),
        findsOneWidget,
      );
      expect(find.byKey(const Key('gen-quota-request')), findsNothing);
      await _leave(t, mouse);
      expect(card, findsNothing);
      final cost = find.byKey(const Key('gen-cost'));
      expect(
        find.descendant(of: cost, matching: find.text(l.gen_officialEstimate)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: cost, matching: find.text('12')),
        findsOneWidget,
      );
      expect(find.byTooltip(l.gen_officialEstimateTip), findsOneWidget);
      expect(t.takeException(), isNull);
    });
    for (final dark in [false, true]) {
      for (final width in [1100.0, 1600.0]) {
        testWidgets('quota states / $locale / dark=$dark / width=$width', (
          t,
        ) async {
          final l = lookupAppLocalizations(locale);
          final c = UiColors.fromTheme(
            dark ? GeistTheme.dark : GeistTheme.light,
          );
          final recorder = GenRecorder();
          final states = [
            (
              'normal',
              const OpusUsage(percent: 50, purchasedPercent: 200),
              c.accent,
              0,
            ),
            (
              'reserve-same-number',
              const OpusUsage(purchasedPercent: 50),
              c.quotaReserve,
              0,
            ),
            (
              'blue-boundary',
              const OpusUsage(percent: 20, purchasedPercent: 200),
              c.accent,
              0,
            ),
            (
              'yellow',
              const OpusUsage(percent: 19.9, purchasedPercent: 200),
              c.warn,
              0,
            ),
            ('yellow-boundary', const OpusUsage(percent: 5), c.warn, 0),
            (
              'red',
              const OpusUsage(
                percent: 4.9,
                purchasedPercent: 200,
                timeUntilNextPercent: 6000,
              ),
              c.error,
              0,
            ),
            (
              'reserve',
              const OpusUsage(
                purchasedPercent: 200.5,
                timeUntilNextPercent: 90,
              ),
              c.quotaReserve,
              0,
            ),
            (
              'full-over',
              const OpusUsage(percent: 147, timeUntilNextPercent: 6000),
              c.accent,
              45,
            ),
            (
              'empty',
              const OpusUsage(isNegative: true, timeUntilNextPercent: 5400),
              c.error,
              26,
            ),
          ];
          for (final (name, usage, color, cost) in states) {
            final battery = uiBatteryFromUsage(usage);
            await pumpGen(
              t,
              window: width,
              height: 760,
              dark: dark,
              locale: locale.toString(),
              actions: recorder.actions,
              data: GenFixture.view().copyWith(
                quota: GenQuota(
                  battery: battery,
                  anlas: 9736,
                  subscriptionAnlas: 7518,
                  purchasedAnlas: 2218,
                  anlasResetsAt: DateTime(2027, 1, 5),
                ),
                generate: GenGenerateData(label: 'Generate', cost: cost),
              ),
            );
            final quota = find.byKey(const Key('gen-quota'));
            final glyph = find.descendant(
              of: quota,
              matching: find.byType(UiBatteryGlyph),
            );
            expect(glyph, findsOneWidget, reason: name);
            expect(
              t.widget<UiBatteryGlyph>(glyph).battery.color(c),
              color,
              reason: name,
            );
            final number = '${UiBatteryFormat.number(usage.activePercent)}%';
            expect(
              find.descendant(of: quota, matching: find.text(number)),
              findsOneWidget,
              reason: name,
            );
            expect(
              find.descendant(of: quota, matching: find.text('9,736')),
              findsOneWidget,
            );
            expect(
              find.descendant(of: quota, matching: find.text(l.battery_billed)),
              usage.isNegative ? findsOneWidget : findsNothing,
            );
            expect(t.getSize(find.byKey(const Key('gen-header'))).height, 37);
            expect(t.takeException(), isNull, reason: name);
            if (locale.languageCode == 'zh' &&
                locale.countryCode == null &&
                width == 1100) {
              await captureUiuxRegion(
                t,
                find.byKey(const Key('gen-capture')),
                'quota-$name-${dark ? 'dark' : 'light'}',
                t.getRect(find.byKey(const Key('gen-header'))),
              );
            }

            final mouse = await _hover(t, quota);
            final card = find.byKey(const Key('gen-quota-card'));
            expect(card, findsOneWidget, reason: name);
            Finder inCard(String text) =>
                find.descendant(of: card, matching: find.text(text));
            expect(
              find.descendant(
                of: find.descendant(
                  of: card,
                  matching: find.byType(UiBatteryStatus),
                ),
                matching: find.text(UiBatteryFormat.phase(l, battery)),
              ),
              findsOneWidget,
              reason: name,
            );
            expect(inCard('7,518'), findsOneWidget);
            expect(inCard('2,218'), findsOneWidget);
            expect(inCard('9,736'), findsOneWidget);
            expect(
              inCard(l.battery_exhaustedNote),
              usage.isNegative ? findsOneWidget : findsNothing,
            );
            expect(
              find.byKey(const Key('gen-quota-images')),
              usage.isNegative ? findsNothing : findsOneWidget,
            );
            if (usage.isNegative || cost == 0) {
              expect(inCard(l.battery_overFree), findsNothing);
            } else {
              expect(inCard('· ${l.battery_overFree}'), findsOneWidget);
            }
            final rect = t.getRect(card);
            expect(rect.width, 304);
            expect(rect.right, lessThanOrEqualTo(width));
            expect(t.takeException(), isNull, reason: name);
            if (width == 1100 &&
                (locale.languageCode != 'zh' || locale.countryCode == null) &&
                const {
                  'normal',
                  'reserve',
                  'empty',
                  'full-over',
                }.contains(name)) {
              await captureUiuxRegion(
                t,
                find.byKey(const Key('gen-capture')),
                'quota-card-$name-${locale.toString()}-${dark ? 'dark' : 'light'}',
                Rect.fromLTRB(rect.left - 24, 0, width, rect.bottom + 16),
              );
            }
            if (name == 'normal') {
              await t.tap(find.byKey(const Key('gen-quota-settings')));
              await t.pump();
              expect(recorder.called('onOpenQuotaSettings'), isTrue);
            }
            await _leave(t, mouse);
            expect(card, findsNothing);
          }
          await t.tap(find.byKey(const Key('gen-quota')));
          await t.pump();
          expect(recorder.called('onOpenQuota'), isTrue);
        });
      }
    }
  }

  testWidgets('V4.5 hides the battery cell and dims the card', (t) async {
    final l = lookupAppLocalizations(const Locale('zh'));
    await pumpGen(
      t,
      window: 1100,
      height: 760,
      data: GenFixture.view(v45: true),
    );
    final quota = find.byKey(const Key('gen-quota'));
    expect(find.byKey(const Key('gen-quota-battery')), findsNothing);
    final mouse = await _hover(t, quota);
    final card = find.byKey(const Key('gen-quota-card'));
    expect(
      find.descendant(of: card, matching: find.text(l.battery_legacyNote)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text(l.battery_phaseIdle)),
      findsOneWidget,
    );
    await _leave(t, mouse);
  });

  testWidgets('capsule style setting: percent only and hidden', (t) async {
    for (final (style, glyphs, cells) in [
      (GenBatteryStyle.cell, findsOneWidget, findsOneWidget),
      (GenBatteryStyle.percent, findsNothing, findsOneWidget),
      (GenBatteryStyle.hidden, findsNothing, findsNothing),
    ]) {
      await pumpGen(
        t,
        window: 1100,
        height: 700,
        data: GenFixture.view().copyWith(
          quota: GenQuota(
            battery: const UiBattery(regular: 67.4, secondsPerPercent: 6000),
            batteryStyle: style,
            anlas: 11803,
          ),
        ),
      );
      expect(find.byType(UiBatteryGlyph), glyphs, reason: '$style');
      expect(find.byKey(const Key('gen-quota-battery')), cells);
      expect(find.text('11,803'), findsOneWidget);
    }
  });

  testWidgets('low battery notice shows once and dismisses itself', (t) async {
    final l = lookupAppLocalizations(const Locale('zh'));
    final recorder = GenRecorder();
    await pumpGen(
      t,
      window: 1100,
      height: 700,
      actions: recorder.actions,
      data: GenFixture.view().copyWith(
        quota: const GenQuota(
          battery: UiBattery(regular: 9.6, secondsPerPercent: 6000),
          lowNotice: 10,
          anlas: 11803,
        ),
      ),
    );
    await t.pump();
    expect(find.text(l.battery_lowNotice(10)), findsOneWidget);
    await t.pump(const Duration(seconds: 9));
    expect(recorder.called('onDismissLowNotice'), isTrue);
  });

  testWidgets('estimated images and per-image drain scale with current steps', (
    t,
  ) async {
    final l = lookupAppLocalizations(const Locale('zh'));
    const battery = UiBattery(regular: 100, secondsPerPercent: 6000);
    for (final (steps, expectedImages, expectedDrain) in [
      (14, '≈ 2,842 张', '· 约 −0.04%'),
      (23, '≈ 1,730 张', '· 约 −0.06%'),
      (28, '≈ 1,421 张', '· 约 −0.07%'),
    ]) {
      final base = GenFixture.view();
      await pumpGen(
        t,
        window: 1100,
        height: 760,
        dark: true,
        data: base.copyWith(
          params: GenParamsData(
            steps: steps,
            scale: base.params.scale,
            cfgRescale: base.params.cfgRescale,
            sampler: base.params.sampler,
            noise: base.params.noise,
            samplers: base.params.samplers,
            noises: base.params.noises,
            seed: base.params.seed,
          ),
          quota: const GenQuota(
            battery: battery,
            anlas: 11803,
            subscriptionAnlas: 9675,
            purchasedAnlas: 2128,
          ),
          generate: const GenGenerateData(label: 'Generate', cost: 0),
        ),
      );
      final mouse = await _hover(t, find.byKey(const Key('gen-quota')));
      final card = find.byKey(const Key('gen-quota-card'));
      expect(
        find.descendant(of: card, matching: find.text(expectedImages)),
        findsOneWidget,
        reason: 'steps=$steps',
      );
      expect(
        find.descendant(
          of: card,
          matching: find.text(l.battery_imagesHint(steps)),
        ),
        findsOneWidget,
        reason: 'steps=$steps',
      );
      expect(
        find.descendant(of: card, matching: find.text(expectedDrain)),
        findsOneWidget,
        reason: 'steps=$steps',
      );
      if (steps == 28) {
        final rect = t.getRect(card);
        await captureUiuxRegion(
          t,
          find.byKey(const Key('gen-capture')),
          'quota-card-28steps-dark',
          Rect.fromLTRB(rect.left - 24, 0, 1100, rect.bottom + 16),
        );
      }
      await _leave(t, mouse);
    }
  });

  testWidgets(
    'wrapped quota capsule flips right on narrow sidebar without clipping',
    (t) async {
      // 1. Wide sidebar (420): capsules stay on one row and card opens left.
      await pumpGen(
        t,
        window: 1100,
        height: 760,
        dark: true,
        data: GenFixture.view(layout: const GenLayout(leftWidth: 420)),
      );
      final wideQuota = find.byKey(const Key('gen-quota'));
      final wideModel = find.byKey(const Key('gen-model-capsule'));
      expect(t.getRect(wideQuota).top, closeTo(t.getRect(wideModel).top, 2));
      final wideMouse = await _hover(t, wideQuota);
      final wideCard = find.byKey(const Key('gen-quota-card'));
      expect(t.getRect(wideCard).right, closeTo(t.getRect(wideQuota).right, 1));
      expect(t.getRect(wideCard).left, greaterThanOrEqualTo(8));
      await _leave(t, wideMouse);

      // 2. Narrow sidebar (352) next to the 48px nav rail: quota wraps to row 2
      //    on the left edge and its card must open right without clipping or
      //    overlapping the nav rail.
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1100, 760);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final narrowData = GenFixture.view(
        layout: const GenLayout(leftWidth: 352),
      );
      await t.pumpWidget(
        genApp(
          Row(
            children: [
              const SizedBox(width: genRail),
              Expanded(
                child: GenerationPage(
                  data: narrowData,
                  actions: GenActions.logging((_) {}),
                  slots: const GenSlots(editor: GenFixtureEditor.builder),
                ),
              ),
            ],
          ),
          dark: true,
        ),
      );
      await t.pumpAndSettle();

      final modelRect = t.getRect(find.byKey(const Key('gen-model-capsule')));
      final quota = find.byKey(const Key('gen-quota'));
      final quotaRect = t.getRect(quota);
      expect(quotaRect.top, greaterThanOrEqualTo(modelRect.bottom));

      final narrowMouse = await _hover(t, quota);
      final card = find.byKey(const Key('gen-quota-card'));
      expect(card, findsOneWidget);
      final cardRect = t.getRect(card);
      expect(cardRect.width, 304);
      expect(cardRect.left, closeTo(quotaRect.left, 1));
      expect(cardRect.left, greaterThanOrEqualTo(genRail + 8));
      expect(cardRect.right, lessThanOrEqualTo(1100 - 8));
      await captureUiuxRegion(
        t,
        find.byKey(const Key('gen-capture')),
        'quota-wrapped-narrow-dark',
        Rect.fromLTRB(0, 0, 520, cardRect.bottom + 16),
      );
      await _leave(t, narrowMouse);
      expect(t.takeException(), isNull);
    },
  );
}
