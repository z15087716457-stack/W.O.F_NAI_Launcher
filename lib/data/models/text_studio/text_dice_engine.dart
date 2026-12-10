import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'text_pixel_icons_data.dart';

/// 待投掷检定卡的 1 常驻 + 6 场景特化演出形态。
enum TextRollCheckStyle {
  /// 默认常驻 · 方案 A：桌游命运签（宽 316px 竖排仪式卡）
  plaque,

  /// 方案 E：命运刻度轨（可视化胜率标尺 + 游标滑行刹停）
  horizon,

  /// 方案 F：晶印双翼（中央八角棱晶 + 左右无框铭文翼，适合开锁/破阵/解封）
  crest,

  /// 方案 G：点阵命运票根（双联半圆缺口虚线撕票 + 盖章落地）
  ticket,

  /// 方案 H：机械滚筒视窗（3D 景深数字滚轮 + 实体拨杆，适合赌场/开锁/破解）
  tumbler,

  /// 方案 I：命运轮盘（环形胜率弧 + 物理阻尼指针）
  wheel,

  /// 方案 J：东方灵签（竹签筒摇签微颤 + 发光竹签弹出落吉凶朱印）
  lot;

  static TextRollCheckStyle fromName(String? raw) =>
      switch ((raw ?? '').trim().toLowerCase()) {
        'horizon' || 'ruler' || 'scale' => TextRollCheckStyle.horizon,
        'crest' || 'seal' || 'lock' => TextRollCheckStyle.crest,
        'ticket' || 'slip' || 'stub' => TextRollCheckStyle.ticket,
        'tumbler' || 'slot' || 'drum' || 'reel' => TextRollCheckStyle.tumbler,
        'wheel' || 'roulette' || 'dial' => TextRollCheckStyle.wheel,
        'lot' || 'bamboo' || 'divination' || 'fortune' => TextRollCheckStyle.lot,
        _ => TextRollCheckStyle.plaque,
      };
}

/// 骰子检定的胜负结算口径（完全不写死规则书，任选通用原语）。
enum TextRollCompareMode {
  gte,
  gt,
  lte,
  lt,
  tiered,
  pool,
  raw;

  static TextRollCompareMode fromName(String? raw) =>
      switch ((raw ?? '').trim().toLowerCase()) {
        'gt' => TextRollCompareMode.gt,
        'lte' => TextRollCompareMode.lte,
        'lt' => TextRollCompareMode.lt,
        'tiered' || 'pbta' => TextRollCompareMode.tiered,
        'pool' => TextRollCompareMode.pool,
        'raw' || 'none' => TextRollCompareMode.raw,
        _ => TextRollCompareMode.gte,
      };
}

/// 检定结算等级。
enum TextRollVerdict {
  critSuccess,
  extremeSuccess,
  hardSuccess,
  success,
  partialSuccess,
  failure,
  critFailure,
  raw;

  bool get isPass =>
      this == TextRollVerdict.critSuccess ||
      this == TextRollVerdict.extremeSuccess ||
      this == TextRollVerdict.hardSuccess ||
      this == TextRollVerdict.success ||
      this == TextRollVerdict.partialSuccess;

  bool get isCritical =>
      this == TextRollVerdict.critSuccess ||
      this == TextRollVerdict.critFailure ||
      this == TextRollVerdict.extremeSuccess;

  static TextRollVerdict fromName(String? raw) =>
      switch ((raw ?? '').trim()) {
        'critSuccess' => TextRollVerdict.critSuccess,
        'extremeSuccess' => TextRollVerdict.extremeSuccess,
        'hardSuccess' => TextRollVerdict.hardSuccess,
        'success' => TextRollVerdict.success,
        'partialSuccess' => TextRollVerdict.partialSuccess,
        'failure' => TextRollVerdict.failure,
        'critFailure' => TextRollVerdict.critFailure,
        _ => TextRollVerdict.raw,
      };
}

/// 单项情境加减修正（例如 `+3 万能撬锁器`、`-1 潮湿打滑`）。
@immutable
class TextDiceModifier {
  const TextDiceModifier({required this.label, required this.value});

