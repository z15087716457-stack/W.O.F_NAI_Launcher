part of 'work_library_service.dart';

const _rpSchema = '''
  CREATE TABLE IF NOT EXISTS rp_draft(
    id TEXT PRIMARY KEY, revision INTEGER NOT NULL, updated INTEGER NOT NULL,
    title TEXT NOT NULL, content TEXT NOT NULL);
  CREATE TABLE IF NOT EXISTS rp_edition(
    work TEXT NOT NULL REFERENCES work(id), edition INTEGER NOT NULL,
    content TEXT NOT NULL, PRIMARY KEY(work,edition));
  PRAGMA user_version=13;
''';

const _rpHistorySchema = '''
  CREATE TABLE IF NOT EXISTS rp_history(
    project TEXT NOT NULL, revision INTEGER NOT NULL, created INTEGER NOT NULL,
    origin TEXT NOT NULL, reason TEXT NOT NULL, task TEXT NOT NULL, content TEXT NOT NULL,
    PRIMARY KEY(project, revision));
  CREATE TABLE IF NOT EXISTS rp_award(
    work TEXT NOT NULL, kind TEXT NOT NULL, item TEXT NOT NULL, created INTEGER NOT NULL,
    story TEXT NOT NULL, edge TEXT NOT NULL, PRIMARY KEY(work,kind,item));
  PRAGMA user_version=14;
''';

typedef RpDraftInfo = ({String id, String title, int revision});

extension RpLibrary on WorkLibraryService {
  List<RpDraftInfo> rpDrafts() => [
    for (final row in _db.select(
      'SELECT id,title,revision FROM rp_draft ORDER BY updated DESC,rowid DESC',
    ))
      (
        id: row['id'] as String,
        title: row['title'] as String,
        revision: row['revision'] as int,
      ),
  ];

  ({RpProject project, int revision})? rpDraft(String id) {
    final r = _db.select('SELECT content,revision FROM rp_draft WHERE id=?', [
      id,
    ]).singleOrNull;
    if (r == null) return null;
    final project = RpProject.decode(r['content'] as String);
    if (project.id != id) throw const FormatException('RP id');
    return (project: project, revision: r['revision'] as int);
  }

  /// Compare and swap. Never replace a draft saved by a different window.
  int? saveRpDraft(
    RpProject doc,
    int expected, {
    String origin = 'author',
    String reason = '',
    String task = '',
    String? initial,
  }) => _transaction(() {
    final row = _db.select('SELECT revision,content FROM rp_draft WHERE id=?', [
      doc.id,
    ]).singleOrNull;
    if ((row?['revision'] ?? 0) != expected) return null;
    final text = doc.encode();
    if (row?['content'] == text) return expected;
    RpProject.decode(text); // Keep every autosave and restore point readable.
    final original = row?['content'] as String? ?? initial;
    if (original != null) {
      _db.execute('INSERT INTO rp_history VALUES(?,?,?,?,?,?,?)', [
        doc.id,
        expected,
        DateTime.now().millisecondsSinceEpoch,
        origin,
        reason,
        task,
        original,
      ]);
    }
    _db.execute(
      'INSERT OR REPLACE INTO rp_draft(id,revision,updated,title,content) VALUES(?,?,?,?,?)',
      [
        doc.id,
        expected + 1,
        DateTime.now().microsecondsSinceEpoch,
        doc.title,
        text,
      ],
    );
    return expected + 1;
  });

  List<RpRevision> rpHistory(String id, {int? before, int limit = 80}) => [
    for (final r in _db.select(
      'SELECT revision,created,origin,reason,task FROM rp_history WHERE project=? AND revision < ? ORDER BY revision DESC LIMIT ?',
      [id, before ?? 0x7fffffff, limit],
    ))
      RpRevision(
        r['revision'] as int,
        DateTime.fromMillisecondsSinceEpoch(r['created'] as int),
        r['origin'] as String,
        r['reason'] as String,
        r['task'] as String,
      ),
  ];

