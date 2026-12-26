import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/database/dictionary_data_store.dart';
import 'package:nai_launcher/core/database/dictionary_downloader.dart';
import 'package:nai_launcher/core/rag/rag_client.dart';
import 'package:nai_launcher/core/rag/rag_model_download.dart';
import 'package:nai_launcher/core/rag/rag_runtime.dart';
import 'package:nai_launcher/core/rag/rag_runtime_probe.dart';
import 'package:nai_launcher/core/rag/rag_settings.dart';
import 'package:nai_launcher/core/services/desktop_app_shutdown_service.dart';
import 'package:nai_launcher/core/services/update_installer_service.dart';
import 'package:nai_launcher/data/models/director/director_tool_type.dart';
import 'package:nai_launcher/data/models/version/release_asset_info.dart';
import 'package:nai_launcher/data/models/version/version_info.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/bulk_operation_provider.dart';
import 'package:nai_launcher/presentation/providers/director_tools_notifier.dart';
import 'package:nai_launcher/presentation/providers/generation/cloud_upscale_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/local_upscale_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/nav_activity_provider.dart';
import 'package:nai_launcher/presentation/providers/rag_model_download_provider.dart';
import 'package:nai_launcher/presentation/providers/rag_provider.dart';
import 'package:nai_launcher/presentation/providers/style_explore/explore_run_runner.dart';
import 'package:nai_launcher/presentation/providers/update_provider.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_studio_dialog.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/widgets/common/update_check_dialog.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_dictionary_update.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_system.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_upscale.dart';
import 'package:path/path.dart' as p;

class _IdleGeneration extends ImageGenerationNotifier {
  @override
  ImageGenerationState build() => const ImageGenerationState();
}

class _IdleExplore extends ExploreRunRunner {
  @override
  ExploreRunRunnerState build() => const ExploreRunRunnerState();
}

class _IdleBulk extends BulkOperationNotifier {
  @override
  BulkOperationState build() => const BulkOperationState();
}

class _IdleActivity extends NavActivityNotifier {
  @override
  NavActivityState build() => const NavActivityState();
}

class _ControllableDirector extends DirectorToolsNotifier {
  @override
  DirectorToolsState build() => const DirectorToolsState();

  void setRunning(bool value) => state = DirectorToolsState(
    selectedTool: DirectorToolType.removeBackground,
    isRunning: value,
  );
}

class _ControllableCloudUpscale extends CloudUpscaleTask {
  @override
  CloudUpscaleState build() => const CloudUpscaleState();

  void setRunning(bool value) => state = CloudUpscaleState(running: value);
}

class _ControllableLocalUpscale extends LocalUpscaleTask {
  @override
  LocalUpscaleTaskState build() => const LocalUpscaleTaskState();

  void setRunning(bool value) => state = LocalUpscaleTaskState(running: value);
}

class _ControllableAdvancedInstall extends AdvancedUpscaleInstall {
  @override
  AdvancedUpscaleInstallState build() => const AdvancedUpscaleInstallState();

  void setId(String? id) => state = AdvancedUpscaleInstallState(id: id);
}

class _ControllableSettingsUpscale extends SettingsUpscaleOperations {
  @override
  SettingsUpscaleOperation build() => const SettingsUpscaleOperation();

  void setId(String? id) => state = SettingsUpscaleOperation(id: id);
}

class _ControllableDictionary extends SettingsDictionaryUpdater {
  @override
  SettingsDictionaryUpdate build() => const SettingsDictionaryUpdate();

  void setPhase(SettingsDictionaryPhase phase) =>
      state = SettingsDictionaryUpdate(phase: phase);
}

class _ControllableRag extends RagController {
  @override
  RagStatus build() => const RagStatus();

  int installCalls = 0;

  @override
  Future<bool> installRuntime({required bool cuda}) async {
    installCalls++;
    return true;
  }

  void setStatus(RagStatus next) => state = next;
}

