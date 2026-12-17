part of 'style_planner.dart';

class _Votes {
  int yes = 0, no = 0, lastNo = 0;
  void mark(bool good, int t) {
    if (good) {
      yes++;
    } else {
      no++;
      lastNo = t;
    }
  }

  int get n => yes + no;
  double rate(double prior) => (no + 2 * prior) / (n + 2);
  double outside(_Votes part, double prior) =>
      (no - part.no + 2 * prior) / (n - part.n + 2);
}

/// Extra evidence for a specific strength. Compare it only with explicit
/// ratings for the same member at other strengths, on distinct recipes.
class _DoseVotes {
  final votes = <(int, _Recipe, bool)>[];
  final risk = <_Gene, double>{};
  bool dirty = false;
  int negatives = 0;
  void record(_Recipe a, StyleVote vote, int t) {
    while (votes.isNotEmpty && t - votes.first.$1 >= 48) {
      if (!votes.removeAt(0).$3) negatives--;
      dirty = true;
    }
    if (vote == StyleVote.pass) return;
    // Only the latest explicit vote for the same member set counts.
    final exists = votes.indexWhere((v) => v.$2.signature == a.signature);
    if (exists != -1 && !votes.removeAt(exists).$3) negatives--;
    votes.add((t, a, vote == StyleVote.like));
    if (vote == StyleVote.down) negatives++;
    dirty = true;
  }

  double margin(_Votes c, double comparison, double prior, int t) {
    if (c.no < 2) return 0;
    final excess = c.rate(prior) - comparison - .09;
    final freshness = ((48 - (t - c.lastNo)) / 28).clamp(0.0, 1.0);
    return max(0.0, excess) * min(1.0, c.no / 3) * freshness;
  }

  double cost(_Recipe recipe, int t) {
    if (negatives < 2) return 0;
    if (dirty) {
      dirty = false;
      risk.clear();
      final totals = <int, _Votes>{};
      final doses = <_Gene, _Votes>{};
      final all = _Votes();
      for (final (at, a, hit) in votes) {
        all.mark(hit, at);
        for (final g in a.genes) {
          totals.putIfAbsent(g.$1, _Votes.new).mark(hit, at);
          doses.putIfAbsent(g, _Votes.new).mark(hit, at);
        }
      }
      final prior = (all.no + 1) / (all.n + 4);
      for (final MapEntry(key: g, value: c) in doses.entries) {
        final x = totals[g.$1]!;
        if (c.no < 2 || x.yes <= c.yes) continue;
        final v = margin(c, x.outside(c, prior), prior, t);
        if (v > 0) risk[g] = .86 * v;
      }
    }
    return min(.45, recipe.genes.fold(0.0, (s, g) => max(s, risk[g] ?? 0)));
  }
}

/// A long slump may relax the accumulated soft penalty for one ordinary
/// draw. The hard rejection window remains in force.
class _PreferenceMemory extends _Memory {
  _PreferenceMemory(super.pool);
  final votes = _DoseVotes();
  bool spent = false;
  bool get allowOnce {
    if (spent ||
        gap < 6 ||
        all.n < 24 ||
        rejects.length < 2 ||
        archive.length < 4) {
      return false;
    }
    final previous = (all.h + 2.5) / (all.n - gap + 10);
    return previous >= .25 &&
        gap * previous >= 2.25 &&
        all.n - rejects.last.$2 >= 5 &&
        fresh < base * .65;
  }

  @override
  void observe(_Recipe a, StyleSignal signal) {
    if (allowOnce) spent = true;
    if (signal.vote == StyleVote.like) spent = false;
    super.observe(a, signal);
    votes.record(a, signal.vote, all.n);
  }

  @override
  double penalty(_Recipe a) {
    final cost = super.penalty(a);
    if (cost >= 40 || rejects.length < 2) return cost;
    return (cost > 0 && allowOnce ? cost * .08 : cost) + votes.cost(a, all.n);
  }
}