  RpProject? rpPast(String id, int revision) {
    final r = _db.select(
      'SELECT content FROM rp_history WHERE project=? AND revision=?',
      [id, revision],
    ).singleOrNull;
    if (r == null) return null;
    final d = RpProject.decode(r['content'] as String);
    if (d.id != id) throw const FormatException('RP id');
    return d;
  }

  void rpProgress(TextStory story) {
    final origin = story.timeline.origin;
    if (origin == null ||
        !story.stageRp ||
        origin.work.startsWith('rp_trial_') ||
        story.blocks.isEmpty) {
      return;
    }
    final edge = TextWorldline.key(story.blocks.last);
    final run = story.rp;
    final ending = run.ending;
    _transaction(() {
      if (ending['id'] is String && ending['custom'] != true) {
        rememberRp(
          origin.work,
          'ending',
          ending['id'] as String,
          story.id,
          edge,
        );
      }
      for (final a in run.earnedAwards) {
        rememberRp(origin.work, 'award', a['id'] as String, story.id, edge);
      }
    });
  }

  Set<String> rpAwards(String work) => {
    for (final r in _db.select('SELECT kind,item FROM rp_award WHERE work=?', [
      work,
    ]))
      "${r['kind']}:${r['item']}",
  };

  void rememberRp(
    String work,
    String kind,
    String item,
    String story,
    String edge,
  ) {
    if (work.startsWith('rp_trial_') ||
        item.isEmpty ||
        !work.startsWith('rp_')) {
      return;
    }
    _db.execute('INSERT OR IGNORE INTO rp_award VALUES(?,?,?,?,?,?)', [
      work,
      kind,
      item,
      DateTime.now().millisecondsSinceEpoch,
      story,
      edge,
    ]);
  }

  LibraryWork? rpListing(String project) =>
      find(WorkKind.adventure, (project: project, node: 'rp'));

  RpProject rpEdition(LibraryWork work) {
    if (!work.stageRp) throw ArgumentError.value(work.id);
    final row = _db.select(
      'SELECT content FROM rp_edition WHERE work=? AND edition=?',
      [work.id, work.edition],
    ).single;
    final rp = RpProject.decode(row['content'] as String);
    if (rp.id != work.source.project) throw const FormatException('RP source');
    return rp;
  }

  Directory rpDesignerDirectory(String id) =>
      Directory(p.join(_directory.path, 'rp-designers', id));

  Directory rpDesignerFiles(String id) =>
      Directory(p.join(rpDesignerDirectory(id).path, 'files'))
        ..createSync(recursive: true);

  /// Image bytes share the immutable art store. Audio retains its extension.
  File rpMedia(String filename) {
    if (!RegExp(
      r'^[a-f0-9]{64}\.(png|jpg|webp|jpeg|wav|mp3|flac|m4a|ogg)$',
    ).hasMatch(filename)) {
      throw FormatException('RP media', filename);
    }
    return artwork(filename.substring(0, 64));
  }

