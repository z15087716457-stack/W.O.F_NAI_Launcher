import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/utils/file_sha256.dart';
import 'package:nai_launcher/core/utils/hive_storage_helper.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_edits.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_inventory.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_values.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../../helpers/app_logger_test_isolation.dart';

class _IsolatedPaths extends PathProviderPlatform {
  _IsolatedPaths(this.root);

  final String root;

  @override
  Future<String?> getApplicationSupportPath() async =>
      p.join(root, 'user-data');

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      p.join(root, 'documents');

  @override
  Future<String?> getTemporaryPath() async => p.join(root, 'temp');
}

class _PublishFaultState {
  int renameCount = 0;
}

class _UndeletableFile implements File {
  _UndeletableFile(this.inner);

  final File inner;

  @override
  String get path => inner.path;

  @override
  Future<bool> exists() => inner.exists();

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) =>
      Future<FileSystemEntity>.error(
        FileSystemException('injected delete lock', inner.path),
      );

  @override
  dynamic noSuchMethod(Invocation call) => super.noSuchMethod(call);
}

class _PublishFaultStagedFile implements File {
  _PublishFaultStagedFile(
    this.inner,
    this.state, {
    required this.failDeleteOnFirst,
  });

  final File inner;
  final _PublishFaultState state;
  final bool failDeleteOnFirst;

  @override
  String get path => inner.path;

  @override
  Future<int> length() => inner.length();

  @override
  Stream<List<int>> openRead([int? start, int? end]) =>
      inner.openRead(start, end);

  @override
  Future<File> rename(String newPath) async {
    state.renameCount++;
    if (state.renameCount >= 2) {
      throw FileSystemException(
        'injected mid-publish rename interruption',
        newPath,
      );
    }
    final renamed = await inner.rename(newPath);
    return failDeleteOnFirst ? _UndeletableFile(renamed) : renamed;
  }

  @override
  dynamic noSuchMethod(Invocation call) => super.noSuchMethod(call);
}

class _PublishFaultSourceFile implements File {
  _PublishFaultSourceFile(
    this.inner,
    this.state, {
    required this.failDeleteOnFirst,
  });

  final File inner;
  final _PublishFaultState state;
  final bool failDeleteOnFirst;

  @override
  String get path => inner.path;

  @override
  FileStat statSync() => inner.statSync();

  @override
  Future<int> length() => inner.length();

  @override
  Stream<List<int>> openRead([int? start, int? end]) =>
      inner.openRead(start, end);

  @override
  Future<File> copy(String newPath) async {
    final copied = await inner.copy(newPath);
    return _PublishFaultStagedFile(
      copied,
      state,
      failDeleteOnFirst: failDeleteOnFirst,
    );
  }

  @override
  dynamic noSuchMethod(Invocation call) => super.noSuchMethod(call);
}

class _PublishFaultSourceDirectory implements Directory {
  _PublishFaultSourceDirectory(
    this.inner,
    this.state, {
    required this.failDeleteOnFirst,
  });

  final Directory inner;
  final _PublishFaultState state;
  final bool failDeleteOnFirst;

  @override
  String get path => inner.path;

  @override
  Future<bool> exists() => inner.exists();

  @override
  Future<Directory> create({bool recursive = false}) =>
      inner.create(recursive: recursive);

  @override
  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) => inner
      .list(recursive: recursive, followLinks: followLinks)
      .map(
        (entity) => entity is File
            ? _PublishFaultSourceFile(
                entity,
                state,
                failDeleteOnFirst: failDeleteOnFirst,
              )
            : entity,
      );

  @override
  dynamic noSuchMethod(Invocation call) => super.noSuchMethod(call);
}

