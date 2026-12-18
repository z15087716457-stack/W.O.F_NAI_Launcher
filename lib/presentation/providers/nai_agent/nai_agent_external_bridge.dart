import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../../../core/krita/bridge_agent_service.dart';
import '../../../core/krita/bridge_session.dart';
import '../../../core/krita/krita_bridge_models.dart';
import '../../../core/krita/krita_bridge_server.dart';
import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/nai_agent/external_access.dart';
import '../../../core/nai_agent/external_session.dart';
import '../../../core/nai_agent/generation_tools.dart';
import '../../../core/nai_agent/studio_result.dart';
import '../../../core/nai_agent/tool_catalog.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/services/nai_agent/agent_workspace_store.dart';
import 'external_project_tools.dart';
import 'external_workbench.dart';
import 'nai_agent_questions.dart';
import 'nai_agent_skills_provider.dart';
import 'nai_agent_studio_provider.dart';
import 'nai_agent_window_controller.dart';
import 'nai_agent_workspace_controller.dart';
import 'nai_agent_workspace_provider.dart';

/// Uses the existing authenticated loopback bridge; never starts a model.
class NaiAgentExternalBridge implements BridgeAgentService {
  NaiAgentExternalBridge(this.ref, this.server);
  final Ref ref;
  final KritaBridgeServer server;
  final _sessions = <String, AgentChatRuntime>{};
  bool _closed = false;
  // Retain the initialized owner for disconnect/shutdown, even after Ref disposal.
  late final NaiAgentWorkspaceController controller = ref.read(
    naiAgentControllerProvider,
  );

  @override
  Future<void> handle(BridgeRequest request) async {
    final message = request.message as KritaAgentMessage;
    try {
      if (_closed || !request.client.isAgent) {
        throw const NaiAgentToolError(
          'unauthorized',
          'An authenticated Agent client is required',
        );
      }
      await controller.ready;
      if (!const {'cancel', 'end'}.contains(message.operation) &&
          !(await controller.store.readSettings()).studioMcpEnabled) {
        throw const NaiAgentToolError(
          'disabled',
          'Studio business tools are disabled',
        );
      }
      _checkClient(request.client);
      final result = await _dispatch(request.client, message);
      server.send({'type': 'agent_result', 'id': message.id, 'result': result});
    } on NaiAgentToolError catch (error) {
      server.send({'type': 'error', 'id': message.id, ...error.toJson()});
    } on FormatException catch (error) {
      server.send({
        'type': 'error',
        'id': message.id,
        'code': 'invalid_request',
        'message': error.message,
      });
    }
  }

  String? _string(Map<String, dynamic> value, String key) {
    final field = value[key];
    if (field == null) return null;
    if (field is! String || field.trim().isEmpty) {
      throw FormatException('Invalid $key');
    }
    return field;
  }

  void _checkClient(BridgeClient client) {
    if (_closed ||
        !server.allowAgent ||
        !server.session.clients.any((c) => c.id == client.id)) {
      throw const NaiAgentToolError(
        'disconnected',
        'External client disconnected',
      );
    }
  }

  AgentChatRuntime _owned(BridgeClient client, Map<String, dynamic> args) {
    final runtime = _sessions[_string(args, 'session_id')];
    if (runtime == null || !runtime.external!.connections.contains(client.id)) {
      throw const NaiAgentToolError(
        'session_missing',
        'Open or resume this external session first',
      );
    }
    return runtime;
  }

  static final _imageTools = naiAgentToolNames
      .where(
        (name) => !const {
          'read',
          'write',
          'edit',
          'bash',
          'generation_run',
        }.contains(name),
      )
      .toSet();

  static final _studioTools = {
    ..._imageTools,
    ...externalWritingTools,
    ...externalGameTools,
    'studio_workbench',
  };

  static Set<String> _tools(ExternalProject? project) =>
      switch (project?.scope) {
        'studio' => _studioTools,
        'writing' => externalWritingTools,
        'game' => externalGameTools,
        _ => _imageTools,
      };

