import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage_windows/flutter_secure_storage_windows.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/network/dio_client.dart';
import 'package:nai_launcher/core/storage/application_storage.dart';
import 'package:nai_launcher/core/storage/secure_storage_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_auth_api_service.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/providers/account_manager_provider.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/router/app_router.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart' as system_paths;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _ForbiddenLegacyPaths extends PathProviderPlatform {
  @override
  Future<String?> getApplicationSupportPath() async {
    fail('Prepared storage must not read the old AppData provider');
  }
}

class _MockSecureDisk extends Mock implements FlutterSecureStorage {}

class _ThrowingPreferencesStore extends SharedPreferencesStorePlatform {
  @override
  Future<bool> clear() => Future.error(const FileSystemException('disk error'));

  @override
  Future<Map<String, Object>> getAll() =>
      Future.error(const FileSystemException('disk error'));

  @override
  Future<bool> remove(String key) =>
      Future.error(const FileSystemException('disk error'));

  @override
  Future<bool> setValue(String valueType, String key, Object value) =>
      Future.error(const FileSystemException('disk error'));
}

class _EmptyAccounts extends AccountManagerNotifier {
  @override
  AccountManagerState build() => const AccountManagerState();
}

class _OfflineSubscription extends SubscriptionNotifier {
  @override
  SubscriptionState build() => const SubscriptionState.initial();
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory fixture;

  setUp(() async {
    final paths = PathProviderPlatform.instance;
    final preferences = SharedPreferencesStorePlatform.instance;
    fixture = await Directory.systemTemp.createTemp(
      'application-storage-test-',
    );
    SharedPreferences.setMockInitialValues({});
    addTearDown(() async {
      SharedPreferences.setMockInitialValues({});
      SharedPreferencesStorePlatform.instance = preferences;
      PathProviderPlatform.instance = paths;
      expect(
        p.isWithin(Directory.systemTemp.absolute.path, fixture.absolute.path),
        isTrue,
      );
      expect(p.basename(fixture.path), startsWith('application-storage-test-'));
      await fixture.delete(recursive: true);
    });
  });

