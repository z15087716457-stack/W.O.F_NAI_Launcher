import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../core/nai_agent/mcp_config.dart';
import '../../../core/nai_agent/text_tool_catalog.dart';
import '../../../core/nai_agent/tool_catalog.dart';
import '../../../core/storage/secure_storage_service.dart';
import '../../../core/utils/file_explorer_utils.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/services/nai_agent/agent_workspace_store.dart';
import '../../providers/nai_agent/nai_agent_management.dart';
import '../../providers/nai_agent/nai_agent_skills_provider.dart';
import '../../providers/nai_agent/nai_agent_workspace_controller.dart';
import '../../providers/nai_agent/nai_agent_workspace_provider.dart';
import '../../providers/nai_agent/nai_text_agent_provider.dart';
import '../../screens/settings/sections/nai_agent_mcp_settings.dart';
import 'settings_agent_quick.dart';
import 'settings_dialogs.dart';
import '../../ui/kit/ui_glyph.dart';
import '../../ui/settings/settings_agent_dialogs.dart';
import '../../ui/settings/settings_dialog_kit.dart';
import '../../ui/settings/settings_kit.dart';
import '../../widgets/common/app_toast.dart';
import '../../ui/settings/settings_contract.dart';

/// 设置 → NAI Agent 当前配置作用域（打开时跟随主工作区模式，也可在页头「生图 | 文字」切换）。
final settingsAgentScopeProvider = StateProvider<SettingsAgentScope>(
  (ref) => SettingsAgentScope.image,
);

final settingsAgentBackendProvider = Provider(SettingsAgentBackend.new);

class SettingsAgentInventory {
  const SettingsAgentInventory(
    this.workspaces,
    this.sessions,
    this.selected,
    this.entries,
  );
  final int workspaces, sessions;
  final AgentWorkspace? selected;
  final List<AgentWorkspace> entries;
}

final settingsAgentInventoryProvider = FutureProvider.autoDispose((ref) async {
  final isText =
      ref.watch(settingsAgentScopeProvider) == SettingsAgentScope.text;
  final store = ref.watch(
    isText ? textAgentWorkspaceStoreProvider : naiAgentWorkspaceStoreProvider,
  );
  final selected = ref.watch(
    (isText ? textAgentUiPreferencesProvider : naiAgentUiPreferencesProvider)
        .select((value) => value.settings.selectedWorkspaceId),
  );
  final workspaces = await store.listWorkspaces();
  var sessions = 0;
  for (final workspace in workspaces) {
    sessions += (await store.listChats(workspace.id)).length;
  }
  return SettingsAgentInventory(
    workspaces.length,
    sessions,
    workspaces.where((workspace) => workspace.id == selected).firstOrNull,
    workspaces,
  );
});

final settingsAgentProjectRulesProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, id) async {
      final isText =
          ref.watch(settingsAgentScopeProvider) == SettingsAgentScope.text;
      final workspace = await ref
          .watch(
            isText
                ? textAgentWorkspaceStoreProvider
                : naiAgentWorkspaceStoreProvider,
          )
          .getWorkspace(id);
      final file = File(p.join(workspace.directory.path, 'AGENTS.md'));
      return await file.exists() ? await file.readAsString() : null;
    });

/// Archived chats, workspaces and skills (the Agent "trash").
final settingsAgentTrashProvider =
    FutureProvider.autoDispose<List<AgentTrashItem>>((ref) {
      final isText =
          ref.watch(settingsAgentScopeProvider) == SettingsAgentScope.text;
      return ref
          .watch(
            isText
                ? textAgentWorkspaceStoreProvider
                : naiAgentWorkspaceStoreProvider,
          )
          .listTrash();
    });

/// Opening MCP settings initializes the existing session when servers are enabled.
final settingsMcpStatusProvider = FutureProvider.autoDispose<String>((
  ref,
) async {
  final isText =
      ref.watch(settingsAgentScopeProvider) == SettingsAgentScope.text;
  final prefsProvider = isText
      ? textAgentUiPreferencesProvider
      : naiAgentUiPreferencesProvider;
  final controllerProvider = isText
      ? textAgentControllerProvider
      : naiAgentControllerProvider;
  // Becoming ready replaces preferences even when Settings opened first.
  final settings = ref.watch(prefsProvider.select((value) => value.settings));
  if (!ref.exists(controllerProvider) &&
      !settings.mcpServers.any((server) => server.enabled)) {
    return '';
  }
  final runtime = ref.watch(
    controllerProvider.select(
      (value) => (
        value.selected?.client,
        value.selected?.running,
        value.selected?.starting,
        value.selected?.extensionSignature ==
            value.settings.extensionSignatureFor(value.selected?.workspace.id),
      ),
    ),
  );
  final client = runtime.$1;
  if (!runtime.$4) return '';
  if (client == null ||
      client.isClosed ||
      runtime.$2 == true ||
      runtime.$3 == true) {
    // Read the cached fallback without subscribing to our query's output.
    return ref.read(controllerProvider).selected?.mcpStatus ?? '';
  }
  try {
    final response = await client.mcpCommand('status');
    return response['mcpStatus'] as String? ?? '';
  } catch (_) {
    return '';
  }
});

