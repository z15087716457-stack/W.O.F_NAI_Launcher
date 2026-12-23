import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/services/game_tasks.dart';
import '../../../data/models/creation_statistics.dart';
import '../writing_studio/writing_studio_provider.dart';
import '../nai_agent/nai_agent_text_task.dart';

import '../nai_agent/nai_text_agent_provider.dart';

/// All temporary roles use the configured Pi connection. Each task gets an
/// in-memory transcript, no tools and a single model request.
final gameTaskRunnerProvider = Provider.family<GameTaskRunner, String>(
  (ref, owner) => (model, system, question, stop) async {
    final meter = ref
        .read(writingStudioServiceProvider)
        .history
        .meter(Creator.task, owner);
    return runAgentTextTask(
      ref,
      providerId: model.provider,
      modelId: model.id,
      effort: model.effort,
      dir: Directory(
        '${ref.read(textAgentWorkspaceStoreProvider).root.path}/tasks',
      ),
      system: system,
      question: question,
      stop: stop,
      meter: meter,
    );
  },
);
