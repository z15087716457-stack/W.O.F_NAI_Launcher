part of 'style_planner.dart';

class _Evidence {
  int n = 0, h = 0, last = 0;
  void see(bool hit, int t) {
    n++;
    if (hit) h++;
    last = t;
  }

  double rate(double p, double k) => (h + k * p) / (n + k);
}

class _Cluster {
  _Cluster(this.first, this.start) : latest = first, end = start;
  final int first, start;
  int latest, end, distinct = 1;
  bool confirmed = false;
  int get priority => end + 15 * min<int>(8, distinct) + (confirmed ? 48 : 0);
}

/// Online logistic preference model. Identity, first position, deviations
/// from unit weight and both lane sizes share a normalized gradient step.
class _Ranker {
  final coef = <int, double>{};
  void visit(_Recipe a, void Function(int, double) emit) {
    for (final (l, row) in a.rows.indexed) {
      emit(50 + l * 12 + row.length, 0.42);
      if (row.isEmpty) continue;
      final s = 1 / sqrt(row.length);
      var sum = 0;
      for (final (i, (x, w)) in row.indexed) {
        sum += w;
        final start = 3000 + 5 * x;
        emit(start, 0.96 * s);
        if (i == 0) emit(start + 1, 0.41);
        final dw = (w - 10) / 3;
        emit(start + 2, dw * 0.53 * s);
        emit(start + 3, dw.abs() * 0.3 * s);
      }
      final avg = sum / row.length - 10;
      emit(10 + l, avg * 0.27);
      emit(12 + l, avg.abs() * 0.21);
      emit(14 + l, (row.first.$2 - 10) * 0.088);
    }
    emit(350 + a.rows.first.length * 12 + a.rows.last.length, 0.35);
  }

  double score(_Recipe a) {
    var score = 0.0;
    visit(a, (i, x) => score += x * (coef[i] ?? 0));
    return score;
  }

  void learn(_Recipe a, double base, bool hit) {
    var norm = 1.0, logit = log(base / (1 - base));
    visit(a, (i, x) {
      logit += x * (coef[i] ?? 0);
      norm += x * x;
    });
    final step = 2.4 * ((hit ? 1 : 0) - 1 / (1 + exp(-logit))) / norm;
    visit(a, (i, x) => coef[i] = ((coef[i] ?? 0) + step * x).clamp(-3.0, 3.0));
  }
}

class _Memory {
  _Memory(this.pool);
  final _Pool pool;
  final all = _Evidence();
  final sources = [_Evidence(), _Evidence()];
  final forms = <(int, int), _Evidence>{}, weights = <_Gene, _Evidence>{};
  final items = <int, _Evidence>{}, first = <int, _Evidence>{};
  final aligned = <(int?, int?), _Evidence>{};
  final rank = _Ranker();
  final archive = <_Recipe>[], recent = <_Recipe>[];
  final clusters = <_Cluster>[];
  final opposed = <int, int>{}, saved = <int, int>{};
  final patterns = <(int, int), int>{};
  final rejects = <(_Recipe, int)>[];
  int gap = 0, lastRecall = 0;
  int? focus;
  double fresh = 0.25;
  StyleMode lastMode = StyleMode.auto;
  StyleRoute lastRoute = StyleRoute.local;
  double get base => all.rate(0.25, 10);

  void remember(_Recipe a) {
    final id = archive.length, t = all.n;
    _Cluster? slot;
    var high = 0.0;
    for (final c in clusters) {
      final sim = a.sim(archive[c.first]);
      if (sim >= 0.56 && sim > high) {
        slot = c;
        high = sim;
      }
    }
    if (slot == null) {
      if (clusters.length >= 24) {
        final weakest = clusters.reduce(
          (a, b) => a.priority <= b.priority ? a : b,
        );
        final j = clusters.indexOf(weakest);
        clusters[j] = clusters.last;
        clusters.removeLast();
      }
      clusters.add(_Cluster(id, t));
    } else {
      if (a.signature != archive[slot.first].signature &&
          a.signature != archive[slot.latest].signature) {
        slot.distinct++;
      }
      if (slot.distinct >= 2 && t - slot.start >= 4) slot.confirmed = true;
      slot.latest = id;
      slot.end = t;
    }
    archive.add(a);
    for (final g in a.genes) {
      saved[g.$1] = id;
    }
  }