SettingsMcpServer settingsMcpServer(
  AgentMcpServer server,
  String status, {
  bool pending = false,
  bool canCheck = true,
  bool connecting = false,
}) {
  final line =
      RegExp(
        '^${RegExp.escape(server.name)}: (.+)\$',
        multiLine: true,
      ).firstMatch(status)?.group(1) ??
      '';
  final state = !server.enabled
      ? SettingsMcpState.disabled
      : connecting
      ? SettingsMcpState.connecting
      : line.startsWith('needs sign-in')
      ? SettingsMcpState.needsLogin
      : line.startsWith('connected')
      ? SettingsMcpState.connected
      : line.startsWith('connecting') || line.startsWith('starting')
      ? SettingsMcpState.connecting
      : line.startsWith('error') || line.startsWith('failed')
      ? SettingsMcpState.error
      : SettingsMcpState.unchecked;
  return SettingsMcpServer(
    id: server.configId,
    name: server.label,
    transport: server.transport,
    state: state,
    pending: pending,
    canCheck: canCheck,
    detail: status
        .split('\n')
        .skipWhile((l) => !l.startsWith('${server.name}: '))
        .skip(1)
        .takeWhile((l) => l.startsWith('    '))
        .map((l) => l.trim())
        .join('\n'),
    mode: SettingsMcpMode.values.byName(server.exposure),
    enabled: server.enabled,
    tools:
        int.tryParse(
          RegExp(r', (\d+) tools?').firstMatch(line)?.group(1) ?? '',
        ) ??
        0,
  );
}

/// Shares persistence and the current Pi host with the active Agent scope (`image` or `text`).
class SettingsAgentBackend {
  SettingsAgentBackend(this.ref);
  final Ref ref;

  SettingsAgentScope get scope => ref.read(settingsAgentScopeProvider);
  bool get isText => scope == SettingsAgentScope.text;

  AgentWorkspaceStore get store => ref.read(
    isText ? textAgentWorkspaceStoreProvider : naiAgentWorkspaceStoreProvider,
  );
  ChangeNotifierProvider<NaiAgentUiPreferences> get _prefsProvider =>
      isText ? textAgentUiPreferencesProvider : naiAgentUiPreferencesProvider;
  ChangeNotifierProvider<NaiAgentWorkspaceController> get _controllerProvider =>
      isText ? textAgentControllerProvider : naiAgentControllerProvider;
  AgentSettings get settings => ref.read(_prefsProvider).settings;

  Future<void> update(
    Map<String, dynamic> changes, {
    Map<String, dynamic>? expected,
  }) async {
    if (!isText) {
      await ref
          .read(naiAgentManagementProvider)
          .update(changes, expected: expected);
      return;
    }
    if (ref.exists(textAgentControllerProvider)) {
      final c = ref.read(textAgentControllerProvider);
      await c.ready;
      await c.updateSettings(changes, expected: expected);
    } else {
      final value = await store.patchSettingsChecked(
        changes,
        expected: expected,
      );
      ref.read(textAgentUiPreferencesProvider).replace(value);
    }
  }

  Future<void> saveInstructions({
    required String global,
    required String prefix,
    required String expectedGlobal,
    required String expectedPrefix,
  }) => update(
    {'globalInstructions': global, 'systemPromptPrefix': prefix},
    expected: {
      'globalInstructions': expectedGlobal,
      'systemPromptPrefix': expectedPrefix,
    },
  );

  Future<void> saveStoryGmPrompt({
    required String? text,
    required String? expectedText,
  }) async {
    final textStore = ref.read(textAgentWorkspaceStoreProvider);
    if (ref.exists(textAgentControllerProvider)) {
      final c = ref.read(textAgentControllerProvider);
      await c.ready;
      await c.updateSettings(
        {'customStoryGmPrompt': text},
        expected: {'customStoryGmPrompt': expectedText},
      );
    } else {
      final value = await textStore.patchSettingsChecked(
        {'customStoryGmPrompt': text},
        expected: {'customStoryGmPrompt': expectedText},
      );
      ref.read(textAgentUiPreferencesProvider).replace(value);
    }
  }

