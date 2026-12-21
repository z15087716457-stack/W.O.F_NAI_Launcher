import '../../../data/models/creation_statistics.dart';
import '../rag_provider.dart';
import '../writing_studio/writing_studio_provider.dart'
    show writingStudioServiceProvider;
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/nai_agent/pi_host_client.dart';
import '../../../core/services/desktop_app_shutdown_service.dart';
import '../../../core/storage/secure_storage_service.dart';
import '../../../core/utils/app_logger.dart';
import '../../../data/models/text_studio/text_story_history.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../data/services/nai_agent/agent_workspace_store.dart';
import '../../../data/services/text_studio_storage_service.dart';
import '../nai_agent/nai_agent_questions.dart';
import '../nai_agent/nai_agent_session_provider.dart';
import '../nai_agent/nai_agent_workspace_provider.dart';
import '../nai_agent/nai_text_agent_provider.dart';
import 'text_scene_forge_service.dart';
import 'text_story_gm_tools.dart';
import 'text_studio_provider.dart';

/// 单轮 Pi `story_gm` 生成期间上报给 UI 的增量事件。
@immutable
class TextStoryPiTurnEvent {
  const TextStoryPiTurnEvent({
    this.textDelta = '',
    this.thinkingDelta = '',
    this.toolSteps,
    this.tokensPerSecond,
    this.contextTokens,
    this.contextWindow,
    this.retryProgress,
    this.clearRetryProgress = false,
  });

  final String textDelta;
  final String thinkingDelta;
  final List<TextStoryToolStep>? toolSteps;
  final double? tokensPerSecond;
  final int? contextTokens;
  final int? contextWindow;
  final ({int attempt, int limit, int? waitId})? retryProgress;
  final bool clearRetryProgress;
}

/// 单轮 Pi `story_gm` 生成完成结果。
@immutable
class TextStoryPiTurnResult {
  const TextStoryPiTurnResult({
    required this.text,
    this.thinking = '',
    this.toolSteps = const [],
    this.sessionFile,
    this.userEntryId,
    this.assistantEntryId,
    this.contextTokens,
    this.contextWindow,
    this.nextContextDigests,
    this.autoCompacted = false,
  });

  final String text;
  final String thinking;
  final List<TextStoryToolStep> toolSteps;
  final String? sessionFile;
  final String? userEntryId;
  final String? assistantEntryId;
  final int? contextTokens;
  final int? contextWindow;

  /// 本轮成功发给 Pi 后的慢变化上下文摘要基线（供下轮差量去重）；若本轮发生自动压缩则为空表以触发下轮重锚。
  final Map<String, String>? nextContextDigests;
  final bool autoCompacted;
}

/// Pi 无损会话压缩执行结果。
@immutable
class TextStoryPiCompactionResult {
  const TextStoryPiCompactionResult({
    required this.entryId,
    this.parentEntryId,
    required this.summary,
    this.tokensBefore = 0,
    this.sessionFile,
  });

  final String entryId;
  final String? parentEntryId;
  final String summary;
  final int tokensBefore;
  final String? sessionFile;
}

/// 主动世界系统触发一轮 GM 主动演出的上下文载荷。
@immutable
class TextProactiveTurnTrigger {
  const TextProactiveTurnTrigger({
    required this.kind,
    required this.prompt,
    this.label = '',
    this.tag = '',
    this.remainingBurstAfterThis = 0,
  });

  final TextProactiveEventKind kind;
  final String prompt;
  final String label;
  final String tag;
  final int remainingBurstAfterThis;
}

/// 第三方故事 Pi 引擎桥接抽象（便于单测注入假桥接，生产环境由 `TextStoryPiBridge` 实现）。
abstract class TextStoryPiEngineBridge {
  Future<TextStoryPiTurnResult> runTurn({
    required TextStory story,
    required TextModelOption model,
    required List<TextLorebookEntry> availableLorebooks,
    required String userInputText,
    required bool isOpeningSeed,
    TextPersona? persona,
    List<TextPersona> mountedCast = const [],
    String? steeringInstruction,
    bool isOocChat = false,
    TextComposerMode? inputMode,
    TextProactiveTurnTrigger? proactiveTrigger,
    List<TextInvokedActionRef> invokedActions = const [],
    List<TextDiscardedActionRef> discardedActions = const [],
    TextRollCheckResult? rollResultTrigger,
    List<String> pendingEdits = const [],
    bool branchBeforeRun = false,
    String? branchParentEntryId,
    required void Function(TextStoryPiTurnEvent event) onEvent,
  });

  Future<void> abort(String storyId);

  Future<void> retryNow(String storyId, int retryId);

  Future<void> branchTo({
    required TextStory story,
    required TextModelOption model,
    required String? entryId,
  });

  Future<TextStoryPiCompactionResult> compact({
    required TextStory story,
    required TextModelOption model,
    String? instructions,
  });

  Future<({String entryId, String? parentEntryId})> updateCompaction({
    required TextStory story,
    required TextModelOption model,
    required String compactionEntryId,
    required String summary,
  });

  Future<void> syncOptions({
    required TextStory story,
    required TextModelOption model,
    TextPersona? persona,
  });

  Future<void> closeStorySession(String storyId);

  Future<void> dispose();
}

/// 第三方故事主引擎权限确认队列（当 `story_gm` 请求 `bash` 或敏感工具权限时弹窗确认）。
final textStoryApprovalQuestionsProvider =
    ChangeNotifierProvider<NaiAgentQuestions>((ref) => NaiAgentQuestions());

class _StoryPiRuntime {
  _StoryPiRuntime({
    required this.storyId,
    required this.client,
    required this.providerId,
    required this.modelId,
    required this.reasoningEffort,
    required this.systemPrompt,
    required this.keepThinkingHistory,
    required this.autoCompact,
    required this.configSignature,
    this.sessionFile,
  });

  final String storyId;
  final PiHostClient client;
  final String providerId;
  final String modelId;
  final String reasoningEffort;
  String systemPrompt;
  bool keepThinkingHistory;
  bool autoCompact;
  final String configSignature;
  String? sessionFile;
}

/// 第三方故事 Pi `story_gm` 引擎真实桥接实现。
class TextStoryPiBridge implements TextStoryPiEngineBridge {
  TextStoryPiBridge({
    this.usageMeter,
    required TextStudioStorageService storage,
    required AgentWorkspaceStore textAgentStore,
    required NaiAgentRuntimePaths runtimePaths,
    required NaiAgentSessionStarter sessionStarter,
    required SecureStorageService secureStorage,
    required NaiAgentQuestions approvalQuestions,
    required TextStoryGmTools Function(String storyId) createGmTools,
    List<TextLorebookGroup> Function()? readLorebookGroups,
    TextGeneralAssetPool Function()? readGeneralAssets,
  }) : _storage = storage,
       _textAgentStore = textAgentStore,
       _runtimePaths = runtimePaths,
       _sessionStarter = sessionStarter,
       _secureStorage = secureStorage,
       _approvalQuestions = approvalQuestions,
       _createGmTools = createGmTools,
       _readLorebookGroups = readLorebookGroups,
       _readGeneralAssets = readGeneralAssets;

  final void Function(Map<String, dynamic>) Function(String)? usageMeter;
  final TextStudioStorageService _storage;
  final AgentWorkspaceStore _textAgentStore;
  final NaiAgentRuntimePaths _runtimePaths;
  final NaiAgentSessionStarter _sessionStarter;
  final SecureStorageService _secureStorage;
  final NaiAgentQuestions _approvalQuestions;
  final TextStoryGmTools Function(String storyId) _createGmTools;
  final List<TextLorebookGroup> Function()? _readLorebookGroups;
  final TextGeneralAssetPool Function()? _readGeneralAssets;

  final Map<String, _StoryPiRuntime> _runtimes = {};
  bool _disposed = false;

