import 'dart:convert';

import 'prompt_translation_language.dart';

import '../../data/models/prompt_block/pill_document.dart';
import '../../data/models/prompt_reading.dart';
import 'nai_prompt_syntax.dart';
import 'pill_document_editor.dart';
import 'prompt_input_normalization.dart';
import 'prompt_reading_units.dart';

typedef PromptTranslationGroup = ({
  int start,
  int end,
  String zh,
  List<TranslationTagMark> marks,
});

/// A lossless request snapshot. Model readings are resolved against this
/// snapshot; model output never replaces source text.
class PromptTranslationSegment {
  const PromptTranslationSegment({
    required this.id,
    required this.fieldId,
    required this.run,
    required this.start,
    required this.end,
    required this.source,
    this.reading,
  });

  final String id;
  final String fieldId;
  final int run;
  final int start;
  final int end;
  final String source;
  final String? reading;

  String? get tagCandidate =>
      PromptTranslationBatch._candidateTag(reading ?? source);
}

class PromptTranslationBatch {
  PromptTranslationBatch._(this.documents, this.segments, this.mode);

  static const int maxProposedTags = 64;
  static final RegExp _tagWhitespace = RegExp(r'\s+');
  static final RegExp _canonicalTag = RegExp(r'^[a-z0-9_():.!+\-]+$');

  final Map<String, PillDocument> documents;
  final Map<String, List<PromptTranslationSegment>> segments;
  final PromptTranslationMode mode;

  bool get isEmpty => segments.values.every((items) => items.isEmpty);

  /// Normal requests stay whole. Very long requests are split at segment
  /// boundaries while retaining the same immutable source snapshot.
  List<PromptTranslationBatch> partitions({int maxSourceChars = 18000}) {
    final result = <PromptTranslationBatch>[];
    var current = <String, List<PromptTranslationSegment>>{};
    var count = 0;
    void flush() {
      if (current.isEmpty) return;
      result.add(PromptTranslationBatch._(documents, current, mode));
      current = {};
      count = 0;
    }

    for (final entry in segments.entries) {
      for (final item in entry.value) {
        if (count > 0 && count + item.source.length > maxSourceChars) flush();
        current.putIfAbsent(entry.key, () => []).add(item);
        count += item.source.length;
      }
    }
    flush();
    return result;
  }

  factory PromptTranslationBatch.prepare(
    Map<String, PillDocument> documents, {
    bool skipReadings = false,
    PromptTranslationMode mode = PromptTranslationMode.blocks,
  }) {
    final fields = <String, List<PromptTranslationSegment>>{};
    for (final entry in documents.entries) {
      final field = entry.key;
      final document = entry.value;
      final items = <PromptTranslationSegment>[];
      final text = document.text;
      final structuralMarkup = NaiPromptSyntax.isXml(text);
      final translated = {
        if (skipReadings)
          for (final item in document.readings)
            if (!item.needsReview &&
                (mode != PromptTranslationMode.inline ||
                    (item.perSegment &&
                        PromptReadingUnit.isSingleSection(item.source))))
              item.start: item.end,
      };
      var run = 0;
      var start = 0;
      void collect(int end) {
        if (start >= end || text.substring(start, end).trim().isEmpty) return;
        final source = text.substring(start, end);
        if (mode == PromptTranslationMode.inline) {
          if (PromptReadingUnit.isSyntaxOnly(
            source,
            structuralMarkup: structuralMarkup,
          )) {
            return;
          }
          final units = PromptReadingUnit.parse(
            source,
            structuralMarkup: structuralMarkup,
          );
          var local = 0;
          var section = units.firstOrNull?.section;
          for (final (index, unit) in units.indexed) {
            if (unit.section != section) run++;
            section = unit.section;
            final unitEnd = index == units.length - 1
                ? source.length
                : unit.end;
            items.add(
              PromptTranslationSegment(
                id: '$field:${items.length}',
                fieldId: field,
                run: run,
                start: start + local,
                end: start + unitEnd,
                source: source.substring(local, unitEnd),
                reading: unit.text,
              ),
            );
            local = unitEnd;
          }
          return;
        }
        final cuts = <int>{};
        for (final token in NaiPromptSyntax.scan(source)) {
          if (token.kind == NaiPromptTokenKind.comma) cuts.add(token.end);
          if (token.kind == NaiPromptTokenKind.text) {
            for (var i = token.start; i < token.end; i++) {
              if (source.codeUnitAt(i) == 10) cuts.add(i + 1);
            }
          }
        }
        var local = 0;
        for (final cut in [...cuts.toList()..sort(), source.length]) {
          if (cut <= local) continue;
          final slice = source.substring(local, cut);
          if (skipReadings && RegExp(r'^[\s,，]+$').hasMatch(slice)) {
            local = cut;
            continue;
          }
          if (slice.trim().isNotEmpty) {
            items.add(
              PromptTranslationSegment(
                id: '$field:${items.length}',
                fieldId: field,
                run: run,
                start: start + local,
                end: start + cut,
                source: slice,
              ),
            );
          }
          local = cut;
        }
      }

      final breaks = {for (final s in document.sections) s.boundary: s.offset};
      for (var i = 0; i < text.length; i++) {
        if (breaks[i] case final bodyStart?) {
          collect(i);
          start = bodyStart;
          run++;
          if (bodyStart > i) {
            i = bodyStart - 1;
            continue;
          }
        }
        if (translated[i] case final end?) {
          collect(i);
          start = end;
          i = end - 1;
          run++;
          continue;
        }
        if (!isPillMarkerCodeUnit(text.codeUnitAt(i))) continue;
        collect(i);
        start = i + 1;
        run++;
      }
      collect(text.length);
      fields[field] = items;
    }
    return PromptTranslationBatch._(Map.unmodifiable(documents), fields, mode);
  }

