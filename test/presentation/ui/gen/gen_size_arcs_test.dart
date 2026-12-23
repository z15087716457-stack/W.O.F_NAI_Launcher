import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/services/anlas_calculator.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/presentation/providers/cost_estimate_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_fixture.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_fixture_editor.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_page.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_size_arcs.dart';
import 'package:nai_launcher/presentation/wiring/generation_data_wiring.dart';
import 'package:nai_launcher/presentation/wiring/generation_view_mapping.dart';
import '../../../helpers/studio_capture_fonts.dart';
import '../../../helpers/uiux_frontend_capture.dart';
import 'gen_test_harness.dart';

const opus = UserSubscription(
  tier: 3,
  active: true,
  usage: OpusUsage(percent: 70),
);
const workflow = ImageWorkflowState();
const base = ImageParams(
  model: ImageModels.animeDiffusionV5Full,
  width: 2048,
  height: 1536,
  steps: 28,
);

void main() {
  setUpAll(loadStudioCaptureFonts);
  final pricing = generationSizePricing(base, workflow, opus);
  const start = (width: 2048, height: 1536, cap: 768);
  test(
    'budget arcs allow wide and tall images while respecting every real quote',
    () {
      final scale = GenSizeArcs(pricing, 1);
      expect(scale.bands.map((b) => b.cost), [0, 45, 60, 75, 90]);
      for (final band in scale.bands) {
        final selected = <ArcSize>{};
        for (int degrees = 10; degrees <= 80; degrees++) {
          final point = Offset.fromDirection(
            degrees * math.pi / 180,
            300 * band.radius,
          );
          final size = scale.drag(
            start,
            point,
            300,
            ArcHandle.corner,
            snap: true,
          );
          expect(size.cap, band.area);
          expect(scale.quote(size), inInclusiveRange(0, band.cost));
          expect(size.width % 64 + size.height % 64, 0);
          expect(size.width * size.height, lessThanOrEqualTo(3145728));
          selected.add(size);
        }
        expect(selected.length, greaterThan(26));
        for (final (w, h) in GenSizeArcs.ratios) {
          final s = scale.exact((w, h), band.area)!;
          expect(s.width * h, s.height * w);
          expect(scale.quote(s), inInclusiveRange(0, band.cost));
        }
      }
      expect(scale.exact((21, 9), 768), (width: 2688, height: 1152, cap: 768));
      expect(scale.exact((9, 21), 768), (width: 1152, height: 2688, cap: 768));
      expect(scale.exact((16, 9), 768), (width: 2048, height: 1152, cap: 768));
      expect(
        scale.drag(
          start,
          const Offset(300, 0),
          300,
          ArcHandle.corner,
          snap: true,
        ),
        (width: 4096, height: 768, cap: 768),
      );
    },
  );

  test(
    'arcs respect batch limits, quota, V3 automatic SMEA, Turbo and expensive requests',
    () {
      for (final params in [
        base,
        base.copyWith(steps: 50),
        base
            .copyWith(model: ImageModels.animeDiffusionV5FullMedium)
            .constrainedForModel,
        base.copyWith(model: ImageModels.animeDiffusionV3, smeaAuto: true),
        base.copyWith(model: ImageModels.animeDiffusionV45Full),
        base.copyWith(action: ImageGenerationAction.img2img, strength: .42),
      ]) {
        for (final user in [
          opus,
          opus.copyWith(usage: const OpusUsage(isNegative: true)),
          null,
        ]) {
          for (final n in [1, 2, 4, 5, 6]) {
            final scale = GenSizeArcs(
              generationSizePricing(params, workflow, user),
              n,
            );
            expect(scale.bands, isNotEmpty);
            expect(scale.bands.last.area, scale.limit);
            for (final band in scale.bands) {
              for (final angle in [.21, .6, .78, 1.2]) {
                final p = scale.drag(
                  start,
                  Offset.fromDirection(angle, band.radius * 280),
                  280,
                  ArcHandle.corner,
                  snap: true,
                );
                final input = params.copyWith(width: p.width, height: p.height);
                expect(
                  AnlasCalculator.maxImagesFor(input),
                  greaterThanOrEqualTo(n),
                );
                final actual = generationRequestCost(input, workflow, user, n);
                expect(actual, inInclusiveRange(0, band.cost));
                expect(scale.quote(p), actual);
              }
            }
          }
        }
      }
    },
  );

  Finder key(String k) => find.byKey(Key('gen-$k'));
  Future<void> capture(WidgetTester t, String name) async {
    final area = t
        .getRect(key('image'))
        .expandToInclude(t.getRect(key('size-popover')))
        .inflate(10);
    await captureUiuxRegion(
      t,
      key('capture'),
      'arcs-$name',
      area.intersect(Offset.zero & t.view.physicalSize),
    );
  }

  Future<GenRecorder> open(
    WidgetTester t, {
    double left = 420,
    double height = 1120,
    bool dark = true,
    String locale = 'zh',
    int n = 1,
  }) async {
    final rec = GenRecorder();
    final params = n == 1 ? base : base.copyWith(width: 832, height: 1216);
    final data = GenFixture.view(layout: GenLayout(leftWidth: left)).copyWith(
      image: generationImageView(params, imagesPerRequest: n, pricing: pricing),
    );
    await pumpGen(
      t,
      data: data,
      actions: rec.actions,
      window: 1250,
      height: height,
      dark: dark,
      locale: locale,
    );
    await tapKey(t, 'gen-size-arcs');
    expect(key('size-popover'), findsOneWidget);
    expect(t.takeException(), isNull, reason: uiuxOverflowDetails(t));
    expect(
      t.getRect(key('size-popover')).overlaps(t.getRect(key('image'))),
      isFalse,
    );
    return rec;
  }

  testWidgets(
    'preview without editing, cancel and commit a single 21:9 selection',
    (t) async {
      final rec = await open(t);
      await capture(t, 'initial');
      final rect = t.getRect(key('arc-board')), side = rect.width - 26;
      Offset xy(double x, double y) =>
          rect.topLeft + Offset(x * side, y * side);
      final g = await t.startGesture(xy(.8, .6));
      await g.moveTo(xy(.7, .7));
      await t.pumpAndSettle();
      expect(find.text('1728'), findsNWidgets(2));
      expect(key('size-estimate'), findsNothing);
      expect(pricing.quote(1728, 1728, 1), 86);
      expect(rec.called('onSizeChanged'), isFalse);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await g.up();
      await t.pumpAndSettle();
      expect(rec.called('onSizeChanged'), isFalse);
      expect(find.text('2048'), findsOneWidget);
      final drag = await t.startGesture(xy(.8, .6));
      await drag.moveTo(xy(.9191, .3939));
      await t.pumpAndSettle();
      expect(find.text('2688'), findsOneWidget);
      await capture(t, 'wide');
      expect(rec.called('onSizeChanged'), isFalse);
      await drag.up();
      await t.pumpAndSettle();
      expect(rec.calls.where((s) => s.startsWith('onSizeChanged')), [
        'onSizeChanged(2688, 1152)',
      ]);
      await t.tap(key('arc-ratio-9-21'));
      await t.pumpAndSettle();
      expect(rec.last('onSizeChanged'), 'onSizeChanged(1152, 2688)');
      await t.tap(key('arc-budget-0'));
      await t.pumpAndSettle();
      expect(rec.last('onSizeChanged'), 'onSizeChanged(1024, 768)');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(key('size-popover'), findsNothing);
    },
  );
  testWidgets(
    'only corner handle responds to hover and drag; blank board clicks do nothing',
    (t) async {
      final rec = await open(
        t,
        left: 352,
        height: 685,
        dark: false,
        locale: 'en',
      );
      await capture(t, 'narrow');
      final rect = t.getRect(key('arc-board')), side = rect.width - 26;
      final corner = rect.topLeft + Offset(.8 * side, .6 * side);
      final blank = rect.topLeft + Offset(.25 * side, .82 * side);
      final sideMid = rect.topLeft + Offset(.8 * side, .3 * side);

      // 悬停在空白区与原侧边中点时均为普通箭头，悬停在右下角圆点才切为抓取光标。
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: blank);
      await t.pump();
      expect(
        t.widget<MouseRegion>(key('arc-cursor')).cursor,
        SystemMouseCursors.basic,
      );
      await mouse.moveTo(sideMid);
      await t.pump();
      expect(
        t.widget<MouseRegion>(key('arc-cursor')).cursor,
        SystemMouseCursors.basic,
      );
      await mouse.moveTo(corner);
      await t.pump();
      expect(
        t.widget<MouseRegion>(key('arc-cursor')).cursor,
        SystemMouseCursors.grab,
      );

      // 点击或拖动空白画板与原侧边位置均不改尺寸、不提交。
      final blankDrag = await t.startGesture(blank);
      await blankDrag.moveBy(const Offset(45, -35));
      await t.pumpAndSettle();
      await blankDrag.up();
      await t.pumpAndSettle();
      expect(rec.called('onSizeChanged'), isFalse);

      final sideDrag = await t.startGesture(sideMid);
      await sideDrag.moveBy(const Offset(-70, 24));
      await t.pumpAndSettle();
      await sideDrag.up();
      await t.pumpAndSettle();
      expect(rec.called('onSizeChanged'), isFalse);

      // 关闭吸附后按住右下角控制点拖拽可正常修改并隐藏系统光标避免遮挡。
      await t.tap(key('arc-snap'));
      await t.pumpAndSettle();
      expect(t.widget<Semantics>(key('arc-snap')).properties.selected, isFalse);
      final cornerDrag = await t.startGesture(corner);
      await t.pump();
      expect(
        t.widget<MouseRegion>(key('arc-cursor')).cursor,
        SystemMouseCursors.none,
      );
      await cornerDrag.moveBy(const Offset(-50, -30));
      await t.pumpAndSettle();
      await cornerDrag.up();
      await t.pumpAndSettle();
      expect(rec.called('onSizeChanged'), isTrue);
      await mouse.removePointer();

      await t.tapAt(const Offset(5, 5));
      await t.pumpAndSettle();
      expect(key('size-popover'), findsNothing);
    },
  );
  testWidgets(
    'manual width keeps focus and request data can refresh with the panel open',
    (t) async {
      final rec = await open(t, left: 392, height: 650);
      await t.tap(key('size-arcs'));
      await t.pumpAndSettle();
      expect(key('size-popover'), findsNothing);
      final input = find.descendant(
        of: key('width'),
        matching: find.byType(TextField),
      );
      await t.tap(input);
      await t.pumpAndSettle();
      expect(key('size-popover'), findsOneWidget);
      expect(t.widget<TextField>(input).focusNode!.hasFocus, isTrue);
      await t.enterText(input, '1020');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(rec.last('onSizeChanged'), 'onSizeChanged(1024, 1536)');
      Future<void> sync(ImageParams params, GenSizePricing quote) async {
        await pumpGen(
          t,
          data: GenFixture.view(layout: const GenLayout(leftWidth: 392))
              .copyWith(
                image: generationImageView(
                  params,
                  imagesPerRequest: 1,
                  pricing: quote,
                ),
              ),
          actions: rec.actions,
          dark: true,
          window: 1250,
          height: 650,
        );
      }

      await sync(base.copyWith(width: 1024), pricing);
      expect(key('size-estimate'), findsNothing);
      expect(pricing.quote(1024, 1536, 1), 45);
      await t.tap(key('arc-budget-90'));
      await t.pumpAndSettle();
      // 当前宽高为 2:3，22 × 33 格是预算内最大的精确 2:3。
      expect(rec.last('onSizeChanged'), 'onSizeChanged(1408, 2112)');
      expect(pricing.quote(1408, 2112, 1), 86);
      expect(pricing.quote(1536, 2304, 1), isNegative);
      final calls = rec.calls.length;
      final rect = t.getRect(key('arc-board'));
      final currentCorner = GenSizeArcs(
        pricing,
        1,
      ).corner((width: 1024, height: 1536, cap: null), rect.width - 26);
      final g = await t.startGesture(rect.topLeft + currentCorner);
      await g.moveBy(const Offset(12, 20));
      await t.pumpAndSettle();
      expect(rec.calls.length, calls, reason: rec.calls.toString());
      await sync(base, generationSizePricing(base, workflow, null));
      expect(rec.calls.length, calls, reason: rec.calls.toString());
      await g.up();
      await t.pumpAndSettle();
      expect(rec.calls.length, calls, reason: rec.calls.toString());
      expect(find.text('2048'), findsOneWidget);
      expect(key('arc-budget-0'), findsNothing);
      expect(key('arc-budget-30'), findsOneWidget);
    },
  );
  testWidgets('Alt temporarily releases the magnet during a drag', (t) async {
    await open(t);
    final rect = t.getRect(key('arc-board')), side = rect.width - 26;
    final start = rect.topLeft + Offset(side * .8, side * .6);
    final drag = await t.startGesture(start);
    await drag.moveTo(
      rect.topLeft + Offset.fromDirection(math.pi / 4, side - 9),
    );
    await t.pumpAndSettle();
    expect(t.widget<Semantics>(key('arc-snap')).properties.selected, isTrue);
    await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await t.pumpAndSettle();
    expect(t.widget<Semantics>(key('arc-snap')).properties.selected, isFalse);
    await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await t.pumpAndSettle();
    expect(t.widget<Semantics>(key('arc-snap')).properties.selected, isTrue);
    await drag.cancel();
    await t.pumpAndSettle();
    expect(find.text('2048'), findsOneWidget);
  });
  for (final locale in ['zh', 'zh_TW', 'en', 'ja', 'ko']) {
    testWidgets('narrow multi-image arc control $locale', (t) async {
      await open(t, left: 352, locale: locale, n: 4, height: 810);
      expect(key('arc-budget-272').hitTestable(), findsOneWidget);
      for (final (x, y) in GenSizeArcs.ratios) {
        expect(key('arc-ratio-$x-$y').hitTestable(), findsOneWidget);
      }
      if (locale == 'zh') await capture(t, 'four');
    });
  }

  test(
    'smooth rail snapping locks onto budget band with hysteresis and continuous angle',
    () {
      final scale = GenSizeArcs(pricing, 1);
      const side = 300.0;
      final band75 = scale.bands[3];
      final band60 = scale.bands[2];
      final band0 = scale.bands[0];
      expect(band75.cost, 75);
      expect(band60.cost, 60);
      expect(band0.cost, 0);

      // 沿 75 Anlas 导轨滑行时，径向抖动 ±14px（旧实现在 ±11.75px 即脱轨回弹）仍稳锁在 75 轨。
      int? bandIdx = 3;
      int? ratioIdx;
      ArcSize cur = (width: 2560, height: 1024, cap: band75.area);
      for (final dr in [-14.0, 14.0, -10.0, 10.0]) {
        final step = scale.dragStep(
          cur,
          Offset.fromDirection(0.45, band75.radius * side + dr),
          side,
          ArcHandle.corner,
          snap: true,
          lockedBandIndex: bandIdx,
          lockedRatioIndex: ratioIdx,
        );
        expect(step.bandIndex, 3);
        expect(step.size.cap, band75.area);
        expect(step.radiusPx, closeTo(band75.radius * side, 1e-6));
        bandIdx = step.bandIndex;
        ratioIdx = step.ratioIndex;
        cur = step.size;
      }

      // 明显跨过 75→60 轨中线 + 12% 迟滞带才换到 60 轨，且换过去后小幅回拉不会抖回 75 轨。
      final mid = (band60.radius + band75.radius) * 0.5;
      final gap = band75.radius - band60.radius;
      final switched = scale.dragStep(
        cur,
        Offset.fromDirection(0.45, (mid - gap * 0.14) * side),
        side,
        ArcHandle.corner,
        snap: true,
        lockedBandIndex: bandIdx,
        lockedRatioIndex: ratioIdx,
      );
      expect(switched.bandIndex, 2);
      expect(switched.size.cap, band60.area);

      final stayOn60 = scale.dragStep(
        switched.size,
        Offset.fromDirection(0.45, (mid + gap * 0.05) * side),
        side,
        ArcHandle.corner,
        snap: true,
        lockedBandIndex: switched.bandIndex,
        lockedRatioIndex: switched.ratioIndex,
      );
      expect(stayOn60.bandIndex, 2);

      // 沿弧连续移动时角度连续跟随（无离散 8–10px 硬跳）。
      final s1 = scale.dragStep(
        cur,
        Offset.fromDirection(0.60, band75.radius * side),
        side,
        ArcHandle.corner,
        snap: true,
        lockedBandIndex: 3,
      );
      final s2 = scale.dragStep(
        s1.size,
        Offset.fromDirection(0.61, band75.radius * side),
        side,
        ArcHandle.corner,
        snap: true,
        lockedBandIndex: s1.bandIndex,
        lockedRatioIndex: s1.ratioIndex,
      );
      expect(s1.angle, closeTo(0.60, 1e-6));
      expect(s2.angle, closeTo(0.61, 1e-6));

      // 经过 60 轨的 16:9 时，精确解 1024×576 占比太低（28%），应保满预算选 1920×1088 不缩水。
      final wide60 = scale.dragStep(
        switched.size,
        Offset.fromDirection(math.atan2(9, 16), band60.radius * side),
        side,
        ArcHandle.corner,
        snap: true,
        lockedBandIndex: 2,
      );
      expect(wide60.ratioIndex, 1);
      expect(wide60.size.width, 1920);
      expect(wide60.size.height, 1088);

      // 非抓取点击空白画板（lockedBandIndex == null）应按落点就近吸轨，不受旧轨迟滞阻挡。
      final tapJump = scale.dragStep(
        cur,
        Offset.fromDirection(0.45, (mid - gap * 0.05) * side),
        side,
        ArcHandle.corner,
        snap: true,
      );
      expect(tapJump.bandIndex, 2);
      expect(tapJump.size.cap, band60.area);

      // 0 轨内侧开启吸附时稳锁在 0 轨；关闭吸附后可自由缩到小图。
      final lockedInner = scale.dragStep(
        (width: 832, height: 1216, cap: band0.area),
        Offset.fromDirection(0.8, band0.radius * side * 0.5),
        side,
        ArcHandle.corner,
        snap: true,
        lockedBandIndex: 0,
      );
      expect(lockedInner.bandIndex, 0);
      expect(lockedInner.size.cap, band0.area);

      final freeInner = scale.dragStep(
        lockedInner.size,
        Offset.fromDirection(0.8, band0.radius * side * 0.5),
        side,
        ArcHandle.corner,
        snap: false,
      );
      expect(freeInner.bandIndex, isNull);
      expect(freeInner.size.cap, isNull);
      expect(scale.areaOf(freeInner.size), lessThan(band0.area));
    },
  );

  testWidgets(
    'image module header omits Anlas estimate for both free and billed sizes',
    (t) async {
      final rec = GenRecorder();
      var currentParams = base.copyWith(width: 832, height: 1216);
      Future<void> pumpCurrent() async {
        final data = GenFixture.view(layout: const GenLayout(leftWidth: 420))
            .copyWith(
              image: generationImageView(
                currentParams,
                imagesPerRequest: 1,
                pricing: pricing,
              ),
            );
        await pumpGen(
          t,
          data: data,
          actions: rec.actions,
          window: 1250,
          dark: true,
        );
      }

      await pumpCurrent();
      expect(key('size-estimate'), findsNothing);

      await tapKey(t, 'gen-size-arcs');
      expect(key('size-popover'), findsOneWidget);
      expect(key('size-estimate'), findsNothing);
      await capture(t, 'free');

      // 切到收费预算（75 Anlas），右上角同样不显示预估价格
      await t.tap(key('arc-budget-75'));
      await t.pumpAndSettle();
      final billed = rec.last('onSizeChanged')!;
      final match = RegExp(r'onSizeChanged\((\d+), (\d+)\)').firstMatch(billed)!;
      currentParams = currentParams.copyWith(
        width: int.parse(match.group(1)!),
        height: int.parse(match.group(2)!),
      );
      await pumpCurrent();
      expect(key('size-estimate'), findsNothing);

      // 切回 0 Anlas，右上角保持隐藏
      await t.tap(key('arc-budget-0'));
      await t.pumpAndSettle();
      final freeCall = rec.last('onSizeChanged')!;
      final freeMatch = RegExp(
        r'onSizeChanged\((\d+), (\d+)\)',
      ).firstMatch(freeCall)!;
      currentParams = currentParams.copyWith(
        width: int.parse(freeMatch.group(1)!),
        height: int.parse(freeMatch.group(2)!),
      );
      await pumpCurrent();
      expect(key('size-estimate'), findsNothing);
    },
  );

  testWidgets(
    'frosted popover mounts BackdropFilter over translucent panel and unmounts in high contrast',
    (t) async {
      final prevShadows = debugDisableShadows;
      debugDisableShadows = false;
      try {
        for (final dark in [true, false]) {
          final data = GenFixture.view(layout: const GenLayout(leftWidth: 420))
              .copyWith(
                image: generationImageView(
                  base.copyWith(width: 2560, height: 1024),
                  imagesPerRequest: 1,
                  pricing: pricing,
                ),
              );
          await pumpGen(
            t,
            data: data,
            dark: dark,
            window: 1250,
            height: 900,
            slots: GenSlots(
              editor: GenFixtureEditor.builder,
              panelBackdrop: (_, _, _) => DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: dark
                        ? const [
                            Color(0xFF0A242E),
                            Color(0xFF184A58),
                            Color(0xFF2B2246),
                          ]
                        : const [
                            Color(0xFFC3E8F6),
                            Color(0xFF8CCCF0),
                            Color(0xFFEBD7F7),
                          ],
                  ),
                ),
              ),
            ),
          );
          await tapKey(t, 'gen-size-arcs');
          expect(key('size-popover'), findsOneWidget);
          expect(
            find.descendant(
              of: key('size-popover'),
              matching: find.byType(BackdropFilter),
            ),
            findsOneWidget,
          );
          await capture(t, dark ? 'frosted-dark' : 'frosted-light');
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await t.pumpAndSettle();
        }

        // 高对比度模式下彻底卸载 BackdropFilter，回退实底
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(1250 - genRail, 900);
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final data = GenFixture.view(layout: const GenLayout(leftWidth: 420))
            .copyWith(
              image: generationImageView(
                base,
                imagesPerRequest: 1,
                pricing: pricing,
              ),
            );
        await t.pumpWidget(
          genApp(
            Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(highContrast: true),
                child: GenerationPage(
                  data: data,
                  actions: GenActions.logging((_) {}),
                  slots: const GenSlots(editor: GenFixtureEditor.builder),
                ),
              ),
            ),
            dark: true,
          ),
        );
        await t.pumpAndSettle();
        await tapKey(t, 'gen-size-arcs');
        expect(key('size-popover'), findsOneWidget);
        expect(
          find.descendant(
            of: key('size-popover'),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );
      } finally {
        debugDisableShadows = prevShadows;
      }
    },
  );
}
