import 'package:nai_launcher/l10n/app_localizations.dart';

import 'l10n/explore_localizations.dart';

/// Keep archived preview strings out of the application and follow the locale
/// already resolved by context.l10n / currentL10n, including zh_TW.
extension LegacyExploreStrings on AppLocalizations {
  static final _byLocale = {
    for (final locale in ExploreLocalizations.supportedLocales)
      locale.toString(): lookupExploreLocalizations(locale),
  };

  ExploreLocalizations get legacy => _byLocale[localeName]!;
}
