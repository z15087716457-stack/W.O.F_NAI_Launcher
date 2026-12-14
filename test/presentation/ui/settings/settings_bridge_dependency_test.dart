import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_fixture.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_kit.dart';

import '../../../helpers/studio_capture_fonts.dart';
import '../../../helpers/uiux_frontend_capture.dart';
import 'settings_test_harness.dart';

void main() {
  setUpAll(loadStudioCaptureFonts);

  testWidgets('外部 Agent 与 Krita 独立启停', (t) async {
    final fixture = SettingsFixture.view(page: SettingsPageId.bridges);
    late SettingsHostState host;
    final rec = await pumpSettings(
      t,
      data: fixture.copyWith(
        values: fixture.values.copyWith(SettingKey.kritaBridge, false),
        bridges: const SettingsBridgesData(agentClients: 2),
      ),
      onHost: (value) => host = value,
    );
    final row = find.byKey(const Key('external-agent-bridge'));
    final copy = find.byKey(const Key('agent-copy-takeover'));
    final end = find.byKey(const Key('agent-end-connections'));
    final bridge = find.byKey(const Key('switch-kritaBridge'));

    final agent = find.byKey(const Key('switch-agentBridge'));
    expect(row, findsOneWidget);
    expect(t.getRect(agent).left, greaterThan(t.getRect(end).right));
    expect(t.getRect(copy).center.dy, closeTo(t.getRect(agent).center.dy, 1));
    await t.tap(copy);
    await t.tap(end);
    expect(rec.calls, ['copyAgentTakeover', 'endAgentConnections']);
    await t.tap(bridge);
    await t.pumpAndSettle();
    expect(t.widget<SettingsBtn>(copy).onTap, isNotNull);
    await t.tap(agent);
    await t.pumpAndSettle();
    expect(row, findsOneWidget);
    expect(end, findsNothing);
    expect(t.widget<SettingsBtn>(copy).onTap, isNotNull);
    expect(host.data.values.flag(SettingKey.kritaBridge), isTrue);
    await t.tap(agent);
    await t.pumpAndSettle();
    expect(rec.changes, [
      (SettingKey.kritaBridge, true),
      (SettingKey.agentBridge, false),
      (SettingKey.agentBridge, true),
    ]);
    host.updateData(
      host.data.copyWith(
        values: host.data.values.copyWith(SettingKey.kritaBridge, true),
        bridges: const SettingsBridgesData(),
      ),
    );
    await t.pumpAndSettle();
    expect(t.widget<SettingsBtn>(copy).onTap, isNotNull);
    expect(end, findsNothing);
    await t.pump(const Duration(seconds: 5));
    expect(t.takeException(), isNull);
  });

  for (final locale in ['zh', 'zh_TW', 'en', 'ja', 'ko']) {
    for (final dark in [false, true]) {
      testWidgets('只开启外部 Agent 的桥接布局 $locale dark=$dark', (t) async {
        final fixture = SettingsFixture.view(page: SettingsPageId.bridges);
        await pumpSettings(
          t,
          window: 1100,
          locale: locale,
          dark: dark,
          data: fixture.copyWith(
            values: fixture.values.copyWith(SettingKey.kritaBridge, false),
            bridges: const SettingsBridgesData(),
          ),
        );
        expect(find.byKey(const Key('switch-agentBridge')), findsOneWidget);
        expect(find.byKey(const Key('agent-copy-takeover')), findsOneWidget);
        expect(t.takeException(), isNull);
        if (locale == 'zh') {
          final boundary = find.byKey(const Key('settings-capture'));
          await captureUiuxRegion(
            t,
            boundary,
            'bridge-disabled-${dark ? 'dark' : 'light'}',
            Offset.zero & t.getSize(boundary),
          );
        }
      });
    }
  }
}
