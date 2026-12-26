import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:nai_launcher/core/utils/app_support_directory.dart';
import '../../core/autocomplete/completion_models.dart';
import '../../core/database/asset_database_manager.dart';
import '../../core/tag_expansion/tag_semantics_store.dart';
import '../../core/rag/rag_client.dart';
import '../../core/rag/rag_maintenance.dart';
import '../../core/rag/rag_model_download.dart';
import '../../core/rag/rag_settings.dart';
import '../../core/rag/rag_runtime.dart';
import '../../core/rag/rag_runtime_probe.dart';
import '../../core/rag/rag_text_search.dart';
import '../../core/rag/rag_tag_search.dart';
import '../../core/rag/rag_block_snapshot.dart';
import '../../core/rag/rag_platform.dart';
import '../../core/rag/rag_gallery_search.dart';
import '../../data/repositories/gallery_folder_repository.dart';
import 'prompt_block_library_provider.dart';
import '../../core/services/desktop_app_shutdown_service.dart';

import '../../data/providers/proxy_settings_provider.dart';
import 'update_task_busy_provider.dart';

class RagChannelStatus {
  const RagChannelStatus({
    this.complete = false,
    this.pending = false,
    this.error,
  });
  final bool complete, pending;
  final String? error;

  factory RagChannelStatus.fromMap(Map value) => RagChannelStatus(
    complete: value['complete'] == true,
    pending: value['sync_pending'] == true,
    error: value['error'] as String?,
  );
}

class RagStatus {
  const RagStatus({
    this.phase = 'off',
    this.indexed = 0,
    this.processed = 0,
    this.total = 0,
    this.bytes = 0,
    this.jobId,
    String? error,
    this.indexError,
    this.pending = false,
    this.channels = const {},
    this.busy = false,
    this.complete = false,
    this.partial = false,
    this.suspended = false,
    this.searching = 0,
    this.installPhase,
    this.installElapsed = 0,
    this.installDetail = '',
    this.sources = const {},
    this.runtimeReady = false,
    this.details = const {},
    this.indexKnown = false,
    this.initializing = false,
    this.initializationPhase = '',
    this.initializationProcessed = 0,
    this.initializationTotal = 0,
    this.degraded = const [],
    this.upgradeAvailable = false,
    this.upgradeFailed = false,
    this.upgradeCleaning = false,
    this.cleanupOnly = false,
  }) : operationError = error;
  final String phase;
  final int indexed, processed, total, bytes, searching;
  final String? jobId, operationError, indexError, installPhase;
  // Keep the aggregate for existing error consumers. Search availability
  // depends on the current operation, independently of the last index job.
  String? get error => operationError ?? indexError;
  final bool pending;
  final Map<String, RagChannelStatus> channels;
  final bool busy, complete, partial, suspended;
  final bool runtimeReady;
  final int installElapsed;
  final String installDetail;
  final Map<RagSource, RagStatus> sources;
  final Map<String, int> details;
  final List<String> degraded;
  final bool upgradeAvailable, upgradeFailed, upgradeCleaning, cleanupOnly;
  final bool indexKnown, initializing;
  final String initializationPhase;
  final int initializationProcessed, initializationTotal;
  bool get hasIndexStatus => indexKnown || indexed > 0 || total > 0 || complete;
  RagStatus forSource(RagSource source) => source == RagSource.tags
      ? this
      : (sources[source] ?? const RagStatus()).copyWith(suspended: suspended);
  bool get anyBusy => busy || sources.values.any((s) => s.busy);
  bool get available =>
      indexed > 0 && operationError == null && !suspended && phase != 'off';
  RagStatus copyWith({
    String? phase,
    int? indexed,
    int? processed,
    int? total,
    int? bytes,
    String? jobId,
    String? error,
    bool clearError = false,
    String? indexError,
    bool clearIndexError = false,
    bool? pending,
    Map<String, RagChannelStatus>? channels,
    bool clearJob = false,
    bool? busy,
    bool? complete,
    bool? partial,
    bool? suspended,
    int? searching,
    String? installPhase,
    int? installElapsed,
    String? installDetail,
    bool clearInstall = false,
    Map<RagSource, RagStatus>? sources,
    bool? runtimeReady,
    Map<String, int>? details,
    bool? indexKnown,
    bool? initializing,
    String? initializationPhase,
    int? initializationProcessed,
    int? initializationTotal,
    List<String>? degraded,
    bool? upgradeAvailable,
    bool? upgradeFailed,
    bool? upgradeCleaning,
    bool? cleanupOnly,
  }) => RagStatus(
    phase: phase ?? this.phase,
    indexed: indexed ?? this.indexed,
    processed: processed ?? this.processed,
    total: total ?? this.total,
    bytes: bytes ?? this.bytes,
    jobId: clearJob ? null : jobId ?? this.jobId,
    error: clearError ? null : error ?? operationError,
    pending: pending ?? this.pending,
    channels: channels ?? this.channels,
    indexError: clearIndexError ? null : indexError ?? this.indexError,
    busy: busy ?? this.busy,
    complete: complete ?? this.complete,
    partial: partial ?? this.partial,
    suspended: suspended ?? this.suspended,
    searching: searching ?? this.searching,
    installPhase: clearInstall ? null : installPhase ?? this.installPhase,
    installElapsed: clearInstall ? 0 : installElapsed ?? this.installElapsed,
    installDetail: installDetail ?? this.installDetail,
    sources: sources ?? this.sources,
    runtimeReady: runtimeReady ?? this.runtimeReady,
    details: details ?? this.details,
    indexKnown: indexKnown ?? this.indexKnown,
    initializing: initializing ?? this.initializing,
    initializationPhase: initializationPhase ?? this.initializationPhase,
    initializationProcessed:
        initializationProcessed ?? this.initializationProcessed,
    initializationTotal: initializationTotal ?? this.initializationTotal,
    degraded: degraded ?? this.degraded,
    upgradeAvailable: upgradeAvailable ?? this.upgradeAvailable,
    upgradeFailed: upgradeFailed ?? this.upgradeFailed,
    upgradeCleaning: upgradeCleaning ?? this.upgradeCleaning,
    cleanupOnly: cleanupOnly ?? this.cleanupOnly,
  );
}

