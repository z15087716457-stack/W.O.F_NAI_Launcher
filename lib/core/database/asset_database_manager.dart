import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:nai_launcher/core/utils/app_support_directory.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../utils/app_bundle_paths.dart';
import '../utils/app_logger.dart';
import 'dictionary_data_store.dart';

class AssetDatabaseManager {
  static final AssetDatabaseManager _instance = AssetDatabaseManager._();
  static AssetDatabaseManager get instance => _instance;

  AssetDatabaseManager._();

  static const String tagCatalogDb = 'tag_catalog.db';
  static const String cooccurrenceDb = 'cooccurrence.db';
  static const String tagWikiDb = 'tag_wiki.db';
  static const String tagSemanticsDb = 'tag_semantics.db';
  static const String _manifestAsset = 'assets/databases/manifest.json';

  String? _tagCatalogDbPath;
  late Map<String, dynamic> _databases;
  late Directory _assetDbDir;
  Future<String>? _cooccurrenceInstallation;
  bool _cooccurrenceInstalled = false;
  String? _tagWikiDbPath;
  Future<String>? _wikiInstallation;
  String? _tagSemanticsDbPath;
  Future<String>? _semanticsInstallation;
  DictionaryDataStore? _dictionaryStore;
  static Future<void>? _initialization;
  static bool _initialized = false;

  String get tagCatalogDbPath =>
      _dictionaryStore?.activePath(DictionaryKind.tags) ??
      _requirePath(_tagCatalogDbPath);
  Future<DictionaryDataStore> dictionaryStore() async {
    await initialize();
    return _dictionaryStore!;
  }

  String get cooccurrenceDbPath => p.join(_assetDbDir.path, cooccurrenceDb);

  static Future<void> initialize() {
    if (_initialized) return Future.value();
    return _initialization ??= _initialize()
        .then((_) {
          _initialized = true;
        })
        .whenComplete(() {
          _initialization = null;
        });
  }

  @visibleForTesting
  static void resetForTesting() {
    _initialized = false;
    _initialization = null;
    _instance._tagCatalogDbPath = null;
    _instance._cooccurrenceInstallation = null;
    _instance._cooccurrenceInstalled = false;
    _instance._tagWikiDbPath = null;
    _instance._wikiInstallation = null;
    _instance._tagSemanticsDbPath = null;
    _instance._semanticsInstallation = null;
    _instance._dictionaryStore = null;
  }

  // Wiki、语义与共现库只在首次查询时安装，共用启动时读取的清单。
  Future<String> _installOnDemand(
    String name,
    Map<String, Set<String>> tables,
  ) async {
    final target = p.join(_assetDbDir.path, name);
    await _install(
      fileName: name,
      targetPath: target,
      metadata: _databases[name] as Map<String, dynamic>,
      requiredTables: tables,
    );
    return target;
  }

  Future<String> ensureCooccurrenceDb() async {
    await initialize();
    if (_cooccurrenceInstalled) return cooccurrenceDbPath;
    return _cooccurrenceInstallation ??=
        _installOnDemand(cooccurrenceDb, const {
              'cooccurrences': {'tag1', 'tag2', 'count'},
            })
            .then((path) {
              _cooccurrenceInstalled = true;
              return path;
            })
            .whenComplete(() => _cooccurrenceInstallation = null);
  }

  Future<String> ensureTagWikiDb() async {
    if (_tagWikiDbPath case final path?) {
      return _dictionaryStore?.activePath(DictionaryKind.wiki) ?? path;
    }
    await initialize();
    return _wikiInstallation ??= _installWiki().whenComplete(() {
      _wikiInstallation = null;
    });
  }

  Future<String> _installWiki() async {
    final targetPath = await _installOnDemand(tagWikiDb, const {
      'metadata': {'key', 'value'},
      'wiki_pages': {'tag', 'body', 'source_url'},
    });
    _tagWikiDbPath = targetPath;
    return _dictionaryStore!.resolve(DictionaryKind.wiki, targetPath);
  }

  /// Independent Chinese profiles for the forthcoming tag retrieval engine.
  /// Opening this data never replaces the catalog, Wiki or existing RAG index.
  Future<String> ensureTagSemanticsDb() async {
    if (_tagSemanticsDbPath case final path?) return path;
    await initialize();
    return _semanticsInstallation ??= _installSemantics().whenComplete(() {
      _semanticsInstallation = null;
    });
  }

  Future<String> _installSemantics() async {
    return _tagSemanticsDbPath = await _installOnDemand(tagSemanticsDb, const {
      'metadata': {'key', 'value'},
      'tag_semantics': {
        'tag',
        'synonyms_zh',
        'core_zh',
        'summary_zh',
        'category',
        'source_post_count',
        'sensitive',
        'source_row',
        'source_row_sha256',
      },
    });
  }

