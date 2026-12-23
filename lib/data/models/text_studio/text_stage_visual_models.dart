import 'package:flutter/foundation.dart';

/// 视觉舞台显示形态（位于阅读设置 `Aa`）。
enum TextStageVisualDisplayMode {
  /// 六槽自由舞台 + 中央通用演出位（窄画布 `< 1060px` 自动优雅折叠为单角浮窗）。
  sixSlot,

  /// 始终仅在单角展示当前说话者胸像或道具。
  singleCorner,

  /// 完全关闭视觉舞台（零图层零 GPU 开销）。
  off;

  static TextStageVisualDisplayMode fromName(String? raw) {
    final s = (raw ?? '').trim().toLowerCase();
    switch (s) {
      case 'singlecorner':
      case 'single_corner':
      case 'single-corner':
      case 'corner':
        return TextStageVisualDisplayMode.singleCorner;
      case 'off':
      case 'none':
      case 'disabled':
        return TextStageVisualDisplayMode.off;
      case 'sixslot':
      case 'six_slot':
      case 'six-slot':
      case 'stage':
      default:
        return TextStageVisualDisplayMode.sixSlot;
    }
  }
}

/// 舞台 PNG 实体大类：角色立绘 / 道具实体 / 宽幅实体。
enum TextStageEntityKind {
  person,
  prop,
  giant;

  String get labelZh => switch (this) {
    TextStageEntityKind.person => '角色立绘',
    TextStageEntityKind.prop => '道具 · 实体',
    TextStageEntityKind.giant => '宽幅实体',
  };

  static TextStageEntityKind fromName(String? raw) {
    final s = (raw ?? '').trim().toLowerCase();
    switch (s) {
      case 'prop':
      case 'object':
      case 'item':
      case 'anomaly':
        return TextStageEntityKind.prop;
      case 'giant':
      case 'boss':
      case 'mech':
      case 'colossus':
      case 'titan':
        return TextStageEntityKind.giant;
      case 'person':
      case 'character':
      case 'actor':
      default:
        return TextStageEntityKind.person;
    }
  }
}

/// 6+1 通用视觉舞台槽位：左三（上/中/下）+ 右三（上/中/下）+ 中央位。
enum TextStageSlot {
  lt,
  lm,
  lb,
  rt,
  rm,
  rb,
  center;

  bool get isLeft => this == lt || this == lm || this == lb;
  bool get isRight => this == rt || this == rm || this == rb;
  bool get isTop => this == lt || this == rt;
  bool get isMid => this == lm || this == rm;
  bool get isBottom => this == lb || this == rb;
  bool get isCenter => this == center;
  bool get isUpperOrMidSide => isTop || isMid;

  String get wireName => name;

  String get labelZh => switch (this) {
    TextStageSlot.lt => '左上',
    TextStageSlot.lm => '左中',
    TextStageSlot.lb => '左下',
    TextStageSlot.rt => '右上',
    TextStageSlot.rm => '右中',
    TextStageSlot.rb => '右下',
    TextStageSlot.center => '中央',
  };

  static TextStageSlot? tryParse(String? raw) {
    final s = (raw ?? '')
        .trim()
        .toLowerCase()
        .replaceAll('-', '_')
        .replaceAll(' ', '_');
    if (s.isEmpty) return null;
    switch (s) {
      case 'lt':
      case 'left_top':
      case 'top_left':
        return TextStageSlot.lt;
      case 'lm':
      case 'left_mid':
      case 'left_middle':
      case 'mid_left':
        return TextStageSlot.lm;
      case 'lb':
      case 'left':
      case 'left_bottom':
      case 'bottom_left':
        return TextStageSlot.lb;
      case 'rt':
      case 'right_top':
      case 'top_right':
        return TextStageSlot.rt;
      case 'rm':
      case 'right_mid':
      case 'right_middle':
      case 'mid_right':
        return TextStageSlot.rm;
      case 'rb':
      case 'right':
      case 'right_bottom':
      case 'bottom_right':
      case 'corner':
        return TextStageSlot.rb;
      case 'center':
      case 'centre':
      case 'mid':
      case 'middle':
      case 'back':
      case 'backdrop_center':
        return TextStageSlot.center;
      default:
        return null;
    }
  }

  static TextStageSlot fromName(
    String? raw, {
    TextStageSlot fallback = TextStageSlot.lb,
  }) => tryParse(raw) ?? fallback;
}

/// 场景背景图转场方式。
enum TextStageBgTransition {
  fade,
  black;

  static TextStageBgTransition fromName(String? raw) {
    final s = (raw ?? '').trim().toLowerCase();
    switch (s) {
      case 'black':
      case 'blackout':
      case 'cut':
      case 'fade_black':
      case 'fade-black':
        return TextStageBgTransition.black;
      case 'fade':
      default:
        return TextStageBgTransition.fade;
    }
  }
}

/// 持续体态姿势微调（配合瞬发演出动作与材质让立绘更具张力；静止待机不漂浮）。
enum TextStageBodyKine {
  none,
  leanIn,
  turnAway,
  alert;

  String get wireName => switch (this) {
    TextStageBodyKine.none => 'none',
    TextStageBodyKine.leanIn => 'lean_in',
    TextStageBodyKine.turnAway => 'turn_away',
    TextStageBodyKine.alert => 'alert',
  };

  static TextStageBodyKine? tryParse(String? raw) {
    final s = (raw ?? '')
        .trim()
        .toLowerCase()
        .replaceAll('-', '_')
        .replaceAll(' ', '_');
    if (s.isEmpty) return null;
    switch (s) {
      case 'none':
      case 'reset':
      case 'neutral':
      case 'normal':
        return TextStageBodyKine.none;
      case 'lean_in':
      case 'leanin':
      case 'lean':
      case 'forward':
        return TextStageBodyKine.leanIn;
      case 'turn_away':
      case 'turnaway':
      case 'away':
      case 'back':
        return TextStageBodyKine.turnAway;
      case 'alert':
      case 'ready':
      case 'guard':
      case 'upright':
        return TextStageBodyKine.alert;
      default:
        return null;
    }
  }