  /// Exact candidates only. The caller verifies these against the unified
  /// Danbooru catalog before adding any entry to the glossary.
  Set<String> get tagCandidates {
    final result = <String>{};
    for (final item in segments.values.expand((items) => items)) {
      final tag = _candidateTag(item.reading ?? item.source);
      if (tag == null) continue;
      result.add(tag);
      if (result.length >= 160) return result;
    }
    return result;
  }

  static String? _candidateTag(String source) {
    var value = source.trim().replaceFirst(RegExp(r'[,，]\s*$'), '');
    value = value.replaceFirst(RegExp(r'^[-+]?\d+(?:\.\d+)?::'), '');
    value = value.replaceFirst(RegExp(r'::$'), '');
    while (value.length > 2 &&
        ((value.startsWith('{') && value.endsWith('}')) ||
            (value.startsWith('[') && value.endsWith(']')))) {
      value = value.substring(1, value.length - 1).trim();
    }
    return _normalizeTag(value);
  }

  static String? _normalizeTag(String value) {
    final tag = value.trim().toLowerCase().replaceAll(_tagWhitespace, '_');
    if (tag.isEmpty || tag.length > 80 || !_canonicalTag.hasMatch(tag)) {
      return null;
    }
    return tag;
  }

  /// Model suggestions are only lookup candidates. No category or icon from
  /// the model is trusted, and each suggestion must name a source segment.
  Set<String> proposedTags(
    String raw, {
    List<Map<String, String>> glossary = const [],
  }) {
    final decoded = jsonDecode(raw.trim());
    if (decoded is! Map || decoded['fields'] is! List) return const {};
    final known = {for (final item in glossary) item['tag']};
    final validSourceIds = {
      for (final item in segments.values.expand((items) => items)) item.id,
    };
    final result = <String>{};
    for (final field in decoded['fields'] as List) {
      if (field is! Map || field['groups'] is! List) continue;
      for (final group in field['groups'] as List) {
        if (group is! Map || group['parts'] is! List) continue;
        for (final part in group['parts'] as List) {
          if (part is! Map ||
              part['tag'] is! String ||
              part['source_id'] is! String ||
              !validSourceIds.contains(part['source_id'])) {
            continue;
          }
          final tag = _normalizeTag(part['tag'] as String);
          if (tag != null && !known.contains(tag)) result.add(tag);
          if (result.length >= maxProposedTags) return result;
        }
      }
    }
    return result;
  }

  String requestJson(
    List<Map<String, String>> glossary, {
    String languageCode = 'zh',
  }) => jsonEncode({
    'target_language': PromptTranslationLanguage.fromCode(languageCode).code,
    if (mode == PromptTranslationMode.inline) 'mode': 'inline',
    'fields': [
      for (final entry in segments.entries)
        if (entry.value.isNotEmpty)
          {
            'id': entry.key,
            'segments': [
              for (final item in entry.value)
                {'id': item.id, 'run': item.run, 'source': item.source},
            ],
          },
    ],
    'glossary': glossary,
  });

