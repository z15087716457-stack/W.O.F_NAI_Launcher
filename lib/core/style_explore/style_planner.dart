import 'dart:math';

import '../utils/nai_weight_syntax.dart';
import '../utils/pill_roll_engine.dart';

part 'style_memory.dart';
part 'style_sampling.dart';
part 'style_feedback.dart';
part 'style_subsets.dart';
part 'style_trial_deck.dart';
part 'style_trial_schedule.dart';
part 'style_trials.dart';
part 'style_weights.dart';

enum StyleMode { auto, explore, focus }

enum StyleVote { pass, like, down }

enum StyleRoute { local, fresh, recall, revisit, echo }

class StyleBlock {
  StyleBlock(
    this.id,
    this.title,
    this.artists,
    this.names, {
    this.level = 2,
    this.preview,
  });
  final String id, title;
  final bool artists;
  final List<String> names;
  final String? preview;
  int level;

  static final _weight = RegExp(
    r'^[-+]?(?:\d+(?:\.\d*)?|\.\d+)::(.*)::$',
    dotAll: true,
  );
  static final _artist = RegExp(r'^artist\s*[:：]\s*', caseSensitive: false);
  static final _space = RegExp(r'[\s_]+');
  static final _edge = RegExp(r'^[\s,，;；、]+|[\s,，;；、]+$');
  static String key(String name) => String.fromCharCodes(
    name.runes.map((c) => c >= 0xff01 && c <= 0xff5e ? c - 0xfee0 : c),
  ).toLowerCase().replaceAll(_space, ' ').replaceAll(_edge, '');

  static List<String> parse(String content, bool artists) {
    final unique = <String, String>{};
    void add(String atom) {
      var name = atom.replaceAll(_edge, '');
      final inner = _weight.firstMatch(name)?.group(1);
      if (inner != null) {
        for (final piece in PillRollEngine.splitTopLevelAtoms(inner)) {
          add(piece);
        }
        return;
      }
      if (artists) name = name.replaceFirst(_artist, '').trim();
      final k = key(name);
      if (k.isNotEmpty) unique.putIfAbsent(k, () => name);
    }

    for (final part in PillRollEngine.splitTopLevelAtoms(
      content.replaceAll(RegExp(r'[\r\n]+'), ','),
    )) {
      add(part);
    }
    return unique.values.toList();
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'artists': artists,
    'names': names,
    'level': level,
    'preview': preview,
  };
  factory StyleBlock.fromJson(Map<String, dynamic> j) => StyleBlock(
    j['id'] as String,
    j['title'] as String,
    j['artists'] as bool,
    List<String>.from(j['names'] as List),
    level: j['level'] as int,
    preview: j['preview'] as String?,
  );
}

class StylePick {
  StylePick(this.name, this.artists, this.weight, {this.familiar = false});
  final String name;
  final bool artists, familiar;
  final int weight;
  late final String key = '$artists/${StyleBlock.key(name)}';
  String get label => (weight / 10).toStringAsFixed(1);
  String get token {
    final text = artists ? 'artist:$name' : name;
    return weight == 10 ? text : NaiWeightSyntax.wrap(label, text);
  }

  List<Object> toJson() => [name, artists, weight, familiar];
  factory StylePick.fromJson(List<dynamic> j) => StylePick(
    j[0] as String,
    j[1] as bool,
    j[2] as int,
    familiar: j[3] as bool,
  );
}

/// The clock belongs to the library. Backfilled likes affect learning order,
/// while the original display order determines the recall interval.
class StyleSignal {
  StyleSignal(
    this.picks,
    this.mode,
    this.route, {
    this.shown = 0,
    this.liked = 0,
    this.vote = StyleVote.pass,
    this.previous = StyleVote.pass,
  });
  final List<StylePick> picks;
  final StyleMode mode;
  final StyleRoute route;
  _TrialMark? _trial;
  bool get isTrial => _trial?.applied ?? false;

