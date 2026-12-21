import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:synchronized/synchronized.dart';
import 'package:uuid/uuid.dart';

import '../../core/utils/image_share_sanitizer.dart';
import '../../core/utils/project_files.dart';
import '../models/creation_statistics.dart' show GameTurn;
import '../models/game_package.dart';
import '../models/game_project.dart';
import '../models/rp_project.dart';
import '../models/text_studio/text_narrative_stage_parser.dart';
import '../models/text_studio/scene_html_sanitizer.dart';
import 'text_studio_storage_service.dart';
import '../models/text_studio/text_studio_models.dart';
import '../models/work_library.dart';
import '../models/writing_studio/writing_studio_models.dart';
import 'writing_studio_service.dart';
import 'rp_manual.dart';

export '../../core/utils/project_files.dart';

part 'game_library.dart';
part 'rp_library.dart';
part 'workshop_files.dart';
part 'game_exchange.dart';
part 'art_library.dart';
part 'trial_library.dart';

/// Private library. No DDL or writes in mounted manuscript directories.
/// Existing stories remain owned by TextStudioStorageService until their
/// complete state can be reconstructed. Only the source ID is indexed here.
class WorkLibraryService {
  final Directory _directory;
  WorkLibraryService(Directory directory) : _directory = directory {
    directory.createSync(recursive: true);
    _db = sqlite3.open(p.join(directory.path, 'library.sqlite'));
    _db.execute('PRAGMA foreign_keys=ON');
    const latest = 14;
    final from = _db.userVersion;
    if (from > latest) {
      _db.dispose();
      throw StateError('Unsupported library version');
    }
    // Images and recordings live outside SQLite and keep their immutable ids.
    // Save a consistent copy of the old index before changing it in place.
    if (from > 0 && from < latest) {
      final backup = p.join(
        directory.path,
        'library-v$from-${DateTime.now().microsecondsSinceEpoch}.sqlite',
      );
      _db.execute('VACUUM INTO ?', [backup]);
    }
    if (from == 0) {
      _transaction(
        () => _db.execute('''
      CREATE TABLE work(
        id TEXT PRIMARY KEY, kind TEXT NOT NULL, project TEXT NOT NULL,
        node TEXT NOT NULL, title TEXT NOT NULL, listed INTEGER NOT NULL DEFAULT 1,
        edition INTEGER NOT NULL DEFAULT 0, words INTEGER NOT NULL DEFAULT 0,
        count INTEGER NOT NULL DEFAULT 0, favorite INTEGER NOT NULL DEFAULT 0,
        shelf TEXT NOT NULL DEFAULT '', last_used INTEGER NOT NULL,
        UNIQUE(kind,project,node)
      );
      CREATE TABLE body(digest TEXT PRIMARY KEY, content TEXT NOT NULL);
      CREATE TABLE chapter(
        work TEXT NOT NULL REFERENCES work(id), edition INTEGER NOT NULL,
        id TEXT NOT NULL, seq INTEGER NOT NULL, path TEXT NOT NULL,
        title TEXT NOT NULL, words INTEGER NOT NULL,
        digest TEXT NOT NULL REFERENCES body(digest),
        PRIMARY KEY(work,edition,id), UNIQUE(work,edition,path)
      );
      CREATE TABLE place(
        work TEXT NOT NULL, edition INTEGER NOT NULL, chapter TEXT NOT NULL,
        offset REAL, bookmark REAL,
        PRIMARY KEY(work,edition,chapter),
        FOREIGN KEY(work,edition,chapter) REFERENCES chapter(work,edition,id)
      );
      CREATE UNIQUE INDEX last_place ON place(work,edition) WHERE offset IS NOT NULL;
      CREATE TABLE source_root(project TEXT PRIMARY KEY, root TEXT NOT NULL);
      CREATE TABLE preference(name TEXT PRIMARY KEY, value INTEGER NOT NULL);
      CREATE TABLE jacket(work TEXT PRIMARY KEY REFERENCES work(id), image BLOB NOT NULL);
      PRAGMA user_version=1;
    '''),
      );
    }
    if (_db.userVersion == 1) _transaction(() => _db.execute(_gameSchema));
    if (_db.userVersion == 2) {
      _transaction(
        () => _db.execute('''
        CREATE TABLE decoration(work TEXT PRIMARY KEY REFERENCES work(id),
          cover BLOB, banner BLOB, logo BLOB, overlay INTEGER NOT NULL DEFAULT 1);
        INSERT INTO decoration(work,cover,overlay) SELECT work,image,0 FROM jacket;
        DROP TABLE jacket;
        PRAGMA user_version=3;
      '''),
      );
    }
    if (_db.userVersion == 3) {
      _transaction(
        () => _db.execute('''
        ALTER TABLE visit ADD COLUMN frame TEXT;
        PRAGMA user_version=4;
      '''),
      );
    }
    if (_db.userVersion == 4) {
      _transaction(
        () => _db.execute('''
        CREATE TABLE IF NOT EXISTS game_edit(
          project TEXT NOT NULL REFERENCES game_draft(id) ON DELETE CASCADE,
          revision INTEGER NOT NULL, reason TEXT NOT NULL,
          before TEXT NOT NULL, after TEXT NOT NULL,
          PRIMARY KEY(project,revision));
        PRAGMA user_version=5;
      '''),
      );
    }
    if (_db.userVersion == 5) {
      _transaction(
        () => _db.execute('''
        CREATE TABLE IF NOT EXISTS art_brief(id TEXT PRIMARY KEY,project TEXT NOT NULL, content TEXT NOT NULL);
        CREATE INDEX IF NOT EXISTS art_project ON art_brief(project);
        PRAGMA user_version=6;
      '''),
      );
    }
    if (_db.userVersion == 6) {
      _transaction(
        () => _db.execute('''
        CREATE TABLE IF NOT EXISTS imprint(work TEXT PRIMARY KEY REFERENCES work(id),
          print INTEGER, author TEXT NOT NULL, subtitle TEXT NOT NULL, synopsis TEXT NOT NULL);
        PRAGMA user_version=7;
      '''),
      );
    }
    if (_db.userVersion == 7) {
      _transaction(
        () => _db.execute('''
        CREATE TABLE IF NOT EXISTS panel_template(id TEXT PRIMARY KEY, content TEXT NOT NULL);
        PRAGMA user_version=8;
      '''),
      );
    }
    if (_db.userVersion == 8) {
      _transaction(
        () => _db.execute('''
        ALTER TABLE visit ADD COLUMN route TEXT NOT NULL DEFAULT '';
        PRAGMA user_version=9;
      '''),
      );
    }
    if (_db.userVersion == 9) {
      _transaction(
        () => _db.execute('''
        CREATE TABLE IF NOT EXISTS trial(id TEXT PRIMARY KEY, project TEXT NOT NULL, revision INTEGER NOT NULL,
          updated INTEGER NOT NULL, owner TEXT NOT NULL, issues INTEGER NOT NULL, content TEXT NOT NULL);
        CREATE INDEX IF NOT EXISTS by_project ON trial(project,updated DESC);
        CREATE TABLE IF NOT EXISTS trial_report(project TEXT NOT NULL, strategy TEXT NOT NULL, content TEXT NOT NULL,
          PRIMARY KEY(project,strategy));
        PRAGMA user_version=10;
      '''),
      );
    }
    if (_db.userVersion == 10) {
      _transaction(
        () => _db.execute('''
        ALTER TABLE visit ADD COLUMN recorded INTEGER;
        PRAGMA user_version=11;
      '''),
      );
    }
    if (_db.userVersion == 11) {
      _transaction(
        () => _db.execute("""
        CREATE TABLE IF NOT EXISTS game_trash(id TEXT PRIMARY KEY REFERENCES game_draft(id) ON DELETE CASCADE, removed INTEGER NOT NULL);
        PRAGMA user_version=12;
      """),
      );
    }
    if (_db.userVersion == 12) {
      _transaction(() => _db.execute(_rpSchema));
    }
    if (_db.userVersion == 13) {
      _transaction(() => _db.execute(_rpHistorySchema));
    }
  }

