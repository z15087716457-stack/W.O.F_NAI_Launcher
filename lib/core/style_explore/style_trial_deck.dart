part of 'style_planner.dart';

List<int> _shuffle(Iterable<int> items, _Rng r) {
  final a = items.toList();
  for (var i = a.length - 1; i > 0; i--) {
    final j = r.index(i + 1), x = a[i];
    a[i] = a[j];
    a[j] = x;
  }
  return a;
}

class _Change {
  _Change(
    this.words,
    this.weight, {
    this.count = 0,
    this.lead = 0,
    this.all = const [],
  });
  final List<int> words, all;
  final int weight, count, lead;
  String get key => '$count/$lead/$weight/${words.join(",")}/${all.join(",")}';
  _Recipe apply(_Recipe from, _Pool pool, _Rng r) {
    final a = _Recipe.copy(from);
    final arts = a.rows[0], tags = a.rows[1];
    if (count > 0) {
      final target = min(count, pool.flat.first.ids.length);
      if (arts.length > target) arts.length = target;
      while (arts.length < target) {
        arts.add((pool.raw.first.draw(r, arts)!, 10));
      }
    }
    if (words.isNotEmpty || all.isNotEmpty) {
      final members = all.isEmpty ? words : all;
      tags.removeWhere((g) => members.contains(g.$1));
      tags.addAll(members.map((x) => (x, words.contains(x) ? weight : 10)));
    }
    return a;
  }
}

// Cover the available pool before repeating the same strength. Large or
// overlapping blocks are sampled in slices. There are no mandatory block quotas.
class _Deck {
  _Deck(this.pool, this.r);
  List<List<int>> get groups => pool.groups.last;
  final _Pool pool;
  final _Rng r;
  final bins = <int, List<List<int>>>{};
  final schedule = <int>[];
  final counts = <int>[];
  int turn = 0;
  int nextCount() {
    if (counts.isEmpty) counts.addAll(_shuffle([2, 10, 18], r));
    return counts.removeLast();
  }

  List<int> slice(int weight, int size) {
    final bin = bins.putIfAbsent(weight * 100 + size, () => []);
    if (bin.isEmpty) {
      final sources = groups;
      for (final j in _shuffle(List.generate(sources.length, (i) => i), r)) {
        final ids = _shuffle(sources[j], r);
        for (int i = 0; i < ids.length; i += size) {
          bin.add(ids.sublist(i, min(ids.length, i + size))..sort());
        }
      }
    }
    return bin.removeLast();
  }

  _Change next() {
    if (pool.flat.last.ids.isEmpty) {
      if (turn++ % 4 == 2) return _Change([], 0, lead: r.coin(.5) ? 18 : 6);
      return _Change([], 0, count: nextCount());
    }
    if (schedule.isEmpty) {
      // The codes select a shape and a slice of the pool. The weight
      // learner supplies the actual multiplier after choosing the members.
      final a = _shuffle([0, 10, 20, 10, 2, 0, 4, 8], r);
      final b = _shuffle([0, 10, 20, 6, 3, 1, 4, 7, 2, 9], r);
      schedule.addAll([...a, ...b].reversed);
    }
    final code = schedule.removeLast();
    if (code == 9) return _Change([], 0, count: 24);
    if (code == 0) return _Change([], 0, count: nextCount());
    if (code == 1) return _Change([], 0, lead: r.coin(.7) ? 18 : 6);
    if (code == 4 || code == 8) {
      final n = code == 4 ? 12 : 9;
      final candidates = <int>{};
      for (final l in _shuffle(List.generate(groups.length, (i) => i), r)) {
        candidates.addAll(_shuffle(groups[l], r).take(n ~/ 3));
        if (candidates.length >= n) break;
      }
      if (candidates.length < n) {
        candidates.addAll(_shuffle(pool.flat.last.ids, r));
      }
      return _Change(
        candidates.take(n).toList()..sort(),
        code == 8 ? 200 : 100,
      );
    }
    if (code == 7) return _Change(slice(100, 6), 100, count: 10);
    final size = code == 2 ? 2 : 6;
    final weight = code == 2 ? 100 : code * 10;
    return _Change(slice(weight, size), weight);
  }
}
