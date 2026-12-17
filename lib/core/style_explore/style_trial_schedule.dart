part of 'style_planner.dart';

class _Candidate {
  _Candidate(this.change);
  final _Change change;
  int seen = 0, hits = 0, misses = 0, last = -1000, lastWin = -1000;
  double logOdds = 0;
  int rank = 0;
  bool get tentative => hits >= 2 && hits * 2 >= seen;
  bool retired = false, promoted = false;
  double rate(double p) => (hits + 4 * p) / (seen + 4);
}

/// One shared budget. A trial uses the current click in place of a regular
/// suggestion. Only accepted displays can contribute to either channel.
class _TrialSchedule {
  _TrialSchedule(_Pool pool, int seed)
    : deck = _Deck(pool, _Rng(seed)),
      rng = _Rng(seed ^ 0x517236aa);
  final _Deck deck;
  final _Rng rng;
  bool explore = false;
  final book = <String, _Candidate>{};
  final outcomes = <int>[];
  int last = -1000, run = 0, lastNew = -1000, promotions = 0;
  int ordinary = 0, ordinaryYes = 0, nominated = 0, lastHit = -1000;
  int idleTrials = 0;
  int sideCount = 0, sideHits = 0;
  // Smooth ordinary rate. Recent losses can reopen search after a shift.
  double get center => .65 * base + .35 * (ordinaryYes + 1) / (ordinary + 5);
  double get base =>
      (outcomes.fold(0, (a, b) => a + b) + 1) / (outcomes.length + 5);
  void normal(bool hit) {
    outcomes.add(hit ? 1 : 0);
    if (outcomes.length > 32) outcomes.removeAt(0);
    if (hit) {
      ordinaryYes++;
      lastHit = ordinary;
    }
    ordinary++;
    run = 0;
  }

  final subs = <_Candidate>{};
  _Subsets? model;
  _Candidate maybeReduce(_Candidate best, int steps) {
    final c = best.change;
    if (c.words.length >= 2 && c.all.isEmpty && best.hits >= 3) {
      final prev = model;
      if (prev == null ||
          prev.root.retired ||
          steps - prev.root.lastWin > 30 && !subs.contains(best)) {
        model = _Subsets(best);
        subs.clear();
      }
    }
    if (model != null && (best == model!.root || subs.contains(best))) {
      final m = model!;
      final keep = m.query(rng, steps);
      if (keep != null) {
        final item = m.reduce(keep);
        final rec = book.putIfAbsent(item.key, () => _Candidate(item));
        subs.add(rec);
        return rec;
      }
    }

    return best;
  }

  _Recipe anchor(_Memory memory, _Candidate item) {
    final wins = memory.archive;
    if (wins.isEmpty) return memory.recent.last;
    final span = min(wins.length, 5);
    return wins[wins.length - 1 - item.seen % span];
  }

  _Candidate? choose(int t, _Weights weights) {
    if (ordinary < (explore ? 3 : 9)) return null;
    final p = center;
    final drought = ordinary - lastHit - 1;
    if (!explore) {
      // A quiet stretch is less persuasive when the ordinary channel has a
      // solid history. Let a recent prespecified change keep its follow-ups.
      final established =
          ordinaryYes >= 3 && (ordinaryYes + 1) / (ordinary + 5) >= .17;
      final length = lastHit < 0 ? ordinary : drought;

      if (established && length < 17 && promotions == 0) return null;
      if (ordinaryYes > 0 && p >= .135 && length < 12 && promotions == 0) {
        return null;
      }
    }
    if (explore && sideCount >= 3) {
      final s = (sideHits + 1) / (sideCount + 4);
      final weak = s < p * .78;
      if (p >= .40 && weak && t - last < 25) return null;
      if (p >= .18 && weak && t - last < 12) return null;
      if (idleTrials >= 6 && t - last < 9) return null;
    }
    if (!explore && p >= .30 && drought < 14) return null;

    if (!explore && p >= .16 && drought < 12) return null;
    if (!explore &&
        ordinary >= 14 &&
        ordinaryYes >= 3 &&
        p >= .145 &&
        drought < 9) {
      return null;
    }
    int gap = explore
        ? 3
        : p < .145
        ? 4
        : p < .18
        ? 8
        : 20;
    if (!explore && idleTrials >= 5) gap = max(gap, idleTrials >= 9 ? 12 : 7);
    final canStart = t - lastNew >= gap && t - last >= 2;
    if (run < 3) {
      _Candidate? best;
      double score = 0;
      for (final item in book.values) {
        if (item.retired || item.hits == 0 || t - item.lastWin > 30) continue;
        if (item.change.words.isNotEmpty &&
            weights.block(_wordTarget(item.change), item.change.weight, t)) {
          continue;
        }

        if (!item.tentative &&
            !item.promoted &&
            t - item.last < (explore ? 2 : 3)) {
          continue;
        }
        if (item.misses > 0 && t - item.last < 3) continue;
        final q = item.rate(p);
        if (item.seen >= 4 && q <= p + .08) continue;
        final favored =
            subs.contains(item) && item.tentative && item.misses == 0;
        final bonus = favored
            ? .31 * (1 - item.change.words.length / item.change.all.length)
            : 0;
        final rank = q + bonus + (item.promoted ? .10 : 0);
        if (rank > score) {
          best = item;
          score = rank;
        }
      }
      if (best != null && (!canStart || t - lastNew < max(10, 2 * gap))) {
        return maybeReduce(best, t);
      }
    }
    if (!canStart) return null;
    lastNew = t;
    final c = deck.next();
    return book.putIfAbsent(c.key, () => _Candidate(c));
  }

  void observe(_Candidate current, bool like, int t) {
    if (explore) {
      sideCount++;
      if (like) sideHits++;
    }
    idleTrials = like ? 0 : idleTrials + 1;
    if (subs.contains(current)) model!.update(current.change, like, center);
    if (current.hits > 0) {
      // Measure evidence only after the first like nominated this candidate.
      final past =
          (ordinaryYes + sideHits + 2 - (like ? 1 : 0)) /
          (ordinary + sideCount + 7);
      final p = explore
          ? max(.26, max(center, past) + .04).clamp(.26, .80)
          : max(.20, center).clamp(.20, .80);
      final q = max(.66, p + .12);
      current.logOdds += like ? log(q / p) : log((1 - q) / (1 - p));
    }
    last = t;
    run++;
    current.seen++;
    current.last = t;
    if (like) {
      current.hits++;
      current.misses = 0;
      current.lastWin = t;
      current.retired = false;
      if (current.rank == 0) current.rank = ++nominated;

      final clear =
          current.logOdds >= log(20 * current.rank * (current.rank + 1));
      if (!current.promoted && clear) {
        current.promoted = true;
        promotions++;
      }
    } else {
      current.misses++;
      if (current.misses >= ((current.promoted || current.tentative) ? 3 : 2)) {
        current.retired = true;
      }
    }
  }
}