  Future<void> saveSystemPrompt({
    bool prefix = false,
    required SettingsPromptScope scope,
    required String? text,
    required String workspaceId,
    required String? expectedGlobal,
    required String? expectedWorkspace,
  }) async {
    if (scope == SettingsPromptScope.global) {
      await update(
        {prefix ? 'systemPromptPrefix' : 'customSystemPrompt': text},
        expected: {
          prefix ? 'systemPromptPrefix' : 'customSystemPrompt': expectedGlobal,
        },
      );
      return;
    }
    if (workspaceId.isEmpty) throw StateError('No selected workspace');
    if (ref.exists(_controllerProvider)) {
      final controller = ref.read(_controllerProvider);
      await controller.ready;
      await controller.setWorkspacePrompt(
        text,
        prefix: prefix,
        expectedWorkspaceId: workspaceId,
        checkPrompt: true,
        expectedPrompt: expectedWorkspace,
      );
    } else {
      await store.updateWorkspace(
        workspaceId,
        customSystemPrompt: prefix ? null : text,
        resetPrompt: !prefix && text == null,
        checkPrompt: !prefix,
        expectedPrompt: expectedWorkspace,
        customSystemPromptPrefix: prefix ? text : null,
        resetPrefix: prefix && text == null,
        checkPrefix: prefix,
        expectedPrefix: expectedWorkspace,
        requireSelected: true,
      );
    }
    ref.invalidate(settingsAgentInventoryProvider);
  }

  Future<void> extension(
    String path, {
    bool? enabled,
    bool remove = false,
  }) async {
    if (ref.exists(_controllerProvider)) {
      final controller = ref.read(_controllerProvider);
      await controller.ready;
      await controller.configureExtension(
        path,
        enabled: enabled,
        remove: remove,
      );
    } else {
      final result = await store.configureExtension(
        path,
        enabled: enabled,
        remove: remove,
      );
      ref.read(_prefsProvider).replace(result);
    }
  }

