import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/rag/rag_maintenance.dart';
import 'package:nai_launcher/core/rag/rag_runtime_probe.dart';
import 'package:nai_launcher/core/rag/rag_settings.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/data/providers/proxy_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/simple_viewer_group_batches_provider.dart';
import 'package:nai_launcher/presentation/providers/thumbnail_cache_limit_provider.dart';
import 'package:nai_launcher/core/cache/thumbnail_cache_service.dart';
import 'package:nai_launcher/core/services/settings_gpu_probe.dart';
import 'package:nai_launcher/data/models/auth/saved_account.dart';
import 'package:nai_launcher/data/models/upscale/local_upscale_models.dart';
import 'package:nai_launcher/data/services/anlas_usage_metrics.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/prompt_assistant_models.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/prompt_task_definitions.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/generation/local_upscale_provider.dart';
import 'package:nai_launcher/presentation/providers/rag_model_download_provider.dart';
import 'package:nai_launcher/presentation/providers/rag_provider.dart';
import 'package:nai_launcher/presentation/providers/theme_provider.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_accounts.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_edits.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_connections.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_inventory.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_models.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_rag.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_system.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_upscale.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/settings/settings_preferences_service_test.dart'
    show MemoryStorage;

class _SystemBrightness extends StudioSystemBrightness {
  @override
  Brightness build() => Brightness.light;
  void set(Brightness value) => state = value;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'thumbnail limit persists, clamps and applies capacity/file budget',
    () async {
      final storage = MemoryStorage();
      final container = ProviderContainer(
        overrides: [localStorageServiceProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);
      expect(container.read(thumbnailCacheLimitGbProvider), 20);
      expect(ThumbnailCacheService.instance.cacheLimits, (
        maxSizeMB: 20480,
        maxFiles: 500000,
      ));
      await container
          .read(settingsValueStoreProvider)
          .write(SettingKey.thumbnailCacheLimitGb, 50);
      expect(storage.values[StorageKeys.thumbnailCacheLimitGb], 50);
      expect(ThumbnailCacheService.instance.cacheLimits, (
        maxSizeMB: 51200,
        maxFiles: 1250000,
      ));
      await container
          .read(thumbnailCacheLimitGbProvider.notifier)
          .setLimit(100);
      expect(container.read(thumbnailCacheLimitGbProvider), 50);
      await container.read(thumbnailCacheLimitGbProvider.notifier).setLimit(-1);
      expect(container.read(thumbnailCacheLimitGbProvider), 1);
      container.invalidate(thumbnailCacheLimitGbProvider);
      expect(container.read(thumbnailCacheLimitGbProvider), 1);
      expect(normalizeThumbnailCacheLimitGb('bad'), 20);
      expect(normalizeThumbnailCacheLimitGb(double.nan), 20);
      final spec = SettingSpec.of(SettingKey.thumbnailCacheLimitGb);
      expect(
        (spec.min, spec.max, spec.step, spec.defaultValue),
        (1, 50, 1, 20),
      );
      await container.read(thumbnailCacheLimitGbProvider.notifier).setLimit(20);
    },
  );
  test('simple viewer grouping persists, defaults off and reloads', () async {
    final storage = MemoryStorage();
    ProviderContainer create() => ProviderContainer(
      overrides: [localStorageServiceProvider.overrideWithValue(storage)],
    );
    final first = create();
    expect(first.read(simpleViewerGroupBatchesProvider), false);
    await first
        .read(settingsValueStoreProvider)
        .write(SettingKey.simpleViewerGroupBatches, true);
    expect(storage.values[StorageKeys.simpleViewerGroupBatches], true);
    first.dispose();
    final second = create();
    expect(second.read(simpleViewerGroupBatchesProvider), true);
    second.dispose();
  });
  test(
    'network diagnostics use the active accounts image and login hosts and actual proxy',
    () async {
      final storage = MemoryStorage();
      for (final endpoint in [
        NaiApiEndpointConfig.official,
        const NaiApiEndpointConfig(
          mainBaseUrl: 'https://account.fixture.invalid',
          imageBaseUrl: 'https://images.fixture.invalid',
        ),
      ]) {
        final called = <Uri>[];
        final proxy = endpoint.isOfficial ? null : '127.0.0.1:7890';
        final container = ProviderContainer(
          overrides: [
            localStorageServiceProvider.overrideWithValue(storage),
            currentProxyAddressProvider.overrideWith((ref) => proxy),
            settingsEndpointProbeProvider.overrideWithValue((
              uri,
              actualProxy,
            ) async {
              expect(actualProxy, proxy);
              called.add(uri);
              return 1;
            }),
          ],
        );
        container.read(naiApiEndpointServiceProvider).setCurrent(endpoint);
        await container.read(settingsNetworkProvider.notifier).check();
        final network = container.read(settingsNetworkProvider);
        expect(network.checkedViaProxy, proxy != null);
        expect(called, contains(Uri.parse(endpoint.imageBaseUrl)));
        final account = network.endpoints.singleWhere(
          (e) => e.kind == SettingsEndpointKind.naiApi,
        );
        expect(account.host, Uri.parse(endpoint.userUrl('/user/login')).host);
        expect(called, contains(Uri.parse(endpoint.userUrl('/user/login'))));
        container.dispose();
      }
    },
  );
  test(
    'fresh theme follows system brightness without writing a preference',
    () async {
      final storage = MemoryStorage();
      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(storage),
          studioSystemBrightnessProvider.overrideWith(_SystemBrightness.new),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(themeNotifierProvider), Brightness.light);
      (container.read(studioSystemBrightnessProvider.notifier)
              as _SystemBrightness)
          .set(Brightness.dark);
      expect(container.read(themeNotifierProvider), Brightness.dark);
      expect(storage.values[StorageKeys.studioThemeMode], isNull);
      await container.read(themeNotifierProvider.notifier).setMode('light');
      expect(container.read(themeNotifierProvider), Brightness.light);
      expect(storage.values[StorageKeys.studioThemeMode], 'light');
      (container.read(studioSystemBrightnessProvider.notifier)
              as _SystemBrightness)
          .set(Brightness.light);
      (container.read(studioSystemBrightnessProvider.notifier)
              as _SystemBrightness)
          .set(Brightness.dark);
      expect(container.read(themeNotifierProvider), Brightness.light);
      expect(storage.values[StorageKeys.studioThemeMode], 'light');
      await container.read(themeNotifierProvider.notifier).setMode('system');
      expect(container.read(themeNotifierProvider), Brightness.dark);
      expect(storage.values[StorageKeys.studioThemeMode], 'system');
    },
  );
  test('unread account facts stay null and known zero stays zero', () {
    final account = SavedAccount(
      id: 'fixture',
      email: 'name@example.invalid',
      accountType: AccountType.credentials,
      createdAt: DateTime(2026),
    );
    expect(
      settingsAccountsData([
        SettingsAccountFact(
          account: account,
          current: false,
          credentialExpired: false,
        ),
      ]),
      isA<SettingsAccountData>()
          .having((value) => value.accounts.single.anlas, 'balance', isNull)
          .having((value) => value.accounts.single.tier, 'tier', isNull),
    );
    final data = settingsAccountsData([
      SettingsAccountFact(
        account: account,
        current: true,
        credentialExpired: false,
        balance: 0,
        tier: 0,
      ),
    ]);
    expect(data.accounts.single.anlas, 0);
    expect(data.accounts.single.maskedId, isNot(contains('example.invalid')));
    expect(data.accounts.single.expired, isFalse);
    expect(
      settingsAccountsData([
        SettingsAccountFact(
          account: account.copyWith(accountType: AccountType.token),
          current: true,
          credentialExpired: false,
          balance: 8,
          tier: 3,
        ),
      ]).accounts.single.maskedId,
      isEmpty,
    );
  });

  test('all stored request languages map to the same stable task', () {
    for (final locale in AppLocalizations.supportedLocales) {
      for (final task in LauncherInterface.values) {
        expect(
          settingsHistoryTask(task.titleIn(lookupAppLocalizations(locale))),
          task,
        );
      }
    }
    expect(settingsHistoryTask('synthetic connection test'), isNull);
  });

  test(
    'GPU capabilities use the actual first CUDA device and known threshold',
    () async {
      final info = SettingsGpuProbe.parse(
        'NVIDIA RTX A, 8192, 7.5\nNVIDIA RTX B, 24576, 8.9',
        'CUDA Version: 12.6',
      )!;
      expect(info.name, 'NVIDIA RTX A');
      expect(info.vramMb, 8192);
      expect(info.cuda, '12.6');
      expect(
        SettingsGpuProbe.parse(
          'NVIDIA GeForce RTX 4080, 16376, 8.9',
          '| NVIDIA-SMI 621.14  KMD Version: 621.14  CUDA UMD Version: 13.5  |',
        )!.cuda,
        '13.5',
      );
      expect(info.int8, isTrue);
      expect(SettingsGpuProbe.parse('old GPU, 4096, 6.1', '')!.int8, isFalse);
      expect(SettingsGpuProbe.parse('N/A,N/A,N/A', ''), isNull);
      expect(
        await SettingsGpuProbe(
          run: (_) => Future.error(StateError('no driver')),
        ).inspect(),
        isNull,
      );
    },
  );

  test(
    'RAG projection keeps unread sources, paused jobs and runtime honest',
    () {
      final data = settingsRagData(
        const RagSettings(enabled: true),
        const RagStatus(
          indexed: 2,
          total: 8,
          phase: 'paused',
          sources: {
            RagSource.gallery: RagStatus(
              indexed: 9,
              total: 12,
              phase: 'building',
              busy: true,
              details: {
                'images': 5,
                'visual_indexed': 3,
                'parameters_indexed': 6,
                'skipped': 1,
              },
            ),
          },
        ),
        const AsyncData(RagRuntimeInfo(python: 'fixture-python', ready: false)),
        const RagModelDownloadState(),
        const SettingsRagSessionState(),
        null,
        indexBytes: 123,
      );
      expect(data.runtimeReady, isFalse);
      expect(data.runtime.tone, SettingsTone.idle);
      expect(data.sources.first.state, SettingsRagState.paused);
      expect(data.sources[1].state, SettingsRagState.loading);
      expect(data.sources.last.done, 3);
      expect(data.sources.last.secondary, 6);
      expect(data.sources.last.skipped, 1);
      expect(data.indexBytes, 123);
      expect(data.busy, isTrue);
    },
  );

  test(
    'gallery verification reports persisted visuals and parameters independently of scan cursors',
    () {
      SettingsRagSource gallery({
        required int visualIndexed,
        required int visualChecked,
        required int parametersIndexed,
        required int parametersChecked,
      }) {
        final data = settingsRagData(
          const RagSettings(enabled: true),
          RagStatus(
            indexKnown: true,
            sources: {
              RagSource.gallery: RagStatus(
                indexKnown: true,
                indexed: visualIndexed + parametersIndexed,
                total: 30,
                phase: 'checking',
                busy: true,
                details: {
                  'images': 20,
                  'visual_indexed': visualIndexed,
                  'visual_checked': visualChecked,
                  'parameter_chunks': 10,
                  'parameters_indexed': parametersIndexed,
                  'parameters_checked': parametersChecked,
                },
              ),
            },
          ),
          const AsyncData(RagRuntimeInfo(python: 'fixture', ready: true)),
          const RagModelDownloadState(),
          const SettingsRagSessionState(),
          true,
        );
        expect(data.indexBusy, isTrue);
        final source = data.sources.singleWhere(
          (s) => s.kind == SettingsRagSourceKind.gallery,
        );
        expect(source.state, SettingsRagState.building);
        expect(source.searchable, isTrue);
        expect(source.finished, isFalse);
        expect(source.total, 20);
        expect(source.secondaryTotal, 10);
        return source;
      }

      // Checking more rows cannot create vectors. Rechecking older rows
      // must not subtract existing ones either.
      final ahead = gallery(
        visualIndexed: 6,
        visualChecked: 14,
        parametersIndexed: 4,
        parametersChecked: 8,
      );
      expect(ahead.done, 6);
      expect(ahead.secondary, 4);
      expect(ahead.fraction, 10 / 30);

      final behind = gallery(
        visualIndexed: 12,
        visualChecked: 3,
        parametersIndexed: 5,
        parametersChecked: 1,
      );
      expect(behind.done, 12);
      expect(behind.secondary, 5);
      expect(behind.fraction, 17 / 30);

      final mixed = gallery(
        visualIndexed: 6,
        visualChecked: 20,
        parametersIndexed: 5,
        parametersChecked: 1,
      );
      expect(mixed.done, 6);
      expect(mixed.secondary, 5);
      expect(mixed.fraction, 11 / 30);
    },
  );

  test('RAG cleanup failure preserves a ready source and a targeted retry', () {
    final data = settingsRagData(
      const RagSettings(enabled: true),
      const RagStatus(
        complete: true,
        indexed: 96,
        total: 96,
        upgradeAvailable: true,
        upgradeFailed: true,
        cleanupOnly: true,
      ),
      const AsyncData(RagRuntimeInfo(python: 'fixture', ready: true)),
      const RagModelDownloadState(),
      const SettingsRagSessionState(),
      true,
    );
    final tags = data.sources.first;
    expect(tags.state, SettingsRagState.ready);
    expect(tags.cleanupOnly, true);
    expect(tags.upgradeFailed, true);
    expect(tags.error, isNull);
    expect(
      data.sources.skip(1).every((source) => !source.upgradeAvailable),
      true,
    );
  });

  test('RAG compatibility state does not reuse a stale worker-ready flag', () {
    SettingsRagData project(AsyncValue<RagRuntimeInfo> runtime) =>
        settingsRagData(
          const RagSettings(enabled: true),
          const RagStatus(runtimeReady: true),
          runtime,
          const RagModelDownloadState(),
          const SettingsRagSessionState(),
          null,
        );
    final checking = project(const AsyncLoading());
    expect(checking.checking, isTrue);
    expect(checking.runtimeReady, isFalse);
    final update = project(
      const AsyncData(
        RagRuntimeInfo(
          python: 'existing',
          ready: false,
          issue: RagRuntimeIssue.dependencies,
          packages: ['jieba'],
        ),
      ),
    );
    expect(update.runtimeReady, isFalse);
    expect(update.runtimeIssue, SettingsRagRuntimeIssue.dependencies);
    expect(update.runtimePackages, ['jieba']);
  });
  test(
    'verification and writes remain active until the worker finishes, even at full coverage',
    () {
      // Isolate the tag worker from startup checks for the other sources.
      const knownSources = {
        RagSource.wiki: RagStatus(indexKnown: true),
        RagSource.blocks: RagStatus(indexKnown: true),
        RagSource.gallery: RagStatus(indexKnown: true),
      };
      SettingsRagData project(RagStatus status) => settingsRagData(
        const RagSettings(enabled: true),
        status,
        const AsyncData(RagRuntimeInfo(python: 'fixture', ready: true)),
        const RagModelDownloadState(),
        const SettingsRagSessionState(),
        null,
      );

      // A same-count digest change still needs work. The UI must keep
      // pause available while showing vectors that can already be queried.
      for (final phase in ['checking', 'building']) {
        for (final indexed in [4, 8]) {
          final active = project(
            RagStatus(
              sources: knownSources,
              busy: true,
              phase: phase,
              indexed: indexed,
              total: 8,
              processed: phase == 'checking' ? 7 : 3,
            ),
          );
          final tags = active.sources.first;
          expect(active.initializing, isFalse);
          expect(active.indexBusy, isTrue);
          expect(active.busy, isTrue);
          expect(tags.state, SettingsRagState.building);
          expect(tags.searchable, isTrue);
          expect(tags.done, indexed);
          expect(tags.total, 8);
          expect(tags.finished, isFalse);
          expect(tags.fraction, indexed == 8 ? .99 : .5);
        }
      }

      const ready = RagStatus(phase: 'ready', indexed: 8, total: 8);
      final starting = project(ready);
      expect(starting.indexBusy, isFalse);
      expect(starting.initializing, isTrue);
      expect(starting.busy, isTrue);
      expect(starting.sources.first.finished, isTrue);

      final settled = project(ready.copyWith(sources: knownSources));
      expect(settled.initializing, isFalse);
      expect(settled.indexBusy, isFalse);
      expect(settled.busy, isFalse);
      expect(settled.sources.first.state, SettingsRagState.ready);
      expect(settled.sources.first.finished, isTrue);
      expect(settled.sources.first.fraction, 1.0);
    },
  );

  test(
    'all upscale variants retain manager IDs and per-model offload bounds',
    () {
      const workflow = UpscaleWorkflowSettings(localModel: 'seedvr2-7b-int8');
      final data = settingsUpscaleData(
        [...localUpscaleCatalog, ...advancedUpscaleCatalog],
        const SettingsUpscaleOperation(
          id: 'anime-fast',
          received: 20,
          total: 100,
        ),
        const AdvancedUpscaleInstallState(),
        workflow,
      );
      expect(data.seed, hasLength(6));
      expect(data.seedOffloadMaxBlocks, 36);
      expect(
        data.seed.where((model) => model.isDefault).single.id,
        'seedvr2-7b-int8',
      );
      expect(
        data.esrgan.firstWhere((model) => model.id == 'animeFast').received,
        20,
      );
      expect(settingsUpscaleId('seed7bSharp'), 'seedvr2-7b-sharp');
      expect(settingsUpscaleId('custom-fixture'), 'custom-fixture');
    },
  );

  test('model sizes stay fixed independently of transfer totals and state', () {
    const model = LocalUpscaleModel(
      id: 'general',
      name: 'General',
      engineName: 'general',
      scales: [4],
      modelBytes: 33540549,
    );
    for (final installed in [false, true]) {
      for (final total in [0, -1, 75000000]) {
        for (final failed in [false, true]) {
          final data = settingsUpscaleData(
            [
              model.withInstalled(
                installed,
                diskBytes: installed ? 40000000 : 0,
              ),
            ],
            SettingsUpscaleOperation(
              id: failed ? null : model.id,
              received: 37500000,
              total: total,
              failedId: failed ? model.id : null,
            ),
            const AdvancedUpscaleInstallState(),
            const UpscaleWorkflowSettings(),
          ).esrgan.single;
          expect(data.bytes, 33540549);
          expect(data.total, failed ? 0 : total);
          expect(data.received, failed ? 0 : 37500000);
        }
      }
    }
  });

  test(
    'directory measurement reads bytes without following external links',
    () async {
      final root = await Directory.systemTemp.createTemp('settings-measure-');
      addTearDown(() => root.delete(recursive: true));
      await File('${root.path}/image.png').writeAsBytes([1, 2, 3]);
      await File('${root.path}/secret.txt').writeAsBytes([1, 2, 3, 4]);
      await Directory('${root.path}/.thumbs').create();
      await File('${root.path}/.thumbs/test.thumb.jpg').writeAsBytes([1, 2]);
      try {
        await Link('${root.path}/loop').create(root.path);
      } on FileSystemException {
        /* Windows may disallow symlinks. */
      }
      final measured = settingsMeasureDirectory(root.path, gallery: true);
      expect(measured.bytes, 3);
      expect(measured.thumbs, 2);
      expect(measured.images, 1);
      expect(await File('${root.path}/secret.txt').length(), 4);
    },
  );

  test(
    'endpoint check strips query keys and sends no account authorization',
    () async {
      final previous = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previous);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final seen = Completer<HttpRequest>();
      final subscription = server.listen((request) async {
        seen.complete(request);
        request.response.statusCode =
            HttpStatus.forbidden; // Reachable, authentication is not tested.
        await request.response.close();
      });
      final container = ProviderContainer();
      addTearDown(() async {
        container.dispose();
        await subscription.cancel();
        await server.close(force: true);
      });
      final probe = container.read(settingsEndpointProbeProvider);
      final latency = await probe(
        Uri.parse('http://127.0.0.1:${server.port}/api?key=synthetic-secret'),
        null,
      );
      final request = await seen.future.timeout(const Duration(seconds: 3));
      expect(latency, greaterThanOrEqualTo(0));
      expect(request.method, 'HEAD');
      expect(request.uri.toString(), '/');
      expect(request.headers.value(HttpHeaders.authorizationHeader), isNull);
      await expectLater(
        probe(Uri.parse('https://secret:secret@example.invalid'), null),
        throwsFormatException,
      );
    },
  );

  test('diagnostics are an explicit factual allowlist', () {
    final decoded =
        jsonDecode(
              settingsDiagnostics(
                version: 'fixture',
                os: 'Windows',
                runtime: 'Dart',
                ragEnabled: true,
                indexed: 2,
                runtimeReady: false,
                providers: 3,
              ),
            )
            as Map;
    expect(decoded.keys.toSet(), {
      'version',
      'os',
      'runtime',
      'rag',
      'providers',
    });
    expect((decoded['rag'] as Map).keys.toSet(), {
      'enabled',
      'indexed',
      'runtimeReady',
    });
  });

  test(
    'maintenance claims are synchronous and old releases cannot unlock a new owner',
    () {
      final gate = RagMaintenance();
      final release = gate.claim();
      expect(() => gate.claim(), throwsA(isA<Exception>()));
      release();
      final second = gate.claim();
      release();
      expect(gate.busy, isTrue);
      second();
      expect(gate.busy, isFalse);
      expect(() => gate.claim(indexBusy: true), throwsA(isA<Exception>()));
    },
  );

  test(
    'usage details serialize concurrent records without inventing old hours',
    () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final store = container.read(anlasUsageMetricsProvider.notifier);
      expect(
        (await container.read(anlasUsageMetricsProvider.future)).hourly,
        isEmpty,
      );
      await Future.wait([
        store.record(cost: 5),
        store.record(cost: 8),
        store.record(warning: true),
      ]);
      final metrics = container.read(anlasUsageMetricsProvider).requireValue;
      expect(metrics.hourly.reduce((a, b) => a + b), 13);
      expect(metrics.maxDeduction, 8);
      expect(metrics.warnings, 1);
      expect(
        AnlasUsageMetrics.decode(jsonEncode(metrics.toJson())).hourly,
        metrics.hourly,
      );
      expect(
        metrics.at(DateTime.now().add(const Duration(days: 1))).hourly,
        isEmpty,
      );
    },
  );
}
