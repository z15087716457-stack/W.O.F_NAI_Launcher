import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_version.dart';
import '../../../core/rag/rag_client.dart';
import '../../../core/rag/rag_platform.dart';
import '../../../core/rag/rag_settings.dart';
import '../../../core/services/app_visibility.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/models/upscale/local_upscale_models.dart';
import '../../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../../../data/providers/account_manager_provider.dart';
import '../../providers/canvas_channel_provider.dart';
import '../../providers/krita/krita_bridge_notifier.dart';
import '../../providers/nai_agent/nai_agent_window_controller.dart';
import '../../providers/nai_agent/nai_agent_workspace_provider.dart';
import '../../providers/nai_agent/nai_text_agent_provider.dart';
import '../../providers/text_studio/text_studio_provider.dart';
import '../../providers/notification_settings_provider.dart';
import '../../providers/online_gallery_blacklist_provider.dart';
import '../../providers/rag_model_download_provider.dart';
import '../../providers/rag_provider.dart';
import '../../providers/settings_navigation_provider.dart';
import '../../ui/settings/settings_contract.dart';
import '../../ui/settings/settings_format.dart';
import '../../ui/settings/settings_page.dart';
import '../../ui/settings/settings_search.dart';
import '../../widgets/common/app_toast.dart';
import '../../widgets/common/local_upscale_labels.dart';
import '../../widgets/danbooru_login_dialog.dart';
import 'settings_accounts.dart';
import 'settings_agent.dart';
import 'settings_agent_quick.dart';
import 'settings_backups.dart';
import 'settings_installation_import.dart';
import 'settings_connections.dart';
import 'settings_data.dart';
import 'settings_edits.dart';
import 'settings_inventory.dart';
import 'settings_caches.dart';
import 'settings_dictionary_update.dart';
import 'settings_models.dart';
import 'providers_workbench.dart';
import 'settings_rag.dart';
import 'settings_rag_startup.dart';
import 'settings_shortcuts.dart';
import 'settings_storage.dart';
import 'settings_system.dart';
import 'settings_upscale.dart';
import 'settings_values.dart';

SettingsPageId settingsPageForLegacy(int section, {bool bridge = false}) =>
    switch (section) {
      0 => SettingsPageId.account,
      1 => SettingsPageId.appearance,
      2 => SettingsPageId.generation,
      3 => SettingsPageId.storage,
      4 => SettingsPageId.privacy,
      5 => SettingsPageId.network,
      6 => SettingsPageId.shortcuts,
      7 => SettingsPageId.models,
      8 => SettingsPageId.bridges,
      9 => SettingsPageId.about,
      10 => SettingsPageId.upscale,
      11 => SettingsPageId.agent,
      12 => SettingsPageId.rag,
      _ => SettingsPageId.overview,
    };

SettingsPageId settingsPageFromUri(Uri uri) =>
    uri.queryParameters['bridge'] == '1'
    ? SettingsPageId.bridges
    : switch (uri.queryParameters['section']) {
        'local-upscale' || 'localUpscale' => SettingsPageId.upscale,
        'storage' => SettingsPageId.storage,
        'agent' => SettingsPageId.agent,
        'rag' => SettingsPageId.rag,
        'models' || 'promptAssistant' => SettingsPageId.models,
        'integrations' => SettingsPageId.bridges,
        'account' => SettingsPageId.account,
        'appearance' => SettingsPageId.appearance,
        'generation' => SettingsPageId.generation,
        'canvas' => SettingsPageId.canvas,
        'dictionaries' => SettingsPageId.dictionaries,
        'about' => SettingsPageId.about,
        'shortcuts' => SettingsPageId.shortcuts,
        'privacy' => SettingsPageId.privacy,
        'network' => SettingsPageId.network,
        _ => SettingsPageId.overview,
      };

/// Reusable dialogs remain owned by their existing providers.
class SettingsWiring extends ConsumerStatefulWidget {
  const SettingsWiring({
    super.key,
    this.initialPage = SettingsPageId.overview,
    this.initialQuery = '',
    this.initialAnchor,
  });
  final SettingsPageId initialPage;
  final String initialQuery;
  final String? initialAnchor;
  @override
  ConsumerState<SettingsWiring> createState() => _SettingsWiringState();
}