  late final Database _db;
  final _publish = Lock();
  static const _uuid = Uuid();

  final _commissions = StreamController<String>.broadcast();
  final _trials = StreamController<GameTrial>.broadcast();
  void close() {
    _trials.close();
    _commissions.close();
    _db.dispose();
  }

  int? preference(String name) =>
      _db.select('SELECT value FROM preference WHERE name=?', [
            name,
          ]).singleOrNull?['value']
          as int?;

  void setPreference(String name, int value) => _db.execute(
    'INSERT OR REPLACE INTO preference VALUES(?,?)',
    [name, value],
  );

  JacketArt jacket(String id) {
    final row = _db.select(
      'SELECT cover, logo, overlay FROM decoration WHERE work=?',
      [id],
    ).singleOrNull;
    return (
      cover: row?['cover'] as Uint8List?,
      logo: row?['logo'] as Uint8List?,
      overlay: row?['overlay'] != 0,
    );
  }

  Uint8List? banner(String id) =>
      _db.select('SELECT banner FROM decoration WHERE work=?', [
            id,
          ]).singleOrNull?['banner']
          as Uint8List?;

  void setArt(String id, LibraryArt slot, Uint8List? image) => _db.execute(
    'INSERT INTO decoration(work,${slot.name}) VALUES(?,?) '
    'ON CONFLICT(work) DO UPDATE SET ${slot.name}=excluded.${slot.name}',
    [id, image],
  );

