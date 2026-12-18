import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../core/nai_agent/node_runtime_environment.dart';
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/nai_agent/mcp_config.dart';
import '../../../core/nai_agent/settings_tools.dart';
import '../../../core/storage/secure_storage_service.dart';
import '../../../data/services/nai_agent/agent_snapshot_files.dart';
import '../../../data/services/nai_agent/agent_workspace_store.dart';
import 'nai_agent_workspace_provider.dart';
import 'nai_agent_skills_provider.dart';
import 'nai_agent_commands_provider.dart';

final naiAgentManagementProvider = Provider(NaiAgentManagement.new);

class _ManagementBlock extends FormatException {
  const _ManagementBlock(this.code, super.message);
  final String code;
}

/// Shared persistence for Settings and Pi's one deferred management entry.
class NaiAgentManagement {
  NaiAgentManagement(this.ref);
  final Ref ref;
  AgentWorkspaceStore get store => ref.read(naiAgentWorkspaceStoreProvider);

  Future<void> update(
    Map<String, dynamic> changes, {
    Map<String, dynamic>? expected,
    bool deferRuntime = false,
  }) async {
    if (ref.exists(naiAgentControllerProvider)) {
      final c = ref.read(naiAgentControllerProvider);
      await c.ready;
      await c.updateSettings(
        changes,
        expected: expected,
        deferRuntime: deferRuntime,
      );
    } else {
      final value = await store.patchSettingsChecked(
        changes,
        expected: expected,
      );
      ref.read(naiAgentUiPreferencesProvider).replace(value);
    }
  }

  void refresh({String? workspaceId}) {
    ref.read(naiAgentSkillRevisionProvider.notifier).state++;
    if (ref.exists(naiAgentControllerProvider)) {
      ref
          .read(naiAgentControllerProvider)
          .skillFilesChanged(workspaceId: workspaceId);
    }
  }

  Future<Map<String, dynamic>> mcpConfig(AgentMcpServer server) async {
    final text = await ref
        .read(secureStorageServiceProvider)
        .readAgentMcpConfig(server.configId);
    if (text == null) {
      throw StateError('MCP configuration missing: ${server.name}');
    }
    return {
      ...Map<String, dynamic>.from(jsonDecode(text) as Map),
      'enabled': server.enabled,
      'exposure': server.exposure,
    };
  }

  /// Config has been parsed at the form/tool boundary.
  Future<void> saveMcp(
    String name,
    Map<String, dynamic> config, {
    String? replacing,
    String? displayName,
  }) async {
    final current = await store.readSettings();
    final previous = current.mcpServers
        .where((s) => s.configId == replacing)
        .firstOrNull;
    if (replacing != null && previous == null) {
      throw StateError('MCP configuration changed while editing');
    }
    if (current.mcpServers.any(
      (s) =>
          s.configId != replacing &&
          s.name.replaceAll('-', '_') == name.replaceAll('-', '_'),
    )) {
      throw const FormatException('Duplicate MCP server name');
    }
    final secure = ref.read(secureStorageServiceProvider);
    final id = const Uuid().v4();
    await secure.saveAgentMcpConfig(id, jsonEncode(config));
    final server = AgentMcpServer(
      name: name,
      configId: id,
      transport: config.containsKey('url') ? 'http' : 'stdio',
      enabled: config['enabled'] != false,
      exposure: config['exposure'] as String? ?? 'codemode',
      displayName: displayName ?? previous?.displayName ?? '',
    );
    try {
      await update(
        {
          'mcpServers': [
            for (final item in current.mcpServers)
              if (item.configId != replacing) item.toJson(),
            server.toJson(),
          ],
        },
        expected: {
          'mcpServers': current.mcpServers.map((s) => s.toJson()).toList(),
        },
      );
    } catch (_) {
      await secure.deleteAgentMcpConfig(id);
      rethrow;
    }
    if (replacing != null) await secure.deleteAgentMcpConfig(replacing);
  }

