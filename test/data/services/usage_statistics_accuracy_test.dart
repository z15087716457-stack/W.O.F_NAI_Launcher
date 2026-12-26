import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/network/dio_client.dart';
import 'package:nai_launcher/data/datasources/remote/nai_user_info_api_service.dart';
import 'package:nai_launcher/data/models/auth/saved_account.dart';
import 'package:nai_launcher/data/providers/account_manager_provider.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/services/anlas_statistics_service.dart';
import 'package:nai_launcher/data/services/anlas_usage_metrics.dart';
import 'package:nai_launcher/data/services/opus_battery_history.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/share_image_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_battery.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_scale.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_fixture.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_kit.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_page.dart';
import 'package:nai_launcher/presentation/widgets/common/text_editing_shortcuts.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_accounts.dart';
import 'package:nai_launcher/presentation/wiring/statistics_wiring.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/app_logger_test_isolation.dart';

Map<String, dynamic> _subscriptionJson({
  required int fixed,
  int purchased = 0,
  double? opusPercent,
}) => {
  'tier': 3,
  'active': true,
  'trainingStepsLeft': {
    'fixedTrainingStepsLeft': fixed,
    'purchasedTrainingSteps': purchased,
  },
  if (opusPercent != null)
    'usage': {
      'percent': opusPercent,
      'purchasedPercent': 0,
      'isNegative': false,
      'timeUntilNextPercent': 3600,
    },
};

class _FakeAccountManager extends AccountManagerNotifier {
  @override
  AccountManagerState build() => const AccountManagerState(isLoading: false);

  @override
  Future<void> updateSubscriptionExpiry(String id, int? expiresAt) async {}
}

class _StubShareSettings extends ShareImageSettingsNotifier {
  @override
  ShareImageSettings build() => const ShareImageSettings();
}

class _FakeUserInfoApi extends Fake implements NAIUserInfoApiService {
  _FakeUserInfoApi(this._responses);

  final List<Map<String, dynamic>> _responses;
  int calls = 0;

  @override
  Future<Map<String, dynamic>> getUserSubscription({
    Duration? receiveTimeout,
    Duration? sendTimeout,
  }) async {
    final idx = calls < _responses.length ? calls : _responses.length - 1;
    calls++;
    return _responses[idx];
  }
}

class _ControllableAuth extends AuthNotifier {
  _ControllableAuth(this._initial);

  final AuthState _initial;

  @override
  AuthState build() => _initial;

  void switchTo({
    required String accountId,
    Map<String, dynamic>? subscriptionInfo,
  }) {
    state = AuthState(
      status: AuthStatus.authenticated,
      accountId: accountId,
      subscriptionInfo: subscriptionInfo,
    );
  }
}

