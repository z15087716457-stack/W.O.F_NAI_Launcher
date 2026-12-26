import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/pill_workspace_storage.dart';
import 'package:nai_launcher/core/utils/hive_storage_helper.dart';
import 'package:nai_launcher/data/models/prompt_block/pill_document.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../../helpers/app_logger_test_isolation.dart';

class _IsolatedMigrationPaths extends PathProviderPlatform {
  _IsolatedMigrationPaths(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      p.join(root, 'documents');

  @override
  Future<String?> getApplicationSupportPath() async =>
      p.join(root, 'roaming', 'com.example', 'nai_launcher');

  @override
  Future<String?> getTemporaryPath() async => p.join(root, 'temp');
}

class _CopyFaultFile implements File {
  _CopyFaultFile(this.inner, this.mode, this.nativeZone);

  final File inner;
  final String mode;
  final Zone nativeZone;

  @override
  String get path => inner.path;

  @override
  Future<bool> exists() => inner.exists();

  @override
  FileStat statSync() => inner.statSync();

  @override
  Future<int> length() => inner.length();

  @override
  Stream<List<int>> openRead([int? start, int? end]) =>
      inner.openRead(start, end);

  @override
  Future<File> copy(String target) async {
    final file = nativeZone.run(() => File(target));
    await file.writeAsBytes(const [0]);
    if (mode == 'partial') {
      throw const FileSystemException('injected partial copy');
    }
    return file; // Silent corruption must also fail SHA-256 verification.
  }

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) =>
      inner.delete(recursive: recursive);

  @override
  dynamic noSuchMethod(Invocation call) => super.noSuchMethod(call);
}

class _SourceDirectory implements Directory {
  _SourceDirectory(this.inner, this.sourcePath, this.mode, this.nativeZone);

  final Directory inner;
  final String sourcePath;
  final String mode;
  final Zone nativeZone;

  @override
  String get path => inner.path;

  @override
  Future<bool> exists() => inner.exists();

  @override
  Future<Directory> create({bool recursive = false}) =>
      inner.create(recursive: recursive);

  @override
  Future<Directory> createTemp([String? prefix]) => inner.createTemp(prefix);

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) =>
      inner.delete(recursive: recursive);

  @override
  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) => inner
      .list(recursive: recursive, followLinks: followLinks)
      .map(
        (entity) => entity is File && p.equals(entity.path, sourcePath)
            ? _CopyFaultFile(entity, mode, nativeZone)
            : entity,
      );

  @override
  dynamic noSuchMethod(Invocation call) => super.noSuchMethod(call);
}

Future<void> _safeDeleteDir(Directory? dir) async {
  if (dir == null || !await dir.exists()) return;
  try {
    await dir.delete(recursive: true);
  } on FileSystemException {
    await Future<void>.delayed(const Duration(milliseconds: 150));
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } on FileSystemException {
      // Windows handle release delay; temp dir stays harmless.
    }
  }
}

Future<File> _writePillBox(Directory hiveDir, String promptText) async {
  await hiveDir.create(recursive: true);
  Hive.init(hiveDir.path);
  final box = await Hive.openBox<String>(PillWorkspaceStorage.boxName);
  try {
    await PillWorkspaceStorage().persist(
      PillScopes.main,
      PillDocument(text: promptText, instances: const {}),
    );
  } finally {
    await box.close();
    await Hive.close();
  }
  return File(p.join(hiveDir.path, '${PillWorkspaceStorage.boxName}.hive'));
}

Future<File> _createEmptyPlaceholderBox(
  Directory hiveDir,
  String boxName,
) async {
  await hiveDir.create(recursive: true);
  Hive.init(hiveDir.path);
  final box = await Hive.openBox<String>(boxName);
  try {
    expect(box.isEmpty, isTrue);
  } finally {
    await box.close();
    await Hive.close();
  }
  final file = File(p.join(hiveDir.path, '$boxName.hive'));
  expect(await file.exists(), isTrue);
  expect(await file.length(), 0);
  return file;
}

Future<String?> _readPillBox(Directory hiveDir) async {
  Hive.init(hiveDir.path);
  final box = await Hive.openBox<String>(PillWorkspaceStorage.boxName);
  try {
    return PillWorkspaceStorage().tryLoadSync(PillScopes.main)?.text;
  } finally {
    await box.close();
    await Hive.close();
  }
}

