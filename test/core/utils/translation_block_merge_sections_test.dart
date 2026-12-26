import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/pill_document_editor.dart';
import 'package:nai_launcher/core/utils/translation_block_edit.dart';
import 'package:nai_launcher/data/models/prompt_block/pill_document.dart';

void main() {
  String project(PillDocument doc) =>
      PillDocumentEditor.project(doc, (_) => null);

  test(
    'C08: merging adjacent blocks without trailing commas inserts separator instead of gluing words',
    () {
      const a = '\ue000';
      const b = '\ue001';
      const c = '\ue002';
      const doc = PillDocument(
        text: '$a$b$c',
        instances: {
          a: PillInstance(
            blockId: '',
            translation: TranslationPill(source: 'long hair', zh: '长发'),
          ),
          b: PillInstance(
            blockId: '',
            translation: TranslationPill(source: 'blue eyes', zh: '蓝眼'),
          ),
          c: PillInstance(
            blockId: '',
            translation: TranslationPill(source: 'white dress', zh: '白裙'),
          ),
        },
      );

      final merged = TranslationBlockEdit.apply(
        {'main': doc},
        [
          {
            'scope': 'main',
            'op': 'merge',
            'markers': [a, b],
            'source': 'long hair, blue eyes',
            'translation': '长发蓝眼',
          },
        ],
      )['main']!;

      expect(project(merged), 'long hair, blue eyes, white dress');
      expect(project(merged), isNot(contains('eyeswhite')));
      expect(merged.instances.length, 2);
    },
  );

  test(
    'C08: merging blocks inside first section preserves shared marker in second section',
    () {
      const a = '\ue000';
      const shared = '\ue001';
      const c = '\ue002';
      const text = '$a, $shared, $shared, $c';
      // Index layout: 0=a, 1=',', 2=' ', 3=shared, 4=',', 5=' ', 6=shared, 7=',', 8=' ', 9=c.
      // Section 2 starts at index 6 with the 2-char separator ", " at indices 4..5.
      const sectionStart = 6;
      const doc = PillDocument(
        text: text,
        sections: [
          PromptSection(id: 's1', title: 'First', offset: 0, gap: 0),
          PromptSection(
            id: 's2',
            title: 'Second',
            offset: sectionStart,
            gap: 2,
          ),
        ],
        instances: {
          a: PillInstance(
            blockId: '',
            translation: TranslationPill(source: 'long hair', zh: '长发'),
          ),
          shared: PillInstance(
            blockId: '',
            translation: TranslationPill(source: 'white dress', zh: '白裙'),
          ),
          c: PillInstance(
            blockId: '',
            translation: TranslationPill(source: 'red ribbon', zh: '红丝带'),
          ),
        },
      );

      final merged = TranslationBlockEdit.apply(
        {'main': doc},
        [
          {
            'scope': 'main',
            'op': 'merge',
            'markers': [a, shared],
            'source': 'long hair, white dress',
            'translation': '长发白裙',
          },
        ],
      )['main']!;

      // First section merged cleanly; second section keeps its shared marker intact.
      expect(merged.body('s1')!.text, a);
      expect(merged.body('s2')!.text, '$shared, $c');
      expect(merged.body('s2')!.separator, ', ');
      expect(merged.instances.containsKey(shared), isTrue);
      expect(
        project(merged),
        'long hair, white dress, white dress, red ribbon',
      );
    },
  );

  test(
    'C08: merging shared first marker isolates replacement to target section only',
    () {
      const shared = '\ue000';
      const b = '\ue001';
      const text = '$shared, $b, $shared';
      // Index layout: 0=shared, 1=',', 2=' ', 3=b, 4=',', 5=' ', 6=shared.
      const doc = PillDocument(
        text: text,
        sections: [
          PromptSection(id: 's1', title: 'First', offset: 0, gap: 0),
          PromptSection(id: 's2', title: 'Second', offset: 6, gap: 2),
        ],
        instances: {
          shared: PillInstance(
            blockId: '',
            translation: TranslationPill(source: 'smile', zh: '微笑'),
          ),
          b: PillInstance(
            blockId: '',
            translation: TranslationPill(source: 'blush', zh: '脸红'),
          ),
        },
      );

      final merged = TranslationBlockEdit.apply(
        {'main': doc},
        [
          {
            'scope': 'main',
            'op': 'merge',
            'markers': [shared, b],
            'source': 'smile, blush',
            'translation': '微笑脸红',
          },
        ],
      )['main']!;

      expect(project(merged), 'smile, blush, smile');
      expect(merged.body('s2')!.text, shared);
      expect(merged.instances[shared]!.translation!.source, 'smile');
    },
  );

  test(
    'C08: newline-ended source merged before comma-separated tail never glues words',
    () {
      const mA = '\ue000';
      const mB = '\ue001';
      const packedNewline = PillDocument(
        text: '$mA$mB, white dress',
        instances: {
          mA: PillInstance(
            blockId: '',
            translation: TranslationPill(source: 'blue eyes\n', zh: '蓝眼'),
          ),
          mB: PillInstance(
            blockId: '',
            translation: TranslationPill(source: 'long hair', zh: '长发'),
          ),
        },
      );
      final merged = TranslationBlockEdit.apply(
        {'main': packedNewline},
        [
          {
            'scope': 'main',
            'op': 'merge',
            'markers': [mA, mB],
            'source': 'blue eyes, long hair',
            'translation': '蓝眼长发',
          },
        ],
      )['main']!;

      expect(project(merged), 'blue eyes, long hair, white dress');
      expect(project(merged), isNot(contains('long hairwhite dress')));
    },
  );

  test(
    'C08: original #74 cross-section shared marker repro keeps sec-2 intact and avoids double comma',
    () {
      const mA = '\ue000';
      const mB = '\ue001';
      const crossSectionShared = PillDocument(
        text: '$mA, $mB, $mB',
        instances: {
          mA: PillInstance(
            blockId: '',
            translation: TranslationPill(source: 'blue eyes', zh: '蓝眼'),
          ),
          mB: PillInstance(
            blockId: '',
            translation: TranslationPill(source: 'long hair, ', zh: '长发'),
          ),
        },
        sections: [
          PromptSection(id: 'sec-1', title: '主体', offset: 0, gap: 0),
          PromptSection(id: 'sec-2', title: '补充', offset: 6, gap: 2),
        ],
      );
      final merged = TranslationBlockEdit.apply(
        {'main': crossSectionShared},
        [
          {
            'scope': 'main',
            'op': 'merge',
            'markers': [mA, mB],
            'source': 'blue eyes, long hair',
            'translation': '蓝眼长发',
          },
        ],
      )['main']!;

      expect(merged.body('sec-1')!.text, mA);
      expect(merged.body('sec-2')!.text, mB);
      expect(merged.body('sec-2')!.separator, ', ');
      expect(project(merged), isNot(contains(', ,')));
      expect(project(merged), 'blue eyes, long hair, long hair, ');
    },
  );
}