Future<void> _deleteWithRetry(Directory dir) async {
  for (var attempt = 0; attempt < 8; attempt++) {
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
      return;
    } on FileSystemException {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppLoggerTestIsolation.setUp);
  tearDownAll(AppLoggerTestIsolation.tearDown);

  late Directory tempDir;
  late PathProviderPlatform previousPaths;

  setUp(() async {
    previousPaths = PathProviderPlatform.instance;
    tempDir = await Directory.systemTemp.createTemp('hive-custom-path-test-');
    PathProviderPlatform.instance = _IsolatedPaths(tempDir.path);
    HiveStorageHelper.instance.clearCache();
  });

  tearDown(() async {
    await Hive.close();
    HiveStorageHelper.instance.clearCache();
    PathProviderPlatform.instance = previousPaths;
    await _deleteWithRetry(tempDir);
  });

  test(
    'existing user with legacy hive_storage_path inside settings.hive stays on default DB without empty switch',
    () async {
      final defaultHiveDir = p.join(tempDir.path, 'user-data', 'hive');
      final staleTargetDir = p.join(tempDir.path, 'stale-never-used-hive');

      await HiveStorageHelper.instance.init();
      final box = await Hive.openBox(StorageKeys.settingsBox);
      await box.put('user_marker', 'real-existing-data');
      await box.put('hive_storage_path', staleTargetDir);
      await Hive.close();

      // Simulate upgrade restart: no hive_storage_location.json pointer exists.
      HiveStorageHelper.instance.clearCache();
      await HiveStorageHelper.instance.init();
      final resolved = await HiveStorageHelper.instance.getPath();
      final reopened = await Hive.openBox(StorageKeys.settingsBox);

      expect(resolved, defaultHiveDir);
      expect(HiveStorageHelper.instance.getCustomPath(), isNull);
      expect(reopened.get('user_marker'), 'real-existing-data');
      expect(await Directory(staleTargetDir).exists(), isFalse);
    },
  );

  test(
    'switching A -> empty B preserves active A before restart, copies data to B on restart, and isolates subsequent writes',
    () async {
      final defaultHiveDir = p.join(tempDir.path, 'user-data', 'hive');
      final customDirB = p.join(tempDir.path, 'custom-hive-B');

      // Boot 1: open default directory A and populate real Hive data.
      await HiveStorageHelper.instance.init();
      final boxA = await Hive.openBox(StorageKeys.settingsBox);
      await boxA.put('marker', 'from-A');

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final edits = container.read(settingsEditsProvider.notifier);
      await edits.change(
        SettingKey.appDataPath,
        customDirB,
        title: 'App data path',
      );

      // Before restart: SettingKey.appDataPath reflects B + restartPending,
      // while getPath() / SettingsFolder.appData still points to live open A.
      expect(container.read(settingsEditsProvider).restartPending, isTrue);
      expect(HiveStorageHelper.instance.getCustomPath(), customDirB);
      expect(
        container.read(settingsValuesProvider).text(SettingKey.appDataPath),
        customDirB,
      );
      expect(await HiveStorageHelper.instance.getPath(), defaultHiveDir);
      final foldersBeforeRestart = await container.read(
        settingsFoldersProvider.future,
      );
      expect(foldersBeforeRestart[SettingsFolder.appData], defaultHiveDir);

      // Close Hive and simulate process restart.
      await Hive.close();
      HiveStorageHelper.instance.clearCache();

      // Boot 2: init resolves B, safely copies A -> B, and opens B.
      await HiveStorageHelper.instance.init();
      final resolvedB = await HiveStorageHelper.instance.getPath();
      expect(resolvedB, customDirB);
      expect(HiveStorageHelper.instance.getCustomPath(), customDirB);
      expect(HiveStorageHelper.instance.lastFallbackError, isNull);

      final boxB = await Hive.openBox(StorageKeys.settingsBox);
      expect(p.dirname(boxB.path!), customDirB);
      expect(boxB.get('marker'), 'from-A');

      // Subsequent writes in B do not modify original A on disk.
      await boxB.put('marker', 'written-in-B');
      await Hive.close();

      Hive.init(defaultHiveDir);
      final verifyA = await Hive.openBox(StorageKeys.settingsBox);
      expect(verifyA.get('marker'), 'from-A');
      await Hive.close();
    },
  );

  test(
    'switching A -> pre-populated B opens B cleanly without mixing extra boxes from A, and A -> B -> A preserves both',
    () async {
      final customDirB = p.join(tempDir.path, 'existing-hive-B');

      // Seed existing DB in B with settings.hive only (no history.hive).
      await Directory(customDirB).create(recursive: true);
      Hive.init(customDirB);
      final seedB = await Hive.openBox(StorageKeys.settingsBox);
      await seedB.put('marker', 'existing-in-B');
      await Hive.close();

      // Boot on default A with both settings.hive AND history.hive, then switch to B.
      await HiveStorageHelper.instance.init();
      final boxA = await Hive.openBox(StorageKeys.settingsBox);
      await boxA.put('marker', 'from-A');
      final historyA = await Hive.openBox(StorageKeys.historyBox);
      await historyA.put('entry', 'only-in-A');
      await HiveStorageHelper.instance.setCustomPath(customDirB);
      await Hive.close();
      HiveStorageHelper.instance.clearCache();

      // Restart: B's existing DB is opened intact AND A's extra history.hive is NOT mixed into B.
      await HiveStorageHelper.instance.init();
      expect(await HiveStorageHelper.instance.getPath(), customDirB);
      expect(HiveStorageHelper.instance.getCustomPath(), customDirB);
      final reopenedB = await Hive.openBox(StorageKeys.settingsBox);
      expect(reopenedB.get('marker'), 'existing-in-B');
      expect(
        await File(
          p.join(customDirB, '${StorageKeys.historyBox}.hive'),
        ).exists(),
        isFalse,
      );

      // Reset to default and restart -> returns to A cleanly without overwriting or losing A/B.
      await HiveStorageHelper.instance.resetToDefault();
      expect(HiveStorageHelper.instance.getCustomPath(), isNull);
      await Hive.close();
      HiveStorageHelper.instance.clearCache();

      await HiveStorageHelper.instance.init();
      final defaultHiveDir = p.join(tempDir.path, 'user-data', 'hive');
      expect(await HiveStorageHelper.instance.getPath(), defaultHiveDir);
      expect(HiveStorageHelper.instance.getCustomPath(), isNull);
      final reopenedA = await Hive.openBox(StorageKeys.settingsBox);
      expect(reopenedA.get('marker'), 'from-A');
      final reopenedHistoryA = await Hive.openBox(StorageKeys.historyBox);
      expect(reopenedHistoryA.get('entry'), 'only-in-A');
    },
  );

  test(
    'active custom directory going offline temporarily falls back without creating empty DB or wiping pointer',
    () async {
      final defaultHiveDir = p.join(tempDir.path, 'user-data', 'hive');
      final customDirB = p.join(tempDir.path, 'removable-hive-B');
      final parkedDirB = p.join(tempDir.path, 'removable-hive-B-parked');

      // Activate custom directory B with real data.
      await HiveStorageHelper.instance.init();
      final boxDefault = await Hive.openBox(StorageKeys.settingsBox);
      await boxDefault.put('marker', 'from-default');
      await HiveStorageHelper.instance.setCustomPath(customDirB);
      await Hive.close();
      HiveStorageHelper.instance.clearCache();

      await HiveStorageHelper.instance.init();
      expect(await HiveStorageHelper.instance.getPath(), customDirB);
      final boxB = await Hive.openBox(StorageKeys.settingsBox);
      await boxB.put('marker', 'active-in-B');
      await Hive.close();

      // Simulate drive/directory temporarily vanishing before next boot.
      await Directory(customDirB).rename(parkedDirB);
      HiveStorageHelper.instance.clearCache();

      await HiveStorageHelper.instance.init();
      final fallback = await HiveStorageHelper.instance.getPath();
      expect(fallback, defaultHiveDir);
      expect(HiveStorageHelper.instance.lastFallbackError, isNotNull);
      // Must NOT recreate an empty directory at customDirB and must keep pointer intact.
      expect(await Directory(customDirB).exists(), isFalse);
      expect(HiveStorageHelper.instance.getCustomPath(), customDirB);
      final pointer = File(
        p.join(
          tempDir.path,
          'user-data',
          HiveStorageHelper.locationConfigFileName,
        ),
      );
      expect(await pointer.exists(), isTrue);
      final decoded = jsonDecode(await pointer.readAsString()) as Map;
      expect(decoded['state'], 'active');
      expect(decoded['customPath'], customDirB);
      await Hive.close();

      // Drive/directory returns online: next boot seamlessly resumes customDirB.
      await Directory(parkedDirB).rename(customDirB);
      HiveStorageHelper.instance.clearCache();

      await HiveStorageHelper.instance.init();
      expect(await HiveStorageHelper.instance.getPath(), customDirB);
      expect(HiveStorageHelper.instance.lastFallbackError, isNull);
      final resumedB = await Hive.openBox(StorageKeys.settingsBox);
      expect(resumedB.get('marker'), 'active-in-B');
    },
  );

  test(
    'pending switch failure with open source box rolls back cleanly without leaving partial files',
    () async {
      final defaultHiveDir = p.join(tempDir.path, 'user-data', 'hive');
      final targetC = p.join(tempDir.path, 'aborted-switch-C');

      await HiveStorageHelper.instance.init();
      final boxDefault = await Hive.openBox(StorageKeys.settingsBox);
      await boxDefault.put('marker', 'intact-default');
      await HiveStorageHelper.instance.setCustomPath(targetC);

      // Do NOT close Hive before clearing cache: open box blocks half-copy switch.
      HiveStorageHelper.instance.clearCache();
      final resolved = await HiveStorageHelper.instance.getPath();
      expect(resolved, defaultHiveDir);
      expect(HiveStorageHelper.instance.lastFallbackError, isA<StateError>());
      expect(HiveStorageHelper.instance.getCustomPath(), isNull);
      // No partial .hive files left in targetC.
      expect(await Directory(targetC).exists(), isFalse);
    },
  );

  test(
    'pending switch when non-default source directory is offline does not create empty target or wipe pointer',
    () async {
      final defaultHiveDir = p.join(tempDir.path, 'user-data', 'hive');
      final customDirA = p.join(tempDir.path, 'source-hive-A');
      final parkedDirA = p.join(tempDir.path, 'source-hive-A-parked');
      final customDirB = p.join(tempDir.path, 'target-hive-B');

      // Activate customDirA first.
      await HiveStorageHelper.instance.init();
      final boxDefault = await Hive.openBox(StorageKeys.settingsBox);
      await boxDefault.put('marker', 'initial-default');
      await HiveStorageHelper.instance.setCustomPath(customDirA);
      await Hive.close();
      HiveStorageHelper.instance.clearCache();

      await HiveStorageHelper.instance.init();
      final boxA = await Hive.openBox(StorageKeys.settingsBox);
      await boxA.put('marker', 'real-data-in-A');
      await HiveStorageHelper.instance.setCustomPath(customDirB);
      await Hive.close();

      // Simulate source drive A temporarily vanishing before pending switch runs.
      await Directory(customDirA).rename(parkedDirA);
      HiveStorageHelper.instance.clearCache();

      await HiveStorageHelper.instance.init();
      expect(await HiveStorageHelper.instance.getPath(), defaultHiveDir);
      expect(HiveStorageHelper.instance.lastFallbackError, isNotNull);
      // Target B must NOT be created as an empty DB and pointer stays pending.
      expect(await Directory(customDirB).exists(), isFalse);
      final pointer = File(
        p.join(
          tempDir.path,
          'user-data',
          HiveStorageHelper.locationConfigFileName,
        ),
      );
      expect(await pointer.exists(), isTrue);
      final decoded = jsonDecode(await pointer.readAsString()) as Map;
      expect(decoded['state'], 'pending');
      expect(decoded['customPath'], customDirB);
      expect(decoded['sourcePath'], customDirA);
      await Hive.close();

      // Source A returns online -> next boot completes pending switch A -> B cleanly.
      await Directory(parkedDirA).rename(customDirA);
      HiveStorageHelper.instance.clearCache();

      await HiveStorageHelper.instance.init();
      expect(await HiveStorageHelper.instance.getPath(), customDirB);
      expect(HiveStorageHelper.instance.lastFallbackError, isNull);
      final boxB = await Hive.openBox(StorageKeys.settingsBox);
      expect(boxB.get('marker'), 'real-data-in-A');
    },
  );

  test(
    'rejects file path on write and falls back to previous working directory if target fails on restart',
    () async {
      final defaultHiveDir = p.join(tempDir.path, 'user-data', 'hive');
      final customDirA = p.join(tempDir.path, 'working-hive-A');
      final obstructingFile = File(p.join(tempDir.path, 'not-a-dir'));
      await obstructingFile.writeAsString('file-not-dir', flush: true);

      // Direct setCustomPath to an existing file fails immediately.
      await expectLater(
        HiveStorageHelper.instance.setCustomPath(obstructingFile.path),
        throwsA(isA<FileSystemException>()),
      );

      // Move to valid custom A first.
      await HiveStorageHelper.instance.init();
      final boxDefault = await Hive.openBox(StorageKeys.settingsBox);
      await boxDefault.put('marker', 'data-in-A');
      await HiveStorageHelper.instance.setCustomPath(customDirA);
      await Hive.close();
      HiveStorageHelper.instance.clearCache();

      await HiveStorageHelper.instance.init();
      expect(await HiveStorageHelper.instance.getPath(), customDirA);
      final boxA = await Hive.openBox(StorageKeys.settingsBox);
      expect(boxA.get('marker'), 'data-in-A');
      await Hive.close();

      // Simulate pending pointer targeting a path that later became an obstructing file.
      final pointer = File(
        p.join(
          tempDir.path,
          'user-data',
          HiveStorageHelper.locationConfigFileName,
        ),
      );
      await pointer.writeAsString(
        jsonEncode({
          'schema': 1,
          'state': 'pending',
          'customPath': obstructingFile.path,
          'sourcePath': customDirA,
        }),
        flush: true,
      );

      HiveStorageHelper.instance.clearCache();
      await HiveStorageHelper.instance.init();
      final resolved = await HiveStorageHelper.instance.getPath();

      // Falls back safely to working sourcePath (customDirA), not empty default.
      expect(HiveStorageHelper.instance.lastFallbackError, isNotNull);
      expect(resolved, customDirA);
      expect(HiveStorageHelper.instance.getCustomPath(), customDirA);
      final recoveredBox = await Hive.openBox(StorageKeys.settingsBox);
      expect(recoveredBox.get('marker'), 'data-in-A');
      await Hive.close();

      // Corrupt pointer JSON is quarantined verbatim and falls back to default.
      const corruptPayload = '{"schema": 1, "customPath":';
      await pointer.writeAsString(corruptPayload, flush: true);
      HiveStorageHelper.instance.clearCache();

      final fallbackDefault = await HiveStorageHelper.instance.getPath();
      expect(fallbackDefault, defaultHiveDir);
      expect(HiveStorageHelper.instance.getCustomPath(), isNull);
      final backups = Directory(p.join(tempDir.path, 'user-data'))
          .listSync()
          .whereType<File>()
          .where(
            (f) => p
                .basename(f.path)
                .startsWith(
                  '${HiveStorageHelper.locationConfigFileName}.corrupt-',
                ),
          )
          .toList();
      expect(backups, hasLength(1));
      expect(await backups.single.readAsString(), corruptPayload);
    },
  );

  test(
    'synthetic crash mid-publish cleans only proven copies, preserves user files, fails closed to source, and retries cleanly',
    () async {
      final defaultHiveDir = p.join(tempDir.path, 'user-data', 'hive');
      final customDirB = p.join(tempDir.path, 'crashed-switch-B');

      // Seed default A with two boxes (settings + history).
      await HiveStorageHelper.instance.init();
      final settingsA = await Hive.openBox(StorageKeys.settingsBox);
      await settingsA.put('marker', 'from-A-settings');
      final historyA = await Hive.openBox(StorageKeys.historyBox);
      await historyA.put('entry', 'from-A-history');
      await Hive.close();

      // Synthesize a forced-kill mid-publish state:
      // 1 of 2 files already renamed into B, 2nd still in staging,
      // unrelated user file in B, switch-in-progress marker present, pointer still pending.
      await Directory(customDirB).create(recursive: true);
      final userNote = File(p.join(customDirB, 'user-notes.txt'));
      await userNote.writeAsString('keep-user-file', flush: true);

      final srcSettings = File(
        p.join(defaultHiveDir, '${StorageKeys.settingsBox}.hive'),
      );
      final srcHistory = File(
        p.join(defaultHiveDir, '${StorageKeys.historyBox}.hive'),
      );
      final settingsHash = await fileSha256(srcSettings);
      final historyHash = await fileSha256(srcHistory);

      final halfSettings = await srcSettings.copy(
        p.join(customDirB, '${StorageKeys.settingsBox}.hive'),
      );
      final stagingDir = await Directory(
        p.join(customDirB, '.hive-switch-crashed'),
      ).create(recursive: true);
      await srcHistory.copy(
        p.join(stagingDir.path, '${StorageKeys.historyBox}.hive'),
      );

      final markerFile = File(
        p.join(customDirB, HiveStorageHelper.switchInProgressFileName),
      );
      await markerFile.writeAsString(
        jsonEncode({
          'schema': 1,
          'sourcePath': defaultHiveDir,
          'stagingDir': '.hive-switch-crashed',
          'files': {
            '${StorageKeys.settingsBox}.hive': settingsHash,
            '${StorageKeys.historyBox}.hive': historyHash,
          },
        }),
        flush: true,
      );

      final pointer = File(
        p.join(
          tempDir.path,
          'user-data',
          HiveStorageHelper.locationConfigFileName,
        ),
      );
      await pointer.writeAsString(
        jsonEncode({
          'schema': 1,
          'state': 'pending',
          'customPath': customDirB,
          'sourcePath': defaultHiveDir,
        }),
        flush: true,
      );

      // Restart after crash: MUST NOT misclassify half-copied B as pre-existing DB.
      HiveStorageHelper.instance.clearCache();
      await HiveStorageHelper.instance.init();
      expect(await HiveStorageHelper.instance.getPath(), defaultHiveDir);
      expect(HiveStorageHelper.instance.lastFallbackError, isNotNull);
      expect(HiveStorageHelper.instance.getCustomPath(), isNull);
      expect(await pointer.exists(), isFalse);

      // Proven half-copy, staging dir, and marker are cleaned; unrelated user file preserved.
      expect(await halfSettings.exists(), isFalse);
      expect(await stagingDir.exists(), isFalse);
      expect(await markerFile.exists(), isFalse);
      expect(await userNote.readAsString(), 'keep-user-file');

      // Source A remains completely intact across repeated restarts.
      final checkSettingsA = await Hive.openBox(StorageKeys.settingsBox);
      final checkHistoryA = await Hive.openBox(StorageKeys.historyBox);
      expect(checkSettingsA.get('marker'), 'from-A-settings');
      expect(checkHistoryA.get('entry'), 'from-A-history');
      await Hive.close();

      HiveStorageHelper.instance.clearCache();
      await HiveStorageHelper.instance.init();
      expect(await HiveStorageHelper.instance.getPath(), defaultHiveDir);
      expect(HiveStorageHelper.instance.lastFallbackError, isNull);

      // User can cleanly retry switching A -> B afterwards; both boxes copy and user note stays.
      await HiveStorageHelper.instance.setCustomPath(customDirB);
      await Hive.close();
      HiveStorageHelper.instance.clearCache();

      await HiveStorageHelper.instance.init();
      expect(await HiveStorageHelper.instance.getPath(), customDirB);
      expect(HiveStorageHelper.instance.lastFallbackError, isNull);
      final checkSettingsB = await Hive.openBox(StorageKeys.settingsBox);
      final checkHistoryB = await Hive.openBox(StorageKeys.historyBox);
      expect(checkSettingsB.get('marker'), 'from-A-settings');
      expect(checkHistoryB.get('entry'), 'from-A-history');
      expect(await userNote.readAsString(), 'keep-user-file');
    },
  );

  test(
    'interrupted switch never deletes unproven or modified files and keeps blocking misclassification',
    () async {
      final defaultHiveDir = p.join(tempDir.path, 'user-data', 'hive');
      final customDirB = p.join(tempDir.path, 'unproven-switch-B');
      final customDirC = p.join(tempDir.path, 'corrupt-marker-C');

      await HiveStorageHelper.instance.init();
      final settingsA = await Hive.openBox(StorageKeys.settingsBox);
      await settingsA.put('marker', 'source-A');
      await Hive.close();

      // Case 1: valid marker, but file in B has different bytes + an unlisted .hive exists.
      await Directory(customDirB).create(recursive: true);
      final modifiedBytes = List<int>.filled(64, 42);
      final modifiedSettings = await File(
        p.join(customDirB, '${StorageKeys.settingsBox}.hive'),
      ).writeAsBytes(modifiedBytes, flush: true);
      final unlistedBytes = List<int>.filled(48, 99);
      final unlistedHive = await File(
        p.join(customDirB, 'user_unlisted.hive'),
      ).writeAsBytes(unlistedBytes, flush: true);
      final nested = await Directory(
        p.join(customDirB, '.hive-switch-x'),
      ).create();
      final note = await File(
        p.join(nested.path, 'note.txt'),
      ).writeAsString('unrelated');
      final markerB = File(
        p.join(customDirB, HiveStorageHelper.switchInProgressFileName),
      );
      await markerB.writeAsString(
        jsonEncode({
          'schema': 1,
          'sourcePath': defaultHiveDir,
          'stagingDir': '.hive-switch-x',
          'files': {
            '${StorageKeys.settingsBox}.hive':
                '0000000000000000000000000000000000000000000000000000000000000000',
          },
        }),
        flush: true,
      );

      final pointer = File(
        p.join(
          tempDir.path,
          'user-data',
          HiveStorageHelper.locationConfigFileName,
        ),
      );
      await pointer.writeAsString(
        jsonEncode({
          'schema': 1,
          'state': 'pending',
          'customPath': customDirB,
          'sourcePath': defaultHiveDir,
        }),
        flush: true,
      );

      HiveStorageHelper.instance.clearCache();
      await HiveStorageHelper.instance.init();
      expect(await HiveStorageHelper.instance.getPath(), defaultHiveDir);
      expect(HiveStorageHelper.instance.lastFallbackError, isNotNull);
      // Unproven files are strictly preserved and marker stays to keep blocking misclassification.
      expect(await note.readAsString(), 'unrelated');
      expect(await modifiedSettings.readAsBytes(), modifiedBytes);
      expect(await unlistedHive.readAsBytes(), unlistedBytes);
      expect(await markerB.exists(), isTrue);

      // Even if user retries switching to B, B still fails closed back to A.
      await HiveStorageHelper.instance.setCustomPath(customDirB);
      await Hive.close();
      HiveStorageHelper.instance.clearCache();

      await HiveStorageHelper.instance.init();
      expect(await HiveStorageHelper.instance.getPath(), defaultHiveDir);
      expect(HiveStorageHelper.instance.lastFallbackError, isNotNull);
      expect(await modifiedSettings.readAsBytes(), modifiedBytes);
      expect(await unlistedHive.readAsBytes(), unlistedBytes);
      await Hive.close();

      // Case 2: truncated/corrupt switch-in-progress marker in C preserves all files in C.
      await Directory(customDirC).create(recursive: true);
      final preservedC = await File(
        p.join(customDirC, '${StorageKeys.settingsBox}.hive'),
      ).writeAsBytes(modifiedBytes, flush: true);
      final markerC = await File(
        p.join(customDirC, HiveStorageHelper.switchInProgressFileName),
      ).writeAsString('{truncated', flush: true);

      await pointer.writeAsString(
        jsonEncode({
          'schema': 1,
          'state': 'pending',
          'customPath': customDirC,
          'sourcePath': defaultHiveDir,
        }),
        flush: true,
      );

      HiveStorageHelper.instance.clearCache();
      await HiveStorageHelper.instance.init();
      expect(await HiveStorageHelper.instance.getPath(), defaultHiveDir);
      expect(HiveStorageHelper.instance.lastFallbackError, isNotNull);
      expect(await preservedC.readAsBytes(), modifiedBytes);
      expect(await markerC.exists(), isTrue);
    },
  );

  test(
    'in-process mid-publish rename failure rolls back cleanly and keeps marker if rollback delete is blocked',
    () async {
      final defaultHiveDir = p.join(tempDir.path, 'user-data', 'hive');
      final customDirB = p.join(tempDir.path, 'fault-publish-B');
      final customDirC = p.join(tempDir.path, 'fault-locked-C');

      await HiveStorageHelper.instance.init();
      final settingsA = await Hive.openBox(StorageKeys.settingsBox);
      await settingsA.put('marker', 'intact-A');
      final historyA = await Hive.openBox(StorageKeys.historyBox);
      await historyA.put('entry', 'history-A');
      await HiveStorageHelper.instance.setCustomPath(customDirB);
      await Hive.close();
      HiveStorageHelper.instance.clearCache();

      final nativeZone = Zone.current;
      final faultStateB = _PublishFaultState();
      await IOOverrides.runZoned(
        () => HiveStorageHelper.instance.init(),
        createDirectory: (path) {
          final realDir = nativeZone.run(() => Directory(path));
          if (p.equals(
            p.normalize(p.absolute(path)),
            p.normalize(p.absolute(defaultHiveDir)),
          )) {
            return _PublishFaultSourceDirectory(
              realDir,
              faultStateB,
              failDeleteOnFirst: false,
            );
          }
          return realDir;
        },
      );

      expect(faultStateB.renameCount, 2);
      expect(await HiveStorageHelper.instance.getPath(), defaultHiveDir);
      expect(HiveStorageHelper.instance.lastFallbackError, isNotNull);
      expect(await Directory(customDirB).exists(), isFalse);
      await Hive.close();

      // Variant: rollback delete of 1st published file also fails -> marker MUST stay on disk,
      // so subsequent switch attempt cleans proven remnant and fails closed instead of opening half-DB.
      HiveStorageHelper.instance.clearCache();
      await HiveStorageHelper.instance.init();
      await HiveStorageHelper.instance.setCustomPath(customDirC);
      await Hive.close();
      HiveStorageHelper.instance.clearCache();

      final faultStateC = _PublishFaultState();
      await IOOverrides.runZoned(
        () => HiveStorageHelper.instance.init(),
        createDirectory: (path) {
          final realDir = nativeZone.run(() => Directory(path));
          if (p.equals(
            p.normalize(p.absolute(path)),
            p.normalize(p.absolute(defaultHiveDir)),
          )) {
            return _PublishFaultSourceDirectory(
              realDir,
              faultStateC,
              failDeleteOnFirst: true,
            );
          }
          return realDir;
        },
      );

      expect(faultStateC.renameCount, 2);
      expect(await HiveStorageHelper.instance.getPath(), defaultHiveDir);
      expect(
        await File(
          p.join(customDirC, HiveStorageHelper.switchInProgressFileName),
        ).exists(),
        isTrue,
      );

      // Next attempt targeting customDirC detects marker, cleans proven remnant, and fails closed.
      await HiveStorageHelper.instance.setCustomPath(customDirC);
      await Hive.close();
      HiveStorageHelper.instance.clearCache();

      await HiveStorageHelper.instance.init();
      expect(await HiveStorageHelper.instance.getPath(), defaultHiveDir);
      expect(HiveStorageHelper.instance.lastFallbackError, isNotNull);
      expect(
        await File(
          p.join(customDirC, HiveStorageHelper.switchInProgressFileName),
        ).exists(),
        isFalse,
      );
      expect(
        await Directory(customDirC)
            .list()
            .where((e) => e is File && p.extension(e.path) == '.hive')
            .toList(),
        isEmpty,
      );
    },
  );

  test(
    'interrupted switch from offline custom source preserves source active pointer and resumes when drive returns',
    () async {
      final defaultHiveDir = p.join(tempDir.path, 'user-data', 'hive');
      final customDirA = p.join(tempDir.path, 'offline-src-A');
      final parkedDirA = p.join(tempDir.path, 'offline-src-A-parked');
      final customDirB = p.join(tempDir.path, 'crashed-dst-B');

      // Activate customDirA first.
      await HiveStorageHelper.instance.init();
      final boxDefault = await Hive.openBox(StorageKeys.settingsBox);
      await boxDefault.put('marker', 'default-data');
      await HiveStorageHelper.instance.setCustomPath(customDirA);
      await Hive.close();
      HiveStorageHelper.instance.clearCache();

      await HiveStorageHelper.instance.init();
      final boxA = await Hive.openBox(StorageKeys.settingsBox);
      await boxA.put('marker', 'real-A-data');
      await Hive.close();

      // Synthesize interrupted switch A -> B, then take source drive A offline.
      await Directory(customDirB).create(recursive: true);
      final srcSettingsA = File(
        p.join(customDirA, '${StorageKeys.settingsBox}.hive'),
      );
      final hashA = await fileSha256(srcSettingsA);
      final halfB = await srcSettingsA.copy(
        p.join(customDirB, '${StorageKeys.settingsBox}.hive'),
      );
      await File(
        p.join(customDirB, HiveStorageHelper.switchInProgressFileName),
      ).writeAsString(
        jsonEncode({
          'schema': 1,
          'sourcePath': customDirA,
          'stagingDir': '.hive-switch-offline',
          'files': {'${StorageKeys.settingsBox}.hive': hashA},
        }),
        flush: true,
      );

      final pointer = File(
        p.join(
          tempDir.path,
          'user-data',
          HiveStorageHelper.locationConfigFileName,
        ),
      );
      await pointer.writeAsString(
        jsonEncode({
          'schema': 1,
          'state': 'pending',
          'customPath': customDirB,
          'sourcePath': customDirA,
        }),
        flush: true,
      );
      await Directory(customDirA).rename(parkedDirA);

      // Cold start while A is offline: aborts B, temporarily uses default, preserves active: A.
      HiveStorageHelper.instance.clearCache();
      await HiveStorageHelper.instance.init();
      expect(await HiveStorageHelper.instance.getPath(), defaultHiveDir);
      expect(HiveStorageHelper.instance.lastFallbackError, isNotNull);
      // Until A returns, B may contain the only readable copy.
      expect(await fileSha256(halfB), hashA);
      expect(
        await File(
          p.join(customDirB, HiveStorageHelper.switchInProgressFileName),
        ).exists(),
        isTrue,
      );
      expect(await Directory(customDirA).exists(), isFalse);
      expect(HiveStorageHelper.instance.getCustomPath(), customDirA);
      final decoded = jsonDecode(await pointer.readAsString()) as Map;
      expect(decoded['state'], 'active');
      expect(decoded['customPath'], customDirA);
      await Hive.close();

      // Drive A returns online: next cold start seamlessly resumes customDirA.
      await Directory(parkedDirA).rename(customDirA);
      HiveStorageHelper.instance.clearCache();
      await HiveStorageHelper.instance.init();
      expect(await HiveStorageHelper.instance.getPath(), customDirA);
      expect(HiveStorageHelper.instance.lastFallbackError, isNull);
      final resumedA = await Hive.openBox(StorageKeys.settingsBox);
      expect(resumedA.get('marker'), 'real-A-data');
    },
  );

  test(
    'resetToDefault keeps live open custom directory before restart and switches cleanly after restart',
    () async {
      final defaultHiveDir = p.join(tempDir.path, 'user-data', 'hive');
      final customDirB = p.join(tempDir.path, 'live-custom-B');

      // Activate customDirB with live open box.
      await HiveStorageHelper.instance.init();
      final boxDefault = await Hive.openBox(StorageKeys.settingsBox);
      await boxDefault.put('marker', 'default-A');
      await HiveStorageHelper.instance.setCustomPath(customDirB);
      await Hive.close();
      HiveStorageHelper.instance.clearCache();

      await HiveStorageHelper.instance.init();
      final boxB = await Hive.openBox(StorageKeys.settingsBox);
      await boxB.put('marker', 'live-B');

      // Call resetToDefault while boxB is still open.
      await HiveStorageHelper.instance.resetToDefault();

      // Before restart: UI config shows null (default), but getPath() MUST stay on live customDirB
      // and must NOT roll back or wipe the pending reset pointer.
      expect(HiveStorageHelper.instance.getCustomPath(), isNull);
      expect(await HiveStorageHelper.instance.getPath(), customDirB);
      expect(HiveStorageHelper.instance.lastFallbackError, isNull);
      final pointer = File(
        p.join(
          tempDir.path,
          'user-data',
          HiveStorageHelper.locationConfigFileName,
        ),
      );
      expect(await pointer.exists(), isTrue);
      final pending = jsonDecode(await pointer.readAsString()) as Map;
      expect(pending['state'], 'pending');
      expect(pending['customPath'], isNull);
      expect(pending['sourcePath'], customDirB);

      // Restart -> cleanly returns to defaultHiveDir without mixing.
      await Hive.close();
      HiveStorageHelper.instance.clearCache();

      await HiveStorageHelper.instance.init();
      expect(await HiveStorageHelper.instance.getPath(), defaultHiveDir);
      expect(HiveStorageHelper.instance.getCustomPath(), isNull);
      expect(await pointer.exists(), isFalse);
      final reopenedA = await Hive.openBox(StorageKeys.settingsBox);
      expect(reopenedA.get('marker'), 'default-A');
    },
  );

  test(
    'startup migrateFromOldLocation skips non-default custom directory across repeated restarts without mixing legacy boxes',
    () async {
      final defaultHiveDir = p.join(tempDir.path, 'user-data', 'hive');
      final legacyHiveDir = p.join(
        tempDir.path,
        'documents',
        'NAI_Launcher',
        'hive',
      );
      final customDirB = p.join(tempDir.path, 'independent-custom-B');

      // Seed preserved legacy boxes in Documents/NAI_Launcher/hive.
      await Directory(legacyHiveDir).create(recursive: true);
      Hive.init(legacyHiveDir);
      final legacyHistory = await Hive.openBox(StorageKeys.historyBox);
      await legacyHistory.put('entry', 'old-legacy-history');
      await Hive.close();

      // Seed independent custom DB B with only settings.hive (no legacy migration marker).
      await Directory(customDirB).create(recursive: true);
      Hive.init(customDirB);
      final seedB = await Hive.openBox(StorageKeys.settingsBox);
      await seedB.put('marker', 'independent-B');
      await Hive.close();

      // Configure customDirB and run full main.dart startup sequence twice.
      await HiveStorageHelper.instance.init();
      await HiveStorageHelper.instance.setCustomPath(customDirB);
      await Hive.close();

      for (var boot = 0; boot < 2; boot++) {
        HiveStorageHelper.instance.clearCache();
        await HiveStorageHelper.instance.init();
        final hivePath = await HiveStorageHelper.instance.getPath();
        await HiveStorageHelper.instance.migrateFromOldLocation(hivePath);

        expect(hivePath, customDirB);
        expect(
          await File(
            p.join(customDirB, '${StorageKeys.historyBox}.hive'),
          ).exists(),
          isFalse,
        );
        expect(
          await File(
            p.join(customDirB, HiveStorageHelper.migrationMarkerFileName),
          ).exists(),
          isFalse,
        );
        final reopenedB = await Hive.openBox(StorageKeys.settingsBox);
        expect(reopenedB.get('marker'), 'independent-B');
        await Hive.close();
      }

      // Reset to default and run startup sequence: default directory STILL migrates legacy normally.
      HiveStorageHelper.instance.clearCache();
      await HiveStorageHelper.instance.init();
      await HiveStorageHelper.instance.resetToDefault();
      await Hive.close();
      HiveStorageHelper.instance.clearCache();

      await HiveStorageHelper.instance.init();
      final resolvedDefault = await HiveStorageHelper.instance.getPath();
      expect(resolvedDefault, defaultHiveDir);
      await HiveStorageHelper.instance.migrateFromOldLocation(resolvedDefault);

      final migratedHistory = await Hive.openBox(StorageKeys.historyBox);
      expect(migratedHistory.get('entry'), 'old-legacy-history');
    },
  );
}
