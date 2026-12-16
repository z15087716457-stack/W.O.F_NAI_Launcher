part of 'work_library_service.dart';

const _gameSchema = '''
  CREATE TABLE game_draft(id TEXT PRIMARY KEY,revision INTEGER NOT NULL,content TEXT NOT NULL,updated INTEGER NOT NULL);
  CREATE TABLE game_edition(work TEXT NOT NULL REFERENCES work(id),edition INTEGER NOT NULL,content TEXT NOT NULL,
    PRIMARY KEY(work,edition));
  CREATE TABLE playthrough(id TEXT PRIMARY KEY,work TEXT NOT NULL,edition INTEGER NOT NULL,head INTEGER NOT NULL,
    FOREIGN KEY(work,edition) REFERENCES game_edition(work,edition));
  CREATE INDEX play_work ON playthrough(work);
  CREATE TABLE visit(id INTEGER PRIMARY KEY,run TEXT NOT NULL REFERENCES playthrough(id),
    parent INTEGER REFERENCES visit(id),scene TEXT NOT NULL,action TEXT NOT NULL,note TEXT NOT NULL DEFAULT '');
  CREATE INDEX visit_run ON visit(run);
  PRAGMA user_version=2;
''';

extension GameLibrary on WorkLibraryService {
  List<GamePanelTemplate> panelTemplates() => [
    for (final row in _db.select(
      'SELECT * FROM panel_template ORDER BY rowid DESC',
    ))
      GamePanelTemplate.decode(row['id'], row['content']),
  ];
  void saveTemplate(GamePanelTemplate value) => _db.execute(
    'INSERT INTO panel_template(id,content) VALUES(?,?)',
    [value.id, value.encode()],
  );
  void removeTemplate(String id) =>
      _db.execute('DELETE FROM panel_template WHERE id=?', [id]);

  static const audioTypes = ['wav', 'mp3', 'ogg', 'flac'];
  File audioFile(String id) {
    if (!RegExp(r'^[a-f0-9]{64}[.](wav|mp3|ogg|flac)$').hasMatch(id)) {
      throw const FormatException('Audio id');
    }
    return File(p.join(_directory.path, 'sound', id));
  }

  Future<String> storeAudio(Uint8List data, String extension) async {
    if (data.isEmpty) throw const FormatException('Empty audio');
    final key = '${sha256.convert(data)}.${extension.toLowerCase()}';
    final file = audioFile(key);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(data, flush: true);
    return key;
  }

  File speechCache(String line) => File(
    p.join(
      _directory.path,
      'voice',
      '${sha256.convert(utf8.encode(line))}.wav',
    ),
  );