  Future<Map<String, dynamic>> _dispatch(
    BridgeClient client,
    KritaAgentMessage message,
  ) async {
    final args = message.payload;
    if (message.operation == 'guidance') {
      if (externalProject(args['project']) != null) return {'enabled': false};
      final workspaceId =
          _string(args, 'workspace_id') ?? controller.selectedWorkspace!.id;
      final workspace = controller.workspaces
          .where((w) => w.id == workspaceId)
          .firstOrNull;
      if (workspace == null) {
        throw const NaiAgentToolError(
          'workspace_missing',
          'Studio workspace not found',
        );
      }
      final guidance = await _guidance(
        await controller.store.getWorkspace(workspace.id),
      );
      return {'enabled': guidance != null, ...?guidance};
    }
    if (message.operation == 'session') {
      final project = externalProject(args['project']);
      final requested = _string(args, 'workspace_id');
      if (project == studioTarget &&
          requested != null &&
          requested != studioTarget.id) {
        throw const NaiAgentToolError(
          'target_changed',
          'Use the Studio workspace for global tasks.',
        );
      }
      final workspaceId = project == studioTarget
          ? studioTarget.id
          : requested ?? controller.selectedWorkspace!.id;
      final runtime = await controller.openExternal(
        project: project,
        workspaceId: workspaceId,
        client: client.name,
        sessionId: _string(args, 'session_id'),
        summary: _string(args, 'summary') ?? client.name,
      );
      _checkClient(client);
      final session = runtime.external!;
      if (session.connections.isNotEmpty &&
          !session.connections.contains(client.id)) {
        throw const NaiAgentToolError(
          'busy',
          'This session is attached to another connection',
        );
      }
      session.connections.add(client.id);
      _sessions[runtime.chat.id] = runtime;
      runtime.disconnectExternal = () async {
        final ids = session.connections.toList();
        session.connections.clear();
        _cancel(runtime);
        controller.externalChanged(runtime);
        for (final id in ids) {
          await server.disconnectClient(id);
        }
      };
      controller.externalChanged(runtime);
      final guidance = project == null
          ? await _guidance(
              await controller.store.getWorkspace(runtime.workspace.id),
            )
          : null;
      return {
        'session_id': runtime.chat.id,
        'workspace_id': workspaceId,
        'client': client.name,
        'connected': true,
        if (project != null) 'project': project.toJson(),
        'tools': _tools(project).toList(),
        if (guidance != null) 'guidance': guidance,
      };
    }
    final runtime = _owned(client, args);
    if (message.operation == 'end') {
      _cancel(runtime);
      runtime.external!.connections.remove(client.id);
      controller.externalChanged(runtime);
      return {'connected': false, 'session_id': runtime.chat.id};
    }
    if (message.operation == 'cancel') {
      final id = _string(args, 'call_id');
      if (id == null) {
        _cancel(runtime);
      } else {
        runtime.externalCalls[id]?.cancel();
      }
      return {'cancelled': true};
    }
    if (message.operation == 'skills' || message.operation == 'skill_read') {
      if (runtime.external!.project != null &&
          runtime.external!.project != studioTarget) {
        throw const NaiAgentToolError(
          'unknown_tool',
          'Image skills are not part of this project',
        );
      }
      final skills = await _activeSkills(runtime.workspace.id);
      if (message.operation == 'skills') {
        final settings = await controller.store.readSettings();
        return {
          'skills': [for (final skill in skills) _skillJson(skill)],
          if (runtime.external!.project == studioTarget &&
              settings.externalGuidance)
            'instructions': naiAgentExternalInstructions(
              settings,
              runtime.workspace,
              automaticSkills: _automaticKeys(skills),
            ),
        };
      }
      final key = _string(args, 'key');
      final skill = skills.where((s) => s.key == key).firstOrNull;
      if (skill == null) {
        throw const NaiAgentToolError(
          'skill_missing',
          'Skill is unavailable or disabled',
        );
      }
      final path =
          _string(args, 'path') ??
          p.relative(skill.file, from: skill.directory);
      return {
        'key': key,
        'path': path,
        'text': await readExternalSkill(skill.directory, path),
      };
    }
    return _call(client, runtime, message);
  }

  Future<List<NaiAgentSkill>> _activeSkills(String workspaceId) async {
    final inventory = await ref.read(
      naiAgentSkillsProvider(workspaceId).future,
    );
    return inventory.skills
        .where((s) => s.enabled && s.state == 'active')
        .toList();
  }

  Map<String, dynamic> _skillJson(NaiAgentSkill skill) => {
    'key': skill.key,
    'name': skill.name,
    'description': skill.description,
    'mode': skill.mode,
    'source': skill.source,
  };

  Map<String, String> _automaticKeys(List<NaiAgentSkill> skills) => {
    for (final skill in skills)
      if (skill.mode == 'auto') skill.name: skill.key,
  };

  Future<Map<String, dynamic>?> _guidance(AgentWorkspace workspace) async {
    final settings = await controller.store.readSettings();
    if (!settings.externalGuidance) return null;
    final skills = await _activeSkills(workspace.id);
    return {
      'instructions': naiAgentExternalInstructions(
        settings,
        workspace,
        automaticSkills: _automaticKeys(skills),
      ),
      'skills': [for (final skill in skills) _skillJson(skill)],
    };
  }

