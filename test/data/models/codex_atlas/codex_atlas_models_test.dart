import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/codex_atlas/codex_atlas_models.dart';

void main() {
  group('codexNaiToSd & token helpers', () {
    test('converts NAI numeric weights and curly braces to SD syntax', () {
      expect(
        codexNaiToSd('1.2::artist:wlop::, -0.5::monochrome::, {{glowing}}'),
        '(artist:wlop:1.2), (monochrome:-0.5), ((glowing))',
      );
      expect(codexNaiToSd('{soft lighting}'), '(soft lighting)');
    });

    test('splits prompt tokens without breaking multi-tag ::weight:: spans', () {
      final tokens = codexSplitPromptTokens(
        '1girl, 0.85::artist:foo, artist:bar::, masterpiece',
      );
      expect(tokens, [
        '1girl',
        '0.85::artist:foo, artist:bar::',
        'masterpiece',
      ]);
    });

    test('classifies token tones accurately', () {
      expect(codexTokenTone('1.2::artist:wlop::'), CodexTokenTone.up);
      expect(codexTokenTone('0.7::artist:foo::'), CodexTokenTone.down);
      expect(codexTokenTone('-0.4::bad::'), CodexTokenTone.negative);
      expect(codexTokenTone('artist:ciloranko'), CodexTokenTone.artist);
      expect(codexTokenTone('1girl'), CodexTokenTone.plain);
    });

    test('compiles relay blocks across NAI, SD, and plain formats', () {
      const blocks = [
        CodexRelayBlock(id: '1', label: 'a', tag: 'artist:wlop', weight: 1.15),
        CodexRelayBlock(id: '2', label: 'b', tag: 'artist:rella', weight: 1.0),
        CodexRelayBlock(id: '3', label: 'c', tag: 'sketch', weight: -0.5),
      ];
      expect(
        codexCompileRelayBlocks(blocks, CodexPromptFormat.nai),
        '1.15::artist:wlop::, artist:rella, -0.5::sketch::',
      );
      expect(
        codexCompileRelayBlocks(blocks, CodexPromptFormat.sd),
        '(artist:wlop:1.15), artist:rella, (sketch:-0.5)',
      );
      expect(
        codexCompileRelayBlocks(blocks, CodexPromptFormat.plain),
        'artist:wlop, artist:rella, sketch',
      );
    });
  });

  group('codexMatchesQuery', () {
    const entry = CodexEntry(
      id: 'e1',
      codexId: 'artist_nai5_personal',
      title: 'Ciloranko',
      tags: 'artist:ciloranko, painterly, luminous',
      negative: 'lowres, blurry',
      note: '细腻厚涂光影',
      path: ['单画师词典', '苍穹词典'],
      image: 'e1.jpg',
      original: 'e1.png',
    );

    test('supports fielded prefixes, flags, exclusions, and artist tags', () {
      expect(
        codexMatchesQuery(
          entry,
          'title:ciloranko prompt:painterly has:original fav:true -monochrome',
          isFavorite: true,
          hasOriginal: true,
        ),
        isTrue,
      );
      expect(
        codexMatchesQuery(
          entry,
          'fav:true',
          isFavorite: false,
          hasOriginal: true,
        ),
        isFalse,
      );
      expect(
        codexMatchesQuery(
          entry,
          '-luminous',
          isFavorite: true,
          hasOriginal: true,
        ),
        isFalse,
      );
      expect(
        codexMatchesQuery(
          entry,
          'artist:ciloranko note:厚涂 path:苍穹',
          isFavorite: false,
          hasOriginal: false,
        ),
        isTrue,
      );
    });
  });

  group('CodexEntry & artist lookup', () {
    test('respects book originalSections and 无原图 exclusions', () {
      const bookAll = CodexBookMeta(
        id: 'b1',
        type: CodexVolumeType.codex,
        title: 'B1',
        hasOriginal: true,
      );
      const bookPartial = CodexBookMeta(
        id: 'b2',
        type: CodexVolumeType.codex,
        title: 'B2',
        hasOriginal: false,
        originalSections: ['有原图区'],
      );
      const normal = CodexEntry(
        id: '1',
        codexId: 'b1',
        title: 't',
        tags: 'a',
        path: ['有原图区'],
        image: '1.jpg',
        original: '1.png',
      );
      const noOrigDir = CodexEntry(
        id: '2',
        codexId: 'b1',
        title: 't',
        tags: 'a',
        path: ['无原图'],
        image: '2.jpg',
        original: '2.png',
      );
      expect(normal.allowsOriginal(bookAll), isTrue);
      expect(noOrigDir.allowsOriginal(bookAll), isFalse);
      expect(normal.allowsOriginal(bookPartial), isTrue);
      expect(noOrigDir.allowsOriginal(bookPartial), isFalse);
    });

    test('normalizes artist lookup key and preserves snapshot round-trip', () {
      expect(
        CodexArtistStringsIndex.normalizeArtistLookupKey('0.8::artist:Ningen_Mame::'),
        'ningen mame',
      );
      const entry = CodexEntry(
        id: 'e1',
        codexId: 'book1',
        title: 'Test',
        tags: 'artist:foo',
        negative: 'bad',
        note: 'hello',
        path: ['a', 'b'],
        image: 'e1.jpg',
        original: 'e1.png',
        characterPrompts: [
          CodexCharacterPrompt(label: 'char1', prompt: '1girl', negative: 'uc'),
        ],
      );
      final restored = CodexEntry.fromSnapshotJson(entry.toSnapshotJson());
      expect(restored.stableKey, entry.stableKey);
      expect(restored.characterPrompts.single.prompt, '1girl');
      expect(restored.path, ['a', 'b']);
    });

    test('codexLookupTagZh resolves single tags and multi-tag weight blocks', () {
      const zhMap = {
        '1girl': '单人女性',
        'long red scarf': '红色长围巾',
        'burning scarf top': '燃烧的围巾式上衣',
        'dark red fire': '暗红火焰',
        'japanese clothes': '和服',
        'kimono': '和服',
      };
      expect(codexLookupTagZh('1girl', zhMap), '单人女性');
      expect(codexLookupTagZh('{1girl}', zhMap), '单人女性');
      expect(
        codexLookupTagZh(
          '2::long red scarf,burning scarf top,dark red fire::',
          zhMap,
        ),
        '红色长围巾、燃烧的围巾式上衣、暗红火焰',
      );
      expect(
        codexLookupTagZh('2::japanese clothes,kimono::', zhMap),
        '和服',
      );
      expect(codexLookupTagZh('unknown tag', zhMap), isNull);
    });
  });
}
