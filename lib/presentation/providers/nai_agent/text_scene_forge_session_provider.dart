import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/nai_agent/attachment_image.dart';
import '../../../core/nai_agent/attachment_manifest.dart';
import '../../../core/nai_agent/pi_host_client.dart';
import '../../../core/utils/nai_resolution_adapter.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../data/services/nai_agent/agent_workspace_store.dart';
import '../../../data/services/text_studio_storage_service.dart';
import '../../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../../prompt_assistant/services/provider_adapters/prompt_assistant_adapter.dart';
import '../text_studio/text_scene_forge_service.dart';
import '../text_studio/text_studio_provider.dart';
import 'nai_agent_session_provider.dart';
import 'nai_agent_workspace_controller.dart';
import 'nai_agent_workspace_provider.dart';
import 'nai_text_agent_provider.dart';

/// 右侧文本 Agent 侧栏「临时组件工匠态」当前绑定的目标故事（及可选聚焦卡片）。
/// 仅在用户点击面板顶栏或 `svg`/`scene` 卡片上的手绘工匠按钮时置为非空；
/// 退出、关闭侧栏或切换故事立即清空并恢复常规文本 Agent。
@immutable
class TextSceneForgeTarget {
  const TextSceneForgeTarget({
    required this.storyId,
    required this.storyTitle,
    this.cardId,
    this.cardTitle,
  });

  final String storyId;
  final String storyTitle;
  final String? cardId;
  final String? cardTitle;

  @override
  bool operator ==(Object other) =>
      other is TextSceneForgeTarget &&
      other.storyId == storyId &&
      other.storyTitle == storyTitle &&
      other.cardId == cardId &&
      other.cardTitle == cardTitle;

  @override
  int get hashCode => Object.hash(storyId, storyTitle, cardId, cardTitle);
}

/// 当前是否处于「故事专属组件子代理临时对话」态（null = 常规文本 Agent）。
final textSceneForgeTargetProvider = StateProvider<TextSceneForgeTarget?>(
  (ref) => null,
);

/// 复用右侧文本 Agent `AgentPanel` 的故事专属组件子代理会话控制器：
/// - 独立运行 `agentProfile: 'board_agent'` Pi 进程，在通用创作工具外提供 7 个面板工具；
/// - 与主代理 `board_agent(message)` 共享同一份 `<story>/sessions/` 持久化会话（`story.boardAgentSessionFile`），
///   用户人工 1 对 1 调教出的画风、组件与顺序在后续主线沟通中天然延续；
/// - 彻底隔离于常规文本 Agent 历史与故事主线叙事上下文。
class TextSceneForgeSessionController extends ChangeNotifier {
  TextSceneForgeSessionController({
    required TextStudioStorageService storage,
    required AgentWorkspaceStore textAgentStore,
    required NaiAgentRuntimePaths runtimePaths,
    required NaiAgentSessionStarter sessionStarter,
    required TextStory? Function(String storyId) readStory,
    required TextModelOption Function(TextStory story) resolveForgeModel,
    required void Function(
      String storyId,
      TextStoryBoardCard card, {
      String? position,
      String? afterId,
    })
    upsertBoardCard,
    required bool Function(String storyId, String cardId) removeBoardCard,
    required void Function(String storyId, List<String> orderedIds)
    reorderBoardCards,
    required void Function(String storyId, String sessionFile)
    setBoardAgentSessionFile,
    required (String providerId, String modelId) Function() readFallbackModel,
    Stream<String>? sessionUpdates,
    Future<T> Function<T>(String storyId, Future<T> Function() action)?
    runExclusive,
  }) : _storage = storage,
       _textAgentStore = textAgentStore,
       _runtimePaths = runtimePaths,
       _sessionStarter = sessionStarter,
       _readStory = readStory,
       _resolveForgeModel = resolveForgeModel,
       _upsertBoardCard = upsertBoardCard,
       _removeBoardCard = removeBoardCard,
       _reorderBoardCards = reorderBoardCards,
       _setBoardAgentSessionFile = setBoardAgentSessionFile,
       _readFallbackModel = readFallbackModel,
       _runExclusive = runExclusive {
    if (sessionUpdates != null) {
      _sessionUpdatesSub = sessionUpdates.listen((storyId) {
        if (_disposed || _target?.storyId != storyId) return;
        unawaited(reloadCurrentSession());
      });
    }
  }

  final TextStudioStorageService _storage;
  final AgentWorkspaceStore _textAgentStore;
  final NaiAgentRuntimePaths _runtimePaths;
  final NaiAgentSessionStarter _sessionStarter;
  final TextStory? Function(String storyId) _readStory;
  final TextModelOption Function(TextStory story) _resolveForgeModel;
  final void Function(
    String storyId,
    TextStoryBoardCard card, {
    String? position,
    String? afterId,
  })
  _upsertBoardCard;
  final bool Function(String storyId, String cardId) _removeBoardCard;
  final void Function(String storyId, List<String> orderedIds)
  _reorderBoardCards;
  final void Function(String storyId, String sessionFile)
  _setBoardAgentSessionFile;
  final (String providerId, String modelId) Function() _readFallbackModel;
  final Future<T> Function<T>(String storyId, Future<T> Function() action)?
  _runExclusive;
  StreamSubscription<String>? _sessionUpdatesSub;