  static Future<void> _initialize() async {
    final appDir = await getApplicationSupportDirectory();
    final assetDbDir = Directory(p.join(appDir.path, 'asset_databases'));
    await assetDbDir.create(recursive: true);

    final manifest =
        jsonDecode(await rootBundle.loadString(_manifestAsset))
            as Map<String, dynamic>;
    final databases = manifest['databases'] as Map<String, dynamic>;

    _instance._databases = databases;
    _instance._assetDbDir = assetDbDir;
    final catalogPath = p.join(assetDbDir.path, tagCatalogDb);
    await _install(
      fileName: tagCatalogDb,
      targetPath: catalogPath,
      metadata: Map<String, dynamic>.from(databases[tagCatalogDb] as Map),
      requiredTables: const {
        'metadata': {'key', 'value'},
        'tags': {'id', 'name', 'category', 'post_count'},
        'aliases': {'id', 'tag_id', 'alias'},
        'tag_search': {'term', 'search_key', 'tag_id', 'kind'},
      },
    );
    _instance._tagCatalogDbPath = catalogPath;
    final store = _instance._dictionaryStore = DictionaryDataStore(
      Directory(p.join(appDir.path, 'dictionary_updates')),
    );
    await store.resolve(DictionaryKind.tags, catalogPath);
    await _migrateLegacyAutocompleteData(appDir, assetDbDir);

    await _removeLegacyTranslationDatabase(assetDbDir);
    AppLogger.i('Asset databases initialized', 'AssetDatabaseManager');
  }

  /// Windows 包中的数据库已是独立文件，直接复制可避免整库进入 Dart 堆。
  @visibleForTesting
  static Future<void> extractDatabase(
    String fileName,
    File destination, {
    required String? windowsDirectory,
  }) async {
    final asset = 'assets/databases/$fileName';
    if (windowsDirectory != null) {
      final source = File(
        p.join(windowsDirectory, 'data', 'flutter_assets', asset),
      );
      if (await source.exists()) {
        await source.copy(destination.path);
        return;
      }
    }
    final bytes = await rootBundle.load(asset);
    await destination.writeAsBytes(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      flush: true,
    );
  }

  static Future<void> _install({
    required String fileName,
    required String targetPath,
    required Map<String, dynamic> metadata,
    required Map<String, Set<String>> requiredTables,
  }) async {
    final expectedHash = metadata['sha256'] as String;
    final target = File(targetPath);
    final state = File('$targetPath.install.json');
    var existingUsable = false;
    if (await target.exists()) {
      try {
        final stat = await target.stat();
        if (stat.size == metadata['size'] &&
            await _stateMatches(state, expectedHash, stat)) {
          return;
        }
        final matches =
            stat.size == metadata['size'] &&
            (await sha256.bind(target.openRead()).first).toString() ==
                expectedHash;
        await _validateDatabase(
          target.path,
          requiredTables: requiredTables,
          expectedSchemaVersion: matches
              ? metadata['schemaVersion'] as int?
              : null,
          expectedDataVersion: matches
              ? metadata['dataVersion'] as String?
              : null,
        );
        existingUsable = true;
        if (matches) {
          await _writeInstallState(state, metadata, await target.stat());
          return;
        }
      } catch (error) {
        AppLogger.w(
          'Existing $fileName is not usable and will be replaced: $error',
          'AssetDatabaseManager',
        );
        existingUsable = false;
      }
    }

    final temp = File('$targetPath.installing');
    final backup = File('$targetPath.backup');
    await temp.deleteIfExists();
    try {
      await extractDatabase(
        fileName,
        temp,
        windowsDirectory: Platform.isWindows
            ? AppBundlePaths.executableDirectory
            : null,
      );
      final actualHash = await sha256.bind(temp.openRead()).first;
      if (actualHash.toString() != expectedHash) {
        throw StateError('$fileName SHA256 mismatch');
      }
      await _validateDatabase(
        temp.path,
        requiredTables: requiredTables,
        expectedSchemaVersion: metadata['schemaVersion'] as int?,
        expectedDataVersion: metadata['dataVersion'] as String?,
      );

      await backup.deleteIfExists();
      if (await target.exists()) await target.rename(backup.path);
      try {
        await temp.rename(target.path);
        await _writeInstallState(state, metadata, await target.stat());
        await backup.deleteIfExists();
      } catch (_) {
        await target.deleteIfExists();
        if (await backup.exists()) await backup.rename(target.path);
        rethrow;
      }
    } catch (error, stack) {
      AppLogger.e(
        'Failed to install $fileName; keeping previous database',
        error,
        stack,
        'AssetDatabaseManager',
      );
      if (!existingUsable) rethrow;
    } finally {
      await temp.deleteIfExists();
    }
  }

