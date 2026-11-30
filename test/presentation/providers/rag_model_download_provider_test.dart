import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/rag/rag_client.dart';
import 'package:nai_launcher/core/rag/rag_model_download.dart';
import 'package:nai_launcher/core/rag/rag_runtime.dart';
import 'package:nai_launcher/core/rag/rag_runtime_probe.dart';
import 'package:nai_launcher/core/rag/rag_settings.dart';
import 'package:nai_launcher/presentation/providers/rag_model_download_provider.dart';
import 'package:nai_launcher/presentation/providers/rag_provider.dart';

class MemoryRagSettings extends RagSettingsController {
  @override
  RagSettings build() => const RagSettings(embedding: 'old-embedding');
  @override
  Future<void> update(RagSettings next) async {
    state = next;
  }
}

class FixtureDownload extends RagModelDownloader {
  FixtureDownload(super.root);
  final result = Completer<String>();
  final started = Completer<void>();
  int starts = 0;
  @override
  Future<String> install(
    String kind,
    void Function(RagModelDownloadProgress) progress,
  ) {
    starts++;
    started.complete();
    progress(const RagModelDownloadProgress(5, 10));
    return result.future;
  }

  @override
  void cancel() {
    if (!result.isCompleted) {
      result.completeError(const RagException('cancelled'));
    }
  }
}

class FixtureRuntime extends RagRuntimeInstaller {
  FixtureRuntime(super.root);
  final started = Completer<bool>();
  final result = Completer<String>();

  @override
  Future<String> install({
    required bool cuda,
    required void Function(String) onPhase,
    String preferredPython = '',
    void Function(int elapsedSeconds, String detail)? onProgress,
  }) {
    onPhase('cuda');
    started.complete(cuda);
    return result.future;
  }

  @override
  void cancel() {
    if (!result.isCompleted) {
      result.completeError(const RagException('cancelled'));
    }
  }
}