  TextSceneForgeTarget? _target;
  AgentChatRuntime? _runtime;
  String _providerId = '';
  String _modelId = '';
  String? _reasoningEffort;
  String? _clientConfigKey;
  Timer? _streamNotifyTimer;
  var _disposed = false;
  var _openingGeneration = 0;
  final _attachmentBytes = <String, Uint8List>{};
  final _attachmentPreviews = <String, MemoryImage>{};

  TextSceneForgeTarget? get target => _target;
  AgentChatRuntime? get runtime => _runtime;
  String get providerId => _providerId;
  String get modelId => _modelId;
  String? get reasoningEffort => _reasoningEffort;

  MemoryImage? attachmentPreview(String id) => _attachmentPreviews[id];

  void checkImageImportTarget(AgentChatRuntime target) {
    if (_disposed || !identical(_runtime, target)) {
      throw const AgentImageInputException('closed');
    }
  }

  Future<T> importImages<T>(
    AgentChatRuntime target,
    Future<T> Function() action, {
    int imageCount = 0,
  }) async {
    checkImageImportTarget(target);
    target.importingImages++;
    target.pendingImageCount += imageCount;
    _notifyNow();
    try {
      return await action();
    } finally {
      target.importingImages = (target.importingImages - 1).clamp(0, 999);
      target.pendingImageCount = (target.pendingImageCount - imageCount).clamp(
        0,
        999,
      );
      _notifyNow();
    }
  }

  Future<void> attachImage(
    String name,
    Uint8List bytes,
    String mimeType, {
    AgentChatRuntime? target,
  }) async {
    final rt = target ?? _runtime;
    if (rt == null) throw const AgentImageInputException('closed');
    checkImageImportTarget(rt);
    final info = await inspectAgentAttachment(bytes);
    checkImageImportTarget(rt);
    final visualBytes = await agentAttachmentVisualBytes(bytes, info.mimeType);
    checkImageImportTarget(rt);
    final id = const Uuid().v4();
    final ext = switch (info.mimeType) {
      'image/png' => 'png',
      'image/jpeg' => 'jpg',
      'image/webp' => 'webp',
      'image/gif' => 'gif',
      'image/bmp' => 'bmp',
      _ => 'bin',
    };
    final relativePath = '.board-attachments/$id.$ext';
    final dir = Directory(
      p.join(rt.workspace.directory.path, '.board-attachments'),
    );
    await dir.create(recursive: true);
    await File(p.join(dir.path, '$id.$ext')).writeAsBytes(bytes, flush: true);
    checkImageImportTarget(rt);
    final attachment = AgentAttachment(
      id: id,
      name: name,
      relativePath: relativePath,
      mimeType: info.mimeType,
      bytes: bytes.length,
      sha256Hex: sha256.convert(bytes).toString(),
      width: info.width,
      height: info.height,
      metadata: info.metadata,
    );
    _attachmentBytes[id] = bytes;
    _attachmentPreviews[id] = MemoryImage(visualBytes);
    rt.composer = AgentComposerState(
      text: rt.composer.text,
      attachments: [...rt.composer.attachments, attachment],
      pending: rt.composer.pending,
      interrupted: rt.composer.interrupted,
    );
    _notifyNow();
  }

  Future<void> removeAttachment(String id) async {
    final rt = _runtime;
    if (rt == null) return;
    _attachmentBytes.remove(id);
    _attachmentPreviews.remove(id);
    rt.composer = AgentComposerState(
      text: rt.composer.text,
      attachments: rt.composer.attachments.where((a) => a.id != id).toList(),
      pending: rt.composer.pending,
      interrupted: rt.composer.interrupted,
    );
    _notifyNow();
  }

  AgentWorkspaceStore? _panelStore;
  AgentSettings panelPermission = const AgentSettings();
  Future<bool> updatePanelPermission({String? mode, bool? warned}) async {
    final store = _panelStore;
    final rt = _runtime;
    if (_disposed || store == null || rt == null || rt.starting) return false;
    final saved = await store.patchSettings({
      if (mode != null) 'permissionMode': mode,
      if (warned != null) 'bypassWarned': warned,
    });
    if (_disposed || rt != _runtime || store != _panelStore) return false;
    panelPermission = saved;
    if (mode != null) {
      final client = rt.client;
      if (client != null && !client.isClosed) {
        try {
          await client.setPermissionMode(saved.permissionMode);
          if (saved.permissionMode == 'readonly' && rt.running) await stop();
        } on Object {
          await client.close();
          _notifyNow();
          rethrow;
        }
      }
    }
    _notifyNow();
    return true;
  }

  void _notifyNow() {
    _streamNotifyTimer?.cancel();
    _streamNotifyTimer = null;
    if (!_disposed) notifyListeners();
  }

  void _notifyCoalesced() {
    if (_disposed) return;
    _streamNotifyTimer ??= Timer(const Duration(milliseconds: 90), _notifyNow);
  }

