part of 'style_planner.dart';

typedef _Revival = ({int lane, int id, int? saved});

class _Sampler {
  _Sampler(this.p, this.m, this.r, this.mode);
  final _Pool p;
  final _Memory m;
  final _Rng r;
  final StyleMode mode;
  bool get explore => mode == StyleMode.explore;
  bool get focus => mode == StyleMode.focus && m.archive.isNotEmpty;

  int? draw(int l, List<_Gene> row, int? near, [double chance = 0.90]) {
    final k = p.cohort[near];
    if (m.all.n > 0 && k != null && r.coin(chance)) {
      final x = p.neighbors[l][k].draw(r, row);
      if (x != null) return x;
    }
    return p.flat[l].draw(r, row);
  }

  _Recipe compose() {
    final a = _Recipe();
    for (final (l, row) in a.rows.indexed) {
      var n = p.floor(l) + r.index(p.ceiling(l) - p.floor(l) + 1);
      if (l == 1 && n < 2 && p.ceiling(l) >= 2 && r.coin(0.7)) n = 2;
      for (var j = 0; j < n; j++) {
        final x = m.archive.isEmpty
            ? p.raw[l].draw(r, row)
            : draw(l, row, row.firstOrNull?.$1);
        if (x == null) break;
        final w = r.coin(l == 0 ? 0.25 : 0.78) ? 10 : 7 + r.index(7);
        row.add((x, w.clamp(8 + l, 12 - l)));
      }
    }
    return a;
  }

  _Recipe around(_Recipe root) {
    final a = _Recipe();
    for (final (l, row) in a.rows.indexed) {
      final near = p.context(root.rows[l]);
      for (final g in root.rows[l]) {
        row.add((draw(l, row, near, 0.98)!, g.$2));
      }
    }
    return a;
  }

  _Recipe? vary(_Recipe root, [_Revival? forced]) {
    final l = forced?.lane ?? (p.ceiling(1) > 0 && r.coin(0.37) ? 1 : 0);
    final a = _Recipe.copy(root);
    final row = a.rows[l];
    final u = r.u();
    if (forced == null && u < 0.09 && row.length > p.floor(l)) {
      row.removeAt(r.index(row.length));
      return a;
    }
    if (row.length < p.ceiling(l) &&
        (row.isEmpty || forced == null && u < 0.18)) {
      row.add((forced?.id ?? draw(l, row, row.firstOrNull?.$1)!, 10));
      return a;
    }
    if (row.isEmpty) return null;
    final i = r.index(row.length);
    final (x, w) = row[i];
    if (forced == null && u < 0.30) {
      final sign = r.coin(0.5) ? 1 : -1;
      row[i] = (
        x,
        w + sign >= 8 + l && w + sign <= 12 - l ? w + sign : w - sign,
      );
    } else if (forced != null) {
      if (a.has(forced.id)) return null;
      row[i] = (forced.id, w);
    } else {
      final seed = r.coin(0.62) ? row[r.index(row.length)].$1 : x;
      final id = draw(l, row, seed);
      if (id == null) return null;
      row[i] = (id, w);
    }
    return a;
  }

  int pickMemory(bool far) {
    var best = m.archive.length - 1, high = double.negativeInfinity;
    for (var i = 0; i < 10; i++) {
      final j = i.isEven
          ? m.clusters[r.index(m.clusters.length)].latest
          : r.index(m.archive.length);
      final a = m.archive[j];
      final near = m.close(a, 5);
      final z = far
          ? 0.14 * m.rank.score(a) -
                1.3 * near -
                0.45 * m.archive.last.sim(a) +
                r.u() * 0.5
          : m.rank.score(a) * 0.61 +
                0.7 * m.quality(a) -
                0.3 * near +
                r.u() * 0.38;
      if (z > high) {
        high = z;
        best = j;
      }
    }
    return best;
  }

  _Revival? rescue() {
    var oldest = 23;
    _Revival? best;
    for (var i = 0; i < 24; i++) {
      final l = p.ceiling(1) > 0 && r.coin(0.3) ? 1 : 0;
      final ids = p.flat[l].ids;
      final x = ids[r.index(ids.length)];
      final evidence = m.items[x];
      final opposed = (m.opposed[x] ?? 0) > 0;
      if (evidence == null || evidence.h == 0 && !opposed) continue;
      final age = m.all.n - evidence.last;
      if (age > oldest) {
        oldest = age;
        best = (lane: l, id: x, saved: opposed ? null : m.saved[x]);
      }
    }
    return best;
  }

