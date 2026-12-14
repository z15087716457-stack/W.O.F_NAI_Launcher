import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/nai_agent/agent_tool.dart';
import '../../../data/services/game_tasks.dart';
import '../../../data/models/creation_statistics.dart';
import '../writing_studio/writing_studio_provider.dart';
import '../nai_agent/nai_agent_session_provider.dart';
import '../nai_agent/nai_agent_workspace_provider.dart';
import '../nai_agent/nai_text_agent_provider.dart';

/// All temporary roles use the configured Pi connection. Each task gets an
/// in-memory transcript, no tools and a single model request.
final gameTaskRunnerProvider = Provider.family<GameTaskRunner, String>(
  (ref, owner) => (model, system, question, stop) async {
    final meter = ref
        .read(writingStudioServiceProvider)
        .history
        .meter(Creator.task, owner);
    final paths = ref.read(naiAgentRuntimePathsProvider);
    final dir = Directory(
      '${ref.read(textAgentWorkspaceStoreProvider).root.path}/tasks',
    );
    await paths.check();
    stop.check();
    final client = await ref.read(naiAgentSessionStarterProvider)(
      providerId: model.provider,
      modelId: model.id,
      workspaceId: const Uuid().v4(),
      workspace: dir,
      data: dir,
      nodeExecutable: paths.node,
      hostScript: paths.host,
      systemPrompt: system,
      reasoningEffort: model.effort,
      agentProfile: 'game_task',
      maxRequestsPerRun: 1,
      nextSuggestion: false,
      executeDomainTool: (_, _, _) =>
          throw const NaiAgentToolError('unavailable', 'No tools'),
    );
    final usage = client.events.listen(meter);
    try {
      stop.check();
      final reply = await Future.any([
        client.prompt(question),
        stop.whenCancelled.then((_) async {
          if (!client.isClosed) await client.abort();
          throw const NaiAgentToolError('cancelled', 'Task cancelled');
        }),
      ]);
      stop.check();
      final messages = reply['messages'] as List;
      if (messages.lastOrNull case {
        'role': 'assistant',
        'stopReason': 'stop',
        'content': final List parts,
        'usage': final Map usage,
      }) {
        final text = parts
            .where((p) => p['type'] == 'text')
            .map((p) => p['text'])
            .join()
            .trim();
        if (text.isNotEmpty) {
          return (
            text: text,
            tokens: (usage['totalTokens'] as num?)?.toInt() ?? 0,
          );
        }
      }
      throw const NaiAgentToolError(
        'incomplete',
        'The model did not complete this task.',
      );
    } finally {
      await client.close();
      await usage.cancel();
    }
  },
);
