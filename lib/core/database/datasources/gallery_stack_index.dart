import 'dart:io';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../utils/gallery_path_utils.dart';

typedef StackRow = Map<String, Object?>;
typedef StackTargets = ({List<int> ids, int? pin});
typedef StackUndo = ({
  StackTargets targets,
  List<StackRow> members,
  String? group,
  int? cover,
});

/// A row doubles as a durable queue item. A change during hashing invalidates
/// the old revision, without overwriting the user's membership or cover.
abstract final class GalleryStackIndex {
  static Future<void> initialize(Database db) => db.transaction((tx) async {
    await tx.execute('''CREATE TABLE IF NOT EXISTS gallery_stack_index(
      image_id INTEGER PRIMARY KEY REFERENCES gallery_images(id) ON DELETE CASCADE,
      revision INTEGER NOT NULL DEFAULT 0, pending INTEGER NOT NULL DEFAULT 1,
      recipe TEXT, manual TEXT)''');
    await tx.execute('''CREATE INDEX IF NOT EXISTS gallery_stack_queue
      ON gallery_stack_index(image_id) WHERE pending=1''');
    await tx.execute(
      '''CREATE TABLE IF NOT EXISTS gallery_stack_covers(
      stack TEXT PRIMARY KEY, image_id INTEGER NOT NULL REFERENCES gallery_images(id) ON DELETE CASCADE)''',
    );
    await tx.execute(
      'CREATE INDEX IF NOT EXISTS gallery_stack_cover_id ON gallery_stack_covers(image_id)',
    );
    await tx.execute(
      '''CREATE TRIGGER IF NOT EXISTS stack_new AFTER INSERT ON gallery_images BEGIN
      INSERT OR IGNORE INTO gallery_stack_index(image_id) VALUES (NEW.id);
    END''',
    );
    await tx.execute(
      '''CREATE TRIGGER IF NOT EXISTS stack_remove AFTER DELETE ON gallery_images BEGIN
      DELETE FROM gallery_stack_index WHERE image_id=OLD.id;
      DELETE FROM gallery_stack_covers WHERE image_id=OLD.id;
    END''',
    );
    await tx.execute(
      '''CREATE TRIGGER IF NOT EXISTS stack_size AFTER UPDATE OF width,height,file_size,modified_at,metadata_status ON gallery_images
      WHEN OLD.width IS NOT NEW.width OR OLD.height IS NOT NEW.height
        OR OLD.file_size IS NOT NEW.file_size OR OLD.modified_at IS NOT NEW.modified_at
        OR OLD.metadata_status IS NOT NEW.metadata_status BEGIN
      UPDATE gallery_stack_index SET revision=revision+1,pending=1,recipe=NULL WHERE image_id=NEW.id;
    END''',
    );
    for (final op in ['INSERT', 'UPDATE', 'DELETE']) {
      final id = op == 'DELETE' ? 'OLD' : 'NEW';
      await tx.execute(
        '''CREATE TRIGGER IF NOT EXISTS stack_meta_$op AFTER $op ON gallery_metadata BEGIN
        UPDATE gallery_stack_index SET revision=revision+1,pending=1,recipe=NULL WHERE image_id=$id.image_id;
      END''',
      );
    }
    // Seed the durable queue once. Subsequent inserts use stack_new.
    if ((await tx.rawQuery(
      "SELECT 1 FROM gallery_meta WHERE key='stack_index_v1'",
    )).isEmpty) {
      await tx.execute(
        'INSERT OR IGNORE INTO gallery_stack_index(image_id) SELECT id FROM gallery_images',
      );
      await tx.execute(
        "INSERT INTO gallery_meta(key,value) VALUES('stack_index_v1','1')",
      );
    }
    // v1 could group infills without the input pixels or the mask. Invalidate
    // those cached decisions once. Manual membership, detachments and pins
    // are independent of the automatic key and survive the re-index.
    if ((await tx.rawQuery(
      "SELECT 1 FROM gallery_meta WHERE key='stack_recipe_v2'",
    )).isEmpty) {
      await tx.execute(
        'UPDATE gallery_stack_index SET recipe=NULL,pending=1,revision=revision+1 '
        'WHERE recipe IS NOT NULL',
      );
      await tx.execute(
        "INSERT INTO gallery_meta(key,value) VALUES('stack_recipe_v2','1')",
      );
    }
  });

