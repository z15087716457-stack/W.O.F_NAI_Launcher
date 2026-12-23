import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/utils/prompt_section_plan.dart';
import 'nai_agent_text_task.dart';
import 'nai_agent_workspace_provider.dart';

typedef PromptSectionAgent =
    Future<String> Function(PromptSectionPlan plan, NaiAgentCancellation stop);

final promptSectionAgentProvider = Provider<PromptSectionAgent>(
  (ref) => (plan, stop) async {
    final controller = ref.read(naiAgentControllerProvider);
    await controller.ready;
    stop.check();
    final settings = controller.settings;
    if (settings.providerId.isEmpty || settings.modelId.isEmpty) {
      throw const NaiAgentToolError('missing_model', 'No Agent model');
    }
    final root = ref.read(naiAgentWorkspaceStoreProvider).root;
    final result = await runAgentTextTask(
      ref,
      providerId: settings.providerId,
      modelId: settings.modelId,
      effort: settings.reasoningEffort,
      dir: Directory('${root.path}/tasks'),
      system: plan.system,
      question: plan.request,
      stop: stop,
    );
    return result.text;
  },
);
