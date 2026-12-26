import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/settings/settings_preferences_service.dart';
import 'package:nai_launcher/core/settings/studio_settings_backups.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_config.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/models/precise_ref/precise_ref_library_entry.dart';
import 'package:nai_launcher/data/services/installation_profile_import.dart';
import 'package:nai_launcher/data/services/precise_ref_library_storage_service.dart';
import 'package:path/path.dart' as p;

import '../../helpers/app_logger_test_isolation.dart';

class _HookedMemoryStorage extends LocalStorageService {
  final Map<String, Object?> values = {};
  Future<void> Function(String key, Object? value)? onSet;

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      values[key] as T? ?? defaultValue;

  @override
  Future<void> setSetting<T>(String key, T value) async {
    final hook = onSet;
    if (hook != null) {
      await hook(key, value);
    }
    values[key] = value;
  }

  @override
  Future<void> deleteSetting(String key) async {
    values.remove(key);
  }
}

Uint8List _syntheticPng(int seedByte) => Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  seedByte,
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(AppLoggerTestIsolation.setUp);
  tearDownAll(AppLoggerTestIsolation.tearDown);

  group('C37: shortcut rollback boundaries', () {
    late Directory root;
    late _HookedMemoryStorage storage;
    late ShortcutConfig shortcuts;

    setUp(() {
      root = Directory.systemTemp.createTempSync('settings_c37_boundary_');
      storage = _HookedMemoryStorage()
        ..values[StorageKeys.studioThemeMode] = 'dark';
      shortcuts = ShortcutConfig.createDefault();
    });

    tearDown(() async {
      if (await root.exists()) {
        await root.delete(recursive: true);
      }
    });

    StudioSettingsSnapshot makeChanges({
      required String themeMode,
      required bool showInMenus,
      bool? showShortcutInTooltip,
    }) {
      final base = ShortcutConfig.createDefault().copyWith(
        showInMenus: showInMenus,
        showShortcutInTooltip: showShortcutInTooltip ?? true,
      );
      return StudioSettingsSnapshot({
        StorageKeys.studioThemeMode: themeMode,
      }, base);
    }

    test(
      'rolls back partial shortcut write when writeShortcuts throws',
      () async {
        var writeCalls = 0;
        final initialJson = shortcuts.toJson();
        final backups = StudioSettingsBackups(
          preferences: SettingsPreferencesService(storage),
          directory: Directory(p.join(root.path, 'v2')),
          readShortcuts: () => shortcuts,
          writeShortcuts: (value) async {
            writeCalls++;
            if (writeCalls == 1) {
              // Simulate partial persistence before write fails.
              shortcuts = shortcuts.copyWith(showInMenus: true);
              throw const FileSystemException('Simulated partial write error');
            }
            shortcuts = ShortcutConfig.fromJson(
              value.toJson(),
            ).withCurrentDefaults();
          },
        );

        final expected = backups.capture();
        await expectLater(
          backups.apply(
            makeChanges(
              themeMode: 'light',
              showInMenus: true,
              showShortcutInTooltip: false,
            ),
            expected: expected,
          ),
          throwsA(isA<FileSystemException>()),
        );

        expect(writeCalls, 2);
        expect(shortcuts.toJson(), initialJson);
        expect(storage.values[StorageKeys.studioThemeMode], 'dark');
        expect(await backups.lastImportAt(), isNull);
      },
    );

    test(
      'skips redundant rollback write when writeShortcuts throws before mutating',
      () async {
        var writeCalls = 0;
        final initialJson = shortcuts.toJson();
        final backups = StudioSettingsBackups(
          preferences: SettingsPreferencesService(storage),
          directory: Directory(p.join(root.path, 'v2')),
          readShortcuts: () => shortcuts,
          writeShortcuts: (value) async {
            writeCalls++;
            throw const FileSystemException('Failed before write');
          },
        );

        await expectLater(
          backups.apply(
            makeChanges(themeMode: 'light', showInMenus: true),
            expected: backups.capture(),
          ),
          throwsA(isA<FileSystemException>()),
        );

        expect(writeCalls, 1);
        expect(shortcuts.toJson(), initialJson);
        expect(storage.values[StorageKeys.studioThemeMode], 'dark');
      },
    );

    test(
      'does not overwrite concurrent user shortcut edit after writeShortcuts returned',
      () async {
        var writeCalls = 0;
        final concurrentUserConfig = ShortcutConfig.createDefault().copyWith(
          showInMenus: false,
          showShortcutInTooltip: false,
        );
        storage.onSet = (key, value) async {
          if (key == 'settings_last_import_v2') {
            shortcuts = concurrentUserConfig;
            throw StateError('Simulated post-write failure');
          }
        };

        final backups = StudioSettingsBackups(
          preferences: SettingsPreferencesService(storage),
          directory: Directory(p.join(root.path, 'v2')),
          readShortcuts: () => shortcuts,
          writeShortcuts: (value) async {
            writeCalls++;
            shortcuts = ShortcutConfig.fromJson(
              value.toJson(),
            ).withCurrentDefaults();
          },
        );

        await expectLater(
          backups.apply(
            makeChanges(themeMode: 'light', showInMenus: true),
            expected: backups.capture(),
          ),
          throwsStateError,
        );

        expect(writeCalls, 1);
        expect(shortcuts.toJson(), concurrentUserConfig.toJson());
        expect(storage.values[StorageKeys.studioThemeMode], 'dark');
      },
    );

    test(
      'rolls back mismatched persisted shortcuts when writeShortcuts returns silently',
      () async {
        var writeCalls = 0;
        final initialJson = shortcuts.toJson();
        final backups = StudioSettingsBackups(
          preferences: SettingsPreferencesService(storage),
          directory: Directory(p.join(root.path, 'v2')),
          readShortcuts: () => shortcuts,
          writeShortcuts: (value) async {
            writeCalls++;
            if (writeCalls == 1) {
              // Drop showShortcutInTooltip change silently.
              shortcuts = ShortcutConfig.fromJson(
                value.copyWith(showShortcutInTooltip: true).toJson(),
              ).withCurrentDefaults();
              return;
            }
            shortcuts = ShortcutConfig.fromJson(
              value.toJson(),
            ).withCurrentDefaults();
          },
        );

        await expectLater(
          backups.apply(
            makeChanges(
              themeMode: 'light',
              showInMenus: true,
              showShortcutInTooltip: false,
            ),
            expected: backups.capture(),
          ),
          throwsStateError,
        );

        expect(writeCalls, 2);
        expect(shortcuts.toJson(), initialJson);
        expect(storage.values[StorageKeys.studioThemeMode], 'dark');
      },
    );
  });

  group('C38: parent remap, broken existing link, legacyRefs & corrupt index', () {
    late Directory root;
    late Directory currentUserData;
    late Directory targetDir;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('refs_c38_boundary_');
      currentUserData = await Directory(
        p.join(root.path, 'current', 'user-data'),
      ).create(recursive: true);
      targetDir = await Directory(
        p.join(root.path, 'target_refs'),
      ).create(recursive: true);
      PreciseRefLibraryStorageService.registerEntryAdapter();
    });

    tearDown(() async {
      await Hive.close();
      if (await root.exists()) {
        await root.delete(recursive: true);
      }
    });

    test(
      'parent-directory replacement resolves subdirectories, longest prefix wins, and avoids sibling prefix collision',
      () async {
        final currentHive = await Directory(
          p.join(currentUserData.path, 'hive'),
        ).create(recursive: true);
        Hive.init(currentHive.path);

        final oldParent = p.join(root.path, 'old_parent');
        final oldChild = p.join(oldParent, 'child');
        final oldSibling = p.join(root.path, 'old_parent_sibling');
        final newParent = await Directory(
          p.join(root.path, 'new_parent'),
        ).create(recursive: true);
        final newChild = await Directory(
          p.join(root.path, 'new_child_override'),
        ).create(recursive: true);
        final newSub = await Directory(
          p.join(newParent.path, 'sub'),
        ).create(recursive: true);

        const idSub = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
        const idChild = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
        const idSibling = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';

        final expectedSubPath = p.join(newSub.path, '$idSub.png');
        final expectedChildPath = p.join(newChild.path, '$idChild.png');
        await File(expectedSubPath).writeAsBytes(_syntheticPng(1));
        await File(expectedChildPath).writeAsBytes(_syntheticPng(2));

        final entries = [
          PreciseRefLibraryEntry.create(
            id: idSub,
            name: 'SubDirRef',
            imagePath: p.join(oldParent, 'sub', '$idSub.png'),
          ),
          PreciseRefLibraryEntry.create(
            id: idChild,
            name: 'ChildOverrideRef',
            imagePath: p.join(oldChild, '$idChild.png'),
          ),
          PreciseRefLibraryEntry.create(
            id: idSibling,
            name: 'SiblingRef',
            imagePath: p.join(oldSibling, '$idSibling.png'),
          ),
        ];

        final library = PreciseRefLibraryStorageService(
          overrideDirectory: targetDir.path,
        );
        addTearDown(() async => library.close());

        final report = await library.linkExistingEntriesFromFolders(
          entries,
          [oldParent],
          targetDir.path,
          replacements: {oldParent: newParent.path, oldChild: newChild.path},
        );

        expect(report.recoverable[idSub], expectedSubPath);
        expect(report.recoverable[idChild], expectedChildPath);
        expect(report.skipped, [idSibling]);
        expect(report.failures[idSibling], 'outside_known_folders');
      },
    );

    test(
      'broken existing Hive entry reports needsRelocation without overwriting while healthy entry stays alreadyLinked',
      () async {
        final currentHive = await Directory(
          p.join(currentUserData.path, 'hive'),
        ).create(recursive: true);
        Hive.init(currentHive.path);
        final box = await Hive.openBox<PreciseRefLibraryEntry>(
          PreciseRefLibraryStorageService.entriesBoxName,
        );

        final oldDir = await Directory(
          p.join(root.path, 'old_refs'),
        ).create(recursive: true);
        const idHealthy = '11111111-1111-4111-8111-111111111111';
        const idBrokenCandidate = '22222222-2222-4222-8222-222222222222';
        const idBrokenMissing = '33333333-3333-4333-8333-333333333333';

        final healthyPath = p.join(targetDir.path, '$idHealthy.png');
        final candidatePath = p.join(oldDir.path, '$idBrokenCandidate.png');
        final stalePathCandidate = p.join(
          root.path,
          'gone_a',
          '$idBrokenCandidate.png',
        );
        final stalePathMissing = p.join(
          root.path,
          'gone_b',
          '$idBrokenMissing.png',
        );

        await File(healthyPath).writeAsBytes(_syntheticPng(10));
        await File(candidatePath).writeAsBytes(_syntheticPng(11));

        final healthy = PreciseRefLibraryEntry.create(
          id: idHealthy,
          name: 'Healthy',
          imagePath: healthyPath,
        );
        final brokenCandidate = PreciseRefLibraryEntry.create(
          id: idBrokenCandidate,
          name: 'BrokenWithCandidate',
          imagePath: stalePathCandidate,
        );
        final brokenMissing = PreciseRefLibraryEntry.create(
          id: idBrokenMissing,
          name: 'BrokenMissing',
          imagePath: stalePathMissing,
        );
        await box.put(idHealthy, healthy);
        await box.put(idBrokenCandidate, brokenCandidate);
        await box.put(idBrokenMissing, brokenMissing);

        final library = PreciseRefLibraryStorageService(
          overrideDirectory: targetDir.path,
        );
        addTearDown(() async => library.close());

        final report = await library.linkExistingEntriesFromFolders(
          [
            healthy,
            brokenCandidate.copyWith(imagePath: candidatePath),
            brokenMissing.copyWith(
              imagePath: p.join(oldDir.path, '$idBrokenMissing.png'),
            ),
          ],
          [oldDir.path],
          targetDir.path,
        );

        expect(report.alreadyLinked, [idHealthy]);
        expect(report.needsRelocation.toSet(), {
          idBrokenCandidate,
          idBrokenMissing,
        });
        expect(report.failures[idBrokenCandidate], 'existing_broken_link');
        expect(report.failures[idBrokenMissing], 'missing_file');
        expect(report.linkedIds, isEmpty);

        // Existing Hive entries must NOT be silently overwritten or deleted.
        expect(box.get(idBrokenCandidate)?.imagePath, stalePathCandidate);
        expect(box.get(idBrokenMissing)?.imagePath, stalePathMissing);
        expect(box.get(idHealthy)?.imagePath, healthyPath);
      },
    );

    test(
      'explicit legacyReferences outside dirname(legacyGallery) is discovered independently',
      () async {
        final oldRoot = await Directory(
          p.join(root.path, 'legacy_split', 'user-data'),
        ).create(recursive: true);
        final oldHive = await Directory(
          p.join(oldRoot.path, 'hive'),
        ).create(recursive: true);
        final separateGallery = await Directory(
          p.join(root.path, 'docs_gallery', 'images'),
        ).create(recursive: true);
        final separateRefs = await Directory(
          p.join(root.path, 'docs_refs', 'precise_refs'),
        ).create(recursive: true);

        Hive.init(oldHive.path);
        final settings = await Hive.openBox(StorageKeys.settingsBox);
        await settings.put(StorageKeys.studioThemeMode, 'dark');
        await settings.close();
        await Hive.close();

        final profile = (await InstallationProfile.inspect(
          oldRoot,
          currentUserData,
          legacyGallery: separateGallery,
          legacyReferences: separateRefs,
        ))!;

        expect(
          profile.folders[ProfileFolder.references],
          contains(separateRefs.path),
        );
      },
    );

    test(
      'corrupt reference index still throws HiveError from readReferenceEntries when refTarget is null',
      () async {
        final corruptRoot = await Directory(
          p.join(root.path, 'corrupt_no_target', 'user-data'),
        ).create(recursive: true);
        final corruptHive = await Directory(
          p.join(corruptRoot.path, 'hive'),
        ).create(recursive: true);

        Hive.init(corruptHive.path);
        final settings = await Hive.openBox(StorageKeys.settingsBox);
        await settings.put(StorageKeys.studioThemeMode, 'dark');
        await settings.close();
        await Hive.close();

        await File(
          p.join(
            corruptHive.path,
            '${PreciseRefLibraryStorageService.entriesBoxName}.hive',
          ),
        ).writeAsBytes([1, 2, 3, 4], flush: true);

        final profile = (await InstallationProfile.inspect(
          corruptRoot,
          currentUserData,
        ))!;
        final mappedPaths = await profile.folderSettings(const {});
        expect(
          mappedPaths.containsKey(StorageKeys.preciseRefLibrarySavePath),
          isFalse,
        );
        await expectLater(
          profile.readReferenceEntries(),
          throwsA(isA<HiveError>()),
        );
      },
    );
  });
}