  /// 打开指定故事的专属组件子代理会话；若已有历史 `.jsonl` 会话文件则自动拉起续传并展示历史轮次。
  Future<void> openTarget(TextSceneForgeTarget nextTarget) async {
    if (_disposed) return;
    final story = _readStory(nextTarget.storyId);
    final existingSession = _resolveExistingSessionPath(story, nextTarget);
    final sameStory =
        _target?.storyId == nextTarget.storyId && _runtime != null;
    if (sameStory) {
      _target = nextTarget;
      final rt = _runtime!;
      final sessionChanged =
          existingSession != null &&
          existingSession.isNotEmpty &&
          (rt.chat.sessionFile != existingSession || rt.client == null);
      if (sessionChanged && !rt.running) {
        await reloadCurrentSession();
        return;
      }
      _notifyNow();
      return;
    }

    final gen = ++_openingGeneration;
    await _closeClientOnly();
    if (_disposed || gen != _openingGeneration) return;

    final panelStore = _textAgentStore.panelScope('board', nextTarget.storyId);
    final panelSettings = await panelStore.readSettings();
    final hasChoice = await File(
      p.join(panelStore.root.path, 'settings.json'),
    ).exists();
    final base = hasChoice
        ? panelSettings
        : await _textAgentStore.readSettings();
    if (_disposed || gen != _openingGeneration) return;
    _panelStore = panelStore;
    panelPermission = hasChoice
        ? panelSettings
        : AgentSettings(permissionMode: base.permissionMode);
    _target = nextTarget;

    if (story != null) {
      final preferred = _resolveForgeModel(story);
      if (!preferred.isOfficialNai &&
          preferred.providerId != null &&
          preferred.providerId!.isNotEmpty) {
        _providerId = preferred.providerId!;
        _modelId = preferred.modelId;
      } else {
        final fallback = _readFallbackModel();
        _providerId = fallback.$1;
        _modelId = fallback.$2;
      }
    } else {
      final fallback = _readFallbackModel();
      _providerId = fallback.$1;
      _modelId = fallback.$2;
    }
    _reasoningEffort = null;

    final workspaceDir = await _storage.resolveStoryWorkspaceDir(
      nextTarget.storyId,
    );
    if (_disposed || gen != _openingGeneration) return;

    final workspace = AgentWorkspace(
      id: 'board_agent_${nextTarget.storyId}',
      name: nextTarget.storyTitle,
      directory: workspaceDir,
      createdAt: story?.createdAt ?? DateTime.now(),
    );
    final chat = AgentChat(
      id: 'board_${nextTarget.storyId}',
      workspaceId: workspace.id,
      title: nextTarget.cardTitle?.trim().isNotEmpty == true
          ? nextTarget.cardTitle!.trim()
          : nextTarget.storyTitle,
      createdAt: story?.createdAt ?? DateTime.now(),
      lastActivityAt: story?.updatedAt,
      sessionFile: existingSession,
    );
    final rt = AgentChatRuntime(workspace, chat, const AgentComposerState());
    _attachmentBytes.clear();
    _attachmentPreviews.clear();
    _runtime = rt;
    _notifyNow();

    // 若本故事组件子代理已由主代理或上次工匠会话落盘过独立 .jsonl，自动加载历史记录方便接力微调
    if (existingSession != null &&
        existingSession.isNotEmpty &&
        _providerId.isNotEmpty &&
        _modelId.isNotEmpty &&
        await File(existingSession).exists()) {
      if (_disposed || gen != _openingGeneration) return;
      try {
        await _ensureClient(rt);
      } catch (e) {
        if (!_disposed && identical(_runtime, rt)) {
          rt.error = e.toString();
          rt.starting = false;
          _notifyNow();
        }
      }
    }
  }

  /// 主代理通过 `board_agent(message)` 写入同一 `.jsonl` 后，热重载当前工匠侧栏历史与真实上下文统计。
  Future<void> reloadCurrentSession() async {
    final tgt = _target;
    final rt = _runtime;
    if (_disposed || tgt == null || rt == null || rt.running) return;
    final story = _readStory(tgt.storyId);
    final latestPath = _resolveExistingSessionPath(story, tgt);
    if (latestPath == null ||
        latestPath.isEmpty ||
        _providerId.isEmpty ||
        _modelId.isEmpty ||
        !await File(latestPath).exists()) {
      return;
    }
    final gen = ++_openingGeneration;
    await _closeClientOnly();
    if (_disposed || gen != _openingGeneration || !identical(_runtime, rt)) {
      return;
    }
    rt.chat = rt.chat.copyWith(sessionFile: latestPath);
    try {
      await _ensureClient(rt);
    } catch (e) {
      if (!_disposed && identical(_runtime, rt)) {
        rt.error = e.toString();
        rt.starting = false;
        _notifyNow();
      }
    }
  }

  String? _resolveExistingSessionPath(
    TextStory? story,
    TextSceneForgeTarget tgt,
  ) {
    final storySession = story?.boardAgentSessionFile?.trim() ?? '';
    if (storySession.isNotEmpty) return storySession;
    if (tgt.cardId != null) {
      final cardSession = story?.boardCards
          .where((c) => c.id == tgt.cardId)
          .firstOrNull
          ?.forgeSessionFile
          ?.trim();
      if (cardSession != null && cardSession.isNotEmpty) return cardSession;
    }
    return null;
  }