  void setOverlay(String id, bool value) => _db.execute(
    'INSERT INTO decoration(work,overlay) VALUES(?,?) '
    'ON CONFLICT(work) DO UPDATE SET overlay=excluded.overlay',
    [id, value ? 1 : 0],
  );

  T _transaction<T>(T Function() change) {
    _db.execute('BEGIN IMMEDIATE');
    var done = false;
    try {
      final result = change();
      _db.execute('COMMIT');
      done = true;
      return result;
    } finally {
      if (!done) _db.execute('ROLLBACK');
    }
  }

  void setImprint(String id, WorkImprint value) => _db.execute(
    '''
    INSERT OR REPLACE INTO imprint(work,print,author,subtitle,synopsis) VALUES(?,?,?,?,?)
  ''',
    [id, value.print, value.author, value.subtitle, value.synopsis],
  );

  static const _withStyle = '''
    SELECT w.*,w.rowid AS accession,i.print,i.author,i.subtitle,i.synopsis,preference.value AS opened
    FROM work w LEFT JOIN imprint i ON i.work=w.id
    LEFT JOIN preference ON preference.name=('opened.' || w.id)
  ''';
  LibraryWork _work(Row row) => LibraryWork(
    id: row['id'] as String,
    kind: WorkKind.values.byName(row['kind'] as String),
    source: (project: row['project'] as String, node: row['node'] as String),
    title: row['title'] as String,
    listed: row['listed'] == 1,
    edition: row['edition'] as int,
    words: row['words'] as int,
    count: row['count'] as int,
    favorite: row['favorite'] == 1,
    group: row['shelf'] as String,
    lastUsed: row['last_used'] as int,
    accession: row['accession'] as int,
    opened: row['opened'] as int?,
    imprint: (
      print: row['print'] as int?,
      author: row['author'] as String? ?? '',
      subtitle: row['subtitle'] as String? ?? '',
      synopsis: row['synopsis'] as String? ?? '',
    ),
  );

  LibraryWork? find(WorkKind kind, BookSource source) => _db
      .select('$_withStyle WHERE kind=? AND project=? AND node=?', [
        kind.name,
        source.project,
        source.node,
      ])
      .map(_work)
      .singleOrNull;

  List<LibraryWork> list(WorkKind kind, {bool includeHidden = false}) => _db
      .select(
        '$_withStyle WHERE kind=? AND (listed=1 OR ?) ORDER BY last_used DESC, title,id',
        [kind.name, includeHidden ? 1 : 0],
      )
      .map(_work)
      .toList();

  void setListed(String id, bool listed) =>
      _db.execute('UPDATE work SET listed=? WHERE id=?', [listed ? 1 : 0, id]);

  void setFavorite(String id, bool value) =>
      _db.execute('UPDATE work SET favorite=? WHERE id=?', [value ? 1 : 0, id]);

  void setGroup(String id, String group) =>
      _db.execute('UPDATE work SET shelf=? WHERE id=?', [group.trim(), id]);