  (_Recipe, StyleRoute) next() {
    final n = m.archive.length, t = m.all.n;
    final marker =
        (n == 0 ? null : m.aligned[p.key(m.archive.last)]) ?? _Evidence();
    final reliable = marker.h >= 4 && marker.rate(m.base, 3) > 0.54;
    final doubt = t > 72 && m.fresh < 0.5 && marker.rate(m.base, 4) < 0.4;
    final echo =
        n > 0 &&
        m.gap == 0 &&
        (!explore || m.lastMode == mode && m.lastRoute != StyleRoute.echo);
    final slow = max((m.gap - 2) / 5, (m.base - m.fresh) * 2).clamp(0.0, 1.0);
    final old =
        n > 0 &&
            !echo &&
            !focus &&
            t >= 32 &&
            t - m.lastRecall >= (explore ? 10 : 28) &&
            r.coin(explore ? 0.50 : 0.16)
        ? rescue()
        : null;
    final safe = reliable && slow < 0.5 && m.gap <= 3 ? 0.013 : 1.0;
    final StyleRoute kind;
    if (n == 0) {
      kind = StyleRoute.fresh;
    } else if (echo) {
      kind = StyleRoute.echo;
    } else if (focus) {
      kind = StyleRoute.local;
    } else if (old != null) {
      kind = StyleRoute.revisit;
    } else if (explore && m.lastMode != mode ||
        r.coin(explore ? 0.59 : safe * (0.045 + 0.30 * slow))) {
      kind = StyleRoute.fresh;
    } else if (r.coin(explore ? 0.65 : safe * (0.14 + 0.62 * slow))) {
      kind = StyleRoute.recall;
    } else {
      kind = StyleRoute.local;
    }

    final last = max(0, n - 1);
    final lock = focus ? m.focus ?? last : null;
    final protect = mode == StyleMode.auto && m.lastMode == StyleMode.focus;
    final int pick;
    if (echo) {
      pick = last;
    } else if (old?.saved != null) {
      pick = old!.saved!;
    } else if (kind == StyleRoute.recall) {
      pick = pickMemory(true);
    } else if (lock != null) {
      pick = lock;
    } else if (kind == StyleRoute.fresh ||
        m.gap <= 1 ||
        protect ||
        reliable && m.gap <= 2 ||
        r.coin(0.4)) {
      pick = last;
    } else {
      pick = pickMemory(false);
    }

    bool fits(_Recipe a) =>
        (!echo || a.sim(m.archive.last) >= 0.60) &&
        (lock == null || a.sim(m.archive[lock]) >= 0.60);
    final trials = n == 0
        ? 1
        : explore
        ? 8
        : 12;
    final recast =
        !doubt &&
        kind == StyleRoute.local &&
        !focus &&
        m.gap > 0 &&
        r.coin(reliable ? 0.85 : 0.50);
    final bonus = doubt
        ? 0.0
        : explore
        ? 0.42
        : p.neighbors[0].length > 4
        ? 1.95
        : 0.55;
    var high = double.negativeInfinity;
    _Recipe? best;
    for (var k = 0; k < trials; k++) {
      _Recipe? a;
      if (kind == StyleRoute.fresh) {
        a = compose();
      } else if (recast && k < 9) {
        a = around(m.archive[pick]);
      } else {
        final i =
            focus &&
                !echo &&
                m.archive.last.sim(m.archive[pick]) >= 0.60 &&
                r.coin(0.45)
            ? last
            : pick;
        final forced = old?.saved == null ? old : null;
        a = vary(m.archive[i], forced);
        if (forced == null &&
            k >= 3 &&
            r.coin(focus || echo ? 0.23 : 0.62) &&
            a != null) {
          a = vary(a);
        }
      }
      if (a == null || !fits(a) || old != null && !a.has(old.id)) continue;
      final cost = m.penalty(a);
      if (cost >= 40) continue;
      final diversity = explore
          ? 1.5
          : focus
          ? 0.42
          : 1.15;
      final unseen =
          a.genes.fold(
            0.0,
            (s, g) => s + 1 / sqrt(1 + (m.items[g.$1]?.n ?? 0)),
          ) /
          a.count;
      final jitter = -log(-log(max(1e-10, r.u())));
      var prior = 0.0;
      final cue = m.aligned[p.key(a)];
      if (cue != null) {
        if (bonus > 0 && mode == StyleMode.auto && n > 0) {
          prior = 1.75 * (cue.rate(m.base, 5) - m.base);
        }
        if (explore && kind == StyleRoute.fresh) {
          prior -= 1.2 / (1 + (t - cue.last) / 10) + 0.10 * log(1 + cue.n);
        }
      }
      final score =
          prior +
          (m.rank.score(a) + 0.78 * m.quality(a)) * (explore ? 0.55 : 1.0) +
          bonus * p.coherence(a) +
          diversity * (0.45 * unseen - 1.85 * max(0.0, m.close(a, 8) - 0.72)) +
          0.14 * jitter -
          cost -
          (m.repeats(a) ? 8 : 0);
      if (score > high) {
        high = score;
        best = a;
      }
    }
    var route = kind;
    if (best == null) {
      route = StyleRoute.local;
      if (n > 0) {
        for (var j = 0; j < 18; j++) {
          final a = vary(m.archive.last);
          if (a != null && m.penalty(a) < 40 && fits(a)) {
            best = a;
            break;
          }
        }
        if (best == null &&
            m.penalty(m.archive.last) < 40 &&
            fits(m.archive.last)) {
          best = _Recipe.copy(m.archive.last);
        }
      }
      for (var j = 0; j < 16 && best == null; j++) {
        final a = compose();
        if (m.penalty(a) < 40) best = a;
      }
    }
    final a = best ?? compose();
    if (n > 0 &&
        route != StyleRoute.revisit &&
        (p.tilted[0] || p.tilted[1] && a.rows.last.isNotEmpty)) {
      tilt(a, fits);
    }
    // Expanding a one-artist library must never attribute its old likes to
    // the fillers. Complete the new proposal only after ranking it.
    final row = a.rows.first;
    final count = row.length;
    if (count < p.floor(0)) {
      for (var i = 0; i < 16; i++) {
        row.length = count;
        while (row.length < p.floor(0)) {
          row.add((p.raw[0].draw(r, row)!, 10));
        }
        if (m.penalty(a) < 40) break;
      }
    }
    if (n == 0 &&
        explore &&
        m.recent.isNotEmpty &&
        m.recent.last.same(a) &&
        replaceRepeat(a)) {
      route = StyleRoute.local;
    }
    if (n == 0 &&
        count >= 3 &&
        p.groups.first.length >= 2 &&
        mode != StyleMode.focus &&
        (t + 1) % (explore ? 3 : 8) == 0) {
      companions(a);
    }
    return (a, route);
  }