final ragDirectoryProvider = Provider<Future<Directory> Function()>(
  (ref) =>
      () async => Directory(
        p.join((await getApplicationSupportDirectory()).path, 'rag', 'v1'),
      ),
);
final ragControllerProvider = NotifierProvider<RagController, RagStatus>(
  RagController.new,
);
final ragStatusTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 60),
);
final ragInitializationTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(minutes: 15),
);
final ragInitializationIdleTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(minutes: 2),
);

typedef RagClientStarter =
    Future<RagClient> Function({
      required String python,
      required Directory directory,
    });
final ragClientStarterProvider = Provider<RagClientStarter>(
  (ref) => RagClient.start,
);
final ragGalleryRootsProvider = Provider<Future<List<String>> Function()>(
  (ref) =>
      () async => [
        for (final root
            in await GalleryFolderRepository.instance.getAllRootDirs())
          root.path,
      ],
);
typedef RagSourcePaths = ({String catalog, String runtime, String wiki});
final ragSourcePathsProvider = Provider<Future<RagSourcePaths> Function()>(
  (ref) => () async {
    await AssetDatabaseManager.initialize();
    final support = await getApplicationSupportDirectory();
    final runtime = File(p.join(support.path, 'databases', 'danbooru.db'));
    return (
      catalog: AssetDatabaseManager.instance.tagCatalogDbPath,
      runtime: await runtime.exists() ? runtime.path : '',
      wiki: await AssetDatabaseManager.instance.ensureTagWikiDb(),
    );
  },
);

final ragWikiTranslationsPathProvider = Provider<Future<String> Function()>(
  (ref) => () async {
    final root = await ref.read(ragDirectoryProvider)();
    return p.join(
      p.dirname(p.dirname(root.path)),
      'autocomplete',
      'visible_tag_translations.db',
    );
  },
);

final ragTagSemanticsPathsProvider =
    Provider<Future<({String base, String supplements})> Function()>(
      (ref) =>
          () async => (
            base: await AssetDatabaseManager.instance.ensureTagSemanticsDb(),
            supplements: await ref.read(tagSemanticsStoreProvider).readyPath(),
          ),
    );

final ragRuntimeInstallerFactoryProvider =
    Provider<RagRuntimeInstaller Function(Directory)>(
      (ref) =>
          (root) => RagRuntimeInstaller(
            root,
            proxyAddress: ref
                .read(proxySettingsNotifierProvider)
                .effectiveProxyAddress,
          ),
    );

final ragRuntimeProbeFactoryProvider = Provider<RagRuntimeProbe Function()>(
  (ref) =>
      () => RagRuntimeProbe(),
);
// Compatibility belongs to the selected interpreter, not the settings page's
// lifetime. Explicit recheck/install/path changes still invalidate this probe.
final ragRuntimeInfoProvider = FutureProvider.autoDispose<RagRuntimeInfo>((
  ref,
) async {
  final python = ref.watch(ragSettingsProvider.select((s) => s.python));
  final probe = ref.read(ragRuntimeProbeFactoryProvider)();
  var disposed = false;
  ref.onDispose(() {
    disposed = true;
    probe.cancel();
  });
  final root = await ref.read(ragDirectoryProvider)();
  final result = await probe.inspect(root, python);
  // A failed/transient probe remains retryable on reopening settings.
  if (result.ready && !disposed) {
    ref.keepAlive();
  }
  return result;
});

class RagController extends Notifier<RagStatus> {
  RagClient? _client;
  Future<RagClient>? _connecting;
  RagClient? _openingClient;
  ({RagClient client, Map<String, dynamic> status})? _configuration;
  RagCancellation? _initializationCancellation;
  StreamSubscription<Map<String, dynamic>>? _events;
  Timer? _refresh;
  RagRuntimeInstaller? _installer;
  Future<bool>? _installPending;
  bool _runtimeInstallCancelled = false;
  bool _disposed = false;
  bool _providerDisposed = false;
  int _epoch = 0, _gpuHolds = 0;

  /// Includes holds acquired before a worker exists (suspended can still be false).
  bool get isGpuBusy => _gpuHolds > 0;
  final _finishedJobs = <String>{};
  Future<void> _snapshotWrites = Future.value();
  final _snapshots = <String, ({Object value, DateTime modified, int size})>{};
  Future<void> _retiring = Future.value();
  Object? _refreshToken;
  int _nextSource = 0;
  final _plans = <String, ({RagSource source, int epoch, DateTime expires})>{};

  Future<T> _maintain<T>(Future<T> Function() action) async {
    final release = ref
        .read(ragMaintenanceProvider)
        .claim(indexBusy: state.anyBusy || state.installPhase != null);
    try {
      return await action();
    } finally {
      release();
    }
  }

