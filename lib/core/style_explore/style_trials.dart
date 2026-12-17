part of 'style_planner.dart';

String _exactId(_Recipe a) =>
    a.rows.map((row) => row.map((g) => '${g.$1}@${g.$2}').join(',')).join('|');

/// Positions refer to the immutable displayed recipe, never to a mutable
/// block index. An empty marker means a veto consumed a draw, but the result
/// actually shown was an ordinary suggestion.
class _TrialMark {
  const _TrialMark({
    this.artist = -1,
    this.words = const [],
    this.all = 0,
    this.count = 0,
    this.origin = 0,
    this.fresh = false,
    this.subset = false,
  });
  final int artist, all, count, origin;
  final List<int> words;
  final bool fresh, subset;
  bool get applied => artist >= 0 || words.isNotEmpty || all > 0 || count > 0;
  Map<String, dynamic> toJson() => {
    if (artist >= 0) 'artist': artist,
    if (words.isNotEmpty) 'words': words,
    if (all > 0) 'all': all,
    if (count > 0) 'count': count,
    if (origin > 0) 'origin': origin,
    if (fresh) 'fresh': true,
    if (subset) 'subset': true,
  };
  factory _TrialMark.fromJson(Map<String, dynamic> j) => _TrialMark(
    artist: (j['artist'] as int?) ?? -1,
    words: List<int>.from(j['words'] as List? ?? const []),
    all: (j['all'] as int?) ?? 0,
    count: (j['count'] as int?) ?? 0,
    origin: (j['origin'] as int?) ?? 0,
    fresh: j['fresh'] == true,
    subset: j['subset'] == true,
  );
}

/// Trial state is scoped to a single library and rebuilt from its signals.
/// Trial randomness is independent of ordinary recipe sampling.
class _Trials {
  _Trials(this.pool, int seed)
    : schedule = _TrialSchedule(pool, _Rng.mix(seed ^ 0x39bd9401)),
      shape = _Rng(_Rng.mix(seed ^ 0x624ee15)),
      weights = _Weights(seed);
  final _Pool pool;
  final _TrialSchedule schedule;
  final _Rng shape;
  final _Weights weights;
  final artists = <_Candidate, (_Recipe, _Target)>{};
  final fullUntil = <String, int>{};
  final countUntil = <int, int>{};

  int lastShift = -1000, expiry = -1;
  _Change? pending;
  final usedArtist = <int, int>{};
  final coverage = <int, Map<int, int>>{};
  int buddyTime = -1000, wideTime = -1000;

  _Change planWords(_Change c, int t) {
    final n = pool.flat.last.ids.length;
    var d = weights.initialWord();
    if (weights.repeated(d, t)) {
      d = shape.coin(.5) ? (shape.coin(.5) ? 30 : 60) : weights.logDraw(13, 68);
    }
    final zones = d < 8
        ? 0
        : d < 40
        ? 1
        : d < 78
        ? 2
        : d <= 126
        ? 3
        : 4;
    final seen = coverage.putIfAbsent(zones, () => {});
    List<int> ids = c.words;
    if (n > 6 && c.count == 0) {
      final highChance =
          (d >= 78 && d <= 126) || d >= 168 || (d <= 7 && seen.isEmpty);
      final cost = weights.downs
          .where((v) => t - v.$1 < 35 && v.$2.split(',').length > 6)
          .length;
      final grow =
          cost < 2 &&
          (highChance || shape.coin(.45)) &&
          (c.words.length > 2 || highChance && seen.isEmpty);
      final want = c.words.length <= 2 && !grow ? 2 : min(n, grow ? 12 : 6);
      final sets = _shuffle(
        List.generate(pool.groups.last.length, (j) => j),
        shape,
      );
      int freq(List<int> x) => x.fold<int>(0, (s, id) => s + (seen[id] ?? 0));
      sets.sort(
        (a, b) =>
            freq(pool.groups.last[a]).compareTo(freq(pool.groups.last[b])),
      );
      final selected = <int>{};
      for (final j in sets) {
        final candidates = _shuffle(pool.groups.last[j], shape)
          ..sort((x, y) => (seen[x] ?? 0).compareTo(seen[y] ?? 0));
        for (final x in candidates) {
          selected.add(x);
          if (selected.length >= want) break;
        }
        if (selected.length >= want) break;
      }
      ids = selected.toList()..sort();
    }
    // Return once to a well-received word set at a distant strength; preserve both local maxima.
    if (t - wideTime > 23 && !weights.repeated(d, t)) {
      final matches = schedule.book.values
          .where(
            (v) =>
                v.hits >= 3 &&
                v.change.words.isNotEmpty &&
                t - v.lastWin <= 24 &&
                ((v.change.weight <= 7 && d >= 65) ||
                    (v.change.weight >= 65 && d <= 7)),
          )
          .toList();
      if (matches.isNotEmpty) {
        final pick = matches[shape.index(matches.length)].change;
        if (!weights.block(_wordTarget(pick), d, t)) {
          ids = pick.words;
          wideTime = t;
        }
      }
    }
    for (final x in ids) {
      seen.update(x, (v) => v + 1, ifAbsent: () => 1);
    }
    return _Change(ids, d, count: c.count);
  }

