import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/network/dio_client.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_config.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_storage.dart';
import 'package:nai_launcher/core/storage/secure_storage_service.dart';
import 'package:nai_launcher/core/utils/hive_storage_helper.dart';
import 'package:nai_launcher/core/utils/vibe_library_path_helper.dart';
import 'package:nai_launcher/data/models/auth/saved_account.dart';
import 'package:nai_launcher/data/models/precise_ref/precise_ref_library_entry.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/providers/account_manager_provider.dart';
import 'package:nai_launcher/data/services/precise_ref_library_storage_service.dart';
import 'package:nai_launcher/data/services/vibe_file_storage_service.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/precise_ref_library_provider.dart';
import 'package:nai_launcher/presentation/providers/shortcuts_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_backups.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_installation_import.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/app_logger_test_isolation.dart';

class _OfflineBlockingAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    throw StateError('Offline test blocked HTTP request: ${options.uri}');
  }

  @override
  void close({bool force = false}) {}
}

Dio _createOfflineDio() => Dio()..httpClientAdapter = _OfflineBlockingAdapter();

class _OfflineSubscription extends SubscriptionNotifier {
  @override
  SubscriptionState build() => const SubscriptionState.initial();
}

class _IsolatedPaths extends PathProviderPlatform {
  _IsolatedPaths({required this.supportPath, required this.documentsPath});

  final String supportPath;
  final String documentsPath;

  @override
  Future<String?> getApplicationSupportPath() async => supportPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

class _MemorySecureStorage extends SecureStorageService {
  final Map<String, String> tokens = {};
  final Map<String, String> accessKeys = {};

  @override
  Future<void> saveAccountToken(String accountId, String token) async {
    tokens[accountId] = token;
  }

  @override
  Future<String?> getAccountToken(String accountId) async => tokens[accountId];

  @override
  Future<void> deleteAccountToken(String accountId) async {
    tokens.remove(accountId);
  }

  @override
  Future<void> saveAccountAccessKey(String accountId, String accessKey) async {
    accessKeys[accountId] = accessKey;
  }

  @override
  Future<String?> getAccountAccessKey(String accountId) async =>
      accessKeys[accountId];

  @override
  Future<void> deleteAccountAccessKey(String accountId) async {
    accessKeys.remove(accountId);
  }
}

class _DirectoryPickerStub extends FilePicker {
  _DirectoryPickerStub(this.selectedDirectory);

  final String? selectedDirectory;

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async => selectedDirectory;
}

class _FailingVibeLibraryStorage extends VibeLibraryStorageService {
  _FailingVibeLibraryStorage({required this.shouldFail});

  bool shouldFail;

  final indexed = <String>{'before'};
  @override
  Future<Set<String>> getAllEntryIds() async => {...indexed};

  @override
  Future<void> unlinkEntryMetadata(Iterable<String> ids) async {
    indexed.removeAll(ids);
  }

  @override
  Future<VibeFolderSyncResult> syncWithFileSystem({
    bool removeMissingEntries = false,
    void Function(String id)? onEntryAdded,
  }) async {
    if (shouldFail) {
      indexed.add('committed-by-current-import');
      onEntryAdded?.call('committed-by-current-import');
      indexed.add('imported-in-a-different-window');
      throw StateError('Injected vibe sync failure');
    }
    return const VibeFolderSyncResult(
      scannedCount: 0,
      upsertedCount: 0,
      deletedCount: 0,
      failedCount: 0,
      errors: [],
    );
  }
}

Uint8List _syntheticPngBytes(int tag) => Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  tag & 0xFF,
  (tag >> 8) & 0xFF,
  0x11,
  0x22,
  0x33,
  0x44,
]);

