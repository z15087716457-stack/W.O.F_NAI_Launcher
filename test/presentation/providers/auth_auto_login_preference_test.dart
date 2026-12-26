import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/crypto/nai_crypto_service.dart';
import 'package:nai_launcher/core/network/dio_client.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_storage.dart';
import 'package:nai_launcher/core/storage/application_storage.dart';
import 'package:nai_launcher/core/storage/secure_storage_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_auth_api_service.dart';
import 'package:nai_launcher/data/models/auth/saved_account.dart';
import 'package:nai_launcher/data/models/auth/saved_account_directory.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/providers/account_manager_provider.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/auth_mode_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/shortcuts_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/themes/app_theme.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/widgets/auth/credentials_login_form.dart';
import 'package:nai_launcher/presentation/widgets/auth/entry_controls.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_edits.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_values.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import '../../helpers/app_logger_test_isolation.dart';
import '../../helpers/studio_capture_fonts.dart';

const _tokenA = 'pst-offline-fixture-auto-login-a';
const _tokenB = 'pst-offline-fixture-auto-login-b';
const _tokenThirdParty = 'relay-offline-fixture-token';
const _jwtCredentials = 'jwt-offline-fixture-credentials';
final _thirdPartyEndpoint = NaiApiEndpointConfig.fromInput(
  mainBaseUrl: 'https://relay.invalid/v1',
);

class _OfflineBlockingAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    throw StateError('Offline test blocked network request: ${options.uri}');
  }

  @override
  void close({bool force = false}) {}
}

Dio _createOfflineDio() => Dio()..httpClientAdapter = _OfflineBlockingAdapter();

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

class _MockSecureDisk extends Mock implements FlutterSecureStorage {}