  void prepare(StyleMode mode, int t) {
    schedule.explore = mode == StyleMode.explore;
    if (mode == StyleMode.auto &&
        schedule.center < .14 &&
        weights.downs.where((x) => t - x.$1 < 32).length < 2 &&
        schedule.promotions == 0) {
      schedule.idleTrials = min(schedule.idleTrials, 6);
    }
  }

  _Candidate _candidate(_Change c, _Target? target, {bool subset = false}) {
    final key = target == null || subset
        ? c.key
        : 'new/${target.key}/${target.team}/${c.key}';
    return schedule.book.putIfAbsent(key, () => _Candidate(c));
  }

  // An artist trial changes one member, keeping the rest of its anchor
  // fixed. Occasionally compare an established preference in another team.
  _Candidate _newCandidate(_Change raw, _Memory m, int t) {
    var c = raw;
    if (raw.count > 0 &&
        raw.words.isEmpty &&
        (pool.flat.first.ids.length < 8 ||
            pool.flat.last.ids.isNotEmpty && raw.count == 2)) {
      c = _Change([], 0, lead: 10);
    }
    if (c.lead > 0) {
      var anchor = m.archive.isNotEmpty && shape.coin(.62)
          ? m.archive[m.archive.length -
                1 -
                shape.index(min(4, m.archive.length))]
          : m.recent.last;
      final group = anchor.rows[0];
      var id = group[shape.coin(.58) ? 0 : shape.index(group.length)].$1;
      if (shape.coin(.72)) {
        for (final (x, _) in group) {
          if ((usedArtist[x] ?? 0) < (usedArtist[id] ?? 0)) id = x;
        }
      }
      usedArtist.update(id, (x) => x + 1, ifAbsent: () => 1);

      int? alternative;
      if (t - buddyTime > 18) {
        final roots = artists.keys
            .where((z) => z.hits >= 2 && t - z.lastWin <= 28)
            .toList();
        if (roots.isNotEmpty) {
          final prev = roots[shape.index(roots.length)];
          final data = artists[prev]!;
          final matches = m.recent
              .where(
                (a) =>
                    a.has(data.$2.id) &&
                    _artistTarget(a, data.$2.id).team != data.$2.team,
              )
              .toList();
          if (matches.isNotEmpty) {
            anchor = matches[shape.index(matches.length)];
            id = data.$2.id;
            alternative = prev.change.lead > 12
                ? weights.logDraw(2, 7)
                : weights.logDraw(14, 30);
            buddyTime = t;
          }
        }
      }

      final target = _artistTarget(anchor, id);
      c = _atWeight(
        c,
        alternative ?? weights.drawArtist(target, t, schedule.center),
      );
      final record = _candidate(c, target);
      artists[record] = (anchor, target);
      return record;
    }
    if (c.words.isNotEmpty) {
      if (pending != null && t <= expiry) {
        c = pending!;
        pending = null;
      } else {
        c = planWords(c, t);
      }
      return _candidate(c, _wordTarget(c));
    }
    return _candidate(c, null);
  }

