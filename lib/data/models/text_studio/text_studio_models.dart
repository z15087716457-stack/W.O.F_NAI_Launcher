import 'dart:convert';
import 'package:crypto/crypto.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

import '../game_project.dart';
import 'text_narrative_stage_parser.dart';

export 'text_narrative_stage_parser.dart' show TextRevealSpeed;

import 'text_action_deck_models.dart';
import 'text_dice_engine.dart';
import 'text_lorebook_evaluator.dart';
import 'text_pixel_icons_data.dart';
import 'text_soundscape_models.dart';
import 'text_stage_visual_models.dart';

export 'text_action_deck_models.dart';
export 'text_dice_engine.dart';
export 'text_lorebook_evaluator.dart';
export 'text_pixel_icons_data.dart';
export 'text_soundscape_models.dart';
export 'text_stage_visual_models.dart';

part 'text_worldline.dart';
part 'stage_reading.dart';
part 'rp_run.dart';
part 'rp_recall.dart';
part 'text_story_art.dart';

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

/// 故事驱动引擎：创建时锁定，不可中途互换。
enum TextStoryEngine {
  officialNai,
  thirdParty;

  static TextStoryEngine fromName(
    String? raw, {
    required String fallbackModelId,
    String? fallbackProviderId,
  }) {
    if (raw == 'officialNai') return TextStoryEngine.officialNai;
    if (raw == 'thirdParty') return TextStoryEngine.thirdParty;
    if (fallbackProviderId != null && fallbackProviderId.trim().isNotEmpty) {
      return TextStoryEngine.thirdParty;
    }
    return TextModels.officialModels.contains(fallbackModelId)
        ? TextStoryEngine.officialNai
        : TextStoryEngine.thirdParty;
  }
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
  sayAction,
  oocUser,
  oocAi;

  bool get isOoc =>
      this == TextBlockSource.oocUser || this == TextBlockSource.oocAi;

  bool get isUserMessage =>
      this == TextBlockSource.doAction ||
      this == TextBlockSource.sayAction ||
      this == TextBlockSource.oocUser ||
      this == TextBlockSource.user;

  static TextBlockSource fromName(String? value) => switch (value) {
    'prompt' => TextBlockSource.prompt,
    'ai' => TextBlockSource.ai,
    'user' => TextBlockSource.user,
    'edited' => TextBlockSource.edited,
    'doAction' || 'do' => TextBlockSource.doAction,
    'sayAction' || 'say' => TextBlockSource.sayAction,
    'oocUser' || 'ooc_user' => TextBlockSource.oocUser,
    'oocAi' || 'ooc_ai' => TextBlockSource.oocAi,
    _ => TextBlockSource.user,
  };
}

/// 底栏输入用途模式（按引擎与故事模式分治：
/// - NovelAI 官方引擎严格对齐官网：冒险仅 `行动 / 对话 / 剧情`（Do / Say / Story）3 态，小说仅纯续写 1 态；
/// - 第三方 Pi 框架：冒险为 `行动 / 对话 / 幕后` 3 态，小说为 `正文 / 幕后` 2 态）。
enum TextComposerMode {
  doAction,
  sayAction,
  story,
  ooc,
  instruct;

  static List<TextComposerMode> forStoryMode(
    TextStoryMode mode, {
    bool isThirdParty = false,
  }) {
    if (mode == TextStoryMode.adventure) {
      return isThirdParty
          ? const [
              TextComposerMode.doAction,
              TextComposerMode.sayAction,
              TextComposerMode.ooc,
            ]
          : const [
              TextComposerMode.doAction,
              TextComposerMode.sayAction,
              TextComposerMode.story,
            ];
    }
    return isThirdParty
        ? const [TextComposerMode.story, TextComposerMode.ooc]
        : const [TextComposerMode.story];
  }
}

extension TextStoryComposerMode on TextStory {
  TextComposerMode composerModeFor(TextComposerMode selected) {
    final modes = TextComposerMode.forStoryMode(
      mode,
      isThirdParty: isThirdPartyEngine,
    );
    return modes.contains(selected) ? selected : modes.first;
  }
}

/// 挂接在剧情段落下的场景插图。
@immutable
class TextSceneIllustration {
  const TextSceneIllustration({
    required this.title,
    this.imagePath,
    this.additional = const [],
    this.prompt = '',
    this.collapsed = false,
  });

  final String title;
  final String? imagePath;
  final List<String> additional;
  List<String> get paths => [if (imagePath != null) imagePath!, ...additional];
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
    additional: clearImagePath ? const [] : additional,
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

/// 第三方故事右侧动态面板卡片的原生与扩展排版形态（初始 100% 空白零模板）。
enum TextStoryBoardCardKind {
  text,
  tags,
  kv,
  list,
  meters,
  svg,
  scene;

  static TextStoryBoardCardKind fromName(String? raw) =>
      switch (raw?.trim().toLowerCase()) {
        'tags' => TextStoryBoardCardKind.tags,
        'kv' => TextStoryBoardCardKind.kv,
        'list' => TextStoryBoardCardKind.list,
        'meter' || 'meters' => TextStoryBoardCardKind.meters,
        'svg' => TextStoryBoardCardKind.svg,
        'scene' => TextStoryBoardCardKind.scene,
        _ => TextStoryBoardCardKind.text,
      };
}

/// 动态面板 `meters` 卡片单条数值槽（如 HP、SAN、好感度、闭园倒计时）。
@immutable
class TextStoryBoardMeter {
  const TextStoryBoardMeter({
    required this.label,
    required this.value,
    required this.max,
    this.unit = '',
    this.tone = 'accent',
    this.note = '',
  });

  final String label;
  final double value;
  final double max;
  final String unit;
  final String tone; // 'accent' | 'ok' | 'warn' | 'err' | 'muted'
  final String note;

  double get ratio => max <= 0 ? 0.0 : (value / max).clamp(0.0, 1.0);

  String get formattedReadout {
    String fmt(double n) =>
        n == n.roundToDouble() ? n.round().toString() : n.toStringAsFixed(1);
    if (unit.trim().isNotEmpty) {
      return '${fmt(value)} / ${fmt(max)} ${unit.trim()}';
    }
    return '${fmt(value)} / ${fmt(max)}';
  }

  TextStoryBoardMeter copyWith({
    String? label,
    double? value,
    double? max,
    String? unit,
    String? tone,
    String? note,
  }) => TextStoryBoardMeter(
    label: label ?? this.label,
    value: value ?? this.value,
    max: max ?? this.max,
    unit: unit ?? this.unit,
    tone: tone ?? this.tone,
    note: note ?? this.note,
  );

  Map<String, dynamic> toJson() => {
    'label': label,
    'value': value,
    'max': max,
    if (unit.isNotEmpty) 'unit': unit,
    if (tone != 'accent') 'tone': tone,
    if (note.isNotEmpty) 'note': note,
  };