  @override
  RagStatus build() {
    _providerDisposed = false;
    _disposed = false;
    _runtimeInstallCancelled = false;
    final unregister = DesktopAppShutdownService.registerCleanup(() async {
      _disposed = true;
      _epoch++;
      _refresh?.cancel();
      _runtimeInstallCancelled = true;
      _installer?.cancel();
      await _installPending;
      _initializationCancellation?.cancel();
      await _openingClient?.close();
      await _client?.close();
      await _retiring;
      final opening = _connecting;
      if (opening != null) {
        try {
          await (await opening.timeout(const Duration(seconds: 3))).close();
        } catch (_) {}
      }
    }, name: 'RAG');
    ref.listen(ragSettingsProvider, (previous, next) {
      if (previous?.connectionKey != next.connectionKey) unawaited(_reset());
    });
    ref.onDispose(() {
      unregister();
      _providerDisposed = true;
      _disposed = true;
      _epoch++;
      _refresh?.cancel();
      unawaited(_events?.cancel());
      _initializationCancellation?.cancel();
      unawaited(_openingClient?.close());
      unawaited(_client?.close());
      _installer?.dispose();
    });
    scheduleMicrotask(() {
      if (!_disposed && _enabled) unawaited(refresh());
    });
    return const RagStatus();
  }

  bool get _enabled => ref.read(ragSettingsProvider).enabled;

  Future<void> _reset() async {
    final epoch = ++_epoch;
    _refresh?.cancel();
    _connecting = null;
    _initializationCancellation?.cancel();
    final opening = _openingClient;
    _openingClient = null;
    _refreshToken = null;
    _finishedJobs.clear();
    _plans.clear();
    final old = _client;
    _client = null;
    _configuration = null;
    final events = _events;
    final previousRetirement = _retiring;
    final retirement = _retiring = () async {
      await previousRetirement;
      await events?.cancel();
      await opening?.close();
      await old?.close();
    }();
    await retirement;
    if (_disposed || epoch != _epoch) return;
    state = RagStatus(
      installPhase: state.installPhase,
      installElapsed: state.installElapsed,
      installDetail: state.installDetail,
    );
    if (_enabled) await refresh();
  }

  Future<RagClient> _connect() {
    if (!_enabled) return Future.error(const RagException('disabled'));
    if (_client case final client? when !client.isClosed) {
      return Future.value(client);
    }
    if (_connecting case final pending?) return pending;
    final epoch = _epoch;
    late final Future<RagClient> attempt;
    attempt =
        () async {
          await _retiring;
          if (_disposed || epoch != _epoch) {
            throw const RagException('cancelled');
          }
          if (!_enabled) throw const RagException('disabled');
          return _open();
        }().whenComplete(() {
          if (identical(_connecting, attempt)) _connecting = null;
        });
    return _connecting = attempt;
  }

  Future<RagClient> _open() async {
    final epoch = _epoch;
    final settings = ref.read(ragSettingsProvider);
    final cancellation = _initializationCancellation = RagCancellation();
    state = state.copyWith(
      initializing: true,
      initializationPhase: 'opening',
      initializationProcessed: 0,
      initializationTotal: 0,
    );
    try {
      final root = await ref.read(ragDirectoryProvider)();
      final python =
          settings.python.isNotEmpty && await File(settings.python).exists()
          ? settings.python
          : RagPlatform.host.managedPython(root.path);
      if (!await File(python).exists()) {
        throw const RagException('runtime_missing');
      }
      final embedding =
          (await RagEmbeddingFiles.inspect(root, settings.embedding)).path ??
          settings.embedding;
      if (embedding.isEmpty) throw const RagException('models_missing');
      if (!_disposed && epoch == _epoch) {
        for (final source in RagSource.values) {
          _change(
            source,
            (s) => s.copyWith(phase: 'loading', clearError: true),
          );
        }
      }
      final paths = await ref.read(ragSourcePathsProvider)();
      final snapshot = await _writeBlockSnapshot(root);
      final galleryRoots = await _writeGalleryRoots(root);
      final tagPaths = await ref.read(ragTagSemanticsPathsProvider)();
      final client = await ref.read(ragClientStarterProvider)(
        python: python,
        directory: root,
      );
      if (_disposed || epoch != _epoch || cancellation.isCancelled) {
        await client.close();
        throw const RagException('cancelled');
      }
      _openingClient = client;
      try {
        final result = await client.configure(
          {
            'embedding': embedding,
            'device': settings
                .deviceOn(
                  RagPlatform.host,
                  memoryBytes: readMacPhysicalMemory(),
                )
                .name,
            'directory': p.join(root.path, 'indices'),
            'catalog': paths.catalog,
            'runtime': paths.runtime,
            'wiki': paths.wiki,
            'tag_semantics': tagPaths.base,
            if (await File(tagPaths.supplements).exists())
              'tag_supplements': tagPaths.supplements,
            'translations': await ref.read(ragWikiTranslationsPathProvider)(),
            'blocks': snapshot,
            'gallery_roots': galleryRoots,
            'sources': [for (final source in RagSource.values) source.name],
          },
          cancellation: cancellation,
          timeout: ref.read(ragInitializationTimeoutProvider),
          idleTimeout: ref.read(ragInitializationIdleTimeoutProvider),
          onProgress: (event) {
            if (_disposed || epoch != _epoch || cancellation.isCancelled) {
              return;
            }
            state = state.copyWith(
              initializationPhase: event['phase'] as String? ?? 'opening',
              initializationProcessed:
                  (event['processed'] as num?)?.toInt() ?? 0,
              initializationTotal: (event['total'] as num?)?.toInt() ?? 0,
            );
          },
        );
        if (_disposed || epoch != _epoch) throw const RagException('cancelled');
        if (client.isClosed) throw const RagException('worker_closed');
        unawaited(_events?.cancel());
        _client = client;
        _events = client.events.listen((event) {
          if (_disposed || epoch != _epoch || !identical(_client, client)) {
            return;
          }
          if (event['event'] == 'lost') {
            for (final source in RagSource.values) {
              _change(
                source,
                (s) => s.copyWith(
                  phase: 'error',
                  error: 'worker_closed',
                  busy: false,
                  clearJob: true,
                ),
              );
            }
            state = state.copyWith(runtimeReady: false);
            return;
          }
          if (event['event'] == 'index') {
            final source = RagSource.values.firstWhere(
              (s) => s.name == event['source'],
              orElse: () => RagSource.tags,
            );
            final finished = const {
              'complete',
              'pending',
              'error',
            }.contains(event['phase']);
            if (finished) {
              _finishedJobs.add(event['job_id'] as String);
              if (_finishedJobs.length > 32) {
                _finishedJobs.remove(_finishedJobs.first);
              }
            }
            _applyIndex(event, source);
            _change(
              source,
              (s) => s.copyWith(
                jobId: event['job_id'] as String?,
                phase: finished ? null : event['phase'] as String?,
                busy: const {'building', 'checking'}.contains(event['phase']),
                clearJob: finished,
              ),
            );
          }
        });
        _apply(result);
        _configuration = (client: client, status: result);
        state = state.copyWith(initializing: false);
        _refresh?.cancel();
        _refresh = Timer.periodic(const Duration(seconds: 30), (_) {
          if (!_disposed) unawaited(refresh(autoUpdate: true));
        });
        if (_gpuHolds > 0) {
          state = state.copyWith(suspended: true);
          await client.request('suspend');
        }
        return client;
      } catch (_) {
        await client.close();
        rethrow;
      } finally {
        if (identical(_openingClient, client)) _openingClient = null;
      }
    } finally {
      if (identical(_initializationCancellation, cancellation)) {
        _initializationCancellation = null;
        if (!_disposed && epoch == _epoch) {
          state = state.copyWith(initializing: false);
        }
      }
    }
  }