  (_Recipe?, _TrialMark?) draw(_Memory m, int t) {
    final prev = schedule.lastNew;
    var r = schedule.choose(t, weights);
    if (r == null) return (null, null);
    final fresh = schedule.lastNew != prev;
    if (fresh) r = _newCandidate(r.change, m, t);
    final seed = r.change;
    final artist = artists[r];
    final target =
        artist?.$2 ?? (seed.words.isNotEmpty ? _wordTarget(seed) : null);
    final original = _dose(seed);
    final d = target != null && r.hits > 0
        ? weights.refine(target, original, t, schedule.center)
        : original;
    if (target != null && weights.block(target, d, t) ||
        target == null && seed.count > 0 && t < (countUntil[seed.count] ?? 0)) {
      return (null, const _TrialMark());
    }
    final _Recipe a;
    var position = -1;
    if (artist != null) {
      a = _Recipe.copy(artist.$1);
      position = a.rows.first.indexWhere((g) => g.$1 == artist.$2.id);
      a.rows.first[position] = (artist.$2.id, d);
    } else {
      final c = d == original ? seed : _atWeight(seed, d);
      a = c.apply(schedule.anchor(m, r), pool, schedule.rng);
    }
    if (t < (fullUntil[_exactId(a)] ?? 0)) return (null, const _TrialMark());
    return (
      a,
      _TrialMark(
        fresh: fresh,
        // A refinement of a subset has its own scheduling record even
        // though the unchanged, neutral members still appear in the image.
        subset: seed.all.isNotEmpty && schedule.book[seed.key] == r,
        artist: position,
        count: seed.count,
        origin: original,
        all: seed.all.length,
        words: [
          for (final x in seed.words) a.rows.last.indexWhere((g) => g.$1 == x),
        ],
      ),
    );
  }

  // Recover the *displayed* target even when a historical vote or a block
  // edit would make today's planner choose something entirely different.
  void observe(
    _Recipe recipe,
    _TrialMark mark,
    StyleVote vote,
    int t,
    int displayed,
  ) {
    final tags = recipe.rows.last;
    final artist = mark.artist < 0 ? null : recipe.rows.first[mark.artist];
    final c = _Change(
      [for (final i in mark.words) tags[i].$1],
      artist == null ? mark.origin : 0,
      count: mark.count,
      lead: artist == null ? 0 : mark.origin,
      all: [for (final g in tags.skip(tags.length - mark.all)) g.$1],
    );
    final ax = artist != null
        ? _artistTarget(recipe, artist.$1)
        : c.words.isNotEmpty
        ? _wordTarget(c)
        : null;
    final actual =
        artist?.$2 ?? (mark.words.isEmpty ? 0 : tags[mark.words.first].$2);
    final r = _candidate(c, ax, subset: mark.subset);
    if (artist != null) artists[r] = (recipe, ax!);
    if (mark.fresh) schedule.lastNew = t;
    final yes = vote == StyleVote.like;
    if (vote == StyleVote.down) {
      fullUntil[_exactId(recipe)] = displayed + 41;
      if (ax == null && c.count > 0) countUntil[c.count] = displayed + 13;
      if (ax != null && !ax.artist && r.hits >= 2 && t - lastShift > 25) {
        // Try the previously strong group at a distant weight.
        final other = actual >= 70
            ? (actual >= 140 ? 100 : 200)
            : weights.initialWord();
        if (_distance(other, actual) > .40 && !weights.block(ax, other, t)) {
          pending = _Change(c.words, other);
          expiry = t + 30;
          lastShift = t;
        }
      }
    }
    if (ax != null) weights.add(ax, actual, vote, t, displayed);

    if (ax != null && !ax.artist && _dose(c) != actual) {
      // A failed adjustment must not demote the original strength.
      r.last = t;
      schedule.observe(_candidate(_atWeight(c, actual), ax), yes, t);
    } else {
      schedule.observe(r, yes, t);
    }
  }
}