class _SettingsWiringState extends ConsumerState<SettingsWiring> {
  late SettingsPageId _page = widget.initialPage;
  Timer? _cacheTimer;
  @override
  void initState() {
    super.initState();
    AppVisibility.instance.addListener(_syncCacheTimer);
    _consumePendingSectionRequest();
    if (_page == SettingsPageId.agent) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncAgentScopeFromWorkspace();
      });
    }
  }

  void _consumePendingSectionRequest() {
    final accountReq = ref.read(settingsAccountOpenRequestProvider);
    final bridgeReq = ref.read(settingsBridgeOpenRequestProvider);
    final generationReq = ref.read(settingsGenerationOpenRequestProvider);
    if (accountReq > 0) {
      _page = SettingsPageId.account;
    } else if (bridgeReq > 0) {
      _page = SettingsPageId.bridges;
    } else if (generationReq > 0) {
      _page = SettingsPageId.generation;
    } else {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (accountReq > 0 &&
          ref.read(settingsAccountOpenRequestProvider) == accountReq) {
        ref.read(settingsAccountOpenRequestProvider.notifier).state = 0;
      }
      if (bridgeReq > 0 &&
          ref.read(settingsBridgeOpenRequestProvider) == bridgeReq) {
        ref.read(settingsBridgeOpenRequestProvider.notifier).state = 0;
      }
      if (generationReq > 0 &&
          ref.read(settingsGenerationOpenRequestProvider) == generationReq) {
        ref.read(settingsGenerationOpenRequestProvider.notifier).state = 0;
      }
    });
  }

  void _listenSectionRequest(StateProvider<int> provider, SettingsPageId page) {
    ref.listen(provider, (_, next) {
      if (next <= 0) return;
      setState(() => _page = page);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(provider) == next) {
          ref.read(provider.notifier).state = 0;
        }
      });
    });
  }

  void _syncAgentScopeFromWorkspace() {
    final mode = ref.read(studioWorkspaceModeProvider);
    ref
        .read(settingsAgentScopeProvider.notifier)
        .state = mode == StudioWorkspaceMode.text
        ? SettingsAgentScope.text
        : SettingsAgentScope.image;
  }

  @override
  void didUpdateWidget(covariant SettingsWiring oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialPage != widget.initialPage) {
      _page = widget.initialPage;
      if (_page == SettingsPageId.agent) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _syncAgentScopeFromWorkspace();
        });
      }
    }
  }

  @override
  void dispose() {
    AppVisibility.instance.removeListener(_syncCacheTimer);
    _cacheTimer?.cancel();
    super.dispose();
  }

  void _syncCacheTimer() {
    if (_page == SettingsPageId.dictionaries &&
        AppVisibility.instance.value &&
        ref
            .read(settingsValuesProvider)
            .flag(SettingKey.cacheStatsAutoRefresh)) {
      _cacheTimer ??= Timer.periodic(const Duration(seconds: 10), (_) {
        ref.invalidate(settingsCacheStatsProvider);
        ref.invalidate(settingsCacheFootprintProvider);
      });
    } else {
      _cacheTimer?.cancel();
      _cacheTimer = null;
    }
  }

  void _run(FutureOr<void> Function() action) {
    unawaited(
      Future<void>.sync(action).catchError((Object error) {
        if (mounted) {
          final l = context.l10n;
          if (error is RagException &&
              const {'source_changed', 'invalid_plan'}.contains(error.code)) {
            AppToast.info(context, l.set_rgPlanChanged);
            return;
          }
          AppToast.error(
            context,
            error is LocalUpscaleException
                ? localUpscaleErrorLabel(l, error.code)
                : l.styleExplore_operationFailed,
          );
        }
      }),
    );
  }

  Future<void> _pick(SettingKey key, SettingsValueLabel label) async {
    final before = ref.read(settingsValuesProvider)[key];
    final path =
        key == SettingKey.ragPythonPath || key == SettingKey.completionSoundFile
        ? (await FilePicker.platform.pickFiles(
            type: key == SettingKey.ragPythonPath && Platform.isMacOS
                ? FileType.any
                : FileType.custom,
            allowedExtensions: key == SettingKey.ragPythonPath
                ? (Platform.isMacOS ? null : ['exe'])
                : ['mp3', 'wav', 'ogg', 'flac'],
          ))?.files.single.path
        : await FilePicker.platform.getDirectoryPath();
    if (path == null || !mounted) return;
    if (ref.read(settingsValuesProvider)[key] != before) {
      throw StateError('Path changed while choosing');
    }
    await ref
        .read(settingsEditsProvider.notifier)
        .change(key, path, title: settingTitle(context, key), label: label);
  }

  Future<void> _openPath(SettingKey key) async {
    final folder = switch (key) {
      SettingKey.imageSavePath => SettingsFolder.images,
      SettingKey.vibePath => SettingsFolder.vibes,
      SettingKey.preciseRefPath => SettingsFolder.preciseRefs,
      SettingKey.appDataPath => SettingsFolder.appData,
      _ => null,
    };
    final storage = SettingsStorageActions(context, ref);
    if (folder != null) return storage.openFolder(folder);
    final value = ref.read(settingsValuesProvider)[key] as String?;
    if (value == null) throw StateError('A path has not been selected');
    await storage.open(
      File(value).existsSync() ? File(value).parent.path : value,
    );
  }

  Future<bool> _instructions(
    String global,
    String prefix,
    String expectedGlobal,
    String expectedPrefix,
  ) async {
    try {
      await ref
          .read(settingsAgentBackendProvider)
          .saveInstructions(
            global: global,
            prefix: prefix,
            expectedGlobal: expectedGlobal,
            expectedPrefix: expectedPrefix,
          );
      return true;
    } catch (_) {
      if (mounted) {
        AppToast.error(context, context.l10n.set_agInstructionsFailed);
      }
      return false;
    }
  }

  SettingsActions _actions(SettingsViewData data) {
    final label = settingsValueLabels(context, data);
    final edits = ref.read(settingsEditsProvider.notifier);
    final account = SettingsAccountActions(context, ref);
    final shortcuts = SettingsShortcutActions(context, ref);
    final storage = SettingsStorageActions(context, ref);
    final models = SettingsModelActions(context, ref);
    final agent = SettingsAgentActions(context, ref);
    final quick = SettingsQuickActions(context, ref);
    final agentBackend = ref.read(settingsAgentBackendProvider);
    final rag = ref.read(ragControllerProvider.notifier);
    final plans = ref.read(settingsRagSessionProvider.notifier);
    final ragStartup = ref.read(settingsRagStartupProvider.notifier);
    final upscale = ref.read(settingsUpscaleOperationProvider.notifier);
    final connections = SettingsConnectionActions(context, ref);
    final backup = SettingsBackupActions(context);
    final system = SettingsSystemActions(context, ref);
    return SettingsActions(
      onOpenPage: (page) {
        if (page == SettingsPageId.agent && _page != SettingsPageId.agent) {
          _syncAgentScopeFromWorkspace();
        }
        setState(() {
          _page = page;
        });
      },
      onChanged: (key, value) => _run(
        () => edits.change(
          key,
          value,
          title: settingTitle(context, key),
          label: label,
        ),
      ),
      onReset: (key) => _run(
        () => edits.reset(key, title: settingTitle(context, key), label: label),
      ),
      onResetPage: (page) => _run(
        () => edits.resetPage(
          page,
          title: SettingsFormat.page(context, page),
          label: label,
        ),
      ),
      onUndo: (id) => _run(() => edits.undo(id)),
      onPickPath: (key) => _run(() => _pick(key, label)),
      onOpenPath: (key) => _run(() => _openPath(key)),
      onRestart: () => _run(system.restart),
      onPreviewSound: () => _run(() async {
        final sound = ref
            .read(notificationSettingsNotifierProvider)
            .customSoundPath;
        if (!await ref.read(notificationSoundPreviewProvider)(sound)) {
          throw StateError('Sound preview failed');
        }
      }),
      onPreviewNotification: () =>
          AppToast.success(context, context.l10n.set_apPreview),
      onSwitchAccount: (id) => _run(() => account.switchTo(id)),
      onAddAccount: () => _run(account.add),
      onEditAccount: (id) => _run(() => account.edit(id)),
      onUpdateCredentials: (id) => _run(() => account.credentials(id)),
      onSetDefaultAccount: (id) => _run(
        () => ref
            .read(accountManagerNotifierProvider.notifier)
            .setDefaultAccountId(id),
      ),
      onDeleteAccount: (id) => _run(() => account.delete(id)),
      onOpenAccountPortal: () => _run(account.portal),
      onChannelChanged: (value) => _run(
        () => ref.read(canvasChannelNotifierProvider.notifier).set(value),
      ),
      onShortcutRecorded: (id, keys) => _run(() => shortcuts.record(id, keys)),
      onShortcutCleared: (id) => _run(() => shortcuts.clear(id)),
      onShortcutReset: (id) => _run(() => shortcuts.reset(id)),
      onShortcutsResetAll: () => _run(shortcuts.resetAll),
      onShortcutsImport: () => _run(shortcuts.importConfig),
      onShortcutsExport: () => _run(shortcuts.exportConfig),
      onShowShortcutHelp: shortcuts.help,
      onRecomputeStorage: storage.recount,
      onRefreshStorageSilently: storage.refresh,
      onAddGalleryRoot: () => _run(storage.addRoot),
      onRemoveGalleryRoot: (id) => _run(() => storage.removeRoot(id)),
      onOpenGalleryRoot: (id) => _run(() => storage.open(id)),
      onImportTagIndex: () => _run(storage.importTags),
      onRescanGallery: () => _run(storage.rescan),
      onCleanThumbnails: () => _run(storage.cleanThumbnails),
      onCleanDraftBackups: () => _run(storage.cleanDraftBackups),
      onOpenFolder: (folder) => _run(() {
        if (folder == SettingsFolder.agent &&
            _page == SettingsPageId.agent &&
            ref.read(settingsAgentScopeProvider) == SettingsAgentScope.text) {
          return agentBackend.openPath(
            ref.read(textAgentWorkspaceStoreProvider).root.path,
          );
        }
        return storage.openFolder(folder);
      }),
      onClearCache: (kind) => _run(() => storage.clearCache(kind)),
      onResetCacheStats: storage.resetStatistics,
      onUpdateDictionary: (kind) => _run(
        () => ref.read(settingsDictionaryUpdateProvider.notifier).start(kind),
      ),
      onCheckDictionaryUpdates: () => _run(() {
        ref.invalidate(settingsDictionaryDataProvider);
        return ref.read(settingsDictionaryUpdateProvider.notifier).check();
      }),
      onCancelDictionaryUpdate: () =>
          ref.read(settingsDictionaryUpdateProvider.notifier).cancel(),
      providers: workbenchActions(
        ref.read(providersWorkbenchProvider.notifier),
        _run,
        onAccountConnected: models.showChatGptPlanNotice,
      ),
      onImportModelConfig: () => _run(models.importConfig),
      onCopyModelConfig: () => _run(models.copy),
      onAssign:
          (
            task, {
            providerId,
            modelId,
            presetId,
            reasoningEffort,
            clearReasoningEffort = false,
          }) => _run(
            () => models.assign(
              task,
              providerId: providerId,
              modelId: modelId,
              presetId: presetId,
              reasoningEffort: reasoningEffort,
              clearReasoningEffort: clearReasoningEffort,
            ),
          ),
      onEditPreset: (id) => _run(() => models.editPreset(id)),
      onRequestDetails: (id) => _run(() => models.requestDetails(id)),
      onDeletePreset: (id) => _run(() => models.deletePreset(id)),
      onSaveInstructions:
          ({
            required global,
            required prefix,
            required expectedGlobal,
            required expectedPrefix,
          }) => _instructions(global, prefix, expectedGlobal, expectedPrefix),
      onSaveSystemPrompt:
          ({
            required scope,
            required text,
            required workspaceId,
            required expectedText,
          }) async {
            try {
              await agentBackend.saveSystemPrompt(
                scope: scope,
                text: text,
                workspaceId: workspaceId,
                expectedGlobal: expectedText,
                expectedWorkspace: expectedText,
              );
              return true;
            } catch (_) {
              return false;
            }
          },
      onSelectAgentWorkspace: agentBackend.selectWorkspace,
      onSaveWorkspacePrefix:
          ({required text, required workspaceId, required expectedText}) async {
            try {
              await agentBackend.saveSystemPrompt(
                prefix: true,
                scope: SettingsPromptScope.workspace,
                text: text,
                workspaceId: workspaceId,
                expectedGlobal: null,
                expectedWorkspace: expectedText,
              );
              return true;
            } catch (_) {
              return false;
            }
          },
      onViewBuiltinPrompt: () => _run(() => agent.viewPrompt(builtin: true)),
      onViewFinalPrompt: () => _run(agent.viewPrompt),
      onSwitchAgentScope: (scope) =>
          ref.read(settingsAgentScopeProvider.notifier).state = scope,
      onSaveStoryGmPrompt: ({required text, required expectedText}) async {
        try {
          await agentBackend.saveStoryGmPrompt(
            text: text,
            expectedText: expectedText,
          );
          return true;
        } catch (_) {
          return false;
        }
      },
      onViewStoryGmBuiltinPrompt: () =>
          _run(() => agent.viewPrompt(storyGm: true)),
      onExtensionEnabled: (id, value) =>
          _run(() => agentBackend.extension(id, enabled: value)),
      onRemoveExtension: (id) =>
          _run(() => agentBackend.extension(id, remove: true)),
      onAddExtension: (directory) => _run(() => agent.addExtension(directory)),
      onSkillEnabled: (id, value) =>
          _run(() => agentBackend.skill(id, enabled: value)),
      onSkillManual: (id, value) =>
          _run(() => agentBackend.skill(id, manual: value)),
      onViewSkill: (id) => _run(() => agent.viewSkill(id)),
      onOpenSkillFolder: (id) =>
          _run(() => agentBackend.openPath(agentBackend.skillFolder(id))),
      onRemoveSkill: (id) => _run(() => agent.removeSkill(id)),
      onAddSkill: () => _run(agent.addSkill),
      onNewSkill: () => _run(agent.newSkill),
      onOpenSkillRoot: (source) =>
          _run(() => agentBackend.openPath(agentBackend.skillRoot(source))),
      onMcpEnabled: (id, value) =>
          _run(() => agentBackend.mcp(id, enabled: value)),
      onMcpMode: (id, mode) => _run(() => agentBackend.mcp(id, mode: mode)),
      onMcpLogin: (id) => _run(() => agentBackend.mcpLogin(id)),
      onMcpCheck: (id) => _run(() => agentBackend.checkMcp(id)),
      onEditMcp: (id) => _run(() => agent.editMcp(id)),
      onRemoveMcp: (id) => _run(() => agentBackend.mcp(id, remove: true)),
      onEditQuick: (id) => _run(() => quick.edit(id)),
      onRemoveQuick: (id) => _run(() => quick.remove(id)),
      onMoveQuick: (id, delta) => _run(() => quick.move(id, delta)),
      onRestoreQuick: () => _run(quick.restore),
      onOpenTrash: () => _run(agent.openTrash),
      onOpenAgent: () => _run(() async {
        if (ref.read(settingsAgentScopeProvider) == SettingsAgentScope.text) {
          ref.read(studioWorkspaceModeProvider.notifier).state =
              StudioWorkspaceMode.text;
          if (!ref.read(textAgentDockExpandedProvider)) {
            await ref.read(textAgentWindowControllerProvider).toggle();
          }
          if (mounted) context.go('/generation');
          return;
        }
        ref.read(studioWorkspaceModeProvider.notifier).state =
            StudioWorkspaceMode.image;
        if (!ref.read(naiAgentUiPreferencesProvider).settings.panelExpanded) {
          await ref.read(naiAgentWindowControllerProvider).toggle();
        }
        if (mounted) context.go('/generation');
      }),
      onRagPause: (kind) =>
          _run(() => rag.pause(source: settingsRagSource(kind))),
      onRagResume: (kind) => _run(
        () => ragStartup.run(
          kind,
          () => rag.resume(source: settingsRagSource(kind)),
        ),
      ),
      onRagBuild: (kind) =>
          _run(() => ragStartup.run(kind, () => plans.preview(kind))),
      onRagRebuild: (kind) => _run(
        () => ragStartup.run(kind, () => plans.preview(kind, rebuild: true)),
      ),
      onRagStartPlan: () => _run(() async {
        final kind = ref.read(settingsRagSessionProvider).plan?.kind;
        if (kind != null) await ragStartup.run(kind, plans.start);
      }),
      onRagCancelPlan: plans.cancelPlan,
      onRagClear: (kind) =>
          _run(() => rag.clear(source: settingsRagSource(kind))),
      onRagRefresh: () => _run(rag.refresh),
      onRagCheckRuntime: () {
        ref.invalidate(ragRuntimeInfoProvider);
        ref.invalidate(ragEmbeddingFilesProvider);
        ref.invalidate(settingsRagWeightsProvider);
      },
      onRagInstallRuntime: ({required cuda}) =>
          _run(() => rag.installRuntime(cuda: cuda)),
      onRagCancelInstall: rag.cancelInstall,
      onRagUsePython: () => _run(() async {
        final environment = await ref.read(ragRuntimeInfoProvider.future);
        await rag.installRuntime(cuda: environment.cuda);
      }),
      onRagDownload: () => _run(
        () => ref
            .read(ragModelDownloadProvider.notifier)
            .prepare(
              chooseCuda: () async {
                if (!RagPlatform.host.supportsCuda) return false;
                final device = ref.read(ragSettingsProvider).device;
                if (device != RagDevice.auto) return device == RagDevice.cuda;
                final gpu = await ref.read(settingsGpuProvider.future);
                final version = gpu?.cuda.split('.');
                final major = int.tryParse(version?.firstOrNull ?? '') ?? 0;
                final minor =
                    int.tryParse(version?.elementAtOrNull(1) ?? '') ?? 0;
                return major > 12 || (major == 12 && minor >= 8);
              },
            ),
      ),
      onRagCancelDownload: () =>
          ref.read(ragModelDownloadProvider.notifier).cancel(),
      onUpscaleInstall: (id) => _run(() => upscale.install(id)),
      onUpscaleCancel: upscale.cancel,
      onUpscaleCopyDiagnostics: (text) =>
          _run(() => Clipboard.setData(ClipboardData(text: text))),
      onUpscaleRemove: (id) => _run(() => upscale.remove(id)),
      onUpscaleImport: () => _run(upscale.importModel),
      onCopyKritaEndpoint: () => _run(connections.copyEndpoint),
      onRegenerateKritaSession: () => _run(
        () =>
            ref.read(kritaBridgeNotifierProvider.notifier).regenerateSession(),
      ),
      onOpenKritaDiscovery: () => _run(connections.openDiscovery),
      onCopyAgentTakeover: () => _run(connections.copyTakeover),
      onEndAgentConnections: () => _run(
        () => ref.read(kritaBridgeNotifierProvider.notifier).disconnectAgents(),
      ),
      onTestComfy: () => _run(connections.testComfy),
      onCheckEndpoints: () =>
          _run(() => ref.read(settingsNetworkProvider.notifier).check()),
      onAddBlacklistTag: (tag) => _run(
        () => ref
            .read(onlineGalleryBlacklistNotifierProvider.notifier)
            .addLocalTag(tag),
      ),
      onRemoveBlacklistTag: (tag) => _run(
        () => ref
            .read(onlineGalleryBlacklistNotifierProvider.notifier)
            .removeLocalTag(tag),
      ),
      onSyncBlacklist: () => _run(
        () =>
            ref.read(onlineGalleryBlacklistNotifierProvider.notifier).syncNow(),
      ),
      onDanbooruLogin: () => _run(
        () => showDialog<void>(
          context: context,
          builder: (_) => const DanbooruLoginDialog(),
        ),
      ),
      onExportPreferences: () => _run(backup.exportConfig),
      onImportInstallation: Platform.isWindows
          ? () => _run(() => importInstallation(backup))
          : null,
      onImportPreferences: () => _run(backup.importConfig),
      onUndoImport: () => _run(backup.undoImport),
      onResetScopes: (scopes) => _run(() => backup.reset(scopes)),
      onRestoreBackup: (id) => _run(() => backup.restore(id)),
      onCheckUpdate: () => _run(system.checkUpdate),
      onInstallUpdate: () => _run(system.installUpdate),
      onOpenChangelog: () => _run(system.changelog),
      onCopyDiagnostics: () => _run(() async {
        final status = ref.read(ragControllerProvider);
        await Clipboard.setData(
          ClipboardData(
            text: settingsDiagnostics(
              version: AppVersion.fullVersion,
              os: Platform.operatingSystemVersion,
              runtime: Platform.version.split(' ').first,
              ragEnabled: ref.read(ragSettingsProvider).enabled,
              indexed: status.indexed,
              runtimeReady: status.runtimeReady,
              providers: ref
                  .read(promptAssistantConfigProvider)
                  .providers
                  .length,
            ),
          ),
        );
      }),
      onOpenRepository: () => _run(
        () => system.openUrl(
          'https://github.com/z15087716457-stack/W.O.F_NAI_Launcher',
        ),
      ),
      onOpenUpstream: () => _run(
        () => system.openUrl(
          'https://github.com/Aaalice233/Aaalice_NAI_Launcher',
        ),
      ),
      onOpenLicenses: system.licenses,
    );
  }

  @override
  Widget build(BuildContext context) {
    _listenSectionRequest(
      settingsAccountOpenRequestProvider,
      SettingsPageId.account,
    );
    _listenSectionRequest(
      settingsBridgeOpenRequestProvider,
      SettingsPageId.bridges,
    );
    _listenSectionRequest(
      settingsGenerationOpenRequestProvider,
      SettingsPageId.generation,
    );
    final data = settingsViewData(context, ref, _page);
    _syncCacheTimer();
    return SettingsPage(
      data: data,
      actions: _actions(data),
      initialQuery: widget.initialQuery,
      initialAnchor: widget.initialAnchor,
    );
  }
}
