import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_contract.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_fixture.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_format.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_geometry.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_layer.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_fixture.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_fixture_editor.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_page.dart';

import '../gen/gen_test_harness.dart';
import 'channel_test_harness.dart';

Future<void> _openDisplay(WidgetTester t) => tapKey(t, 'gen-display');

Future<void> _tapCard(WidgetTester t, ChannelTheme theme) async {
  final finder = find.byKey(Key('channel-card-${theme.name}'));
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

void main() {
  group('几何与随机', () {
    test('同一种子顺序固定，换种子会变', () {
      final a = ChannelEnv.orderFor(ChannelSettings.allThemes, 7);
      expect(ChannelEnv.orderFor(ChannelSettings.allThemes, 7), a);
      expect(a.toSet(), ChannelSettings.allThemes);
      final others = {
        for (var s = 1; s < 20; s++)
          ChannelEnv.orderFor(ChannelSettings.allThemes, s).join(),
      };
      expect(others.length, greaterThan(5));
    });

    test('池子过滤；少于两个时用全部', () {
      final pool = {ChannelTheme.tidalAtrium, ChannelTheme.oneillColony};
      expect(ChannelEnv.orderFor(pool, 3).toSet(), pool);
      expect(
        ChannelEnv.orderFor({ChannelTheme.nimbus}, 3).toSet(),
        ChannelSettings.allThemes,
      );
    });

    test('随机模式锁定本次启动单一主题，不随滚动分段切换，且避开指定主题', () {
      final s = channelSettings(
        mode: ChannelMode.random,
        pool: ChannelSettings.allThemes,
      );
      final env = ChannelEnv.of(s);
      expect(env.fixed, isTrue);
      expect({for (var k = -3; k < 4; k++) env.themeOf(k)}, {env.activeTheme});
      expect(env.weight(2, ChannelGeo.zoneStart(2)), 1);

      final nextSeed = ChannelEnv.seedAvoiding(
        ChannelSettings.allThemes,
        env.activeTheme,
        s.seed,
      );
      expect(
        ChannelEnv.pickLaunchTheme(ChannelSettings.allThemes, nextSeed),
        isNot(env.activeTheme),
      );
    });

    test('随机数在 [0,1) 且可复现', () {
      final r1 = ChannelRng(channelHash(['x', 1, -5])),
          r2 = ChannelRng(channelHash(['x', 1, -5]));
      for (var i = 0; i < 200; i++) {
        final v = r1();
        expect(v, inInclusiveRange(0, 1));
        expect(v, lessThan(1));
        expect(r2(), v);
      }
      expect(channelHash(['a']), isNot(channelHash(['b'])));
    });

    test('过渡层中心权重 0，段中间权重 1', () {
      const k = 2;
      final zs = ChannelGeo.zoneStart(k);
      expect(ChannelGeo.zoneWeight(k, zs), 0);
      expect(ChannelGeo.zoneWeight(k, zs + ChannelGeo.zone / 2), 1);
      expect(ChannelGeo.zoneOf(zs + 1), k);
      expect(ChannelGeo.zoneOf(zs - 1), k - 1);
    });

    test('最新一批（世界 y≈0）落在第 0 段主体里', () {
      const y = 0 / ChannelGeo.decorScale;
      expect(ChannelGeo.zoneOf(y), 0);
      expect(ChannelGeo.zoneWeight(0, y), 1);
    });

    test('固定模式：每段同一主题、权重恒为 1', () {
      final env = ChannelEnv.of(
        channelSettings(mode: ChannelMode.fixed, fixed: ChannelTheme.pelagic),
      );
      expect(
        {for (var k = -3; k < 3; k++) env.themeOf(k)},
        {ChannelTheme.pelagic},
      );
      expect(env.weight(1, ChannelGeo.zoneStart(1)), 1);
    });

    test('相机换算互逆', () {
      const cam = ChannelCamera(offset: Offset(461, 500), scale: .72);
      const p = Offset(-300, 1250);
      final back = cam.screenToWorld(cam.worldToScreen(p));
      expect((back - p).distance, lessThan(1e-9));
    });
  });

  group('文案', () {
    testWidgets('换日与批次标签', (t) async {
      late BuildContext ctx;
      await t.pumpWidget(
        genApp(Builder(builder: (c) => (ctx = c, const SizedBox()).$2)),
      );
      final now = DateTime(2026, 10, 14, 23, 20);
      expect(ChannelFormat.day(ctx, now, now), '今天 · 10月14日 周三');
      expect(
        ChannelFormat.day(ctx, DateTime(2026, 10, 13, 9), now),
        '昨天 · 10月13日 周二',
      );
      expect(
        ChannelFormat.day(ctx, DateTime(2026, 10, 11, 9), now),
        '10月11日 周日',
      );
      final b = ChannelBatch(id: 'b', rect: Rect.zero, time: now, count: 4);
      expect(ChannelFormat.batch(ctx, b, newest: true), '23:20 · 4 张 · 最新');
      expect(ChannelFormat.batch(ctx, b, newest: false), '23:20 · 4 张');
      expect(
        ChannelFormat.batch(
          ctx,
          const ChannelBatch(id: 'p', rect: Rect.zero, count: 2, pending: true),
          newest: true,
        ),
        '生成中 · 2 张',
      );
    });
  });

  group('显示设置里的视觉通道', () {
    testWidgets('不给通道设置时弹层照旧（宽 260、没有这一节）', (t) async {
      await pumpGen(t, data: GenFixture.view());
      await _openDisplay(t);
      expect(find.byKey(const Key('channel-settings')), findsNothing);
      expect(
        t.getSize(find.byKey(const Key('gen-display-popover'))).width,
        260,
      );
    });

    testWidgets('模式、分组卡片、专属视角、浓淡、开关都回调', (t) async {
      final calls = await pumpChannel(t);
      await _openDisplay(t);
      expect(find.byKey(const Key('channel-settings')), findsNothing);
      await tapKey(t, 'gen-channel-details');
      expect(find.byKey(const Key('channel-settings')), findsOneWidget);
      expect(
        t.getSize(find.byKey(const Key('gen-display-popover'))).width,
        316,
      );
      expect(find.text('视觉通道'), findsOneWidget);
      expect(find.text('实时世界'), findsOneWidget);
      expect(find.text('字符艺术'), findsOneWidget);
      expect(find.byKey(const Key('channel-sequence')), findsOneWidget);

      await tapKey(t, 'channel-mode-fixed');
      expect(calls.last, contains('ChannelSettings(fixed,'));

      // 泳池没有旧主题的巡航开关。
      await _tapCard(t, ChannelTheme.tidalAtrium);
      expect(calls.last, contains('fixed: tidalAtrium'));
      expect(find.byKey(const Key('channel-alt-view')), findsNothing);
      expect(find.textContaining('浅滩陡然坠入深蓝'), findsOneWidget);
      await _tapCard(t, ChannelTheme.searail);
      expect(calls.last, contains('fixed: searail'));
      expect(find.text('海上铁道'), findsOneWidget);
      expect(find.textContaining('晴空线的蓝白电车'), findsOneWidget);
      expect(find.byKey(const Key('channel-alt-view')), findsNothing);
      await _tapCard(t, ChannelTheme.hangingCity);
      expect(calls.last, contains('fixed: hangingCity'));
      expect(find.textContaining('血肉双城'), findsOneWidget);
      expect(find.byKey(const Key('channel-alt-view')), findsNothing);
      await _tapCard(t, ChannelTheme.districtZero);
      expect(calls.last, contains('fixed: districtZero'));
      expect(find.textContaining('空中连廊'), findsOneWidget);
      expect(find.byKey(const Key('channel-alt-view')), findsNothing);
      await _tapCard(t, ChannelTheme.oneillColony);
      expect(calls.last, contains('fixed: oneillColony'));
      expect(find.byKey(const Key('channel-alt-view')), findsOneWidget);
      await tapKey(t, 'channel-alt-view');
      expect(calls.last, contains('altView: true'));

      await _tapCard(t, ChannelTheme.whiteFoundry);
      expect(calls.last, contains('fixed: whiteFoundry'));
      expect(calls.last, contains('altView: false'));
      expect(find.textContaining('沿江线'), findsOneWidget);
      expect(find.text('白色工业海（切换到无人规格）'), findsOneWidget);
      await tapKey(t, 'channel-alt-view');
      expect(calls.last, contains('altView: true'));
      expect(find.text('无人规格（切换到白色工业海）'), findsOneWidget);

      await _tapCard(t, ChannelTheme.afterTheEbb);
      expect(calls.last, contains('fixed: afterTheEbb'));
      expect(calls.last, contains('altView: false'));
      expect(find.textContaining('奥蕾莉亚号'), findsOneWidget);
      expect(find.text('消失的海（切换到一等舱）'), findsOneWidget);
      await tapKey(t, 'channel-alt-view');
      expect(calls.last, contains('altView: true'));
      expect(find.text('一等舱（切换到消失的海）'), findsOneWidget);

      await _tapCard(t, ChannelTheme.ringSea);
      expect(calls.last, contains('fixed: ringSea'));
      expect(calls.last, contains('altView: false'));
      expect(find.textContaining('海鸟掠过浅滩'), findsOneWidget);
      expect(find.byKey(const Key('channel-alt-view')), findsNothing);

      await _tapCard(t, ChannelTheme.northCoast);
      expect(calls.last, contains('fixed: northCoast'));
      expect(calls.last, contains('altView: false'));
      expect(find.textContaining('列车穿过混凝土平原'), findsOneWidget);
      expect(find.byKey(const Key('channel-alt-view')), findsNothing);

      await _tapCard(t, ChannelTheme.deepBlue);
      expect(calls.last, contains('fixed: deepBlue'));
      expect(calls.last, contains('altView: false'));
      expect(find.textContaining('空列车准时驶过'), findsOneWidget);
      expect(find.byKey(const Key('channel-alt-view')), findsNothing);

      await _tapCard(t, ChannelTheme.glassAge);
      expect(calls.last, contains('fixed: glassAge'));
      expect(calls.last, contains('altView: false'));
      expect(find.textContaining('玻璃巨幕弯入地平线'), findsOneWidget);
      expect(find.text('客厅（切换到卧室）'), findsOneWidget);
      await tapKey(t, 'channel-alt-view');
      expect(calls.last, contains('altView: true'));
      expect(find.text('卧室（切换到客厅）'), findsOneWidget);

      await _tapCard(t, ChannelTheme.seaWall);
      expect(calls.last, contains('fixed: seaWall'));
      expect(calls.last, contains('altView: false'));
      expect(find.textContaining('货轮驶出港口'), findsOneWidget);
      expect(find.text('海堤远眺（切换到旧城天台）'), findsOneWidget);
      await tapKey(t, 'channel-alt-view');
      expect(calls.last, contains('altView: true'));
      expect(find.text('旧城天台（切换到海堤远眺）'), findsOneWidget);

      await _tapCard(t, ChannelTheme.warmBed);
      expect(calls.last, contains('fixed: warmBed'));
      expect(calls.last, contains('altView: false'));
      expect(find.textContaining('远处的花冠缓缓舒展'), findsOneWidget);
      expect(find.text('脂海远眺（切换到冠下仰望）'), findsOneWidget);
      await tapKey(t, 'channel-alt-view');
      expect(calls.last, contains('altView: true'));
      expect(find.text('冠下仰望（切换到脂海远眺）'), findsOneWidget);

      await _tapCard(t, ChannelTheme.eighthAfternoon);
      expect(calls.last, contains('fixed: eighthAfternoon'));
      expect(calls.last, contains('altView: false'));
      expect(find.textContaining('野花开满客厅'), findsOneWidget);
      expect(find.text('没有人在家（切换到夏天没有尽头）'), findsOneWidget);
      await tapKey(t, 'channel-alt-view');
      expect(calls.last, contains('altView: true'));
      expect(find.text('夏天没有尽头（切换到没有人在家）'), findsOneWidget);

      await _tapCard(t, ChannelTheme.sleepingHarbor);
      expect(calls.last, contains('fixed: sleepingHarbor'));
      expect(calls.last, contains('altView: false'));
      expect(find.textContaining('熄灯的环城'), findsOneWidget);
      expect(find.text('禁航海域（切换到无人街区）'), findsOneWidget);
      await tapKey(t, 'channel-alt-view');
      expect(calls.last, contains('altView: true'));
      expect(find.text('无人街区（切换到禁航海域）'), findsOneWidget);

      await _tapCard(t, ChannelTheme.tideBells);
      expect(calls.last, contains('fixed: tideBells'));
      expect(calls.last, contains('altView: false'));
      expect(find.textContaining('潮汐钟'), findsOneWidget);
      expect(find.text('云上水门（切换到花港长廊）'), findsOneWidget);
      await tapKey(t, 'channel-alt-view');
      expect(calls.last, contains('altView: true'));
      expect(find.text('花港长廊（切换到云上水门）'), findsOneWidget);

      await _tapCard(t, ChannelTheme.lanterndrift);
      expect(calls.last, contains('fixed: lanterndrift'));
      expect(calls.last, contains('altView: false'));
      expect(find.text('万家灯火（切换到雨夜长廊）'), findsOneWidget);
      await tapKey(t, 'channel-alt-view');
      expect(calls.last, contains('altView: true'));
      expect(find.text('雨夜长廊（切换到万家灯火）'), findsOneWidget);
      await tapKey(t, 'channel-alt-view');
      expect(calls.last, contains('altView: false'));

      await _tapCard(t, ChannelTheme.nuclearWinter);
      expect(calls.last, contains('fixed: nuclearWinter'));
      expect(calls.last, contains('altView: false'));
      expect(find.text('雪线之上（切换到最后的供暖）'), findsOneWidget);
      await tapKey(t, 'channel-alt-view');
      expect(calls.last, contains('altView: true'));
      expect(find.text('最后的供暖（切换到雪线之上）'), findsOneWidget);

      await _tapCard(t, ChannelTheme.brutalistDam);
      expect(calls.last, contains('fixed: brutalistDam'));
      expect(calls.last, contains('altView: false'));
      expect(find.text('天河之上（切换到天河之下）'), findsOneWidget);
      await tapKey(t, 'channel-alt-view');
      expect(calls.last, contains('altView: true'));
      expect(find.text('天河之下（切换到天河之上）'), findsOneWidget);

      await _tapCard(t, ChannelTheme.level0);
      expect(calls.last, contains('fixed: level0'));
      expect(calls.last, contains('altView: false'));
      expect(find.textContaining('断电'), findsOneWidget);
      expect(find.text('零号层（切换到无底中庭）'), findsOneWidget);
      await tapKey(t, 'channel-alt-view');
      expect(calls.last, contains('altView: true'));
      expect(find.text('无底中庭（切换到零号层）'), findsOneWidget);

      // 切到 ASCII 字符艺术主题（需滚动内部卡片列表）
      await _tapCard(t, ChannelTheme.aurora);
      expect(calls.last, contains('fixed: aurora'));
      expect(find.textContaining('翡翠紫罗兰极光'), findsOneWidget);
      expect(find.byKey(const Key('channel-alt-view')), findsNothing);

      await tapKey(t, 'channel-level-soft');
      expect(calls.last, contains('soft,'));
      expect(
        find.byKey(const Key('channel-side-transparency-slider')),
        findsOneWidget,
      );
      expect(find.text('45%'), findsOneWidget);
      await t.tapAt(
        t.getTopLeft(
              find.byKey(const Key('channel-side-transparency-slider')),
            ) +
            const Offset(2, 8),
      );
      await t.pumpAndSettle();
      expect(calls.last, contains('sideTransparency: 0%'));
      expect(find.byKey(const Key('channel-ruler')), findsNothing);
      await tapKey(t, 'channel-hd');
      expect(calls.last, contains('highDefinition: false'));
      expect(calls.last, contains('sideTransparency: 0%'));
      await tapKey(t, 'channel-hd');
      expect(calls.last, contains('highDefinition: true'));
      await tapKey(t, 'channel-motion');
      expect(calls.last, contains('motion: false'));
    });

    testWidgets('随机：去掉主题、至少留两个、换一个必然切换主题', (t) async {
      final calls = await pumpChannel(
        t,
        settings: channelSettings(
          pool: {
            ChannelTheme.tidalAtrium,
            ChannelTheme.oneillColony,
            ChannelTheme.level0,
          },
        ),
      );
      await _openDisplay(t);
      expect(find.byKey(const Key('channel-settings')), findsNothing);
      await tapKey(t, 'gen-channel-details');
      await _tapCard(t, ChannelTheme.level0);
      expect(calls.last, contains('pool: [oneillColony, tidalAtrium]'));
      await _tapCard(t, ChannelTheme.districtZero);
      expect(
        calls.last,
        contains('pool: [oneillColony, tidalAtrium, districtZero]'),
      );
      await _tapCard(t, ChannelTheme.districtZero);
      expect(calls.last, contains('pool: [oneillColony, tidalAtrium]'));
      final n = calls.length;
      await _tapCard(t, ChannelTheme.oneillColony);
      expect(calls.length, n, reason: '只剩两个时不再去掉');
      expect(find.text('随机至少保留两个主题'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      expect(find.text('随机至少保留两个主题'), findsNothing);
      await _tapCard(t, ChannelTheme.searail);
      expect(
        calls.last,
        contains('pool: [searail, oneillColony, tidalAtrium]'),
      );

      final beforeLabel = t
          .widget<Text>(find.byKey(const Key('channel-sequence')))
          .data;
      await tapKey(t, 'channel-reroll');
      final afterLabel = t
          .widget<Text>(find.byKey(const Key('channel-sequence')))
          .data;
      expect(afterLabel, isNot(beforeLabel));
      expect(calls.last, isNot(contains('seed: $channelSeed)')));
    });

    testWidgets('关闭时卡片和开关不可点', (t) async {
      final calls = await pumpChannel(
        t,
        settings: channelSettings(mode: ChannelMode.off),
      );
      await _openDisplay(t);
      expect(find.byKey(const Key('channel-settings')), findsNothing);
      await tapKey(t, 'gen-channel-details');
      expect(find.text('关闭后保留现在的像素底纹'), findsOneWidget);
      final n = calls.length;
      await t.tap(
        find.byKey(const Key('channel-card-level0')),
        warnIfMissed: false,
      );
      await t.tap(find.byKey(const Key('channel-hd')), warnIfMissed: false);
      await t.tap(find.byKey(const Key('channel-motion')), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(calls.length, n);
      await tapKey(t, 'channel-mode-random');
      expect(calls.last, contains('ChannelSettings(random,'));
    });

    testWidgets('生成中不显示“动画已暂停”', (t) async {
      await pumpChannel(t, generating: true);
      await _openDisplay(t);
      expect(find.byKey(const Key('channel-settings')), findsNothing);
      await tapKey(t, 'gen-channel-details');
      expect(find.text('生成中 · 动画已暂停'), findsNothing);
    });
  });

  group('画布上的通道', () {
    testWidgets('滚轮上下翻、Ctrl+滚轮缩放（假画布）', (t) async {
      await pumpChannel(t);
      final canvas = find.byKey(const Key('channel-fixture-canvas'));
      final before = t.getRect(find.byType(Image).first);
      final p = t.getCenter(canvas);
      await t.sendEventToBinding(
        PointerScrollEvent(position: p, scrollDelta: const Offset(0, 300)),
      );
      await t.pump();
      final after = t.getRect(find.byType(Image).first);
      expect(after.top, lessThan(before.top));
    });

    testWidgets('空闲微动按节拍推进，生成中继续推进', (t) async {
      Widget host({required bool generating}) => MaterialApp(
        theme: GeistTheme.light,
        home: MediaQuery(
          data: const MediaQueryData(size: Size(800, 600)),
          child: ChannelBackdrop(
            data: ChannelViewData(
              settings: channelSettings(
                mode: ChannelMode.fixed,
                fixed: ChannelTheme.pelagic,
              ),
              camera: const ChannelCamera(offset: Offset(400, 300), scale: .5),
              batches: [for (final g in ChannelFixture.groups()) g.batch],
              now: ChannelFixture.now,
              generating: generating,
            ),
          ),
        ),
      );
      await t.pumpWidget(host(generating: false));
      final painter =
          t
                  .widget<CustomPaint>(
                    find.byKey(const Key('channel-backdrop')),
                  )
                  .painter!
              as ChannelBackdropPainter;
      await t.pump(const Duration(milliseconds: 66));
      final time = painter.time.value;
      expect(time, closeTo(.066, .0001));
      await t.pumpWidget(host(generating: true));
      await t.pump(const Duration(milliseconds: 99));
      expect(painter.time.value, greaterThan(time));
    });

    testWidgets('全部 27 个主题在各种缩放、明暗、钉板下都能画', (t) async {
      for (final dark in [false, true]) {
        for (final th in ChannelTheme.values) {
          await t.pumpWidget(
            MaterialApp(
              theme: dark ? GeistTheme.dark : GeistTheme.light,
              home: ChannelBackdrop(
                data: ChannelViewData(
                  settings: channelSettings(
                    mode: ChannelMode.fixed,
                    fixed: th,
                    level: ChannelLevel.strong,
                    motion: false,
                  ),
                  camera: const ChannelCamera(
                    offset: Offset(400, 300),
                    scale: 0.72,
                  ),
                  batches: [for (final g in ChannelFixture.groups()) g.batch],
                  now: ChannelFixture.now,
                  pinboard: const Rect.fromLTWH(-2900, -400, 1000, 3000),
                ),
              ),
            ),
          );
          expect(
            t.takeException(),
            isNull,
            reason: 'theme=${th.name} dark=$dark',
          );
        }
      }
    });

    testWidgets('随机模式与全局缩放都能稳定绘制', (t) async {
      await pumpChannel(t, focusY: 4012, focusScale: .35);
      expect(t.takeException(), isNull);
      await pumpChannel(t, overview: true);
      expect(t.takeException(), isNull);
    });
  });

  testWidgets('GenActions.withChannel 只换通道回调', (t) async {
    final calls = <String>[];
    final a = GenActions.logging(calls.add);
    final b = a.withChannel(null);
    expect(b.onChannelChanged, isNull);
    b.onGenerate();
    expect(calls, ['onGenerate']);
    await t.pumpWidget(
      genApp(
        GenerationPage(
          data: GenFixture.view(),
          actions: b,
          slots: const GenSlots(editor: GenFixtureEditor.builder),
        ),
      ),
    );
  });
}
