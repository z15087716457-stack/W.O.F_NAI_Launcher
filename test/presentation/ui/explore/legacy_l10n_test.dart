import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';

import '../../../../tool/ui_shell/legacy_explore/legacy_l10n.dart';

void main() {
  for (final locale in AppLocalizations.supportedLocales) {
    test(
      'archived exploration follows $locale and preserves argument order',
      () {
        final preview = lookupAppLocalizations(locale).legacy;
        final fixture = File(
          'tool/ui_shell/legacy_explore/l10n/explore_$locale.arb',
        );
        final messages =
            jsonDecode(fixture.readAsStringSync()) as Map<String, dynamic>;

        expect(preview.localeName, locale.toString());
        expect(
          preview.explore_evolutionTarget,
          messages['explore_evolutionTarget'],
        );
        // English places the picked count before the generation number.
        expect(
          preview.explore_genFrom(2, 12, 3, 5),
          (messages['explore_genFrom'] as String)
              .replaceAll('{parents}', '2')
              .replaceAll('{children}', '12')
              .replaceAll('{from}', '3')
              .replaceAll('{picked}', '5'),
        );
      },
    );
  }
}
