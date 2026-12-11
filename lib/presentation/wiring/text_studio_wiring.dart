import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/utils/localization_extension.dart';
import '../../data/models/text_studio/text_narrative_stage_parser.dart';
import '../../data/models/text_studio/text_studio_models.dart';
import '../../data/models/writing_studio/writing_studio_models.dart';
import '../../data/services/text_studio_soundscape_engine.dart';
import '../../data/services/text_studio_storage_service.dart';
import '../providers/auth_provider.dart';
import '../providers/generation/generation_params_notifier.dart';
import '../providers/nai_agent/nai_agent_questions.dart';
import '../providers/nai_agent/nai_text_agent_provider.dart';
import '../providers/nai_agent/text_scene_forge_session_provider.dart';
import '../providers/text_studio/text_story_pi_bridge.dart';
import '../providers/text_studio/text_studio_provider.dart';
import '../providers/writing_studio/writing_studio_provider.dart';
import '../ui/agent/agent_mark.dart';
import '../ui/kit/app_visibility_scope.dart';
import '../ui/kit/ui_colors.dart';
import '../ui/kit/ui_studio_dialog.dart';
import '../ui/kit/ui_text.dart';
import '../ui/nav/nav_contract.dart';
import '../ui/text_studio/text_studio_contract.dart';
import '../ui/text_studio/text_studio_view.dart';
import 'nai_agent/text_agent_dock_host.dart';
import 'nai_agent/text_agent_wiring.dart';
import 'text_studio/story_scene_web_viewport.dart';
import 'writing_studio_wiring.dart';