Future<File> _writeSettingsBox(
  Directory hiveDir,
  Map<String, Object?> values,
) async {
  await hiveDir.create(recursive: true);
  Hive.init(hiveDir.path);
  final box = await Hive.openBox<dynamic>(StorageKeys.settingsBox);
  try {
    await box.putAll(values);
  } finally {
    await box.close();
    await Hive.close();
  }
  return File(p.join(hiveDir.path, '${StorageKeys.settingsBox}.hive'));
}

Future<Object?> _readSetting(Directory hiveDir, String key) async {
  Hive.init(hiveDir.path);
  final box = await Hive.openBox<dynamic>(StorageKeys.settingsBox);
  try {
    return box.get(key);
  } finally {
    await box.close();
    await Hive.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    if (Platform.environment['FLUTTER_TEST'] != 'true') {
      throw StateError(
        'hive_storage_migration_test requires FLUTTER_TEST path isolation',
      );
    }
    AppLoggerTestIsolation.setUp();
  });

  tearDownAll(AppLoggerTestIsolation.tearDown);

  late Directory tempRoot;
  late PathProviderPlatform previousPaths;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('hive_migration_');
    previousPaths = PathProviderPlatform.instance;
    HiveStorageHelper.instance.clearCache();
    PathProviderPlatform.instance = _IsolatedMigrationPaths(tempRoot.path);
  });

  tearDown(() async {
    await Hive.close();
    HiveStorageHelper.instance.clearCache();
    PathProviderPlatform.instance = previousPaths;
    await _safeDeleteDir(tempRoot);
  });

  group('verified copy & fault tolerance', () {
    for (final mode in ['partial', 'corrupt', 'success']) {
      test(
        'preserves legacy source and publishes only verified copy into 0-byte placeholder: $mode',
        () async {
          final docs = await Directory(
            p.join(tempRoot.path, 'documents'),
          ).create(recursive: true);
          final target = await Directory(
            p.join(tempRoot.path, 'target'),
          ).create(recursive: true);
          final old = await File(
            p.join(docs.path, 'settings.hive'),
          ).writeAsBytes(List.filled(5000, 7));
          final oldLock = await File(
            p.join(docs.path, 'settings.lock'),
          ).writeAsBytes(const [8]);
          final oldCrc = await File(
            p.join(docs.path, 'settings.crc'),
          ).writeAsBytes(const [9]);
          // Genuine Hive empty placeholder created before migration is 0 bytes.
          final destination = await File(
            p.join(target.path, 'settings.hive'),
          ).writeAsBytes(const []);

          final nativeZone = Zone.current;
          if (mode == 'success') {
            await HiveStorageHelper.instance.migrateFromOldLocation(
              target.path,
            );
          } else {
            await IOOverrides.runZoned(
              () => HiveStorageHelper.instance.migrateFromOldLocation(
                target.path,
              ),
              createDirectory: (path) => _SourceDirectory(
                nativeZone.run(() => Directory(path)),
                old.path,
                mode,
                nativeZone,
              ),
            );
          }

          expect(await old.readAsBytes(), List.filled(5000, 7));
          expect(await oldLock.readAsBytes(), const [8]);
          expect(await oldCrc.readAsBytes(), const [9]);
          expect(
            await destination.readAsBytes(),
            mode == 'success' ? List.filled(5000, 7) : isEmpty,
          );
          expect(
            await target.list().where((e) => e is Directory).toList(),
            isEmpty,
          );

          // Failed partial/corrupt copy must remain retryable on next clean run.
          if (mode != 'success') {
            final markerFile = File(
              p.join(target.path, HiveStorageHelper.migrationMarkerFileName),
            );
            expect(await markerFile.exists(), isFalse);

            await HiveStorageHelper.instance.migrateFromOldLocation(
              target.path,
            );
            expect(await destination.readAsBytes(), List.filled(5000, 7));
            expect(await markerFile.exists(), isTrue);
          }
        },
      );
    }

    test('never overwrites non-empty destination bytes', () async {
      final docs = await Directory(
        p.join(tempRoot.path, 'documents'),
      ).create(recursive: true);
      final target = await Directory(
        p.join(tempRoot.path, 'target'),
      ).create(recursive: true);
      final old = await File(
        p.join(docs.path, 'settings.hive'),
      ).writeAsBytes(List.filled(5000, 7));
      final destination = await File(
        p.join(target.path, 'settings.hive'),
      ).writeAsBytes(const [2, 3]);

      await HiveStorageHelper.instance.migrateFromOldLocation(target.path);

      expect(await old.readAsBytes(), List.filled(5000, 7));
      expect(await destination.readAsBytes(), const [2, 3]);
    });
  });

  group('active Hive protection (#115 regression, isolated Hive readback)', () {
    test(
      'never overwrites smaller newer active draft with larger older legacy Hive',
      () async {
        final legacyHive = Directory(
          p.join(tempRoot.path, 'documents', 'NAI_Launcher', 'hive'),
        );
        final targetHive = Directory(
          p.join(tempRoot.path, 'current', 'user-data', 'hive'),
        );

        final legacyText = 'legacy_old_prompt_${'a' * 5000}';
        final oldFile = await _writePillBox(legacyHive, legacyText);
        final oldTime = DateTime.utc(2025, 1, 1, 12);
        await oldFile.setLastModified(oldTime);

        const activeText = 'fresh_short_draft';
        final activeFile = await _writePillBox(targetHive, activeText);
        final activeTime = DateTime.utc(2026, 12, 25, 12);
        await activeFile.setLastModified(activeTime);

        final oldSize = await oldFile.length();
        final activeSize = await activeFile.length();
        expect(activeSize, lessThanOrEqualTo(1024));
        expect(oldSize, greaterThanOrEqualTo(activeSize * 4));

        await HiveStorageHelper.instance.migrateFromOldLocation(
          targetHive.path,
        );

        expect(await _readPillBox(targetHive), activeText);
        expect(await _readPillBox(legacyHive), legacyText);
      },
    );

    test(
      'never overwrites active Hive when legacy file has the exact same mtime',
      () async {
        final legacyHive = Directory(
          p.join(tempRoot.path, 'documents', 'NAI_Launcher', 'hive'),
        );
        final targetHive = Directory(
          p.join(tempRoot.path, 'current_eq', 'user-data', 'hive'),
        );

        final sharedTime = DateTime.utc(2025, 1, 1, 12);
        final legacyText = 'legacy_old_prompt_${'a' * 5000}';
        final oldFile = await _writePillBox(legacyHive, legacyText);
        await oldFile.setLastModified(sharedTime);

        final activeText = 'current_large_draft_${'b' * 6000}';
        final activeFile = await _writePillBox(targetHive, activeText);
        await activeFile.setLastModified(sharedTime);

        await HiveStorageHelper.instance.migrateFromOldLocation(
          targetHive.path,
        );

        expect(await _readPillBox(targetHive), activeText);
        expect(await _readPillBox(legacyHive), legacyText);
      },
    );

    test(
      'never overwrites active Hive even when legacy source is both larger and newer',
      () async {
        final legacyRoamingHive = Directory(
          p.join(tempRoot.path, 'roaming', 'NAI_Launcher', 'hive'),
        );
        final targetHive = Directory(
          p.join(tempRoot.path, 'current_older', 'user-data', 'hive'),
        );

        final legacyText = 'legacy_newer_larger_${'x' * 5000}';
        final oldFile = await _writePillBox(legacyRoamingHive, legacyText);
        await oldFile.setLastModified(DateTime.utc(2026, 12, 30, 12));

        const activeText = 'active_older_short_draft';
        final activeFile = await _writePillBox(targetHive, activeText);
        await activeFile.setLastModified(DateTime.utc(2026, 12, 25, 12));

        await HiveStorageHelper.instance.migrateFromOldLocation(
          targetHive.path,
        );

        expect(await _readPillBox(targetHive), activeText);
        expect(await _readPillBox(legacyRoamingHive), legacyText);
      },
    );

    test(
      'protects active compacted (.hivec) sibling from legacy overwrite',
      () async {
        final legacyHive = Directory(
          p.join(tempRoot.path, 'documents', 'NAI_Launcher', 'hive'),
        );
        final targetHive = Directory(
          p.join(tempRoot.path, 'current_hivec', 'user-data', 'hive'),
        );

        const legacyText = 'legacy_draft_before_compaction';
        await _writePillBox(legacyHive, legacyText);

        const compactedText = 'compacted_active_draft';
        final activeFile = await _writePillBox(targetHive, compactedText);
        final hivecPath = p.join(
          targetHive.path,
          '${PillWorkspaceStorage.boxName}.hivec',
        );
        await activeFile.rename(hivecPath);
        expect(await activeFile.exists(), isFalse);
        expect(await File(hivecPath).exists(), isTrue);

        await HiveStorageHelper.instance.migrateFromOldLocation(
          targetHive.path,
        );

        // Migration must not drop a legacy .hive file next to .hivec.
        expect(await activeFile.exists(), isFalse);
        // Opening Hive restores the active .hivec content.
        expect(await _readPillBox(targetHive), compactedText);
        expect(await _readPillBox(legacyHive), legacyText);
      },
    );
  });

  group('empty/placeholder migration, idempotency, repeat startups & races', () {
    test(
      'migrates missing target and genuine 0-byte placeholder, preserving old source',
      () async {
        final legacyHive = Directory(
          p.join(tempRoot.path, 'documents', 'NAI_Launcher', 'hive'),
        );
        const legacyText = 'migrated_legacy_draft_v1';
        await _writePillBox(legacyHive, legacyText);

        // 1. Missing target file.
        final missingTarget = Directory(
          p.join(tempRoot.path, 'fresh_missing', 'hive'),
        );
        await HiveStorageHelper.instance.migrateFromOldLocation(
          missingTarget.path,
        );
        expect(await _readPillBox(missingTarget), legacyText);
        expect(await _readPillBox(legacyHive), legacyText);

        // 2. Genuine 0-byte placeholder created by opening an empty box.
        final placeholderTarget = Directory(
          p.join(tempRoot.path, 'fresh_placeholder', 'hive'),
        );
        await _createEmptyPlaceholderBox(
          placeholderTarget,
          PillWorkspaceStorage.boxName,
        );
        await HiveStorageHelper.instance.migrateFromOldLocation(
          placeholderTarget.path,
        );
        expect(await _readPillBox(placeholderTarget), legacyText);
        expect(await _readPillBox(legacyHive), legacyText);
      },
    );

    test(
      'partial active profile keeps existing active box and migrates only missing boxes',
      () async {
        final legacyHive = Directory(
          p.join(tempRoot.path, 'documents', 'NAI_Launcher', 'hive'),
        );
        final targetHive = Directory(
          p.join(tempRoot.path, 'partial_active', 'hive'),
        );

        await _writePillBox(legacyHive, 'old_legacy_draft_${'z' * 5000}');
        await _writeSettingsBox(legacyHive, {
          StorageKeys.studioThemeMode: 'light',
        });

        await _writePillBox(targetHive, 'current_short_draft');

        await HiveStorageHelper.instance.migrateFromOldLocation(
          targetHive.path,
        );

        expect(await _readPillBox(targetHive), 'current_short_draft');
        expect(
          await _readSetting(targetHive, StorageKeys.studioThemeMode),
          'light',
        );
      },
    );

    test(
      'empty 0-byte legacy file with newer mtime does not shadow non-empty legacy file',
      () async {
        final docsRoot = Directory(p.join(tempRoot.path, 'documents'));
        final legacySubdir = Directory(
          p.join(docsRoot.path, 'NAI_Launcher', 'hive'),
        );
        final targetHive = Directory(
          p.join(tempRoot.path, 'shadow_target', 'hive'),
        );

        const realLegacyText = 'real_legacy_draft_in_subdir';
        final realOld = await _writePillBox(legacySubdir, realLegacyText);
        await realOld.setLastModified(DateTime.utc(2025, 1, 1, 12));

        await docsRoot.create(recursive: true);
        final emptyNewerOld = await File(
          p.join(docsRoot.path, '${PillWorkspaceStorage.boxName}.hive'),
        ).writeAsBytes(const []);
        await emptyNewerOld.setLastModified(DateTime.utc(2026, 12, 26, 12));

        await HiveStorageHelper.instance.migrateFromOldLocation(
          targetHive.path,
        );

        expect(await _readPillBox(targetHive), realLegacyText);
      },
    );

    test(
      'repeat startups are idempotent and never resurrect compacted-empty or deleted boxes',
      () async {
        final legacyHive = Directory(
          p.join(tempRoot.path, 'documents', 'NAI_Launcher', 'hive'),
        );
        final targetHive = Directory(
          p.join(tempRoot.path, 'repeat_startup', 'hive'),
        );

        final legacyText = 'legacy_2025_draft_${'a' * 5000}';
        await _writePillBox(legacyHive, legacyText);
        await _writePillBox(targetHive, 'initial_active_draft');

        // Startup 1: preserves active draft and writes completion marker.
        await HiveStorageHelper.instance.migrateFromOldLocation(
          targetHive.path,
        );
        expect(await _readPillBox(targetHive), 'initial_active_draft');

        final markerFile = File(
          p.join(targetHive.path, HiveStorageHelper.migrationMarkerFileName),
        );
        expect(await markerFile.exists(), isTrue);
        final markerJson =
            jsonDecode(await markerFile.readAsString()) as Map<String, dynamic>;
        expect(markerJson['completed'], isTrue);

        // User clears all keys and compacts the box down to 0 bytes.
        Hive.init(targetHive.path);
        final box = await Hive.openBox<String>(PillWorkspaceStorage.boxName);
        await box.clear();
        await box.compact();
        await box.close();
        await Hive.close();

        final activeFile = File(
          p.join(targetHive.path, '${PillWorkspaceStorage.boxName}.hive'),
        );
        expect(await activeFile.length(), 0);

        // Startup 2: repeat startup must NOT resurrect legacy data into 0-byte box.
        await HiveStorageHelper.instance.migrateFromOldLocation(
          targetHive.path,
        );
        expect(await _readPillBox(targetHive), isNull);

        // User deletes the box file entirely; startup 3 must STILL stay idempotent.
        await activeFile.delete();
        expect(await activeFile.exists(), isFalse);
        await HiveStorageHelper.instance.migrateFromOldLocation(
          targetHive.path,
        );
        expect(await activeFile.exists(), isFalse);
        expect(await _readPillBox(legacyHive), legacyText);
      },
    );

    test(
      'corrupted marker file still protects active Hive and self-heals',
      () async {
        final legacyHive = Directory(
          p.join(tempRoot.path, 'documents', 'NAI_Launcher', 'hive'),
        );
        final targetHive = Directory(
          p.join(tempRoot.path, 'corrupt_marker', 'hive'),
        );

        await _writePillBox(legacyHive, 'legacy_old_${'m' * 5000}');
        await _writePillBox(targetHive, 'active_under_corrupt_marker');

        final markerFile = File(
          p.join(targetHive.path, HiveStorageHelper.migrationMarkerFileName),
        );
        await markerFile.writeAsString('{broken json');

        await HiveStorageHelper.instance.migrateFromOldLocation(
          targetHive.path,
        );

        expect(await _readPillBox(targetHive), 'active_under_corrupt_marker');
        final healed =
            jsonDecode(await markerFile.readAsString()) as Map<String, dynamic>;
        expect(healed['completed'], isTrue);
      },
    );

    test(
      'concurrent migration calls serialize cleanly without race overwrite',
      () async {
        final legacyHive = Directory(
          p.join(tempRoot.path, 'documents', 'NAI_Launcher', 'hive'),
        );
        final legacyText = 'legacy_concurrent_${'r' * 4000}';
        await _writePillBox(legacyHive, legacyText);

        // 1. Concurrent calls against empty target.
        final emptyTarget = Directory(
          p.join(tempRoot.path, 'concurrent_empty', 'hive'),
        );
        await Future.wait(
          List.generate(
            4,
            (_) => HiveStorageHelper.instance.migrateFromOldLocation(
              emptyTarget.path,
            ),
          ),
        );
        expect(await _readPillBox(emptyTarget), legacyText);
        expect(
          await emptyTarget.list().where((e) => e is Directory).toList(),
          isEmpty,
        );

        // 2. Concurrent calls against target with active short draft.
        final activeTarget = Directory(
          p.join(tempRoot.path, 'concurrent_active', 'hive'),
        );
        await _writePillBox(activeTarget, 'active_concurrent_short');
        await Future.wait(
          List.generate(
            4,
            (_) => HiveStorageHelper.instance.migrateFromOldLocation(
              activeTarget.path,
            ),
          ),
        );
        expect(await _readPillBox(activeTarget), 'active_concurrent_short');
        expect(await _readPillBox(legacyHive), legacyText);
      },
    );

    test(
      'skips currently open 0-byte box without corrupting it and preserves data written later',
      () async {
        final legacyHive = Directory(
          p.join(tempRoot.path, 'documents', 'NAI_Launcher', 'hive'),
        );
        final targetHive = Directory(
          p.join(tempRoot.path, 'open_box_race', 'hive'),
        );

        await _writePillBox(legacyHive, 'legacy_cannot_overwrite_open_box');

        await targetHive.create(recursive: true);
        Hive.init(targetHive.path);
        final openBox = await Hive.openBox<String>(
          PillWorkspaceStorage.boxName,
        );
        try {
          // Box is open with 0 bytes on disk; migration must defer instead of replacing.
          await HiveStorageHelper.instance.migrateFromOldLocation(
            targetHive.path,
          );
          expect(openBox.isEmpty, isTrue);

          await PillWorkspaceStorage().persist(
            PillScopes.main,
            const PillDocument(text: 'written_while_open', instances: {}),
          );
        } finally {
          await openBox.close();
          await Hive.close();
        }

        // Next cold-start migration sees non-empty active box and keeps it.
        await HiveStorageHelper.instance.migrateFromOldLocation(
          targetHive.path,
        );
        expect(await _readPillBox(targetHive), 'written_while_open');
      },
    );

    test(
      'skips self location even when path separators differ on Windows',
      () async {
        final legacyHive = Directory(
          p.join(tempRoot.path, 'documents', 'NAI_Launcher', 'hive'),
        );
        const selfText = 'self_location_draft';
        await _writePillBox(legacyHive, selfText);

        final slashPath = legacyHive.path.replaceAll(r'\', '/');
        await HiveStorageHelper.instance.migrateFromOldLocation(slashPath);

        expect(await _readPillBox(legacyHive), selfText);
      },
    );

    test(
      'skips legacy migration when target is a configured custom Hive directory',
      () async {
        final legacyHive = Directory(
          p.join(tempRoot.path, 'documents', 'NAI_Launcher', 'hive'),
        );
        final customHive = Directory(p.join(tempRoot.path, 'custom_hive_dir'));
        final defaultHive = Directory(
          p.join(
            tempRoot.path,
            'roaming',
            'com.example',
            'nai_launcher',
            'hive',
          ),
        );

        await _writePillBox(legacyHive, 'legacy_prompt_should_not_mix');
        await _writeSettingsBox(customHive, {'custom_only': true});

        // Write active custom pointer and invoke migrateFromOldLocation directly.
        final pointer = File(
          p.join(
            tempRoot.path,
            'roaming',
            'com.example',
            'nai_launcher',
            HiveStorageHelper.locationConfigFileName,
          ),
        );
        await pointer.parent.create(recursive: true);
        await pointer.writeAsString(
          jsonEncode({
            'schema': 1,
            'state': 'active',
            'customPath': customHive.path,
          }),
          flush: true,
        );

        await HiveStorageHelper.instance.migrateFromOldLocation(
          customHive.path,
        );

        expect(
          await File(
            p.join(customHive.path, '${PillWorkspaceStorage.boxName}.hive'),
          ).exists(),
          isFalse,
        );
        expect(await _readSetting(customHive, 'custom_only'), isTrue);

        // Default directory remains eligible for legacy migration.
        await HiveStorageHelper.instance.migrateFromOldLocation(
          defaultHive.path,
        );
        expect(await _readPillBox(defaultHive), 'legacy_prompt_should_not_mix');
      },
    );

    test(
      'H115: migrates legacy-only .hivec recovery file and preserves source',
      () async {
        final legacyHive = Directory(
          p.join(tempRoot.path, 'documents', 'NAI_Launcher', 'hive'),
        );
        final targetHive = Directory(
          p.join(
            tempRoot.path,
            'roaming',
            'com.example',
            'nai_launcher',
            'hive',
          ),
        );
        final legacyPrimary = await _writePillBox(
          legacyHive,
          'legacy_compacted_prompt',
        );
        final legacyCompacted = await legacyPrimary.rename(
          p.join(legacyHive.path, '${PillWorkspaceStorage.boxName}.hivec'),
        );
        final expectedBytes = await legacyCompacted.readAsBytes();

        await HiveStorageHelper.instance.migrateFromOldLocation(
          targetHive.path,
        );

        final migratedCompacted = File(
          p.join(targetHive.path, '${PillWorkspaceStorage.boxName}.hivec'),
        );
        expect(await migratedCompacted.exists(), isTrue);
        expect(await legacyCompacted.exists(), isTrue);
        expect(await legacyCompacted.readAsBytes(), expectedBytes);
        expect(await _readPillBox(targetHive), 'legacy_compacted_prompt');
      },
    );

    test(
      'H115: restores legacy-only .hivec into .hive when target has a 0-byte placeholder',
      () async {
        final legacyHive = Directory(
          p.join(tempRoot.path, 'documents', 'NAI_Launcher', 'hive'),
        );
        final targetHive = Directory(
          p.join(
            tempRoot.path,
            'roaming',
            'com.example',
            'nai_launcher',
            'hive',
          ),
        );
        final legacyPrimary = await _writePillBox(
          legacyHive,
          'compacted_over_empty_placeholder',
        );
        await legacyPrimary.rename(
          p.join(legacyHive.path, '${PillWorkspaceStorage.boxName}.hivec'),
        );
        await _createEmptyPlaceholderBox(
          targetHive,
          PillWorkspaceStorage.boxName,
        );

        await HiveStorageHelper.instance.migrateFromOldLocation(
          targetHive.path,
        );

        expect(
          await File(
            p.join(targetHive.path, '${PillWorkspaceStorage.boxName}.hivec'),
          ).exists(),
          isFalse,
        );
        expect(
          await _readPillBox(targetHive),
          'compacted_over_empty_placeholder',
        );
      },
    );

    test(
      'H115: legacy .hive takes precedence over .hivec and active data or handled boxes are preserved',
      () async {
        final legacyRoot = Directory(p.join(tempRoot.path, 'documents'));
        final legacySub = Directory(
          p.join(tempRoot.path, 'documents', 'NAI_Launcher', 'hive'),
        );
        final targetA = Directory(p.join(tempRoot.path, 'target_a'));
        final targetB = Directory(p.join(tempRoot.path, 'target_b'));
        final targetC = Directory(p.join(tempRoot.path, 'target_c'));
        final targetD = Directory(p.join(tempRoot.path, 'target_d'));

        // Legacy dir 1 has only .hivec; legacy dir 2 has non-empty .hive.
        final stalePrimary = await _writePillBox(legacyRoot, 'stale_compacted');
        await stalePrimary.rename(
          p.join(legacyRoot.path, '${PillWorkspaceStorage.boxName}.hivec'),
        );
        await _writePillBox(legacySub, 'primary_wins');
        await HiveStorageHelper.instance.migrateFromOldLocation(targetA.path);
        expect(await _readPillBox(targetA), 'primary_wins');
        expect(
          await File(
            p.join(targetA.path, '${PillWorkspaceStorage.boxName}.hivec'),
          ).exists(),
          isFalse,
        );

        // Remove primary so remaining cases exercise legacy-only .hivec.
        await File(
          p.join(legacySub.path, '${PillWorkspaceStorage.boxName}.hive'),
        ).delete();

        // Active non-empty .hive must not be paired with legacy .hivec.
        await _writePillBox(targetB, 'active_primary');
        await HiveStorageHelper.instance.migrateFromOldLocation(targetB.path);
        expect(await _readPillBox(targetB), 'active_primary');
        expect(
          await File(
            p.join(targetB.path, '${PillWorkspaceStorage.boxName}.hivec'),
          ).exists(),
          isFalse,
        );

        // Active non-empty .hivec must never be overwritten by legacy .hivec.
        final activePrimary = await _writePillBox(targetC, 'active_compacted');
        await activePrimary.rename(
          p.join(targetC.path, '${PillWorkspaceStorage.boxName}.hivec'),
        );
        await HiveStorageHelper.instance.migrateFromOldLocation(targetC.path);
        expect(await _readPillBox(targetC), 'active_compacted');

        // A box already handled as .hive in marker must not be resurrected by .hivec.
        await targetD.create(recursive: true);
        await File(
          p.join(targetD.path, HiveStorageHelper.migrationMarkerFileName),
        ).writeAsString(
          jsonEncode({
            'schema': 1,
            'completed': false,
            'files': {
              '${PillWorkspaceStorage.boxName}.hive': {
                'status': 'kept_existing',
                'fileName': '${PillWorkspaceStorage.boxName}.hive',
              },
            },
          }),
          flush: true,
        );
        await HiveStorageHelper.instance.migrateFromOldLocation(targetD.path);
        expect(
          await File(
            p.join(targetD.path, '${PillWorkspaceStorage.boxName}.hivec'),
          ).exists(),
          isFalse,
        );
        expect(
          await File(
            p.join(targetD.path, '${PillWorkspaceStorage.boxName}.hive'),
          ).exists(),
          isFalse,
        );
      },
    );
  });
}