  void observe(_Recipe a, StyleSignal signal) {
    final hit = signal.vote == StyleVote.like;
    final t = all.n + 1;
    if (signal.mode == StyleMode.focus && archive.isNotEmpty) {
      focus ??= archive.length - 1;
    }
    rank.learn(a, base, hit);
    final key = pool.key(a);
    if (key.$1 != null && pool.coherence(a) > 0.72) {
      aligned.putIfAbsent(key, _Evidence.new).see(hit, t);
    }
    all.see(hit, t);
    gap = hit ? 0 : gap + 1;
    fresh = 0.87 * fresh + (hit ? 0.13 : 0);
    forms
        .putIfAbsent((a.rows.first.length, a.rows.last.length), _Evidence.new)
        .see(hit, t);
    for (final (l, row) in a.rows.indexed) {
      if (row.isNotEmpty) sources[l].see(hit, t);
      for (final (i, g) in row.indexed) {
        final x = g.$1;
        items.putIfAbsent(x, _Evidence.new).see(hit, t);
        if (i == 0) first.putIfAbsent(x, _Evidence.new).see(hit, t);
        weights.putIfAbsent(g, _Evidence.new).see(hit, t);
        if (hit) opposed[x] = max(0, (opposed[x] ?? 0) - 1);
      }
    }
    final down = signal.vote == StyleVote.down;
    if ((down && !rejects.any((d) => d.$1.signature == a.signature)) || hit) {
      for (final (i, (x, _)) in a.genes.indexed) {
        if (down) opposed[x] = (opposed[x] ?? 0) + 1;
        if (hit && patterns.isEmpty) break;
        for (final (y, _) in a.genes.skip(i + 1)) {
          final pair = (min(x, y), max(x, y));
          if (down || patterns.containsKey(pair)) {
            patterns[pair] = max(0, (patterns[pair] ?? 0) + (down ? 1 : -1));
          }
        }
      }
    }
    if (down) {
      rejects.add((a, t));
      if (rejects.length > 48) rejects.removeAt(0);
    } else if (hit) {
      rejects.removeWhere((d) => d.$1.signature == a.signature);
      remember(a);
    }
    recent.add(a);
    if (recent.length > 12) recent.removeAt(0);
    if (signal.mode != StyleMode.focus) {
      focus = null;
    } else if (hit) {
      focus ??= archive.length - 1;
    }
    lastMode = signal.mode;
    lastRoute = signal.route;
  }

  double quality(_Recipe a) {
    final p = base;
    var score = 0.0;
    for (final (l, row) in a.rows.indexed) {
      var z = 0.0;
      for (final (j, g) in row.indexed) {
        final m = items[g.$1]?.rate(p, 10) ?? p;
        final lead = j == 0 ? (first[g.$1]?.rate(m, 12) ?? m) - m : 0.0;
        final weight = (weights[g]?.rate(m, 15) ?? m) - m;
        z +=
            m -
            p +
            0.52 * lead +
            0.45 * weight +
            0.12 * (sources[l].rate(p, 14) - p);
      }
      score += z / sqrt(max(1, row.length));
    }
    return score +
        0.33 *
            ((forms[(a.rows.first.length, a.rows.last.length)]?.rate(p, 14) ??
                    p) -
                p);
  }

  double penalty(_Recipe a) {
    if (rejects.isEmpty) return 0;
    var loss = 0.0;
    for (final (b, t) in rejects.reversed) {
      final age = all.n - t;
      if (age < 40 && a.signature == b.signature) return 50;
      if (age < 4 && a.sim(b) > 0.82) loss += 0.7;
    }
    for (final (i, (x, _)) in a.genes.indexed) {
      final count = opposed[x] ?? 0;
      if (count > 2) {
        loss += 0.006 * sqrt(count - 2) / (1 + (items[x]?.h ?? 0) * 0.1);
      }
      for (final (y, _) in a.genes.skip(i + 1)) {
        final n = patterns[(min(x, y), max(x, y))] ?? 0;
        if (n >= 3 && n * 3 >= max(count, opposed[y] ?? 0) * 2) {
          loss += 0.74 * sqrt(n - 2);
        }
      }
    }
    return loss;
  }

  double close(_Recipe a, int limit) =>
      recent.reversed.take(limit).map(a.sim).fold(0.0, max);
  bool repeats(_Recipe a) => recent.any(a.same);
}
