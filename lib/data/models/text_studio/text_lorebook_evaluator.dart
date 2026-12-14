import 'package:flutter/foundation.dart';

import 'text_studio_models.dart';

/// 自由自定义世界书词条分类辅助工具（无写死模板，故事与共享世界观组可自由增删改分类）。
abstract final class LorebookCategories {
  /// 空串表示「未分类」。
  static const String uncategorized = '';

  /// 新建故事或共享世界观组时的默认预置分类（本质为普通字符串标签，可任意改名、排序或删除）。
  static const List<String> defaultCategories = ['角色', '地点', '道具', '势力', '规则'];

  /// 兼容历史 6 项固定枚举值，其他自定义分类原样保留（去首尾空白）。
  static String normalize(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return uncategorized;
    return switch (trimmed.toLowerCase()) {
      'general' || '未分类' => uncategorized,
      'character' => '角色',
      'location' => '地点',
      'item' => '道具',
      'faction' => '势力',
      'rule' => '规则',
      _ => trimmed,
    };
  }

  /// 规范化分类列表：逐项归一化、剔除空串并按原序去重。
  static List<String> normalizeList(Iterable<String> raw) {
    final seen = <String>{};
    final out = <String>[];
    for (final item in raw) {
      final norm = normalize(item);
      if (norm.isEmpty || !seen.add(norm)) continue;
      out.add(norm);
    }
    return List.unmodifiable(out);
  }

  /// 是否属于默认不在正文画绿线的规则类词条（仅在词条未显式设置 `highlightInProse` 时生效）。
  static bool isRuleLike(String category) {
    final lower = category.trim().toLowerCase();
    return lower == '规则' || lower == 'rule' || lower == 'rules';
  }

  /// 默认分类对应的初始线稿图标（均来自共用图标库 `UiBlockIcon`）。
  static const Map<String, String> defaultCategoryIcons = {
    '角色': 'person',
    '地点': 'landscape',
    '道具': 'key',
    '势力': 'shield',
    '规则': 'book',
  };

  /// 兜底词条默认图标键名。
  static const String fallbackIcon = 'book';

  /// 规范化分类图标映射表（剔除空键/空值）。
  static Map<String, String> normalizeIconMap(Map<String, String> raw) {
    if (raw.isEmpty) return const {};
    final out = <String, String>{};
    for (final entry in raw.entries) {
      final cat = normalize(entry.key);
      final icon = entry.value.trim();
      if (cat.isEmpty || icon.isEmpty) continue;
      out[cat] = icon;
    }
    return Map.unmodifiable(out);
  }

  /// 解析某分类的展示图标（优先使用用户/AI 自定义分类图标，否则命中常见默认映射，最后兜底 `tag`）。
  static String resolveCategoryIcon(
    String category, {
    Map<String, String> customIcons = const {},
  }) {
    final norm = normalize(category);
    if (norm.isEmpty) return 'tag';
    final custom = customIcons[norm]?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    final direct = defaultCategoryIcons[norm];
    if (direct != null) return direct;
    final lower = norm.toLowerCase();
    if (lower.contains('异常') ||
        lower.contains('anomaly') ||
        lower.contains('scp')) {
      return 'anomaly';
    }
    if (lower.contains('角色') ||
        lower.contains('人物') ||
        lower.contains('char')) {
      return 'person';
    }
    if (lower.contains('地点') ||
        lower.contains('场景') ||
        lower.contains('世界') ||
        lower.contains('loc')) {
      return 'landscape';
    }
    if (lower.contains('道具') || lower.contains('物品') || lower.contains('装备')) {
      return 'key';
    }
    if (lower.contains('势力') || lower.contains('组织') || lower.contains('阵营')) {
      return 'shield';
    }
    if (lower.contains('规则') || lower.contains('法则') || lower.contains('系统')) {
      return 'book';
    }
    return 'tag';
  }

  /// 三层回退解析世界书词条展示图标：词条专属图标 > 分类图标 > 兜底默认图标。
  static String resolveEntryIcon(
    TextLorebookEntry entry, {
    Map<String, String> categoryIcons = const {},
  }) {
    final own = entry.iconName?.trim();
    if (own != null && own.isNotEmpty) return own;
    final cat = normalize(entry.category);
    if (cat.isNotEmpty) {
      return resolveCategoryIcon(cat, customIcons: categoryIcons);
    }
    return fallbackIcon;
  }

  /// 合并某作用域下已定义的分类清单与词条实际用到的分类，保证导入或 AI 自建的新分类总能可见。
  static List<String> effectiveCategories({
    required Iterable<String> defined,
    required Iterable<TextLorebookEntry> entries,
  }) {
    final seen = <String>{};
    final out = <String>[];
    for (final c in defined) {
      final norm = normalize(c);
      if (norm.isEmpty || !seen.add(norm)) continue;
      out.add(norm);
    }
    for (final e in entries) {
      final norm = normalize(e.category);
      if (norm.isEmpty || !seen.add(norm)) continue;
      out.add(norm);
    }
    return List.unmodifiable(out);
  }
}

/// 世界书词条触发模式。
enum LorebookTriggerMode {
  /// 绿灯：关键词命中激活（旧数据默认）。
  keyword,

  /// 蓝灯：常驻激活（跳过关键词扫描）。
  constant,

  /// 灰灯：仅人工或 Agent 显式调取，不自动触发。
  manual;

  static LorebookTriggerMode fromName(String? raw) {
    for (final v in LorebookTriggerMode.values) {
      if (v.name == raw) return v;
    }
    return LorebookTriggerMode.keyword;
  }
}

