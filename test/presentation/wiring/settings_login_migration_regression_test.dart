import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nai_launcher/core/constants/app_version.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/network/dio_client.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/core/settings/settings_preferences_service.dart';
import 'package:nai_launcher/core/settings/studio_settings_backups.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_config.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/secure_storage_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_auth_api_service.dart';
import 'package:nai_launcher/data/models/auth/saved_account.dart';
import 'package:nai_launcher/data/models/precise_ref/precise_ref_library_entry.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/providers/account_manager_provider.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/services/installation_profile_import.dart';
import 'package:nai_launcher/data/services/precise_ref_library_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/l10n/app_localizations_zh.dart';
import 'package:nai_launcher/presentation/providers/settings_navigation_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_page.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_installation_import.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_wiring.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/settings/settings_preferences_service_test.dart'
    show MemoryStorage;
import '../../helpers/app_logger_test_isolation.dart';
import '../../helpers/studio_capture_fonts.dart';
import '../screens/brand_entry_test.dart' as brand;

const _tokenA = 'pst-offline-c35-token-a';
const _tokenB = 'pst-offline-c35-token-b';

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

class _FakeAuthApi extends NAIAuthApiService {
  _FakeAuthApi() : super(Dio()..httpClientAdapter = _OfflineBlockingAdapter());

  final List<String> validatedTokens = [];
  final List<({String token, NaiApiEndpointConfig endpoint, bool allowAny})>
  calls = [];

  @override
  Future<Map<String, dynamic>> validateToken(
    String token, {
    NaiApiEndpointConfig endpoint = NaiApiEndpointConfig.official,
    bool allowAnyTokenFormat = false,
    CancelToken? cancelToken,
  }) async {
    validatedTokens.add(token);
    calls.add((
      token: token,
      endpoint: endpoint,
      allowAny: allowAnyTokenFormat,
    ));
    return {'tier': 3, 'active': true, 'trainingStepsLeft': null};
  }
}

class _MemorySecureStorage extends SecureStorageService {
  String? accessToken;
  final Map<String, String> accountTokens = {};

  @override
  Future<String?> getAccessToken() async => accessToken;

  @override
  Future<void> saveAuth({
    required String accessToken,
    required DateTime expiry,
    String? email,
  }) async {
    this.accessToken = accessToken;
  }

  @override
  Future<void> clearAuth() async {
    accessToken = null;
  }

  @override
  Future<String?> getAccountToken(String accountId) async =>
      accountTokens[accountId];
}

class _StaticAccountManager extends AccountManagerNotifier {
  _StaticAccountManager(this._accounts, {this.endpoints = const {}});

  final List<SavedAccount> _accounts;
  final Map<String, NaiApiEndpointConfig> endpoints;

  @override
  AccountManagerState build() => AccountManagerState(
    accounts: _accounts,
    accountApiEndpoints: endpoints,
    isLoading: false,
  );

  @override
  Future<String?> getAccountToken(String accountId) async =>
      ref.read(secureStorageServiceProvider).getAccountToken(accountId);

  @override
  Future<void> updateLastUsed(String accountId) async {}
}

class _OfflineAuth extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.unauthenticated);
}

class _OfflineSubscription extends SubscriptionNotifier {
  @override
  SubscriptionState build() => const SubscriptionState.initial();
}

class _MemoryLocalStorage extends LocalStorageService {
  final Map<String, Object?> values = {};

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      values[key] as T? ?? defaultValue;