  /// Keep jointly weighted words together without moving the neutral
  /// controls in a subset trial. Old recipes preserve their original tokens.
  String tokens(bool artists) {
    final row = picks.where((p) => p.artists == artists);
    final targets = _trial?.words;
    if (artists || targets == null || targets.length < 2) {
      return row.map((p) => p.token).join(', ');
    }
    final words = row.toList();
    final result = <String>[];
    for (var i = 0; i < words.length;) {
      final first = words[i];
      var end = i + 1;
      if (first.weight != 10 && targets.contains(i)) {
        while (end < words.length &&
            targets.contains(end) &&
            words[end].weight == first.weight) {
          end++;
        }
      }
      if (end == i + 1) {
        result.add(first.token);
      } else {
        final group = words.getRange(i, end).map((w) => w.name).join(', ');
        result.add(NaiWeightSyntax.wrap(first.label, group));
      }
      i = end;
    }
    return result.join(', ');
  }

  int shown, liked;
  StyleVote vote, previous;
  int get order => vote == StyleVote.like ? liked : shown;
  void rate(StyleVote value, int tick) {
    if (value == vote) {
      vote = vote == StyleVote.like ? previous : StyleVote.pass;
    } else {
      if (value == StyleVote.like) previous = vote;
      vote = value;
    }
    liked = vote == StyleVote.like ? tick : 0;
  }

  Map<String, dynamic> toJson() => {
    'picks': picks.map((v) => v.toJson()).toList(),
    'mode': mode.name,
    'route': route.name,
    'shown': shown,
    'liked': liked,
    'vote': vote.name,
    'previous': previous.name,
    if (_trial != null) 'trial': _trial!.toJson(),
  };
  factory StyleSignal.fromJson(Map<String, dynamic> j) =>
      StyleSignal(
          [for (final p in j['picks'] as List) StylePick.fromJson(p as List)],
          StyleMode.values.byName(j['mode'] as String),
          StyleRoute.values.byName(j['route'] as String),
          shown: j['shown'] as int,
          liked: j['liked'] as int,
          vote: StyleVote.values.byName(j['vote'] as String),
          previous: StyleVote.values.byName(j['previous'] as String),
        )
        .._trial = j['trial'] == null
            ? null
            : _TrialMark.fromJson(j['trial'] as Map<String, dynamic>);
}

typedef StyleProposal = ({StyleSignal signal, int randomState});

/// Pure proposal. Persist the returned cursor and signal together only after
/// receiving a real image. A cancelled proposal consumes no entropy or vote.
abstract final class StylePlanner {
  /// Keep the ordinary cursor independent of the library's trial stream.
  static int initialState(int seed) => _Rng.mix(seed ^ 0x3a3314a);