  static TextStageBodyKine fromName(String? raw) =>
      tryParse(raw) ?? TextStageBodyKine.none;
}

/// 持续视觉材质与特效（严格按透明 PNG 轮廓生效，绝不出现方形裁切；持久化于舞台快照中）。
enum TextStageSpriteStyle {
  none,
  silhouette,
  comms,
  glitch,
  memory,
  backlight;

  String get wireName => name;

  String get labelZh => switch (this) {
    TextStageSpriteStyle.none => '原图',
    TextStageSpriteStyle.silhouette => '黑影剪影',
    TextStageSpriteStyle.comms => '远程通讯',
    TextStageSpriteStyle.glitch => '异常畸变',
    TextStageSpriteStyle.memory => '回忆幻影',
    TextStageSpriteStyle.backlight => '电影逆光',
  };

  static TextStageSpriteStyle? tryParse(String? raw) {
    final s = (raw ?? '')
        .trim()
        .toLowerCase()
        .replaceAll('-', '_')
        .replaceAll(' ', '_');
    if (s.isEmpty) return null;
    switch (s) {
      case 'none':
      case 'normal':
      case 'clear':
      case 'off':
      case 'reset':
      case 'reveal':
        return TextStageSpriteStyle.none;
      case 'silhouette':
      case 'shadow':
      case 'mystery':
      case 'dark_silhouette':
      case 'blackout':
        return TextStageSpriteStyle.silhouette;
      case 'comms':
      case 'comm':
      case 'holo':
      case 'hologram':
      case 'radio':
      case 'transmission':
      case 'intercom':
      case 'call':
        return TextStageSpriteStyle.comms;
      case 'glitch':
      case 'corrupt':
      case 'distortion':
      case 'anomaly':
      case 'static':
      case 'error':
        return TextStageSpriteStyle.glitch;
      case 'memory':
      case 'ghost':
      case 'flashback':
      case 'phantom':
      case 'spirit':
      case 'apparition':
      case 'fade':
        return TextStageSpriteStyle.memory;
      case 'backlight':
      case 'rim':
      case 'rimlight':
      case 'rim_light':
      case 'contre_jour':
      case 'dramatic':
        return TextStageSpriteStyle.backlight;
      default:
        return null;
    }
  }

  static TextStageSpriteStyle fromName(String? raw) =>
      tryParse(raw) ?? TextStageSpriteStyle.none;
}

/// 一次性身体与瞬发演出反馈（受惊后仰、点头、紧绷微颤、压迫逼近、受击闪白、微惊轻跳、瞬切闪现、信号消散）。
enum TextStageSpriteFx {
  none,
  recoil,
  nod,
  tense,
  loom,
  hit,
  startle,
  flashIn,
  dissolve;

  String get wireName => switch (this) {
    TextStageSpriteFx.none => 'none',
    TextStageSpriteFx.recoil => 'recoil',
    TextStageSpriteFx.nod => 'nod',
    TextStageSpriteFx.tense => 'tense',
    TextStageSpriteFx.loom => 'loom',
    TextStageSpriteFx.hit => 'hit',
    TextStageSpriteFx.startle => 'startle',
    TextStageSpriteFx.flashIn => 'flash_in',
    TextStageSpriteFx.dissolve => 'dissolve',
  };

  String get labelZh => switch (this) {
    TextStageSpriteFx.none => '无',
    TextStageSpriteFx.recoil => '受惊后仰',
    TextStageSpriteFx.nod => '点头致意',
    TextStageSpriteFx.tense => '紧绷微颤',
    TextStageSpriteFx.loom => '压迫逼近',
    TextStageSpriteFx.hit => '受击闪白',
    TextStageSpriteFx.startle => '微惊轻跳',
    TextStageSpriteFx.flashIn => '瞬切闪现',
    TextStageSpriteFx.dissolve => '信号消散',
  };

  static TextStageSpriteFx? tryParse(String? raw) {
    final s = (raw ?? '')
        .trim()
        .toLowerCase()
        .replaceAll('-', '_')
        .replaceAll(' ', '_');
    if (s.isEmpty) return null;
    switch (s) {
      case 'none':
        return TextStageSpriteFx.none;
      case 'recoil':
      case 'flinch':
      case 'step_back':
      case 'shock':
        return TextStageSpriteFx.recoil;
      case 'nod':
      case 'agree':
      case 'bow':
        return TextStageSpriteFx.nod;
      case 'tense':
      case 'tremor':
      case 'shiver':
      case 'shake':
        return TextStageSpriteFx.tense;
      case 'loom':
      case 'surge':
      case 'approach':
      case 'step_in':
        return TextStageSpriteFx.loom;
      case 'hit':
      case 'impact':
      case 'strike':
      case 'damage':
      case 'hurt':
      case 'flash_hit':
        return TextStageSpriteFx.hit;
      case 'startle':
      case 'hop':
      case 'jump':
      case 'jolt':
      case 'surprise':
        return TextStageSpriteFx.startle;
      case 'flash_in':
      case 'flashin':
      case 'snap_in':
      case 'pop_in':
      case 'appear':
      case 'blink_in':
        return TextStageSpriteFx.flashIn;
      case 'dissolve':
      case 'dissolve_out':
      case 'fade_glitch':
      case 'vanish':
      case 'signal_lost':
        return TextStageSpriteFx.dissolve;
      default:
        return null;
    }
  }

  static TextStageSpriteFx fromName(String? raw) =>
      tryParse(raw) ?? TextStageSpriteFx.none;
}

