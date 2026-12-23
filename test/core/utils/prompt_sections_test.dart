import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/pill_document_editor.dart';
import 'package:nai_launcher/core/utils/prompt_section_plan.dart';
import 'package:nai_launcher/core/utils/prompt_translation_document.dart';
import 'package:nai_launcher/data/models/prompt_block/pill_document.dart';
import 'package:nai_launcher/data/models/prompt_reading.dart';

void main() {
  PillDocument plain(String text) =>
      PillDocument(text: text, instances: const {});
  String project(PillDocument d) =>
      PillDocumentEditor.project(d, (i) => i.blockId);
  PillDocument roundTrip(PillDocument d) => PillDocument.fromJson(
    jsonDecode(jsonEncode(d.toJson())) as Map<String, dynamic>,
  );

  test('raw text, UTF-16, readings, duplicate blocks, fold and old drafts', () {
    const text = '😀, \uE000, 1.2::blue, green::,\n  sand, \uE000';
    const original = PillDocument(
      text: text,
      instances: {'\uE000': PillInstance(blockId: 'sunset')},
    );
    expect(original.toJson(), isNot(contains('sections')));
    var doc = original
        .addSection(0, 'look')
        .addSection(text.indexOf('sand'), 'scene');
    expect(doc.canSplit(1), false);
    expect(doc.canSplit(text.indexOf('green')), false);
    final start = text.indexOf('sand');
    doc = doc.copyWith(
      readings: [
        PromptReading(
          start: start,
          end: start + 4,
          source: 'sand',
          translation: '沙',
        ),
      ],
    );
    doc = doc.changeSection(doc.sections.last.copyWith(collapsed: true));
    expect(roundTrip(doc), doc);
    expect(project(doc), project(original));
    expect(doc.text, text);
    expect(doc.removeSection(null).text, text);
    final moved = doc.moveSection(doc.sections.last.id, 0);
    expect(moved.readings.single.start, 0);
    expect(moved.readings.single.translation, '沙');
    expect(roundTrip(moved), moved);
    expect(moved.sections.first.collapsed, true);
    final off = doc.changeSection(doc.sections.first.copyWith(enabled: false));
    expect(project(off), 'sand, sunset');
    expect(project(roundTrip(off)), 'sand, sunset');
    expect(() => off.removeSection(null), throwsFormatException);
    final removed = PillDocumentEditor.removeMarker(doc, '\uE000');
    expect(removed.bodies.last.text, 'sand, ');
    expect(roundTrip(removed), removed);
  });

  test(
    'consecutive empty sections and middle deletions preserve neighbor boundaries',
    () {
      final start = plain(
        'a, c',
      ).addSection(0, 'A').addSection(3, 'C').addSection(1, 'B', index: 1);
      final b = start.sections[1].id;
      expect(project(start), 'a, c');
      final filled = start.editBody(b, 'b');
      expect(project(filled), 'a, b, c');
      expect(filled.bodies.map((b) => b.text), ['a', 'b', 'c']);
      final clear = filled.editBody(b, '');
      expect(project(clear), 'a, c');
      expect(project(clear.editBody(b, 'more')), 'a, more, c');
      final prefix = filled.editBody(filled.sections.first.id, '');
      expect(project(prefix), 'b, c');
      expect(
        project(prefix.editBody(prefix.sections.first.id, 'back')),
        'back, b, c',
      );
      expect(project(filled.editBody(filled.sections.last.id, '')), 'a, b');
      final empty = plain(
        '',
      ).addSection(0, '1').addSection(0, '2').addSection(0, '3');
      final populated = empty
          .editBody(empty.sections.last.id, 'three')
          .editBody(empty.sections.first.id, 'one');
      expect(populated.text, 'one, three');
      expect(roundTrip(populated), populated);
      expect(populated.bodies.map((b) => b.text), ['one', '', 'three']);
    },
  );

  test('protected syntax cannot be divided by a model proposal', () {
    const source = '1.2::a, b::, (a, b), "white, red", sky, sea';
    final doc = plain(source);
    final plan = PromptSectionPlan(doc, locale: 'zh', scope: 'main');
    expect(doc.canSplit(source.indexOf('red')), false);
    final tags = (jsonDecode(plan.request)['groups'][0]['tags'] as List);
    expect(tags, hasLength(5));
    final next = plan.parse(
      '{"sections":[{"start":0,"title":"画风"},{"start":3,"title":"场景"}]}',
    );
    expect(next.text, source);
    expect(next.bodies.last.text, 'sky, sea');
    for (final reply in [
      '{"sections":[{"start":99,"title":"scene"}]}',
      '{"sections":[{"start":0,"title":"X","text":"replace"}]}',
      '{"sections":[{"start":2,"title":"X"},{"start":1,"title":"Y"}]}',
      '{"sections":[{"start":0,"title":"  "}]}',
      '{"text":"change"}',
    ]) {
      expect(() => plan.parse(reply), throwsFormatException);
    }
  });

  test(
    'local requests cannot disclose neighbors or add, drop or reorder markers',
    () {
      final doc = plain(
        'private, \uE000, beach, \uE001',
      ).addSection(9, 'place');
      final plan = PromptSectionPlan(
        doc,
        locale: 'zh',
        scope: 'negative',
        id: doc.sections.first.id,
        instruction: 'dusk',
      );
      expect(plan.request, isNot(contains('private')));
      expect(plan.request, contains('<BLOCK_0>'));
      for (final reply in [
        '<BLOCK_1> <BLOCK_0>',
        '<BLOCK_0>',
        '\uE000\uE001',
        'new',
      ]) {
        expect(
          () => plan.parse(jsonEncode({'text': reply})),
          throwsFormatException,
        );
      }
      final result = plan.parse('{"text":"<BLOCK_0>, blue hour, <BLOCK_1>"}');
      expect(result.text, 'private, \uE000, blue hour, \uE001');
    },
  );

  test(
    'batch translation uses independent runs and restores each boundary',
    () {
      final doc = plain(
        'blue, sand, dusk',
      ).addSection(0, 'a').addSection(6, 'b').addSection(12, 'c');
      final batch = PromptTranslationBatch.prepare({'p': doc});
      final parts = batch.segments['p']!;
      expect(parts.map((p) => p.run).toSet(), hasLength(3));
      final translated = batch.buildFromGroups({
        'p': [
          for (final item in parts)
            (
              start: item.start,
              end: item.end,
              zh: '译',
              marks: <TranslationTagMark>[],
            ),
        ],
      })['p']!;
      expect(translated.bodies.map((p) => p.text.length), [1, 1, 1]);
      expect(project(translated), doc.text);
      expect(PillDocumentEditor.unwrapAllTranslations(translated), doc);
    },
  );
}
