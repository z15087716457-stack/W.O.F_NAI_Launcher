import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;

import '../../core/services/system_font_service.dart';
import '../../core/utils/file_explorer_utils.dart';
import '../../data/models/text_studio/text_studio_models.dart';
import '../../data/models/writing_studio/writing_studio_models.dart';
import '../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../providers/nai_agent/nai_agent_chatgpt_provider.dart';
import '../providers/nai_agent/nai_agent_model_provider.dart';
import '../providers/nai_agent/nai_text_agent_provider.dart';
import '../providers/nai_agent/text_scene_forge_session_provider.dart';
import '../providers/text_studio/text_studio_provider.dart';
import '../providers/writing_studio/writing_studio_provider.dart';
import '../router/app_router.dart';
import '../ui/kit/ui_colors.dart';
import '../ui/kit/ui_studio_dialog.dart';
import '../ui/kit/ui_svg_icon.dart';
import '../ui/kit/ui_text.dart';
import '../ui/writing_studio/writing_studio_contract.dart';
import '../ui/writing_studio/writing_studio_icons.dart';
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
    final result = await showStudioDialog<
      ({
        WritingEngineMode engine,
        String name,
        WritingProjectKind kind,
        String worldName,
      })
    >(
      context: context,
      builder: (_) => const _CreateProjectDialog(),
    );
    if (result == null || result.name.isEmpty) return;
    try {
      if (result.engine == WritingEngineMode.nai) {
        ref.read(textStudioControllerProvider.notifier).createStory(
          mode: TextStoryMode.story,
          title: result.name,
          opening: '',
          engine: TextStoryEngine.officialNai,
        );
        await ref
            .read(writingStudioControllerProvider.notifier)
            .setEngineMode(WritingEngineMode.nai);
        _showSnack('已新建 NovelAI 官方续写「${result.name}」');
        return;
      }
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
    final name = await showStudioDialog<String>(
      context: context,
      builder: (_) => const _SingleTextInputDialog(
        title: '新建系列世界',
        subtitle: '将在当前系列下创建独立的世界正文与资料目录。',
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
    final title = await showStudioDialog<String>(
      context: context,
      builder: (_) => const _SingleTextInputDialog(
        title: '新建下一章',
        subtitle: '按顺序自动递增章节编号并写入正文目录。',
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

  Future<void> _openExportDir(String dirPath) async {
    try {
      await FileExplorerUtils.openDirectory(dirPath);
    } catch (e) {
      _showSnack('无法打开导出目录：$e');
    }
  }

  Future<void> _revealExportFile(String filePath) async {
    try {
      await FileExplorerUtils.revealFile(filePath);
    } catch (e) {
      _showSnack('无法定位文件：$e');
    }
  }

  Future<int?> _safeFileSize(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) return await f.length();
    } catch (_) {}
    return null;
  }

  Future<void> _runExportDialog() async {
    try {
      final res = await ref
          .read(writingStudioControllerProvider.notifier)
          .runExport();
      if (!mounted || res == null) return;
      final epubBytes = await _safeFileSize(res.epubPath);
      final txtBytes = await _safeFileSize(res.txtPath);
      if (!mounted) return;
      final exportDir = p.dirname(res.epubPath);
      await showDialog<void>(
        context: context,
        builder: (ctx) => _WritingExportSuccessDialog(
          result: res,
          exportDir: exportDir,
          epubBytes: epubBytes,
          txtBytes: txtBytes,
          onOpenDir: () => unawaited(_openExportDir(exportDir)),
          onRevealFile: (path) => unawaited(_revealExportFile(path)),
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
    final systemFonts =
        ref.watch(systemFontsProvider).valueOrNull ?? const <String>[];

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
      engineMode: s.engineMode,
      docFontFamily: s.docFontFamily,
      availableSystemFonts: systemFonts,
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
      onSetDocFontFamily: (font) => unawaited(ctrl.setDocFontFamily(font)),
      onSetEngineMode: (mode) => unawaited(ctrl.setEngineMode(mode)),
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
  var _engine = WritingEngineMode.pi;
  var _kind = WritingProjectKind.singleBook;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _worldCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(context, (
      engine: _engine,
      name: name,
      kind: _kind,
      worldName: _worldCtrl.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final isPi = _engine == WritingEngineMode.pi;
    return StudioDialogFrame(
      width: 468,
      title: '新建写作项目',
      subtitle: '选择写作引擎与本地目录骨架，立即初始化项目工作区。',
      footerLeading: Text(
        isPi ? '本地 Markdown 零锁死 · UTF-8 LF' : 'NovelAI 官方续写 · 原生滑窗与采样预设',
      ),
      actions: [
        StudioDialogBtn(
          label: '取消',
          onPressed: () => Navigator.pop(context),
        ),
        StudioDialogBtn(
          label: '创建项目',
          tone: StudioDialogBtnTone.primary,
          onPressed: _submit,
        ),
      ],
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          StudioField(
            label: '写作引擎',
            child: studioSegmented<WritingEngineMode>(
              values: const [WritingEngineMode.pi, WritingEngineMode.nai],
              selected: _engine,
              labelOf: (v) =>
                  v == WritingEngineMode.pi ? 'Pi 双代理写作' : 'NovelAI 官方续写',
              iconOf: (v) => Builder(
                builder: (ctx) => UiSvgIcon.asset(
                  v == WritingEngineMode.pi
                      ? 'assets/icons/pi-icon.svg'
                      : 'assets/icons/novelai-icon.svg',
                  size: 13,
                  colorFilter: ColorFilter.mode(
                    IconTheme.of(ctx).color ?? ctx.ui.ink,
                    BlendMode.srcIn,
                  ),
                  excludeFromSemantics: true,
                ),
              ),
              onChanged: (v) => setState(() => _engine = v),
            ),
          ),
          StudioField(
            label: isPi ? '项目 / 书名' : '续写书名',
            child: StudioTextField(
              controller: _nameCtrl,
              autofocus: true,
              hint: '例如：雾港夜行记',
              onSubmitted: (_) => _submit(),
            ),
          ),
          if (isPi) ...[
            StudioField(
              label: '目录结构模式',
              help: _kind == WritingProjectKind.singleBook
                  ? '自动生成 正文/、大纲.md、资料/索引.md、人设.md、note.md（全 UTF-8 LF）。'
                  : '按系列目录生成 正文/<世界>/、大纲/<世界>.md、资料/<世界>.md、世界图鉴/<世界>.md、note.md。',
              child: studioSegmented<WritingProjectKind>(
                values: const [
                  WritingProjectKind.singleBook,
                  WritingProjectKind.series,
                ],
                selected: _kind,
                labelOf: (v) =>
                    v == WritingProjectKind.singleBook ? '单书项目' : '系列多世界',
                onChanged: (v) => setState(() => _kind = v),
              ),
            ),
            if (_kind == WritingProjectKind.series)
              StudioField(
                label: '首个世界名称',
                trailing: '可选',
                child: StudioTextField(
                  controller: _worldCtrl,
                  hint: '例如：第一世界',
                  onSubmitted: (_) => _submit(),
                ),
              ),
          ] else
            Text(
              '使用 NovelAI 官方续写引擎（原生 ATTG / 记忆 / 作者注释 / 原生世界书 / 采样预设），创建后自动切至「NAI 续写」分栏。',
              style: UiText.sans(11.5, color: context.ui.faint, height: 1.5),
            ),
        ],
      ),
    );
  }
}

class _SingleTextInputDialog extends StatefulWidget {
  const _SingleTextInputDialog({
    required this.title,
    this.subtitle,
    required this.label,
    required this.hint,
    required this.allowEmpty,
  });

  final String title;
  final String? subtitle;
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
    return StudioDialogFrame(
      width: 396,
      title: widget.title,
      subtitle: widget.subtitle,
      showHeaderDivider: false,
      footerLeading: const Text('按 Enter 直接确认'),
      body: StudioField(
        label: widget.label,
        child: StudioTextField(
          controller: _ctrl,
          autofocus: true,
          hint: widget.hint,
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        StudioDialogBtn(
          label: '取消',
          onPressed: () => Navigator.pop(context),
        ),
        StudioDialogBtn(
          label: '创建',
          tone: StudioDialogBtnTone.primary,
          onPressed: _submit,
        ),
      ],
    );
  }
}

/// #11 成书导出完成弹窗（极简中性 Geist 风格 + 双成品文件卡 + 单文件定位高亮 + 复制路径 + 真打开导出目录）。
class _WritingExportSuccessDialog extends StatefulWidget {
  const _WritingExportSuccessDialog({
    required this.result,
    required this.exportDir,
    required this.epubBytes,
    required this.txtBytes,
    required this.onOpenDir,
    required this.onRevealFile,
  });

  final WritingExportResult result;
  final String exportDir;
  final int? epubBytes;
  final int? txtBytes;
  final VoidCallback onOpenDir;
  final ValueChanged<String> onRevealFile;

  @override
  State<_WritingExportSuccessDialog> createState() =>
      _WritingExportSuccessDialogState();
}

class _WritingExportSuccessDialogState
    extends State<_WritingExportSuccessDialog> {
  String? _copiedPath;
  Timer? _copiedTimer;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  void _copyPath(String filePath) {
    unawaited(Clipboard.setData(ClipboardData(text: filePath)));
    setState(() => _copiedPath = filePath);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copiedPath = null);
    });
  }

  static String _formatThousands(int n) {
    final s = '$n';
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  static String _formatFileSize(int? bytes) {
    if (bytes == null || bytes < 0) return '';
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '$bytes B';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final res = widget.result;
    final archAccent = WritingArchivistPalette.accent(c);
    final archSoft = WritingArchivistPalette.soft(c);
    final archBorder = WritingArchivistPalette.border(c);

    return Dialog(
      backgroundColor: c.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 468),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 顶部：精致书册标记 + 书名与格式化统计
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 14, 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: archSoft,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: archBorder),
                    ),
                    child: WritingArchivistIcon(size: 16, color: archAccent),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              '成书导出完成',
                              style: UiText.sans(
                                14.5,
                                weight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: c.control,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: c.border),
                              ),
                              child: Text(
                                res.world,
                                style: UiText.sans(
                                  10.5,
                                  weight: FontWeight.w500,
                                  color: c.muted,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${res.chapterCount} 章 · ${_formatThousands(res.totalWords)} 字 · 已生成 EPUB 3 与 UTF-8 TXT',
                          style: UiText.mono(11, color: c.faint),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close_rounded, size: 16, color: c.faint),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                  ),
                ],
              ),
            ),

            Divider(height: 1, color: c.border),

            // 中部：EPUB + TXT 两张成品文件卡
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  _ExportArtifactRow(
                    formatTag: 'EPUB 3',
                    filePath: res.epubPath,
                    sizeLabel: _formatFileSize(widget.epubBytes),
                    copied: _copiedPath == res.epubPath,
                    onReveal: () => widget.onRevealFile(res.epubPath),
                    onCopy: () => _copyPath(res.epubPath),
                  ),
                  _ExportArtifactRow(
                    formatTag: 'TXT',
                    filePath: res.txtPath,
                    sizeLabel: _formatFileSize(widget.txtBytes),
                    copied: _copiedPath == res.txtPath,
                    onReveal: () => widget.onRevealFile(res.txtPath),
                    onCopy: () => _copyPath(res.txtPath),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(
                        Icons.folder_outlined,
                        size: 12.5,
                        color: c.faint,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          widget.exportDir,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.mono(10.5, color: c.faint),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            Divider(height: 1, color: c.border),

            // 底栏：真正打开导出目录 + 极简高对比完成按钮
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    key: const Key('writing-export-open-dir-btn'),
                    onPressed: widget.onOpenDir,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: c.ink,
                      side: BorderSide(color: c.border),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    icon: Icon(
                      Icons.folder_open_rounded,
                      size: 14.5,
                      color: c.muted,
                    ),
                    label: Text(
                      '打开导出目录',
                      style: UiText.sans(12.5, color: c.ink),
                    ),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    style: FilledButton.styleFrom(
                      backgroundColor: c.ink,
                      foregroundColor: c.bg,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Text(
                      '完成',
                      style: UiText.sans(
                        12.5,
                        weight: FontWeight.w600,
                        color: c.bg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExportArtifactRow extends StatefulWidget {
  const _ExportArtifactRow({
    required this.formatTag,
    required this.filePath,
    required this.sizeLabel,
    required this.copied,
    required this.onReveal,
    required this.onCopy,
  });

  final String formatTag;
  final String filePath;
  final String sizeLabel;
  final bool copied;
  final VoidCallback onReveal;
  final VoidCallback onCopy;

  @override
  State<_ExportArtifactRow> createState() => _ExportArtifactRowState();
}

class _ExportArtifactRowState extends State<_ExportArtifactRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final fileName = p.basename(widget.filePath);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: _hover ? c.hover.withValues(alpha: 0.7) : c.card,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: _hover ? c.strong : c.border),
        ),
        child: Row(
          children: [
            Container(
              width: 52,
              padding: const EdgeInsets.symmetric(vertical: 3),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.control,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: c.border),
              ),
              child: Text(
                widget.formatTag,
                style: UiText.mono(
                  10,
                  weight: FontWeight.w600,
                  color: c.ink,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      12.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  if (widget.sizeLabel.isNotEmpty) ...[
                    const SizedBox(height: 1),
                    Text(
                      widget.sizeLabel,
                      style: UiText.mono(10.5, color: c.faint),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            Tooltip(
              message: '在资源管理器中定位并选中',
              child: IconButton(
                onPressed: widget.onReveal,
                icon: Icon(
                  Icons.open_in_new_rounded,
                  size: 15,
                  color: c.muted,
                ),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              ),
            ),
            Tooltip(
              message: widget.copied ? '已复制路径' : '复制文件路径',
              child: IconButton(
                onPressed: widget.onCopy,
                icon: Icon(
                  widget.copied ? Icons.check_rounded : Icons.copy_rounded,
                  size: 14.5,
                  color: widget.copied ? c.ok : c.muted,
                ),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
