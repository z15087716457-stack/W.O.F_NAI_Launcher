import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/utils/file_explorer_utils.dart';
import '../../core/utils/localization_extension.dart';
import 'story_artist_wiring.dart';
import 'rp_journal.dart';
import 'story_exchange_wiring.dart';
import '../../data/models/text_studio/text_studio_models.dart';
import '../../data/models/writing_studio/writing_studio_models.dart';
import '../../data/models/work_library.dart';
import '../../data/providers/auth_provider.dart';
import '../../data/services/text_studio_soundscape_engine.dart';
import '../../data/services/text_studio_storage_service.dart';
import '../providers/nai_agent/nai_agent_questions.dart';
import '../providers/nai_agent/nai_text_agent_provider.dart';
import '../providers/nai_agent/text_scene_forge_session_provider.dart';
import '../providers/text_studio/text_story_pi_bridge.dart';
import '../providers/text_studio/text_studio_provider.dart';
import '../providers/work_library_provider.dart';
import '../providers/writing_studio/writing_studio_provider.dart';
import '../ui/agent/agent_header.dart';
import '../ui/agent/agent_mark.dart';
import '../ui/creation_statistics/creation_view.dart';
import '../ui/kit/app_visibility_scope.dart';
import '../ui/kit/ui_colors.dart';
import '../ui/game_workshop/opening_editor.dart';
import '../ui/kit/ui_studio_dialog.dart';
import '../ui/kit/ui_text.dart';
import '../ui/text_studio/text_studio_contract.dart';
import '../ui/text_studio/text_studio_codex_assets_views.dart'
    show showSoundImport;
import '../ui/text_studio/text_studio_view.dart';
import '../ui/writing_studio/writing_studio_view.dart';
import '../widgets/navigation/integrated_title_bar.dart';
import '../widgets/navigation/window_chrome_layout.dart';
import 'creation_statistics_wiring.dart';
import 'game_workshop_wiring.dart';
import 'rp_workshop_wiring.dart';
import 'library_image.dart';
import 'lazy_bytes_image.dart';
import 'world_shelf_wiring.dart';
import 'nai_agent/text_agent_dock_host.dart';
import 'nai_agent/text_agent_wiring.dart';
import 'orbit_style_wiring.dart';
import 'studio_attachment_picker.dart';
import 'text_navigation.dart';
import 'text_studio/story_scene_web_viewport.dart';
import 'work_library_wiring.dart';
import 'writing_studio_wiring.dart';

// 文字工作台覆盖在保活的生图路由上。窗口按钮只占当前右上角的首行，避开底边线。
WindowChromePage textStudioWindow({
  required TextStudioSubPage page,
  required bool writingPi,
  required bool agentOpen,
  required Widget child,
}) {
  final height = switch (page) {
    TextStudioSubPage.statistics => CreationView.toolbarHeight,
    TextStudioSubPage.workshop ||
    TextStudioSubPage.novels ||
    TextStudioSubPage.games => WindowChromeScope.height,
    _ when agentOpen => AgentHeader.toolbarHeight,
    TextStudioSubPage.writing when writingPi => WritingStudioView.toolbarHeight,
    TextStudioSubPage.writing ||
    TextStudioSubPage.stories => TextStudioView.storyToolbarHeight,
    TextStudioSubPage.characters ||
    TextStudioSubPage.lorebook => WindowChromeScope.height,
  };
  return WindowChromePage(captionHeight: height, child: child);
}

/// 文本工作区接线层：负责连接 Riverpod 状态、文件选择导入导出与生图草稿互通。
class TextStudioWiring extends ConsumerStatefulWidget {
  const TextStudioWiring({
    super.key,
    required this.onOpenImageGeneration,
    this.rehearsal = false,
  });
  final bool rehearsal;

  final VoidCallback onOpenImageGeneration;

  @override
  ConsumerState<TextStudioWiring> createState() => _TextStudioWiringState();
}