  /// Validate full ordered coverage, resolving inline source fragments in the
  /// original snapshot rather than accepting model-generated offsets.
  Map<String, List<PromptTranslationGroup>> parseGroups(
    String raw, {
    List<Map<String, String>> glossary = const [],
    Map<String, String> verifiedTags = const {},
  }) {
    final decoded = jsonDecode(raw.trim());
    if (decoded is! Map || decoded['fields'] is! List) {
      throw const FormatException('Translation response needs fields');
    }
    final output = decoded['fields'] as List;
    final expected = segments.entries.where((e) => e.value.isNotEmpty).toList();
    if (output.length != expected.length) {
      throw const FormatException('Translation fields are incomplete');
    }
    final result = <String, List<PromptTranslationGroup>>{};
    final glossaryByTag = {
      for (final item in glossary)
        if (item['tag'] != null && item['icon_id'] != null)
          item['tag']!: item['icon_id']!,
    };
    for (var fieldIndex = 0; fieldIndex < expected.length; fieldIndex++) {
      final entry = expected[fieldIndex];
      final response = output[fieldIndex];
      if (response is! Map ||
          response['id'] != entry.key ||
          response['groups'] is! List) {
        throw const FormatException('Translation field ID is invalid');
      }
      final items = entry.value;
      final groups = <PromptTranslationGroup>[];
      var cursor = 0;
      for (final rawGroup in response['groups'] as List) {
        if (rawGroup is! Map || rawGroup['ids'] is! List) {
          throw const FormatException('Translation group is invalid');
        }
        final ids = rawGroup['ids'] as List;
        if (ids.isEmpty) {
          throw const FormatException('Translation group is empty');
        }
        if (cursor >= items.length) {
          throw const FormatException('Translation contains extra groups');
        }
        final first = cursor;
        final run = items[cursor].run;
        for (final id in ids) {
          if (cursor >= items.length ||
              id != items[cursor].id ||
              items[cursor].run != run) {
            throw const FormatException('Translation IDs are out of order');
          }
          cursor++;
        }
        if (mode == PromptTranslationMode.inline) {
          groups.addAll(
            _parseReadings(
              rawGroup['readings'],
              documents[entry.key]!.text,
              items[first].start,
              items[cursor - 1].end,
            ),
          );
          continue;
        }
        if (rawGroup['zh'] is! String) {
          throw const FormatException('Translation group needs a reading');
        }
        final zh = (rawGroup['zh'] as String).trim();
        if (zh.isEmpty || zh.length > 20000) {
          throw const FormatException('Translation group is empty or too long');
        }
        final sourceTags = {
          for (var index = first; index < cursor; index++)
            if (_candidateTag(items[index].reading ?? items[index].source)
                case final tag?)
              tag,
        };
        final groupSourceIds = {
          for (var index = first; index < cursor; index++) items[index].id,
        };
        groups.add((
          start: items[first].start,
          end: items[cursor - 1].end,
          zh: zh,
          marks: _parseMarks(
            rawGroup['parts'],
            zh,
            sourceTags,
            groupSourceIds,
            glossaryByTag,
            verifiedTags,
          ),
        ));
      }
      if (cursor != items.length) {
        throw const FormatException('Translation segments are incomplete');
      }
      result[entry.key] = groups;
    }
    return result;
  }

  static List<PromptTranslationGroup> _parseReadings(
    Object? raw,
    String source,
    int start,
    int end,
  ) {
    if (raw is! List || raw.isEmpty) {
      throw const FormatException('Inline translation needs source readings');
    }
    final result = <PromptTranslationGroup>[];
    final original = source.substring(start, end);
    final structuralMarkup = NaiPromptSyntax.isXml(source);
    late final projection = PromptReadingUnit.alignmentText(
      original,
      structuralMarkup: structuralMarkup,
    );
    var cursor = 0;
    for (final item in raw) {
      if (item is! Map || item['source'] is! String || item['zh'] is! String) {
        throw const FormatException('Inline reading is invalid');
      }
      final anchor = item['source'] as String;
      final zh = PromptReadingUnit.clean(item['zh'] as String);
      var index = original.indexOf(anchor, cursor);
      var anchorEnd = index + anchor.length;
      if (index < 0 ||
          !PromptReadingUnit.isSyntaxOnly(
            original.substring(cursor, index),
            structuralMarkup: structuralMarkup,
          )) {
        final normalized = PromptReadingUnit.alignmentText(
          anchor,
          structuralMarkup: structuralMarkup,
        ).text.trim();
        final from = projection.offsets.indexWhere(
          (offset) => offset >= cursor,
        );
        final match = normalized.isEmpty || from < 0
            ? -1
            : projection.text.indexOf(normalized, from);
        if (match >= 0) {
          index = projection.offsets[match];
          anchorEnd = projection.offsets[match + normalized.length - 1] + 1;
        }
      }
      if (anchor.isEmpty ||
          zh.isEmpty ||
          zh.length > 20000 ||
          index < 0 ||
          !PromptReadingUnit.isSyntaxOnly(
            original.substring(cursor, index),
            structuralMarkup: structuralMarkup,
          ) ||
          !PillDocumentEditor.isUtf16Boundary(original, index) ||
          !PillDocumentEditor.isUtf16Boundary(original, anchorEnd) ||
          !PromptReadingUnit.isSingleSection(
            original.substring(index, anchorEnd),
            structuralMarkup: structuralMarkup,
          )) {
        throw const FormatException('Inline source readings do not align');
      }
      result.add((
        start: start + index,
        end: start + anchorEnd,
        zh: zh,
        marks: const [],
      ));
      cursor = anchorEnd;
    }
    if (!PromptReadingUnit.isSyntaxOnly(
      original.substring(cursor),
      structuralMarkup: structuralMarkup,
    )) {
      throw const FormatException('Inline source readings are incomplete');
    }
    return result;
  }