  final String label;
  final int value;

  Map<String, dynamic> toJson() => {'label': label, 'value': value};

  factory TextDiceModifier.fromJson(Map<String, dynamic> json) =>
      TextDiceModifier(
        label: (json['label'] as String? ?? '').trim(),
        value: (json['value'] as num?)?.toInt() ?? 0,
      );
}

/// GM 发起的待玩家亲手掷骰的交互检定（持久化于故事上，刷新或重开不丢）。
@immutable
class TextPendingRollCheck {
  const TextPendingRollCheck({
    required this.id,
    required this.label,
    required this.expr,
    this.style = TextRollCheckStyle.plaque,
    this.compare = TextRollCompareMode.gte,
    this.dc,
    this.partialDc,
    this.cocTiers = false,
    this.critSuccess,
    this.critFail,
    this.modifiers = const [],
    this.icon = 'dice',
    this.tone = 'accent',
    required this.createdAt,
  });

  final String id;
  final String label;
  final String expr;
  final TextRollCheckStyle style;
  final TextRollCompareMode compare;
  final int? dc;
  final int? partialDc;
  final bool cocTiers;
  final int? critSuccess;
  final int? critFail;
  final List<TextDiceModifier> modifiers;
  final String icon;
  final String tone;
  final DateTime createdAt;

  String get effectiveIcon => resolveTextPixelIconKey(icon, fallback: 'dice');

  int get modifierSum => modifiers.fold<int>(0, (s, m) => s + m.value);

  bool get isExtreme {
    final target = dc;
    if (target != null && target.abs() >= 999) return true;
    final parsed = TextDiceEngine.parse(expr);
    return parsed.count >= 1000 || parsed.sides >= 1000;
  }

  /// 供 `horizon`（命运刻度轨）与 `wheel`（命运轮盘）使用的解析/正态近似胜率 `[0.0, 1.0]`。
  double get estimatedWinProbability =>
      TextDiceEngine.estimateWinProbability(this);