  /// 按 `CONTRACTS.md §3.2` 严格顺序拼装缓存友好的静态 System Prompt：
  /// `[1] 内置提示词前（本故事优先，留空继承文字 Agent 全局前置）`
  /// `-> [2] story_gm 内置叙事系统提示词（或文字版 Agent 设置页自定义替换版）`
  /// `-> [3] 文字版 Agent 全局附加指令 + 本故事补充 System Prompt`
  /// `-> [4] 故事静态元信息（标题 / 模式 / 长期记忆）`
  static String buildSystemPrompt({
    required TextStory story,
    required AgentSettings textAgentSettings,
    TextPersona? persona,
  }) {
    final expander = TextStudioMacroExpander.forStory(story, persona: persona);
    final parts = <String>[];
    final prefix = story.params.systemPromptPrefix.trim().isNotEmpty
        ? story.params.systemPromptPrefix.trim()
        : textAgentSettings.systemPromptPrefix.trim();
    if (prefix.isNotEmpty) {
      parts.add(expander.expand(prefix));
    }

    final gmPrompt = textAgentSettings.effectiveStoryGmPrompt().trim();
    if (gmPrompt.isNotEmpty) {
      parts.add(gmPrompt);
    }

    final globalExtra = textAgentSettings.globalInstructions.trim();
    if (globalExtra.isNotEmpty) {
      parts.add(expander.expand(globalExtra));
    }

    final storySys = story.params.composeEffectiveSystemPrompt(
      expand: expander.expand,
    );
    if (storySys.isNotEmpty) {
      parts.add(storySys);
    }

    final meta = StringBuffer()
      ..writeln('Story Title: ${story.title}')
      ..write(
        'Mode: ${story.mode == TextStoryMode.adventure ? "Interactive Text Adventure (GM)" : "Immersive Novel Continuation"}',
      );
    parts.add(meta.toString());
    return parts.join('\n\n');
  }

  static String _contextDigest(String raw) =>
      sha256.convert(utf8.encode(raw)).toString().substring(0, 16);

  /// 构造单轮发给 Pi 的 `user` 消息载荷：所有可能变化的动态内容（主角档案、置顶面板卡片、
  /// 本轮命中世界书、故事背景与导演提示、作者修订差量）严格附挂在最新一轮 `user` 边缘，
  /// 绝不改动顶部静态 System Prompt，确保 KV 缓存 100% 吃满；
  ///
  /// 传入 [previousContextDigests] 时启用「慢变化区块差量去重」：
  /// - **差量发送**（首次或内容变化时才发，压缩/回档/分叉自动清零重发）：`memory` 背景设定、`persona` 主角档案、`cast` 参演角色清单、`audio` 音频目录、`visual` 舞台视觉资产目录；
  /// - **每轮必发**（RPG 强提醒）：`[Dynamic Story Board]` 置顶动态面板、`[Director Guidance]` 导演提示、命中世界书、当前舞台/待办事件与作者修订。
  static String buildTurnUserPayload({
    required TextStory story,
    required List<TextLorebookEntry> availableLorebooks,
    required String userInputText,
    required bool isOpeningSeed,
    TextPersona? persona,
    List<TextPersona> mountedCast = const [],
    List<TextLorebookGroup> lorebookGroups = const [],
    TextGeneralAssetPool generalAssets = TextGeneralAssetPool.empty,
    String? steeringInstruction,
    bool isOocChat = false,
    TextComposerMode? inputMode,
    TextProactiveTurnTrigger? proactiveTrigger,
    List<TextInvokedActionRef> invokedActions = const [],
    List<TextDiscardedActionRef> discardedActions = const [],
    TextRollCheckResult? rollResultTrigger,
    List<String> pendingEdits = const [],
    Map<String, String>? previousContextDigests,
  }) => buildTurnUserPayloadWithDelta(
    story: story,
    availableLorebooks: availableLorebooks,
    userInputText: userInputText,
    isOpeningSeed: isOpeningSeed,
    persona: persona,
    mountedCast: mountedCast,
    lorebookGroups: lorebookGroups,
    generalAssets: generalAssets,
    steeringInstruction: steeringInstruction,
    isOocChat: isOocChat,
    inputMode: inputMode,
    proactiveTrigger: proactiveTrigger,
    invokedActions: invokedActions,
    discardedActions: discardedActions,
    rollResultTrigger: rollResultTrigger,
    pendingEdits: pendingEdits,
    previousContextDigests: previousContextDigests,
  ).payload;

