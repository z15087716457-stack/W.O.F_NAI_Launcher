import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/pi_host_client.dart';
import 'package:nai_launcher/core/utils/localization_extension.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_workspace_controller.dart';

import '../../../helpers/agent_test_node.dart';
import '../../../helpers/fetch_test_server.dart';

void main() {
  for (final scenario in ['buffered', 'empty', 'stop', 'credential', 'retry']) {
    test('real host exposes $scenario correctly and can send again', () async {
      final root = await Directory.systemTemp.createTemp('agent-failure-');
      final server = await bindFetchTestServer();
      final entered = Completer<void>();
      var requests = 0, tokenAttempts = 0;
      server.listen((request) async {
        await utf8.decoder.bind(request).join();
        requests++;
        if (requests == 1 && scenario == 'retry') {
          request.response.statusCode = 503;
          request.response.headers.contentType = ContentType.json;
          request.response.headers.set('x-should-retry', 'false');
          request.response.write(
            jsonEncode({
              'error': {'message': 'Connection error: ECONNRESET'},
            }),
          );
          await request.response.close();
          return;
        }
        request.response.headers.set('content-type', 'text/event-stream');
        if (requests == 1 && scenario == 'stop') {
          await request.response.flush();
          entered.complete();
          return;
        }
        if (requests == 1 && scenario == 'buffered') {
          await Future<void>.delayed(const Duration(milliseconds: 400));
        }
        request.response.write(
          'data: ${jsonEncode({
            'choices': [
              {
                'delta': {'content': requests == 1 && scenario == 'empty' ? '' : 'Recovered'},
                'finish_reason': 'stop',
              },
            ],
          })}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });
      final controller = NaiAgentWorkspaceController(
        store: AgentWorkspaceStore(root),
        initialWorkspaceName: 'Synthetic',
        initialChatName: 'Synthetic',
        startClient: (workspace, chat, settings, prompt, resume) =>
            PiHostClient.start(
              nodeExecutable: agentTestNode,
              hostScript: File('tool/nai_agent/host.mjs').absolute.path,
              workspaceId: workspace.id,
              workspaceDirectory: workspace.directory,
              agentDirectory: workspace.agentDirectory,
              sessionDirectory: workspace.sessions,
              sessionFile: resume,
              pagedHistory: scenario == 'retry',
              systemPrompt: prompt,
              privateModelConfig: {
                'providerId': 'synthetic',
                'modelId': 'test',
                'protocol': 'openaiChatCompletions',
                'baseUrl': 'http://127.0.0.1:${server.port}',
                'tools': true,
                'timeoutSeconds': .1,
                'retryAttempts': scenario == 'retry' ? 1 : 0,
                'cacheWarming': 'off',
                'nextSuggestion': false,
              },
              requestAccessToken: scenario == 'credential'
                  ? () async {
                      if (tokenAttempts++ == 0) throw StateError('expired');
                      return 'local-test-token';
                    }
                  : null,
              executeTool: (_, _, _) async => {'content': []},
            ),
      );
      addTearDown(() async {
        await controller.close();
        controller.dispose();
        await server.close(force: true);
        await root.delete(recursive: true);
      });
      await controller.initialize();
      var noticedRetry = false;
      var showedErrorWhileRunning = false;
      controller.addListener(() {
        final runtime = controller.selected;
        noticedRetry |= runtime?.retrying == true;
        showedErrorWhileRunning |=
            runtime?.running == true && runtime?.error != null;
      });
      final run = controller.sendText('Synthetic test');
      if (scenario == 'stop') {
        await entered.future.timeout(const Duration(seconds: 10));
        await controller.stop();
      }
      await run;
      final runtime = controller.selected!;
      expect(runtime.running, false);
      expect(runtime.waitingForSlot, false);
      if (scenario == 'stop') {
        expect(runtime.error, isNull);
        expect(runtime.messages.last['stopReason'], 'aborted');
      } else if (scenario == 'credential') {
        expect(runtime.error, isNotNull);
        expect(requests, 0);
      } else if (scenario == 'empty') {
        expect(runtime.error, currentL10n.naiAgent_emptyResponse);
        expect(runtime.messages.last['stopReason'], 'error');
      } else {
        expect(runtime.error, isNull);
        expect(runtime.displayMessages.last['stopReason'], 'stop');
      }
      if (scenario == 'retry') {
        expect(noticedRetry, isTrue);
        expect(showedErrorWhileRunning, isFalse);
      }
      await controller.sendText('Retry');
      expect(controller.selected!.error, isNull);
      expect(controller.selected!.displayMessages.last['stopReason'], 'stop');
      expect(requests, switch (scenario) {
        'credential' => 1,
        'retry' => 3,
        _ => 2,
      });
    }, timeout: const Timeout(Duration(seconds: 30)));
  }
}