  @override
  Future<void> setSetting<T>(String key, T value) async {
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

  setUpAll(() async {
    AppLoggerTestIsolation.setUp();
    await loadStudioCaptureFonts();
    final loader = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await loader.load();
    PackageInfo.setMockInitialValues(
      appName: 'Studio (offline)',
      packageName: 'nai_launcher',
      version: '3.3.5',
      buildNumber: '246',
      buildSignature: '',
    );
    await AppVersion.initialize();
  });

  tearDownAll(AppLoggerTestIsolation.tearDown);

  group('C35: explicit default account selection and auto-login', () {
    for (final useDefault in ['B', 'A', 'none']) {
      testWidgets('LoginScreen preselects default=$useDefault with recent=A', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({'auto_login': false});
        SavedAccount account(String id, int day) => SavedAccount(
          id: id,
          email: '$id@example.invalid',
          nickname: 'Profile-$id',
          createdAt: DateTime(2026),
          lastUsedAt: DateTime(2026, 1, day),
          isDefault: id == useDefault,
        );
        await brand.pumpEntry(
          tester,
          accounts: [account('B', 1), account('A', 2)],
        );

        final selector = find.byKey(const Key('auth_account_selector'));
        bool isSelected(String id) => find
            .descendant(of: selector, matching: find.text('Profile-$id'))
            .evaluate()
            .isNotEmpty;

        expect(isSelected('B'), useDefault == 'B');
        expect(isSelected('A'), useDefault != 'B');

        // Manual switch remains honored.
        await tester.tap(selector);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('auth_account_A')));
        await tester.pumpAndSettle();
        expect(isSelected('A'), isTrue);
      });
    }

