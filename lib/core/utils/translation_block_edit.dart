import '../../data/models/prompt_block/pill_document.dart';
import 'pill_document_editor.dart';

/// Pure, transactional edits. Callers validate the version of the whole face
/// before committing these documents, not merely the marker being edited.
abstract final class TranslationBlockEdit {
  static Map<String, PillDocument> apply(
    Map<String, PillDocument> documents,
    List<Map<String, dynamic>> operations,
  ) {
    final result = Map<String, PillDocument>.of(documents);
    for (final op in operations) {
      final scope = op['scope'];
      var doc = result[scope];
      if (doc == null) throw const FormatException('Unknown translation scope');
      PillInstance instance(String marker) {
        final value = doc!.instances[marker];
        if (value?.translation == null || !doc.text.contains(marker)) {
          throw const FormatException('Unknown translation marker; read again');
        }
        return value!;
      }

      String text(dynamic value) {
        if (value is! String ||
            value.trim().isEmpty ||
            PillDocumentEditor.stripMarkers(value) != value) {
          throw const FormatException('Expected nonempty text without markers');
        }
        return value;
      }

      final kind = op['op'];
      if (kind == 'merge') {
        final markers = (op['markers'] as List).cast<String>();
        if (markers.length < 2 || markers.toSet().length != markers.length) {
          throw const FormatException('Merge needs distinct markers');
        }
        final sectionBodies = doc.bodies;
        PromptSectionBody? targetBody;
        if (doc.sections.isNotEmpty) {
          for (final body in sectionBodies) {
            if (markers.every((m) => body.text.contains(m))) {
              targetBody = body;
              break;
            }
          }
          if (targetBody == null) {
            throw const FormatException('Cannot merge across prompt sections');
          }
        }
        final values = markers.map(instance).toList();
        if (values.any((value) => value.enabled != values.first.enabled)) {
          throw const FormatException(
            'Cannot merge enabled and disabled blocks',
          );
        }
        // Work strictly within the selected section body so shared markers in
        // other sections are never erased or rewritten.
        final rangeStart = targetBody?.start ?? 0;
        final rangeEnd = targetBody?.end ?? doc.text.length;
        var segment = doc.text.substring(rangeStart, rangeEnd);
        // Position is the first block in document order within the target body.
        final ordered = [...markers]
          ..sort((a, b) => segment.indexOf(a).compareTo(segment.indexOf(b)));
        final first = ordered.first;
        final last = ordered.last;
        final base = instance(first);
        final lastInstance = instance(last);
        final source = text(op['source']);
        final firstOutside =
            doc.text.substring(0, rangeStart).contains(first) ||
            doc.text.substring(rangeEnd).contains(first);

        for (final marker in ordered.skip(1)) {
          // Remove only the delimiter adjacent to the removed occurrence inside
          // this section body. Never touch unrelated sections or library blocks.
          final escaped = RegExp.escape(marker);
          final leadingComma = RegExp(',[ \\t]*$escaped');
          final trailingComma = RegExp('$escaped,[ \\t]*');
          if (leadingComma.hasMatch(segment)) {
            segment = segment.replaceFirst(leadingComma, '');
          } else if (trailingComma.hasMatch(segment)) {
            segment = segment.replaceFirst(trailingComma, '');
          } else {
            segment = segment.replaceFirst(marker, '');
          }
        }

        // Real batches can keep commas inside source rather than between markers.
        // Preserve the outgoing boundary at the surviving document position.
        final boundary =
            RegExp(
              r'[,，][ \t]*$',
            ).firstMatch(lastInstance.translation!.source)?.group(0) ??
            RegExp(
              r'[,，][ \t]*$',
            ).firstMatch(base.translation!.source)?.group(0);
        final hasTrailingSep = RegExp(r'[,，]\s*$').hasMatch(source);
        final remainingBefore = doc.text.substring(0, rangeStart);
        final remainingAfter = doc.text.substring(rangeEnd);
        final escapedFirst = RegExp.escape(first);
        final firstIndex = segment.indexOf(first);
        if (firstIndex >= 0 && !hasTrailingSep) {
          final afterPos = firstIndex + first.length;
          final nextChar = afterPos < segment.length ? segment[afterPos] : '';
          final outsideNext = remainingAfter.isNotEmpty
              ? remainingAfter[0]
              : '';
          final needsBoundary =
              nextChar.isNotEmpty &&
              nextChar != ',' &&
              nextChar != '，' &&
              nextChar != '\n';
          final needsTrailingBoundary =
              nextChar.isEmpty &&
              boundary != null &&
              outsideNext != ',' &&
              outsideNext != '，' &&
              outsideNext != '\n';
          if (needsBoundary) {
            final sep = boundary ?? ', ';
            segment = segment.replaceFirst(
              RegExp('$escapedFirst(?=[^,，\\n])'),
              '$first$sep',
            );
          } else if (needsTrailingBoundary) {
            segment = '$segment$boundary';
          }
        }

        final instances = Map<String, PillInstance>.of(doc.instances);
        final survivingMarker = firstOutside
            ? PillDocumentEditor.allocateMarker(doc)
            : first;
        if (survivingMarker != first) {
          segment = segment.replaceFirst(first, survivingMarker);
        }
        for (final marker in ordered.skip(1)) {
          if (!remainingBefore.contains(marker) &&
              !segment.contains(marker) &&
              !remainingAfter.contains(marker)) {
            instances.remove(marker);
          }
        }
        instances[survivingMarker] = base.copyWith(
          translation: base.translation!.copyWith(
            source: source,
            zh: text(op['translation']),
            marks: const [],
            showOriginal: false,
            translationEdited: true,
          ),
        );
        final nextText = remainingBefore + segment + remainingAfter;
        final nextSections = doc.sections.isEmpty
            ? doc.sections
            : [
                for (final section in doc.sections)
                  if (section.offset <= rangeStart)
                    section
                  else
                    section.copyWith(
                      offset:
                          section.offset +
                          (segment.length - (rangeEnd - rangeStart)),
                    ),
              ];
        doc = doc.copyWith(
          text: nextText,
          sections: nextSections,
          instances: instances,
        );
      } else {
        final marker = op['marker'] as String;
        final base = instance(marker);
        final translation = base.translation!;
        switch (kind) {
          case 'retranslate':
            doc = doc.copyWith(
              instances: {
                ...doc.instances,
                marker: base.copyWith(
                  translation: translation.copyWith(
                    zh: text(op['translation']),
                    marks: const [],
                    showOriginal: false,
                    translationEdited: true,
                  ),
                ),
              },
            );
          case 'rejoin':
            doc = PillDocumentEditor.unwrapTranslation(
              doc,
              marker,
              source: translation.source,
            );
          case 'split':
            final parts = (op['parts'] as List).cast<Map>();
            if (parts.length < 2 ||
                parts.map((part) => text(part['source'])).join() !=
                    translation.source) {
              throw const FormatException(
                'Split sources must concatenate to the exact current source',
              );
            }
            var next = doc;
            final replacements = <String>[];
            for (var i = 0; i < parts.length; i++) {
              final key = i == 0
                  ? marker
                  : PillDocumentEditor.allocateMarker(next);
              replacements.add(key);
              next = next.copyWith(
                instances: {
                  ...next.instances,
                  key: base.copyWith(
                    translation: translation.copyWith(
                      source: parts[i]['source'] as String,
                      zh: text(parts[i]['translation']),
                      marks: const [],
                      showOriginal: false,
                      translationEdited: true,
                    ),
                  ),
                },
              );
            }
            doc = next.copyWith(
              text: next.text.replaceAll(marker, replacements.join()),
            );
          default:
            throw const FormatException('Unknown translation operation');
        }
      }
      result[scope as String] = doc;
    }
    return result;
  }
}