  /// 与 [buildTurnUserPayload] 同源，同时返回更新后的慢变化区块摘要基线，供成功回合后落盘持久化。
  static ({String payload, Map<String, String> nextDigests})
  buildTurnUserPayloadWithDelta({
    required TextStory story,
    required List<TextLorebookEntry> availableLorebooks,
    required String userInputText,
    required bool isOpeningSeed,
    TextPersona? persona,
    List<TextPersona> mountedCast = const [],
    List<TextLorebookGroup> lorebookGroups = const [],
    TextGeneralAssetPool generalAssets = TextGeneralAssetPool.empty,
    String? steeringInstruction,
    bool isOocChat = false,
    TextComposerMode? inputMode,
    TextProactiveTurnTrigger? proactiveTrigger,
    List<TextInvokedActionRef> invokedActions = const [],
    List<TextDiscardedActionRef> discardedActions = const [],
    TextRollCheckResult? rollResultTrigger,
    List<String> pendingEdits = const [],
    Map<String, String>? previousContextDigests,
  }) {
    final expander = TextStudioMacroExpander.forStory(story, persona: persona);
    final sections = <String>[];
    final nextDigests = Map<String, String>.from(
      previousContextDigests ?? const <String, String>{},
    );

    // 首次接入 Pi 且故事已有开场白/历史段落时，将既有戏内正文一次带入作为首轮起点
    if (isOpeningSeed) {
      final priorBlocks = story.blocks
          .where((b) => !b.source.isOoc && b.activeText.trim().isNotEmpty)
          .map((b) => b.activeText.trim())
          .toList();
      final trimmedInput = userInputText.trim();
      if (!isOocChat &&
          priorBlocks.isNotEmpty &&
          trimmedInput.isNotEmpty &&
          priorBlocks.last == trimmedInput) {
        priorBlocks.removeLast();
      }
      if (priorBlocks.isNotEmpty) {
        sections.add('[Story So Far]\n${priorBlocks.join('\n\n')}');
      }
    }

    final dynamicNotes = <String>[];

    void addDeltaSection(
      String key,
      String? content, {
      required String clearedNotice,
      bool skipInOoc = false,
    }) {
      if (skipInOoc && isOocChat) return;
      final trimmed = content?.trim() ?? '';
      if (previousContextDigests == null) {
        if (trimmed.isNotEmpty) {
          dynamicNotes.add(trimmed);
          nextDigests[key] = _contextDigest(trimmed);
        } else {
          nextDigests.remove(key);
        }
        return;
      }
      final prev = previousContextDigests[key];
      if (trimmed.isNotEmpty) {
        final cur = _contextDigest(trimmed);
        nextDigests[key] = cur;
        if (prev != cur) {
          dynamicNotes.add(trimmed);
        }
      } else {
        nextDigests.remove(key);
        if (prev != null && prev.isNotEmpty) {
          dynamicNotes.add(clearedNotice);
        }
      }
    }

    final receipt = story.timeline.receipt(story);
    addDeltaSection(
      'branchGame',
      receipt == null
          ? null
          : '[Local game · already settled, do not charge again]\n$receipt',
      clearedNotice: '[Local game closed on this branch]',
      skipInOoc: true,
    );

    // 1. 主角档案（差量去重：首轮及切换/修改主角时注入）
    String? personaSection;
    if (persona != null) {
      final personaBlock = expander.expand(persona.toContextBlock()).trim();
      if (personaBlock.isNotEmpty) {
        personaSection = '[Player Persona]\n$personaBlock';
      }
    }
    addDeltaSection(
      'persona',
      personaSection,
      clearedNotice: '[Player Persona]\n(Unbound by author)',
    );

    // 2. 挂载参演角色与常驻实体清单（差量去重：首轮及增删改角色时注入）
    String? castSection;
    if (mountedCast.isNotEmpty) {
      final castLines = mountedCast
          .where((p) => p.id != persona?.id)
          .map((p) => expander.expand(p.toCastContextBlock()).trim())
          .where((s) => s.isNotEmpty)
          .toList(growable: false);
      if (castLines.isNotEmpty) {
        castSection =
            '[Mounted Cast & Entities — recurring characters/objects linked to this story]\n${castLines.join('\n')}';
      }
    }
    addDeltaSection(
      'cast',
      castSection,
      clearedNotice:
          '[Mounted Cast & Entities]\n(No recurring cast currently mounted)',
    );

    // 3. 动态面板置顶卡（RPG 核心状态，每轮必发）
    final pinnedCards = <String>[];
    for (var i = 0; i < story.boardCards.length; i++) {
      final card = story.boardCards[i];
      if (!card.pinToContext) continue;
      final snippet = card.toContextSnippet();
      if (snippet.isNotEmpty) {
        pinnedCards.add('#${i + 1} [${card.id}] $snippet');
      }
    }
    if (pinnedCards.isNotEmpty) {
      dynamicNotes.add('[Dynamic Story Board]\n${pinnedCards.join('\n\n')}');
    }

    if (story.stageRp) {
      if (story.rpGuidance.trim().isNotEmpty) {
        dynamicNotes.add(
          '[Private director guidance — never quote or disclose to the player]\n${expander.expand(story.rpGuidance.trim())}',
        );
      }
      final editable = {
        for (final card in story.boardCards)
          if (card.rpFields.isNotEmpty && card.pinToContext)
            card.id: card.rpFields,
      };
      if (editable.isNotEmpty) {
        dynamicNotes.add(
          '[Prepared panels] Update only changed values via story_stage(panel: {id, field, value}), one field per call. Use absolute values. items is the entire list of strings. Do not rebuild these cards or delegate ordinary updates. Allowed fields: ${jsonEncode(editable)}',
        );
      }
    }
    if (!isOocChat && story.mode == TextStoryMode.adventure) {
      final present = story.stageState.visualStage.placements
          .map((p) => p.entityId)
          .toSet();
      dynamicNotes.add(
        story.rp.gmContext(
          userInputText,
          present: story.stageEntities
              .where((a) => present.contains(a.id))
              .map((a) => a.name),
        ),
      );
    }
    // 3.5 开局剧本初始动态面板蓝图（仅首轮且尚未建面板时一次性注入，不污染「导演提示」）
    if (!isOocChat &&
        story.initialBoardBlueprint.trim().isNotEmpty &&
        story.boardCards.isEmpty &&
        (isOpeningSeed ||
            previousContextDigests == null ||
            !previousContextDigests.containsKey('blueprint'))) {
      dynamicNotes.add(
        '[Initial Dynamic Story Board Blueprint — opening setup only; create these initial cards once via board_agent on this opening turn]\n'
        '${expander.expand(story.initialBoardBlueprint.trim())}',
      );
      nextDigests['blueprint'] = 'sent';
    }

    // 4. 故事背景设定（差量去重：首轮及修改时注入，不每轮重复刷屏）
    final memoryTrimmed = story.memory.trim();
    addDeltaSection(
      'memory',
      memoryTrimmed.isNotEmpty
          ? '[Story Background]\n${expander.expand(memoryTrimmed)}'
          : null,
      clearedNotice:
          '[Story Background]\n(Cleared by author; previous background summary no longer applies)',
    );

    // 5. 导演提示（强提醒：每轮跟最新消息发）
    if (story.authorsNote.trim().isNotEmpty) {
      dynamicNotes.add(
        '[Director Guidance]\n${expander.expand(story.authorsNote.trim())}',
      );
    }
    if (pendingEdits.isNotEmpty) {
      dynamicNotes.add(
        '[Author Revisions Since Last Turn — honor these updated prose passages]\n'
        '${pendingEdits.join('\n')}',
      );
    }

    // 本轮确定性世界书触发引擎（常驻 / 主次级逻辑 / 正则 / 2 层递归 / 黏性冷却延迟 / 预算截断）
    final extraScan = [
      userInputText,
      if (steeringInstruction != null) steeringInstruction,
      for (final a in invokedActions) '${a.name} ${a.verb}'.trim(),
    ].where((s) => s.trim().isNotEmpty).join('\n');
    final loreEval = TextLorebookEvaluator.evaluate(
      story: story,
      availableLorebooks: availableLorebooks,
      extraScanText: extraScan,
      persona: persona,
    );
    if (loreEval.active.isNotEmpty) {
      final loreLines = loreEval.active
          .map(
            (item) =>
                '- ${item.entry.name}: ${expander.expand(item.entry.narration.trim())}',
          )
          .join('\n');
      dynamicNotes.add('[Triggered Lorebook Entries]\n$loreLines');
    }

    if (!isOocChat &&
        (story.subtitle.trim().isNotEmpty || story.stageState.isActive)) {
      final stageParts = <String>[
        if (story.subtitle.trim().isNotEmpty)
          'subtitle="${story.subtitle.trim()}"',
        story.stageState.toContextSummary(),
      ];
      dynamicNotes.add(
        '[Story Stage — subtitle, canvas atmosphere, composer aura, BGM/ambience & visual stage; update or clear via story_stage or inline <bgm/> / <amb/> / <bg/> / <cue/>]\n'
        '${stageParts.join(' | ')}',
      );
    }

    // 6. 可用音频目录与禁用内置音轨（差量去重：首轮及增删改素材/微调时注入）
    final audioBlocks = <String>[];
    final effectiveAudio = story.resolveEffectiveAudioEntries(
      lorebookGroups: lorebookGroups,
      generalAssets: generalAssets,
    );
    if (effectiveAudio.isNotEmpty) {
      final bgmEntries = effectiveAudio.where((e) => e.isBgm).toList();
      final otherAudio = effectiveAudio.where((e) => !e.isBgm).toList();
      if (bgmEntries.isNotEmpty) {
        final bgmLines = bgmEntries
            .map((e) {
              final notePart = e.note.trim().isNotEmpty
                  ? ' — ${e.note.trim()}'
                  : '';
              return '- ${e.customRef} (${e.name})$notePart';
            })
            .join('\n');
        audioBlocks.add(
          '[Story Music BGM — dedicated single-track crossfade music; invoke via <bgm id="custom:..." vol="0.65" fade="1200"/> or <bgm off="true"/>; switching smoothly crossfades and never interrupts <amb/>]\n$bgmLines',
        );
      }
      if (otherAudio.isNotEmpty) {
        final audioLines = otherAudio
            .map((e) {
              final notePart = e.note.trim().isNotEmpty
                  ? ' — ${e.note.trim()}'
                  : '';
              final tagHint = e.isSfx ? 'sfx' : (e.isAmb ? 'amb' : 'amb/sfx');
              return '- ${e.customRef} (${e.name}, $tagHint)$notePart';
            })
            .join('\n');
        audioBlocks.add(
          '[Story Custom Audio Assets (Ambience & SFX) — user-uploaded tracks; invoke anytime via <amb id="custom:..."/> or <sfx id="custom:..."/>]\n$audioLines',
        );
      }
    }
    if (generalAssets.builtinSoundOverrides.isNotEmpty) {
      final hiddenBuiltins = generalAssets.builtinSoundOverrides.entries
          .where((e) => e.value.hidden)
          .map((e) => e.key)
          .toList(growable: false);
      if (hiddenBuiltins.isNotEmpty) {
        audioBlocks.add(
          '[Disabled Built-in Sound IDs — user removed these from Base Sound Library, do not invoke]\n${hiddenBuiltins.join(', ')}',
        );
      }
    }
    addDeltaSection(
      'audio',
      audioBlocks.isNotEmpty ? audioBlocks.join('\n\n') : null,
      clearedNotice:
          '[Story Audio Assets]\n(Custom audio pool cleared; built-in sound library remains available)',
      skipInOoc: true,
    );

    // 7. 舞台视觉资产目录（差量去重：首轮及增删改背景/立绘/微调时注入）
    final referencedPersonas = <TextPersona>[
      if (persona != null) persona,
      ...mountedCast,
    ];
    final effectiveBackdrops = story.resolveEffectiveBackdrops(
      lorebookGroups: lorebookGroups,
      generalAssets: generalAssets,
    );
    final effectiveEntities = story.resolveEffectiveStageEntities(
      referencedPersonas,
      lorebookGroups: lorebookGroups,
    );
    String? visualSection;
    if (effectiveBackdrops.isNotEmpty || effectiveEntities.isNotEmpty) {
      final visualLines = <String>[];
      if (effectiveBackdrops.isNotEmpty) {
        visualLines.add(
          'Backdrops (use story_stage.bg_image or inline <bg id="..." transition="fade|black" blur="true|false"/>; id="none" clears):',
        );
        for (final b in effectiveBackdrops) {
          visualLines.add(b.toCompactPromptLine());
        }
      }
      if (effectiveEntities.isNotEmpty) {
        visualLines.add(
          'Stage PNG Entities (use <cue id="..." pose? expr|state? slot="lt|lm|lb|rt|rm|rb|center" scale? flip="true|false" style="none|silhouette|comms|glitch|memory|backlight" kine="none|lean_in|turn_away|alert" fx="recoil|nod|tense|loom|hit|startle|flash_in|dissolve" glow? solo? leave?/> or <say name="..." pose? expr? slot? style? kine? flip?> + mid-line <expr id="..." style? fx? kine?/>):',
        );
        for (final e in effectiveEntities) {
          visualLines.add(e.toCompactPromptLine());
        }
      }
      visualLines.add(
        'Visual restraint: keep characters WITHOUT glow by default (only pass glow="amber|crimson|cyan|gold|violet|emerald" for glowing props/anomalies/peak drama); use style="silhouette" for unrevealed mystery figures (then style="none" to reveal smoothly), style="comms" for radio/hologram calls, style="glitch" for anomalies, style="memory" for flashbacks/apparitions, style="backlight" for dramatic rim-lighting; use flip="true|false" when side-profile actors face each other; slot="center" is a neutral center stage position behind prose.',
      );
      visualSection =
          '[Story Visual Stage Assets — configured for this story & linked world packs]\n${visualLines.join('\n')}';
    }
    addDeltaSection(
      'visual',
      visualSection,
      clearedNotice:
          '[Story Visual Stage Assets]\n(All visual stage assets removed; do not emit <bg/> or <cue/>)',
      skipInOoc: true,
    );

    if (!isOocChat && story.actionDeck != null && story.actionDeck!.isVisible) {
      dynamicNotes.add(
        '[Player Action Deck — custom interactive controls visible to player; maintain via deck_manage]\n'
        '${story.actionDeck!.toContextSummary()}',
      );
    }

    if (!isOocChat && invokedActions.isNotEmpty) {
      final actionLines = invokedActions
          .map((a) => '- ${a.toContextLine()}')
          .join('\n');
      dynamicNotes.add('[Player Invoked Actions This Turn]\n$actionLines');
    }

    if (!isOocChat && discardedActions.isNotEmpty) {
      final discardLines = discardedActions
          .map((d) => '- ${d.toContextLine()}')
          .join('\n');
      dynamicNotes.add(
        '[Player Discarded Items This Turn — already removed from player deck]\n$discardLines',
      );
    }

    if (!isOocChat && story.scheduledEvents.isNotEmpty) {
      final evLines = story.scheduledEvents
          .map((e) {
            final sec = e.remainingSeconds.ceil();
            final cancelFlag = e.cancelOnUserInput
                ? 'cancel_on_input=true'
                : 'cancel_on_input=false';
            final memo = e.prompt.length > 140
                ? '${e.prompt.substring(0, 140)}…'
                : e.prompt;
            return '- [${e.id}] kind=${e.kind.name}, ~${sec}s left, $cancelFlag: $memo';
          })
          .join('\n');
      dynamicNotes.add(
        '[Pending World Events — cancel or update via schedule_event if the player already changed the situation]\n$evLines',
      );
    }

    if (!isOocChat &&
        steeringInstruction != null &&
        steeringInstruction.trim().isNotEmpty) {
      dynamicNotes.add(
        '[Director Steering — do not print verbatim]\n'
        '${expander.expand(steeringInstruction.trim())}',
      );
    }

    if (dynamicNotes.isNotEmpty) {
      sections.add(
        '<turn_context>\n${dynamicNotes.join('\n\n')}\n</turn_context>',
      );
    }

    final trimmedInput = userInputText.trim();
    if (rollResultTrigger != null) {
      sections.add(
        '<roll_result>\n'
        'The player completed the interactive dice check:\n'
        '${rollResultTrigger.toModelSummary()}\n'
        'Narrate the immediate outcome directly in pure, immersive story prose based strictly on this verified result. '
        'Never repeat dice math, tool names, or raw JSON in prose; honor criticals, partial successes, and failures faithfully.\n'
        '</roll_result>',
      );
    } else if (proactiveTrigger != null) {
      final kindName = proactiveTrigger.kind.name;
      final limitNote = proactiveTrigger.remainingBurstAfterThis <= 0
          ? 'This is the final consecutive unanswered proactive turn (limit reached); do NOT call schedule_event again until the player responds.'
          : 'You may follow up with schedule_event only if genuinely warranted (${proactiveTrigger.remainingBurstAfterThis} consecutive proactive turn(s) remaining before auto-pause).';
      final header = switch (proactiveTrigger.kind) {
        TextProactiveEventKind.deadline =>
          'A timed story deadline just expired before the player acted.',
        TextProactiveEventKind.idle =>
          'The player remained silent for a stretch; gently advance the ambient world or let an NPC react without forcing the player\'s choices.',
        TextProactiveEventKind.event =>
          'A scheduled world event just occurred while the scene unfolded.',
      };
      sections.add(
        '<proactive_event kind="$kindName">\n'
        '$header Write the unfolding consequence directly in pure, immersive story prose (never mention timers, schedules, or tools). '
        'Respect player agency in Adventure mode—do not write actions or dialogue for the player. $limitNote\n\n'
        '${expander.expand(proactiveTrigger.prompt.trim())}\n'
        '</proactive_event>',
      );
    } else if (isOocChat) {
      sections.add(
        '<ooc_chat>\n'
        'The player is speaking to you OUT OF CHARACTER (behind the scenes). '
        'Reply strictly out of character in a helpful, concise GM/co-author voice. '
        'You may call board_agent, lorebook_manage, deck_manage, or story_stage if asked, and report the outcome. '
        'Do NOT write story prose in this reply.\n\n'
        '${expander.expand(trimmedInput)}\n'
        '</ooc_chat>',
      );
    } else if (trimmedInput.isNotEmpty) {
      final expandedInput = expander.expand(trimmedInput);
      final labeled = switch (inputMode) {
        TextComposerMode.doAction => '[Player Action]\n$expandedInput',
        TextComposerMode.sayAction => '[Player Dialogue]\n$expandedInput',
        _ => expandedInput,
      };
      sections.add(labeled);
    } else if (!isOocChat &&
        (invokedActions.isNotEmpty || discardedActions.isNotEmpty)) {
      final parts = <String>[
        for (final a in invokedActions) a.toContextLine(),
        for (final d in discardedActions) d.toContextLine(),
      ];
      sections.add('[Player Action]\n${parts.join('\n')}');
    } else {
      sections.add('Continue the story directly from where it left off.');
    }

    return (
      payload: sections.join('\n\n'),
      nextDigests: Map<String, String>.unmodifiable(nextDigests),
    );
  }