  void _apply(Map<String, dynamic> result) {
    if (_disposed) return;
    if (result['sources'] case final Map sources) {
      for (final source in RagSource.values) {
        if (sources[source.name] case final Map value) {
          _applyIndex(value.cast<String, dynamic>(), source);
        } else {
          _change(
            source,
            (s) => s.copyWith(phase: 'off', busy: false, clearJob: true),
          );
        }
      }
      final jobs = result['jobs'] as List? ?? const [];
      for (final source in RagSource.values) {
        final job = jobs
            .cast<Map>()
            .where((j) => j['source'] == source.name)
            .firstOrNull;
        _change(
          source,
          (s) =>
              s.copyWith(jobId: job?['id'] as String?, clearJob: job == null),
        );
      }
      state = state.copyWith(
        suspended: result['suspended'] as bool? ?? false,
        runtimeReady: true,
      );
    } else {
      _applyIndex(result, RagSource.tags);
    }
  }

  void _change(RagSource source, RagStatus Function(RagStatus) update) {
    if (_disposed) return;
    if (source == RagSource.tags) {
      state = update(state);
    } else {
      state = state.copyWith(
        sources: {...state.sources, source: update(state.forSource(source))},
      );
    }
  }

  void _applyIndex(Map<String, dynamic> result, RagSource source) {
    final sourceError = result['source_error'] as String?;
    final indexError = sourceError != null
        ? null
        : result['error'] as String? ??
              (result['phase'] == 'error' ? result['code'] as String? : null);
    _change(
      source,
      (s) => s.copyWith(
        indexKnown: true,
        indexed: (result['indexed'] as num?)?.toInt(),
        processed: (result['processed'] as num?)?.toInt(),
        total: (result['total'] as num?)?.toInt(),
        bytes: (result['bytes'] as num?)?.toInt(),
        complete: result['complete'] as bool?,
        partial: result['partial'] as bool?,
        upgradeAvailable: result['upgrade_available'] == true,
        upgradeFailed: result['upgrade_failed'] == true,
        upgradeCleaning: result['upgrade_cleaning'] == true,
        cleanupOnly: result['cleanup_only'] == true,
        indexError: indexError,
        pending: result['sync_pending'] == true,
        channels: {
          if (result['channels'] case final Map channels)
            for (final key in ['visual', 'parameters'])
              if (channels[key] case final Map value)
                key: RagChannelStatus.fromMap(value),
        },
        busy: result['building'] == true || result['checking'] == true,
        details: {
          for (final key in [
            'images',
            'visual_indexed',
            'visual_checked',
            'parameter_chunks',
            'parameters_indexed',
            'parameters_checked',
            'skipped',
            'legacy_bytes',
          ])
            if (result[key] is num) key: (result[key] as num).toInt(),
        },
        phase: indexError != null || sourceError != null
            ? 'error'
            : result['paused'] == true
            ? 'paused'
            : result['building'] == true
            ? 'building'
            : result['checking'] == true
            ? 'checking'
            : result['complete'] == true
            ? 'ready'
            : (result['indexed'] as num? ?? 0) > 0
            ? 'partial'
            : 'empty',
        error: sourceError,
        clearError: sourceError == null,
        clearIndexError: indexError == null,
      ),
    );
    if (result['paused'] == true) {
      _change(source, (s) => s.copyWith(busy: false));
    }
  }

  void _fail(Object error, {RagSource source = RagSource.tags}) {
    if (_disposed) return;
    _change(
      source,
      (s) => s.copyWith(
        phase: s.busy ? s.phase : 'error',
        error: error is RagException ? error.code : 'rag_runtime_error',
      ),
    );
  }

