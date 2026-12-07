import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/services/anlas_usage_metrics.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/l10n/app_localizations_zh.dart';
import 'package:nai_launcher/presentation/providers/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/opus_battery_provider.dart';
import 'package:nai_launcher/presentation/providers/share_image_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_battery.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_contract.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_popovers.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_fixture.dart';
import 'package:nai_launcher/presentation/ui/statistics/statistics_battery.dart';
import 'package:nai_launcher/presentation/ui/statistics/statistics_contract.dart';
import 'package:nai_launcher/presentation/ui/statistics/statistics_fixture.dart';
import 'package:nai_launcher/presentation/utils/asset_protection_guard.dart';

import '../../helpers/studio_capture_fonts.dart';
import 'settings/settings_test_harness.dart';
import 'statistics/stats_test_harness.dart';

class _StubAuth extends AuthNotifier {
  _StubAuth(this._id);
  final String _id;
  @override
  AuthState build() => AuthState(accountId: _id);
}

class _StubSubscription extends SubscriptionNotifier {
  _StubSubscription(this._subscription);
  final UserSubscription _subscription;
  @override
  SubscriptionState build() => SubscriptionState.loaded(_subscription);
}

class _StubShareSettings extends ShareImageSettingsNotifier {
  _StubShareSettings(this._settings);
  final ShareImageSettings _settings;
  @override
  ShareImageSettings build() => _settings;
}

Future<void> _maybeCapture(
  WidgetTester t,
  Finder boundary,
  String name, {
  Rect? crop,
}) async {
  final dir = Platform.environment['CAPTURE_BATTERY_SURFACES'];
  if (dir == null || dir.isEmpty) return;
  final box = t.renderObject<RenderRepaintBoundary>(boundary);
  final origin = t.getTopLeft(boundary);
  await t.runAsync(() async {
    final full = await box.toImage(pixelRatio: 1);
    ui.Image out = full;
    if (crop != null) {
      final shifted = crop.shift(-origin);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        full,
        shifted,
        Rect.fromLTWH(0, 0, shifted.width, shifted.height),
        Paint(),
      );
      out = await recorder.endRecording().toImage(
        shifted.width.ceil(),
        shifted.height.ceil(),
      );
    }
    final bytes = await out.toByteData(format: ui.ImageByteFormat.png);
    Directory(dir).createSync(recursive: true);
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    if (!identical(out, full)) out.dispose();
    full.dispose();
  });
}