  void tilt(_Recipe a, bool Function(_Recipe) fits) {
    final aux = _Rng(r.state ^ 0x55329ae5f373 ^ m.all.n);
    final l =
        a.rows.last.isNotEmpty &&
            p.tilted[1] &&
            (!p.tilted[0] || aux.coin(0.50))
        ? 1
        : 0;
    final row = a.rows[l], i = aux.index(a.rows[l].length);
    final old = row[i];
    final x = p.flat[l].draw(aux, row);
    if (x == null) return;
    final gap = p.bias[x]! - p.bias[old.$1]!;
    final factor = focus
        ? 0.28
        : explore
        ? 1.0
        : 0.55;
    if (gap > 1e-9 && aux.coin(factor * (1 - exp(-gap)))) {
      row[i] = (x, old.$2);
      if (!fits(a) || m.penalty(a) > 0 || m.repeats(a)) row[i] = old;
    }
  }

  bool replaceRepeat(_Recipe a) {
    final positions = [
      for (final (l, row) in a.rows.indexed)
        for (var i = 0; i < row.length; i++) (l, i),
    ];
    for (var j = positions.length - 1; j > 0; j--) {
      final i = r.index(j + 1), old = positions[i];
      positions[i] = positions[j];
      positions[j] = old;
    }
    for (final (l, i) in positions) {
      final row = a.rows[l], old = a.rows[l][i];
      final x = p.raw[l].reservoir(r, (id) {
        if (a.has(id)) return false;
        row[i] = (id, old.$2);
        final legal = m.penalty(a) == 0;
        row[i] = old;
        return legal;
      });
      if (x != null) {
        row[i] = (x, old.$2);
        return true;
      }
    }
    return false;
  }

  void companions(_Recipe a) {
    final row = a.rows.first;
    final key = p.members[row.first.$1];
    final picks = <int>[];
    final aux = _Rng(_Rng.mix(r.state ^ 0xc40f0192b5 ^ (m.all.n + 1)));
    var seen = 0;
    for (final x in p.groups[0][key.first]) {
      final list = p.members[x];
      if (list.length != key.length ||
          !list.every(key.contains) ||
          x == row.first.$1 ||
          row.skip(3).any((g) => g.$1 == x)) {
        continue;
      }
      seen++;
      if (seen <= 2) {
        picks.add(x);
      } else {
        final j = aux.index(seen);
        if (j < 2) picks[j] = x;
      }
    }
    if (seen < 2) return;
    if (aux.coin(0.5)) picks.insert(0, picks.removeLast());
    final alt = _Recipe.copy(a);
    for (final (i, x) in picks.indexed) {
      alt.rows.first[i + 1] = (x, row[i + 1].$2);
    }
    if (m.penalty(alt) == 0 && !m.repeats(alt)) a.rows.first = alt.rows.first;
  }
}