class _MemoryRagSettings extends RagSettingsController {
  @override
  RagSettings build() => const RagSettings();

  @override
  Future<void> update(RagSettings value) async {
    state = value;
  }
}

class _ScriptedDictionaryDownloader extends Fake
    implements DictionaryDownloader {
  _ScriptedDictionaryDownloader({
    required this.cancelGate,
    this.started,
    this.result,
  });

  final Completer<void>? cancelGate;
  final Completer<void>? started;
  final Map<String, int>? result;
  bool cancelled = false;

  @override
  void cancel() {
    cancelled = true;
    final gate = cancelGate;
    if (gate != null && !gate.isCompleted) gate.complete();
  }

  @override
  Future<Map<String, int>> install(
    DictionarySource source,
    String seed,
    void Function(DictionaryProgress) report,
  ) async {
    if (started != null && !started!.isCompleted) started!.complete();
    if (cancelGate != null) {
      await cancelGate!.future;
      throw StateError('cancelled');
    }
    return result ?? const {'added': 0, 'updated': 0};
  }
}

class _ScriptedModelDownloader implements RagModelDownloader {
  _ScriptedModelDownloader(
    this.root, {
    this.started,
    this.gate,
    this.resultPath,
  });

  @override
  final Directory root;
  final Completer<void>? started;
  final Completer<void>? gate;
  final String? resultPath;
  bool cancelled = false;
  bool disposed = false;

  @override
  void cancel() {
    cancelled = true;
    final g = gate;
    if (g != null && !g.isCompleted) g.complete();
  }

  @override
  void dispose() {
    disposed = true;
  }

  @override
  Future<String> install(
    String kind,
    void Function(RagModelDownloadProgress progress) onProgress,
  ) async {
    if (started != null && !started!.isCompleted) started!.complete();
    if (gate != null) {
      await gate!.future;
      throw const RagException('cancelled');
    }
    return resultPath ?? 'models/embed.bin';
  }
}

class _ScriptedRuntimeInstaller extends Fake implements RagRuntimeInstaller {
  _ScriptedRuntimeInstaller({this.started, this.gate, this.resultPython});

  final Completer<void>? started;
  final Completer<void>? gate;
  final String? resultPython;
  bool cancelled = false;
  bool disposed = false;

  @override
  String get diagnostic => '';

  @override
  void cancel() {
    cancelled = true;
    final g = gate;
    if (g != null && !g.isCompleted) g.complete();
  }

  @override
  void dispose() {
    disposed = true;
  }

  @override
  Future<String> install({
    required bool cuda,
    required void Function(String) onPhase,
    String preferredPython = '',
    void Function(int elapsedSeconds, String detail)? onProgress,
  }) async {
    if (started != null && !started!.isCompleted) started!.complete();
    if (gate != null) {
      await gate!.future;
      throw const RagException('cancelled');
    }
    return resultPython ?? 'python-ok';
  }
}

class _ControllableRagDownloads extends RagModelDownloads {
  @override
  RagModelDownloadState build() => const RagModelDownloadState();

  void setState(RagModelDownloadState next) => state = next;
}

class _PassiveInstaller extends Fake implements UpdateInstallerService {
  int installCalls = 0;

  @override
  Future<void> installAndRestart(DownloadedUpdate update) async {
    installCalls++;
  }
}

class _SeededUpdate extends UpdateStateNotifier {
  _SeededUpdate(this._initial);

  final UpdateState _initial;

  @override
  UpdateState build() => _initial;

  void resetToDownloaded() => state = _initial;
}