void main() {
  late Directory directory;
  late ProviderContainer container;
  late FixtureDownload download;
  late FixtureRuntime runtime;
  late bool runtimeReady;
  late Future<Directory> Function() resolve;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('rag-download-state-');
    download = FixtureDownload(directory);
    runtime = FixtureRuntime(directory);
    runtimeReady = false;
    resolve = () async => directory;
    container = ProviderContainer(
      overrides: [
        ragSettingsProvider.overrideWith(MemoryRagSettings.new),
        ragDirectoryProvider.overrideWithValue(() => resolve()),
        ragModelDownloaderFactoryProvider.overrideWithValue((root) {
          expect(root.path, directory.path);
          return download;
        }),
        ragRuntimeInstallerFactoryProvider.overrideWithValue((root) {
          expect(root.path, directory.path);
          return runtime;
        }),
        ragRuntimeInfoProvider.overrideWith(
          (ref) async => RagRuntimeInfo(python: '', ready: runtimeReady),
        ),
      ],
    );
  });
  tearDown(() async {
    if (!download.result.isCompleted) download.result.complete('unused');
    download.dispose();
    container.dispose();
    await directory.delete(recursive: true);
  });
  test('one click installs the runtime and then starts the model', () async {
    final controller = container.read(ragModelDownloadProvider.notifier);
    final task = controller.prepare(chooseCuda: () async => true);
    expect(await runtime.started.future, isTrue);
    expect(container.read(ragModelDownloadProvider).preparing, isTrue);
    expect(container.read(ragControllerProvider).installPhase, 'cuda');
    expect(download.starts, 0);
    runtime.result.complete('managed-python');
    await download.started.future;
    expect(container.read(ragModelDownloadProvider).active, isTrue);
    download.result.complete('managed-model');
    await task;
    final settings = container.read(ragSettingsProvider);
    expect(settings.python, 'managed-python');
    expect(settings.embedding, 'managed-model');
  });

  test('cancelling setup during the runtime never starts the model', () async {
    final controller = container.read(ragModelDownloadProvider.notifier);
    final task = controller.prepare(chooseCuda: () async => true);
    await runtime.started.future;
    controller.cancel();
    await task;
    expect(container.read(ragModelDownloadProvider).preparing, isFalse);
    expect(container.read(ragModelDownloadProvider).error, isNull);
    expect(download.starts, 0);
  });

  test('one click reuses a configured local model and ready runtime', () async {
    runtimeReady = true;
    final model = await Directory('${directory.path}/existing-model').create();
    await File('${model.path}/config.json').writeAsString('{}');
    await File('${model.path}/model.safetensors').writeAsString('weights');
    final settings = container.read(ragSettingsProvider);
    await container
        .read(ragSettingsProvider.notifier)
        .update(settings.copyWith(embedding: model.path));
    var cudaChoices = 0;
    await container
        .read(ragModelDownloadProvider.notifier)
        .prepare(
          chooseCuda: () async {
            cudaChoices++;
            return false;
          },
        );
    expect(cudaChoices, 0);
    expect(runtime.started.isCompleted, isFalse);
    expect(download.starts, 0);
    expect(container.read(ragSettingsProvider).embedding, model.path);
  });

  test(
    'completion updates only its model path and preserves newer settings',
    () async {
      final controller = container.read(ragModelDownloadProvider.notifier);
      final future = controller.download('embedding');
      await Future<void>.delayed(Duration.zero);
      expect(container.read(ragModelDownloadProvider).progress!.received, 5);
      final settings = container.read(ragSettingsProvider);
      await container
          .read(ragSettingsProvider.notifier)
          .update(settings.copyWith(device: RagDevice.cpu));
      download.result.complete('verified-embedding');
      await future;
      final finalSettings = container.read(ragSettingsProvider);
      expect(finalSettings.embedding, 'verified-embedding');
      expect(finalSettings.device, RagDevice.cpu);
      expect(container.read(ragModelDownloadProvider).active, isFalse);
    },
  );
  test(
    'duplicate clicks share one download; cancellation leaves settings intact',
    () async {
      final controller = container.read(ragModelDownloadProvider.notifier);
      final future = controller.download('embedding');
      await Future<void>.delayed(Duration.zero);
      await controller.download('embedding');
      expect(download.starts, 1);
      controller.cancel();
      await future;
      expect(container.read(ragSettingsProvider).embedding, 'old-embedding');
      expect(container.read(ragModelDownloadProvider).error, isNull);
    },
  );
  test(
    'cancel before root resolution prevents the download from starting',
    () async {
      final pending = Completer<Directory>();
      resolve = () => pending.future;
      final controller = container.read(ragModelDownloadProvider.notifier);
      final future = controller.download('embedding');
      controller.cancel();
      pending.complete(directory);
      await future;
      expect(download.starts, 0);
      expect(container.read(ragModelDownloadProvider).active, isFalse);
      // The fixture downloader was never published to the controller.
      download.result.complete('unused');
      download.dispose();
    },
  );
  test('a newer selection of the same model is never overwritten', () async {
    final controller = container.read(ragModelDownloadProvider.notifier);
    final future = controller.download('embedding');
    await Future<void>.delayed(Duration.zero);
    await container
        .read(ragSettingsProvider.notifier)
        .update(
          container
              .read(ragSettingsProvider)
              .copyWith(embedding: 'user-new-choice'),
        );
    download.result.complete('verified-embedding');
    await future;
    expect(container.read(ragSettingsProvider).embedding, 'user-new-choice');
  });
  test('a path resolution failure clears runtime installation state', () async {
    resolve = () async => throw const RagException('path_unavailable');
    final controller = container.read(ragControllerProvider.notifier);
    await controller.installRuntime(cuda: false);
    expect(container.read(ragControllerProvider).installPhase, isNull);
    expect(container.read(ragControllerProvider).error, isNotNull);
  });
  test(
    'runtime cancellation while resolving paths prevents installation',
    () async {
      final pending = Completer<Directory>();
      resolve = () => pending.future;
      final controller = container.read(ragControllerProvider.notifier);
      final future = controller.installRuntime(cuda: false);
      controller.cancelInstall();
      pending.complete(directory);
      await future;
      expect(container.read(ragControllerProvider).installPhase, isNull);
      expect(container.read(ragControllerProvider).error, isNull);
      expect(await File('${directory.path}/uv-0.13.1.exe').exists(), isFalse);
    },
  );
}