  factory TextStoryBoardMeter.fromJson(Map<String, dynamic> json) =>
      TextStoryBoardMeter(
        label: (json['label'] as String? ?? '').trim(),
        value: (json['value'] as num?)?.toDouble() ?? 0,
        max: (json['max'] as num?)?.toDouble() ?? 100,
        unit: (json['unit'] as String? ?? '').trim(),
        tone: (json['tone'] as String? ?? 'accent').trim(),
        note: (json['note'] as String? ?? '').trim(),
      );
}

/// 第三方 Pi 引擎动态自定义侧栏卡片（初始为空，由模型或用户按题材自由创建与维护）。
///
/// 支持三层原语：
/// 1. 基础数据卡：`text` / `tags` / `kv` / `list` / `meters`
/// 2. 原生矢量卡：`svg`（纯矢量源码仅用于渲染，`summary` 进每轮上下文）
/// 3. 沙盒微场景：`scene`（`html` + `sceneState` + `summary`/`stateSchema` 三段解耦，
///    每张卡可绑定独立工匠子代理持久化会话 `forgeSessionFile`）
@immutable
class TextStoryBoardCard {
  const TextStoryBoardCard({
    required this.id,
    required this.title,
    this.kind = TextStoryBoardCardKind.text,
    this.text = '',
    this.items = const [],
    this.entries = const {},
    this.checked = const [],
    this.meters = const [],
    this.svg = '',
    this.html = '',
    this.previousHtml = '',
    this.summary = '',
    this.sceneState = const {},
    this.stateSchema = const {},
    this.actionsEmitted = const [],
    this.forgeSessionFile,
    this.rpFields = const [],
    this.icon = '',
    this.tone = '',
    this.titleBorder = false,
    this.titleFill = false,
    this.collapsed = false,
    this.pinToContext = true,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final TextStoryBoardCardKind kind;
  final String text;
  final List<String> items;
  final Map<String, String> entries;
  final List<bool> checked;
  final List<TextStoryBoardMeter> meters;
  final String svg;
  final String html;
  final String previousHtml;
  final String summary;
  final Map<String, dynamic> sceneState;
  final Map<String, String> stateSchema;
  final List<String> actionsEmitted;
  final String? forgeSessionFile;
  final List<String> rpFields;
  List<String> get editableRpFields => switch (kind) {
    TextStoryBoardCardKind.text => ['text'],
    TextStoryBoardCardKind.kv => entries.keys.toList(),
    TextStoryBoardCardKind.meters => meters.map((m) => m.label).toList(),
    TextStoryBoardCardKind.tags || TextStoryBoardCardKind.list => ['items'],
    TextStoryBoardCardKind.scene => [
      for (final e in sceneState.entries)
        if (e.value is bool || e.value is num || e.value is String) e.key,
    ],
    TextStoryBoardCardKind.svg => const [],
  };

  /// 可选 204 像素图标键（空 = 纯文字标题，不显示图标）。
  final String icon;

  /// 可选标题自定义主色（空 = 中性文字；支持语义色或任意 `#RRGGBB`）。
  final String tone;

  /// 是否在卡片标题外叠加 1px 主题色细框。
  final bool titleBorder;

  /// 是否在卡片标题底面叠加低饱和主题色柔和填充。
  final bool titleFill;

  final bool collapsed;
  final bool pinToContext;
  final DateTime updatedAt;

  bool get isScene => kind == TextStoryBoardCardKind.scene;
  bool get canRollbackScene =>
      isScene && previousHtml.trim().isNotEmpty && previousHtml != html;

  String toContextSnippet() {
    final buf = StringBuffer('[$title]\n');
    switch (kind) {
      case TextStoryBoardCardKind.text:
        if (text.trim().isEmpty) return '';
        buf.write(text.trim());
      case TextStoryBoardCardKind.tags:
        final clean = items
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (clean.isEmpty) return '';
        buf.write(clean.join(', '));
      case TextStoryBoardCardKind.kv:
        final lines = <String>[];
        entries.forEach((k, v) {
          if (k.trim().isNotEmpty || v.trim().isNotEmpty) {
            lines.add('${k.trim()}: ${v.trim()}');
          }
        });
        if (lines.isEmpty) return '';
        buf.write(lines.join('\n'));
      case TextStoryBoardCardKind.list:
        final lines = <String>[];
        for (var i = 0; i < items.length; i++) {
          final item = items[i].trim();
          if (item.isEmpty) continue;
          final done = i < checked.length && checked[i];
          lines.add('${done ? '[x]' : '[ ]'} $item');
        }
        if (lines.isEmpty) return '';
        buf.write(lines.join('\n'));
      case TextStoryBoardCardKind.meters:
        final lines = <String>[];
        for (final m in meters) {
          if (m.label.trim().isEmpty) continue;
          final notePart = m.note.isNotEmpty ? ' (${m.note})' : '';
          lines.add('${m.label}: ${m.formattedReadout}$notePart');
        }
        if (lines.isEmpty) return '';
        buf.write(lines.join('\n'));
      case TextStoryBoardCardKind.svg:
        // 严禁把原始 <svg> 源码塞进每轮上下文，仅附挂紧凑摘要
        final cleanSummary = summary.trim().isNotEmpty
            ? summary.trim()
            : text.trim();
        if (cleanSummary.isEmpty && svg.trim().isEmpty) return '';
        buf.write(
          cleanSummary.isNotEmpty ? cleanSummary : '(Vector illustration card)',
        );
      case TextStoryBoardCardKind.scene:
        // 严禁把原始 HTML/JS 源码塞进每轮上下文；仅附挂 ~80 token 契约摘要 + 轻量实时 state
        if (summary.trim().isEmpty &&
            sceneState.isEmpty &&
            html.trim().isEmpty) {
          return '';
        }
        final lines = <String>[
          'Interactive Scene (id=$id)',
          if (summary.trim().isNotEmpty) 'Summary: ${summary.trim()}',
          if (sceneState.isNotEmpty) 'State: ${jsonEncode(sceneState)}',
          if (stateSchema.isNotEmpty)
            'Patchable fields: ${stateSchema.entries.map((e) => "${e.key}(${e.value})").join(", ")}',
        ];
        buf.write(lines.join('\n'));
    }
    return buf.toString();
  }

  TextStoryBoardCard copyWith({
    String? id,
    String? title,
    TextStoryBoardCardKind? kind,
    String? text,
    List<String>? items,
    Map<String, String>? entries,
    List<bool>? checked,
    List<TextStoryBoardMeter>? meters,
    String? svg,
    String? html,
    String? previousHtml,
    String? summary,
    Map<String, dynamic>? sceneState,
    Map<String, String>? stateSchema,
    List<String>? actionsEmitted,
    String? forgeSessionFile,
    List<String>? rpFields,
    bool clearForgeSessionFile = false,
    String? icon,
    String? tone,
    bool? titleBorder,
    bool? titleFill,
    bool? collapsed,
    bool? pinToContext,
    DateTime? updatedAt,
  }) => TextStoryBoardCard(
    id: id ?? this.id,
    title: title ?? this.title,
    kind: kind ?? this.kind,
    text: text ?? this.text,
    items: items ?? this.items,
    entries: entries ?? this.entries,
    checked: checked ?? this.checked,
    meters: meters ?? this.meters,
    svg: svg ?? this.svg,
    html: html ?? this.html,
    previousHtml: previousHtml ?? this.previousHtml,
    summary: summary ?? this.summary,
    sceneState: sceneState ?? this.sceneState,
    stateSchema: stateSchema ?? this.stateSchema,
    actionsEmitted: actionsEmitted ?? this.actionsEmitted,
    rpFields: rpFields ?? this.rpFields,
    forgeSessionFile: clearForgeSessionFile
        ? null
        : (forgeSessionFile ?? this.forgeSessionFile),
    icon: icon ?? this.icon,
    tone: tone ?? this.tone,
    titleBorder: titleBorder ?? this.titleBorder,
    titleFill: titleFill ?? this.titleFill,
    collapsed: collapsed ?? this.collapsed,
    pinToContext: pinToContext ?? this.pinToContext,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'kind': kind.name,
    if (text.isNotEmpty) 'text': text,
    if (items.isNotEmpty) 'items': items,
    if (entries.isNotEmpty) 'entries': entries,
    if (checked.isNotEmpty) 'checked': checked,
    if (meters.isNotEmpty) 'meters': meters.map((m) => m.toJson()).toList(),
    if (svg.isNotEmpty) 'svg': svg,
    if (html.isNotEmpty) 'html': html,
    if (rpFields.isNotEmpty) 'rpFields': rpFields,
    if (previousHtml.isNotEmpty) 'previousHtml': previousHtml,
    if (summary.isNotEmpty) 'summary': summary,
    if (sceneState.isNotEmpty) 'sceneState': sceneState,
    if (stateSchema.isNotEmpty) 'stateSchema': stateSchema,
    if (actionsEmitted.isNotEmpty) 'actionsEmitted': actionsEmitted,
    if (forgeSessionFile != null && forgeSessionFile!.isNotEmpty)
      'forgeSessionFile': forgeSessionFile,
    if (icon.isNotEmpty) 'icon': icon,
    if (tone.isNotEmpty) 'tone': tone,
    if (titleBorder) 'titleBorder': true,
    if (titleFill) 'titleFill': true,
    if (collapsed) 'collapsed': true,
    if (!pinToContext) 'pinToContext': false,
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory TextStoryBoardCard.fromJson(Map<String, dynamic> json) {
    final rawEntries = json['entries'];
    final parsedEntries = <String, String>{};
    if (rawEntries is Map) {
      rawEntries.forEach((k, v) {
        parsedEntries[k.toString()] = v?.toString() ?? '';
      });
    }
    final rawMeters = json['meters'];
    final parsedMeters = <TextStoryBoardMeter>[];
    if (rawMeters is List) {
      for (final item in rawMeters.whereType<Map>()) {
        final m = TextStoryBoardMeter.fromJson(Map<String, dynamic>.from(item));
        if (m.label.isNotEmpty) parsedMeters.add(m);
      }
    }
    final rawSceneState = json['sceneState'];
    final parsedSceneState = rawSceneState is Map
        ? Map<String, dynamic>.from(rawSceneState)
        : const <String, dynamic>{};
    final rawSchema = json['stateSchema'];
    final parsedSchema = <String, String>{};
    if (rawSchema is Map) {
      rawSchema.forEach((k, v) {
        parsedSchema[k.toString()] = v?.toString() ?? '';
      });
    }
    final rawForgeSession = (json['forgeSessionFile'] as String?)?.trim();
    return TextStoryBoardCard(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      kind: TextStoryBoardCardKind.fromName(json['kind'] as String?),
      text: (json['text'] as String?) ?? '',
      items: List.unmodifiable(
        ((json['items'] as List?) ?? const []).map((e) => e.toString()),
      ),
      entries: Map.unmodifiable(parsedEntries),
      checked: List.unmodifiable(
        ((json['checked'] as List?) ?? const []).map((e) => e == true),
      ),
      meters: List.unmodifiable(parsedMeters),
      svg: (json['svg'] as String?) ?? '',
      html: (json['html'] as String?) ?? '',
      rpFields: List<String>.from(json['rpFields'] as List? ?? const []),
      previousHtml: (json['previousHtml'] as String?) ?? '',
      summary: (json['summary'] as String?) ?? '',
      sceneState: Map.unmodifiable(parsedSceneState),
      stateSchema: Map.unmodifiable(parsedSchema),
      actionsEmitted: List.unmodifiable(
        ((json['actionsEmitted'] as List?) ?? const []).map(
          (e) => e.toString(),
        ),
      ),
      forgeSessionFile: (rawForgeSession != null && rawForgeSession.isNotEmpty)
          ? rawForgeSession
          : null,
      icon: (json['icon'] as String? ?? '').trim(),
      tone: (json['tone'] as String? ?? '').trim(),
      titleBorder: json['titleBorder'] == true || json['title_border'] == true,
      titleFill: json['titleFill'] == true || json['title_fill'] == true,
      collapsed: json['collapsed'] == true,
      pinToContext: json['pinToContext'] != false,
      updatedAt:
          DateTime.tryParse((json['updatedAt'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}

/// 第三方 Pi 引擎单次工具调用过程摘要（用于 Harness 过程条展示）。
@immutable
class TextStoryToolStep {
  const TextStoryToolStep({
    required this.id,
    required this.name,
    this.summary = '',
    this.inputDetail = '',
    this.status = 'done',
    this.resultSummary = '',
  });

  final String id;
  final String name;
  final String summary;
  final String inputDetail;
  final String status; // 'running' | 'done' | 'failed'
  final String resultSummary;

  TextStoryToolStep copyWith({
    String? id,
    String? name,
    String? summary,
    String? inputDetail,
    String? status,
    String? resultSummary,
  }) => TextStoryToolStep(
    id: id ?? this.id,
    name: name ?? this.name,
    summary: summary ?? this.summary,
    inputDetail: inputDetail ?? this.inputDetail,
    status: status ?? this.status,
    resultSummary: resultSummary ?? this.resultSummary,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (summary.isNotEmpty) 'summary': summary,
    if (inputDetail.isNotEmpty) 'inputDetail': inputDetail,
    'status': status,
    if (resultSummary.isNotEmpty) 'resultSummary': resultSummary,
  };

  factory TextStoryToolStep.fromJson(Map<String, dynamic> json) =>
      TextStoryToolStep(
        id: (json['id'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        summary: (json['summary'] as String?) ?? '',
        inputDetail: (json['inputDetail'] as String?) ?? '',
        status: (json['status'] as String?) ?? 'done',
        resultSummary: (json['resultSummary'] as String?) ?? '',
      );
}

/// 第三方引擎无损会话压缩检查点（画布保留上方历史原文，摘要可查可改可撤销）。
@immutable
class TextStoryCompactionCheckpoint {
  const TextStoryCompactionCheckpoint({
    required this.id,
    required this.upToBlockId,
    required this.summary,
    required this.compactedBlockCount,
    this.tokensBefore = 0,
    this.piEntryId,
    this.piParentEntryId,
    required this.createdAt,
  });

  final String id;
  final String upToBlockId;
  final String summary;
  final int compactedBlockCount;
  final int tokensBefore;
  final String? piEntryId;
  final String? piParentEntryId;
  final DateTime createdAt;

  TextStoryCompactionCheckpoint copyWith({
    String? id,
    String? upToBlockId,
    String? summary,
    int? compactedBlockCount,
    int? tokensBefore,
    String? piEntryId,
    bool clearPiEntryId = false,
    String? piParentEntryId,
    bool clearPiParentEntryId = false,
    DateTime? createdAt,
  }) => TextStoryCompactionCheckpoint(
    id: id ?? this.id,
    upToBlockId: upToBlockId ?? this.upToBlockId,
    summary: summary ?? this.summary,
    compactedBlockCount: compactedBlockCount ?? this.compactedBlockCount,
    tokensBefore: tokensBefore ?? this.tokensBefore,
    piEntryId: clearPiEntryId ? null : (piEntryId ?? this.piEntryId),
    piParentEntryId: clearPiParentEntryId
        ? null
        : (piParentEntryId ?? this.piParentEntryId),
    createdAt: createdAt ?? this.createdAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'upToBlockId': upToBlockId,
    'summary': summary,
    'compactedBlockCount': compactedBlockCount,
    if (tokensBefore > 0) 'tokensBefore': tokensBefore,
    if (piEntryId != null) 'piEntryId': piEntryId,
    if (piParentEntryId != null) 'piParentEntryId': piParentEntryId,
    'createdAt': createdAt.toIso8601String(),
  };

  factory TextStoryCompactionCheckpoint.fromJson(Map<String, dynamic> json) =>
      TextStoryCompactionCheckpoint(
        id: (json['id'] as String?) ?? '',
        upToBlockId: (json['upToBlockId'] as String?) ?? '',
        summary: (json['summary'] as String?) ?? '',
        compactedBlockCount:
            (json['compactedBlockCount'] as num?)?.toInt() ?? 0,
        tokensBefore: (json['tokensBefore'] as num?)?.toInt() ?? 0,
        piEntryId: json['piEntryId'] as String?,
        piParentEntryId: json['piParentEntryId'] as String?,
        createdAt:
            DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
            DateTime.now(),
      );
}

/// 左侧「本地故事」工作区文件夹（支持拖拽收纳故事、折叠记忆与自定义线稿图标；删夹保留故事）。
@immutable
class TextStoryFolder {
  const TextStoryFolder({
    required this.id,
    required this.name,
    this.iconName,
    this.collapsed = false,
    this.order = 0,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String? iconName;
  final bool collapsed;
  final int order;
  final DateTime createdAt;

  TextStoryFolder copyWith({
    String? id,
    String? name,
    String? iconName,
    bool clearIconName = false,
    bool? collapsed,
    int? order,
    DateTime? createdAt,
  }) => TextStoryFolder(
    id: id ?? this.id,
    name: name ?? this.name,
    iconName: clearIconName ? null : (iconName ?? this.iconName),
    collapsed: collapsed ?? this.collapsed,
    order: order ?? this.order,
    createdAt: createdAt ?? this.createdAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (iconName != null && iconName!.trim().isNotEmpty)
      'iconName': iconName!.trim(),
    if (collapsed) 'collapsed': true,
    if (order != 0) 'order': order,
    'createdAt': createdAt.toIso8601String(),
  };

  factory TextStoryFolder.fromJson(Map<String, dynamic> json) {
    final rawIcon = (json['iconName'] as String?)?.trim();
    return TextStoryFolder(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      iconName: (rawIcon != null && rawIcon.isNotEmpty) ? rawIcon : null,
      collapsed: json['collapsed'] == true,
      order: (json['order'] as num?)?.toInt() ?? 0,
      createdAt:
          DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}

/// 设定包轻重分级：
/// - `project`：完整设定项目（世界书 + 场景背景 + 音乐与音频 + 关联角色 + 预设开场背景）；
/// - `lorebook`：轻量世界书（纯词条包，适合类脑/ST 散装世界书，不展示多余空模块，随时可无损升级为完整设定项目）。
enum TextCodexPackKind {
  project,
  lorebook;

  static TextCodexPackKind fromName(String? raw) =>
      switch (raw?.trim().toLowerCase()) {
        'lorebook' || 'light' || 'lightweight' => TextCodexPackKind.lorebook,
        _ => TextCodexPackKind.project,
      };
}

/// 设定库「世界与设定包」文件夹分组（支持自定义排序、折叠收纳与拖拽整理）。
@immutable
class TextCodexFolder {
  const TextCodexFolder({
    required this.id,
    required this.name,
    this.collapsed = false,
    this.order = 0,
    required this.createdAt,
  });

  final String id;
  final String name;
  final bool collapsed;
  final int order;
  final DateTime createdAt;

  TextCodexFolder copyWith({
    String? id,
    String? name,
    bool? collapsed,
    int? order,
    DateTime? createdAt,
  }) => TextCodexFolder(
    id: id ?? this.id,
    name: name ?? this.name,
    collapsed: collapsed ?? this.collapsed,
    order: order ?? this.order,
    createdAt: createdAt ?? this.createdAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (collapsed) 'collapsed': true,
    if (order != 0) 'order': order,
    'createdAt': createdAt.toIso8601String(),
  };

  factory TextCodexFolder.fromJson(Map<String, dynamic> json) =>
      TextCodexFolder(
        id: (json['id'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        collapsed: json['collapsed'] == true,
        order: (json['order'] as num?)?.toInt() ?? 0,
        createdAt:
            DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
            DateTime.now(),
      );
}

/// 某篇故事会话针对单个已挂载设定包的局部排除/裁剪表（仅影响当前会话，不污染设定库母包）。
@immutable
class TextStoryPackExclusions {
  const TextStoryPackExclusions({
    this.backdropIds = const {},
    this.audioIds = const {},
    this.personaIds = const {},
    this.lorebookIds = const {},
  });

  static const TextStoryPackExclusions empty = TextStoryPackExclusions();

  final Set<String> backdropIds;
  final Set<String> audioIds;
  final Set<String> personaIds;
  final Set<String> lorebookIds;

  bool get isEmpty =>
      backdropIds.isEmpty &&
      audioIds.isEmpty &&
      personaIds.isEmpty &&
      lorebookIds.isEmpty;

  int get totalCount =>
      backdropIds.length +
      audioIds.length +
      personaIds.length +
      lorebookIds.length;

  TextStoryPackExclusions copyWith({
    Set<String>? backdropIds,
    Set<String>? audioIds,
    Set<String>? personaIds,
    Set<String>? lorebookIds,
  }) => TextStoryPackExclusions(
    backdropIds: backdropIds ?? this.backdropIds,
    audioIds: audioIds ?? this.audioIds,
    personaIds: personaIds ?? this.personaIds,
    lorebookIds: lorebookIds ?? this.lorebookIds,
  );

  Map<String, dynamic> toJson() => {
    if (backdropIds.isNotEmpty) 'backdropIds': backdropIds.toList(),
    if (audioIds.isNotEmpty) 'audioIds': audioIds.toList(),
    if (personaIds.isNotEmpty) 'personaIds': personaIds.toList(),
    if (lorebookIds.isNotEmpty) 'lorebookIds': lorebookIds.toList(),
  };

  factory TextStoryPackExclusions.fromJson(Map<String, dynamic> json) =>
      TextStoryPackExclusions(
        backdropIds: Set.unmodifiable(
          ((json['backdropIds'] as List?) ?? const [])
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty),
        ),
        audioIds: Set.unmodifiable(
          ((json['audioIds'] as List?) ?? const [])
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty),
        ),
        personaIds: Set.unmodifiable(
          ((json['personaIds'] as List?) ?? const [])
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty),
        ),
        lorebookIds: Set.unmodifiable(
          ((json['lorebookIds'] as List?) ?? const [])
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty),
        ),
      );
}

/// 独立的世界与设定包（与故事会话生命周期解耦，支持轻量世界书与完整设定项目两级形态，以及自定义文件夹和排序）。
@immutable
class TextLorebookGroup {
  const TextLorebookGroup({
    required this.id,
    required this.name,
    this.description = '',
    this.kind = TextCodexPackKind.project,
    this.folderId,
    this.order = 0,
    this.defaultBackdropId,
    this.lorebookCategories = LorebookCategories.defaultCategories,
    this.lorebookCategoryIcons = const {},
    this.stageBackdrops = const [],
    this.customAudioEntries = const [],
    this.linkedPersonaIds = const [],
    required this.createdAt,
  });

  final String id;
  final String name;
  final String description;
  final TextCodexPackKind kind;
  final String? folderId;
  final int order;
  final String? defaultBackdropId;
  final List<String> lorebookCategories;
  final Map<String, String> lorebookCategoryIcons;
  final List<TextStageBackdropAsset> stageBackdrops;
  final List<TextCustomAudioEntry> customAudioEntries;
  final List<String> linkedPersonaIds;
  final DateTime createdAt;

  bool get isLightweightLorebook => kind == TextCodexPackKind.lorebook;
  bool get isFullProject => kind == TextCodexPackKind.project;

  TextLorebookGroup copyWith({
    String? id,
    String? name,
    String? description,
    TextCodexPackKind? kind,
    String? folderId,
    bool clearFolderId = false,
    int? order,
    String? defaultBackdropId,
    bool clearDefaultBackdropId = false,
    List<String>? lorebookCategories,
    Map<String, String>? lorebookCategoryIcons,
    List<TextStageBackdropAsset>? stageBackdrops,
    List<TextCustomAudioEntry>? customAudioEntries,
    List<String>? linkedPersonaIds,
    DateTime? createdAt,
  }) => TextLorebookGroup(
    id: id ?? this.id,
    name: name ?? this.name,
    description: description ?? this.description,
    kind: kind ?? this.kind,
    folderId: clearFolderId ? null : (folderId ?? this.folderId),
    order: order ?? this.order,
    defaultBackdropId: clearDefaultBackdropId
        ? null
        : (defaultBackdropId ?? this.defaultBackdropId),
    lorebookCategories: lorebookCategories ?? this.lorebookCategories,
    lorebookCategoryIcons: lorebookCategoryIcons ?? this.lorebookCategoryIcons,
    stageBackdrops: stageBackdrops ?? this.stageBackdrops,
    customAudioEntries: customAudioEntries ?? this.customAudioEntries,
    linkedPersonaIds: linkedPersonaIds ?? this.linkedPersonaIds,
    createdAt: createdAt ?? this.createdAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (description.isNotEmpty) 'description': description,
    if (kind != TextCodexPackKind.project) 'kind': kind.name,
    if (folderId != null && folderId!.isNotEmpty) 'folderId': folderId,
    if (order != 0) 'order': order,
    if (defaultBackdropId != null && defaultBackdropId!.isNotEmpty)
      'defaultBackdropId': defaultBackdropId,
    if (!listEquals(lorebookCategories, LorebookCategories.defaultCategories))
      'lorebookCategories': lorebookCategories,
    if (lorebookCategoryIcons.isNotEmpty)
      'lorebookCategoryIcons': lorebookCategoryIcons,
    if (stageBackdrops.isNotEmpty)
      'stageBackdrops': stageBackdrops.map((b) => b.toJson()).toList(),
    if (customAudioEntries.isNotEmpty)
      'customAudioEntries': customAudioEntries.map((e) => e.toJson()).toList(),
    if (linkedPersonaIds.isNotEmpty) 'linkedPersonaIds': linkedPersonaIds,
    'createdAt': createdAt.toIso8601String(),
  };

  factory TextLorebookGroup.fromJson(Map<String, dynamic> json) {
    final rawFolderId = (json['folderId'] as String?)?.trim();
    final rawDefBg = (json['defaultBackdropId'] as String?)?.trim();
    return TextLorebookGroup(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      kind: TextCodexPackKind.fromName(json['kind'] as String?),
      folderId: (rawFolderId != null && rawFolderId.isNotEmpty)
          ? rawFolderId
          : null,
      order: (json['order'] as num?)?.toInt() ?? 0,
      defaultBackdropId: (rawDefBg != null && rawDefBg.isNotEmpty)
          ? rawDefBg
          : null,
      lorebookCategories:
          json.containsKey('lorebookCategories') &&
              json['lorebookCategories'] is List
          ? LorebookCategories.normalizeList(
              (json['lorebookCategories'] as List).map((e) => e.toString()),
            )
          : LorebookCategories.defaultCategories,
      lorebookCategoryIcons: json['lorebookCategoryIcons'] is Map
          ? LorebookCategories.normalizeIconMap({
              for (final e in (json['lorebookCategoryIcons'] as Map).entries)
                e.key.toString(): e.value.toString(),
            })
          : const {},
      stageBackdrops: List.unmodifiable(
        ((json['stageBackdrops'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextStageBackdropAsset.tryFromJson)
            .whereType<TextStageBackdropAsset>(),
      ),
      customAudioEntries: List.unmodifiable(
        ((json['customAudioEntries'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextCustomAudioEntry.fromJson)
            .where((e) => e.id.isNotEmpty && e.fileName.isNotEmpty),
      ),
      linkedPersonaIds: List.unmodifiable(
        ((json['linkedPersonaIds'] as List?) ?? const [])
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty),
      ),
      createdAt:
          DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}

/// 全局「通用素材库」：
/// - `stageBackdrops` / `customAudioEntries`：跨题材通用场景与自定义配乐/音效，按故事显式勾选 `useGeneralAssets` 暴露；
/// - `baseAudioEntries` / `builtinSoundOverrides`：全局「基础声库」（默认对所有第三方故事开放，支持自由新增、替换、单轨增益微调与移除隐藏）。
@immutable
class TextGeneralAssetPool {
  const TextGeneralAssetPool({
    this.stageBackdrops = const [],
    this.customAudioEntries = const [],
    this.baseAudioEntries = const [],
    this.builtinSoundOverrides = const {},
    this.lorebookCategories = defaultLoreCategories,
    this.lorebookCategoryIcons = const {},
  });

  /// 通用素材库默认只预置 1 个「规则」分类，不铺满 5 类；用户删空后持久化为 `[]`，永不自动复活。
  static const List<String> defaultLoreCategories = ['规则'];

  static const TextGeneralAssetPool empty = TextGeneralAssetPool();

  final List<TextStageBackdropAsset> stageBackdrops;
  final List<TextCustomAudioEntry> customAudioEntries;

  /// 用户自由新增到「基础声库（默认暴露）」的音频条目。
  final List<TextCustomAudioEntry> baseAudioEntries;

  /// 对内置 72 轨基础声库的全局覆写表（键为内置音轨 `id`）。
  final Map<String, TextBaseSoundOverride> builtinSoundOverrides;

  /// 通用素材库「通用词条」自由自定义分类清单与分类图标。
  final List<String> lorebookCategories;
  final Map<String, String> lorebookCategoryIcons;

  bool get isEmpty => stageBackdrops.isEmpty && customAudioEntries.isEmpty;
  int get totalCount => stageBackdrops.length + customAudioEntries.length;

  List<String> get hiddenBuiltinIds => List.unmodifiable(
    builtinSoundOverrides.values.where((o) => o.hidden).map((o) => o.id),
  );

  int get visibleBuiltinCount {
    final hiddenCount = builtinSoundOverrides.values
        .where((o) => o.hidden)
        .length;
    final total = kTextBuiltinAmbSounds.length + kTextBuiltinSfxSounds.length;
    return (total - hiddenCount).clamp(0, total);
  }

  TextGeneralAssetPool copyWith({
    List<TextStageBackdropAsset>? stageBackdrops,
    List<TextCustomAudioEntry>? customAudioEntries,
    List<TextCustomAudioEntry>? baseAudioEntries,
    Map<String, TextBaseSoundOverride>? builtinSoundOverrides,
    List<String>? lorebookCategories,
    Map<String, String>? lorebookCategoryIcons,
  }) => TextGeneralAssetPool(
    stageBackdrops: stageBackdrops ?? this.stageBackdrops,
    customAudioEntries: customAudioEntries ?? this.customAudioEntries,
    baseAudioEntries: baseAudioEntries ?? this.baseAudioEntries,
    builtinSoundOverrides: builtinSoundOverrides ?? this.builtinSoundOverrides,
    lorebookCategories: lorebookCategories ?? this.lorebookCategories,
    lorebookCategoryIcons: lorebookCategoryIcons ?? this.lorebookCategoryIcons,
  );

  Map<String, dynamic> toJson() => {
    if (stageBackdrops.isNotEmpty)
      'stageBackdrops': stageBackdrops.map((b) => b.toJson()).toList(),
    if (customAudioEntries.isNotEmpty)
      'customAudioEntries': customAudioEntries.map((e) => e.toJson()).toList(),
    if (baseAudioEntries.isNotEmpty)
      'baseAudioEntries': baseAudioEntries.map((e) => e.toJson()).toList(),
    if (builtinSoundOverrides.isNotEmpty)
      'builtinSoundOverrides': {
        for (final e in builtinSoundOverrides.entries)
          if (e.value.hasAnyCustomization) e.key: e.value.toJson(),
      },
    // 始终落盘以准确区分「用户主动删空 []」与「历史旧文件未配置」
    'lorebookCategories': lorebookCategories,
    if (lorebookCategoryIcons.isNotEmpty)
      'lorebookCategoryIcons': lorebookCategoryIcons,
  };

  factory TextGeneralAssetPool.fromJson(Map<String, dynamic> json) {
    final rawOverrides = json['builtinSoundOverrides'];
    final overrides = <String, TextBaseSoundOverride>{};
    if (rawOverrides is Map) {
      for (final entry in rawOverrides.entries) {
        final v = entry.value;
        if (v is Map<String, dynamic>) {
          final parsed = TextBaseSoundOverride.fromJson({
            ...v,
            if ((v['id'] as String? ?? '').trim().isEmpty)
              'id': entry.key.toString().trim(),
          });
          if (parsed.id.isNotEmpty && parsed.hasAnyCustomization) {
            overrides[parsed.id] = parsed;
          }
        }
      }
    }
    final loreCats =
        json.containsKey('lorebookCategories') &&
            json['lorebookCategories'] is List
        ? LorebookCategories.normalizeList(
            (json['lorebookCategories'] as List).map((e) => e.toString()),
          )
        : defaultLoreCategories;
    final loreCatIcons = json['lorebookCategoryIcons'] is Map
        ? LorebookCategories.normalizeIconMap(
            (json['lorebookCategoryIcons'] as Map).map(
              (k, v) => MapEntry(k.toString(), v?.toString() ?? ''),
            ),
          )
        : const <String, String>{};
    return TextGeneralAssetPool(
      stageBackdrops: List.unmodifiable(
        ((json['stageBackdrops'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextStageBackdropAsset.tryFromJson)
            .whereType<TextStageBackdropAsset>(),
      ),
      customAudioEntries: List.unmodifiable(
        ((json['customAudioEntries'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextCustomAudioEntry.fromJson)
            .where((e) => e.id.isNotEmpty && e.fileName.isNotEmpty),
      ),
      baseAudioEntries: List.unmodifiable(
        ((json['baseAudioEntries'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextCustomAudioEntry.fromJson)
            .where((e) => e.id.isNotEmpty && e.fileName.isNotEmpty),
      ),
      builtinSoundOverrides: Map.unmodifiable(overrides),
      lorebookCategories: loreCats,
      lorebookCategoryIcons: loreCatIcons,
    );
  }
}

/// 主动世界事件类型：
/// - `event`：暗线突发事件（计时期间对玩家隐形，到点后静默触发并呈现 B1 眉标）；
/// - `deadline`：明牌限时事件（输入栏上方呈现 A2 独立实时事件条，支持暂停/取消与边框动效）；
/// - `idle`：空闲冷场兜底（故事内手动开启，长时间无输入时由环境轻推一次）。
enum TextProactiveEventKind {
  event,
  deadline,
  idle;

  static TextProactiveEventKind fromName(String? raw) =>
      switch (raw?.trim().toLowerCase()) {
        'deadline' => TextProactiveEventKind.deadline,
        'idle' => TextProactiveEventKind.idle,
        _ => TextProactiveEventKind.event,
      };
}

/// A2 实时事件条边框动效（纯 GPU 矢量绘制，暂停 / reducedMotion 时自动静止）。
enum TextProactiveFx {
  sweep,
  pulse,
  tremor,
  glitch,
  beacon,
  none;

  static TextProactiveFx fromName(String? raw) =>
      switch (raw?.trim().toLowerCase()) {
        'pulse' => TextProactiveFx.pulse,
        'tremor' => TextProactiveFx.tremor,
        'glitch' => TextProactiveFx.glitch,
        'beacon' => TextProactiveFx.beacon,
        'none' => TextProactiveFx.none,
        _ => TextProactiveFx.sweep,
      };
}

/// 主动世界图标、语义色与短签规范化工具。
class TextProactiveVisuals {
  TextProactiveVisuals._();

  static const List<String> iconKeys = [
    'timer',
    'hourglass',
    'message',
    'phone',
    'door',
    'eye',
    'warning',
    'quake',
    'flame',
    'bolt',
    'shield',
    'skull',
    'heart',
    'radio',
    'weather',
    'spark',
  ];

  static const List<String> toneKeys = [
    'accent',
    'warn',
    'danger',
    'mystic',
    'emerald',
    'muted',
  ];

  static final RegExp _hex6Re = RegExp(r'^#[0-9A-Fa-f]{6}$');
  static final RegExp _hex3Re = RegExp(r'^#[0-9A-Fa-f]{3}$');

  static String defaultIconFor(TextProactiveEventKind kind) => switch (kind) {
    TextProactiveEventKind.deadline => 'timer',
    TextProactiveEventKind.idle => 'weather',
    TextProactiveEventKind.event => 'bolt',
  };

  static String defaultToneFor(TextProactiveEventKind kind) => switch (kind) {
    TextProactiveEventKind.deadline => 'accent',
    TextProactiveEventKind.idle => 'muted',
    TextProactiveEventKind.event => 'accent',
  };

  static String normalizeIcon(
    String? raw, {
    required TextProactiveEventKind kind,
  }) => resolveTextPixelIconKey(raw, fallback: defaultIconFor(kind));

  static String normalizeTone(
    String? raw, {
    required TextProactiveEventKind kind,
  }) {
    final s = (raw ?? '').trim();
    if (s.isEmpty) return defaultToneFor(kind);
    final lower = s.toLowerCase();
    if (toneKeys.contains(lower)) return lower;
    if (_hex6Re.hasMatch(s)) return s.toUpperCase();
    if (_hex3Re.hasMatch(s)) {
      final r = s[1];
      final g = s[2];
      final b = s[3];
      return '#$r$r$g$g$b$b'.toUpperCase();
    }
    return defaultToneFor(kind);
  }

  static String normalizeTag(String? raw) {
    final cleaned = (raw ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.length <= 12) return cleaned;
    return cleaned.substring(0, 12).trim();
  }
}

/// 挂接在主动触发正文段落上的 B1 极轻眉标元信息（段落仍保持标准 `TextBlockSource.ai`）。
@immutable
class TextProactiveBlockMeta {
  const TextProactiveBlockMeta({
    required this.kind,
    this.tag = '',
    this.icon = '',
    this.tone = '',
  });

  final TextProactiveEventKind kind;
  final String tag;
  final String icon;
  final String tone;

  String get effectiveIcon =>
      TextProactiveVisuals.normalizeIcon(icon, kind: kind);

  String get effectiveTone =>
      TextProactiveVisuals.normalizeTone(tone, kind: kind);

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    if (tag.trim().isNotEmpty) 'tag': tag.trim(),
    if (icon.trim().isNotEmpty) 'icon': icon.trim(),
    if (tone.trim().isNotEmpty) 'tone': tone.trim(),
  };

  factory TextProactiveBlockMeta.fromJson(Map<String, dynamic> json) {
    final kind = TextProactiveEventKind.fromName(json['kind'] as String?);
    return TextProactiveBlockMeta(
      kind: kind,
      tag: TextProactiveVisuals.normalizeTag(json['tag'] as String?),
      icon: TextProactiveVisuals.normalizeIcon(
        json['icon'] as String?,
        kind: kind,
      ),
      tone: TextProactiveVisuals.normalizeTone(
        json['tone'] as String?,
        kind: kind,
      ),
    );
  }
}

/// GM 通过 `schedule_event` 预约的待触发世界事件（仅当前前台活跃故事计时，切走自动冻结剩余秒数）。
@immutable
class TextScheduledEvent {
  const TextScheduledEvent({
    required this.id,
    required this.kind,
    required this.delaySeconds,
    required this.remainingSeconds,
    required this.prompt,
    this.label = '',
    this.tag = '',
    this.icon = '',
    this.tone = '',
    this.fx = TextProactiveFx.sweep,
    this.sfx = '',
    this.sfxFilter = TextAudioFilter.none,
    this.sfxPan = 0.0,
    this.cancelOnUserInput = true,
    this.paused = false,
    required this.createdAt,
  });

  static const int minDelaySeconds = 10;
  static const int maxDelaySeconds = 600;

  final String id;
  final TextProactiveEventKind kind;
  final int delaySeconds;
  final double remainingSeconds;
  final String prompt;
  final String label;
  final String tag;
  final String icon;
  final String tone;
  final TextProactiveFx fx;
  final String sfx;
  final TextAudioFilter sfxFilter;
  final double sfxPan;
  final bool cancelOnUserInput;
  final bool paused;
  final DateTime createdAt;

  bool get isDeadline => kind == TextProactiveEventKind.deadline;

  String get effectiveIcon =>
      TextProactiveVisuals.normalizeIcon(icon, kind: kind);

  String get effectiveTone =>
      TextProactiveVisuals.normalizeTone(tone, kind: kind);

  double get progressFraction => delaySeconds <= 0
      ? 0.0
      : (remainingSeconds / delaySeconds).clamp(0.0, 1.0);

  TextProactiveBlockMeta toBlockMeta() => TextProactiveBlockMeta(
    kind: kind,
    tag: tag,
    icon: effectiveIcon,
    tone: effectiveTone,
  );

  TextScheduledEvent copyWith({
    String? id,
    TextProactiveEventKind? kind,
    int? delaySeconds,
    double? remainingSeconds,
    String? prompt,
    String? label,
    String? tag,
    String? icon,
    String? tone,
    TextProactiveFx? fx,
    String? sfx,
    TextAudioFilter? sfxFilter,
    double? sfxPan,
    bool? cancelOnUserInput,
    bool? paused,
    DateTime? createdAt,
  }) => TextScheduledEvent(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    delaySeconds: delaySeconds ?? this.delaySeconds,
    remainingSeconds: remainingSeconds ?? this.remainingSeconds,
    prompt: prompt ?? this.prompt,
    label: label ?? this.label,
    tag: tag ?? this.tag,
    icon: icon ?? this.icon,
    tone: tone ?? this.tone,
    fx: fx ?? this.fx,
    sfx: sfx ?? this.sfx,
    sfxFilter: sfxFilter ?? this.sfxFilter,
    sfxPan: (sfxPan ?? this.sfxPan).clamp(-1.0, 1.0).toDouble(),
    cancelOnUserInput: cancelOnUserInput ?? this.cancelOnUserInput,
    paused: paused ?? this.paused,
    createdAt: createdAt ?? this.createdAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'delaySeconds': delaySeconds,
    'remainingSeconds': double.parse(remainingSeconds.toStringAsFixed(1)),
    'prompt': prompt,
    if (label.trim().isNotEmpty) 'label': label.trim(),
    if (tag.trim().isNotEmpty) 'tag': tag.trim(),
    if (icon.trim().isNotEmpty) 'icon': icon.trim(),
    if (tone.trim().isNotEmpty) 'tone': tone.trim(),
    if (fx != TextProactiveFx.sweep) 'fx': fx.name,
    if (sfx.trim().isNotEmpty) 'sfx': sfx.trim(),
    if (sfxFilter != TextAudioFilter.none) 'sfxFilter': sfxFilter.name,
    if (sfxPan.abs() > 0.01) 'sfxPan': double.parse(sfxPan.toStringAsFixed(2)),
    if (!cancelOnUserInput) 'cancelOnUserInput': false,
    if (paused) 'paused': true,
    'createdAt': createdAt.toIso8601String(),
  };

  factory TextScheduledEvent.fromJson(Map<String, dynamic> json) {
    final rawKind = TextProactiveEventKind.fromName(json['kind'] as String?);
    final kind = rawKind == TextProactiveEventKind.deadline
        ? TextProactiveEventKind.deadline
        : TextProactiveEventKind.event;
    final delay = ((json['delaySeconds'] as num?)?.toInt() ?? 20).clamp(
      minDelaySeconds,
      maxDelaySeconds,
    );
    final rem =
        ((json['remainingSeconds'] as num?)?.toDouble() ?? delay.toDouble())
            .clamp(0.0, delay.toDouble());
    return TextScheduledEvent(
      id: (json['id'] as String? ?? '').trim(),
      kind: kind,
      delaySeconds: delay,
      remainingSeconds: rem,
      prompt: (json['prompt'] as String? ?? '').trim(),
      label: (json['label'] as String? ?? '').trim(),
      tag: TextProactiveVisuals.normalizeTag(json['tag'] as String?),
      icon: TextProactiveVisuals.normalizeIcon(
        json['icon'] as String?,
        kind: kind,
      ),
      tone: TextProactiveVisuals.normalizeTone(
        json['tone'] as String?,
        kind: kind,
      ),
      fx: TextProactiveFx.fromName(json['fx'] as String?),
      sfx: (json['sfx'] as String? ?? '').trim(),
      sfxFilter: TextAudioFilter.fromName(
        (json['sfxFilter'] ?? json['sfx_filter']) as String?,
      ),
      sfxPan: (((json['sfxPan'] ?? json['sfx_pan']) as num?)?.toDouble() ?? 0.0)
          .clamp(-1.0, 1.0)
          .toDouble(),
      cancelOnUserInput: kind == TextProactiveEventKind.deadline
          ? true
          : json['cancelOnUserInput'] != false,
      paused: json['paused'] == true,
      createdAt:
          DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}

/// 故事中的一个段落节点，支持多分支（重试不丢旧世界线）。
@immutable
class TextStoryBlock {
  const TextStoryBlock({
    required this.id,
    required this.source,
    required this.branches,
    this.branchIndex = 0,
    this.branchThinkings = const [],
    this.branchToolSteps = const [],
    this.branchPiEntryIds = const [],
    this.piUserEntryId,
    this.attachmentId,
    this.illustration,
    this.illustrationVersion,
    this.proactive,
    this.rollChecks = const [],
    this.invokedActions = const [],
    this.discardedActions = const [],
    this.deckSnapshotAfter,
    this.soundscapeSnapshotAfter,
    this.bgmSnapshotAfter,
    this.bgmCleared = false,
    this.stageVisualSnapshotAfter,
    required this.createdAt,
  });

  final String id;
  final TextBlockSource source;
  final List<String> branches;
  final int branchIndex;
  final List<String> branchThinkings;
  final List<List<TextStoryToolStep>> branchToolSteps;
  final List<String?> branchPiEntryIds;
  final String? piUserEntryId;
  final String? attachmentId;
  final TextSceneIllustration? illustration;
  final int? illustrationVersion;
  final TextProactiveBlockMeta? proactive;
  final List<TextRollCheckResult> rollChecks;
  final List<TextInvokedActionRef> invokedActions;
  final List<TextDiscardedActionRef> discardedActions;
  final TextActionDeck? deckSnapshotAfter;

  /// 该段落完成时刻的活跃持续声场快照（支持回档、切分支与重开旧故事平滑恢复声场）。
  final List<TextSoundAmbLayer>? soundscapeSnapshotAfter;

  /// 该段落完成时刻的活跃单轨 BGM 快照（支持回档、切分支与重开旧故事恢复配乐）。
  final TextSoundBgmState? bgmSnapshotAfter;

  /// 该段落是否显式停播了 BGM（区分“未动 BGM”与“显式清空 BGM”，防止旧段落 BGM 复活）。
  final bool bgmCleared;

  /// 该段落完成时刻的视觉舞台快照（背景图 + 全部在台实体），支持历史点击确定性回看、回档与段落重演。
  final TextStageVisualSnapshot? stageVisualSnapshotAfter;
  final DateTime createdAt;

  String get activeText {
    if (branches.isEmpty) return '';
    final idx = branchIndex.clamp(0, branches.length - 1);
    return branches[idx];
  }

  String get activeThinking =>
      branchThinkings.elementAtOrNull(branchIndex) ?? '';

  List<TextStoryToolStep> get activeToolSteps =>
      branchToolSteps.elementAtOrNull(branchIndex) ?? const [];

  String? get activePiEntryId {
    // An unfinished or legacy alternative cannot borrow a neighbour's Pi leaf.
    return branchPiEntryIds.elementAtOrNull(branchIndex);
  }

  bool get hasMultipleBranches => branches.length > 1;

  TextStoryBlock copyWith({
    String? id,
    TextBlockSource? source,
    List<String>? branches,
    int? branchIndex,
    List<String>? branchThinkings,
    List<List<TextStoryToolStep>>? branchToolSteps,
    List<String?>? branchPiEntryIds,
    String? piUserEntryId,
    bool clearPiUserEntryId = false,
    bool clearAttachment = false,
    TextSceneIllustration? illustration,
    bool clearIllustration = false,
    TextProactiveBlockMeta? proactive,
    bool clearProactive = false,
    List<TextRollCheckResult>? rollChecks,
    List<TextInvokedActionRef>? invokedActions,
    List<TextDiscardedActionRef>? discardedActions,
    TextActionDeck? deckSnapshotAfter,
    bool clearDeckSnapshotAfter = false,
    List<TextSoundAmbLayer>? soundscapeSnapshotAfter,
    bool clearSoundscapeSnapshotAfter = false,
    TextSoundBgmState? bgmSnapshotAfter,
    bool clearBgmSnapshotAfter = false,
    bool? bgmCleared,
    TextStageVisualSnapshot? stageVisualSnapshotAfter,
    bool clearStageVisualSnapshotAfter = false,
    DateTime? createdAt,
  }) => TextStoryBlock(
    id: id ?? this.id,
    source: source ?? this.source,
    branches: branches ?? this.branches,
    branchIndex: branchIndex ?? this.branchIndex,
    branchThinkings: branchThinkings ?? this.branchThinkings,
    branchToolSteps: branchToolSteps ?? this.branchToolSteps,
    branchPiEntryIds: branchPiEntryIds ?? this.branchPiEntryIds,
    attachmentId: clearAttachment ? null : attachmentId,
    piUserEntryId: clearPiUserEntryId
        ? null
        : (piUserEntryId ?? this.piUserEntryId),
    illustrationVersion: clearIllustration
        ? null
        : illustration != null
        ? branchIndex ?? this.branchIndex
        : illustrationVersion ?? this.branchIndex,
    illustration: clearIllustration
        ? null
        : (illustration ?? this.illustration),
    proactive: clearProactive ? null : (proactive ?? this.proactive),
    rollChecks: rollChecks ?? this.rollChecks,
    invokedActions: invokedActions ?? this.invokedActions,
    discardedActions: discardedActions ?? this.discardedActions,
    deckSnapshotAfter: clearDeckSnapshotAfter
        ? null
        : (deckSnapshotAfter ?? this.deckSnapshotAfter),
    soundscapeSnapshotAfter: clearSoundscapeSnapshotAfter
        ? null
        : (soundscapeSnapshotAfter ?? this.soundscapeSnapshotAfter),
    bgmSnapshotAfter: clearBgmSnapshotAfter
        ? null
        : (bgmSnapshotAfter ?? this.bgmSnapshotAfter),
    bgmCleared:
        bgmCleared ?? (bgmSnapshotAfter != null ? false : this.bgmCleared),
    stageVisualSnapshotAfter: clearStageVisualSnapshotAfter
        ? null
        : (stageVisualSnapshotAfter ?? this.stageVisualSnapshotAfter),
    createdAt: createdAt ?? this.createdAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source.name,
    'branches': branches,
    'branchIndex': branchIndex,
    if (branchThinkings.any((t) => t.trim().isNotEmpty))
      'branchThinkings': branchThinkings,
    if (branchToolSteps.any((s) => s.isNotEmpty))
      'branchToolSteps': branchToolSteps
          .map((list) => list.map((s) => s.toJson()).toList())
          .toList(),
    if (branchPiEntryIds.any((e) => e != null && e.isNotEmpty))
      'branchPiEntryIds': branchPiEntryIds,
    if (piUserEntryId != null && piUserEntryId!.isNotEmpty)
      'piUserEntryId': piUserEntryId,
    if (attachmentId != null) 'attachmentId': attachmentId,
    if (illustration != null) 'illustration': illustration!.toJson(),
    if (illustration != null && illustrationVersion != null)
      'illustrationVersion': illustrationVersion,
    if (proactive != null) 'proactive': proactive!.toJson(),
    if (rollChecks.isNotEmpty)
      'rollChecks': rollChecks.map((r) => r.toJson()).toList(),
    if (invokedActions.isNotEmpty)
      'invokedActions': invokedActions.map((a) => a.toJson()).toList(),
    if (discardedActions.isNotEmpty)
      'discardedActions': discardedActions.map((d) => d.toJson()).toList(),
    if (deckSnapshotAfter != null)
      'deckSnapshotAfter': deckSnapshotAfter!.toJson(),
    if (soundscapeSnapshotAfter != null)
      'soundscapeSnapshotAfter': soundscapeSnapshotAfter!
          .map((l) => l.toJson())
          .toList(),
    if (bgmSnapshotAfter != null)
      'bgmSnapshotAfter': bgmSnapshotAfter!.toJson(),
    if (bgmCleared && bgmSnapshotAfter == null) 'bgmCleared': true,
    if (stageVisualSnapshotAfter != null)
      'stageVisualSnapshotAfter': stageVisualSnapshotAfter!.toJson(),
    'createdAt': createdAt.toIso8601String(),
  };

  factory TextStoryBlock.fromJson(Map<String, dynamic> json) {
    final rawBranches = (json['branches'] as List?)?.cast<String>() ?? const [];
    final safeBranches = rawBranches.isEmpty ? const [''] : rawBranches;
    final rawIdx = (json['branchIndex'] as num?)?.toInt() ?? 0;
    final rawThinkings = ((json['branchThinkings'] as List?) ?? const [])
        .map((e) => e?.toString() ?? '')
        .toList();
    final rawToolSteps = ((json['branchToolSteps'] as List?) ?? const [])
        .map(
          (entry) => entry is List
              ? List<TextStoryToolStep>.unmodifiable(
                  entry.whereType<Map<String, dynamic>>().map(
                    TextStoryToolStep.fromJson,
                  ),
                )
              : const <TextStoryToolStep>[],
        )
        .toList();
    final rawPiIds = ((json['branchPiEntryIds'] as List?) ?? const [])
        .map((e) => e as String?)
        .toList();
    return TextStoryBlock(
      id: (json['id'] as String?) ?? '',
      source: TextBlockSource.fromName(json['source'] as String?),
      branches: List.unmodifiable(safeBranches),
      branchIndex: rawIdx.clamp(0, safeBranches.length - 1),
      branchThinkings: List.unmodifiable(rawThinkings),
      branchToolSteps: List.unmodifiable(rawToolSteps),
      branchPiEntryIds: List.unmodifiable(rawPiIds),
      piUserEntryId: json['piUserEntryId'] as String?,
      attachmentId: json['attachmentId'] as String?,
      illustrationVersion: json['illustrationVersion'],
      illustration: json['illustration'] is Map<String, dynamic>
          ? TextSceneIllustration.fromJson(
              json['illustration'] as Map<String, dynamic>,
            )
          : null,
      proactive: json['proactive'] is Map<String, dynamic>
          ? TextProactiveBlockMeta.fromJson(
              json['proactive'] as Map<String, dynamic>,
            )
          : null,
      rollChecks: List.unmodifiable(
        ((json['rollChecks'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextRollCheckResult.fromJson)
            .where((r) => r.label.isNotEmpty || r.expr.isNotEmpty),
      ),
      invokedActions: List.unmodifiable(
        ((json['invokedActions'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextInvokedActionRef.fromJson)
            .where((a) => a.name.isNotEmpty),
      ),
      discardedActions: List.unmodifiable(
        ((json['discardedActions'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextDiscardedActionRef.fromJson)
            .where((d) => d.item.name.isNotEmpty),
      ),
      deckSnapshotAfter: json['deckSnapshotAfter'] is Map<String, dynamic>
          ? TextActionDeck.fromJson(
              json['deckSnapshotAfter'] as Map<String, dynamic>,
            )
          : null,
      soundscapeSnapshotAfter: json['soundscapeSnapshotAfter'] is List
          ? List.unmodifiable(
              (json['soundscapeSnapshotAfter'] as List)
                  .whereType<Map<String, dynamic>>()
                  .map(TextSoundAmbLayer.tryFromJson)
                  .whereType<TextSoundAmbLayer>(),
            )
          : null,
      bgmSnapshotAfter: json['bgmSnapshotAfter'] is Map<String, dynamic>
          ? TextSoundBgmState.tryFromJson(
              json['bgmSnapshotAfter'] as Map<String, dynamic>,
            )
          : null,
      bgmCleared: json['bgmCleared'] == true,
      stageVisualSnapshotAfter:
          json['stageVisualSnapshotAfter'] is Map<String, dynamic>
          ? TextStageVisualSnapshot.fromJson(
              json['stageVisualSnapshotAfter'] as Map<String, dynamic>,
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

/// 快捷剧情选项的语义外形（默认 `clean` 为克制 8px 软角微签，关键剧情节点可按需启用异形框）。
enum TextChoiceShape {
  clean,
  chamfer,
  seal,
  jagged;

  static TextChoiceShape fromName(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'chamfer':
      case 'tactical':
      case 'bevel':
        return TextChoiceShape.chamfer;
      case 'seal':
      case 'oracle':
      case 'ritual':
        return TextChoiceShape.seal;
      case 'jagged':
      case 'fracture':
      case 'madness':
        return TextChoiceShape.jagged;
      case 'clean':
      default:
        return TextChoiceShape.clean;
    }
  }
}

/// 快捷剧情选项的边缘氛围动效（默认 `none`，严守克制，每组建议最多 1 条特殊动效）。
enum TextChoiceFx {
  none,
  blood,
  ember,
  glint,
  tremor,
  glitch,
  pulse;

  static TextChoiceFx fromName(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'blood':
      case 'bleed':
      case 'drip':
        return TextChoiceFx.blood;
      case 'ember':
      case 'embers':
      case 'fire':
      case 'flame':
        return TextChoiceFx.ember;
      case 'glint':
      case 'sheen':
      case 'shine':
        return TextChoiceFx.glint;
      case 'tremor':
      case 'shake':
        return TextChoiceFx.tremor;
      case 'glitch':
      case 'static':
        return TextChoiceFx.glitch;
      case 'pulse':
      case 'heartbeat':
        return TextChoiceFx.pulse;
      case 'none':
      default:
        return TextChoiceFx.none;
    }
  }
}

/// 文本冒险的快捷行动建议（RPG 对话轮式：短方向标签 [label] + 完整行动/台词 [text] + 可选语义外观与动效）。
@immutable
class TextAdventureSuggestion {
  const TextAdventureSuggestion({
    required this.mode,
    required this.text,
    this.label = '',
    this.icon = '',
    this.tone = '',
    this.shape = TextChoiceShape.clean,
    this.fx = TextChoiceFx.none,
    this.hint = '',
    this.curated = false,
  });

  final TextComposerMode mode;
  final String label;
  final String text;
  final String icon;
  final String tone;
  final TextChoiceShape shape;
  final TextChoiceFx fx;
  final String hint;

  /// Authored opening or an explicit GM decision. Never auto-generated advice.
  final bool curated;

  /// 胶囊上展示的简短方向标签；旧存档未带 [label] 时自动从 [text] 截短兜底。
  String get displayLabel {
    final trimmed = label.trim();
    if (trimmed.isNotEmpty) return trimmed;
    final t = text.trim();
    if (t.length <= 12) return t;
    return '${t.substring(0, 11).trim()}…';
  }

  bool get hasSpecialFx => fx != TextChoiceFx.none;

  bool get isStyled =>
      icon.trim().isNotEmpty ||
      tone.trim().isNotEmpty ||
      shape != TextChoiceShape.clean ||
      fx != TextChoiceFx.none;

  TextAdventureSuggestion copyWith({
    TextComposerMode? mode,
    String? label,
    String? text,
    String? icon,
    String? tone,
    TextChoiceShape? shape,
    TextChoiceFx? fx,
    String? hint,
    bool? curated,
  }) => TextAdventureSuggestion(
    mode: mode ?? this.mode,
    label: label ?? this.label,
    text: text ?? this.text,
    icon: icon ?? this.icon,
    tone: tone ?? this.tone,
    shape: shape ?? this.shape,
    fx: fx ?? this.fx,
    hint: hint ?? this.hint,
    curated: curated ?? this.curated,
  );

  Map<String, dynamic> toJson() => {
    'mode': mode == TextComposerMode.sayAction ? 'say' : 'do',
    if (label.trim().isNotEmpty) 'label': label.trim(),
    'text': text,
    if (curated) 'curated': true,
    if (icon.trim().isNotEmpty) 'icon': icon.trim(),
    if (tone.trim().isNotEmpty) 'tone': tone.trim(),
    if (shape != TextChoiceShape.clean) 'shape': shape.name,
    if (fx != TextChoiceFx.none) 'fx': fx.name,
    if (hint.trim().isNotEmpty) 'hint': hint.trim(),
  };

  factory TextAdventureSuggestion.fromJson(Map<String, dynamic> json) {
    final rawMode = (json['mode'] as String? ?? 'do').trim().toLowerCase();
    final mode = rawMode == 'say' || rawMode == 'sayaction'
        ? TextComposerMode.sayAction
        : TextComposerMode.doAction;
    return TextAdventureSuggestion(
      mode: mode,
      curated: json['curated'] == true,
      label: (json['label'] as String? ?? '').trim(),
      text: (json['text'] as String? ?? '').trim(),
      icon: (json['icon'] as String? ?? '').trim(),
      tone: (json['tone'] as String? ?? '').trim(),
      shape: TextChoiceShape.fromName(json['shape'] as String?),
      fx: TextChoiceFx.fromName(json['fx'] as String?),
      hint: (json['hint'] as String? ?? '').trim(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TextAdventureSuggestion &&
      other.mode == mode &&
      other.label == label &&
      other.text == text &&
      other.icon == icon &&
      other.tone == tone &&
      other.shape == shape &&
      other.fx == fx &&
      other.hint == hint &&
      other.curated == curated;

  @override
  int get hashCode =>
      Object.hash(mode, label, text, icon, tone, shape, fx, hint, curated);
}

/// 新一代文本模型采样与提示词编排参数。
@immutable
class TextGenerationParams {
  const TextGenerationParams({
    this.presetId = 'default',
    this.temperature = 0.85,
    this.topP = 0.92,
    this.maxTokens = 350,
    this.stopSequences = const [],
    this.systemPromptPrefix = '',
    this.systemPrompt = '',
    this.promptModules = const [],
    this.reasoningEffort = 'auto',
    this.keepThinkingHistory = false,
    this.autoCompact = true,
    this.autoCompactThreshold = 0.80,
    this.sendThirdPartySampling = false,
    this.sendTemperature = true,
    this.sendTopP = true,
    this.sendStopSequences = true,
  });

  final String presetId;
  final double temperature;
  final double topP;
  final int maxTokens;
  final List<String> stopSequences;

  /// 第三方故事单篇「内置提示词前」（置顶拼在内置提示词之前；留空沿用文字 Agent 全局前置）。
  final String systemPromptPrefix;
  final String systemPrompt;

  /// 第三方 Pi 引擎模块化静态顶层 System 指令列表（按序拼接在顶层，保护 KV 前缀缓存）。
  final List<TextPromptModule> promptModules;

  /// 合成第三方有效静态 System 补充文本：优先拼接已启用的 `promptModules`，同时兼容手写 `systemPrompt`。
  String composeEffectiveSystemPrompt({String Function(String)? expand}) {
    final parts = <String>[];
    for (final m in promptModules) {
      if (!m.enabled) continue;
      final body = m.content.trim();
      if (body.isEmpty) continue;
      final rendered = expand != null ? expand(body) : body;
      final title = m.name.trim();
      parts.add(title.isNotEmpty ? '【$title】\n$rendered' : rendered);
    }
    final rawSys = systemPrompt.trim();
    if (rawSys.isNotEmpty) {
      parts.add(expand != null ? expand(rawSys) : rawSys);
    }
    return parts.join('\n\n');
  }

  /// 模型思考开关或推理强度：`'auto' | 'off' | 'on' | 'minimal' | 'low' | 'medium' | 'high' | 'xhigh' | 'max'`。
  final String reasoningEffort;

  /// 第三方引擎是否保留历史思维链（开启后走 Harness 内联思考流并原样回传原生思维链防降智）。
  final bool keepThinkingHistory;

  /// 第三方引擎达到高水位阈值时自动触发无损会话压缩（默认关闭）。
  final bool autoCompact;
  final double autoCompactThreshold;

  /// 第三方模型默认关闭采样参数下发，防止 GPT-5 / o3 / Claude Thinking 等前沿模型报 HTTP 400。
  final bool sendThirdPartySampling;

  /// 开启第三方采样下发时，可按单项关闭以避免 temperature/top_p 互斥或 stop 拒收。
  final bool sendTemperature;
  final bool sendTopP;
  final bool sendStopSequences;

  /// 是否为开箱默认预设（省略 temperature / top_p 覆写，走服务端默认采样）。
  bool get isDefaultPreset => presetId == 'default';

  static const defaultPreset = TextGenerationParams(
    presetId: 'default',
    temperature: 0.85,
    topP: 0.92,
    maxTokens: 350,
  );

  /// 历史别名，等价于 [defaultPreset]。
  static const balanced = defaultPreset;

  static const strictGm = TextGenerationParams(
    presetId: 'strict_gm',
    temperature: 0.65,
    topP: 0.86,
    maxTokens: 280,
  );

  static const creative = TextGenerationParams(
    presetId: 'creative',
    temperature: 1.05,
    topP: 0.96,
    maxTokens: 420,
  );

  /// 第三方 Pi 引擎内置风格预设：标准缓存友好（关历史思维链、80% 自动无损压缩 + 静态模块）。
  static const piBalanced = TextGenerationParams(
    presetId: 'pi_balanced',
    keepThinkingHistory: false,
    autoCompact: true,
    autoCompactThreshold: 0.80,
    reasoningEffort: 'auto',
    promptModules: [
      TextPromptModule(
        id: 'pi_m_style',
        name: '叙事文风与感官细节',
        content: '以克制、细腻的文学笔法推进剧情，多用光线、温度、声音与微动作展现情绪，少用空洞总结词。',
        enabled: true,
        category: 'style',
      ),
      TextPromptModule(
        id: 'pi_m_noimp',
        name: '严禁代演玩家行动与台词',
        content: '绝不替{{user}}做出关键决策、代写长段台词或强行替{{user}}下内心定论，每次留出自然的互动空间。',
        enabled: true,
        category: 'anti_impersonation',
      ),
      TextPromptModule(
        id: 'pi_m_norep',
        name: '去机械复读与模板腔',
        content: '避免重复上一段句式与高频 AI 套话，保持自然口语与场景连贯。',
        enabled: true,
        category: 'style',
      ),
      TextPromptModule(
        id: 'pi_m_pace',
        name: '场景节奏与留白控制',
        content: '日常与对话场景保持舒缓节奏，每轮聚焦推进一个自然切片，不仓促跳越过程。',
        enabled: true,
        category: 'pacing',
      ),
      TextPromptModule(
        id: 'pi_m_free',
        name: '深层戏剧张力（按需勾选）',
        content: '在尊重故事基调与人物逻辑的前提下，忠实呈现复杂情绪、冲突与成熟戏剧张力，不跳出角色说教。',
        enabled: false,
        category: 'freedom',
      ),
    ],
  );

  /// 第三方 Pi 引擎内置风格预设：深度推演（保留历史思维链、80% 自动无损压缩、高强度思考 + 推演模块）。
  static const piDeepRp = TextGenerationParams(
    presetId: 'pi_deep_rp',
    keepThinkingHistory: true,
    autoCompact: true,
    autoCompactThreshold: 0.80,
    reasoningEffort: 'high',
    promptModules: [
      TextPromptModule(
        id: 'pi_d_npc',
        name: 'NPC 独立动机与信息差',
        content: '每个 NPC 只知道自己亲眼所见或听闻的信息，拥有独立日常轨迹与隐瞒动机，不围着主角团转。',
        enabled: true,
        category: 'style',
      ),
      TextPromptModule(
        id: 'pi_d_clue',
        name: '伏笔埋设与因果一致性',
        content: '优先结合已触发世界书与动态面板事实推进因果，暗线与异常以克制细节渗透，切忌提前剧透。',
        enabled: true,
        category: 'pacing',
      ),
      TextPromptModule(
        id: 'pi_d_noimp',
        name: '严禁代演玩家',
        content: '始终把主动权留给{{user}}，仅描写环境反馈与他者反应。',
        enabled: true,
        category: 'anti_impersonation',
      ),
    ],
  );

  /// 按目标故事引擎安全合并预设参数，绝不把另一引擎的无关字段串写进来。
  TextGenerationParams applyPresetForEngine(
    TextStoryEngine engine,
    TextGenerationParams preset,
  ) {
    if (engine == TextStoryEngine.officialNai) {
      return copyWith(
        presetId: preset.presetId,
        temperature: preset.temperature,
        topP: preset.topP,
        maxTokens: preset.maxTokens,
        stopSequences: preset.stopSequences,
        systemPrompt: preset.systemPrompt,
        reasoningEffort: preset.reasoningEffort,
      );
    }
    return copyWith(
      presetId: preset.presetId,
      systemPromptPrefix: preset.systemPromptPrefix,
      systemPrompt: preset.systemPrompt,
      promptModules: preset.promptModules,
      reasoningEffort: preset.reasoningEffort,
      keepThinkingHistory: preset.keepThinkingHistory,
      autoCompact: preset.autoCompact,
      autoCompactThreshold: preset.autoCompactThreshold,
      stopSequences: preset.stopSequences,
      sendThirdPartySampling: preset.sendThirdPartySampling,
      temperature: preset.temperature,
      topP: preset.topP,
      sendTemperature: preset.sendTemperature,
      sendTopP: preset.sendTopP,
      sendStopSequences: preset.sendStopSequences,
    );
  }

  TextGenerationParams copyWith({
    String? presetId,
    double? temperature,
    double? topP,
    int? maxTokens,
    List<String>? stopSequences,
    String? systemPromptPrefix,
    String? systemPrompt,
    List<TextPromptModule>? promptModules,
    String? reasoningEffort,
    bool? keepThinkingHistory,
    bool? autoCompact,
    double? autoCompactThreshold,
    bool? sendThirdPartySampling,
    bool? sendTemperature,
    bool? sendTopP,
    bool? sendStopSequences,
  }) => TextGenerationParams(
    presetId: presetId ?? this.presetId,
    temperature: temperature ?? this.temperature,
    topP: topP ?? this.topP,
    maxTokens: maxTokens ?? this.maxTokens,
    stopSequences: stopSequences ?? this.stopSequences,
    systemPromptPrefix: systemPromptPrefix ?? this.systemPromptPrefix,
    systemPrompt: systemPrompt ?? this.systemPrompt,
    promptModules: promptModules ?? this.promptModules,
    reasoningEffort: reasoningEffort ?? this.reasoningEffort,
    keepThinkingHistory: keepThinkingHistory ?? this.keepThinkingHistory,
    autoCompact: autoCompact ?? this.autoCompact,
    autoCompactThreshold: autoCompactThreshold ?? this.autoCompactThreshold,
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
    if (stopSequences.isNotEmpty) 'stopSequences': stopSequences,
    if (systemPromptPrefix.isNotEmpty) 'systemPromptPrefix': systemPromptPrefix,
    if (systemPrompt.isNotEmpty) 'systemPrompt': systemPrompt,
    if (promptModules.isNotEmpty)
      'promptModules': promptModules.map((m) => m.toJson()).toList(),
    if (reasoningEffort != 'auto') 'reasoningEffort': reasoningEffort,
    if (keepThinkingHistory) 'keepThinkingHistory': true,
    'autoCompact': autoCompact,
    if ((autoCompactThreshold - 0.80).abs() > 0.001)
      'autoCompactThreshold': autoCompactThreshold,
    if (sendThirdPartySampling) 'sendThirdPartySampling': true,
    if (!sendTemperature) 'sendTemperature': false,
    if (!sendTopP) 'sendTopP': false,
    if (!sendStopSequences) 'sendStopSequences': false,
  };

  factory TextGenerationParams.fromJson(Map<String, dynamic> json) {
    final rawPresetId = (json['presetId'] as String?) ?? 'default';
    final normalizedPresetId = rawPresetId == 'balanced'
        ? 'default'
        : rawPresetId;
    final rawSystem = ((json['systemPrompt'] as String?) ?? '').trim();
    final rawPrefix = ((json['systemPromptPrefix'] as String?) ?? '').trim();
    final rawStops = json['stopSequences'];
    final parsedStops = rawStops is List
        ? List<String>.unmodifiable(
            rawStops.map((e) => e.toString().trim()).where((e) => e.isNotEmpty),
          )
        : const <String>[];
    final parsedModules = json['promptModules'] is List
        ? List<TextPromptModule>.unmodifiable(
            (json['promptModules'] as List)
                .whereType<Map<String, dynamic>>()
                .map(TextPromptModule.fromJson)
                .where((m) => m.id.isNotEmpty || m.name.isNotEmpty),
          )
        : const <TextPromptModule>[];
    final threshold =
        ((json['autoCompactThreshold'] as num?)?.toDouble() ?? 0.80).clamp(
          0.60,
          0.95,
        );
    return TextGenerationParams(
      presetId: normalizedPresetId,
      temperature: (json['temperature'] as num?)?.toDouble() ?? 0.85,
      topP: (json['topP'] as num?)?.toDouble() ?? 0.92,
      maxTokens: (json['maxTokens'] as num?)?.toInt() ?? 350,
      stopSequences: parsedStops,
      systemPromptPrefix: rawPrefix,
      systemPrompt: rawSystem,
      promptModules: parsedModules,
      reasoningEffort: (json['reasoningEffort'] as String?) ?? 'auto',
      keepThinkingHistory: json['keepThinkingHistory'] == true,
      autoCompact: json['autoCompact'] != false,
      autoCompactThreshold: threshold,
      sendThirdPartySampling: json['sendThirdPartySampling'] == true,
      sendTemperature: json['sendTemperature'] != false,
      sendTopP: json['sendTopP'] != false,
      sendStopSequences: json['sendStopSequences'] != false,
    );
  }
}

/// 世界书词条（支持分类标签、常驻/关键词/手动模式、次级逻辑、递归、黏性冷却与正文高亮控制）。
@immutable
class TextLorebookEntry {
  const TextLorebookEntry({
    required this.id,
    required this.name,
    required this.keys,
    required this.content,
    this.enabled = true,
    this.storyId,
    this.groupId,
    this.category = LorebookCategories.uncategorized,
    this.iconName,
    this.illustration,
    this.profile = const {},
    this.triggerMode = LorebookTriggerMode.keyword,
    this.secondaryKeys = const [],
    this.selectiveLogic = LorebookSelectiveLogic.andAny,
    this.caseSensitive = false,
    this.matchWholeWords = false,
    this.useRegex = false,
    this.priority = 100,
    this.sticky = 0,
    this.cooldown = 0,
    this.delay = 0,
    this.excludeRecursion = false,
    this.preventRecursion = false,
    this.delayUntilRecursion = false,
    this.highlightInProse,
  });

  final String id;
  final String name;
  final List<String> keys;
  final String content;
  final bool enabled;
  final String? storyId;
  final String? groupId;
  final String category;
  final String? iconName;

  /// Local artwork digest. Excluded from plain text interchange.
  final String? illustration;
  final Map<String, String> profile;

  /// Include the same fields for matching, budgeting and narration.
  String get narration => describe(content, profile);
  static String describe(String content, Map<String, String> profile) =>
      profile.isEmpty
      ? content
      : [
          if (content.isNotEmpty) content,
          if (profile['identity'] case final identity?) '身份与关系　$identity',
          if (profile['tone'] case final tone?) '说话方式　$tone',
          if (profile['appearance'] case final appearance?) '外貌　$appearance',
          if (profile['perspective'] case final perspective?)
            '扮演提示　$perspective',
        ].join('\n');

  String get biography => [
    content,
    if (profile['identity'] case final description?) description,
  ].where((s) => s.trim().isNotEmpty).toSet().join('\n');

  TextPersona playerProfile(DateTime created, DateTime updated) => TextPersona(
    id: id,
    name: name,
    description: biography,
    speechStyle: profile['tone'] ?? '',
    povHint: profile['perspective'] ?? '',
    visualPrompt: profile['appearance'] ?? '',
    createdAt: created,
    updatedAt: updated,
  );

  final LorebookTriggerMode triggerMode;
  final List<String> secondaryKeys;
  final LorebookSelectiveLogic selectiveLogic;
  final bool caseSensitive;
  final bool matchWholeWords;
  final bool useRegex;
  final int priority;
  final int sticky;
  final int cooldown;
  final int delay;
  final bool excludeRecursion;
  final bool preventRecursion;
  final bool delayUntilRecursion;
  final bool? highlightInProse;

  bool get isUnassigned =>
      (storyId == null || storyId!.isEmpty) &&
      (groupId == null || groupId!.isEmpty);

  /// 是否应在正文中绘制绿色关键词下划线：
  /// 常驻/手动词条默认不涂正文，规则暗线默认不涂正文；显式 `highlightInProse` 优先。
  bool get shouldHighlightInProse {
    if (!enabled || triggerMode != LorebookTriggerMode.keyword) return false;
    if (highlightInProse != null) return highlightInProse!;
    return !LorebookCategories.isRuleLike(category);
  }

  /// 判断该词条是否对指定故事可见/可触发（故事专属 + 挂载共享组 + 兼容旧版未归类词条）。
  bool appliesToStory(TextStory story) {
    if (storyId != null && storyId!.isNotEmpty) {
      return storyId == story.id;
    }
    if (groupId != null && groupId!.isNotEmpty) {
      if (!story.attachedLoreGroupIds.contains(groupId)) return false;
      return !story.exclusionsForGroup(groupId!).lorebookIds.contains(id);
    }
    return true;
  }

  int get estimatedTokens => estimateTextTokens(narration);

  bool get hasAdvancedTriggers =>
      secondaryKeys.isNotEmpty ||
      selectiveLogic != LorebookSelectiveLogic.andAny ||
      caseSensitive ||
      matchWholeWords ||
      useRegex ||
      priority != 100 ||
      sticky > 0 ||
      cooldown > 0 ||
      delay > 0 ||
      excludeRecursion ||
      preventRecursion ||
      delayUntilRecursion ||
      highlightInProse != null;

  bool matchesText(String haystack) {
    if (!enabled) return false;
    if (triggerMode == LorebookTriggerMode.constant) return true;
    if (triggerMode == LorebookTriggerMode.manual) return false;
    return TextLorebookEvaluator.matchEntryKeys(haystack, this) != null;
  }

  TextLorebookEntry copyWith({
    String? id,
    String? name,
    List<String>? keys,
    String? content,
    bool? enabled,
    String? storyId,
    bool clearStoryId = false,
    String? groupId,
    bool clearGroupId = false,
    String? category,
    String? iconName,
    String? illustration,
    bool clearIllustration = false,
    Map<String, String>? profile,
    bool clearIconName = false,
    LorebookTriggerMode? triggerMode,
    List<String>? secondaryKeys,
    LorebookSelectiveLogic? selectiveLogic,
    bool? caseSensitive,
    bool? matchWholeWords,
    bool? useRegex,
    int? priority,
    int? sticky,
    int? cooldown,
    int? delay,
    bool? excludeRecursion,
    bool? preventRecursion,
    bool? delayUntilRecursion,
    bool? highlightInProse,
    bool clearHighlightInProse = false,
  }) => TextLorebookEntry(
    id: id ?? this.id,
    name: name ?? this.name,
    keys: keys ?? this.keys,
    content: content ?? this.content,
    enabled: enabled ?? this.enabled,
    storyId: clearStoryId ? null : (storyId ?? this.storyId),
    groupId: clearGroupId ? null : (groupId ?? this.groupId),
    category: category ?? this.category,
    profile: profile ?? this.profile,
    illustration: clearIllustration
        ? null
        : (illustration ?? this.illustration),
    iconName: clearIconName ? null : (iconName ?? this.iconName),
    triggerMode: triggerMode ?? this.triggerMode,
    secondaryKeys: secondaryKeys ?? this.secondaryKeys,
    selectiveLogic: selectiveLogic ?? this.selectiveLogic,
    caseSensitive: caseSensitive ?? this.caseSensitive,
    matchWholeWords: matchWholeWords ?? this.matchWholeWords,
    useRegex: useRegex ?? this.useRegex,
    priority: priority ?? this.priority,
    sticky: sticky ?? this.sticky,
    cooldown: cooldown ?? this.cooldown,
    delay: delay ?? this.delay,
    excludeRecursion: excludeRecursion ?? this.excludeRecursion,
    preventRecursion: preventRecursion ?? this.preventRecursion,
    delayUntilRecursion: delayUntilRecursion ?? this.delayUntilRecursion,
    highlightInProse: clearHighlightInProse
        ? null
        : (highlightInProse ?? this.highlightInProse),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'keys': keys,
    'content': content,
    'enabled': enabled,
    if (storyId != null && storyId!.isNotEmpty) 'storyId': storyId,
    if (groupId != null && groupId!.isNotEmpty) 'groupId': groupId,
    if (category.isNotEmpty) 'category': category,
    if (iconName != null && iconName!.trim().isNotEmpty)
      'iconName': iconName!.trim(),
    if (illustration != null) 'illustration': illustration,
    if (profile.isNotEmpty) 'wofProfile': profile,
    if (triggerMode != LorebookTriggerMode.keyword)
      'triggerMode': triggerMode.name,
    if (secondaryKeys.isNotEmpty) 'secondaryKeys': secondaryKeys,
    if (selectiveLogic != LorebookSelectiveLogic.andAny)
      'selectiveLogic': selectiveLogic.name,
    if (caseSensitive) 'caseSensitive': true,
    if (matchWholeWords) 'matchWholeWords': true,
    if (useRegex) 'useRegex': true,
    if (priority != 100) 'priority': priority,
    if (sticky > 0) 'sticky': sticky,
    if (cooldown > 0) 'cooldown': cooldown,
    if (delay > 0) 'delay': delay,
    if (excludeRecursion) 'excludeRecursion': true,
    if (preventRecursion) 'preventRecursion': true,
    if (delayUntilRecursion) 'delayUntilRecursion': true,
    if (highlightInProse != null) 'highlightInProse': highlightInProse,
  };

  factory TextLorebookEntry.fromJson(Map<String, dynamic> json) {
    final rawKeys =
        (json['keys'] as List?) ?? (json['key'] as List?) ?? const [];
    final rawSecKeys =
        (json['secondaryKeys'] as List?) ??
        (json['secondary_keys'] as List?) ??
        (json['keysecondary'] as List?) ??
        const [];
    final rawConstant = json['constant'] == true;
    final triggerMode = json['triggerMode'] is String
        ? LorebookTriggerMode.fromName(json['triggerMode'] as String?)
        : (rawConstant
              ? LorebookTriggerMode.constant
              : LorebookTriggerMode.keyword);
    final rawLogic = json['selectiveLogic'];
    final selectiveLogic = rawLogic is int
        ? LorebookSelectiveLogic.fromSillyTavernCode(rawLogic)
        : LorebookSelectiveLogic.fromName(rawLogic as String?);
    final enabled = json.containsKey('disable')
        ? json['disable'] != true
        : json['enabled'] != false;
    final rawProfile = json['wofProfile'];
    return TextLorebookEntry(
      profile: {
        if (rawProfile is Map)
          for (final key in const [
            'identity',
            'tone',
            'appearance',
            'perspective',
          ])
            if (rawProfile[key] case final String value
                when value.trim().isNotEmpty)
              key: value.trim(),
      },
      illustration: json['illustration'] as String?,
      id: (json['id'] as String?) ?? '',
      name:
          (json['name'] as String?) ??
          (json['displayName'] as String?) ??
          (json['comment'] as String?) ??
          '',
      keys: List.unmodifiable(
        rawKeys.map((e) => e.toString().trim()).where((e) => e.isNotEmpty),
      ),
      content: (json['content'] as String?) ?? (json['text'] as String?) ?? '',
      enabled: enabled,
      storyId: json['storyId'] as String?,
      groupId: json['groupId'] as String?,
      category: LorebookCategories.normalize(json['category'] as String?),
      iconName: (() {
        final raw = ((json['iconName'] ?? json['icon']) as String?)?.trim();
        return (raw != null && raw.isNotEmpty) ? raw : null;
      })(),
      triggerMode: triggerMode,
      secondaryKeys: List.unmodifiable(
        rawSecKeys.map((e) => e.toString().trim()).where((e) => e.isNotEmpty),
      ),
      selectiveLogic: selectiveLogic,
      caseSensitive:
          json['caseSensitive'] == true || json['case_sensitive'] == true,
      matchWholeWords:
          json['matchWholeWords'] == true || json['match_whole_words'] == true,
      useRegex: json['useRegex'] == true || json['use_regex'] == true,
      priority:
          (json['priority'] as num?)?.toInt() ??
          (json['order'] as num?)?.toInt() ??
          (json['insertion_order'] as num?)?.toInt() ??
          100,
      sticky: ((json['sticky'] as num?)?.toInt() ?? 0).clamp(0, 999),
      cooldown: ((json['cooldown'] as num?)?.toInt() ?? 0).clamp(0, 999),
      delay: ((json['delay'] as num?)?.toInt() ?? 0).clamp(0, 999),
      excludeRecursion:
          json['excludeRecursion'] == true || json['exclude_recursion'] == true,
      preventRecursion:
          json['preventRecursion'] == true || json['prevent_recursion'] == true,
      delayUntilRecursion:
          json['delayUntilRecursion'] == true ||
          json['delay_until_recursion'] == true ||
          (json['delayUntilRecursion'] is num &&
              (json['delayUntilRecursion'] as num).toInt() > 0) ||
          (json['delay_until_recursion'] is num &&
              (json['delay_until_recursion'] as num).toInt() > 0),
      highlightInProse: json['highlightInProse'] is bool
          ? json['highlightInProse'] as bool
          : null,
    );
  }
}

/// `#12` 主画布背景氛围特效类型（持久化于 `TextStory.stageState`，默认 `none`）。
enum TextStageBgFx {
  none('none'),
  vignette('vignette'),
  mist('mist'),
  embers('embers'),
  rain('rain'),
  snow('snow'),
  staticNoise('static');

  const TextStageBgFx(this.wireName);

  final String wireName;

  static TextStageBgFx fromName(String? raw) {
    final k = raw?.trim().toLowerCase() ?? '';
    for (final v in values) {
      if (v.wireName == k || v.name.toLowerCase() == k) return v;
    }
    return TextStageBgFx.none;
  }
}

/// `#12` 背景氛围浓度强度档位。
enum TextStageBgIntensity {
  low,
  mid,
  high;

  static TextStageBgIntensity fromName(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'low':
        return TextStageBgIntensity.low;
      case 'high':
        return TextStageBgIntensity.high;
      default:
        return TextStageBgIntensity.mid;
    }
  }
}

/// `#12` 一次性瞬发画布演出（不持久化，触发瞬间播放 0.4–1.1s 后自动归静）。
enum TextStagePulseFx {
  flash,
  quake,
  heartbeat;

  static TextStagePulseFx? tryParse(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'flash':
        return TextStagePulseFx.flash;
      case 'quake':
        return TextStagePulseFx.quake;
      case 'heartbeat':
        return TextStagePulseFx.heartbeat;
      default:
        return null;
    }
  }
}

/// 输入框外缘光环/气息氛围特效（严守 18px 圆角几何不动，仅在外廓边缘渲染克制气息）。
enum TextComposerAuraFx {
  none,
  mist,
  embers,
  frost,
  pulse,
  sweep,
  glitch;

  String get wireName => name;

  static TextComposerAuraFx fromName(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'mist':
      case 'fog':
      case 'haze':
        return TextComposerAuraFx.mist;
      case 'embers':
      case 'ember':
      case 'fire':
      case 'flame':
        return TextComposerAuraFx.embers;
      case 'frost':
      case 'ice':
      case 'cold':
        return TextComposerAuraFx.frost;
      case 'pulse':
      case 'heartbeat':
      case 'blood':
        return TextComposerAuraFx.pulse;
      case 'sweep':
      case 'orbit':
      case 'comet':
      case 'signal':
        return TextComposerAuraFx.sweep;
      case 'glitch':
      case 'static':
      case 'noise':
        return TextComposerAuraFx.glitch;
      case 'none':
      default:
        return TextComposerAuraFx.none;
    }
  }
}

/// `#12` 故事主画布持续氛围、输入框外缘气息、声场定调与视觉舞台状态（由 `story_stage` 统一管理）。
@immutable
class TextStoryStageState {
  const TextStoryStageState({
    this.bgFx = TextStageBgFx.none,
    this.bgTone = '',
    this.bgIntensity = TextStageBgIntensity.mid,
    this.composerFx = TextComposerAuraFx.none,
    this.composerTone = '',
    this.ambLayers = const [],
    this.activeBgm,
    this.visualStage = TextStageVisualSnapshot.empty,
  });

  final TextStageBgFx bgFx;
  final String bgTone;
  final TextStageBgIntensity bgIntensity;
  final TextComposerAuraFx composerFx;
  final String composerTone;
  final List<TextSoundAmbLayer> ambLayers;
  final TextSoundBgmState? activeBgm;
  final TextStageVisualSnapshot visualStage;

  bool get hasBgFx => bgFx != TextStageBgFx.none;
  bool get hasComposerFx => composerFx != TextComposerAuraFx.none;
  bool get hasAmbLayers => ambLayers.isNotEmpty;
  bool get hasBgm => activeBgm != null;
  bool get hasVisualStage => visualStage.isNotEmpty;
  String get bgImageId => visualStage.bgId;
  bool get bgBlur => visualStage.bgBlur;
  TextStageBgTransition get bgTransition => visualStage.bgTransition;
  bool get isActive =>
      hasBgFx || hasComposerFx || hasAmbLayers || hasBgm || hasVisualStage;

  String toContextSummary() {
    if (!isActive) return 'bg_fx=none, composer_fx=none, amb=none';
    final parts = <String>[
      if (hasBgFx) ...[
        'bg_fx=${bgFx.wireName}',
        if (bgTone.trim().isNotEmpty) 'bg_tone=${bgTone.trim()}',
        'bg_intensity=${bgIntensity.name}',
      ] else
        'bg_fx=none',
      if (hasComposerFx) ...[
        'composer_fx=${composerFx.wireName}',
        if (composerTone.trim().isNotEmpty)
          'composer_tone=${composerTone.trim()}',
      ],
      if (hasBgm) 'bgm=${activeBgm!.toCompactSummary()}',
      if (hasAmbLayers)
        'amb=[${ambLayers.map((l) => l.toCompactSummary()).join("; ")}]',
      if (hasVisualStage) visualStage.toCompactContextSummary(),
    ];
    return parts.join(', ');
  }

  TextStoryStageState copyWith({
    TextStageBgFx? bgFx,
    String? bgTone,
    TextStageBgIntensity? bgIntensity,
    TextComposerAuraFx? composerFx,
    String? composerTone,
    List<TextSoundAmbLayer>? ambLayers,
    TextSoundBgmState? activeBgm,
    bool clearActiveBgm = false,
    TextStageVisualSnapshot? visualStage,
  }) => TextStoryStageState(
    bgFx: bgFx ?? this.bgFx,
    bgTone: bgTone ?? this.bgTone,
    bgIntensity: bgIntensity ?? this.bgIntensity,
    composerFx: composerFx ?? this.composerFx,
    composerTone: composerTone ?? this.composerTone,
    ambLayers: ambLayers ?? this.ambLayers,
    activeBgm: clearActiveBgm ? null : (activeBgm ?? this.activeBgm),
    visualStage: visualStage ?? this.visualStage,
  );

  Map<String, dynamic> toJson() => {
    if (bgFx != TextStageBgFx.none) 'bgFx': bgFx.wireName,
    if (bgTone.isNotEmpty) 'bgTone': bgTone,
    if (bgIntensity != TextStageBgIntensity.mid)
      'bgIntensity': bgIntensity.name,
    if (composerFx != TextComposerAuraFx.none)
      'composerFx': composerFx.wireName,
    if (composerTone.isNotEmpty) 'composerTone': composerTone,
    if (ambLayers.isNotEmpty)
      'ambLayers': ambLayers.map((l) => l.toJson()).toList(),
    if (activeBgm != null) 'activeBgm': activeBgm!.toJson(),
    if (visualStage.isNotEmpty) 'visualStage': visualStage.toJson(),
  };

  factory TextStoryStageState.fromJson(Map<String, dynamic> json) {
    final rawVisual = json['visualStage'];
    TextStageVisualSnapshot visual;
    if (rawVisual is Map<String, dynamic>) {
      visual = TextStageVisualSnapshot.fromJson(rawVisual);
    } else if ((json['bgImageId'] ?? json['bg_image']) is String) {
      visual = TextStageVisualSnapshot(
        bgId: ((json['bgImageId'] ?? json['bg_image']) as String? ?? '').trim(),
        bgBlur: (json['bgBlur'] ?? json['bg_blur']) == true,
        bgTransition: TextStageBgTransition.fromName(
          (json['bgTransition'] ?? json['bg_transition']) as String?,
        ),
      );
    } else {
      visual = TextStageVisualSnapshot.empty;
    }
    return TextStoryStageState(
      bgFx: TextStageBgFx.fromName((json['bgFx'] ?? json['bg_fx']) as String?),
      bgTone: ((json['bgTone'] ?? json['bg_tone']) as String? ?? '').trim(),
      bgIntensity: TextStageBgIntensity.fromName(
        (json['bgIntensity'] ?? json['bg_intensity']) as String?,
      ),
      composerFx: TextComposerAuraFx.fromName(
        (json['composerFx'] ?? json['composer_fx']) as String?,
      ),
      composerTone:
          ((json['composerTone'] ?? json['composer_tone']) as String? ?? '')
              .trim(),
      ambLayers: List.unmodifiable(
        (((json['ambLayers'] ?? json['amb_layers']) as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextSoundAmbLayer.tryFromJson)
            .whereType<TextSoundAmbLayer>(),
      ),
      activeBgm:
          (json['activeBgm'] ?? json['active_bgm']) is Map<String, dynamic>
          ? TextSoundBgmState.tryFromJson(
              (json['activeBgm'] ?? json['active_bgm']) as Map<String, dynamic>,
            )
          : null,
      visualStage: visual,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TextStoryStageState &&
      other.bgFx == bgFx &&
      other.bgTone == bgTone &&
      other.bgIntensity == bgIntensity &&
      other.composerFx == composerFx &&
      other.composerTone == composerTone &&
      listEquals(other.ambLayers, ambLayers) &&
      other.activeBgm == activeBgm &&
      other.visualStage == visualStage;

  @override
  int get hashCode => Object.hash(
    bgFx,
    bgTone,
    bgIntensity,
    composerFx,
    composerTone,
    Object.hashAll(ambLayers),
    activeBgm,
    visualStage,
  );
}

/// 一次性瞬发画布演出信号（通过自增 `sequence` 保证连续触发也能可靠重播）。
@immutable
class TextStoryStagePulseEvent {
  const TextStoryStagePulseEvent({
    required this.storyId,
    required this.kind,
    required this.sequence,
    this.tone = '',
  });

  final String storyId;
  final TextStagePulseFx kind;
  final int sequence;
  final String tone;
}

/// 一篇完整的本地故事（文本冒险或小说续写；创建即锁定驱动引擎）。
@immutable
class TextStory {
  const TextStory({
    required this.id,
    required this.mode,
    required this.title,
    this.subtitle = '',
    this.engine = TextStoryEngine.officialNai,
    this.folder = '',
    this.folderId,
    this.modelId = TextModels.xialongV1,
    this.providerId,
    this.memory = '',
    this.authorsNote = '',
    this.rpGuidance = '',
    this.rp = const RpRun(),
    this.initialBoardBlueprint = '',
    this.genre = '',
    this.tags = '',
    this.adventureNotes = const TextAdventureNotes(),
    this.timeline = const TextWorldline(),
    this.blocks = const [],
    this.suggestions = const [],
    this.attachedLoreGroupIds = const [],
    this.attachedGroupExclusions = const {},
    this.useGeneralAssets = false,
    this.defaultBackdropId,
    this.lorebookCategories = LorebookCategories.defaultCategories,
    this.lorebookCategoryIcons = const {},
    this.boardCards = const [],
    this.compactions = const [],
    this.piSessionFile,
    this.piSentContextDigests = const {},
    this.boardAgentSessionFile,
    this.personaId,
    this.mountedPersonaIds = const [],
    this.characterName = '',
    this.loreTokenBudget = 0,
    this.loreScanDepth = 6,
    this.loreRecursiveScanning = true,
    this.forkedFromStoryId,
    this.forkedFromStoryTitle,
    this.forkedAtBlockIndex,
    this.forkedAt,
    this.proactiveEnabled = true,
    this.idleFallbackEnabled = false,
    this.idleFallbackSeconds = 120,
    this.proactiveBurstCount = 0,
    this.scheduledEvents = const [],
    this.actionDeck,
    this.initialActionDeck,
    this.pendingRollCheck,
    this.stageState = const TextStoryStageState(),
    this.customAudioEntries = const [],
    this.stageEntities = const [],
    this.stageBackdrops = const [],
    this.params = TextGenerationParams.defaultPreset,
    required this.createdAt,
    required this.updatedAt,
  });

  static const int maxProactiveBurstCount = 5;
  static const int maxScheduledEvents = 2;

  final String id;
  final TextStoryMode mode;
  final String title;
  final String subtitle;
  final TextStoryEngine engine;
  final String folder;
  final String? folderId;
  final String modelId;
  final String? providerId;
  final String memory;
  final String authorsNote;

  /// Private direction for the GM. Kept out of editable player notes.
  final String rpGuidance;
  final RpRun rp;

  /// 开局剧本带入的一次性初始动态面板蓝图（仅首轮建面板时注入 `<turn_context>`，完成后自动清空，不污染「导演提示」）。
  final String initialBoardBlueprint;
  final String genre;
  final String tags;
  final TextAdventureNotes adventureNotes;
  bool get stageRp => timeline.origin?.work.startsWith('rp_') ?? false;
  final TextWorldline timeline;
  final List<TextStoryBlock> blocks;
  final List<TextAdventureSuggestion> suggestions;

  /// A decision belongs to the current turn and takes precedence over advice.
  List<TextAdventureSuggestion> visibleChoices(bool includeSuggestions) {
    final fixed = suggestions.where((s) => s.curated).toList(growable: false);
    if (fixed.isNotEmpty) return fixed;
    return includeSuggestions ? suggestions : const [];
  }
  final List<String> attachedLoreGroupIds;

  /// 本会话针对各已挂载设定包的局部排除/微调记录（仅影响本会话，不污染设定库母包）。
  final Map<String, TextStoryPackExclusions> attachedGroupExclusions;

  /// 是否在本故事中显式启用全局「通用素材库」（场景背景 + 自定义配乐与音效；基础声库默认暴露不受此项限制）。
  final bool useGeneralAssets;

  /// 可选开场默认背景图 ID（进入故事尚无 `<bg/>` 指令时兜底展示）。
  final String? defaultBackdropId;
  final List<String> lorebookCategories;
  final Map<String, String> lorebookCategoryIcons;
  final List<TextStoryBoardCard> boardCards;
  final List<TextStoryCompactionCheckpoint> compactions;
  final String? piSessionFile;

  /// 当前 Pi 会话分支已发送过的慢变化上下文区块摘要（用于背景设定 / 角色清单 / 音画清单差量去重，压缩/回档/分叉自动清零重发）。
  final Map<String, String> piSentContextDigests;
  final String? boardAgentSessionFile;
  final String? personaId;

  /// 挂载至当前故事的全局角色 / 常驻实体 ID 列表（零拷贝共享立绘差分、标注与档案，不含主角 `personaId`）。
  final List<String> mountedPersonaIds;
  final String characterName;
  final int loreTokenBudget;
  final int loreScanDepth;
  final bool loreRecursiveScanning;
  final String? forkedFromStoryId;
  final String? forkedFromStoryTitle;
  final int? forkedAtBlockIndex;
  final DateTime? forkedAt;
  final bool proactiveEnabled;
  final bool idleFallbackEnabled;
  final int idleFallbackSeconds;
  final int proactiveBurstCount;
  final List<TextScheduledEvent> scheduledEvents;
  final TextActionDeck? actionDeck;
  final TextActionDeck? initialActionDeck;
  final TextPendingRollCheck? pendingRollCheck;
  final TextStoryStageState stageState;
  final List<TextCustomAudioEntry> customAudioEntries;
  final List<TextStageEntity> stageEntities;
  final List<TextStageBackdropAsset> stageBackdrops;
  final TextGenerationParams params;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get hasVisualStageAssets =>
      stageEntities.isNotEmpty || stageBackdrops.isNotEmpty;

  TextStoryPackExclusions exclusionsForGroup(String groupId) =>
      attachedGroupExclusions[groupId] ?? TextStoryPackExclusions.empty;

  bool hasExclusionsForGroup(String groupId) =>
      !exclusionsForGroup(groupId).isEmpty;

  int exclusionCountForGroup(String groupId) =>
      exclusionsForGroup(groupId).totalCount;

  /// 解析当前故事挂载的全局参演角色 / 实体列表（含手动挂载 + 挂载设定包的常驻角色，遵守本会话局部排除，去重并排除主角 `personaId`）。
  List<TextPersona> resolveMountedCast(
    List<TextPersona> personas, {
    List<TextLorebookGroup> lorebookGroups = const [],
  }) {
    if (personas.isEmpty) return const [];
    final byId = {for (final p in personas) p.id: p};
    final seen = <String>{};
    final out = <TextPersona>[];

    void addId(String pid) {
      if (pid.isEmpty || pid == personaId || !seen.add(pid)) return;
      final found = byId[pid];
      if (found != null) out.add(found);
    }

    for (final pid in mountedPersonaIds) {
      addId(pid);
    }
    if (attachedLoreGroupIds.isNotEmpty && lorebookGroups.isNotEmpty) {
      final groupById = {for (final g in lorebookGroups) g.id: g};
      for (final gid in attachedLoreGroupIds) {
        final group = groupById[gid];
        if (group == null) continue;
        final excludedPersonas = exclusionsForGroup(gid).personaIds;
        for (final pid in group.linkedPersonaIds) {
          if (excludedPersonas.contains(pid)) continue;
          addId(pid);
        }
      }
    }
    return List.unmodifiable(out);
  }

  /// 合并主角 + 已挂载全局角色/实体 + 共享世界观组常驻角色 + 本故事专属实体，生成完整的有效视觉舞台实体列表（本故事同名 ID 优先覆盖）。
  List<TextStageEntity> resolveEffectiveStageEntities(
    List<TextPersona> personas, {
    List<TextLorebookGroup> lorebookGroups = const [],
  }) {
    final merged = <TextStageEntity>[];
    final seenIds = <String>{};

    void addIfMissing(TextStageEntity? entity) {
      if (entity == null || !entity.hasAnyAssets) return;
      final key = entity.id.trim().toLowerCase();
      if (key.isEmpty || !seenIds.add(key)) return;
      merged.add(entity);
    }

    // 1. 本故事专属实体优先（允许针对特定故事覆盖同名全局实体）
    for (final local in stageEntities) {
      addIfMissing(local);
    }

    // 2. 绑定的故事主角（若具备立绘资产）
    if (personaId != null && personaId!.isNotEmpty) {
      final protag = personas.where((p) => p.id == personaId).firstOrNull;
      addIfMissing(protag?.toEffectiveStageEntity());
    }

    // 3. 已挂载的全局参演角色 / 常驻实体（含共享世界观组带入）
    for (final cast in resolveMountedCast(
      personas,
      lorebookGroups: lorebookGroups,
    )) {
      addIfMissing(cast.toEffectiveStageEntity());
    }

    return List.unmodifiable(merged);
  }

  /// 合并有效场景背景列表：本故事专属 > 已挂载共享世界观组 > 通用素材库（仅当 `useGeneralAssets == true`）；同名 ID 优先取高优先级层。
  List<TextStageBackdropAsset> resolveEffectiveBackdrops({
    List<TextLorebookGroup> lorebookGroups = const [],
    TextGeneralAssetPool generalAssets = TextGeneralAssetPool.empty,
  }) {
    final merged = <TextStageBackdropAsset>[];
    final seenIds = <String>{};

    void addIfMissing(TextStageBackdropAsset asset) {
      final key = asset.id.trim().toLowerCase();
      if (key.isEmpty || !seenIds.add(key)) return;
      merged.add(asset);
    }

    for (final local in stageBackdrops) {
      addIfMissing(local);
    }
    if (attachedLoreGroupIds.isNotEmpty && lorebookGroups.isNotEmpty) {
      final groupById = {for (final g in lorebookGroups) g.id: g};
      for (final gid in attachedLoreGroupIds) {
        final group = groupById[gid];
        if (group == null) continue;
        final excludedBgs = exclusionsForGroup(gid).backdropIds;
        for (final bg in group.stageBackdrops) {
          if (excludedBgs.contains(bg.id)) continue;
          final normalizedFile = TextWorldAssetRef.isScopedRef(bg.fileName)
              ? bg.fileName
              : TextWorldAssetRef.worldRef(group.id, bg.fileName);
          addIfMissing(
            normalizedFile == bg.fileName
                ? bg
                : bg.copyWith(fileName: normalizedFile),
          );
        }
      }
    }
    if (useGeneralAssets && generalAssets.stageBackdrops.isNotEmpty) {
      for (final bg in generalAssets.stageBackdrops) {
        final normalizedFile = TextWorldAssetRef.isScopedRef(bg.fileName)
            ? bg.fileName
            : TextWorldAssetRef.generalRef(bg.fileName);
        addIfMissing(
          normalizedFile == bg.fileName
              ? bg
              : bg.copyWith(fileName: normalizedFile),
        );
      }
    }
    return List.unmodifiable(merged);
  }

  /// 解析当前故事有效的开场默认背景 ID（本故事显式设置 > 已挂载完整项目的预设开场背景，且需未被排除）。
  String? resolveEffectiveDefaultBackdropId({
    List<TextLorebookGroup> lorebookGroups = const [],
    TextGeneralAssetPool generalAssets = TextGeneralAssetPool.empty,
  }) {
    final eff = resolveEffectiveBackdrops(
      lorebookGroups: lorebookGroups,
      generalAssets: generalAssets,
    );
    final validIds = {for (final b in eff) b.id};
    if (defaultBackdropId != null && validIds.contains(defaultBackdropId)) {
      return defaultBackdropId;
    }
    if (attachedLoreGroupIds.isNotEmpty && lorebookGroups.isNotEmpty) {
      final groupById = {for (final g in lorebookGroups) g.id: g};
      for (final gid in attachedLoreGroupIds) {
        final candidate = groupById[gid]?.defaultBackdropId;
        if (candidate != null && validIds.contains(candidate)) {
          return candidate;
        }
      }
    }
    return null;
  }

  /// 合并有效自定义音频列表（BGM / AMB / SFX）：本故事专属 > 已挂载设定包（遵守本会话局部排除） > 基础声库自定义项（默认暴露） > 通用素材库（仅当 `useGeneralAssets == true`）。
  List<TextCustomAudioEntry> resolveEffectiveAudioEntries({
    List<TextLorebookGroup> lorebookGroups = const [],
    TextGeneralAssetPool generalAssets = TextGeneralAssetPool.empty,
  }) {
    final merged = <TextCustomAudioEntry>[];
    final seenIds = <String>{};

    void addIfMissing(TextCustomAudioEntry entry) {
      final key = entry.id.trim().toLowerCase();
      if (key.isEmpty || !seenIds.add(key)) return;
      merged.add(entry);
    }

    for (final local in customAudioEntries) {
      addIfMissing(local);
    }
    if (attachedLoreGroupIds.isNotEmpty && lorebookGroups.isNotEmpty) {
      final groupById = {for (final g in lorebookGroups) g.id: g};
      for (final gid in attachedLoreGroupIds) {
        final group = groupById[gid];
        if (group == null) continue;
        final excludedAudio = exclusionsForGroup(gid).audioIds;
        for (final entry in group.customAudioEntries) {
          if (excludedAudio.contains(entry.id)) continue;
          final normalizedFile = TextWorldAssetRef.isScopedRef(entry.fileName)
              ? entry.fileName
              : TextWorldAssetRef.worldRef(group.id, entry.fileName);
          addIfMissing(
            normalizedFile == entry.fileName
                ? entry
                : entry.copyWith(fileName: normalizedFile),
          );
        }
      }
    }
    // 基础声库内用户新增的音频默认对所有第三方故事开放暴露
    for (final entry in generalAssets.baseAudioEntries) {
      final normalizedFile = TextWorldAssetRef.isScopedRef(entry.fileName)
          ? entry.fileName
          : TextWorldAssetRef.generalRef(entry.fileName);
      addIfMissing(
        normalizedFile == entry.fileName
            ? entry
            : entry.copyWith(fileName: normalizedFile),
      );
    }
    if (useGeneralAssets && generalAssets.customAudioEntries.isNotEmpty) {
      for (final entry in generalAssets.customAudioEntries) {
        final normalizedFile = TextWorldAssetRef.isScopedRef(entry.fileName)
            ? entry.fileName
            : TextWorldAssetRef.generalRef(entry.fileName);
        addIfMissing(
          normalizedFile == entry.fileName
              ? entry
              : entry.copyWith(fileName: normalizedFile),
        );
      }
    }
    return List.unmodifiable(merged);
  }

  bool hasAnyVisualStageAssets(
    List<TextPersona> personas, {
    List<TextLorebookGroup> lorebookGroups = const [],
    TextGeneralAssetPool generalAssets = TextGeneralAssetPool.empty,
  }) =>
      resolveEffectiveBackdrops(
        lorebookGroups: lorebookGroups,
        generalAssets: generalAssets,
      ).isNotEmpty ||
      resolveEffectiveStageEntities(
        personas,
        lorebookGroups: lorebookGroups,
      ).isNotEmpty;

  bool get isForked =>
      forkedFromStoryId != null && forkedFromStoryId!.isNotEmpty;

  bool get isOfficialEngine => engine == TextStoryEngine.officialNai;
  bool get isThirdPartyEngine => engine == TextStoryEngine.thirdParty;
  bool get proactiveBurstLimitReached =>
      proactiveBurstCount >= maxProactiveBurstCount;
  TextScheduledEvent? get activeDeadlineEvent {
    for (final ev in scheduledEvents) {
      if (ev.isDeadline) return ev;
    }
    return null;
  }

  TextStoryCompactionCheckpoint? get latestCompaction =>
      compactions.isEmpty ? null : compactions.last;

  int get totalCharacters => blocks
      .where((b) => !b.source.isOoc)
      .fold<int>(
        0,
        (sum, b) =>
            sum +
            (isOfficialEngine
                ? b.activeText.length
                : TextNarrativeStageParser.stripNarrativeStageMarkup(
                    b.activeText,
                  ).length),
      );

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
      : blocks.where((b) => !b.source.isOoc).length;

  static final _mdHeadingOrQuoteRe = RegExp(
    r'^\s{0,3}(?:#{1,6}\s+|>\s+)',
    multiLine: true,
  );
  static final _mdInlineEmphasisRe = RegExp(
    r'\*\*(.+?)\*\*|__(.+?)__|~~(.+?)~~|`([^`]+)`',
  );

  String get excerpt {
    for (final b in blocks.reversed) {
      if (b.source.isOoc) continue;
      final t =
          (isOfficialEngine
                  ? b.activeText
                  : TextNarrativeStageParser.stripNarrativeStageMarkup(
                      b.activeText,
                    ))
              .trim();
      if (t.isNotEmpty) {
        return t
            .replaceAll(_mdHeadingOrQuoteRe, '')
            .replaceAllMapped(
              _mdInlineEmphasisRe,
              (m) =>
                  (m.group(1) ?? m.group(2) ?? m.group(3) ?? m.group(4) ?? '')
                      .trim(),
            )
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
      }
    }
    return '';
  }

  TextStory copyWith({
    String? id,
    TextStoryMode? mode,
    String? title,
    String? subtitle,
    TextStoryEngine? engine,
    String? folder,
    String? folderId,
    bool clearFolderId = false,
    String? modelId,
    String? providerId,
    bool clearProviderId = false,
    String? memory,
    String? authorsNote,
    String? rpGuidance,
    RpRun? rp,
    String? initialBoardBlueprint,
    String? genre,
    String? tags,
    TextAdventureNotes? adventureNotes,
    TextWorldline? timeline,
    List<TextStoryBlock>? blocks,
    List<TextAdventureSuggestion>? suggestions,
    List<String>? attachedLoreGroupIds,
    Map<String, TextStoryPackExclusions>? attachedGroupExclusions,
    bool? useGeneralAssets,
    String? defaultBackdropId,
    bool clearDefaultBackdropId = false,
    List<String>? lorebookCategories,
    Map<String, String>? lorebookCategoryIcons,
    List<TextStoryBoardCard>? boardCards,
    List<TextStoryCompactionCheckpoint>? compactions,
    String? piSessionFile,
    bool clearPiSessionFile = false,
    Map<String, String>? piSentContextDigests,
    String? boardAgentSessionFile,
    bool clearBoardAgentSessionFile = false,
    String? personaId,
    bool clearPersonaId = false,
    List<String>? mountedPersonaIds,
    String? characterName,
    int? loreTokenBudget,
    int? loreScanDepth,
    bool? loreRecursiveScanning,
    String? forkedFromStoryId,
    String? forkedFromStoryTitle,
    int? forkedAtBlockIndex,
    DateTime? forkedAt,
    bool? proactiveEnabled,
    bool? idleFallbackEnabled,
    int? idleFallbackSeconds,
    int? proactiveBurstCount,
    List<TextScheduledEvent>? scheduledEvents,
    TextActionDeck? actionDeck,
    bool clearActionDeck = false,
    TextActionDeck? initialActionDeck,
    bool clearInitialActionDeck = false,
    TextPendingRollCheck? pendingRollCheck,
    bool clearPendingRollCheck = false,
    TextStoryStageState? stageState,
    List<TextCustomAudioEntry>? customAudioEntries,
    List<TextStageEntity>? stageEntities,
    List<TextStageBackdropAsset>? stageBackdrops,
    TextGenerationParams? params,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => TextStory(
    id: id ?? this.id,
    mode: mode ?? this.mode,
    title: title ?? this.title,
    subtitle: subtitle ?? this.subtitle,
    engine: engine ?? this.engine,
    folder: folder ?? this.folder,
    folderId: clearFolderId ? null : (folderId ?? this.folderId),
    modelId: modelId ?? this.modelId,
    providerId: clearProviderId ? null : (providerId ?? this.providerId),
    memory: memory ?? this.memory,
    authorsNote: authorsNote ?? this.authorsNote,
    rpGuidance: rpGuidance ?? this.rpGuidance,
    rp: rp ?? this.rp,
    initialBoardBlueprint: initialBoardBlueprint ?? this.initialBoardBlueprint,
    genre: genre ?? this.genre,
    tags: tags ?? this.tags,
    adventureNotes: adventureNotes ?? this.adventureNotes,
    timeline:
        timeline ??
        (id == null || id == this.id ? this.timeline : const TextWorldline()),
    blocks: blocks ?? this.blocks,
    suggestions: suggestions ?? this.suggestions,
    attachedLoreGroupIds: attachedLoreGroupIds ?? this.attachedLoreGroupIds,
    attachedGroupExclusions:
        attachedGroupExclusions ?? this.attachedGroupExclusions,
    useGeneralAssets: useGeneralAssets ?? this.useGeneralAssets,
    defaultBackdropId: clearDefaultBackdropId
        ? null
        : (defaultBackdropId ?? this.defaultBackdropId),
    lorebookCategories: lorebookCategories ?? this.lorebookCategories,
    lorebookCategoryIcons: lorebookCategoryIcons ?? this.lorebookCategoryIcons,
    boardCards: boardCards ?? this.boardCards,
    compactions: compactions ?? this.compactions,
    piSessionFile: clearPiSessionFile
        ? null
        : (piSessionFile ?? this.piSessionFile),
    piSentContextDigests: piSentContextDigests ?? this.piSentContextDigests,
    boardAgentSessionFile: clearBoardAgentSessionFile
        ? null
        : (boardAgentSessionFile ?? this.boardAgentSessionFile),
    personaId: clearPersonaId ? null : (personaId ?? this.personaId),
    mountedPersonaIds: mountedPersonaIds ?? this.mountedPersonaIds,
    characterName: characterName ?? this.characterName,
    loreTokenBudget: loreTokenBudget ?? this.loreTokenBudget,
    loreScanDepth: loreScanDepth ?? this.loreScanDepth,
    loreRecursiveScanning: loreRecursiveScanning ?? this.loreRecursiveScanning,
    forkedFromStoryId: forkedFromStoryId ?? this.forkedFromStoryId,
    forkedFromStoryTitle: forkedFromStoryTitle ?? this.forkedFromStoryTitle,
    forkedAtBlockIndex: forkedAtBlockIndex ?? this.forkedAtBlockIndex,
    forkedAt: forkedAt ?? this.forkedAt,
    proactiveEnabled: proactiveEnabled ?? this.proactiveEnabled,
    idleFallbackEnabled: idleFallbackEnabled ?? this.idleFallbackEnabled,
    idleFallbackSeconds: idleFallbackSeconds ?? this.idleFallbackSeconds,
    proactiveBurstCount: proactiveBurstCount ?? this.proactiveBurstCount,
    scheduledEvents: scheduledEvents ?? this.scheduledEvents,
    actionDeck: clearActionDeck ? null : (actionDeck ?? this.actionDeck),
    initialActionDeck: clearInitialActionDeck
        ? null
        : (initialActionDeck ?? this.initialActionDeck),
    pendingRollCheck: clearPendingRollCheck
        ? null
        : (pendingRollCheck ?? this.pendingRollCheck),
    stageState: stageState ?? this.stageState,
    customAudioEntries: customAudioEntries ?? this.customAudioEntries,
    stageEntities: stageEntities ?? this.stageEntities,
    stageBackdrops: stageBackdrops ?? this.stageBackdrops,
    params: params ?? this.params,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'mode': mode.name,
    'title': title,
    if (subtitle.isNotEmpty) 'subtitle': subtitle,
    'engine': engine.name,
    'folder': folder,
    if (folderId != null && folderId!.isNotEmpty) 'folderId': folderId,
    'modelId': modelId,
    if (providerId != null) 'providerId': providerId,
    'memory': memory,
    'authorsNote': authorsNote,
    if (rpGuidance.isNotEmpty) 'rpGuidance': rpGuidance,
    if (rp.data.isNotEmpty) 'rp': rp.data,
    if (initialBoardBlueprint.trim().isNotEmpty)
      'initialBoardBlueprint': initialBoardBlueprint.trim(),
    'genre': genre,
    'tags': tags,
    'adventureNotes': adventureNotes.toJson(),
    'blocks': blocks.map((b) => b.toJson()).toList(),
    if (suggestions.isNotEmpty)
      'suggestions': suggestions.map((s) => s.toJson()).toList(),
    if (attachedLoreGroupIds.isNotEmpty)
      'attachedLoreGroupIds': attachedLoreGroupIds,
    if (attachedGroupExclusions.values.any((v) => !v.isEmpty))
      'attachedGroupExclusions': {
        for (final e in attachedGroupExclusions.entries)
          if (!e.value.isEmpty) e.key: e.value.toJson(),
      },
    if (useGeneralAssets) 'useGeneralAssets': true,
    if (defaultBackdropId != null && defaultBackdropId!.isNotEmpty)
      'defaultBackdropId': defaultBackdropId,
    if (!listEquals(lorebookCategories, LorebookCategories.defaultCategories))
      'lorebookCategories': lorebookCategories,
    if (lorebookCategoryIcons.isNotEmpty)
      'lorebookCategoryIcons': lorebookCategoryIcons,
    if (boardCards.isNotEmpty)
      'boardCards': boardCards.map((c) => c.toJson()).toList(),
    if (compactions.isNotEmpty)
      'compactions': compactions.map((c) => c.toJson()).toList(),
    if (piSessionFile != null && piSessionFile!.isNotEmpty)
      'piSessionFile': piSessionFile,
    if (piSentContextDigests.isNotEmpty)
      'piSentContextDigests': piSentContextDigests,
    if (boardAgentSessionFile != null && boardAgentSessionFile!.isNotEmpty)
      'boardAgentSessionFile': boardAgentSessionFile,
    if (personaId != null && personaId!.isNotEmpty) 'personaId': personaId,
    if (mountedPersonaIds.isNotEmpty) 'mountedPersonaIds': mountedPersonaIds,
    if (characterName.isNotEmpty) 'characterName': characterName,
    if (loreTokenBudget > 0) 'loreTokenBudget': loreTokenBudget,
    if (loreScanDepth != 6) 'loreScanDepth': loreScanDepth,
    if (!loreRecursiveScanning) 'loreRecursiveScanning': false,
    if (forkedFromStoryId != null && forkedFromStoryId!.isNotEmpty)
      'forkedFromStoryId': forkedFromStoryId,
    if (forkedFromStoryTitle != null && forkedFromStoryTitle!.isNotEmpty)
      'forkedFromStoryTitle': forkedFromStoryTitle,
    if (forkedAtBlockIndex != null) 'forkedAtBlockIndex': forkedAtBlockIndex,
    if (forkedAt != null) 'forkedAt': forkedAt!.toIso8601String(),
    if (!proactiveEnabled) 'proactiveEnabled': false,
    if (idleFallbackEnabled) 'idleFallbackEnabled': true,
    if (idleFallbackSeconds != 120) 'idleFallbackSeconds': idleFallbackSeconds,
    if (proactiveBurstCount > 0) 'proactiveBurstCount': proactiveBurstCount,
    if (scheduledEvents.isNotEmpty)
      'scheduledEvents': scheduledEvents.map((e) => e.toJson()).toList(),
    if (actionDeck != null && actionDeck!.isVisible)
      'actionDeck': actionDeck!.toJson(),
    if (initialActionDeck != null && initialActionDeck!.isVisible)
      'initialActionDeck': initialActionDeck!.toJson(),
    if (pendingRollCheck != null)
      'pendingRollCheck': pendingRollCheck!.toJson(),
    if (stageState.isActive) 'stageState': stageState.toJson(),
    if (customAudioEntries.isNotEmpty)
      'customAudioEntries': customAudioEntries.map((e) => e.toJson()).toList(),
    if (stageEntities.isNotEmpty)
      'stageEntities': stageEntities.map((e) => e.toJson()).toList(),
    if (stageBackdrops.isNotEmpty)
      'stageBackdrops': stageBackdrops.map((b) => b.toJson()).toList(),
    'params': params.toJson(),
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory TextStory.fromJson(Map<String, dynamic> json) {
    final modelId = (json['modelId'] as String?) ?? TextModels.xialongV1;
    final providerId = json['providerId'] as String?;
    return TextStory(
      id: (json['id'] as String?) ?? '',
      mode: TextStoryMode.fromName(json['mode'] as String?),
      title: (json['title'] as String?) ?? '',
      subtitle: (json['subtitle'] as String?) ?? '',
      engine: TextStoryEngine.fromName(
        json['engine'] as String?,
        fallbackModelId: modelId,
        fallbackProviderId: providerId,
      ),
      folder: (json['folder'] as String?) ?? '',
      folderId: (() {
        final raw = (json['folderId'] as String?)?.trim();
        return (raw != null && raw.isNotEmpty) ? raw : null;
      })(),
      modelId: modelId,
      providerId: providerId,
      memory: (json['memory'] as String?) ?? '',
      authorsNote: (json['authorsNote'] as String?) ?? '',
      rpGuidance: json['rpGuidance'] as String? ?? '',
      rp: RpRun(rpMap(json['rp'])),
      initialBoardBlueprint: (json['initialBoardBlueprint'] as String? ?? '')
          .trim(),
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
      attachedLoreGroupIds: List.unmodifiable(
        ((json['attachedLoreGroupIds'] as List?) ?? const [])
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty),
      ),
      attachedGroupExclusions: (() {
        final raw = json['attachedGroupExclusions'];
        if (raw is! Map) return const <String, TextStoryPackExclusions>{};
        final map = <String, TextStoryPackExclusions>{};
        for (final e in raw.entries) {
          final v = e.value;
          if (v is Map<String, dynamic>) {
            final parsed = TextStoryPackExclusions.fromJson(v);
            if (!parsed.isEmpty) map[e.key.toString()] = parsed;
          }
        }
        return Map<String, TextStoryPackExclusions>.unmodifiable(map);
      })(),
      useGeneralAssets: json['useGeneralAssets'] == true,
      defaultBackdropId: (() {
        final raw = (json['defaultBackdropId'] as String?)?.trim();
        return (raw != null && raw.isNotEmpty) ? raw : null;
      })(),
      lorebookCategories:
          json.containsKey('lorebookCategories') &&
              json['lorebookCategories'] is List
          ? LorebookCategories.normalizeList(
              (json['lorebookCategories'] as List).map((e) => e.toString()),
            )
          : LorebookCategories.defaultCategories,
      lorebookCategoryIcons: json['lorebookCategoryIcons'] is Map
          ? LorebookCategories.normalizeIconMap({
              for (final e in (json['lorebookCategoryIcons'] as Map).entries)
                e.key.toString(): e.value.toString(),
            })
          : const {},
      boardCards: List.unmodifiable(
        ((json['boardCards'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextStoryBoardCard.fromJson)
            .where((c) => c.id.isNotEmpty),
      ),
      compactions: List.unmodifiable(
        ((json['compactions'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextStoryCompactionCheckpoint.fromJson)
            .where((c) => c.upToBlockId.isNotEmpty),
      ),
      piSessionFile: json['piSessionFile'] as String?,
      piSentContextDigests: json['piSentContextDigests'] is Map
          ? Map<String, String>.unmodifiable({
              for (final e in (json['piSentContextDigests'] as Map).entries)
                if (e.key.toString().trim().isNotEmpty &&
                    e.value.toString().trim().isNotEmpty)
                  e.key.toString().trim(): e.value.toString().trim(),
            })
          : const {},
      boardAgentSessionFile: json['boardAgentSessionFile'] as String?,
      personaId: json['personaId'] as String?,
      mountedPersonaIds: List.unmodifiable(
        ((json['mountedPersonaIds'] as List?) ?? const [])
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty),
      ),
      characterName: (json['characterName'] as String?) ?? '',
      loreTokenBudget: ((json['loreTokenBudget'] as num?)?.toInt() ?? 0).clamp(
        0,
        1000000,
      ),
      loreScanDepth: ((json['loreScanDepth'] as num?)?.toInt() ?? 6).clamp(
        1,
        32,
      ),
      loreRecursiveScanning: json['loreRecursiveScanning'] != false,
      forkedFromStoryId: json['forkedFromStoryId'] as String?,
      forkedFromStoryTitle: json['forkedFromStoryTitle'] as String?,
      forkedAtBlockIndex: (json['forkedAtBlockIndex'] as num?)?.toInt(),
      forkedAt: DateTime.tryParse((json['forkedAt'] as String?) ?? ''),
      proactiveEnabled: json['proactiveEnabled'] != false,
      idleFallbackEnabled: json['idleFallbackEnabled'] == true,
      idleFallbackSeconds:
          ((json['idleFallbackSeconds'] as num?)?.toInt() ?? 120).clamp(
            30,
            600,
          ),
      proactiveBurstCount: ((json['proactiveBurstCount'] as num?)?.toInt() ?? 0)
          .clamp(0, maxProactiveBurstCount),
      scheduledEvents: List.unmodifiable(
        ((json['scheduledEvents'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextScheduledEvent.fromJson)
            .where((e) => e.id.isNotEmpty && e.prompt.isNotEmpty)
            .take(maxScheduledEvents),
      ),
      actionDeck: json['actionDeck'] is Map<String, dynamic>
          ? TextActionDeck.fromJson(json['actionDeck'] as Map<String, dynamic>)
          : null,
      initialActionDeck: json['initialActionDeck'] is Map<String, dynamic>
          ? TextActionDeck.fromJson(
              json['initialActionDeck'] as Map<String, dynamic>,
            )
          : null,
      pendingRollCheck: json['pendingRollCheck'] is Map<String, dynamic>
          ? TextPendingRollCheck.fromJson(
              json['pendingRollCheck'] as Map<String, dynamic>,
            )
          : null,
      stageState: json['stageState'] is Map<String, dynamic>
          ? TextStoryStageState.fromJson(
              json['stageState'] as Map<String, dynamic>,
            )
          : const TextStoryStageState(),
      customAudioEntries: List.unmodifiable(
        ((json['customAudioEntries'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextCustomAudioEntry.fromJson)
            .where((e) => e.id.isNotEmpty && e.fileName.isNotEmpty),
      ),
      stageEntities: List.unmodifiable(
        ((json['stageEntities'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextStageEntity.tryFromJson)
            .whereType<TextStageEntity>(),
      ),
      stageBackdrops: List.unmodifiable(
        ((json['stageBackdrops'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextStageBackdropAsset.tryFromJson)
            .whereType<TextStageBackdropAsset>(),
      ),
      params: json['params'] is Map<String, dynamic>
          ? TextGenerationParams.fromJson(
              json['params'] as Map<String, dynamic>,
            )
          : TextGenerationParams.defaultPreset,
      createdAt:
          DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse((json['updatedAt'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}

/// 阅读与全局文本工坊偏好。
@immutable
class TextReadingPrefs {
  final bool stageForNew;
  final Map<String, StagePlace> stagePlaces;
  const TextReadingPrefs({
    this.stageForNew = false,
    this.stagePlaces = const {},
    this.serifFont = false,
    this.fontSize = 15.5,
    this.columnWidth = 700,
    this.showIllustrations = true,
    this.showSuggestions = true,
    this.showOocBlocks = true,
    this.textRevealSpeed = TextRevealSpeed.normal,
    this.enableStageFx = true,
    this.visualStageMode = TextStageVisualDisplayMode.sixSlot,
    this.visualBgDim = 0.54,
    this.visualLivingMotion = true,
    this.visualEnvTint = 0.12,
    this.soundscapeMuted = false,
    this.bgmVolume = 0.65,
    this.ambVolume = 0.45,
    this.sfxVolume = 0.75,
    this.voiceVolume = 0.85,
    this.leftSidebarWidth = 262.0,
    this.rightInspectorWidth = 320.0,
    this.suggestionsModelKey = '',
    this.suggestionsReasoningEffort = 'min',
    this.sceneForgeModelKey = '',
  });

  static const double defaultLeftSidebarWidth = 262.0;
  static const double minLeftSidebarWidth = 210.0;
  static const double maxLeftSidebarWidth = 380.0;
  static const double defaultRightInspectorWidth = 320.0;
  static const double minRightInspectorWidth = 260.0;
  static const double maxRightInspectorWidth = 600.0;

  final bool serifFont;
  final double fontSize;
  final double columnWidth;
  final bool showIllustrations;
  final bool showSuggestions;
  final bool showOocBlocks;
  final TextRevealSpeed textRevealSpeed;
  final bool enableStageFx;
  final TextStageVisualDisplayMode visualStageMode;
  final double visualBgDim;
  final bool visualLivingMotion;

  /// 场景背景自动环境微融色强度（0.0 关闭 / 0.12 克制默认 / 0.22 浓郁）。
  final double visualEnvTint;
  final bool soundscapeMuted;
  final double bgmVolume;
  final double ambVolume;
  final double sfxVolume;
  final double voiceVolume;
  final double leftSidebarWidth;
  final double rightInspectorWidth;

  /// 全局行动建议模型 selectionKey（空字符串表示跟随当前故事模型）。
  final String suggestionsModelKey;

  /// 全局行动建议思考强度（`'min'` 表示自动取模型与服务商已配置好的最低可用档位）。
  final String suggestionsReasoningEffort;

  /// 全局组件工匠（Scene Forge / Board Subagent）模型 selectionKey（空字符串表示跟随当前故事模型）。
  final String sceneForgeModelKey;

  TextReadingPrefs copyWith({
    bool? stageForNew,
    Map<String, StagePlace>? stagePlaces,
    bool? serifFont,
    double? fontSize,
    double? columnWidth,
    bool? showIllustrations,
    bool? showSuggestions,
    bool? showOocBlocks,
    TextRevealSpeed? textRevealSpeed,
    bool? enableStageFx,
    TextStageVisualDisplayMode? visualStageMode,
    double? visualBgDim,
    bool? visualLivingMotion,
    double? visualEnvTint,
    bool? soundscapeMuted,
    double? bgmVolume,
    double? ambVolume,
    double? sfxVolume,
    double? voiceVolume,
    double? leftSidebarWidth,
    double? rightInspectorWidth,
    String? suggestionsModelKey,
    String? suggestionsReasoningEffort,
    String? sceneForgeModelKey,
  }) => TextReadingPrefs(
    stageForNew: stageForNew ?? this.stageForNew,
    stagePlaces: stagePlaces ?? this.stagePlaces,
    serifFont: serifFont ?? this.serifFont,
    fontSize: fontSize ?? this.fontSize,
    columnWidth: columnWidth ?? this.columnWidth,
    showIllustrations: showIllustrations ?? this.showIllustrations,
    showSuggestions: showSuggestions ?? this.showSuggestions,
    showOocBlocks: showOocBlocks ?? this.showOocBlocks,
    textRevealSpeed: textRevealSpeed ?? this.textRevealSpeed,
    enableStageFx: enableStageFx ?? this.enableStageFx,
    visualStageMode: visualStageMode ?? this.visualStageMode,
    visualBgDim: (visualBgDim ?? this.visualBgDim).clamp(0.15, 0.88).toDouble(),
    visualLivingMotion: visualLivingMotion ?? this.visualLivingMotion,
    visualEnvTint: (visualEnvTint ?? this.visualEnvTint)
        .clamp(0.0, 0.28)
        .toDouble(),
    soundscapeMuted: soundscapeMuted ?? this.soundscapeMuted,
    bgmVolume: (bgmVolume ?? this.bgmVolume).clamp(0.0, 1.0).toDouble(),
    ambVolume: (ambVolume ?? this.ambVolume).clamp(0.0, 1.0).toDouble(),
    sfxVolume: (sfxVolume ?? this.sfxVolume).clamp(0.0, 1.0).toDouble(),
    voiceVolume: (voiceVolume ?? this.voiceVolume).clamp(0.0, 1.0).toDouble(),
    leftSidebarWidth: (leftSidebarWidth ?? this.leftSidebarWidth)
        .clamp(minLeftSidebarWidth, maxLeftSidebarWidth)
        .toDouble(),
    rightInspectorWidth: (rightInspectorWidth ?? this.rightInspectorWidth)
        .clamp(minRightInspectorWidth, maxRightInspectorWidth)
        .toDouble(),
    suggestionsModelKey: suggestionsModelKey ?? this.suggestionsModelKey,
    suggestionsReasoningEffort:
        suggestionsReasoningEffort ?? this.suggestionsReasoningEffort,
    sceneForgeModelKey: sceneForgeModelKey ?? this.sceneForgeModelKey,
  );

  Map<String, dynamic> toJson() => {
    // Older clients treat a missing key as enabled. Persist both choices.
    'stageForNew': stageForNew,
    if (stagePlaces.isNotEmpty)
      'stagePlaces': stagePlaces.map(
        (id, place) => MapEntry(id, place.toJson()),
      ),
    'serifFont': serifFont,
    'fontSize': fontSize,
    'columnWidth': columnWidth,
    'showIllustrations': showIllustrations,
    'showSuggestions': showSuggestions,
    if (!showOocBlocks) 'showOocBlocks': false,
    if (textRevealSpeed != TextRevealSpeed.normal)
      'textRevealSpeed': textRevealSpeed.name,
    if (!enableStageFx) 'enableStageFx': false,
    if (visualStageMode != TextStageVisualDisplayMode.sixSlot)
      'visualStageMode': visualStageMode.name,
    if ((visualBgDim - 0.54).abs() > 0.005)
      'visualBgDim': double.parse(visualBgDim.toStringAsFixed(2)),
    if (!visualLivingMotion) 'visualLivingMotion': false,
    if ((visualEnvTint - 0.12).abs() > 0.005)
      'visualEnvTint': double.parse(visualEnvTint.toStringAsFixed(2)),
    if (soundscapeMuted) 'soundscapeMuted': true,
    if ((bgmVolume - 0.65).abs() > 0.005)
      'bgmVolume': double.parse(bgmVolume.toStringAsFixed(2)),
    if ((ambVolume - 0.45).abs() > 0.005)
      'ambVolume': double.parse(ambVolume.toStringAsFixed(2)),
    if ((sfxVolume - 0.75).abs() > 0.005)
      'sfxVolume': double.parse(sfxVolume.toStringAsFixed(2)),
    if ((voiceVolume - 0.85).abs() > 0.005)
      'voiceVolume': double.parse(voiceVolume.toStringAsFixed(2)),
    if (leftSidebarWidth != defaultLeftSidebarWidth)
      'leftSidebarWidth': leftSidebarWidth,
    if (rightInspectorWidth != defaultRightInspectorWidth)
      'rightInspectorWidth': rightInspectorWidth,
    if (suggestionsModelKey.isNotEmpty)
      'suggestionsModelKey': suggestionsModelKey,
    if (suggestionsReasoningEffort != 'min')
      'suggestionsReasoningEffort': suggestionsReasoningEffort,
    if (sceneForgeModelKey.isNotEmpty) 'sceneForgeModelKey': sceneForgeModelKey,
  };

  factory TextReadingPrefs.fromJson(Map<String, dynamic> json) =>
      TextReadingPrefs(
        stageForNew: json['stageForNew'] == true,
        stagePlaces: {
          if (json['stagePlaces'] is Map)
            for (final e in (json['stagePlaces'] as Map).entries)
              if (e.key is String && e.value is Map)
                e.key as String: StagePlace.read(e.value as Map),
        },
        serifFont: json['serifFont'] == true,
        fontSize: (json['fontSize'] as num?)?.toDouble() ?? 15.5,
        columnWidth: (json['columnWidth'] as num?)?.toDouble() ?? 700,
        showIllustrations: json['showIllustrations'] != false,
        showSuggestions: json['showSuggestions'] != false,
        showOocBlocks: json['showOocBlocks'] != false,
        textRevealSpeed: TextRevealSpeed.fromName(
          json['textRevealSpeed'] as String?,
        ),
        enableStageFx: json['enableStageFx'] != false,
        visualStageMode: TextStageVisualDisplayMode.fromName(
          json['visualStageMode'] as String?,
        ),
        visualBgDim: ((json['visualBgDim'] as num?)?.toDouble() ?? 0.54)
            .clamp(0.15, 0.88)
            .toDouble(),
        visualLivingMotion: json['visualLivingMotion'] != false,
        visualEnvTint: ((json['visualEnvTint'] as num?)?.toDouble() ?? 0.12)
            .clamp(0.0, 0.28)
            .toDouble(),
        soundscapeMuted: json['soundscapeMuted'] == true,
        bgmVolume: ((json['bgmVolume'] as num?)?.toDouble() ?? 0.65)
            .clamp(0.0, 1.0)
            .toDouble(),
        ambVolume: ((json['ambVolume'] as num?)?.toDouble() ?? 0.45)
            .clamp(0.0, 1.0)
            .toDouble(),
        sfxVolume: ((json['sfxVolume'] as num?)?.toDouble() ?? 0.75)
            .clamp(0.0, 1.0)
            .toDouble(),
        voiceVolume: ((json['voiceVolume'] as num?)?.toDouble() ?? 0.85)
            .clamp(0.0, 1.0)
            .toDouble(),
        leftSidebarWidth:
            ((json['leftSidebarWidth'] as num?)?.toDouble() ??
                    defaultLeftSidebarWidth)
                .clamp(minLeftSidebarWidth, maxLeftSidebarWidth)
                .toDouble(),
        rightInspectorWidth:
            ((json['rightInspectorWidth'] as num?)?.toDouble() ??
                    defaultRightInspectorWidth)
                .clamp(minRightInspectorWidth, maxRightInspectorWidth)
                .toDouble(),
        suggestionsModelKey: (json['suggestionsModelKey'] as String?) ?? '',
        suggestionsReasoningEffort:
            (json['suggestionsReasoningEffort'] as String?) ?? 'min',
        sceneForgeModelKey: (json['sceneForgeModelKey'] as String?) ?? '',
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
    this.maxOutputTokensLimit,
    this.configuredMaxOutputTokens,
    this.catalogMaxOutputTokens,
    this.reasoningProtocol = 'standard',
    this.reasoningFormat,
    this.vendor,
    this.providerPreset,
    this.timeoutSeconds,
    this.isOfficialOpenCode = false,
    this.budgetMin,
    this.budgetMax,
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

  /// 官方 NAI 模型的单次输出滑块上限（按模型滚动窗口预留安全边际，如 Xialong 6144 / GLM-4.6 4096）。
  final int? maxOutputTokensLimit;

  /// 第三方模型在「设置 → 模型与服务商」里显式填写的最大输出 token 数（为空时走上游默认）。
  final int? configuredMaxOutputTokens;

  /// 第三方模型目录登记的最大输出 token 数（用于 Anthropic 协议必填 `max_tokens` 兜底）。
  final int? catalogMaxOutputTokens;

  /// 第三方模型思考协议：`'standard'` 或 `'adaptive'`（如 Claude 4.6+ 自适应思考）。
  final String reasoningProtocol;

  /// 第三方模型思考格式标识（如 `'anthropicBudget'`、`'geminiBudget'`、`'qwenToggle'`）。
  final String? reasoningFormat;

  /// 第三方服务商预设标识（如 `'deepseek'`、`'qwen'`）。
  final String? vendor;

  /// 第三方服务商具体预设名称（如 `'openaiChat'`、`'openCodeGo'`、`'pollinations'`）。
  final String? providerPreset;

  /// 第三方服务商在设置里配置的请求超时时间（秒）。
  final int? timeoutSeconds;

  /// 是否指向官方 OpenCode（`opencode.ai`）端点，需要携带 `x-opencode-session` 请求头。
  final bool isOfficialOpenCode;

  /// 旧版预算型思考模型的最小/最大思考预算（仅 `anthropicBudget` / `geminiBudget` 使用）。
  final int? budgetMin;
  final int? budgetMax;

  TextStoryEngine get engine =>
      isOfficialNai ? TextStoryEngine.officialNai : TextStoryEngine.thirdParty;

  String get selectionKey =>
      isOfficialNai ? 'nai::$modelId' : 'ext::${providerId ?? ''}::$modelId';

  /// 官方 NAI 模型滑块与请求上限；默认按安全值 4096 处理。
  int get effectiveMaxOutputTokensLimit => maxOutputTokensLimit ?? 4096;

  static final _reasoningModelPattern = RegExp(
    r'(^|[/:\-_])(o1|o3|o4|gpt-5|claude-3[\.\-]7|claude-(?:sonnet|opus|haiku)?[\.\-]?[45]|gemini-2[\.\-]5|gemini-[34]|deepseek-r|reasoner|qwq|thinking|r1)',
    caseSensitive: false,
  );

  static const List<String> _reasoningEffortAscOrder = [
    'off',
    'none',
    'minimal',
    'low',
    'medium',
    'on',
    'high',
    'xhigh',
    'max',
  ];

  /// 模型是否支持思考开关或思考强度子菜单。
  bool get supportsReasoningEffort {
    if (availableReasoningEfforts.isNotEmpty) return true;
    if (isOfficialNai) return false;
    return _reasoningModelPattern.hasMatch(modelId);
  }

  /// 模型可用的思考选项（不含顶部的 `auto` 跟随上游项）。
  List<String> get effectiveReasoningEfforts {
    if (!supportsReasoningEffort) return const [];
    if (availableReasoningEfforts.isNotEmpty) return availableReasoningEfforts;
    return const ['off', 'low', 'medium', 'high'];
  }

  /// 从模型与服务商已配置好的思考档位中选取最低可用档位（不支持思考调节则返回 null）。
  String? get lowestReasoningEffort {
    final efforts = effectiveReasoningEfforts;
    if (efforts.isEmpty) return null;
    for (final candidate in _reasoningEffortAscOrder) {
      if (efforts.contains(candidate)) return candidate;
    }
    return efforts.first;
  }

  /// 校验指定思考档位是否适用于当前模型（含 `auto`）。
  bool acceptsReasoningEffort(String effort) {
    if (effort == 'auto') return true;
    return effectiveReasoningEfforts.contains(effort);
  }
}

/// 用户自定义预设（按引擎分治：官方 NAI 采样预设 vs 第三方 Pi 风格预设）。
@immutable
class TextSamplingPreset {
  const TextSamplingPreset({
    required this.id,
    required this.name,
    this.description = '',
    required this.params,
    this.engine = TextStoryEngine.officialNai,
  });

  final String id;
  final String name;
  final String description;
  final TextGenerationParams params;
  final TextStoryEngine engine;

  bool get isThirdParty => engine == TextStoryEngine.thirdParty;

  TextSamplingPreset copyWith({
    String? id,
    String? name,
    String? description,
    TextGenerationParams? params,
    TextStoryEngine? engine,
  }) => TextSamplingPreset(
    id: id ?? this.id,
    name: name ?? this.name,
    description: description ?? this.description,
    params: params ?? this.params,
    engine: engine ?? this.engine,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'engine': engine.name,
    'params': params.toJson(),
  };

  factory TextSamplingPreset.fromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String?) ?? '';
    final paramsJson = json['params'] is Map<String, dynamic>
        ? json['params'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final rawEngine = json['engine'] as String?;
    final engine = rawEngine == TextStoryEngine.thirdParty.name
        ? TextStoryEngine.thirdParty
        : TextStoryEngine.officialNai;
    return TextSamplingPreset(
      id: id,
      name: (json['name'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      engine: engine,
      params: TextGenerationParams.fromJson(paramsJson).copyWith(presetId: id),
    );
  }
}

/// 剧本开局模板（支持标注适用驱动框架与可选的第三方动态面板蓝图意图）。
@immutable
class TextScenarioTemplate {
  const TextScenarioTemplate({
    required this.id,
    required this.mode,
    required this.title,
    this.subtitle = '',
    required this.description,
    required this.folder,
    required this.genre,
    required this.tags,
    required this.memory,
    required this.authorsNote,
    required this.opening,
    this.adventureNotes = const TextAdventureNotes(),
    this.initialSuggestions = const [],
    this.icon = '',
    this.supportedEngines = const [
      TextStoryEngine.officialNai,
      TextStoryEngine.thirdParty,
    ],
    this.boardBlueprint = '',
    this.initialActionDeck,
    this.alternateOpenings = const [],
    this.coverPath,
    this.characterName = '',
    this.creator = '',
    this.creatorNotes = '',
    this.sourceFormat = 'native',
    this.linkedLoreGroupId,
    this.stageEntities = const [],
    this.stageBackdrops = const [],
    this.hasLegacyStatusBar = false,
    this.isCustom = false,
  });

  final String id;
  final TextStoryMode mode;
  final String title;
  final String subtitle;
  final String description;
  final String folder;
  final String genre;
  final String tags;
  final String memory;
  final String authorsNote;
  final String opening;
  final TextAdventureNotes adventureNotes;
  final List<TextAdventureSuggestion> initialSuggestions;
  final String icon;

  /// The first supported engine is the default. Older templates retain their order.
  final List<TextStoryEngine> supportedEngines;
  TextStoryEngine get preferredEngine =>
      supportedEngines.firstOrNull ?? TextStoryEngine.officialNai;
  final String boardBlueprint;
  final TextActionDeck? initialActionDeck;
  final List<String> alternateOpenings;
  final String? coverPath;
  final String characterName;
  final String creator;
  final String creatorNotes;
  final String sourceFormat;
  final String? linkedLoreGroupId;
  final List<TextStageEntity> stageEntities;
  final List<TextStageBackdropAsset> stageBackdrops;
  final bool hasLegacyStatusBar;
  final bool isCustom;

  List<String> get allOpenings => List.unmodifiable([
    opening,
    ...alternateOpenings.where((s) => s.trim().isNotEmpty),
  ]);

  bool get supportsOfficialNai =>
      supportedEngines.contains(TextStoryEngine.officialNai);
  bool get supportsThirdParty =>
      supportedEngines.contains(TextStoryEngine.thirdParty);

  TextScenarioTemplate copyWith({
    String? id,
    TextStoryMode? mode,
    String? title,
    String? subtitle,
    String? description,
    String? folder,
    String? genre,
    String? tags,
    String? memory,
    String? authorsNote,
    String? opening,
    TextAdventureNotes? adventureNotes,
    List<TextAdventureSuggestion>? initialSuggestions,
    String? icon,
    List<TextStoryEngine>? supportedEngines,
    String? boardBlueprint,
    TextActionDeck? initialActionDeck,
    bool clearInitialActionDeck = false,
    List<String>? alternateOpenings,
    String? coverPath,
    bool clearCoverPath = false,
    String? characterName,
    String? creator,
    String? creatorNotes,
    String? sourceFormat,
    String? linkedLoreGroupId,
    bool clearLinkedLoreGroupId = false,
    List<TextStageEntity>? stageEntities,
    List<TextStageBackdropAsset>? stageBackdrops,
    bool? hasLegacyStatusBar,
    bool? isCustom,
  }) => TextScenarioTemplate(
    id: id ?? this.id,
    mode: mode ?? this.mode,
    title: title ?? this.title,
    subtitle: subtitle ?? this.subtitle,
    description: description ?? this.description,
    folder: folder ?? this.folder,
    genre: genre ?? this.genre,
    tags: tags ?? this.tags,
    memory: memory ?? this.memory,
    authorsNote: authorsNote ?? this.authorsNote,
    opening: opening ?? this.opening,
    adventureNotes: adventureNotes ?? this.adventureNotes,
    initialSuggestions: initialSuggestions ?? this.initialSuggestions,
    icon: icon ?? this.icon,
    supportedEngines: supportedEngines ?? this.supportedEngines,
    boardBlueprint: boardBlueprint ?? this.boardBlueprint,
    initialActionDeck: clearInitialActionDeck
        ? null
        : (initialActionDeck ?? this.initialActionDeck),
    alternateOpenings: alternateOpenings ?? this.alternateOpenings,
    coverPath: clearCoverPath ? null : (coverPath ?? this.coverPath),
    characterName: characterName ?? this.characterName,
    creator: creator ?? this.creator,
    creatorNotes: creatorNotes ?? this.creatorNotes,
    sourceFormat: sourceFormat ?? this.sourceFormat,
    linkedLoreGroupId: clearLinkedLoreGroupId
        ? null
        : (linkedLoreGroupId ?? this.linkedLoreGroupId),
    stageEntities: stageEntities ?? this.stageEntities,
    stageBackdrops: stageBackdrops ?? this.stageBackdrops,
    hasLegacyStatusBar: hasLegacyStatusBar ?? this.hasLegacyStatusBar,
    isCustom: isCustom ?? this.isCustom,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'mode': mode.name,
    'title': title,
    if (subtitle.isNotEmpty) 'subtitle': subtitle,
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
    if (icon.isNotEmpty) 'icon': icon,
    'supportedEngines': supportedEngines.map((e) => e.name).toList(),
    if (boardBlueprint.isNotEmpty) 'boardBlueprint': boardBlueprint,
    if (initialActionDeck != null && initialActionDeck!.isVisible)
      'initialActionDeck': initialActionDeck!.toJson(),
    if (alternateOpenings.isNotEmpty) 'alternateOpenings': alternateOpenings,
    if (coverPath != null && coverPath!.isNotEmpty) 'coverPath': coverPath,
    if (characterName.isNotEmpty) 'characterName': characterName,
    if (creator.isNotEmpty) 'creator': creator,
    if (creatorNotes.isNotEmpty) 'creatorNotes': creatorNotes,
    if (sourceFormat != 'native') 'sourceFormat': sourceFormat,
    if (linkedLoreGroupId != null && linkedLoreGroupId!.isNotEmpty)
      'linkedLoreGroupId': linkedLoreGroupId,
    if (stageEntities.isNotEmpty)
      'stageEntities': stageEntities.map((e) => e.toJson()).toList(),
    if (stageBackdrops.isNotEmpty)
      'stageBackdrops': stageBackdrops.map((b) => b.toJson()).toList(),
    if (hasLegacyStatusBar) 'hasLegacyStatusBar': true,
    'isCustom': isCustom,
  };

  factory TextScenarioTemplate.fromJson(Map<String, dynamic> json) {
    final parsedEngines = <TextStoryEngine>[];
    final rawEngines = json['supportedEngines'];
    if (rawEngines is List) {
      for (final item in rawEngines) {
        if (item == TextStoryEngine.officialNai.name &&
            !parsedEngines.contains(TextStoryEngine.officialNai)) {
          parsedEngines.add(TextStoryEngine.officialNai);
        } else if (item == TextStoryEngine.thirdParty.name &&
            !parsedEngines.contains(TextStoryEngine.thirdParty)) {
          parsedEngines.add(TextStoryEngine.thirdParty);
        }
      }
    }
    if (parsedEngines.isEmpty) {
      parsedEngines.addAll(const [
        TextStoryEngine.officialNai,
        TextStoryEngine.thirdParty,
      ]);
    }
    return TextScenarioTemplate(
      id: (json['id'] as String?) ?? '',
      mode: TextStoryMode.fromName(json['mode'] as String?),
      title: (json['title'] as String?) ?? '',
      subtitle: (json['subtitle'] as String?) ?? '',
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
      icon: json['icon'] is String ? json['icon'] as String : '',
      supportedEngines: List.unmodifiable(parsedEngines),
      boardBlueprint: (json['boardBlueprint'] as String?) ?? '',
      initialActionDeck: json['initialActionDeck'] is Map<String, dynamic>
          ? TextActionDeck.fromJson(
              json['initialActionDeck'] as Map<String, dynamic>,
            )
          : null,
      alternateOpenings: List.unmodifiable(
        ((json['alternateOpenings'] as List?) ?? const [])
            .map((e) => e.toString())
            .where((s) => s.trim().isNotEmpty),
      ),
      coverPath: json['coverPath'] as String?,
      characterName: (json['characterName'] as String?) ?? '',
      creator: (json['creator'] as String?) ?? '',
      creatorNotes: (json['creatorNotes'] as String?) ?? '',
      sourceFormat: (json['sourceFormat'] as String?) ?? 'native',
      linkedLoreGroupId: json['linkedLoreGroupId'] as String?,
      stageEntities: List.unmodifiable(
        ((json['stageEntities'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextStageEntity.tryFromJson)
            .whereType<TextStageEntity>(),
      ),
      stageBackdrops: List.unmodifiable(
        ((json['stageBackdrops'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextStageBackdropAsset.tryFromJson)
            .whereType<TextStageBackdropAsset>(),
      ),
      hasLegacyStatusBar: json['hasLegacyStatusBar'] == true,
      isCustom: json['isCustom'] != false,
    );
  }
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
    this.loreEvaluation = LorebookEvaluationResult.empty,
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
  final LorebookEvaluationResult loreEvaluation;

  int get totalTokens =>
      memoryTokens + lorebookTokens + storyTokens + authorsNoteTokens;

  /// 按照 NovelAI 官方 `Xialong v1 / GLM-4.6` 规则拼装上下文：
  /// 严格对齐官网，仅包含 ATTG（Title/Genre/Tags）、Memory、命中 Lorebook、故事正文与倒数第 3 段 Author's Note；
  /// 不向官方 NAI 注入非官方的 Player Persona、`{{user}}` 宏、冒险便签或导演拼接指令。
  static TextContextAssembly assemble({
    required TextStory story,
    required List<TextLorebookEntry> availableLorebooks,
    int contextBudget = 28672,
    String? steeringInstruction,
    TextPersona? persona,
  }) {
    final isOfficial = story.isOfficialEngine;
    final effectivePersona = isOfficial ? null : persona;
    final expander = isOfficial
        ? null
        : TextStudioMacroExpander.forStory(story, persona: effectivePersona);
    String expand(String raw) => expander == null ? raw : expander.expand(raw);

    final boardPool = story.isThirdPartyEngine
        ? story.boardCards
              .where((c) => c.pinToContext)
              .map((c) => c.toContextSnippet())
              .where((s) => s.isNotEmpty)
              .join('\n')
        : '';
    final extraScan = [
      expand(story.memory),
      if (!isOfficial) story.adventureNotes.toContextLine(),
      boardPool,
      if (!isOfficial &&
          steeringInstruction != null &&
          steeringInstruction.trim().isNotEmpty)
        steeringInstruction.trim(),
    ].join('\n');
    final maxLoreBudget = story.loreTokenBudget > 0
        ? story.loreTokenBudget
        : (contextBudget * 0.25).round();
    final loreEval = TextLorebookEvaluator.evaluate(
      story: story,
      availableLorebooks: availableLorebooks,
      extraScanText: extraScan,
      persona: effectivePersona,
      tokenBudgetOverride: maxLoreBudget,
    );
    final includedLore = loreEval.triggeredEntries;
    final loreTok = loreEval.totalTokens;

    // 2. 构建 ATTG + Memory 顶部块（官方 NAI 不附加非官方人设或冒险便签）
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
    if (!isOfficial &&
        story.mode == TextStoryMode.adventure &&
        !story.adventureNotes.isEmpty) {
      headerParts.add(story.adventureNotes.toContextLine());
    }
    if (effectivePersona != null) {
      final pBlock = effectivePersona.toContextBlock();
      if (pBlock.isNotEmpty) {
        headerParts.add('[Player Persona]\n$pBlock');
      }
    }
    final expandedMemory = expand(story.memory.trim());
    if (expandedMemory.isNotEmpty) {
      headerParts.add(expandedMemory);
    }
    final memoryBlock = headerParts.join('\n');
    final memoryTok = estimateTextTokens(memoryBlock);

    // 3. 构建命中的世界书块
    final loreBlock = includedLore
        .map((e) => '---\n${e.name}:\n${expand(e.narration.trim())}')
        .join('\n');

    // 4. 格式化故事段落，倒数第 3 段位置插入 Author's Note，并做总预算裁剪（留足估算安全边际）
    final authorsNote = expand(story.authorsNote.trim());
    final authorsNoteTok = estimateTextTokens(authorsNote);
    final safetyReserve = contextBudget >= 8192 ? 1024 : 256;
    final remainingStoryBudget =
        (contextBudget - memoryTok - loreTok - authorsNoteTok - safetyReserve)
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

    // 5. 组装 System 与 User 消息（官方 NAI 仅包含用户显式填写的 System）
    final systemSections = <String>[];
    final customPrefix = isOfficial
        ? ''
        : story.params.systemPromptPrefix.trim();
    if (customPrefix.isNotEmpty) {
      systemSections.add(customPrefix);
    }
    final customSystem = story.params.systemPrompt.trim();
    if (customSystem.isNotEmpty) {
      systemSections.add(customSystem);
    }
    final systemDirectivePreview = [
      if (customPrefix.isNotEmpty) customPrefix,
      if (customSystem.isNotEmpty) customSystem,
    ].join('\n\n');
    if (memoryBlock.isNotEmpty) systemSections.add(memoryBlock);
    if (loreBlock.isNotEmpty) systemSections.add(loreBlock);

    final userPromptBuffer = StringBuffer(storyBody);
    final steer = isOfficial ? '' : (steeringInstruction?.trim() ?? '');
    if (steer.isNotEmpty) {
      if (userPromptBuffer.isNotEmpty) {
        userPromptBuffer.writeln();
        userPromptBuffer.writeln();
      }
      userPromptBuffer.write('[ Direction for next continuation: $steer ]');
    }

    final systemText = systemSections.join('\n\n');
    final messages = <Map<String, String>>[
      if (systemText.isNotEmpty) {'role': 'system', 'content': systemText},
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
      loreEvaluation: loreEval,
    );
  }
}

/// 第三方 Pi 故事引擎专属轻量上下文统计（彻底独立于 NAI 官方滑窗 `TextContextAssembly`：
/// 不含 ATTG、旧 `adventureNotes`、倒数第 3 段插入、滑窗截断或强制 `\n>` 停词）。
@immutable
class ThirdPartyContextStats {
  const ThirdPartyContextStats({
    required this.contextWindow,
    required this.staticTokens,
    required this.boardTokens,
    required this.loreTokens,
    required this.notesTokens,
    required this.storyTokens,
    required this.triggeredLorebooks,
    required this.pinnedBoardSnippets,
    required this.staticPreview,
    this.personaTokens = 0,
    this.personaPreview = '',
    this.loreEvaluation = LorebookEvaluationResult.empty,
  });

  final int contextWindow;
  final int staticTokens;
  final int boardTokens;
  final int loreTokens;
  final int notesTokens;
  final int storyTokens;
  final int personaTokens;
  final String personaPreview;
  final List<TextLorebookEntry> triggeredLorebooks;
  final List<String> pinnedBoardSnippets;
  final String staticPreview;
  final LorebookEvaluationResult loreEvaluation;

  int get dynamicTokens =>
      personaTokens + boardTokens + loreTokens + notesTokens;
  int get estimatedTotalTokens => staticTokens + dynamicTokens + storyTokens;

  static ThirdPartyContextStats compute({
    required TextStory story,
    required List<TextLorebookEntry> availableLorebooks,
    required int contextWindow,
    TextPersona? persona,
    List<TextPersona> mountedCast = const [],
  }) {
    final expander = TextStudioMacroExpander.forStory(story, persona: persona);
    final composedSys = story.params.composeEffectiveSystemPrompt(
      expand: expander.expand,
    );
    final staticParts = <String>[
      if (story.params.systemPromptPrefix.trim().isNotEmpty)
        '[Prefix]\n${expander.expand(story.params.systemPromptPrefix.trim())}',
      if (composedSys.isNotEmpty) '[Story System]\n$composedSys',
      'Story Title: ${story.title}\nMode: ${story.mode.name}',
    ];
    final staticPreview = staticParts.join('\n\n');
    final staticTok = estimateTextTokens(staticPreview);

    final castLines = mountedCast
        .where((p) => p.id != persona?.id)
        .map((p) => expander.expand(p.toCastContextBlock()).trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    final personaSections = <String>[
      if (persona != null && persona.toContextBlock().trim().isNotEmpty)
        expander.expand(persona.toContextBlock()).trim(),
      if (castLines.isNotEmpty)
        '[Mounted Cast & Entities]\n${castLines.join('\n')}',
    ];
    final personaBlock = personaSections.join('\n\n');
    final personaTok = estimateTextTokens(personaBlock);

    final pinnedSnippets = story.boardCards
        .where((c) => c.pinToContext)
        .map((c) => c.toContextSnippet())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    final boardText = pinnedSnippets.join('\n\n');
    final boardTok = estimateTextTokens(boardText);

    final loreEval = TextLorebookEvaluator.evaluate(
      story: story,
      availableLorebooks: availableLorebooks,
      extraScanText: boardText,
      persona: persona,
    );
    final triggered = loreEval.triggeredEntries;
    final loreTok = loreEval.totalTokens;

    final notesText = [
      if (story.memory.trim().isNotEmpty) expander.expand(story.memory.trim()),
      if (story.authorsNote.trim().isNotEmpty)
        expander.expand(story.authorsNote.trim()),
    ].join('\n\n');
    final notesTok = estimateTextTokens(notesText);

    final storyText = story.blocks
        .map((b) => b.activeText)
        .where((t) => t.trim().isNotEmpty)
        .join('\n\n');
    final storyTok = estimateTextTokens(storyText);

    return ThirdPartyContextStats(
      contextWindow: contextWindow,
      staticTokens: staticTok,
      personaTokens: personaTok,
      personaPreview: personaBlock,
      boardTokens: boardTok,
      loreTokens: loreTok,
      notesTokens: notesTok,
      storyTokens: storyTok,
      triggeredLorebooks: List.unmodifiable(triggered),
      pinnedBoardSnippets: List.unmodifiable(pinnedSnippets),
      staticPreview: staticPreview,
      loreEvaluation: loreEval,
    );
  }
}

/// 格式化玩家行动或对话文本：
/// - 第三方引擎：原样保留玩家自然输入（不再强拼「你」「你说道：」避免破坏第一人称输入）；
/// - NovelAI 官方补全引擎：对齐官网 Text Adventure 规则（`Do` → `你… / You …`；`Say` 按末尾 `?`/`!` 区分 `问道/ask`、`喊道/yell` 与 `说道/say`）。
String formatAdventurePlayerInput(
  TextComposerMode mode,
  String rawInput, {
  bool isThirdParty = false,
}) {
  final trimmed = rawInput.trim();
  if (trimmed.isEmpty) return '';
  if (isThirdParty) return trimmed;
  if (mode == TextComposerMode.sayAction) {
    final stripped = trimmed.replaceAll(RegExp(r'^[“"「]|[”"」]$'), '');
    final hasCjk = RegExp(r'[\u4E00-\u9FFF]').hasMatch(stripped);
    final isQuestion = stripped.endsWith('?') || stripped.endsWith('？');
    final isExclaim = stripped.endsWith('!') || stripped.endsWith('！');
    if (hasCjk) {
      final verb = isQuestion ? '你问道' : (isExclaim ? '你喊道' : '你说道');
      return '$verb：“$stripped”';
    }
    final verb = isQuestion ? 'You ask' : (isExclaim ? 'You yell' : 'You say');
    return '$verb, "$stripped"';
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

/// 同一份可移植副本用于分享和导入，原地保存继续保留本机会话和文件路径。
extension PortableTextStory on TextStory {
  TextStory portableCopy() => copyWith(
    rpGuidance: '',
    rp: const RpRun(),
    timeline: const TextWorldline(),
    clearPiSessionFile: true,
    clearBoardAgentSessionFile: true,
    piSentContextDigests: const {},
    clearFolderId: true,
    attachedLoreGroupIds: const [],
    attachedGroupExclusions: const {},
    blocks: [
      for (final block in blocks)
        block.copyWith(
          branchPiEntryIds: const [],
          clearPiUserEntryId: true,
          clearAttachment: true,
          illustration: block.illustration?.copyWith(clearImagePath: true),
        ),
    ],
    boardCards: [
      for (final card in boardCards) card.copyWith(clearForgeSessionFile: true),
    ],
    compactions: [
      for (final cp in compactions)
        cp.copyWith(clearPiEntryId: true, clearPiParentEntryId: true),
    ],
  );
}

/// 兼容 NovelAI .story / .scenario 与 W.O.F 原生格式。
TextStory? parseImportedStoryJson(String rawJson, {required String newId}) {
  final decoded = jsonDecode(rawJson);
  return decoded is Map<String, dynamic>
      ? parseImportedStory(decoded, newId: newId)
      : null;
}

TextStory? parseImportedStory(
  Map<String, dynamic> decoded, {
  required String newId,
}) {
  if (decoded['blocks'] case final List rows) {
    if (rows.any((row) => row is! Map<String, dynamic>) ||
        (rows.isEmpty && decoded['title'] is! String)) {
      return null;
    }
    return TextStory.fromJson(
      decoded,
    ).portableCopy().copyWith(id: newId, updatedAt: DateTime.now());
  }
  // Other JSON (including a lorebook) must not create a blank adventure.
  final nested = decoded['story'];
  final story = nested is Map<String, dynamic> ? nested : null;
  final promptText = decoded['prompt'] ?? story?['text'];
  if (promptText is! String) return null;
  final title =
      (decoded['title'] as String?) ??
      (story?['title'] as String?) ??
      'Imported Story';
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
      (decoded['scenarioVersion'] != null && promptText.contains('\n>')) ||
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
    rawEntries =
        (decoded['entries'] as List?) ?? (decoded['lorebook'] as List?);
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