  static Map<String, dynamic>? _buildExtraBodyOverrides(TextStory story) {
    final params = story.params;
    if (!params.sendThirdPartySampling) return null;
    final body = <String, dynamic>{};
    if (params.sendTemperature) body['temperature'] = params.temperature;
    if (params.sendTopP) body['top_p'] = params.topP;
    if (params.sendStopSequences && params.stopSequences.isNotEmpty) {
      body['stop'] = params.stopSequences;
    }
    return body.isEmpty ? null : body;
  }

  Future<Map<String, dynamic>> _loadExternalMcpServers(
    AgentSettings settings,
  ) async {
    final servers = <String, dynamic>{};
    for (final server in settings.mcpServers) {
      if (!server.enabled) continue;
      final raw = await _secureStorage.readAgentMcpConfig(server.configId);
      if (raw == null) continue;
      try {
        servers[server.name] = {
          ...Map<String, dynamic>.from(jsonDecode(raw) as Map),
          'enabled': true,
          'exposure': server.exposure,
        };
      } catch (e) {
        AppLogger.w(
          'Skipping malformed MCP config ${server.name}: $e',
          'TEXT_STORY_PI',
        );
      }
    }
    return servers;
  }

  Future<_StoryPiRuntime> _ensureRuntime({
    required TextStory story,
    required TextModelOption model,
    TextPersona? persona,
    bool restoreLeaf = true,
  }) async {
    if (_disposed) {
      throw StateError('Story Pi bridge has been disposed');
    }
    final providerId = (story.providerId ?? model.providerId ?? '').trim();
    if (providerId.isEmpty) {
      throw StateError('Third-party provider is missing for this story.');
    }
    final textSettings = await _textAgentStore.readSettings();
    final systemPrompt = buildSystemPrompt(
      story: story,
      textAgentSettings: textSettings,
      persona: persona,
    );
    final effort = story.params.reasoningEffort;
    final extraBody = _buildExtraBodyOverrides(story);
    final configSignature = jsonEncode({
      'providerId': providerId,
      'modelId': model.modelId,
      'effort': effort,
      'permissionMode': textSettings.permissionMode,
      'extensions': textSettings.enabledExtensionPaths,
      'mcp': [
        for (final s in textSettings.mcpServers)
          if (s.enabled) '${s.name}:${s.exposure}',
      ],
      'extraBody': extraBody,
    });

    final existing = _runtimes[story.id];
    if (existing != null &&
        !existing.client.isClosed &&
        existing.configSignature == configSignature) {
      if (existing.systemPrompt != systemPrompt) {
        await existing.client.setSystemPrompt(systemPrompt);
        existing.systemPrompt = systemPrompt;
      }
      if (existing.keepThinkingHistory != story.params.keepThinkingHistory ||
          existing.autoCompact != story.params.autoCompact) {
        await existing.client.updateSettings(
          keepThinkingHistory: story.params.keepThinkingHistory,
          autoCompactionEnabled: story.params.autoCompact,
        );
        existing.keepThinkingHistory = story.params.keepThinkingHistory;
        existing.autoCompact = story.params.autoCompact;
      }
      return existing;
    }

    if (existing != null) {
      _runtimes.remove(story.id);
      await existing.client.close();
    }

    await _runtimePaths.check();
    final workspaceDir = await _storage.resolveStoryWorkspaceDir(story.id);
    final sessionsDir = await _storage.resolveStorySessionsDir(story.id);
    File? resumeFile;
    final candidatePath = story.piSessionFile ?? existing?.sessionFile;
    if (candidatePath != null && candidatePath.trim().isNotEmpty) {
      final f = File(candidatePath);
      if (await f.exists()) {
        resumeFile = f;
      }
    }

    final servers = await _loadExternalMcpServers(textSettings);
    final gmTools = _createGmTools(story.id);
    final effectiveEffort = effort == 'auto' ? null : effort;
    final workspaceId = 'text_story_${story.id}';

    final client = await _sessionStarter(
      providerId: providerId,
      modelId: model.modelId,
      workspaceId: workspaceId,
      chatId: story.id,
      workspace: workspaceDir,
      data: _textAgentStore.root,
      sessionDirectory: sessionsDir,
      sessionFile: resumeFile,
      sessionName: story.title,
      reasoningEffort: effectiveEffort,
      permissionMode: textSettings.permissionMode,
      cacheWarming: textSettings.cacheWarming,
      nextSuggestion: false,
      keepThinkingHistory: story.params.keepThinkingHistory,
      autoCompactionEnabled: story.params.autoCompact,
      extraBodyOverrides: extraBody,
      agentProfile: 'story_gm',
      executeDomainTool: gmTools.execute,
      domainToolNames: const [],
      extraToolNames: const [],
      executeExtraTool: (name, params, cancellation) {
        if (name == '_nai_extension_ui') {
          return _approvalQuestions.askExtensionUi(
            workspaceId,
            story.id,
            params,
            cancellation,
          );
        }
        return _approvalQuestions.ask(
          workspaceId,
          story.id,
          params,
          cancellation,
        );
      },
      nodeExecutable: _runtimePaths.node,
      hostScript: _runtimePaths.host,
      systemPrompt: systemPrompt,
      extensionPaths: textSettings.enabledExtensionPaths,
      packages: _textAgentStore.packageConfig(null, textSettings),
      prompts: {
        'globalDirectory': _textAgentStore.globalPromptsDirectory.absolute.path,
        'workspaceDirectory': p.join(
          workspaceDir.absolute.path,
          '.W.O.F',
          'prompts',
        ),
      },
      skills: {
        'builtinDirectory':
            _textAgentStore.builtinSkillsDirectory.absolute.path,
        'globalDirectory': _textAgentStore.globalSkillsDirectory.absolute.path,
        'workspaceDirectory': p.join(
          workspaceDir.absolute.path,
          '.W.O.F',
          'skills',
        ),
        'disabled': {
          ...textSettings.disabledSkills,
          'nai-text-studio',
        }.toList(),
        'modes': textSettings.skillModes,
      },
      mcp: {'mcpServers': servers, 'builtinEnabled': false},
    );

    // A reopened JSONL session starts at its last write, which can belong to
    // another route. Anchor to the visible transcript before the first call.
    if (restoreLeaf &&
        resumeFile != null &&
        story.mode == TextStoryMode.adventure) {
      final leaf = TextStoryHistory.take(story, story.blocks.length).piLeaf;
      if (leaf != null) {
        try {
          await client.branchTo(leaf);
        } on Object {
          await client.close();
          rethrow;
        }
      }
    }
    final initialSessionFile =
        (client.initialState['sessionFile'] as String?) ??
        resumeFile?.absolute.path;
    final runtime = _StoryPiRuntime(
      storyId: story.id,
      client: client,
      providerId: providerId,
      modelId: model.modelId,
      reasoningEffort: effort,
      systemPrompt: systemPrompt,
      keepThinkingHistory: story.params.keepThinkingHistory,
      autoCompact: story.params.autoCompact,
      configSignature: configSignature,
      sessionFile: initialSessionFile,
    );
    _runtimes[story.id] = runtime;
    unawaited(
      client.whenClosed.then((_) {
        if (identical(_runtimes[story.id], runtime)) {
          _runtimes.remove(story.id);
        }
      }),
    );
    return runtime;
  }