  Future<void> saveMcp(
    String name,
    Map<String, dynamic> config, {
    String? replacing,
    String? displayName,
  }) async {
    if (!isText) {
      await ref
          .read(naiAgentManagementProvider)
          .saveMcp(
            name,
            config,
            replacing: replacing,
            displayName: displayName,
          );
      return;
    }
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

  Future<void> mcp(
    String id, {
    bool? enabled,
    SettingsMcpMode? mode,
    bool remove = false,
  }) async {
    if (!isText) {
      await ref
          .read(naiAgentManagementProvider)
          .configureMcp(
            id,
            enabled: enabled,
            exposure: mode?.name,
            remove: remove,
          );
      return;
    }
    if (id == 'nai_text' || id == 'nai_studio') {
      if (remove) {
        throw const FormatException(
          'Built-in tools can be disabled, not removed',
        );
      }
      await update({
        if (enabled != null) 'studioMcpEnabled': enabled,
        if (mode != null) 'studioMcpExposure': mode.name,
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
                if (mode != null) 'exposure': mode.name,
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

  Future<void> checkMcp(String id) async {
    final current = settings.mcpServers.firstWhere((s) => s.configId == id);
    final c = ref.read(_controllerProvider);
    await c.ready;
    await c.mcpCommand('reconnect', name: current.name);
    ref.invalidate(settingsMcpStatusProvider);
  }

  Future<void> mcpLogin(String id) async {
    final current = settings.mcpServers.firstWhere((s) => s.configId == id);
    final controller = ref.read(_controllerProvider);
    await controller.ready;
    await controller.mcpCommand('login', name: current.name);
  }

  Future<Set<String>?> _automaticSkills(String workspaceId) async {
    if (isText) return null;
    // A cold preview must not depend on the lifecycle of an auto-disposed
    // inventory view or on UI preferences that are still loading.
    final provider = naiAgentSkillsProvider(workspaceId);
    final visible = ref.exists(provider) ? ref.read(provider) : null;
    final inventory =
        (visible?.isLoading == false ? visible?.valueOrNull : null) ??
        await loadAgentSkillsInventory(
          paths: ref.read(naiAgentRuntimePathsProvider),
          workspaceId: workspaceId,
          store: store,
          settings: await store.readSettings(),
        );
    return {
      for (final skill in inventory.skills)
        if (skill.enabled && skill.state == 'active' && skill.mode == 'auto')
          skill.name,
    };
  }

  Future<String> finalPrompt() async {
    if (ref.exists(_controllerProvider)) {
      final controller = ref.read(_controllerProvider);
      await controller.ready;
      final client = controller.selected?.client;
      if (client != null && !client.isClosed) {
        return (await client.getSystemPrompt())['text'] as String;
      }
      final workspace = controller.selectedWorkspace;
      if (workspace != null) {
        return _pending(
          await store.effectiveSystemPrompt(
            workspace.id,
            automaticSkills: await _automaticSkills(workspace.id),
            chatPrefix: controller.selected?.chat.systemPromptPrefix ?? '',
          ),
        );
      }
    }
    final value = await store.readSettings();
    final workspaces = await store.listWorkspaces();
    final workspace = workspaces
        .where((w) => w.id == value.selectedWorkspaceId)
        .firstOrNull;
    if (workspace != null) {
      final chats = await store.listChats(workspace.id);
      final chat =
          chats.where((c) => c.id == workspace.lastSessionId).firstOrNull ??
          chats.firstOrNull;
      return _pending(
        await store.effectiveSystemPrompt(
          workspace.id,
          automaticSkills: await _automaticSkills(workspace.id),
          chatPrefix: chat?.systemPromptPrefix ?? '',
        ),
      );
    }
    final basePrompt =
        value.customSystemPrompt ??
        (isText ? textAgentDefaultSystemPrompt : naiAgentDefaultSystemPrompt);
    return _pending(
      [
        value.systemPromptPrefix,
        basePrompt,
        if (value.globalInstructions.isNotEmpty) value.globalInstructions,
      ].where((s) => s.isNotEmpty).join('\n\n'),
    );
  }

  /// No live host: show only what Studio assembles and say what Pi adds.
  static String _pending(String studio) =>
      '[${currentL10n.set_agFinalPending}]\n\n$studio';

  Future<void> skill(String id, {bool? enabled, bool? manual}) async {
    final workspaceId = _workspaceId;
    final mode = manual == null ? null : (manual ? 'manual' : 'auto');
    if (ref.exists(_controllerProvider)) {
      final controller = ref.read(_controllerProvider);
      await controller.ready;
      await controller.configureSkill(
        id,
        workspaceId: workspaceId,
        enabled: enabled,
        mode: mode,
      );
    } else {
      final result = await store.configureSkill(
        id,
        workspaceId: workspaceId,
        enabled: enabled,
        mode: mode,
      );
      ref.read(_prefsProvider).replace(result);
    }
  }

  String? get _workspaceId {
    if (ref.exists(_controllerProvider)) {
      final id = ref.read(_controllerProvider).selectedWorkspace?.id;
      if (id != null) return id;
    }
    return ref.read(settingsAgentInventoryProvider).valueOrNull?.selected?.id;
  }

  Future<void> removeSkill(String id) async {
    final workspaceId = _workspaceId;
    if (ref.exists(_controllerProvider)) {
      final controller = ref.read(_controllerProvider);
      await controller.ready;
      await controller.removeSkill(id, workspaceId: workspaceId);
    } else {
      final result = await store.removeSkill(id, workspaceId: workspaceId);
      ref.read(_prefsProvider).replace(result);
    }
    skillFilesChanged(
      workspaceId: id.startsWith("workspace/") ? workspaceId : null,
    );
  }

  Future<String> importSkill(String folder, {required bool workspace}) async {
    final workspaceId = workspace ? _workspaceId : null;
    final name = await store.importSkill(
      folder,
      source: workspace ? 'workspace' : 'global',
      workspaceId: workspaceId,
    );
    skillFilesChanged(workspaceId: workspaceId);
    return name;
  }

  Future<String> createSkill(String name, {required bool workspace}) async {
    final workspaceId = workspace ? _workspaceId : null;
    final created = await store.createSkill(
      name,
      source: workspace ? 'workspace' : 'global',
      workspaceId: workspaceId,
    );
    skillFilesChanged(workspaceId: workspaceId);
    return created;
  }

  Future<void> copyBuiltinSkill(String name) async {
    await store.copyBuiltinSkill(name);
    skillFilesChanged();
  }

  /// Files changed on disk: refresh the list and restart idle hosts on next send.
  void skillFilesChanged({String? workspaceId}) {
    if (isText) {
      ref.read(textAgentSkillRevisionProvider.notifier).state++;
    } else {
      ref.read(naiAgentSkillRevisionProvider.notifier).state++;
    }
    if (ref.exists(_controllerProvider)) {
      ref.read(_controllerProvider).skillFilesChanged(workspaceId: workspaceId);
    }
  }

  String? get _workspaceName {
    if (ref.exists(_controllerProvider)) {
      final name = ref.read(_controllerProvider).selectedWorkspace?.name;
      if (name != null) return name;
    }
    return ref.read(settingsAgentInventoryProvider).valueOrNull?.selected?.name;
  }

  Future<void> openPath(String path) async {
    await Directory(path).create(recursive: true);
    await FileExplorerUtils.openDirectory(path);
  }

  Future<bool> selectWorkspace(String id) async {
    if (ref.exists(_controllerProvider)) {
      final controller = ref.read(_controllerProvider);
      await controller.ready;
      if (controller.selectedWorkspace?.id != id) {
        await controller.selectWorkspace(id);
      }
    } else {
      await store.getWorkspace(id);
      ref
          .read(_prefsProvider)
          .replace(await store.patchSettings({'selectedWorkspaceId': id}));
    }
    ref.invalidate(settingsAgentInventoryProvider);
    ref.invalidate(settingsAgentProjectRulesProvider(id));
    return true;
  }

  Future<List<AgentTrashItem>> trash() => store.listTrash();

  /// Restore one archived item. Chats whose workspace is also archived fail
  /// with `StateError('workspace_trashed')` so the UI can explain it.
  Future<void> restoreTrash(AgentTrashItem item) async {
    if (item.kind == AgentTrashKind.skill) {
      await store.restoreSkill(item.id, workspaceId: _workspaceId);
      skillFilesChanged();
    } else {
      if (item.kind == AgentTrashKind.chat && item.workspace == null) {
        throw StateError('workspace_trashed');
      }
      if (ref.exists(_controllerProvider)) {
        final controller = ref.read(_controllerProvider);
        await controller.ready;
        await controller.restoreTrashed(item.kind, item.id);
      } else if (item.kind == AgentTrashKind.chat) {
        await store.restoreChat(item.id);
      } else {
        await store.restoreWorkspace(item.id);
      }
    }
    ref.invalidate(settingsAgentInventoryProvider);
    ref.invalidate(settingsAgentTrashProvider);
  }

  Future<void> purgeTrash(AgentTrashItem item) async {
    await store.purgeTrash(item.kind, item.id);
    ref.invalidate(settingsAgentTrashProvider);
  }

  Future<void> emptyTrash() async {
    await store.emptyTrash();
    ref.invalidate(settingsAgentTrashProvider);
  }

  String skillFolder(String id) =>
      ref
          .read(
            (isText ? textAgentSkillsProvider : naiAgentSkillsProvider)(
              _workspaceId,
            ),
          )
          .valueOrNull
          ?.skills
          .where((s) => s.key == id)
          .firstOrNull
          ?.directory ??
      store.skillFolder(id, workspaceId: _workspaceId).path;

  String skillRoot(SettingsSkillSource source) =>
      store.skillSourceDirectory(source.name, workspaceId: _workspaceId).path;
}

class SettingsAgentActions {
  SettingsAgentActions(this.context, this.ref);
  final BuildContext context;
  final WidgetRef ref;
  SettingsAgentBackend get backend => ref.read(settingsAgentBackendProvider);
  Future<void> addExtension(bool directory) async {
    final path = directory
        ? await FilePicker.platform.getDirectoryPath()
        : (await FilePicker.platform.pickFiles(
            type: FileType.custom,
            allowedExtensions: ['ts', 'js', 'mjs', 'cjs'],
          ))?.files.single.path;
    if (path != null && context.mounted) await backend.extension(path);
  }

  Future<void> addSkill() async {
    final folder = await FilePicker.platform.getDirectoryPath();
    if (folder == null || !context.mounted) return;
    final l = context.l10n;
    final choice = await showSettingsDialog<(bool, bool)>(
      context,
      (_) => SettingsSkillImportDialog(
        folder: folder,
        workspace: backend._workspaceName,
      ),
    );
    if (choice == null) return;
    final (toWorkspace, manual) = choice;
    final String name;
    try {
      name = await backend.importSkill(folder, workspace: toWorkspace);
    } on AgentSkillExists catch (error) {
      if (context.mounted) {
        await settingsNotice(
          context,
          l.set_agSkillAddTitle,
          l.set_agSkillExists(error.name),
        );
      }
      return;
    }
    if (manual) {
      await backend.skill(
        '${toWorkspace ? 'workspace' : 'global'}/$name',
        manual: true,
      );
    }
  }

  Future<void> newSkill() async {
    final l = context.l10n;
    final name = await settingsTextInput(
      context,
      title: l.set_agSkillNew,
      label: l.set_agSkillName,
      hint: 'watercolor-style',
      help: l.set_agSkillNewHelp,
      mono: true,
      confirm: l.set_agSkillCreate,
      validate: (v) => naiAgentSkillName.hasMatch(v) && v.length <= 64
          ? null
          : l.set_agSkillErrName,
    );
    if (name == null || name.isEmpty || !context.mounted) return;
    try {
      final created = await backend.createSkill(name, workspace: false);
      await backend.openPath(backend.skillFolder('global/$created'));
    } on AgentSkillExists catch (error) {
      if (context.mounted) {
        await settingsNotice(
          context,
          l.set_agSkillNew,
          l.set_agSkillExists(error.name),
        );
      }
    }
  }

  Future<void> removeSkill(String id) async {
    final l = context.l10n;
    final name = id.split('/').last;
    if (!await settingsConfirm(
      context,
      l.set_agSkillRemove,
      l.set_agSkillRemoveBody(name),
      confirm: l.set_delete,
      danger: true,
    )) {
      return;
    }
    await backend.removeSkill(id);
    ref.invalidate(settingsAgentTrashProvider);
  }

  Future<void> viewSkill(String id) async {
    final l = context.l10n;
    final builtin = id.startsWith('builtin/');
    final listed = ref
        .read(
          (backend.isText ? textAgentSkillsProvider : naiAgentSkillsProvider)(
            backend._workspaceId,
          ),
        )
        .valueOrNull
        ?.skills
        .where((s) => s.key == id)
        .firstOrNull;
    final file = File(
      listed?.file ?? p.join(backend.skillFolder(id), 'SKILL.md'),
    );
    final text = await file.exists() ? await file.readAsString() : '';
    if (!context.mounted) return;
    await showSettingsDialog<void>(
      context,
      (dialog) => SettingsTextViewer(
        glyph: SettingsGlyphs.spark,
        title: id.split('/').last,
        path: file.path,
        notice: builtin ? l.set_agSkillReadOnly : null,
        text: text,
        extraActions: [
          if (builtin)
            SettingsBtn(
              label: l.set_agSkillCopy,
              onTap: () async {
                Navigator.pop(dialog);
                try {
                  await backend.copyBuiltinSkill(id.split('/').last);
                } on AgentSkillExists catch (error) {
                  if (context.mounted) {
                    await settingsNotice(
                      context,
                      l.set_agSkillCopy,
                      l.set_agSkillExists(error.name),
                    );
                  }
                }
              },
            )
          else
            SettingsBtn(
              label: l.set_agSkillOpenFolder,
              glyph: SettingsGlyphs.folder,
              onTap: () => backend.openPath(backend.skillFolder(id)),
            ),
        ],
      ),
    );
  }

  Future<void> openTrash() async {
    final l = context.l10n;
    String kindOf(AgentTrashItem item) => switch (item.kind) {
      AgentTrashKind.chat => item.workspace ?? l.set_agTrashGoneWorkspace,
      AgentTrashKind.workspace => '',
      AgentTrashKind.skill =>
        item.workspace == 'workspace'
            ? l.set_agSkillWorkspace
            : l.set_agSkillGlobal,
    };
    final items = <String, AgentTrashItem>{};
    await showSettingsDialog<void>(
      context,
      (dialog) => SettingsTrashDialog(
        load: () async {
          final list = await backend.trash();
          items
            ..clear()
            ..addEntries(list.map((item) => MapEntry(item.id, item)));
          return [
            for (final item in list)
              SettingsTrashRow(
                id: item.id,
                kind: SettingsTrashKind.values.byName(item.kind.name),
                title: item.title,
                at: item.trashedAt,
                bytes: item.bytes,
                detail: kindOf(item).isEmpty ? null : kindOf(item),
                blocked:
                    item.kind == AgentTrashKind.chat && item.workspace == null
                    ? l.set_agTrashNeedWorkspace
                    : null,
              ),
          ];
        },
        onRestore: (row) async {
          try {
            await backend.restoreTrash(items[row.id]!);
            if (dialog.mounted) {
              AppToast.success(dialog, l.set_agTrashRestored(row.title));
            }
            return null;
          } on AgentSkillExists {
            return l.set_agTrashRestoreFailed;
          } on StateError catch (error) {
            return error.message == 'workspace_trashed'
                ? l.set_agTrashNeedWorkspace
                : l.set_agTrashRestoreFailed;
          } catch (_) {
            return l.set_agTrashRestoreFailed;
          }
        },
        onPurge: (row) async {
          if (!await settingsConfirm(
            dialog,
            l.set_agTrashPurgeTitle,
            l.set_agTrashPurgeBody(row.title),
            confirm: l.set_agTrashPurge,
            danger: true,
          )) {
            return false;
          }
          await backend.purgeTrash(items[row.id]!);
          if (dialog.mounted) {
            AppToast.success(dialog, l.set_agTrashPurged(row.title));
          }
          return true;
        },
        onEmpty: (count) async {
          if (!await settingsConfirm(
            dialog,
            l.set_agTrashPurgeAll,
            l.set_agTrashPurgeAllBody(count),
            confirm: l.set_agTrashPurgeAll,
            danger: true,
          )) {
            return false;
          }
          await backend.emptyTrash();
          return true;
        },
      ),
    );
  }

  Future<void> editMcp(String? id) async {
    final current = id == null
        ? null
        : backend.settings.mcpServers.firstWhere((s) => s.configId == id);
    await const NaiAgentMcpSettings().edit(
      context,
      ref,
      current,
      backend.saveMcp,
    );
  }

  Future<void> viewPrompt({bool builtin = false, bool storyGm = false}) async {
    final l = context.l10n;
    final raw = storyGm
        ? storyGmDefaultSystemPrompt
        : builtin
        ? (backend.isText
              ? textAgentDefaultSystemPrompt
              : naiAgentDefaultSystemPrompt)
        : await backend.finalPrompt();
    if (!context.mounted) return;
    // finalPrompt() prefixes "[pending notice]" when no live host exists;
    // show that as a hint above the text instead of inside it.
    final marker = '[${l.set_agFinalPending}]\n\n';
    final pending = !builtin && !storyGm && raw.startsWith(marker);
    final text = pending ? raw.substring(marker.length) : raw;
    await showSettingsDialog<void>(
      context,
      (_) => SettingsTextViewer(
        glyph: builtin || storyGm ? SettingsGlyphs.lock : UiGlyphs.file,
        title: storyGm
            ? l.set_agTextStoryEnginePrompt
            : (builtin ? l.set_agBuiltin : l.set_agFinal),
        subtitle: builtin || storyGm
            ? l.set_agBuiltinSub
            : (pending ? null : l.set_agFinalLive),
        notice: pending ? l.set_agFinalPending : null,
        text: text,
      ),
    );
  }
}

SettingsAgentData settingsAgentData(
  WidgetRef ref,
  BuildContext context, {
  bool inspect = false,
}) {
  final scope = ref.watch(settingsAgentScopeProvider);
  final isText = scope == SettingsAgentScope.text;
  final quick = settingsQuickData(ref, context, isText: isText);
  final store = ref.watch(
    isText ? textAgentWorkspaceStoreProvider : naiAgentWorkspaceStoreProvider,
  );
  final settings = ref
      .watch(
        isText ? textAgentUiPreferencesProvider : naiAgentUiPreferencesProvider,
      )
      .settings;
  final inventory = ref.watch(settingsAgentInventoryProvider).valueOrNull;
  final trash = ref.watch(settingsAgentTrashProvider).valueOrNull;
  final controllerProvider = isText
      ? textAgentControllerProvider
      : naiAgentControllerProvider;
  final controller = ref.exists(controllerProvider)
      ? ref.watch(controllerProvider)
      : null;
  final workspace = controller?.selectedWorkspace ?? inventory?.selected;
  final skills = ref
      .watch(
        (isText ? textAgentSkillsProvider : naiAgentSkillsProvider)(
          workspace?.id,
        ),
      )
      .valueOrNull;
  final mcpStatus = inspect ? ref.watch(settingsMcpStatusProvider) : null;
  final rules = inspect && workspace != null
      ? ref.watch(settingsAgentProjectRulesProvider(workspace.id))
      : null;
  final builtinPrompt = isText
      ? textAgentDefaultSystemPrompt
      : naiAgentDefaultSystemPrompt;
  final defaultTools = isText
      ? naiTextAgentDefaultToolNames
      : naiAgentDefaultToolNames;
  final effectivePrompt = settings.customSystemPrompt ?? builtinPrompt;

  return SettingsAgentData(
    scope: scope,
    globalInstructions: settings.globalInstructions,
    workspaceChoices: [
      for (final entry
          in inventory?.entries ??
              controller?.workspaces ??
              const <AgentWorkspace>[])
        SettingsOption(value: entry.id, label: entry.name),
    ],
    projectRulesPath: workspace == null
        ? null
        : p.join(workspace.directory.path, 'AGENTS.md'),
    projectRulesText: rules?.valueOrNull,
    projectRulesLoading: rules?.isLoading ?? false,
    projectRulesFailed: rules?.hasError ?? false,
    systemPrefix: settings.systemPromptPrefix,
    workspacePrefix: workspace?.customSystemPromptPrefix,
    systemPrompt: SettingsSystemPrompt(
      builtin: builtinPrompt,
      global: settings.customSystemPrompt,
      workspaceId: workspace?.id ?? '',
      workspaceName: workspace?.name ?? '',
      workspace: workspace?.customSystemPrompt,
    ),
    storyGmPrompt: isText
        ? SettingsSystemPrompt(
            builtin: storyGmDefaultSystemPrompt,
            global: settings.customStoryGmPrompt,
          )
        : null,
    skills: [
      for (final skill in skills?.skills ?? const <NaiAgentSkill>[])
        SettingsSkill(
          id: skill.key,
          name: skill.name,
          source: SettingsSkillSource.values.byName(skill.source),
          description: skill.displayDescription(currentL10n),
          path: skill.directory,
          packageSource: skill.packageSource,
          enabled: skill.enabled,
          manual: skill.mode == 'manual',
          state: SettingsSkillState.values.byName(skill.state),
          error: skill.error == null
              ? null
              : SettingsSkillError.values.byName(skill.error!),
        ),
    ],
    skillFolders: [
      (SettingsSkillSource.global, store.globalSkillsDirectory.path),
      if (workspace != null)
        (SettingsSkillSource.workspace, workspace.skills.path),
    ],
    context: skills == null
        ? null
        : SettingsAgentContext(
            promptTokens: _tokens(effectivePrompt),
            skillTokens: _tokens(skills.catalogChars),
            skillCount: skills.skills
                .where((s) => s.state == 'active' && s.mode == 'auto')
                .length,
            toolTokens: _defaultToolTokens,
            toolCount: defaultTools.length,
          ),
    extensions: [
      SettingsExtension(
        id: 'builtin',
        name: isText ? 'text_context · ask_user' : 'studio_context · ask_user',
        builtin: true,
      ),
      for (final extension in settings.extensions)
        SettingsExtension(
          id: extension.path,
          name: p.basename(extension.path),
          path: extension.path,
          enabled: extension.enabled,
        ),
    ],
    mcp: [
      SettingsMcpServer(
        id: isText ? 'nai_text' : 'nai_studio',
        name: isText ? 'NAI Text Studio' : 'NAI Studio',
        transport: 'stdio',
        state: settings.studioMcpEnabled
            ? SettingsMcpState.unchecked
            : SettingsMcpState.disabled,
        mode: SettingsMcpMode.values.byName(settings.studioMcpExposure),
        enabled: settings.studioMcpEnabled,
        builtin: true,
        tools: isText ? naiTextAgentToolNames.length : naiAgentToolNames.length,
      ),
      for (final server in settings.mcpServers)
        settingsMcpServer(
          server,
          mcpStatus?.valueOrNull ?? '',
          connecting:
              controller?.selected?.starting == true ||
              mcpStatus?.isLoading == true,
          pending:
              controller?.selected?.client != null &&
              controller!.selected!.extensionSignature !=
                  settings.extensionSignatureFor(
                    controller.selected!.workspace.id,
                  ),
          canCheck:
              controller?.selected?.running != true &&
              controller?.selected?.starting != true,
        ),
    ],
    tools: defaultTools,
    dataPath: store.root.path,
    workspaces: inventory?.workspaces ?? 0,
    sessions: inventory?.sessions ?? 0,
    trashCount: trash?.length ?? 0,
    trashBytes: trash?.fold<int>(0, (sum, item) => sum + item.bytes) ?? 0,
    quick: quick.$1,
    quickDefault: quick.$2,
  );
}

/// About four characters per token; display only.
int _tokens(Object value) =>
    ((value is int ? value : '$value'.length) / 4).ceil();

/// Measured from the Pi 1.3.0 request: 7 default tool schemas plus descriptions.
const _defaultToolTokens = 1300;