  Future<void> configureMcp(
    String id, {
    bool? enabled,
    String? exposure,
    bool remove = false,
  }) async {
    if (id == 'nai_studio') {
      if (remove) {
        throw const FormatException(
          'Built-in tools can be disabled, not removed',
        );
      }
      await update({
        if (enabled != null) 'studioMcpEnabled': enabled,
        if (exposure != null) 'studioMcpExposure': exposure,
      });
      return;
    }
    final current = await store.readSettings();
    final server = current.mcpServers.firstWhere((s) => s.configId == id);
    await update(
      {
        'mcpServers': [
          for (final item in current.mcpServers)
            if (item.configId != id)
              item.toJson()
            else if (!remove)
              {
                ...item.toJson(),
                if (enabled != null) 'enabled': enabled,
                if (exposure != null) 'exposure': exposure,
              },
        ],
      },
      expected: {
        'mcpServers': current.mcpServers.map((s) => s.toJson()).toList(),
      },
    );
    if (remove) {
      await ref
          .read(secureStorageServiceProvider)
          .deleteAgentMcpConfig(server.configId);
    }
  }

  /// On-demand SDK utility, like list-skills; never starts an Agent or model.
  Future<Map<String, dynamic>> runSdk(
    Map<String, dynamic> input, {
    NaiAgentCancellation? cancellation,
  }) async {
    cancellation?.check();
    final paths = ref.read(naiAgentRuntimePathsProvider);
    final helper = Platform.isMacOS && input['resource'] == 'packages'
        ? 'package-process-group.mjs'
        : 'manage-resources.mjs';
    final directory = p.dirname(paths.host);
    final process = await Process.start(
      paths.node,
      [p.join(directory, helper)],
      workingDirectory: directory,
      environment: nodeRuntimeEnvironment(paths.node),
    );
    var finished = false;
    Future<void> stop() async {
      if (Platform.isWindows) {
        await Process.run('taskkill', ['/PID', '${process.pid}', '/T', '/F']);
      } else {
        process.kill();
      }
    }

    unawaited(
      cancellation?.whenCancelled.then((_) {
            if (!finished) unawaited(stop());
          }) ??
          Future<void>.value(),
    );
    unawaited(process.stderr.drain<void>());
    Map<String, dynamic>? result;
    try {
      process.stdin.writeln(jsonEncode(input));
      await process.stdin.close();
      await for (final line
          in process.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        final value = Map<String, dynamic>.from(jsonDecode(line) as Map);
        if (value['event'] == 'oauth') {
          await launchUrl(
            Uri.parse(value['url'] as String),
            mode: LaunchMode.externalApplication,
          );
        } else {
          result = value;
        }
      }
      final exit = await process.exitCode;
      finished = true;
      cancellation?.check();
      if (result?['error'] != null) {
        throw StateError(result!['error'] as String);
      }
      if (exit != 0 || result?['result'] == null) {
        throw StateError('Pi resource operation failed ($exit)');
      }
      return Map<String, dynamic>.from(result!['result'] as Map);
    } finally {
      if (!finished) await stop();
      finished = true;
    }
  }

  Future<Map<String, dynamic>> inspectMcp(
    String name,
    Map<String, dynamic> config,
    AgentWorkspace workspace, {
    String action = 'test',
    NaiAgentCancellation? cancellation,
  }) => runSdk({
    'resource': 'mcp',
    'action': action,
    'name': name,
    'config': config,
    'cwd': workspace.directory.absolute.path,
    'agentDir': workspace.agentDirectory.absolute.path,
  }, cancellation: cancellation);

