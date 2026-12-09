import 'package:flutter/material.dart';
import 'package:nai_launcher/presentation/widgets/common/text_editing_shortcuts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_contract.dart';
import 'package:nai_launcher/presentation/ui/model_providers/model_providers_contract.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_fixture.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_page.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_intel.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_scale.dart';

/// 主导航宽度：页面可用宽度 = 窗口宽 − 48。
const settingsRail = 48.0;

/// 按“窗口宽”装一个设置页（扣掉主导航），关掉动画，带窗口按钮避让。
/// 页面切换和标量修改由 [SettingsHostState] 在本地套用，其余回调记进 [rec]。
Future<SettingsRecorder> pumpSettings(
  WidgetTester tester, {
  SettingsPageId page = SettingsPageId.overview,
  SettingsScene scene = SettingsScene.ready,
  SettingsViewData? data,
  double window = 1600,
  double height = 1000,
  double uiScale = 1,
  String locale = 'zh',
  bool dark = false,
  String initialQuery = '',
  ProvidersActions providers = const ProvidersActions(),
  ValueChanged<SettingsHostState>? onHost,

  /// Agent 页的分页（general / instructions / skills / tools）；装好后点过去。
  String? agentTab,
}) async {
  SettingsAgentPage.resetTab();
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(window - settingsRail * uiScale, height);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final rec = SettingsRecorder();
  await tester.pumpWidget(
    RepaintBoundary(
      key: const Key('settings-capture'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: dark ? GeistTheme.dark : GeistTheme.light,
        locale: locale.contains('_')
            ? Locale(locale.split('_')[0], locale.split('_')[1])
            : Locale(locale),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: UiScale(
            scale: uiScale,
            child: TextEditingShortcuts(child: child!),
          ),
        ),
        home: Scaffold(
          body: WindowChromeScope(
            child: SettingsHost(
              data:
                  data ??
                  SettingsFixture.view(page: page, scene: scene, dark: dark),
              rec: rec,
              initialQuery: initialQuery,
              providers: providers,
              onHost: onHost,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (agentTab != null) await openAgentTab(tester, agentTab);
  return rec;
}

/// 切到 Agent 页的某个分页（general / instructions / skills / tools）。
Future<void> openAgentTab(WidgetTester tester, String tab) async {
  await tester.tap(find.byKey(Key('agent-tab-$tab')));
  await tester.pumpAndSettle();
}

/// 记录回调。
class SettingsRecorder {
  final calls = <String>[];
  final changes = <(SettingKey, Object?)>[];
  final pages = <SettingsPageId>[];
  ChannelSettings? channel;

  /// onSaveSystemPrompt 的返回值（false = 模拟工作区已变 / 写入失败）。
  var promptResult = true;
  Future<bool> Function({required String global, required String prefix})?
  saveInstructions;
  Future<bool> Function({
    required SettingsPromptScope scope,
    required String? text,
    required String workspaceId,
  })?
  saveSystemPrompt;
  Future<bool> Function({
    required String? text,
    required String workspaceId,
    required String? expectedText,
  })?
  saveWorkspacePrefix;
  Future<bool> Function(String id)? selectWorkspace;

  bool has(String name) => calls.any((c) => c.startsWith(name));
}

class SettingsHost extends StatefulWidget {
  const SettingsHost({
    super.key,
    required this.data,
    required this.rec,
    this.initialQuery = '',
    this.providers = const ProvidersActions(),
    this.onHost,
  });
  final SettingsViewData data;
  final SettingsRecorder rec;
  final String initialQuery;
  final ProvidersActions providers;
  final ValueChanged<SettingsHostState>? onHost;

  @override
  State<SettingsHost> createState() => SettingsHostState();
}

class SettingsHostState extends State<SettingsHost> {
  late var data = widget.data;
  var _n = 0;

  void updateData(SettingsViewData next) => setState(() => data = next);

  @override
  void initState() {
    super.initState();
    widget.onHost?.call(this);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.rec;
    void call(String s) => r.calls.add(s);
    return SettingsPage(
      data: data,
      initialQuery: widget.initialQuery,
      actions: SettingsActions(
        onOpenPage: (p) {
          r.pages.add(p);
          setState(() => data = data.copyWith(page: p));
        },
        onChanged: (k, v) {
          r.changes.add((k, v));
          setState(
            () => data = data.copyWith(
              values: data.values.copyWith(k, v),
              lastChange: SettingsChange(
                id: 'c${++_n}',
                title: k.name,
                from: '',
                to: '$v',
                at: data.now,
              ),
            ),
          );
        },
        onReset: (k) => call('reset:${k.name}'),
        onResetPage: (p) => call('resetPage:${p.name}'),
        onRecomputeStorage: () => call('recomputeStorage'),
        onSelectAgentWorkspace: (id) async {
          call('selectWorkspace:$id');
          return await r.selectWorkspace?.call(id) ?? true;
        },
        onRemoveGalleryRoot: (id) => call('removeRoot:$id'),
        onCheckUpdate: () => call('checkUpdate'),
        onUndo: (id) => call('undo:$id'),
        onChannelChanged: (c) {
          r.channel = c;
          setState(
            () => data = data.copyWith(canvas: SettingsCanvasData(channel: c)),
          );
        },
        onShortcutRecorded: (id, keys) => call('record:$id:${keys.join('+')}'),
        onShortcutCleared: (id) => call('clearShortcut:$id'),
        onShortcutReset: (id) => call('resetShortcut:$id'),
        onSaveInstructions:
            ({
              required global,
              required prefix,
              required expectedGlobal,
              required expectedPrefix,
            }) async {
              call('saveInstructions:$global');
              return await r.saveInstructions?.call(
                    global: global,
                    prefix: prefix,
                  ) ??
                  true;
            },
        onSaveSystemPrompt:
            ({
              required scope,
              required text,
              required workspaceId,
              required expectedText,
            }) async {
              call('savePrompt:${scope.name}:${text ?? 'null'}:$workspaceId');
              return await r.saveSystemPrompt?.call(
                    scope: scope,
                    text: text,
                    workspaceId: workspaceId,
                  ) ??
                  r.promptResult;
            },
        onSaveWorkspacePrefix:
            ({
              required text,
              required workspaceId,
              required expectedText,
            }) async {
              call('savePrefix:${text ?? '<inherit>'}:$workspaceId');
              return await r.saveWorkspacePrefix?.call(
                    text: text,
                    workspaceId: workspaceId,
                    expectedText: expectedText,
                  ) ??
                  true;
            },
        onSwitchAgentScope: (scope) => call('switchAgentScope:${scope.name}'),
        onSaveStoryGmPrompt: ({required text, required expectedText}) async {
          call('saveStoryGmPrompt:${text ?? 'null'}');
          return true;
        },
        onViewStoryGmBuiltinPrompt: () => call('viewStoryGmBuiltin'),
        onDeleteAccount: (id) => call('deleteAccount:$id'),
        onSkillEnabled: (id, v) => call('skillEnabled:$id:$v'),
        onSkillManual: (id, v) => call('skillManual:$id:$v'),
        onViewSkill: (id) => call('viewSkill:$id'),
        onOpenSkillFolder: (id) => call('openSkill:$id'),
        onRemoveSkill: (id) => call('removeSkill:$id'),
        onAddSkill: () => call('addSkill'),
        onNewSkill: () => call('newSkill'),
        onEditQuick: (id) => call('editQuick:$id'),
        onRemoveQuick: (id) => call('removeQuick:$id'),
        onMoveQuick: (id, d) => call('moveQuick:$id:$d'),
        onRestoreQuick: () => call('restoreQuick'),
        onOpenSkillRoot: (s) => call('openSkillRoot:${s.name}'),
        onSwitchAccount: (id) => call('switchAccount:$id'),
        onClearCache: (k) => call('clearCache:${k.name}'),
        onCleanThumbnails: () => call('cleanThumbs'),
        onCleanDraftBackups: () => call('cleanDraftBackups'),
        onRagResume: (k) => call('ragResume:${k.name}'),
        onRagPause: (k) => call('ragPause:${k.name}'),
        onRagBuild: (k) => call('ragBuild:${k.name}'),
        onRagRebuild: (k) => call('ragRebuild:${k.name}'),
        onRagRefresh: () => call('ragRefresh'),
        onRagCheckRuntime: () => call('ragCheckRuntime'),
        onRagStartPlan: () => call('ragStartPlan'),
        onRagCancelPlan: () => call('ragCancelPlan'),
        onRagClear: (k) => call('ragClear:${k.name}'),
        onRagInstallRuntime: ({required cuda}) => call('ragInstall:$cuda'),
        onRagCancelInstall: () => call('ragCancelInstall'),
        onRagUsePython: () => call('ragUsePython'),
        onRagDownload: () => call('ragDownload'),
        onRagCancelDownload: () => call('ragCancelDownload'),
        onPickPath: (k) => call('pickPath:${k.name}'),
        onOpenPath: (k) => call('openPath:${k.name}'),
        onOpenFolder: (f) => call('openFolder:${f.name}'),
        onResetScopes: (s) =>
            call('resetScopes:${s.map((e) => e.name).join(',')}'),
        onAddBlacklistTag: (t) => call('addTag:$t'),
        onRemoveBlacklistTag: (t) => call('removeTag:$t'),
        onRestart: () => call('restart'),
        onRequestDetails: (id) => call('requestDetails:$id'),
        onUpdateDictionary: (kind) => call('updateDictionary:${kind.name}'),
        onCheckDictionaryUpdates: () => call('checkDictionaryUpdates'),
        onCancelDictionaryUpdate: () => call('cancelDictionaryUpdate'),
        onTestComfy: () => call('testComfy'),
        onUpscaleInstall: (id) => call('install:$id'),
        onUpscaleCancel: (id) => call('cancel:$id'),
        onUpscaleCopyDiagnostics: (text) => call('upscaleDiagnostics:$text'),
        onAssign:
            (
              t, {
              providerId,
              modelId,
              presetId,
              reasoningEffort,
              clearReasoningEffort = false,
            }) => call(
              'assign:${t.name}:$providerId:$modelId:$reasoningEffort:$clearReasoningEffort',
            ),
        onCopyDiagnostics: () => call('copyDiagnostics'),
        onCopyModelConfig: () => call('copyModelConfig'),
        onCopyAgentTakeover: () => call('copyAgentTakeover'),
        onEndAgentConnections: () => call('endAgentConnections'),
        providers: widget.providers,
      ),
    );
  }
}