  /// 供 `horizon` 刻度轨使用的门槛线相对位置 `[0.04, 0.985]`。
  double get horizonThresholdFraction =>
      TextDiceEngine.estimateHorizonThresholdFraction(this);

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'expr': expr,
    if (style != TextRollCheckStyle.plaque) 'style': style.name,
    'compare': compare.name,
    if (dc != null) 'dc': dc,
    if (partialDc != null) 'partialDc': partialDc,
    if (cocTiers) 'cocTiers': true,
    if (critSuccess != null) 'critSuccess': critSuccess,
    if (critFail != null) 'critFail': critFail,
    if (modifiers.isNotEmpty)
      'modifiers': modifiers.map((m) => m.toJson()).toList(),
    if (icon.trim().isNotEmpty) 'icon': icon.trim(),
    if (tone.trim().isNotEmpty) 'tone': tone.trim(),
    'createdAt': createdAt.toIso8601String(),
  };

  factory TextPendingRollCheck.fromJson(Map<String, dynamic> json) =>
      TextPendingRollCheck(
        id: (json['id'] as String? ?? '').trim(),
        label: (json['label'] as String? ?? '').trim(),
        expr: (json['expr'] as String? ?? '1d20').trim(),
        style: TextRollCheckStyle.fromName(json['style'] as String?),
        compare: TextRollCompareMode.fromName(json['compare'] as String?),
        dc: (json['dc'] as num?)?.toInt(),
        partialDc: (json['partialDc'] as num?)?.toInt(),
        cocTiers: json['cocTiers'] == true,
        critSuccess: (json['critSuccess'] as num?)?.toInt(),
        critFail: (json['critFail'] as num?)?.toInt(),
        modifiers: List.unmodifiable(
          ((json['modifiers'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(TextDiceModifier.fromJson)
              .where((m) => m.label.isNotEmpty || m.value != 0),
        ),
        icon: resolveTextPixelIconKey(
          json['icon'] as String?,
          fallback: 'dice',
        ),
        tone: _normalizeRollTone(json['tone'] as String?),
        createdAt:
            DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
            DateTime.now(),
      );
}

/// 不可篡改的真实掷骰结算结果（挂接于画布段落块上方，支持点击展开明细）。
@immutable
class TextRollCheckResult {
  const TextRollCheckResult({
    required this.id,
    required this.label,
    required this.expr,
    this.style = TextRollCheckStyle.plaque,
    required this.compare,
    this.dc,
    this.partialDc,
    this.modifiers = const [],
    this.exprConstant = 0,
    required this.rawSum,
    required this.total,
    this.rolls,
    this.kept,
    this.keepMode,
    this.poolOp,
    this.poolThreshold,
    required this.diceCount,
    required this.diceSides,
    this.deterministicOne = false,
    this.approxLarge = false,
    required this.verdict,
    this.icon = 'dice',
    this.tone = 'accent',
    this.isAuto = false,
    this.hidden = false,
    required this.createdAt,
  });

  final String id;
  final String label;
  final String expr;
  final TextRollCheckStyle style;
  final TextRollCompareMode compare;
  final int? dc;
  final int? partialDc;
  final List<TextDiceModifier> modifiers;
  final int exprConstant;
  final int rawSum;
  final int total;
  final List<int>? rolls;
  final List<int>? kept;
  final String? keepMode; // 'kh' | 'kl'
  final String? poolOp; // '>=' | '<='
  final int? poolThreshold;
  final int diceCount;
  final int diceSides;
  final bool deterministicOne;
  final bool approxLarge;
  final TextRollVerdict verdict;
  final String icon;
  final String tone;
  final bool isAuto;
  final bool hidden;
  final DateTime createdAt;

  String get effectiveIcon => resolveTextPixelIconKey(icon, fallback: 'dice');

  /// 送回给 GM 模型的机器可读摘要（清晰无歧义）。
  String toModelSummary() {
    final buf = StringBuffer();
    buf.write('$label ($expr');
    if (modifiers.isNotEmpty) {
      final modStr = modifiers
          .map((m) => '${m.value >= 0 ? '+' : ''}${m.value} ${m.label}')
          .join(', ');
      buf.write(' | mods: $modStr');
    }
    buf.write(') => total=$total');
    if (dc != null && compare != TextRollCompareMode.raw) {
      buf.write(' vs ${compare.name} $dc');
    }
    buf.write(' [${verdict.name}]');
    if (rolls != null && rolls!.isNotEmpty) {
      buf.write(' rolls=[${rolls!.join(',')}]');
      if (kept != null && keepMode != null) {
        buf.write(' kept=[${kept!.join(',')}]');
      }
    } else if (deterministicOne) {
      buf.write(' (${diceCount}x1 deterministic)');
    } else if (approxLarge) {
      buf.write(' (${diceCount}d$diceSides O(1) secure normal sample)');
    }
    return buf.toString();
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'expr': expr,
    if (style != TextRollCheckStyle.plaque) 'style': style.name,
    'compare': compare.name,
    if (dc != null) 'dc': dc,
    if (partialDc != null) 'partialDc': partialDc,
    if (modifiers.isNotEmpty)
      'modifiers': modifiers.map((m) => m.toJson()).toList(),
    if (exprConstant != 0) 'exprConstant': exprConstant,
    'rawSum': rawSum,
    'total': total,
    if (rolls != null) 'rolls': rolls,
    if (kept != null) 'kept': kept,
    if (keepMode != null) 'keepMode': keepMode,
    if (poolOp != null) 'poolOp': poolOp,
    if (poolThreshold != null) 'poolThreshold': poolThreshold,
    'diceCount': diceCount,
    'diceSides': diceSides,
    if (deterministicOne) 'deterministicOne': true,
    if (approxLarge) 'approxLarge': true,
    'verdict': verdict.name,
    if (icon.trim().isNotEmpty) 'icon': icon.trim(),
    if (tone.trim().isNotEmpty) 'tone': tone.trim(),
    if (isAuto) 'isAuto': true,
    if (hidden) 'hidden': true,
    'createdAt': createdAt.toIso8601String(),
  };

  factory TextRollCheckResult.fromJson(Map<String, dynamic> json) =>
      TextRollCheckResult(
        id: (json['id'] as String? ?? '').trim(),
        label: (json['label'] as String? ?? '').trim(),
        expr: (json['expr'] as String? ?? '1d20').trim(),
        style: TextRollCheckStyle.fromName(json['style'] as String?),
        compare: TextRollCompareMode.fromName(json['compare'] as String?),
        dc: (json['dc'] as num?)?.toInt(),
        partialDc: (json['partialDc'] as num?)?.toInt(),
        modifiers: List.unmodifiable(
          ((json['modifiers'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(TextDiceModifier.fromJson),
        ),
        exprConstant: (json['exprConstant'] as num?)?.toInt() ?? 0,
        rawSum: (json['rawSum'] as num?)?.toInt() ?? 0,
        total: (json['total'] as num?)?.toInt() ?? 0,
        rolls: json['rolls'] is List
            ? List.unmodifiable(
                (json['rolls'] as List).map((e) => (e as num).toInt()),
              )
            : null,
        kept: json['kept'] is List
            ? List.unmodifiable(
                (json['kept'] as List).map((e) => (e as num).toInt()),
              )
            : null,
        keepMode: json['keepMode'] as String?,
        poolOp: json['poolOp'] as String?,
        poolThreshold: (json['poolThreshold'] as num?)?.toInt(),
        diceCount: (json['diceCount'] as num?)?.toInt() ?? 1,
        diceSides: (json['diceSides'] as num?)?.toInt() ?? 20,
        deterministicOne: json['deterministicOne'] == true,
        approxLarge: json['approxLarge'] == true,
        verdict: TextRollVerdict.fromName(json['verdict'] as String?),
        icon: resolveTextPixelIconKey(
          json['icon'] as String?,
          fallback: 'dice',
        ),
        tone: _normalizeRollTone(json['tone'] as String?),
        isAuto: json['isAuto'] == true,
        hidden: json['hidden'] == true,
        createdAt:
            DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
            DateTime.now(),
      );
}

/// 解析后的规范化骰式结构。
@immutable
class ParsedDiceExpr {
  const ParsedDiceExpr({
    required this.count,
    required this.sides,
    this.keepMode,
    this.keepCount,
    this.poolOp,
    this.poolThreshold,
    this.constant = 0,
  });

  final int count;
  final int sides;
  final String? keepMode; // 'kh' | 'kl'
  final int? keepCount;
  final String? poolOp; // '>=' | '<='
  final int? poolThreshold;
  final int constant;

  bool get isPool => poolOp != null && poolThreshold != null;
}

/// 客户端无上限 O(1) 真随机骰子引擎（默认使用 `Random.secure()`）。
class TextDiceEngine {
  TextDiceEngine._();

  static const int _exactRollThreshold = 100;

  static final RegExp _poolRe = RegExp(
    r'^(\d+)d(\d+)(>=|<=)(\d+)([+-]\d+)?$',
    caseSensitive: false,
  );
  static final RegExp _stdRe = RegExp(
    r'^(\d*)d(\d+)(?:(kh|kl)(\d+))?([+-]\d+)?$',
    caseSensitive: false,
  );

  /// 解析任意 `NdM`、`NdMkhK`/`klK`、`NdM>=T`/`<=T` 与尾部常数加减；不人为限制上限。
  static ParsedDiceExpr parse(String rawExpr) {
    final cleaned = rawExpr.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final poolMatch = _poolRe.firstMatch(cleaned);
    if (poolMatch != null) {
      final n = math.max(1, int.tryParse(poolMatch.group(1)!) ?? 1);
      final s = math.max(1, int.tryParse(poolMatch.group(2)!) ?? 6);
      final op = poolMatch.group(3)!;
      final thr = int.tryParse(poolMatch.group(4)!) ?? s;
      final c = int.tryParse(poolMatch.group(5) ?? '0') ?? 0;
      return ParsedDiceExpr(
        count: n,
        sides: s,
        poolOp: op,
        poolThreshold: thr,
        constant: c,
      );
    }

    final stdMatch = _stdRe.firstMatch(cleaned);
    if (stdMatch != null) {
      final rawN = stdMatch.group(1) ?? '';
      final n = rawN.isEmpty ? 1 : math.max(1, int.tryParse(rawN) ?? 1);
      final s = math.max(1, int.tryParse(stdMatch.group(2)!) ?? 20);
      final km = stdMatch.group(3);
      final kcRaw = stdMatch.group(4);
      final kc = kcRaw == null
          ? null
          : (int.tryParse(kcRaw) ?? 1).clamp(1, n);
      final c = int.tryParse(stdMatch.group(5) ?? '0') ?? 0;
      return ParsedDiceExpr(
        count: n,
        sides: s,
        keepMode: km,
        keepCount: kc,
        constant: c,
      );
    }

    // 兜底：纯整数视为恒定点数，非法串回退 1d20
    final flat = int.tryParse(cleaned);
    if (flat != null) {
      return ParsedDiceExpr(count: 1, sides: 1, constant: flat - 1);
    }
    return const ParsedDiceExpr(count: 1, sides: 20);
  }

  /// 执行一次不可篡改的真随机检定。
  static TextRollCheckResult evaluate(
    TextPendingRollCheck check, {
    bool isAuto = false,
    bool hidden = false,
    math.Random? random,
    DateTime? now,
  }) {
    final rng = random ?? math.Random.secure();
    final parsed = parse(check.expr);
    final modSum = check.modifierSum + parsed.constant;

    var rawSum = 0;
    List<int>? rolls;
    List<int>? kept;
    var deterministicOne = false;
    var approxLarge = false;

    if (parsed.isPool) {
      final n = parsed.count;
      final s = parsed.sides;
      final thr = parsed.poolThreshold!;
      final isGte = parsed.poolOp == '>=';
      if (n <= _exactRollThreshold) {
        final list = List<int>.generate(n, (_) => _nextIntRange(rng, 1, s));
        rolls = List.unmodifiable(list);
        rawSum = list.where((v) => isGte ? v >= thr : v <= thr).length;
      } else {
        final p = isGte
            ? ((s - thr + 1) / s).clamp(0.0, 1.0)
            : (thr / s).clamp(0.0, 1.0);
        final mean = n * p;
        final std = math.sqrt(n * p * (1.0 - p));
        final z = _sampleStandardNormal(rng);
        rawSum = (mean + z * std).round().clamp(0, n);
        approxLarge = true;
      }
    } else if (parsed.sides == 1) {
      rawSum = parsed.keepMode != null ? (parsed.keepCount ?? 1) : parsed.count;
      deterministicOne = true;
    } else if (parsed.count <= _exactRollThreshold) {
      final list = List<int>.generate(
        parsed.count,
        (_) => _nextIntRange(rng, 1, parsed.sides),
      );
      rolls = List.unmodifiable(list);
      if (parsed.keepMode == 'kh') {
        final sorted = [...list]..sort((a, b) => b.compareTo(a));
        final k = (parsed.keepCount ?? 1).clamp(1, list.length);
        kept = List.unmodifiable(sorted.take(k));
        rawSum = kept.fold<int>(0, (a, b) => a + b);
      } else if (parsed.keepMode == 'kl') {
        final sorted = [...list]..sort((a, b) => a.compareTo(b));
        final k = (parsed.keepCount ?? 1).clamp(1, list.length);
        kept = List.unmodifiable(sorted.take(k));
        rawSum = kept.fold<int>(0, (a, b) => a + b);
      } else {
        kept = rolls;
        rawSum = list.fold<int>(0, (a, b) => a + b);
      }
    } else {
      // 超大颗数（如 10000d6）：O(1) Box-Muller 精确正态采样并钳位到理论上下界 [N, N*M]
      final n = parsed.count;
      final s = parsed.sides;
      final mean = n * (s + 1.0) / 2.0;
      final variance = n * (s.toDouble() * s.toDouble() - 1.0) / 12.0;
      final std = math.sqrt(math.max(0.0, variance));
      final z = _sampleStandardNormal(rng);
      final sampled = (mean + z * std).round();
      final minVal = n;
      final maxVal = _safeMul(n, s);
      rawSum = sampled.clamp(minVal, maxVal);
      approxLarge = true;
    }

    final total = rawSum + modSum;
    final verdict = _judgeVerdict(
      check: check,
      parsed: parsed,
      rawSum: rawSum,
      total: total,
      kept: kept,
    );

    return TextRollCheckResult(
      id: check.id,
      label: check.label,
      expr: check.expr,
      style: check.style,
      compare: check.compare,
      dc: check.dc,
      partialDc: check.partialDc,
      modifiers: check.modifiers,
      exprConstant: parsed.constant,
      rawSum: rawSum,
      total: total,
      rolls: rolls,
      kept: kept,
      keepMode: parsed.keepMode,
      poolOp: parsed.poolOp,
      poolThreshold: parsed.poolThreshold,
      diceCount: parsed.count,
      diceSides: parsed.sides,
      deterministicOne: deterministicOne,
      approxLarge: approxLarge,
      verdict: verdict,
      icon: check.effectiveIcon,
      tone: check.tone,
      isAuto: isAuto,
      hidden: hidden,
      createdAt: now ?? DateTime.now(),
    );
  }

  static TextRollVerdict _judgeVerdict({
    required TextPendingRollCheck check,
    required ParsedDiceExpr parsed,
    required int rawSum,
    required int total,
    required List<int>? kept,
  }) {
    final effectiveCompare = parsed.isPool
        ? TextRollCompareMode.pool
        : check.compare;
    if (effectiveCompare == TextRollCompareMode.raw) {
      return TextRollVerdict.raw;
    }

    final dc = check.dc;
    if (effectiveCompare == TextRollCompareMode.tiered) {
      final full = dc ?? 10;
      final partial = check.partialDc ?? 7;
      if (total >= full) return TextRollVerdict.critSuccess;
      if (total >= partial) return TextRollVerdict.partialSuccess;
      return TextRollVerdict.failure;
    }

    if (effectiveCompare == TextRollCompareMode.pool) {
      final target = dc ?? 1;
      if (total >= target + 2) return TextRollVerdict.critSuccess;
      if (total >= target) return TextRollVerdict.success;
      if (total <= 0) return TextRollVerdict.critFailure;
      return TextRollVerdict.failure;
    }

    // 自然大成功 / 大失败检查（仅单骰或保留单骰的明确自然面）
    final singleDie =
        kept != null && kept.length == 1 ? kept.first : (parsed.count == 1 ? rawSum : null);

    if (effectiveCompare == TextRollCompareMode.lte ||
        effectiveCompare == TextRollCompareMode.lt) {
      final target = dc ?? 50;
      final critS = check.critSuccess ?? (parsed.sides == 100 ? 1 : null);
      final critF = check.critFail ?? (parsed.sides == 100 ? 96 : null);
      final pass = effectiveCompare == TextRollCompareMode.lte
          ? total <= target
          : total < target;
      if (singleDie != null && critS != null && singleDie <= critS && pass) {
        return TextRollVerdict.critSuccess;
      }
      if (singleDie != null && critF != null && singleDie >= critF && !pass) {
        return TextRollVerdict.critFailure;
      }
      if (!pass) return TextRollVerdict.failure;
      if (check.cocTiers && target > 0) {
        if (total <= target ~/ 5) return TextRollVerdict.extremeSuccess;
        if (total <= target ~/ 2) return TextRollVerdict.hardSuccess;
      }
      return TextRollVerdict.success;
    }

    // 默认 gte / gt
    final target = dc ?? 10;
    final critS = check.critSuccess ?? (parsed.sides == 20 ? 20 : null);
    final critF = check.critFail ?? (parsed.sides == 20 ? 1 : null);
    final pass = effectiveCompare == TextRollCompareMode.gte
        ? total >= target
        : total > target;

    if (singleDie != null && critS != null && singleDie >= critS) {
      // 若 DC 远超单骰理论极限（如 DC 99999999 的不可抗力演出），尊重数学失败而非强行自然 20 破防
      if (pass || target <= parsed.sides + check.modifierSum + parsed.constant + 10) {
        return TextRollVerdict.critSuccess;
      }
    }
    if (singleDie != null && critF != null && singleDie <= critF && !pass) {
      return TextRollVerdict.critFailure;
    }
    return pass ? TextRollVerdict.success : TextRollVerdict.failure;
  }

  /// 估算当前检定的成功概率 `[0.0, 1.0]`，供刻度轨与命轮精确展示。
  static double estimateWinProbability(TextPendingRollCheck check) {
    final parsed = parse(check.expr);
    final compare = parsed.isPool ? TextRollCompareMode.pool : check.compare;
    if (compare == TextRollCompareMode.raw) return 1.0;

    final mod = check.modifierSum + parsed.constant;
    final dc = check.dc ?? (compare == TextRollCompareMode.tiered ? 10 : 10);
    final target = compare == TextRollCompareMode.tiered
        ? (check.partialDc ?? 7)
        : dc;

    if (parsed.isPool) {
      final n = parsed.count;
      final s = parsed.sides;
      final thr = parsed.poolThreshold!;
      final p = parsed.poolOp == '>='
          ? ((s - thr + 1) / s).clamp(0.0, 1.0)
          : (thr / s).clamp(0.0, 1.0);
      final need = target - mod;
      if (need <= 0) return 1.0;
      if (need > n) return 0.0;
      final mean = n * p;
      final std = math.sqrt(math.max(1e-9, n * p * (1.0 - p)));
      return (1.0 - _normalCdf((need - 0.5 - mean) / std)).clamp(0.0, 1.0);
    }

    if (parsed.sides == 1) {
      final val =
          (parsed.keepMode != null ? (parsed.keepCount ?? 1) : parsed.count) +
          mod;
      final pass = switch (compare) {
        TextRollCompareMode.gte || TextRollCompareMode.tiered => val >= target,
        TextRollCompareMode.gt => val > target,
        TextRollCompareMode.lte => val <= target,
        TextRollCompareMode.lt => val < target,
        _ => true,
      };
      return pass ? 1.0 : 0.0;
    }

    // 精确解析：单骰 / 2dMkh1 / 2dMkl1
    if (parsed.count == 1 ||
        (parsed.count == 2 &&
            (parsed.keepMode == 'kh' || parsed.keepMode == 'kl') &&
            (parsed.keepCount ?? 1) == 1)) {
      final s = parsed.sides.toDouble();
      double probRawLe(int k) {
        if (k < 1) return 0.0;
        if (k >= parsed.sides) return 1.0;
        final p = k / s;
        if (parsed.count == 1) return p;
        if (parsed.keepMode == 'kh') return p * p;
        // kl1: P(min <= k) = 1 - ((s - k) / s)^2
        final q = (s - k) / s;
        return 1.0 - q * q;
      }

      final k = target - mod;
      return switch (compare) {
        TextRollCompareMode.lte => probRawLe(k),
        TextRollCompareMode.lt => probRawLe(k - 1),
        TextRollCompareMode.gte || TextRollCompareMode.tiered =>
          (1.0 - probRawLe(k - 1)).clamp(0.0, 1.0),
        TextRollCompareMode.gt => (1.0 - probRawLe(k)).clamp(0.0, 1.0),
        _ => 0.5,
      };
    }

    // 精确枚举：2dM（如 2d6）
    if (parsed.count == 2 && parsed.keepMode == null && parsed.sides <= 100) {
      final s = parsed.sides;
      var wins = 0;
      final totalPairs = s * s;
      for (var a = 1; a <= s; a++) {
        for (var b = 1; b <= s; b++) {
          final v = a + b + mod;
          final ok = switch (compare) {
            TextRollCompareMode.lte => v <= target,
            TextRollCompareMode.lt => v < target,
            TextRollCompareMode.gt => v > target,
            _ => v >= target,
          };
          if (ok) wins++;
        }
      }
      return (wins / totalPairs).clamp(0.0, 1.0);
    }

    // 通用正态近似
    final n = parsed.count.toDouble();
    final s = parsed.sides.toDouble();
    final mean = n * (s + 1.0) / 2.0 + mod;
    final std = math.sqrt(math.max(1e-9, n * (s * s - 1.0) / 12.0));
    return switch (compare) {
      TextRollCompareMode.lte => _normalCdf((target + 0.5 - mean) / std),
      TextRollCompareMode.lt => _normalCdf((target - 0.5 - mean) / std),
      TextRollCompareMode.gt => 1.0 - _normalCdf((target + 0.5 - mean) / std),
      _ => 1.0 - _normalCdf((target - 0.5 - mean) / std),
    }.clamp(0.0, 1.0);
  }

  /// 返回 `horizon` 刻度轨门槛线位置 `[0.04, 0.985]`（lte 左侧成功、gte 右侧成功）。
  static double estimateHorizonThresholdFraction(TextPendingRollCheck check) {
    final p = estimateWinProbability(check);
    final isLte =
        check.compare == TextRollCompareMode.lte ||
        check.compare == TextRollCompareMode.lt;
    if (isLte) {
      return p.clamp(0.02, 0.98);
    }
    return (1.0 - p).clamp(0.02, 0.985);
  }

  static int _nextIntRange(math.Random rng, int min, int max) {
    if (max <= min) return min;
    final span = max - min + 1;
    // Dart Random.nextInt 上限 2^32；对超大面数使用 64 位双段无偏采样
    if (span <= 0xFFFFFFFF) {
      return min + rng.nextInt(span);
    }
    final hi = rng.nextInt(0x7FFFFFFF);
    final lo = rng.nextInt(0xFFFFFFFF);
    final combined = ((hi.toUnsigned(64) << 32) | lo.toUnsigned(64)).abs();
    return min + (combined % span);
  }

  static double _sampleStandardNormal(math.Random rng) {
    final u1 = math.max(1e-12, rng.nextDouble());
    final u2 = rng.nextDouble();
    return math.sqrt(-2.0 * math.log(u1)) * math.cos(2.0 * math.pi * u2);
  }

  static double _normalCdf(double z) {
    if (z <= -8.0) return 0.0;
    if (z >= 8.0) return 1.0;
    return 0.5 * (1.0 + _erf(z / math.sqrt2));
  }

  // Abramowitz & Stegun 7.1.26 误差函数近似（最大误差 < 1.5e-7）
  static double _erf(double x) {
    final sign = x < 0 ? -1.0 : 1.0;
    final ax = x.abs();
    const p = 0.3275911;
    const a1 = 0.254829592;
    const a2 = -0.284496736;
    const a3 = 1.421413741;
    const a4 = -1.453152027;
    const a5 = 1.061405429;
    final t = 1.0 / (1.0 + p * ax);
    final y =
        1.0 -
        (((((a5 * t + a4) * t + a3) * t + a2) * t + a1) * t) *
            math.exp(-ax * ax);
    return sign * y;
  }

  static int _safeMul(int a, int b) {
    const maxSafe = 0x1FFFFFFFFFFFFF; // 2^53 - 1
    if (a == 0 || b == 0) return 0;
    if (a > maxSafe ~/ b) return maxSafe;
    return a * b;
  }
}

String _normalizeRollTone(String? raw) {
  final s = (raw ?? '').trim();
  if (s.isEmpty) return 'accent';
  final lower = s.toLowerCase();
  const valid = {'accent', 'warn', 'danger', 'mystic', 'emerald', 'muted'};
  if (valid.contains(lower)) return lower;
  if (RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(s)) return s.toUpperCase();
  if (RegExp(r'^#[0-9A-Fa-f]{3}$').hasMatch(s)) {
    return '#${s[1]}${s[1]}${s[2]}${s[2]}${s[3]}${s[3]}'.toUpperCase();
  }
  return 'accent';
}
