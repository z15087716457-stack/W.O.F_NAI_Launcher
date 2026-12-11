import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils/file_explorer_utils.dart';
import '../../data/models/writing_studio/writing_studio_models.dart';
import '../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../providers/nai_agent/nai_agent_chatgpt_provider.dart';
import '../providers/nai_agent/nai_agent_model_provider.dart';
import '../providers/nai_agent/nai_text_agent_provider.dart';
import '../providers/nai_agent/text_scene_forge_session_provider.dart';
import '../providers/writing_studio/writing_studio_provider.dart';
import '../router/app_router.dart';
import '../ui/kit/ui_colors.dart';
import '../ui/kit/ui_text.dart';
import '../ui/writing_studio/writing_studio_contract.dart';
import '../ui/writing_studio/writing_studio_view.dart';

/// 写作工坊接线层：负责连接 Riverpod 状态、模型配置、原生文件夹选择、校验/导出弹窗与右侧资料员抽屉。
class WritingStudioWiring extends ConsumerStatefulWidget {
  const WritingStudioWiring({super.key});

  @override
  ConsumerState<WritingStudioWiring> createState() =>
      _WritingStudioWiringState();
}

class _WritingStudioWiringState extends ConsumerState<WritingStudioWiring> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(writingStudioControllerProvider.notifier).ensureLoaded());
    });
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
      );
  }

  Future<void> _mountFolder() async {
    final path = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '选择已有本地写作工作区目录',
    );
    if (path == null || path.trim().isEmpty) return;
    try {
      final mountedEntry = await ref
          .read(writingStudioControllerProvider.notifier)
          .mountExternalFolder(path);
      _showSnack(
        '已挂载「${mountedEntry.name}」（${mountedEntry.kind == WritingProjectKind.series ? '系列多世界' : '单书项目'}）',
      );
    } catch (e) {
      _showSnack('挂载失败：$e');
    }
  }

  Future<void> _createProjectDialog() async {
    final result = await showDialog<
      ({String name, WritingProjectKind kind, String worldName})
    >(
      context: context,
      builder: (_) => const _CreateProjectDialog(),
    );
    if (result == null || result.name.isEmpty) return;
    try {
      await ref
          .read(writingStudioControllerProvider.notifier)
          .createProject(
            name: result.name,
            kind: result.kind,
            initialWorldName: result.worldName.isEmpty
                ? null
                : result.worldName,
          );
      _showSnack('已新建写作项目「${result.name}」');
    } catch (e) {
      _showSnack('新建失败：$e');
    }
  }

  Future<void> _createWorldDialog() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _SingleTextInputDialog(
        title: '新建系列世界',
        label: '世界名称',
        hint: '例如：泊舟',
        allowEmpty: false,
      ),
    );
    if (name == null || name.isEmpty) return;
    try {
      await ref
          .read(writingStudioControllerProvider.notifier)
          .createWorld(name);
      _showSnack('已创建新世界「$name」');
    } catch (e) {
      _showSnack('创建世界失败：$e');
    }
  }

  Future<void> _createChapterDialog() async {
    final title = await showDialog<String>(
      context: context,
      builder: (_) => const _SingleTextInputDialog(
        title: '新建下一章',
        label: '章节标题',
        hint: '留空则默认「未命名章节」',
        allowEmpty: true,
      ),
    );
    if (title == null) return;
    try {
      final rel = await ref
          .read(writingStudioControllerProvider.notifier)
          .createNextChapter(title);
      if (rel != null) _showSnack('已创建 $rel');
    } catch (e) {
      _showSnack('创建章节失败：$e');
    }
  }

  Future<void> _runCheckDialog() async {
    final ctrl = ref.read(writingStudioControllerProvider.notifier);
    final report = await ctrl.runCheck(fix: false);
    if (!mounted || report == null) return;
    final c = context.ui;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.panel,
        title: Text(
          report.ok ? '工作区校验通过' : '发现 ${report.issues.length} 项格式或边界问题',
          style: UiText.sans(15, weight: FontWeight.w600, color: c.ink),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460, maxHeight: 360),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Text(
                  '世界/书目：${report.world} · ${report.chapterCount} 章 · ${report.totalWords} 字 · note.md ${report.noteChars}/${report.noteLimit} 字',
                  style: UiText.mono(11.5, color: c.muted),
                ),
                if (report.issues.isEmpty)
                  Text(
                    '所有章节编号连续，编码为 UTF-8 无 BOM + LF，note.md 未超限。',
                    style: UiText.sans(12.5, color: c.ok),
                  )
                else
                  for (final issue in report.issues)
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: c.card,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: c.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            issue.relativePath,
                            style: UiText.mono(11, color: c.amber),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            issue.message,
                            style: UiText.sans(12, color: c.ink),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ),
        actions: [
          if (report.issues.any((i) => i.fixable))
            OutlinedButton(
              onPressed: () async {
                Navigator.pop(ctx);
                final fixed = await ctrl.runCheck(fix: true);
                if (fixed != null) {
                  _showSnack('已自动修复 ${fixed.fixedCount} 个文件的编码与行尾');
                }
              },
              child: const Text('一键修复编码与行尾'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Future<void> _runExportDialog() async {
    try {
      final res = await ref
          .read(writingStudioControllerProvider.notifier)
          .runExport();
      if (!mounted || res == null) return;
      final c = context.ui;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: c.panel,
          title: Text(
            '导出完成 · ${res.world}',
            style: UiText.sans(15, weight: FontWeight.w600, color: c.ink),
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Text(
                  '共导出 ${res.chapterCount} 章 · ${res.totalWords} 字',
                  style: UiText.mono(12, color: c.ok),
                ),
                SelectableText(
                  'EPUB：${res.epubPath}\nTXT：${res.txtPath}',
                  style: UiText.mono(11, color: c.muted),
                ),
              ],
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () {
                Navigator.pop(ctx);
                unawaited(FileExplorerUtils.openDirectory(res.epubPath));
              },
              child: const Text('打开导出目录'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('完成'),
            ),
          ],
        ),
      );
    } catch (e) {
      _showSnack('导出失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(writingStudioControllerProvider);
    final ctrl = ref.read(writingStudioControllerProvider.notifier);
    final config = ref.watch(promptAssistantConfigProvider);
    final chatGpt = ref.watch(naiAgentChatGptProvider);
    final textAgentWindow = ref.watch(textAgentWindowControllerProvider);
    final persistedDockOpen = ref.watch(textAgentDockExpandedProvider);
    final dockOpen = textAgentWindow.presentationExpanded ?? persistedDockOpen;

    final availableModels = <WritingModelChoice>[
      for (final prov in config.providers.where((p) => p.enabled))
        for (final m in config.models.where(
          (m) =>
              m.providerId == prov.id &&
              !m.isPlaceholder &&
              m.supportsTools != false,
        ))
          WritingModelChoice(
            providerId: prov.id,
            providerName: prov.name,
            modelId: m.name,
            label: m.displayName.isEmpty ? m.name : m.displayName,
            efforts: naiAgentReasoningEfforts(prov, m),
            isFast: RegExp(
              r'flash|haiku|mini|lite|fast',
              caseSensitive: false,
            ).hasMatch('${m.name} ${m.displayName}'),
          ),
      for (final m in chatGpt.models)
        WritingModelChoice(
          providerId: chatGptAgentProviderId,
          providerName: chatGptAgentProviderName,
          modelId: m.id,
          label: m.name,
          efforts: m.efforts,
          isFast: RegExp(
            r'mini|nano|fast',
            caseSensitive: false,
          ).hasMatch(m.name),
        ),
    ];

    final project = s.activeProject;
    final writerResolved = project != null
        ? ctrl.resolveWriterModel(project)
        : ('', '', 'high');
    final archResolved = project != null
        ? ctrl.resolveArchivistModel(project)
        : ('', '', 'low');

    final data = WritingStudioViewData(
      loaded: s.loaded,
      loading: s.loading,
      projects: s.projects,
      activeProject: project,
      snapshot: s.snapshot,
      stageMode: s.stageMode,
      activeDocPath: s.activeDocPath,
      activeDocLines: s.activeDocLines,
      activeDocEditedDirty: s.activeDocEditedDirty,
      highlightStartLine: s.highlightStartLine,
      highlightEndLine: s.highlightEndLine,
      jumpBannerReason: s.jumpBannerReason,
      pendingDiff: s.pendingDiff,
      canUndoWrite: s.lastUndoFile != null,
      writerTurns: s.writerTurns,
      writerRunning: s.writerRunning,
      writerContextTokens: s.writerContextTokens,
      writerContextWindow: s.writerContextWindow,
      archivistBusy: s.archivistBusy,
      archivistDockOpen: dockOpen,
      availableModels: availableModels,
      resolvedWriterProviderId: writerResolved.$1,
      resolvedWriterModelId: writerResolved.$2,
      resolvedWriterEffort: writerResolved.$3 ?? 'high',
      resolvedArchivistProviderId: archResolved.$1,
      resolvedArchivistModelId: archResolved.$2,
      resolvedArchivistEffort: archResolved.$3 ?? 'low',
      lastNotice: s.lastNotice,
    );

    final actions = WritingStudioActions(
      onMountFolder: () => unawaited(_mountFolder()),
      onCreateProject: () => unawaited(_createProjectDialog()),
      onSelectProject: (id) => unawaited(ctrl.selectProject(id)),
      onUnlinkProject: (id) => unawaited(ctrl.unlinkProject(id)),
      onSelectWorld: (w) => unawaited(ctrl.selectWorld(w)),
      onCreateWorld: () => unawaited(_createWorldDialog()),
      onCreateChapter: () => unawaited(_createChapterDialog()),
      onSetStageMode: ctrl.setStageMode,
      onOpenDocument: (path) => unawaited(ctrl.openDocument(path)),
      onJumpToLocation: (loc) => unawaited(ctrl.jumpToLocation(loc)),
      onClearJumpHighlight: ctrl.clearJumpHighlight,
      onSaveInlineLines: (lines) =>
          unawaited(ctrl.saveInlineDocumentLines(lines)),
      onNotifyArchivistRecheck: () =>
          unawaited(ctrl.notifyArchivistRecheckCurrentDoc()),
      onApprovePendingDiff: () => unawaited(ctrl.approvePendingDiff()),
      onRejectPendingDiff: ctrl.rejectPendingDiff,
      onUndoLastWrite: () => unawaited(ctrl.undoLastFileWrite()),
      onSendWriterMessage: (text) => unawaited(ctrl.sendWriterMessage(text)),
      onStopWriter: () => unawaited(ctrl.stopWriter()),
      onStartNewWriterSession: () => unawaited(ctrl.startNewWriterSession()),
      onSetWriterModel: (pid, mid) => unawaited(ctrl.setWriterModel(pid, mid)),
      onSetWriterEffort: (e) => unawaited(ctrl.setWriterEffort(e)),
      onSetArchivistEnabled: (enabled) {
        unawaited(ctrl.setArchivistEnabled(enabled));
        if (!enabled && dockOpen) {
          unawaited(ref.read(textAgentWindowControllerProvider).close());
        }
      },
      onSetArchivistModel: (pid, mid) =>
          unawaited(ctrl.setArchivistModel(pid, mid)),
      onSetArchivistEffort: (e) => unawaited(ctrl.setArchivistEffort(e)),
      onSetWritePermission: (perm) => unawaited(ctrl.setWritePermission(perm)),
      onToggleArchivistDock: () {
        ref.read(textSceneForgeTargetProvider.notifier).state = null;
        unawaited(ref.read(textAgentWindowControllerProvider).toggle());
      },
      onOpenArchivistDock: () {
        ref.read(textSceneForgeTargetProvider.notifier).state = null;
        if (!dockOpen) {
          unawaited(ref.read(textAgentWindowControllerProvider).open());
        }
      },
      onRunCheck: () => unawaited(_runCheckDialog()),
      onRunExport: () => unawaited(_runExportDialog()),
      onRunQuickAudit: () => unawaited(ctrl.runQuickParallelAudit()),
      onOpenWorkspaceFolder: () {
        final root = project?.rootPath;
        if (root != null && root.isNotEmpty) {
          unawaited(FileExplorerUtils.openDirectory(root));
        }
      },
      onOpenModelSettings: () => context.go(
        Uri(
          path: AppRoutes.settings,
          queryParameters: const {'section': 'models'},
        ).toString(),
      ),
      onRefreshWorkspace: () => unawaited(ctrl.refreshWorkspace()),
    );

    return WritingStudioView(data: data, actions: actions);
  }
}

class _CreateProjectDialog extends StatefulWidget {
  const _CreateProjectDialog();

  @override
  State<_CreateProjectDialog> createState() => _CreateProjectDialogState();
}

class _CreateProjectDialogState extends State<_CreateProjectDialog> {
  final _nameCtrl = TextEditingController();
  final _worldCtrl = TextEditingController();
  var _kind = WritingProjectKind.singleBook;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _worldCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return AlertDialog(
      backgroundColor: c.panel,
      title: Text(
        '新建写作项目',
        style: UiText.sans(15.5, weight: FontWeight.w600, color: c.ink),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            TextField(
              controller: _nameCtrl,
              autofocus: true,
              style: UiText.sans(13.5, color: c.ink),
              decoration: InputDecoration(
                labelText: '项目 / 书名',
                hintText: '例如：雾港夜行记',
                labelStyle: UiText.sans(12, color: c.muted),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text('目录结构模式', style: UiText.sans(12, color: c.muted)),
                SegmentedButton<WritingProjectKind>(
                  segments: const [
                    ButtonSegment(
                      value: WritingProjectKind.singleBook,
                      label: Text('单书项目'),
                    ),
                    ButtonSegment(
                      value: WritingProjectKind.series,
                      label: Text('系列多世界'),
                    ),
                  ],
                  selected: {_kind},
                  onSelectionChanged: (s) => setState(() => _kind = s.first),
                ),
              ],
            ),
            if (_kind == WritingProjectKind.series)
              TextField(
                controller: _worldCtrl,
                style: UiText.sans(13.5, color: c.ink),
                decoration: InputDecoration(
                  labelText: '首个世界名称',
                  hintText: '例如：第一世界',
                  labelStyle: UiText.sans(12, color: c.muted),
                ),
              ),
            Text(
              _kind == WritingProjectKind.singleBook
                  ? '将自动生成 正文/、大纲.md、资料/索引.md、人设.md、note.md（全 UTF-8 LF）。'
                  : '将按系列目录生成 正文/<世界>/、大纲/<世界>.md、资料/<世界>.md、世界图鉴/<世界>.md、note.md。',
              style: UiText.sans(11.5, color: c.faint),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('取消', style: UiText.sans(12.5, color: c.muted)),
        ),
        FilledButton(
          onPressed: () {
            final name = _nameCtrl.text.trim();
            if (name.isEmpty) return;
            Navigator.pop(context, (
              name: name,
              kind: _kind,
              worldName: _worldCtrl.text.trim(),
            ));
          },
          child: Text('创建', style: UiText.sans(12.5, color: c.bg)),
        ),
      ],
    );
  }
}

class _SingleTextInputDialog extends StatefulWidget {
  const _SingleTextInputDialog({
    required this.title,
    required this.label,
    required this.hint,
    required this.allowEmpty,
  });

  final String title;
  final String label;
  final String hint;
  final bool allowEmpty;

  @override
  State<_SingleTextInputDialog> createState() => _SingleTextInputDialogState();
}

class _SingleTextInputDialogState extends State<_SingleTextInputDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _ctrl.text.trim();
    if (!widget.allowEmpty && text.isEmpty) return;
    Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return AlertDialog(
      backgroundColor: c.panel,
      title: Text(
        widget.title,
        style: UiText.sans(15, weight: FontWeight.w600, color: c.ink),
      ),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        style: UiText.sans(13.5, color: c.ink),
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: widget.label,
          hintText: widget.hint,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('创建')),
      ],
    );
  }
}