  static StyleProposal propose(
    List<StyleBlock> blocks,
    List<StyleSignal> history,
    StyleMode mode,
    int randomState, {
    int? librarySeed,
  }) {
    final pool = _Pool(blocks);
    final memory = _PreferenceMemory(pool);
    final trials = librarySeed == null ? null : _Trials(pool, librarySeed);
    final replay = <(StyleSignal, _Recipe, int)>[];
    final liked = <String>{};
    var ordinary = 0;
    for (final signal in history) {
      if (signal.vote == StyleVote.like) {
        liked.addAll(signal.picks.map((g) => g.key));
      }
      if (!signal.picks.every((g) => pool.index.containsKey(g.key))) continue;
      final recipe = _Recipe();
      for (final g in signal.picks) {
        recipe.rows[g.artists ? 0 : 1].add((pool.index[g.key]!, g.weight));
      }
      if (recipe.rows.first.isEmpty || recipe.count != recipe.ids.length) {
        throw const FormatException('Invalid style record');
      }
      // Backfilling a like changes its learning order, never the number
      // of images displayed since a rejection.
      replay.add((signal, recipe, replay.length));
      if (!signal.isTrial) {
        ordinary++;
        if (signal.route == StyleRoute.revisit) memory.lastRecall = ordinary;
      }
    }
    replay.sort((a, b) => a.$1.order.compareTo(b.$1.order));
    for (final (t, (signal, a, displayed)) in replay.indexed) {
      final mark = signal._trial;
      trials?.prepare(signal.mode, t);
      // Only replay the trial stream for actual attempts. Ratings always
      // refer to the saved recipe, never to a counterfactual draw.
      if (trials != null && mark != null && memory.recent.isNotEmpty) {
        trials.draw(memory, t);
      }
      if (mark != null && mark.applied) {
        trials?.observe(a, mark, signal.vote, t, displayed);
      } else {
        memory.observe(a, signal);
        trials?.schedule.normal(signal.vote == StyleVote.like);
      }
    }
    final rng = _Rng(randomState);
    trials?.prepare(mode, replay.length);
    final (probe, mark) = mode == StyleMode.focus || trials == null
        ? (null, null)
        : trials.draw(memory, replay.length);
    final (a, route) = probe == null
        ? _Sampler(pool, memory, rng, mode).next()
        : (probe, StyleRoute.local);
    final picks = <StylePick>[];
    for (final (l, row) in a.rows.indexed) {
      for (final (id, w) in row) {
        final g = pool.labels[id];
        picks.add(
          StylePick(g.name, l == 0, w, familiar: liked.contains(g.key)),
        );
      }
    }
    final signal = StyleSignal(picks, mode, route).._trial = mark;
    return (signal: signal, randomState: rng.state);
  }
}

// SplitMix64, matching the reference simulation on the Dart VM.
class _Rng {
  _Rng(this.state);
  int state;
  static int mix(int x) {
    x = (x ^ (x >>> 30)) * 0xbf58476d1ce4e5b9;
    x = (x ^ (x >>> 27)) * 0x94d049bb133111eb;
    return x ^ (x >>> 31);
  }

  int bits() => mix(state += 0x9e3779b97f4a7c15);
  double u() => (bits() >>> 11) / 9007199254740992;
  bool coin(double p) => u() < p;
  int index(int n) {
    final x = bits();
    return (((x >>> 32) * n) + (((x & 0xffffffff) * n) >>> 32)) >>> 32;
  }
}

typedef _Gene = (int, int);

class _Recipe {
  _Recipe() : rows = [[], []];
  _Recipe.copy(_Recipe a)
    : rows = [
        for (final row in a.rows) [...row],
      ];
  final List<List<_Gene>> rows;
  Iterable<_Gene> get genes => rows.expand((r) => r);
  int get count => rows.first.length + rows.last.length;
  Set<int> get ids => genes.map((g) => g.$1).toSet();
  bool has(int x) => genes.any((g) => g.$1 == x);
  int get signature => genes.fold(0, (v, g) => v ^ _Rng.mix(g.$1 + 1));
  double sim(_Recipe b) =>
      2 * genes.where((g) => b.has(g.$1)).length / (count + b.count);
  bool same(_Recipe b) {
    for (var l = 0; l < 2; l++) {
      if (rows[l].length != b.rows[l].length) return false;
      for (final (i, g) in rows[l].indexed) {
        if (g != b.rows[l][i]) return false;
      }
    }
    return true;
  }
}