class _TextStudioWiringState extends ConsumerState<TextStudioWiring>
    with WidgetsBindingObserver {
  final Set<String> _shownApprovalIds = {};
  ValueListenable<bool>? _visibility;
  TextStudioController? _proactiveController;
  TextSoundscapeController? _soundscapeController;
  bool _appResumed = true;
  bool _lastForegroundActive = false;
  bool? _lastSoundscapeSuspended;
  bool _lastInCodexVisible = false;
  int _lastMediaRevision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctrl = ref.read(textStudioControllerProvider.notifier);
      _proactiveController = ctrl;
      _soundscapeController = ref.read(
        textSoundscapeControllerProvider.notifier,
      );
      unawaited(ctrl.ensureLoaded());
      _syncProactiveForeground();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visibility = AppVisibilityScope.maybeOf(context);
    if (_visibility != visibility) {
      _visibility?.removeListener(_syncProactiveForeground);
      _visibility = visibility;
      visibility?.addListener(_syncProactiveForeground);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncProactiveForeground();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed != resumed) {
      _appResumed = resumed;
      _syncProactiveForeground();
      if (resumed && mounted) {
        final TextStudioController ctrl =
            _proactiveController ??
            ref.read(textStudioControllerProvider.notifier);
        _proactiveController = ctrl;
        unawaited(ctrl.reloadFromDisk());
      }
    }
  }

  void _syncProactiveForeground() {
    if (!mounted) return;
    final workspace = ref.read(studioWorkspaceModeProvider);
    final subPage = ref.read(textStudioSubPageProvider);
    final inStoriesVisible =
        workspace == StudioWorkspaceMode.text &&
        subPage == TextStudioSubPage.stories &&
        (_visibility?.value ?? true);
    final active = inStoriesVisible && _appResumed;
    if (active != _lastForegroundActive) {
      _lastForegroundActive = active;
      final TextStudioController ctrl =
          _proactiveController ??
          ref.read(textStudioControllerProvider.notifier);
      _proactiveController = ctrl;
      ctrl.setProactiveForegroundActive(active);
    }
    // 故事声场和资源库试听分开管理，离开其所在页面时分别停止。
    final inStoryAudioVisible =
        workspace == StudioWorkspaceMode.text &&
        subPage == TextStudioSubPage.stories &&
        (_visibility?.value ?? true);
    final inCodexVisible =
        workspace == StudioWorkspaceMode.text &&
        subPage == TextStudioSubPage.lorebook &&
        (_visibility?.value ?? true);
    final soundscapeSuspended = !inStoryAudioVisible;
    final leavingCodex = _lastInCodexVisible && !inCodexVisible;
    _lastInCodexVisible = inCodexVisible;
    if (soundscapeSuspended != _lastSoundscapeSuspended || leavingCodex) {
      final TextSoundscapeController sc =
          _soundscapeController ??
          ref.read(textSoundscapeControllerProvider.notifier);
      _soundscapeController = sc;
      if (soundscapeSuspended != _lastSoundscapeSuspended) {
        _lastSoundscapeSuspended = soundscapeSuspended;
        sc.setSuspended(soundscapeSuspended);
      }
      if (leavingCodex ||
          inStoryAudioVisible ||
          !(_visibility?.value ?? true)) {
        unawaited(sc.stopPreview());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _visibility?.removeListener(_syncProactiveForeground);
    _proactiveController?.setProactiveForegroundActive(false);
    if (!widget.rehearsal) {
      final mixer = _soundscapeController;
      scheduleMicrotask(() {
        mixer?.setSuspended(true);
        unawaited(mixer?.stopPreview());
      });
    }
    super.dispose();
  }

  Future<void> _showApprovalDialog(
    NaiAgentQuestions questions,
    AgentQuestionRequest request,
  ) async {
    if (!mounted || request.questions.isEmpty) return;
    final q = request.questions.first;
    final l = context.l10n;
    final chosen = await showStudioDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StudioDialogFrame(
        width: 448,
        title: switch (request.chatId) {
          'novel_archivist' => l.wsArchivist,
          'board_agent' => l.textStudio_sceneForgeBtn,
          _ => l.naiAgent_permissionTitle,
        },
        icon: Icons.verified_user_outlined,
        showCloseButton: false,
        body: SelectableText(
          q.text,
          style: UiText.sans(13, color: ctx.ui.ink, height: 1.55),
        ),
        actions: [
          for (var i = 0; i < q.options.length; i++)
            StudioDialogBtn(
              label: q.options[i],
              tone: i == q.options.length - 1
                  ? StudioDialogBtnTone.primary
                  : StudioDialogBtnTone.normal,
              onPressed: () => Navigator.pop(ctx, q.options[i]),
            ),
          if (q.options.isEmpty) ...[
            StudioDialogBtn(
              label: l.common_cancel,
              onPressed: () => Navigator.pop(ctx),
            ),
            StudioDialogBtn(
              label: l.common_confirm,
              tone: StudioDialogBtnTone.primary,
              onPressed: () => Navigator.pop(ctx, l.common_confirm),
            ),
          ],
        ],
      ),
    );
    _shownApprovalIds.remove(request.id);
    if (chosen == null) {
      questions.cancel(request.id);
    } else {
      questions.answer(request.id, {q.id: chosen});
    }
  }

  void _showSnack(String message) {
    if (mounted) showStudioNotice(context, message);
  }

  Future<void> _importLorebook({String? storyId, String? groupId}) async {
    final importLabel = context.l10n.textStudio_importLorebook;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['lorebook', 'json'],
    );
    final path = result?.files.single.path;
    if (path == null) return;
    try {
      final raw = await File(path).readAsString();
      final count = ref
          .read(textStudioControllerProvider.notifier)
          .importLorebookJson(raw, storyId: storyId, groupId: groupId);
      _showSnack('$importLabel: +$count');
    } catch (e) {
      _showSnack(e.toString());
    }
  }

  /// 一键导入 `.lorebook / .json` 并自动生成一本「轻量世界书」独立设定包（#12）。
  Future<void> _importLorebookAsNewPack() async {
    final l = context.l10n;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['lorebook', 'json'],
    );
    final path = result?.files.single.path;
    if (path == null) return;
    try {
      final raw = await File(path).readAsString();
      if (!mounted) return;
      final ctrl = ref.read(textStudioControllerProvider.notifier);
      final baseName = p.basenameWithoutExtension(path).trim();
      final imported = ctrl.importLorebookAsNewPack(
        raw,
        fallbackName: baseName.isEmpty ? l.gwWorldImport : baseName,
        description: '${l.gwAssetImported} · ${p.basename(path)}',
      );
      if (imported == null) {
        _showSnack(l.wiki_noResults);
        return;
      }
      _showSnack(
        '${l.gwAssetImported} · ${imported.group.name} · ${l.gwWorldEntry} +${imported.count}',
      );
    } catch (e) {
      _showSnack('${l.gwAssetImportError} · $e');
    }
  }

  Future<String?> _pickAudioFilePath() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['mp3', 'ogg', 'wav', 'flac', 'm4a'],
    );
    return result?.files.single.path;
  }

  Future<void> _replaceSound(Future<void> Function(String path) replace) async {
    final path = await _pickAudioFilePath();
    if (path == null || !mounted) return;
    final l = context.l10n;
    try {
      await replace(path);
      _showSnack(l.gwAudioChange);
    } catch (e) {
      _showSnack('${l.gwAssetSwapError} · $e');
    }
  }

  Future<void> _exportLorebook({
    String filePrefix = 'wof_lorebook',
    List<TextLorebookEntry>? entries,
  }) async {
    final exportLabel = context.l10n.textStudio_exportLorebook;
    final json = ref
        .read(textStudioControllerProvider.notifier)
        .exportLorebookJson(entries: entries);
    final safePrefix = filePrefix.trim().replaceAll(
      RegExp(r'[\/:*?"<>|]'),
      '_',
    );
    final savePath = await FilePicker.platform.saveFile(
      fileName: '${safePrefix.isEmpty ? 'wof_lorebook' : safePrefix}.lorebook',
      type: FileType.custom,
      allowedExtensions: const ['lorebook', 'json'],
    );
    if (savePath == null) return;
    await File(savePath).writeAsString(json, flush: true);
    _showSnack('$exportLabel: ${p.basename(savePath)}');
  }

  Future<void> _exportWorldInfo({
    String filePrefix = 'wof_world_info',
    List<TextLorebookEntry>? entries,
  }) async {
    final json = ref
        .read(textStudioControllerProvider.notifier)
        .exportWorldInfoJson(entries: entries, name: filePrefix);
    final safePrefix = filePrefix.trim().replaceAll(
      RegExp(r'[\/:*?"<>|]'),
      '_',
    );
    final savePath = await FilePicker.platform.saveFile(
      fileName: '${safePrefix.isEmpty ? 'wof_world_info' : safePrefix}.json',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (savePath == null) return;
    await File(savePath).writeAsString(json, flush: true);
    _showSnack('World Info: ${p.basename(savePath)}');
  }

  Future<TextScenarioTemplate?> _importSillyTavernCard() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'charx', 'json'],
    );
    final path = result?.files.single.path;
    if (path == null) return null;
    try {
      final bytes = await File(path).readAsBytes();
      final imported = await ref
          .read(textStudioControllerProvider.notifier)
          .importSillyTavernCardBytes(bytes, fileName: p.basename(path));
      final parts = <String>[
        '已导入剧本「${imported.scenario.title}」',
        if (imported.scenario.alternateOpenings.isNotEmpty)
          '${imported.scenario.allOpenings.length} 个开场白',
        if (imported.loreEntries.isNotEmpty)
          '${imported.loreEntries.length} 条世界书',
        if (imported.regexRules.isNotEmpty)
          '${imported.regexRules.length} 条清洗正则',
        if (imported.warnings.isNotEmpty) imported.warnings.first,
      ];
      _showSnack(parts.join(' · '));
      return imported.scenario;
    } catch (e) {
      _showSnack(e.toString());
      return null;
    }
  }

  Future<void> _importSillyTavernPreset() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    final path = result?.files.single.path;
    if (path == null) return;
    try {
      final raw = await File(path).readAsString();
      final imported = ref
          .read(textStudioControllerProvider.notifier)
          .importSillyTavernPresetJson(
            raw,
            fallbackName: p.basenameWithoutExtension(path),
          );
      final parts = <String>[
        '已导入预设「${imported.preset.name}」',
        '${imported.preset.params.promptModules.length} 模块',
        if (imported.downgradedDepthCount > 0)
          '${imported.downgradedDepthCount} 条深度插针已降级护缓存',
      ];
      _showSnack(parts.join(' · '));
    } catch (e) {
      _showSnack(e.toString());
    }
  }

  Future<void> _importCustomAudio() async {
    final path = await _pickAudioFilePath();
    if (path == null || !mounted) return;
    final l = context.l10n;
    try {
      final entry = await ref
          .read(textStudioControllerProvider.notifier)
          .importStoryCustomAudio(sourcePath: path);
      if (entry != null) {
        _showSnack('${l.gwAssetImported} · ${entry.name}');
      }
    } catch (e) {
      _showSnack(e.toString());
    }
  }

  Future<String?> _pickAndImportStageEntityImage({
    required String suggestedSlug,
    required bool layered,
  }) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'webp', 'jpg', 'jpeg'],
    );
    final path = result?.files.single.path;
    if (path == null) return null;
    try {
      return await ref
          .read(textStudioControllerProvider.notifier)
          .importStageEntityImage(
            sourcePath: path,
            suggestedSlug: suggestedSlug,
            layered: layered,
          );
    } catch (e) {
      _showSnack(e.toString());
      return null;
    }
  }

  Future<TextStageBackdropAsset?> _pickAndImportScopedBackdrop({
    String? storyId,
    String? groupId,
    bool isGeneral = false,
    String? overrideId,
    String? name,
    String? note,
  }) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'webp', 'jpg', 'jpeg'],
    );
    final path = result?.files.single.path;
    if (path == null || !mounted) return null;
    final l = context.l10n;
    try {
      final ctrl = ref.read(textStudioControllerProvider.notifier);
      final TextStageBackdropAsset? asset;
      if (isGeneral) {
        asset = await ctrl.importGeneralBackdrop(
          sourcePath: path,
          name: name,
          note: note ?? '',
        );
      } else if (groupId != null && groupId.isNotEmpty) {
        asset = await ctrl.importWorldBackdrop(
          groupId,
          sourcePath: path,
          name: name,
          note: note ?? '',
        );
      } else {
        asset = await ctrl.importStageBackdrop(
          sourcePath: path,
          storyId: storyId,
          overrideId: overrideId,
          name: name,
          note: note ?? '',
        );
      }
      if (asset != null) {
        _showSnack('${l.gwAssetImported} · ${asset.name}');
      }
      return asset;
    } catch (e) {
      _showSnack(e.toString());
      return null;
    }
  }

  Future<void> _pickAndImportScopedAudio({
    String? groupId,
    required bool base,
  }) async {
    final path = await _pickAudioFilePath();
    if (path == null || !mounted) return;
    final descriptor = await showSoundImport(
      context,
      filename: p.basenameWithoutExtension(path),
      initialKind: base ? 'sfx' : 'bgm',
    );
    if (descriptor == null || !mounted) return;
    final ctrl = ref.read(textStudioControllerProvider.notifier);
    final (:name, :kind, :note) = descriptor;
    final l = context.l10n;
    try {
      final entry = groupId != null
          ? await ctrl.importWorldAudio(
              groupId,
              sourcePath: path,
              name: name,
              kindHint: kind,
              note: note,
            )
          : await (base
                ? ctrl.importGeneralBaseAudio
                : ctrl.importGeneralAudio)(
              sourcePath: path,
              name: name,
              kindHint: kind,
              note: note,
            );
      _showSnack(
        entry == null
            ? l.gwSoundFailed
            : '${l.gwAssetImported} · ${entry.name}',
      );
    } on FileSystemException {
      _showSnack(l.gwSoundFailed);
    }
  }

  ImageProvider? _resolveVisualStageImage(
    String? storageRootPath,
    String storyId,
    String fileName,
  ) {
    final trimmed = fileName.trim();
    if (trimmed.isEmpty) return null;
    final parsedPersona = TextPersona.parseAssetRef(trimmed);
    if (parsedPersona != null) {
      if (storageRootPath == null || storageRootPath.isEmpty) return null;
      final safePid = TextStudioStorageService.sanitizeId(
        parsedPersona.personaId,
      );
      final fullPath = p.join(
        storageRootPath,
        'personas',
        safePid,
        p.basename(parsedPersona.fileName),
      );
      return LazyBytesImage.file(File(fullPath));
    }
    final parsedWorld = TextWorldAssetRef.parseWorldRef(trimmed);
    if (parsedWorld != null) {
      if (storageRootPath == null || storageRootPath.isEmpty) return null;
      final safeGid = TextStudioStorageService.sanitizeId(parsedWorld.groupId);
      final fullPath = p.join(
        storageRootPath,
        'worlds',
        safeGid,
        'stage_assets',
        p.basename(parsedWorld.fileName),
      );
      return LazyBytesImage.file(File(fullPath));
    }
    final parsedGeneral = TextWorldAssetRef.parseGeneralRef(trimmed);
    if (parsedGeneral != null) {
      if (storageRootPath == null || storageRootPath.isEmpty) return null;
      final fullPath = p.join(
        storageRootPath,
        'general',
        'stage_assets',
        p.basename(parsedGeneral),
      );
      return LazyBytesImage.file(File(fullPath));
    }
    if (p.isAbsolute(trimmed)) {
      return LazyBytesImage.file(File(trimmed));
    }
    if (storageRootPath == null || storageRootPath.isEmpty) {
      return null;
    }
    final safeStoryId = TextStudioStorageService.sanitizeId(storyId);
    final fullPath = p.join(
      storageRootPath,
      'stories',
      safeStoryId,
      'stage_assets',
      p.basename(trimmed),
    );
    return LazyBytesImage.file(File(fullPath));
  }

  String? _pendingCodexPersonaJumpId;
  String? _pendingCodexSectionJump;
  String? _editingOpening;

  Future<String?> _pickAndImportPersonaAvatar(String personaId) async {
    final path = await pickArtworkPath(context, context.l10n.rolePicture);
    if (!mounted || path == null) return null;
    try {
      return await ref
          .read(textStudioControllerProvider.notifier)
          .importPersonaAvatar(personaId: personaId, sourcePath: path);
    } catch (e) {
      _showSnack(e.toString());
      return null;
    }
  }

  Future<String?> _pickAndImportPersonaStageImage(
    String personaId, {
    required String suggestedSlug,
    required bool layered,
  }) async {
    final path = await pickArtworkPath(
      context,
      context.l10n.roleArt,
      aspectRatio: .75,
      contain: true,
    );
    if (!mounted || path == null) return null;
    try {
      return await ref
          .read(textStudioControllerProvider.notifier)
          .importPersonaStageImage(
            personaId: personaId,
            sourcePath: path,
            suggestedSlug: suggestedSlug,
            layered: layered,
          );
    } catch (e) {
      _showSnack(e.toString());
      return null;
    }
  }

  Future<TextPersona?> _importPersonaBundle() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['charpack', 'json'],
    );
    final path = result?.files.single.path;
    if (path == null) return null;
    try {
      final raw = await File(path).readAsString();
      final imported = await ref
          .read(textStudioControllerProvider.notifier)
          .importPersonaBundleJson(raw);
      if (imported != null) {
        _showSnack('已导入角色包「${imported.name}」');
      } else {
        _showSnack('未能解析角色包文件');
      }
      return imported;
    } catch (e) {
      _showSnack(e.toString());
      return null;
    }
  }

  Future<void> _exportPersonaBundle(String personaId) async {
    final ctrl = ref.read(textStudioControllerProvider.notifier);
    final target = ref
        .read(textStudioControllerProvider)
        .personas
        .where((p) => p.id == personaId)
        .firstOrNull;
    if (target == null) return;
    final json = await ctrl.exportPersonaBundleJson(personaId);
    if (json == null) return;
    final safeName = target.name.trim().replaceAll(RegExp(r'[\/:*?"<>|]'), '_');
    final savePath = await FilePicker.platform.saveFile(
      fileName: '${safeName.isEmpty ? 'character' : safeName}.charpack',
      type: FileType.custom,
      allowedExtensions: const ['charpack', 'json'],
    );
    if (savePath == null) return;
    await File(savePath).writeAsString(json, flush: true);
    _showSnack('已导出角色包：${p.basename(savePath)}');
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(textStudioControllerProvider);
    final controller = ref.read(textStudioControllerProvider.notifier);
    final soundscapeState = ref.watch(textSoundscapeControllerProvider);
    final soundscapeCtrl = ref.read(textSoundscapeControllerProvider.notifier);
    _proactiveController = controller;
    _soundscapeController = soundscapeCtrl;
    if (state.mediaRevision != _lastMediaRevision) {
      _lastMediaRevision = state.mediaRevision;
      for (final imgPath in state.lastEvictedImagePaths) {
        unawaited(LazyBytesImage.file(File(imgPath)).evict());
      }
    }
    final workspaceMode = ref.watch(studioWorkspaceModeProvider);
    final subPage = widget.rehearsal
        ? TextStudioSubPage.stories
        : ref.watch(textStudioSubPageProvider);
    ref.listen(textStudioSubPageProvider, (previous, next) {
      if (previous == TextStudioSubPage.workshop && next != previous) {
        ref.read(gameProjectIdProvider.notifier).state = null;
      }
      if (next == TextStudioSubPage.stories &&
          !widget.rehearsal &&
          previous == TextStudioSubPage.workshop) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) controller.restoreStoryAudio();
        });
      }
      if (next != TextStudioSubPage.workshop) _editingOpening = null;
    });
    final inStoriesVisible =
        workspaceMode == StudioWorkspaceMode.text &&
        subPage == TextStudioSubPage.stories &&
        (_visibility?.value ?? true);
    final foregroundActive = inStoriesVisible && _appResumed;
    if (foregroundActive != _lastForegroundActive) {
      _lastForegroundActive = foregroundActive;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) controller.setProactiveForegroundActive(foregroundActive);
      });
    }
    final inStoryAudioVisible =
        workspaceMode == StudioWorkspaceMode.text &&
        subPage == TextStudioSubPage.stories &&
        (_visibility?.value ?? true);
    final inCodexVisible =
        workspaceMode == StudioWorkspaceMode.text &&
        subPage == TextStudioSubPage.lorebook &&
        (_visibility?.value ?? true);
    final soundscapeSuspended = !inStoryAudioVisible;
    final leavingCodex = _lastInCodexVisible && !inCodexVisible;
    _lastInCodexVisible = inCodexVisible;
    if (soundscapeSuspended != _lastSoundscapeSuspended || leavingCodex) {
      final changedSuspend = soundscapeSuspended != _lastSoundscapeSuspended;
      _lastSoundscapeSuspended = soundscapeSuspended;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (changedSuspend) {
          soundscapeCtrl.setSuspended(soundscapeSuspended);
        }
        if (leavingCodex ||
            inStoryAudioVisible ||
            !(_visibility?.value ?? true)) {
          unawaited(soundscapeCtrl.stopPreview());
        }
      });
    }
    final models = ref.watch(textStudioAvailableModelsProvider);
    final auth = ref.watch(authNotifierProvider);
    final writingEngineMode = ref.watch(
      writingStudioControllerProvider.select((s) => s.engineMode),
    );
    if (subPage == TextStudioSubPage.writing) {
      final writing = ref.read(writingStudioControllerProvider);
      if (!writing.loaded && !writing.loading && writing.lastNotice == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            unawaited(
              ref.read(writingStudioControllerProvider.notifier).ensureLoaded(),
            );
          }
        });
      }
    }
    final isWritingPi =
        subPage == TextStudioSubPage.writing &&
        writingEngineMode == WritingEngineMode.pi;
    final storage = ref.watch(textStudioStorageServiceProvider);
    final messages = context.l10n;
    Future<void> backupUnreadable() async {
      try {
        final folder = await storage.backupUnreadableFiles();
        await FileExplorerUtils.openDirectory(folder.path);
      } on FileSystemException catch (e) {
        if (mounted) {
          _showSnack('${messages.writing_saveFailed} ${e.path ?? ''}');
        }
      }
    }

    if (!state.loaded &&
        !isWritingPi &&
        subPage != TextStudioSubPage.novels &&
        subPage != TextStudioSubPage.workshop) {
      final error = state.errorMessage;
      final loading = Center(
        child: error == null
            ? const CircularProgressIndicator(strokeWidth: 2)
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(error, textAlign: TextAlign.center),
                  if (storage.unreadableFiles.isNotEmpty)
                    TextButton(
                      onPressed: backupUnreadable,
                      child: Text(context.l10n.textStudio_backupUnreadable),
                    ),
                  TextButton(
                    onPressed: controller.ensureLoaded,
                    child: Text(context.l10n.common_retry),
                  ),
                ],
              ),
      );
      return WindowChromePage(
        captionHeight: WindowChromeScope.height,
        child: loading,
      );
    }
    final isWritingNai =
        subPage == TextStudioSubPage.writing &&
        writingEngineMode == WritingEngineMode.nai;
    final workbenchScope = isWritingNai
        ? TextStudioWorkbenchScope.officialNaiStoryOnly
        : (subPage == TextStudioSubPage.stories
              ? TextStudioWorkbenchScope.adventureOnly
              : TextStudioWorkbenchScope.all);
    final scopedStories = switch (workbenchScope) {
      TextStudioWorkbenchScope.officialNaiStoryOnly =>
        state.stories
            .where(
              (s) =>
                  s.engine == TextStoryEngine.officialNai &&
                  s.mode == TextStoryMode.story,
            )
            .toList(),
      TextStudioWorkbenchScope.adventureOnly =>
        state.stories
            .where(
              (s) =>
                  !(s.engine == TextStoryEngine.officialNai &&
                      s.mode == TextStoryMode.story),
            )
            .toList(),
      TextStudioWorkbenchScope.all => state.stories,
    };
    final rawActiveStory = state.activeStory;
    final activeInScope =
        rawActiveStory != null &&
        scopedStories.any((s) => s.id == rawActiveStory.id);
    final activeStory = activeInScope
        ? rawActiveStory
        : (scopedStories.isNotEmpty ? scopedStories.first : null);
    if (!activeInScope &&
        activeStory != null &&
        (isWritingNai || subPage == TextStudioSubPage.stories)) {
      final targetStoryId = activeStory.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final curId = ref.read(textStudioControllerProvider).activeStoryId;
        if (curId != targetStoryId) {
          controller.selectStory(targetStoryId);
        }
      });
    }
    final activeModel = activeStory != null
        ? controller.resolveModelOption(activeStory)
        : models.first;
    final activePersona = state.activePersona;
    final contextAssembly =
        activeStory != null && !activeStory.isThirdPartyEngine
        ? TextContextAssembly.assemble(
            story: activeStory,
            availableLorebooks: state.lorebooks,
            contextBudget: activeModel.contextLimit,
            persona: activePersona,
          )
        : null;
    final thirdPartyContextStats =
        activeStory != null && activeStory.isThirdPartyEngine
        ? ThirdPartyContextStats.compute(
            story: activeStory,
            availableLorebooks: state.lorebooks,
            contextWindow: state.piContextWindow ?? activeModel.contextLimit,
            persona: activePersona,
            mountedCast: state.activeMountedCast,
          )
        : null;

    final textAgentWindow = ref.watch(textAgentWindowControllerProvider);
    final persistedAgentOpen = ref.watch(textAgentDockExpandedProvider);
    final agentOpen =
        textAgentWindow.presentationExpanded ?? persistedAgentOpen;
    final forgeTarget = ref.watch(textSceneForgeTargetProvider);
    final boardAgentOpen =
        agentOpen &&
        forgeTarget != null &&
        activeStory != null &&
        forgeTarget.storyId == activeStory.id;
    final agentBadge = ref.exists(textAgentControllerProvider)
        ? ref.watch(textAgentToggleBadgeProvider)
        : AgentToggleBadge.none;

    void showQuestions(NaiAgentQuestions questions, String chatId) {
      for (final request in questions.forChat(chatId)) {
        if (!_shownApprovalIds.add(request.id)) continue;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !request.completion.isCompleted) {
            unawaited(_showApprovalDialog(questions, request));
          }
        });
      }
    }

    showQuestions(ref.watch(writerQuestionsProvider), 'writer');
    final subagentApprovals = ref.watch(subagentApprovalsProvider);
    showQuestions(subagentApprovals, 'novel_archivist');
    showQuestions(subagentApprovals, 'board_agent');
    if (activeStory != null) {
      showQuestions(
        ref.watch(textStoryApprovalQuestionsProvider),
        activeStory.id,
      );
    }

    Widget window(Widget child) => textStudioWindow(
      page: subPage,
      writingPi: isWritingPi,
      agentOpen: agentOpen,
      child: child,
    );
    if (subPage == TextStudioSubPage.novels ||
        subPage == TextStudioSubPage.games) {
      return WorkLibraryWiring(
        books: subPage == TextStudioSubPage.novels,
        openGeneration: widget.onOpenImageGeneration,
      );
    }
    if (subPage == TextStudioSubPage.workshop) {
      final id = _editingOpening;
      final workshop = GameWorkshopWiring(
        editingOpening: id != null,
        openGeneration: widget.onOpenImageGeneration,
        openBook: (key) => _pendingCodexSectionJump = key,
        openTemplates: !state.loaded
            ? null
            : () => setState(() {
                _editingOpening = state.customScenarios.firstOrNull?.id ?? '';
              }),
      );
      return window(
        RpWorkshopWiring(
          openGeneration: widget.onOpenImageGeneration,
          legacy: Stack(
          fit: StackFit.expand,
          children: [
            Offstage(offstage: id != null, child: workshop),
            if (id != null)
              WorkshopOpeningEditor(
                templates: state.customScenarios,
                initialId: id,
                stories: state.stories,
                save: controller.saveOpening,
                restore: controller.restoreDefaultScenarios,
                remove: controller.deleteCustomScenario,
                close: () => setState(() => _editingOpening = null),
                play: (tpl, engine) {
                  final created = controller.createFromScenario(
                    tpl,
                    engine: engine,
                  );
                  openStoryWorkbench(ref, created.engine, created.mode);
                },
              ),
          ],
        ),
        ),
      );
    }
    if (subPage == TextStudioSubPage.statistics) {
      return window(CreationStatisticsWiring(stories: state.stories));
    }
    void toggleAgent() {
      if (agentOpen) {
        ref.read(textSceneForgeTargetProvider.notifier).state = null;
      }
      unawaited(ref.read(textAgentWindowControllerProvider).toggle());
    }

    final body = isWritingPi
          ? const WritingStudioWiring()
          : TextStudioView(
              sceneViewportBuilder:
                  (
                    ctx, {
                    required card,
                    required generating,
                    required paused,
                    required hiddenForModal,
                    required onSetState,
                    required onSendAction,
                    required onFillInput,
                  }) => StorySceneWebViewport(
                    key: ValueKey('story-scene-viewport-${activeStory?.id}-${card.id}'),
                    card: card,
                    generating: generating,
                    paused: paused,
                    hiddenForModal: hiddenForModal,
                    onSetState: (patch){
                      if (mounted && controller.currentJournalStory?.id == activeStory?.id) {
                        onSetState(patch);
                      }
                    },
                    onSendAction:(text,mode){
                      if (mounted && controller.currentJournalStory?.id == activeStory?.id) {
                        onSendAction(text, mode);
                      }
                    },
                    onFillInput:(text,mode){
                      if (mounted && controller.currentJournalStory?.id == activeStory?.id) {
                        onFillInput(text, mode);
                      }
                    },
                  ),
              data: TextStudioViewData(
                subPage: textNavigationTarget(subPage),
                workbenchScope: workbenchScope,
                stories: scopedStories,
                folders: state.folders,
                codexFolders: state.codexFolders,
                activeStory: activeStory,
                lorebooks: state.lorebooks,
                lorebookGroups: state.lorebookGroups,
                generalAssets: state.generalAssets,
                personas: state.personas,
                activePersona: activeStory?.isThirdPartyEngine == true
                    ? activePersona
                    : null,
                initialCodexPersonaId: _pendingCodexPersonaJumpId,
                initialCodexSection: _pendingCodexSectionJump,
                regexRules: state.regexRules,
                directorMacros: state.directorMacros,
                availableModels: models,
                activeModel: activeModel,
                contextAssembly: contextAssembly,
                thirdPartyContextStats: thirdPartyContextStats,
                readingPrefs: state.readingPrefs,
                composerMode: state.composerMode,
                scenarios: state.customScenarios,
                customPresets: state.customPresets,
                loading: state.loading,
                generating: state.generating,
                retryProgress: state.retryProgress,
                compacting: state.compacting,
                refreshingSuggestions: state.refreshingSuggestions,
                tokensPerSecond: state.tokensPerSecond,
                thinkingText: state.thinkingText,
                thinkingCompleted: state.thinkingCompleted,
                activeToolSteps: state.activeToolSteps,
                stagedDeckActions: state.activeStagedDeckActions,
                pendingDeckDiscards: state.activePendingDeckDiscards,
                lastStagePulse: activeStory?.isThirdPartyEngine == true
                    ? state.lastStagePulse
                    : null,
                piContextTokens: state.piContextTokens,
                piContextWindow: state.piContextWindow,
                generationError: state.generationError,
                errorMessage: state.errorMessage,
                saveStatus: storage.saveStatus,
                isNaiAuthenticated: auth.isAuthenticated,
                agentOpen: agentOpen,
                boardAgentOpen: boardAgentOpen,
                agentBadge: agentBadge,
                soundscape: soundscapeState,
                visualStageLive: activeStory?.isThirdPartyEngine == true
                    ? state.visualStageLive
                    : TextStageVisualSnapshot.empty,
                visualStageRewinding:
                    activeStory?.isThirdPartyEngine == true &&
                    state.visualStageRewinding,
                mediaRevision: state.mediaRevision,
                visualImageResolver: state.storageRootPath == null
                    ? null
                    : (storyId, fileName) => _resolveVisualStageImage(
                        state.storageRootPath,
                        storyId,
                        fileName,
                      ),
              ),
              actions: TextStudioActions(
                shelf: subPage == TextStudioSubPage.lorebook
                    ? worldShelf(context, ref)
                    : null,
              onToggleAgent: widget.rehearsal ? null : toggleAgent,
                onSelectStory: controller.selectStory,
                onCreateStory:
                  ({required mode, required title, required opening, engine}) {
                      if (mode == TextStoryMode.adventure &&
                          engine == TextStoryEngine.thirdParty &&
                          opening.isEmpty) {
                        controller.startStandardRp(title);
                      } else {
                        controller.createStory(
                          mode: mode,
                          title: title,
                          opening: opening,
                          engine: engine,
                        );
                      }
                      openStoryWorkbench(
                        ref,
                        engine ?? TextStoryEngine.officialNai,
                        mode,
                      );
                    },
                onCreateFromScenario: (tpl, {engine}) {
                  final created = controller.createFromScenario(
                    tpl,
                    engine: engine,
                  );
                  openStoryWorkbench(ref, created.engine, created.mode);
                },
                onDeleteStory: (id) async {
                  if (!await controller.deleteStory(id) && mounted) {
                    _showSnack(messages.textStudio_writeFailed);
                  }
                },
                onRenameStory: controller.renameActiveStory,
                onUpdateSubtitle: controller.updateActiveStorySubtitle,
                onToggleStoryMode: controller.toggleActiveStoryMode,
                onSelectModel: controller.selectModelForActiveStory,
                onUpdateMemory: controller.updateMemory,
                onUpdateAuthorsNote: controller.updateAuthorsNote,
                onUpdateGenreTags: ({genre, tags}) =>
                    controller.updateGenreAndTags(genre: genre, tags: tags),
                onUpdateAdventureNotes: controller.updateAdventureNotes,
                onUpdateParams: controller.updateParams,
                onUpdateReadingPrefs: controller.updateReadingPrefs,
                onSetComposerMode: controller.setComposerMode,
                onCycleComposerMode: controller.cycleComposerMode,
                onSubmitGenerate: (input) =>
                    unawaited(controller.submitAndGenerate(rawInput: input)),
                onStopGeneration: controller.stopGeneration,
                onRetryNow: (id) => unawaited(controller.retryGenerationNow(id)),
                onRetryLast: () => unawaited(controller.retryLastBlock()),
                onUndoLast: controller.undoLastBlock,
                onRewindToBlock: controller.rewindToBlock,
                onCycleBranch: controller.cycleBlockBranch,
                onEditBlock: controller.editBlock,
                onEditAndResendBlock: (id, text) =>
                    unawaited(controller.editAndResendUserBlock(id, text)),
              onAttachImageToBlock: (id) =>
                  openStoryArt(context, ref, id, widget.onOpenImageGeneration),
                onToggleIllusCollapsed: controller.toggleIllustrationCollapsed,
                onRemoveIllus: controller.removeIllustration,
              onSendBlockToImageStudio: (id) =>
                  openStoryArt(context, ref, id, widget.onOpenImageGeneration),
                onAddLorebook:
                    ({
                      required name,
                      required keys,
                      required content,
                      storyId,
                      groupId,
                    }) => controller.addLorebook(
                      name: name,
                      keys: keys,
                      content: content,
                      storyId: storyId,
                      groupId: groupId,
                    ),
                onUpdateLorebook: controller.updateLorebook,
                onToggleLorebook: controller.toggleLorebook,
                onDeleteLorebook: controller.deleteLorebook,
                onImportStory: () =>
                    unawaited(importStoryFile(ref, adventure: !isWritingNai)),
                onExportStory: () => unawaited(exportStoryFile(ref)),
                onImportLorebook: () =>
                    unawaited(_importLorebook(storyId: activeStory?.id)),
                onExportLorebook: () => unawaited(_exportLorebook()),
                onCreateLorebookGroup: ({required name, description = ''}) =>
                    controller.addLorebookGroup(
                      name: name,
                      description: description,
                    ),
                onCreateCodexPack:
                    ({
                      required name,
                      description = '',
                      kind = TextCodexPackKind.project,
                      folderId,
                    }) => controller.addLorebookGroup(
                      name: name,
                      description: description,
                      kind: kind,
                      folderId: folderId,
                    ),
                onUpgradeCodexPackToProject: (gid) {
                  controller.upgradeLorebookGroupToProject(gid);
                  _showSnack(context.l10n.gwShelfExpanded);
                },
                onSetWorldGroupDefaultBackdrop:
                    controller.setWorldGroupDefaultBackdrop,
                onImportLorebookAsNewPack: () =>
                    unawaited(_importLorebookAsNewPack()),
              onCreateCodexFolder: (name) => controller.createCodexFolder(name),
                onUpdateCodexFolder: (id, {name, collapsed}) => controller
                    .updateCodexFolder(id, name: name, collapsed: collapsed),
                onDeleteCodexFolder: (id) {
                  controller.deleteCodexFolder(id);
                  _showSnack('已删除文件夹，内部设定包已回到顶层');
                },
                onMoveCodexPackToFolder: controller.moveLorebookGroupToFolder,
                onReorderCodexPacks:
                    (
                      ids, {
                      movedGroupId,
                      targetFolderId,
                      updateMovedFolder = false,
                    }) => controller.reorderLorebookGroups(
                      ids,
                      movedGroupId: movedGroupId,
                      targetFolderId: targetFolderId,
                      updateMovedFolder: updateMovedFolder,
                    ),
                onReorderCodexFolders: controller.reorderCodexFolders,
                onToggleStoryGroupExclusion:
                    (
                      storyId,
                      groupId, {
                      backdropId,
                      audioId,
                      personaId,
                      lorebookId,
                    }) => controller.toggleStoryGroupExclusion(
                      storyId,
                      groupId,
                      backdropId: backdropId,
                      audioId: audioId,
                      personaId: personaId,
                      lorebookId: lorebookId,
                    ),
              onResetStoryGroupExclusions: controller.resetStoryGroupExclusions,
                onUpdateLorebookGroup: controller.updateLorebookGroup,
                onDeleteLorebookGroup: controller.deleteLorebookGroup,
                onToggleStoryLoreGroup: controller.toggleStoryAttachedLoreGroup,
                onMoveLorebook: (id, {storyId, groupId}) => controller
                    .moveLorebook(id, storyId: storyId, groupId: groupId),
              onBatchMoveLorebooks: (ids, {storyId, groupId}) => controller
                  .batchMoveLorebooks(ids, storyId: storyId, groupId: groupId),
                onImportLorebookScoped: ({storyId, groupId}) => unawaited(
                  _importLorebook(storyId: storyId, groupId: groupId),
                ),
                onExportLorebookScoped:
                    ({required filePrefix, required entries}) => unawaited(
                      _exportLorebook(filePrefix: filePrefix, entries: entries),
                    ),
                onOpenWorkbenchForStory: (storyId) {
                  controller.selectStory(storyId);
                  ref.read(textStudioSubPageProvider.notifier).state =
                      TextStudioSubPage.stories;
                },
              onUpdateStoryMemoryById: (storyId, memory) => controller
                  .updateStoryById(storyId, (s) => s.copyWith(memory: memory)),
                onUpdateStoryAuthorsNoteById: (storyId, note) =>
                    controller.updateStoryById(
                      storyId,
                      (s) => s.copyWith(authorsNote: note),
                    ),
                onDismissError: controller.clearError,
                onDismissGenerationError: controller.clearGenerationError,
              onRefreshSuggestions: () =>
                  unawaited(controller.refreshSuggestions(avoidCurrent: true)),
                onRefreshSuggestionsForMode: (mode) => unawaited(
                  controller.refreshSuggestions(
                    avoidCurrent: true,
                    targetMode: mode,
                  ),
                ),
                onCreateFolder: ({required name, iconName}) =>
                    controller.createFolder(name: name, iconName: iconName),
                onUpdateFolder:
                    (
                      folderId, {
                      name,
                      iconName,
                      clearIconName = false,
                      collapsed,
                    }) => controller.updateFolder(
                      folderId,
                      name: name,
                      iconName: iconName,
                      clearIconName: clearIconName,
                      collapsed: collapsed,
                    ),
                onDeleteFolder: controller.deleteFolder,
                onMoveStoryToFolder: controller.moveStoryToFolder,
                onApplyPresetForEngine: (engine, params) =>
                    controller.applyPresetForActiveStory(engine, params),
                onSaveCustomPreset:
                    ({
                      id,
                      required name,
                      required description,
                      required params,
                      engine = TextStoryEngine.officialNai,
                    }) {
                      final saved = controller.saveCustomPreset(
                        id: id,
                        name: name,
                        description: description,
                        params: params,
                        engine: engine,
                      );
                      if (id == null) {
                        controller.applyPresetForActiveStory(
                          engine,
                          saved.params,
                        );
                      }
                    },
                onDeleteCustomPreset: controller.deleteCustomPreset,
                onSaveOpening: controller.saveOpening,
                onUpsertBoardCard: (card) => controller.upsertBoardCard(card),
                onRemoveBoardCard: (id) => controller.removeBoardCard(id),
                onReorderBoardCards: (ids) => controller.reorderBoardCards(ids),
                onToggleBoardCardCollapsed: controller.toggleBoardCardCollapsed,
                onToggleBoardCardPinned: controller.toggleBoardCardPinned,
                onToggleBoardListItemChecked:
                    controller.toggleBoardListItemChecked,
                onPatchBoardCardState: (cardId, patch) =>
                    controller.patchBoardCardState(cardId, patch),
                onRollbackBoardScene: (cardId) =>
                    controller.rollbackBoardSceneHtml(cardId),
              onSendSceneAction: (text, mode) =>
                  unawaited(controller.submitActionFromScene(text, mode: mode)),
              onOpenSceneForge: widget.rehearsal
                  ? null
                  : (card) {
                  final currentStory = ref
                      .read(textStudioControllerProvider)
                      .activeStory;
                  if (currentStory == null) return;
                  final nextTarget = TextSceneForgeTarget(
                    storyId: currentStory.id,
                    storyTitle: currentStory.title,
                    cardId: card.id,
                    cardTitle: card.title,
                  );
                      final currentTarget = ref.read(
                        textSceneForgeTargetProvider,
                      );
                  final bool persistedOpen = ref.read(
                    textAgentDockExpandedProvider,
                  );
                  final bool isOpen =
                      ref
                          .read(textAgentWindowControllerProvider)
                          .presentationExpanded ??
                      persistedOpen;
                  if (isOpen && currentTarget == nextTarget) {
                    ref.read(textSceneForgeTargetProvider.notifier).state =
                        null;
                    unawaited(
                      ref.read(textAgentWindowControllerProvider).close(),
                    );
                    return;
                  }
                  ref.read(textSceneForgeTargetProvider.notifier).state =
                      nextTarget;
                  if (!isOpen) {
                    unawaited(
                      ref.read(textAgentWindowControllerProvider).open(),
                    );
                  }
                },
              onOpenBoardAgent: widget.rehearsal
                  ? null
                  : ({focusCard}) {
                  final currentStory = ref
                      .read(textStudioControllerProvider)
                      .activeStory;
                  if (currentStory == null) return;
                  final nextTarget = TextSceneForgeTarget(
                    storyId: currentStory.id,
                    storyTitle: currentStory.title,
                    cardId: focusCard?.id,
                    cardTitle: focusCard?.title,
                  );
                      final currentTarget = ref.read(
                        textSceneForgeTargetProvider,
                      );
                  final bool persistedOpen = ref.read(
                    textAgentDockExpandedProvider,
                  );
                  final bool isOpen =
                      ref
                          .read(textAgentWindowControllerProvider)
                          .presentationExpanded ??
                      persistedOpen;
                  if (isOpen && currentTarget == nextTarget) {
                    ref.read(textSceneForgeTargetProvider.notifier).state =
                        null;
                    unawaited(
                      ref.read(textAgentWindowControllerProvider).close(),
                    );
                    return;
                  }
                  ref.read(textSceneForgeTargetProvider.notifier).state =
                      nextTarget;
                  if (!isOpen) {
                    unawaited(
                      ref.read(textAgentWindowControllerProvider).open(),
                    );
                  }
                },
                onCompactNow: () => unawaited(controller.compactActiveStory()),
                onUpdateCompactionSummary: (id, summary) =>
                    unawaited(controller.updateCompactionSummary(id, summary)),
                onUndoCompaction: (id) =>
                    unawaited(controller.undoCompaction(id)),
                onCreateStoryDetailed:
                    ({
                      required mode,
                      required title,
                      required opening,
                      engine,
                      personaId,
                      folderId,
                    }) {
                      controller.createStory(
                        mode: mode,
                        title: title,
                        opening: opening,
                        engine: engine,
                        personaId: personaId,
                        folderId: folderId,
                        bindDefaultPersona: personaId == null,
                      );
                      openStoryWorkbench(
                        ref,
                        engine ?? TextStoryEngine.officialNai,
                        mode,
                      );
                    },
                onStartScenario: (tpl, {engine, personaId, openingIndex = 0}) {
                  final created = controller.createFromScenario(
                    tpl,
                    engine: engine,
                    personaId: personaId,
                    openingIndex: openingIndex,
                    bindDefaultPersona: personaId == null,
                  );
                  openStoryWorkbench(ref, created.engine, created.mode);
                },
                onAddLorebookEntry: (entry) => controller.addLorebook(
                  name: entry.name,
                  keys: entry.keys,
                  content: entry.content,
                  storyId: entry.storyId,
                  groupId: entry.groupId,
                  enabled: entry.enabled,
                  category: entry.category,
                  iconName: entry.iconName,
                  triggerMode: entry.triggerMode,
                  secondaryKeys: entry.secondaryKeys,
                  selectiveLogic: entry.selectiveLogic,
                  caseSensitive: entry.caseSensitive,
                  matchWholeWords: entry.matchWholeWords,
                  useRegex: entry.useRegex,
                  priority: entry.priority,
                  sticky: entry.sticky,
                  cooldown: entry.cooldown,
                  delay: entry.delay,
                  excludeRecursion: entry.excludeRecursion,
                  preventRecursion: entry.preventRecursion,
                  delayUntilRecursion: entry.delayUntilRecursion,
                  highlightInProse: entry.highlightInProse,
                ),
                onUpdateLorebookCategories:
                    ({
                      storyId,
                      groupId,
                      required categories,
                      categoryIcons,
                      renames = const {},
                      deleted = const {},
                    }) => controller.updateLorebookCategories(
                      storyId: storyId,
                      groupId: groupId,
                      categories: categories,
                      categoryIcons: categoryIcons,
                      renames: renames,
                      deleted: deleted,
                    ),
                onUpdateStoryLoreSettings:
                    ({tokenBudget, scanDepth, recursiveScanning}) =>
                        controller.updateStoryLoreSettings(
                          tokenBudget: tokenBudget,
                          scanDepth: scanDepth,
                          recursiveScanning: recursiveScanning,
                        ),
                attachments: (
                  pick: () => pickStudioAttachments(context, _showSnack),
                  submit: (id, text, files) async {
                    final error = context.l10n.ag_attachmentBroken;
                    final String key;
                    try {
                      key = await storage.saveTurnFiles(id, files);
                    } on FileSystemException {
                      if (mounted) _showSnack(error);
                      return false;
                    }
                    if (!mounted) return false;
                    final current = ref.read(textStudioControllerProvider);
                    if (current.activeStoryId != id ||
                        current.generating ||
                        current.compacting) {
                      return false;
                    }
                    unawaited(
                      controller.submitAndGenerate(
                        rawInput: text.trim().isEmpty
                            ? files.map((f) => f.name).join(' · ')
                            : text,
                        attachmentId: key,
                      ),
                    );
                    return true;
                  },
                ),
              orbit: orbitActions(context, () => ref.read(workLibraryProvider)),
                branchGame: (ctx, story) => openBranchGame(ctx, ref, story),
                worldline: (
                  viewing: controller.viewWorldline,
                  mark: controller.markWorldline,
                  resume: controller.continueWorldline,
                ),
                onForkStoryFromBlock: (blockId, {title}) {
                  unawaited(
                    controller.forkStoryFromBlock(blockId, title: title).then((
                      forked,
                    ) {
                      if (forked != null) {
                        _showSnack('已派生平行分支「${forked.title}」');
                      }
                    }),
                  );
                },
                onBeginPersona: controller.beginPersona,
                onCreatePersona:
                    ({
                      required name,
                      kind = TextPersonaKind.character,
                      summary = '',
                      description = '',
                      povHint = '',
                      isDefault = false,
                    }) => controller.createPersona(
                      name: name,
                      kind: kind,
                      summary: summary,
                      description: description,
                      povHint: povHint,
                      isDefault: isDefault,
                    ),
                onUpdatePersona: controller.updatePersona,
                onDeletePersona: controller.deletePersona,
                onSetDefaultPersona: controller.setDefaultPersona,
                onBindStoryPersona: controller.bindStoryPersona,
              onToggleStoryMountedPersona: controller.toggleStoryMountedPersona,
                onImportPersonaAvatar: _pickAndImportPersonaAvatar,
                onImportPersonaStageImage:
                    (personaId, {required suggestedSlug, required layered}) =>
                        _pickAndImportPersonaStageImage(
                          personaId,
                          suggestedSlug: suggestedSlug,
                          layered: layered,
                        ),
                onDeletePersonaAssetFiles: controller.deletePersonaAssetFiles,
                onImportPersonaBundle: _importPersonaBundle,
                onExportPersonaBundle: (personaId) =>
                    unawaited(_exportPersonaBundle(personaId)),
                onOpenCharacterLibrary: (personaId) {
                  setState(
                    () => _pendingCodexPersonaJumpId = personaId ?? '__list__',
                  );
                  ref.read(textStudioSubPageProvider.notifier).state =
                      TextStudioSubPage.characters;
                },
                onConsumeCodexPersonaJump: () {
                  if (_pendingCodexPersonaJumpId != null) {
                    setState(() => _pendingCodexPersonaJumpId = null);
                  }
                },
                onConvertLoreToPersona: (loreId) {
                  final created = controller.convertLoreToPersona(loreId);
                  if (created != null) {
                    _showSnack('已转为角色档案「${created.name}」');
                  }
                },
                onImportSillyTavernCard: _importSillyTavernCard,
                onImportSillyTavernPreset: () =>
                    unawaited(_importSillyTavernPreset()),
                onExportWorldInfoScoped:
                    ({required filePrefix, required entries}) => unawaited(
                    _exportWorldInfo(filePrefix: filePrefix, entries: entries),
                    ),
                onUpsertRegexRule: controller.upsertRegexRule,
                onToggleRegexRule: controller.toggleRegexRule,
                onDeleteRegexRule: controller.deleteRegexRule,
                onUpsertDirectorMacro: controller.upsertDirectorMacro,
                onDeleteDirectorMacro: controller.deleteDirectorMacro,
                onResetDirectorMacros: controller.resetDirectorMacrosToDefault,
                onUpdateProactiveSettings: controller.updateProactiveSettings,
                onToggleDeadlinePaused: controller.toggleDeadlinePaused,
                onDismissDeadlineEvent: controller.dismissDeadlineEvent,
                onReportComposerActivity: controller.reportComposerActivity,
                onRollCheckResolved: (result) => unawaited(
                  controller.executePendingRollCheck(precomputedResult: result),
                ),
                onDismissRollCheck: controller.dismissPendingRollCheck,
              onToggleStageDeckItem: (tabId, itemId) =>
                  controller.toggleStageDeckItem(tabId: tabId, itemId: itemId),
                onUnstageDeckItem: (tabId, itemId) =>
                    controller.unstageDeckItem(tabId: tabId, itemId: itemId),
                onDiscardDeckItem: (tabId, itemId) =>
                    controller.discardDeckItem(tabId: tabId, itemId: itemId),
              onUndoDiscardDeckItem: (tabId, itemId) =>
                  controller.undoDiscardDeckItem(tabId: tabId, itemId: itemId),
              onStageAudioCue: (id, op, {required isReplay}) {
                // A cue at offset zero can fire from didUpdateWidget.
                scheduleMicrotask(() {
                  if (mounted &&
                      ref.read(textStudioControllerProvider).activeStoryId ==
                          state.activeStoryId) {
                    controller.handleStageAudioCue(id, op, isReplay: isReplay);
                  }
                });
              },
              onStageReading: controller.setStageReading,
              onStageBookmark: controller.rememberStage,
              onStageMix: controller.restoreStageMix,
              onBeginBlockReplay: controller.beginBlockReplay,
              takeOpeningReplay: controller.takeRpOpening,
                onSoundscapeSetMuted: controller.setSoundscapeMuted,
                onSoundscapeSetBgmVolume: controller.setSoundscapeBgmVolume,
                onSoundscapeSetAmbVolume: controller.setSoundscapeAmbVolume,
                onSoundscapeSetSfxVolume: controller.setSoundscapeSfxVolume,
                onSoundscapePlayBgm: (id, {vol = 0.65, fadeMs = 1000}) =>
                    unawaited(
                      controller.playStoryBgm(id, vol: vol, fadeMs: fadeMs),
                    ),
                onSoundscapeStopBgm: () => unawaited(controller.stopStoryBgm()),
                onSoundPeaks: soundscapeCtrl.soundPeaks,
                onAuditionCustomAudio: (entry, {storyId}) => unawaited(
                  controller.auditionCustomAudio(entry, storyId: storyId),
                ),
                onAuditionBuiltinSound: (id) =>
                    unawaited(controller.auditionBuiltinSound(id)),
                onStopSoundscapePreview: () =>
                    unawaited(controller.stopSoundscapePreview()),
                onUpdateBuiltinSoundOverride:
                    controller.updateBuiltinSoundOverride,
                onReplaceBuiltinSoundFile: (id) => _replaceSound(
                  (path) =>
                      controller.replaceBuiltinSoundFile(id, sourcePath: path),
                ),
                onRestoreBuiltinSoundDefault: (id) async {
                  await controller.restoreBuiltinSoundDefault(id);
                  _showSnack(messages.gwAssetRestored);
                },
                onRestoreAllRemovedBuiltinSounds: () {
                  controller.restoreAllRemovedBuiltinSounds();
                  _showSnack(messages.gwAssetUnhidden);
                },
                onUpdateBaseAudio: controller.updateGeneralBaseAudio,
                onReplaceBaseAudioFile: (id) => _replaceSound(
                  (path) => controller.replaceGeneralBaseAudioFile(
                    id,
                    sourcePath: path,
                  ),
                ),
                onDeleteBaseAudio: (id) =>
                    unawaited(controller.deleteGeneralBaseAudio(id)),
                onReplaceScopedAudioFile:
                    ({required audioId, storyId, groupId, isGeneral = false}) =>
                        _replaceSound(
                          (path) => controller.replaceScopedAudioFile(
                            sourcePath: path,
                            audioId: audioId,
                            storyId: storyId,
                            groupId: groupId,
                            isGeneral: isGeneral,
                          ),
                        ),
                onSoundscapeToggleAmbLayer:
                    (
                      id, {
                      vol = 0.60,
                      filter = TextAudioFilter.none,
                      pan = 0.0,
                      pitch = 1.0,
                    }) => unawaited(
                      controller.toggleSoundscapeAmbLayer(
                        id,
                        vol: vol,
                        filter: filter,
                        pan: pan,
                        pitch: pitch,
                      ),
                    ),
                onSoundscapeSetLayerVol: (id, vol) =>
                    unawaited(controller.setSoundscapeLayerVolume(id, vol)),
                onSoundscapeStopLayer: (id) =>
                    unawaited(controller.stopSoundscapeLayer(id)),
                onSoundscapeFadeAll: () =>
                    unawaited(controller.fadeAllSoundscape()),
                onSoundscapePlaySfx:
                    (
                      id, {
                      vol = 0.85,
                      filter = TextAudioFilter.none,
                      pan = 0.0,
                      pitch = 1.0,
                    }) => unawaited(
                      controller.playSoundscapeSfx(
                        id,
                        vol: vol,
                        filter: filter,
                        pan: pan,
                        pitch: pitch,
                      ),
                    ),
                onImportCustomAudio: () => unawaited(_importCustomAudio()),
                onUpdateCustomAudioNote: controller.updateStoryCustomAudioNote,
                onDeleteCustomAudio: (audioId) =>
                    unawaited(controller.deleteStoryCustomAudio(audioId)),
                onToggleStoryUseGeneralAssets:
                    controller.toggleStoryUseGeneralAssets,
                onSetStoryDefaultBackdrop: controller.setStoryDefaultBackdrop,
                onToggleWorldGroupPersona: controller.toggleWorldGroupPersona,
                onImportScopedBackdrop:
                    ({
                      storyId,
                      groupId,
                      isGeneral = false,
                      overrideId,
                      name,
                      note,
                    }) => _pickAndImportScopedBackdrop(
                      storyId: storyId,
                      groupId: groupId,
                      isGeneral: isGeneral,
                      overrideId: overrideId,
                      name: name,
                      note: note,
                    ),
                onUpdateScopedBackdrop:
                    (backdrop, {storyId, groupId, isGeneral = false}) {
                      if (isGeneral) {
                        controller.updateGeneralBackdrop(backdrop);
                      } else if (groupId != null && groupId.isNotEmpty) {
                        controller.updateWorldBackdrop(groupId, backdrop);
                      } else {
                        controller.updateStageBackdrop(
                          backdrop,
                          storyId: storyId,
                        );
                      }
                    },
                onDeleteScopedBackdrop:
                    (backdropId, {storyId, groupId, isGeneral = false}) {
                      if (isGeneral) {
                        unawaited(controller.deleteGeneralBackdrop(backdropId));
                      } else if (groupId != null && groupId.isNotEmpty) {
                        unawaited(
                          controller.deleteWorldBackdrop(groupId, backdropId),
                        );
                      } else {
                        unawaited(
                          controller.deleteStageBackdrop(
                            backdropId,
                            storyId: storyId,
                          ),
                        );
                      }
                    },
                onImportScopedAudio: _pickAndImportScopedAudio,
                onUpdateScopedAudio:
                    (entry, {storyId, groupId, isGeneral = false}) {
                      if (isGeneral) {
                        controller.updateGeneralAudio(entry);
                      } else if (groupId != null && groupId.isNotEmpty) {
                        controller.updateWorldAudio(groupId, entry);
                      } else {
                        controller.updateStoryCustomAudioNote(
                          entry.id,
                          entry.note,
                          storyId: storyId,
                          name: entry.name,
                          kindHint: entry.kindHint,
                          gainDb: entry.gainDb,
                          autoNormalize: entry.autoNormalize,
                        );
                      }
                    },
                onDeleteScopedAudio:
                    (audioId, {storyId, groupId, isGeneral = false}) {
                      if (isGeneral) {
                        unawaited(controller.deleteGeneralAudio(audioId));
                      } else if (groupId != null && groupId.isNotEmpty) {
                      unawaited(controller.deleteWorldAudio(groupId, audioId));
                      } else {
                        unawaited(
                          controller.deleteStoryCustomAudio(
                            audioId,
                            storyId: storyId,
                          ),
                        );
                      }
                    },
                onOpenCodexSection: (sectionKey) {
                  setState(() => _pendingCodexSectionJump = sectionKey);
                  ref.read(textStudioSubPageProvider.notifier).state =
                      TextStudioSubPage.lorebook;
                },
                onConsumeCodexSectionJump: () {
                  if (_pendingCodexSectionJump != null) {
                    setState(() => _pendingCodexSectionJump = null);
                  }
                },
                onBackupUnreadable: storage.unreadableFiles.isEmpty
                    ? null
                    : backupUnreadable,
                onRetrySave: () async {
                  try {
                    await storage.retryFailedWrites();
                  } on FileSystemException {
                    if (mounted) {
                      _showSnack(messages.textStudio_writeFailed);
                    }
                    return;
                  }
                  if (mounted && storage.saveStatus.value.failed.isNotEmpty) {
                    _showSnack(messages.writing_fileChanged);
                  }
                },
                onReloadFromDisk: () => unawaited(
                  controller.reloadFromDisk(force: true).then((reloaded) {
                    if (reloaded && storage.unreadableFiles.isEmpty) {
                      _showSnack(messages.gwAssetRefreshed);
                    }
                  }),
                ),
              onStageVisualCue: (id, op, {required isReplay}) {
                scheduleMicrotask(() {
                  if (mounted &&
                      ref.read(textStudioControllerProvider).activeStoryId ==
                          state.activeStoryId) {
                    controller.handleStageVisualCue(id, op, isReplay: isReplay);
                  }
                });
              },
                onInspectVisualTimeline: controller.inspectVisualTimeline,
                onResumeLiveVisualStage: controller.resumeLiveVisualStage,
                onUpsertStageEntity: controller.upsertStageEntity,
                onDeleteStageEntity: (entityId) =>
                    unawaited(controller.deleteStageEntity(entityId)),
                onImportStageEntityVariant:
                    (entityId, {required suggestedSlug, required layered}) =>
                        _pickAndImportStageEntityImage(
                          suggestedSlug: suggestedSlug,
                          layered: layered,
                        ),
                onImportStageEntityPose: (entityId, {required suggestedSlug}) =>
                    _pickAndImportStageEntityImage(
                      suggestedSlug: suggestedSlug,
                      layered: true,
                    ),
                onImportStageBackdrop: ({name, note}) =>
                    _pickAndImportScopedBackdrop(name: name, note: note),
                onUpdateStageBackdrop: controller.updateStageBackdrop,
                onDeleteStageBackdrop: (backdropId) =>
                    unawaited(controller.deleteStageBackdrop(backdropId)),
                onPreviewStageVisual: controller.previewStageVisualOp,
                onClearStageVisual: controller.clearStageVisual,
              onRpAction: controller.applyRpAction,
              onOpenJournal: activeStory?.isThirdPartyEngine == true &&
                      activeStory?.mode == TextStoryMode.adventure
                  ? () => openRpJournal(context, controller)
                  : null,
              onOpenGames: widget.rehearsal
                  ? null
                  : () => ref.read(textStudioSubPageProvider.notifier).state =
                        TextStudioSubPage.games,
              onOpenWorkshop: widget.rehearsal
                  ? null
                  : () {
                      final origin = activeStory?.timeline.origin;
                      if (activeStory?.stageRp == true && origin != null) {
                        final work = ref
                            .read(workLibraryProvider)
                            .list(WorkKind.adventure, includeHidden: true)
                            .where((w) => w.id == origin.work)
                            .firstOrNull;
                        if (work != null) {
                          ref.read(gameProjectIdProvider.notifier).state =
                              'rp:${work.source.project}';
                        }
                      }
                      ref.read(textStudioSubPageProvider.notifier).state =
                          TextStudioSubPage.workshop;
                    },
                onSwitchToWritingPi: () => unawaited(
                  ref
                      .read(writingStudioControllerProvider.notifier)
                      .setEngineMode(WritingEngineMode.pi),
                ),
              ),
    );
    if (widget.rehearsal) return body;
    final dock = TextAgentDockHost(overlayHandle: isWritingPi, child: body);
    if (subPage == TextStudioSubPage.lorebook) {
      final l = context.l10n;
      return window(
        Column(
          children: [
            WindowPanelHeader(
              headerHeight: WindowChromeScope.height,
              child: Row(
                children: [
                  const Spacer(),
                  AgentToggleButton(
                    expanded: agentOpen,
                    badge: agentBadge,
                    tooltip: l.textStudio_agentToggleTooltip,
                    onPressed: toggleAgent,
                  ),
                  const SizedBox(width: 12),
                ],
              ),
            ),
            Expanded(child: dock),
          ],
        ),
      );
    }
    return window(dock);
  }
}
