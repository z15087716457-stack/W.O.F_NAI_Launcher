import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bulk_operation_provider.dart';
import 'image_generation_provider.dart';
import 'nai_agent/nai_agent_workspace_controller.dart';
import 'nai_agent/nai_agent_workspace_provider.dart';
import 'nai_agent/nai_text_agent_provider.dart';
import 'nav_activity_provider.dart';
import 'style_explore/explore_run_runner.dart';

/// 安装前等待生成、探索、放大／批量任务及所有已创建的 Agent 会话。
/// 关闭的 Agent 不因打开更新详情而初始化。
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
  final activity = NaiAgentWorkspaceController.activeCount;
  void changed() => ref.invalidateSelf();
  activity.addListener(changed);
  ref.onDispose(() => activity.removeListener(changed));

  // Include the initial snapshot of controllers that already exist, even
  // before their first notification. Never initialize closed workspaces.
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
      imageAgent ||
      textAgent ||
      activity.value > 0;
});
