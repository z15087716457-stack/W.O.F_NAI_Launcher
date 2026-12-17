part of 'style_planner.dart';

// Small online experiment for deciding *which subset to test*, not proof
// that any word is causal. One model per original combination, no transfer.
// Hypotheses include a whole bundle, hidden singletons, dyads, triads,
// and the possibility that the same words work at neutral strength.
class _Subsets {
  _Subsets(this.root) : ids = root.change.words {
    final n = ids.length;
    full = (1 << n) - 1;
    masks.addAll([0, full]);
    mass.addAll([.12, .18]);
    for (int size = 1; size <= min(3, n - 1); size++) {
      final group = <int>[];
      for (int v = 1; v < full; v++) {
        if (pop(v) == size) group.add(v);
      }
      for (final v in group) {
        masks.add(v);
        mass.add([.0, .27, .31, .12][size] / group.length);
      }
    }
    normalize();
  }
  final _Candidate root;
  final List<int> ids;
  late final int full;
  int samples = 0, lastTry = 0;
  final masks = <int>[];
  final mass = <double>[];
  int pop(int x) {
    int n = 0;
    while (x > 0) {
      n++;
      x &= x - 1;
    }
    return n;
  }

  void normalize() {
    final total = mass.fold(0.0, (a, b) => a + b);
    for (int j = 0; j < mass.length; j++) {
      mass[j] /= total;
    }
  }

  int bits(_Change c) {
    int m = 0;
    for (int i = 0; i < ids.length; i++) {
      if (c.words.contains(ids[i])) m |= 1 << i;
    }
    return m;
  }

  void update(_Change c, bool yes, double floor) {
    final bit = bits(c);
    if (bit == full) return;
    samples++;
    for (int j = 0; j < mass.length; j++) {
      final needed = masks[j];
      final p = needed & bit == needed ? .62 : floor.clamp(.14, .36);
      mass[j] *= yes ? p : 1 - p;
    }
    normalize();
  }

  int? query(_Rng rng, int now) {
    if (now - lastTry < 3 || samples >= 16) return null;
    final n = ids.length;
    int first = 0;
    for (int i = 1; i < mass.length; i++) {
      if (mass[i] > mass[first]) first = i;
    }
    if (mass[1] > .74) return null;
    lastTry = now;
    if (mass[first] > .62 && masks[first] != full) return masks[first];
    final options = <int>{};
    if (n <= 6) {
      for (int m = 0; m < full; m++) {
        options.add(m);
      }
    } else {
      options.addAll([0, masks[first]]);
      for (int j = 0; j < 26; j++) {
        int m = rng.index(full);
        if (j % 2 == 0) m = full ^ (m & rng.index(full));
        if (m != full) options.add(m);
      }
    }
    double best = -1;
    int? choice;
    for (int m in options) {
      if (m == full) continue;
      var prob = 0.0;
      for (int k = 0; k < mass.length; k++) {
        final need = masks[k];
        if (need & m == need) prob += mass[k];
      }
      // Prefer informative tests with some chance of pleasure.
      final score =
          1 -
          3 * (prob - .62) * (prob - .62) -
          .018 * pop(m) / n +
          .0001 * rng.u();
      if (score > best) {
        best = score;
        choice = m;
      }
    }
    return choice;
  }

  _Change reduce(int m) => _Change(
    [
      for (int j = 0; j < ids.length; j++)
        if (m & (1 << j) != 0) ids[j],
    ],
    root.change.weight,
    all: ids,
    count: root.change.count,
  );
}