  // Only the requested resource's contract goes into the conversation.
  static const _actions = {
    'skills': [
      'read',
      'create',
      'import',
      'enable',
      'disable',
      'update',
      'remove',
      'refresh',
    ],
    'extensions': ['read', 'add', 'enable', 'disable', 'remove', 'refresh'],
    'packages': ['read', 'install', 'uninstall', 'update', 'enable', 'disable'],
    'mcp': [
      'read',
      'status',
      'add',
      'update',
      'enable',
      'disable',
      'remove',
      'test',
      'reconnect',
      'login',
      'logout',
    ],
    'settings': ['read', 'update', 'refresh'],
    'instructions': ['read', 'update', 'refresh'],
    'templates': ['read', 'refresh'],
  };

  static const _usage = {
    'skills':
        'create takes name, import takes source folder. Use id for an existing copy. Only user folders can be removed. For file edits use refresh.',
    'extensions':
        'add takes an absolute source path. Use path as id for registered extensions. Removing a registration leaves the file in place.',
    'packages':
        'Provide source and scope. Uninstall affects all resources from that package.',
    'mcp':
        'add takes name and changes. Use id for existing servers. test checks initialization and tool listing only. Built-in nai_studio can be enabled, disabled or updated, never removed.',
    'settings':
        'Pass expected_version and changed values only. Permission mode is user-only.',
    'instructions':
        'Pass expected_version and changed values only. A null customSystemPrompt restores inheritance. Edit AGENTS.md with file tools.',
    'templates': 'Edit content with file tools and refresh.',
  };

  static Map<String, dynamic> _skillRow(NaiAgentSkill skill) => {
    'id': skill.key,
    'name': skill.name,
    'path': skill.file,
    'source': skill.source,
    'scope': skill.source == 'workspace' ? 'workspace' : 'global',
    'state': skill.state,
    'enabled': skill.enabled,
    'mode': skill.mode,
    if (skill.packageSource != null) 'package': skill.packageSource,
    if (skill.shadowedBy != null) 'shadowed_by': skill.shadowedBy,
    if (skill.error != null) 'error': skill.error,
  };

  /// Only safe validation diagnostics cross the Pi boundary. SDK, secure
  /// storage and filesystem errors can contain credentials or local data.
  Future<Map<String, dynamic>> executeForModel(
    String workspaceId,
    Map<String, dynamic> input,
    NaiAgentCancellation cancellation, {
    String? chatId,
  }) async {
    final action = input['action'] ?? 'read';
    final reading = const {'read', 'list', 'status', 'test'}.contains(action);
    Map<String, dynamic> problem(
      String outcome,
      String code,
      String message,
    ) => naiAgentTextResult({
      'outcome': outcome,
      'resource': input['resource'],
      'action': action,
      'code': code,
      'message': message,
      if (outcome == 'unknown')
        'hint':
            'Read the resource again before deciding whether to repeat this operation.',
    });
    try {
      return await execute(workspaceId, input, cancellation, chatId: chatId);
    } on _ManagementBlock catch (e) {
      return problem('blocked', e.code, e.message);
    } on AgentSkillExists {
      return problem(
        'blocked',
        'name_conflict',
        'A skill with this name already exists in this scope.',
      );
    } on FormatException catch (e) {
      return problem(
        'blocked',
        'invalid_argument',
        e.source == null ? e.message : 'Check the resource configuration.',
      );
    } on TypeError {
      return problem(
        'blocked',
        'invalid_argument',
        'Read the resource for required fields and types.',
      );
    } on NaiAgentToolError catch (e) {
      if (e.code == 'cancelled') {
        return naiAgentTextResult({'outcome': 'cancelled'});
      }
      return problem(
        reading ? 'failed' : 'unknown',
        'resource_error',
        'Studio could not confirm the resource operation.',
      );
    } catch (_) {
      return problem(
        reading ? 'failed' : 'unknown',
        'resource_error',
        'Studio could not confirm the resource operation.',
      );
    }
  }