  /// 退出临时工匠模式并释放 Pi 子进程，彻底回归常规文本 Agent。
  Future<void> closeSession() async {
    _openingGeneration++;
    await _closeClientOnly();
    _attachmentBytes.clear();
    _attachmentPreviews.clear();
    _target = null;
    _runtime = null;
    _notifyNow();
  }

  void updateComposerDraft(String text) {
    final rt = _runtime;
    if (rt == null || rt.composer.text == text) return;
    final prev = rt.composer.text;
    rt.composer = AgentComposerState(
      text: text,
      attachments: rt.composer.attachments,
      pending: rt.composer.pending,
      interrupted: rt.composer.interrupted,
    );
    if (prev.trim().isEmpty != text.trim().isEmpty ||
        prev.isEmpty != text.isEmpty) {
      _notifyNow();
    }
  }

  void saveComposer(String text) {
    final rt = _runtime;
    if (rt == null) return;
    rt.composer = AgentComposerState(
      text: text,
      attachments: rt.composer.attachments,
      pending: rt.composer.pending,
      interrupted: rt.composer.interrupted,
    );
    _notifyNow();
  }

  Future<bool> selectModel(String providerId, String modelId) async {
    if (_providerId == providerId && _modelId == modelId) return true;
    _providerId = providerId;
    _modelId = modelId;
    _reasoningEffort = null;
    if (_runtime != null && !_runtime!.running) {
      await _closeClientOnly();
    }
    _notifyNow();
    return true;
  }

  Future<bool> selectThinking(String? effort) async {
    if (_reasoningEffort == effort) return true;
    _reasoningEffort = effort;
    final client = _runtime?.client;
    if (client != null && !client.isClosed && _runtime?.running != true) {
      try {
        await client.updateSettings(thinkingLevel: effort ?? 'medium');
      } catch (_) {
        await _closeClientOnly();
      }
    }
    _notifyNow();
    return true;
  }

  Future<bool> send({String? overrideText, bool steer = false}) async {
    final rt = _runtime;
    final tgt = _target;
    if (rt == null || tgt == null) return false;
    final rawText = (overrideText ?? rt.composer.text).trim();
    final attachments = overrideText == null
        ? List<AgentAttachment>.from(rt.composer.attachments)
        : const <AgentAttachment>[];
    if (rawText.isEmpty && attachments.isEmpty) return false;
    if (_providerId.isEmpty || _modelId.isEmpty) {
      rt.error = 'Missing third-party model for Board & Scene Craft subagent.';
      _notifyNow();
      return false;
    }

    final snapshotBytes = <String, Uint8List>{
      for (final a in attachments)
        if (_attachmentBytes[a.id] != null) a.id: _attachmentBytes[a.id]!,
    };
    if (overrideText == null) {
      for (final a in attachments) {
        _attachmentBytes.remove(a.id);
        _attachmentPreviews.remove(a.id);
      }
      rt.composer = const AgentComposerState();
    }
    rt.error = null;
    rt.running = true;
    rt.uiRevision++;
    _notifyNow();

    Future<bool> executeSend() async {
      try {
        final client = await _ensureClient(rt);
        if (_disposed || !identical(_runtime, rt)) return false;

        final vision =
            (client.initialState['model'] as Map?)?['vision'] == true;
        final imageParts = <Map<String, dynamic>>[];
        final manifestRows = <Map<String, dynamic>>[];
        for (final a in attachments) {
          var bytes = snapshotBytes[a.id];
          if (bytes == null) {
            final file = File(
              p.join(rt.workspace.directory.path, a.relativePath),
            );
            if (await file.exists()) {
              bytes = await file.readAsBytes();
            }
          }
          if (bytes != null) {
            final dimensions = NaiResolutionAdapter.readImageSize(bytes);
            if (dimensions == null ||
                dimensions.$1 * dimensions.$2 > 64000000) {
              throw const NaiAgentToolError(
                'image_size',
                'Invalid image or more than 64 million pixels',
              );
            }
            if (vision) {
              final visual = await agentAttachmentVisualBytes(
                bytes,
                a.mimeType,
              );
              final optimized = await optimizePromptAssistantImagePartForUpload(
                PromptAssistantImagePart(
                  bytes: visual,
                  mimeType: a.mimeType == 'image/bmp'
                      ? 'image/png'
                      : a.mimeType,
                ),
              );
              if (optimized.bytes.length > promptAssistantImageUploadMaxBytes) {
                throw const NaiAgentToolError(
                  'image_size',
                  'Image exceeds model upload limit',
                );
              }
              imageParts.add({
                'type': 'image',
                'mimeType': optimized.mimeType,
                'data': base64Encode(optimized.bytes),
              });
            }
          }
          manifestRows.add({
            'name': a.name,
            'path': a.relativePath,
            if (a.width != null) 'width': a.width,
            if (a.height != null) 'height': a.height,
          });
        }
        if (!vision && attachments.isNotEmpty) {
          rt.visionNotice = client.visionAccess.skippedAttachmentsNotice(
            attachments.length,
          );
        }

        final focusedBase = (tgt.cardId != null && tgt.cardId!.isNotEmpty)
            ? '[Focused Card: id="${tgt.cardId}", title="${tgt.cardTitle ?? tgt.cardId}"]\n$rawText'
            : rawText;
        final payload =
            '$focusedBase${agentAttachmentManifest(manifestRows, vision: vision)}';
        final response = await client.prompt(
          payload,
          images: imageParts.isEmpty ? null : imageParts,
          steer: steer,
        );
        if (_disposed || !identical(_runtime, rt)) return false;

        _applyState(rt, response);
        _persistSessionFileIfNeeded(tgt, response['sessionFile'] as String?);
        final assistantErr = response['lastAssistantError'];
        if (assistantErr is Map && assistantErr['errorMessage'] is String) {
          final msg = (assistantErr['errorMessage'] as String).trim();
          if (msg.isNotEmpty) rt.error = msg;
        }
        return true;
      } catch (e) {
        if (!_disposed && identical(_runtime, rt)) {
          rt.error = e.toString();
        }
        return false;
      } finally {
        if (!_disposed && identical(_runtime, rt)) {
          rt.running = false;
          rt.starting = false;
          rt.uiRevision++;
          _notifyNow();
        }
      }
    }

    final exclusive = _runExclusive;
    return exclusive != null
        ? exclusive(tgt.storyId, executeSend)
        : executeSend();
  }

