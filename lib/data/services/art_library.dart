part of 'work_library_service.dart';

extension ArtLibrary on WorkLibraryService {
  Stream<String> get artChanges => _commissions.stream;

  List<GameArtBrief> artBriefs([String? project]) => [
    for (final row in _db.select(
      'SELECT content FROM art_brief WHERE project NOT IN (SELECT id FROM game_trash) '
      '${project == null ? '' : 'AND project=? '}ORDER BY rowid DESC',
      [if (project != null) project],
    ))
      GameArtBrief.fromJson(jsonDecode(row['content'])),
  ];

  void requestArt(GameArtBrief brief) {
    _db.execute('INSERT INTO art_brief VALUES(?,?,?)', [
      brief.id,
      brief.project,
      jsonEncode(brief),
    ]);
    _commissions.add(brief.project);
  }

  /// Always use the original job id, even when a picker completed after
  /// the user switched projects. Keep the latest selections in other jobs.
  void reviseArt(String job, void Function(GameArtBrief) change) {
    final row = _db.select('SELECT content FROM art_brief WHERE id=?', [
      job,
    ]).singleOrNull;
    if (row == null) return;
    final current = GameArtBrief.fromJson(jsonDecode(row['content']));
    change(current);
    _db.execute('UPDATE art_brief SET content=? WHERE id=?', [
      jsonEncode(current),
      job,
    ]);
    _commissions.add(current.project);
  }

  void deliverArt(Map<String, String> picked) => _transaction(() {
    for (final entry in picked.entries) {
      reviseArt(entry.key, (b) {
        if (b.ready && b.selected == entry.value) b.deliveries.add(entry.value);
      });
    }
  });

  void closeBrief(GameArtBrief brief) {
    _db.execute('DELETE FROM art_brief WHERE id=?', [brief.id]);
    _commissions.add(brief.project);
  }

  /// Shelf decoration is local to a reader. It never creates a draft,
  /// rewrites a published manuscript or updates an author's edition.
  GameProject? artSubject(String id) {
    if (id.startsWith('rp:')) {
      final draft = rpDraft(id.substring(3));
      return draft == null
          ? null
          : GameProject(id: id, title: draft.project.title);
    }
    if (id.startsWith('story:')) {
      return GameProject(
        id: id,
        title: artBriefs(id).first.name.split(' · ').first,
      );
    }
    if (!id.startsWith('shelf:')) return findDraft(id);
    final work = id.substring(6);
    final entry = _db.select('SELECT title FROM work WHERE id=?', [
      work,
    ]).single;
    final row = _db.select(
      'SELECT cover, banner, logo FROM decoration WHERE work=?',
      [work],
    ).singleOrNull;
    return GameProject(
      id: id,
      title: entry['title'],
      jacket: {
        for (final slot in LibraryArt.values)
          if (row?[slot.name] case final Uint8List bytes)
            slot.name: sha256.convert(bytes).toString(),
      },
    );
  }

  GameProject? installArt(GameArtBrief brief, int revision) {
    final project = artSubject(brief.project);
    if (project == null ||
        revision != project.revision ||
        !brief.install(project)) {
      return null;
    }
    if (!artwork(brief.delivered!).existsSync()) return null;
    if (brief.project.startsWith('shelf:')) {
      final slot = LibraryArt.values.byName(brief.role.name);
      setArt(
        brief.project.substring(6),
        slot,
        artwork(brief.delivered!).readAsBytesSync(),
      );
      return project;
    }
    return applyDesign(project, brief.name) ? project : null;
  }
}