/// 主关键词与次级关键词的组合逻辑（对齐 SillyTavern `selectiveLogic` 0/1/2/3）。
enum LorebookSelectiveLogic {
  /// 0：主词命中 且 任意次级词命中。
  andAny,

  /// 1：主词命中 且 并非全部次级词命中。
  notAll,

  /// 2：主词命中 且 任意次级词都未命中。
  notAny,

  /// 3：主词命中 且 全部次级词都命中。
  andAll;

  static LorebookSelectiveLogic fromName(String? raw) {
    for (final v in LorebookSelectiveLogic.values) {
      if (v.name == raw) return v;
    }
    return LorebookSelectiveLogic.andAny;
  }

  static LorebookSelectiveLogic fromSillyTavernCode(int? code) =>
      switch (code) {
        1 => LorebookSelectiveLogic.notAll,
        2 => LorebookSelectiveLogic.notAny,
        3 => LorebookSelectiveLogic.andAll,
        _ => LorebookSelectiveLogic.andAny,
      };

  int get sillyTavernCode => switch (this) {
    LorebookSelectiveLogic.andAny => 0,
    LorebookSelectiveLogic.notAll => 1,
    LorebookSelectiveLogic.notAny => 2,
    LorebookSelectiveLogic.andAll => 3,
  };
}

/// 世界书激活原因（供右侧栏调试徽标与上下文检视弹窗展示）。
enum LorebookHitReason { constant, keyword, recursion, sticky }

/// 世界书跳过原因。
enum LorebookSkipReason { manual, delayed, cooldown, budget }

/// 角色与实体库条目类型：角色（可绑定为主角或参演 NPC） / 实体道具（宠物、无线电、异象、巨物等常驻演出素材）。
enum TextPersonaKind {
  character,
  entity;

  String get labelZh => switch (this) {
    TextPersonaKind.character => '角色',
    TextPersonaKind.entity => '实体 / 道具',
  };

  static TextPersonaKind fromName(String? raw) {
    final s = (raw ?? '').trim().toLowerCase();
    return switch (s) {
      'entity' ||
      'prop' ||
      'object' ||
      'item' ||
      'giant' => TextPersonaKind.entity,
      _ => TextPersonaKind.character,
    };
  }
}

/// 头像图片来源：首字兜底 / 自定义上传 PNG / 同步默认立绘胸像裁切。
enum TextPersonaAvatarSource {
  none,
  custom,
  sprite;

  static TextPersonaAvatarSource fromName(
    String? raw, {
    required bool hasAvatarPath,
  }) {
    final s = (raw ?? '').trim().toLowerCase();
    return switch (s) {
      'custom' => TextPersonaAvatarSource.custom,
      'sprite' => TextPersonaAvatarSource.sprite,
      'none' => TextPersonaAvatarSource.none,
      _ =>
        hasAvatarPath
            ? TextPersonaAvatarSource.custom
            : TextPersonaAvatarSource.none,
    };
  }
}

/// 跨故事复用的全局角色与实体档案（兼容历史 `personas.json` 与 `{{user}}` 绑定，
/// 同时内嵌自定义 PNG 头像、视觉舞台立绘差分/分层与 GM 标注，零拷贝挂载至任意故事）。
@immutable
class TextPersona {
  const TextPersona({
    required this.id,
    required this.name,
    this.kind = TextPersonaKind.character,
    this.summary = '',
    this.description = '',
    this.povHint = '',
    this.avatarPath,
    this.avatarSource = TextPersonaAvatarSource.none,
    this.avatarZoom = 1.0,
    this.avatarOffsetX = 0.0,
    this.avatarOffsetY = 0.0,
    this.speechStyle = '',
    this.sayTone = '',
    this.subHint = '',
    this.visualPrompt = '',
    this.voiceId = '',
    this.stageEntity,
    this.isDefault = false,
    required this.createdAt,
    required this.updatedAt,
  });

  static const String assetPrefix = 'persona:';

  /// 构造跨故事零拷贝引用的虚拟资产路径：`persona:<personaId>/<fileName>`。
  static String makeAssetRef(String personaId, String fileName) {
    final cleanFile = fileName.trim();
    if (cleanFile.isEmpty) return '';
    if (cleanFile.startsWith(assetPrefix)) return cleanFile;
    return '$assetPrefix$personaId/$cleanFile';
  }