  static Future<void> _validateDatabase(
    String path, {
    required Map<String, Set<String>> requiredTables,
    int? expectedSchemaVersion,
    String? expectedDataVersion,
  }) async {
    final file = File(path);
    final header = await file
        .openRead(0, 16)
        .fold<List<int>>(<int>[], (bytes, chunk) => bytes..addAll(chunk));
    if (!ascii.decode(header).startsWith('SQLite format 3')) {
      throw StateError('Invalid SQLite header: $path');
    }

    final db = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    try {
      for (final entry in requiredTables.entries) {
        final table = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE (type='table' OR type='view') AND name=?",
          [entry.key],
        );
        if (table.isEmpty) throw StateError('Missing table ${entry.key}');
        final columns = await db.rawQuery('PRAGMA table_info("${entry.key}")');
        final names = columns.map((row) => row['name'] as String).toSet();
        if (!names.containsAll(entry.value)) {
          throw StateError('Invalid columns for ${entry.key}: $names');
        }
      }
      final quickCheck = await db.rawQuery('PRAGMA quick_check');
      if (quickCheck.first.values.first != 'ok') {
        throw StateError('SQLite quick_check failed: $quickCheck');
      }
      if (expectedSchemaVersion != null &&
          requiredTables.containsKey('metadata')) {
        final metadata = await db.rawQuery(
          'SELECT key, value FROM metadata WHERE key IN (?, ?)',
          ['schema_version', 'data_version'],
        );
        final values = {
          for (final row in metadata)
            row['key'] as String: row['value'] as String,
        };
        if (values['schema_version'] != '$expectedSchemaVersion' ||
            values['data_version'] != expectedDataVersion) {
          throw StateError('Catalog metadata does not match manifest');
        }
      }
    } finally {
      await db.close();
    }
  }

  static Future<void> _writeInstallState(
    File state,
    Map<String, dynamic> metadata,
    FileStat stat,
  ) => state.writeAsString(
    jsonEncode({
      ...metadata,
      'size': stat.size,
      'modified': stat.modified.microsecondsSinceEpoch,
    }),
    encoding: utf8,
    flush: true,
  );

  static Future<bool> _stateMatches(
    File state,
    String hash,
    FileStat stat,
  ) async {
    try {
      if (!await state.exists()) return false;
      final data =
          jsonDecode(await state.readAsString()) as Map<String, dynamic>;
      return data['sha256'] == hash &&
          data['size'] == stat.size &&
          data['modified'] == stat.modified.microsecondsSinceEpoch;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _removeLegacyTranslationDatabase(Directory dir) async {
    for (final suffix in ['', '.version', '.install.json', '.backup']) {
      await File(p.join(dir.path, 'translation.db$suffix')).deleteIfExists();
    }
  }

  static Future<void> _migrateLegacyAutocompleteData(
    Directory appDir,
    Directory assetDbDir,
  ) async {
    final marker = File(p.join(assetDbDir.path, '.autocomplete-v1-migrated'));
    if (await marker.exists()) return;
    await _removeLegacyTranslationDatabase(assetDbDir);
    final runtimeDb = p.join(appDir.path, 'databases', 'danbooru.db');
    final runtimeDbFile = File(runtimeDb);
    if (await runtimeDbFile.exists()) {
      final db = await databaseFactoryFfi.openDatabase(
        runtimeDb,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        // danbooru.db also stores the local gallery. Only the obsolete tag
        // cache is disposable during the autocomplete migration.
        await db.execute('DROP TABLE IF EXISTS danbooru_tags');
      } finally {
        await db.close();
      }
    }
    await File('$runtimeDb.version').deleteIfExists();
    await marker.writeAsString(
      DateTime.now().toUtc().toIso8601String(),
      encoding: utf8,
      flush: true,
    );
  }

  Future<Database> openTagCatalogDatabase() async {
    await AssetDatabaseManager.initialize();
    return _openReadOnlyDatabase(tagCatalogDbPath, 'tag catalog');
  }

  Future<Database> openCooccurrenceDatabase() async {
    return _openReadOnlyDatabase(await ensureCooccurrenceDb(), 'cooccurrence');
  }

  Future<Database> _openReadOnlyDatabase(String path, String name) async {
    AppLogger.d('Opening $name database (read-only): $path');
    return databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
  }

  Future<bool> checkDatabasesExist() async =>
      await File(tagCatalogDbPath).exists() &&
      (!_cooccurrenceInstalled || await File(cooccurrenceDbPath).exists());

  Future<Map<String, dynamic>> getDatabaseInfo() async {
    Future<Map<String, dynamic>> info(String path) async {
      final file = File(path);
      return {
        'path': path,
        'exists': await file.exists(),
        'size': await file.exists() ? await file.length() : 0,
      };
    }

    return {
      'tagCatalog': await info(tagCatalogDbPath),
      'cooccurrence': await info(cooccurrenceDbPath),
    };
  }

  static String _requirePath(String? path) {
    if (path == null) {
      throw StateError('AssetDatabaseManager is not initialized');
    }
    return path;
  }
}

extension on File {
  Future<void> deleteIfExists() async {
    if (await exists()) await delete();
  }
}
