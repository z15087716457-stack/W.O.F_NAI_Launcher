part of 'writing_studio_service.dart';

/// Append only numeric observations, never the manuscript or a Pi message.
class CreationHistory {
  CreationHistory(Directory root)
    : _file = File(p.join(root.path, 'metrics', 'creation.jsonl'));
  final File _file;
  final _lock = Lock();
  final _last = <String, int>{};
  final _started = <String, DateTime>{};
  final _activity = <Activity>[];
  final _usage = <Usage>[];
  bool _loaded = false;

  void _accept(Map<String, dynamic> row) {
    final at = DateTime.parse(row['at']).toLocal();
    final id = row['id'] as String;
    if (row['words'] case final int total) {
      final prev = _last[id];
      _started.putIfAbsent(id, () => at);
      if (prev != null && total > prev) {
        _activity.add((
          at: at,
          id: id,
          kind: ActivityKind.writing,
          words: total - prev,
        ));
      }
      _last[id] = total;
    } else {
      _usage.add((
        at: at,
        id: id,
        role: Creator.values.byName(row['role']),
        model: row['model'] as String,
        input: row['input'] as int,
        output: row['output'] as int,
        cache: row['cache'] as int,
        latency: row['ms'] as int?,
      ));
    }
  }

  Future<void> _load() async {
    if (_loaded) return;
    if (await _file.exists()) {
      for (final line in await _file.readAsLines()) {
        if (line.isEmpty) continue;
        try {
          _accept(jsonDecode(line));
        } on FormatException {
          // A partial last line from an interrupted append is not a measurement.
        }
      }
    }
    _loaded = true;
  }

  Future<void> _append(String id, Map<String, dynamic> data) =>
      _lock.synchronized(() async {
        try {
          await _load();
          if (data['words'] != null && _last[id] == data['words']) return;
          final row = {
            'at': DateTime.now().toUtc().toIso8601String(),
            'id': id,
            ...data,
          };
          await _file.parent.create(recursive: true);
          await _file.writeAsString(
            '${jsonEncode(row)}\n',
            mode: FileMode.append,
          );
          _accept(row);
        } on FileSystemException {
          // A read-only data directory must not interrupt a writing session.
        }
      });

  Future<void> observe(String id, int total) => _append(id, {'words': total});

  void Function(Map<String, dynamic>) meter(Creator role, String id) {
    Stopwatch? clock;
    int? ms;
    return (envelope) {
      if (envelope['type'] != 'event') return;
      final event = envelope['event'];
      final message = event['message'];
      if (message is! Map || message['role'] != 'assistant') return;
      switch (event['type']) {
        case 'message_start':
          clock = Stopwatch()..start();
          ms = null;
        case 'message_update':
          if (event['assistantMessageEvent']?['type'] == 'text_delta') {
            ms ??= clock?.elapsedMilliseconds;
          }
        case 'message_end':
          if (message['usage'] case {
            'input': final int input,
            'output': final int output,
          }) {
            final cache = message['usage']['cacheRead'] as int? ?? 0;
            if (input + output + cache > 0) {
              unawaited(
                _append(id, {
                  'model': message['model'] ?? '—',
                  'role': role.name,
                  'input': input,
                  'output': output,
                  'cache': cache,
                  'ms': ms,
                }),
              );
            }
          }
          clock = null;
          ms = null;
      }
    };
  }

  Future<CreationStatistics> snapshot(List<Manuscript> books, int missing) =>
      _lock.synchronized(() async {
        await _load();
        return CreationStatistics(
          books: books,
          activity: [..._activity],
          usage: [..._usage],
          started: {..._started},
          missing: missing,
        );
      });
}

extension CreationScan on WritingStudioService {
  Future<CreationStatistics> loadCreationStatistics() async {
    final books = <Manuscript>[];
    var missing = 0;
    for (final project in (await loadRegistry()).projects) {
      if (!await Directory(project.rootPath).exists()) {
        missing++;
        continue;
      }
      final layout = await _bookLayout(project);
      final paths = WritingStudioService.collectIndexPaths(
        layout.savedTree ?? const [],
      );
      for (final world in layout.worlds) {
        final rel = await _resolveIndexRelativePath(
          project,
          world,
          freeIndexPaths: paths,
        );
        final index = await _scanIndex(project, rel);
        final chapters = await _scanChapters(
          project,
          world == layout.rootBook ? '正文' : '正文/$world',
          indexedNums: index.indexedNums,
          povByChapNum: index.povByChapNum,
        );
        final id = bookId(project.id, world);
        books.add((
          id: id,
          name: world,
          chapters: chapters,
          continuationWords: 0,
        ));
        await history.observe(id, chapters.map((c) => c.wordCount).sum);
      }
    }
    return history.snapshot(books, missing);
  }
}
