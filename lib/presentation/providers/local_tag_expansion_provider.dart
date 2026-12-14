import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../prompt_assistant/models/prompt_assistant_models.dart';
import '../prompt_assistant/services/prompt_assistant_service.dart';

import '../../core/autocomplete/autocomplete_providers.dart';
import '../../core/tag_expansion/tag_expansion_providers.dart';
export '../../core/tag_expansion/tag_expansion_providers.dart';
import '../../core/autocomplete/completion_models.dart';
import '../../core/tag_expansion/local_tag_expansion_service.dart';
import '../../core/tag_expansion/tag_semantics_repository.dart';

final localTagExpansionServiceProvider = Provider<LocalTagExpansionService>((
  ref,
) {
  final catalog = ref.watch(unifiedTagRepositoryProvider);
  return LocalTagExpansionService(
    catalog: catalog,
    relatedTags: ref.watch(cooccurrenceCompletionSourceProvider),
    substringSearch: catalog.searchContains,
    spellingSearch: catalog.spellingSuggestions,
    popularSearch: catalog.popular,
    semantics: ref.watch(tagSemanticsRepositoryProvider),
    readingLanguage: () => ref
        .read(promptAssistantServiceProvider)
        .targetLanguageFor(LauncherInterface.tagTranslate),
    semanticNames: (input, {limit = 80}) async {
      final repository = ref.read(tagSemanticsRepositoryProvider);
      final candidates = await catalog.byNames(
        await repository.searchNames(input, limit: limit),
      );
      return [
        for (final candidate in candidates)
          candidate.copyWith(
            retrievalOrigins: const ['chinese-name'],
            matchKind: CompletionMatchKind.chineseContains,
          ),
      ];
    },
  );
});
