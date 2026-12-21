part of 'text_studio_models.dart';

/// Only the active path lives in TextStory.blocks. Parked blocks retain their
/// incoming edge so that moving the cursor never duplicates a shared prefix.
typedef StoryEdition = ({String work, int edition});
typedef WorldEdge = ({TextStoryBlock block, String? parent, int version});
typedef WorldRestore = ({TextStory story, List<TextLorebookEntry> lore});

extension WorldLocalLore on WorldRestore {
  List<TextLorebookEntry> withLocalLore(List<TextLorebookEntry> current) => [
    for (final entry in current)
      if (entry.storyId != story.id) entry,
    ...lore,
  ];
}

/// Replace only the installed project's entries. Authoring and imported
/// identifiers never become unscoped keys in the player's story library.
WorldRestore? stageGameWorld(
  TextStory story,
  List<TextLorebookEntry> current,
  GameSession? session,
) {
  if (story.stageRp || (session != null && session.head != 0)) return null;
  final prefix = 'game@${story.id}/';
  final local = current.where((e) => e.storyId == story.id);
  final book = session?.project.world;
  if (book == null && !local.any((e) => e.id.startsWith(prefix))) return null;
  final player = book?.protagonist;
  final hasPlayer = story.personaId?.startsWith(prefix) == true;
  return (
    story: story.copyWith(
      personaId: player == null ? null : '$prefix${player.id}',
      clearPersonaId: player == null && hasPlayer,
      lorebookCategories: book == null
          ? null
          : {...story.lorebookCategories, ...book.labels}.toList(),
      lorebookCategoryIcons: book == null
          ? null
          : {...story.lorebookCategoryIcons, ...book.icons},
      loreTokenBudget: book?.budget,
      loreScanDepth: book?.depth,
      loreRecursiveScanning: book?.recursive,
    ),
    lore: [
      for (final e in local)
        if (!e.id.startsWith(prefix)) e,
      if (book != null)
        for (final e in book.resolved)
          e.copyWith(storyId: story.id, id: '$prefix${e.id}'),
    ],
  );
}

class TextWorldline {
  const TextWorldline({
    this.parked = const {},
    this.album = const StoryAlbum(),
    this.origin,
    this.frames = const {},
    this.notes = const {},
    this.routes = const {},
  });

  final StoryEdition? origin;
  final StoryAlbum album;
  TextWorldline withAlbum(StoryAlbum value) => TextWorldline(
    origin: origin,
    album: value,
    parked: parked,
    frames: frames,
    routes: routes,
    notes: notes,
  );
  final Map<String, WorldEdge> parked;
  // A frame contains no prose. Identical field values are interned on disk.
  final Map<String, Map<String, String>> frames;
  final Map<String, String> notes, routes;

  static String key(TextStoryBlock block) => '${block.id}:${block.branchIndex}';
  bool get isEmpty =>
      album.empty &&
      origin == null &&
      parked.isEmpty &&
      frames.isEmpty &&
      notes.isEmpty &&
      routes.isEmpty;

  Map<String, WorldEdge> edges(TextStory story) {
    final result = <String, WorldEdge>{};
    TextStoryBlock? prior;
    for (final block in story.blocks) {
      result[block.id] = (
        block: block,
        parent: prior?.id,
        version: prior?.branchIndex ?? 0,
      );
      prior = block;
    }
    return result..addAll(parked);
  }

  TextWorldline mark(TextStoryBlock block, String value, {bool route = false}) {
    final next = {...(route ? routes : notes)};
    final id = route ? block.id : key(block);
    if (value.trim().isEmpty) {
      next.remove(id);
    } else {
      next[id] = value.trim();
    }
    return TextWorldline(
      origin: origin,
      album: album,
      parked: parked,
      frames: frames,
      notes: route ? notes : next,
      routes: route ? next : routes,
    );
  }

  // The first known snapshot is authoritative, including an explicit stop.
  // Never search a parked sibling for a running game.
  Map<String, String>? _current(TextStory story) {
    for (final point in story.blocks.reversed) {
      if (frames[key(point)] case final frame?) return frame;
    }
    return null;
  }

  // A pending offer belongs to the completed response, never to a sibling
  // route or the next paragraph. Reading it makes no model request.
  String? brief(TextStory story) => story.blocks.isEmpty
      ? null
      : frames[key(story.blocks.last)]?['gameBrief'];

  TextWorldline dismissBrief(TextStoryBlock block) {
    final id = key(block);
    return TextWorldline(
      origin: origin,
      album: album,
      parked: parked,
      notes: notes,
      routes: routes,
      frames: {
        ...frames,
        id: {...frames[id]!}..remove('gameBrief'),
      },
    );
  }

  bool isStageOpening(TextStoryBlock block) =>
      origin?.work.startsWith('rp_') == true &&
      block.source == TextBlockSource.prompt;

  bool isGameAction(TextStoryBlock block) =>
      frames[key(block)]?.containsKey('localAction') == true;
  bool isRuleTurn(TextStoryBlock block) =>
      frames[key(block)]?['localAction'] == 'turn';
  String? receipt(TextStory story) => _current(story)?['gameReceipt'];