  @override
  Future<TextStoryPiTurnResult> runTurn({
    required TextStory story,
    required TextModelOption model,
    required List<TextLorebookEntry> availableLorebooks,
    required String userInputText,
    required bool isOpeningSeed,
    TextPersona? persona,
    List<TextPersona> mountedCast = const [],
    String? steeringInstruction,
    bool isOocChat = false,
    TextComposerMode? inputMode,
    TextProactiveTurnTrigger? proactiveTrigger,
    List<TextInvokedActionRef> invokedActions = const [],
    List<TextDiscardedActionRef> discardedActions = const [],
    TextRollCheckResult? rollResultTrigger,
    List<String> pendingEdits = const [],
    bool branchBeforeRun = false,
    String? branchParentEntryId,
    required void Function(TextStoryPiTurnEvent event) onEvent,
  }) async {
    final runtime = await _ensureRuntime(
      story: story,
      model: model,
      persona: persona,
      restoreLeaf: !branchBeforeRun,
    );
    if (branchBeforeRun) {
      await runtime.client.branchTo(branchParentEntryId);
    }

    final prevDigests = (isOpeningSeed || branchBeforeRun)
        ? const <String, String>{}
        : story.piSentContextDigests;
    final payloadDelta = buildTurnUserPayloadWithDelta(
      story: story,
      availableLorebooks: availableLorebooks,
      userInputText: userInputText,
      isOpeningSeed: isOpeningSeed,
      persona: persona,
      mountedCast: mountedCast,
      lorebookGroups: _readLorebookGroups?.call() ?? const [],
      generalAssets: _readGeneralAssets?.call() ?? TextGeneralAssetPool.empty,
      steeringInstruction: steeringInstruction,
      isOocChat: isOocChat,
      inputMode: inputMode,
      proactiveTrigger: proactiveTrigger,
      invokedActions: invokedActions,
      discardedActions: discardedActions,
      rollResultTrigger: rollResultTrigger,
      pendingEdits: pendingEdits,
      previousContextDigests: prevDigests,
    );
    final payload = await _storage.turnPrompt(story, payloadDelta.payload);

    final textBuffer = StringBuffer();
    final thinkingBuffer = StringBuffer();
    final steps = <TextStoryToolStep>[];
    final stepIndexById = <String, int>{};
    DateTime? firstTextAt;
    int? lastContextTokens;
    int? lastContextWindow;
    var autoCompacted = false;
    ({int attempt, int limit, int? waitId})? activeRetry;

    final meter = usageMeter?.call(story.id);
    final subscription = runtime.client.events.listen((envelope) {
      meter?.call(envelope);
      final type = envelope['type'];
      if (type == 'usage') {
        final ctx = envelope['context'];
        if (ctx is Map) {
          final tok = (ctx['tokens'] as num?)?.toInt();
          final win = (ctx['contextWindow'] as num?)?.toInt();
          if (tok != null) lastContextTokens = tok;
          if (win != null) lastContextWindow = win;
          onEvent(
            TextStoryPiTurnEvent(
              contextTokens: lastContextTokens,
              contextWindow: lastContextWindow,
            ),
          );
        }
        return;
      }
      if (type != 'event') return;
      final event = envelope['event'];
      if (event is! Map) return;
      switch (event['type']) {
        case 'auto_retry_start':
          activeRetry = (
            attempt: event['attempt'] as int? ?? 0,
            limit: event['maxAttempts'] as int? ?? 0,
            waitId: event['retryId'] as int?,
          );
          AppLogger.w(
            'Agent retry attempt=${activeRetry!.attempt} '
                'limit=${activeRetry!.limit} '
                'delayMs=${event['delayMs'] as int?}',
            'NETWORK',
          );
          onEvent(TextStoryPiTurnEvent(retryProgress: activeRetry));
        case 'retry_wait_end':
          final p = activeRetry;
          if (p != null && p.waitId == event['retryId']) {
            activeRetry = (attempt: p.attempt, limit: p.limit, waitId: null);
            onEvent(TextStoryPiTurnEvent(retryProgress: activeRetry));
          }
        case 'auto_retry_end':
          activeRetry = null;
          AppLogger.w(
            'Agent retry finished attempt=${event['attempt'] as int?} '
                'success=${event['success'] == true}',
            'NETWORK',
          );
          onEvent(const TextStoryPiTurnEvent(clearRetryProgress: true));
        case 'agent_settled':
          if (activeRetry != null) {
            activeRetry = null;
            onEvent(const TextStoryPiTurnEvent(clearRetryProgress: true));
          }
        case 'message_update':
          final deltaObj = event['assistantMessageEvent'];
          if (deltaObj is! Map) return;
          final deltaType = deltaObj['type'];
          final delta = (deltaObj['delta'] as String?) ?? '';
          if (deltaType == 'thinking_delta' && delta.isNotEmpty) {
            final cleared = activeRetry != null;
            activeRetry = null;
            thinkingBuffer.write(delta);
            onEvent(
              TextStoryPiTurnEvent(
                thinkingDelta: delta,
                clearRetryProgress: cleared,
              ),
            );
          } else if (deltaType == 'text_delta' && delta.isNotEmpty) {
            final cleared = activeRetry != null;
            activeRetry = null;
            firstTextAt ??= DateTime.now();
            textBuffer.write(delta);
            final elapsedSec =
                DateTime.now().difference(firstTextAt!).inMilliseconds / 1000.0;
            final approxTokens = estimateTextTokens(textBuffer.toString());
            final tps = elapsedSec > 0.15 ? approxTokens / elapsedSec : 0.0;
            onEvent(
              TextStoryPiTurnEvent(
                textDelta: delta,
                tokensPerSecond: tps,
                clearRetryProgress: cleared,
              ),
            );
          } else if (deltaType == 'toolcall_delta' && activeRetry != null) {
            activeRetry = null;
            onEvent(const TextStoryPiTurnEvent(clearRetryProgress: true));
          }
        case 'tool_execution_start':
          final cleared = activeRetry != null;
          activeRetry = null;
          final id = (event['toolCallId'] as String?) ?? 'tool_${steps.length}';
          final toolName = (event['toolName'] as String?) ?? 'tool';
          final args = event['args'];
          final step = TextStoryToolStep(
            id: id,
            name: toolName,
            summary: _summarizeToolArgs(toolName, args),
            inputDetail: _formatToolInputDetail(toolName, args),
            status: 'running',
          );
          stepIndexById[id] = steps.length;
          steps.add(step);
          onEvent(
            TextStoryPiTurnEvent(
              toolSteps: List.unmodifiable(steps),
              clearRetryProgress: cleared,
            ),
          );
        case 'tool_execution_end':
          final id = (event['toolCallId'] as String?) ?? '';
          final idx = stepIndexById[id];
          if (idx != null && idx < steps.length) {
            final isError = event['isError'] == true;
            steps[idx] = steps[idx].copyWith(
              status: isError ? 'failed' : 'done',
              resultSummary: _summarizeToolResult(
                steps[idx].name,
                event['result'],
              ),
            );
            onEvent(TextStoryPiTurnEvent(toolSteps: List.unmodifiable(steps)));
          }
        case 'auto_compaction_end':
          autoCompacted = true;
      }
    });

    try {
      final response = await runtime.client.prompt(
        payload.text,
        images: payload.images,
      );
      final assistantErr = response['lastAssistantError'];
      if (assistantErr is Map && assistantErr['errorMessage'] is String) {
        final msg = (assistantErr['errorMessage'] as String).trim();
        if (msg.isNotEmpty) {
          throw StateError(msg);
        }
      }
      final sessionFile =
          (response['sessionFile'] as String?) ?? runtime.sessionFile;
      runtime.sessionFile = sessionFile;

      final ctx = response['context'];
      if (ctx is Map) {
        lastContextTokens =
            (ctx['tokens'] as num?)?.toInt() ?? lastContextTokens;
        lastContextWindow =
            (ctx['contextWindow'] as num?)?.toInt() ?? lastContextWindow;
      }

      String? userEntryId;
      String? assistantEntryId;
      final entries = response['entries'];
      if (entries is List) {
        for (var i = entries.length - 1; i >= 0; i--) {
          final e = entries[i];
          if (e is! Map) continue;
          final role = e['role'];
          final id = e['id'] as String?;
          if (assistantEntryId == null && role == 'assistant' && id != null) {
            assistantEntryId = id;
          } else if (userEntryId == null && role == 'user' && id != null) {
            userEntryId = id;
          }
          if (assistantEntryId != null && userEntryId != null) break;
        }
      }

      var finalText = textBuffer.toString().trim();
      var finalThinking = thinkingBuffer.toString().trim();
      if (finalText.isEmpty) {
        final fallback = _extractLastAssistantFromResponse(response);
        if (fallback.text.isNotEmpty) finalText = fallback.text;
        if (finalThinking.isEmpty && fallback.thinking.isNotEmpty) {
          finalThinking = fallback.thinking;
        }
      }

      return TextStoryPiTurnResult(
        text: finalText,
        thinking: finalThinking,
        toolSteps: List.unmodifiable(steps),
        sessionFile: sessionFile,
        userEntryId: userEntryId,
        assistantEntryId: assistantEntryId,
        contextTokens: lastContextTokens,
        contextWindow: lastContextWindow,
        nextContextDigests: autoCompacted
            ? const <String, String>{}
            : payloadDelta.nextDigests,
        autoCompacted: autoCompacted,
      );
    } finally {
      await subscription.cancel();
    }
  }