  test(
    'existing native preferences retain their format and survive restart',
    () async {
      final directory = Directory(p.join(fixture.path, 'user-data'));
      await directory.create();
      final file = File(p.join(directory.path, 'shared_preferences.json'));
      await file.writeAsString(
        jsonEncode({
          'flutter.name': 'existing preference',
          'flutter.list': ['one', 'two'],
          'external.setting': 'keep',
        }),
      );
      initializeApplicationStorage(directory);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('name'), 'existing preference');
      expect(prefs.getStringList('list'), ['one', 'two']);
      expect(prefs.getKeys(), isNot(contains('external.setting')));
      await Future.wait([
        for (var i = 0; i < 20; i++) prefs.setInt('number-$i', i),
        prefs.setBool('enabled', true),
        prefs.setDouble('scale', 1.5),
      ]);
      SharedPreferences.setMockInitialValues({});
      initializeApplicationStorage(directory);
      final reopened = await SharedPreferences.getInstance();
      expect(reopened.getBool('enabled'), true);
      expect(reopened.getDouble('scale'), 1.5);
      for (var i = 0; i < 20; i++) {
        expect(reopened.getInt('number-$i'), i);
      }
      await reopened.remove('name');
      await reopened.clear();
      expect(jsonDecode(await file.readAsString()), {
        'external.setting': 'keep',
      });
    },
  );

  test(
    'native encrypted credentials use only the selected adjacent profile',
    () async {
      final first = Directory(p.join(fixture.path, 'first', 'user-data'));
      final second = Directory(p.join(fixture.path, 'second', 'user-data'));
      await first.create(recursive: true);
      await second.create(recursive: true);
      PathProviderPlatform.instance = _ForbiddenLegacyPaths();
      initializeApplicationStorage(first);
      expect(
        (await system_paths.getApplicationSupportDirectory()).path,
        first.path,
      );
      const options = {'useBackwardCompatibility': 'false'};
      final native = FlutterSecureStorageWindows();
      await native.write(
        key: 'fixture',
        value: 'synthetic-first-value',
        options: options,
      );
      final file = File(p.join(first.path, 'flutter_secure_storage.dat'));
      final encrypted = await file.readAsBytes();
      expect(
        utf8.decode(encrypted, allowMalformed: true),
        isNot(contains('synthetic-first-value')),
      );
      // A new instance after initialization reads the existing encrypted format.
      initializeApplicationStorage(first);
      expect(
        await FlutterSecureStorageWindows().read(
          key: 'fixture',
          options: options,
        ),
        'synthetic-first-value',
      );
      initializeApplicationStorage(second);
      expect(await native.read(key: 'fixture', options: options), isNull);
      await native.write(
        key: 'fixture',
        value: 'synthetic-second-value',
        options: options,
      );
      expect(
        await native.read(key: 'fixture', options: options),
        'synthetic-second-value',
      );
      expect(await file.readAsBytes(), encrypted);
      initializeApplicationStorage(first);
      expect(
        await native.read(key: 'fixture', options: options),
        'synthetic-first-value',
      );
      await native.delete(key: 'fixture', options: options);
      expect(await native.read(key: 'fixture', options: options), isNull);
    },
    skip: !Platform.isWindows,
  );

  for (final sample in <({String name, List<int> bytes})>[
    (name: 'truncated JSON', bytes: utf8.encode('{"flutter.auto_login":')),
    (name: 'non-object JSON array', bytes: utf8.encode('[1, 2, 3]')),
    (
      name: 'null-valued JSON entry',
      bytes: utf8.encode('{"flutter.auto_login": null}'),
    ),
    (
      name: 'object-valued flutter preference',
      bytes: utf8.encode('{"flutter.auto_login": {"bad": 1}}'),
    ),
    (
      name: 'non-string list flutter preference',
      bytes: utf8.encode('{"flutter.tags": [1, 2]}'),
    ),
    (name: 'invalid UTF-8 bytes', bytes: const [0xFF, 0xFE, 0x00, 0x80]),
  ]) {
    test(
      'corrupt shared_preferences.json (${sample.name}) quarantines original and recovers read/write/clear/restart',
      () async {
        final directory = Directory(p.join(fixture.path, 'corrupt-case'));
        await directory.create(recursive: true);
        final file = File(p.join(directory.path, 'shared_preferences.json'));
        await file.writeAsBytes(sample.bytes, flush: true);

        SharedPreferences.resetStatic();
        initializeApplicationStorage(directory);

        // Read recovers cleanly without throwing FormatException.
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getKeys(), isEmpty);

        // Original corrupt bytes are preserved intact in a sibling backup.
        final backups = directory
            .listSync()
            .whereType<File>()
            .where(
              (f) => p
                  .basename(f.path)
                  .startsWith('shared_preferences.json.corrupt-'),
            )
            .toList();
        expect(backups, hasLength(1));
        expect(await backups.single.readAsBytes(), sample.bytes);

        // Subsequent writes, removes, clears, and restarts all succeed.
        expect(await prefs.setBool('auto_login', false), isTrue);
        expect(await prefs.setString('label', 'recovered'), isTrue);
        expect(await prefs.remove('label'), isTrue);

        SharedPreferences.resetStatic();
        initializeApplicationStorage(directory);
        final reopened = await SharedPreferences.getInstance();
        expect(reopened.getBool('auto_login'), isFalse);
        expect(reopened.getString('label'), isNull);

        expect(await reopened.clear(), isTrue);
        SharedPreferences.resetStatic();
        initializeApplicationStorage(directory);
        final afterClear = await SharedPreferences.getInstance();
        expect(afterClear.getKeys(), isEmpty);

        // Clean restarts must not create duplicate corrupt backups.
        final backupsAfterRestart = directory
            .listSync()
            .whereType<File>()
            .where(
              (f) => p
                  .basename(f.path)
                  .startsWith('shared_preferences.json.corrupt-'),
            )
            .toList();
        expect(backupsAfterRestart, hasLength(1));
      },
    );
  }

  test(
    'a malformed setting preserves opt-outs and unrelated valid preferences',
    () async {
      final dir = await Directory(p.join(fixture.path, 'partial')).create();
      final file = File(p.join(dir.path, 'shared_preferences.json'));
      final bytes = utf8.encode(
        jsonEncode({
          'flutter.auto_login': false,
          'flutter.keep': ['a', 'b'],
          'flutter.broken': {'x': true},
          'other': 91,
        }),
      );
      await file.writeAsBytes(bytes);
      for (var pass = 0; pass < 2; pass++) {
        SharedPreferences.resetStatic();
        initializeApplicationStorage(dir);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('auto_login'), isFalse);
        expect(prefs.getStringList('keep'), ['a', 'b']);
        expect(prefs.containsKey('broken'), isFalse);
        expect(jsonDecode(await file.readAsString())['other'], 91);
      }
      final backup = dir.listSync().whereType<File>().singleWhere(
        (f) => f.path.endsWith('.bak'),
      );
      expect(await backup.readAsBytes(), orderedEquals(bytes));
    },
  );

  test(
    'concurrent reads and writes against a corrupted preferences file quarantine once and commit cleanly',
    () async {
      final directory = Directory(p.join(fixture.path, 'corrupt-concurrent'));
      await directory.create(recursive: true);
      final file = File(p.join(directory.path, 'shared_preferences.json'));
      const corruptBytes = '{"flutter.auto_login":';
      await file.writeAsString(corruptBytes, flush: true);

      SharedPreferences.resetStatic();
      initializeApplicationStorage(directory);
      final store = SharedPreferencesStorePlatform.instance;

      await Future.wait([
        store.getAll(),
        store.setValue('Bool', 'flutter.auto_login', false),
        store.getAll(),
        store.setValue('String', 'flutter.label', 'concurrent-ok'),
      ]);

      final backups = directory
          .listSync()
          .whereType<File>()
          .where(
            (f) => p
                .basename(f.path)
                .startsWith('shared_preferences.json.corrupt-'),
          )
          .toList();
      expect(backups, hasLength(1));
      expect(await backups.single.readAsString(), corruptBytes);

      SharedPreferences.resetStatic();
      initializeApplicationStorage(directory);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('auto_login'), isFalse);
      expect(prefs.getString('label'), 'concurrent-ok');
    },
  );

  test(
    'AuthNotifier settles and redirects to login under corrupt preferences JSON and unrecoverable store errors',
    () async {
      final directory = Directory(p.join(fixture.path, 'auth-recovery'));
      await directory.create(recursive: true);
      final file = File(p.join(directory.path, 'shared_preferences.json'));
      await file.writeAsString('{"flutter.auto_login":', flush: true);

      final disk = _MockSecureDisk();
      when(
        () => disk.read(key: any(named: 'key')),
      ).thenAnswer((_) async => null);
      when(() => disk.deleteAll()).thenAnswer((_) async {});
      final secure = SecureStorageService(storage: disk);

      SharedPreferences.resetStatic();
      initializeApplicationStorage(directory);

      final recoveredContainer = ProviderContainer(
        overrides: [
          dioClientProvider.overrideWithValue(Dio()),
          secureStorageServiceProvider.overrideWithValue(secure),
          naiAuthApiServiceProvider.overrideWithValue(NAIAuthApiService(Dio())),
          accountManagerNotifierProvider.overrideWith(_EmptyAccounts.new),
          subscriptionNotifierProvider.overrideWith(_OfflineSubscription.new),
        ],
      );
      addTearDown(recoveredContainer.dispose);

      final recoveredAuth = await _waitAuthSettled(recoveredContainer);
      expect(recoveredAuth.status, AuthStatus.unauthenticated);
      expect(
        appAuthRedirect(
          authStatus: recoveredAuth.status,
          isAuthenticated: recoveredAuth.isAuthenticated,
          isGuest: false,
          matchedLocation: AppRoutes.home,
        ),
        AppRoutes.login,
      );

      // Even if an underlying preferences store throws an unrecoverable OS error,
      // AuthNotifier must transition out of loading into a retryable error state.
      SharedPreferences.resetStatic();
      SharedPreferencesStorePlatform.instance = _ThrowingPreferencesStore();
      final errorContainer = ProviderContainer(
        overrides: [
          dioClientProvider.overrideWithValue(Dio()),
          secureStorageServiceProvider.overrideWithValue(secure),
          naiAuthApiServiceProvider.overrideWithValue(NAIAuthApiService(Dio())),
          accountManagerNotifierProvider.overrideWith(_EmptyAccounts.new),
          subscriptionNotifierProvider.overrideWith(_OfflineSubscription.new),
        ],
      );
      addTearDown(errorContainer.dispose);

      final erroredAuth = await _waitAuthSettled(errorContainer);
      expect(erroredAuth.status, AuthStatus.error);
      expect(
        appAuthRedirect(
          authStatus: erroredAuth.status,
          isAuthenticated: erroredAuth.isAuthenticated,
          isGuest: false,
          matchedLocation: AppRoutes.home,
        ),
        AppRoutes.login,
      );

      // Once storage recovers, retryAutoLogin settles cleanly.
      SharedPreferences.resetStatic();
      initializeApplicationStorage(directory);
      await errorContainer.read(authNotifierProvider.notifier).retryAutoLogin();
      final retriedAuth = await _waitAuthSettled(errorContainer);
      expect(retriedAuth.status, AuthStatus.unauthenticated);
    },
  );
}
