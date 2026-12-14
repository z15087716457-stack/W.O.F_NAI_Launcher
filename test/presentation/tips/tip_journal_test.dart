import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/tips_provider.dart';

import '../../helpers/light_theme_contrast.dart' show setUpTemporaryHive;

void main() {
  final zh = lookupAppLocalizations(const Locale('zh'));
  final today = DateTime(2026, 4, 20, 12);
  late Map<String, int> saved;
  TipJournal open() =>
      TipJournal(data: Map.of(saved), save: (next) => saved = next);
  setUp(() => saved = {});

  test(
    'a new provider container restores the local counters from disk',
    () async {
      await setUpTemporaryHive();
      final box = await Hive.openBox(StorageKeys.settingsBox);
      final container = ProviderContainer();
      container.read(tipJournalProvider)
        ..generated(8, 16549)
        ..manuscript(14005)
        ..published(game: true);
      container.dispose();
      await box.close();

      await Hive.openBox(StorageKeys.settingsBox);
      final next = ProviderContainer();
      addTearDown(next.dispose);
      final journal = next.read(tipJournalProvider);
      expect(journal.images, 8);
      expect(journal.words, 10000);
      expect(journal.publishedGame, isTrue);
    },
  );

  test(
    'stories survive restarts, skip the next day and continue on another surface',
    () {
      for (int i = 0; i < 2; i++) {
        final deck = TipDeck(seed: 2, journal: open());
        expect(deck.draw(TipSurface.splash, now: today).isNote, isFalse);
      }
      final deck = TipDeck(seed: 1, journal: open());
      expect(
        deck.draw(TipSurface.splash, now: today).text(zh),
        zh.tips_story_1,
      );
      expect(deck.draw(TipSurface.studio, now: today).isNote, isFalse);
      expect(open().encounter(TipSurface.splash, today, 1), isNull);
      expect(
        open().encounter(
          TipSurface.generating,
          today.add(const Duration(days: 1)),
          1,
        ),
        isNull,
      );
      expect(
        open()
            .encounter(
              TipSurface.generating,
              today.add(const Duration(days: 2)),
              1,
            )!
            .text(zh),
        zh.tips_story_2,
      );
      expect(
        open()
            .encounter(
              TipSurface.studio,
              today.add(const Duration(days: 5)),
              1,
            )!
            .text(zh),
        zh.tips_story_3,
      );
    },
  );

  test('a large initial manuscript only surfaces its highest tier once', () {
    final journal = open()
      ..manuscript(121987)
      ..manuscript(12000);
    expect(journal.words, 100000);
    expect(
      journal.encounter(TipSurface.studio, today, 2)!.text(zh),
      zh.tips_note_words2,
    );
    expect(saved.values, isNot(contains(121987)));
    final tomorrow = today.add(const Duration(days: 1));
    final other = open()..manuscript(121987);
    expect(other.encounter(TipSurface.studio, tomorrow, 2), isNull);
    other.manuscript(1000000);
    expect(
      other.encounter(TipSurface.studio, tomorrow, 2)!.text(zh),
      zh.tips_note_words3,
    );
  });

  test(
    'publishing, artwork and books queue once without stealing tool status',
    () {
      final journal = open()
        ..generated(99, 44)
        ..generated(0, 0)
        ..published(game: true)
        ..published(game: false);
      expect(journal.images, 99);
      journal.generated(1, 43);
      final seen = <String>[];
      for (int day = 0; day < 3; day++) {
        final now = today.add(Duration(days: day));
        final j = open();
        expect(j.publishedGame, isTrue);
        seen.add(j.encounter(TipSurface.splash, now, 2)!.text(zh));
        expect(j.encounter(TipSurface.studio, now, 2), isNull);
        j.published(game: true);
      }
      expect(seen, [
        zh.tips_note_game,
        zh.tips_note_book,
        zh.tips_note_images1,
      ]);
      expect(
        open().encounter(
          TipSurface.studio,
          today.add(const Duration(days: 3)),
          2,
        ),
        isNull,
      );
    },
  );

  test('seed comparison is session-only and never saved', () {
    const seed = 13415926;
    final journal = open();
    for (int i = 0; i < 4; i++) {
      journal.generated(1, seed);
    }
    expect(saved.values, isNot(contains(seed)));
    expect(open().encounter(TipSurface.generating, today, 3), isNull);
    expect(
      journal.encounter(TipSurface.generating, today, 3)!.text(zh),
      zh.tips_note_seed,
    );
    expect(open().encounter(TipSurface.generating, today, 3), isNull);
  });

  test('topics learn separately and preserve first-use guides', () {
    final journal = open();
    for (int i = 0; i < 15; i++) {
      journal.visit(TipSurface.writing);
    }
    journal.topicTip(TipSurface.writing, today, 1);
    expect(journal.topicTip(TipSurface.writing, today, 1).kind, TipKind.trick);
    expect(journal.topicTip(TipSurface.workshop, today, 1).kind, TipKind.guide);
    final first = journal.topicTip(TipSurface.reading, today, 3);
    expect(journal.topicTip(TipSurface.reading, today, 2), isNot(same(first)));
    final deck = TipDeck(seed: 3, journal: journal);
    deck.draw(TipSurface.splash, now: today);
    expect(
      tipsFor(TipSurface.writing),
      contains(
        TipDeck(seed: 3, journal: open()).draw(TipSurface.splash, now: today),
      ),
    );
  });

  test('return dates and personal anniversaries use local calendar days', () {
    open().encounter(TipSurface.splash, today, 3);
    expect(
      open().encounter(TipSurface.splash, DateTime(2026, 4, 27), 3)!.text(zh),
      zh.tips_note_week,
    );
    expect(
      open().encounter(TipSurface.splash, DateTime(2027, 4, 20), 3)!.text(zh),
      zh.tips_note_year,
    );
  });

  test('story lines fit generating cards in all locales', () {
    for (final locale in AppLocalizations.supportedLocales) {
      saved = {};
      final l = lookupAppLocalizations(locale);
      final journal = open();
      journal.encounter(TipSurface.splash, today, 2);
      journal.encounter(TipSurface.splash, today, 2);
      journal.encounter(TipSurface.splash, today, 2);
      final lines = <String>{};
      for (int i = 0; i < 45; i++) {
        final result = journal.encounter(
          TipSurface.generating,
          today.add(Duration(days: 2 * i)),
          1,
        )!;
        final line = result.text(l);
        lines.add(line);
        expect(
          line.runes.length,
          lessThanOrEqualTo(
            locale.languageCode == 'en'
                ? 55
                : locale.languageCode == 'zh'
                ? 20
                : 27,
          ),
          reason: line,
        );
      }
      expect(lines, hasLength(45));
    }
  });
}