  static bool _producesCard(
    String name,
    Map<String, dynamic> args,
    Map<String, dynamic> result,
  ) {
    final details = result['details'];
    return name == 'prompt_set' &&
        args['action'] != 'read' &&
        result['isError'] != true &&
        details is Map &&
        details['ok'] != false &&
        details['set_id'] is String;
  }

  /// A new card is worth showing even after the panel was closed by hand; a
  /// busy internal chat stays selected and the external session is marked.
  Future<void> _revealCard(AgentChatRuntime runtime) async {
    runtime.external!.revealed = true;
    final current = controller.selected;
    final keepCurrent =
        current != null &&
        current != runtime &&
        (current.running ||
            current.composer.text.isNotEmpty ||
            current.composer.attachments.isNotEmpty);
    if (!keepCurrent && current != runtime) {
      await controller.showExternal(runtime);
    }
    if (!controller.settings.panelExpanded) {
      await ref.read(naiAgentWindowControllerProvider).open();
    }
  }

  Future<void> _reveal(AgentChatRuntime runtime) async {
    final session = runtime.external!;
    session.unread =
        controller.selected != runtime || !controller.settings.panelExpanded;
    if (session.unread) {
      session.unreadAt = DateTime.now().millisecondsSinceEpoch;
    }
    if (session.revealed) {
      controller.externalChanged(runtime);
      return;
    }
    session.revealed = true;
    final current = controller.selected;
    if (current != null &&
        current != runtime &&
        (current.running ||
            current.composer.text.isNotEmpty ||
            current.composer.attachments.isNotEmpty)) {
      controller.externalChanged(runtime);
      return;
    }
    await controller.showExternal(runtime);
    await ref.read(naiAgentWindowControllerProvider).open();
    session.unread = false;
    controller.externalChanged(runtime);
  }

