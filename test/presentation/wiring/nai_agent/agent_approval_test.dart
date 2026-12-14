import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_questions.dart'
    as input;
import 'package:nai_launcher/presentation/ui/agent/agent_contract.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/agent_pending_mapper.dart';

void main() {
  AgentApproval approval(String preview) =>
      agentQuestionData(
            input.AgentQuestionRequest(
              id: 'approval',
              workspaceId: 'ws',
              chatId: 'chat',
              kind: 'tool_approval',
              questions: [
                input.AgentQuestion(
                  id: 'q',
                  text: 'Tool: mcp__nai_studio__block_manage\n$preview',
                  options: ['allow', 'deny'],
                ),
              ],
            ),
          )
          as AgentApproval;

  test('operation summary keeps full redacted parameters available', () {
    const preview =
        r'{"action":"save","name":"A\u202eB","secret":"[redacted]"}';
    final data = approval(preview);
    expect(data.tool, 'block_manage');
    expect(data.operation, (action: 'save', target: 'A B'));
    expect(data.preview, preview);
    expect(data.options, ['allow', 'deny']);
  });

  test(
    'free text and incomplete previews remain readable without a summary',
    () {
      for (final text in ['review this tool', '{bad', '{"action":"save"}']) {
        final data = approval(text);
        expect(data.operation, isNull);
        expect(data.preview, text);
      }
    },
  );
}