/// 文本工作区接线层：负责连接 Riverpod 状态、文件选择导入导出与生图草稿互通。
class TextStudioWiring extends ConsumerStatefulWidget {
  const TextStudioWiring({
    super.key,
    required this.onOpenImageGeneration,
  });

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
    // #2 故事声场严格限定仅在故事主会话页内播放，切去设定集/预设/图像工作区立即淡出暂停；
    // 设定集手动试听走独立 _previewBus 互不干扰，切离设定集（去故事/预设/图像工作区）时自动停止试听。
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
      if (leavingCodex || inStoryAudioVisible || !(_visibility?.value ?? true)) {
        unawaited(sc.stopPreview());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _visibility?.removeListener(_syncProactiveForeground);
    _proactiveController?.setProactiveForegroundActive(false);
    _soundscapeController?.setSuspended(true);
    unawaited(_soundscapeController?.stopPreview());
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
        title: l.naiAgent_permissionTitle,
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

  NavTextPage _mapSubPage(TextStudioSubPage page) => switch (page) {
    TextStudioSubPage.writing => NavTextPage.writing,
    TextStudioSubPage.stories => NavTextPage.stories,
    TextStudioSubPage.lorebook => NavTextPage.lorebook,
    TextStudioSubPage.presets => NavTextPage.presets,
  };

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  void _routeToStoryWorkbench(TextStoryEngine engine, TextStoryMode mode) {
    if (engine == TextStoryEngine.officialNai && mode == TextStoryMode.story) {
      ref.read(textStudioSubPageProvider.notifier).state =
          TextStudioSubPage.writing;
      unawaited(
        ref
            .read(writingStudioControllerProvider.notifier)
            .setEngineMode(WritingEngineMode.nai),
      );
    } else {
      ref.read(textStudioSubPageProvider.notifier).state =
          TextStudioSubPage.stories;
    }
  }

  Future<void> _importStory() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['story', 'scenario', 'json', 'txt'],
    );
    final path = result?.files.single.path;
    if (path == null) return;
    try {
      final raw = await File(path).readAsString();
      final ctrl = ref.read(textStudioControllerProvider.notifier);
      if (path.toLowerCase().endsWith('.txt')) {
        ctrl.createStory(
          mode: TextStoryMode.story,
          title: p.basenameWithoutExtension(path),
          opening: raw,
          engine: TextStoryEngine.officialNai,
        );
      } else {
        await ctrl.importStoryBundleJson(raw);
      }
      final active = ref.read(textStudioControllerProvider).activeStory;
      if (active != null) {
        _routeToStoryWorkbench(active.engine, active.mode);
      } else {
        ref.read(textStudioSubPageProvider.notifier).state =
            TextStudioSubPage.stories;
      }
    } catch (e) {
      _showSnack(e.toString());
    }
  }

  Future<void> _exportStory() async {
    final exportLabel = context.l10n.textStudio_exportStory;
    final ctrl = ref.read(textStudioControllerProvider.notifier);
    final story = ref.read(textStudioControllerProvider).activeStory;
    final json = await ctrl.exportActiveStoryBundleJson();
    if (story == null || json == null) return;
    final safeName = story.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final savePath = await FilePicker.platform.saveFile(
      fileName: '$safeName.story',
      type: FileType.custom,
      allowedExtensions: const ['story', 'json'],
    );
    if (savePath == null) return;
    await File(savePath).writeAsString(json, flush: true);
    _showSnack('$exportLabel: ${p.basename(savePath)}');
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
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['lorebook', 'json'],
    );
    final path = result?.files.single.path;
    if (path == null) return;
    try {
      final raw = await File(path).readAsString();
      final ctrl = ref.read(textStudioControllerProvider.notifier);
      final baseName = p.basenameWithoutExtension(path).trim();
      final imported = ctrl.importLorebookAsNewPack(
        raw,
        fallbackName: baseName.isEmpty ? '导入世界书' : baseName,
        description: '从 ${p.basename(path)} 导入的轻量世界书',
      );
      if (imported == null) {
        _showSnack('未在文件中找到可导入的世界书词条');
        return;
      }
      _showSnack(
        '已导入轻量世界书「${imported.group.name}」：+${imported.count} 条词条',
      );
    } catch (e) {
      _showSnack('导入世界书失败：$e');
    }
  }

  Future<String?> _pickAudioFilePath() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['mp3', 'ogg', 'wav', 'flac', 'm4a'],
    );
    return result?.files.single.path;
  }

  Future<void> _pickAndReplaceBuiltinAudio(String builtinId) async {
    final path = await _pickAudioFilePath();
    if (path == null) return;
    try {
      await ref
          .read(textStudioControllerProvider.notifier)
          .replaceBuiltinSoundFile(builtinId, sourcePath: path);
      _showSnack('已替换内置音效：$builtinId（随时可还原默认）');
    } catch (e) {
      _showSnack('替换失败：$e');
    }
  }

  Future<TextCustomAudioEntry?> _pickAndImportBaseAudio({
    String kindHint = 'sfx',
  }) async {
    final path = await _pickAudioFilePath();
    if (path == null) return null;
    try {
      final entry = await ref
          .read(textStudioControllerProvider.notifier)
          .importGeneralBaseAudio(sourcePath: path, kindHint: kindHint);
      if (entry != null) {
        _showSnack('已加入基础声库「${entry.name}」');
      }
      return entry;
    } catch (e) {
      _showSnack('导入失败：$e');
      return null;
    }
  }

  Future<void> _pickAndReplaceBaseAudio(String audioId) async {
    final path = await _pickAudioFilePath();
    if (path == null) return;
    try {
      await ref
          .read(textStudioControllerProvider.notifier)
          .replaceGeneralBaseAudioFile(audioId, sourcePath: path);
      _showSnack('已替换音频文件');
    } catch (e) {
      _showSnack('替换失败：$e');
    }
  }

  Future<void> _pickAndReplaceScopedAudio({
    required String audioId,
    String? storyId,
    String? groupId,
    bool isGeneral = false,
  }) async {
    final path = await _pickAudioFilePath();
    if (path == null) return;
    try {
      await ref
          .read(textStudioControllerProvider.notifier)
          .replaceScopedAudioFile(
            audioId: audioId,
            storyId: storyId,
            groupId: groupId,
            isGeneral: isGeneral,
            sourcePath: path,
          );
      _showSnack('已替换音频文件');
    } catch (e) {
      _showSnack('替换失败：$e');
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
    final safePrefix = filePrefix
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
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
    final safePrefix = filePrefix
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final savePath = await FilePicker.platform.saveFile(
      fileName: '${safePrefix.isEmpty ? 'wof_world_info' : safePrefix}.json',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (savePath == null) return;
    await File(savePath).writeAsString(json, flush: true);
    _showSnack('World Info: ${p.basename(savePath)}');
  }

  Future<void> _importSillyTavernCard() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'charx', 'json'],
    );
    final path = result?.files.single.path;
    if (path == null) return;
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
    } catch (e) {
      _showSnack(e.toString());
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
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['mp3', 'ogg', 'wav', 'flac', 'm4a'],
    );
    final path = result?.files.single.path;
    if (path == null) return;
    try {
      final entry = await ref
          .read(textStudioControllerProvider.notifier)
          .importStoryCustomAudio(sourcePath: path);
      if (entry != null) {
        _showSnack('已导入音频「${entry.name}」(${entry.customRef})');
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

  Future<TextStageBackdropAsset?> _pickAndImportStageBackdrop({
    String? name,
    String? note,
  }) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'webp', 'jpg', 'jpeg'],
    );
    final path = result?.files.single.path;
    if (path == null) return null;
    try {
      final asset = await ref
          .read(textStudioControllerProvider.notifier)
          .importStageBackdrop(
            sourcePath: path,
            name: name,
            note: note ?? '',
          );
      if (asset != null) {
        _showSnack('已导入场景背景「${asset.name}」(${asset.id})');
      }
      return asset;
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
    if (path == null) return null;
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
        _showSnack('已导入场景背景「${asset.name}」(${asset.id})');
      }
      return asset;
    } catch (e) {
      _showSnack(e.toString());
      return null;
    }
  }

  Future<TextCustomAudioEntry?> _pickAndImportScopedAudio({
    String? storyId,
    String? groupId,
    bool isGeneral = false,
    String kindHint = 'bgm',
    String? name,
    String? note,
  }) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['mp3', 'ogg', 'wav', 'flac', 'm4a'],
    );
    final path = result?.files.single.path;
    if (path == null) return null;
    try {
      final ctrl = ref.read(textStudioControllerProvider.notifier);
      final TextCustomAudioEntry? entry;
      if (isGeneral) {
        entry = await ctrl.importGeneralAudio(
          sourcePath: path,
          name: name,
          note: note ?? '',
          kindHint: kindHint,
        );
      } else if (groupId != null && groupId.isNotEmpty) {
        entry = await ctrl.importWorldAudio(
          groupId,
          sourcePath: path,
          name: name,
          note: note ?? '',
          kindHint: kindHint,
        );
      } else {
        entry = await ctrl.importStoryCustomAudio(
          sourcePath: path,
          storyId: storyId,
          name: name,
          note: note ?? '',
          kindHint: kindHint,
        );
      }
      if (entry != null) {
        _showSnack('已导入音频「${entry.name}」(${entry.customRef})');
      }
      return entry;
    } catch (e) {
      _showSnack(e.toString());
      return null;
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
      return FileImage(File(fullPath));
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
      return FileImage(File(fullPath));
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
      return FileImage(File(fullPath));
    }
    if (p.isAbsolute(trimmed)) {
      return FileImage(File(trimmed));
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
    return FileImage(File(fullPath));
  }

  String? _pendingCodexPersonaJumpId;
  String? _pendingCodexSectionJump;

  Future<String?> _pickAndImportPersonaAvatar(String personaId) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'webp', 'jpg', 'jpeg'],
    );
    final path = result?.files.single.path;
    if (path == null) return null;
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
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'webp', 'jpg', 'jpeg'],
    );
    final path = result?.files.single.path;
    if (path == null) return null;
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
    final safeName = target.name
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final savePath = await FilePicker.platform.saveFile(
      fileName: '${safeName.isEmpty ? 'character' : safeName}.charpack',
      type: FileType.custom,
      allowedExtensions: const ['charpack', 'json'],
    );
    if (savePath == null) return;
    await File(savePath).writeAsString(json, flush: true);
    _showSnack('已导出角色包：${p.basename(savePath)}');
  }

  Future<void> _attachImageToBlock(String blockId) async {
    final result = await FilePicker.platform.pickFiles(type: FileType.image);
    final path = result?.files.single.path;
    if (path == null) return;
    final story = ref.read(textStudioControllerProvider).activeStory;
    final blk = story?.blocks.where((b) => b.id == blockId).firstOrNull;
    final snippet = TextNarrativeStageParser.stripNarrativeStageMarkup(
      blk?.activeText ?? '',
    ).trim();
    ref.read(textStudioControllerProvider.notifier).attachIllustration(
      blockId,
      TextSceneIllustration(
        title: p.basenameWithoutExtension(path),
        imagePath: path,
        prompt: snippet.length > 100 ? '${snippet.substring(0, 100)}…' : snippet,
      ),
    );
  }

  void _sendBlockToImageStudio(String blockId) {
    final story = ref.read(textStudioControllerProvider).activeStory;
    final blk = story?.blocks.where((b) => b.id == blockId).firstOrNull;
    final text = TextNarrativeStageParser.stripNarrativeStageMarkup(
      blk?.activeText ?? '',
    ).trim();
    if (text.isEmpty) return;
    ref.read(generationParamsNotifierProvider.notifier).updatePrompt(text);
    _showSnack(context.l10n.textStudio_sentToImageDraft);
    ref.read(studioWorkspaceModeProvider.notifier).state =
        StudioWorkspaceMode.image;
    widget.onOpenImageGeneration();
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
        unawaited(FileImage(File(imgPath)).evict());
      }
    }
    final workspaceMode = ref.watch(studioWorkspaceModeProvider);
    final subPage = ref.watch(textStudioSubPageProvider);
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
      final wsLoaded = ref.read(writingStudioControllerProvider).loaded;
      if (!wsLoaded) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            unawaited(
              ref.read(writingStudioControllerProvider.notifier).ensureLoaded(),
            );
          }
        });
      }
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
      TextStudioWorkbenchScope.officialNaiStoryOnly => state.stories
          .where(
            (s) =>
                s.engine == TextStoryEngine.officialNai &&
                s.mode == TextStoryMode.story,
          )
          .toList(),
      TextStudioWorkbenchScope.adventureOnly => state.stories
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
    final contextAssembly = activeStory != null && !activeStory.isThirdPartyEngine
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

    // 监听第三方故事 Pi 引擎工具权限确认请求（如 bash 命令放行）
    final approvalQuestions = ref.watch(textStoryApprovalQuestionsProvider);
    if (activeStory != null) {
      final pending = approvalQuestions.forChat(activeStory.id);
      for (final req in pending) {
        if (_shownApprovalIds.add(req.id)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_showApprovalDialog(approvalQuestions, req));
          });
        }
      }
    }

    return TextAgentDockHost(
      child:
          subPage == TextStudioSubPage.writing &&
              writingEngineMode == WritingEngineMode.pi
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
              key: ValueKey('story-scene-viewport-${card.id}'),
              card: card,
              generating: generating,
              paused: paused,
              hiddenForModal: hiddenForModal,
              onSetState: onSetState,
              onSendAction: onSendAction,
              onFillInput: onFillInput,
            ),
        data: TextStudioViewData(
          subPage: _mapSubPage(subPage),
          workbenchScope: workbenchScope,
          stories: scopedStories,
          folders: state.folders,
          codexFolders: state.codexFolders,
          activeStory: activeStory,
          lorebooks: state.lorebooks,
          lorebookGroups: state.lorebookGroups,
          generalAssets: state.generalAssets,
          personas: state.personas,
          activePersona:
              activeStory?.isThirdPartyEngine == true ? activePersona : null,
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
          onToggleAgent: () {
            if (agentOpen) {
              ref.read(textSceneForgeTargetProvider.notifier).state = null;
            }
            unawaited(
              ref.read(textAgentWindowControllerProvider).toggle(),
            );
          },
        onSelectStory: controller.selectStory,
        onCreateStory: ({
          required mode,
          required title,
          required opening,
          engine,
        }) {
          controller.createStory(
            mode: mode,
            title: title,
            opening: opening,
            engine: engine,
          );
          _routeToStoryWorkbench(engine ?? TextStoryEngine.officialNai, mode);
        },
        onCreateFromScenario: (tpl, {engine}) {
          controller.createFromScenario(tpl, engine: engine);
          final resolvedEngine =
              engine ??
              (tpl.supportedEngines.contains(TextStoryEngine.officialNai) &&
                      tpl.mode == TextStoryMode.story
                  ? TextStoryEngine.officialNai
                  : (tpl.supportedEngines.isNotEmpty
                        ? tpl.supportedEngines.first
                        : TextStoryEngine.officialNai));
          _routeToStoryWorkbench(resolvedEngine, tpl.mode);
        },
        onDeleteStory: controller.deleteStory,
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
        onRetryLast: () => unawaited(controller.retryLastBlock()),
        onUndoLast: controller.undoLastBlock,
        onRewindToBlock: controller.rewindToBlock,
        onCycleBranch: controller.cycleBlockBranch,
        onEditBlock: controller.editBlock,
        onEditAndResendBlock: (id, text) =>
            unawaited(controller.editAndResendUserBlock(id, text)),
        onAttachImageToBlock: (id) => unawaited(_attachImageToBlock(id)),
        onToggleIllusCollapsed: controller.toggleIllustrationCollapsed,
        onRemoveIllus: controller.removeIllustration,
        onSendBlockToImageStudio: _sendBlockToImageStudio,
        onAddLorebook: ({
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
        onImportStory: () => unawaited(_importStory()),
        onExportStory: () => unawaited(_exportStory()),
        onImportLorebook: () => unawaited(
          _importLorebook(storyId: activeStory?.id),
        ),
        onExportLorebook: () => unawaited(_exportLorebook()),
        onCreateLorebookGroup: ({required name, description = ''}) =>
            controller.addLorebookGroup(name: name, description: description),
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
          _showSnack('已无损升级为完整设定项目');
        },
        onSetWorldGroupDefaultBackdrop:
            controller.setWorldGroupDefaultBackdrop,
        onImportLorebookAsNewPack: () => unawaited(_importLorebookAsNewPack()),
        onCreateCodexFolder: (name) => controller.createCodexFolder(name),
        onUpdateCodexFolder: (id, {name, collapsed}) =>
            controller.updateCodexFolder(id, name: name, collapsed: collapsed),
        onDeleteCodexFolder: (id) {
          controller.deleteCodexFolder(id);
          _showSnack('已删除文件夹，内部设定包已回到顶层');
        },
        onMoveCodexPackToFolder: controller.moveLorebookGroupToFolder,
        onReorderCodexPacks: (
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
        onToggleStoryGroupExclusion: (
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
        onMoveLorebook: (id, {storyId, groupId}) =>
            controller.moveLorebook(id, storyId: storyId, groupId: groupId),
        onBatchMoveLorebooks: (ids, {storyId, groupId}) =>
            controller.batchMoveLorebooks(
              ids,
              storyId: storyId,
              groupId: groupId,
            ),
        onImportLorebookScoped: ({storyId, groupId}) => unawaited(
          _importLorebook(storyId: storyId, groupId: groupId),
        ),
        onExportLorebookScoped: ({required filePrefix, required entries}) =>
            unawaited(
              _exportLorebook(filePrefix: filePrefix, entries: entries),
            ),
        onOpenWorkbenchForStory: (storyId) {
          controller.selectStory(storyId);
          ref.read(textStudioSubPageProvider.notifier).state =
              TextStudioSubPage.stories;
        },
        onUpdateStoryMemoryById: (storyId, memory) =>
            controller.updateStoryById(storyId, (s) => s.copyWith(memory: memory)),
        onUpdateStoryAuthorsNoteById: (storyId, note) => controller
            .updateStoryById(storyId, (s) => s.copyWith(authorsNote: note)),
        onDismissError: controller.clearError,
        onDismissGenerationError: controller.clearGenerationError,
        onRefreshSuggestions: () =>
            unawaited(controller.refreshSuggestions(avoidCurrent: true)),
        onRefreshSuggestionsForMode: (mode) => unawaited(
          controller.refreshSuggestions(avoidCurrent: true, targetMode: mode),
        ),
        onCreateFolder: ({required name, iconName}) =>
            controller.createFolder(name: name, iconName: iconName),
        onUpdateFolder: (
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
            }) => controller.saveCustomPreset(
              id: id,
              name: name,
              description: description,
              params: params,
              engine: engine,
            ),
        onDeleteCustomPreset: controller.deleteCustomPreset,
        onSaveCustomScenario:
            ({
              id,
              required mode,
              required title,
              required description,
              genre = '',
              tags = '',
              memory = '',
              authorsNote = '',
              opening = '',
              adventureNotes = const TextAdventureNotes(),
              supportedEngines = const [
                TextStoryEngine.officialNai,
                TextStoryEngine.thirdParty,
              ],
              boardBlueprint = '',
            }) => controller.saveCustomScenario(
              id: id,
              mode: mode,
              title: title,
              description: description,
              genre: genre,
              tags: tags,
              memory: memory,
              authorsNote: authorsNote,
              opening: opening,
              adventureNotes: adventureNotes,
              supportedEngines: supportedEngines,
              boardBlueprint: boardBlueprint,
            ),
        onDeleteCustomScenario: controller.deleteCustomScenario,
        onRestoreDefaultScenarios: controller.restoreDefaultScenarios,
        onUpsertBoardCard: (card) => controller.upsertBoardCard(card),
        onRemoveBoardCard: (id) => controller.removeBoardCard(id),
        onReorderBoardCards: (ids) => controller.reorderBoardCards(ids),
        onToggleBoardCardCollapsed: controller.toggleBoardCardCollapsed,
        onToggleBoardCardPinned: controller.toggleBoardCardPinned,
        onToggleBoardListItemChecked: controller.toggleBoardListItemChecked,
        onPatchBoardCardState: (cardId, patch) =>
            controller.patchBoardCardState(cardId, patch),
        onRollbackBoardScene: (cardId) =>
            controller.rollbackBoardSceneHtml(cardId),
        onSendSceneAction: (text, mode) =>
            unawaited(controller.submitActionFromScene(text, mode: mode)),
        onOpenSceneForge: (card) {
          final currentStory = ref.read(textStudioControllerProvider).activeStory;
          if (currentStory == null) return;
          final nextTarget = TextSceneForgeTarget(
            storyId: currentStory.id,
            storyTitle: currentStory.title,
            cardId: card.id,
            cardTitle: card.title,
          );
          final currentTarget = ref.read(textSceneForgeTargetProvider);
          final bool persistedOpen = ref.read(textAgentDockExpandedProvider);
          final bool isOpen =
              ref.read(textAgentWindowControllerProvider).presentationExpanded ??
              persistedOpen;
          if (isOpen && currentTarget == nextTarget) {
            ref.read(textSceneForgeTargetProvider.notifier).state = null;
            unawaited(ref.read(textAgentWindowControllerProvider).close());
            return;
          }
          ref.read(textSceneForgeTargetProvider.notifier).state = nextTarget;
          if (!isOpen) {
            unawaited(ref.read(textAgentWindowControllerProvider).open());
          }
        },
        onOpenBoardAgent: ({focusCard}) {
          final currentStory = ref.read(textStudioControllerProvider).activeStory;
          if (currentStory == null) return;
          final nextTarget = TextSceneForgeTarget(
            storyId: currentStory.id,
            storyTitle: currentStory.title,
            cardId: focusCard?.id,
            cardTitle: focusCard?.title,
          );
          final currentTarget = ref.read(textSceneForgeTargetProvider);
          final bool persistedOpen = ref.read(textAgentDockExpandedProvider);
          final bool isOpen =
              ref.read(textAgentWindowControllerProvider).presentationExpanded ??
              persistedOpen;
          if (isOpen && currentTarget == nextTarget) {
            ref.read(textSceneForgeTargetProvider.notifier).state = null;
            unawaited(ref.read(textAgentWindowControllerProvider).close());
            return;
          }
          ref.read(textSceneForgeTargetProvider.notifier).state = nextTarget;
          if (!isOpen) {
            unawaited(ref.read(textAgentWindowControllerProvider).open());
          }
        },
        onCompactNow: () => unawaited(controller.compactActiveStory()),
        onUpdateCompactionSummary: (id, summary) =>
            unawaited(controller.updateCompactionSummary(id, summary)),
        onUndoCompaction: (id) => unawaited(controller.undoCompaction(id)),
        onCreateStoryDetailed: ({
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
          _routeToStoryWorkbench(engine ?? TextStoryEngine.officialNai, mode);
        },
        onStartScenario: (tpl, {engine, personaId, openingIndex = 0}) {
          controller.createFromScenario(
            tpl,
            engine: engine,
            personaId: personaId,
            openingIndex: openingIndex,
            bindDefaultPersona: personaId == null,
          );
          final resolvedEngine =
              engine ??
              (tpl.supportedEngines.contains(TextStoryEngine.officialNai) &&
                      tpl.mode == TextStoryMode.story
                  ? TextStoryEngine.officialNai
                  : (tpl.supportedEngines.isNotEmpty
                        ? tpl.supportedEngines.first
                        : TextStoryEngine.officialNai));
          _routeToStoryWorkbench(resolvedEngine, tpl.mode);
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
        onUpdateLorebookCategories: ({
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
        onUpdateStoryLoreSettings: ({
          tokenBudget,
          scanDepth,
          recursiveScanning,
        }) => controller.updateStoryLoreSettings(
          tokenBudget: tokenBudget,
          scanDepth: scanDepth,
          recursiveScanning: recursiveScanning,
        ),
        onForkStoryFromBlock: (blockId, {title}) {
          unawaited(
            controller.forkStoryFromBlock(blockId, title: title).then((forked) {
              if (forked != null) {
                _showSnack('已派生平行分支「${forked.title}」');
              }
            }),
          );
        },
        onCreatePersona: ({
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
          setState(() => _pendingCodexPersonaJumpId = personaId ?? '__list__');
          ref.read(textStudioSubPageProvider.notifier).state =
              TextStudioSubPage.lorebook;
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
        onImportSillyTavernCard: () => unawaited(_importSillyTavernCard()),
        onImportSillyTavernPreset: () => unawaited(_importSillyTavernPreset()),
        onExportWorldInfoScoped: ({required filePrefix, required entries}) =>
            unawaited(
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
        onStageAudioCue: controller.handleStageAudioCue,
        onBeginBlockReplay: controller.beginBlockReplay,
        onSoundscapeSetMuted: controller.setSoundscapeMuted,
        onSoundscapeSetBgmVolume: controller.setSoundscapeBgmVolume,
        onSoundscapeSetAmbVolume: controller.setSoundscapeAmbVolume,
        onSoundscapeSetSfxVolume: controller.setSoundscapeSfxVolume,
        onSoundscapePlayBgm: (id, {vol = 0.65, fadeMs = 1000}) => unawaited(
          controller.playStoryBgm(id, vol: vol, fadeMs: fadeMs),
        ),
        onSoundscapeStopBgm: () => unawaited(controller.stopStoryBgm()),
        onAuditionCustomAudio: (entry, {storyId}) => unawaited(
          controller.auditionCustomAudio(entry, storyId: storyId),
        ),
        onAuditionBuiltinSound: (id) =>
            unawaited(controller.auditionBuiltinSound(id)),
        onStopSoundscapePreview: () =>
            unawaited(controller.stopSoundscapePreview()),
        onUpdateBuiltinSoundOverride: controller.updateBuiltinSoundOverride,
        onReplaceBuiltinSoundFile: _pickAndReplaceBuiltinAudio,
        onRestoreBuiltinSoundDefault: (id) async {
          await controller.restoreBuiltinSoundDefault(id);
          _showSnack('已还原内置默认音效');
        },
        onRestoreAllRemovedBuiltinSounds: () {
          controller.restoreAllRemovedBuiltinSounds();
          _showSnack('已还原所有被移除的内置基础音效');
        },
        onImportBaseAudio: ({kindHint = 'sfx'}) =>
            _pickAndImportBaseAudio(kindHint: kindHint),
        onUpdateBaseAudio: controller.updateGeneralBaseAudio,
        onReplaceBaseAudioFile: _pickAndReplaceBaseAudio,
        onDeleteBaseAudio: (id) =>
            unawaited(controller.deleteGeneralBaseAudio(id)),
        onReplaceScopedAudioFile: ({
          required audioId,
          storyId,
          groupId,
          isGeneral = false,
        }) => _pickAndReplaceScopedAudio(
          audioId: audioId,
          storyId: storyId,
          groupId: groupId,
          isGeneral: isGeneral,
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
        onSoundscapeFadeAll: () => unawaited(controller.fadeAllSoundscape()),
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
        onToggleStoryUseGeneralAssets: controller.toggleStoryUseGeneralAssets,
        onSetStoryDefaultBackdrop: controller.setStoryDefaultBackdrop,
        onToggleWorldGroupPersona: controller.toggleWorldGroupPersona,
        onImportScopedBackdrop: ({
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
        onUpdateScopedBackdrop: (
          backdrop, {
          storyId,
          groupId,
          isGeneral = false,
        }) {
          if (isGeneral) {
            controller.updateGeneralBackdrop(backdrop);
          } else if (groupId != null && groupId.isNotEmpty) {
            controller.updateWorldBackdrop(groupId, backdrop);
          } else {
            controller.updateStageBackdrop(backdrop, storyId: storyId);
          }
        },
        onDeleteScopedBackdrop: (
          backdropId, {
          storyId,
          groupId,
          isGeneral = false,
        }) {
          if (isGeneral) {
            unawaited(controller.deleteGeneralBackdrop(backdropId));
          } else if (groupId != null && groupId.isNotEmpty) {
            unawaited(controller.deleteWorldBackdrop(groupId, backdropId));
          } else {
            unawaited(
              controller.deleteStageBackdrop(backdropId, storyId: storyId),
            );
          }
        },
        onImportScopedAudio: ({
          storyId,
          groupId,
          isGeneral = false,
          kindHint = 'bgm',
          name,
          note,
        }) => _pickAndImportScopedAudio(
          storyId: storyId,
          groupId: groupId,
          isGeneral: isGeneral,
          kindHint: kindHint,
          name: name,
          note: note,
        ),
        onUpdateScopedAudio: (
          entry, {
          storyId,
          groupId,
          isGeneral = false,
        }) {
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
        onDeleteScopedAudio: (
          audioId, {
          storyId,
          groupId,
          isGeneral = false,
        }) {
          if (isGeneral) {
            unawaited(controller.deleteGeneralAudio(audioId));
          } else if (groupId != null && groupId.isNotEmpty) {
            unawaited(controller.deleteWorldAudio(groupId, audioId));
          } else {
            unawaited(
              controller.deleteStoryCustomAudio(audioId, storyId: storyId),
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
        onReloadFromDisk: () => unawaited(
          controller.reloadFromDisk(force: true).then((reloaded) {
            if (reloaded) {
              _showSnack('已从磁盘刷新故事与设定集素材');
            }
          }),
        ),
        onStageVisualCue: controller.handleStageVisualCue,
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
            _pickAndImportStageBackdrop(name: name, note: note),
        onUpdateStageBackdrop: controller.updateStageBackdrop,
        onDeleteStageBackdrop: (backdropId) =>
            unawaited(controller.deleteStageBackdrop(backdropId)),
        onPreviewStageVisual: controller.previewStageVisualOp,
        onClearStageVisual: controller.clearStageVisual,
        onSwitchToWritingPi: () => unawaited(
          ref
              .read(writingStudioControllerProvider.notifier)
              .setEngineMode(WritingEngineMode.pi),
        ),
      ),
      ),
    );
  }
}
