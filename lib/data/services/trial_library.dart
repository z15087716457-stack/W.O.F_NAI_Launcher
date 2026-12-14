part of 'work_library_service.dart';

/// Private rehearsals never create a work, a public edition, or a play counter.
extension TrialLibrary on WorkLibraryService {
  Stream<GameTrial> get trialChanges => _trials.stream;

  List<TrialIndex> trials(String project) => [
    for (final r in _db.select(
      'SELECT id,revision,updated,owner,issues FROM trial WHERE project=? ORDER BY updated DESC,rowid DESC',
      [project],
    ))
      (
        id: r['id'] as String,
        revision: r['revision'] as int,
        updated: r['updated'] as int,
        owner: TrialOwner.values.byName(r['owner'] as String),
        issues: r['issues'] as int,
      ),
  ];

  GameTrial? trial(String project, String id) {
    final row = _db.select(
      'SELECT content FROM trial WHERE project=? AND id=?',
      [project, id],
    ).singleOrNull;
    return row == null ? null : GameTrial.decode(row['content'] as String);
  }

  void saveTrial(GameTrial t) {
    _db.execute(
      '''
      INSERT OR REPLACE INTO trial(id,project,revision,updated,owner,issues,content)
        VALUES(?,?,?,?,?,?,?)
    ''',
      [
        t.id,
        t.game.id,
        t.revision,
        DateTime.now().microsecondsSinceEpoch,
        t.owner.name,
        t.issues.length,
        t.encode(),
      ],
    );
    _trials.add(t);
  }

  List<ProgramState> trialReports(String project) => [
    for (final r in _db.select(
      'SELECT content FROM trial_report WHERE project=? ORDER BY rowid DESC',
      [project],
    ))
      jsonDecode(r['content'] as String) as ProgramState,
  ];

  void saveTrialReport(String project, ProgramState report) {
    _db.execute(
      'INSERT OR REPLACE INTO trial_report(project,strategy,content) VALUES(?,?,?)',
      [project, report['strategy'], jsonEncode(report)],
    );
  }
}