  Future<String> keepRpMedia(File file, {bool image = true}) async {
    final ext = image ? '.png' : p.extension(file.path).toLowerCase();
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) throw FileSystemException('Empty media', file.path);
    final name = '${await storeArtwork(bytes)}$ext';
    rpMedia(name);
    return name;
  }

  Future<void> verifyRpMedia(
    RpProject doc, {
    TextStudioStorageService? storage,
    String? storyId,
  }) async {
    final bad = doc.brokenRefs.toList();
    if (bad.isNotEmpty) throw FormatException(bad.join(', '));
    for (final card in doc.panels) {
      if ((card.isScene &&
              !SceneHtmlSanitizer.validateSceneHtml(card.html).ok) ||
          (card.kind == TextStoryBoardCardKind.svg &&
              SceneHtmlSanitizer.sanitizeBoardSvg(card.svg) == null)) {
        throw FormatException(card.title);
      }
    }
    final audioNames = doc.audio.map((e) => e.fileName).toSet();
    for (final file in {
      ...doc.images,
      ...audioNames,
      if (doc.cover.isNotEmpty) doc.cover,
      for (final o in doc.openings)
        if (o.options['cover'] is String && o.options['cover'] != '')
          o.options['cover'] as String,
      for (final e in [
        ...rpRows(doc.rules['endings']),
        ...rpRows(doc.rules['awards']),
      ])
        if (e['cover'] is String && e['cover'] != '') e['cover'] as String,
    }) {
      final src = rpMedia(file);
      final name =
          doc.backgrounds.where((e) => e.fileName == file).firstOrNull?.name ??
          doc.actors
              .where((e) => e.referencedFileNames.contains(file))
              .firstOrNull
              ?.name ??
          doc.audio.where((e) => e.fileName == file).firstOrNull?.name ??
          doc.title;
      if (!await src.exists() ||
          (await sha256.bind(src.openRead()).first).toString() !=
              file.substring(0, 64)) {
        throw FileSystemException(name, file);
      }
      if (storage != null &&
          storyId != null &&
          (doc.images.contains(file) || audioNames.contains(file))) {
        final dir = audioNames.contains(file)
            ? await storage.resolveStoryAudioDir(storyId)
            : await storage.resolveStoryStageAssetsDir(storyId);
        await src.copy(p.join(dir.path, file));
      }
    }
  }

  Future<LibraryWork> publishRp(RpProject draft, int revision) {
    final snapshot = draft.encode();
    final rp = RpProject.decode(snapshot);
    return _publish.synchronized(() async {
      if (rp.title.trim().isEmpty ||
          rp.openings.any((o) => o.lines.every((l) => l.text.trim().isEmpty))) {
        throw const FormatException('RP opening');
      }
      final errors = rpDiagnostics(rp).where((e) => e['severity'] == 'error');
      if (errors.isNotEmpty) throw FormatException(errors.first.toString());
      for (final i in rp.openings.asMap().keys) {
        final active = rp.resolveOpening(i);
        RpRun.start(
          active.rules,
          active.panels,
          active.deck,
          initial: rpMap(active.openings[i].options['initial']),
        );
        await verifyRpMedia(active);
      }
      final content = rp.encode(edition: true);
      return _transaction(() {
        final match = _db.select(
          'SELECT 1 FROM rp_draft WHERE id=? AND revision=? AND content=?',
          [rp.id, revision, snapshot],
        );
        if (match.isEmpty) throw StateError('RP revision');
        final previous = rpListing(rp.id);
        final last = previous == null ? null : rpEdition(previous);
        if (previous != null && last!.encode(edition: true) == content) {
          setListed(previous.id, true);
          return rpListing(rp.id)!;
        }
        final id = previous?.id ?? 'rp_${rpId()}';
        final no = (previous?.edition ?? 0) + 1;
        _db.execute(
          '''INSERT INTO work(id,kind,project,node,title,edition,count,last_used)
        VALUES(?,?,?,'rp',?,?,?,?)
        ON CONFLICT(id) DO UPDATE SET title=excluded.title,edition=excluded.edition,count=excluded.count,listed=1''',
          [
            id,
            WorkKind.adventure.name,
            rp.id,
            rp.title,
            no,
            rp.openings.length,
            DateTime.now().millisecondsSinceEpoch,
          ],
        );
        _db.execute('INSERT INTO rp_edition VALUES(?,?,?)', [id, no, content]);
        if (last?.cover != rp.cover) {
          setArt(
            id,
            LibraryArt.cover,
            rp.cover.isEmpty ? null : rpMedia(rp.cover).readAsBytesSync(),
          );
        }
        final imprint = previous?.imprint ?? emptyImprint;
        setImprint(id, (
          author: imprint.author,
          subtitle: imprint.subtitle,
          synopsis: rp.description,
          print: imprint.print,
        ));
        return rpListing(rp.id)!;
      });
    });
  }
}

typedef RpSession = ({TextStory story, List<TextLorebookEntry> lore});

