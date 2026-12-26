import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../wiring/settings/settings_dictionary_update.dart';
import '../wiring/settings/settings_upscale.dart';
import 'bulk_operation_provider.dart';
import 'director_tools_notifier.dart';
import 'generation/cloud_upscale_provider.dart';
import 'generation/local_upscale_provider.dart';
import 'image_generation_provider.dart';
import 'nai_agent/nai_agent_workspace_controller.dart';
import 'nai_agent/nai_agent_workspace_provider.dart';
import 'nai_agent/nai_text_agent_provider.dart';
import 'nav_activity_provider.dart';
import 'rag_model_download_provider.dart';
import 'rag_provider.dart';
import 'style_explore/explore_run_runner.dart';

final _updateTaskBusySignal = ValueNotifier<int>(0);
bool _signalScheduled = false;

/// Notify [updateTaskBusyProvider] that a lazily-created task provider became
/// active or changed lifecycle state without initializing closed providers.
void notifyUpdateTaskBusyChanged() {
  if (_signalScheduled) return;
  _signalScheduled = true;
  scheduleMicrotask(() {
    _signalScheduled = false;
    _updateTaskBusySignal.value++;
  });
}

/// 安装、重启前统一等待生成、探索、导演、放大／安装器、词典、RAG／模型下载、
/// 批量任务及所有已创建的 Agent 会话。关闭的 Agent 与有启动副作用的设置服务
/// 不会因打开更新详情而初始化。
final updateTaskBusyProvider = Provider.autoDispose<bool>((ref) {
  final generation = ref.watch(
    imageGenerationNotifierProvider.select((s) => s.isGenerating),
  );
  final style = ref.watch(
    styleGenerationProvider.select((s) => s.isGenerating),
  );
  final explore = ref.watch(
    exploreRunRunnerProvider.select((s) => s.isRunning),
  );
  // Inline gallery edits also write to SQLite without a visible rail task.
  final galleryBusy = ref.watch(
    bulkOperationNotifierProvider.select((s) => s.isOperationInProgress),
  );
  final background = ref.watch(
    navActivityProvider.select((s) => s.tasks.any((task) => !task.finished)),
  );
  final director = ref.watch(
    directorToolsNotifierProvider.select((s) => s.isRunning),
  );
  final cloudUpscale = ref.watch(
    cloudUpscaleTaskProvider.select((s) => s.running),
  );
  final advancedInstall = ref.watch(
    advancedUpscaleInstallProvider.select((s) => s.running),
  );
  final settingsUpscale = ref.watch(
    settingsUpscaleOperationProvider.select((s) => s.id != null),
  );
  final ragDownload = ref.watch(
    ragModelDownloadProvider.select((s) => s.active || s.preparing),
  );
  final activity = NaiAgentWorkspaceController.activeCount;
  void changed() => ref.invalidateSelf();
  activity.addListener(changed);
  _updateTaskBusySignal.addListener(changed);
  ref.onDispose(() {
    activity.removeListener(changed);
    _updateTaskBusySignal.removeListener(changed);
  });

  // Include the initial snapshot of controllers that already exist, even
  // before their first notification. Never initialize closed workspaces or
  // services with storage/database startup side effects.
  final localUpscale =
      ref.exists(localUpscaleTaskProvider) &&
      ref.watch(localUpscaleTaskProvider.select((s) => s.running));
  final dictionary =
      ref.exists(settingsDictionaryUpdateProvider) &&
      ref.watch(settingsDictionaryUpdateProvider.select((s) => s.busy));
  final rag =
      ref.exists(ragControllerProvider) &&
      ref.watch(
        ragControllerProvider.select(
          (s) =>
              s.anyBusy ||
              s.installPhase != null ||
              s.initializing ||
              s.upgradeCleaning,
        ),
      );
  final imageAgent =
      ref.exists(naiAgentControllerProvider) &&
      ref.watch(naiAgentControllerProvider.select((c) => c.hasActiveTasks));
  final textAgent =
      ref.exists(textAgentControllerProvider) &&
      ref.watch(textAgentControllerProvider.select((c) => c.hasActiveTasks));
  return generation ||
      style ||
      explore ||
      galleryBusy ||
      background ||
      director ||
      cloudUpscale ||
      localUpscale ||
      advancedInstall ||
      settingsUpscale ||
      dictionary ||
      rag ||
      ragDownload ||
      imageAgent ||
      textAgent ||
      activity.value > 0;
});