  @override
  Future<void> abort(String storyId) async {
    final runtime = _runtimes[storyId];
    if (runtime == null || runtime.client.isClosed) return;
    try {
      await runtime.client.abort();
    } catch (e) {
      AppLogger.w('Story Pi abort error: $e', 'TEXT_STORY_PI');
    }
  }

  @override
  Future<void> retryNow(String storyId, int retryId) async {
    final runtime = _runtimes[storyId];
    if (runtime == null || runtime.client.isClosed) return;
    try {
      await runtime.client.retryNow(retryId);
    } catch (e) {
      AppLogger.w('Story Pi retryNow error: $e', 'TEXT_STORY_PI');
    }
  }

  @override
  Future<void> branchTo({
    required TextStory story,
    required TextModelOption model,
    required String? entryId,
  }) async {
    final runtime = await _ensureRuntime(
      story: story,
      model: model,
      restoreLeaf: false,
    );
    await runtime.client.branchTo(entryId);
  }

  @override
  Future<TextStoryPiCompactionResult> compact({
    required TextStory story,
    required TextModelOption model,
    String? instructions,
  }) async {
    final runtime = await _ensureRuntime(story: story, model: model);
    final res = await runtime.client.compact(instructions);
    final cmp = res['compaction'] is Map
        ? Map<String, dynamic>.from(res['compaction'] as Map)
        : const <String, dynamic>{};
    final sessionFile = (res['sessionFile'] as String?) ?? runtime.sessionFile;
    runtime.sessionFile = sessionFile;
    return TextStoryPiCompactionResult(
      entryId: (cmp['entryId'] as String?) ?? '',
      parentEntryId: cmp['parentEntryId'] as String?,
      summary: (cmp['summary'] as String?) ?? '',
      tokensBefore: (cmp['tokensBefore'] as num?)?.toInt() ?? 0,
      sessionFile: sessionFile,
    );
  }

