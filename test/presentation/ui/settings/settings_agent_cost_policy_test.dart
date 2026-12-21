import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';

import '../../../helpers/studio_capture_fonts.dart';
import 'settings_test_harness.dart';

void main() {
  setUpAll(loadStudioCaptureFonts);

  testWidgets(
    'obsolete skip-paid-confirmation toggle is removed from Agent settings',
    (t) async {
      await pumpSettings(t, page: SettingsPageId.agent, dark: true);
      expect(find.byKey(const Key('setting-agentMaxRequests')), findsNothing);
      final next = find.byKey(const Key('setting-agentNextSuggestion'));
      await Scrollable.ensureVisible(t.element(next), alignment: .35);
      await t.pumpAndSettle();
      expect(
        find.byKey(const Key('setting-agentSkipPaidConfirmation')),
        findsNothing,
      );
      expect(find.text('付费也无需确认'), findsNothing);
      expect(find.textContaining('仅完全权限生效'), findsNothing);
      expect(
        find.byKey(const Key('setting-agentNextSuggestion')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('settings-unsaved-dot')), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  for (final locale in ['zh', 'en', 'ja', 'ko', 'zh_TW']) {
    for (final dark in [false, true]) {
      testWidgets('Agent general settings fit $locale dark=$dark at 150%', (
        t,
      ) async {
        await pumpSettings(
          t,
          page: SettingsPageId.agent,
          locale: locale,
          dark: dark,
          window: 900,
          uiScale: 1.5,
        );
        final nextSuggestion = find.byKey(
          const Key('setting-agentNextSuggestion'),
        );
        await Scrollable.ensureVisible(
          t.element(nextSuggestion),
          alignment: .35,
        );
        await t.pumpAndSettle();
        expect(
          find.byKey(const Key('setting-agentSkipPaidConfirmation')),
          findsNothing,
        );
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('settings search has no obsolete paid-confirmation hit', (
    t,
  ) async {
    await pumpSettings(t, page: SettingsPageId.agent, agentTab: 'instructions');
    await t.enterText(find.byKey(const Key('settings-search-input')), '付费');
    await t.pumpAndSettle();
    expect(
      find.byKey(const Key('jump-agentSkipPaidConfirmation')),
      findsNothing,
    );
    expect(t.takeException(), isNull);
  });
}