  /// 9.5: 在指定历史用户消息节点重新发送（支持切模型后重启宿主并无损分叉原失败分支）。
  Future<bool> resendFrom(String entryId, String text) async {
    final rt = _runtime;
    final tgt = _target;
    final cleaned = text.trim();
    if (rt == null ||
        tgt == null ||
        rt.running ||
        rt.starting ||
        cleaned.isEmpty) {
      return false;
    }
    if (_providerId.isEmpty || _modelId.isEmpty) {
      rt.error = 'Missing third-party model for Board & Scene Craft subagent.';
      _notifyNow();
      return false;
    }

    rt.error = null;
    rt.running = true;
    rt.uiRevision++;
    _notifyNow();

    Future<bool> executeResend() async {
      try {
        final client = await _ensureClient(rt);
        if (_disposed || !identical(_runtime, rt)) return false;

        if (entryId.trim().isNotEmpty) {
          final nav = await client.navigate(entryId.trim());
          if (_disposed || !identical(_runtime, rt)) return false;
          _applyState(rt, nav);
          if (nav['cancelled'] == true) return false;
        }

        final payload =
            (tgt.cardId != null &&
                tgt.cardId!.isNotEmpty &&
                !cleaned.startsWith('[Focused Card:'))
            ? '[Focused Card: id="${tgt.cardId}", title="${tgt.cardTitle ?? tgt.cardId}"]\n$cleaned'
            : cleaned;
        final response = await client.prompt(payload, steer: false);
        if (_disposed || !identical(_runtime, rt)) return false;

        _applyState(rt, response);
        _persistSessionFileIfNeeded(tgt, response['sessionFile'] as String?);
        final assistantErr = response['lastAssistantError'];
        if (assistantErr is Map && assistantErr['errorMessage'] is String) {
          final msg = (assistantErr['errorMessage'] as String).trim();
          if (msg.isNotEmpty) rt.error = msg;
        }
        return true;
      } catch (e) {
        if (!_disposed && identical(_runtime, rt)) {
          rt.error = e.toString();
        }
        return false;
      } finally {
        if (!_disposed && identical(_runtime, rt)) {
          rt.running = false;
          rt.starting = false;
          rt.uiRevision++;
          _notifyNow();
        }
      }
    }

    final exclusive = _runExclusive;
    return exclusive != null
        ? exclusive(tgt.storyId, executeResend)
        : executeResend();
  }

  /// 断点续跑：从当前工匠会话最后一个健康节点（已完成工具结果/用户消息）继续，保留所有已完成步骤。
  Future<bool> retryFromBreakpoint({
    String? entryId,
    String? fallbackText,
  }) async {
    final rt = _runtime;
    final tgt = _target;
    if (rt == null || tgt == null || rt.running || rt.starting) return false;
    if (_providerId.isEmpty || _modelId.isEmpty) {
      rt.error = 'Missing third-party model for Board & Scene Craft subagent.';
      _notifyNow();
      return false;
    }

    rt.error = null;
    rt.running = true;
    rt.uiRevision++;
    _notifyNow();

    String? fallbackReason;
    Future<bool> executeResume() async {
      try {
        final client = await _ensureClient(rt);
        if (_disposed || !identical(_runtime, rt)) return false;

        final response = await client.resume();
        if (_disposed || !identical(_runtime, rt)) return false;

        _applyState(rt, response);
        _persistSessionFileIfNeeded(tgt, response['sessionFile'] as String?);
        final assistantErr = response['lastAssistantError'];
        if (assistantErr is Map && assistantErr['errorMessage'] is String) {
          final msg = (assistantErr['errorMessage'] as String).trim();
          if (msg.isNotEmpty) rt.error = msg;
        }
        if (response['resumed'] == true) return true;
        fallbackReason = response['reason'] as String?;
        return false;
      } catch (e) {
        if (!_disposed && identical(_runtime, rt)) {
          rt.error = e.toString();
        }
        return false;
      } finally {
        if (!_disposed && identical(_runtime, rt)) {
          rt.running = false;
          rt.starting = false;
          rt.uiRevision++;
          _notifyNow();
        }
      }
    }

    final exclusive = _runExclusive;
    final resumed = exclusive != null
        ? await exclusive(tgt.storyId, executeResume)
        : await executeResume();
    if (resumed) return true;
    // 若全新工匠会话尚未写入用户消息即在启动阶段报错，则回退为重发用户消息
    if (fallbackReason == 'empty_branch' || fallbackReason == 'no_user_turn') {
      return regenerate(entryId: entryId, fallbackText: fallbackText);
    }
    return false;
  }