  /// Parts are presentation hints. An invalid or invented mark never blocks
  /// the validated Chinese reading text.
  static List<TranslationTagMark> _parseMarks(
    Object? rawParts,
    String zh,
    Set<String> sourceTags,
    Set<String> groupSourceIds,
    Map<String, String> glossaryByTag,
    Map<String, String> verifiedTags,
  ) {
    if (rawParts is! List || rawParts.isEmpty) return const [];
    final text = StringBuffer();
    final marks = <TranslationTagMark>[];
    for (final rawPart in rawParts) {
      if (rawPart is! Map || rawPart['text'] is! String) return const [];
      final part = rawPart['text'] as String;
      if (part.isEmpty) return const [];
      final start = text.length;
      text.write(part);
      final tag = rawPart['tag'] is String
          ? _normalizeTag(rawPart['tag'] as String)
          : null;
      final iconId = tag == null
          ? null
          : glossaryByTag[tag] ?? verifiedTags[tag];
      final originalTag =
          tag != null &&
          sourceTags.contains(tag) &&
          glossaryByTag[tag] == iconId;
      final proposedTag =
          tag != null &&
          verifiedTags[tag] == iconId &&
          groupSourceIds.contains(rawPart['source_id']);
      if (tag != null &&
          iconId != null &&
          iconId != 'general' &&
          (originalTag || proposedTag) &&
          (rawPart['icon_id'] == null || rawPart['icon_id'] == iconId) &&
          RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(part)) {
        marks.add(
          TranslationTagMark(
            start: start,
            end: text.length,
            tag: tag,
            iconId: iconId,
          ),
        );
      }
    }
    return text.toString() == zh ? List.unmodifiable(marks) : const [];
  }

  /// Apply validated groups from one request or multiple large-request parts.
  Map<String, PillDocument> buildFromGroups(
    Map<String, List<PromptTranslationGroup>> allGroups, {
    bool autoFormat = false,
    String languageCode = 'zh',
    PromptTranslationMode mode = PromptTranslationMode.blocks,
  }) {
    final result = <String, PillDocument>{};
    for (final entry in allGroups.entries) {
      final original = documents[entry.key]!;
      if (mode == PromptTranslationMode.inline) {
        final updated = entry.value;
        result[entry.key] = original.copyWith(
          readings: [
            for (final item in original.readings)
              if (!updated.any(
                (group) => group.start < item.end && group.end > item.start,
              ))
                item,
            for (final group in updated)
              PromptReading(
                start: group.start,
                end: group.end,
                source: original.text.substring(group.start, group.end),
                translation: group.zh,
                languageCode: languageCode,
                perSegment: this.mode == PromptTranslationMode.inline,
              ),
          ]..sort((a, b) => a.start.compareTo(b.start)),
          readingsVisible: true,
        );
        continue;
      }
      var edited = original;
      var text = original.text;
      final instances = Map<String, PillInstance>.of(original.instances);
      for (final group in entry.value.reversed) {
        final marker = PillDocumentEditor.allocateMarker(
          PillDocument(text: text, instances: instances),
        );
        instances[marker] = PillInstance(
          blockId: '',
          translation: TranslationPill(
            source: PromptInputNormalization.normalizeTranslationFragment(
              original.text.substring(group.start, group.end),
              autoFormat: autoFormat,
              preserveLeading: group.start > 0,
              preserveTrailing: group.end < original.text.length,
            ),
            zh: group.zh,
            marks: group.marks,
            languageCode: PromptTranslationLanguage.fromCode(languageCode).code,
          ),
        );
        text = text.replaceRange(group.start, group.end, marker);
        if (original.sections.isNotEmpty) edited = edited.copyWith(text: text);
      }
      result[entry.key] = edited.copyWith(text: text, instances: instances);
    }
    return result;
  }

  /// Convenience for a single model response.
  Map<String, PillDocument> parseAndBuild(
    String raw, {
    List<Map<String, String>> glossary = const [],
    Map<String, String> verifiedTags = const {},
    String languageCode = 'zh',
  }) => buildFromGroups(
    parseGroups(raw, glossary: glossary, verifiedTags: verifiedTags),
    languageCode: languageCode,
  );
}
