import 'dart:convert';

import 'package:flutter/foundation.dart';

/// 新一代 NovelAI 文本模型常量（OpenAI 兼容接口 `text.novelai.net/oa/v1`）。
class TextModels {
  TextModels._();

  static const String xialongV1 = 'xialong-v1';
  static const String glm46 = 'glm-4-6';

  static const List<String> officialModels = [xialongV1, glm46];

  static String displayName(String modelId) => switch (modelId) {
    xialongV1 => 'Xialong v1',
    glm46 => 'GLM-4.6',
    _ => modelId,
  };
}

/// 故事模式：文本冒险 vs 小说续写。
enum TextStoryMode {
  adventure,
  story;

  static TextStoryMode fromName(String? value) => switch (value) {
    'adventure' => TextStoryMode.adventure,
    _ => TextStoryMode.story,
  };
}

/// 段落来源，用于来源着色与冒险回合渲染。
enum TextBlockSource {
  prompt,
  ai,
  user,
  edited,
  doAction,
  sayAction;

  static TextBlockSource fromName(String? value) => switch (value) {
    'prompt' => TextBlockSource.prompt,
    'ai' => TextBlockSource.ai,
    'user' => TextBlockSource.user,
    'edited' => TextBlockSource.edited,
    'doAction' || 'do' => TextBlockSource.doAction,
    'sayAction' || 'say' => TextBlockSource.sayAction,
    _ => TextBlockSource.user,
  };
}

/// 底栏输入用途模式。
enum TextComposerMode {
  doAction,
  sayAction,
  story,
  ooc,
  instruct;

  static List<TextComposerMode> forStoryMode(TextStoryMode mode) =>
      mode == TextStoryMode.adventure
      ? const [
          TextComposerMode.doAction,
          TextComposerMode.sayAction,
          TextComposerMode.story,
          TextComposerMode.ooc,
        ]
      : const [TextComposerMode.story, TextComposerMode.instruct];
}

/// 挂接在剧情段落下的场景插图。
@immutable
class TextSceneIllustration {
  const TextSceneIllustration({
    required this.title,
    this.imagePath,
    this.prompt = '',
    this.collapsed = false,
  });

  final String title;
  final String? imagePath;
  final String prompt;
  final bool collapsed;

  TextSceneIllustration copyWith({
    String? title,
    String? imagePath,
    bool clearImagePath = false,
    String? prompt,
    bool? collapsed,
  }) => TextSceneIllustration(
    title: title ?? this.title,
    imagePath: clearImagePath ? null : (imagePath ?? this.imagePath),
    prompt: prompt ?? this.prompt,
    collapsed: collapsed ?? this.collapsed,
  );

  Map<String, dynamic> toJson() => {
    'title': title,
    if (imagePath != null) 'imagePath': imagePath,
    'prompt': prompt,
    'collapsed': collapsed,
  };

  factory TextSceneIllustration.fromJson(Map<String, dynamic> json) =>
      TextSceneIllustration(
        title: (json['title'] as String?) ?? '',
        imagePath: json['imagePath'] as String?,
        prompt: (json['prompt'] as String?) ?? '',
        collapsed: json['collapsed'] == true,
      );
}

/// 故事中的一个段落节点，支持多分支（重试不丢旧世界线）。
@immutable
class TextStoryBlock {
  const TextStoryBlock({
    required this.id,
    required this.source,
    required this.branches,
    this.branchIndex = 0,
    this.illustration,
    required this.createdAt,
  });

  final String id;
  final TextBlockSource source;
  final List<String> branches;
  final int branchIndex;
  final TextSceneIllustration? illustration;
  final DateTime createdAt;

  String get activeText {
    if (branches.isEmpty) return '';
    final idx = branchIndex.clamp(0, branches.length - 1);
    return branches[idx];
  }

  bool get hasMultipleBranches => branches.length > 1;

  TextStoryBlock copyWith({
    String? id,
    TextBlockSource? source,
    List<String>? branches,
    int? branchIndex,
    TextSceneIllustration? illustration,
    bool clearIllustration = false,
    DateTime? createdAt,
  }) => TextStoryBlock(
    id: id ?? this.id,
    source: source ?? this.source,
    branches: branches ?? this.branches,
    branchIndex: branchIndex ?? this.branchIndex,
    illustration: clearIllustration
        ? null
        : (illustration ?? this.illustration),
    createdAt: createdAt ?? this.createdAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source.name,
    'branches': branches,
    'branchIndex': branchIndex,
    if (illustration != null) 'illustration': illustration!.toJson(),
    'createdAt': createdAt.toIso8601String(),
  };