class _InMemorySecureDisk {
  _InMemorySecureDisk() {
    when(
      () => disk.write(
        key: any(named: 'key'),
        value: any(named: 'value'),
      ),
    ).thenAnswer((call) async {
      final key = call.namedArguments[#key] as String;
      final value = call.namedArguments[#value] as String?;
      if (value == null) {
        values.remove(key);
      } else {
        values[key] = value;
      }
    });
    when(
      () => disk.read(key: any(named: 'key')),
    ).thenAnswer((call) async => values[call.namedArguments[#key] as String]);
    when(() => disk.delete(key: any(named: 'key'))).thenAnswer((call) async {
      values.remove(call.namedArguments[#key] as String);
    });
    when(disk.deleteAll).thenAnswer((_) async => values.clear());
  }

  final _MockSecureDisk disk = _MockSecureDisk();
  final Map<String, String> values = <String, String>{};
}

class _FakeCrypto extends NAICryptoService {
  @override
  Future<String> deriveAccessKey(String email, String password) async =>
      'synthetic-access-key-${email.hashCode}';
}

class _FakeAuthApi extends NAIAuthApiService {
  _FakeAuthApi() : super(_createOfflineDio());

  final List<String> validatedTokens = <String>[];

  @override
  Future<Map<String, dynamic>> loginWithKey(
    String accessKey, {
    NaiApiEndpointConfig endpoint = NaiApiEndpointConfig.official,
    CancelToken? cancelToken,
  }) async => {'accessToken': _jwtCredentials};

  @override
  Future<Map<String, dynamic>> validateToken(
    String token, {
    NaiApiEndpointConfig endpoint = NaiApiEndpointConfig.official,
    bool allowAnyTokenFormat = false,
    CancelToken? cancelToken,
  }) async {
    validatedTokens.add(token);
    return {'tier': 2, 'active': true, 'trainingStepsLeft': null};
  }
}

class _OfflineSubscription extends SubscriptionNotifier {
  @override
  SubscriptionState build() => const SubscriptionState.initial();
}

class _ControlledPreferencesStore extends SharedPreferencesStorePlatform {
  _ControlledPreferencesStore({Map<String, Object>? initial, this.writeGate})
    : _values = Map<String, Object>.from(initial ?? const {});

  final Map<String, Object> _values;
  Completer<void>? writeGate;
  bool failWrites = false;

  @override
  Future<bool> clear() async {
    _values.clear();
    return true;
  }

  @override
  Future<Map<String, Object>> getAll() async =>
      Map<String, Object>.from(_values);

  @override
  Future<bool> remove(String key) async {
    _values.remove(key);
    return true;
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (writeGate != null) {
      await writeGate!.future;
    }
    if (failWrites) {
      throw const FileSystemException('Simulated preference write failure');
    }
    _values[key] = value;
    return true;
  }
}

Future<void> _waitAccountsReady(ProviderContainer container) async {
  container.read(accountManagerNotifierProvider);
  for (var i = 0; i < 60; i++) {
    if (!container.read(accountManagerNotifierProvider).isLoading) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Future<AuthState> _waitAuthSettled(ProviderContainer container) async {
  final current = container.read(authNotifierProvider);
  if (current.status != AuthStatus.loading &&
      current.status != AuthStatus.initial) {
    return current;
  }
  final completer = Completer<AuthState>();
  final sub = container.listen<AuthState>(authNotifierProvider, (_, next) {
    if (next.status != AuthStatus.loading &&
        next.status != AuthStatus.initial &&
        !completer.isCompleted) {
      completer.complete(next);
    }
  }, fireImmediately: true);
  try {
    return await completer.future.timeout(const Duration(seconds: 2));
  } finally {
    sub.close();
  }
}

// Allow queued Hive writes from button taps and real preference I/O to
// progress together. runAsync alone cannot drain widget-zone continuations.
Future<void> _drive(
  WidgetTester tester,
  Future<void> Function() operation,
) async {
  var done = false;
  Object? error;
  StackTrace? trace;
  unawaited(
    operation().then<void>(
      (_) => done = true,
      onError: (Object e, StackTrace st) {
        error = e;
        trace = st;
        done = true;
      },
    ),
  );
  for (int i = 0; i < 400 && !done; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(done, isTrue, reason: 'Account operation did not settle');
  if (error != null) Error.throwWithStackTrace(error!, trace!);
}

Future<void> _pumpUntilSettled(WidgetTester tester, {int steps = 25}) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadStudioCaptureFonts();
    AppLoggerTestIsolation.setUp();
  });
  tearDownAll(AppLoggerTestIsolation.tearDown);

  late Directory tempDir;
  late Directory userDataDir;
  late PathProviderPlatform previousPaths;
  late SharedPreferencesStorePlatform previousPrefsStore;
  late _InMemorySecureDisk secureDisk;
  late SecureStorageService secureStorage;

  void installIsolatedStorage() {
    SharedPreferences.resetStatic();
    initializeApplicationStorage(userDataDir);
    // Keep documents & temp paths isolated as well as user-data.
    PathProviderPlatform.instance = _IsolatedPaths(tempDir.path);
  }

  setUp(() async {
    previousPaths = PathProviderPlatform.instance;
    previousPrefsStore = SharedPreferencesStorePlatform.instance;
    tempDir = await Directory.systemTemp.createTemp('auth-auto-login-test-');
    userDataDir = await Directory(
      p.join(tempDir.path, 'user-data'),
    ).create(recursive: true);
    installIsolatedStorage();

    Hive.init(p.join(userDataDir.path, 'hive'));
    await Hive.openBox(StorageKeys.settingsBox);
    await Hive.openBox(SavedAccountDirectory.boxName);

    secureDisk = _InMemorySecureDisk();
    secureStorage = SecureStorageService(storage: secureDisk.disk);
    await secureStorage.clearAll();
  });

  tearDown(() async {
    await secureStorage.clearAll();
    await Hive.close();
    SharedPreferences.resetStatic();
    SharedPreferencesStorePlatform.instance = previousPrefsStore;
    PathProviderPlatform.instance = previousPaths;
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  ProviderContainer createContainer(_FakeAuthApi api) {
    final dio = _createOfflineDio();
    String? storedShortcuts;
    return ProviderContainer(
      overrides: [
        dioClientProvider.overrideWithValue(dio),
        imageGenerationDioClientProvider.overrideWithValue(dio),
        secureStorageServiceProvider.overrideWithValue(secureStorage),
        naiAuthApiServiceProvider.overrideWithValue(api),
        naiCryptoServiceProvider.overrideWithValue(_FakeCrypto()),
        subscriptionNotifierProvider.overrideWith(_OfflineSubscription.new),
        shortcutStorageProvider.overrideWithValue(
          ShortcutStorage.forTesting(
            readConfig: () async => storedShortcuts,
            writeConfig: (v) async => storedShortcuts = v,
          ),
        ),
        naiAgentWorkspaceStoreProvider.overrideWithValue(
          AgentWorkspaceStore(Directory(p.join(tempDir.path, 'agent-data'))),
        ),
      ],
    );
  }

  testWidgets(
    'unchecking auto-login in CredentialsLoginForm stays false across credentials login, tryAddAccount, manual switch, logout, and restart',
    (tester) async {
      final api = _FakeAuthApi();
      final container = createContainer(api);
      addTearDown(() => _drive(tester, Hive.close));
      addTearDown(container.dispose);

      await tester.runAsync(() async {
        await _waitAccountsReady(container);
        await _waitAuthSettled(container);
      });

      // Pin authModeNotifierProvider the way non-autoDispose settingsValuesProvider does.
      final pinnedSub = container.listen(
        authModeNotifierProvider,
        (_, _) {},
        fireImmediately: true,
      );
      addTearDown(pinnedSub.close);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: AppTheme.getTheme(AppStyle.geist, Brightness.dark),
            home: const Scaffold(
              body: SingleChildScrollView(child: CredentialsLoginForm()),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();

      final checkbox = find.byType(EntryCheckbox);
      expect(checkbox, findsOneWidget);
      expect(tester.widget<EntryCheckbox>(checkbox).value, isTrue);

      await tester.ensureVisible(checkbox);
      await tester.tap(checkbox);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(tester.widget<EntryCheckbox>(checkbox).value, isFalse);
      expect(container.read(autoLoginProvider), isFalse);
      expect(
        container.read(settingsValuesProvider).flag(SettingKey.autoLogin),
        isFalse,
      );

      // 1. Credentials login from unauthenticated state.
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'first@fixture.invalid');
      await tester.enterText(fields.at(1), 'secret123');
      await tester.tap(find.byType(EntryPrimaryButton));
      await _pumpUntilSettled(tester);

      final prefs = await tester.runAsync(SharedPreferences.getInstance);
      expect(container.read(authNotifierProvider).isAuthenticated, isTrue);
      expect(prefs!.getBool(AuthNotifier.autoLoginPreferenceKey), isFalse);
      expect(container.read(autoLoginProvider), isFalse);
      expect(
        container.read(settingsValuesProvider).flag(SettingKey.autoLogin),
        isFalse,
      );
      expect(tester.widget<EntryCheckbox>(checkbox).value, isFalse);

      // 2. Adding another account while authenticated (tryAddAccount path).
      await tester.enterText(fields.at(0), 'second@fixture.invalid');
      await tester.enterText(fields.at(1), 'secret456');
      await tester.tap(find.byType(EntryPrimaryButton));
      await _pumpUntilSettled(tester);

      expect(container.read(authNotifierProvider).isAuthenticated, isTrue);
      expect(prefs.getBool(AuthNotifier.autoLoginPreferenceKey), isFalse);
      expect(container.read(autoLoginProvider), isFalse);
      expect(
        container.read(settingsValuesProvider).flag(SettingKey.autoLogin),
        isFalse,
      );

      // 3. Manual account switch, official token login, third-party token login, and logout.
      final accepted = <bool>[];
      await _drive(tester, () async {
        final accountMgr = container.read(
          accountManagerNotifierProvider.notifier,
        );
        final accA = await accountMgr.addAccount(
          identifier: 'a@fixture.invalid',
          token: _tokenA,
          nickname: 'Account A',
          accountType: AccountType.token,
        );
        final accB = await accountMgr.addAccount(
          identifier: 'b@fixture.invalid',
          token: _tokenB,
          nickname: 'Account B',
          accountType: AccountType.token,
        );

        accepted.add(
          await container
              .read(authNotifierProvider.notifier)
              .switchAccount(
                accA.id,
                _tokenA,
                displayName: accA.displayName,
                accountType: accA.accountType,
              ),
        );
        accepted.add(
          await container
              .read(authNotifierProvider.notifier)
              .loginWithToken(_tokenB, accountId: accB.id, displayName: 'B'),
        );
        accepted.add(
          await container
              .read(authNotifierProvider.notifier)
              .loginWithThirdPartyToken(
                _tokenThirdParty,
                apiEndpoint: _thirdPartyEndpoint,
                accountId: 'third-party-1',
                displayName: 'Relay',
              ),
        );
      });
      expect(accepted, [true, true, true]);
      await tester.pump();

      expect(prefs.getBool(AuthNotifier.autoLoginPreferenceKey), isFalse);
      expect(container.read(autoLoginProvider), isFalse);
      expect(
        container.read(settingsValuesProvider).flag(SettingKey.autoLogin),
        isFalse,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      // 4. Simulated restart: auto-login remains disabled and sends zero validations.
      late AuthStatus restartedStatus;
      late int validations;
      late bool autoAfterRestart;
      late bool relogged;
      late bool? storedAuto;
      late bool autoAfterLogout;
      await _drive(tester, () async {
        installIsolatedStorage();
        final restartApi = _FakeAuthApi();
        final restarted = createContainer(restartApi);
        try {
          await _waitAccountsReady(restarted);
          final startup = await _waitAuthSettled(restarted);
          restartedStatus = startup.status;
          validations = restartApi.validatedTokens.length;

          final sub = restarted.listen(
            authModeNotifierProvider,
            (_, _) {},
            fireImmediately: true,
          );
          await Future<void>.delayed(const Duration(milliseconds: 30));
          autoAfterRestart = restarted.read(autoLoginProvider);

          // Logout + re-login + second restart still preserves auto_login=false.
          await restarted.read(authNotifierProvider.notifier).logout();
          relogged = await restarted
              .read(authNotifierProvider.notifier)
              .loginWithToken(_tokenA, accountId: 'relogin-a');
          final reloadedPrefs = await SharedPreferences.getInstance();
          storedAuto = reloadedPrefs.getBool(
            AuthNotifier.autoLoginPreferenceKey,
          );
          autoAfterLogout = restarted.read(autoLoginProvider);
          sub.close();
        } finally {
          restarted.dispose();
        }
      });
      expect(restartedStatus, AuthStatus.unauthenticated);
      expect(validations, 0);
      expect(autoAfterRestart, isFalse);
      expect(relogged, isTrue);
      expect(storedAuto, isFalse);
      expect(autoAfterLogout, isFalse);
    },
  );

  test(
    'explicitly re-enabling auto-login in Settings resumes auto-login on next restart',
    () async {
      final api1 = _FakeAuthApi();
      final container1 = createContainer(api1);
      addTearDown(container1.dispose);
      await _waitAccountsReady(container1);
      await _waitAuthSettled(container1);

      final accountMgr = container1.read(
        accountManagerNotifierProvider.notifier,
      );
      final accA = await accountMgr.addAccount(
        identifier: 'a@fixture.invalid',
        token: _tokenA,
        nickname: 'Account A',
        accountType: AccountType.token,
      );
      await container1
          .read(settingsValueStoreProvider)
          .write(SettingKey.autoLogin, false);
      expect(
        await container1
            .read(authNotifierProvider.notifier)
            .switchAccount(
              accA.id,
              _tokenA,
              displayName: accA.displayName,
              accountType: accA.accountType,
            ),
        isTrue,
      );

      // Re-enable explicitly via Settings store.
      await container1
          .read(settingsValueStoreProvider)
          .write(SettingKey.autoLogin, true);
      expect(container1.read(autoLoginProvider), isTrue);
      expect(
        container1.read(settingsValuesProvider).flag(SettingKey.autoLogin),
        isTrue,
      );

      // Restart: auto-login runs and authenticates saved session.
      installIsolatedStorage();
      final api2 = _FakeAuthApi();
      final container2 = createContainer(api2);
      addTearDown(container2.dispose);
      await _waitAccountsReady(container2);
      final startup = await _waitAuthSettled(container2);
      expect(startup.status, AuthStatus.authenticated);
      expect(startup.accountId, accA.id);
      expect(api2.validatedTokens, contains(_tokenA));
    },
  );

  test(
    'AuthModeNotifier protects in-flight setAutoLogin from reset() and rolls back on write failure',
    () async {
      final gate = Completer<void>();
      final controlledStore = _ControlledPreferencesStore(
        initial: {'flutter.auto_login': true},
        writeGate: gate,
      );
      SharedPreferences.resetStatic();
      SharedPreferencesStorePlatform.instance = controlledStore;

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final sub = container.listen(
        authModeNotifierProvider,
        (_, _) {},
        fireImmediately: true,
      );
      addTearDown(sub.close);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(autoLoginProvider), isTrue);

      // Start write(false) that suspends before hitting disk, then invoke reset() mid-flight.
      final pendingWrite = container
          .read(authModeNotifierProvider.notifier)
          .setAutoLogin(false);
      expect(container.read(autoLoginProvider), isFalse);

      container.read(authModeNotifierProvider.notifier).reset();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      // Must NOT revert to stale disk value `true` while write is in-flight (P3-1).
      expect(container.read(autoLoginProvider), isFalse);

      gate.complete();
      await pendingWrite;
      expect(container.read(autoLoginProvider), isFalse);

      // Write failure must roll back in-memory state cleanly.
      controlledStore.writeGate = null;
      controlledStore.failWrites = true;
      await expectLater(
        container.read(authModeNotifierProvider.notifier).setAutoLogin(true),
        throwsA(isA<FileSystemException>()),
      );
      expect(container.read(autoLoginProvider), isFalse);
    },
  );
}