  Future<Map<String, dynamic>> execute(
    String workspaceId,
    Map<String, dynamic> input,
    NaiAgentCancellation cancellation, {
    String? chatId,
  }) async {
    cancellation.check();
    final workspace = await store.getWorkspace(workspaceId);
    final before = await store.readSettings();
    final resource = input['resource'] as String;
    final action = input['action'] as String? ?? 'read';
    final requested = input['scope'] as String?;
    final reading = const {'read', 'list', 'status'}.contains(action);
    final shared = const {'settings', 'extensions', 'mcp'}.contains(resource);
    if (requested != null && !{'workspace', 'global'}.contains(requested)) {
      throw const FormatException('Invalid scope');
    }
    if (shared && requested == 'workspace' && !reading && action != 'test') {
      throw _ManagementBlock(
        'unsupported_scope',
        '$resource is shared across workspaces. No workspace-only write is available.',
      );
    }
    var scope = shared ? 'global' : requested ?? 'workspace';
    final changes = Map<String, dynamic>.from(input['changes'] as Map? ?? {});
    final id = input['id'] as String?;
    final controller = ref.exists(naiAgentControllerProvider)
        ? ref.read(naiAgentControllerProvider)
        : null;
    final runtime = controller?.heldRuntimes
        .where(
          (r) =>
              r.workspace.id == workspaceId &&
              r.chat.id == (chatId ?? controller.selected?.chat.id),
        )
        .firstOrNull;
    final loaded = runtime?.client != null && !runtime!.client!.isClosed;
    final pending =
        loaded &&
        runtime.extensionSignature != before.extensionSignatureFor(workspaceId);
    Map<String, dynamic> result;
    switch (resource) {
      case 'mcp':
        final server = before.mcpServers
            .where((s) => s.configId == id || s.name == id)
            .firstOrNull;
        if (action == 'read' || action == 'list' || action == 'status') {
          result = {
            'writable_fields': [
              'displayName',
              'enabled',
              'exposure',
              'type',
              'url',
              'command',
              'args',
              'cwd',
              'description',
              'headers',
              'env',
              'oauth',
            ],
            'exposures': naiAgentMcpExposures,
            if (loaded && runtime.mcpStatus.isNotEmpty)
              'cached_status': runtime.mcpStatus,
            'servers': [
              {
                'id': 'nai_studio',
                'name': 'NAI Studio',
                'writable_fields': ['enabled', 'exposure'],
                'enabled': before.studioMcpEnabled,
                'exposure': before.studioMcpExposure,
              },
              for (final item in before.mcpServers)
                {
                  ...item.toJson(),
                  'id': item.configId,
                  'configuration': await mcpConfig(item).then(
                    (c) => {
                      if (c['url'] is String)
                        'origin': Uri.tryParse(c['url'] as String)?.host,
                      if (c['args'] is List)
                        'arg_count': (c['args'] as List).length,
                      'header_names': (c['headers'] as Map? ?? {}).keys
                          .toList(),
                      'env_names': (c['env'] as Map? ?? {}).keys.toList(),
                      'oauth': c['oauth'] != null,
                    },
                  ),
                },
            ],
          };
        } else if (['enable', 'disable', 'remove'].contains(action)) {
          if (id != 'nai_studio' && server == null) {
            throw const FormatException('MCP server not found');
          }
          await configureMcp(
            id == 'nai_studio' ? id! : server!.configId,
            enabled: action == 'remove' ? null : action == 'enable',
            remove: action == 'remove',
          );
          result = {'applies': 'next_turn'};
        } else if (action == 'update' && id == 'nai_studio') {
          if (changes.isEmpty ||
              changes.keys.any((k) => !{'enabled', 'exposure'}.contains(k)) ||
              (changes.containsKey('enabled') && changes['enabled'] is! bool) ||
              (changes.containsKey('exposure') &&
                  !naiAgentMcpExposures.contains(changes['exposure']))) {
            throw const FormatException(
              'Use enabled or exposure for built-in tools',
            );
          }
          await configureMcp(
            id!,
            enabled: changes['enabled'] as bool?,
            exposure: changes['exposure'] as String?,
          );
          final saved = await store.readSettings();
          result = {
            'enabled': saved.studioMcpEnabled,
            'exposure': saved.studioMcpExposure,
            'applies': 'next_turn',
          };
        } else if (action == 'add' || action == 'update') {
          if (action == 'add' && id != null) {
            throw const FormatException('Use update with an existing MCP id.');
          }
          if (action == 'update' && server == null) {
            throw const FormatException('MCP server not found');
          }
          if (changes['oauth'] != null && changes['oauth'] is! Map) {
            throw const FormatException('MCP oauth must be an object or null');
          }
          if (changes['enabled'] != null && changes['enabled'] is! bool) {
            throw const FormatException(
              'MCP enabled must be a boolean or null',
            );
          }
          final name = input['name'] as String? ?? server?.name;
          if (name == null) throw const FormatException('Provide name');
          final displayName = changes.containsKey('displayName')
              ? changes.remove('displayName') as String? ?? ''
              : null;
          final merged = server == null
              ? <String, dynamic>{}
              : await mcpConfig(server);
          for (final entry in changes.entries) {
            if (entry.value == null) {
              merged.remove(entry.key);
            } else if (['headers', 'env', 'oauth'].contains(entry.key) &&
                entry.value is Map) {
              final fields = merged[entry.key] is Map
                  ? Map<String, dynamic>.from(merged[entry.key] as Map)
                  : <String, dynamic>{};
              for (final field in (entry.value as Map).entries) {
                if (field.value == null) {
                  fields.remove(field.key);
                } else {
                  fields[field.key as String] = field.value;
                }
              }
              merged[entry.key] = fields;
            } else {
              merged[entry.key] = entry.value;
            }
          }
          final config = parseAgentMcpConfig(name, jsonEncode(merged));
          await saveMcp(
            name,
            config,
            replacing: server?.configId,
            displayName: displayName,
          );
          final saved = (await store.readSettings()).mcpServers.firstWhere(
            (s) => s.name == name,
          );
          result = {
            'id': saved.configId,
            'name': saved.name,
            'enabled': saved.enabled,
            'exposure': saved.exposure,
            'applies': 'next_turn',
          };
        } else if (['test', 'reconnect', 'login', 'logout'].contains(action)) {
          if (server == null && input['name'] == null) {
            throw const FormatException('Provide id or name');
          }
          final name = server?.name ?? input['name'] as String;
          final config = parseAgentMcpConfig(
            name,
            jsonEncode(server == null ? changes : await mcpConfig(server)),
          );
          result = await inspectMcp(
            name,
            config,
            workspace,
            action: action == 'reconnect' ? 'test' : action,
            cancellation: cancellation,
          );
          if (action != 'test') {
            refresh();
            result['applies'] = 'next_turn';
          }
        } else {
          throw const FormatException('Unknown MCP action');
        }
      case 'skills':
        final inventory = await ref.read(
          naiAgentSkillsProvider(workspaceId).future,
        );
        if (action == 'read' || action == 'list') {
          result = {
            'roots': {
              'builtin': store.builtinSkillsDirectory.absolute.path,
              'global': store.globalSkillsDirectory.absolute.path,
              'workspace': workspace.skills.absolute.path,
            },
            'writable_fields': ['enabled', 'mode'],
            'modes': ['auto', 'manual'],
            'skills': inventory.skills.map(_skillRow).toList(),
          };
        } else if (action == 'import' || action == 'create') {
          final name = action == 'create'
              ? await store.createSkill(
                  input['name'] as String,
                  source: scope,
                  workspaceId: workspaceId,
                )
              : await store.importSkill(
                  input['source'] as String,
                  source: scope,
                  workspaceId: workspaceId,
                );
          refresh(
            workspaceId:
                scope == 'workspace' &&
                    (action != 'refresh' || requested != null)
                ? workspaceId
                : null,
          );
          result = {
            'id': '$scope/$name',
            'path': store
                .skillFolder('$scope/$name', workspaceId: workspaceId)
                .path,
            'applies': 'next_turn',
          };
        } else if (action == 'refresh') {
          refresh(
            workspaceId:
                scope == 'workspace' &&
                    (action != 'refresh' || requested != null)
                ? workspaceId
                : null,
          );
          result = {'applies': 'next_turn'};
        } else {
          final skill = inventory.skills.where((s) => s.key == id).firstOrNull;
          if (skill == null) {
            throw const _ManagementBlock(
              'skill_missing',
              'Skill not found. Read the inventory for the current id.',
            );
          }
          scope = skill.source == 'workspace' ? 'workspace' : 'global';
          if (requested != null && requested != scope) {
            throw _ManagementBlock(
              'unsupported_scope',
              'This skill copy has $scope scope. No changes were made.',
            );
          }
          if (action == 'update') {
            if (changes.isEmpty ||
                changes.keys.any((key) => !{'enabled', 'mode'}.contains(key)) ||
                changes.containsKey('enabled') && changes['enabled'] is! bool ||
                changes.containsKey('mode') &&
                    !{'auto', 'manual'}.contains(changes['mode'])) {
              throw const FormatException(
                'Use enabled (boolean) or mode (auto, manual).',
              );
            }
          } else if (changes.isNotEmpty) {
            throw const FormatException(
              'Use update for changes to a skill copy.',
            );
          }
          if (action == 'remove') {
            if (skill.packageSource != null) {
              throw const FormatException(
                'Disable this skill or uninstall its owning package',
              );
            }
            await ref
                .read(naiAgentControllerProvider)
                .removeSkill(skill.key, workspaceId: workspaceId);
          } else if (['enable', 'disable', 'update'].contains(action)) {
            await ref
                .read(naiAgentControllerProvider)
                .configureSkill(
                  skill.key,
                  workspaceId: workspaceId,
                  enabled: action == 'update'
                      ? changes['enabled'] as bool?
                      : action == 'enable',
                  mode: changes['mode'] as String?,
                );
          } else {
            throw const FormatException('Unknown skill action');
          }
          refresh(
            workspaceId:
                scope == 'workspace' &&
                    (action != 'refresh' || requested != null)
                ? workspaceId
                : null,
          );
          NaiAgentSkillInventory after;
          try {
            after = await ref.read(naiAgentSkillsProvider(workspaceId).future);
          } catch (_) {
            return naiAgentTextResult({
              'outcome': 'partial',
              'resource': resource,
              'action': action,
              'id': skill.key,
              'scope': scope,
              'applies': 'next_turn',
              'code': 'inventory_unavailable',
              'hint':
                  'The change was saved. Read the skills inventory again to verify the active copy.',
            });
          }
          result = {
            'applies': 'next_turn',
            'copies': [
              for (final copy in after.skills)
                if (copy.name == skill.name) _skillRow(copy),
            ],
          };
        }
      case 'extensions':
        if (action == 'read' || action == 'list') {
          result = {
            'workspace': p.join(workspace.agentDirectory.path, 'extensions'),
            'global': p.join(store.root.path, 'extensions'),
            'extensions': before.extensions.map((e) => e.toJson()).toList(),
          };
        } else if (action == 'refresh') {
          refresh();
          result = {'applies': 'next_turn'};
        } else {
          if (!['add', 'enable', 'disable', 'remove'].contains(action)) {
            throw const FormatException('Unknown extension action');
          }
          final path = input['source'] as String? ?? id;
          if (path == null) throw const FormatException('Provide source or id');
          await ref
              .read(naiAgentControllerProvider)
              .configureExtension(
                path,
                enabled: action == 'disable' ? false : true,
                remove: action == 'remove',
              );
          refresh();
          result = {'applies': 'next_turn'};
        }
      case 'packages':
        final config = store.packageConfig(workspace, before);
        if (action == 'read' || action == 'list') {
          result = config;
        } else {
          final source = input['source'] as String? ?? id;
          if (source == null || source.trim().isEmpty) {
            throw const FormatException('Provide package source');
          }
          final owner = scope == 'global' ? null : workspaceId;
          final selected = before.packages
              .where((p) => p.source == source && p.workspaceId == owner)
              .firstOrNull;
          if (![
            'install',
            'uninstall',
            'update',
            'enable',
            'disable',
          ].contains(action)) {
            throw const FormatException('Unknown package action');
          }
          if (['enable', 'disable'].contains(action) && selected == null) {
            throw const FormatException(
              'Package is not configured in this scope',
            );
          }
          result = ['enable', 'disable'].contains(action)
              ? {}
              : await runSdk({
                  ...config,
                  'resource': 'packages',
                  'action': action,
                  'source': source,
                  'scope': scope,
                  'cwd': workspace.directory.absolute.path,
                  'agentDir': workspace.agentDirectory.absolute.path,
                }, cancellation: cancellation);
          cancellation.check();
          final sources =
              (result['sources'] as List?)?.cast<String>() ??
              [
                for (final item in before.packages)
                  if (item.workspaceId == owner) item.source,
              ];
          await update(
            {
              'packages': [
                for (final item in before.packages)
                  if (item.workspaceId != owner) item.toJson(),
                for (final registered in sources)
                  AgentPackageConfig(
                    source: registered,
                    workspaceId: owner,
                    enabled: registered == source && action == 'disable'
                        ? false
                        : registered == source &&
                              (action == 'enable' || action == 'install')
                        ? true
                        : before.packages
                                  .where(
                                    (p) =>
                                        p.workspaceId == owner &&
                                        p.source == registered,
                                  )
                                  .firstOrNull
                                  ?.enabled ??
                              true,
                  ).toJson(),
              ],
            },
            expected: {
              'packages': before.packages.map((e) => e.toJson()).toList(),
            },
          );
          refresh();
          result['applies'] = 'next_turn';
        }
      case 'settings':
      case 'instructions':
        final workspacePrompt =
            resource == 'instructions' && scope == 'workspace';
        final keys = workspacePrompt
            ? const ['customSystemPrompt']
            : resource == 'instructions'
            ? const [
                'customSystemPrompt',
                'globalInstructions',
                'systemPromptPrefix',
              ]
            : const [
                'providerId',
                'modelId',
                'customSystemPrompt',
                'globalInstructions',
                'systemPromptPrefix',
                'enterToSend',
                'cacheWarming',
                'nextSuggestion',
                'maxRequestsPerRun',
                'permissionMode',
                'reasoningEfforts',
              ];
        final beforeJson = workspacePrompt
            ? {'customSystemPrompt': workspace.customSystemPrompt}
            : before.toJson();
        final values = {for (final key in keys) key: beforeJson[key]};
        if (action == 'read') {
          final defaults = const AgentSettings().toJson();
          result = {
            'values': values,
            'writable_fields': keys
                .where((k) => k != 'permissionMode')
                .toList(),
            if (keys.contains('permissionMode'))
              'read_only_fields': ['permissionMode'],
            if (resource == 'instructions')
              'active_base': workspace.customSystemPrompt != null
                  ? 'workspace'
                  : before.customSystemPrompt != null
                  ? 'global'
                  : 'builtin',
            'defaults': {for (final key in keys) key: defaults[key]},
            'version': naiAgentPreferencesVersion(values),
            'project_rules': p.join(workspace.directory.path, 'AGENTS.md'),
          };
        } else if (action == 'update') {
          if (changes.containsKey('permissionMode')) {
            // The permission mode is the user's guardrail over this tool.
            throw const _ManagementBlock(
              'read_only_field',
              'permissionMode is user-only; ask the user to change it in Settings',
            );
          }
          if (changes.isEmpty || changes.keys.any((k) => !keys.contains(k))) {
            throw const FormatException('Use fields returned by read');
          }
          if (input['expected_version'] == null) {
            throw const _ManagementBlock(
              'missing_expected_version',
              'Pass the version from read at the same scope.',
            );
          }
          if (input['expected_version'] != naiAgentPreferencesVersion(values)) {
            throw const _ManagementBlock(
              'version_conflict',
              'Settings changed. Read again before editing.',
            );
          }
          for (final entry in changes.entries) {
            final value = entry.value;
            final valid = switch (entry.key) {
              'cacheWarming' => const {
                'off',
                'streaming',
                'idle',
              }.contains(value),
              'enterToSend' || 'nextSuggestion' => value is bool,
              'maxRequestsPerRun' => value is int && value >= 1 && value <= 200,
              'reasoningEfforts' =>
                value is Map &&
                    value.entries.every(
                      (e) =>
                          e.key is String &&
                          (e.value == null ||
                              const {
                                'none',
                                'minimal',
                                'low',
                                'medium',
                                'high',
                                'xhigh',
                                'max',
                              }.contains(e.value)),
                    ),
              'customSystemPrompt' => value == null || value is String,
              _ => value is String,
            };
            if (!valid) throw FormatException('Invalid ${entry.key}');
          }
          final backup = await AgentSnapshotFiles(workspace.directory)
              .save('Before Agent settings update', {
                'kind': 'agent_settings',
                'scope': workspacePrompt ? 'workspace' : 'global',
                'values': values,
              }, backup: true);
          cancellation.check();
          if (workspacePrompt) {
            await ref
                .read(naiAgentControllerProvider)
                .setWorkspacePrompt(
                  changes['customSystemPrompt'] as String?,
                  workspaceId: workspaceId,
                  checkPrompt: true,
                  expectedPrompt: workspace.customSystemPrompt,
                  deferRuntime: true,
                );
          } else {
            await update(
              changes,
              expected: {for (final key in changes.keys) key: values[key]},
              deferRuntime: true,
            );
          }
          final after = workspacePrompt
              ? {
                  'customSystemPrompt': (await store.getWorkspace(
                    workspaceId,
                  )).customSystemPrompt,
                }
              : (await store.readSettings()).toJson();
          result = {
            'changed_fields': [
              for (final key in changes.keys)
                if (!const DeepCollectionEquality().equals(
                  values[key],
                  after[key],
                ))
                  key,
            ],
            'fields': {for (final key in changes.keys) key: after[key]},
            'version': naiAgentPreferencesVersion({
              for (final key in keys) key: after[key],
            }),
            'backup_path': backup['path'],
            'applies': 'next_turn',
          };
        } else if (action == 'refresh') {
          refresh();
          result = {'applies': 'next_turn'};
        } else {
          throw const FormatException('Unknown settings action');
        }
      case 'templates':
        if (action == 'refresh') {
          refresh();
          result = {'applies': 'next_turn'};
        } else if (action == 'read' || action == 'list') {
          result = {
            'workspace': workspace.prompts.path,
            'global': store.globalPromptsDirectory.path,
            'templates': await ref.read(
              naiAgentCommandsProvider(workspaceId).future,
            ),
          };
        } else {
          throw const FormatException(
            'Use file tools for template content, then refresh',
          );
        }
      default:
        throw const FormatException('Unknown Agent resource');
    }
    cancellation.check();
    final mixed = const {'skills', 'templates', 'packages'}.contains(resource);
    return naiAgentTextResult({
      'outcome': 'ok',
      'resource': resource,
      'action': action,
      'scope': mixed && (reading || action == 'refresh')
          ? 'workspace_and_global'
          : scope,
      if (id != null && !reading) 'id': id,
      if (!reading && input['source'] != null && resource != 'skills')
        'source': input['source'],
      if (reading) ...{
        'actions': _actions[resource],
        'usage': _usage[resource],
        'activation': !loaded
            ? 'not_loaded'
            : pending
            ? 'pending_next_turn'
            : 'loaded',
        'pending': pending,
        if (mixed) 'default_scope': 'workspace',
        if (!result.containsKey('writable_fields')) 'writable_fields': const [],
      },
      ...result,
    });
  }
}