Future<void> _waitUntil(FutureOr<bool> Function() predicate) async {
  for (var i = 0; i < 100; i++) {
    if (await predicate()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Condition not met in time');
}

SettingsViewData _view({
  required SettingsPageId page,
  required DateTime now,
  SettingsAccountData? account,
  SettingsGenerationData? generation,
}) {
  final base = SettingsFixture.view(page: page);
  return SettingsViewData(
    page: page,
    values: base.values,
    now: now,
    version: base.version,
    modified: base.modified,
    options: base.options,
    lastChange: null,
    recent: base.recent,
    restartPending: false,
    attention: const [],
    account: account ?? base.account,
    canvas: base.canvas,
    shortcuts: base.shortcuts,
    generation: generation ?? base.generation,
    storage: base.storage,
    dictionaries: base.dictionaries,
    models: base.models,
    agent: base.agent,
    rag: base.rag,
    upscale: base.upscale,
    bridges: base.bridges,
    network: base.network,
    privacy: base.privacy,
    backup: base.backup,
    about: base.about,
  );
}

Future<void> _pumpSettings(WidgetTester tester, SettingsViewData data) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1552, 1000);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: GeistTheme.light,
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: UiScale(scale: 1, child: TextEditingShortcuts(child: child!)),
      ),
      home: Scaffold(
        body: WindowChromeScope(
          child: SettingsPage(data: data, actions: const SettingsActions()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(AppLoggerTestIsolation.setUp);

  tearDownAll(AppLoggerTestIsolation.tearDown);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('D13: hourly chart axis and cross-boundary battery windows', () {
    testWidgets('U1: morning spend aligns to calendar hour 00:00..23:00', (
      tester,
    ) async {
      final morningNow = DateTime(2026, 12, 26, 10, 30);
      final morningMetrics = const AnlasUsageMetrics().record(
        DateTime(2026, 12, 26, 10, 15),
        cost: 80,
      );
      await _pumpSettings(
        tester,
        _view(
          page: SettingsPageId.generation,
          now: morningNow,
          account: const SettingsAccountData(todayUsed: 80),
          generation: SettingsGenerationData(
            hourlyUsage: morningMetrics.hourly,
            billedToday: morningMetrics.billedCount,
            maxSingleToday: morningMetrics.maxDeduction,
          ),
        ),
      );

      final aside = find.ancestor(
        of: find.text('00:00'),
        matching: find.byType(SettingsAsideCard),
      );
      expect(aside, findsOneWidget);
      expect(
        find.descendant(of: aside, matching: find.text('11:00')),
        findsNothing,
      );
      expect(
        find.descendant(of: aside, matching: find.text('23:00')),
        findsOneWidget,
      );
      final bars = find.descendant(
        of: find.descendant(
          of: aside,
          matching: find.byWidgetPredicate(
            (w) => w is SizedBox && w.height == 38,
          ),
        ),
        matching: find.byType(Container),
      );
      expect(bars, findsNWidgets(24));
      expect(tester.getSize(bars.at(10)).height, closeTo(38.0, 0.01));
      expect(tester.getSize(bars.at(23)).height, closeTo(4.0, 0.01));

      // Night control at 23:30 keeps "现在" label and puts peak at index 23.
      final nightNow = DateTime(2026, 12, 26, 23, 30);
      final nightMetrics = const AnlasUsageMetrics().record(
        DateTime(2026, 12, 26, 23, 15),
        cost: 80,
      );
      await _pumpSettings(
        tester,
        _view(
          page: SettingsPageId.generation,
          now: nightNow,
          account: const SettingsAccountData(todayUsed: 80),
          generation: SettingsGenerationData(
            hourlyUsage: nightMetrics.hourly,
            billedToday: nightMetrics.billedCount,
            maxSingleToday: nightMetrics.maxDeduction,
          ),
        ),
      );
      final asideNight = find.ancestor(
        of: find.text('现在'),
        matching: find.byType(SettingsAsideCard),
      );
      expect(
        find.descendant(of: asideNight, matching: find.text('00:00')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    test('U2: cross-midnight and cross-7d intervals are excluded', () {
      final now = DateTime(2026, 12, 26, 9, 10);
      final midnight = DateTime(2026, 12, 26);
      final inWindow = [
        OpusBatterySample(
          at: DateTime(2026, 12, 26, 9, 0),
          regular: 40,
          reserve: 30,
          secondsPerPercent: 3600,
        ),
        OpusBatterySample(
          at: now,
          regular: 39,
          reserve: 30,
          secondsPerPercent: 3600,
        ),
      ];
      final withYesterday = [
        OpusBatterySample(
          at: DateTime(2026, 12, 25, 18, 0),
          regular: 90,
          reserve: 50,
          secondsPerPercent: 3600,
        ),
        ...inWindow,
      ];
      const expectedUsed = 1.0 + 600 / 3600;
      expect(
        opusBatteryUsage(withYesterday, midnight, now).used,
        closeTo(expectedUsed, 1e-4),
      );
      expect(
        opusBatteryUsage(withYesterday, midnight, now).recharged,
        closeTo(600 / 3600, 1e-4),
      );

      final cross7d = [
        OpusBatterySample(
          at: now.subtract(const Duration(days: 20)),
          regular: 100,
          reserve: 100,
          secondsPerPercent: 3600,
        ),
        ...inWindow,
      ];
      final stats = statisticsBattery(
        current: const UiBattery(
          regular: 39,
          reserve: 30,
          secondsPerPercent: 3600,
        ),
        samples: cross7d,
        dailyV5: const {},
        now: now,
      )!;
      expect(stats.windows[7]!.used!, closeTo(expectedUsed, 1e-4));
    });
  });

  group('D14: battery sampling coverage and estimated vs known charges', () {
    test('U3: continuous 30s generation preserves anchor and spend', () async {
      final container = ProviderContainer(
        overrides: [
          dioClientProvider.overrideWith((_) => throw StateError('offline')),
          imageGenerationDioClientProvider.overrideWith(
            (_) => throw StateError('offline'),
          ),
        ],
      );
      addTearDown(container.dispose);

      final store = container.read(opusBatteryHistoryProvider.notifier);
      final t0 = DateTime(2026, 12, 26, 14, 0);
      for (var i = 0; i <= 10; i++) {
        await store.record(
          'acc-fast',
          OpusBatterySample(
            at: t0.add(Duration(seconds: i * 30)),
            regular: 90.0 - i,
            reserve: 0,
            secondsPerPercent: 3600,
          ),
        );
        await store.record(
          'acc-slow',
          OpusBatterySample(
            at: t0.add(Duration(seconds: i * 60)),
            regular: 90.0 - i,
            reserve: 0,
            secondsPerPercent: 3600,
          ),
        );
      }

      final history = container.read(opusBatteryHistoryProvider).requireValue;
      final fastStats = statisticsBattery(
        current: const UiBattery(regular: 80, secondsPerPercent: 3600),
        samples: history['acc-fast']!,
        dailyV5: const {},
        now: t0.add(const Duration(minutes: 15)),
      )!;
      final slowStats = statisticsBattery(
        current: const UiBattery(regular: 80, secondsPerPercent: 3600),
        samples: history['acc-slow']!,
        dailyV5: const {},
        now: t0.add(const Duration(minutes: 15)),
      )!;

      expect(history['acc-fast']!.length, greaterThanOrEqualTo(6));
      expect(fastStats.windows[7]!.used!, greaterThanOrEqualTo(10.0));
      expect(slowStats.windows[7]!.used!, greaterThanOrEqualTo(10.0));
    });

    test(
      'U5: debounced balance drops are recorded as estimated/merged separately from known events',
      () async {
        final api = _FakeUserInfoApi([_subscriptionJson(fixed: 918)]);
        final container = ProviderContainer(
          overrides: [
            dioClientProvider.overrideWith((_) => throw StateError('offline')),
            imageGenerationDioClientProvider.overrideWith(
              (_) => throw StateError('offline'),
            ),
            authNotifierProvider.overrideWith(
              () => _ControllableAuth(
                AuthState(
                  status: AuthStatus.authenticated,
                  accountId: 'acc-u5',
                  subscriptionInfo: _subscriptionJson(fixed: 1000),
                ),
              ),
            ),
            naiUserInfoApiServiceProvider.overrideWithValue(api),
            accountManagerNotifierProvider.overrideWith(
              _FakeAccountManager.new,
            ),
            shareImageSettingsProvider.overrideWith(_StubShareSettings.new),
          ],
        );
        addTearDown(container.dispose);

        container.listen(anlasBalanceWatcherProvider, (_, _) {});
        final sub = container.read(subscriptionNotifierProvider.notifier);
        sub.schedulePostBillingRefresh(delay: const Duration(milliseconds: 20));
        sub.schedulePostBillingRefresh(delay: const Duration(milliseconds: 20));
        await _waitUntil(() async {
          final m = await container.read(anlasUsageMetricsProvider.future);
          return m.estimatedDrops == 1;
        });

        final metrics = container.read(anlasUsageMetricsProvider).requireValue;
        final stats = await container.read(
          anlasStatisticsServiceProvider.future,
        );
        expect(api.calls, 1);
        expect(stats.todayCostFor('acc-u5'), 82);
        expect(metrics.hourly.reduce((a, b) => a + b), 82);
        expect(metrics.estimatedDrops, 1);
        expect(metrics.maxEstimatedDrop, 82);
        expect(metrics.mergedDrops, 1);
        expect(metrics.billedCount, 0);
        expect(metrics.maxDeduction, 0);

        // Explicit known event populates billedCount & maxDeduction cleanly.
        await container
            .read(anlasUsageMetricsProvider.notifier)
            .record(cost: 20, accountId: 'acc-u5');
        final withKnown = container
            .read(anlasUsageMetricsProvider)
            .requireValue;
        expect(withKnown.billedCount, 1);
        expect(withKnown.maxDeduction, 20);
        expect(withKnown.estimatedDrops, 1);
      },
    );

    test(
      'U5 delayed: coalesced signals survive an unchanged lag refresh and expire after 2 unchanged refreshes',
      () async {
        final api = _FakeUserInfoApi([
          // Refresh 1: delayed server lag (balance still 1000).
          _subscriptionJson(fixed: 1000),
          // Refresh 2: delayed deduction lands (1000 -> 918).
          _subscriptionJson(fixed: 918),
          // Refresh 3: 2 free actions arrive, balance stays 918.
          _subscriptionJson(fixed: 918),
          // Refresh 4 & 5: 2 consecutive unchanged refreshes expire signals.
          _subscriptionJson(fixed: 918),
          _subscriptionJson(fixed: 918),
          // Refresh 6: single later deduction (918 -> 898) must NOT be merged.
          _subscriptionJson(fixed: 898),
        ]);
        final container = ProviderContainer(
          overrides: [
            dioClientProvider.overrideWith((_) => throw StateError('offline')),
            imageGenerationDioClientProvider.overrideWith(
              (_) => throw StateError('offline'),
            ),
            authNotifierProvider.overrideWith(
              () => _ControllableAuth(
                AuthState(
                  status: AuthStatus.authenticated,
                  accountId: 'acc-u5-lag',
                  subscriptionInfo: _subscriptionJson(fixed: 1000),
                ),
              ),
            ),
            naiUserInfoApiServiceProvider.overrideWithValue(api),
            accountManagerNotifierProvider.overrideWith(
              _FakeAccountManager.new,
            ),
            shareImageSettingsProvider.overrideWith(_StubShareSettings.new),
          ],
        );
        addTearDown(container.dispose);

        container.listen(anlasBalanceWatcherProvider, (_, _) {});
        final sub = container.read(subscriptionNotifierProvider.notifier);

        // Two coalesced paid actions whose deduction lands on the 2nd refresh.
        sub.schedulePostBillingRefresh(delay: const Duration(milliseconds: 20));
        sub.schedulePostBillingRefresh(delay: const Duration(milliseconds: 20));
        await _waitUntil(() => api.calls == 1);
        expect(await sub.refreshBalance(), isTrue);
        await _waitUntil(() async {
          final m = await container.read(anlasUsageMetricsProvider.future);
          return m.estimatedDrops == 1;
        });

        final afterDelayed = container
            .read(anlasUsageMetricsProvider)
            .requireValue;
        final stats = await container.read(
          anlasStatisticsServiceProvider.future,
        );
        expect(api.calls, 2);
        expect(stats.todayCostFor('acc-u5-lag'), 82);
        expect(afterDelayed.estimatedDrops, 1);
        expect(afterDelayed.maxEstimatedDrop, 82);
        expect(afterDelayed.mergedDrops, 1);

        // Two free signals followed by 2 consecutive unchanged refreshes expire.
        sub.schedulePostBillingRefresh(delay: const Duration(milliseconds: 20));
        sub.schedulePostBillingRefresh(delay: const Duration(milliseconds: 20));
        await _waitUntil(() => api.calls == 3);
        expect(await sub.refreshBalance(), isTrue);
        expect(await sub.refreshBalance(), isTrue);
        expect(await sub.refreshBalance(), isTrue);
        await _waitUntil(() async {
          final m = await container.read(anlasUsageMetricsProvider.future);
          return m.estimatedDrops == 2;
        });

        final afterExpiry = container
            .read(anlasUsageMetricsProvider)
            .requireValue;
        final reloadedStats = await container.read(
          anlasStatisticsServiceProvider.future,
        );
        expect(api.calls, 6);
        expect(reloadedStats.todayCostFor('acc-u5-lag'), 102);
        expect(afterExpiry.estimatedDrops, 2);
        expect(afterExpiry.mergedDrops, 1);
        expect(afterExpiry.maxEstimatedDrop, 82);
      },
    );

    testWidgets(
      'U5 UI: _TodayUsage surfaces estimated and merged balance drops separately from confirmed charges',
      (tester) async {
        final now = DateTime(2026, 12, 26, 15, 0);
        // Estimated-only state: never displays misleading "0" confirmed charge.
        await _pumpSettings(
          tester,
          _view(
            page: SettingsPageId.generation,
            now: now,
            account: const SettingsAccountData(todayUsed: 82),
            generation: const SettingsGenerationData(
              battery: UiBattery(regular: 70, secondsPerPercent: 3600),
              billedToday: 0,
              maxSingleToday: 0,
              estimatedDropsToday: 2,
              maxEstimatedDropToday: 82,
              mergedDropsToday: 1,
            ),
          ),
        );
        final anlasTile = find.byKey(const Key('today-anlas'));
        expect(
          find.descendant(of: anlasTile, matching: find.text('约 2 次余额变动')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: anlasTile, matching: find.text('0 张按 Anlas 计费')),
          findsNothing,
        );
        final estimatedRow = find.byKey(const Key('today-estimated-drops'));
        expect(estimatedRow, findsOneWidget);
        expect(
          find.descendant(
            of: estimatedRow,
            matching: find.text('2 次，含 1 次合并，最大差值 82'),
          ),
          findsOneWidget,
        );
        final maxSingleRow = find.byKey(const Key('today-max-single'));
        expect(
          find.descendant(of: maxSingleRow, matching: find.text('最大单次消耗')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: maxSingleRow, matching: find.text('—')),
          findsOneWidget,
        );

        // Mixed state: confirmed and estimated counts appear separately.
        await _pumpSettings(
          tester,
          _view(
            page: SettingsPageId.generation,
            now: now,
            account: const SettingsAccountData(todayUsed: 102),
            generation: const SettingsGenerationData(
              battery: UiBattery(regular: 70, secondsPerPercent: 3600),
              billedToday: 1,
              maxSingleToday: 20,
              estimatedDropsToday: 1,
              maxEstimatedDropToday: 82,
              mergedDropsToday: 0,
            ),
          ),
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('today-anlas')),
            matching: find.text('1 张按 Anlas 计费'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('today-estimated-drops')),
            matching: find.text('1 次，最大差值 82'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: maxSingleRow, matching: find.text('20')),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('D15: per-account stats isolation and monthly quota bar', () {
    test(
      'U4A: switching accounts isolates Anlas totals and detail metrics',
      () async {
        final api = _FakeUserInfoApi([
          _subscriptionJson(fixed: 880, opusPercent: 75),
        ]);
        final auth = _ControllableAuth(
          AuthState(
            status: AuthStatus.authenticated,
            accountId: 'acc-a',
            subscriptionInfo: _subscriptionJson(fixed: 1000, opusPercent: 80),
          ),
        );
        final container = ProviderContainer(
          overrides: [
            dioClientProvider.overrideWith((_) => throw StateError('offline')),
            imageGenerationDioClientProvider.overrideWith(
              (_) => throw StateError('offline'),
            ),
            authNotifierProvider.overrideWith(() => auth),
            naiUserInfoApiServiceProvider.overrideWithValue(api),
            accountManagerNotifierProvider.overrideWith(
              _FakeAccountManager.new,
            ),
            shareImageSettingsProvider.overrideWith(_StubShareSettings.new),
          ],
        );
        addTearDown(container.dispose);

        container.listen(anlasBalanceWatcherProvider, (_, _) {});
        await container
            .read(subscriptionNotifierProvider.notifier)
            .refreshBalance();
        await _waitUntil(() async {
          final stats = await container.read(
            anlasStatisticsServiceProvider.future,
          );
          final metrics = await container.read(
            anlasUsageMetricsProvider.future,
          );
          return stats.todayCostFor('acc-a') == 120 &&
              metrics.estimatedDrops == 1;
        });

        auth.switchTo(
          accountId: 'acc-b',
          subscriptionInfo: _subscriptionJson(fixed: 500, opusPercent: 100),
        );
        container.read(subscriptionNotifierProvider);
        await Future<void>.delayed(const Duration(milliseconds: 30));

        final stats = await container.read(
          anlasStatisticsServiceProvider.future,
        );
        final metrics = await container.read(anlasUsageMetricsProvider.future);
        final accountBView = settingsAccountsData([
          SettingsAccountFact(
            account: SavedAccount(
              id: 'acc-b',
              email: 'b@example.invalid',
              nickname: 'AccountB',
              createdAt: DateTime(2026),
              accountType: AccountType.token,
            ),
            current: true,
            credentialExpired: false,
            balance: 500,
            tier: 3,
            subscriptionAnlas: 500,
            purchasedAnlas: 0,
          ),
        ], todayUsed: stats.todayCostFor('acc-b'));

        expect(stats.todayCostFor('acc-a'), 120);
        expect(stats.todayCostFor('acc-b'), 0);
        expect(accountBView.todayUsed, 0);
        expect(metrics.estimatedDrops, 0);
        expect(metrics.hourly, isEmpty);

        // Multi-account round-trip + scoped write stays strictly on Account A.
        await stats.recordCost(35, accountId: 'acc-a', estimated: true);
        expect(stats.todayCostFor('acc-a'), 155);
        expect(stats.todayCostFor('acc-b'), 0);
        expect(stats.getDailyStats(days: 7, accountId: 'acc-a').last.cost, 155);
        expect(stats.getDailyStats(days: 7, accountId: 'acc-b').last.cost, 0);

        // Switching back to Account A restores A's isolated detail metrics.
        auth.switchTo(
          accountId: 'acc-a',
          subscriptionInfo: _subscriptionJson(fixed: 845, opusPercent: 74),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final backToA = await container.read(anlasUsageMetricsProvider.future);
        expect(backToA.estimatedDrops, 2);
        expect(backToA.hourly.reduce((a, b) => a + b), 155);
        expect(
          container
              .read(anlasUsageMetricsProvider.notifier)
              .metricsFor('acc-b')
              .estimatedDrops,
          0,
        );
      },
    );

    testWidgets('U4B: overview monthly quota bar excludes purchased Anlas', (
      tester,
    ) async {
      final now = DateTime(2026, 12, 26, 12, 0);
      Future<double> barFor({
        required int? subscriptionAnlas,
        required int? purchasedAnlas,
        required int total,
      }) async {
        await _pumpSettings(
          tester,
          _view(
            page: SettingsPageId.overview,
            now: now,
            account: SettingsAccountData(
              monthlyAnlas: 10000,
              todayUsed: 0,
              subscriptionAnlas: subscriptionAnlas,
              purchasedAnlas: purchasedAnlas,
              accounts: [
                SettingsAccount(
                  id: 'acc-opus',
                  name: 'OpusUser',
                  tier: SettingsTier.opus,
                  anlas: total,
                  loginKind: SettingsLoginKind.token,
                  maskedId: 'tok-****0001',
                  current: true,
                  isDefault: true,
                ),
              ],
            ),
          ),
        );
        final bar = tester.widget<SettingsBar>(
          find.descendant(
            of: find.byKey(const Key('settings-account-hero')),
            matching: find.byType(SettingsBar),
          ),
        );
        return bar.value;
      }

      expect(
        await barFor(subscriptionAnlas: 0, purchasedAnlas: 10000, total: 10000),
        0.0,
      );
      expect(
        await barFor(
          subscriptionAnlas: 5000,
          purchasedAnlas: 10000,
          total: 15000,
        ),
        closeTo(0.5, 1e-6),
      );
      expect(
        await barFor(
          subscriptionAnlas: null,
          purchasedAnlas: 10000,
          total: 10000,
        ),
        0.0,
      );
      expect(find.textContaining('未读取'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    test(
      'U4A concurrent: simultaneous A/B recordCost calls persist without clobbering',
      () async {
        final container = ProviderContainer(
          overrides: [
            dioClientProvider.overrideWith((_) => throw StateError('offline')),
            imageGenerationDioClientProvider.overrideWith(
              (_) => throw StateError('offline'),
            ),
          ],
        );
        addTearDown(container.dispose);

        final stats = await container.read(
          anlasStatisticsServiceProvider.future,
        );
        await Future.wait([
          stats.recordCost(10, accountId: 'acc-a', estimated: true),
          stats.recordCost(20, accountId: 'acc-b', estimated: true),
          stats.recordCost(15, accountId: 'acc-a', estimated: true),
        ]);

        // Reload in a fresh container to verify serialized persistence on disk.
        final reloadedContainer = ProviderContainer(
          overrides: [
            dioClientProvider.overrideWith((_) => throw StateError('offline')),
            imageGenerationDioClientProvider.overrideWith(
              (_) => throw StateError('offline'),
            ),
          ],
        );
        addTearDown(reloadedContainer.dispose);

        final reloadedStats = await reloadedContainer.read(
          anlasStatisticsServiceProvider.future,
        );
        await reloadedContainer.read(anlasUsageMetricsProvider.future);
        final metricsNotifier = reloadedContainer.read(
          anlasUsageMetricsProvider.notifier,
        );

        expect(reloadedStats.todayCostFor('acc-a'), 25);
        expect(reloadedStats.todayCostFor('acc-b'), 20);
        expect(metricsNotifier.metricsFor('acc-a').estimatedDrops, 2);
        expect(metricsNotifier.metricsFor('acc-b').estimatedDrops, 1);
        expect(
          metricsNotifier.metricsFor('acc-a').hourly.reduce((a, b) => a + b),
          25,
        );
        expect(
          metricsNotifier.metricsFor('acc-b').hourly.reduce((a, b) => a + b),
          20,
        );
      },
    );
  });
}