  @override
  Future<({String entryId, String? parentEntryId})> updateCompaction({
    required TextStory story,
    required TextModelOption model,
    required String compactionEntryId,
    required String summary,
  }) async {
    final runtime = await _ensureRuntime(story: story, model: model);
    final res = await runtime.client.updateCompaction(
      entryId: compactionEntryId,
      summary: summary,
    );
    return (
      entryId: (res['compactionEntryId'] as String?) ?? compactionEntryId,
      parentEntryId: res['parentEntryId'] as String?,
    );
  }

  @override
  Future<void> syncOptions({
    required TextStory story,
    required TextModelOption model,
    TextPersona? persona,
  }) async {
    final runtime = _runtimes[story.id];
    if (runtime == null || runtime.client.isClosed) return;
    try {
      final textSettings = await _textAgentStore.readSettings();
      final nextPrompt = buildSystemPrompt(
        story: story,
        textAgentSettings: textSettings,
        persona: persona,
      );
      if (runtime.systemPrompt != nextPrompt) {
        await runtime.client.setSystemPrompt(nextPrompt);
        runtime.systemPrompt = nextPrompt;
      }
      if (runtime.keepThinkingHistory != story.params.keepThinkingHistory ||
          runtime.autoCompact != story.params.autoCompact) {
        await runtime.client.updateSettings(
          keepThinkingHistory: story.params.keepThinkingHistory,
          autoCompactionEnabled: story.params.autoCompact,
        );
        runtime.keepThinkingHistory = story.params.keepThinkingHistory;
        runtime.autoCompact = story.params.autoCompact;
      }
    } catch (e) {
      AppLogger.w('Story Pi syncOptions error: $e', 'TEXT_STORY_PI');
    }
  }

  @override
  Future<void> closeStorySession(String storyId) async {
    final runtime = _runtimes.remove(storyId);
    if (runtime == null) return;
    await runtime.client.close();
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    final current = _runtimes.values.toList();
    _runtimes.clear();
    await Future.wait([for (final r in current) r.client.close()]);
  }

  static ({String text, String thinking}) _extractLastAssistantFromResponse(
    Map<String, dynamic> response,
  ) {
    final candidates = <dynamic>[
      ...(response['messages'] as List? ?? const []),
      ...(response['historyMessages'] as List? ?? const []),
    ];
    for (var i = candidates.length - 1; i >= 0; i--) {
      final msg = candidates[i];
      if (msg is! Map || msg['role'] != 'assistant') continue;
      final content = msg['content'];
      if (content is String) {
        return (text: content.trim(), thinking: '');
      }
      if (content is List) {
        final textParts = <String>[];
        final thinkParts = <String>[];
        for (final part in content) {
          if (part is! Map) continue;
          if (part['type'] == 'text' && part['text'] is String) {
            textParts.add(part['text'] as String);
          } else if (part['type'] == 'thinking' && part['thinking'] is String) {
            thinkParts.add(part['thinking'] as String);
          }
        }
        return (
          text: textParts.join().trim(),
          thinking: thinkParts.join('\n').trim(),
        );
      }
    }
    return (text: '', thinking: '');
  }

  static String _summarizeToolArgs(String toolName, Object? args) {
    if (args is! Map) return '';
    switch (toolName) {
      case 'board_agent':
        final msg = (args['message'] ?? '').toString().trim().replaceAll(
          RegExp(r'\s+'),
          ' ',
        );
        return msg.length > 240 ? '${msg.substring(0, 240)}…' : msg;
      case 'story_board':
        final action = (args['action'] ?? '').toString();
        final title = (args['title'] ?? args['id'] ?? '').toString();
        return title.isNotEmpty ? '$action · $title' : action;
      case 'lorebook_manage':
        final action = (args['action'] ?? '').toString();
        final name = (args['name'] ?? args['query'] ?? args['id'] ?? '')
            .toString();
        return name.isNotEmpty ? '$action · $name' : action;
      case 'schedule_event':
        final action = (args['action'] ?? '').toString();
        if (action == 'set') {
          final kind = (args['kind'] ?? 'event').toString();
          final sec = args['delay_seconds'];
          final label = (args['label'] ?? args['tag'] ?? '').toString().trim();
          final sfx = (args['sfx'] ?? '').toString().trim();
          final parts = <String>[
            action,
            kind,
            if (sec != null) '${sec}s',
            if (label.isNotEmpty) label,
            if (sfx.isNotEmpty) 'sfx=$sfx',
          ];
          return parts.join(' · ');
        }
        final id = (args['id'] ?? '').toString().trim();
        return id.isNotEmpty ? '$action · $id' : action;
      case 'roll_check':
        final mode = (args['mode'] ?? 'interactive').toString().trim();
        final expr = (args['expr'] ?? '').toString().trim();
        final label = (args['label'] ?? '').toString().trim();
        final dc = args['dc'];
        final parts = <String>[
          mode,
          if (expr.isNotEmpty) expr,
          if (dc != null) 'DC $dc',
          if (label.isNotEmpty) label,
        ];
        return parts.join(' · ');
      case 'deck_manage':
        final action = (args['action'] ?? '').toString().trim();
        final itemName = args['item'] is Map
            ? ((args['item'] as Map)['name'] ??
                      (args['item'] as Map)['id'] ??
                      '')
                  .toString()
                  .trim()
            : '';
        final titleOrTab = (args['title'] ?? args['tab_title'] ?? '')
            .toString()
            .trim();
        final fallbackId = (args['tab_id'] ?? args['item_id'] ?? '')
            .toString()
            .trim();
        final target = titleOrTab.isNotEmpty
            ? titleOrTab
            : (itemName.isNotEmpty ? itemName : fallbackId);
        return target.isNotEmpty ? '$action · $target' : action;
      case 'story_stage':
        final parts = <String>[
          if (args['clear_bg_image'] == true) 'clear_bg_image',
          if (args['bg_image'] != null) 'bg_image=${args['bg_image']}',
          if (args['clear_bg_fx'] == true) 'clear_bg_fx',
          if (args['bg_fx'] != null) 'bg=${args['bg_fx']}',
          if (args['clear_composer_fx'] == true) 'clear_composer_fx',
          if (args['composer_fx'] != null) 'composer=${args['composer_fx']}',
          if (args['clear_bgm'] == true) 'clear_bgm',
          if (args['bgm'] != null)
            'bgm=${args['bgm'] is Map ? (args['bgm'] as Map)['id'] : args['bgm']}',
          if (args['clear_amb'] == true) 'clear_amb',
          if (args['amb_layers'] is List)
            'amb(${(args['amb_layers'] as List).length})',
          if (args['pulse_fx'] != null) 'pulse=${args['pulse_fx']}',
          if (args['subtitle'] != null) 'subtitle',
          if (args['choices'] is List)
            'choices(${(args['choices'] as List).length})',
        ];
        return parts.join(' · ');
      case 'bash':
        final cmd = (args['command'] ?? '').toString().trim().replaceAll(
          RegExp(r'\s+'),
          ' ',
        );
        return cmd.length > 160 ? '${cmd.substring(0, 160)}…' : cmd;
      case 'read':
      case 'write':
      case 'edit':
        final path = (args['path'] ?? '').toString().trim();
        return path.isEmpty ? '' : p.basename(path);
      default:
        final encoded = jsonEncode(args);
        return encoded.length > 120 ? '${encoded.substring(0, 120)}…' : encoded;
    }
  }