  Future<void> refresh({bool autoUpdate = false}) async {
    if (!_enabled ||
        _disposed ||
        _refreshToken != null ||
        ref.read(ragMaintenanceProvider).busy ||
        state.installPhase != null) {
      return;
    }
    final refreshToken = _refreshToken = Object();
    final epoch = _epoch;
    try {
      final previousClient = _client;
      final c = await _connect();
      if (_disposed || epoch != _epoch) return;
      // A refresh waiting for a new connection already received authoritative
      // status and snapshots from configure. Existing connections still refresh
      // normally; never replay an old configure result over live index events.
      final configured =
          !identical(previousClient, c) && identical(_configuration?.client, c)
          ? _configuration?.status
          : null;
      final Map<String, dynamic> status;
      if (configured != null) {
        status = configured;
      } else {
        if (ref.read(ragSettingsProvider).enabled) {
          final root = await ref.read(ragDirectoryProvider)();
          await _writeBlockSnapshot(root);
          await _writeGalleryRoots(root);
        }
        status = await c.request(
          'status',
          const {},
          null,
          ref.read(ragStatusTimeoutProvider),
        );
        if (_disposed || epoch != _epoch) return;
        _apply(status);
      }
      if (autoUpdate) await _syncNext(status, epoch);
    } catch (error) {
      // The worker serializes inference and status. A heartbeat queued behind
      // an active search timing out does not invalidate that search's results.
      if (error is RagException &&
          error.code == 'timeout' &&
          (state.anyBusy ||
              RagSource.values.any((s) => state.forSource(s).searching > 0))) {
        return;
      }
      if (epoch == _epoch) {
        for (final source in RagSource.values) {
          if (ref.read(ragSettingsProvider).enabled) {
            _fail(error, source: source);
          }
        }
      }
    } finally {
      if (identical(_refreshToken, refreshToken)) _refreshToken = null;
    }
  }

  // At most one automatic job per heartbeat. Rotate after every attempt
  // so a busy gallery or a changing catalog cannot starve other sources.
  Future<void> _syncNext(Map<String, dynamic> status, int epoch) async {
    _plans.removeWhere((_, plan) => plan.expires.isBefore(DateTime.now()));
    if (_plans.isNotEmpty ||
        state.anyBusy ||
        state.suspended ||
        _gpuHolds > 0 ||
        ref.read(ragMaintenanceProvider).busy ||
        !_enabled) {
      return;
    }
    final sources = status['sources'] as Map? ?? {'tags': status};
    const order = RagSource.values;
    for (var offset = 0; offset < order.length; offset++) {
      final source = order[(_nextSource + offset) % order.length];
      final item = sources[source.name] as Map?;
      if (item == null ||
          item['auto_update_allowed'] != true ||
          item['paused'] == true ||
          state.forSource(source).jobId != null ||
          (item['complete'] == true && item['upgrade_pending'] != true)) {
        continue;
      }
      _nextSource = (source.index + 1) % order.length;
      try {
        await _maintain(() async {
          final plan = await _preview(source, automatic: true);
          final id = plan['plan_id'] as String;
          try {
            if (_disposed ||
                epoch != _epoch ||
                !_enabled ||
                _gpuHolds > 0 ||
                state.suspended ||
                state.anyBusy) {
              return;
            }
            await _start(id, rebuild: false, source: source, automatic: true);
          } finally {
            _plans.remove(id);
          }
        });
      } catch (error) {
        if (_disposed || epoch != _epoch) return;
        if (error is RagException &&
            const {
              'cancelled',
              'index_busy',
              'invalid_plan',
              'source_changed',
            }.contains(error.code)) {
          return;
        }
        _fail(error, source: source);
      }
      return;
    }
  }

  Future<Map<String, dynamic>> preview({
    RagSource source = RagSource.tags,
    bool verify = true,
  }) => _maintain(() => _preview(source, verify: verify));

  void discardPlan(String id) => _plans.remove(id);

  Future<Map<String, dynamic>> _preview(
    RagSource source, {
    bool verify = false,
    bool automatic = false,
  }) async {
    final epoch = _epoch;
    final c = await _connect();
    if (source == RagSource.blocks) {
      await _writeBlockSnapshot(await ref.read(ragDirectoryProvider)());
    }
    if (source == RagSource.gallery) {
      await _writeGalleryRoots(await ref.read(ragDirectoryProvider)());
    }
    final plan = await c.request('preview', {
      'source': source.name,
      if (source == RagSource.gallery) 'verify': verify,
      if (automatic) 'automatic': true,
    });
    if (_disposed || epoch != _epoch) throw const RagException('cancelled');
    _plans.removeWhere((_, value) => value.source == source);
    _plans[plan['plan_id'] as String] = (
      source: source,
      epoch: epoch,
      expires: DateTime.now().add(const Duration(minutes: 29)),
    );
    return plan;
  }

  Future<void> start(
    String planId, {
    bool rebuild = false,
    RagSource source = RagSource.tags,
  }) => _maintain(() => _start(planId, rebuild: rebuild, source: source));

  Future<void> _start(
    String planId, {
    required bool rebuild,
    required RagSource source,
    bool automatic = false,
  }) async {
    final epoch = _epoch;
    final plan = _plans[planId];
    if (plan == null ||
        plan.source != source ||
        plan.epoch != epoch ||
        plan.expires.isBefore(DateTime.now())) {
      throw const RagException('invalid_plan');
    }
    try {
      final c = await _connect();
      if (_disposed ||
          epoch != _epoch ||
          !ref.read(ragSettingsProvider).enabled) {
        throw const RagException('cancelled');
      }
      _plans.remove(planId);
      final result = await c.request('start', {
        'plan_id': planId,
        'source': source.name,
        'rebuild': rebuild,
        if (automatic) 'automatic': true,
      });
      if (!_disposed &&
          epoch == _epoch &&
          !_finishedJobs.contains(result['job_id']) &&
          state.forSource(source).jobId != result['job_id']) {
        _change(
          source,
          (s) => s.copyWith(
            jobId: result['job_id'] as String,
            phase: 'checking',
            processed: 0,
            busy: true,
            pending: false,
            clearIndexError: true,
            clearError: true,
          ),
        );
        notifyUpdateTaskBusyChanged();
      }
    } catch (error) {
      if (epoch == _epoch &&
          !automatic &&
          !(error is RagException && error.code == 'source_changed')) {
        _fail(error, source: source);
      }
      rethrow;
    }
  }

