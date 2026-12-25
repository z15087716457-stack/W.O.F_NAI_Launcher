part of 'gallery_data_source.dart';

mixin GalleryDataSourceSchema on EnhancedBaseDataSource {
  @override
  Future<void> doInitialize() async {
    return await executeWrite('doInitialize', (db) async {
      await _createImagesTable(db);
      await _createMetadataTable(db);
      await _createFavoritesTable(db);
      await _createTagsTable(db);
      await _createImageTagsTable(db);
      await _createScanLogsTable(db);
      await _createFtsIndexTable(db);
      await _createCollectionsTables(db);

      // 迁移：收藏集层级列（如果缺失）
      await _migrateAddCollectionHierarchy(db);

      // 迁移：添加 last_scanned_at 列（如果缺失）
      await _migrateAddLastScannedAt(db);

      // 迁移：添加 is_nsfw 列（如果缺失）
      await _migrateAddIsNsfw(db);

      // 迁移：收藏集成员补写进收藏表（一次性，gallery_meta 记完成标记）
      await _migrateCollectionMembersToFavorites(db);

      // 迁移：清理冗余毒瘤索引并执行一次 ANALYZE（一次性，gallery_meta 记完成标记）
      await _migrateDropRedundantIndexesAndAnalyze(db);

      // 迁移：positive_prompt_text 列 + 正向化 FTS 重建（一次性，
      // gallery_meta 记完成标记）
      await _migratePositiveOnlySearchText(db);
      await _migrateBackfillModelColumn(db);
      await _createStatisticsRevision(db);
      await GalleryStackIndex.initialize(db);

      AppLogger.i('Gallery tables initialized', 'GalleryDS');
    });
  }

  Future<void> _createStatisticsRevision(Database db) => db.transaction((
    txn,
  ) async {
    await txn.execute(
      'CREATE TABLE IF NOT EXISTS ${GalleryDataSource._galleryMetaTable} (key TEXT PRIMARY KEY, value TEXT)',
    );
    await txn.insert(GalleryDataSource._galleryMetaTable, {
      'key': 'statistics_instance',
      'value': const Uuid().v4(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    await txn.insert(GalleryDataSource._galleryMetaTable, {
      'key': 'statistics_revision',
      'value': '0',
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    for (final table in [
      GalleryDataSource._imagesTable,
      GalleryDataSource._metadataTable,
      GalleryDataSource._favoritesTable,
      GalleryDataSource._tagsTable,
      GalleryDataSource._imageTagsTable,
    ]) {
      for (final operation in ['INSERT', 'UPDATE', 'DELETE']) {
        await txn.execute('''
          CREATE TRIGGER IF NOT EXISTS statistics_${table}_${operation.toLowerCase()}
          AFTER $operation ON $table BEGIN
            UPDATE ${GalleryDataSource._galleryMetaTable}
            SET value = CAST(value AS INTEGER) + 1 WHERE key = 'statistics_revision';
          END
        ''');
      }
    }
  });

  /// 一次性回填缺失的模型，并纠正被通用 Source 归为 Full 的精选版记录。
  Future<void> _migrateBackfillModelColumn(Database db) async {
    const key = 'model_backfill_v5';
    try {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS ${GalleryDataSource._galleryMetaTable} (
          key TEXT PRIMARY KEY,
          value TEXT
        )
      ''');
      final done = await db.rawQuery(
        "SELECT value FROM ${GalleryDataSource._galleryMetaTable} "
        'WHERE key = ?',
        [key],
      );
      if (done.isNotEmpty) return;

      final updated = await _backfillModelColumnImpl(db);
      await db.insert(GalleryDataSource._galleryMetaTable, {
        'key': key,
        'value': '$updated',
      });
      AppLogger.i(
        '[Migration] model column backfill v5 done: $updated rows updated',
        'GalleryDS',
      );
    } catch (e, stack) {
      // 迁移失败不阻止应用启动
      AppLogger.e(
        '[Migration] Failed to backfill model column',
        e,
        stack,
        'GalleryDS',
      );
    }
  }

  /// 使用与读取图片相同的解析规则，并同步更新依赖模型的搜索索引。
  Future<int> _backfillModelColumnImpl(Database db) async {
    const curatedByFull = {
      ImageModels.animeDiffusionV4Full: ImageModels.animeDiffusionV4Curated,
      ImageModels.animeDiffusionV45Full: ImageModels.animeDiffusionV45Curated,
      ImageModels.animeDiffusionV5Full: ImageModels.animeDiffusionV5Curated,
    };
    // LIKE 只选候选。提示词也可能含有指纹，最终以结构化元数据为准。
    final markers = ['curated', ...NaiImageMetadata.curatedModelHashes.keys];
    final variantHints = [
      for (final column in ['source', 'software', 'raw_json'])
        for (final marker in markers) "$column LIKE '%$marker%'",
    ].join(' OR ');
    final source = this as GalleryDataSource;
    var updated = 0;
    var afterId = 0;
    while (true) {
      final rows = await db.rawQuery(
        '''
        SELECT image_id, prompt, negative_prompt, model, sampler, version,
               NULLIF(source, '') AS source, NULLIF(software, '') AS software,
               raw_json
        FROM ${GalleryDataSource._metadataTable}
        WHERE image_id > ? AND has_metadata = 1 AND (
          ((model IS NULL OR model = '') AND
           (source LIKE '%Diffusion%' OR software LIKE '%Diffusion%'
            OR raw_json LIKE '%model_name%' OR raw_json LIKE '%model_hash%'
            OR raw_json LIKE '%Diffusion%'))
          OR (model IN (?, ?, ?) AND ($variantHints))
        )
        ORDER BY image_id LIMIT 500
        ''',
        [afterId, ...curatedByFull.keys],
      );
      if (rows.isEmpty) break;
      afterId = rows.last['image_id'] as int;

      final updates = <int, NaiImageMetadata>{};
      for (final row in rows) {
        final oldModel = row['model'] as String?;
        final metadata = NaiImageMetadata(
          model: oldModel == '' ? null : oldModel,
          prompt: row['prompt'] as String? ?? '',
          negativePrompt: row['negative_prompt'] as String? ?? '',
          sampler: row['sampler'] as String?,
          version: row['version'] as String?,
          source: row['source'] as String?,
          software: row['software'] as String?,
          rawJson: row['raw_json'] as String?,
        ).upgradeFromRawJsonIfNeeded();
        final model =
            metadata.model ??
            NaiImageMetadata.modelIdFromFingerprint(metadata.software);
        if (model == null || model == oldModel) continue;
        if (oldModel != null &&
            oldModel.isNotEmpty &&
            curatedByFull[oldModel] != model) {
          continue;
        }
        updates[row['image_id'] as int] = metadata.copyWith(model: model);
      }
      if (updates.isEmpty) continue;

      await db.transaction((txn) async {
        final batch = txn.batch();
        final ftsUpdates = <int, String>{};
        for (final entry in updates.entries) {
          final metadata = entry.value;
          final searchText = source._buildSearchablePromptText(metadata);
          batch.update(
            GalleryDataSource._metadataTable,
            {
              'model': metadata.model,
              'full_prompt_text': source._buildFullPromptText(metadata),
              'positive_prompt_text': searchText,
            },
            where: 'image_id = ?',
            whereArgs: [entry.key],
          );
          ftsUpdates[entry.key] = searchText;
        }
        await batch.commit(noResult: true);
        await source._batchUpdateFtsIndex(txn, ftsUpdates);
      });
      updated += updates.length;
    }
    return updated;
  }

  /// 迁移：收藏集成员补写进收藏表（按版本一次性）。
  ///
  /// 旧版本收藏集与心形收藏是两套独立系统：只进集合、未心形的图在
  /// 「收藏」根节点看不到、也无法批量移除。此迁移把
  /// `gallery_collection_items` 的 image_id 去重补写进 `gallery_favorites`
  ///（幂等 INSERT OR IGNORE，已有心形记录保留原 favorited_at），此后
  /// favorites 表即「收藏」根的全集（根=总收藏，子集=根的细分）。
  Future<void> _migrateCollectionMembersToFavorites(Database db) async {
    try {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS ${GalleryDataSource._galleryMetaTable} (
          key TEXT PRIMARY KEY,
          value TEXT
        )
      ''');
      final done = await db.rawQuery(
        "SELECT value FROM ${GalleryDataSource._galleryMetaTable} "
        "WHERE key = 'favorites_collection_members_v1'",
      );
      if (done.isNotEmpty) return;

      final now = DateTime.now().millisecondsSinceEpoch;
      final migrated = await db.rawUpdate(
        'INSERT OR IGNORE INTO ${GalleryDataSource._favoritesTable} '
        '(image_id, favorited_at) '
        'SELECT DISTINCT image_id, ? '
        'FROM ${GalleryDataSource._collectionItemsTable}',
        [now],
      );
      await db.insert(GalleryDataSource._galleryMetaTable, {
        'key': 'favorites_collection_members_v1',
        'value': '$migrated',
      });
      // 收藏缓存可能已被旧数据预热，迁移后强制重载
      (this as GalleryDataSource)._favoritesLoaded = false;
      AppLogger.i(
        '[Migration] favorites collection-members backfill done: +$migrated',
        'GalleryDS',
      );
    } catch (e, stack) {
      // 迁移失败不阻止应用启动（不落标记：下次启动重试）
      AppLogger.e(
        '[Migration] Failed to backfill favorites from collection members',
        e,
        stack,
        'GalleryDS',
      );
    }
  }

  /// 迁移：清理冗余毒瘤索引并执行一次 ANALYZE（按版本一次性）。
  ///
  /// 旧索引 `idx_gallery_images_composite` 与 `idx_gallery_images_is_deleted`
  /// 前导列为区分度极差的 `is_deleted`，导致 SQLite 优化器在 IN 查询时
  /// 放弃主键与唯一索引转为全扫 4.8 万行。
  /// 删除后其能力由部分索引 `idx_gallery_images_favorite` 与 `idx_gallery_images_modified_at`
  /// 覆盖。DROP 后执行一次 `ANALYZE` 刷新统计信息（写入 gallery_meta 避免重复执行）。
  Future<void> _migrateDropRedundantIndexesAndAnalyze(Database db) async {
    try {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS ${GalleryDataSource._galleryMetaTable} (
          key TEXT PRIMARY KEY,
          value TEXT
        )
      ''');
      final done = await db.rawQuery(
        "SELECT value FROM ${GalleryDataSource._galleryMetaTable} "
        "WHERE key = 'drop_redundant_indexes_analyze_v1'",
      );
      if (done.isNotEmpty) return;

      await db.execute('DROP INDEX IF EXISTS idx_gallery_images_composite');
      await db.execute('DROP INDEX IF EXISTS idx_gallery_images_is_deleted');
      await db.execute('ANALYZE');

      final now = DateTime.now().millisecondsSinceEpoch;
      await db.insert(GalleryDataSource._galleryMetaTable, {
        'key': 'drop_redundant_indexes_analyze_v1',
        'value': '$now',
      });
      AppLogger.i(
        '[Migration] Dropped redundant gallery indexes and executed ANALYZE',
        'GalleryDS',
      );
    } catch (e, stack) {
      // 迁移失败不阻止应用启动（不落标记：下次启动重试）
      AppLogger.e(
        '[Migration] Failed to drop redundant indexes or execute ANALYZE',
        e,
        stack,
        'GalleryDS',
      );
    }
  }

  /// 迁移：补齐派生检索列，统一正向文字与查询的权重／空白表示。
  ///
  /// 历史原因：搜索框命中源里混入主/角色负面提示词，搜画面词会带出
  /// UC 常驻词（worst quality、watermark 等）匹配的无关图。此迁移后
  /// FTS 索引与 LIKE 可搜列统一走 positive_prompt_text（主提示词 +
  /// 角色正向 + model/sampler/software/source/version），
  /// prompt、raw_json、full_prompt_text 等原始字段保持。
  ///
  /// 分批读取原始列与角色 JSON，复用新写入的检索文本构建器，再重建 FTS。
  /// v2 标记支持旧库升级一次；中途失败不落标记，下次启动重试。
  Future<void> _migratePositiveOnlySearchText(Database db) async {
    try {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS ${GalleryDataSource._galleryMetaTable} (
          key TEXT PRIMARY KEY,
          value TEXT
        )
      ''');
      final done = await db.rawQuery(
        "SELECT value FROM ${GalleryDataSource._galleryMetaTable} "
        "WHERE key = 'positive_search_text_v2'",
      );
      if (done.isNotEmpty) return;

      // 1. 列缺失则补列（CREATE TABLE 对新库已含，老库靠这里幂等补齐）
      final tableInfo = await db.rawQuery(
        'PRAGMA table_info(${GalleryDataSource._metadataTable})',
      );
      final hasColumn = tableInfo.any(
        (col) => col['name'] == 'positive_prompt_text',
      );
      if (!hasColumn) {
        await db.execute(
          'ALTER TABLE ${GalleryDataSource._metadataTable} '
          "ADD COLUMN positive_prompt_text TEXT NOT NULL DEFAULT ''",
        );
        AppLogger.i(
          '[Migration] positive_prompt_text column added',
          'GalleryDS',
        );
      }

      // Reuse the writer's text builder for legacy and new rows alike. Pages
      // keep this one-time repair bounded for a large existing library.
      final source = this as GalleryDataSource;
      int? afterId;
      var charPatched = 0;
      while (true) {
        final rows = await db.query(
          GalleryDataSource._metadataTable,
          columns: [
            'image_id',
            'prompt',
            'raw_json',
            'model',
            'sampler',
            'software',
            'source',
            'version',
          ],
          where: afterId == null ? null : 'image_id > ?',
          whereArgs: afterId == null ? null : [afterId],
          orderBy: 'image_id',
          limit: 500,
        );
        if (rows.isEmpty) break;
        final batch = db.batch();
        for (final row in rows) {
          var metadata = NaiImageMetadata(
            prompt: row['prompt'] as String? ?? '',
            model: row['model'] as String?,
            sampler: row['sampler'] as String?,
            software: row['software'] as String?,
            source: row['source'] as String?,
            version: row['version'] as String?,
          );
          final raw = row['raw_json'] as String?;
          if (raw != null && raw.contains('char_captions')) {
            final parsed = NovelAiParser().parse({'Comment': raw});
            if (parsed != null && parsed.hasCharacters) {
              metadata = parsed;
              charPatched++;
            }
          }
          batch.update(
            GalleryDataSource._metadataTable,
            {
              'positive_prompt_text': source._buildSearchablePromptText(
                metadata,
              ),
            },
            where: 'image_id = ?',
            whereArgs: [row['image_id']],
          );
        }
        await batch.commit(noResult: true);
        afterId = rows.last['image_id'] as int;
      }

      // 4. 整体重建 FTS 为正向口径
      await db.execute('DELETE FROM ${GalleryDataSource._ftsIndexTable}');
      await db.execute('''
        INSERT INTO ${GalleryDataSource._ftsIndexTable} (image_id, prompt_text)
        SELECT image_id, positive_prompt_text
        FROM ${GalleryDataSource._metadataTable}
        WHERE positive_prompt_text != ''
      ''');

      await db.insert(GalleryDataSource._galleryMetaTable, {
        'key': 'positive_search_text_v2',
        'value': '${DateTime.now().millisecondsSinceEpoch}',
      });
      (this as GalleryDataSource)._markDataChanged();
      AppLogger.i(
        '[Migration] positive_prompt_text backfilled and FTS rebuilt '
            '($charPatched char-caption rows reparsed)',
        'GalleryDS',
      );
    } catch (e, stack) {
      // 迁移失败不阻止应用启动（不落标记：下次启动重试）
      AppLogger.e(
        '[Migration] Failed to build positive-only search text',
        e,
        stack,
        'GalleryDS',
      );
    }
  }

  Future<void> _createImagesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${GalleryDataSource._imagesTable} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        file_path TEXT NOT NULL UNIQUE,
        file_name TEXT NOT NULL,
        file_size INTEGER NOT NULL DEFAULT 0,
        width INTEGER,
        height INTEGER,
        aspect_ratio REAL,
        modified_at INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        indexed_at INTEGER NOT NULL,
        last_scanned_at INTEGER,
        date_ymd INTEGER NOT NULL DEFAULT 0,
        resolution_key TEXT,
        metadata_status INTEGER NOT NULL DEFAULT 2,
        is_favorite INTEGER NOT NULL DEFAULT 0,
        is_deleted INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 核心索引：按修改时间排序（主查询）
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_images_modified_at
      ON ${GalleryDataSource._imagesTable}(modified_at DESC)
    ''');

    // 核心索引：按创建时间排序
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_images_created_at
      ON ${GalleryDataSource._imagesTable}(created_at DESC)
    ''');

    // 核心索引：按 ID 主键查询
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_images_id_deleted
      ON ${GalleryDataSource._imagesTable}(id) WHERE is_deleted = 0
    ''');

    // 核心索引：按日期分组
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_images_date_ymd
      ON ${GalleryDataSource._imagesTable}(date_ymd DESC) WHERE is_deleted = 0
    ''');

    // 核心索引：收藏过滤
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_images_favorite
      ON ${GalleryDataSource._imagesTable}(is_favorite, modified_at DESC) WHERE is_deleted = 0
    ''');

    // 核心索引：元数据状态过滤
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_images_metadata_status
      ON ${GalleryDataSource._imagesTable}(metadata_status) WHERE is_deleted = 0
    ''');

    // 核心索引：画廊扫描性能优化 - 文件路径
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_images_file_path
      ON ${GalleryDataSource._imagesTable}(file_path) WHERE is_deleted = 0
    ''');
  }

  /// 迁移：添加 last_scanned_at 列（如果缺失）
  Future<void> _migrateAddLastScannedAt(Database db) async {
    try {
      // 检查列是否存在
      final tableInfo = await db.rawQuery(
        'PRAGMA table_info(${GalleryDataSource._imagesTable})',
      );
      final hasColumn = tableInfo.any(
        (col) => col['name'] == 'last_scanned_at',
      );

      if (!hasColumn) {
        AppLogger.i(
          '[Migration] Adding last_scanned_at column to ${GalleryDataSource._imagesTable}',
          'GalleryDS',
        );
        await db.execute(
          'ALTER TABLE ${GalleryDataSource._imagesTable} ADD COLUMN last_scanned_at INTEGER',
        );
        AppLogger.i(
          '[Migration] last_scanned_at column added successfully',
          'GalleryDS',
        );
      } else {
        AppLogger.d(
          '[Migration] last_scanned_at column already exists',
          'GalleryDS',
        );
      }
    } catch (e, stack) {
      AppLogger.e(
        '[Migration] Failed to add last_scanned_at column',
        e,
        stack,
        'GalleryDS',
      );
      // 迁移失败不应该阻止应用启动
    }
  }

  /// 迁移：添加 is_nsfw 列（如果缺失）
  Future<void> _migrateAddIsNsfw(Database db) async {
    try {
      final tableInfo = await db.rawQuery(
        'PRAGMA table_info(${GalleryDataSource._metadataTable})',
      );
      final hasColumn = tableInfo.any((col) => col['name'] == 'is_nsfw');

      if (!hasColumn) {
        AppLogger.i(
          '[Migration] Adding is_nsfw column to ${GalleryDataSource._metadataTable}',
          'GalleryDS',
        );
        await db.execute(
          'ALTER TABLE ${GalleryDataSource._metadataTable} '
          'ADD COLUMN is_nsfw INTEGER NOT NULL DEFAULT 0',
        );
        AppLogger.i(
          '[Migration] is_nsfw column added successfully',
          'GalleryDS',
        );
      }
    } catch (e, stack) {
      AppLogger.e(
        '[Migration] Failed to add is_nsfw column',
        e,
        stack,
        'GalleryDS',
      );
      // 迁移失败不应该阻止应用启动
    }
  }

  Future<void> _createMetadataTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${GalleryDataSource._metadataTable} (
        image_id INTEGER PRIMARY KEY,
        prompt TEXT NOT NULL DEFAULT '',
        negative_prompt TEXT NOT NULL DEFAULT '',
        seed INTEGER,
        sampler TEXT,
        steps INTEGER,
        cfg_scale REAL,
        width INTEGER,
        height INTEGER,
        model TEXT,
        smea INTEGER NOT NULL DEFAULT 0,
        smea_dyn INTEGER NOT NULL DEFAULT 0,
        noise_schedule TEXT,
        cfg_rescale REAL,
        uc_preset INTEGER,
        quality_toggle INTEGER NOT NULL DEFAULT 0,
        is_img2img INTEGER NOT NULL DEFAULT 0,
        strength REAL,
        noise REAL,
        software TEXT,
        source TEXT,
        version TEXT,
        raw_json TEXT,
        has_metadata INTEGER NOT NULL DEFAULT 0,
        is_nsfw INTEGER NOT NULL DEFAULT 0,
        full_prompt_text TEXT NOT NULL DEFAULT '',
        positive_prompt_text TEXT NOT NULL DEFAULT '',
        vibe_encoding TEXT,
        vibe_strength REAL,
        vibe_info_extracted REAL,
        vibe_source_type TEXT,
        has_vibe INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (image_id) REFERENCES ${GalleryDataSource._imagesTable}(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_metadata_model
      ON ${GalleryDataSource._metadataTable}(model) WHERE model IS NOT NULL AND model != ''
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_metadata_sampler
      ON ${GalleryDataSource._metadataTable}(sampler) WHERE sampler IS NOT NULL AND sampler != ''
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_metadata_seed
      ON ${GalleryDataSource._metadataTable}(seed)
    ''');

    // 新增索引：全文搜索优化
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_metadata_prompt
      ON ${GalleryDataSource._metadataTable}(prompt) WHERE prompt IS NOT NULL AND prompt != ''
    ''');
  }

  Future<void> _createFavoritesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${GalleryDataSource._favoritesTable} (
        image_id INTEGER PRIMARY KEY,
        favorited_at INTEGER NOT NULL,
        FOREIGN KEY (image_id) REFERENCES ${GalleryDataSource._imagesTable}(id) ON DELETE CASCADE
      )
    ''');

    // 新增索引：收藏时间排序
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_favorites_time
      ON ${GalleryDataSource._favoritesTable}(favorited_at DESC)
    ''');
  }

  Future<void> _createTagsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${GalleryDataSource._tagsTable} (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL UNIQUE,
        category TEXT,
        usage_count INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_tags_name
      ON ${GalleryDataSource._tagsTable}(name)
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_tags_category
      ON ${GalleryDataSource._tagsTable}(category)
    ''');

    // 新增索引：使用频次排序
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_tags_usage
      ON ${GalleryDataSource._tagsTable}(usage_count DESC)
    ''');
  }

  Future<void> _createImageTagsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${GalleryDataSource._imageTagsTable} (
        image_id INTEGER NOT NULL,
        tag_id TEXT NOT NULL,
        PRIMARY KEY (image_id, tag_id),
        FOREIGN KEY (image_id) REFERENCES ${GalleryDataSource._imagesTable}(id) ON DELETE CASCADE,
        FOREIGN KEY (tag_id) REFERENCES ${GalleryDataSource._tagsTable}(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_image_tags_tag_id
      ON ${GalleryDataSource._imageTagsTable}(tag_id)
    ''');
  }

  Future<void> _createScanLogsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${GalleryDataSource._scanLogsTable} (
        id TEXT PRIMARY KEY,
        started_at INTEGER NOT NULL,
        completed_at INTEGER,
        total_files INTEGER NOT NULL DEFAULT 0,
        processed_files INTEGER NOT NULL DEFAULT 0,
        new_files INTEGER NOT NULL DEFAULT 0,
        updated_files INTEGER NOT NULL DEFAULT 0,
        failed_files INTEGER NOT NULL DEFAULT 0,
        error_message TEXT,
        scan_path TEXT
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_scan_logs_started_at
      ON ${GalleryDataSource._scanLogsTable}(started_at DESC)
    ''');
  }

  Future<void> _createFtsIndexTable(Database db) async {
    await db.execute('''
      CREATE VIRTUAL TABLE IF NOT EXISTS ${GalleryDataSource._ftsIndexTable} USING fts5(
        image_id UNINDEXED,
        prompt_text,
        tokenize = 'porter'
      )
    ''');
  }

  /// 收藏集表（链接式：只存 image_id 成员关系，不复制文件）
  ///
  /// 层级模型：parent_id 指向父节点（NULL=收藏根级平铺，与历史行为一致）；
  /// is_folder=1 为纯组织节点，不参与成员关系。老库两列缺失由
  /// [_migrateAddCollectionHierarchy] 幂等补齐，既有行全部留在根级。
  Future<void> _createCollectionsTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${GalleryDataSource._collectionsTable} (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        parent_id TEXT,
        is_folder INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${GalleryDataSource._collectionItemsTable} (
        collection_id TEXT NOT NULL,
        image_id INTEGER NOT NULL,
        added_at INTEGER NOT NULL,
        PRIMARY KEY (collection_id, image_id),
        FOREIGN KEY (collection_id)
          REFERENCES ${GalleryDataSource._collectionsTable}(id) ON DELETE CASCADE,
        FOREIGN KEY (image_id)
          REFERENCES ${GalleryDataSource._imagesTable}(id) ON DELETE CASCADE
      )
    ''');

    // 按图反查成员关系的索引（卡片菜单/过滤）
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_gallery_collection_items_image_id
      ON ${GalleryDataSource._collectionItemsTable}(image_id)
    ''');
  }

  /// 迁移：收藏集表补 parent_id / is_folder 列（如果缺失）
  ///
  /// ALTER TABLE ADD COLUMN 幂等；既有行 parent_id=NULL（收藏根级平铺，
  /// 行为与升级前一致）、is_folder=0（普通收藏集）。
  Future<void> _migrateAddCollectionHierarchy(Database db) async {
    try {
      final tableInfo = await db.rawQuery(
        'PRAGMA table_info(${GalleryDataSource._collectionsTable})',
      );
      final columnNames = tableInfo
          .map((col) => col['name'] as String?)
          .whereType<String>()
          .toSet();

      if (!columnNames.contains('parent_id')) {
        await db.execute(
          'ALTER TABLE ${GalleryDataSource._collectionsTable} '
          'ADD COLUMN parent_id TEXT',
        );
        AppLogger.i(
          '[Migration] Added parent_id column to '
              '${GalleryDataSource._collectionsTable}',
          'GalleryDS',
        );
      }
      if (!columnNames.contains('is_folder')) {
        await db.execute(
          'ALTER TABLE ${GalleryDataSource._collectionsTable} '
          'ADD COLUMN is_folder INTEGER NOT NULL DEFAULT 0',
        );
        AppLogger.i(
          '[Migration] Added is_folder column to '
              '${GalleryDataSource._collectionsTable}',
          'GalleryDS',
        );
      }
    } catch (e, stack) {
      // 迁移失败不阻止应用启动
      AppLogger.e(
        '[Migration] Failed to add collection hierarchy columns',
        e,
        stack,
        'GalleryDS',
      );
    }
  }

  @override
  Future<DataSourceHealth> doCheckHealth() async {
    return await execute('doCheckHealth', (db) async {
      final source = this as GalleryDataSource;
      final tables = [
        GalleryDataSource._imagesTable,
        GalleryDataSource._metadataTable,
        GalleryDataSource._favoritesTable,
        GalleryDataSource._tagsTable,
        GalleryDataSource._imageTagsTable,
        GalleryDataSource._scanLogsTable,
        GalleryDataSource._ftsIndexTable,
        GalleryDataSource._collectionsTable,
        GalleryDataSource._collectionItemsTable,
      ];

      final missingTables = <String>[];

      for (final table in tables) {
        final result = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
          [table],
        );
        if (result.isEmpty) {
          missingTables.add(table);
        }
      }

      if (missingTables.isNotEmpty) {
        return DataSourceHealth(
          status: HealthStatus.corrupted,
          message: 'Missing tables: ${missingTables.join(', ')}',
          details: {'missingTables': missingTables},
          timestamp: DateTime.now(),
        );
      }

      for (final table in tables) {
        await db.rawQuery('SELECT 1 FROM $table LIMIT 1');
      }

      final imageCount = await _getTableCount(
        db,
        GalleryDataSource._imagesTable,
      );
      final metadataCount = await _getTableCount(
        db,
        GalleryDataSource._metadataTable,
      );
      final tagCount = await _getTableCount(db, GalleryDataSource._tagsTable);

      return DataSourceHealth(
        status: HealthStatus.healthy,
        message: 'Gallery data source is healthy',
        details: {
          'imageCount': imageCount,
          'metadataCount': metadataCount,
          'tagCount': tagCount,
          'imageCacheSize': source._imageCache.size,
          'queryCacheSize': source._queryCache.size,
          'cacheHitRate': {
            'image': source._imageCache.hitRate,
            'query': source._queryCache.hitRate,
          },
          'slowQueryCount': source._slowQueryLogs.length,
        },
        timestamp: DateTime.now(),
      );
    });
  }

  Future<int> _getTableCount(dynamic db, String tableName) async {
    try {
      final result = await db.rawQuery(
        'SELECT COUNT(*) as count FROM $tableName',
      );
      return (result.first['count'] as num?)?.toInt() ?? 0;
    } catch (e) {
      return 0;
    }
  }

  @override
  Future<void> doClear() async {
    (this as GalleryDataSource).clearCache();
    AppLogger.i('Gallery data source cleared', 'GalleryDS');
  }

  @override
  Future<void> doRestore() async {
    (this as GalleryDataSource).clearCache();
    AppLogger.i('Gallery data source ready for restore', 'GalleryDS');
  }
}