  static String _formatToolInputDetail(String toolName, Object? args) {
    if (args is! Map) return '';
    switch (toolName) {
      case 'board_agent':
        return (args['message'] ?? '').toString().trim();
      case 'bash':
        return (args['command'] ?? '').toString().trim();
      case 'read':
      case 'write':
      case 'edit':
        return (args['path'] ?? '').toString().trim();
      default:
        try {
          return const JsonEncoder.withIndent('  ').convert(args);
        } catch (_) {
          return args.toString();
        }
    }
  }

  static String _summarizeToolResult(String toolName, Object? result) {
    if (result is! Map) return '';
    final content = result['content'];
    if (content is List && content.isNotEmpty) {
      final first = content.first;
      if (first is Map && first['text'] is String) {
        final raw = (first['text'] as String).trim();
        if (toolName == 'board_agent') {
          try {
            final parsed = jsonDecode(raw);
            if (parsed is Map) {
              final reply = (parsed['reply'] ?? '').toString().trim();
              final changed = (parsed['changed_ids'] as List?)
                  ?.map((e) => e.toString())
                  .where((e) => e.isNotEmpty)
                  .toList();
              final buf = StringBuffer();
              if (reply.isNotEmpty) buf.write(reply);
              if (changed != null && changed.isNotEmpty) {
                if (buf.isNotEmpty) buf.write('\n\n');
                buf.write('Changed: `${changed.join('`, `')}`');
              }
              final formatted = buf.toString().trim();
              if (formatted.isNotEmpty) {
                return formatted.length > 1600
                    ? '${formatted.substring(0, 1600)}…'
                    : formatted;
              }
            }
          } catch (_) {}
        }
        return raw.length > 1000 ? '${raw.substring(0, 1000)}…' : raw;
      }
    }
    return '';
  }
}

/// 生产环境第三方故事 Pi 桥接 Provider（统一注册应用退出清理，不主动拉起任何子进程）。
final Provider<TextStoryPiEngineBridge> textStoryPiBridgeProvider =
    Provider<TextStoryPiEngineBridge>(createStoryPiBridge);

TextStoryPiEngineBridge createStoryPiBridge(Ref ref) {
  var alive = true;
  final bridge = TextStoryPiBridge(
    usageMeter: (id) =>
        ref.read(writingStudioServiceProvider).history.meter(Creator.host, id),
    storage: ref.read(textStudioStorageServiceProvider),
    textAgentStore: ref.read(textAgentWorkspaceStoreProvider),
    runtimePaths: ref.read(naiAgentRuntimePathsProvider),
    sessionStarter: ref.read(naiAgentSessionStarterProvider),
    secureStorage: ref.read(secureStorageServiceProvider),
    approvalQuestions: ref.read(textStoryApprovalQuestionsProvider),
    readLorebookGroups: () =>
        ref.read(textStudioControllerProvider).lorebookGroups,
    readGeneralAssets: () =>
        ref.read(textStudioControllerProvider).generalAssets,
    createGmTools: (storyId) => TextStoryGmTools(
      semanticRecall: (q, texts, cancelled) => ref
          .read(ragControllerProvider.notifier)
          .storyRecall(q, texts, cancelled),
      storyId: storyId,
      panelTurnActive: () => ref
          .read(textStudioControllerProvider.notifier)
          .acceptsPanelChange(storyId),
      proposeGame: (id, brief) => ref
          .read(textStudioControllerProvider.notifier)
          .proposeGame(id, brief),
      gameAction: (id, command, quantity) => ref
          .read(textStudioControllerProvider.notifier)
          .gameAction(id, command, quantity),
      proposePicture: (id, description) => ref
          .read(textStudioControllerProvider.notifier)
          .proposePicture(id, description),
      proposeEnding: (id, name) => ref
          .read(textStudioControllerProvider.notifier)
          .proposeEnding(id, name),
      readStory: (id) => ref
          .read(textStudioControllerProvider)
          .stories
          .where((s) => s.id == id)
          .firstOrNull,
      readLorebooks: () => ref.read(textStudioControllerProvider).lorebooks,
      upsertBoardCard: (id, card, {position, afterId}) => ref
          .read(textStudioControllerProvider.notifier)
          .upsertBoardCard(
            card,
            storyId: id,
            position: position,
            afterId: afterId,
          ),
      removeBoardCard: (id, cardId) => ref
          .read(textStudioControllerProvider.notifier)
          .removeBoardCard(cardId, storyId: id),
      reorderBoardCards: (id, orderedIds) => ref
          .read(textStudioControllerProvider.notifier)
          .reorderBoardCards(orderedIds, storyId: id),
      addLorebook:
          ({
            required name,
            required keys,
            required content,
            storyId,
            enabled = true,
          }) {
            final created = ref
                .read(textStudioControllerProvider.notifier)
                .addLorebook(
                  name: name,
                  keys: keys,
                  content: content,
                  storyId: storyId,
                );
            if (!enabled) {
              final disabled = created.copyWith(enabled: false);
              ref
                  .read(textStudioControllerProvider.notifier)
                  .updateLorebook(disabled);
              return disabled;
            }
            return created;
          },
      updateLorebook: (updated) => ref
          .read(textStudioControllerProvider.notifier)
          .updateLorebook(updated),
      deleteLorebook: (id) =>
          ref.read(textStudioControllerProvider.notifier).deleteLorebook(id),
      delegateBoard: ref
          .read(textSceneForgeServiceProvider)
          .delegateBoardMessage,
      upsertScheduledEvent: (id, event) => ref
          .read(textStudioControllerProvider.notifier)
          .upsertScheduledEvent(id, event),
      cancelScheduledEvent: (id, {eventId}) => ref
          .read(textStudioControllerProvider.notifier)
          .cancelScheduledEvent(id, eventId: eventId),
      setPendingRollCheck: (id, check) => ref
          .read(textStudioControllerProvider.notifier)
          .setPendingRollCheck(id, check),
      recordAutoRollResult: (id, result) => ref
          .read(textStudioControllerProvider.notifier)
          .recordAutoRollResult(id, result),
      updateActionDeck: (id, deck) => ref
          .read(textStudioControllerProvider.notifier)
          .updateActionDeck(id, deck),
      updateStage:
          (
            id, {
            subtitle,
            stageState,
            pulseFx,
            pulseTone,
            choices,
            ambLayers,
            clearAmb = false,
            bgm,
            clearBgm = false,
          }) => ref
              .read(textStudioControllerProvider.notifier)
              .updateStoryStage(
                id,
                subtitle: subtitle,
                stageState: stageState,
                pulseFx: pulseFx,
                pulseTone: pulseTone,
                choices: choices,
                ambLayers: ambLayers,
                clearAmb: clearAmb,
                bgm: bgm,
                clearBgm: clearBgm,
              ),
      resolveBackdrops: (story) =>
          ref.read(textStudioControllerProvider).resolveBackdropsFor(story),
      isAlive: () => alive,
    ),
  );
  final unregister = DesktopAppShutdownService.registerCleanup(
    bridge.dispose,
    name: 'Text Story Pi sessions',
  );
  ref.onDispose(() {
    alive = false;
    unregister();
    unawaited(bridge.dispose());
  });
  return bridge;
}
