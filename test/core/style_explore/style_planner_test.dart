import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/style_explore/style_planner.dart';

void main() {
  StyleBlock group(int start, int count, bool artists) => StyleBlock(
    '$start',
    '',
    artists,
    [for (var i = start; i < start + count; i++) '$i'],
  );
  test(
    '84 proposals follow the frozen prototype across cancellations and mode switches',
    () {
      final trace = File(
        'test/core/style_explore/reference.txt',
      ).readAsLinesSync();
      expect(trace, hasLength(84));
      final blocks = [
        group(0, 12, true),
        group(8, 18, true),
        group(26, 6, false),
        group(32, 8, false),
      ];
      final history = <StyleSignal>[];
      var state = 1631;
      for (final (i, line) in trace.indexed) {
        blocks.first.level = (i ~/ 6 + 2) % 5;
        blocks.last.level = (i ~/ 21 + 2) % 5;
        final result = StylePlanner.propose(
          blocks,
          history,
          StyleMode.values[i ~/ 14 % 3],
          state,
        );
        final s = result.signal;
        final encoded = [
          const [0, 2, 3, 4, 5][s.route.index],
          for (final g in s.picks) (int.parse(g.name) + 1) * 100 + g.weight,
        ];
        expect(encoded.join(' '), line, reason: 'proposal $i');
        if (i % 11 == 8) continue;
        state = result.randomState;
        s.shown = i * 2 + 1;
        if (i % 7 == 0) {
          s.rate(StyleVote.like, i * 2 + 2);
        } else if (i % 17 == 2) {
          s.rate(StyleVote.down, i * 2 + 2);
        }
        history.add(s);
      }
    },
  );
  test('identity, lane separation, cold expansion and backfilled likes', () {
    expect(StyleBlock.parse('1.2::artist:A_B::, Ａ   b、, artist:c', true), [
      'A_B',
      'c',
    ]);
    final a = group(0, 1, true);
    final s = StylePlanner.propose([a], [], StyleMode.auto, 4).signal
      ..shown = 1
      ..rate(StyleVote.like, 3);
    final blocks = [a, group(0, 13, true), group(0, 5, false)];
    for (var j = 0; j < 32; j++) {
      final next = StylePlanner.propose(blocks, [s], StyleMode.focus, j);
      final artists = next.signal.picks.where((g) => g.artists);
      expect(artists.length, inInclusiveRange(3, 6));
      expect(artists.map((g) => g.key).toSet(), hasLength(artists.length));
      expect(next.signal.picks.where((g) => g.familiar).single.key, 'true/0');
    }
    s.rate(StyleVote.like, 4);
    expect(s.vote, StyleVote.pass);
    s.rate(StyleVote.down, 5);
    s.rate(StyleVote.like, 6);
    s.rate(StyleVote.like, 7);
    expect(s.vote, StyleVote.down);
  });
}