  Future<void> pause({RagSource source = RagSource.tags}) async {
    final epoch = _epoch;
    final id = state.forSource(source).jobId;
    if (id == null) return;
    await (await _connect()).request('pause', {
      'job_id': id,
      'source': source.name,
    });
    if (!_disposed && epoch == _epoch) {
      _change(source, (s) => s.copyWith(phase: 'paused', busy: false));
    }
  }

  Future<void> resume({RagSource source = RagSource.tags}) =>
      _maintain(() => _resume(source));

  Future<void> _resume(RagSource source) async {
    final epoch = _epoch;
    final id = state.forSource(source).jobId;
    if (id != null) {
      final client = await _connect();
      if (_disposed ||
          epoch != _epoch ||
          !ref.read(ragSettingsProvider).enabled) {
        throw const RagException('cancelled');
      }
      try {
        await client.request('resume', {'job_id': id, 'source': source.name});
        if (!_disposed && epoch == _epoch && !_finishedJobs.contains(id)) {
          _change(source, (s) => s.copyWith(phase: 'checking', busy: true));
          notifyUpdateTaskBusyChanged();
        }
        return;
      } on RagException catch (error) {
        if (error.code != 'job_missing') rethrow;
      }
    }
    if (_disposed || epoch != _epoch) throw const RagException('cancelled');
    final plan = await _preview(source);
    await _start(plan['plan_id'] as String, rebuild: false, source: source);
  }

  Future<void> clear({RagSource source = RagSource.tags}) =>
      _maintain(() => _clear(source));

  Future<void> _clear(RagSource source) async {
    final epoch = _epoch;
    final c = await _connect();
    if (_disposed ||
        epoch != _epoch ||
        !ref.read(ragSettingsProvider).enabled) {
      throw const RagException('cancelled');
    }
    final result = await c.request('clear', {'source': source.name});
    if (_disposed || epoch != _epoch) return;
    _applyIndex(result, source);
    _change(source, (s) => s.copyWith(clearJob: true));
    _plans.removeWhere((_, plan) => plan.source == source);
  }

  Future<void> suspendForGpu() async {
    _gpuHolds++;
    final c = _client;
    if (c == null) return;
    try {
      await c.request('suspend', {}, null, const Duration(seconds: 15));
    } catch (_) {
      await c.close();
      _client = null;
    }
    if (!_disposed) state = state.copyWith(suspended: true);
  }

  Future<void> releaseGpu() async {
    if (_gpuHolds > 0) _gpuHolds--;
    if (_gpuHolds != 0) return;
    final c = _client;
    if (c != null && !c.isClosed) await c.request('release');
    if (!_disposed) state = state.copyWith(suspended: false);
  }

  Future<String> _writeBlockSnapshot(Directory root) async {
    final epoch = _epoch;
    final library = await ref.read(promptBlockLibraryNotifierProvider.future);
    return _writeSourceSnapshot(
      File(p.join(root.path, 'sources', 'blocks.json')),
      library.blocks,
      epoch,
      sameRagBlocks,
      encodeRagBlocks,
    );
  }

  Future<String> _writeSourceSnapshot<T extends Object>(
    File file,
    T value,
    int epoch,
    bool Function(T, T) equals,
    String Function(T) encode,
  ) async {
    final write = _snapshotWrites.catchError((Object _) {}).then((_) async {
      if (_disposed || epoch != _epoch) throw const RagException('cancelled');
      final previous = _snapshots[file.path];
      var stat = await file.stat();
      final exists = stat.type == FileSystemEntityType.file;
      if (exists &&
          previous != null &&
          previous.size == stat.size &&
          previous.modified == stat.modified &&
          previous.value is T &&
          equals(previous.value as T, value)) {
        return;
      }

      final content = encode(value);
      if (!exists || await file.readAsString() != content) {
        await file.parent.create(recursive: true);
        final temporary = File('${file.path}.tmp');
        await temporary.writeAsString(content, flush: true);
        if (_disposed || epoch != _epoch) throw const RagException('cancelled');
        await temporary.rename(file.path);
        stat = await file.stat();
      }
      _snapshots[file.path] = (
        value: value,
        modified: stat.modified,
        size: stat.size,
      );
    });
    _snapshotWrites = write;
    await write;
    return file.path;
  }

  /// Rank only the caller's branch. Never build an index or install models.
  Future<List<int>> storyRecall(
    String query,
    List<String> texts,
    Future<void> cancelled,
  ) async {
    if (texts.isEmpty ||
        query.trim().isEmpty ||
        _disposed ||
        isGpuBusy ||
        !ref.read(ragSettingsProvider).enabled) {
      return [];
    }
    final epoch = _epoch;
    final cancellation = RagCancellation();
    unawaited(cancelled.then((_) => cancellation.cancel()));
    try {
      final client = await _connect();
      if (_disposed ||
          isGpuBusy ||
          epoch != _epoch ||
          cancellation.isCancelled) {
        return [];
      }
      final result = await client.request('rp_recall', {
        'query': query,
        'texts': texts,
      }, cancellation);
      if (_disposed || epoch != _epoch) return [];
      return (result['matches'] as List? ?? [])
          .whereType<int>()
          .where((i) => i >= 0 && i < texts.length)
          .toList();
    } on RagException {
      return [];
    }
  }

