import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:nai_launcher/core/constants/app_version.dart';
import 'package:nai_launcher/core/services/update_check_service.dart';
import 'package:nai_launcher/data/models/version/version_info.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/update_provider.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_lib_controls.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_fixture.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_kit.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_page.dart';
import 'package:nai_launcher/presentation/widgets/common/update_check_dialog.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_system.dart';

import '../../../helpers/app_logger_test_isolation.dart';
import '../../../helpers/studio_capture_fonts.dart';
import 'settings_test_harness.dart';

class _UpdateCheck extends Mock implements UpdateCheckService {}

void main() {
  setUpAll(AppLoggerTestIsolation.setUp);
  tearDownAll(AppLoggerTestIsolation.tearDown);
  setUpAll(() async {
    await loadStudioCaptureFonts();
    PackageInfo.setMockInitialValues(
      appName: 'nai_launcher',
      packageName: 'nai_launcher',
      version: '2.2.1',
      buildNumber: '61',
      buildSignature: '',
    );
    await AppVersion.initialize();
  });

  test('只有成功确认最新才能投影成最新版状态', () {
    const expected = {
      UpdateStatus.idle: SettingsUpdateState.unchecked,
      UpdateStatus.skipped: SettingsUpdateState.skipped,
      UpdateStatus.checking: SettingsUpdateState.checking,
      UpdateStatus.available: SettingsUpdateState.available,
      UpdateStatus.downloading: SettingsUpdateState.downloading,
      UpdateStatus.downloaded: SettingsUpdateState.available,
      UpdateStatus.installing: SettingsUpdateState.available,
      UpdateStatus.error: SettingsUpdateState.failed,
      UpdateStatus.upToDate: SettingsUpdateState.upToDate,
    };
    for (final status in UpdateStatus.values) {
      final about = settingsAboutData(UpdateState(status: status), null);
      expect(about.update, expected[status]);
      expect(about.build, '61');
    }
    expect(const SettingsAboutData().update, SettingsUpdateState.unchecked);
  });

  for (final result in [
    UpdateStatus.upToDate,
    UpdateStatus.available,
    UpdateStatus.error,
  ]) {
    testWidgets('manual check shows the expected feedback for $result', (
      t,
    ) async {
      final check = _UpdateCheck();
      final fixture = SettingsFixture.view(page: SettingsPageId.about);
      DateTime? checkedAt;
      when(check.clearReminder).thenAnswer((_) async {});
      when(() => check.hasKnownUpdate).thenReturn(false);
      when(check.getLastCheckTime).thenAnswer((_) async => checkedAt);
      when(() => check.checkForUpdates(ignoreSkipped: true)).thenAnswer((
        _,
      ) async {
        if (result == UpdateStatus.error) {
          throw StateError('fixture check failed');
        }
        checkedAt = fixture.now.subtract(const Duration(minutes: 2));
        return result == UpdateStatus.available
            ? const VersionInfo(version: '99.0.0', isNewer: true)
            : null;
      });
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1200, 850);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            updateCheckServiceReadyProvider.overrideWith((_) async => check),
            updateCheckServiceProvider.overrideWithValue(check),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  final status = ref.watch(updateStateProvider);
                  final time = ref.watch(settingsUpdateCheckedAtProvider);
                  return SettingsPage(
                    data: _aboutView(
                      fixture,
                      settingsAboutData(status, time.asData?.value),
                    ),
                    actions: SettingsActions(
                      onCheckUpdate: SettingsSystemActions(
                        context,
                        ref,
                      ).checkUpdate,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final button = find.byKey(const Key('about-check-update'));
      await t.tap(button);
      await t.pumpAndSettle();
      verify(() => check.checkForUpdates(ignoreSkipped: true)).called(1);
      final dialog = find.byType(UpdateCheckDialog);
      final l = AppLocalizations.of(t.element(find.byType(Scaffold)))!;
      switch (result) {
        case UpdateStatus.upToDate:
          expect(dialog, findsNothing);
          expect(button, findsNothing);
          expect(find.text(l.set_abLatest), findsOneWidget);
          expect(
            find.text(l.set_abChecked(l.set_minutesAgo('2'))),
            findsOneWidget,
          );
        case UpdateStatus.available:
          expect(dialog, findsOneWidget);
          expect(find.text(l.goToDownload), findsOneWidget);
        case UpdateStatus.error:
          expect(dialog, findsOneWidget);
          expect(find.text(l.common_retry), findsOneWidget);
        default:
          fail('unexpected fixture status $result');
      }
    });
  }

  testWidgets('about shows changes without release-page Markdown or metadata', (
    t,
  ) async {
    final raw = File(
      'test/fixtures/release_notes/v2.3.4.md',
    ).readAsStringSync();
    final info = VersionInfo(version: '2.3.4', releaseNotes: raw);
    final data = _data(UpdateStatus.available, versionInfo: info);
    expect(data.about.notes, hasLength(10));
    await pumpSettings(t, data: data, dark: true, window: 900);
    expect(find.textContaining('外部 Agent 收起通知'), findsOneWidget);
    expect(find.textContaining('shields.io'), findsNothing);
    expect(find.textContaining('checksums.txt'), findsNothing);
    expect(find.textContaining('##'), findsNothing);
    expect(t.takeException(), isNull);
    final output = Platform.environment['NAI_RELEASE_NOTES_CAPTURE'];
    if (output != null) {
      await t.runAsync(
        () => precacheImage(
          const AssetImage('assets/images/wof_logo_full.png'),
          t.element(find.byType(Scaffold)),
        ),
      );
      await t.pumpAndSettle();
      final boundary = t.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('settings-capture')),
      );
      await t.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File('$output/settings-about.png');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }
  });

  for (final locale in ['zh', 'zh_TW', 'en', 'ja', 'ko']) {
    for (final dark in [false, true]) {
      testWidgets('关于页更新标签与颜色 $locale dark=$dark', (t) async {
        for (final status in [
          UpdateStatus.idle,
          UpdateStatus.checking,
          UpdateStatus.skipped,
          UpdateStatus.error,
          UpdateStatus.upToDate,
        ]) {
          final actions = await pumpSettings(
            t,
            data: _data(status),
            locale: locale,
            dark: dark,
            window: dark ? 900 : 1600,
          );
          final l = AppLocalizations.of(t.element(find.byType(Scaffold)))!;
          final check = find.descendant(
            of: find.byKey(const Key('about-card')),
            matching: find.byKey(const Key('about-check-update')),
          );
          final latest = status == UpdateStatus.upToDate;
          expect(check, latest ? findsNothing : findsOneWidget);
          expect(
            find.text(l.set_abCheck),
            latest ? findsNothing : findsOneWidget,
          );
          expect(find.text(l.set_abUnchecked), findsNothing);
          if (latest) {
            expect(
              find.text(l.set_abChecked(l.set_minutesAgo('2'))),
              findsOneWidget,
            );
          } else {
            expect(
              t.widget<SettingsBtn>(check).onTap == null,
              status == UpdateStatus.checking,
            );
          }
          if (status == UpdateStatus.idle) {
            await t.tap(check);
            expect(actions.calls, ['checkUpdate']);
          }
          final label = switch (status) {
            UpdateStatus.idle => null,
            UpdateStatus.checking => l.set_abChecking,
            UpdateStatus.skipped => l.set_abSkipped,
            UpdateStatus.error => l.set_abCheckFailed,
            _ => l.set_abLatest,
          };
          if (label != null) {
            final chip = find.ancestor(
              of: find.text(label),
              matching: find.byType(UiMini),
            );
            expect(chip, findsOneWidget);
            expect(t.widget<UiMini>(chip).tone, switch (status) {
              UpdateStatus.upToDate => UiMiniTone.ok,
              UpdateStatus.error => UiMiniTone.warn,
              _ => UiMiniTone.plain,
            });
          }
          expect(
            find.text(l.set_abLatest),
            status == UpdateStatus.upToDate ? findsOneWidget : findsNothing,
          );
          expect(t.takeException(), isNull);
          final output = Platform.environment['NAI_UPDATE_STATUS_CAPTURES'];
          if (output != null &&
              ((locale == 'zh' && dark) || (locale == 'en' && !dark))) {
            await t.runAsync(
              () => precacheImage(
                const AssetImage('assets/images/wof_logo_full.png'),
                t.element(find.byKey(const Key('about-card'))),
              ),
            );
            await t.pumpAndSettle();
            final boundary = t.renderObject<RenderRepaintBoundary>(
              find.byKey(const Key('settings-capture')),
            );
            await t.runAsync(() async {
              final image = await boundary.toImage();
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              final file = File('$output/$locale-${status.name}.png');
              await file.parent.create(recursive: true);
              await file.writeAsBytes(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }
          await t.pumpWidget(const SizedBox());
        }
      });
    }
  }
}

SettingsViewData _data(UpdateStatus status, {VersionInfo? versionInfo}) {
  final fixture = SettingsFixture.view(page: SettingsPageId.about);
  return _aboutView(
    fixture,
    settingsAboutData(
      UpdateState(status: status, versionInfo: versionInfo),
      status == UpdateStatus.upToDate
          ? fixture.now.subtract(const Duration(minutes: 2))
          : null,
    ),
  );
}

SettingsViewData _aboutView(SettingsViewData d, SettingsAboutData about) {
  return SettingsViewData(
    page: d.page,
    values: d.values,
    now: d.now,
    version: AppVersion.versionName,
    options: d.options,
    account: d.account,
    canvas: d.canvas,
    shortcuts: d.shortcuts,
    generation: d.generation,
    storage: d.storage,
    dictionaries: d.dictionaries,
    models: d.models,
    agent: d.agent,
    rag: d.rag,
    upscale: d.upscale,
    bridges: d.bridges,
    network: d.network,
    privacy: d.privacy,
    backup: d.backup,
    about: about,
  );
}
