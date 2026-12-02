import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/secure_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/account_manager_provider.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_scale.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_kit.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_data.dart';

import '../../../helpers/studio_capture_fonts.dart';
import '../../screens/settings/model_management_section_test.dart'
    show MemorySecrets, MemorySettings;

class _EmptyAccounts extends AccountManagerNotifier {
  @override
  AccountManagerState build() => const AccountManagerState();
}

void main() {
  setUpAll(loadStudioCaptureFonts);

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('cache warming cost wraps in $locale at 150%', (tester) async {
      var selected = 'streaming';
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(MemorySettings()),
            secureStorageServiceProvider.overrideWithValue(MemorySecrets()),
            accountManagerNotifierProvider.overrideWith(_EmptyAccounts.new),
          ],
          child: MaterialApp(
            theme: GeistTheme.dark,
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            builder: (_, child) => UiScale(scale: 1.5, child: child!),
            home: Scaffold(
              body: Center(
                child: Consumer(
                  builder: (context, ref, _) {
                    final options = settingsOptions(
                      context,
                      ref,
                      const [],
                    )[SettingKey.agentCacheWarming]!;
                    return StatefulBuilder(
                      builder: (_, setState) => SettingsSelect(
                        width: 200,
                        label: options
                            .firstWhere((o) => o.value == selected)
                            .label,
                        options: options,
                        selected: selected,
                        onSelected: (value) => setState(() => selected = value),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      final select = find.byType(SettingsSelect);
      final l10n = AppLocalizations.of(tester.element(select))!;
      final idle = find.byKey(const Key('settings-option-idle'));
      final title = find.descendant(
        of: idle,
        matching: find.text(l10n.set_agCacheIdle),
      );
      final hint = find.descendant(
        of: idle,
        matching: find.text(l10n.set_agCacheIdleCost),
      );

      await tester.tap(select);
      await tester.pumpAndSettle();
      await tester.tap(hint);
      await tester.pumpAndSettle();
      expect(selected, 'idle');
      expect(idle, findsNothing);

      await tester.tap(select);
      await tester.pumpAndSettle();
      final paragraph = tester.renderObject<RenderParagraph>(hint);
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(
          baseOffset: 0,
          extentOffset: l10n.set_agCacheIdleCost.length,
        ),
      );
      expect(boxes.last.top, greaterThan(boxes.first.top));
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(
        tester.renderObject<RenderParagraph>(title).didExceedMaxLines,
        isFalse,
      );
      final row = tester.getRect(idle);
      final hintRect = tester.getRect(hint);
      expect(hintRect.top, greaterThan(tester.getRect(title).bottom));
      expect(row.contains(hintRect.topLeft), isTrue);
      expect(row.contains(hintRect.bottomRight), isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
