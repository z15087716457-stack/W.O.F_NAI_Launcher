import 'dart:isolate';

import 'package:sqflite_common_ffi/sqflite_ffi.dart' show sqfliteFfiInit;
import 'package:sqlite3/sqlite3.dart';

import '../../data/models/prompt_reading.dart';
import '../utils/prompt_reading_units.dart';
import '../utils/tag_normalizer.dart';

/// Only short, exact tag names. The input never leaves the editing controller.
class PromptTagDictionary {
  const PromptTagDictionary(
    this.names, {
    this.language = 'zh',
    this.supplements = const {},
    this.saved = const {},
  });
  final String language;
  final Map<String, String> names, supplements, saved;

  static final _spaces = RegExp(r'\s+');
  static Future<Map<String, String>> loadBundled(String path) =>
      Isolate.run(() {
        sqfliteFfiInit();
        final db = sqlite3.open(path, mode: OpenMode.readOnly);
        try {
          final rows = db.select(
            "SELECT tag, core_zh FROM tag_semantics WHERE core_zh <> ''",
          );
          return {
            for (final row in rows)
              (row['tag'] as String): (row['core_zh'] as String).trim(),
          };
        } finally {
          db.dispose();
        }
      });

  List<PromptReading> readings(String text) {
    if (text.isEmpty ||
        (names.isEmpty && supplements.isEmpty && saved.isEmpty)) {
      return const [];
    }
    final result = <PromptReading>[];
    for (final unit in PromptReadingUnit.parse(text)) {
      final key = TagNormalizer.normalize(unit.text.replaceAll(_spaces, ' '));
      final label = language == 'zh-TW'
          ? saved[key] ?? supplements[key] ?? names[key]
          : supplements[key] ?? names[key] ?? saved[key];
      if (label == null || label.isEmpty || label == unit.text) continue;
      final source = text.substring(unit.textStart, unit.textEnd);
      result.add(
        PromptReading(
          start: unit.textStart,
          end: unit.textEnd,
          source: source,
          translation: label,
          languageCode: language,
          perSegment: true,
        ),
      );
    }
    return result;
  }
}