class _Table {
  _Table(this.ids, [Map<int, double>? weights]) {
    for (final id in ids) {
      total += weights?[id] ?? 1;
      sums.add(total);
    }
  }
  final List<int> ids;
  final sums = <double>[];
  double total = 0;
  int? draw(_Rng r, List<_Gene> row) {
    if (ids.isEmpty) return null;
    bool free(int x) => !row.any((g) => g.$1 == x);
    for (var trial = 0; trial < 12; trial++) {
      final u = r.u() * total;
      var lo = 0, hi = ids.length - 1;
      while (lo < hi) {
        final mid = (lo + hi) >>> 1;
        if (sums[mid] <= u) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      if (free(ids[lo])) return ids[lo];
    }
    return reservoir(r, free);
  }

  int? reservoir(_Rng r, bool Function(int) allowed) {
    var mass = 0.0, old = 0.0;
    int? pick;
    for (final (i, x) in ids.indexed) {
      final w = sums[i] - old;
      old = sums[i];
      if (!allowed(x)) continue;
      mass += w;
      if (r.u() * mass < w) pick = x;
    }
    return pick;
  }
}

/// Each lane has one union, with the highest tilt for a duplicate. Shared
/// block membership provides neighbourhoods, never mandatory quotas.
class _Pool {
  _Pool(List<StyleBlock> blocks) {
    final weights = <int, double>{};
    final covered = [<String>{}, <String>{}];
    for (final b in blocks) {
      final l = b.artists ? 0 : 1;
      final group = <int>{};
      for (final name in b.names) {
        final g = StylePick(name, b.artists, 10);
        final id = index.putIfAbsent(g.key, () {
          labels.add(g);
          members.add([]);
          return labels.length - 1;
        });
        weights[id] = max(
          weights[id] ?? 0.0,
          pow(1.5, (b.level - 2) / 2).toDouble(),
        );
        group.add(id);
      }
      final sorted = group.toList()..sort();
      if (sorted.isEmpty || !covered[l].add(sorted.join(','))) continue;
      for (final x in sorted) {
        members[x].add(groups[l].length);
      }
      groups[l].add(sorted);
    }
    for (var l = 0; l < 2; l++) {
      final ids = groups[l].expand((g) => g).toSet().toList()..sort();
      if (l == 0 && ids.isEmpty) throw StateError('No artists');
      raw.add(_Table(ids, weights));
      flat.add(_Table(ids));
      tilted.add(ids.any((x) => weights[x] != weights[ids.first]));
      final map = <String, int?>{};
      for (final x in ids) {
        bias[x] = log(weights[x]!);
        final key = members[x].join(',');
        final slot = map.putIfAbsent(key, () {
          final near = members[x].expand((j) => groups[l][j]).toSet().toList()
            ..sort();
          if (near.length == ids.length || near.length < 2) return null;
          neighbors[l].add(_Table(near));
          return neighbors[l].length - 1;
        });
        if (slot != null) cohort[x] = slot;
      }
    }
  }
  final labels = <StylePick>[];
  final index = <String, int>{};
  final members = <List<int>>[];
  final groups = <List<List<int>>>[[], []];
  final raw = <_Table>[], flat = <_Table>[];
  final bias = <int, double>{};
  final tilted = <bool>[];
  final neighbors = <List<_Table>>[[], []];
  final cohort = <int, int>{};
  int floor(int l) => l == 0 ? min(3, flat[0].ids.length) : 0;
  int ceiling(int l) => min(l == 0 ? 6 : 4, flat[l].ids.length);

  int? context(List<_Gene> row) {
    int? best;
    var high = 0;
    for (final (x, _) in row) {
      final k = cohort[x];
      if (k == null) continue;
      final n = row.where((g) => cohort[g.$1] == k).length;
      if (n > high) {
        best = x;
        high = n;
      }
    }
    return best;
  }

  (int?, int?) key(_Recipe a) =>
      (cohort[context(a.rows[0])], cohort[context(a.rows[1])]);
  double coherence(_Recipe a) {
    var total = 0.0;
    for (final row in a.rows) {
      var pairs = 0;
      for (final (i, g) in row.indexed) {
        final k = cohort[g.$1];
        if (k != null) {
          pairs += row.take(i).where((q) => cohort[q.$1] == k).length;
        }
      }
      total += pairs * 2 / max(1, row.length * (row.length - 1));
    }
    return total;
  }
}
