import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/rag/rag_client.dart';
import '../../../core/rag/rag_maintenance.dart';
import '../../../core/rag/rag_settings.dart';
import '../../../core/rag/rag_runtime_probe.dart';
import '../../providers/rag_model_download_provider.dart';
import '../../providers/rag_provider.dart';
import '../../ui/settings/settings_contract.dart';

RagSource settingsRagSource(SettingsRagSourceKind kind) =>
    RagSource.values.byName(kind.name);

final settingsRagWeightsProvider = FutureProvider<bool>((ref) async {
  final files = await ref.watch(ragEmbeddingFilesProvider.future);
  return files.path != null;
});

SettingsRagData settingsRagData(
  RagSettings settings,
  RagStatus status,
  AsyncValue<RagRuntimeInfo> runtime,
  RagModelDownloadState download,
  SettingsRagSessionState session,
  bool? weights, {
  int? indexBytes,
  bool downloadPartial = false,
  SettingsRagSourceKind? preparing,
}) {
  final environment = runtime.valueOrNull;
  final ready = !runtime.isLoading && environment?.ready == true;
  final python = environment?.python ?? settings.python;
  final sessionError =
      status.operationError != null &&
          (!status.runtimeReady ||
              RagSource.values.every(
                (s) =>
                    status.forSource(s).operationError == status.operationError,
              ))
      ? status.operationError
      : null;
  SettingsRagStep model(String name, String path, bool? available) =>
      SettingsRagStep(
        value: name,
        detail: path,
        tone: available == null
            ? SettingsTone.idle
            : available
            ? SettingsTone.ok
            : SettingsTone.warn,
      );
  return SettingsRagData(
    indexBusy: status.anyBusy,
    suspended: status.suspended,
    initializing:
        settings.enabled &&
        (status.initializing ||
            RagSource.values.any(
              (source) =>
                  !status.forSource(source).hasIndexStatus &&
                  status.forSource(source).error == null,
            )),
    initializationPhase: status.initializationPhase,
    initializationProcessed: status.initializationProcessed,
    initializationTotal: status.initializationTotal,
    runtime: SettingsRagStep(
      value: python,
      tone: ready ? SettingsTone.ok : SettingsTone.idle,
    ),
    embedder: model('EmbeddingGemma 2', '', weights),
    device: SettingsRagStep(
      value: settings.device.name,
      tone: status.suspended ? SettingsTone.warn : SettingsTone.idle,
    ),
    sources: [
      for (final kind in SettingsRagSourceKind.values)
        () {
          final source = settingsRagSource(kind);
          final item = status.forSource(source);
          final gallery = source == RagSource.gallery;
          return SettingsRagSource(
            kind: kind,
            state: !settings.enabled
                ? SettingsRagState.off
                : status.initializing ||
                      (!item.hasIndexStatus && item.error == null)
                ? SettingsRagState.loading
                : item.busy
                ? SettingsRagState.building
                : item.phase == 'paused'
                ? SettingsRagState.paused
                : item.error != null
                ? SettingsRagState.error
                : item.indexed > 0 || item.complete || item.pending
                ? SettingsRagState.ready
                : SettingsRagState.empty,
            known: item.hasIndexStatus,
            searchable: settings.enabled && item.available,
            // A verification cursor counts inspected rows, not stored vectors.
            done: gallery ? item.details['visual_indexed'] ?? 0 : item.indexed,
            total: gallery ? item.details['images'] ?? 0 : item.total,
            secondary: gallery ? item.details['parameters_indexed'] ?? 0 : null,
            secondaryTotal: gallery ? item.details['parameter_chunks'] : null,
            visualComplete: item.channels['visual']?.complete ?? false,
            parametersComplete: item.channels['parameters']?.complete ?? false,
            visualError: item.channels['visual']?.error,
            parametersError: item.channels['parameters']?.error,
            indexFailure: item.indexError != null,
            operationFailure: item.operationError != null,
            syncPending:
                item.pending &&
                !item.busy &&
                settings.enabled &&
                item.phase != 'paused',
            partial: item.partial || item.indexError != null,
            skipped: item.details['skipped'] ?? 0,
            error: settings.enabled && item.error != sessionError
                ? item.error
                : null,
            upgradeAvailable: item.upgradeAvailable,
            upgradeFailed: item.upgradeFailed,
            upgradeCleaning: item.upgradeCleaning,
            cleanupOnly: item.cleanupOnly,
          );
        }(),
    ],
    indexBytes:
        indexBytes == 0 &&
            RagSource.values.any((s) => status.forSource(s).indexed > 0)
        ? null
        : indexBytes,
    preparing: preparing,
    checking: runtime.isLoading,
    runtimeReady: ready,
    runtimeCuda: environment?.cuda == true,
    runtimePython: python,
    runtimeIssue: runtime.hasError
        ? SettingsRagRuntimeIssue.importFailed
        : environment?.issue == null
        ? null
        : SettingsRagRuntimeIssue.values.byName(environment!.issue!.name),
    runtimePackages: environment?.packages ?? const [],
    pythonPending:
        settings.python.isNotEmpty &&
        environment != null &&
        !p.equals(
          p.normalize(settings.python),
          p.normalize(environment.python),
        ),
    install: status.installPhase == null
        ? null
        : SettingsRagInstall(
            phase:
                SettingsRagInstallPhase.values
                    .where((phase) => phase.name == status.installPhase)
                    .firstOrNull ??
                SettingsRagInstallPhase.packages,
            elapsed: Duration(seconds: status.installElapsed),
            detail: status.installDetail,
          ),
    download: !download.active
        ? null
        : SettingsRagDownload(
            received: download.progress?.received ?? 0,
            total: download.progress?.total ?? 0,
            verifying: download.progress?.checking ?? false,
            bytesPerSecond: download.progress?.bytesPerSecond ?? 0,
          ),
    setupPreparing: download.preparing,
    downloadPartial: downloadPartial,
    setupError: download.error,
    setupErrorDetail: download.errorDetail,
    plan: session.plan,
    error: download.error ?? sessionError,
  );
}

