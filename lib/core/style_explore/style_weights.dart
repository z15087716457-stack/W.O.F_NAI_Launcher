part of 'style_planner.dart';

typedef _WeightEvent = ({int d, int t, StyleVote vote, String team});
typedef _Target = ({String key, String team, bool artist, int id});
String _members(Iterable<int> ids) => (ids.toList()..sort()).join(',');
_Target _wordTarget(_Change c) =>
    (key: 'w${_members(c.words)}', team: '', artist: false, id: -1);
_Target _artistTarget(_Recipe a, int id) => (
  key: 'a$id',
  team: _members(a.rows[0].map((v) => v.$1).where((x) => x != id)),
  artist: true,
  id: id,
);
int _dose(_Change c) => c.lead > 0 ? c.lead : c.weight;
_Change _atWeight(_Change c, int d) => _Change(
  c.words,
  c.lead > 0 ? 0 : d,
  count: c.count,
  lead: c.lead > 0 ? d : 0,
  all: c.all,
);
final _logs = List.generate(201, (i) => log(max(i, 1)));
double _distance(int a, int b) => (_logs[a] - _logs[b]).abs();
bool _near(int a, int b) => _distance(a, b) <= .16;
int _unit(double x, int hi) => x.round().clamp(1, hi);

class _Weights {
  final _Rng rng;
  _Weights(int seed) : rng = _Rng(_Rng.mix(seed ^ 0x4344ab33));
  final history = <String, List<_WeightEvent>>{};
  final rejected = <String, List<(int, int)>>{};
  final downs = <(int, String, int)>[];

  final card = <int>[], palette = <int>[];

  void add(_Target ax, int d, StyleVote v, int t, int displayed) {
    final list = history.putIfAbsent(ax.key, () => []);
    list.add((d: d, t: t, vote: v, team: ax.team));
    if (list.length > 96) list.removeAt(0);
    if (v == StyleVote.down) {
      final recent = rejected.putIfAbsent(ax.key, () => []);
      recent.removeWhere((e) => displayed - e.$1 > 12);
      recent.add((displayed, d));
    }
    if (!ax.artist) {
      if (v == StyleVote.down) downs.add((t, ax.key, d));
      if (v == StyleVote.like) {
        downs.removeWhere((x) => _near(d, x.$3) && x.$2 == ax.key);
      }
      downs.removeWhere((e) => t - e.$1 > 40);
    }
  }

  bool repeated(int d, int t) {
    if (downs.length < 2) return false;
    String? prev;
    for (final (at, key, num) in downs.reversed) {
      if (t - at > 38) break;
      if (!_near(d, num)) continue;
      if (prev != null && prev != key) return true;
      prev = key;
    }
    return false;
  }

  bool block(_Target ax, int d, int t) {
    final list = history[ax.key];
    if (list == null) return false;
    // Overlapping windows are not transitive. Two positive observations on the
    // other flank must never short-circuit a recent explicit negative.
    if (rejected[ax.key]?.any((e) => t - e.$1 <= 12 && _near(e.$2, d)) ??
        false) {
      return true;
    }
    // Compare skipped retries to the original win as well as the proposal.
    for (final win in list.reversed) {
      if (t - win.t > 12) break;
      if (win.vote != StyleVote.like || !_near(win.d, d)) continue;
      if (list.any(
            (x) => x.t > win.t && _near(x.d, win.d) && x.vote != StyleVote.like,
          ) &&
          !list.any(
            (x) =>
                x.t != win.t && x.vote == StyleVote.like && _near(x.d, win.d),
          )) {
        return true;
      }
      break;
    }
    int hit = 0, cut = 0;
    bool skipped = false;
    for (final e in list.reversed) {
      final age = t - e.t;
      if (age > 55) break;
      if (!_near(e.d, d)) continue;
      if (e.vote == StyleVote.down) {
        if (age <= 12 ||
            (++cut >= 2 &&
                list.last.t >= t - 36 &&
                hit == 0 &&
                list.any(
                  (u) =>
                      u.vote == StyleVote.down &&
                      _near(u.d, d) &&
                      t - u.t <= 36,
                ))) {
          return true;
        }
      }
      if (e.vote == StyleVote.like) {
        hit++;
        if (hit >= 2) return false;
        if (skipped && age <= 12) return true;
      } else if (hit == 0) {
        skipped = true;
      }
    }
    return false;
  }

  int logDraw(int lo, int hi) => _unit(
    exp(log(lo - .49) + rng.u() * (log(hi + .49) - log(lo - .49))),
    hi,
  ).clamp(lo, hi);
  int initialArtist() {
    // Conditional prior for an artist probe. Most normal displays already use 8..12.
    if (palette.isEmpty) {
      const bags = [0, 1, 1, 2, 2, 3, 3, 3, 3, 4];
      palette.addAll(_shuffle(bags, rng));
    }
    final b = palette.removeLast();
    return switch (b) {
      0 => 1 + rng.index(4),
      1 => 5 + rng.index(3),
      2 => 8 + rng.index(5),
      3 => 13 + rng.index(9),
      _ => 22 + min(rng.index(9), rng.index(9)),
    };
  }