  /// Keep the model view independent of private frames and parked paths.
  TextWorldline forGm(List<TextStoryBlock> path) {
    // The host uses the edition to assemble private RP guidance and field
    // permissions. Do not send previous routes, frames or album metadata.
    if (origin?.work.startsWith('rp_') == true) {
      return TextWorldline(origin: origin);
    }
    for (final block in path.reversed) {
      final frame = frames[key(block)];
      if (frame == null) continue;
      final value = frame['gameReceipt'];
      if (value == null) break;
      return TextWorldline(
        frames: {
          key(block): {'gameReceipt': value},
        },
      );
    }
    return const TextWorldline();
  }

  GamePerformance performance(TextStory story) =>
      GamePerformance.decode(_current(story)?['gamePerformance']);

  GameSession? game(TextStory story) {
    final frame = _current(story);
    if (frame == null || !frame.containsKey('gameSpec')) return null;
    final p = GameProject.decode(frame['gameSpec']!);
    return GameSession(
      id: story.id,
      work: p.id,
      edition: 0,
      project: p,
      head: 0,
      visits: [
        (
          id: 0,
          parent: null,
          scene: frame['gameScene']!,
          action: frame['gameReceipt']!,
          note: '',
          route: '',
          frame: GameFrame.decode(frame['gameFrame']),
        ),
      ],
    );
  }

  // A local action creates its own node, never a synthetic Pi message.
  TextStory play(
    TextStory story,
    List<TextLorebookEntry> lore,
    String id,
    String label,
    GameSession? game, {
    String? director,
    WorldRestore? opening,
  }) {
    final held = capture(story, lore);
    final block = TextStoryBlock(
      id: id,
      source: TextBlockSource.edited,
      branches: [label],
      createdAt: DateTime.now(),
    );
    final next = (opening?.story ?? story).copyWith(
      blocks: [...story.blocks, block],
    );
    return next.copyWith(
      timeline: held.capture(
        next,
        opening?.lore ?? lore,
        action: (game: game),
        performance: game == null
            ? null
            : game.head == 0
            ? GamePerformance(authorized: director)
            : performance(story),
      ),
    );
  }

  /// A legacy paragraph without a known state never becomes resumable by
  /// looking at it. Local actions carry their own independent checkpoint.
  TextWorldline capture(
    TextStory story,
    List<TextLorebookEntry> lore, {
    ({GameSession? game})? action,
    GameSession? settlement,
    String? brief,
    GamePerformance? performance,
  }) {
    final block = story.blocks.lastOrNull;
    if (block == null ||
        !story.isThirdPartyEngine ||
        story.mode != TextStoryMode.adventure ||
        (block.activePiEntryId == null &&
            action == null &&
            !isGameAction(block) &&
            !isStageOpening(block)) ||
        block.activeText.trim().isEmpty) {
      return this;
    }
    // A manual save keeps the remaining time at the moment of marking.
    if (notes.containsKey(key(block)) && frames.containsKey(key(block))) {
      return this;
    }
    final data = story.copyWith(blocks: const []).toJson()
      ..removeWhere(
        (name, _) => const {
          'blocks',
          'createdAt',
          'updatedAt',
          'params',
          'folder',
          'folderId',
          'modelId',
          'providerId',
          'id',
          'title',
          'boardAgentSessionFile',
          'piSentContextDigests',
        }.contains(name),
      );
    data['localLore'] = [
      for (final entry in lore)
        if (entry.storyId == story.id) entry.toJson(),
    ];
    // Let the existing checkpoint string pool share unchanged rule tables
    // and complete memory pages across turns and parked routes.
    if (data['rp'] case final Map<String, dynamic> raw) {
      final run = rpMap(raw);
      data['rp'] = run;
      for (final key in ['specs', 'rules', 'links']) {
        if (run.containsKey(key)) data['rp.$key'] = run.remove(key);
      }
      if (run['memory'] case final List entries) {
        run.remove('memory');
        for (var i = 0; i < entries.length; i += 8) {
          data['rp.page.${i ~/ 8}'] = entries.sublist(
            i,
            (i + 8).clamp(0, entries.length),
          );
        }
        data['rp.pages'] = (entries.length + 7) ~/ 8;
      }
    }
    final frame = {
      for (final field in data.entries) field.key: jsonEncode(field.value),
    };
    final last = frames.values.lastOrNull;
    if (last != null) {
      for (final name in frame.keys.where((key) => key.startsWith('rp.'))) {
        if (last[name] == frame[name]) frame[name] = last[name]!;
      }
    }
    if ((brief ?? frames[key(block)]?['gameBrief']) case final offer?) {
      frame['gameBrief'] = offer;
    }
    if (action != null || isGameAction(block)) {
      final run = action?.game;
      final turn = run != null && run.visit(run.head).parent != null;
      frame['localAction'] = turn || isRuleTurn(block) ? 'turn' : '1';
    }
    if (action == null) {
      final previous = _current(story);
      if (previous != null && previous.containsKey('gameSpec')) {
        for (final name in const [
          'gameSpec',
          'gameScene',
          'gameFrame',
          'gameReceipt',
        ]) {
          frame[name] = previous[name]!;
        }
        if (previous['gamePerformance'] case final value?) {
          frame['gamePerformance'] = value;
        }
      }
    }
    if ((settlement ?? action?.game) case final run?) {
      final visit = run.visit(run.head);
      frame['gameSpec'] = run.project.encode();
      frame['gameScene'] = visit.scene;
      frame['gameFrame'] = visit.frame.encode();
      frame['gameReceipt'] = settlement?.receipt ?? block.activeText;
    }
    if (performance != null && frame.containsKey('gameSpec')) {
      frame['gamePerformance'] = jsonEncode(performance);
    }
    return TextWorldline(
      origin: origin,
      album: album,
      parked: parked,
      frames: {...frames, key(block): frame},
      routes: routes,
      notes: notes,
    );
  }