final settingsRagSessionProvider =
    NotifierProvider<SettingsRagSession, SettingsRagSessionState>(
      SettingsRagSession.new,
    );

class SettingsRagSessionState {
  const SettingsRagSessionState({this.plan, this.planId});
  final SettingsRagPlan? plan;
  final String? planId;
}

class SettingsRagSession extends Notifier<SettingsRagSessionState> {
  int _revision = 0;
  bool _disposed = false;
  @override
  SettingsRagSessionState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _revision++;
    });
    ref.listen(ragSettingsProvider, (previous, next) {
      if (previous?.connectionKey != next.connectionKey) cancelPlan();
    });
    return const SettingsRagSessionState();
  }

  void cancelPlan() {
    final id = state.planId;
    if (id != null) ref.read(ragControllerProvider.notifier).discardPlan(id);
    _revision++;
    state = const SettingsRagSessionState();
  }

  Future<void> preview(
    SettingsRagSourceKind kind, {
    bool rebuild = false,
  }) async {
    if (ref.read(ragMaintenanceProvider).busy ||
        ref.read(ragControllerProvider).anyBusy) {
      throw const RagException('index_busy');
    }
    cancelPlan();
    final revision = ++_revision;
    final controller = ref.read(ragControllerProvider.notifier);
    state = SettingsRagSessionState(
      plan: SettingsRagPlan(kind: kind, rebuild: rebuild, loading: true),
    );
    try {
      final plan = await controller.preview(source: settingsRagSource(kind));
      final roots = kind == SettingsRagSourceKind.gallery
          ? await ref.read(ragGalleryRootsProvider)()
          : const <String>[];
      if (_disposed || revision != _revision) {
        controller.discardPlan(plan['plan_id'] as String);
        return;
      }
      int count(String key) => (plan[key] as num?)?.toInt() ?? 0;
      state = SettingsRagSessionState(
        planId: plan['plan_id'] as String,
        plan: SettingsRagPlan(
          kind: kind,
          rebuild: rebuild,
          total: kind == SettingsRagSourceKind.gallery
              ? count('parameter_chunks')
              : kind == SettingsRagSourceKind.tags
              ? count('tags')
              : count('total'),
          documents: count('documents'),
          images: count('images'),
          roots: roots,
          upgrade: plan['upgrade_available'] == true,
          cleanupOnly: !rebuild && plan['cleanup_only'] == true,
          legacyBytes: count('legacy_bytes'),
        ),
      );
    } catch (_) {
      if (!_disposed && revision == _revision) cancelPlan();
      rethrow;
    }
  }

  Future<void> start() async {
    final selected = state;
    if (selected.plan == null ||
        selected.plan!.loading ||
        selected.planId == null) {
      throw const RagException('invalid_plan');
    }
    // Consume the view confirmation without discarding its backend token.
    _revision++;
    state = const SettingsRagSessionState();
    await ref
        .read(ragControllerProvider.notifier)
        .start(
          selected.planId!,
          rebuild: selected.plan!.rebuild,
          source: settingsRagSource(selected.plan!.kind),
        );
  }
}
