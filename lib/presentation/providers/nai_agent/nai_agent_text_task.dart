import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../core/nai_agent/agent_tool.dart';
import 'nai_agent_session_provider.dart';
import 'nai_agent_workspace_provider.dart';

/// The existing game_task host profile has no tools or persistent transcript.
Future<({String text, int tokens})> runAgentTextTask(
  Ref ref, {
  required String providerId,
  required String modelId,
  required String? effort,
  required Directory dir,
  required String system,
  required String question,
  required NaiAgentCancellation stop,
  void Function(Map<String, dynamic>)? meter,
}) async {
  final paths = ref.read(naiAgentRuntimePathsProvider);

  await paths.check();
  stop.check();
  final client = await ref.read(naiAgentSessionStarterProvider)(
    providerId: providerId,
    modelId: modelId,
    workspaceId: const Uuid().v4(),
    workspace: dir,
    data: dir,
    nodeExecutable: paths.node,
    hostScript: paths.host,
    systemPrompt: system,
    reasoningEffort: effort,
    agentProfile: 'game_task',
    nextSuggestion: false,
    executeDomainTool: (_, _, _) =>
        throw const NaiAgentToolError('unavailable', 'No tools'),
  );
  final usage = meter == null ? null : client.events.listen(meter);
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
    await usage?.cancel();
  }
}