  File artwork(String id) {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(id)) {
      throw const FormatException('Artwork ID');
    }
    return File(p.join(_directory.path, 'art', '$id.jpg'));
  }

  Future<String> storeArtwork(Uint8List bytes) async {
    final id = sha256.convert(bytes).toString();
    final file = artwork(id);
    if (!await file.exists() ||
        sha256.convert(await file.readAsBytes()).toString() != id) {
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
    }
    return id;
  }

  Directory designerDirectory(String id) =>
      Directory(p.join(_directory.path, 'designers', id));

  GameProject? _readDraft(Row row) {
    // A single malformed payload must not hide its neighbours. Keep the row
    // unchanged so it can be recovered separately from a known-good copy.
    try {
      final project = GameProject.decode(
        row['content'],
        revision: row['revision'],
      );
      return project.id == row['id'] ? project : null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  bool recycleDraft(GameProject project) {
    _db.execute(
      'INSERT OR IGNORE INTO game_trash SELECT id,? FROM game_draft WHERE id=? AND revision=?',
      [DateTime.now().microsecondsSinceEpoch, project.id, project.revision],
    );
    if (_db.updatedRows != 1) return false;
    _commissions.add(project.id);
    return true;
  }

  GameProject? restoreDraft(String id) {
    _db.execute('DELETE FROM game_trash WHERE id=?', [id]);
    if (_db.updatedRows == 1) _commissions.add(id);
    return findDraft(id);
  }

  List<GameProject> recycledDrafts() => [
    for (final row in _db.select(
      'SELECT d.* FROM game_draft d JOIN game_trash t USING(id) ORDER BY t.removed DESC',
    ))
      if (_readDraft(row) case final project?) project,
  ];

  GameProject? findDraft(String id) {
    final row = _db.select(
      'SELECT * FROM game_draft WHERE id=? AND id NOT IN (SELECT id FROM game_trash)',
      [id],
    ).singleOrNull;
    return row == null ? null : _readDraft(row);
  }

  GameProject draft(String id) =>
      findDraft(id) ?? (throw FormatException('Unreadable game_draft $id'));

  bool ensureStoryDraft(TextStory story) {
    final row = _db.select(
      'SELECT * FROM game_draft WHERE id=? AND id NOT IN (SELECT id FROM game_trash)',
      [story.id],
    ).singleOrNull;
    return row == null
        ? saveDraft(GameProject(id: story.id, title: story.title))
        : _readDraft(row) != null;
  }

  GameRevision? lastDesign(String project) {
    final row = _db.select(
      'SELECT * FROM game_edit WHERE project=? ORDER BY revision DESC LIMIT 1',
      [project],
    ).singleOrNull;
    if (row == null) return null;
    final revision = row['revision'] as int;
    return (
      revision: revision,
      reason: row['reason'] as String,
      before: GameProject.decode(row['before'], revision: revision - 1),
      after: GameProject.decode(row['after'], revision: revision),
    );
  }

  // A designer handoff creates one reversible boundary, irrespective of the
  // number of fields changed. Routine keystrokes still use saveDraft directly.
  bool applyDesign(GameProject update, String reason) => _transaction(() {
    final prior = findDraft(update.id);
    if (prior == null ||
        prior.revision != update.revision ||
        !saveDraft(update)) {
      return false;
    }
    _db.execute('INSERT INTO game_edit VALUES(?,?,?,?,?)', [
      update.id,
      update.revision,
      reason,
      prior.encode(draft: true),
      update.encode(draft: true),
    ]);
    return true;
  });

  GameProject? undoDesign(String id, int revision) => _transaction(() {
    final edit = lastDesign(id), current = draft(id);
    if (edit == null || current.revision != revision) return null;
    final fields = edit.after.changesSince(edit.before);
    if (current.changesSince(edit.after).any(fields.contains)) return null;
    final data = current.design, before = edit.before.design;
    for (final name in fields) {
      if (before.containsKey(name)) {
        data[name] = before[name];
      } else {
        data.remove(name);
      }
    }
    final GameProject restored;
    try {
      restored = current.revised(data);
    } on FormatException {
      return null;
    }
    if (!saveDraft(restored)) return null;
    _db.execute('DELETE FROM game_edit WHERE project=? AND revision=?', [
      id,
      edit.revision,
    ]);
    return restored;
  });

  List<GameProject> drafts({void Function(String id)? onUnreadable}) {
    final projects = <GameProject>[];
    for (final row in _db.select(
      'SELECT * FROM game_draft WHERE id NOT IN (SELECT id FROM game_trash) ORDER BY updated DESC,rowid DESC',
    )) {
      final project = _readDraft(row);
      if (project == null) {
        onUnreadable?.call(row['id']);
      } else {
        projects.add(project);
      }
    }
    return projects;
  }

  bool saveDraft(GameProject draft) {
    final content = draft.encode(draft: true);
    _db.execute(
      '''
      INSERT INTO game_draft(id,revision,content,updated) VALUES(?,?,?,?)
      ON CONFLICT(id) DO UPDATE SET revision=excluded.revision,content=excluded.content,updated=excluded.updated
      WHERE revision=excluded.revision-1 AND game_draft.id NOT IN (SELECT id FROM game_trash)
    ''',
      [
        draft.id,
        draft.revision + 1,
        content,
        DateTime.now().microsecondsSinceEpoch,
      ],
    );
    if (_db.updatedRows == 0) return false;
    draft.revision++;
    return true;
  }

  void checkGameArt(GameProject draft) {
    for (final id in draft.soundIds.toSet()) {
      final file = audioFile(id);
      if (!file.existsSync() ||
          sha256.convert(file.readAsBytesSync()).toString() !=
              id.split('.').first) {
        throw FileSystemException('Scene audio', file.path);
      }
    }
    for (final id in draft.artworkIds.toSet()) {
      final file = artwork(id);
      if (!file.existsSync() ||
          sha256.convert(file.readAsBytesSync()).toString() != id) {
        throw FileSystemException('Scene image', file.path);
      }
    }
  }

  LibraryWork publishGame(GameProject draft) => _transaction(() {
    if (!draft.playable) throw StateError('Incomplete game');
    checkGameArt(draft);
    final saved = _db.select(
      'SELECT content FROM game_draft WHERE id=? AND revision=? AND id NOT IN (SELECT id FROM game_trash)',
      [draft.id, draft.revision],
    );
    if (saved.singleOrNull?['content'] != draft.encode(draft: true)) {
      throw StateError('Unsaved project');
    }
    final target = releaseFor(draft);
    return _installEdition(draft, target.edition, 'game');
  });

  ({int edition, bool publish}) releaseFor(GameProject draft) {
    final previous = find(WorkKind.adventure, (
      project: draft.id,
      node: 'game',
    ));
    if (previous != null &&
        _edition(previous.id, previous.edition) == draft.encode()) {
      return (edition: previous.edition, publish: false);
    }
    return (edition: (previous?.edition ?? 0) + 1, publish: true);
  }

  bool isGameListed(String projectId) =>
      _installationTarget((project: projectId, node: 'game'))?.listed == true;

  // First publication promotes the RP card in place, retaining its local
  // identity and presentation. Imported packages have their own namespace.
  LibraryWork? _installationTarget(BookSource source) =>
      find(WorkKind.adventure, source) ??
      (source.node == 'game'
          ? find(WorkKind.adventure, (project: source.project, node: ''))
          : null);

  LibraryWork _installEdition(GameProject draft, int edition, String node) {
    final source = (project: draft.id, node: node);
    final previous = _installationTarget(source);
    final work = previous?.id ?? WorkLibraryService._uuid.v4();
    final content = draft.encode();
    if (previous?.edition == edition) {
      setListed(work, true);
      return find(WorkKind.adventure, source)!;
    }
    _db.execute(
      '''
      INSERT INTO work(id,kind,project,node,title,edition,count,last_used)
      VALUES(?,?,?,?,?,?,?,?)
      ON CONFLICT(id) DO UPDATE SET node=excluded.node,title=excluded.title,edition=excluded.edition,count=excluded.count,listed=1
    ''',
      [
        work,
        WorkKind.adventure.name,
        draft.id,
        source.node,
        draft.title,
        edition,
        draft.pages.length,
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
    _db.execute('INSERT INTO game_edition VALUES(?,?,?)', [
      work,
      edition,
      content,
    ]);
    final prior = previous == null || previous.edition == 0
        ? null
        : publishedGame(previous);
    if (draft.credit.isNotEmpty || prior?.credit.isNotEmpty == true) {
      final local = previous?.imprint ?? emptyImprint;
      if (local.author.isEmpty || local.author == prior?.credit) {
        setImprint(work, (
          author: draft.credit,
          subtitle: local.subtitle,
          synopsis: local.synopsis,
          print: local.print,
        ));
      }
    }
    final old = prior?.jacket ?? const <String, String>{};
    for (final slot in LibraryArt.values) {
      final id = draft.jacket[slot.name];
      if (id != old[slot.name]) {
        setArt(work, slot, id == null ? null : artwork(id).readAsBytesSync());
      }
    }
    return find(WorkKind.adventure, source)!;
  }

  String _edition(String id, int edition) =>
      _db.select(
            'SELECT content FROM game_edition WHERE work=? AND edition=?',
            [id, edition],
          ).single['content']
          as String;

  GameProject publishedGame(LibraryWork work) =>
      GameProject.decode(_edition(work.id, work.edition));

  List<LibrarySave> plays(String work) => _db
      .select(
        '''SELECT id,edition,row_number() OVER (ORDER BY rowid) AS number
           FROM playthrough WHERE work=?
           ORDER BY (head=?) DESC,head DESC''',
        [work, preference('playing.$work')],
      )
      .map(
        (row) => (
          id: row['id'] as String,
          edition: row['edition'] as int,
          number: row['number'] as int,
        ),
      )
      .toList();

  // Reading a save for the shelf or the map must not change "Continue".
  void visitGame(GameSession session) =>
      _rememberPlay(session.work, session.head);

  void _rememberPlay(String work, int head) {
    touch(work);
    setPreference('playing.$work', head);
  }

  GameSession resumeGame(String id, {bool entering = false}) {
    final row = _db.select('SELECT * FROM playthrough WHERE id=?', [id]).single;
    final work = row['work'] as String;
    final edition = row['edition'] as int;
    return GameSession(
      id: id,
      work: work,
      edition: edition,
      head: row['head'] as int,
      entering: entering,
      project: GameProject.decode(_edition(work, edition)),
      visits: _db
          .select('SELECT * FROM visit WHERE run=? ORDER BY id', [id])
          .map(
            (r) => (
              id: r['id'] as int,
              parent: r['parent'] as int?,
              scene: r['scene'] as String,
              action: r['action'] as String,
              note: r['note'] as String,
              route: r['route'] as String,
              frame: GameFrame.decode(r['frame'] as String?),
            ),
          )
          .toList(),
    );
  }

  GameSession startGame(LibraryWork work) => _transaction(() {
    final project = publishedGame(work);
    if (project.requiresHost) throw StateError('GM required');
    final id = WorkLibraryService._uuid.v4();
    _db.execute('INSERT INTO playthrough VALUES(?,?,?,0)', [
      id,
      work.id,
      work.edition,
    ]);
    _append(id, work.id, null, project.entry, '', GameFrame.start(project));
    return resumeGame(id, entering: true);
  });

  int _append(
    String run,
    String work,
    int? from,
    String scene,
    String action,
    GameFrame frame,
  ) {
    _db.execute(
      'INSERT INTO visit(run,parent,scene,action,frame,recorded) VALUES(?,?,?,?,?,?)',
      [
        run,
        from,
        scene,
        action,
        frame.encode(),
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
    final visit = _db.lastInsertRowId;
    _db.execute('UPDATE playthrough SET head=? WHERE id=?', [visit, run]);
    _rememberPlay(work, visit);
    return visit;
  }

  // Only committed child visits belong to official runs. The first child
  // continues the path. A second child of the same node starts a new branch.
  List<GameTurn> gameTurns() {
    final parents = <int>{};
    return [
      for (final row in _db.select('''
        SELECT w.id, w.project, w.title, v.recorded, v.parent, v.action, v.route
        FROM visit v JOIN playthrough p ON p.id=v.run JOIN work w ON w.id=p.work
        WHERE v.parent IS NOT NULL ORDER BY v.id
      '''))
        (
          id: row['id'] as String,
          project: row['project'] as String,
          title: row['title'] as String,
          at: row['recorded'] == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(row['recorded']),
          branch: parents.add(row['parent'])
              ? null
              : (row['route'] == '' ? row['action'] : row['route']) as String,
        ),
    ];
  }

  // Looking back has no effect. Only an accepted choice adds a child.
  GameSession advance(
    GameSession last,
    int from,
    int index, {
    int quantity = 1,
    String? request,
  }) => _advance(
    last,
    from,
    (append) =>
        last.follow(from, index, append, quantity: quantity, request: request),
  );

  GameSession adjustPanel(GameSession last, int from, PanelValue input) =>
      _advance(last, from, (append) => last.adjust(from, input, append));

  GameSession advanceProgram(
    GameSession last,
    int from,
    ProgramChange change,
  ) => _advance(last, from, (append) => last.perform(from, change, append));

  GameSession _advance(
    GameSession last,
    int from,
    GameSession Function(AppendVisit) apply,
  ) => _transaction(() {
    final head = _db.select('SELECT head FROM playthrough WHERE id=?', [
      last.id,
    ]).single['head'];
    if (head != last.head) return resumeGame(last.id);
    return apply(
      (scene, label, frame) =>
          _append(last.id, last.work, from, scene, label, frame),
    );
  });

  GameSession annotate(
    String run,
    int visit,
    String text, {
    bool route = false,
  }) {
    final column = route ? 'route' : 'note';
    _db.execute('UPDATE visit SET $column=? WHERE run=? AND id=?', [
      text.trim(),
      run,
      visit,
    ]);
    return resumeGame(run);
  }
}