void main() {
  setUpAll(loadStudioCaptureFonts);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AssetProtectionGuard V5 exhausted confirmation', () {
    Future<({bool result, ProviderContainer container})> runGuard(
      WidgetTester t, {
      required UserSubscription subscription,
      required ShareImageSettings settings,
      required String model,
      int cost = 20,
      bool tapConfirm = true,
      bool thirdParty = false,
      Set<String> preConfirmed = const {},
      String accountId = 'acc-1',
    }) async {
      final endpoint = NaiApiEndpointService();
      if (thirdParty) {
        endpoint.setCurrent(
          NaiApiEndpointConfig.fromInput(
            mainBaseUrl: 'https://relay.example/v1',
          ),
        );
      }
      late WidgetRef capturedRef;
      late BuildContext capturedContext;
      await t.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            naiApiEndpointServiceProvider.overrideWithValue(endpoint),
            authNotifierProvider.overrideWith(() => _StubAuth(accountId)),
            subscriptionNotifierProvider.overrideWith(
              () => _StubSubscription(subscription),
            ),
            shareImageSettingsProvider.overrideWith(
              () => _StubShareSettings(settings),
            ),
            opusExhaustedConfirmedProvider.overrideWith((ref) => preConfirmed),
          ],
          child: MaterialApp(
            theme: GeistTheme.light,
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  capturedRef = ref;
                  capturedContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      // 激活订阅 provider（与真实运行期一致，container.exists 为 true）。
      capturedRef.read(subscriptionNotifierProvider);
      final container = ProviderScope.containerOf(capturedContext);
      final future = AssetProtectionGuard.confirmHighAnlasCost(
        context: capturedContext,
        ref: capturedRef,
        cost: cost,
        model: model,
      );
      await t.pumpAndSettle();
      final l = AppLocalizationsZh();
      final confirmBtn = find.text(l.battery_exhaustConfirm);
      if (confirmBtn.evaluate().isNotEmpty) {
        await t.tap(tapConfirm ? confirmBtn : find.text(l.common_cancel));
        await t.pumpAndSettle();
      }
      return (result: await future, container: container);
    }

    const exhaustedSub = UserSubscription(
      tier: 3,
      active: true,
      trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 5000),
      usage: OpusUsage(
        percent: -2,
        isNegative: true,
        timeUntilNextPercent: 6000,
      ),
    );
    const guardSettings = ShareImageSettings(
      confirmOpusExhausted: true,
      warnHighAnlasCost: false,
    );

    testWidgets(
      'prompts on exhausted V5, cancels cleanly, and remembers after confirm',
      (t) async {
        final l = AppLocalizationsZh();
        final cancelled = await runGuard(
          t,
          subscription: exhaustedSub,
          settings: guardSettings,
          model: ImageModels.animeDiffusionV5Full,
          tapConfirm: false,
        );
        expect(cancelled.result, isFalse);
        expect(
          cancelled.container.read(opusExhaustedConfirmedProvider),
          isEmpty,
        );

        final confirmed = await runGuard(
          t,
          subscription: exhaustedSub,
          settings: guardSettings,
          model: ImageModels.animeDiffusionV5Full,
          tapConfirm: true,
        );
        expect(confirmed.result, isTrue);
        expect(
          confirmed.container.read(opusExhaustedConfirmedProvider),
          contains('acc-1'),
        );
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        final metrics = await confirmed.container.read(
          anlasUsageMetricsProvider.future,
        );
        expect(metrics.exhaustedConfirms, greaterThanOrEqualTo(1));

        // 同会话已确认不再弹窗
        final second = await runGuard(
          t,
          subscription: exhaustedSub,
          settings: guardSettings,
          model: ImageModels.animeDiffusionV5Full,
          preConfirmed: const {'acc-1'},
          tapConfirm: false,
        );
        expect(second.result, isTrue);
        expect(find.text(l.battery_exhaustTitle), findsNothing);
      },
    );

    testWidgets(
      'skips exhausted prompt for V4.5, disabled setting, or third-party relay',
      (t) async {
        final v45 = await runGuard(
          t,
          subscription: exhaustedSub,
          settings: guardSettings,
          model: ImageModels.animeDiffusionV45Full,
          tapConfirm: false,
        );
        expect(v45.result, isTrue);

        final disabled = await runGuard(
          t,
          subscription: exhaustedSub,
          settings: const ShareImageSettings(
            confirmOpusExhausted: false,
            warnHighAnlasCost: false,
          ),
          model: ImageModels.animeDiffusionV5Full,
          tapConfirm: false,
        );
        expect(disabled.result, isTrue);

        final relay = await runGuard(
          t,
          subscription: exhaustedSub,
          settings: guardSettings,
          model: ImageModels.animeDiffusionV5Full,
          thirdParty: true,
          tapConfirm: false,
        );
        expect(relay.result, isTrue);
      },
    );
  });

  group('Nav account popover dual tiles (V5 battery + Anlas)', () {
    for (final dark in [false, true]) {
      for (final locale in ['zh', 'en', 'ja', 'ko']) {
        testWidgets(
          'renders battery + Anlas without overflow ($locale dark=$dark)',
          (t) async {
            debugDisableShadows = false;
            try {
              t.view.devicePixelRatio = 1;
              t.view.physicalSize = const Size(420, 560);
              addTearDown(t.view.resetPhysicalSize);
              addTearDown(t.view.resetDevicePixelRatio);
              final data = NavAccountData(
                current: NavAccount(
                  id: 'opus-1',
                  name: 'Pelican',
                  tokenLogin: true,
                  subscription: NavSubscription(
                    expiresAt: DateTime(2027, 1, 5),
                    daysLeft: 29,
                    state: NavSubscriptionState.ok,
                  ),
                ),
                others: const [
                  NavAccount(id: 'alt-2', name: 'Alt', tokenLogin: false),
                ],
                anlas: 11803,
                subscriptionAnlas: 9585,
                purchasedAnlas: 2218,
                battery: const UiBattery(
                  regular: 67.4,
                  reserve: 200,
                  secondsPerPercent: 6000,
                ),
                plan: 'Opus',
              );
              await t.pumpWidget(
                RepaintBoundary(
                  key: const Key('nav-popover-capture'),
                  child: MaterialApp(
                    debugShowCheckedModeBanner: false,
                    theme: dark ? GeistTheme.dark : GeistTheme.light,
                    locale: Locale(locale),
                    supportedLocales: AppLocalizations.supportedLocales,
                    localizationsDelegates:
                        AppLocalizations.localizationsDelegates,
                    builder: (context, child) => MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(disableAnimations: true),
                      child: child!,
                    ),
                    home: Scaffold(
                      body: Center(
                        child: NavAccountPopover(
                          data: data,
                          onSwitch: (_) {},
                          onAdd: () {},
                          onManage: () {},
                          onLogout: () {},
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await t.pumpAndSettle();
              expect(find.byKey(const Key('account-popover')), findsOneWidget);
              expect(find.textContaining('67.4%'), findsOneWidget);
              expect(find.text('11,803'), findsOneWidget);
              expect(t.takeException(), isNull);
              if (locale == 'zh' || (locale == 'en' && !dark)) {
                await _maybeCapture(
                  t,
                  find.byKey(const Key('nav-popover-capture')),
                  'nav-account-$locale-${dark ? 'dark' : 'light'}',
                );
              }
              await t.pumpWidget(const SizedBox.shrink());
            } finally {
              debugDisableShadows = true;
            }
          },
        );
      }
    }
  });

  group('Settings account & generation V5 battery surfaces', () {
    for (final dark in [false, true]) {
      testWidgets(
        'account page shows subscription battery card and row battery (dark=$dark)',
        (t) async {
          debugDisableShadows = false;
          try {
            final base = SettingsFixture.view(
              page: SettingsPageId.account,
              dark: dark,
            );
            final accounts = base.account.accounts
                .map(
                  (a) => a.current
                      ? SettingsAccount(
                          id: a.id,
                          name: a.name,
                          tier: a.tier,
                          anlas: 11803,
                          battery: const UiBattery(
                            regular: 67.4,
                            reserve: 200,
                            secondsPerPercent: 6000,
                          ),
                          loginKind: a.loginKind,
                          maskedId: a.maskedId,
                          current: a.current,
                          isDefault: a.isDefault,
                          lastUsedAt: a.lastUsedAt,
                          expired: a.expired,
                          renewsAt: a.renewsAt,
                        )
                      : a,
                )
                .toList();
            final data = base.copyWith(
              account: SettingsAccountData(
                monthlyAnlas: base.account.monthlyAnlas,
                todayUsed: base.account.todayUsed,
                subscriptionAnlas: 9585,
                purchasedAnlas: 2218,
                accounts: accounts,
              ),
            );
            await pumpSettings(
              t,
              page: SettingsPageId.account,
              data: data,
              dark: dark,
              height: 920,
            );
            expect(
              find.byKey(const Key('account-subscription')),
              findsOneWidget,
            );
            expect(find.byType(UiBatteryPack), findsOneWidget);
            expect(find.textContaining('9,585'), findsOneWidget);
            expect(find.textContaining('2,218'), findsOneWidget);
            expect(t.takeException(), isNull);
            await _maybeCapture(
              t,
              find.byKey(const Key('settings-capture')),
              'settings-account-${dark ? 'dark' : 'light'}',
            );
            await t.pumpWidget(const SizedBox.shrink());
          } finally {
            debugDisableShadows = true;
          }
        },
      );

      testWidgets(
        'generation settings page shows V5 protection, today card & rules (dark=$dark)',
        (t) async {
          debugDisableShadows = false;
          try {
            final base = SettingsFixture.view(
              page: SettingsPageId.generation,
              dark: dark,
            );
            final values = base.values
                .copyWith(SettingKey.opusExhaustConfirm, true)
                .copyWith(SettingKey.opusLowWarning, true)
                .copyWith(SettingKey.opusLowThreshold, 10.0)
                .copyWith(SettingKey.opusCapsule, 'cell');
            final data = SettingsViewData(
              page: SettingsPageId.generation,
              values: values,
              now: base.now,
              version: base.version,
              modified: base.modified,
              options: base.options,
              recent: base.recent,
              attention: base.attention,
              account: base.account,
              canvas: base.canvas,
              shortcuts: base.shortcuts,
              generation: const SettingsGenerationData(
                estimate: SettingsCostEstimate(
                  model: 'V5 Full',
                  width: 832,
                  height: 1216,
                  steps: 28,
                  images: 1,
                  cost: 0,
                ),
                hourlyUsage: [0, 0, 12, 36],
                warningsToday: 1,
                maxSingleToday: 36,
                battery: UiBattery(
                  regular: 67.4,
                  reserve: 200,
                  secondsPerPercent: 6000,
                ),
                batteryUsedToday: 3.6,
                batteryRechargedToday: 14.2,
                exhaustedToday: 1,
                billedToday: 3,
              ),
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
            final rec = await pumpSettings(
              t,
              page: SettingsPageId.generation,
              data: data,
              dark: dark,
              height: 980,
            );
            expect(
              find.byKey(const Key('setting-opusExhaustConfirm')),
              findsOneWidget,
            );
            expect(
              find.byKey(const Key('setting-opusLowWarning')),
              findsOneWidget,
            );
            expect(
              find.byKey(const Key('battery-threshold-20')),
              findsOneWidget,
            );
            expect(
              find.byKey(const Key('setting-opusCapsule')),
              findsOneWidget,
            );
            final l = AppLocalizationsZh();
            expect(find.text(l.set_gnAnlasBilled(3)), findsOneWidget);
            expect(
              t.getSize(find.byKey(const Key('today-battery'))).height,
              closeTo(
                t.getSize(find.byKey(const Key('today-anlas'))).height,
                .5,
              ),
            );
            await t.tap(find.byKey(const Key('battery-threshold-20')));
            await t.pumpAndSettle();
            expect(rec.changes, contains((SettingKey.opusLowThreshold, 20.0)));
            expect(t.takeException(), isNull);
            await _maybeCapture(
              t,
              find.byKey(const Key('settings-capture')),
              'settings-generation-${dark ? 'dark' : 'light'}',
            );
            await t.pumpWidget(const SizedBox.shrink());
          } finally {
            debugDisableShadows = true;
          }
        },
      );
    }
  });

  group('Statistics V5 battery card', () {
    for (final dark in [false, true]) {
      testWidgets(
        'renders 7d/30d switch, measured + estimated chart and reserve track (dark=$dark)',
        (t) async {
          debugDisableShadows = false;
          try {
            final now = DateTime(2026, 12, 7, 18, 0);
            final battery = StatsBattery(
              current: const UiBattery(
                regular: 67.4,
                reserve: 45,
                secondsPerPercent: 6000,
              ),
              now: now,
              estimated: [
                StatsBatteryPoint(
                  now.subtract(const Duration(days: 6)),
                  92,
                  45,
                ),
                StatsBatteryPoint(
                  now.subtract(const Duration(days: 4)),
                  54,
                  45,
                ),
                StatsBatteryPoint(
                  now.subtract(const Duration(days: 2)),
                  78,
                  45,
                ),
              ],
              samples: [
                StatsBatteryPoint(
                  now.subtract(const Duration(days: 2)),
                  78,
                  45,
                ),
                StatsBatteryPoint(
                  now.subtract(const Duration(days: 1)),
                  0,
                  30,
                  exhausted: true,
                ),
                StatsBatteryPoint(now, 67.4, 30),
              ],
              windows: {
                7: StatsBatteryWindow(
                  used: 84.5,
                  lowest: 0,
                  lowestAt: now.subtract(const Duration(days: 1)),
                  emptyHours: 2.5,
                ),
                30: StatsBatteryWindow(
                  used: 210.0,
                  lowest: 0,
                  lowestAt: now.subtract(const Duration(days: 1)),
                  emptyHours: 5.0,
                ),
              },
            );
            await pumpStats(
              t,
              data: StatsFixture.view().withBattery(battery),
              dark: dark,
              window: 1400,
              height: 1900,
            );
            final card = find.byKey(const Key('stats-battery'));
            final prod = find.byKey(const Key('stats-production'));
            final anlas = find.byKey(const Key('stats-anlas'));
            expect(card, findsOneWidget);
            expect(prod, findsOneWidget);
            expect(find.byType(StatsBatteryCard), findsOneWidget);
            expect(find.textContaining('67.4%'), findsOneWidget);
            expect(find.textContaining('84.5%'), findsOneWidget);
            // 排法 A：紧凑卡片位于上面，产量与模型和 V5 电池在下方宽屏并排。
            expect(t.getRect(anlas).bottom, lessThan(t.getRect(prod).top));
            expect(t.getRect(prod).top, closeTo(t.getRect(card).top, 1.0));
            expect(t.getRect(prod).right, lessThan(t.getRect(card).left));
            await _maybeCapture(
              t,
              find.byKey(const Key('stats-capture')),
              'stats-page-layout-a-${dark ? 'dark' : 'light'}',
            );
            await _maybeCapture(
              t,
              find.byKey(const Key('stats-capture')),
              'stats-battery-7d-${dark ? 'dark' : 'light'}',
              crop: t.getRect(card).inflate(16),
            );

            final l = AppLocalizationsZh();
            await t.tap(
              find.descendant(
                of: find.byKey(const Key('stats-battery-range')),
                matching: find.text(l.stats_lastDaysShort('30')),
              ),
            );
            await t.pumpAndSettle();
            expect(find.textContaining('210%'), findsOneWidget);
            expect(t.takeException(), isNull);
            await t.pumpWidget(const SizedBox.shrink());
          } finally {
            debugDisableShadows = true;
          }
        },
      );
    }

    testWidgets('shows empty state when no samples and no estimate', (t) async {
      final now = DateTime(2026, 12, 7, 18, 0);
      final battery = StatsBattery(
        current: const UiBattery(regular: 100, secondsPerPercent: 0),
        now: now,
      );
      await pumpStats(
        t,
        data: StatsFixture.view().withBattery(battery),
        window: 1200,
        height: 1900,
      );
      final l = AppLocalizationsZh();
      expect(find.text(l.stats_batteryNoData), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });
}
