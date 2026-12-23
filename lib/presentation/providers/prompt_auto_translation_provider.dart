import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/asset_database_manager.dart';
import '../../core/tag_expansion/prompt_tag_dictionary.dart';
import '../../core/tag_expansion/tag_semantics_store.dart';
import '../../core/utils/prompt_translation_language.dart';
import '../../core/wiki/visible_tag_translation_cache.dart';

/// The shared immutable index is loaded only when a visible editor uses it.
final bundledPromptTagNamesProvider = FutureProvider<Map<String, String>>((
  ref,
) async {
  final path = await AssetDatabaseManager.instance.ensureTagSemanticsDb();
  return PromptTagDictionary.loadBundled(path);
});

/// Independent sources allow a cold, absent or corrupt optional cache to miss
/// quietly. A keystroke never needs a database, wiki or translation interface.
final promptTagDictionaryProvider = Provider.autoDispose
    .family<PromptTagDictionary, PromptTranslationLanguage>((ref, language) {
      final names = language.isChinese
          ? ref.watch(bundledPromptTagNamesProvider).valueOrNull
          : null;
      final extra = language.isChinese
          ? ref.watch(supplementalTagNamesProvider).valueOrNull
          : null;
      final saved = ref.watch(savedTagNamesProvider(language.code)).valueOrNull;
      return PromptTagDictionary(
        names ?? const {},
        language: language.code,
        supplements: extra ?? const {},
        saved: saved ?? const {},
      );
    });