  // Four log-spaced draws and four familiar starts per eight proposals.
  // Later attempts can land on any tenth, including between these starts.
  int initialWord() {
    if (card.isEmpty) {
      final near = rng.coin(.5);
      card.addAll(
        [
          ..._shuffle([0, 3, near ? 1 : 2, 5], rng),
          ..._shuffle([4, 6, near ? 2 : 1, 7], rng),
        ].reversed,
      );
    }
    final b = card.removeLast();

    return switch (b) {
      0 => logDraw(1, 6),
      1 => logDraw(7, 46),
      2 => rng.coin(.5) ? 30 : 60,
      3 || 6 => 100,
      4 => logDraw(47, 113),
      5 => 200,
      _ => logDraw(114, 200),
    };
  }

  // Each local maximum has its own evidence. No pooling of the positions of remote peaks.
  double score(_Target ax, int candidate, int t, double background) {
    final list = history[ax.key];
    if (list == null) return 0;
    double value = 0, total = 0;
    for (final e in list.reversed) {
      if (t - e.t > 180) break;
      final delta = _distance(e.d, candidate);
      if (delta > .72) continue;
      const scale = .27;
      final same = !ax.artist || ax.team == e.team;
      double mix = 1;
      if (!same) {
        final other = e.team.split(',').toSet();
        final here = ax.team.split(',').toSet();
        mix =
            .14 +
            .62 * other.intersection(here).length / other.union(here).length;
      }
      final w =
          exp(-.5 * delta * delta / (scale * scale)) *
          (.30 + .70 * exp((e.t - t) / 40)) *
          mix;
      value +=
          w *
          (e.vote == StyleVote.like
              ? 1 - background
              : e.vote == StyleVote.down
              ? -1.20
              : -max(.16, background));
      total += w;
    }
    return value / (2 + total);
  }

  int refine(_Target ax, int anchor, int t, double base) {
    final list = history[ax.key];
    if (list == null) return anchor;
    final good = list
        .where((e) => e.d == anchor && e.vote == StyleVote.like && t - e.t < 75)
        .length;
    final likes = list
        .where(
          (e) =>
              e.d != anchor &&
              _distance(e.d, anchor) < .42 &&
              e.vote == StyleVote.like &&
              t - e.t < 75,
        )
        .length;
    if (good == 1 && likes == 0) return anchor;
    if (likes == 0 &&
        good >= 2 &&
        list.last.d == anchor &&
        list.last.vote != StyleVote.like &&
        list.last.vote != StyleVote.down &&
        rng.coin(.25)) {
      final alt = _unit(
        anchor * exp((rng.coin(.5) ? 1 : -1) * (.09 + .13 * rng.u())),
        ax.artist ? 30 : 200,
      );
      if (!block(ax, alt, t)) return alt;
    }
    if (good >= 2 && likes == 0) {
      final tests = list
          .where(
            (e) =>
                e.d != anchor && _distance(e.d, anchor) < .42 && t - e.t < 50,
          )
          .length;
      if (tests >= 2 && rng.coin(.7)) return anchor;
    }
    if (good > 0 && rng.coin(likes == 0 ? .80 : .37)) return anchor;
    final near = list
        .where(
          (e) =>
              e.vote == StyleVote.like &&
              _distance(e.d, anchor) < .42 &&
              t - e.t <= 90,
        )
        .toList();
    if (near.isEmpty) return anchor;
    if (near.length == 1 && rng.coin(.72)) return anchor;
    final maxD = ax.artist ? 30 : 200;
    final span = max(.065, .32 / sqrt(near.length));
    int top = anchor;
    double best = double.negativeInfinity;
    for (final e in near.reversed.take(12)) {
      if (block(ax, e.d, t)) continue;
      final y = score(ax, e.d, t, base);
      if (y > best) {
        best = y;
        top = e.d;
      }
    }
    if (rng.coin(.30)) return top;
    final step = (.42 + .88 * rng.u()) * span * (rng.coin(.5) ? 1 : -1);
    final d = _unit(top * exp(step), maxD);
    if (_distance(d, anchor) > .43 || block(ax, d, t)) return top;
    if (d == top && top > 1 && top < maxD) return top + (step < 0 ? -1 : 1);
    return d;
  }

  int drawArtist(_Target ax, int t, double base) {
    final first = initialArtist();
    final list = history[ax.key];
    if (list == null || list.isEmpty) return first;
    if (rng.coin(.45)) {
      double best = .06;
      int? saved;
      for (final e in list.reversed.take(16)) {
        if (e.vote != StyleVote.like || block(ax, e.d, t)) continue;
        final val = score(ax, e.d, t, base);
        if (val > best) {
          best = val;
          saved = e.d;
        }
      }
      if (saved != null) return refine(ax, saved, t, base);
    }
    if (list.any(
      (e) => t - e.t < 33 && _near(e.d, first) && e.vote != StyleVote.like,
    )) {
      final test = initialArtist();
      if (!block(ax, test, t)) return test;
    }
    return first;
  }
}