    test(
      'auto-login step 2 prefers explicit default B over recent A and respects auto_login=false',
      () async {
        final accounts = [
          SavedAccount(
            id: 'B',
            email: 'b@example.invalid',
            nickname: 'Profile-B',
            createdAt: DateTime(2026),
            lastUsedAt: DateTime(2026, 1, 1),
            isDefault: true,
          ),
          SavedAccount(
            id: 'A',
            email: 'a@example.invalid',
            nickname: 'Profile-A',
            createdAt: DateTime(2026),
            lastUsedAt: DateTime(2026, 1, 2),
          ),
        ];

        // Auto-login ON, no global token -> picks explicit default B.
        SharedPreferences.setMockInitialValues({'auto_login': true});
        final secureOn = _MemorySecureStorage()
          ..accountTokens['A'] = _tokenA
          ..accountTokens['B'] = _tokenB;
        final apiOn = _FakeAuthApi();
        final containerOn = ProviderContainer(
          overrides: [
            secureStorageServiceProvider.overrideWithValue(secureOn),
            naiAuthApiServiceProvider.overrideWithValue(apiOn),
            accountManagerNotifierProvider.overrideWith(
              () => _StaticAccountManager(accounts),
            ),
          ],
        );
        addTearDown(containerOn.dispose);

        containerOn.read(authNotifierProvider);
        for (var i = 0; i < 40; i++) {
          if (containerOn.read(authNotifierProvider).status !=
              AuthStatus.loading) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(containerOn.read(authNotifierProvider).accountId, 'B');
        expect(apiOn.validatedTokens, [_tokenB]);

        // Auto-login OFF -> stays unauthenticated without network calls.
        SharedPreferences.setMockInitialValues({'auto_login': false});
        final secureOff = _MemorySecureStorage()
          ..accountTokens['A'] = _tokenA
          ..accountTokens['B'] = _tokenB;
        final apiOff = _FakeAuthApi();
        final containerOff = ProviderContainer(
          overrides: [
            secureStorageServiceProvider.overrideWithValue(secureOff),
            naiAuthApiServiceProvider.overrideWithValue(apiOff),
            accountManagerNotifierProvider.overrideWith(
              () => _StaticAccountManager(accounts),
            ),
          ],
        );
        addTearDown(containerOff.dispose);

        containerOff.read(authNotifierProvider);
        for (var i = 0; i < 40; i++) {
          if (containerOff.read(authNotifierProvider).status !=
              AuthStatus.loading) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(
          containerOff.read(authNotifierProvider).status,
          AuthStatus.unauthenticated,
        );
        expect(apiOff.validatedTokens, isEmpty);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(AuthNotifier.autoLoginPreferenceKey), isFalse);
      },
    );

    test(
      'multi-account endpoint switching isolates official vs third-party default B and handles missing token',
      () async {
        final relayEndpoint = NaiApiEndpointConfig.fromInput(
          mainBaseUrl: 'https://relay.invalid/v1',
        );
        const relayToken = 'relay-offline-c35-token';
        final accounts = [
          SavedAccount(
            id: 'B',
            email: 'b@example.invalid',
            nickname: 'Default-B',
            createdAt: DateTime(2026),
            lastUsedAt: DateTime(2026, 1, 1),
            isDefault: true,
          ),
          SavedAccount(
            id: 'A',
            email: 'a@example.invalid',
            nickname: 'Recent-A',
            createdAt: DateTime(2026),
            lastUsedAt: DateTime(2026, 1, 2),
          ),
        ];

        // 1) Official default B beats recent third-party A and resets endpoint.
        SharedPreferences.setMockInitialValues({'auto_login': true});
        final secureOfficial = _MemorySecureStorage()
          ..accountTokens['A'] = relayToken
          ..accountTokens['B'] = _tokenB;
        final apiOfficial = _FakeAuthApi();
        final cOfficial = ProviderContainer(
          overrides: [
            secureStorageServiceProvider.overrideWithValue(secureOfficial),
            naiAuthApiServiceProvider.overrideWithValue(apiOfficial),
            accountManagerNotifierProvider.overrideWith(
              () => _StaticAccountManager(
                accounts,
                endpoints: {'A': relayEndpoint},
              ),
            ),
          ],
        );
        addTearDown(cOfficial.dispose);
        cOfficial.read(naiApiEndpointServiceProvider).setCurrent(relayEndpoint);
        cOfficial.read(authNotifierProvider);
        for (var i = 0; i < 40; i++) {
          if (cOfficial.read(authNotifierProvider).status !=
              AuthStatus.loading) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(cOfficial.read(authNotifierProvider).accountId, 'B');
        expect(apiOfficial.calls.single.token, _tokenB);
        expect(apiOfficial.calls.single.endpoint.isOfficial, isTrue);
        expect(apiOfficial.calls.single.allowAny, isFalse);
        expect(
          cOfficial.read(naiApiEndpointServiceProvider).current.isOfficial,
          isTrue,
        );

        // 2) Third-party default B beats recent official A and binds B's endpoint.
        SharedPreferences.setMockInitialValues({'auto_login': true});
        final secureRelay = _MemorySecureStorage()
          ..accountTokens['A'] = _tokenA
          ..accountTokens['B'] = relayToken;
        final apiRelay = _FakeAuthApi();
        final cRelay = ProviderContainer(
          overrides: [
            secureStorageServiceProvider.overrideWithValue(secureRelay),
            naiAuthApiServiceProvider.overrideWithValue(apiRelay),
            accountManagerNotifierProvider.overrideWith(
              () => _StaticAccountManager(
                accounts,
                endpoints: {'B': relayEndpoint},
              ),
            ),
          ],
        );
        addTearDown(cRelay.dispose);
        cRelay.read(authNotifierProvider);
        for (var i = 0; i < 40; i++) {
          if (cRelay.read(authNotifierProvider).status != AuthStatus.loading) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(cRelay.read(authNotifierProvider).accountId, 'B');
        expect(apiRelay.calls.single.token, relayToken);
        expect(apiRelay.calls.single.endpoint.isThirdParty, isTrue);
        expect(apiRelay.calls.single.allowAny, isTrue);
        expect(
          cRelay.read(naiApiEndpointServiceProvider).current.mainBaseUrl,
          relayEndpoint.mainBaseUrl,
        );

        // 3) Missing token for default B does not silently log into recent A.
        SharedPreferences.setMockInitialValues({'auto_login': true});
        final secureMissing = _MemorySecureStorage()
          ..accountTokens['A'] = _tokenA;
        final apiMissing = _FakeAuthApi();
        final cMissing = ProviderContainer(
          overrides: [
            secureStorageServiceProvider.overrideWithValue(secureMissing),
            naiAuthApiServiceProvider.overrideWithValue(apiMissing),
            accountManagerNotifierProvider.overrideWith(
              () => _StaticAccountManager(accounts),
            ),
          ],
        );
        addTearDown(cMissing.dispose);
        cMissing.read(authNotifierProvider);
        for (var i = 0; i < 40; i++) {
          if (cMissing.read(authNotifierProvider).status !=
              AuthStatus.loading) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(
          cMissing.read(authNotifierProvider).status,
          AuthStatus.unauthenticated,
        );
        expect(apiMissing.calls, isEmpty);
      },
    );
  });

  group('C36: first-mount SettingsWiring consumes pending section request', () {
    late Directory hiveDir;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      hiveDir = await Directory.systemTemp.createTemp('settings_c36_');
      Hive.init(hiveDir.path);
      for (final name in [
        StorageKeys.settingsBox,
        StorageKeys.historyBox,
        StorageKeys.cacheBox,
        StorageKeys.tagCacheBox,
        StorageKeys.galleryBox,
        StorageKeys.statisticsCacheBox,
      ]) {
        await Hive.openBox(name);
      }
    });

    tearDown(() async {
      await Hive.close();
      await hiveDir.delete(recursive: true);
    });

    for (final target in [
      (SettingsPageId.account, settingsAccountOpenRequestProvider),
      (SettingsPageId.bridges, settingsBridgeOpenRequestProvider),
      (SettingsPageId.generation, settingsGenerationOpenRequestProvider),
    ]) {
      testWidgets('opens directly to ${target.$1.name} and clears request', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1500, 1200);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final container = ProviderContainer(
          overrides: [
            localStorageServiceProvider.overrideWithValue(
              _MemoryLocalStorage(),
            ),
            secureStorageServiceProvider.overrideWithValue(
              _MemorySecureStorage(),
            ),
            authNotifierProvider.overrideWith(_OfflineAuth.new),
            accountManagerNotifierProvider.overrideWith(
              () => _StaticAccountManager(const []),
            ),
            subscriptionNotifierProvider.overrideWith(_OfflineSubscription.new),
            dioClientProvider.overrideWith((_) => throw StateError('offline')),
            imageGenerationDioClientProvider.overrideWith(
              (_) => throw StateError('offline'),
            ),
          ],
        );
        addTearDown(container.dispose);

        // Fire request BEFORE SettingsWiring mounts for the first time.
        container.read(target.$2.notifier).state++;
        expect(container.read(target.$2), 1);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: GeistTheme.light,
              locale: const Locale('zh'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              ),
              home: const Scaffold(body: SettingsWiring()),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        final page = tester.widget<SettingsPage>(find.byType(SettingsPage));
        expect(page.data.page, target.$1);
        expect(container.read(target.$2), 0);

        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });

  group(
    'C37: v2 settings import normalizes shortcuts for undo and rollback',
    () {
      late Directory root;
      late MemoryStorage storage;
      late ShortcutConfig shortcuts;
      late StudioSettingsBackups backups;

      setUp(() {
        root = Directory.systemTemp.createTempSync('settings_c37_');
        storage = MemoryStorage()..values[StorageKeys.studioThemeMode] = 'dark';
        shortcuts = ShortcutConfig.createDefault();
        backups = StudioSettingsBackups(
          preferences: SettingsPreferencesService(storage),
          directory: Directory(p.join(root.path, 'v2')),
          readShortcuts: () => shortcuts,
          writeShortcuts: (value) async {
            shortcuts = ShortcutConfig.fromJson(
              value.toJson(),
            ).withCurrentDefaults();
          },
        );
      });

      tearDown(() async => root.delete(recursive: true));

      String legacyExport({
        required String themeMode,
        required bool showInMenus,
      }) {
        final rawShortcuts = ShortcutConfig.createDefault()
            .copyWith(showInMenus: showInMenus)
            .toJson();
        final bindings = Map<String, dynamic>.from(
          rawShortcuts['bindings'] as Map,
        );
        bindings.remove(bindings.keys.first);
        rawShortcuts['bindings'] = bindings;
        return jsonEncode({
          'schema': 'wof.studio.settings',
          'version': 2,
          'created_at': DateTime.utc(2026, 12, 26).toIso8601String(),
          'reason': 'export',
          'preferences': {StorageKeys.studioThemeMode: themeMode},
          'shortcuts': rawShortcuts,
        });
      }

      test(
        'immediate undoImport works after importing older v2 export',
        () async {
          final changes = backups.decode(
            legacyExport(themeMode: 'light', showInMenus: true),
          );
          await backups.apply(changes, expected: backups.capture());

          expect(storage.values[StorageKeys.studioThemeMode], 'light');
          expect(shortcuts.showInMenus, isTrue);
          expect(await backups.lastImportAt(), isNotNull);

          await backups.undoImport();
          expect(storage.values[StorageKeys.studioThemeMode], 'dark');
          expect(shortcuts.showInMenus, isFalse);
          expect(await backups.lastImportAt(), isNull);
        },
      );

      test(
        'failure after shortcut write rolls back both preferences and shortcuts',
        () async {
          storage.failKey = 'settings_last_import_v2';
          final changes = backups.decode(
            legacyExport(themeMode: 'light', showInMenus: true),
          );
          await expectLater(
            backups.apply(changes, expected: backups.capture()),
            throwsStateError,
          );

          expect(storage.values[StorageKeys.studioThemeMode], 'dark');
          expect(shortcuts.showInMenus, isFalse);
          expect(await backups.lastImportAt(), isNull);
        },
      );
    },
  );

  group('C38: multi-folder precise reference discovery and migration report', () {
    late Directory root;
    late Directory docsDir;
    late Directory currentUserData;
    late Directory oldRefsCustom;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('refs_c38_');
      docsDir = await Directory(p.join(root.path, 'docs')).create();
      currentUserData = await Directory(
        p.join(root.path, 'current', 'user-data'),
      ).create(recursive: true);
      oldRefsCustom = await Directory(
        p.join(root.path, 'custom_refs'),
      ).create(recursive: true);
    });

    tearDown(() async {
      await Hive.close();
      await root.delete(recursive: true);
    });

    test(
      'discovers prior default, custom, and legacy Docs folders, deduplicates, and reports skipped/missing',
      () async {
        final multiRoot = await Directory(
          p.join(root.path, 'multi_old', 'user-data'),
        ).create(recursive: true);
        final multiHive = await Directory(
          p.join(multiRoot.path, 'hive'),
        ).create(recursive: true);
        final multiDefaultRefs = await Directory(
          p.join(multiRoot.path, 'precise_refs'),
        ).create();

        PreciseRefLibraryStorageService.registerEntryAdapter();
        final entryA = PreciseRefLibraryEntry.create(
          id: '11111111-1111-4111-8111-111111111111',
          name: 'DefaultFolderRef',
          imagePath: p.join(
            multiDefaultRefs.path,
            '11111111-1111-4111-8111-111111111111.png',
          ),
        ).copyWith(isFavorite: true);
        final entryB = PreciseRefLibraryEntry.create(
          id: '22222222-2222-4222-8222-222222222222',
          name: 'CustomFolderRef',
          imagePath: p.join(
            oldRefsCustom.path,
            '22222222-2222-4222-8222-222222222222.png',
          ),
        ).copyWith(isFavorite: true);
        final entryMissing = PreciseRefLibraryEntry.create(
          id: '44444444-4444-4444-8444-444444444444',
          name: 'MissingFileRef',
          imagePath: p.join(
            oldRefsCustom.path,
            '44444444-4444-4444-8444-444444444444.png',
          ),
        );
        final entryUnmanaged = PreciseRefLibraryEntry.create(
          id: '55555555-5555-4555-8555-555555555555',
          name: 'UnmanagedNameRef',
          imagePath: p.join(oldRefsCustom.path, 'not-a-uuid.png'),
        );
        await File(entryA.imagePath).writeAsBytes(_syntheticPng(1));
        await File(entryB.imagePath).writeAsBytes(_syntheticPng(2));

        Hive.init(multiHive.path);
        final oldSettings = await Hive.openBox(StorageKeys.settingsBox);
        await oldSettings.put(
          StorageKeys.preciseRefLibrarySavePath,
          oldRefsCustom.path,
        );
        await oldSettings.close();
        final oldEntries = await Hive.openBox<PreciseRefLibraryEntry>(
          PreciseRefLibraryStorageService.entriesBoxName,
        );
        await oldEntries.put(entryA.id, entryA);
        await oldEntries.put(entryB.id, entryB);
        await oldEntries.put(entryMissing.id, entryMissing);
        await oldEntries.put(entryUnmanaged.id, entryUnmanaged);
        await oldEntries.close();
        await Hive.close();

        // Legacy Documents-only installation.
        final legacyRoot = await Directory(
          p.join(root.path, 'legacy_old', 'user-data'),
        ).create(recursive: true);
        final legacyHive = await Directory(
          p.join(legacyRoot.path, 'hive'),
        ).create(recursive: true);
        final legacyDocsRefs = await Directory(
          p.join(docsDir.path, 'NAI_Launcher', 'precise_refs'),
        ).create(recursive: true);
        final entryLegacy = PreciseRefLibraryEntry.create(
          id: '33333333-3333-4333-8333-333333333333',
          name: 'LegacyDocsRef',
          imagePath: p.join(
            legacyDocsRefs.path,
            '33333333-3333-4333-8333-333333333333.png',
          ),
        );
        await File(entryLegacy.imagePath).writeAsBytes(_syntheticPng(3));
        Hive.init(legacyHive.path);
        final legacySettings = await Hive.openBox(StorageKeys.settingsBox);
        await legacySettings.put(StorageKeys.studioThemeMode, 'dark');
        await legacySettings.close();
        final legacyEntriesBox = await Hive.openBox<PreciseRefLibraryEntry>(
          PreciseRefLibraryStorageService.entriesBoxName,
        );
        await legacyEntriesBox.put(entryLegacy.id, entryLegacy);
        await legacyEntriesBox.close();
        await Hive.close();

        final currentHive = await Directory(
          p.join(currentUserData.path, 'hive'),
        ).create(recursive: true);
        Hive.init(currentHive.path);
        await Hive.openBox(StorageKeys.settingsBox);

        final multiProfile = (await InstallationProfile.inspect(
          multiRoot,
          currentUserData,
        ))!;
        final multiPaths = await multiProfile.folderSettings({});
        final library = PreciseRefLibraryStorageService(
          overrideDirectory: oldRefsCustom.path,
        );
        addTearDown(() async => library.close());

        final target =
            multiPaths[StorageKeys.preciseRefLibrarySavePath] as String;
        final report1 = await multiProfile.linkReferencesWithReport(
          library,
          target,
        );
        expect(report1.linkedIds.toSet(), {entryA.id, entryB.id});
        expect(report1.needsRelocation, [entryMissing.id]);
        expect(report1.skipped, [entryUnmanaged.id]);
        expect(report1.failures[entryMissing.id], 'missing_file');
        expect(report1.failures[entryUnmanaged.id], 'unmanaged_file');

        final savedAfter1 = await library.getAllEntries();
        expect(savedAfter1.map((e) => e.id).toSet(), {entryA.id, entryB.id});
        expect(savedAfter1.every((e) => e.isFavorite), isTrue);
        expect(await File(entryA.imagePath).exists(), isTrue);
        expect(await File(entryB.imagePath).exists(), isTrue);

        // Repeat migration is idempotent and does not duplicate entries.
        final report2 = await multiProfile.linkReferencesWithReport(
          library,
          target,
        );
        expect(report2.linkedIds, isEmpty);
        expect(report2.alreadyLinked.toSet(), {entryA.id, entryB.id});
        expect(await library.getAllEntries(), hasLength(2));

        // Legacy Documents/NAI_Launcher/precise_refs is discovered.
        final legacyProfile = (await InstallationProfile.inspect(
          legacyRoot,
          currentUserData,
          legacyGallery: Directory(
            p.join(docsDir.path, 'NAI_Launcher', 'images'),
          ),
        ))!;
        expect(
          legacyProfile.folders[ProfileFolder.references],
          contains(legacyDocsRefs.path),
        );
        final legacyPaths = await legacyProfile.folderSettings({});
        expect(
          legacyPaths[StorageKeys.preciseRefLibrarySavePath],
          legacyDocsRefs.path,
        );
      },
    );

    test(
      'remapped missing folder, duplicate entry IDs, and corrupt index deferral work cleanly',
      () async {
        final oldRoot = await Directory(
          p.join(root.path, 'remap_old', 'user-data'),
        ).create(recursive: true);
        final oldHive = await Directory(
          p.join(oldRoot.path, 'hive'),
        ).create(recursive: true);
        final oldDefaultRefs = await Directory(
          p.join(oldRoot.path, 'precise_refs'),
        ).create();
        final missingCustomDir = p.join(root.path, 'missing_custom_refs');
        final relocatedDir = await Directory(
          p.join(root.path, 'relocated_refs'),
        ).create(recursive: true);

        PreciseRefLibraryStorageService.registerEntryAdapter();
        const idDefault = '66666666-6666-4666-8666-666666666666';
        const idRelocated = '77777777-7777-4777-8777-777777777777';
        final entryDefault = PreciseRefLibraryEntry.create(
          id: idDefault,
          name: 'DefaultKept',
          imagePath: p.join(oldDefaultRefs.path, '$idDefault.png'),
        );
        final entryRelocated = PreciseRefLibraryEntry.create(
          id: idRelocated,
          name: 'RemappedRef',
          imagePath: p.join(missingCustomDir, '$idRelocated.png'),
        );
        await File(entryDefault.imagePath).writeAsBytes(_syntheticPng(4));
        await File(
          p.join(relocatedDir.path, '$idRelocated.png'),
        ).writeAsBytes(_syntheticPng(5));

        Hive.init(oldHive.path);
        final oldSettings = await Hive.openBox(StorageKeys.settingsBox);
        await oldSettings.put(
          StorageKeys.preciseRefLibrarySavePath,
          missingCustomDir,
        );
        await oldSettings.close();
        final oldEntries = await Hive.openBox<PreciseRefLibraryEntry>(
          PreciseRefLibraryStorageService.entriesBoxName,
        );
        await oldEntries.put(entryDefault.id, entryDefault);
        await oldEntries.put(entryRelocated.id, entryRelocated);
        await oldEntries.close();
        await Hive.close();

        final currentHive = await Directory(
          p.join(currentUserData.path, 'hive'),
        ).create(recursive: true);
        Hive.init(currentHive.path);
        await Hive.openBox(StorageKeys.settingsBox);

        final profile = (await InstallationProfile.inspect(
          oldRoot,
          currentUserData,
        ))!;
        final replacements = {missingCustomDir: relocatedDir.path};
        final mappedPaths = await profile.folderSettings(replacements);
        final target =
            mappedPaths[StorageKeys.preciseRefLibrarySavePath] as String;
        expect(target, relocatedDir.path);

        final library = PreciseRefLibraryStorageService(
          overrideDirectory: relocatedDir.path,
        );
        addTearDown(() async => library.close());

        final report = await profile.linkReferencesWithReport(
          library,
          target,
          replacements: replacements,
          preloadedEntries: [entryDefault, entryRelocated, entryRelocated],
        );
        expect(report.linkedIds.toSet(), {idDefault, idRelocated});
        expect(report.recoverable[idDefault], entryDefault.imagePath);
        expect(
          report.recoverable[idRelocated],
          p.join(relocatedDir.path, '$idRelocated.png'),
        );
        expect(report.needsRelocation, isEmpty);
        expect(report.skipped, [idRelocated]);
        expect(report.failures[idRelocated], 'duplicate');
      },
    );

    test(
      'corrupt reference index defers HiveError to readReferenceEntries for #117 transaction',
      () async {
        final corruptRoot = await Directory(
          p.join(root.path, 'corrupt_old', 'user-data'),
        ).create(recursive: true);
        final corruptHive = await Directory(
          p.join(corruptRoot.path, 'hive'),
        ).create(recursive: true);
        Hive.init(corruptHive.path);
        final corruptSettings = await Hive.openBox(StorageKeys.settingsBox);
        await corruptSettings.put(StorageKeys.studioThemeMode, 'dark');
        await corruptSettings.close();
        await Hive.close();
        await File(
          p.join(
            corruptHive.path,
            '${PreciseRefLibraryStorageService.entriesBoxName}.hive',
          ),
        ).writeAsBytes([1, 2, 3, 4], flush: true);

        final corruptProfile = (await InstallationProfile.inspect(
          corruptRoot,
          currentUserData,
        ))!;
        await expectLater(
          corruptProfile.readReferenceEntries(),
          throwsA(isA<HiveError>()),
        );
      },
    );

    testWidgets(
      'C38 feedback: partial-success summary reports all categories and preview refreshes on directory remap',
      (tester) async {
        final l10n = AppLocalizationsZh();
        const partial = PreciseRefMigrationReport(
          recoverable: {'a': 'a.png', 'b': 'b.png'},
          alreadyLinked: ['c'],
          needsRelocation: ['d'],
          skipped: ['e', 'f'],
          failures: {
            'd': 'missing_file',
            'e': 'unmanaged_file',
            'f': 'duplicate',
          },
        );
        final postSummary = formatReferenceMigrationSummary(l10n, partial);
        expect(postSummary, contains(l10n.set_stPrPath));
        expect(postSummary, contains('已链接 2 项'));
        expect(postSummary, contains('已存在 1 项'));
        expect(postSummary, contains('需重新定位 1 项'));
        expect(postSummary, contains('跳过 2 项'));
        expect(postSummary, contains('文件缺失 × 1'));
        expect(postSummary, contains('非托管文件 × 1'));
        expect(postSummary, contains('重复记录 × 1'));

        final (profile, missingRefs, relocatedRefs) = (await tester.runAsync(
          () async {
            final oldRoot = await Directory(
              p.join(root.path, 'preview_old', 'user-data'),
            ).create(recursive: true);
            final oldHive = await Directory(
              p.join(oldRoot.path, 'hive'),
            ).create(recursive: true);
            final missingRefs = p.join(root.path, 'preview_missing_refs');
            final relocatedRefs = await Directory(
              p.join(root.path, 'preview_relocated_refs'),
            ).create(recursive: true);
            Hive.init(oldHive.path);
            final settings = await Hive.openBox(StorageKeys.settingsBox);
            await settings.put(
              StorageKeys.preciseRefLibrarySavePath,
              missingRefs,
            );
            await settings.close();
            await Hive.close();

            final profile = (await InstallationProfile.inspect(
              oldRoot,
              currentUserData,
            ))!;
            return (profile, missingRefs, relocatedRefs);
          },
        ))!;
        const initialReport = PreciseRefMigrationReport(
          needsRelocation: ['d'],
          failures: {'d': 'missing_file'},
        );
        const remappedReport = PreciseRefMigrationReport(
          recoverable: {'d': 'relocated/d.png'},
        );
        Map<String, String>? receivedReplacements;

        await tester.pumpWidget(
          MaterialApp(
            theme: GeistTheme.light,
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: InstallationImportPreview(
                profile: profile,
                chooseDirectory: () async => relocatedRefs.path,
                referencePreview: initialReport,
                onReplacementsChanged: (next) async {
                  receivedReplacements = next;
                  return remappedReport;
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<Text>(find.byKey(const Key('import-refs-report'))).data,
          formatReferenceMigrationSummary(l10n, initialReport, preview: true),
        );

        await tester.tap(find.text(l10n.set_choose));
        await tester.pumpAndSettle();
        expect(receivedReplacements, {missingRefs: relocatedRefs.path});
        expect(
          tester.widget<Text>(find.byKey(const Key('import-refs-report'))).data,
          formatReferenceMigrationSummary(l10n, remappedReport, preview: true),
        );
      },
    );
  });
}
