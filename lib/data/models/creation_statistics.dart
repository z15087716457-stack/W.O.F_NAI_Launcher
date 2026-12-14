import 'dart:convert';

import 'package:collection/collection.dart';

import 'text_studio/text_narrative_stage_parser.dart';
import 'text_studio/text_studio_models.dart';
import 'writing_studio/writing_studio_models.dart';

enum Creator {
  writer,
  archivist,
  host,
  designer,
  task;

  bool get game => this == host || this == designer || this == task;
}

String bookId(String project, String world) => '$project/$world';

typedef Manuscript = ({
  String id,
  String name,
  List<WritingChapterInfo> chapters,
  int continuationWords,
});

extension ManuscriptCount on Manuscript {
  int get words => continuationWords + chapters.map((ch) => ch.wordCount).sum;
}

typedef Adventure = ({String id, String name});
typedef Branch = ({DateTime at, String name, String parent, String story});

enum ActivityKind { writing, reply, action }

typedef Activity = ({DateTime at, String id, int words, ActivityKind kind});

extension ActivityCategory on Activity {
  bool get adventure => kind != ActivityKind.writing;
}

typedef GameTurn = ({
  String id,
  String project,
  String title,
  DateTime? at,
  String? branch,
});
typedef Usage = ({
  DateTime at,
  String id,
  Creator role,
  String model,
  int input,
  int output,
  int cache,
  int? latency,
});

class TokenTotals {
  TokenTotals(Iterable<Usage> events) {
    for (final e in events) {
      calls++;
      input += e.input;
      output += e.output;
      cache += e.cache;
      if (e.latency case final ms?) {
        elapsed += ms;
        timed++;
      }
    }
  }
  int calls = 0, input = 0, output = 0, cache = 0, elapsed = 0, timed = 0;
  int get total => input + output + cache;
  String get response =>
      timed == 0 ? '—' : '${(elapsed / timed / 1000).toStringAsFixed(1)} s';
}

class CreationStatistics {
  CreationStatistics({
    required this.books,
    required this.activity,
    required this.usage,
    required this.started,
    this.adventures = const [],
    this.forks = const [],
    this.missing = 0,
    this.owners = const {},
    this.undated = const {},
  });
  final List<Manuscript> books;
  final List<Adventure> adventures;
  final List<Branch> forks;
  final List<Activity> activity;
  final List<Usage> usage;
  final Map<String, DateTime> started;
  final int missing;
  final Map<String, String> owners;
  final Map<String, int> undated;

  // RP history is owned by its timeline, including paths parked by a restore.
  // The library supplies only official local actions, never a rehearsal.
  CreationStatistics withStories(
    List<TextStory> stories, {
    List<GameTurn> gameTurns = const [],
  }) {
    final writing = [...books];
    final names = <String, String>{};
    final owners = <String, String>{};
    final history = [...activity];
    final branches = <Branch>[];
    final undated = <String, int>{};
    for (final story in stories) {
      final narrative =
          story.engine == TextStoryEngine.officialNai &&
          story.mode == TextStoryMode.story;
      if (narrative) {
        final count = story.blocks
            .where((b) => !b.source.isOoc)
            .map(_length)
            .sum;
        if (count > 0) {
          writing.add((
            id: story.id,
            name: story.title,
            chapters: const <WritingChapterInfo>[],
            continuationWords: count,
          ));
        }
        continue;
      }
      final line = story.timeline;
      final id = line.origin?.work ?? story.id;
      names[id] = story.title;
      if (id != story.id) owners[story.id] = id;
      if (story.forkedAt case final at?) {
        branches.add((
          at: at.toLocal(),
          name: story.title,
          parent: story.forkedFromStoryId ?? '',
          story: id,
        ));
      }
      // Legacy forks contain independent copies of the same opening.
      final inherited = (story.forkedAtBlockIndex ?? -1) + 1;
      final edges = line.edges(story).values.skip(inherited);
      final used = <String>{};
      for (final edge in edges.sortedBy((e) => e.block.createdAt)) {
        final block = edge.block;
        final at = block.createdAt.toLocal();
        if (edge.parent != null && !used.add(edge.parent!)) {
          branches.add((
            at: at,
            name: line.routes[block.id] ?? story.title,
            parent: id,
            story: id,
          ));
        }
        if (line.isRuleTurn(block)) {
          history.add((id: id, at: at, words: 0, kind: ActivityKind.action));
        } else if (block.source == TextBlockSource.ai) {
          final n = _length(block);
          if (n > 0) {
            history.add((id: id, at: at, words: n, kind: ActivityKind.reply));
          }
        }
      }
    }
    for (final turn in gameTurns) {
      final id = turn.id, at = turn.at;
      owners[turn.project] = id;
      names[id] = turn.title;
      if (at == null) {
        undated[id] = (undated[id] ?? 0) + 1;
        continue;
      }
      history.add((id: id, at: at, words: 0, kind: ActivityKind.action));
      if (turn.branch case final name?) {
        branches.add((at: at, name: name, parent: id, story: id));
      }
    }
    return CreationStatistics(
      books: writing,
      adventures: [for (final e in names.entries) (id: e.key, name: e.value)],
      activity: history,
      usage: usage,
      started: started,
      owners: owners,
      undated: undated,
      forks: branches,
      missing: missing,
    );
  }

