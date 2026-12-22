import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/services/app_installation_service.dart';
import 'package:nai_launcher/core/services/update_check_service.dart';
import 'package:nai_launcher/core/services/update_installer_service.dart';
import 'package:nai_launcher/data/models/version/release_asset_info.dart';
import 'package:nai_launcher/data/models/version/version_info.dart';
import 'package:nai_launcher/presentation/providers/update_provider.dart';
import 'package:nai_launcher/presentation/providers/update_task_busy_provider.dart';

import '../../helpers/app_logger_test_isolation.dart';

class _Check extends Mock implements UpdateCheckService {}

class _Installer extends UpdateInstallerService {
  _Installer(this.result)
    : super(dio: Dio(), installationService: AppInstallationService());
  final DownloadedUpdate result;
  var downloads = 0;
  var installs = 0;
  @override
  Future<void> installAndRestart(DownloadedUpdate update) async {
    installs++;
  }

  @override
  Future<DownloadedUpdate> downloadUpdate(
    VersionInfo versionInfo, {
    void Function(UpdateDownloadProgress progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    downloads++;
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppLoggerTestIsolation.setUp);
  tearDownAll(AppLoggerTestIsolation.tearDown);
  const asset = ReleaseAssetInfo(
    type: ReleaseAssetType.windowsPortable,
    platform: 'windows',
    fileName: 'fixture.zip',
    downloadUrl: 'https://fixture.invalid/unused',
    sha256: 'unused',
    size: 7,
  );
  const info = VersionInfo(
    version: '99.0.0',
    primaryAsset: asset,
    assets: [asset],
    isNewer: true,
  );
  late Directory directory;
  late ProviderContainer container;
  late UpdateStateNotifier notifier;
  late _Check check;
  late _Installer installer;
  late DownloadedUpdate downloaded;
  late Completer<VersionInfo?> automatic;
  late Completer<VersionInfo?> manual;
  late Completer<void> automaticStarted;
  late Completer<void> manualStarted;
  late List<Future<void>> tasks;
  var disposed = false;
  final busy = StateProvider<bool>((_) => false);
  var automaticCalls = 0;
  var manualCalls = 0;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'update_check_lifecycle_',
    );
    final file = await File(
      '${directory.path}/fixture.zip',
    ).writeAsString('fixture');
    downloaded = DownloadedUpdate(
      file: file,
      asset: asset,
      version: info.version,
    );
    automatic = Completer<VersionInfo?>();
    manual = Completer<VersionInfo?>();
    automaticStarted = Completer<void>();
    manualStarted = Completer<void>();
    tasks = [];
    disposed = false;
    automaticCalls = 0;
    manualCalls = 0;
    check = _Check();
    when(() => check.hasKnownUpdate).thenReturn(false);
    when(check.clearReminder).thenAnswer((_) async {});
    when(() => check.skipVersion(any())).thenAnswer((_) async {});
    when(() => check.checkForUpdates(ignoreSkipped: false)).thenAnswer((_) {
      automaticCalls++;
      if (!automaticStarted.isCompleted) automaticStarted.complete();
      return automatic.future;
    });
    when(() => check.checkForUpdates(ignoreSkipped: true)).thenAnswer((_) {
      manualCalls++;
      if (!manualStarted.isCompleted) manualStarted.complete();
      return manual.future;
    });
    container = ProviderContainer(
      overrides: [
        updateTaskBusyProvider.overrideWith((ref) => ref.watch(busy)),
        updateCheckServiceProvider.overrideWithValue(check),
        updateInstallerServiceProvider.overrideWithValue(
          installer = _Installer(downloaded),
        ),
      ],
    );
    notifier = container.read(updateStateProvider.notifier);
  });
  tearDown(() async {
    if (!automatic.isCompleted) automatic.complete(null);
    if (!manual.isCompleted) manual.complete(null);
    await Future.wait(tasks.map((task) => task.catchError((_) {})));
    if (!disposed) container.dispose();
    await directory.delete(recursive: true);
  });
  Future<void> start({bool byHand = false}) {
    final task = notifier.checkForUpdates(manual: byHand);
    tasks.add(task);
    return task;
  }

  UpdateState current() => container.read(updateStateProvider);
  Future<void> manualResult() async {
    final task = start(byHand: true);
    await manualStarted.future;
    manual.complete(info);
    await task;
  }

  test(
    'two entry points start only one download and one installation',
    () async {
      await manualResult();
      await Future.wait([notifier.downloadUpdate(), notifier.downloadUpdate()]);
      expect(installer.downloads, 1);
      expect(current().status, UpdateStatus.downloaded);
      container.read(busy.notifier).state = true;
      await notifier.installDownloadedUpdate();
      expect(installer.installs, 0);
      expect(current().status, UpdateStatus.downloaded);
      container.read(busy.notifier).state = false;
      await Future.wait([
        notifier.installAndRestart(),
        notifier.installAndRestart(),
      ]);
      expect(installer.installs, 1);
    },
  );
  test(
    'a reset while preparing a download does not resurrect the package',
    () async {
      await manualResult();
      final reminder = Completer<void>();
      when(check.clearReminder).thenAnswer((_) => reminder.future);
      final pending = notifier.downloadUpdate();
      notifier.reset();
      reminder.complete();
      await pending;
      expect(installer.downloads, 0);
      expect(current().versionInfo, isNull);
    },
  );

  for (final result in ['version', 'none', 'error']) {
    test(
      'late automatic $result cannot overwrite a completed newer download',
      () async {
        final old = start();
        await automaticStarted.future;
        await manualResult();
        await notifier.downloadUpdate();
        expect(current().status, UpdateStatus.downloaded);
        if (result == 'error') {
          automatic.completeError(StateError('late automatic failure'));
        } else {
          automatic.complete(result == 'version' ? info : null);
        }
        await old;
        expect(current().status, UpdateStatus.downloaded);
        expect(current().downloadedUpdate, same(downloaded));
      },
    );
  }
  test('duplicate automatic checks share one request', () async {
    final first = start();
    final second = start();
    await automaticStarted.future;
    automatic.complete(info);
    await Future.wait([first, second]);
    expect(automaticCalls, 1);
    expect(current().status, UpdateStatus.available);
  });
  test('duplicate manual checks share their reminder and request', () async {
    final first = start(byHand: true);
    final second = start(byHand: true);
    await manualStarted.future;
    manual.complete(info);
    await Future.wait([first, second]);
    expect(manualCalls, 1);
    verify(check.clearReminder).called(1);
  });
  test('automatic check joins an active manual check', () async {
    final first = start(byHand: true);
    await manualStarted.future;
    final second = start();
    expect(automaticCalls, 0);
    manual.complete(info);
    await Future.wait([first, second]);
    expect(current().status, UpdateStatus.available);
  });
  test('manual check supersedes the skip-aware automatic result', () async {
    final first = start();
    await manualResult();
    automatic.complete(null);
    await first;
    expect(manualCalls, 1);
    expect(automaticCalls, 1);
    expect(current().versionInfo, same(info));
    expect(current().status, UpdateStatus.available);
  });
  test('reset invalidates a pending check', () async {
    final task = start(byHand: true);
    await manualStarted.future;
    notifier.reset();
    manual.complete(info);
    await task;
    expect(current().status, UpdateStatus.idle);
    expect(current().versionInfo, isNull);
  });
  test('skip invalidates a pending check', () async {
    final task = start();
    await notifier.skipVersion(info.version);
    automatic.complete(info);
    await task;
    expect(current().status, UpdateStatus.skipped);
    expect(current().versionInfo, isNull);
  });
  test('后台成功检查才发布最新状态，过程及结果不弹提示', () async {
    expect(current().status, UpdateStatus.idle);
    final task = start();
    await automaticStarted.future;
    expect(current().status, UpdateStatus.checking);
    automatic.complete(null);
    await task;
    expect(current().status, UpdateStatus.upToDate);
    expect(current().notificationVisible, isFalse);
  });
  for (final checked in [false, true]) {
    test(
      'changing the release channel restores checking (checked=$checked)',
      () async {
        when(() => check.setIncludePrerelease(true)).thenAnswer((_) async {});
        final task = start();
        await automaticStarted.future;
        if (checked) {
          automatic.complete(null);
          await task;
          expect(current().status, UpdateStatus.upToDate);
        }
        await notifier.setIncludePrerelease(true);
        if (!checked) {
          automatic.complete(null);
          await task;
        }
        expect(current().status, UpdateStatus.idle);
      },
    );
  }
  test('后台失败保留失败状态且不弹提示', () async {
    final task = start();
    await automaticStarted.future;
    automatic.completeError(StateError('offline fixture'));
    await task;
    expect(current().status, UpdateStatus.error);
    expect(current().errorMessage, isNotEmpty);
    expect(current().notificationVisible, isFalse);
  });
  test(
    'check error publishes a short message and retains copyable diagnostics',
    () async {
      final task = start(byHand: true);
      await manualStarted.future;
      manual.completeError(
        const UpdateCheckException(
          'HTTP 403 · actual reason',
          originalError: 'raw Dio diagnostic fixture',
        ),
      );
      await task;
      expect(current().status, UpdateStatus.error);
      expect(current().errorMessage, 'HTTP 403 · actual reason');
      expect(current().errorDetails, contains('raw Dio diagnostic fixture'));
      expect(current().notificationVisible, isFalse);
    },
  );
  test('被忽略的已知更新不会发布最新状态', () async {
    when(() => check.hasKnownUpdate).thenReturn(true);
    final task = start();
    await automaticStarted.future;
    automatic.complete(null);
    await task;
    expect(current().status, UpdateStatus.skipped);
    expect(current().hasNewVersion, isFalse);
    expect(current().notificationVisible, isFalse);
  });
  test(
    'dispose ignores a pending check without publishing or reading providers',
    () async {
      final task = start(byHand: true);
      await manualStarted.future;
      container.dispose();
      disposed = true;
      manual.complete(info);
      await task;
    },
  );
  test('already downloaded package refuses new checks', () async {
    await manualResult();
    await notifier.downloadUpdate();
    await start(byHand: true);
    await start();
    expect(automaticCalls, 0);
    expect(manualCalls, 1);
    expect(current().downloadedUpdate, same(downloaded));
  });
}