  factory TextStoryBlock.fromJson(Map<String, dynamic> json) {
    final rawBranches = (json['branches'] as List?)?.cast<String>() ?? const [];
    final safeBranches = rawBranches.isEmpty ? const [''] : rawBranches;
    final rawIdx = (json['branchIndex'] as num?)?.toInt() ?? 0;
    return TextStoryBlock(
      id: (json['id'] as String?) ?? '',
      source: TextBlockSource.fromName(json['source'] as String?),
      branches: List.unmodifiable(safeBranches),
      branchIndex: rawIdx.clamp(0, safeBranches.length - 1),
      illustration: json['illustration'] is Map<String, dynamic>
          ? TextSceneIllustration.fromJson(
              json['illustration'] as Map<String, dynamic>,
            )
          : null,
      createdAt:
          DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}

/// 文本冒险模式的快捷便签（位置 / 状态 / 随身物品），自动拼入上下文。
@immutable
class TextAdventureNotes {
  const TextAdventureNotes({
    this.location = '',
    this.statuses = const [],
    this.items = const [],
  });

  final String location;
  final List<String> statuses;
  final List<String> items;

  bool get isEmpty =>
      location.trim().isEmpty && statuses.isEmpty && items.isEmpty;

  String toContextLine() {
    if (isEmpty) return '';
    final parts = <String>[];
    if (location.trim().isNotEmpty) parts.add('Location: ${location.trim()}');
    if (statuses.isNotEmpty) parts.add('Status: ${statuses.join(', ')}');
    if (items.isNotEmpty) parts.add('Inventory: ${items.join(', ')}');
    return '[ ${parts.join(' | ')} ]';
  }

  TextAdventureNotes copyWith({
    String? location,
    List<String>? statuses,
    List<String>? items,
  }) => TextAdventureNotes(
    location: location ?? this.location,
    statuses: statuses ?? this.statuses,
    items: items ?? this.items,
  );

  Map<String, dynamic> toJson() => {
    'location': location,
    'statuses': statuses,
    'items': items,
  };

  factory TextAdventureNotes.fromJson(Map<String, dynamic> json) =>
      TextAdventureNotes(
        location: (json['location'] as String?) ?? '',
        statuses: List.unmodifiable(
          ((json['statuses'] as List?) ?? const []).map((e) => e.toString()),
        ),
        items: List.unmodifiable(
          ((json['items'] as List?) ?? const []).map((e) => e.toString()),
        ),
      );
}

/// 文本冒险的快捷行动建议（RPG 对话轮式：短方向标签 [label] + 完整行动/台词 [text]）。
@immutable
class TextAdventureSuggestion {
  const TextAdventureSuggestion({
    required this.mode,
    required this.text,
    this.label = '',
  });

  final TextComposerMode mode;
  final String label;
  final String text;

  /// 胶囊上展示的简短方向标签；旧存档未带 [label] 时自动从 [text] 截短兜底。
  String get displayLabel {
    final trimmed = label.trim();
    if (trimmed.isNotEmpty) return trimmed;
    final t = text.trim();
    if (t.length <= 12) return t;
    return '${t.substring(0, 11).trim()}…';
  }

  Map<String, dynamic> toJson() => {
    'mode': mode == TextComposerMode.sayAction ? 'say' : 'do',
    if (label.trim().isNotEmpty) 'label': label.trim(),
    'text': text,
  };

  factory TextAdventureSuggestion.fromJson(Map<String, dynamic> json) {
    final rawMode = (json['mode'] as String? ?? 'do').trim().toLowerCase();
    final mode = rawMode == 'say' || rawMode == 'sayaction'
        ? TextComposerMode.sayAction
        : TextComposerMode.doAction;
    return TextAdventureSuggestion(
      mode: mode,
      label: (json['label'] as String? ?? '').trim(),
      text: (json['text'] as String? ?? '').trim(),
    );
  }
}

/// 新一代文本模型采样与提示词编排参数。
@immutable
class TextGenerationParams {
  const TextGenerationParams({
    this.presetId = 'balanced',
    this.temperature = 0.85,
    this.topP = 0.92,
    this.maxTokens = 350,
    this.repetitionPenalty = 1.06,
    this.stopSequences = const ['***', '---'],
    this.systemPrompt = '',
    this.systemPromptPrefix = '',
    this.builtinPromptMode = 'keep',
    this.postHistoryInstruction = '',
    this.reasoningEffort = 'auto',
    this.sendThirdPartySampling = false,
    this.sendTemperature = true,
    this.sendTopP = true,
    this.sendStopSequences = true,
  });

  final String presetId;
  final double temperature;
  final double topP;
  final int maxTokens;
  final double repetitionPenalty;
  final List<String> stopSequences;
  final String systemPrompt;

  /// 内置系统提示词之前插入的自定义前置指令（优先级最高）。
  final String systemPromptPrefix;

  /// 内置系统提示词策略：`'keep'`（保留内置）或 `'replace'`（完全由自定义接管）。
  final String builtinPromptMode;

  /// 注入在剧情尾部、回复之前的引导指令（专治第三方模型“客服腔”）。
  final String postHistoryInstruction;

  /// 第三方推理模型思考强度：`'auto' | 'off' | 'minimal' | 'low' | 'medium' | 'high'`。
  final String reasoningEffort;

  /// 第三方模型默认关闭采样参数下发，防止 GPT-5 / o3 / Claude Thinking 等前沿模型报 HTTP 400。
  final bool sendThirdPartySampling;

  /// 开启第三方采样下发时，可按单项关闭以避免 temperature/top_p 互斥或 stop 拒收。
  final bool sendTemperature;
  final bool sendTopP;
  final bool sendStopSequences;

  static const balanced = TextGenerationParams(
    presetId: 'balanced',
    temperature: 0.85,
    topP: 0.92,
    maxTokens: 350,
    repetitionPenalty: 1.06,
  );

  static const strictGm = TextGenerationParams(
    presetId: 'strict_gm',
    temperature: 0.65,
    topP: 0.86,
    maxTokens: 280,
    repetitionPenalty: 1.10,
  );

  static const creative = TextGenerationParams(
    presetId: 'creative',
    temperature: 1.05,
    topP: 0.96,
    maxTokens: 420,
    repetitionPenalty: 1.04,
  );

  TextGenerationParams copyWith({
    String? presetId,
    double? temperature,
    double? topP,
    int? maxTokens,
    double? repetitionPenalty,
    List<String>? stopSequences,
    String? systemPrompt,
    String? systemPromptPrefix,
    String? builtinPromptMode,
    String? postHistoryInstruction,
    String? reasoningEffort,
    bool? sendThirdPartySampling,
    bool? sendTemperature,
    bool? sendTopP,
    bool? sendStopSequences,
  }) => TextGenerationParams(
    presetId: presetId ?? this.presetId,
    temperature: temperature ?? this.temperature,
    topP: topP ?? this.topP,
    maxTokens: maxTokens ?? this.maxTokens,
    repetitionPenalty: repetitionPenalty ?? this.repetitionPenalty,
    stopSequences: stopSequences ?? this.stopSequences,
    systemPrompt: systemPrompt ?? this.systemPrompt,
    systemPromptPrefix: systemPromptPrefix ?? this.systemPromptPrefix,
    builtinPromptMode: builtinPromptMode ?? this.builtinPromptMode,
    postHistoryInstruction:
        postHistoryInstruction ?? this.postHistoryInstruction,
    reasoningEffort: reasoningEffort ?? this.reasoningEffort,
    sendThirdPartySampling:
        sendThirdPartySampling ?? this.sendThirdPartySampling,
    sendTemperature: sendTemperature ?? this.sendTemperature,
    sendTopP: sendTopP ?? this.sendTopP,
    sendStopSequences: sendStopSequences ?? this.sendStopSequences,
  );

  Map<String, dynamic> toJson() => {
    'presetId': presetId,
    'temperature': temperature,
    'topP': topP,
    'maxTokens': maxTokens,
    'repetitionPenalty': repetitionPenalty,
    'stopSequences': stopSequences,
    'systemPrompt': systemPrompt,
    if (systemPromptPrefix.isNotEmpty) 'systemPromptPrefix': systemPromptPrefix,
    if (builtinPromptMode != 'keep') 'builtinPromptMode': builtinPromptMode,
    if (postHistoryInstruction.isNotEmpty)
      'postHistoryInstruction': postHistoryInstruction,
    if (reasoningEffort != 'auto') 'reasoningEffort': reasoningEffort,
    if (sendThirdPartySampling) 'sendThirdPartySampling': true,
    if (!sendTemperature) 'sendTemperature': false,
    if (!sendTopP) 'sendTopP': false,
    if (!sendStopSequences) 'sendStopSequences': false,
  };

  factory TextGenerationParams.fromJson(Map<String, dynamic> json) =>
      TextGenerationParams(
        presetId: (json['presetId'] as String?) ?? 'balanced',
        temperature: (json['temperature'] as num?)?.toDouble() ?? 0.85,
        topP: (json['topP'] as num?)?.toDouble() ?? 0.92,
        maxTokens: (json['maxTokens'] as num?)?.toInt() ?? 350,
        repetitionPenalty:
            (json['repetitionPenalty'] as num?)?.toDouble() ?? 1.06,
        stopSequences: List.unmodifiable(
          ((json['stopSequences'] as List?) ?? const ['***', '---']).map(
            (e) => e.toString(),
          ),
        ),
        systemPrompt: (json['systemPrompt'] as String?) ?? '',
        systemPromptPrefix: (json['systemPromptPrefix'] as String?) ?? '',
        builtinPromptMode: (json['builtinPromptMode'] as String?) == 'replace'
            ? 'replace'
            : 'keep',
        postHistoryInstruction:
            (json['postHistoryInstruction'] as String?) ?? '',
        reasoningEffort: (json['reasoningEffort'] as String?) ?? 'auto',
        sendThirdPartySampling: json['sendThirdPartySampling'] == true,
        sendTemperature: json['sendTemperature'] != false,
        sendTopP: json['sendTopP'] != false,
        sendStopSequences: json['sendStopSequences'] != false,
      );
}

/// 世界书词条（支持按关键词自动触发注入上下文；`storyId == null` 表示全局跨故事复用）。
@immutable
class TextLorebookEntry {
  const TextLorebookEntry({
    required this.id,
    required this.name,
    required this.keys,
    required this.content,
    this.enabled = true,
    this.storyId,
  });

  final String id;
  final String name;
  final List<String> keys;
  final String content;
  final bool enabled;
  final String? storyId;

  int get estimatedTokens => estimateTextTokens(content);

  bool matchesText(String haystack) {
    if (!enabled || keys.isEmpty || haystack.isEmpty) return false;
    final lower = haystack.toLowerCase();
    for (final key in keys) {
      final trimmed = key.trim();
      if (trimmed.isEmpty) continue;
      if (lower.contains(trimmed.toLowerCase())) return true;
    }
    return false;
  }

  TextLorebookEntry copyWith({
    String? id,
    String? name,
    List<String>? keys,
    String? content,
    bool? enabled,
    String? storyId,
    bool clearStoryId = false,
  }) => TextLorebookEntry(
    id: id ?? this.id,
    name: name ?? this.name,
    keys: keys ?? this.keys,
    content: content ?? this.content,
    enabled: enabled ?? this.enabled,
    storyId: clearStoryId ? null : (storyId ?? this.storyId),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'keys': keys,
    'content': content,
    'enabled': enabled,
    if (storyId != null) 'storyId': storyId,
  };

  factory TextLorebookEntry.fromJson(Map<String, dynamic> json) =>
      TextLorebookEntry(
        id: (json['id'] as String?) ?? '',
        name:
            (json['name'] as String?) ??
            (json['displayName'] as String?) ??
            '',
        keys: List.unmodifiable(
          ((json['keys'] as List?) ?? const [])
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty),
        ),
        content:
            (json['content'] as String?) ?? (json['text'] as String?) ?? '',
        enabled: json['enabled'] != false,
        storyId: json['storyId'] as String?,
      );
}

/// 一篇完整的本地故事（文本冒险或小说续写）。
@immutable
class TextStory {
  const TextStory({
    required this.id,
    required this.mode,
    required this.title,
    this.folder = '',
    this.modelId = TextModels.xialongV1,
    this.providerId,
    this.memory = '',
    this.authorsNote = '',
    this.genre = '',
    this.tags = '',
    this.adventureNotes = const TextAdventureNotes(),
    this.blocks = const [],
    this.suggestions = const [],
    this.params = TextGenerationParams.balanced,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final TextStoryMode mode;
  final String title;
  final String folder;
  final String modelId;
  final String? providerId;
  final String memory;
  final String authorsNote;
  final String genre;
  final String tags;
  final TextAdventureNotes adventureNotes;
  final List<TextStoryBlock> blocks;
  final List<TextAdventureSuggestion> suggestions;
  final TextGenerationParams params;
  final DateTime createdAt;
  final DateTime updatedAt;

  int get totalCharacters =>
      blocks.fold<int>(0, (sum, b) => sum + b.activeText.length);

  int get turnCount => mode == TextStoryMode.adventure
      ? blocks
            .where(
              (b) =>
                  b.source == TextBlockSource.doAction ||
                  b.source == TextBlockSource.sayAction ||
                  b.source == TextBlockSource.prompt,
            )
            .length
            .clamp(1, 999999)
      : blocks.length;

  String get excerpt {
    for (final b in blocks.reversed) {
      final t = b.activeText.trim();
      if (t.isNotEmpty) return t;
    }
    return '';
  }

  TextStory copyWith({
    String? id,
    TextStoryMode? mode,
    String? title,
    String? folder,
    String? modelId,
    String? providerId,
    bool clearProviderId = false,
    String? memory,
    String? authorsNote,
    String? genre,
    String? tags,
    TextAdventureNotes? adventureNotes,
    List<TextStoryBlock>? blocks,
    List<TextAdventureSuggestion>? suggestions,
    TextGenerationParams? params,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => TextStory(
    id: id ?? this.id,
    mode: mode ?? this.mode,
    title: title ?? this.title,
    folder: folder ?? this.folder,
    modelId: modelId ?? this.modelId,
    providerId: clearProviderId ? null : (providerId ?? this.providerId),
    memory: memory ?? this.memory,
    authorsNote: authorsNote ?? this.authorsNote,
    genre: genre ?? this.genre,
    tags: tags ?? this.tags,
    adventureNotes: adventureNotes ?? this.adventureNotes,
    blocks: blocks ?? this.blocks,
    suggestions: suggestions ?? this.suggestions,
    params: params ?? this.params,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'mode': mode.name,
    'title': title,
    'folder': folder,
    'modelId': modelId,
    if (providerId != null) 'providerId': providerId,
    'memory': memory,
    'authorsNote': authorsNote,
    'genre': genre,
    'tags': tags,
    'adventureNotes': adventureNotes.toJson(),
    'blocks': blocks.map((b) => b.toJson()).toList(),
    if (suggestions.isNotEmpty)
      'suggestions': suggestions.map((s) => s.toJson()).toList(),
    'params': params.toJson(),
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory TextStory.fromJson(Map<String, dynamic> json) => TextStory(
    id: (json['id'] as String?) ?? '',
    mode: TextStoryMode.fromName(json['mode'] as String?),
    title: (json['title'] as String?) ?? '',
    folder: (json['folder'] as String?) ?? '',
    modelId: (json['modelId'] as String?) ?? TextModels.xialongV1,
    providerId: json['providerId'] as String?,
    memory: (json['memory'] as String?) ?? '',
    authorsNote: (json['authorsNote'] as String?) ?? '',
    genre: (json['genre'] as String?) ?? '',
    tags: (json['tags'] as String?) ?? '',
    adventureNotes: json['adventureNotes'] is Map<String, dynamic>
        ? TextAdventureNotes.fromJson(
            json['adventureNotes'] as Map<String, dynamic>,
          )
        : const TextAdventureNotes(),
    blocks: List.unmodifiable(
      ((json['blocks'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TextStoryBlock.fromJson),
    ),
    suggestions: List.unmodifiable(
      ((json['suggestions'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TextAdventureSuggestion.fromJson)
          .where((s) => s.text.isNotEmpty),
    ),
    params: json['params'] is Map<String, dynamic>
        ? TextGenerationParams.fromJson(json['params'] as Map<String, dynamic>)
        : TextGenerationParams.balanced,
    createdAt:
        DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
        DateTime.now(),
    updatedAt:
        DateTime.tryParse((json['updatedAt'] as String?) ?? '') ??
        DateTime.now(),
  );
}

/// 阅读与显示偏好。
@immutable
class TextReadingPrefs {
  const TextReadingPrefs({
    this.serifFont = false,
    this.fontSize = 15.5,
    this.columnWidth = 700,
    this.showProvenance = true,
    this.showIllustrations = true,
    this.showSuggestions = true,
  });

  final bool serifFont;
  final double fontSize;
  final double columnWidth;
  final bool showProvenance;
  final bool showIllustrations;
  final bool showSuggestions;

  TextReadingPrefs copyWith({
    bool? serifFont,
    double? fontSize,
    double? columnWidth,
    bool? showProvenance,
    bool? showIllustrations,
    bool? showSuggestions,
  }) => TextReadingPrefs(
    serifFont: serifFont ?? this.serifFont,
    fontSize: fontSize ?? this.fontSize,
    columnWidth: columnWidth ?? this.columnWidth,
    showProvenance: showProvenance ?? this.showProvenance,
    showIllustrations: showIllustrations ?? this.showIllustrations,
    showSuggestions: showSuggestions ?? this.showSuggestions,
  );

  Map<String, dynamic> toJson() => {
    'serifFont': serifFont,
    'fontSize': fontSize,
    'columnWidth': columnWidth,
    'showProvenance': showProvenance,
    'showIllustrations': showIllustrations,
    'showSuggestions': showSuggestions,
  };

  factory TextReadingPrefs.fromJson(Map<String, dynamic> json) =>
      TextReadingPrefs(
        serifFont: json['serifFont'] == true,
        fontSize: (json['fontSize'] as num?)?.toDouble() ?? 15.5,
        columnWidth: (json['columnWidth'] as num?)?.toDouble() ?? 700,
        showProvenance: json['showProvenance'] != false,
        showIllustrations: json['showIllustrations'] != false,
        showSuggestions: json['showSuggestions'] != false,
      );
}

/// 可选模型项（涵盖 NovelAI 官方新一代模型 + Studio 已配置的全部第三方模型协议）。
@immutable
class TextModelOption {
  const TextModelOption({
    required this.modelId,
    required this.displayName,
    required this.badge,
    required this.subtitle,
    this.providerId,
    this.isOfficialNai = true,
    this.baseUrl,
    this.protocol = 'openaiChatCompletions',
    this.availableReasoningEfforts = const [],
    this.logoAsset,
    this.providerMark,
    this.contextLimit = 28672,
    this.rolloverLimit = 8192,
  });

  final String modelId;
  final String displayName;
  final String badge;
  final String subtitle;
  final String? providerId;
  final bool isOfficialNai;
  final String? baseUrl;
  final String protocol;
  final List<String> availableReasoningEfforts;
  final String? logoAsset;
  final String? providerMark;
  final int contextLimit;
  final int rolloverLimit;

  String get selectionKey =>
      isOfficialNai ? 'nai::$modelId' : 'ext::${providerId ?? ''}::$modelId';

  static final _reasoningModelPattern = RegExp(
    r'(^|[/:\-_])(o1|o3|o4|gpt-5|claude-3[\.\-]7|claude-(?:sonnet|opus|haiku)?[\.\-]?[45]|gemini-2[\.\-]5|gemini-[34]|deepseek-r|reasoner|qwq|thinking|r1)',
    caseSensitive: false,
  );

  /// 模型是否支持思考强度子菜单（官方 NAI 模型一律不支持）。
  bool get supportsReasoningEffort {
    if (isOfficialNai) return false;
    if (availableReasoningEfforts.isNotEmpty) return true;
    return _reasoningModelPattern.hasMatch(modelId);
  }

  /// 模型可用的思考强度档位（不含顶部的 `auto` 跟随上游项）。
  List<String> get effectiveReasoningEfforts {
    if (!supportsReasoningEffort) return const [];
    if (availableReasoningEfforts.isNotEmpty) return availableReasoningEfforts;
    return const ['off', 'low', 'medium', 'high'];
  }
}

/// 用户自定义采样预设。
@immutable
class TextSamplingPreset {
  const TextSamplingPreset({
    required this.id,
    required this.name,
    this.description = '',
    required this.params,
  });

  final String id;
  final String name;
  final String description;
  final TextGenerationParams params;

  TextSamplingPreset copyWith({
    String? id,
    String? name,
    String? description,
    TextGenerationParams? params,
  }) => TextSamplingPreset(
    id: id ?? this.id,
    name: name ?? this.name,
    description: description ?? this.description,
    params: params ?? this.params,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'params': params.toJson(),
  };

  factory TextSamplingPreset.fromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String?) ?? '';
    final paramsJson = json['params'] is Map<String, dynamic>
        ? json['params'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return TextSamplingPreset(
      id: id,
      name: (json['name'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      params: TextGenerationParams.fromJson(paramsJson).copyWith(presetId: id),
    );
  }
}

/// 剧本开局模板。
@immutable
class TextScenarioTemplate {
  const TextScenarioTemplate({
    required this.id,
    required this.mode,
    required this.title,
    required this.description,
    required this.folder,
    required this.genre,
    required this.tags,
    required this.memory,
    required this.authorsNote,
    required this.opening,
    this.adventureNotes = const TextAdventureNotes(),
    this.initialSuggestions = const [],
    this.isCustom = false,
  });

  final String id;
  final TextStoryMode mode;
  final String title;
  final String description;
  final String folder;
  final String genre;
  final String tags;
  final String memory;
  final String authorsNote;
  final String opening;
  final TextAdventureNotes adventureNotes;
  final List<TextAdventureSuggestion> initialSuggestions;
  final bool isCustom;

  TextScenarioTemplate copyWith({
    String? id,
    TextStoryMode? mode,
    String? title,
    String? description,
    String? folder,
    String? genre,
    String? tags,
    String? memory,
    String? authorsNote,
    String? opening,
    TextAdventureNotes? adventureNotes,
    List<TextAdventureSuggestion>? initialSuggestions,
    bool? isCustom,
  }) => TextScenarioTemplate(
    id: id ?? this.id,
    mode: mode ?? this.mode,
    title: title ?? this.title,
    description: description ?? this.description,
    folder: folder ?? this.folder,
    genre: genre ?? this.genre,
    tags: tags ?? this.tags,
    memory: memory ?? this.memory,
    authorsNote: authorsNote ?? this.authorsNote,
    opening: opening ?? this.opening,
    adventureNotes: adventureNotes ?? this.adventureNotes,
    initialSuggestions: initialSuggestions ?? this.initialSuggestions,
    isCustom: isCustom ?? this.isCustom,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'mode': mode.name,
    'title': title,
    'description': description,
    'folder': folder,
    'genre': genre,
    'tags': tags,
    'memory': memory,
    'authorsNote': authorsNote,
    'opening': opening,
    'adventureNotes': adventureNotes.toJson(),
    if (initialSuggestions.isNotEmpty)
      'initialSuggestions': initialSuggestions.map((s) => s.toJson()).toList(),
    'isCustom': isCustom,
  };

  factory TextScenarioTemplate.fromJson(Map<String, dynamic> json) =>
      TextScenarioTemplate(
        id: (json['id'] as String?) ?? '',
        mode: TextStoryMode.fromName(json['mode'] as String?),
        title: (json['title'] as String?) ?? '',
        description: (json['description'] as String?) ?? '',
        folder: (json['folder'] as String?) ?? '',
        genre: (json['genre'] as String?) ?? '',
        tags: (json['tags'] as String?) ?? '',
        memory: (json['memory'] as String?) ?? '',
        authorsNote: (json['authorsNote'] as String?) ?? '',
        opening: (json['opening'] as String?) ?? '',
        adventureNotes: json['adventureNotes'] is Map<String, dynamic>
            ? TextAdventureNotes.fromJson(
                json['adventureNotes'] as Map<String, dynamic>,
              )
            : const TextAdventureNotes(),
        initialSuggestions: List.unmodifiable(
          ((json['initialSuggestions'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(TextAdventureSuggestion.fromJson)
              .where((s) => s.text.isNotEmpty),
        ),
        isCustom: json['isCustom'] != false,
      );
}

/// 中英文混合文本的轻量 Token 估算器（不引入重型离线 Tokenizer 依赖）。
int estimateTextTokens(String text) {
  if (text.isEmpty) return 0;
  var cjk = 0;
  var other = 0;
  for (final code in text.runes) {
    if ((code >= 0x4E00 && code <= 0x9FFF) ||
        (code >= 0x3040 && code <= 0x30FF) ||
        (code >= 0xAC00 && code <= 0xD7AF)) {
      cjk++;
    } else if (code > 0x20) {
      other++;
    }
  }
  return (cjk * 1.15 + other / 3.8).ceil();
}

/// 上下文拼装结果：既用于发送给 `text.novelai.net/oa/v1`，也用于界面「上下文预算检视」。
@immutable
class TextContextAssembly {
  const TextContextAssembly({
    required this.messages,
    required this.triggeredLorebooks,
    required this.memoryTokens,
    required this.lorebookTokens,
    required this.storyTokens,
    required this.authorsNoteTokens,
    required this.contextBudget,
    required this.stopSequences,
    required this.memoryPreview,
    required this.storyBodyText,
    this.systemPreview = '',
  });

  final List<Map<String, String>> messages;
  final List<TextLorebookEntry> triggeredLorebooks;
  final int memoryTokens;
  final int lorebookTokens;
  final int storyTokens;
  final int authorsNoteTokens;
  final int contextBudget;
  final List<String> stopSequences;
  final String memoryPreview;
  final String storyBodyText;
  final String systemPreview;

  int get totalTokens =>
      memoryTokens + lorebookTokens + storyTokens + authorsNoteTokens;

  /// 按照 Xialong v1 / GLM-4.6 最佳实践拼装上下文。
  static TextContextAssembly assemble({
    required TextStory story,
    required List<TextLorebookEntry> availableLorebooks,
    int contextBudget = 28672,
    String? steeringInstruction,
  }) {
    // 1. 扫描最近文本触发世界书关键词
    final recentText = story.blocks
        .skip(story.blocks.length > 24 ? story.blocks.length - 24 : 0)
        .map((b) => b.activeText)
        .join('\n');
    final scanPool = '$recentText\n${story.memory}\n${story.adventureNotes.toContextLine()}';
    final triggered = availableLorebooks
        .where(
          (entry) =>
              (entry.storyId == null || entry.storyId == story.id) &&
              entry.matchesText(scanPool),
        )
        .toList(growable: false);

    // 2. 构建 ATTG + 冒险便签 + Memory 顶部块
    final headerParts = <String>[];
    final attgParts = <String>[];
    if (story.title.trim().isNotEmpty) {
      attgParts.add('Title: ${story.title.trim()}');
    }
    if (story.genre.trim().isNotEmpty) {
      attgParts.add('Genre: ${story.genre.trim()}');
    }
    if (story.tags.trim().isNotEmpty) {
      attgParts.add('Tags: ${story.tags.trim()}');
    }
    if (attgParts.isNotEmpty) {
      headerParts.add('[ ${attgParts.join('; ')} ]');
    }
    if (story.mode == TextStoryMode.adventure && !story.adventureNotes.isEmpty) {
      headerParts.add(story.adventureNotes.toContextLine());
    }
    if (story.memory.trim().isNotEmpty) {
      headerParts.add(story.memory.trim());
    }
    final memoryBlock = headerParts.join('\n');
    final memoryTok = estimateTextTokens(memoryBlock);

    // 3. 构建命中的世界书块（按预算保护，不超过总窗口 25%）
    final maxLoreBudget = (contextBudget * 0.25).round();
    final includedLore = <TextLorebookEntry>[];
    var loreTok = 0;
    for (final entry in triggered) {
      final t = entry.estimatedTokens;
      if (loreTok + t <= maxLoreBudget || includedLore.isEmpty) {
        includedLore.add(entry);
        loreTok += t;
      }
    }
    final loreBlock = includedLore
        .map((e) => '---\n${e.name}:\n${e.content.trim()}')
        .join('\n');

    // 4. 格式化故事段落，倒数第 3 段位置插入 Author's Note，并做总预算裁剪
    final authorsNote = story.authorsNote.trim();
    final authorsNoteTok = estimateTextTokens(authorsNote);
    final remainingStoryBudget =
        (contextBudget - memoryTok - loreTok - authorsNoteTok - 256)
            .clamp(512, contextBudget);

    final formattedParagraphs = <String>[];
    for (final block in story.blocks) {
      final text = block.activeText.trim();
      if (text.isEmpty) continue;
      if (block.source == TextBlockSource.doAction ||
          block.source == TextBlockSource.sayAction) {
        formattedParagraphs.add('> $text');
      } else {
        formattedParagraphs.add(text);
      }
    }

    // 从末尾倒推保留预算内的最新段落
    final keptReversed = <String>[];
    var storyTok = 0;
    for (var i = formattedParagraphs.length - 1; i >= 0; i--) {
      final p = formattedParagraphs[i];
      final t = estimateTextTokens(p);
      if (keptReversed.isNotEmpty && storyTok + t > remainingStoryBudget) {
        break;
      }
      keptReversed.add(p);
      storyTok += t;
    }
    final keptParagraphs = keptReversed.reversed.toList();

    if (authorsNote.isNotEmpty) {
      final insertIndex = (keptParagraphs.length - 3).clamp(
        0,
        keptParagraphs.length,
      );
      keptParagraphs.insert(insertIndex, authorsNote);
    }

    final storyBody = keptParagraphs.join('\n\n');

    // 5. 组装 System 与 User 消息（支持前置自定义、保留/替换内置提示词、后置补充与尾部引导）
    final systemSections = <String>[];
    final prefixPrompt = story.params.systemPromptPrefix.trim();
    final customSystem = story.params.systemPrompt.trim();
    final replaceBuiltin = story.params.builtinPromptMode == 'replace';

    if (prefixPrompt.isNotEmpty) {
      systemSections.add(prefixPrompt);
    }
    if (!replaceBuiltin) {
      if (story.mode == TextStoryMode.adventure) {
        systemSections.add(
          'You are the narrator and game master of an immersive second-person text adventure. '
          'Continue the story directly in the same language and literary tone. '
          'Describe the immediate consequences of the player\'s action or dialogue vividly, '
          'never write actions or dialogue on behalf of the player, and never output a ">" action line.',
        );
      } else {
        systemSections.add(
          'You are a creative fiction co-writer. Continue the story seamlessly from the exact last sentence '
          'in the same language, tense, and style without meta commentary or summaries.',
        );
      }
    }
    if (customSystem.isNotEmpty) {
      systemSections.add(customSystem);
    }
    final systemDirectivePreview = systemSections.join('\n\n');
    if (memoryBlock.isNotEmpty) systemSections.add(memoryBlock);
    if (loreBlock.isNotEmpty) systemSections.add(loreBlock);

    final userPromptBuffer = StringBuffer(storyBody);
    final postHistory = story.params.postHistoryInstruction.trim();
    if (postHistory.isNotEmpty) {
      if (userPromptBuffer.isNotEmpty) {
        userPromptBuffer.writeln();
        userPromptBuffer.writeln();
      }
      userPromptBuffer.write(postHistory);
    }
    final steer = steeringInstruction?.trim() ?? '';
    if (steer.isNotEmpty) {
      userPromptBuffer.writeln();
      userPromptBuffer.writeln();
      userPromptBuffer.write('[ Direction for next continuation: $steer ]');
    }

    final messages = <Map<String, String>>[
      {'role': 'system', 'content': systemSections.join('\n\n')},
      {
        'role': 'user',
        'content': userPromptBuffer.toString().trim().isEmpty
            ? 'Begin the story.'
            : userPromptBuffer.toString(),
      },
    ];

    final stops = <String>{
      ...story.params.stopSequences
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty),
      if (story.mode == TextStoryMode.adventure) '\n>',
    }.toList(growable: false);

    return TextContextAssembly(
      messages: List.unmodifiable(messages),
      triggeredLorebooks: List.unmodifiable(includedLore),
      memoryTokens: memoryTok,
      lorebookTokens: loreTok,
      storyTokens: storyTok,
      authorsNoteTokens: authorsNoteTok,
      contextBudget: contextBudget,
      stopSequences: List.unmodifiable(stops),
      memoryPreview: memoryBlock,
      storyBodyText: storyBody,
      systemPreview: systemDirectivePreview,
    );
  }
}

/// 格式化玩家行动或对话文本。
String formatAdventurePlayerInput(TextComposerMode mode, String rawInput) {
  final trimmed = rawInput.trim();
  if (trimmed.isEmpty) return '';
  if (mode == TextComposerMode.sayAction) {
    final stripped = trimmed.replaceAll(RegExp(r'^[“"「]|[”"」]$'), '');
    final hasCjk = RegExp(r'[\u4E00-\u9FFF]').hasMatch(stripped);
    return hasCjk ? '你说道：“$stripped”' : 'You say, "$stripped"';
  }
  if (mode == TextComposerMode.doAction) {
    final hasCjk = RegExp(r'[\u4E00-\u9FFF]').hasMatch(trimmed);
    if (hasCjk) {
      return trimmed.startsWith('你') ? trimmed : '你$trimmed';
    }
    return trimmed.toLowerCase().startsWith('you ') ? trimmed : 'You $trimmed';
  }
  return trimmed;
}

/// 兼容导入 NovelAI `.story` / `.scenario` JSON 与 W.O.F 原生格式。
TextStory? parseImportedStoryJson(String rawJson, {required String newId}) {
  final decoded = jsonDecode(rawJson);
  if (decoded is! Map<String, dynamic>) return null;
  if (decoded['blocks'] is List) {
    return TextStory.fromJson(decoded).copyWith(
      id: newId,
      updatedAt: DateTime.now(),
    );
  }
  // NovelAI 官网 .scenario / .story 简化结构兼容
  final title =
      (decoded['title'] as String?) ??
      ((decoded['story'] as Map?)?['title'] as String?) ??
      'Imported Story';
  final promptText =
      (decoded['prompt'] as String?) ??
      ((decoded['story'] as Map?)?['text'] as String?) ??
      '';
  final contextList = decoded['context'] as List?;
  String memory = '';
  String authorsNote = '';
  if (contextList != null && contextList.isNotEmpty) {
    if (contextList.first is Map) {
      memory = ((contextList.first as Map)['text'] as String?) ?? '';
    }
    if (contextList.length > 1 && contextList[1] is Map) {
      authorsNote = ((contextList[1] as Map)['text'] as String?) ?? '';
    }
  }
  final isAdventure =
      (decoded['scenarioVersion'] != null &&
          promptText.contains('\n>')) ||
      ((decoded['tags'] as List?)?.any(
            (t) => t.toString().toLowerCase().contains('adventure'),
          ) ??
          false);
  final now = DateTime.now();
  return TextStory(
    id: newId,
    mode: isAdventure ? TextStoryMode.adventure : TextStoryMode.story,
    title: title,
    memory: memory,
    authorsNote: authorsNote,
    blocks: [
      if (promptText.trim().isNotEmpty)
        TextStoryBlock(
          id: '${newId}_b1',
          source: TextBlockSource.prompt,
          branches: [promptText.trim()],
          createdAt: now,
        ),
    ],
    createdAt: now,
    updatedAt: now,
  );
}

/// 兼容导入 NovelAI `.lorebook` JSON 与 W.O.F 词条数组。
List<TextLorebookEntry> parseImportedLorebookJson(
  String rawJson, {
  required String Function() idGenerator,
}) {
  final decoded = jsonDecode(rawJson);
  List<dynamic>? rawEntries;
  if (decoded is List) {
    rawEntries = decoded;
  } else if (decoded is Map<String, dynamic>) {
    rawEntries = (decoded['entries'] as List?) ?? (decoded['lorebook'] as List?);
  }
  if (rawEntries == null) return const [];
  final result = <TextLorebookEntry>[];
  for (final item in rawEntries.whereType<Map<String, dynamic>>()) {
    final entry = TextLorebookEntry.fromJson(item);
    if (entry.name.trim().isEmpty && entry.content.trim().isEmpty) continue;
    result.add(
      entry.copyWith(
        id: idGenerator(),
        name: entry.name.trim().isEmpty ? 'Untitled' : entry.name.trim(),
        clearStoryId: true,
      ),
    );
  }
  return result;
}