  /// 解析 `persona:<personaId>/<fileName>` 引用；拒绝任意路径穿越字符。
  static ({String personaId, String fileName})? parseAssetRef(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith(assetPrefix)) return null;
    final body = trimmed.substring(assetPrefix.length);
    final slash = body.indexOf('/');
    if (slash <= 0 || slash >= body.length - 1) return null;
    final pid = body.substring(0, slash).trim();
    final fname = body.substring(slash + 1).trim();
    if (pid.isEmpty ||
        fname.isEmpty ||
        pid.contains('..') ||
        pid.contains('/') ||
        pid.contains('\\') ||
        fname.contains('..') ||
        fname.contains('/') ||
        fname.contains('\\')) {
      return null;
    }
    return (personaId: pid, fileName: fname);
  }

  final String id;
  final String name;
  final TextPersonaKind kind;
  final String summary;
  final String description;
  final String povHint;
  final String? avatarPath;
  final TextPersonaAvatarSource avatarSource;

  /// 自定义 PNG 头像缩放倍率（1.0 ~ 3.2，配合弹出式取景框拖拽调整）。
  final double avatarZoom;

  /// 自定义 PNG 头像水平取景偏移（-1.0 ~ 1.0）。
  final double avatarOffsetX;

  /// 自定义 PNG 头像垂直取景偏移（-1.0 ~ 1.0）。
  final double avatarOffsetY;

  final String speechStyle;

  /// 可选：默认 `<say>` 对话色调提示（如 `#38BDF8`；留空则由模型自由决定）。
  final String sayTone;

  /// 可选：默认 `<say>` 副标题 / 身份铭牌提示。
  final String subHint;

  /// 可选：生图外貌词 / OC 块联动说明（模块 03 故事画师代理预留）。
  final String visualPrompt;

  /// 可选：未来 TTS 音色槽位预留。
  final String voiceId;

  /// 可选：内嵌 6+1 视觉舞台差分实体（单图或头身分离分层 + GM 标注）。
  final TextStageEntity? stageEntity;
  final bool isDefault;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isEntity => kind == TextPersonaKind.entity;
  bool get hasStageAssets => stageEntity != null && stageEntity!.hasAnyAssets;

  /// 实际用于 `<cue id="..."/>` / `<expr id="..."/>` 的舞台 ID。
  String get effectiveStageId {
    final custom = stageEntity?.id.trim() ?? '';
    if (custom.isNotEmpty) return custom;
    final ascii = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return ascii.isNotEmpty ? ascii : id;
  }

  TextPersonaAvatarSource get resolvedAvatarSource {
    if (avatarSource == TextPersonaAvatarSource.sprite) {
      return hasStageAssets
          ? TextPersonaAvatarSource.sprite
          : TextPersonaAvatarSource.none;
    }
    if (avatarSource == TextPersonaAvatarSource.custom &&
        avatarPath != null &&
        avatarPath!.trim().isNotEmpty) {
      return TextPersonaAvatarSource.custom;
    }
    if (avatarSource == TextPersonaAvatarSource.none &&
        avatarPath != null &&
        avatarPath!.trim().isNotEmpty) {
      return TextPersonaAvatarSource.custom;
    }
    return TextPersonaAvatarSource.none;
  }

  /// 解析当前应渲染的头像图层（兼容自定义 PNG、默认立绘胸像同步含头身叠层、以及历史绝对路径）。
  ({
    String? bodyRef,
    String? headRef,
    bool isSpriteCrop,
    bool isPropFit,
    double focusY,
    double focusZoom,
  })
  resolveAvatarRender() {
    final st = stageEntity;
    final focusY = st?.focusY ?? 0.20;
    final focusZoom = st?.focusZoom ?? 1.65;
    final src = resolvedAvatarSource;
    if (src == TextPersonaAvatarSource.custom) {
      final raw = avatarPath?.trim() ?? '';
      if (raw.isEmpty) {
        return (
          bodyRef: null,
          headRef: null,
          isSpriteCrop: false,
          isPropFit: false,
          focusY: focusY,
          focusZoom: focusZoom,
        );
      }
      final isLegacyAbs =
          raw.startsWith(assetPrefix) ||
          raw.contains('/') ||
          raw.contains('\\') ||
          raw.contains(':');
      return (
        bodyRef: isLegacyAbs ? raw : makeAssetRef(id, raw),
        headRef: null,
        isSpriteCrop: false,
        isPropFit: isEntity,
        focusY: focusY,
        focusZoom: focusZoom,
      );
    }
    if (src == TextPersonaAvatarSource.sprite && st != null) {
      final files = st.resolveRenderFiles();
      final body = files.bodyFile;
      final head = files.headFile;
      if (body != null && body.isNotEmpty) {
        return (
          bodyRef: makeAssetRef(id, body),
          headRef: (head != null && head.isNotEmpty)
              ? makeAssetRef(id, head)
              : null,
          isSpriteCrop: !isEntity && st.kind == TextStageEntityKind.person,
          isPropFit: isEntity || st.kind != TextStageEntityKind.person,
          focusY: focusY,
          focusZoom: focusZoom,
        );
      }
    }
    return (
      bodyRef: null,
      headRef: null,
      isSpriteCrop: false,
      isPropFit: false,
      focusY: focusY,
      focusZoom: focusZoom,
    );
  }

  /// 将内嵌的立绘配置投影为可直接进入故事舞台的 `TextStageEntity`（文件名统一带 `persona:<id>/` 前缀，零拷贝共享）。
  TextStageEntity? toEffectiveStageEntity() {
    final st = stageEntity;
    if (st == null || !st.hasAnyAssets) return null;
    final cleanId = effectiveStageId;
    final cleanName = name.trim().isNotEmpty ? name.trim() : st.name;
    return st.copyWith(
      id: cleanId,
      name: cleanName,
      poses: List.unmodifiable([
        for (final p in st.poses)
          p.copyWith(
            bodyFileName: makeAssetRef(id, p.bodyFileName),
            headOverrides: Map.unmodifiable({
              for (final e in p.headOverrides.entries)
                e.key: makeAssetRef(id, e.value),
            }),
          ),
      ]),
      variants: List.unmodifiable([
        for (final v in st.variants)
          v.copyWith(fileName: makeAssetRef(id, v.fileName)),
      ]),
    );
  }

  /// 收集该角色/实体在 `personas/<safeId>/` 目录下引用的所有相对文件名（不含历史绝对路径）。
  Set<String> get referencedAssetFileNames {
    final out = <String>{};
    final av = avatarPath?.trim() ?? '';
    if (av.isNotEmpty &&
        !av.contains('/') &&
        !av.contains('\\') &&
        !av.contains(':')) {
      out.add(av);
    }
    final st = stageEntity;
    if (st != null) {
      for (final f in st.referencedFileNames) {
        final parsed = parseAssetRef(f);
        if (parsed != null) {
          out.add(parsed.fileName);
        } else if (!f.contains('/') && !f.contains('\\') && !f.contains(':')) {
          out.add(f);
        }
      }
    }
    return out;
  }

  int get estimatedTokens =>
      estimateTextTokens(description) + estimateTextTokens(speechStyle);

  /// 绑定为故事主角（`{{user}}`）时的上下文块（保留 `povHint`）。
  String toContextBlock() {
    final lines = <String>[];
    final cleanName = name.trim();
    final cleanPov = povHint.trim();
    if (cleanName.isNotEmpty) {
      lines.add(
        cleanPov.isNotEmpty
            ? 'Name: $cleanName ($cleanPov)'
            : 'Name: $cleanName',
      );
    } else if (cleanPov.isNotEmpty) {
      lines.add('POV: $cleanPov');
    }
    final cleanDesc = description.trim();
    if (cleanDesc.isNotEmpty) {
      lines.add(cleanDesc);
    }
    if (speechStyle.isNotEmpty) lines.add('Speech style: $speechStyle');
    final styleHints = <String>[
      if (sayTone.trim().isNotEmpty) 'say_tone=${sayTone.trim()}',
      if (subHint.trim().isNotEmpty) 'say_sub=${subHint.trim()}',
    ];
    if (styleHints.isNotEmpty) {
      lines.add('Stage Style Hint: ${styleHints.join(', ')}');
    }
    return lines.join('\n');
  }

  /// 挂载为故事参演角色 / 常驻实体时的上下文摘要（不注入主角 `povHint`）。
  String toCastContextBlock() {
    final cleanName = name.trim().isNotEmpty ? name.trim() : id;
    final meta = <String>[
      kind == TextPersonaKind.entity ? 'entity' : 'character',
      if (hasStageAssets) 'stage_id=$effectiveStageId',
      if (sayTone.trim().isNotEmpty) 'say_tone=${sayTone.trim()}',
      if (subHint.trim().isNotEmpty) 'say_sub=${subHint.trim()}',
    ];
    final body = [
      description.trim().isNotEmpty ? description.trim() : summary.trim(),
      if (speechStyle.isNotEmpty) 'Speech style: $speechStyle',
    ].where((row) => row.isNotEmpty).join(' ');
    if (body.isEmpty) {
      return '- $cleanName (${meta.join(', ')})';
    }
    return '- $cleanName (${meta.join(', ')}): $body';
  }

  TextPersona copyWith({
    String? id,
    String? name,
    TextPersonaKind? kind,
    String? summary,
    String? description,
    String? povHint,
    String? avatarPath,
    bool clearAvatarPath = false,
    TextPersonaAvatarSource? avatarSource,
    double? avatarZoom,
    double? avatarOffsetX,
    double? avatarOffsetY,
    bool resetAvatarCrop = false,
    String? speechStyle,
    String? sayTone,
    String? subHint,
    String? visualPrompt,
    String? voiceId,
    TextStageEntity? stageEntity,
    bool clearStageEntity = false,
    bool? isDefault,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => TextPersona(
    id: id ?? this.id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    summary: summary ?? this.summary,
    description: description ?? this.description,
    povHint: povHint ?? this.povHint,
    avatarPath: clearAvatarPath ? null : (avatarPath ?? this.avatarPath),
    avatarSource: avatarSource ?? this.avatarSource,
    avatarZoom: resetAvatarCrop
        ? 1.0
        : (avatarZoom ?? this.avatarZoom).clamp(1.0, 3.2).toDouble(),
    avatarOffsetX: resetAvatarCrop
        ? 0.0
        : (avatarOffsetX ?? this.avatarOffsetX).clamp(-1.0, 1.0).toDouble(),
    avatarOffsetY: resetAvatarCrop
        ? 0.0
        : (avatarOffsetY ?? this.avatarOffsetY).clamp(-1.0, 1.0).toDouble(),
    speechStyle: speechStyle ?? this.speechStyle,
    sayTone: sayTone ?? this.sayTone,
    subHint: subHint ?? this.subHint,
    visualPrompt: visualPrompt ?? this.visualPrompt,
    voiceId: voiceId ?? this.voiceId,
    stageEntity: clearStageEntity ? null : (stageEntity ?? this.stageEntity),
    isDefault: isDefault ?? this.isDefault,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (kind != TextPersonaKind.character) 'kind': kind.name,
    if (summary.isNotEmpty) 'summary': summary,
    if (description.isNotEmpty) 'description': description,
    if (povHint.isNotEmpty) 'povHint': povHint,
    if (avatarPath != null && avatarPath!.isNotEmpty) 'avatarPath': avatarPath,
    if (avatarSource != TextPersonaAvatarSource.none)
      'avatarSource': avatarSource.name,
    if ((avatarZoom - 1.0).abs() >= 0.005)
      'avatarZoom': double.parse(avatarZoom.toStringAsFixed(3)),
    if (avatarOffsetX.abs() >= 0.005)
      'avatarOffsetX': double.parse(avatarOffsetX.toStringAsFixed(3)),
    if (avatarOffsetY.abs() >= 0.005)
      'avatarOffsetY': double.parse(avatarOffsetY.toStringAsFixed(3)),
    if (speechStyle.isNotEmpty) 'speechStyle': speechStyle,
    if (sayTone.isNotEmpty) 'sayTone': sayTone,
    if (subHint.isNotEmpty) 'subHint': subHint,
    if (visualPrompt.isNotEmpty) 'visualPrompt': visualPrompt,
    if (voiceId.isNotEmpty) 'voiceId': voiceId,
    if (stageEntity != null) 'stageEntity': stageEntity!.toJson(),
    if (isDefault) 'isDefault': true,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory TextPersona.fromJson(Map<String, dynamic> json) {
    final avatarPath = (json['avatarPath'] as String?)?.trim();
    final hasAvatar = avatarPath != null && avatarPath.isNotEmpty;
    final rawStage = json['stageEntity'];
    return TextPersona(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      kind: TextPersonaKind.fromName(json['kind'] as String?),
      summary: (json['summary'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      povHint: (json['povHint'] as String?) ?? '',
      avatarPath: hasAvatar ? avatarPath : null,
      avatarSource: TextPersonaAvatarSource.fromName(
        json['avatarSource'] as String?,
        hasAvatarPath: hasAvatar,
      ),
      avatarZoom: ((json['avatarZoom'] as num?)?.toDouble() ?? 1.0)
          .clamp(1.0, 3.2)
          .toDouble(),
      avatarOffsetX: ((json['avatarOffsetX'] as num?)?.toDouble() ?? 0.0)
          .clamp(-1.0, 1.0)
          .toDouble(),
      avatarOffsetY: ((json['avatarOffsetY'] as num?)?.toDouble() ?? 0.0)
          .clamp(-1.0, 1.0)
          .toDouble(),
      speechStyle: (json['speechStyle'] as String?)?.trim() ?? '',
      sayTone: (json['sayTone'] as String?)?.trim() ?? '',
      subHint: (json['subHint'] as String?)?.trim() ?? '',
      visualPrompt: (json['visualPrompt'] as String?)?.trim() ?? '',
      voiceId: (json['voiceId'] as String?)?.trim() ?? '',
      stageEntity: rawStage is Map<String, dynamic>
          ? TextStageEntity.tryFromJson(rawStage)
          : null,
      isDefault: json['isDefault'] == true,
      createdAt:
          DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse((json['updatedAt'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}

/// 第三方 Pi 引擎静态顶层 System 提示词模块（有序可勾选，严禁插历史中间破坏前缀缓存）。
@immutable
class TextPromptModule {
  const TextPromptModule({
    required this.id,
    required this.name,
    required this.content,
    this.enabled = true,
    this.category = 'style',
  });

  final String id;
  final String name;
  final String content;
  final bool enabled;
  final String category;

  TextPromptModule copyWith({
    String? id,
    String? name,
    String? content,
    bool? enabled,
    String? category,
  }) => TextPromptModule(
    id: id ?? this.id,
    name: name ?? this.name,
    content: content ?? this.content,
    enabled: enabled ?? this.enabled,
    category: category ?? this.category,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'content': content,
    'enabled': enabled,
    if (category != 'style') 'category': category,
  };

  factory TextPromptModule.fromJson(Map<String, dynamic> json) =>
      TextPromptModule(
        id: (json['id'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        content: (json['content'] as String?) ?? '',
        enabled: json['enabled'] != false,
        category: (json['category'] as String?) ?? 'style',
      );
}

/// 轻量正则清洗作用阶段。
enum TextRegexStage {
  /// 仅渲染层隐藏/替换，绝不修改已落盘原文。
  displayOnly,

  /// AI 生成落盘前剥离杂音标签。
  onCommit;

  static TextRegexStage fromName(String? raw) =>
      raw == TextRegexStage.onCommit.name
      ? TextRegexStage.onCommit
      : TextRegexStage.displayOnly;
}

/// 轻量文本正则清洗规则（禁止 DOM 魔改，仅做纯文本清洗）。
@immutable
class TextRegexRule {
  const TextRegexRule({
    required this.id,
    required this.name,
    required this.pattern,
    this.replacement = '',
    this.caseInsensitive = true,
    this.multiLine = true,
    this.dotAll = true,
    this.stage = TextRegexStage.displayOnly,
    this.enabled = true,
    this.storyId,
  });

  final String id;
  final String name;
  final String pattern;
  final String replacement;
  final bool caseInsensitive;
  final bool multiLine;
  final bool dotAll;
  final TextRegexStage stage;
  final bool enabled;
  final String? storyId;

  bool appliesToStory(String? currentStoryId) =>
      storyId == null || storyId!.isEmpty || storyId == currentStoryId;

  TextRegexRule copyWith({
    String? id,
    String? name,
    String? pattern,
    String? replacement,
    bool? caseInsensitive,
    bool? multiLine,
    bool? dotAll,
    TextRegexStage? stage,
    bool? enabled,
    String? storyId,
    bool clearStoryId = false,
  }) => TextRegexRule(
    id: id ?? this.id,
    name: name ?? this.name,
    pattern: pattern ?? this.pattern,
    replacement: replacement ?? this.replacement,
    caseInsensitive: caseInsensitive ?? this.caseInsensitive,
    multiLine: multiLine ?? this.multiLine,
    dotAll: dotAll ?? this.dotAll,
    stage: stage ?? this.stage,
    enabled: enabled ?? this.enabled,
    storyId: clearStoryId ? null : (storyId ?? this.storyId),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'pattern': pattern,
    if (replacement.isNotEmpty) 'replacement': replacement,
    if (!caseInsensitive) 'caseInsensitive': false,
    if (!multiLine) 'multiLine': false,
    if (!dotAll) 'dotAll': false,
    'stage': stage.name,
    'enabled': enabled,
    if (storyId != null && storyId!.isNotEmpty) 'storyId': storyId,
  };

  factory TextRegexRule.fromJson(Map<String, dynamic> json) => TextRegexRule(
    id: (json['id'] as String?) ?? '',
    name: (json['name'] as String?) ?? '',
    pattern: (json['pattern'] as String?) ?? '',
    replacement: (json['replacement'] as String?) ?? '',
    caseInsensitive: json['caseInsensitive'] != false,
    multiLine: json['multiLine'] != false,
    dotAll: json['dotAll'] != false,
    stage: TextRegexStage.fromName(json['stage'] as String?),
    enabled: json['enabled'] != false,
    storyId: json['storyId'] as String?,
  );
}

/// 快捷导演宏（幕后/输入区一键指令胶囊）。
@immutable
class TextDirectorMacro {
  const TextDirectorMacro({
    required this.id,
    required this.label,
    required this.instruction,
    this.autoSubmit = false,
  });

  final String id;
  final String label;
  final String instruction;
  final bool autoSubmit;

  TextDirectorMacro copyWith({
    String? id,
    String? label,
    String? instruction,
    bool? autoSubmit,
  }) => TextDirectorMacro(
    id: id ?? this.id,
    label: label ?? this.label,
    instruction: instruction ?? this.instruction,
    autoSubmit: autoSubmit ?? this.autoSubmit,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'instruction': instruction,
    if (autoSubmit) 'autoSubmit': true,
  };

  factory TextDirectorMacro.fromJson(Map<String, dynamic> json) =>
      TextDirectorMacro(
        id: (json['id'] as String?) ?? '',
        label: (json['label'] as String?) ?? '',
        instruction: (json['instruction'] as String?) ?? '',
        autoSubmit: json['autoSubmit'] == true,
      );

  static const List<TextDirectorMacro> defaults = [
    TextDirectorMacro(
      id: 'macro_sensory',
      label: '细写环境与感官',
      instruction: '下一段放慢节奏，重点补写光线、风声与空气温度等环境细节，暂不急着推进主线。',
    ),
    TextDirectorMacro(
      id: 'macro_pace',
      label: '加快剧情推进',
      instruction: '适度收束当前闲聊，自然引出下一个场景转折或新线索。',
    ),
    TextDirectorMacro(
      id: 'macro_twist',
      label: '引入轻度突发事件',
      instruction: '在不破坏故事基调的前提下，安排一个合乎逻辑的小突发插曲。',
    ),
    TextDirectorMacro(
      id: 'macro_board_sync',
      label: '同步更新面板状态',
      instruction: '先按当前剧情调用 board_agent 同步更新地点、状态进度条和随身物品，并简短汇报变更。',
      autoSubmit: true,
    ),
  ];
}

/// 轻量 `{{user}}` / `{{char}}` 宏展开器。
class TextStudioMacroExpander {
  const TextStudioMacroExpander({this.userName = '', this.charName = ''});

  final String userName;
  final String charName;

  static final _userRe = RegExp(r'\{\{\s*user\s*\}\}', caseSensitive: false);
  static final _charRe = RegExp(r'\{\{\s*char\s*\}\}', caseSensitive: false);

  factory TextStudioMacroExpander.forStory(
    TextStory story, {
    TextPersona? persona,
    String defaultUserFallback = '你',
  }) {
    final resolvedUser = (persona?.name.trim().isNotEmpty == true)
        ? persona!.name.trim()
        : defaultUserFallback;
    final resolvedChar = story.characterName.trim().isNotEmpty
        ? story.characterName.trim()
        : (story.title.trim().isNotEmpty ? story.title.trim() : 'GM');
    return TextStudioMacroExpander(
      userName: resolvedUser,
      charName: resolvedChar,
    );
  }

  String expand(String raw) {
    if (raw.isEmpty || !raw.contains('{{')) return raw;
    var out = raw;
    if (userName.isNotEmpty) {
      out = out.replaceAll(_userRe, userName);
    }
    if (charName.isNotEmpty) {
      out = out.replaceAll(_charRe, charName);
    }
    return out;
  }
}

/// 安全正则清洗执行器（带长度保护与语法异常容错）。
class TextRegexApplier {
  static String apply(
    String input,
    List<TextRegexRule> rules, {
    required TextRegexStage stage,
    String? storyId,
  }) {
    if (input.isEmpty || rules.isEmpty) return input;
    var out = input;
    for (final rule in rules) {
      if (!rule.enabled ||
          rule.stage != stage ||
          !rule.appliesToStory(storyId) ||
          rule.pattern.isEmpty) {
        continue;
      }
      try {
        final rx = RegExp(
          rule.pattern,
          caseSensitive: !rule.caseInsensitive,
          multiLine: rule.multiLine,
          dotAll: rule.dotAll,
        );
        out = out.replaceAll(rx, rule.replacement);
      } catch (_) {
        // 非法正则静默跳过，绝不崩渲染或落盘链路
      }
    }
    return out;
  }
}

/// 单条命中的世界书评估记录。
@immutable
class LorebookTriggeredItem {
  const LorebookTriggeredItem({
    required this.entry,
    required this.reason,
    required this.tokens,
    this.matchedKey,
    this.sourceEntryName,
    this.stickyRemaining = 0,
    this.recursionDepth = 0,
  });

  final TextLorebookEntry entry;
  final LorebookHitReason reason;
  final int tokens;
  final String? matchedKey;
  final String? sourceEntryName;
  final int stickyRemaining;
  final int recursionDepth;
}

/// 单条被跳过的世界书评估记录。
@immutable
class LorebookSkippedItem {
  const LorebookSkippedItem({
    required this.entry,
    required this.reason,
    this.remainingTurns = 0,
  });

  final TextLorebookEntry entry;
  final LorebookSkipReason reason;
  final int remainingTurns;
}

/// 单轮世界书评估完整结果（用于 `<turn_context>` 下发、侧栏徽标与上下文检视统一口径）。
@immutable
class LorebookEvaluationResult {
  const LorebookEvaluationResult({
    required this.active,
    required this.skipped,
    required this.totalTokens,
    required this.totalCandidates,
  });

  static const empty = LorebookEvaluationResult(
    active: [],
    skipped: [],
    totalTokens: 0,
    totalCandidates: 0,
  );

  final List<LorebookTriggeredItem> active;
  final List<LorebookSkippedItem> skipped;
  final int totalTokens;
  final int totalCandidates;

  List<TextLorebookEntry> get triggeredEntries =>
      List.unmodifiable(active.map((a) => a.entry));

  LorebookTriggeredItem? activeFor(String entryId) {
    for (final item in active) {
      if (item.entry.id == entryId) return item;
    }
    return null;
  }

  LorebookSkippedItem? skippedFor(String entryId) {
    for (final item in skipped) {
      if (item.entry.id == entryId) return item;
    }
    return null;
  }
}

/// 纯 Dart 确定性世界书触发状态机（支持常驻 / 次级逻辑 / 正则 / 2 层级联递归 /
/// 确定性历史回放黏性冷却延迟 / 优先级与 Token 预算截断）。
class TextLorebookEvaluator {
  static final _slashRegexRe = RegExp(r'^/(.+)/([a-zA-Z]*)$');
  static final _asciiWordRe = RegExp(r'^[a-zA-Z0-9_\- ]+$');

  /// 单关键词匹配（兼容普通子串、英文全词边界与 `/pattern/flags` 正则）。
  static bool matchSingleKey(
    String haystack,
    String rawKey,
    TextLorebookEntry entry,
  ) {
    final key = rawKey.trim();
    if (key.isEmpty || haystack.isEmpty) return false;
    if (entry.useRegex) {
      try {
        var pattern = key;
        var caseSensitive = entry.caseSensitive;
        var multiLine = false;
        var dotAll = false;
        final m = _slashRegexRe.firstMatch(key);
        if (m != null) {
          pattern = m.group(1)!;
          final flags = m.group(2) ?? '';
          caseSensitive = !flags.contains('i');
          multiLine = flags.contains('m');
          dotAll = flags.contains('s');
        }
        return RegExp(
          pattern,
          caseSensitive: caseSensitive,
          multiLine: multiLine,
          dotAll: dotAll,
        ).hasMatch(haystack);
      } catch (_) {
        return false;
      }
    }
    if (entry.matchWholeWords && _asciiWordRe.hasMatch(key)) {
      try {
        final escaped = RegExp.escape(key);
        return RegExp(
          r'\b' + escaped + r'\b',
          caseSensitive: entry.caseSensitive,
        ).hasMatch(haystack);
      } catch (_) {
        // fallback to substring
      }
    }
    if (entry.caseSensitive) {
      return haystack.contains(key);
    }
    return haystack.toLowerCase().contains(key.toLowerCase());
  }

  /// 主关键词 + 次级关键词组合判定；命中返回首个命中的主词，否则 `null`。
  static String? matchEntryKeys(String haystack, TextLorebookEntry entry) {
    if (!entry.enabled || entry.keys.isEmpty || haystack.isEmpty) return null;
    String? matchedPrimary;
    for (final k in entry.keys) {
      if (matchSingleKey(haystack, k, entry)) {
        matchedPrimary = k.trim();
        break;
      }
    }
    if (matchedPrimary == null) return null;
    final secs = entry.secondaryKeys
        .map((k) => k.trim())
        .where((k) => k.isNotEmpty)
        .toList(growable: false);
    if (secs.isEmpty) return matchedPrimary;
    final hits = secs.map((k) => matchSingleKey(haystack, k, entry));
    final ok = switch (entry.selectiveLogic) {
      LorebookSelectiveLogic.andAny => hits.any((h) => h),
      LorebookSelectiveLogic.andAll => hits.every((h) => h),
      LorebookSelectiveLogic.notAny => !hits.any((h) => h),
      LorebookSelectiveLogic.notAll => !hits.every((h) => h),
    };
    return ok ? matchedPrimary : null;
  }

  static ({int stickyRemaining, int cooldownRemaining}) _computeTimedState(
    TextLorebookEntry entry,
    List<TextStoryBlock> proseBlocks,
    int scanDepth,
  ) {
    final stickyMax = entry.sticky;
    final coolMax = entry.cooldown;
    if (stickyMax <= 0 && coolMax <= 0) {
      return (stickyRemaining: 0, cooldownRemaining: 0);
    }
    var stickyLeft = 0;
    var coolLeft = 0;
    final window = stickyMax + coolMax + scanDepth + 2;
    final start = (proseBlocks.length - window).clamp(0, proseBlocks.length);
    for (var t = start; t < proseBlocks.length; t++) {
      final hitNow = matchEntryKeys(proseBlocks[t].activeText, entry) != null;
      if (stickyLeft > 0) {
        stickyLeft--;
        if (stickyLeft == 0 && coolMax > 0) {
          coolLeft = coolMax;
        }
      } else if (coolLeft > 0) {
        coolLeft--;
      } else if (hitNow) {
        if (stickyMax > 0) {
          stickyLeft = stickyMax;
        } else if (coolMax > 0) {
          coolLeft = coolMax;
        }
      }
    }
    return (stickyRemaining: stickyLeft, cooldownRemaining: coolLeft);
  }

  /// 执行完整 4 步评估：
  /// 0. 过滤归属 + 常驻 / 延迟 / 黏性 / 冷却 / 直接扫描
  /// 1–2. 最多 2 层级联递归（遵守 `excludeRecursion` / `preventRecursion` / `delayUntilRecursion`）
  /// 3. 按常驻优先 → `priority` 降序 → 原始序排序
  /// 4. 按 `tokenBudget` 截断超额非常驻词条
  static LorebookEvaluationResult evaluate({
    required TextStory story,
    required List<TextLorebookEntry> availableLorebooks,
    String extraScanText = '',
    TextPersona? persona,
    int? tokenBudgetOverride,
  }) {
    final candidates = availableLorebooks
        .where((e) => e.enabled && e.appliesToStory(story))
        .toList(growable: false);
    if (candidates.isEmpty) return LorebookEvaluationResult.empty;

    final proseBlocks = story.blocks
        .where((b) => !b.source.isOoc)
        .toList(growable: false);
    final turnIndex = proseBlocks.length;
    final scanDepth = story.loreScanDepth.clamp(1, 32);
    final recentStart = (proseBlocks.length - scanDepth).clamp(
      0,
      proseBlocks.length,
    );
    final scanParts = <String>[
      for (var i = recentStart; i < proseBlocks.length; i++)
        proseBlocks[i].activeText,
      if (extraScanText.trim().isNotEmpty) extraScanText,
    ];
    final scanText = scanParts.join('\n');
    final expander = TextStudioMacroExpander.forStory(story, persona: persona);

    final activeMap = <String, LorebookTriggeredItem>{};
    final skippedMap = <String, LorebookSkippedItem>{};
    final originalIndex = <String, int>{};
    for (var i = 0; i < candidates.length; i++) {
      originalIndex[candidates[i].id] = i;
    }

    int entryTokens(TextLorebookEntry e) =>
        estimateTextTokens(expander.expand(e.narration));

    // Pass 0
    for (final e in candidates) {
      if (e.triggerMode == LorebookTriggerMode.manual) {
        skippedMap[e.id] = LorebookSkippedItem(
          entry: e,
          reason: LorebookSkipReason.manual,
        );
        continue;
      }
      if (e.delay > 0 && turnIndex < e.delay) {
        skippedMap[e.id] = LorebookSkippedItem(
          entry: e,
          reason: LorebookSkipReason.delayed,
          remainingTurns: e.delay - turnIndex,
        );
        continue;
      }
      if (e.triggerMode == LorebookTriggerMode.constant) {
        activeMap[e.id] = LorebookTriggeredItem(
          entry: e,
          reason: LorebookHitReason.constant,
          tokens: entryTokens(e),
        );
        continue;
      }
      final timed = _computeTimedState(e, proseBlocks, scanDepth);
      if (timed.stickyRemaining > 0) {
        activeMap[e.id] = LorebookTriggeredItem(
          entry: e,
          reason: LorebookHitReason.sticky,
          tokens: entryTokens(e),
          stickyRemaining: timed.stickyRemaining,
        );
        continue;
      }
      if (timed.cooldownRemaining > 0) {
        skippedMap[e.id] = LorebookSkippedItem(
          entry: e,
          reason: LorebookSkipReason.cooldown,
          remainingTurns: timed.cooldownRemaining,
        );
        continue;
      }
      if (!e.delayUntilRecursion) {
        final matched = matchEntryKeys(scanText, e);
        if (matched != null) {
          activeMap[e.id] = LorebookTriggeredItem(
            entry: e,
            reason: LorebookHitReason.keyword,
            tokens: entryTokens(e),
            matchedKey: matched,
          );
        }
      }
    }

    // Pass 1 & 2: Cascading recursion (hard cap = 2 levels)
    if (story.loreRecursiveScanning) {
      var frontier = activeMap.values
          .where((item) => !item.entry.preventRecursion)
          .toList(growable: false);
      for (var depth = 1; depth <= 2 && frontier.isNotEmpty; depth++) {
        final nextFrontier = <LorebookTriggeredItem>[];
        for (final e in candidates) {
          if (activeMap.containsKey(e.id) || skippedMap.containsKey(e.id)) {
            continue;
          }
          if (e.triggerMode != LorebookTriggerMode.keyword ||
              e.excludeRecursion) {
            continue;
          }
          for (final src in frontier) {
            final srcText = expander.expand(src.entry.narration);
            final matched = matchEntryKeys(srcText, e);
            if (matched != null) {
              final rec = LorebookTriggeredItem(
                entry: e,
                reason: LorebookHitReason.recursion,
                tokens: entryTokens(e),
                matchedKey: matched,
                sourceEntryName: src.entry.name,
                recursionDepth: depth,
              );
              activeMap[e.id] = rec;
              if (!e.preventRecursion) {
                nextFrontier.add(rec);
              }
              break;
            }
          }
        }
        frontier = nextFrontier;
      }
    }

    // Sort: constant first, then priority DESC, then original order ASC
    final sorted = activeMap.values.toList()
      ..sort((a, b) {
        final ca = a.reason == LorebookHitReason.constant ? 1 : 0;
        final cb = b.reason == LorebookHitReason.constant ? 1 : 0;
        if (ca != cb) return cb.compareTo(ca);
        final p = b.entry.priority.compareTo(a.entry.priority);
        if (p != 0) return p;
        return (originalIndex[a.entry.id] ?? 0).compareTo(
          originalIndex[b.entry.id] ?? 0,
        );
      });

    final budget = tokenBudgetOverride ?? story.loreTokenBudget;
    final finalActive = <LorebookTriggeredItem>[];
    var usedTokens = 0;
    for (final item in sorted) {
      if (budget > 0 &&
          item.reason != LorebookHitReason.constant &&
          usedTokens + item.tokens > budget) {
        skippedMap[item.entry.id] = LorebookSkippedItem(
          entry: item.entry,
          reason: LorebookSkipReason.budget,
        );
        continue;
      }
      usedTokens += item.tokens;
      finalActive.add(item);
    }

    return LorebookEvaluationResult(
      active: List.unmodifiable(finalActive),
      skipped: List.unmodifiable(skippedMap.values),
      totalTokens: usedTokens,
      totalCandidates: candidates.length,
    );
  }
}
