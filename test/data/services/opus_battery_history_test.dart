import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/services/anlas_usage_metrics.dart';
import 'package:nai_launcher/data/services/opus_battery_history.dart';
import 'package:nai_launcher/l10n/app_localizations_zh.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/opus_battery_provider.dart';
import 'package:nai_launcher/presentation/providers/share_image_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_battery.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/ui/statistics/statistics_contract.dart';
import 'package:nai_launcher/presentation/wiring/opus_battery_mapping.dart';
import 'package:nai_launcher/presentation/wiring/statistics_wiring.dart';

class _TestAuth extends AuthNotifier {
  @override
  AuthState build() => const AuthState(accountId: 'acc-a');

  void setAccount(String? id) => state = AuthState(accountId: id);
}

class _TestSubscription extends SubscriptionNotifier {
  @override
  SubscriptionState build() => const SubscriptionState.initial();

  void publish(UserSubscription subscription) =>
      state = SubscriptionState.loaded(subscription);
}

class _TestShareSettings extends ShareImageSettingsNotifier {
  @override
  ShareImageSettings build() => const ShareImageSettings(
    warnLowOpusBattery: true,
    lowOpusBatteryThreshold: 20,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('UiBattery & mapping', () {
    test('derives phases, colors, recharge rates, ETA and image estimates', () {
      final c = UiColors.fromTheme(GeistTheme.light);
      final l = AppLocalizationsZh();

      const charging = UiBattery(
        regular: 67.4,
        reserve: 50,
        secondsPerPercent: 3600,
      );
      expect(charging.usingReserve, isFalse);
      expect(charging.active, 67.4);
      expect(charging.hasReserve, isTrue);
      expect(charging.recharging, isTrue);
      expect(charging.perHour, closeTo(1.0, 1e-6));
      expect(charging.perDay, closeTo(24.0, 1e-6));
      expect(charging.untilFull, const Duration(hours: 33));
      expect(charging.untilFree, isNull);
      expect(charging.imagesLeft, ((67.4 + 50) * 17.3).round());
      // 按步数线性缩放：28 步少于 23 步，14 步多于 23 步
      expect(
        charging.imagesLeftFor(steps: 28),
        ((67.4 + 50) * 17.3 * 23 / 28).round(),
      );
      expect(
        charging.imagesLeftFor(steps: 14),
        ((67.4 + 50) * 17.3 * 23 / 14).round(),
      );
      expect(
        UiBattery.percentPerImageFor(steps: 28),
        greaterThan(UiBattery.percentPerImageFor(steps: 23)),
      );
      expect(
        UiBattery.percentPerImageFor(steps: 14),
        lessThan(UiBattery.percentPerImageFor(steps: 23)),
      );
      expect(charging.phase, UiBatteryPhase.charging);
      expect(charging.color(c), c.accent);
      expect(UiBatteryFormat.number(67.44), '67.4');
      expect(UiBatteryFormat.number(100.0), '100');
      expect(UiBatteryFormat.clock(5405), '1:30:05');
      expect(UiBatteryFormat.clock(95), '01:35');
      expect(
        UiBatteryFormat.duration(l, const Duration(days: 1, hours: 3)),
        l.battery_daysHours(1, 3),
      );

      const full = UiBattery(regular: 147, secondsPerPercent: 6000);
      expect(full.phase, UiBatteryPhase.full);
      expect(full.recharging, isFalse);
      expect(full.untilFull, isNull);

      const low = UiBattery(regular: 12.5, secondsPerPercent: 6000);
      expect(low.phase, UiBatteryPhase.low);
      expect(low.color(c), c.warn);

      const critical = UiBattery(regular: 3.2, secondsPerPercent: 6000);
      expect(critical.phase, UiBatteryPhase.critical);
      expect(critical.color(c), c.error);

      const paused = UiBattery(regular: 55, secondsPerPercent: 0);
      expect(paused.phase, UiBatteryPhase.paused);
      expect(paused.untilFull, isNull);

      const reserve = UiBattery(
        regular: 0,
        reserve: 82.5,
        secondsPerPercent: 6000,
      );
      expect(reserve.usingReserve, isTrue);
      expect(reserve.active, 82.5);
      expect(reserve.phase, UiBatteryPhase.reserve);
      expect(reserve.color(c), c.quotaReserve);

      const exhausted = UiBattery(
        regular: 0,
        reserve: 0,
        exhausted: true,
        secondsPerPercent: 3600,
        debt: 2.2,
      );
      expect(exhausted.active, 0);
      expect(exhausted.imagesLeft, 0);
      expect(exhausted.phase, UiBatteryPhase.exhausted);
      expect(exhausted.color(c), c.error);
      expect(exhausted.untilFree, const Duration(hours: 4));
    });

    test('maps OpusUsage and subscription renewal date accurately', () {
      final mapped = uiBatteryFromUsage(
        const OpusUsage(
          percent: -3.5,
          purchasedPercent: 10,
          isNegative: true,
          timeUntilNextPercent: 5400,
        ),
      );
      expect(mapped.regular, 0);
      expect(mapped.reserve, 10);
      expect(mapped.exhausted, isTrue);
      expect(mapped.secondsPerPercent, 5400);
      expect(mapped.debt, 3.5);

      expect(uiBatteryOf(null), isNull);
      expect(uiBatteryOf(const UserSubscription(tier: 1)), isNull);
      expect(
        subscriptionRenewsAt(const UserSubscription(expiresAt: 1798761600)),
        DateTime.fromMillisecondsSinceEpoch(1798761600 * 1000),
      );
    });
  });

  group('OpusBatteryHistoryStore & opusBatteryUsage', () {
    test('estimates regular recharge, regular spend and reserve spend', () {
      final t0 = DateTime(2026, 12, 7, 10, 0);
      final samples = [
        // 1 小时应回充 1%（secondsPerPercent=3600），但实际从 80 跌到 71 => 消耗 10%，回充 1%
        OpusBatterySample(
          at: t0,
          regular: 80,
          reserve: 50,
          secondsPerPercent: 3600,
        ),
        OpusBatterySample(
          at: t0.add(const Duration(hours: 1)),
          regular: 71,
          reserve: 50,
          secondsPerPercent: 3600,
        ),
        // 接下来 1 小时常规归零且备用掉 12%
        OpusBatterySample(
          at: t0.add(const Duration(hours: 2)),
          regular: 0,
          reserve: 38,
          secondsPerPercent: 3600,
        ),
      ];
      final usage = opusBatteryUsage(
        samples,
        t0,
        t0.add(const Duration(hours: 3)),
      );
      // 段1: usedRegular=10, recharged=1
      // 段2: expected=1, delta=-71, usedRegular=72, reserveUsed=12, recharged=1
      expect(usage.used, closeTo(94.0, 1e-6));
      expect(usage.recharged, closeTo(2.0, 1e-6));
    });

    test(
      'deduplicates idleGap, coalesces minGap, prunes >35d and persists',
      () async {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final store = container.read(opusBatteryHistoryProvider.notifier);
        final t0 = DateTime(2026, 12, 7, 12, 0);

        // 旧记录（40 天前）
        await store.record(
          'acc-a',
          OpusBatterySample(
            at: t0.subtract(const Duration(days: 40)),
            regular: 50,
            reserve: 0,
          ),
        );
        // 当前记录 -> 清理掉 40 天前旧记录
        await store.record(
          'acc-a',
          OpusBatterySample(
            at: t0,
            regular: 80,
            reserve: 10,
            secondsPerPercent: 6000,
          ),
        );
        // 10 分钟后同电量 -> idleGap (30m) 内去重跳过
        await store.record(
          'acc-a',
          OpusBatterySample(
            at: t0.add(const Duration(minutes: 10)),
            regular: 80.02,
            reserve: 10,
            secondsPerPercent: 6000,
          ),
        );
        // 30 秒内电量变化 -> 保留首条锚点，不因连续快速采样丢失消耗记录
        await store.record(
          'acc-a',
          OpusBatterySample(
            at: t0.add(const Duration(seconds: 30)),
            regular: 78.5,
            reserve: 10,
            secondsPerPercent: 6000,
          ),
        );
        // 5 分钟后再次变化 -> 正常追加
        await store.record(
          'acc-a',
          OpusBatterySample(
            at: t0.add(const Duration(minutes: 5)),
            regular: 74.0,
            reserve: 10,
            secondsPerPercent: 6000,
          ),
        );
        // 独立账号互不干扰
        await store.record(
          'acc-b',
          OpusBatterySample(at: t0, regular: 100, reserve: 0),
        );

        final map = container.read(opusBatteryHistoryProvider).requireValue;
        expect(map['acc-a'], hasLength(3));
        expect(map['acc-a']![0].regular, 80.0);
        expect(map['acc-a']![1].regular, 78.5);
        expect(map['acc-a']![2].regular, 74.0);
        expect(map['acc-b'], hasLength(1));

        // 验证 JSON 编解码与重读持久化一致
        final prefs = await SharedPreferences.getInstance();
        final decoded = OpusBatteryHistoryStore.decode(
          prefs.getString(OpusBatteryHistoryStore.storageKey),
        );
        expect(decoded['acc-a'], hasLength(3));
        expect(decoded['acc-a']!.last.regular, 74.0);
      },
    );
  });

  group('opusBatteryWatcherProvider', () {
    test(
      'updates timestamp, records history, and notifies once on threshold cross',
      () async {
        final container = ProviderContainer(
          overrides: [
            authNotifierProvider.overrideWith(_TestAuth.new),
            subscriptionNotifierProvider.overrideWith(_TestSubscription.new),
            shareImageSettingsProvider.overrideWith(_TestShareSettings.new),
          ],
        );
        addTearDown(container.dispose);

        container.read(opusBatteryWatcherProvider);
        final sub =
            container.read(subscriptionNotifierProvider.notifier)
                as _TestSubscription;

        // 25% -> 高于 20% 阈值，不提醒
        sub.publish(
          const UserSubscription(
            tier: 3,
            active: true,
            usage: OpusUsage(percent: 25, timeUntilNextPercent: 6000),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(container.read(subscriptionUpdatedAtProvider), isNotNull);
        expect(container.read(opusLowBatteryNoticeProvider), isNull);

        // 25% -> 18%：跌破 20%，触发提醒
        sub.publish(
          const UserSubscription(
            tier: 3,
            active: true,
            usage: OpusUsage(percent: 18, timeUntilNextPercent: 6000),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(container.read(opusLowBatteryNoticeProvider), 20);

        // 清除后继续下跌 18% -> 12%：不再重复触发
        container.read(opusLowBatteryNoticeProvider.notifier).state = null;
        sub.publish(
          const UserSubscription(
            tier: 3,
            active: true,
            usage: OpusUsage(percent: 12, timeUntilNextPercent: 6000),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(container.read(opusLowBatteryNoticeProvider), isNull);

        // 切换到账号 B，首帧 15% 不误触（无前值），回升到 30% 后若直接耗尽也不误触低电量
        (container.read(authNotifierProvider.notifier) as _TestAuth).setAccount(
          'acc-b',
        );
        sub.publish(
          const UserSubscription(
            tier: 3,
            active: true,
            usage: OpusUsage(percent: 15, timeUntilNextPercent: 6000),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(container.read(opusLowBatteryNoticeProvider), isNull);

        sub.publish(
          const UserSubscription(
            tier: 3,
            active: true,
            usage: OpusUsage(percent: 30, timeUntilNextPercent: 6000),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        sub.publish(
          const UserSubscription(
            tier: 3,
            active: true,
            usage: OpusUsage(
              percent: 0,
              isNegative: true,
              timeUntilNextPercent: 6000,
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(container.read(opusLowBatteryNoticeProvider), isNull);

        final history = await container.read(opusBatteryHistoryProvider.future);
        expect(history['acc-a'], isNotEmpty);
        expect(history['acc-b'], isNotEmpty);
      },
    );
  });

  group('statisticsBattery & library backfill', () {
    test(
      'combines measured samples with V5 gallery backfill and window metrics',
      () {
        final now = DateTime(2026, 12, 7, 18, 0);
        const current = UiBattery(
          regular: 70,
          reserve: 20,
          secondsPerPercent: 3600,
        );
        final samples = [
          OpusBatterySample(
            at: now.subtract(const Duration(hours: 48)),
            regular: 90,
            reserve: 20,
            secondsPerPercent: 3600,
          ),
          OpusBatterySample(
            at: now.subtract(const Duration(hours: 24)),
            regular: 0,
            reserve: 20,
            exhausted: true,
            secondsPerPercent: 3600,
          ),
          OpusBatterySample(
            at: now.subtract(const Duration(hours: 20)),
            regular: 12,
            reserve: 20,
            secondsPerPercent: 3600,
          ),
          OpusBatterySample(
            at: now,
            regular: 70,
            reserve: 20,
            secondsPerPercent: 3600,
          ),
        ];
        final dailyV5 = {
          DateTime(2026, 12, 3): 173, // ≈ 10%
          DateTime(2026, 12, 4): 346, // ≈ 20%
        };

        final battery = statisticsBattery(
          current: current,
          samples: samples,
          dailyV5: dailyV5,
          now: now,
        );
        expect(battery, isNotNull);
        expect(battery!.samples, hasLength(4));
        expect(battery.estimated, isNotEmpty);
        expect(battery.estimated.last.at, samples.first.at);

        final w7 = battery.windows[7]!;
        expect(w7.used, isNotNull);
        expect(w7.used!, greaterThan(0));
        expect(w7.lowest, 0);
        expect(w7.emptyHours, closeTo(4.0, 1e-6));

        final v5Map = statisticsDailyV5(
          StatsSnapshot(
            libraryTotal: 5,
            images: 5,
            favorites: 0,
            bytes: 100,
            withMetadata: 5,
            weekHour: List.filled(168, 0),
            models: const [],
            resolutions: const [],
            samplers: const [],
            steps: const [],
            cfg: const [],
            noiseSchedules: const [],
            sizeBuckets: List.filled(5, const StatsSizeBucket(0, 0)),
            dailyImages: const {},
            dailyModels: [
              StatsModelDay(DateTime(2026, 12, 5), 'nai-diffusion-5-full', 10),
              StatsModelDay(
                DateTime(2026, 12, 5),
                'nai-diffusion-5-curated',
                5,
              ),
              StatsModelDay(
                DateTime(2026, 12, 5),
                'nai-diffusion-4-5-full',
                99,
              ),
            ],
            monthlyBytes: const {},
            dailyAnlas: const {},
          ),
        );
        expect(v5Map, {DateTime(2026, 12, 5): 15});
      },
    );
  });

  group('AnlasUsageMetrics billedCount', () {
    test(
      'increments on positive cost and stays backwards-compatible with old JSON',
      () {
        final t0 = DateTime(2026, 12, 7, 14, 0);
        var m = const AnlasUsageMetrics().record(t0, cost: 20);
        expect(m.billedCount, 1);
        m = m.record(t0, cost: 40);
        expect(m.billedCount, 2);
        m = m.record(t0, warning: true);
        expect(m.billedCount, 2);

        final roundTrip = AnlasUsageMetrics.decode(
          '{"version":1,"day":"2026-12-07","hourly":[${List.filled(24, 0).join(',')}],"warnings":1,"maxDeduction":40,"exhausted":1,"billed":2}',
        );
        expect(roundTrip.billedCount, 2);

        final legacy = AnlasUsageMetrics.decode(
          '{"version":1,"day":"2026-12-07","hourly":[${List.filled(24, 0).join(',')}],"warnings":0,"maxDeduction":0}',
        );
        expect(legacy.billedCount, 0);
      },
    );
  });
}