void main() {
  testWidgets(
    'B27: update dialog and restart block across director, upscale, installer, dictionary, RAG, and model download',
    (tester) async {
      final tempDir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('update_busy_gates_'),
      );
      addTearDown(() async {
        await tester.runAsync(() => tempDir!.delete(recursive: true));
      });
      final dummyZip = File(p.join(tempDir!.path, 'studio-synthetic.zip'));
      await tester.runAsync(
        () => dummyZip.writeAsBytes(List<int>.filled(16, 1), flush: true),
      );
      const asset = ReleaseAssetInfo(
        type: ReleaseAssetType.windowsPortable,
        platform: 'windows',
        fileName: 'studio-synthetic-9.9.9.zip',
        downloadUrl: 'https://offline.invalid/studio-synthetic-9.9.9.zip',
        sha256:
            '0000000000000000000000000000000000000000000000000000000000000000',
        size: 16,
      );
      const info = VersionInfo(
        version: '9.9.9',
        currentVersion: '3.3.3',
        name: 'Synthetic Release',
        releaseNotes: 'Offline fixture',
        assets: [asset],
        primaryAsset: asset,
        isNewer: true,
      );
      final downloaded = UpdateState(
        status: UpdateStatus.downloaded,
        versionInfo: info,
        downloadedUpdate: DownloadedUpdate(
          file: dummyZip,
          asset: asset,
          version: '9.9.9',
        ),
        downloadProgress: 1,
        receivedBytes: 16,
        totalBytes: 16,
        notificationVisible: true,
      );

      final installer = _PassiveInstaller();
      final update = _SeededUpdate(downloaded);
      final director = _ControllableDirector();
      final cloud = _ControllableCloudUpscale();
      final local = _ControllableLocalUpscale();
      final advanced = _ControllableAdvancedInstall();
      final ncnn = _ControllableSettingsUpscale();
      final dictionary = _ControllableDictionary();
      final rag = _ControllableRag();
      final ragDownloads = _ControllableRagDownloads();
      var restarts = 0;

      final container = ProviderContainer(
        overrides: [
          updateInstallerServiceProvider.overrideWithValue(installer),
          updateStateProvider.overrideWith(() => update),
          settingsRestartProvider.overrideWithValue(() async {
            restarts++;
          }),
          imageGenerationNotifierProvider.overrideWith(_IdleGeneration.new),
          styleGenerationProvider.overrideWith(_IdleGeneration.new),
          exploreRunRunnerProvider.overrideWith(_IdleExplore.new),
          bulkOperationNotifierProvider.overrideWith(_IdleBulk.new),
          navActivityProvider.overrideWith(_IdleActivity.new),
          directorToolsNotifierProvider.overrideWith(() => director),
          cloudUpscaleTaskProvider.overrideWith(() => cloud),
          localUpscaleTaskProvider.overrideWith(() => local),
          advancedUpscaleInstallProvider.overrideWith(() => advanced),
          settingsUpscaleOperationProvider.overrideWith(() => ncnn),
          settingsDictionaryUpdateProvider.overrideWith(() => dictionary),
          ragControllerProvider.overrideWith(() => rag),
          ragModelDownloadProvider.overrideWith(() => ragDownloads),
        ],
      );
      addTearDown(container.dispose);

      // Materialize lazily-checked providers before pumping UpdateCheckDialog.
      for (final provider in [
        localUpscaleTaskProvider,
        settingsDictionaryUpdateProvider,
        ragControllerProvider,
      ]) {
        final sub = container.listen(
          provider,
          (_, __) {},
          fireImmediately: true,
        );
        addTearDown(sub.close);
      }

      late SettingsSystemActions actions;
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
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  actions = SettingsSystemActions(context, ref);
                  return const UpdateCheckDialog();
                },
              ),
            ),
          ),
        ),
      );
      Future<void> pumpUi() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
      }

      await pumpUi();
      final installBtn = find.byWidgetPredicate(
        (w) => w is StudioDialogBtn && w.label == '安装并重启',
      );

      Future<void> expectBlocked(
        String label,
        void Function() activate,
        void Function() clear,
      ) async {
        activate();
        await pumpUi();
        expect(container.read(updateTaskBusyProvider), isTrue, reason: label);
        await tester.tap(installBtn);
        await pumpUi();
        expect(installer.installCalls, 0, reason: '$label install');
        await expectLater(actions.restart(), throwsStateError);
        expect(restarts, 0, reason: '$label restart');
        clear();
        update.resetToDownloaded();
        await pumpUi();
        expect(container.read(updateTaskBusyProvider), isFalse, reason: label);
      }

      await expectBlocked(
        'director',
        () => director.setRunning(true),
        () => director.setRunning(false),
      );
      await expectBlocked(
        'cloudUpscale',
        () => cloud.setRunning(true),
        () => cloud.setRunning(false),
      );
      await expectBlocked(
        'localUpscale',
        () => local.setRunning(true),
        () => local.setRunning(false),
      );
      await expectBlocked(
        'advancedInstall',
        () => advanced.setId('seedvr2-3b'),
        () => advanced.setId(null),
      );
      await expectBlocked(
        'settingsNcnn',
        () => ncnn.setId('anime'),
        () => ncnn.setId(null),
      );
      for (final phase in const [
        SettingsDictionaryPhase.downloading,
        SettingsDictionaryPhase.verifying,
        SettingsDictionaryPhase.importing,
        SettingsDictionaryPhase.publishing,
      ]) {
        await expectBlocked(
          'dictionary:${phase.name}',
          () => dictionary.setPhase(phase),
          () => dictionary.setPhase(SettingsDictionaryPhase.idle),
        );
      }
      for (final status in const [
        RagStatus(busy: true),
        RagStatus(installPhase: 'installing'),
        RagStatus(initializing: true),
        RagStatus(upgradeCleaning: true),
      ]) {
        await expectBlocked(
          'rag:${status.busy}/${status.installPhase}/${status.initializing}/${status.upgradeCleaning}',
          () => rag.setStatus(status),
          () => rag.setStatus(const RagStatus()),
        );
      }
      await expectBlocked(
        'ragDownload:preparing',
        () =>
            ragDownloads.setState(const RagModelDownloadState(preparing: true)),
        () => ragDownloads.setState(const RagModelDownloadState()),
      );
      await expectBlocked(
        'ragDownload:active',
        () => ragDownloads.setState(
          const RagModelDownloadState(kind: 'embedding'),
        ),
        () => ragDownloads.setState(const RagModelDownloadState()),
      );

      // Terminal dictionary states never permanently block updates or restarts.
      for (final phase in const [
        SettingsDictionaryPhase.done,
        SettingsDictionaryPhase.cancelled,
        SettingsDictionaryPhase.failed,
      ]) {
        dictionary.setPhase(phase);
        await pumpUi();
        expect(container.read(updateTaskBusyProvider), isFalse);
      }

      // Control: once idle, restart succeeds.
      await actions.restart();
      expect(restarts, 1);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'B27: RagModelDownloads shutdown cleanup cancels and awaits in-flight download',
    () async {
      final started = Completer<void>();
      final gate = Completer<void>();
      final tempDir = await Directory.systemTemp.createTemp('rag_dl_cleanup_');
      addTearDown(() async => tempDir.delete(recursive: true));
      final downloader = _ScriptedModelDownloader(
        tempDir,
        started: started,
        gate: gate,
      );

      final container = ProviderContainer(
        overrides: [
          ragControllerProvider.overrideWith(_ControllableRag.new),
          ragDirectoryProvider.overrideWithValue(() async => tempDir),
          ragModelDownloaderFactoryProvider.overrideWithValue(
            (_) => downloader,
          ),
        ],
      );
      addTearDown(container.dispose);

      final downloadFuture = container
          .read(ragModelDownloadProvider.notifier)
          .download('embedding');
      await started.future;

      addTearDown(DesktopAppShutdownService.resetForTesting);
      await DesktopAppShutdownService.prepareForExit();
      await downloadFuture;

      expect(downloader.cancelled, isTrue);
      expect(downloader.disposed, isTrue);
      expect(container.read(ragModelDownloadProvider).active, isFalse);
    },
  );

  test(
    'B27: dictionary update shutdown cleanup cancels before downloader creation and awaits exit',
    () async {
      final contextGate = Completer<DictionaryUpdateContext>();
      final started = Completer<void>();
      var downloaderCreated = false;
      final container = ProviderContainer(
        overrides: [
          dictionaryUpdateContextProvider.overrideWithValue(() {
            if (!started.isCompleted) started.complete();
            return contextGate.future;
          }),
          dictionaryDownloaderFactoryProvider.overrideWithValue((_) {
            downloaderCreated = true;
            throw StateError('Should not construct downloader after shutdown');
          }),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(DesktopAppShutdownService.resetForTesting);

      final sub = container.listen(
        settingsDictionaryUpdateProvider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(sub.close);
      await started.future;

      final updateFuture = container
          .read(settingsDictionaryUpdateProvider.notifier)
          .start(SettingsDictionaryKind.tags);
      final shutdownFuture = DesktopAppShutdownService.prepareForExit();
      contextGate.completeError(StateError('aborted on exit'));
      await Future.wait([updateFuture, shutdownFuture]);

      expect(downloaderCreated, isFalse);
      expect(container.read(settingsDictionaryUpdateProvider).busy, isFalse);
    },
  );

  test(
    'B27: RAG runtime install shutdown cleanup cancels before installer creation and awaits exit',
    () async {
      final dirGate = Completer<Directory>();
      var installerCreated = false;
      final container = ProviderContainer(
        overrides: [
          ragDirectoryProvider.overrideWithValue(() => dirGate.future),
          ragRuntimeInstallerFactoryProvider.overrideWithValue((_) {
            installerCreated = true;
            throw StateError('Should not construct installer after shutdown');
          }),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(DesktopAppShutdownService.resetForTesting);

      final sub = container.listen(
        ragControllerProvider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(sub.close);

      final installFuture = container
          .read(ragControllerProvider.notifier)
          .installRuntime(cuda: false);
      await Future<void>.delayed(Duration.zero);
      final shutdownFuture = DesktopAppShutdownService.prepareForExit();
      dirGate.complete(Directory.systemTemp);
      final ok = await installFuture;
      await shutdownFuture;

      expect(ok, isFalse);
      expect(installerCreated, isFalse);
      expect(container.read(ragControllerProvider).installPhase, isNull);
    },
  );

  test(
    'B27: updateTaskBusyProvider does not initialize closed lazy services',
    () {
      final container = ProviderContainer(
        overrides: [
          imageGenerationNotifierProvider.overrideWith(_IdleGeneration.new),
          styleGenerationProvider.overrideWith(_IdleGeneration.new),
          exploreRunRunnerProvider.overrideWith(_IdleExplore.new),
          bulkOperationNotifierProvider.overrideWith(_IdleBulk.new),
          navActivityProvider.overrideWith(_IdleActivity.new),
          directorToolsNotifierProvider.overrideWith(_ControllableDirector.new),
          cloudUpscaleTaskProvider.overrideWith(_ControllableCloudUpscale.new),
          advancedUpscaleInstallProvider.overrideWith(
            _ControllableAdvancedInstall.new,
          ),
          settingsUpscaleOperationProvider.overrideWith(
            _ControllableSettingsUpscale.new,
          ),
          ragModelDownloadProvider.overrideWith(_ControllableRagDownloads.new),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(updateTaskBusyProvider, (_, __) {});
      addTearDown(sub.close);

      expect(container.read(updateTaskBusyProvider), isFalse);
      expect(container.exists(settingsDictionaryUpdateProvider), isFalse);
      expect(container.exists(ragControllerProvider), isFalse);
      expect(container.exists(localUpscaleTaskProvider), isFalse);
    },
  );

  test(
    'B27: dictionary update allows retry after user cancel and refuses start after shutdown',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('dict_retry_');
      addTearDown(() async => tempDir.delete(recursive: true));
      addTearDown(DesktopAppShutdownService.resetForTesting);
      final store = DictionaryDataStore(tempDir);
      final started1 = Completer<void>();
      final gate1 = Completer<void>();
      late _ScriptedDictionaryDownloader first;
      var createCount = 0;

      final container = ProviderContainer(
        overrides: [
          dictionaryUpdateContextProvider.overrideWithValue(
            () async => (store: store, seed: (_) async => ''),
          ),
          dictionaryDownloaderFactoryProvider.overrideWithValue((_) {
            createCount++;
            if (createCount == 1) {
              first = _ScriptedDictionaryDownloader(
                started: started1,
                cancelGate: gate1,
              );
              return first;
            }
            return _ScriptedDictionaryDownloader(
              cancelGate: null,
              result: const {'added': 5, 'updated': 2},
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(
        settingsDictionaryUpdateProvider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(sub.close);

      final notifier = container.read(
        settingsDictionaryUpdateProvider.notifier,
      );
      final firstRun = notifier.start(SettingsDictionaryKind.tags);
      await started1.future;
      notifier.cancel();
      await firstRun;

      expect(first.cancelled, isTrue);
      expect(
        container.read(settingsDictionaryUpdateProvider).phase,
        SettingsDictionaryPhase.cancelled,
      );
      expect(container.read(settingsDictionaryUpdateProvider).busy, isFalse);

      // Retry after user cancel must run a new downloader and complete cleanly.
      await notifier.start(SettingsDictionaryKind.tags);
      final done = container.read(settingsDictionaryUpdateProvider);
      expect(createCount, 2);
      expect(done.phase, SettingsDictionaryPhase.done);
      expect(done.added, 5);
      expect(done.updated, 2);
      expect(done.busy, isFalse);

      // After process shutdown begins, new starts must be rejected.
      await DesktopAppShutdownService.prepareForExit();
      await notifier.start(SettingsDictionaryKind.tags);
      expect(createCount, 2);
      expect(container.read(settingsDictionaryUpdateProvider).busy, isFalse);
    },
  );

  test(
    'B27: RagModelDownloads allows retry after user cancel for download and prepare, refuses start after shutdown',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('rag_dl_retry_');
      addTearDown(() async => tempDir.delete(recursive: true));
      addTearDown(DesktopAppShutdownService.resetForTesting);
      final started1 = Completer<void>();
      final gate1 = Completer<void>();
      final chooseStarted = Completer<void>();
      final chooseGate = Completer<bool>();
      final rag = _ControllableRag();
      final settings = _MemoryRagSettings();
      late _ScriptedModelDownloader first;
      var createCount = 0;
      var chooseCalls = 0;

      final container = ProviderContainer(
        overrides: [
          ragControllerProvider.overrideWith(() => rag),
          ragSettingsProvider.overrideWith(() => settings),
          ragDirectoryProvider.overrideWithValue(() async => tempDir),
          ragRuntimeInfoProvider.overrideWith(
            (_) async => const RagRuntimeInfo(python: '', ready: false),
          ),
          ragEmbeddingFilesProvider.overrideWith(
            (_) async => const RagEmbeddingFiles(),
          ),
          ragModelDownloaderFactoryProvider.overrideWithValue((root) {
            createCount++;
            if (createCount == 1) {
              first = _ScriptedModelDownloader(
                root,
                started: started1,
                gate: gate1,
              );
              return first;
            }
            return _ScriptedModelDownloader(
              root,
              resultPath: 'models/embed-retry.bin',
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      final downloads = container.read(ragModelDownloadProvider.notifier);

      // 1) download(): cancel then retry succeeds.
      final firstDownload = downloads.download('embedding');
      await started1.future;
      downloads.cancel();
      await firstDownload;
      expect(first.cancelled, isTrue);
      expect(container.read(ragModelDownloadProvider).active, isFalse);
      expect(container.read(ragModelDownloadProvider).error, isNull);

      await downloads.download('embedding');
      expect(createCount, 2);
      expect(settings.state.embedding, 'models/embed-retry.bin');
      expect(container.read(ragModelDownloadProvider).active, isFalse);
      expect(container.read(ragModelDownloadProvider).error, isNull);

      // 2) prepare(): cancel while waiting for choice, then retry succeeds.
      final firstPrepare = downloads.prepare(
        chooseCuda: () {
          chooseCalls++;
          if (!chooseStarted.isCompleted) chooseStarted.complete();
          return chooseGate.future;
        },
      );
      await chooseStarted.future;
      downloads.cancel();
      chooseGate.complete(false);
      await firstPrepare;
      expect(rag.installCalls, 0);
      expect(container.read(ragModelDownloadProvider).preparing, isFalse);

      await downloads.prepare(
        chooseCuda: () async {
          chooseCalls++;
          return false;
        },
      );
      expect(chooseCalls, 2);
      expect(rag.installCalls, 1);
      expect(createCount, 3);

      // 3) Shutdown blocks both download() and prepare().
      await DesktopAppShutdownService.prepareForExit();
      await downloads.download('embedding');
      await downloads.prepare(
        chooseCuda: () async {
          chooseCalls++;
          return false;
        },
      );
      expect(createCount, 3);
      expect(chooseCalls, 2);
      expect(rag.installCalls, 1);
    },
  );

  test(
    'B27: RAG runtime install allows retry after user cancel and rebuild, refuses start after shutdown',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('rag_rt_retry_');
      addTearDown(() async => tempDir.delete(recursive: true));
      addTearDown(DesktopAppShutdownService.resetForTesting);
      final started1 = Completer<void>();
      final gate1 = Completer<void>();
      final settings = _MemoryRagSettings();
      late _ScriptedRuntimeInstaller first;
      var createCount = 0;

      final container = ProviderContainer(
        overrides: [
          ragSettingsProvider.overrideWith(() => settings),
          ragDirectoryProvider.overrideWithValue(() async => tempDir),
          ragRuntimeInstallerFactoryProvider.overrideWithValue((_) {
            createCount++;
            if (createCount == 1) {
              first = _ScriptedRuntimeInstaller(started: started1, gate: gate1);
              return first;
            }
            return _ScriptedRuntimeInstaller(resultPython: 'py-retry');
          }),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(
        ragControllerProvider,
        (_, __) {},
        fireImmediately: true,
      );
      addTearDown(sub.close);

      final firstRun = container
          .read(ragControllerProvider.notifier)
          .installRuntime(cuda: false);
      await started1.future;
      container.read(ragControllerProvider.notifier).cancelInstall();
      expect(await firstRun, isFalse);
      expect(first.cancelled, isTrue);
      expect(container.read(ragControllerProvider).installPhase, isNull);

      // Retry after user cancel must succeed.
      expect(
        await container
            .read(ragControllerProvider.notifier)
            .installRuntime(cuda: false),
        isTrue,
      );
      expect(createCount, 2);
      expect(settings.state.python, 'py-retry');
      expect(container.read(ragControllerProvider).installPhase, isNull);

      // Rebuild symmetry: cancel then invalidateSelf resets flags cleanly.
      container.read(ragControllerProvider.notifier).cancelInstall();
      container.invalidate(ragControllerProvider);
      expect(
        await container
            .read(ragControllerProvider.notifier)
            .installRuntime(cuda: false),
        isTrue,
      );
      expect(createCount, 3);

      // Shutdown must block any subsequent installRuntime call.
      await DesktopAppShutdownService.prepareForExit();
      expect(
        await container
            .read(ragControllerProvider.notifier)
            .installRuntime(cuda: false),
        isFalse,
      );
      expect(createCount, 3);
    },
  );
}