  static Future<List<StackRow>> batch(Database db) => db.rawQuery('''
    SELECT s.image_id, s.revision, i.width AS actual_width, i.height AS actual_height,
      m.prompt,m.negative_prompt,m.sampler,m.steps,m.cfg_scale,m.width,m.height,
      m.model,m.smea,m.smea_dyn,m.noise_schedule,m.cfg_rescale,m.uc_preset,
      m.quality_toggle,m.is_img2img,m.strength,m.noise,m.source,m.raw_json,
      m.has_metadata,m.has_vibe
    FROM gallery_stack_index s JOIN gallery_images i ON i.id=s.image_id
      LEFT JOIN gallery_metadata m ON m.image_id=s.image_id AND i.metadata_status!=1
    WHERE s.pending=1 AND i.is_deleted=0 ORDER BY s.image_id LIMIT 128''');

  static Future<void> commit(
    Database db,
    List<StackRow> rows,
    List<String?> keys,
  ) async {
    final batch = db.batch();
    for (var i = 0; i < rows.length; i++) {
      batch.rawUpdate(
        '''UPDATE gallery_stack_index SET recipe=?,pending=0
        WHERE image_id=? AND revision=?''',
        [keys[i], rows[i]['image_id'], rows[i]['revision']],
      );
    }
    await batch.commit(noResult: true);
  }

  static Future<(int, int)> progress(Database db) async {
    final result = (await db.rawQuery(
      '''SELECT COUNT(*) AS total,COALESCE(SUM(s.pending),0) AS todo
      FROM gallery_stack_index s JOIN gallery_images i ON i.id=s.image_id WHERE i.is_deleted=0''',
    )).single;
    return (result['total'] as int, result['todo'] as int);
  }

  static Future<List<StackRow>> members(Database db) => db.rawQuery('''
    WITH active AS (
      SELECT i.id,i.file_path,COALESCE(s.manual,s.recipe) AS stack
      FROM gallery_stack_index s JOIN gallery_images i ON i.id=s.image_id
      WHERE i.is_deleted=0 AND COALESCE(s.manual,s.recipe,'')!=''
    )
    SELECT a.file_path, a.stack, c.image_id=a.id AS pinned FROM active a
    JOIN (SELECT stack FROM active GROUP BY stack HAVING COUNT(*)>1) g ON g.stack=a.stack
    LEFT JOIN gallery_stack_covers c ON c.stack=a.stack''');

  // Resolve paths exactly once, inside the first write transaction. Normal
  // paths use the UNIQUE index. Windows aliases need Dart's Unicode-aware
  // comparison (SQLite NOCASE only folds ASCII).
  static Future<StackTargets> _resolve(
    Transaction tx,
    Set<String> paths,
    String? cover,
  ) async {
    final wanted = {for (final path in paths) galleryFilePathKey(path): path};
    if (wanted.isEmpty || wanted.length != paths.length) {
      throw StateError('Duplicate or missing gallery items');
    }
    final ids = <String, int>{};
    void collect(List<StackRow> rows) {
      for (final row in rows) {
        final key = galleryFilePathKey(row['file_path'] as String);
        if (!wanted.containsKey(key)) continue;
        final id = row['id'] as int;
        if (ids.containsKey(key) && ids[key] != id) {
          throw StateError('Ambiguous gallery path');
        }
        ids[key] = id;
      }
    }

    final values = wanted.values.toList();
    for (var i = 0; i < values.length; i += 400) {
      final chunk = values.skip(i).take(400).toList();
      collect(
        await tx.rawQuery(
          'SELECT id,file_path FROM gallery_images WHERE is_deleted=0 '
          'AND file_path IN (${List.filled(chunk.length, '?').join(',')})',
          chunk,
        ),
      );
    }
    if (Platform.isWindows && ids.length < wanted.length) {
      collect(
        await tx.rawQuery(
          'SELECT id,file_path FROM gallery_images WHERE is_deleted=0',
        ),
      );
    }
    if (ids.length != wanted.length) {
      throw StateError('Gallery items changed during edit');
    }
    return (
      ids: List<int>.unmodifiable(ids.values),
      pin: cover == null ? null : ids[galleryFilePathKey(cover)],
    );
  }

