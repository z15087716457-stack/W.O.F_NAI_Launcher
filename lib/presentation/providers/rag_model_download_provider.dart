import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'dart:io';
import '../../core/rag/rag_client.dart';
import '../../core/rag/rag_model_download.dart';
import '../../core/rag/rag_maintenance.dart';
import '../../core/rag/rag_platform.dart';
import '../../core/rag/rag_settings.dart';
import '../../core/services/desktop_app_shutdown_service.dart';
import '../../data/providers/proxy_settings_provider.dart';
import 'rag_provider.dart';
import 'update_task_busy_provider.dart';

class RagModelDownloadState {
  const RagModelDownloadState({
    this.kind,
    this.progress,
    this.error,
    this.preparing = false,
    this.errorDetail = '',
  });
  final String? kind, error;
  final RagModelDownloadProgress? progress;
  final bool preparing;
  final String errorDetail;
  bool get active => kind != null;
}

final ragEmbeddingFilesProvider = FutureProvider.autoDispose<RagEmbeddingFiles>(
  (ref) async {
    final configured = ref.watch(
      ragSettingsProvider.select((s) => s.embedding),
    );
    final root = await ref.read(ragDirectoryProvider)();
    return RagEmbeddingFiles.inspect(root, configured);
  },
);

final ragModelDownloaderFactoryProvider =
    Provider<RagModelDownloader Function(Directory)>(
      (ref) =>
          (root) => RagModelDownloader(
            root,
            proxyAddress: ref
                .read(proxySettingsNotifierProvider)
                .effectiveProxyAddress,
          ),
    );
final ragModelDownloadProvider =
    NotifierProvider<RagModelDownloads, RagModelDownloadState>(
      RagModelDownloads.new,
    );

class RagModelDownloads extends Notifier<RagModelDownloadState> {
  RagModelDownloader? _job;
  Future<void>? _pending;
  bool _disposed = false;
  bool _cancelRequested = false;
  @override
  RagModelDownloadState build() {
    _disposed = false;
    _cancelRequested = false;
    final unregister = DesktopAppShutdownService.registerCleanup(() async {
      _cancelRequested = true;
      _job?.cancel();
      await _pending;
    }, name: 'RAG download');
    ref.onDispose(() {
      _disposed = true;
      unregister();
      _job?.dispose();
    });
    return const RagModelDownloadState();
  }

  bool get _shutdownOrDisposed =>
      _disposed || DesktopAppShutdownService.isShuttingDown;

  bool get _aborted => _cancelRequested || _shutdownOrDisposed;

  Future<void> prepare({required Future<bool> Function() chooseCuda}) async {
    if (_shutdownOrDisposed || state.active || state.preparing) return;
    _cancelRequested = false;
    final work = _prepare(chooseCuda: chooseCuda);
    _pending = work;
    try {
      await work;
    } finally {
      if (identical(_pending, work)) _pending = null;
    }
  }

  Future<void> _prepare({required Future<bool> Function() chooseCuda}) async {
    final controller = ref.read(ragControllerProvider.notifier);
    state = const RagModelDownloadState(preparing: true);
    notifyUpdateTaskBusyChanged();
    final runtimeWatch = ref.listen(ragRuntimeInfoProvider, (_, _) {});
    try {
      final runtime = await ref.read(ragRuntimeInfoProvider.future);
      if (_aborted) return;
      final cudaRequired =
          RagPlatform.host.supportsCuda &&
          ref.read(ragSettingsProvider).device == RagDevice.cuda;
      if (!runtime.ready || (cudaRequired && !runtime.cuda)) {
        final cuda = cudaRequired || await chooseCuda();
        if (_aborted) return;
        if (!await controller.installRuntime(cuda: cuda)) {
          if (!_aborted) {
            final failed = ref.read(ragControllerProvider);
            state = RagModelDownloadState(
              error: failed.error ?? 'runtime_install_failed',
              errorDetail: failed.installDetail,
            );
          }
          return;
        }
      }
      if (_aborted) return;
      final model = await ref.read(ragEmbeddingFilesProvider.future);
      if (!_aborted && model.path == null) {
        await _download('embedding');
      }
    } on RagException catch (error) {
      if (!_disposed &&
          !_cancelRequested &&
          !DesktopAppShutdownService.isShuttingDown) {
        state = RagModelDownloadState(error: error.code);
      }
    } finally {
      runtimeWatch.close();
      if (!_disposed && state.preparing) state = const RagModelDownloadState();
    }
  }

  Future<void> download(String kind) async {
    if (_shutdownOrDisposed || state.active || state.preparing) return;
    _cancelRequested = false;
    final work = _download(kind);
    _pending = work;
    try {
      await work;
    } finally {
      if (identical(_pending, work)) _pending = null;
    }
  }

  Future<void> _download(String kind) async {
    if (kind != 'embedding') {
      throw const RagException('invalid_model');
    }
    final status = ref.read(ragControllerProvider);
    final release = ref
        .read(ragMaintenanceProvider)
        .claim(indexBusy: status.anyBusy || status.installPhase != null);
    final selected = ref.read(ragSettingsProvider);
    final previousPath = selected.embedding;
    state = RagModelDownloadState(kind: kind);
    notifyUpdateTaskBusyChanged();
    try {
      final root = await ref.read(ragDirectoryProvider)();
      if (_disposed) return;
      if (_cancelRequested || DesktopAppShutdownService.isShuttingDown) {
        state = const RagModelDownloadState();
        return;
      }
      final job = _job = ref.read(ragModelDownloaderFactoryProvider)(root);
      final interval = Stopwatch()..start();
      final path = await job.install(kind, (progress) {
        if (_aborted) return;
        final last = state.progress;
        if (last != null &&
            progress.checking == last.checking &&
            progress.received != progress.total &&
            interval.elapsedMilliseconds < 200) {
          return;
        }
        interval.reset();
        state = RagModelDownloadState(kind: kind, progress: progress);
      });
      if (!_aborted) {
        final latest = ref.read(ragSettingsProvider);
        final currentPath = latest.embedding;
        if (currentPath == previousPath) {
          await ref
              .read(ragSettingsProvider.notifier)
              .update(latest.copyWith(embedding: path));
        }
      }
      if (!_disposed) state = const RagModelDownloadState();
    } catch (error) {
      if (!_disposed) {
        state = RagModelDownloadState(
          error:
              _cancelRequested ||
                  DesktopAppShutdownService.isShuttingDown ||
                  error is RagException && error.code == 'cancelled' ||
                  error is DioException && error.type == DioExceptionType.cancel
              ? null
              : error is RagException
              ? error.code
              : 'model_download_failed',
        );
      }
    } finally {
      _job?.dispose();
      _job = null;
      release();
      if (!_disposed && !DesktopAppShutdownService.isShuttingDown) {
        ref.invalidate(ragEmbeddingFilesProvider);
        if (ref.read(ragSettingsProvider).enabled) {
          unawaited(ref.read(ragControllerProvider.notifier).refresh());
        }
      }
    }
  }

  void cancel() {
    _cancelRequested = true;
    _job?.cancel();
    if (state.preparing &&
        ref.read(ragControllerProvider).installPhase != null) {
      ref.read(ragControllerProvider.notifier).cancelInstall();
    }
  }
}