  Future<List<RagSearchHit>> searchText(
    RagTextQuery query, {
    required RagCancellation cancellation,
    bool throwOnError = false,
  }) async {
    if ((query.source != RagSource.wiki && query.source != RagSource.blocks) ||
        query.query.trim().isEmpty ||
        !ref.read(ragSettingsProvider).enabled ||
        _gpuHolds > 0) {
      return const [];
    }
    final epoch = _epoch;
    var counted = false;
    try {
      final c = await _connect();
      if (query.source == RagSource.blocks) {
        await _writeBlockSnapshot(await ref.read(ragDirectoryProvider)());
      }
      if (cancellation.isCancelled || _disposed || epoch != _epoch) {
        return const [];
      }
      counted = true;
      _change(query.source, (s) => s.copyWith(searching: s.searching + 1));
      final result = await c.request('text_search', {
        'source': query.source.name,
        'query': query.query,
        if (query.allowed != null) 'allowed': query.allowed,
        if (query.categories != null) 'categories': query.categories,
        'limit': 80,
      }, cancellation);
      if (result['fallback'] == 'resource_busy') {
        throw const RagException('resource_busy');
      }
      if (_disposed || epoch != _epoch || cancellation.isCancelled) {
        return const [];
      }
      _recordSearchSuccess(query.source);
      return [
        for (final item in result['items'] as List? ?? const [])
          RagSearchHit.fromJson((item as Map).cast<String, dynamic>()),
      ];
    } catch (error) {
      if (error is RagException && error.code == 'resource_busy') rethrow;
      if (epoch == _epoch &&
          !(error is RagException && error.code == 'cancelled')) {
        _fail(error, source: query.source);
        if (throwOnError) {
          throw error is RagException
              ? error
              : const RagException('rag_runtime_error');
        }
      }
      return const [];
    } finally {
      if (counted && !_disposed && epoch == _epoch) {
        _change(
          query.source,
          (s) => s.copyWith(searching: (s.searching - 1).clamp(0, 100)),
        );
      }
    }
  }

  Future<String> _writeGalleryRoots(Directory root) async {
    final epoch = _epoch;
    final roots = (await ref.read(ragGalleryRootsProvider)()).toSet().toList()
      ..sort();
    return _writeSourceSnapshot(
      File(p.join(root.path, 'sources', 'gallery-roots.json')),
      roots,
      epoch,
      listEquals,
      (value) => jsonEncode({'version': 1, 'roots': value}),
    );
  }

  int _scopeId = 0;
  Future<List<RagGalleryHit>> searchGallery({
    required String query,
    required List<String> allowed,
    required RagCancellation cancellation,
    String image = '',
    RagGalleryMode mode = RagGalleryMode.mixed,
  }) async {
    if (_gpuHolds > 0) throw const RagException('resource_busy');
    if (!ref.read(ragSettingsProvider).enabled ||
        (query.trim().isEmpty && image.isEmpty) ||
        allowed.isEmpty) {
      return const [];
    }
    final epoch = _epoch;
    var counted = false;
    File? scope;
    try {
      final client = await _connect();
      final root = await ref.read(ragDirectoryProvider)();
      await _writeGalleryRoots(root);
      if (_disposed || epoch != _epoch || cancellation.isCancelled) {
        return const [];
      }
      scope = File(
        p.join(
          root.path,
          'search-scopes',
          '$pid-${DateTime.now().microsecondsSinceEpoch}-${_scopeId++}.json',
        ),
      );
      await scope.parent.create(recursive: true);
      await scope.writeAsString(jsonEncode(allowed), flush: true);
      if (_disposed || epoch != _epoch || cancellation.isCancelled) {
        return const [];
      }
      counted = true;
      _change(RagSource.gallery, (s) => s.copyWith(searching: s.searching + 1));
      final result = await client.request(
        'gallery_search',
        {
          'source': 'gallery',
          'query': query,
          'scope': scope.path,
          'image': image,
          'mode': mode.name,
          'limit': 60,
        },
        cancellation,
        const Duration(minutes: 3),
      );
      if (result['fallback'] != null) {
        throw const RagException('resource_busy');
      }
      if (_disposed || epoch != _epoch || cancellation.isCancelled) {
        return const [];
      }
      _recordSearchSuccess(RagSource.gallery);
      return [
        for (final value in result['items'] as List? ?? const [])
          RagGalleryHit.fromJson((value as Map).cast<String, dynamic>()),
      ];
    } catch (error) {
      if (epoch == _epoch &&
          !(error is RagException &&
              const {'cancelled', 'resource_busy'}.contains(error.code))) {
        _fail(error, source: RagSource.gallery);
      }
      rethrow;
    } finally {
      if (counted && !_disposed && epoch == _epoch) {
        _change(
          RagSource.gallery,
          (s) => s.copyWith(searching: (s.searching - 1).clamp(0, 100)),
        );
      }
      if (scope != null) {
        try {
          await scope.delete();
        } catch (_) {}
      }
    }
  }

