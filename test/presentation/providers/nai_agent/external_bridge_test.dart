import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/krita/bridge_draft_guard.dart';
import 'package:nai_launcher/core/nai_agent/external_session.dart';
import 'package:nai_launcher/data/models/game_project.dart';
import 'package:nai_launcher/data/models/writing_studio/writing_studio_models.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import 'package:nai_launcher/data/services/writing_studio_service.dart';
import 'package:nai_launcher/presentation/providers/work_library_provider.dart';
import 'package:nai_launcher/presentation/providers/studio_navigation.dart';
import 'package:nai_launcher/presentation/providers/writing_studio/writing_studio_provider.dart';
import 'package:nai_launcher/core/krita/krita_bridge_server.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/core/nai_agent/prompt_set_tools.dart';
import 'package:nai_launcher/core/nai_agent/studio_tools.dart';
import 'package:nai_launcher/core/nai_agent/vision_access.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_external_bridge.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_questions.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_skills_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_studio_provider.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_window_controller.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_workspace_controller.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_workspace_provider.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_contract.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/agent_resources.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/agent_thread_mapper.dart';
import '../../../core/nai_agent/prompt_set_tools_test.dart' show promptSetInput;
import '../../../helpers/agent_test_node.dart';

extension _Next<T> on StreamIterator<T> {
  Future<T> get next async {
    if (!await moveNext()) throw StateError('Connection closed');
    return current;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late AgentWorkspaceStore store;
  late NaiAgentWorkspaceController controller;
  late ProviderContainer container;
  late KritaBridgeServer server;
  late NaiAgentExternalBridge gateway;
  late WebSocket socket;
  late StreamIterator<dynamic> responses;
  late StreamSubscription requests, disconnects;
  late String sessionId;
  var sequence = 0, opens = 0, executed = 0;
  var containerDisposed = false;
  Future<Map<String, dynamic>> Function(
    Map<String, dynamic>,
    NaiAgentCancellation,
  )?
  slow;
  Future<Map<String, dynamic>> request(
    String operation, [
    Map<String, dynamic> args = const {},
  ]) async {
    final id = 'request-${sequence++}';
    socket.add(
      jsonEncode({
        'type': 'agent_request',
        'id': id,
        'payload': {
          'operation': operation,
          if (operation != 'session') 'session_id': sessionId,
          ...args,
        },
      }),
    );
    final value =
        jsonDecode(
              await responses.next.timeout(const Duration(seconds: 15))
                  as String,
            )
            as Map<String, dynamic>;
    expect(value['id'], id);
    return value;
  }

  AgentChatRuntime getRuntime() =>
      controller.heldRuntimes.firstWhere((r) => r.chat.id == sessionId);
  Future<void> until(bool Function() condition) async {
    for (var i = 0; i < 400 && !condition(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(condition(), isTrue);
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('external-studio-');
    containerDisposed = false;
    store = AgentWorkspaceStore(Directory('${root.path}/data'));
    opens = executed = 0;
    sequence = 0;
    slow = null;
    controller = NaiAgentWorkspaceController(
      store: store,
      initialWorkspaceName: 'Test',
      initialChatName: 'Chat',
      startClient: (a, b, c, d, e) async =>
          throw StateError('External sessions must never start Pi'),
    );
    controller.ready = controller.initialize(restoreHistory: false);
    await controller.ready;
    final skill = Directory('${root.path}/skill')..createSync();
    File('${skill.path}/SKILL.md').writeAsStringSync('Enabled skill');
    File('${skill.path}/reference.md').writeAsStringSync('Reference text');
    server = KritaBridgeServer(
      discoveryDirectory: Directory('${root.path}/bridge'),
    )..agentToolsEnabled = true;
    await server.start(preferredPort: 0);
    container = ProviderContainer(
      overrides: [
        writingStudioServiceProvider.overrideWithValue(
          WritingStudioService(dataRoot: Directory('${root.path}/writer')),
        ),
        naiAgentControllerProvider.overrideWith((ref) => controller),
        naiAgentWindowControllerProvider.overrideWith(
          (ref) => NaiAgentWindowController(
            host: null,
            readSettings: store.readSettings,
            saveExpanded: (expanded) async {
              opens += expanded ? 1 : 0;
              controller.settings = await store.patchSettings({
                'panelExpanded': expanded,
              });
            },
          ),
        ),
        naiAgentSkillsProvider.overrideWith(
          (ref, id) async => NaiAgentSkillInventory(
            [
              NaiAgentSkill(
                key: 'builtin/test',
                name: 'test',
                source: 'builtin',
                state: 'active',
                directory: skill.path,
                file: '${skill.path}/SKILL.md',
              ),
              NaiAgentSkill(
                key: 'global/off',
                name: 'off',
                source: 'global',
                state: 'disabled',
                enabled: false,
                directory: skill.path,
              ),
            ],
            0,
            {},
          ),
        ),
        naiAgentStudioFactoryProvider.overrideWithValue(
          (
            workspace,
            data,
            allowsImages, {
            visionAccess = const NaiAgentVisionAccess(),
            owner,
          }) => NaiAgentStudioTools(
            workspaceDirectory: workspace,
            allowsImages: allowsImages,
            readDraft: () =>
                BridgeDraftSnapshot(fields: {'prompt': 'original'}),
            readSummary: (_) => {'native': true},
            isGenerating: () => false,
            backupDraft: (_) async => 'backup',
            writeDraft: (_) => [],
            readImage: (_) => null,
            domainTools: {
              'prompt_set': (args, token) {
                executed++;
                return NaiAgentPromptSets(
                  data,
                  chatId: owner?.chatId,
                ).execute(args, token);
              },
              'settings_update': (args, token) async {
                executed++;
                return slow == null
                    ? naiAgentTextResult({'ok': true})
                    : slow!(args, token);
              },
              'generation_run': (args, token) async {
                executed++;
                return naiAgentTextResult({
                  'owner': owner?.chatId,
                  'requires_native_confirmation': true,
                });
              },
            },
          ),
        ),
      ],
    );
    final provider = Provider((ref) => NaiAgentExternalBridge(ref, server));
    gateway = container.read(provider);
    requests = server.requests.listen(
      (r) => unawaited(server.inClientScope(r, () => gateway.handle(r))),
    );
    disconnects = server.disconnections.listen(gateway.disconnected);
    socket = await WebSocket.connect('ws://127.0.0.1:${server.port}/krita');
    responses = StreamIterator(socket);
    socket.add(
      jsonEncode({
        'type': 'ping',
        'version': 1,
        'secret': server.secret,
        'client': {'kind': 'agent', 'name': 'Codex'},
      }),
    );
    final pong = jsonDecode(await responses.next as String) as Map;
    expect(pong['capabilities'], contains('agent_tools_v1'));
    final opened = await request('session', {'summary': 'Create a storyboard'});
    sessionId = (opened['result'] as Map)['session_id'] as String;
  });
  tearDown(() async {
    gateway.close();
    await socket.close();
    await responses.cancel();
    await requests.cancel();
    await disconnects.cancel();
    await server.dispose();
    await controller.close();
    if (!containerDisposed) container.dispose();
    await root.delete(recursive: true);
  });
  test(
    'external cold start does not launch a configured internal MCP host',
    () async {
      await store.patchSettings({
        'providerId': 'test',
        'modelId': 'test',
        'mcpServers': [
          {
            'name': 'synthetic',
            'configId': 'synthetic',
            'transport': 'stdio',
            'enabled': true,
          },
        ],
      });
      var starts = 0;
      final cold = NaiAgentWorkspaceController(
        store: store,
        initialWorkspaceName: 'Test',
        initialChatName: 'Chat',
        startClient: (a, b, c, d, e) async {
          starts++;
          throw StateError('Unexpected host');
        },
      );
      cold.ready = cold.initialize(restoreHistory: false, connectMcp: false);
      await cold.ready;
      expect(starts, 0);
      expect(cold.selected!.error, isNull);
      await cold.close();
      cold.dispose();
    },
  );
  test(
    'closing an attached bridge after Provider disposal uses its existing owner',
    () async {
      container.dispose();
      containerDisposed = true;
      expect(gateway.close, returnsNormally);
    },
  );
  test(
    'reads are quiet; sessions never start a model or replace the internal draft',
    () async {
      final previous = controller.selected!;
      previous.composer = const AgentComposerState(text: 'User draft');
      final response = await request('call', {
        'name': 'studio_context',
        'arguments': {},
      });
      expect(response['result']['structuredContent']['native'], isTrue);
      expect(response['result'], isNot(contains('details')));
      expect(controller.selected, same(previous));
      expect(previous.composer.text, 'User draft');
      expect(opens, 0);
      expect(getRuntime().client, isNull);
    },
  );
  test(
    'external image calls bind request and session identity and keep rollback data local',
    () async {
      await store.patchSettings({'permissionMode': 'bypass'});
      final scopes = <String?>{};
      final calls = <String?>{};
      slow = (args, token) async {
        expect(token.external, isTrue);
        expect(token.requestId, 'external:${token.callId}');
        expect(token.callId, isNotEmpty);
        expect(token.accessScope, isNotEmpty);
        scopes.add(token.accessScope);
        calls.add(token.callId);
        return naiAgentTextResult({
          'ok': true,
          'before': {'private': 'rollback-only'},
          'applied_fields': ['private'],
        });
      };
      for (var i = 0; i < 2; i++) {
        final response = await request('call', {
          'name': 'settings_update',
          'arguments': {},
        });
        expect(response['result']['structuredContent']['outcome'], 'ok');
        expect(jsonEncode(response), isNot(contains('rollback-only')));
        expect(
          getRuntime()
              .external!
              .calls
              .last
              .result!['details']['before']['private'],
          'rollback-only',
        );
      }
      expect(calls, hasLength(2));
      expect(scopes, hasLength(1));
    },
  );
  test(
    'old actions cannot bypass external paid-tool and read-only gates',
    () async {
      await store.patchSettings({'permissionMode': 'readonly'});
      for (final name in ['image_tool', 'image_cloud', 'image_generate']) {
        final response = await request('call', {
          'name': name,
          'arguments': {'action': 'run', 'quote_id': 'x'},
        });
        expect(response['code'], 'external_generation_disabled');
      }
      final response = await request('call', {
        'name': 'gallery_manage',
        'arguments': {'action': 'move_file'},
      });
      expect(response['result']['structuredContent']['code'], 'readonly');
      expect(getRuntime().external!.calls.last.name, 'gallery_files');
      expect(executed, 0);
    },
  );
  test(
    'native prompt-set cards persist and map; a new card reopens a manually closed panel',
    () async {
      final response = await request('call', {
        'name': 'prompt_set',
        'arguments': promptSetInput(),
      });
      expect(response['result']['isError'], isNot(true));
      expect(executed, 1);
      final runtime = getRuntime();
      expect(controller.selected, same(runtime));
      expect(opens, 1);
      final resources = AgentResources(() {});
      final mapped = AgentThreadMapper(resources).map(runtime);
      expect(
        mapped.turns.single.reply!.blocks.whereType<AgentPromptSetBlock>(),
        hasLength(1),
      );
      expect(mapped.turns.single.user.entryId, isNull);
      await resources.settle();
      resources.dispose();
      await container.read(naiAgentWindowControllerProvider).close();
      await request('call', {'name': 'settings_update', 'arguments': {}});
      expect(opens, 1);
      expect(runtime.external!.unread, isTrue);
      final notice = runtime.external!.notice;
      expect(notice!.title, isNull);
      await request('call', {
        'name': 'prompt_set',
        'arguments': promptSetInput(),
      });
      expect(opens, 2);
      expect(controller.settings.panelExpanded, isTrue);
      expect(controller.selected, same(runtime));
      expect(runtime.external!.unread, isFalse);
      expect(runtime.external!.notice, isNull);
      await request('call', {'name': 'studio_context', 'arguments': {}});
      expect(runtime.external!.unread, isFalse);
      final saved = await store.readExternalChat(
        runtime.workspace.id,
        runtime.chat.id,
      );
      expect(saved['calls'], hasLength(4));
      expect(
        (await store.listChats(
          runtime.workspace.id,
        )).firstWhere((c) => c.id == sessionId).externalClient,
        'Codex',
      );
    },
  );
  test(
    'a new card expands the panel but keeps a typed internal draft selected',
    () async {
      final previous = controller.selected!;
      previous.composer = const AgentComposerState(text: 'Keep this');
      await request('call', {
        'name': 'prompt_set',
        'arguments': promptSetInput(),
      });
      expect(controller.selected, same(previous));
      expect(opens, 1);
      expect(getRuntime().external!.unread, isTrue);
      expect(previous.composer.text, 'Keep this');
      await controller.showExternal(getRuntime());
      await controller.selectChat(previous.chat.id);
      expect(controller.selected!.composer.text, 'Keep this');
      expect(controller.selected!.chat.isDraft, isFalse);
    },
  );
  test(
    'readonly blocks writes before the business executor and external generation is always disabled',
    () async {
      await store.patchSettings({'permissionMode': 'readonly'});
      final write = await request('call', {
        'name': 'prompt_set',
        'arguments': promptSetInput(),
      });
      expect(write['result']['isError'], isTrue);
      expect(write['result']['structuredContent']['code'], 'readonly');

      await store.patchSettings({'permissionMode': 'bypass'});
      final gen = await request('call', {
        'name': 'generation_run',
        'arguments': {'quote_id': 'q-1'},
      });
      expect(gen['type'], 'error');
      expect(gen['code'], 'external_generation_disabled');
      expect(executed, 0);
      expect(opens, 0);
    },
  );
  test(
    'ask mode uses the native question gate, denial never executes',
    () async {
      await store.patchSettings({'permissionMode': 'ask'});
      final result = request('call', {
        'name': 'settings_update',
        'arguments': {
          'changes': {'x': 1},
        },
      });
      final questions = container.read(naiAgentQuestionsProvider);
      await until(() => questions.forChat(sessionId).isNotEmpty);
      final gate = questions.forChat(sessionId).single;
      expect(gate.kind, 'tool_approval');
      questions.answer(gate.id, {
        'approve': gate.questions.single.options.last,
      });
      expect((await result)['result']['isError'], isTrue);
      expect(executed, 0);
    },
  );
  test(
    'permission changes during a native approval invalidate the pending write',
    () async {
      await store.patchSettings({'permissionMode': 'ask'});
      final result = request('call', {
        'name': 'settings_update',
        'arguments': {},
      });
      final questions = container.read(naiAgentQuestionsProvider);
      await until(() => questions.forChat(sessionId).isNotEmpty);
      final gate = questions.forChat(sessionId).single;
      await store.patchSettings({'permissionMode': 'readonly'});
      questions.answer(gate.id, {
        'approve': gate.questions.single.options.first,
      });
      expect(
        (await result)['result']['structuredContent']['code'],
        'permissions_changed',
      );
      expect(executed, 0);
    },
  );
  test(
    'sessions carry external guidance with the user prefix, global instructions and skills',
    () async {
      await store.patchSettings({
        'systemPromptPrefix': 'PREFIX-LINE',
        'globalInstructions': 'GLOBAL-LINE',
        'customSystemPrompt': 'INTERNAL-ONLY',
      });
      final opened = (await request('session', {
        'summary': 'Guided',
      }))['result'];
      final guidance = opened['guidance'] as Map;
      final text = guidance['instructions'] as String;
      expect(text, startsWith('PREFIX-LINE'));
      expect(text, contains('studio_session'));
      expect(text, contains('prompt_set'));
      expect(
        text.indexOf('GLOBAL-LINE'),
        greaterThan(text.indexOf('prompt_set')),
      );
      expect(text, isNot(contains('INTERNAL-ONLY')));
      expect(text, isNot(contains('codemode')));
      expect((guidance['skills'] as List).map((s) => s['key']), [
        'builtin/test',
      ]);
      final direct = (await request('guidance'))['result'];
      expect(direct['enabled'], isTrue);
      expect(direct['instructions'], text);
      await controller.setWorkspacePrompt('WS-PREFIX-NEW', prefix: true);
      final resumed = (await request('session', {
        'session_id': opened['session_id'],
      }))['result'];
      expect(
        resumed['guidance']['instructions'] as String,
        startsWith('WS-PREFIX-NEW'),
      );
      expect(
        (await request('guidance'))['result']['instructions'] as String,
        startsWith('WS-PREFIX-NEW'),
      );
      expect(
        (await request('guidance', {'workspace_id': 'missing'}))['code'],
        'workspace_missing',
      );
      await store.patchSettings({'externalGuidance': false});
      final plain = (await request('session', {'summary': 'Plain'}))['result'];
      expect(plain, isNot(contains('guidance')));
      expect((await request('guidance'))['result'], {'enabled': false});
    },
  );
  test(
    'only active enabled skills and their relative references are exposed',
    () async {
      final skills = await request('skills');
      expect(skills['result']['skills'], hasLength(1));
      final read = await request('skill_read', {
        'key': 'builtin/test',
        'path': 'reference.md',
      });
      expect(read['result']['text'], 'Reference text');
      final disabled = await request('skill_read', {'key': 'global/off'});
      expect(disabled['code'], 'skill_missing');
      File('${root.path}/private.txt').writeAsStringSync('Private');
      final outside = await request('skill_read', {
        'key': 'builtin/test',
        'path': '../private.txt',
      });
      expect(outside['code'], 'invalid_path');
    },
  );
  test(
    'end cancels pending calls, records failure and preserves the artifact log',
    () async {
      slow = (args, token) async {
        await token.whenCancelled;
        token.check();
        return {};
      };
      final result = request('call', {
        'name': 'settings_update',
        'arguments': {},
      });
      await until(() => executed == 1);
      await controller.stop();
      final response = await result;
      expect(response['result']['structuredContent']['code'], 'cancelled');
      await request('end');
      expect(getRuntime().external!.connected, isFalse);
      expect(getRuntime().external!.calls.single.result, isNotNull);
      expect(
        (await request('call', {
          'name': 'studio_context',
          'arguments': {},
        }))['code'],
        'session_missing',
      );
    },
  );
  test(
    'disconnect cancels work and retains the selected external history',
    () async {
      slow = (args, token) async {
        await token.whenCancelled;
        token.check();
        return {};
      };
      final result = request('call', {
        'name': 'settings_update',
        'arguments': {},
      });
      await until(() => executed == 1);
      final disconnected = expectLater(result, throwsA(anything));
      await socket.close();
      await until(
        () => !getRuntime().external!.connected && !getRuntime().running,
      );
      await disconnected;
      expect(
        getRuntime().external!.calls.single.result!['details']['code'],
        'cancelled',
      );
    },
  );
  test(
    'disabled business group rejects calls but still allows session end',
    () async {
      await store.patchSettings({'studioMcpEnabled': false});
      expect(
        (await request('call', {
          'name': 'studio_context',
          'arguments': {},
        }))['code'],
        'disabled',
      );
      expect((await request('end'))['result']['connected'], isFalse);
    },
  );
  test(
    'external clients cannot use host shell tools or internal conversations',
    () async {
      expect(
        (await request('call', {
          'name': 'bash',
          'arguments': {'command': 'noop'},
        }))['code'],
        'unknown_tool',
      );
      final internal = await store.createChat(
        controller.selectedWorkspace!.id,
        'Internal',
      );
      final value = await request('session', {'session_id': internal.id});
      expect(value['code'], 'session_missing');
    },
  );
  test(
    'records restore into the same external conversation after reopening the controller',
    () async {
      await request('call', {
        'name': 'prompt_set',
        'arguments': promptSetInput(),
      });
      await request('end');
      final workspace = controller.selectedWorkspace!;
      final restored = NaiAgentWorkspaceController(
        store: store,
        initialWorkspaceName: 'Test',
        initialChatName: 'Chat',
        startClient: (a, b, c, d, e) async =>
            throw StateError('No Pi for external history'),
      );
      restored.ready = restored.initialize(restoreHistory: false);
      await restored.ready;
      try {
        final runtime = await restored.openExternal(
          workspaceId: workspace.id,
          client: 'Codex',
          sessionId: sessionId,
        );
        expect(runtime.external!.calls.single.result!['isError'], isNot(true));
        await restored.showExternal(runtime);
        await restored.loadHistory();
        expect(restored.selected!.displayMessages, hasLength(3));
        expect(restored.selected!.client, isNull);
        final trash = await restored.deleteChat(sessionId);
        expect(
          (await store.listChats(workspace.id)).any((c) => c.id == sessionId),
          isFalse,
        );
        await restored.undoDeleteChat(trash);
        expect(
          (await store.readExternalChat(workspace.id, sessionId))['calls'],
          hasLength(1),
        );
      } finally {
        await restored.close();
        restored.dispose();
      }
    },
  );
  Future<Map> projectCli(
    ExternalProject target,
    String name, [
    Map? args,
  ]) async {
    final file = File('${root.path}/${target.scope}-args.json');
    if (args != null) await file.writeAsString(jsonEncode(args));
    final result = await Process.run(agentTestNode, [
      File('tool/nai_agent/external-mcp.mjs').absolute.path,
      '--client',
      'Test CLI',
      '--discovery',
      server.discoveryFile.path,
      '--target',
      target.argument,
      '--session-file',
      '${root.path}/${target.scope}-task.json',
      '--call',
      name,
      if (args != null) ...['--args', file.path],
    ]);
    expect(result.exitCode, 0, reason: result.stderr);
    final answer = jsonDecode(result.stdout) as Map;
    expect(answer, isNot(contains('studio_guidance')));
    return (answer['structuredContent'] ?? answer['details']) as Map;
  }

  test(
    'a single global CLI session writes a book, builds a game, rehearses and returns to images',
    () async {
      Future<Map> call(String name, [Map? args]) =>
          projectCli(studioTarget, name, args);
      final nav = container.read(studioNavigationProvider);
      final opened = <String>[];
      for (final page in [
        'text.writing',
        'text.workshop',
        'image.generation',
      ]) {
        nav.pages[page] = () => opened.add(page);
      }
      final library = container.read(workLibraryProvider);
      final sibling = GameProject.blank('旁边的草稿');
      library.saveDraft(sibling);
      final original = controller.selectedWorkspace!.id;
      final initial = await call('studio_workbench');
      expect(controller.selectedWorkspace!.id, original);
      expect(
        controller.workspaces.where((w) => w.id == studioTarget.id),
        hasLength(1),
      );
      expect(initial['pages'], contains('text.workshop'));
      expect(initial.keys, unorderedEquals(['page', 'pages', 'sections']));
      Future<Map> list(String section) =>
          call('studio_workbench', {'section': section});
      expect((await list('games'))['games'].single['project_id'], sibling.id);
      expect((await list('library'))['library'], isEmpty);
      expect((await list('unknown'))['code'], 'invalid_args');
      for (final bad in [
        {'action': 'open', 'page': 'text.workshop', 'project_id': 'missing'},
        {
          'action': 'open',
          'page': 'image.generation',
          'project_id': sibling.id,
        },
        {'action': 'create', 'kind': 'writing', 'name': r'..\test'},
      ]) {
        expect((await call('studio_workbench', bad))['code'], 'invalid_args');
      }
      final writing = await call('studio_workbench', {
        'action': 'create',
        'kind': 'writing',
        'name': '灯塔',
      });
      final author = {'project_id': writing['project_id']};
      final book = await call('studio_workbench', {
        'action': 'create',
        'kind': 'book',
        'name': '长夜',
        ...author,
      });
      expect(book['active_book'], '长夜', reason: book.toString());
      final selected = {...author, 'active_book': '长夜'};
      expect((await call('novel_status', selected))['ok'], true);
      final chapter = {...selected, 'path': '正文/长夜/01_夜航.md'};
      final written = await call('novel_write_file', {
        ...chapter,
        'content': '最后一盏灯熄灭了。',
      });
      expect(written['ok'], true, reason: written.toString());
      final read = await call('novel_read_lines', chapter);
      expect(read['text'], contains('最后一盏灯'));
      final game = await call('studio_workbench', {
        'action': 'create',
        'kind': 'game',
        'name': '灯塔来信',
      });
      final target = {'project_id': game['project_id']};
      final before = await call('game_read', target);
      expect(before['revision'], game['revision']);
      final edit = {
        ...target,
        'revision': before['revision'],
        'reason': '添加开局与两个选择',
        'ops': [
          {'path': '/entry', 'value': 'pier'},
          {
            'path': '/scenes',
            'value': [
              {
                'id': 'pier',
                'title': '码头',
                'body': read['text'],
                'choices': [
                  {'label': '点灯', 'target': 'lit'},
                  {'label': '等待', 'target': 'dark'},
                ],
              },
              {'id': 'lit', 'title': '归来', 'body': '船靠岸了。', 'choices': []},
              {'id': 'dark', 'title': '黎明', 'body': '雾散了。', 'choices': []},
            ],
          },
        ],
      };
      expect((await call('game_edit', edit))['playable'], true);
      final check = await call('game_check', target);
      expect(check['blockers'], isEmpty);
      expect(check['endings'], hasLength(2));
      for (final (index, end) in ['lit', 'dark'].indexed) {
        final trial = await call('game_trial', {
          ...target,
          'steps': [
            {'id': '$index'},
          ],
        });
        expect(trial['node'], end);
      }
      expect(library.trials(game['project_id']), isEmpty);
      expect(library.draft(sibling.id).scenes, isEmpty);
      expect((await call('game_edit', edit))['code'], 'conflict');
      expect((await call('game_read'))['code'], 'invalid_args');
      expect(
        (await call('game_trial', {...target, 'mode': 'blind'}))['code'],
        'disabled',
      );
      expect(opened, isEmpty);
      await call('studio_workbench', {
        'action': 'open',
        'page': 'text.workshop',
        ...target,
      });
      expect(container.read(gameProjectIdProvider), game['project_id']);
      await call('studio_workbench', {
        'action': 'open',
        'page': 'text.writing',
        ...author,
        'active_book': '',
      });
      expect(
        (await call('novel_read_lines', chapter))['code'],
        'target_changed',
      );
      await call('studio_workbench', {
        'action': 'open',
        'page': 'image.generation',
      });
      expect(opened, ['text.workshop', 'text.writing', 'image.generation']);
      expect((await call('studio_context'))['native'], true);
      expect((await list('games'))['games'], hasLength(2));
      final inventory = await list('writing');
      expect(inventory, isNot(contains('games')));
      expect(inventory['selection']['active_book'], '');
      expect(inventory['selection']['books'], contains('长夜'));
      final reopen = {'action': 'open', 'page': 'text.writing', ...selected};
      expect(
        (await call('studio_workbench', {
          ...reopen,
          'active_book': '未知作品',
        }))['code'],
        'invalid_args',
      );
      expect(opened.last, 'image.generation');
      expect((await call('studio_workbench', reopen))['active_book'], '长夜');
      expect((await call('novel_read_lines', chapter))['text'], read['text']);
      final tasks = controller.heldRuntimes.where(
        (r) => r.external?.project == studioTarget,
      );
      expect(tasks, hasLength(1));
      expect(tasks.single.workspace.id, studioTarget.id);
      expect(
        (await store.listChats(
          original,
        )).where((chat) => chat.id == tasks.single.chat.id),
        isEmpty,
      );
      expect(
        tasks.single.external!.calls.map((c) => c.name),
        containsAll(['game_edit', 'novel_write_file', 'studio_context']),
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('global permissions and target boundaries survive reconnects', () async {
    final wrong = await request('call', {
      'name': 'studio_workbench',
      'arguments': {},
    });
    expect(wrong['code'], 'unknown_tool');
    final wrongHome = await request('session', {
      'project': studioTarget.toJson(),
      'workspace_id': controller.selectedWorkspace!.id,
    });
    expect(wrongHome['code'], 'target_changed');
    final opened = await request('session', {'project': studioTarget.toJson()});
    sessionId = opened['result']['session_id'];
    expect(opened['result']['workspace_id'], 'studio');
    expect(opened['result'], isNot(contains('guidance')));
    expect(
      opened['result']['tools'],
      containsAll([
        'studio_context',
        'game_read',
        'novel_status',
        'studio_workbench',
      ]),
    );
    expect(
      (await request('session', {
        'session_id': sessionId,
        'workspace_id': 'studio',
      }))['code'],
      'target_changed',
    );
    expect(
      (await request('skills'))['result']['skills'].single['key'],
      'builtin/test',
    );
    await store.patchSettings({'permissionMode': 'readonly'});
    Future<Map> run(Map args) =>
        request('call', {'name': 'studio_workbench', 'arguments': args});
    expect(
      (await run({'section': 'games'}))['result']['details']['games'],
      isEmpty,
    );
    final create = {'action': 'create', 'kind': 'game', 'name': '航线'};
    expect((await run(create))['result']['details']['code'], 'readonly');
    expect(
      (await run({
        'action': 'open',
        'page': 'text.workshop',
      }))['result']['details']['code'],
      'readonly',
    );
    expect(
      (await request('call', {
        'name': 'generation_run',
        'arguments': {},
      }))['code'],
      'external_generation_disabled',
    );
    await store.patchSettings({'permissionMode': 'ask'});
    final result = run(create);
    final questions = container.read(naiAgentQuestionsProvider);
    await until(() => questions.forChat(sessionId).isNotEmpty);
    final gate = questions.forChat(sessionId).single;
    questions.answer(gate.id, {'approve': gate.questions.single.options.last});
    expect((await result)['result']['details']['code'], 'denied');
    expect(container.read(workLibraryProvider).drafts(), isEmpty);
  });

  test(
    'project CLI checks the active book and queues changes for review',
    () async {
      final service = container.read(writingStudioServiceProvider);
      final a = await service.createProject(
        name: 'A',
        kind: WritingProjectKind.singleBook,
      );
      final b = await service.createProject(
        name: 'B',
        kind: WritingProjectKind.singleBook,
      );
      const path = '正文/01_开篇.md';
      await service.writeTextFile(a, path, '初稿');
      await service.saveRegistry(projects: [a, b], activeProjectId: a.id);
      final writer = container.read(writingStudioControllerProvider.notifier);
      await writer.ensureLoaded();
      final target = (
        scope: 'writing',
        id: a.id,
        world: container.read(writingStudioControllerProvider).activeWorld,
      );
      expect((await projectCli(target, 'novel_status'))['ok'], true);
      final read = await projectCli(target, 'novel_read_lines', {'path': path});
      final edit = {
        'path': path,
        'replacement': '改稿',
        'start_line': 1,
        'end_line': 1,
        'version': read['version'],
      };
      expect(
        (await projectCli(target, 'novel_edit_lines', edit))['status'],
        'pending_diff_approval',
      );
      expect(await service.readTextFile(a, path), '初稿');
      expect(
        container
            .read(writingStudioControllerProvider)
            .proposals
            .single
            .newContent
            .trim(),
        '改稿',
      );
      expect(
        (await projectCli(target, 'novel_write_file', {
          'path': '正文/B/01_误写.md',
          'content': '跳过',
        }))['code'],
        'wrong_book',
      );
      await service.writeTextFile(a, path, '作者手改');
      expect(
        (await projectCli(target, 'novel_edit_lines', edit))['code'],
        'conflict',
      );
      expect(
        (await projectCli(target, 'novel_write_file', {
          'path': path,
          'content': '覆盖',
        }))['code'],
        'file_exists',
      );
      expect(await service.readTextFile(a, path), '作者手改');
      expect(
        (await projectCli(target, 'novel_write_file', {
          'path': '正文/02_夜航.md',
          'content': '出港',
        }))['ok'],
        true,
      );
      await writer.selectProject(b.id);
      expect(
        (await projectCli(target, 'novel_status'))['code'],
        'target_changed',
      );
      expect(executed, 0);
    },
  );

  test(
    'game CLI binds the draft and checks author revisions without opening image tools',
    () async {
      final library = container.read(workLibraryProvider);
      final draft = GameProject.blank('海岛');
      final other = GameProject.blank('另一份');
      library.saveDraft(draft);
      library.saveDraft(other);
      final target = (scope: 'game', id: draft.id, world: '');
      final overview = await projectCli(target, 'game_read');
      final edit = {
        'revision': overview['revision'],
        'reason': '微调',
        'ops': [
          {'path': '/notes', 'value': '潮水'},
        ],
      };
      await projectCli(target, 'game_edit', edit);
      expect(library.draft(draft.id).notes, '潮水');
      expect(library.draft(other.id).notes, isEmpty);
      expect((await projectCli(target, 'game_edit', edit))['code'], 'conflict');
      expect(
        (await projectCli(target, 'game_trial', {'mode': 'blind'}))['code'],
        'disabled',
      );
      expect(executed, 0);
      expect(opens, 0);
    },
  );

  test(
    'project session blocks cross-tool calls, wrong resumes and readonly writes',
    () async {
      const target = (scope: 'game', id: 'local', world: '');
      final opened = (await request('session', {
        'project': target.toJson(),
      }))['result'];
      sessionId = opened['session_id'];
      expect(opened['tools'], isNot(contains('game_delegate')));
      expect(opened, isNot(contains('guidance')));
      expect(
        (await request('session', {'session_id': sessionId}))['code'],
        'target_changed',
      );
      expect((await request('skills'))['code'], 'unknown_tool');
      expect(
        (await request('call', {
          'name': 'prompt_update',
          'arguments': {},
        }))['code'],
        'unknown_tool',
      );
      await store.patchSettings({'permissionMode': 'readonly'});
      expect(
        (await request('call', {
          'name': 'game_edit',
          'arguments': {},
        }))['result']['details']['code'],
        'readonly',
      );
    },
  );

  test('CLI session open and status use the same saved session', () async {
    final session = File('${root.path}/task.json');
    for (final action in ['open', 'status']) {
      final result = await Process.run(agentTestNode, [
        File('tool/nai_agent/external-mcp.mjs').absolute.path,
        '--discovery',
        server.discoveryFile.path,
        '--session-file',
        session.path,
        '--call',
        'studio_session',
        '--args',
        jsonEncode({'action': action}),
      ]);
      expect(result.exitCode, 0, reason: result.stderr);
      final response = jsonDecode(result.stdout)['content'].single;
      expect(
        jsonDecode(response['text'])['session_id'],
        jsonDecode(session.readAsStringSync())['session_id'],
      );
    }
  });

  test(
    'CLI tools reuse the persisted logical session without credentials',
    () async {
      final sessionFile = File('${root.path}/cli-session.json');
      final arguments = File('${root.path}/arguments.json')
        ..writeAsStringSync(jsonEncode(promptSetInput()));
      final invalidFirst = await Process.run(agentTestNode, [
        File('tool/nai_agent/external-mcp.mjs').absolute.path,
        '--client',
        'CLI tools',
        '--discovery',
        server.discoveryFile.path,
        '--session-file',
        sessionFile.path,
        '--summary',
        'CLI task',
        '--call',
        'studio_context',
        '--args',
        '{broken',
      ]);
      expect(invalidFirst.exitCode, isNonZero);
      expect(sessionFile.existsSync(), isFalse);
      String? previous;
      for (final name in ['studio_context', 'prompt_set']) {
        final result = await Process.run(agentTestNode, [
          File('tool/nai_agent/external-mcp.mjs').absolute.path,
          '--client',
          'CLI tools',
          '--discovery',
          server.discoveryFile.path,
          '--session-file',
          sessionFile.path,
          '--summary',
          'CLI task',
          '--call',
          name,
          '--args',
          name == 'prompt_set' ? arguments.path : '{"scope": "summary"}',
        ]);
        expect(result.exitCode, 0, reason: result.stderr as String);
        expect(result.stderr, isEmpty);
        final output = jsonDecode(result.stdout as String) as Map;
        expect(output['isError'], isNot(true));
        if (previous == null) {
          expect(output['studio_guidance']['text'], contains('builtin/test'));
        } else {
          expect(output, isNot(contains('studio_guidance')));
        }
        final session = jsonDecode(sessionFile.readAsStringSync()) as Map;
        expect(
          session.keys,
          unorderedEquals(['session_id', 'workspace_id', 'client']),
        );
        expect(sessionFile.readAsStringSync(), isNot(contains(server.secret)));
        if (previous != null) expect(session['session_id'], previous);
        previous = session['session_id'] as String;
      }
      final runtime = controller.heldRuntimes.firstWhere(
        (r) => r.chat.id == previous,
      );
      expect(runtime.external!.calls, hasLength(2));
      expect(runtime.client, isNull);
    },
  );
  test(
    'closing during execution reports the completed result without reopening',
    () async {
      final complete = Completer<void>();
      slow = (args, token) async {
        await complete.future;
        token.check();
        return naiAgentTextResult({'ok': true});
      };
      final response = request('call', {
        'name': 'settings_update',
        'arguments': {},
      });
      await until(() => executed == 1);
      final runtime = getRuntime();
      expect(runtime.external!.unread, isFalse);
      await container.read(naiAgentWindowControllerProvider).close();
      complete.complete();
      await response;
      expect(opens, 1);
      expect(controller.settings.panelExpanded, isFalse);
      expect(runtime.external!.unread, isTrue);
      expect(runtime.external!.notice!.isError, isFalse);
      expect(runtime.external!.notice!.title, isNull);
    },
  );
  test(
    'permission failures notify with an error and cancelled work does not claim an update',
    () async {
      await store.patchSettings({'permissionMode': 'readonly'});
      await request('call', {'name': 'settings_update', 'arguments': {}});
      final runtime = getRuntime();
      expect(runtime.external!.notice!.isError, isTrue);
      await controller.showExternal(runtime);
      await store.patchSettings({'permissionMode': 'auto'});
      slow = (args, token) async {
        await token.whenCancelled;
        token.check();
        return {};
      };
      final response = request('call', {
        'name': 'settings_update',
        'arguments': {},
      });
      await until(() => executed == 1);
      await controller.stop();
      await response;
      expect(runtime.external!.notice, isNull);
    },
  );
  test(
    'native paid cancellation and partial failures keep their actual outcome',
    () async {
      controller.selected!.composer = const AgentComposerState(
        text: 'Keep input',
      );
      for (final details in [
        {'status': 'cancelled'},
        {'ok': false, 'cancelled': true},
        {
          'ok': false,
          'error': 'native_gallery_failed',
          'applied_fields': ['favorite'],
        },
      ]) {
        slow = (args, token) async => naiAgentTextResult(details);
        final response = await request('call', {
          'name': 'settings_update',
          'arguments': {},
        });
        expect(response['result']['isError'], isNot(true));
        expect(
          response['result']['structuredContent']['outcome'],
          details['error'] != null ? 'partial' : 'cancelled',
        );
        if (details['error'] != null) {
          expect(getRuntime().external!.notice!.isError, isTrue);
        } else {
          expect(getRuntime().external!.notice, isNull);
          expect(getRuntime().external!.unread, isFalse);
        }
      }
    },
  );
  for (final global in [false, true]) {
    test(
      'real stdio MCP reaches authenticated native card persistence without Pi (global: $global)',
      () async {
        final process = await Process.start(agentTestNode, [
          File('tool/nai_agent/external-mcp.mjs').absolute.path,
          '--client',
          'CLI test',
          '--discovery',
          server.discoveryFile.path,
          if (global) ...['--target', 'studio'],
        ]);
        Map<String, dynamic> business(String name, Map args) {
          final call = {'name': name, 'arguments': args};
          return global ? {'name': 'studio_call', 'arguments': call} : call;
        }

        final lines = StreamIterator(
          process.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter()),
        );
        final errors = process.stderr.transform(utf8.decoder).join();
        Future<Map> rpc(int id, String method, [Map args = const {}]) async {
          process.stdin.writeln(
            jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'method': method,
              'params': args,
            }),
          );
          return jsonDecode(
                await lines.next.timeout(const Duration(seconds: 20)),
              )
              as Map;
        }

        try {
          final init = await rpc(1, 'initialize');
          expect(init['result']['capabilities']['tools'], isNotNull);
          expect(init['result']['instructions'], contains('studio_session'));
          expect(
            init['result']['instructions'],
            global ? isNot(contains('builtin/test')) : contains('builtin/test'),
          );
          final list = await rpc(2, 'tools/list');
          final tools = list['result']['tools'] as List;
          expect(tools, hasLength(global ? 4 : 30));
          if (global) {
            expect(
              init['result']['instructions'],
              contains('studio_workbench'),
            );
            final create = await rpc(7, 'tools/call', {
              'name': 'studio_workbench',
              'arguments': {'action': 'create', 'kind': 'game', 'name': '星光码头'},
            });
            final read = await rpc(
              8,
              'tools/call',
              business('game_read', {
                'project_id': create['result']['details']['project_id'],
              }),
            );
            final skills = await rpc(
              9,
              'tools/call',
              business('studio_skills', {}),
            );
            expect(
              skills['result']['content'].single['text'],
              contains('builtin/test'),
            );
            expect(read['result']['isError'], isNot(true));
            expect(
              read['result']['details']['revision'],
              create['result']['details']['revision'],
            );
          }
          expect(
            tools.map((tool) => tool['name']),
            isNot(contains('generation_run')),
          );
          expect(
            tools.map((tool) => tool['name']),
            contains(global ? 'studio_call' : 'online_gallery'),
          );
          final card = await rpc(
            3,
            'tools/call',
            business('prompt_set', promptSetInput()),
          );
          expect(card['result']['isError'], isNot(true));
          expect(card['result']['structuredContent']['set_id'], isNotEmpty);
          final external = controller.heldRuntimes.firstWhere(
            (r) => r.chat.externalClient == 'CLI test',
          );
          expect(external.client, isNull);
          expect(external.external!.calls, hasLength(global ? 3 : 1));
          final inventory = await rpc(4, 'resources/list');
          expect(inventory['result']['resources'], hasLength(global ? 6 : 1));
          final skill = await rpc(5, 'resources/read', {
            'uri': global
                ? 'studio://guide/game'
                : 'nai-skill:///builtin%2Ftest?path=reference.md',
          });
          expect(
            skill['result']['contents'][0]['text'],
            global ? contains('game_edit') : 'Reference text',
          );
          slow = (args, token) async {
            await token.whenCancelled;
            token.check();
            return {};
          };
          process.stdin.writeln(
            jsonEncode({
              'jsonrpc': '2.0',
              'id': 6,
              'method': 'tools/call',
              'params': business('settings_update', {}),
            }),
          );
          await until(() => executed == 2);
          process.stdin.writeln(
            jsonEncode({
              'jsonrpc': '2.0',
              'method': 'notifications/cancelled',
              'params': {'requestId': 6},
            }),
          );
          final cancelled =
              jsonDecode(await lines.next.timeout(const Duration(seconds: 10)))
                  as Map;
          expect(cancelled['id'], 6);
          expect(cancelled['result']['isError'], isTrue);
          expect(cancelled['result']['structuredContent']['code'], 'cancelled');
        } finally {
          await process.stdin.close();
          await process.exitCode.timeout(const Duration(seconds: 10));
          await lines.cancel();
          expect(await errors, isEmpty);
        }
      },
    );
  }
}
