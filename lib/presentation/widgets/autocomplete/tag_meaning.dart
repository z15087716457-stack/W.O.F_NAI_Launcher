import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/autocomplete/completion_models.dart';
import '../../../core/database/dictionary_revision.dart';
import '../../../core/tag_expansion/tag_semantics_repository.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../core/utils/prompt_translation_language.dart';
import '../../../core/wiki/auto_tag_translation_controller.dart';
import '../../../core/wiki/tag_wiki_repository.dart';
import '../../ui/kit/ui_colors.dart';
import '../../ui/kit/ui_text.dart';
import 'tag_category_visuals.dart';

/// A selected tag reads the same local reference as search. The existing
/// visible-tag queue may fill it later; observing its status starts no request.
final tagMeaningProfileProvider = FutureProvider.autoDispose
    .family<TagSemanticProfile?, String>((ref, tag) {
      ref.watch(dictionaryRevisionProvider);
      ref.watch(
        autoTagTranslationProvider.select(
          (queue) => (queue.definitionFor(tag), queue.activityFor(tag)?.phase),
        ),
      );
      return ref.watch(tagSemanticsRepositoryProvider).find(tag);
    });

/// Extracts a concise plain-text first-paragraph summary from Danbooru wiki
/// DText/Markdown so non-Chinese locales show native English reference text
/// offline instead of leaking Simplified Chinese semantic notes.
String extractWikiSummaryExcerpt(String body, {int maxChars = 240}) {
  if (body.trim().isEmpty) return '';
  final cleaned = body
      .replaceAll(RegExp(r'\[expand[^\]]*\][\s\S]*?\[/expand\]', caseSensitive: false), '')
      .replaceAll(RegExp(r'\[/?(b|i|u|s|tn|quote|code|nodtext)\]', caseSensitive: false), '')
      .replaceAllMapped(
        RegExp(r'\[\[([^\]|]+)\|([^\]]+)\]\]'),
        (m) => m.group(2)!.trim(),
      )
      .replaceAllMapped(
        RegExp(r'\[\[([^\]]+)\]\]'),
        (m) => m.group(1)!.replaceAll('_', ' ').trim(),
      )
      .replaceAllMapped(
        RegExp(r'"([^"]+)":https?://\S+'),
        (m) => m.group(1)!.trim(),
      );

  for (final raw in cleaned.split(RegExp(r'\r?\n\s*\r?\n'))) {
    final lines = raw
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where(
          (line) =>
              line.isNotEmpty &&
              !RegExp(r'^(h[1-6]\.|#+|\*|-)').hasMatch(line),
        )
        .toList();
    if (lines.isEmpty) continue;
    final paragraph = lines.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (paragraph.isEmpty) continue;
    if (paragraph.length <= maxChars) return paragraph;
    final cut = paragraph.lastIndexOf(' ', maxChars);
    final end = cut > maxChars ~/ 2 ? cut : maxChars;
    return '${paragraph.substring(0, end).trimRight()}…';
  }
  return '';
}

/// Offline Danbooru English wiki excerpt for non-Chinese locales.
final tagMeaningWikiExcerptProvider = FutureProvider.autoDispose
    .family<String, String>((ref, tag) async {
      try {
        final entry = await ref.watch(tagWikiRepositoryProvider).find(tag);
        if (entry == null) return '';
        return extractWikiSummaryExcerpt(entry.body);
      } catch (_) {
        return '';
      }
    });

/// Shared reference text: a sidebar has category and labels; the compact Wiki
/// introduction contains only the summary and synonym text.
class TagMeaning extends ConsumerWidget {
  const TagMeaning({super.key, required this.candidate, this.compact = false});

  final CompletionCandidate candidate;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = Localizations.maybeLocaleOf(context);
    final language = locale == null
        ? PromptTranslationLanguage.chinese
        : PromptTranslationLanguage.forLocale(locale);

    late final String summary;
    late final List<String> synonyms;
    late final bool loading;

    if (language.isChinese) {
      final result = ref.watch(tagMeaningProfileProvider(candidate.canonicalTag));
      final profile = result.asData?.value;
      summary = profile?.summaryZh ?? '';
      synonyms = profile?.synonymsZh ?? const <String>[];
      loading = result.isLoading;
    } else {
      final translatedDef = language == PromptTranslationLanguage.english
          ? null
          : ref.watch(
              autoTagTranslationProvider.select(
                (queue) => queue.definitionFor(candidate.canonicalTag),
              ),
            );
      if (translatedDef != null && translatedDef.trim().isNotEmpty) {
        summary = translatedDef.trim();
        loading = false;
      } else {
        final excerpt = ref.watch(
          tagMeaningWikiExcerptProvider(candidate.canonicalTag),
        );
        summary = excerpt.asData?.value ?? '';
        loading = excerpt.isLoading;
      }
      synonyms = candidate.aliases;
    }

    if (compact && summary.isEmpty && synonyms.isEmpty) {
      return const SizedBox.shrink();
    }
    final c = context.ui;
    final separator = language.isChinese ? '、' : ', ';
    return Padding(
      padding: compact
          ? const EdgeInsets.fromLTRB(12, 0, 12, 10)
          : const EdgeInsets.fromLTRB(14, 13, 14, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: compact ? 5 : 12,
        children: [
          if (!compact)
            Row(
              spacing: 6,
              children: [
                Icon(
                  TagCategoryVisuals.icon(candidate.category),
                  size: 13,
                  color: TagCategoryVisuals.color(context, candidate.category),
                ),
                Flexible(
                  child: Text(
                    TagCategoryVisuals.label(context, candidate.category),
                    style: UiText.sans(11.5, color: c.muted),
                  ),
                ),
              ],
            ),
          if (summary.isNotEmpty || !compact)
            Text(
              summary.isNotEmpty
                  ? summary
                  : loading
                  ? context.l10n.common_loading
                  : context.l10n.wiki_withoutArticle,
              style: UiText.sans(12, color: c.ink, height: 1.65),
            ),
          if (synonyms.isNotEmpty)
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                if (!compact)
                  Text(
                    context.l10n.tagMeaning_synonyms,
                    style: UiText.sans(11, color: c.faint),
                  ),
                Text(
                  synonyms.join(separator),
                  style: UiText.sans(11.5, color: c.muted, height: 1.6),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