  Future<List<CompletionCandidate>> searchTags({
    required String query,
    required Set<String> existing,
    required RagCancellation cancellation,
    int limit = 40,
    RagTagSearchOptions tagOptions = const RagTagSearchOptions(),
    bool throwOnError = false,
  }) async {
    if (!ref.read(ragSettingsProvider).enabled || _gpuHolds > 0) {
      return const [];
    }
    final epoch = _epoch;
    var counted = false;
    try {
      final c = await _connect();
      if (cancellation.isCancelled) return const [];
      if (!_disposed) {
        counted = true;
        state = state.copyWith(searching: state.searching + 1);
      }
      final result = await c.request('search', {
        'query': query,
        'existing': existing.toList(),
        'limit': limit,
        ...tagOptions.toJson(limit: limit),
      }, cancellation);
      if (result['fallback'] == 'resource_busy') {
        throw const RagException('resource_busy');
      }
      if (_disposed || epoch != _epoch || cancellation.isCancelled) {
        return const [];
      }
      _recordSearchSuccess(
        RagSource.tags,
        degraded: List<String>.unmodifiable(
          (result['degraded'] as List? ?? const []).cast<String>(),
        ),
      );
      return [
        for (final raw in result['items'] as List? ?? const [])
          CompletionCandidate(
            canonicalTag: raw['name'] as String,
            category:
                TagCategory.fromCatalog(raw['category'] as int) ??
                TagCategory.general,
            postCount: (raw['post_count'] as num).toInt(),
            aliases: List<String>.from(raw['aliases'] as List),
            translation: (raw['core_zh'] as String?)?.isEmpty == false
                ? raw['core_zh'] as String
                : null,
            score: (raw['score'] as num?)?.toDouble() ?? 0,
            retrievalOrigins: List<String>.unmodifiable(
              (raw['origins'] as List? ?? const []).cast<String>(),
            ),
            matchKind: CompletionMatchKind.related,
            sources: const {CompletionSourceKind.base},
          ),
      ];
    } catch (error) {
      if (error is RagException && error.code == 'resource_busy') rethrow;
      if (epoch == _epoch &&
          !(error is RagException && error.code == 'cancelled')) {
        _fail(error);
        if (throwOnError) {
          throw error is RagException
              ? error
              : const RagException('rag_runtime_error');
        }
      }
      return const [];
    } finally {
      if (counted && !_disposed && epoch == _epoch) {
        state = state.copyWith(searching: (state.searching - 1).clamp(0, 100));
      }
    }
  }

  void _recordSearchSuccess(RagSource source, {List<String>? degraded}) {
    _change(
      source,
      (s) => s.copyWith(
        clearError: true,
        phase: s.busy
            ? s.phase
            : s.indexError != null
            ? 'error'
            : s.error != null && !s.busy
            ? (s.complete ? 'ready' : 'partial')
            : null,
        degraded: degraded,
      ),
    );
  }

  bool get _shutdownOrDisposed =>
      _disposed || DesktopAppShutdownService.isShuttingDown;

  bool get _installAborted => _runtimeInstallCancelled || _shutdownOrDisposed;

  Future<bool> installRuntime({required bool cuda}) async {
    if (_shutdownOrDisposed ||
        _installer != null ||
        state.installPhase != null) {
      return false;
    }
    _runtimeInstallCancelled = false;
    final work = _installRuntime(cuda: cuda);
    _installPending = work;
    try {
      return await work;
    } finally {
      if (identical(_installPending, work)) _installPending = null;
    }
  }

  Future<bool> _installRuntime({required bool cuda}) async {
    final release = ref
        .read(ragMaintenanceProvider)
        .claim(indexBusy: state.anyBusy);
    final selectedPython = ref.read(ragSettingsProvider).python;
    state = state.copyWith(
      installPhase: 'existing',
      installElapsed: 0,
      installDetail: '',
      clearError: true,
    );
    notifyUpdateTaskBusyChanged();
    RagRuntimeInstaller? installer;
    try {
      await _reset();
      if (_installAborted) return false;
      final root = await ref.read(ragDirectoryProvider)();
      if (_installAborted) return false;
      installer = _installer = ref.read(ragRuntimeInstallerFactoryProvider)(
        root,
      );
      final python = await installer.install(
        cuda: cuda,
        preferredPython: selectedPython,
        onProgress: (seconds, detail) {
          if (!_disposed) {
            state = state.copyWith(
              installElapsed: seconds,
              installDetail: detail,
            );
          }
        },
        onPhase: (phase) {
          if (!_disposed) {
            state = state.copyWith(installPhase: phase, clearError: true);
          }
        },
      );
      if (_installAborted) return false;
      final latest = ref.read(ragSettingsProvider);
      if (latest.python == selectedPython) {
        await ref
            .read(ragSettingsProvider.notifier)
            .update(latest.copyWith(python: python));
      }
      return true;
    } catch (error) {
      if (!_runtimeInstallCancelled &&
          !DesktopAppShutdownService.isShuttingDown &&
          !(error is RagException && error.code == 'cancelled')) {
        if (!_disposed) {
          state = state.copyWith(installDetail: installer?.diagnostic ?? '');
        }
        _fail(error);
      }
      return false;
    } finally {
      installer?.dispose();
      _installer = null;
      release();
      if (!_providerDisposed) {
        state = state.copyWith(clearInstall: true);
      }
      if (!_disposed && !DesktopAppShutdownService.isShuttingDown) {
        ref.invalidate(ragRuntimeInfoProvider);
        if (_enabled) unawaited(refresh());
      }
    }
  }

  void cancelInstall() {
    _runtimeInstallCancelled = true;
    _installer?.cancel();
  }
}

final ragTextSearchProvider = FutureProvider.autoDispose
    .family<List<RagSearchHit>, RagTextQuery>((ref, query) async {
      final settings = ref.watch(ragSettingsProvider);
      if (!settings.enabled || query.query.trim().isEmpty) {
        return const [];
      }
      ref.watch(
        ragControllerProvider.select(
          (s) => (
            s.forSource(query.source).indexed,
            s.forSource(query.source).complete,
            s.suspended,
          ),
        ),
      );
      if (query.source == RagSource.blocks) {
        ref.watch(
          promptBlockLibraryNotifierProvider.select(
            (s) => s.valueOrNull == null
                ? null
                : encodeRagBlocks(s.requireValue.blocks),
          ),
        );
      }
      final cancellation = RagCancellation();
      ref.onDispose(cancellation.cancel);
      await Future<void>.delayed(const Duration(milliseconds: 180));
      if (cancellation.isCancelled) return const [];
      return ref
          .read(ragControllerProvider.notifier)
          .searchText(query, cancellation: cancellation);
    });