/// 合法背光色调归一化（默认严格关闭，仅在模型显式传入发光道具/异象/戏剧高潮时才开启）。
String normalizeStageGlowToken(String? raw) {
  final s = (raw ?? '').trim();
  if (s.isEmpty) return '';
  final lower = s.toLowerCase();
  if (lower == 'none' ||
      lower == 'off' ||
      lower == 'false' ||
      lower == 'clear') {
    return '';
  }
  const named = {
    'amber',
    'crimson',
    'danger',
    'red',
    'cyan',
    'accent',
    'blue',
    'gold',
    'warn',
    'violet',
    'mystic',
    'purple',
    'emerald',
    'green',
    'white',
  };
  if (named.contains(lower)) return lower;
  if (RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(s)) return s.toUpperCase();
  if (RegExp(r'^#[0-9a-fA-F]{3}$').hasMatch(s)) {
    return '#${s[1]}${s[1]}${s[2]}${s[2]}${s[3]}${s[3]}'.toUpperCase();
  }
  return '';
}

String _normVisualToken(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[\s\-]+'), '_');

/// 实体的单个立绘状态（单图模式）或头部表情覆盖层（分层模式）。
@immutable
class TextStageSpriteVariant {
  const TextStageSpriteVariant({
    required this.id,
    this.label = '',
    this.note = '',
    required this.fileName,
  });

  final String id;
  final String label;
  final String note;
  final String fileName;

  String get displayLabel => label.trim().isNotEmpty ? label.trim() : id;

  TextStageSpriteVariant copyWith({
    String? id,
    String? label,
    String? note,
    String? fileName,
  }) => TextStageSpriteVariant(
    id: id ?? this.id,
    label: label ?? this.label,
    note: note ?? this.note,
    fileName: fileName ?? this.fileName,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    if (label.isNotEmpty) 'label': label,
    if (note.isNotEmpty) 'note': note,
    'fileName': fileName,
  };

  static TextStageSpriteVariant? tryFromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String? ?? '').trim();
    final fileName = (json['fileName'] as String? ?? '').trim();
    if (id.isEmpty || fileName.isEmpty) return null;
    return TextStageSpriteVariant(
      id: id,
      label: (json['label'] as String? ?? '').trim(),
      note: (json['note'] as String? ?? '').trim(),
      fileName: fileName,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TextStageSpriteVariant &&
      other.id == id &&
      other.label == label &&
      other.note == note &&
      other.fileName == fileName;

  @override
  int get hashCode => Object.hash(id, label, note, fileName);
}

/// Galgame 风格分层立绘的身体/服装/动作基底图层（`layered == true` 时使用）。
@immutable
class TextStagePoseLayer {
  const TextStagePoseLayer({
    required this.id,
    this.label = '',
    this.note = '',
    required this.bodyFileName,
    this.headOverrides = const {},
  });

  final String id;
  final String label;
  final String note;
  final String bodyFileName;

  /// 可选：当此动作头部角度不同，可为指定 `exprId` 提供专属头部覆盖 PNG；未命中时自动复用实体共享头部。
  final Map<String, String> headOverrides;

  String get displayLabel => label.trim().isNotEmpty ? label.trim() : id;

  TextStagePoseLayer copyWith({
    String? id,
    String? label,
    String? note,
    String? bodyFileName,
    Map<String, String>? headOverrides,
  }) => TextStagePoseLayer(
    id: id ?? this.id,
    label: label ?? this.label,
    note: note ?? this.note,
    bodyFileName: bodyFileName ?? this.bodyFileName,
    headOverrides: headOverrides ?? this.headOverrides,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    if (label.isNotEmpty) 'label': label,
    if (note.isNotEmpty) 'note': note,
    'bodyFileName': bodyFileName,
    if (headOverrides.isNotEmpty) 'headOverrides': headOverrides,
  };

  static TextStagePoseLayer? tryFromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String? ?? '').trim();
    final bodyFileName =
        ((json['bodyFileName'] ?? json['fileName']) as String? ?? '').trim();
    if (id.isEmpty || bodyFileName.isEmpty) return null;
    final rawOverrides = json['headOverrides'];
    final overrides = <String, String>{};
    if (rawOverrides is Map) {
      for (final entry in rawOverrides.entries) {
        final k = entry.key.toString().trim();
        final v = entry.value?.toString().trim() ?? '';
        if (k.isNotEmpty && v.isNotEmpty) {
          overrides[k] = v;
        }
      }
    }
    return TextStagePoseLayer(
      id: id,
      label: (json['label'] as String? ?? '').trim(),
      note: (json['note'] as String? ?? '').trim(),
      bodyFileName: bodyFileName,
      headOverrides: Map.unmodifiable(overrides),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TextStagePoseLayer &&
      other.id == id &&
      other.label == label &&
      other.note == note &&
      other.bodyFileName == bodyFileName &&
      mapEquals(other.headOverrides, headOverrides);

  @override
  int get hashCode => Object.hash(
    id,
    label,
    note,
    bodyFileName,
    Object.hashAllUnordered(
      headOverrides.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}

/// 单个可上台的透明 PNG 视觉实体（角色立绘 / 道具异象 / 半屏巨物）。
@immutable
class TextStageEntity {
  const TextStageEntity({
    required this.id,
    required this.name,
    this.kind = TextStageEntityKind.person,
    this.layered = false,
    this.defaultSlot,
    this.defaultScale = 1.0,
    this.defaultFlip = false,
    this.focusY = 0.24,
    this.focusZoom = 1.65,
    this.defaultPoseId = '',
    this.defaultExprId = '',
    this.poses = const [],
    this.variants = const [],
  });

  final String id;
  final String name;
  final TextStageEntityKind kind;

  /// `false` = 单图差分模式（`variants` 为整图）；`true` = Galgame 身体(`poses`) + 头部表情(`variants`) 分层叠加模式。
  final bool layered;

  /// 可选默认槽位；`null` 表示不固定默认位置，由 GM 演出时自由选择（若 GM 未指定则按类型与空位自动分配）。
  final TextStageSlot? defaultSlot;
  final double defaultScale;

  /// 默认水平镜像朝向（用于侧面立绘默认朝左/朝右）。
  final bool defaultFlip;

  /// 中/上槽或单角胸像模式下的面部裁切焦点（0.0=顶端，0.5=正中）。
  final double focusY;

  /// 胸像裁切放大倍率（1.0–3.0）。
  final double focusZoom;

  final String defaultPoseId;
  final String defaultExprId;
  final List<TextStagePoseLayer> poses;
  final List<TextStageSpriteVariant> variants;

  bool get hasAnyAssets =>
      variants.isNotEmpty || (layered && poses.isNotEmpty);

  /// 收集该实体引用的所有本地资产文件名（供故事删除、派生复制与导出打包使用）。
  Set<String> get referencedFileNames {
    final out = <String>{};
    for (final p in poses) {
      if (p.bodyFileName.isNotEmpty) out.add(p.bodyFileName);
      for (final f in p.headOverrides.values) {
        if (f.isNotEmpty) out.add(f);
      }
    }
    for (final v in variants) {
      if (v.fileName.isNotEmpty) out.add(v.fileName);
    }
    return out;
  }

  bool matchesToken(String raw) {
    final norm = _normVisualToken(raw);
    if (norm.isEmpty) return false;
    return _normVisualToken(id) == norm || _normVisualToken(name) == norm;
  }

  String resolvePoseId(String? requested) {
    if (!layered || poses.isEmpty) return '';
    if (requested != null && requested.trim().isNotEmpty) {
      final norm = _normVisualToken(requested);
      for (final p in poses) {
        if (_normVisualToken(p.id) == norm ||
            _normVisualToken(p.label) == norm) {
          return p.id;
        }
      }
    }
    if (defaultPoseId.isNotEmpty && poses.any((p) => p.id == defaultPoseId)) {
      return defaultPoseId;
    }
    return poses.first.id;
  }

  String resolveExprId(String? requested) {
    if (variants.isEmpty) return '';
    if (requested != null && requested.trim().isNotEmpty) {
      final norm = _normVisualToken(requested);
      for (final v in variants) {
        if (_normVisualToken(v.id) == norm ||
            _normVisualToken(v.label) == norm) {
          return v.id;
        }
      }
    }
    if (defaultExprId.isNotEmpty &&
        variants.any((v) => v.id == defaultExprId)) {
      return defaultExprId;
    }
    return variants.first.id;
  }

  /// 解析当前渲染所需的底图文件（`bodyFile`）与可选头部覆盖文件（`headFile`）。
  ({String? bodyFile, String? headFile}) resolveRenderFiles({
    String? poseId,
    String? exprId,
  }) {
    if (!layered) {
      final resolvedExpr = resolveExprId(exprId);
      final variant = variants
          .where((v) => v.id == resolvedExpr)
          .firstOrNull;
      return (bodyFile: variant?.fileName, headFile: null);
    }
    final resolvedPoseId = resolvePoseId(poseId);
    final resolvedExprId = resolveExprId(exprId);
    final pose = poses.where((p) => p.id == resolvedPoseId).firstOrNull;
    final expr = variants.where((v) => v.id == resolvedExprId).firstOrNull;
    final headOverride = pose != null && resolvedExprId.isNotEmpty
        ? pose.headOverrides[resolvedExprId]
        : null;
    final headFile =
        (headOverride != null && headOverride.isNotEmpty)
        ? headOverride
        : expr?.fileName;
    if (pose == null && headFile != null) {
      // 尚未上传身体图但已有头部图时的安全兜底
      return (bodyFile: headFile, headFile: null);
    }
    return (bodyFile: pose?.bodyFileName, headFile: headFile);
  }

  /// 注入给 GM `<turn_context>` 的极简紧凑清单行。
  String toCompactPromptLine() {
    final meta = <String>[
      kind.name,
      if (defaultSlot != null) 'slot=${defaultSlot!.wireName}',
      if ((defaultScale - 1.0).abs() > 0.04)
        'scale=${defaultScale.toStringAsFixed(2)}',
      if (defaultFlip) 'flip=true',
    ];
    final parts = <String>[];
    if (layered && poses.isNotEmpty) {
      final poseStr = poses
          .map((p) => p.note.isNotEmpty ? '${p.id}(${p.note})' : p.id)
          .join(', ');
      parts.add('pose=[$poseStr]');
    }
    if (variants.isNotEmpty) {
      final keyName = layered
          ? 'expr'
          : (kind == TextStageEntityKind.person ? 'expr' : 'state');
      final varStr = variants
          .map((v) => v.note.isNotEmpty ? '${v.id}(${v.note})' : v.id)
          .join(', ');
      parts.add('$keyName=[$varStr]');
    }
    return '- $id「$name」(${meta.join(', ')}): ${parts.join(' | ')}';
  }

  TextStageEntity copyWith({
    String? id,
    String? name,
    TextStageEntityKind? kind,
    bool? layered,
    TextStageSlot? defaultSlot,
    bool clearDefaultSlot = false,
    double? defaultScale,
    bool? defaultFlip,
    double? focusY,
    double? focusZoom,
    String? defaultPoseId,
    String? defaultExprId,
    List<TextStagePoseLayer>? poses,
    List<TextStageSpriteVariant>? variants,
  }) => TextStageEntity(
    id: id ?? this.id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    layered: layered ?? this.layered,
    defaultSlot: clearDefaultSlot ? null : (defaultSlot ?? this.defaultSlot),
    defaultScale: (defaultScale ?? this.defaultScale).clamp(0.4, 2.4).toDouble(),
    defaultFlip: defaultFlip ?? this.defaultFlip,
    focusY: (focusY ?? this.focusY).clamp(0.0, 0.85).toDouble(),
    focusZoom: (focusZoom ?? this.focusZoom).clamp(1.0, 3.0).toDouble(),
    defaultPoseId: defaultPoseId ?? this.defaultPoseId,
    defaultExprId: defaultExprId ?? this.defaultExprId,
    poses: poses ?? this.poses,
    variants: variants ?? this.variants,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (kind != TextStageEntityKind.person) 'kind': kind.name,
    if (layered) 'layered': true,
    if (defaultSlot != null) 'defaultSlot': defaultSlot!.wireName,
    if ((defaultScale - 1.0).abs() > 0.005)
      'defaultScale': double.parse(defaultScale.toStringAsFixed(2)),
    if (defaultFlip) 'defaultFlip': true,
    if ((focusY - 0.24).abs() > 0.005)
      'focusY': double.parse(focusY.toStringAsFixed(2)),
    if ((focusZoom - 1.65).abs() > 0.005)
      'focusZoom': double.parse(focusZoom.toStringAsFixed(2)),
    if (defaultPoseId.isNotEmpty) 'defaultPoseId': defaultPoseId,
    if (defaultExprId.isNotEmpty) 'defaultExprId': defaultExprId,
    if (poses.isNotEmpty) 'poses': poses.map((p) => p.toJson()).toList(),
    if (variants.isNotEmpty)
      'variants': variants.map((v) => v.toJson()).toList(),
  };

  static TextStageEntity? tryFromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String? ?? '').trim();
    final name = (json['name'] as String? ?? '').trim();
    if (id.isEmpty) return null;
    final kind = TextStageEntityKind.fromName(json['kind'] as String?);
    return TextStageEntity(
      id: id,
      name: name.isEmpty ? id : name,
      kind: kind,
      layered: json['layered'] == true,
      defaultSlot: TextStageSlot.tryParse(json['defaultSlot'] as String?),
      defaultScale: ((json['defaultScale'] as num?)?.toDouble() ?? 1.0)
          .clamp(0.4, 2.4)
          .toDouble(),
      defaultFlip: json['defaultFlip'] == true,
      focusY: ((json['focusY'] as num?)?.toDouble() ?? 0.24)
          .clamp(0.0, 0.85)
          .toDouble(),
      focusZoom: ((json['focusZoom'] as num?)?.toDouble() ?? 1.65)
          .clamp(1.0, 3.0)
          .toDouble(),
      defaultPoseId: (json['defaultPoseId'] as String? ?? '').trim(),
      defaultExprId: (json['defaultExprId'] as String? ?? '').trim(),
      poses: List.unmodifiable(
        ((json['poses'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextStagePoseLayer.tryFromJson)
            .whereType<TextStagePoseLayer>(),
      ),
      variants: List.unmodifiable(
        ((json['variants'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextStageSpriteVariant.tryFromJson)
            .whereType<TextStageSpriteVariant>(),
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TextStageEntity &&
      other.id == id &&
      other.name == name &&
      other.kind == kind &&
      other.layered == layered &&
      other.defaultSlot == defaultSlot &&
      other.defaultScale.toStringAsFixed(2) == defaultScale.toStringAsFixed(2) &&
      other.defaultFlip == defaultFlip &&
      other.focusY.toStringAsFixed(2) == focusY.toStringAsFixed(2) &&
      other.focusZoom.toStringAsFixed(2) == focusZoom.toStringAsFixed(2) &&
      other.defaultPoseId == defaultPoseId &&
      other.defaultExprId == defaultExprId &&
      listEquals(other.poses, poses) &&
      listEquals(other.variants, variants);

  @override
  int get hashCode => Object.hash(
    id,
    name,
    kind,
    layered,
    defaultSlot,
    defaultScale.toStringAsFixed(2),
    defaultFlip,
    focusY.toStringAsFixed(2),
    focusZoom.toStringAsFixed(2),
    defaultPoseId,
    defaultExprId,
    Object.hashAll(poses),
    Object.hashAll(variants),
  );
}

/// 场景背景图资产（铺底 Z0，支持 `story_stage` 与流式 `<bg/>` 双通路切换）。
@immutable
class TextStageBackdropAsset {
  const TextStageBackdropAsset({
    required this.id,
    required this.name,
    this.world = '',
    this.cg = false,
    this.note = '',
    required this.fileName,
  });

  final String id;
  final String name;
  final String note;
  final String world;
  final bool cg;
  final String fileName;

  bool matchesToken(String raw) {
    final norm = _normVisualToken(raw);
    if (norm.isEmpty) return false;
    return _normVisualToken(id) == norm || _normVisualToken(name) == norm;
  }

  String toCompactPromptLine() => note.isNotEmpty
      ? '- $id「$name」: $note'
      : '- $id「$name」';

  TextStageBackdropAsset copyWith({
    String? id,
    String? name,
    String? world,
    bool? cg,
    String? note,
    String? fileName,
  }) => TextStageBackdropAsset(
    id: id ?? this.id,
    name: name ?? this.name,
    note: note ?? this.note,
    world: world ?? this.world,
    cg: cg ?? this.cg,
    fileName: fileName ?? this.fileName,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (note.isNotEmpty) 'note': note,
    if (world.isNotEmpty) 'world': world,
    if (cg) 'cg': true,
    'fileName': fileName,
  };

  static TextStageBackdropAsset? tryFromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String? ?? '').trim();
    final fileName = (json['fileName'] as String? ?? '').trim();
    if (id.isEmpty || fileName.isEmpty) return null;
    final name = (json['name'] as String? ?? '').trim();
    return TextStageBackdropAsset(
      id: id,
      name: name.isEmpty ? id : name,
      note: (json['note'] as String? ?? '').trim(),
      cg: json['cg'] == true,
      world: json['world'] is String ? json['world'] as String : '',
      fileName: fileName,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TextStageBackdropAsset &&
      other.id == id &&
      other.name == name &&
      other.world == world &&
      other.cg == cg &&
      other.note == note &&
      other.fileName == fileName;

  @override
  int get hashCode => Object.hash(id, name, note, fileName, world, cg);
}

/// 单个正在台上的实体位置与演出姿态。
@immutable
class TextStageEntityPlacement {
  const TextStageEntityPlacement({
    required this.entityId,
    this.poseId = '',
    this.exprId = '',
    this.slot = TextStageSlot.lb,
    this.scale = 1.0,
    this.flip = false,
    this.glow = '',
    this.style = TextStageSpriteStyle.none,
    this.kine = TextStageBodyKine.none,
    this.speaking = false,
    this.orderSeq = 0,
    this.fx = TextStageSpriteFx.none,
    this.fxSeq = 0,
  });

  final String entityId;
  final String poseId;
  final String exprId;
  final TextStageSlot slot;
  final double scale;
  final bool flip;

  /// 仅模型显式传入发光道具/异象/戏剧高潮时才非空；默认为空字符串（严格无背光）。
  final String glow;

  /// 持续视觉材质（剪影 / 远程通讯 / 异常畸变 / 回忆幻影 / 电影逆光），默认 `none`。
  final TextStageSpriteStyle style;
  final TextStageBodyKine kine;
  final bool speaking;

  /// 同槽景深排序序号：在 `lb`/`rb` 同侧双人时，较高序号位于前景并 100% 高亮。
  final int orderSeq;

  /// 一次性动作触发（不落盘，仅实时演出有效）。
  final TextStageSpriteFx fx;
  final int fxSeq;

  bool get hasGlow => glow.isNotEmpty;
  bool get hasStyle => style != TextStageSpriteStyle.none;

  /// 清除瞬态一次性动作标记（供持久化快照和静态回看使用）。
  TextStageEntityPlacement withoutTransientFx() =>
      fx == TextStageSpriteFx.none && fxSeq == 0
      ? this
      : copyWith(fx: TextStageSpriteFx.none, fxSeq: 0);

  TextStageEntityPlacement copyWith({
    String? entityId,
    String? poseId,
    String? exprId,
    TextStageSlot? slot,
    double? scale,
    bool? flip,
    String? glow,
    TextStageSpriteStyle? style,
    TextStageBodyKine? kine,
    bool? speaking,
    int? orderSeq,
    TextStageSpriteFx? fx,
    int? fxSeq,
  }) => TextStageEntityPlacement(
    entityId: entityId ?? this.entityId,
    poseId: poseId ?? this.poseId,
    exprId: exprId ?? this.exprId,
    slot: slot ?? this.slot,
    scale: (scale ?? this.scale).clamp(0.4, 2.4).toDouble(),
    flip: flip ?? this.flip,
    glow: glow ?? this.glow,
    style: style ?? this.style,
    kine: kine ?? this.kine,
    speaking: speaking ?? this.speaking,
    orderSeq: orderSeq ?? this.orderSeq,
    fx: fx ?? this.fx,
    fxSeq: fxSeq ?? this.fxSeq,
  );

  Map<String, dynamic> toJson() => {
    'entityId': entityId,
    if (poseId.isNotEmpty) 'poseId': poseId,
    if (exprId.isNotEmpty) 'exprId': exprId,
    'slot': slot.wireName,
    if ((scale - 1.0).abs() > 0.005)
      'scale': double.parse(scale.toStringAsFixed(2)),
    if (flip) 'flip': true,
    if (glow.isNotEmpty) 'glow': glow,
    if (style != TextStageSpriteStyle.none) 'style': style.wireName,
    if (kine != TextStageBodyKine.none) 'kine': kine.wireName,
    if (speaking) 'speaking': true,
    if (orderSeq != 0) 'orderSeq': orderSeq,
  };

  static TextStageEntityPlacement? tryFromJson(Map<String, dynamic> json) {
    final entityId = (json['entityId'] as String? ?? '').trim();
    if (entityId.isEmpty) return null;
    return TextStageEntityPlacement(
      entityId: entityId,
      poseId: (json['poseId'] as String? ?? '').trim(),
      exprId: (json['exprId'] as String? ?? '').trim(),
      slot: TextStageSlot.fromName(json['slot'] as String?),
      scale: ((json['scale'] as num?)?.toDouble() ?? 1.0)
          .clamp(0.4, 2.4)
          .toDouble(),
      flip: json['flip'] == true,
      glow: normalizeStageGlowToken(json['glow'] as String?),
      style: TextStageSpriteStyle.fromName(json['style'] as String?),
      kine: TextStageBodyKine.fromName(json['kine'] as String?),
      speaking: json['speaking'] == true,
      orderSeq: (json['orderSeq'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TextStageEntityPlacement &&
      other.entityId == entityId &&
      other.poseId == poseId &&
      other.exprId == exprId &&
      other.slot == slot &&
      other.scale.toStringAsFixed(2) == scale.toStringAsFixed(2) &&
      other.flip == flip &&
      other.glow == glow &&
      other.style == style &&
      other.kine == kine &&
      other.speaking == speaking &&
      other.orderSeq == orderSeq &&
      other.fx == fx &&
      other.fxSeq == fxSeq;

  @override
  int get hashCode => Object.hash(
    entityId,
    poseId,
    exprId,
    slot,
    scale.toStringAsFixed(2),
    flip,
    glow,
    style,
    kine,
    speaking,
    orderSeq,
    fx,
    fxSeq,
  );
}

/// 某一历史时刻的完整视觉舞台快照（背景图 + 全部在台实体），供回合落盘、点击历史回看与段落重演 100% 确定性还原。
@immutable
class TextStageVisualSnapshot {
  const TextStageVisualSnapshot({
    this.bgId = '',
    this.bgBlur = false,
    this.bgTransition = TextStageBgTransition.fade,
    this.placements = const [],
    this.lastDissolveEntityId = '',
    this.lastDissolveSeq = 0,
  });

  static const TextStageVisualSnapshot empty = TextStageVisualSnapshot();

  final String bgId;
  final bool bgBlur;
  final TextStageBgTransition bgTransition;
  final List<TextStageEntityPlacement> placements;

  /// 非持久化瞬态：若实体刚通过 `<cue id="..." fx="dissolve" leave="true"/>` 消散离场，
  /// 舞台层可据此在原位播放一次 620ms 信号切片消散动画后移除，历史快照自动归零。
  final String lastDissolveEntityId;
  final int lastDissolveSeq;

  bool get hasBg => bgId.isNotEmpty;
  bool get isEmpty => bgId.isEmpty && placements.isEmpty;
  bool get isNotEmpty => !isEmpty;

  TextStageVisualSnapshot withoutTransientFx() => TextStageVisualSnapshot(
    bgId: bgId,
    bgBlur: bgBlur,
    bgTransition: bgTransition,
    placements: List.unmodifiable(
      placements.map((p) => p.withoutTransientFx()),
    ),
  );

  /// 过滤已被用户删掉的资产引用，防止陈旧快照指向不存在的实体或背景。
  TextStageVisualSnapshot pruneMissingAssets({
    required List<TextStageEntity> entities,
    required List<TextStageBackdropAsset> backdrops,
  }) {
    final validEntityIds = {for (final e in entities) e.id};
    final validBgIds = {for (final b in backdrops) b.id};
    final nextBg = validBgIds.contains(bgId) ? bgId : '';
    final nextPlacements = placements
        .where((p) => validEntityIds.contains(p.entityId))
        .toList(growable: false);
    if (nextBg == bgId && nextPlacements.length == placements.length) {
      return this;
    }
    return TextStageVisualSnapshot(
      bgId: nextBg,
      bgBlur: nextBg.isEmpty ? false : bgBlur,
      bgTransition: bgTransition,
      placements: List.unmodifiable(nextPlacements),
    );
  }

  String toCompactContextSummary() {
    if (isEmpty) return 'bg=none, stage=empty';
    final parts = <String>[
      if (bgId.isNotEmpty)
        'bg=$bgId${bgBlur ? "(blur)" : ""}'
      else
        'bg=none',
      if (placements.isNotEmpty)
        'on_stage=[${placements.map((p) {
          final attrs = <String>[
            p.slot.wireName,
            if (p.poseId.isNotEmpty) 'pose:${p.poseId}',
            if (p.exprId.isNotEmpty) p.exprId,
            if (p.flip) 'flip',
            if (p.hasStyle) 'style:${p.style.wireName}',
            if (p.kine != TextStageBodyKine.none) p.kine.wireName,
            if (p.hasGlow) 'glow:${p.glow}',
            if ((p.scale - 1.0).abs() > 0.04) 'x${p.scale.toStringAsFixed(1)}',
          ];
          return '${p.entityId}(${attrs.join(",")})';
        }).join("; ")}]',
    ];
    return parts.join(', ');
  }

  TextStageVisualSnapshot copyWith({
    String? bgId,
    bool? bgBlur,
    TextStageBgTransition? bgTransition,
    List<TextStageEntityPlacement>? placements,
    String? lastDissolveEntityId,
    int? lastDissolveSeq,
  }) => TextStageVisualSnapshot(
    bgId: bgId ?? this.bgId,
    bgBlur: bgBlur ?? this.bgBlur,
    bgTransition: bgTransition ?? this.bgTransition,
    placements: placements ?? this.placements,
    lastDissolveEntityId: lastDissolveEntityId ?? this.lastDissolveEntityId,
    lastDissolveSeq: lastDissolveSeq ?? this.lastDissolveSeq,
  );

  Map<String, dynamic> toJson() => {
    if (bgId.isNotEmpty) 'bgId': bgId,
    if (bgBlur) 'bgBlur': true,
    if (bgTransition != TextStageBgTransition.fade)
      'bgTransition': bgTransition.name,
    if (placements.isNotEmpty)
      'placements': placements.map((p) => p.toJson()).toList(),
  };

  factory TextStageVisualSnapshot.fromJson(Map<String, dynamic> json) =>
      TextStageVisualSnapshot(
        bgId: (json['bgId'] as String? ?? '').trim(),
        bgBlur: json['bgBlur'] == true,
        bgTransition: TextStageBgTransition.fromName(
          json['bgTransition'] as String?,
        ),
        placements: List.unmodifiable(
          ((json['placements'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(TextStageEntityPlacement.tryFromJson)
              .whereType<TextStageEntityPlacement>(),
        ),
      );

  @override
  bool operator ==(Object other) =>
      other is TextStageVisualSnapshot &&
      other.bgId == bgId &&
      other.bgBlur == bgBlur &&
      other.bgTransition == bgTransition &&
      other.lastDissolveEntityId == lastDissolveEntityId &&
      other.lastDissolveSeq == lastDissolveSeq &&
      listEquals(other.placements, placements);

  @override
  int get hashCode => Object.hash(
    bgId,
    bgBlur,
    bgTransition,
    lastDissolveEntityId,
    lastDissolveSeq,
    Object.hashAll(placements),
  );
}

/// 纯函数确定性舞台状态归约器（同时服务实时流式演出、回合落盘快照与历史点击回看）。
abstract final class TextStageVisualReducer {
  static TextStageBackdropAsset? findBackdrop(
    List<TextStageBackdropAsset> backdrops,
    String rawId,
  ) {
    final s = rawId.trim();
    if (s.isEmpty) return null;
    for (final b in backdrops) {
      if (b.matchesToken(s)) return b;
    }
    return null;
  }

  static TextStageEntity? findEntity(
    List<TextStageEntity> entities,
    String rawId,
  ) {
    final s = rawId.trim();
    if (s.isEmpty) return null;
    for (final e in entities) {
      if (e.matchesToken(s)) return e;
    }
    return null;
  }

  /// 应用背景图切换/清空/微虚化。
  static TextStageVisualSnapshot applyBackdrop(
    TextStageVisualSnapshot current, {
    String? id,
    TextStageBgTransition? transition,
    bool? blur,
    required List<TextStageBackdropAsset> backdrops,
  }) {
    final rawId = id?.trim();
    if (rawId != null && rawId.isNotEmpty) {
      final lower = rawId.toLowerCase();
      if (lower == 'none' || lower == 'clear' || lower == 'off') {
        return current.copyWith(
          bgId: '',
          bgBlur: false,
          bgTransition: transition ?? TextStageBgTransition.fade,
        );
      }
      final matched = findBackdrop(backdrops, rawId);
      if (matched == null) {
        // 未知背景 ID 静默忽略，保护当前背景
        return blur != null ? current.copyWith(bgBlur: blur) : current;
      }
      return current.copyWith(
        bgId: matched.id,
        bgBlur: blur ?? current.bgBlur,
        bgTransition: transition ?? TextStageBgTransition.fade,
      );
    }
    if (blur != null || transition != null) {
      return current.copyWith(
        bgBlur: blur ?? current.bgBlur,
        bgTransition: transition ?? current.bgTransition,
      );
    }
    return current;
  }

  /// 应用实体上台 / 换槽 / 切身体 / 切表情 / 镜像 / 动作 / 退场。
  static TextStageVisualSnapshot applyEntityCue(
    TextStageVisualSnapshot current, {
    required String rawId,
    String? pose,
    String? expr,
    TextStageSlot? slot,
    double? scale,
    bool? flip,
    String? glow,
    bool hasGlowAttr = false,
    TextStageSpriteStyle? style,
    TextStageBodyKine? kine,
    TextStageSpriteFx? fx,
    bool solo = false,
    bool isLeave = false,
    bool isClearAll = false,
    bool fromSay = false,
    int fxSeq = 0,
    required List<TextStageEntity> entities,
  }) {
    if (isClearAll ||
        (isLeave && rawId.trim().toLowerCase() == 'all')) {
      return current.copyWith(placements: const []);
    }

    final entity = findEntity(entities, rawId);
    if (entity == null) {
      // 未配置该视觉实体的角色或道具静默跳过，绝不破坏当前台上状态
      return current;
    }

    final list = List<TextStageEntityPlacement>.of(current.placements);
    final existingIdx = list.indexWhere((p) => p.entityId == entity.id);
    final existing = existingIdx >= 0 ? list[existingIdx] : null;

    if (isLeave) {
      if (existingIdx < 0) return current;
      final removed = list.removeAt(existingIdx);
      final dissolveLeave = fx == TextStageSpriteFx.dissolve;
      return current.copyWith(
        placements: List.unmodifiable(list),
        lastDissolveEntityId: dissolveLeave ? removed.entityId : '',
        lastDissolveSeq: dissolveLeave
            ? (fxSeq > 0 ? fxSeq : removed.orderSeq + 1)
            : 0,
      );
    }

    if (solo) {
      list.clear();
    } else if (existingIdx >= 0) {
      list.removeAt(existingIdx);
    }

    final nextSeq =
        list.fold<int>(
          existing?.orderSeq ?? 0,
          (maxSeq, p) => p.orderSeq > maxSeq ? p.orderSeq : maxSeq,
        ) +
        1;

    TextStageSlot resolveAutoSlot() {
      final occupied = {for (final p in list) p.slot};
      final candidates = switch (entity.kind) {
        TextStageEntityKind.giant => const [TextStageSlot.center],
        TextStageEntityKind.prop => const [
          TextStageSlot.rm,
          TextStageSlot.lm,
          TextStageSlot.rt,
          TextStageSlot.lt,
        ],
        TextStageEntityKind.person => const [
          TextStageSlot.lb,
          TextStageSlot.rb,
          TextStageSlot.lm,
          TextStageSlot.rm,
          TextStageSlot.lt,
          TextStageSlot.rt,
        ],
      };
      for (final candidate in candidates) {
        if (!occupied.contains(candidate)) return candidate;
      }
      return candidates.first;
    }

    final targetSlot =
        slot ?? existing?.slot ?? entity.defaultSlot ?? resolveAutoSlot();
    final resolvedPose = entity.layered
        ? entity.resolvePoseId(
            (pose != null && pose.trim().isNotEmpty)
                ? pose
                : existing?.poseId,
          )
        : '';
    final resolvedExpr = entity.resolveExprId(
      (expr != null && expr.trim().isNotEmpty) ? expr : existing?.exprId,
    );
    final resolvedScale =
        (scale ?? existing?.scale ?? entity.defaultScale)
            .clamp(0.4, 2.4)
            .toDouble();
    final resolvedFlip = flip ?? existing?.flip ?? entity.defaultFlip;
    final resolvedGlow = hasGlowAttr
        ? normalizeStageGlowToken(glow)
        : (existing?.glow ?? '');
    final resolvedStyle = style ?? existing?.style ?? TextStageSpriteStyle.none;
    final resolvedKine = kine ?? existing?.kine ?? TextStageBodyKine.none;
    final resolvedFx = fx ?? TextStageSpriteFx.none;
    final resolvedFxSeq = resolvedFx != TextStageSpriteFx.none
        ? (fxSeq > 0 ? fxSeq : nextSeq)
        : (existing?.fxSeq ?? 0);

    // 槽位冲突策略：
    // - lt / lm / rt / rm / center 严格 1 槽 1 实体（顶掉同槽旧实体）；
    // - lb / rb 左右下翼允许同侧最多 2 位（前景主讲 + 后景倾听景深错位）；
    //   若半屏巨物入驻或已满 2 位，顶掉同槽最旧的一位。
    if (!targetSlot.isBottom) {
      list.removeWhere((p) => p.slot == targetSlot);
    } else {
      final inSameWing = list
          .where((p) => p.slot == targetSlot)
          .toList(growable: false);
      if (inSameWing.length >= 2) {
        inSameWing.sort((a, b) => a.orderSeq.compareTo(b.orderSeq));
        final evictId = inSameWing.first.entityId;
        list.removeWhere((p) => p.entityId == evictId);
      }
    }

    // 仅当由 <say> 或显式聚焦触发时切说话焦点；道具/巨物或非对话入场不强抢主讲者高亮
    final shouldClaimSpeaking =
        fromSay || (entity.kind == TextStageEntityKind.person && solo);
    final updatedOthers = [
      for (final p in list)
        shouldClaimSpeaking ? p.copyWith(speaking: false) : p,
    ];

    updatedOthers.add(
      TextStageEntityPlacement(
        entityId: entity.id,
        poseId: resolvedPose,
        exprId: resolvedExpr,
        slot: targetSlot,
        scale: resolvedScale,
        flip: resolvedFlip,
        glow: resolvedGlow,
        style: resolvedStyle,
        kine: resolvedKine,
        speaking: shouldClaimSpeaking
            ? true
            : (existing?.speaking ?? false),
        orderSeq: nextSeq,
        fx: resolvedFx,
        fxSeq: resolvedFxSeq,
      ),
    );

    return current.copyWith(placements: List.unmodifiable(updatedOthers));
  }
}
