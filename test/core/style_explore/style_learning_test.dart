import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/style_explore/style_planner.dart';

StyleBlock group(int start, int n, bool artists) => StyleBlock(
  '$start',
  '',
  artists,
  [for (var i = start; i < start + n; i++) '$i'],
);

void main() {
  // The independent split-credit simulator supplied these votes and SHA-256
  // traces. The hash includes mode, vote, route, order, identity and tenths.
  final fixtures =
      jsonDecode(
            File(
              'test/core/style_explore/learning_reference.json',
            ).readAsStringSync(),
          )
          as List;
  for (final sample in fixtures.cast<Map<String, dynamic>>()) {
    test('adaptive trial replay • ${sample['scene']} • ${sample['mode']}', () {
      final seed = sample['seed'] as int;
      final blocks = [
        for (final b in sample['blocks'] as List)
          group(b[0] as int, b[1] as int, b[2] as bool),
      ];
      final history = <StyleSignal>[];
      final trace = <List<int>>[];
      var state = StylePlanner.initialState(seed);
      final votes = sample['votes'] as String;
      expect(votes.length, 120);
      for (var i = 0; i < votes.length; i++) {
        final mode = sample['mode'] == 'switch'
            ? StyleMode.values[i ~/ 20 % 3]
            : StyleMode.values.byName(sample['mode'] as String);
        final result = StylePlanner.propose(
          blocks,
          history,
          mode,
          state,
          librarySeed: seed,
        );
        final s = result.signal;
        final vote = StyleVote.values[int.parse(votes[i])];
        expect(s.picks.map((p) => p.key).toSet(), hasLength(s.picks.length));
        expect(
          s.picks.every(
            (p) => p.weight >= 1 && p.weight <= (p.artists ? 30 : 200),
          ),
          isTrue,
        );
        if (mode == StyleMode.focus) expect(s.isTrial, isFalse);
        trace.add([
          s.mode.index,
          vote.index,
          s.isTrial ? -1 : s.route.index,
          for (final p in s.picks) int.parse(p.name) * 1000 + p.weight,
        ]);
        state = result.randomState;
        s.shown = 2 * i + 1;
        s.rate(vote, s.shown + 1);
        history.add(
          StyleSignal.fromJson(
            jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
          ),
        );
      }
      expect(
        sha256.convert(utf8.encode(jsonEncode(trace))).toString(),
        sample['sha256'],
      );
    });
  }

  test(
    'legacy likes and partial groups retain token order and neutral controls',
    () {
      final old =
          StyleSignal(
              [
                StylePick('a', true, 12),
                StylePick('one', false, 75),
                StylePick('two', false, 75),
                StylePick('plain', false, 10),
                StylePick('three', false, 75),
                StylePick('four', false, 75),
              ],
              StyleMode.auto,
              StyleRoute.local,
            )
            ..shown = 1
            ..rate(StyleVote.like, 2);
      final data = old.toJson();
      expect(data, isNot(contains('trial')));
      final legacy = StyleSignal.fromJson(data);
      expect(legacy.toJson(), data);
      expect(
        legacy.tokens(false),
        '7.5::one::, 7.5::two::, plain, 7.5::three::, 7.5::four::',
      );
      final trial = StyleSignal.fromJson({
        ...data,
        'trial': <String, dynamic>{
          'all': 5,
          'words': [0, 1, 3, 4],
          'origin': 75,
          'subset': true,
        },
      });
      expect(trial.tokens(true), '1.2::artist:a::');
      expect(trial.tokens(false), '7.5::one, two::, plain, 7.5::three, four::');
      expect(trial.vote, StyleVote.like);
    },
  );

  test('a rejected trial cannot immediately reappear at a nearby weight', () {
    const seed = 448;
    final blocks = [group(0, 1, true)];
    final history = <StyleSignal>[];
    var cursor = StylePlanner.initialState(seed);
    var checked = 0;
    for (var i = 0; i < 144; i++) {
      final proposed = StylePlanner.propose(
        blocks,
        history,
        StyleMode.explore,
        cursor,
        librarySeed: seed,
      );
      final s = proposed.signal;
      if (s.isTrial) {
        final repeated = StylePlanner.propose(
          blocks,
          history,
          StyleMode.explore,
          cursor,
          librarySeed: seed,
        );
        expect(repeated.signal.toJson(), s.toJson());
        expect(repeated.randomState, proposed.randomState);
        for (final earlier
            in history.reversed.take(12).where((a) => a.isTrial)) {
          checked++;
          expect(
            log(earlier.picks.single.weight / s.picks.single.weight).abs(),
            greaterThan(.16),
          );
        }
        for (final earlier
            in history.reversed.take(40).where((a) => a.isTrial)) {
          expect(s.picks.single.weight, isNot(earlier.picks.single.weight));
        }
        s.rate(StyleVote.down, i * 2 + 2);
      }
      s.shown = i * 2 + 1;
      history.add(s);
      cursor = proposed.randomState;
    }
    expect(checked, greaterThan(0));
  });

  test('late likes do not count as displays during a rejection cooldown', () {
    const seed = 11;
    final blocks = [group(0, 1, true)];
    final history = <StyleSignal>[];
    var cursor = StylePlanner.initialState(seed);
    StyleSignal show(StyleMode mode) {
      final p = StylePlanner.propose(
        blocks,
        history,
        mode,
        cursor,
        librarySeed: seed,
      );
      cursor = p.randomState;
      history.add(p.signal);
      return p.signal;
    }

    for (var i = 0; i < 26; i++) {
      show(StyleMode.auto).shown = i + 1;
    }
    final rejected = history.last;
    expect(rejected.isTrial, isTrue);
    rejected.rate(StyleVote.down, 27);
    for (var i = 0; i < 14; i++) {
      history[i].rate(StyleVote.like, 28 + i);
    }
    for (var i = 0; i < 12; i++) {
      final p = show(StyleMode.explore)..shown = 42 + i;
      if (p.isTrial) {
        expect(
          log(p.picks.single.weight / rejected.picks.single.weight).abs(),
          greaterThan(.16),
        );
      }
    }
  });

  test('a block edit cannot transfer a trial to a recycled pool index', () {
    const seed = 91;
    final blocks = [group(0, 4, true), group(4, 3, true), group(7, 8, false)];
    final history = <StyleSignal>[];
    var cursor = StylePlanner.initialState(seed);
    for (var i = 0; i < 65; i++) {
      final next = StylePlanner.propose(
        blocks,
        history,
        StyleMode.explore,
        cursor,
        librarySeed: seed,
      );
      final s = next.signal..shown = 2 * i + 1;
      if (s.isTrial) s.rate(StyleVote.like, s.shown + 1);
      history.add(s);
      cursor = next.randomState;
    }
    expect(
      history.any((s) => s.isTrial && s.picks.any((g) => !g.artists)),
      isTrue,
    );
    final liked = history.firstWhere((s) => s.isTrial);
    final original = StylePlanner.propose(
      blocks,
      history,
      StyleMode.auto,
      cursor,
      librarySeed: seed,
    );
    liked.rate(StyleVote.like, 150);
    final changed = [blocks[1], blocks[0], group(70, 8, false)];
    for (final mode in StyleMode.values) {
      final altered = StylePlanner.propose(
        changed,
        history,
        mode,
        cursor,
        librarySeed: seed,
      );
      for (final g in altered.signal.picks.where((p) => !p.artists)) {
        expect(int.parse(g.name), greaterThanOrEqualTo(70));
        expect(g.familiar, isFalse);
      }
    }
    liked.rate(StyleVote.like, liked.shown + 1);
    final restored = StylePlanner.propose(
      blocks,
      history,
      StyleMode.auto,
      cursor,
      librarySeed: seed,
    );
    expect(restored.signal.toJson(), original.signal.toJson());
  });
}