  static int _length(TextStoryBlock b) =>
      TextNarrativeStageParser.stripNarrativeStageMarkup(
        b.activeText,
      ).replaceAll(RegExp(r'\s+'), '').runes.length;

  List<int> years(DateTime today) => {
    today.year,
    for (final e in activity) e.at.year,
    for (final e in usage) e.at.year,
    for (final e in forks) e.at.year,
    for (final e in started.values) e.year,
  }.sorted((a, b) => b.compareTo(a));
}

class CreationDay {
  CreationDay(this.date);
  final DateTime date;
  final events = <Activity>[];
  final usage = <Usage>[];
  final branches = <Branch>[];
  int get words => events.where((e) => !e.adventure).map((e) => e.words).sum;
  int get turns => events.where((e) => e.adventure).length;
  int get actions => events.where((e) => e.kind == ActivityKind.action).length;
  int get replies => turns - actions;
  int value(bool adventure) => adventure ? turns : words;
}

enum CreationTab { overview, writing, adventure }

/// Existing manuscripts are a stock measurement. The calendar and exports use
/// only measured deltas, never a guess based on a file's modification time.
class CreationReport {
  CreationReport(
    this.source,
    this.year,
    this.tab, {
    this.id,
    required DateTime today,
  }) {
    final end = year == today.year
        ? DateTime(year, today.month, today.day)
        : DateTime(year, 12, 31);
    for (
      var date = DateTime(year);
      !date.isAfter(end);
      date = DateTime(year, date.month, date.day + 1)
    ) {
      days.add(CreationDay(date));
    }
    CreationDay? day(DateTime d) {
      if (d.year != year ||
          d.isAfter(
            DateTime(end.year, end.month, end.day, 23, 59, 59, 999, 999),
          )) {
        return null;
      }
      return days[DateTime.utc(
        year,
        d.month,
        d.day,
      ).difference(DateTime.utc(year)).inDays];
    }

    bool matches(String key, bool game) =>
        (id == null || id == key) &&
        (tab == CreationTab.overview || (tab == CreationTab.adventure) == game);
    for (final a in source.activity) {
      if (matches(a.id, a.adventure)) day(a.at)?.events.add(a);
    }
    for (final u in source.usage) {
      if (matches(source.owners[u.id] ?? u.id, u.role.game)) {
        day(u.at)?.usage.add(u);
      }
    }
    for (final b in source.forks) {
      if (tab != CreationTab.writing &&
          (id == null || b.parent == id || b.story == id)) {
        day(b.at)?.branches.add(b);
      }
    }
  }
  final CreationStatistics source;
  final int year;
  final CreationTab tab;
  final String? id;
  final days = <CreationDay>[];
  late final books = source.books
      .where((b) => id == null || b.id == id)
      .toList();
  late final games = source.adventures
      .where((g) => id == null || g.id == id)
      .toList();
  late final chapters = books.expand((b) => b.chapters).toList();
  late final chapterWords = chapters.map((c) => c.wordCount).sum;
  late final words = chapterWords + books.map((b) => b.continuationWords).sum;
  late final entries = days.expand((d) => d.events).toList();
  late final usage = days.expand((d) => d.usage).toList();
  late final turns = entries.where((e) => e.adventure).toList();
  late final actions = turns.where((e) => e.kind == ActivityKind.action).length;
  late final replies = turns.length - actions;
  late final replyWords = turns.map((e) => e.words).sum;
  late final undated = id == null
      ? source.undated.values.sum
      : source.undated[id] ?? 0;
  late final forks = days.expand((d) => d.branches).sortedBy((e) => e.at);
  late final active = days.where((d) => d.events.isNotEmpty).toList();
  late final started = source.started.entries
      .where((e) => id == null || e.key == id)
      .map((e) => e.value)
      .minOrNull;
  late final sessions = turns
      .groupListsBy((t) => (t.id, t.at.month, t.at.day, t.at.hour))
      .values
      .map((a) => a.first)
      .toList();
  late final hours = List.generate(
    24,
    (h) => [
      ...entries.where((e) => !e.adventure && e.at.hour == h),
      ...sessions.where((e) => e.at.hour == h),
    ],
  );
  bool measured(CreationDay d) =>
      started != null &&
      started!.isBefore(DateTime(year, d.date.month, d.date.day + 1));
  String csv() {
    final out = StringBuffer(
      '\ufeffdate,added_words,turns,adventure_words,branches,calls,input_tokens,output_tokens,cache_read_tokens,first_response_ms,rule_actions,model_replies\r\n',
    );
    for (final d in days) {
      final t = TokenTotals(d.usage);
      final row = [
        d.date.toIso8601String().substring(0, 10),
        measured(d) ? d.words : '',
        d.turns,
        d.events.where((e) => e.adventure).map((e) => e.words).sum,
        d.branches.length,
        if (t.calls > 0) ...[
          t.calls,
          t.input,
          t.output,
          t.cache,
        ] else ...[
          '',
          '',
          '',
          '',
        ],
        if (t.timed > 0) (t.elapsed / t.timed).round() else '',
        d.actions,
        d.replies,
      ].join(',');
      out.writeln('$row\r');
    }
    return out.toString();
  }

  List<int> get csvBytes => utf8.encode(csv());
}