  Future<Map<String, dynamic>> _call(
    BridgeClient client,
    AgentChatRuntime runtime,
    KritaAgentMessage message,
  ) async {
    final payload = message.payload;
    final requested = _string(payload, 'name');
    final project = runtime.external!.project;
    final global = project == studioTarget;
    final raw = payload['arguments'];
    if (raw is! Map<String, dynamic>) {
      throw const FormatException('arguments must be an object');
    }
    final name = requested == null
        ? null
        : canonicalStudioTool(requested, raw['action']);
    final enabled = _tools(project);
    final legacyJob =
        name == 'image_tool' &&
        const {'status', 'cancel'}.contains(raw['action']) &&
        enabled.containsAll({'image_local', 'image_cloud'});
    if ((project == null || global) && name == 'generation_run') {
      throw const NaiAgentToolError(
        'external_generation_disabled',
        'Start generation manually in Studio',
      );
    }
    if (name == null || (!legacyJob && !enabled.contains(name))) {
      throw const NaiAgentToolError(
        'unknown_tool',
        'Only the enabled Studio business tool group is available',
      );
    }
    final imageCall = legacyJob || _imageTools.contains(name);
    if (runtime.externalCalls.isNotEmpty) {
      throw const NaiAgentToolError(
        'busy',
        'Wait for this session tool to finish',
      );
    }
    final access = externalToolAccess(name, raw);
    if (access == ExternalToolAccess.confirmation) {
      throw const NaiAgentToolError(
        'external_generation_disabled',
        'Direct NAI generation via external bridges is disabled; edit the draft or prompt sets and trigger generation manually in Studio.',
      );
    }
    final mode = (await controller.store.readSettings()).permissionMode;
    // No await between this ownership check and registration. The external
    // session may have been disconnected or started another call meanwhile.
    _checkClient(client);
    if (_owned(client, payload) != runtime ||
        runtime.externalCalls.isNotEmpty) {
      throw const NaiAgentToolError('busy', 'The session changed or is busy');
    }
    final token = NaiAgentCancellation(
      requestId: 'external:${message.id}',
      callId: message.id,
      external: true,
      accessScope: jsonEncode([
        runtime.workspace.id,
        runtime.chat.id,
        client.name,
        mode,
      ]),
    );
    final call = ExternalAgentCall(
      id: message.id,
      name: name,
      arguments: raw,
      startedAt: DateTime.now().millisecondsSinceEpoch,
    );
    runtime.external!.calls.add(call);
    runtime.externalCalls[call.id] = token;
    runtime.executingTools[call.id] = {'toolName': name, 'args': raw};
    runtime.running = true;
    try {
      await controller.saveExternal(runtime);
      if (access != ExternalToolAccess.read && mode == 'readonly') {
        throw const NaiAgentToolError(
          'readonly',
          'Read-only mode blocks this operation',
        );
      }
      final approval =
          access != ExternalToolAccess.read &&
          (mode == 'ask' ||
              mode == 'auto' && access == ExternalToolAccess.danger);
      if (approval ||
          imageCall &&
              (access != ExternalToolAccess.read || name == 'ask_user')) {
        await _reveal(runtime);
      }
      if (approval) {
        final l = currentL10n;
        final preview = jsonEncode(raw).replaceAllMapped(
          RegExp(r'[\u202a-\u202e\u2066-\u2069]'),
          (m) => '\\u${m[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}',
        );
        if (preview.length > 64000) {
          throw const NaiAgentToolError(
            'too_large',
            'Split this tool call for review',
          );
        }
        final answer = await ref
            .read(naiAgentQuestionsProvider)
            .ask(
              runtime.workspace.id,
              runtime.chat.id,
              {
                'questions': [
                  {
                    'id': 'approve',
                    'question':
                        '${l.ag_externalApproval}: ${client.name} · $name\n$preview',
                    'options': [l.ag_externalAllow, l.ag_externalDeny],
                    'allowCustom': false,
                  },
                ],
              },
              token,
              toolApproval: true,
            );
        final details = answer['details'] as Map;
        if (((details['answers'] as List).first as Map)['answer'] !=
            l.ag_externalAllow) {
          throw const NaiAgentToolError(
            'denied',
            'The user did not approve this operation',
          );
        }
      }
      token.check();
      _checkClient(client);
      final settings = await controller.store.readSettings();
      if (!settings.studioMcpEnabled || settings.permissionMode != mode) {
        throw const NaiAgentToolError(
          'permissions_changed',
          'Settings changed; retry with the current permissions',
        );
      }
      if (name == 'studio_workbench') {
        call.result = naiAgentTextResult(
          await externalWorkbench(ref, raw, token),
        );
      } else if (global && !imageCall) {
        final args = Map.of(raw);
        final target = workbenchTarget(name, args);
        call.result = await executeExternalProject(
          ref,
          target,
          name,
          args,
          token,
        );
      } else if (project != null && !global) {
        call.result = await executeExternalProject(
          ref,
          project,
          name,
          raw,
          token,
        );
      } else if (name == 'ask_user') {
        call.result = await ref
            .read(naiAgentQuestionsProvider)
            .ask(runtime.workspace.id, runtime.chat.id, raw, token);
      } else {
        final studio = ref.read(naiAgentStudioFactoryProvider)(
          runtime.workspace.directory,
          runtime.workspace.agentDirectory,
          true,
          owner: NaiAgentConversationOwner(
            runtime.workspace.id,
            runtime.chat.id,
          ),
        );
        call.result = await studio.execute(name, raw, token);
        if (_producesCard(name, raw, call.result!)) {
          try {
            await _revealCard(runtime);
          } catch (_) {
            // The card is already persisted; showing it is best effort.
          }
        }
      }
    } on NaiAgentToolError catch (error) {
      final failure = imageCall ? studioError(error) : error.toJson();
      call.result = {
        ...naiAgentTextResult(failure),
        if (imageCall) 'structuredContent': failure,
        'isError': true,
      };
    } catch (_) {
      final failure = {
        if (imageCall)
          'outcome': access == ExternalToolAccess.read ? 'failed' : 'unknown',
        'code': 'tool_failed',
        'message':
            'Studio tool failed. Check the target before any new attempt.',
      };
      call.result = {
        ...naiAgentTextResult(failure),
        if (imageCall) 'structuredContent': failure,
        'isError': true,
      };
    } finally {
      call.finishedAt = DateTime.now().millisecondsSinceEpoch;
      runtime.externalCalls.remove(call.id);
      runtime.executingTools.remove(call.id);
      runtime.running = runtime.externalCalls.isNotEmpty;
      if (access != ExternalToolAccess.read && call.result != null) {
        controller.externalResult(runtime, call);
      }
      await controller.saveExternal(runtime);
    }
    // The local call owns rollback and UI details. Only expose the public MCP result.
    final result = call.result!;
    if (!imageCall) return result;
    return {
      for (final key in ['content', 'structuredContent', 'isError'])
        if (result.containsKey(key)) key: result[key],
    };
  }

  void _cancel(AgentChatRuntime runtime) {
    for (final token in runtime.externalCalls.values) {
      token.cancel();
    }
  }

  @override
  void disconnected(BridgeClient client) {
    for (final runtime in _sessions.values) {
      if (!runtime.external!.connections.remove(client.id)) continue;
      _cancel(runtime);
      controller.externalChanged(runtime);
    }
  }

  @override
  void close() {
    _closed = true;
    for (final runtime in _sessions.values) {
      _cancel(runtime);
      runtime.external!.connections.clear();
      controller.externalChanged(runtime);
    }
    _sessions.clear();
  }
}
