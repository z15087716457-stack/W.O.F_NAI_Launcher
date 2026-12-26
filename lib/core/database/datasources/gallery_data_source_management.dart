part of 'gallery_data_source.dart';

extension GalleryImageManagementQueries on GalleryDataSource {
  Future<void> rebindMovedImages(
    Map<int, ({String path, bool deleted})> images,
  ) async {
    if (images.isEmpty) return;
    await executeWrite(
      'rebindMovedImages',
      (db) => db.transaction((txn) async {
        final batch = txn.batch();
        for (final entry in images.entries) {
          batch.update(
            GalleryDataSource._imagesTable,
            {
              'file_path': entry.value.path,
              'is_deleted': entry.value.deleted ? 1 : 0,
            },
            where: 'id = ?',
            whereArgs: [entry.key],
          );
        }
        await batch.commit(noResult: true);
      }),
    );
    _imageCache.clear();
    _markDataChanged();
  }

  /// Keep image IDs, metadata, favorites, memberships and soft deletion when
  /// an actual directory is renamed. Match path boundaries, not name prefixes.
  Future<int> relocateDirectoryRecords(
    String oldRoot,
    String newRoot, {
    Map<String, String> aliases = const {},
  }) async {
    final count = await executeWrite(
      'relocateDirectoryRecords',
      (db) => db.transaction((txn) async {
        final rows = await txn.query(
          GalleryDataSource._imagesTable,
          columns: ['id', 'file_path'],
        );
        var changed = 0;
        final mappings = {...aliases, oldRoot: newRoot};
        for (final row in rows) {
          final old = row['file_path'] as String;
          final mapping = mappings.entries
              .where((entry) => galleryPathIsWithin(entry.key, old))
              .firstOrNull;
          if (mapping == null) continue;
          final normalizedRoot = normalizeGalleryFilePath(
            mapping.key,
          ).replaceAll(RegExp(r'[\\/]+$'), '');
          final relative = normalizeGalleryFilePath(old)
              .substring(normalizedRoot.length)
              .replaceFirst(RegExp(r'^[\\/]+'), '');
          final targetRoot = mapping.value.length > 1
              ? mapping.value.replaceAll(RegExp(r'[\\/]+$'), '')
              : mapping.value;
          final target = relative.isEmpty
              ? targetRoot
              : '$targetRoot${Platform.pathSeparator}$relative';
          await txn.update(
            GalleryDataSource._imagesTable,
            {
              'file_path': target,
              'indexed_at': DateTime.now().millisecondsSinceEpoch,
            },
            where: 'id = ?',
            whereArgs: [row['id']],
          );
          changed++;
        }
        return changed;
      }),
    );
    if (count > 0) {
      _imageCache.clear();
      _markDataChanged();
    }
    return count;
  }

  Future<Map<String, dynamic>> readCollectionManagementState() => executeWrite(
    'readCollectionManagementState',
    (db) => db.transaction((txn) async {
      final collections = await txn.query(
        GalleryDataSource._collectionsTable,
        orderBy: 'id',
      );
      final members = await txn.rawQuery('''
          SELECT m.collection_id, m.image_id, m.added_at,
                 i.file_path, i.is_deleted,
                 CASE WHEN f.image_id IS NULL THEN 0 ELSE 1 END AS favorite
          FROM ${GalleryDataSource._collectionItemsTable} m
          LEFT JOIN ${GalleryDataSource._imagesTable} i ON i.id = m.image_id
          LEFT JOIN ${GalleryDataSource._favoritesTable} f ON f.image_id = m.image_id
          ORDER BY m.collection_id, m.image_id
        ''');
      return {'collections': collections, 'members': members};
    }),
  );

  /// Uncached record for explicit management, including the native delete pool.
  Future<GalleryImageRecord?> readImageForManagement(int id) =>
      execute('readImageForManagement', (db) async {
        final rows = await db.query(
          GalleryDataSource._imagesTable,
          where: 'id = ?',
          whereArgs: [id],
        );
        return rows.isEmpty ? null : GalleryImageRecord.fromMap(rows.single);
      });

  /// File events must also see the native delete pool, without loading the library.
  Future<List<GalleryImageRecord>> readImagesForPaths(
    List<String> paths,
  ) async {
    if (paths.isEmpty) return const [];
    final records = <GalleryImageRecord>[];
    final foundKeys = <String>{};
    for (var offset = 0; offset < paths.length; offset += 800) {
      final batch = paths.skip(offset).take(800).toList();
      final rows = await execute(
        'readImagesForPaths',
        (db) => db.query(
          GalleryDataSource._imagesTable,
          where: 'file_path IN (${List.filled(batch.length, '?').join(',')})',
          whereArgs: batch,
        ),
      );
      for (final row in rows) {
        final record = GalleryImageRecord.fromMap(row);
        records.add(record);
        foundKeys.add(galleryFilePathKey(record.filePath));
      }
    }
    if (Platform.isWindows) {
      final missingKeys = {
        for (final path in paths)
          if (!foundKeys.contains(galleryFilePathKey(path)))
            galleryFilePathKey(path),
      };
      if (missingKeys.isNotEmpty) {
        final rows = await execute(
          'readImagesForPaths#winAlias',
          (db) => db.query(GalleryDataSource._imagesTable),
        );
        for (final row in rows) {
          final path = row['file_path'] as String?;
          if (path == null) continue;
          final key = galleryFilePathKey(path);
          if (missingKeys.contains(key) && foundKeys.add(key)) {
            records.add(GalleryImageRecord.fromMap(row));
          }
        }
      }
    }
    return records;
  }

  Future<List<GalleryImageRecord>> queryDeletedImageRecords({
    required int offset,
    required int limit,
  }) => execute('queryDeletedImageRecords', (db) async {
    final rows = await db.query(
      GalleryDataSource._imagesTable,
      where: 'is_deleted = 1',
      orderBy: 'id DESC',
      offset: offset,
      limit: limit,
    );
    return rows.map(GalleryImageRecord.fromMap).toList();
  });
}