extension RpSessionSetup on WorkLibraryService {
  /// The same preparation runs for rehearsal and a published opening.
  /// Files are local to a playthrough, never pointers into a mutable library.
  Future<RpSession> prepareRp(
    RpProject source, {
    required TextStudioStorageService storage,
    required StoryEdition origin,
    required TextModelOption model,
    int? opening,
  }) async {
    if (model.isOfficialNai) throw ArgumentError('Pi');
    final active = opening ?? source.defaultOpening;
    final doc = source.resolveOpening(active);
    final id = 'story_${rpId()}';
    await verifyRpMedia(doc, storage: storage, storyId: id);
    return buildRpSession(
      doc,
      active,
      origin,
      id,
      model.providerId,
      model.modelId,
    );
  }
}

RpSession buildRpSession(
  RpProject doc,
  int opening,
  StoryEdition origin,
  String id,
  String? provider,
  String model, {
  RpMap overrides = const {},
}) {
  final entry = doc.openings[opening];
  final now = DateTime.now();
  final text = TextStudioMacroExpander(
    userName: doc.player.isEmpty ? 'you' : doc.player.split('\n').first,
    charName: doc.actors.firstOrNull?.name ?? doc.title,
  ).expand(doc.script(opening: opening));
  final snap = doc.visual(text);
  final deck = doc.deck.isVisible ? doc.deck : null;
  final amb = TextNarrativeStageParser.extractFinalAmbSnapshot(text);
  final music = TextNarrativeStageParser.extractFinalBgm(text);
  final player = doc.player.trim().split('\n');
  final playerId = player.first.isEmpty ? null : 'game@$id/player';
  final baseStory = TextStory(
    id: id,
    mode: TextStoryMode.adventure,
    engine: TextStoryEngine.thirdParty,
    title: doc.title,
    modelId: model,
    providerId: provider,
    memory: doc.memory,
    rpGuidance: doc.guidance,
    personaId: playerId,
    characterName: doc.actors.firstOrNull?.name ?? '',
    timeline: TextWorldline(origin: origin),
    suggestions: [
      for (final raw in (entry.options['stageChoices'] as String? ?? '').split(
        '\n',
      ))
        if (raw.trim().isNotEmpty)
          TextAdventureSuggestion(
            mode: raw.trim().startsWith('「') || raw.trim().startsWith('“')
                ? TextComposerMode.sayAction
                : TextComposerMode.doAction,
            text: raw.trim(),
            curated: true,
          ),
    ],
    stageEntities: doc.actors.where((a) => a.hasAnyAssets).toList(),
    stageBackdrops: doc.backgrounds,
    customAudioEntries: doc.audio,
    boardCards: doc.panels,
    initialActionDeck: deck,
    actionDeck: deck,
    stageState: TextStoryStageState(
      bgFx: TextStageBgFx.fromName(doc.atmosphere),
      visualStage: snap,
      ambLayers: amb,
      activeBgm: music,
    ),
    blocks: [
      TextStoryBlock(
        id: 'blk_${rpId()}',
        source: TextBlockSource.prompt,
        branches: [text],
        stageVisualSnapshotAfter: snap,
        deckSnapshotAfter: deck,
        bgmSnapshotAfter: music,
        soundscapeSnapshotAfter: amb,
        createdAt: now,
      ),
    ],
    createdAt: now,
    updatedAt: now,
  );
  final run = RpRun.start(
    doc.compiledRules,
    doc.panels,
    deck,
    opening: entry.id,
    initial: {...rpMap(entry.options['initial']), ...overrides},
  );
  final story = run
      .withData({
        if (entry.options['source'] != null) 'source': entry.options['source'],
      })
      .project(baseStory);
  final lore = <TextLorebookEntry>[
    if (playerId != null)
      TextLorebookEntry(
        id: playerId,
        storyId: id,
        name: player.first,
        keys: const [],
        content: player.skip(1).join('\n'),
        enabled: false,
      ),
    for (final entry in doc.lore)
      entry.copyWith(id: 'rp_${rpId()}', storyId: id, clearGroupId: true),
  ];
  return (
    story: story.copyWith(timeline: story.timeline.capture(story, lore)),
    lore: lore,
  );
}