  /// 9.5: 重试最近一条用户消息（常见于上一轮因余额不足/网络超时失败，切完模型后点击「重试」）。
  Future<bool> regenerate({String? entryId, String? fallbackText}) async {
    final rt = _runtime;
    if (rt == null || rt.running || rt.starting) return false;

    String? targetEntryId = entryId?.trim();
    String targetText = (fallbackText ?? '').trim();

    if (targetEntryId != null &&
        targetEntryId.isNotEmpty &&
        targetText.isEmpty) {
      final msg = rt.userMessageForEntry(targetEntryId);
      if (msg != null) {
        targetText = _extractUserMessageText(msg).trim();
      }
    }

    if (targetText.isEmpty || targetEntryId == null || targetEntryId.isEmpty) {
      final lastUser = rt.displayMessages
          .where((m) => m['role'] == 'user')
          .lastOrNull;
      if (lastUser != null) {
        if (targetText.isEmpty) {
          targetText = _extractUserMessageText(lastUser).trim();
        }
        if (targetEntryId == null || targetEntryId.isEmpty) {
          targetEntryId = rt.userEntryIdsByTimestamp[lastUser['timestamp']];
        }
      }
    }

    if (targetText.isEmpty) return false;
    return resendFrom(targetEntryId ?? '', targetText);
  }

  static String _extractUserMessageText(Map<String, dynamic> message) {
    final content = message['content'];
    if (content is String) return content;
    if (content is List) {
      return content
          .whereType<Map>()
          .where((part) => part['type'] == 'text' && part['text'] is String)
          .map((part) => part['text'] as String)
          .join('\n');
    }
    return '';
  }

  Future<void> retryNow(int waitId) async {
    final rt = _runtime;
    final progress = rt?.retryProgress;
    if (rt == null || !rt.running || progress?.waitId != waitId) {
      return;
    }
    rt.retryProgress = (
      attempt: progress!.attempt,
      limit: progress.limit,
      waitId: null,
    );
    rt.uiRevision++;
    _notifyNow();
    await rt.client?.retryNow(waitId);
  }