/// Alternates real async I/O ticks with FakeAsync widget pumps so neither
/// dart:io / Isolate.run nor Flutter dialog animations deadlock.
Future<T> _pumpUntil<T>(
  WidgetTester tester,
  Future<T> future, {
  int maxTicks = 240,
}) async {
  var done = false;
  T? result;
  Object? error;
  StackTrace? stack;
  unawaited(
    future.then(
      (value) {
        result = value;
        done = true;
      },
      onError: (Object e, StackTrace s) {
        error = e;
        stack = s;
        done = true;
      },
    ),
  );
  for (var i = 0; i < maxTicks && !done; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  if (!done) {
    throw TimeoutException('Future did not complete within pump budget');
  }
  if (error != null) {
    Error.throwWithStackTrace(error!, stack!);
  }
  return result as T;
}

Future<void> _waitForFinder(
  WidgetTester tester,
  Finder finder, {
  int maxAttempts = 120,
}) async {
  for (var i = 0; i < maxAttempts; i++) {
    if (finder.evaluate().isNotEmpty) {
      await tester.pump(const Duration(milliseconds: 50));
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump(const Duration(milliseconds: 25));
  }
}

Future<void> _safeDeleteDir(Directory dir) async {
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
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    AppLoggerTestIsolation.setUp();
  });
  tearDownAll(AppLoggerTestIsolation.tearDown);

  late Directory tempRoot;
  late Directory currentUserData;
  late Directory currentImages;
  late Directory docsDir;
  late PathProviderPlatform previousPaths;
  FilePicker? previousPicker;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('install-import-tx-');
    currentUserData = await Directory(
      p.join(tempRoot.path, 'new_studio', 'user-data'),
    ).create(recursive: true);
    currentImages = await Directory(
      p.join(tempRoot.path, 'new_current_images'),
    ).create();
    docsDir = await Directory(p.join(tempRoot.path, 'docs')).create();

    previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _IsolatedPaths(
      supportPath: currentUserData.path,
      documentsPath: docsDir.path,
    );
    try {
      previousPicker = FilePicker.platform;
    } catch (_) {
      previousPicker = null;
    }
  });

  tearDown(() async {
    await Hive.close();
    HiveStorageHelper.instance.clearCache();
    VibeLibraryPathHelper.instance.clearCache();
    PathProviderPlatform.instance = previousPaths;
    if (previousPicker != null) {
      FilePicker.platform = previousPicker!;
    }
    await _safeDeleteDir(tempRoot);
  });

  Future<
    ({
      Directory oldInstall,
      Directory oldImages,
      Directory oldVibes,
      Directory oldRefs,
      File oldImageFile,
      File oldRefFile,
      File? oldVibeFile,
      Uint8List oldImageBytes,
      Uint8List oldRefBytes,
      Uint8List? oldVibeBytes,
      String refEntryId,
    })
  >
  createOldInstallation({
    required String name,
    required String themeMode,
    bool corruptRefEntries = false,
    bool includeVibeFile = false,
    bool includeShortcutChange = false,
  }) async {
    final oldInstall = Directory(p.join(tempRoot.path, name));
    final oldUserData = await Directory(
      p.join(oldInstall.path, 'user-data'),
    ).create(recursive: true);
    final oldImages = await Directory(
      p.join(oldUserData.path, 'images'),
    ).create();
    final oldVibes = await Directory(
      p.join(oldUserData.path, 'vibes'),
    ).create();
    final oldRefs = await Directory(
      p.join(oldUserData.path, 'precise_refs'),
    ).create();
    final oldImageFile = File(p.join(oldImages.path, 'sample.png'));
    final oldImageBytes = _syntheticPngBytes(1);
    await oldImageFile.writeAsBytes(oldImageBytes, flush: true);

    const refId = '11111111-1111-4111-8111-111111111111';
    final oldRefFile = File(p.join(oldRefs.path, '$refId.png'));
    final oldRefBytes = _syntheticPngBytes(2);
    await oldRefFile.writeAsBytes(oldRefBytes, flush: true);

    final oldHive = await Directory(
      p.join(oldUserData.path, 'hive'),
    ).create(recursive: true);
    Hive.init(oldHive.path);
    final oldSettings = await Hive.openBox(StorageKeys.settingsBox);
    await oldSettings.putAll({
      StorageKeys.studioThemeMode: themeMode,
      StorageKeys.imageSavePath: oldImages.path,
      StorageKeys.gallerySourcePaths: [oldImages.path],
      StorageKeys.galleryCategoryBasePath: oldImages.path,
      StorageKeys.vibeLibrarySavePath: oldVibes.path,
      StorageKeys.preciseRefLibrarySavePath: oldRefs.path,
    });

    File? oldVibeFile;
    Uint8List? oldVibeBytes;
    if (includeVibeFile) {
      await VibeLibraryPathHelper.instance.setPath(oldVibes.path);
      final vibeFilePath = await VibeFileStorageService().saveVibeToFile(
        VibeReference(
          displayName: 'legacy-vibe-$name',
          vibeEncoding: 'synthetic-encoding-$name',
          thumbnail: _syntheticPngBytes(3),
          rawImageData: _syntheticPngBytes(4),
          strength: 0.5,
          infoExtracted: 0.7,
          encodingModel: ImageModels.animeDiffusionV45Full,
          sourceType: VibeSourceType.naiv4vibe,
        ),
        customName: 'legacy-vibe-$name',
      );
      oldVibeFile = File(vibeFilePath);
      oldVibeBytes = await oldVibeFile.readAsBytes();
    }
    await oldSettings.close();

    if (includeShortcutChange) {
      final oldShortcuts = await Hive.openBox('shortcuts');
      await oldShortcuts.put(
        'shortcut_config',
        jsonEncode(
          ShortcutConfig.createDefault().copyWith(showInMenus: true).toJson(),
        ),
      );
      await oldShortcuts.close();
    }

    final oldAccounts = await Hive.openBox('accounts');
    await oldAccounts.put(
      'saved_accounts',
      jsonEncode([
        SavedAccount(
          id: 'legacy-acc-$name',
          email: 'legacy-$name@example.invalid',
          createdAt: DateTime.utc(2025, 1, 1),
        ),
      ]),
    );
    await oldAccounts.close();

    if (corruptRefEntries) {
      await File(
        p.join(
          oldHive.path,
          '${PreciseRefLibraryStorageService.entriesBoxName}.hive',
        ),
      ).writeAsBytes(const [0xFF, 0x00, 0xAA, 0xBB, 0xCC], flush: true);
    } else {
      PreciseRefLibraryStorageService.registerEntryAdapter();
      final oldRefBox = await Hive.openBox<PreciseRefLibraryEntry>(
        PreciseRefLibraryStorageService.entriesBoxName,
      );
      await oldRefBox.put(
        refId,
        PreciseRefLibraryEntry.create(
          id: refId,
          name: 'Legacy Ref',
          imagePath: oldRefFile.path,
        ).copyWith(isFavorite: true),
      );
      await oldRefBox.close();
    }
    await Hive.close();

    return (
      oldInstall: oldInstall,
      oldImages: oldImages,
      oldVibes: oldVibes,
      oldRefs: oldRefs,
      oldImageFile: oldImageFile,
      oldRefFile: oldRefFile,
      oldVibeFile: oldVibeFile,
      oldImageBytes: oldImageBytes,
      oldRefBytes: oldRefBytes,
      oldVibeBytes: oldVibeBytes,
      refEntryId: refId,
    );
  }

  Future<void> runImportDialog(WidgetTester tester, Future<void> future) async {
    await _waitForFinder(tester, find.byType(InstallationImportPreview));
    expect(find.byType(InstallationImportPreview), findsOneWidget);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(InstallationImportPreview)),
    )!;
    await tester.ensureVisible(find.text(l10n.set_importIt));
    await tester.tap(find.text(l10n.set_importIt));
    await tester.pump();
    await _waitForFinder(tester, find.text(l10n.common_gotIt));
    expect(find.text(l10n.common_gotIt), findsOneWidget);
    await tester.ensureVisible(find.text(l10n.common_gotIt));
    await tester.tap(find.text(l10n.common_gotIt));
    await tester.pump();
    await _pumpUntil(tester, future);
  }

  testWidgets(
    'undoImport restores theme, all imported paths (including absent keys), unlinks refs and synced vibes without moving originals',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => createOldInstallation(
          name: 'old_ok',
          themeMode: 'light',
          includeVibeFile: true,
        ),
      ))!;

      final currentHive = Directory(p.join(currentUserData.path, 'hive'));
      final backupDir = Directory(
        p.join(currentUserData.path, 'settings_backups', 'v2'),
      );
      String? shortcutStoreJson;
      final shortcutStorage = ShortcutStorage.forTesting(
        readConfig: () async => shortcutStoreJson,
        writeConfig: (value) async => shortcutStoreJson = value,
      );
      late Box<dynamic> currentSettingsBox;

      await tester.runAsync(() async {
        await currentHive.create(recursive: true);
        Hive.init(currentHive.path);
        currentSettingsBox = await Hive.openBox(StorageKeys.settingsBox);
        await currentSettingsBox.putAll({
          StorageKeys.studioThemeMode: 'dark',
          StorageKeys.imageSavePath: currentImages.path,
          StorageKeys.gallerySourcePaths: [currentImages.path],
          StorageKeys.galleryCategoryBasePath: currentImages.path,
        });
        await Hive.openBox('accounts');
      });

      final refStorage = PreciseRefLibraryStorageService(
        overrideDirectory: p.join(currentUserData.path, 'precise_refs'),
      );
      final vibeStorage = VibeLibraryStorageService(
        thumbnailNormalizer: (bytes) async => bytes,
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpUntil(tester, refStorage.close());
        await _pumpUntil(tester, vibeStorage.close());
        await _pumpUntil(tester, Hive.close());
      });

      FilePicker.platform = _DirectoryPickerStub(fixture.oldInstall.path);
      BuildContext? hostContext;

      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dioClientProvider.overrideWithValue(_createOfflineDio()),
            imageGenerationDioClientProvider.overrideWithValue(
              _createOfflineDio(),
            ),
            subscriptionNotifierProvider.overrideWith(_OfflineSubscription.new),
            secureStorageServiceProvider.overrideWithValue(
              _MemorySecureStorage(),
            ),
            shortcutStorageProvider.overrideWithValue(shortcutStorage),
            settingsBackupDirectoryProvider.overrideWithValue(
              () async => backupDir,
            ),
            preciseRefLibraryStorageServiceProvider.overrideWithValue(
              refStorage,
            ),
            vibeLibraryStorageServiceProvider.overrideWithValue(vibeStorage),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  hostContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final backupActions = SettingsBackupActions(hostContext!);
      await runImportDialog(tester, importInstallation(backupActions));

      expect(currentSettingsBox.get(StorageKeys.studioThemeMode), 'light');
      expect(
        currentSettingsBox.get(StorageKeys.imageSavePath),
        fixture.oldImages.path,
      );
      expect(
        List<String>.from(
          currentSettingsBox.get(StorageKeys.gallerySourcePaths) as List,
        ),
        [fixture.oldImages.path],
      );
      expect(
        currentSettingsBox.get(StorageKeys.vibeLibrarySavePath),
        fixture.oldVibes.path,
      );
      expect(
        currentSettingsBox.get(StorageKeys.preciseRefLibrarySavePath),
        fixture.oldRefs.path,
      );
      final linkedAfterImport = await _pumpUntil(
        tester,
        refStorage.getAllEntries(),
      );
      expect(linkedAfterImport.map((e) => e.id), contains(fixture.refEntryId));
      final vibesAfterImport = await _pumpUntil(
        tester,
        vibeStorage.getAllEntryIds(),
      );
      expect(vibesAfterImport, isNotEmpty);

      final backupDataBeforeUndo = await _pumpUntil(
        tester,
        backupActions.ref.read(settingsBackupDataProvider.future),
      );
      expect(backupDataBeforeUndo.lastImportAt, isNotNull);

      // Undo restores preferences, all folder paths, deletes previously absent keys,
      // unlinks imported ref and vibe index entries, and never touches original files.
      await _pumpUntil(tester, backupActions.undoImport());

      expect(currentSettingsBox.get(StorageKeys.studioThemeMode), 'dark');
      expect(
        currentSettingsBox.get(StorageKeys.imageSavePath),
        currentImages.path,
      );
      expect(
        List<String>.from(
          currentSettingsBox.get(StorageKeys.gallerySourcePaths) as List,
        ),
        [currentImages.path],
      );
      expect(
        currentSettingsBox.get(StorageKeys.galleryCategoryBasePath),
        currentImages.path,
      );
      expect(
        currentSettingsBox.containsKey(StorageKeys.vibeLibrarySavePath),
        isFalse,
      );
      expect(
        currentSettingsBox.containsKey(StorageKeys.preciseRefLibrarySavePath),
        isFalse,
      );
      expect(await _pumpUntil(tester, refStorage.getAllEntries()), isEmpty);
      expect(await _pumpUntil(tester, vibeStorage.getAllEntryIds()), isEmpty);

      // Original files remain byte-for-byte untouched in their original directories.
      final diskBytes = await tester.runAsync(() async {
        return (
          image: await fixture.oldImageFile.readAsBytes(),
          ref: await fixture.oldRefFile.readAsBytes(),
          vibe: await fixture.oldVibeFile!.readAsBytes(),
        );
      });
      expect(diskBytes!.image, fixture.oldImageBytes);
      expect(diskBytes.ref, fixture.oldRefBytes);
      expect(diskBytes.vibe, fixture.oldVibeBytes);

      final backupDataAfterUndo = await _pumpUntil(
        tester,
        backupActions.ref.read(settingsBackupDataProvider.future),
      );
      expect(backupDataAfterUndo.lastImportAt, isNull);
      await expectLater(
        _pumpUntil(tester, backupActions.undoImport()),
        throwsStateError,
      );
    },
  );

  testWidgets(
    'cold-start mid-transaction failure preserves existing accounts & credentials and rolls back only newly imported items',
    (tester) async {
      final corruptFixture = (await tester.runAsync(
        () => createOldInstallation(
          name: 'old_corrupt',
          themeMode: 'light',
          corruptRefEntries: true,
        ),
      ))!;
      final midFailFixture = (await tester.runAsync(
        () => createOldInstallation(name: 'old_midfail', themeMode: 'light'),
      ))!;

      final currentHive = Directory(p.join(currentUserData.path, 'hive'));
      final backupDir = Directory(
        p.join(currentUserData.path, 'settings_backups', 'v2'),
      );
      String? shortcutStoreJson;
      final shortcutStorage = ShortcutStorage.forTesting(
        readConfig: () async => shortcutStoreJson,
        writeConfig: (value) async => shortcutStoreJson = value,
      );
      late Box<dynamic> currentSettingsBox;

      const existingAccountId = 'existing-real-account-1';
      final secure = _MemorySecureStorage()
        ..tokens[existingAccountId] = 'pst-existing-real-token'
        ..accessKeys[existingAccountId] = 'existing-real-access-key';

      await tester.runAsync(() async {
        await currentHive.create(recursive: true);
        Hive.init(currentHive.path);
        currentSettingsBox = await Hive.openBox(StorageKeys.settingsBox);
        await currentSettingsBox.putAll({
          StorageKeys.studioThemeMode: 'dark',
          StorageKeys.imageSavePath: currentImages.path,
          StorageKeys.gallerySourcePaths: [currentImages.path],
          StorageKeys.galleryCategoryBasePath: currentImages.path,
        });
        final accountsBox = await Hive.openBox('accounts');
        await accountsBox.put(
          'saved_accounts',
          jsonEncode([
            SavedAccount(
              id: existingAccountId,
              email: 'existing@example.invalid',
              isDefault: true,
              createdAt: DateTime.utc(2024, 6, 1),
            ),
          ]),
        );
      });

      final refStorage = PreciseRefLibraryStorageService(
        overrideDirectory: p.join(currentUserData.path, 'precise_refs'),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpUntil(tester, refStorage.close());
        await _pumpUntil(tester, Hive.close());
      });
      final vibeStorage = _FailingVibeLibraryStorage(shouldFail: true);

      BuildContext? hostContext;
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dioClientProvider.overrideWithValue(_createOfflineDio()),
            imageGenerationDioClientProvider.overrideWithValue(
              _createOfflineDio(),
            ),
            subscriptionNotifierProvider.overrideWith(_OfflineSubscription.new),
            secureStorageServiceProvider.overrideWithValue(secure),
            shortcutStorageProvider.overrideWithValue(shortcutStorage),
            settingsBackupDirectoryProvider.overrideWithValue(
              () async => backupDir,
            ),
            preciseRefLibraryStorageServiceProvider.overrideWithValue(
              refStorage,
            ),
            vibeLibraryStorageServiceProvider.overrideWithValue(vibeStorage),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  hostContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final backupActions = SettingsBackupActions(hostContext!);

      // Deliberately do NOT read accountManagerNotifierProvider before import
      // to exercise the cold-start P1-1 path where state.isLoading == true initially.
      FilePicker.platform = _DirectoryPickerStub(
        corruptFixture.oldInstall.path,
      );
      Object? corruptError;
      final corruptFuture = importInstallation(backupActions).catchError((
        Object e,
      ) {
        corruptError = e;
      });
      await _waitForFinder(tester, find.byType(InstallationImportPreview));
      final l10n = AppLocalizations.of(
        tester.element(find.byType(InstallationImportPreview)),
      )!;
      await tester.ensureVisible(find.text(l10n.set_importIt));
      await tester.tap(find.text(l10n.set_importIt));
      await tester.pump();
      await _pumpUntil(tester, corruptFuture);

      expect(corruptError, isA<HiveError>());
      expect(currentSettingsBox.get(StorageKeys.studioThemeMode), 'dark');
      expect(
        currentSettingsBox.get(StorageKeys.imageSavePath),
        currentImages.path,
      );
      expect(
        currentSettingsBox.containsKey(StorageKeys.preciseRefLibrarySavePath),
        isFalse,
      );

      // Case 2: mid-transaction failure AFTER preferences, accounts, paths, and ref links
      // have already been applied -> rolls back ONLY newly added items while preserving
      // existing cold-loaded account and its credentials (P1-1).
      FilePicker.platform = _DirectoryPickerStub(
        midFailFixture.oldInstall.path,
      );
      Object? midFailError;
      final midFailFuture = importInstallation(backupActions).catchError((
        Object e,
      ) {
        midFailError = e;
      });
      await _waitForFinder(tester, find.byType(InstallationImportPreview));
      await tester.ensureVisible(find.text(l10n.set_importIt));
      await tester.tap(find.text(l10n.set_importIt));
      await tester.pump();
      await _pumpUntil(tester, midFailFuture);

      expect(
        midFailError,
        isA<StateError>().having(
          (e) => e.message,
          'cause',
          'Injected vibe sync failure',
        ),
      );
      expect(vibeStorage.indexed, {'before', 'imported-in-a-different-window'});
      expect(currentSettingsBox.get(StorageKeys.studioThemeMode), 'dark');
      expect(
        currentSettingsBox.get(StorageKeys.imageSavePath),
        currentImages.path,
      );
      expect(
        List<String>.from(
          currentSettingsBox.get(StorageKeys.gallerySourcePaths) as List,
        ),
        [currentImages.path],
      );
      expect(
        currentSettingsBox.containsKey(StorageKeys.vibeLibrarySavePath),
        isFalse,
      );
      expect(
        currentSettingsBox.containsKey(StorageKeys.preciseRefLibrarySavePath),
        isFalse,
      );

      // Existing account and its credentials MUST survive rollback intact!
      final survivingAccounts = backupActions.ref
          .read(accountManagerNotifierProvider)
          .accounts;
      expect(survivingAccounts.map((a) => a.id), [existingAccountId]);
      expect(survivingAccounts.single.isDefault, isTrue);
      expect(secure.tokens[existingAccountId], 'pst-existing-real-token');
      expect(secure.accessKeys[existingAccountId], 'existing-real-access-key');

      expect(await _pumpUntil(tester, refStorage.getAllEntries()), isEmpty);
      final refDiskBytes = await tester.runAsync(
        midFailFixture.oldRefFile.readAsBytes,
      );
      expect(refDiskBytes, midFailFixture.oldRefBytes);

      final backupData = await _pumpUntil(
        tester,
        backupActions.ref.read(settingsBackupDataProvider.future),
      );
      expect(backupData.lastImportAt, isNull);
    },
  );

  testWidgets(
    'mid-undo failure rolls back paths & refs cleanly and allows retryable undo (P1-6)',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => createOldInstallation(
          name: 'old_undofail',
          themeMode: 'light',
          includeShortcutChange: true,
        ),
      ))!;

      final currentHive = Directory(p.join(currentUserData.path, 'hive'));
      final backupDir = Directory(
        p.join(currentUserData.path, 'settings_backups', 'v2'),
      );
      String? shortcutStoreJson;
      var failNextShortcutWrite = false;
      final shortcutStorage = ShortcutStorage.forTesting(
        readConfig: () async => shortcutStoreJson,
        writeConfig: (value) async {
          if (failNextShortcutWrite) {
            failNextShortcutWrite = false;
            throw StateError('Injected shortcut write failure during undo');
          }
          shortcutStoreJson = value;
        },
      );
      late Box<dynamic> currentSettingsBox;

      await tester.runAsync(() async {
        await currentHive.create(recursive: true);
        Hive.init(currentHive.path);
        currentSettingsBox = await Hive.openBox(StorageKeys.settingsBox);
        await currentSettingsBox.putAll({
          StorageKeys.studioThemeMode: 'dark',
          StorageKeys.imageSavePath: currentImages.path,
          StorageKeys.gallerySourcePaths: [currentImages.path],
          StorageKeys.galleryCategoryBasePath: currentImages.path,
        });
        await Hive.openBox('accounts');
      });

      final refStorage = PreciseRefLibraryStorageService(
        overrideDirectory: p.join(currentUserData.path, 'precise_refs'),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpUntil(tester, refStorage.close());
        await _pumpUntil(tester, Hive.close());
      });
      final vibeStorage = _FailingVibeLibraryStorage(shouldFail: false);

      FilePicker.platform = _DirectoryPickerStub(fixture.oldInstall.path);
      BuildContext? hostContext;
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dioClientProvider.overrideWithValue(_createOfflineDio()),
            imageGenerationDioClientProvider.overrideWithValue(
              _createOfflineDio(),
            ),
            subscriptionNotifierProvider.overrideWith(_OfflineSubscription.new),
            secureStorageServiceProvider.overrideWithValue(
              _MemorySecureStorage(),
            ),
            shortcutStorageProvider.overrideWithValue(shortcutStorage),
            settingsBackupDirectoryProvider.overrideWithValue(
              () async => backupDir,
            ),
            preciseRefLibraryStorageServiceProvider.overrideWithValue(
              refStorage,
            ),
            vibeLibraryStorageServiceProvider.overrideWithValue(vibeStorage),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  hostContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final backupActions = SettingsBackupActions(hostContext!);
      await runImportDialog(tester, importInstallation(backupActions));

      // Inject failure inside service.undoImport() (shortcut restore step).
      failNextShortcutWrite = true;
      await expectLater(
        _pumpUntil(tester, backupActions.undoImport()),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'cause',
            contains('Injected shortcut write failure during undo'),
          ),
        ),
      );

      // Failed undo must roll back folder paths & refs to imported state AND
      // keep lastImportAt active so the user can retry undo cleanly.
      expect(currentSettingsBox.get(StorageKeys.studioThemeMode), 'light');
      expect(
        currentSettingsBox.get(StorageKeys.imageSavePath),
        fixture.oldImages.path,
      );
      expect(
        (await _pumpUntil(tester, refStorage.getAllEntries())).map((e) => e.id),
        contains(fixture.refEntryId),
      );
      final dataAfterFailedUndo = await _pumpUntil(
        tester,
        backupActions.ref.read(settingsBackupDataProvider.future),
      );
      expect(dataAfterFailedUndo.lastImportAt, isNotNull);

      // Retrying undo now succeeds completely.
      await _pumpUntil(tester, backupActions.undoImport());
      expect(currentSettingsBox.get(StorageKeys.studioThemeMode), 'dark');
      expect(
        currentSettingsBox.get(StorageKeys.imageSavePath),
        currentImages.path,
      );
      expect(await _pumpUntil(tester, refStorage.getAllEntries()), isEmpty);
      final dataAfterRetryUndo = await _pumpUntil(
        tester,
        backupActions.ref.read(settingsBackupDataProvider.future),
      );
      expect(dataAfterRetryUndo.lastImportAt, isNull);
    },
  );

  testWidgets(
    'path-only installation import supports undo, reloads refs even when ref path unchanged (P2-1b), and refuses stale undo',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => createOldInstallation(name: 'old_pathonly', themeMode: 'dark'),
      ))!;

      final currentHive = Directory(p.join(currentUserData.path, 'hive'));
      final backupDir = Directory(
        p.join(currentUserData.path, 'settings_backups', 'v2'),
      );
      String? shortcutStoreJson;
      final shortcutStorage = ShortcutStorage.forTesting(
        readConfig: () async => shortcutStoreJson,
        writeConfig: (value) async => shortcutStoreJson = value,
      );
      late Box<dynamic> currentSettingsBox;

      await tester.runAsync(() async {
        await currentHive.create(recursive: true);
        Hive.init(currentHive.path);
        currentSettingsBox = await Hive.openBox(StorageKeys.settingsBox);
        await currentSettingsBox.putAll({
          StorageKeys.studioThemeMode: 'dark',
          StorageKeys.imageSavePath: currentImages.path,
          StorageKeys.gallerySourcePaths: [currentImages.path],
          StorageKeys.galleryCategoryBasePath: currentImages.path,
          // Pre-point ref path to oldRefs so only ref entries are added while
          // preciseRefLibrarySavePath itself does not change (P2-1b).
          StorageKeys.preciseRefLibrarySavePath: fixture.oldRefs.path,
        });
        await Hive.openBox('accounts');
      });

      final refStorage = PreciseRefLibraryStorageService(
        overrideDirectory: p.join(currentUserData.path, 'precise_refs'),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpUntil(tester, refStorage.close());
        await _pumpUntil(tester, Hive.close());
      });
      final vibeStorage = _FailingVibeLibraryStorage(shouldFail: false);

      FilePicker.platform = _DirectoryPickerStub(fixture.oldInstall.path);
      BuildContext? hostContext;
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dioClientProvider.overrideWithValue(_createOfflineDio()),
            imageGenerationDioClientProvider.overrideWithValue(
              _createOfflineDio(),
            ),
            subscriptionNotifierProvider.overrideWith(_OfflineSubscription.new),
            secureStorageServiceProvider.overrideWithValue(
              _MemorySecureStorage(),
            ),
            shortcutStorageProvider.overrideWithValue(shortcutStorage),
            settingsBackupDirectoryProvider.overrideWithValue(
              () async => backupDir,
            ),
            preciseRefLibraryStorageServiceProvider.overrideWithValue(
              refStorage,
            ),
            vibeLibraryStorageServiceProvider.overrideWithValue(vibeStorage),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  hostContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final backupActions = SettingsBackupActions(hostContext!);
      // Mount preciseRefLibraryNotifierProvider so reload on undo is verified.
      final refNotifierSub = backupActions.ref.listen(
        preciseRefLibraryNotifierProvider,
        (_, _) {},
        fireImmediately: true,
      );
      addTearDown(refNotifierSub.close);

      await runImportDialog(tester, importInstallation(backupActions));

      // Even with zero preference changes, path-only import is undoable.
      final dataAfterImport = await _pumpUntil(
        tester,
        backupActions.ref.read(settingsBackupDataProvider.future),
      );
      expect(dataAfterImport.lastImportAt, isNotNull);
      expect(
        backupActions.ref
            .read(preciseRefLibraryNotifierProvider)
            .entries
            .map((e) => e.id),
        contains(fixture.refEntryId),
      );

      // Manually editing a folder path invalidates undo so newer edits are never overwritten.
      final manualImages = p.join(tempRoot.path, 'manual-override-images');
      await _pumpUntil(
        tester,
        currentSettingsBox.put(StorageKeys.imageSavePath, manualImages),
      );
      backupActions.refresh();
      final dataAfterManualEdit = await _pumpUntil(
        tester,
        backupActions.ref.read(settingsBackupDataProvider.future),
      );
      expect(dataAfterManualEdit.lastImportAt, isNull);
      await expectLater(
        _pumpUntil(tester, backupActions.undoImport()),
        throwsStateError,
      );
      expect(currentSettingsBox.get(StorageKeys.imageSavePath), manualImages);

      // Restore the imported path and confirm undo clears linked refs + reloads provider.
      await _pumpUntil(
        tester,
        currentSettingsBox.put(
          StorageKeys.imageSavePath,
          fixture.oldImages.path,
        ),
      );
      await _pumpUntil(tester, backupActions.undoImport());
      expect(
        backupActions.ref.read(preciseRefLibraryNotifierProvider).entries,
        isEmpty,
      );
      expect(
        currentSettingsBox.get(StorageKeys.preciseRefLibrarySavePath),
        fixture.oldRefs.path,
      );
    },
  );
}