  void touch(String id) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _db.execute('UPDATE work SET last_used=? WHERE id=?', [now, id]);
    setPreference('opened.$id', now);
  }

  /// Call only with a successfully loaded snapshot. OOC drafts, unused
  /// prompts and official writing continuations never create game covers.
  void indexAdventures(Iterable<TextStory> stories) => _transaction(() {
    final published = {
      for (final row in _db.select(
        "SELECT project FROM work WHERE kind=? AND node='game'",
        [WorkKind.adventure.name],
      ))
        row['project'] as String,
    };
    for (final story in stories) {
      if (story.timeline.origin != null || published.contains(story.id)) {
        continue;
      }
      if (story.engine == TextStoryEngine.officialNai &&
          story.mode == TextStoryMode.story) {
        continue;
      }
      if (!story.blocks.any(
        (b) =>
            (b.source == TextBlockSource.ai ||
                b.source == TextBlockSource.edited) &&
            b.branches.any((text) => text.trim().isNotEmpty),
      )) {
        continue;
      }
      _db.execute(
        '''
        INSERT INTO work(id,kind,project,node,title,last_used) VALUES(?,?,?,'',?,?)
        ON CONFLICT(kind,project,node) DO UPDATE SET title=excluded.title,
          last_used=max(last_used,excluded.last_used)
          WHERE work.edition=0 AND (work.title<>excluded.title OR work.last_used<excluded.last_used)
      ''',
        [
          _uuid.v4(),
          WorkKind.adventure.name,
          story.id,
          story.title,
          story.updatedAt.millisecondsSinceEpoch,
        ],
      );
    }
  });

  // Reattaching an old directory requires both a unique source and actual
  // manuscript content. A different book at the same path must never inherit it.
  Future<String?> linkedProject(
    WritingStudioService writing,
    String root,
  ) async {
    final matches = _db.select(
      """SELECT DISTINCT project FROM source_root WHERE root=?""",
      [p.normalize(p.absolute(root)).toLowerCase()],
    );
    if (matches.length != 1) return null;
    final id = matches.single['project'] as String;
    final files = _db.select(
      """SELECT c.path,c.digest FROM work w JOIN chapter c ON c.work=w.id AND c.edition=w.edition
      WHERE w.project=? AND c.words>0 ORDER BY c.words DESC""",
      [id],
    );
    final project = await writing.mountExternalFolder(root);
    for (final row in files) {
      final path = row['path'] as String;
      if (!await writing.resolveSafeFile(project, path).exists()) continue;
      final content = await writing.readTextFile(project, path);
      if (sha256.convert(utf8.encode(content)).toString() == row['digest']) {
        return id;
      }
    }
    return null;
  }

  /// Read only the selected book's chapter list through the existing safe
  /// reader. Never publish a fallback book if a mounted directory disappears.
  Future<LibraryWork> publishBook(
    WritingStudioService writing,
    WritingWorkspaceSnapshot selected,
  ) => _publish.synchronized(() async {
    final source = selected.source;
    if (source == null) throw StateError('Missing book source');
    final snap = await writing.inspectWorkspace(
      selected.project,
      world: selected.activeWorld,
    );
    if (snap.source != source || snap.chapters.isEmpty) {
      throw StateError('Book unavailable');
    }
    final texts = <String, String>{};
    final digests = <String, String>{};
    for (final c in snap.chapters) {
      final text = await writing.readTextFile(snap.project, c.relativePath);
      texts[c.relativePath] = text;
      digests[c.relativePath] = sha256.convert(utf8.encode(text)).toString();
    }
    return _transaction(() {
      _db.execute('INSERT OR REPLACE INTO source_root VALUES(?,?)', [
        source.project,
        p.normalize(p.absolute(snap.project.rootPath)).toLowerCase(),
      ]);
      final old = find(WorkKind.book, source);
      final id = old?.id ?? _uuid.v4();
      final previous = old?.edition ?? 0;
      final next = previous + 1;
      final rows = _db.select(
        'SELECT * FROM chapter WHERE work=? AND edition=? ORDER BY seq',
        [id, previous],
      );
      final paths = {for (final c in rows) c['path'] as String: c};
      final unchanged =
          old?.title == snap.publicationTitle &&
          rows.length == snap.chapters.length &&
          snap.chapters.indexed.every((pair) {
            final (i, c) = pair;
            return rows[i]['path'] == c.relativePath &&
                rows[i]['title'] == c.displayTitle &&
                rows[i]['digest'] == digests[c.relativePath];
          });
      if (unchanged) {
        setListed(id, true);
        return find(WorkKind.book, source)!;
      }

      _db.execute(
        '''
          INSERT INTO work(id,kind,project,node,title,edition,words,count,last_used)
          VALUES(?,?,?,?,?,?,?,?,?)
          ON CONFLICT(id) DO UPDATE SET title=excluded.title,listed=1,edition=excluded.edition,
            words=excluded.words,count=excluded.count,last_used=excluded.last_used
        ''',
        [
          id,
          WorkKind.book.name,
          source.project,
          source.node,
          snap.publicationTitle,
          next,
          snap.totalWords,
          snap.chapters.length,
          DateTime.now().millisecondsSinceEpoch,
        ],
      );

      // A move can be inferred only for an unambiguous, unchanged body.
      final moved = <String, List<Row>>{};
      for (final entry in paths.entries) {
        if (!texts.containsKey(entry.key)) {
          (moved[entry.value['digest'] as String] ??= []).add(entry.value);
        }
      }
      final added = <String, int>{};
      for (final entry in digests.entries) {
        if (!paths.containsKey(entry.key)) {
          added[entry.value] = (added[entry.value] ?? 0) + 1;
        }
      }
      for (final (i, c) in snap.chapters.indexed) {
        final path = c.relativePath;
        final digest = digests[path]!;
        final prior =
            paths[path] ??
            (added[digest] == 1 ? moved[digest]?.singleOrNull : null);
        final chapterId = prior?['id'] as String? ?? _uuid.v4();
        _db.execute('INSERT OR IGNORE INTO body VALUES(?,?)', [
          digest,
          texts[path],
        ]);
        _db.execute('INSERT INTO chapter VALUES(?,?,?,?,?,?,?,?)', [
          id,
          next,
          chapterId,
          i,
          path,
          c.displayTitle,
          c.wordCount,
          digest,
        ]);
        if (prior == null) continue;
        final place = _db.select(
          'SELECT offset,bookmark FROM place WHERE work=? AND edition=? AND chapter=?',
          [id, previous, chapterId],
        ).singleOrNull;
        if (place == null) continue;
        final original = prior['digest'] == digest
            ? null
            : chapterText(old!, chapterId);
        double? move(String field) {
          final position = place[field] as double?;
          if (position == null || original == null) return position;
          return _relocate(original, texts[path]!, position);
        }

        _db.execute('INSERT INTO place VALUES(?,?,?,?,?)', [
          id,
          next,
          chapterId,
          move('offset'),
          move('bookmark'),
        ]);
      }
      return find(WorkKind.book, source)!;
    });
  });

  static double _relocate(String before, String after, double offset) {
    if (before.isEmpty) return 0;
    final cursor = offset.toInt().clamp(0, before.length);
    final begin = cursor == 0 ? 0 : before.lastIndexOf('\n', cursor - 1) + 1;
    final end = before.indexOf('\n', cursor);
    final line = before.substring(begin, end < 0 ? before.length : end);
    if (line.trim().isEmpty) return 0;
    final index = after.indexOf(line);
    if (index < 0 || index != after.lastIndexOf(line)) return 0;
    return (index + cursor - begin).toDouble();
  }

  ReadingEdition openBook(LibraryWork work) {
    final rows = _db.select(
      '''
      SELECT c.id,c.title,c.words,p.offset,p.bookmark FROM chapter c
      LEFT JOIN place p ON c.work=p.work AND c.edition=p.edition AND c.id=p.chapter
      WHERE c.work=? AND c.edition=? ORDER BY c.seq
    ''',
      [work.id, work.edition],
    );
    final last = rows.where((r) => r['offset'] != null).singleOrNull;
    return ReadingEdition(
      work,
      [
        for (final r in rows)
          ReadingChapter(
            r['id'] as String,
            r['title'] as String,
            r['words'] as int,
            r['bookmark'] as double?,
          ),
      ],
      last == null
          ? null
          : (chapter: last['id'] as String, offset: last['offset'] as double),
      needsLocation:
          last == null &&
          _db.select(
            'SELECT 1 FROM place WHERE work=? AND edition<? AND offset IS NOT NULL LIMIT 1',
            [work.id, work.edition],
          ).isNotEmpty,
    );
  }

  String chapterText(LibraryWork work, String chapter) =>
      _db.select(
            'SELECT content FROM chapter JOIN body USING(digest) WHERE work=? AND edition=? AND id=?',
            [work.id, work.edition, chapter],
          ).single['content']
          as String;

  void remember(LibraryWork work, ReadingPlace place) => _transaction(() {
    _db.execute(
      'UPDATE place SET offset=NULL WHERE work=? AND edition=? AND offset IS NOT NULL',
      [work.id, work.edition],
    );
    _db.execute(
      '''INSERT INTO place(work,edition,chapter,offset) VALUES(?,?,?,?)
      ON CONFLICT(work,edition,chapter) DO UPDATE SET offset=excluded.offset''',
      [work.id, work.edition, place.chapter, place.offset],
    );
    touch(work.id);
  });

  void bookmark(LibraryWork work, String chapter, double? offset) =>
      _db.execute(
        '''INSERT INTO place(work,edition,chapter,bookmark) VALUES(?,?,?,?)
      ON CONFLICT(work,edition,chapter) DO UPDATE SET bookmark=excluded.bookmark''',
        [work.id, work.edition, chapter, offset],
      );
}