  Future<bool> stop() async {
    final rt = _runtime;
    final client = rt?.client;
    if (client == null || client.isClosed) return false;
    if (rt?.retryProgress != null) {
      rt!.retryProgress = null;
      rt.uiRevision++;
      _notifyNow();
    }
    try {
      await client.abort();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> refreshUsage() async {
    final rt = _runtime;
    final client = rt?.client;
    if (rt == null || client == null || client.isClosed) return;
    try {
      final snapshot = await client.state();
      if (_disposed || !identical(_runtime, rt)) return;
      _applyState(rt, snapshot);
      _notifyNow();
    } catch (_) {}
  }

  Future<PiHostClient> _ensureClient(AgentChatRuntime rt) async {
    final tgt = _target!;
    final configKey =
        '${tgt.storyId}:$_providerId:$_modelId:${_reasoningEffort ?? ''}';
    if (rt.client != null &&
        !rt.client!.isClosed &&
        _clientConfigKey == configKey) {
      return rt.client!;
    }

    await _closeClientOnly();
    final story = _readStory(tgt.storyId);
    if (story == null) {
      throw StateError('Story no longer exists.');
    }

    rt.starting = true;
    rt.uiRevision++;
    _notifyNow();

    try {
      await _runtimePaths.check();
      final workspaceDir = await _storage.resolveStoryWorkspaceDir(story.id);
      final sessionsDir = await _storage.resolveStorySessionsDir(story.id);
      final textSettings = await _textAgentStore.readSettings();

      File? resumeFile;
      final prevPath =
          _resolveExistingSessionPath(story, tgt) ?? rt.chat.sessionFile;
      if (prevPath != null && prevPath.trim().isNotEmpty) {
        final f = File(prevPath.trim());
        if (await f.exists()) resumeFile = f;
      }

      String? resolvedSessionFile = resumeFile?.path;
      final systemPrompt = TextSceneForgeService.buildBoardAgentSystemPrompt(
        story: story,
        focusedCardId: tgt.cardId,
        focusedCardTitle: tgt.cardTitle,
      );

      final client = await _sessionStarter(
        providerId: _providerId,
        modelId: _modelId,
        workspaceId: 'board_agent_${story.id}',
        chatId: rt.chat.id,
        workspace: workspaceDir,
        data: _textAgentStore.root,
        sessionDirectory: sessionsDir,
        sessionFile: resumeFile,
        sessionName: 'Board: ${story.title}',
        reasoningEffort: _reasoningEffort,
        permissionMode: panelPermission.permissionMode,
        cacheWarming: textSettings.cacheWarming,
        nextSuggestion: false,
        autoCompactionEnabled: true,
        agentProfile: 'board_agent',
        executeDomainTool: (name, params, toolCancel) async {
          toolCancel.check();
          return TextSceneForgeService.executeBoardAgentTool(
            toolName: name,
            params: params,
            storyId: story.id,
            readStory: _readStory,
            upsertBoardCard: _upsertBoardCard,
            removeBoardCard: _removeBoardCard,
            reorderBoardCards: _reorderBoardCards,
            boardSessionFile: resolvedSessionFile,
          );
        },
        domainToolNames: const [],
        extraToolNames: const [],
        nodeExecutable: _runtimePaths.node,
        hostScript: _runtimePaths.host,
        systemPrompt: systemPrompt,
        extensionPaths: const [],
        packages: const {},
        prompts: const {},
        skills: const {},
        mcp: const {'mcpServers': {}, 'builtinEnabled': false},
      );

      if (_disposed || !identical(_runtime, rt)) {
        await client.close();
        throw StateError('Board Agent session closed while starting.');
      }

      rt.client = client;
      _clientConfigKey = configKey;
      final initSession = (client.initialState['sessionFile'] as String?)
          ?.trim();
      if (initSession != null && initSession.isNotEmpty) {
        resolvedSessionFile = initSession;
        rt.chat = rt.chat.copyWith(sessionFile: initSession);
        _persistSessionFileIfNeeded(tgt, initSession);
      }
      _applyState(rt, client.initialState);
      rt.subscription = client.events.listen(
        (envelope) => _onEvent(rt, envelope),
      );
      return client;
    } finally {
      if (!_disposed && identical(_runtime, rt)) {
        rt.starting = false;
        rt.uiRevision++;
        _notifyNow();
      }
    }
  }

  void _persistSessionFileIfNeeded(
    TextSceneForgeTarget tgt,
    String? sessionFile,
  ) {
    final cleaned = sessionFile?.trim() ?? '';
    if (cleaned.isEmpty) return;
    final story = _readStory(tgt.storyId);
    if (story == null || story.boardAgentSessionFile == cleaned) {
      return;
    }
    _setBoardAgentSessionFile(story.id, cleaned);
  }

  void _applyState(AgentChatRuntime rt, Map<String, dynamic> state) {
    // 8.3: Pi 宿主分页模式下，所有已落盘对话历史位于 `historyMessages`，`messages` 仅含未落盘流式增量
    final rawHistory = state['historyMessages'];
    if (rawHistory is List) {
      rt.historyMessages = [
        for (final item in rawHistory)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    }
    if (state['historyOffset'] is num) {
      rt.historyOffset = (state['historyOffset'] as num).toInt();
    }
    if (state['historyUserOffset'] is num) {
      rt.historyUserOffset = (state['historyUserOffset'] as num).toInt();
    }
    if (state.containsKey('historyCursor')) {
      rt.historyCursor = state['historyCursor'] as String?;
    }
    final rawMessages = state['messages'];
    if (rawMessages is List) {
      rt.messages = [
        for (final item in rawMessages)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    }
    final rawEntries = state['entries'];
    if (rawEntries is List) {
      rt.entries = [
        for (final item in rawEntries)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    }
    final rawUserEntries = state['userMessages'];
    if (rawUserEntries is List) {
      rt.userEntries = [
        for (final item in rawUserEntries)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    }
    if (state['stats'] is Map) {
      rt.stats = Map<String, dynamic>.from(state['stats'] as Map);
    }
    if (state['context'] is Map) {
      rt.context = Map<String, dynamic>.from(state['context'] as Map);
    }
    if (state['cacheWarming'] is Map) {
      rt.cacheWarming = Map<String, dynamic>.from(state['cacheWarming'] as Map);
    }
    rt.uiRevision++;
  }

  static Object _messageKey(Map<String, dynamic> m) =>
      (m['role'], m['timestamp'], m['toolCallId']);

  void _onEvent(AgentChatRuntime rt, Map<String, dynamic> envelope) {
    if (_disposed || !identical(_runtime, rt)) return;
    rt.recordActivityEvent(envelope);
    rt.uiRevision++;
    if (envelope['type'] == 'usage') {
      if (envelope['stats'] is Map) {
        rt.stats = Map<String, dynamic>.from(envelope['stats'] as Map);
      }
      if (envelope['context'] is Map) {
        rt.context = Map<String, dynamic>.from(envelope['context'] as Map);
      }
      if (envelope['cacheWarming'] is Map) {
        rt.cacheWarming = Map<String, dynamic>.from(
          envelope['cacheWarming'] as Map,
        );
      }
    }
    if (envelope['waitingForSlot'] case final bool waiting) {
      rt.waitingForSlot = waiting;
    }
    if (envelope['type'] == 'resume_started') {
      _applyState(rt, envelope);
      _notifyNow();
      return;
    }
    if (envelope['type'] == 'closed') {
      rt.running = false;
      rt.waitingForSlot = false;
      _notifyNow();
      return;
    }
    final event = envelope['event'] as Map?;
    if (event != null) {
      rt.recordRetryEvent(event);
      final type = event['type'];
      if (type == 'message_start' && event['message'] is Map) {
        final msg = Map<String, dynamic>.from(event['message'] as Map);
        rt.messages = [...rt.messages, msg];
      } else if ((type == 'message_update' || type == 'message_end') &&
          event['message'] is Map) {
        final msg = Map<String, dynamic>.from(event['message'] as Map);
        final key = _messageKey(msg);
        final idx = rt.messages.lastIndexWhere((m) => _messageKey(m) == key);
        if (idx >= 0) {
          rt.messages = [
            for (var i = 0; i < rt.messages.length; i++)
              i == idx ? msg : rt.messages[i],
          ];
        } else {
          rt.messages = [...rt.messages, msg];
        }
      } else if ((type == 'tool_execution_start' ||
              type == 'tool_execution_update' ||
              type == 'tool_execution_end') &&
          event['toolCallId'] is String) {
        final id = event['toolCallId'] as String;
        rt.tools[id] = {...?rt.tools[id], ...Map<String, dynamic>.from(event)};
      }
    }

    final delta = event?['assistantMessageEvent'] as Map?;
    if (event?['type'] == 'message_update' &&
        const {
          'thinking_delta',
          'text_delta',
          'toolcall_delta',
        }.contains(delta?['type'])) {
      _notifyCoalesced();
    } else {
      _notifyNow();
    }
  }

  Future<void> _closeClientOnly() async {
    final rt = _runtime;
    _clientConfigKey = null;
    if (rt == null) return;
    final sub = rt.subscription;
    rt.subscription = null;
    await sub?.cancel();
    final client = rt.client;
    rt.client = null;
    if (client != null && !client.isClosed) {
      await client.close();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _streamNotifyTimer?.cancel();
    unawaited(_sessionUpdatesSub?.cancel());
    unawaited(_closeClientOnly());
    super.dispose();
  }
}

/// 隔离故事级组件子代理侧栏会话控制器 Provider：自动响应 [textSceneForgeTargetProvider] 的进入/切换/退出。
final textSceneForgeSessionProvider =
    ChangeNotifierProvider<TextSceneForgeSessionController>((ref) {
      final ctrl = TextSceneForgeSessionController(
        storage: ref.read(textStudioStorageServiceProvider),
        textAgentStore: ref.read(textAgentWorkspaceStoreProvider),
        runtimePaths: ref.read(naiAgentRuntimePathsProvider),
        sessionStarter: ref.read(naiAgentSessionStarterProvider),
        readStory: (id) => ref
            .read(textStudioControllerProvider)
            .stories
            .where((s) => s.id == id)
            .firstOrNull,
        resolveForgeModel: (story) => ref
            .read(textStudioControllerProvider.notifier)
            .resolveSceneForgeModelOption(story),
        upsertBoardCard: (storyId, card, {position, afterId}) => ref
            .read(textStudioControllerProvider.notifier)
            .upsertBoardCard(
              card,
              storyId: storyId,
              position: position,
              afterId: afterId,
            ),
        removeBoardCard: (storyId, cardId) => ref
            .read(textStudioControllerProvider.notifier)
            .removeBoardCard(cardId, storyId: storyId),
        reorderBoardCards: (storyId, orderedIds) => ref
            .read(textStudioControllerProvider.notifier)
            .reorderBoardCards(orderedIds, storyId: storyId),
        setBoardAgentSessionFile: (storyId, sessionFile) => ref
            .read(textStudioControllerProvider.notifier)
            .setBoardAgentSessionFile(storyId, sessionFile),
        sessionUpdates: ref.read(textSceneForgeServiceProvider).sessionUpdates,
        runExclusive: ref.read(textSceneForgeServiceProvider).runExclusive,
        readFallbackModel: () {
          final textSettings = ref
              .read(textAgentUiPreferencesProvider)
              .settings;
          if (textSettings.providerId.isNotEmpty &&
              textSettings.modelId.isNotEmpty) {
            return (textSettings.providerId, textSettings.modelId);
          }
          final imageSettings = ref
              .read(naiAgentUiPreferencesProvider)
              .settings;
          if (imageSettings.providerId.isNotEmpty &&
              imageSettings.modelId.isNotEmpty) {
            return (imageSettings.providerId, imageSettings.modelId);
          }
          final config = ref.read(promptAssistantConfigProvider);
          for (final p in config.providers.where((p) => p.enabled)) {
            final m = config.models
                .where(
                  (m) =>
                      m.providerId == p.id &&
                      !m.isPlaceholder &&
                      m.supportsTools != false,
                )
                .firstOrNull;
            if (m != null) return (p.id, m.name);
          }
          return ('', '');
        },
      );

      final initialTarget = ref.read(textSceneForgeTargetProvider);
      if (initialTarget != null) {
        unawaited(ctrl.openTarget(initialTarget));
      }

      ref.listen<TextSceneForgeTarget?>(textSceneForgeTargetProvider, (
        prev,
        next,
      ) {
        if (next == null) {
          unawaited(ctrl.closeSession());
        } else {
          unawaited(ctrl.openTarget(next));
        }
      });

      return ctrl;
    });