  WorldRestore? restore(TextStory story, TextStoryBlock target) {
    final frame = frames[key(target)];
    if (frame == null) return null;
    final graph = edges(story);
    final path = <TextStoryBlock>[];
    var id = target.id, version = target.branchIndex;
    while (true) {
      final e = graph.remove(id);
      if (e == null || version < 0 || version >= e.block.branches.length) {
        return null;
      }
      path.add(
        e.block.branchIndex == version
            ? e.block
            : e.block.copyWith(branchIndex: version),
      );
      if (e.parent == null) break;
      id = e.parent!;
      version = e.version;
    }
    if (path.first.activePiEntryId == null &&
        !isGameAction(path.first) &&
        !isStageOpening(path.first)) {
      return null;
    }
    final data = {
      for (final f in frame.entries)
        if (!f.key.startsWith('game') && f.key != 'localAction')
          f.key: jsonDecode(f.value),
    };
    if (data['rp'] case final Map<String, dynamic> run) {
      for (final k in ['specs', 'rules', 'links']) {
        if (data.containsKey('rp.$k')) run[k] = data.remove('rp.$k');
      }
      final pages = data.remove('rp.pages');
      if (pages is int) {
        if (pages < 0 || pages > frame.length) {
          throw const FormatException('Invalid checkpoint pages');
        }
        run['memory'] = [
          for (var i = 0; i < pages; i++)
            ...(data.remove('rp.page.$i') as List),
        ];
      }
    }
    final local = (data.remove('localLore') as List)
        .cast<Map<String, dynamic>>()
        .map(TextLorebookEntry.fromJson)
        .toList();
    final prior = TextStory.fromJson({
      ...data,
      'id': story.id,
      'title': story.title,
      'folder': story.folder,
      'folderId': story.folderId,
      'modelId': story.modelId,
      'providerId': story.providerId,
      'params': story.params.toJson(),
      'createdAt': story.createdAt.toIso8601String(),
      'updatedAt': story.updatedAt.toIso8601String(),
    });
    final restored = prior.copyWith(
      blocks: List.unmodifiable(path.reversed),
      timeline: TextWorldline(
        origin: origin,
        album: album,
        parked: graph,
        frames: frames,
        routes: routes,
        notes: notes,
      ),
      boardCards: [
        for (final c in prior.boardCards)
          c.copyWith(clearForgeSessionFile: true),
      ],
    );
    return (story: restored, lore: local);
  }

  Map<String, dynamic> toJson() {
    final pool = <String, int>{};
    final index = {
      for (final f in frames.entries)
        f.key: {
          for (final entry in f.value.entries)
            entry.key: pool.putIfAbsent(entry.value, () => pool.length),
        },
    };
    return {
      if (origin case final ref?)
        'origin': {'work': ref.work, 'edition': ref.edition},
      if (!album.empty) 'album': album,
      'values': pool.keys.toList(),
      'frames': index,
      'notes': notes,
      if (routes.isNotEmpty) 'routes': routes,
      'parked': [
        for (final e in parked.values)
          {'parent': e.parent, 'version': e.version, 'block': e.block.toJson()},
      ],
    };
  }

  factory TextWorldline.fromJson(Map<String, dynamic> data) {
    final pool = (data['values'] as List).cast<String>();
    final parked = <String, WorldEdge>{};
    for (final e in (data['parked'] as List).cast<Map<String, dynamic>>()) {
      final block = TextStoryBlock.fromJson(e['block'] as Map<String, dynamic>);
      parked[block.id] = (
        block: block,
        parent: e['parent'] as String?,
        version: e['version'] as int,
      );
    }
    return TextWorldline(
      album: data['album'] == null
          ? const StoryAlbum()
          : StoryAlbum.fromJson(data['album']),
      origin: data['origin'] == null
          ? null
          : (
              work: data['origin']['work'] as String,
              edition: data['origin']['edition'] as int,
            ),
      parked: parked,
      notes: (data['notes'] as Map).cast<String, String>(),
      routes: (data['routes'] as Map?)?.cast<String, String>() ?? const {},
      frames: {
        for (final f in (data['frames'] as Map<String, dynamic>).entries)
          f.key: {
            for (final item in (f.value as Map<String, dynamic>).entries)
              item.key: pool[item.value as int],
          },
      },
    );
  }
}