  static Future<List<StackRow>> _membersById(
    Transaction tx,
    StackTargets targets,
  ) async {
    final members = <StackRow>[];
    for (var i = 0; i < targets.ids.length; i += 400) {
      final chunk = targets.ids.skip(i).take(400).toList();
      final rows = await tx.rawQuery(
        'SELECT s.image_id,s.manual,s.recipe FROM gallery_stack_index s '
        'JOIN gallery_images i ON i.id=s.image_id WHERE i.is_deleted=0 '
        'AND s.image_id IN (${List.filled(chunk.length, '?').join(',')})',
        chunk,
      );
      if (rows.length != chunk.length) {
        throw StateError('Gallery items changed during edit');
      }
      members.addAll(rows);
    }
    return members;
  }

  // manual NULL = automatic, '' = explicitly detached, other = assigned group.
  static Future<StackUndo> edit(
    Database db, {
    required Set<String> paths,
    String? assign,
    String? cover,
    String? group,
    StackTargets? targets,
  }) => db.transaction((tx) async {
    final bound = targets ?? await _resolve(tx, paths, cover);
    final rows = await _membersById(tx, bound);
    final previous = assign == null ? <StackRow>[] : rows;
    final coverId = bound.pin;
    int? oldCover;
    if (assign == null &&
        group != null &&
        (rows.single['manual'] ?? rows.single['recipe']) != group) {
      throw StateError('Cover is no longer a member of the stack');
    }
    final batch = tx.batch();
    for (final row in previous) {
      final oldStack = (row['manual'] ?? row['recipe']) as String?;
      if (oldStack != null && oldStack.isNotEmpty && oldStack != assign) {
        batch.rawDelete(
          'DELETE FROM gallery_stack_covers WHERE stack=? AND image_id=?',
          [oldStack, row['image_id']],
        );
      }
      batch.rawUpdate(
        'UPDATE gallery_stack_index SET manual=? WHERE image_id=?',
        [assign, row['image_id']],
      );
    }
    if (group != null) {
      if (coverId == null) throw StateError('No cover');
      oldCover =
          (await tx.rawQuery(
                'SELECT image_id FROM gallery_stack_covers WHERE stack=?',
                [group],
              )).firstOrNull?['image_id']
              as int?;
      batch.rawInsert(
        'INSERT OR REPLACE INTO gallery_stack_covers VALUES(?,?)',
        [group, coverId],
      );
    }
    await batch.commit(noResult: true);
    return (targets: bound, members: previous, group: group, cover: oldCover);
  });

  static Future<void> undo(Database db, StackUndo undo) =>
      db.transaction((tx) async {
        await _membersById(tx, undo.targets);
        final batch = tx.batch();
        for (final row in undo.members) {
          batch.rawUpdate(
            'UPDATE gallery_stack_index SET manual=? WHERE image_id=?',
            [row['manual'], row['image_id']],
          );
        }
        if (undo.group != null) {
          batch.rawDelete('DELETE FROM gallery_stack_covers WHERE stack=?', [
            undo.group,
          ]);
          if (undo.cover != null) {
            batch.rawInsert(
              '''INSERT INTO gallery_stack_covers
          SELECT ?, i.id
          FROM gallery_images i
          JOIN gallery_stack_index s ON s.image_id = i.id
          WHERE i.id = ? AND i.is_deleted = 0
            AND COALESCE(s.manual, s.recipe) = ?''',
              [undo.group, undo.cover, undo.group],
            );
          }
        }
        await batch.commit(noResult: true);
      });
}
