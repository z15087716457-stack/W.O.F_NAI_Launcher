/// 药丸编辑器数据模型（P0 原型）。
///
/// 与旧的段式 `PromptBlockDocument` 平行存在：底层是单个字符串，
/// 块实例 = 字符串中的 1 个私有区字符（U+E000 起），**字符本身即实例 ID**。
/// 手写不可变类（不走 freezed/build_runner），原型期减少再生成链路。
library;

import '../../../core/utils/prompt_translation_language.dart';
import '../../../core/utils/nai_prompt_syntax.dart';
import '../prompt_reading.dart';
import 'package:collection/collection.dart';
import 'package:uuid/uuid.dart';

part 'prompt_sections.dart';

/// 实例随机模式（P2.5）：固定 = 投影恒为块内容；随机抽取 = 投影为物化的
/// `currentRoll`（未锁定实例可在参数变更/手动骰子/生成入队后重抽）；
/// 顺序 = 同样物化 `currentRoll`，但从池头起按池序逐批推进（游标见
/// [PillInstance.sequenceCursor]），走完绕回——选择机制与随机正交。
enum PillRollMode { fixed, sequential, random }

/// 随机抽取的输出顺序：抽中序 / 按原序（质量词类块用后者）。
/// 仅随机模式消费；顺序模式天然按池序输出，不读此值。
enum PillRollOrder { drawn, original }

/// 块实例的随机参数集（P2.5，挂实例不挂块定义——同一块两实例可不同设置）。
///
/// 权重语义对齐 PromptCard Split-Beta：最小/最大/平均（=众数，0.1 步进、
/// -3.0~3.0）+ 左右离散（0~1，Beta(1, 12-11d) 距离分布）+ 软平衡
/// （整串均值向「平均」回拉 strength 比例）。离散预设（集中/均衡/发散）
/// 只是 UI 快捷写左右离散，不落库。
class PillInstanceSettings {
  const PillInstanceSettings({
    this.mode = PillRollMode.fixed,
    this.countMin = 1,
    this.countMax = 1,
    this.order = PillRollOrder.drawn,
    this.weightEnabled = false,
    this.weightMin = 0.1,
    this.weightMax = 2.0,
    this.weightAverage = 0.8,
    this.leftDispersion = 0.4,
    this.rightDispersion = 0.4,
    this.softBalance = true,
    this.softBalanceStrength = 1.0,
    this.triggerProbability = 1.0,
  });

  /// 固定模式默认实例（也是旧存档缺键时的兜底）。
  static const PillInstanceSettings fixedDefault = PillInstanceSettings();

  static const double weightFloor = -3.0;
  static const double weightCeiling = 3.0;

  final PillRollMode mode;
  final int countMin;
  final int countMax;
  final PillRollOrder order;
  final bool weightEnabled;
  final double weightMin;
  final double weightMax;
  final double weightAverage;
  final double leftDispersion;
  final double rightDispersion;
  final bool softBalance;
  final double softBalanceStrength;
  final double triggerProbability;

  bool get isRandom => mode == PillRollMode.random;

  /// 是否参与 roll 链路（骰子/锁定/自动重 roll/快照/guard/角标）。
  /// 顺序与随机两种抽取机制同走此门；固定模式除外。
  bool get hasRoll => mode != PillRollMode.fixed;

  PillInstanceSettings copyWith({
    PillRollMode? mode,
    int? countMin,
    int? countMax,
    PillRollOrder? order,
    bool? weightEnabled,
    double? weightMin,
    double? weightMax,
    double? weightAverage,
    double? leftDispersion,
    double? rightDispersion,
    bool? softBalance,
    double? softBalanceStrength,
    double? triggerProbability,
  }) {
    return PillInstanceSettings(
      mode: mode ?? this.mode,
      countMin: countMin ?? this.countMin,
      countMax: countMax ?? this.countMax,
      order: order ?? this.order,
      weightEnabled: weightEnabled ?? this.weightEnabled,
      weightMin: weightMin ?? this.weightMin,
      weightMax: weightMax ?? this.weightMax,
      weightAverage: weightAverage ?? this.weightAverage,
      leftDispersion: leftDispersion ?? this.leftDispersion,
      rightDispersion: rightDispersion ?? this.rightDispersion,
      softBalance: softBalance ?? this.softBalance,
      softBalanceStrength: softBalanceStrength ?? this.softBalanceStrength,
      triggerProbability: triggerProbability ?? this.triggerProbability,
    );
  }

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'countMin': countMin,
    'countMax': countMax,
    'order': order.name,
    'weightEnabled': weightEnabled,
    'weightMin': weightMin,
    'weightMax': weightMax,
    'weightAverage': weightAverage,
    'leftDispersion': leftDispersion,
    'rightDispersion': rightDispersion,
    'softBalance': softBalance,
    'softBalanceStrength': softBalanceStrength,
    'triggerProbability': triggerProbability,
  };

  /// 容错反序列化：缺键/越界一律落默认，旧存档零迁移。
  factory PillInstanceSettings.fromJson(Map<String, dynamic> json) {
    const defaults = fixedDefault;
    return PillInstanceSettings(
      mode: PillRollMode.values.asNameMap()[json['mode']] ?? defaults.mode,
      countMin: _intAt(json['countMin'], defaults.countMin).clamp(0, 9999),
      countMax: _intAt(json['countMax'], defaults.countMax).clamp(0, 9999),
      order: PillRollOrder.values.asNameMap()[json['order']] ?? defaults.order,
      weightEnabled: json['weightEnabled'] as bool? ?? defaults.weightEnabled,
      weightMin: _weightAt(json['weightMin'], defaults.weightMin),
      weightMax: _weightAt(json['weightMax'], defaults.weightMax),
      weightAverage: _weightAt(json['weightAverage'], defaults.weightAverage),
      leftDispersion: _unitAt(json['leftDispersion'], defaults.leftDispersion),
      rightDispersion: _unitAt(
        json['rightDispersion'],
        defaults.rightDispersion,
      ),
      softBalance: json['softBalance'] as bool? ?? defaults.softBalance,
      softBalanceStrength: _unitAt(
        json['softBalanceStrength'],
        defaults.softBalanceStrength,
      ),
      triggerProbability: _unitAt(
        json['triggerProbability'],
        defaults.triggerProbability,
      ),
    );
  }

  static int _intAt(Object? value, int fallback) =>
      value is num ? value.toInt() : fallback;

  static double _weightAt(Object? value, double fallback) {
    if (value is! num || !value.isFinite) return fallback;
    return value.toDouble().clamp(weightFloor, weightCeiling);
  }

  static double _unitAt(Object? value, double fallback) {
    if (value is! num || !value.isFinite) return fallback;
    return value.toDouble().clamp(0.0, 1.0);
  }

  @override
  bool operator ==(Object other) =>
      other is PillInstanceSettings &&
      other.mode == mode &&
      other.countMin == countMin &&
      other.countMax == countMax &&
      other.order == order &&
      other.weightEnabled == weightEnabled &&
      other.weightMin == weightMin &&
      other.weightMax == weightMax &&
      other.weightAverage == weightAverage &&
      other.leftDispersion == leftDispersion &&
      other.rightDispersion == rightDispersion &&
      other.softBalance == softBalance &&
      other.softBalanceStrength == softBalanceStrength &&
      other.triggerProbability == triggerProbability;

  @override
  int get hashCode => Object.hash(
    mode,
    countMin,
    countMax,
    order,
    weightEnabled,
    weightMin,
    weightMax,
    weightAverage,
    leftDispersion,
    rightDispersion,
    softBalance,
    softBalanceStrength,
    triggerProbability,
  );
}

/// Occurrence-local fixed content, persisted with the draft, not the library.
class PillTempContent {
  const PillTempContent({
    required this.content,
    this.negativeContent,
    required this.originalContent,
    this.originalNegativeContent,
    required this.editedAt,
    required this.editedBy,
    this.title,
    this.color,
    this.iconName,
    this.translations = const [],
    this.negativeTranslations = const [],
  });
  final String content;
  final String? negativeContent;
  final String originalContent;
  final String? originalNegativeContent;
  final DateTime editedAt;
  final String editedBy;

  /// Display fields for library-free temporary blocks (`blockId` empty).
  /// Library-backed temps keep using the library block's title/color/icon.
  /// [color] uses the `PromptBlock.color` format (`#AARRGGBB`), [iconName] the
  /// `PromptBlock.iconName` preset key. Old drafts omit these keys.
  final String? title;
  final String? color;
  final String? iconName;

  /// Reading-only blocks, in source order. Generation always uses [content].
  final List<TranslationPill> translations;
  final List<TranslationPill> negativeTranslations;

  /// Keep translations whose complete source still occurs after an edit.
  static List<TranslationPill> retainTranslations(
    String content,
    Iterable<TranslationPill> translations,
  ) {
    final result = <TranslationPill>[];
    var offset = 0;
    for (final translation in translations) {
      if (translation.source.isEmpty) continue;
      final start = content.indexOf(translation.source, offset);
      if (start < 0) continue;
      result.add(translation);
      offset = start + translation.source.length;
    }
    return List.unmodifiable(result);
  }

  String? get reading {
    if (translations.isEmpty) return null;
    final result = StringBuffer();
    var offset = 0;
    for (final translation in translations) {
      final start = content.indexOf(translation.source, offset);
      result
        ..write(content.substring(offset, start))
        ..write(translation.zh);
      offset = start + translation.source.length;
    }
    return (result..write(content.substring(offset))).toString();
  }

  Map<String, dynamic> toJson() => {
    'content': content,
    'negativeContent': negativeContent,
    'originalContent': originalContent,
    'originalNegativeContent': originalNegativeContent,
    'editedAt': editedAt.toIso8601String(),
    'editedBy': editedBy,
    if (title != null) 'title': title,
    if (color != null) 'color': color,
    if (iconName != null) 'iconName': iconName,
    if (translations.isNotEmpty)
      'translations': translations.map((t) => t.toJson()).toList(),
    if (negativeTranslations.isNotEmpty)
      'negativeTranslations': negativeTranslations
          .map((t) => t.toJson())
          .toList(),
  };
  factory PillTempContent.fromJson(Map<String, dynamic> json) =>
      PillTempContent(
        content: json['content'] as String,
        negativeContent: json['negativeContent'] as String?,
        originalContent: json['originalContent'] as String,
        originalNegativeContent: json['originalNegativeContent'] as String?,
        editedAt: DateTime.parse(json['editedAt'] as String),
        editedBy: json['editedBy'] as String,
        title: json['title'] as String?,
        color: json['color'] as String?,
        iconName: json['iconName'] as String?,
        translations: retainTranslations(
          json['content'] as String,
          (json['translations'] as List? ?? const []).map(
            (t) =>
                TranslationPill.fromJson(Map<String, dynamic>.from(t as Map)),
          ),
        ),
        negativeTranslations: retainTranslations(
          json['negativeContent'] as String? ?? '',
          (json['negativeTranslations'] as List? ?? const []).map(
            (t) =>
                TranslationPill.fromJson(Map<String, dynamic>.from(t as Map)),
          ),
        ),
      );
  @override
  bool operator ==(Object other) =>
      other is PillTempContent &&
      other.content == content &&
      other.negativeContent == negativeContent &&
      other.originalContent == originalContent &&
      other.originalNegativeContent == originalNegativeContent &&
      other.editedAt == editedAt &&
      other.editedBy == editedBy &&
      other.title == title &&
      other.color == color &&
      other.iconName == iconName &&
      const ListEquality<TranslationPill>().equals(
        other.translations,
        translations,
      ) &&
      const ListEquality<TranslationPill>().equals(
        other.negativeTranslations,
        negativeTranslations,
      );
  @override
  int get hashCode => Object.hash(
    content,
    negativeContent,
    originalContent,
    originalNegativeContent,
    editedAt,
    editedBy,
    title,
    color,
    iconName,
    Object.hashAll(translations),
    Object.hashAll(negativeTranslations),
  );
}

const _unchangedTemp = Object();

/// 单个块实例：引用库中的块 + 启用态 + 用户锁定 + 遗传开关 + 随机参数 + 物化 roll 结果。
class PillInstance {
  const PillInstance({
    required this.blockId,
    this.translation,
    this.temp,
    this.enabled = true,
    this.locked = false,
    this.evolutionEnabled = false,
    this.settings = PillInstanceSettings.fixedDefault,
    this.currentRoll,
    this.sequenceCursor = 0,
    this.lastRollCount,
    this.useNegativeContent = false,
    this.bundleId,
    this.rollScopeMask = 1,
  });

  final String blockId;

  /// Inline bilingual text. When present this instance is independent of the
  /// block library and always projects [TranslationPill.source].
  final TranslationPill? translation;
  final PillTempContent? temp;
  bool get temporary => temp != null;
  String? get tempProjection =>
      useNegativeContent ? temp?.negativeContent ?? '' : temp?.content;

  /// 同一块的负面部分。旧存档缺键时仍解析原有正文。
  final bool useNegativeContent;

  /// 同一次插入的正负实例共享 ID；旧实例为 null，各自独立。
  final String? bundleId;

  /// 正面=1、负面=2、双面=3；未选时归一化为正面。
  final int rollScopeMask;
  final bool enabled;

  /// 随机实例是否冻结当前 `currentRoll`；固定实例不使用此字段。
  /// 旧存档缺键时关闭。锁定对顺序模式同时冻结游标（内容与游标双冻结）。
  final bool locked;

  /// 是否把该实例作为画风探索深度轮的遗传块。
  /// 这是实例级开关，不改变普通投影或 roll 语义；旧存档缺键时关闭。
  final bool evolutionEnabled;
  final PillInstanceSettings settings;

  /// 随机模式下的物化提示词串：L1 卡显示 = 生成发送 = token 计数三者同源。
  /// null = 尚未 roll（投影前由工作区兜底物化，锁定实例除外）。
  final String? currentRoll;

  /// 顺序模式游标：下一次 roll 的起始原子下标（roll 时按 `cursor % 池长`
  /// 收敛，不提前写回）。只在触发概率通过、实例实际出场时推进，推进量
  /// = 实际抽取数；未触发/锁定/guard 期间不动——序列 = 实际看到的内容流。
  /// 固定与随机模式不读此值；旧存档缺键落 0。
  final int sequenceCursor;

  /// 顺序模式最近一次实际抽取的原子数（FEAT-46 步进用：当前批起点 =
  /// `sequenceCursor − lastRollCount`，由此 ← → 能以当前批为基准精确
  /// 回退/前进一个原子）。null = 尚未 roll 过或旧存档缺键，读取处兜底
  /// `settings.countMin`。仅顺序模式消费。
  final int? lastRollCount;

  PillInstance copyWith({
    String? blockId,
    TranslationPill? translation,
    bool clearTranslation = false,
    Object? temp = _unchangedTemp,
    bool? enabled,
    bool? locked,
    bool? evolutionEnabled,
    PillInstanceSettings? settings,
    String? currentRoll,
    int? sequenceCursor,
    int? lastRollCount,
    bool? useNegativeContent,
    String? bundleId,
    int? rollScopeMask,
  }) {
    return PillInstance(
      blockId: blockId ?? this.blockId,
      translation: clearTranslation ? null : translation ?? this.translation,
      temp: identical(temp, _unchangedTemp)
          ? this.temp
          : temp as PillTempContent?,
      enabled: enabled ?? this.enabled,
      locked: locked ?? this.locked,
      evolutionEnabled: evolutionEnabled ?? this.evolutionEnabled,
      settings: settings ?? this.settings,
      currentRoll: currentRoll ?? this.currentRoll,
      sequenceCursor: sequenceCursor ?? this.sequenceCursor,
      lastRollCount: lastRollCount ?? this.lastRollCount,
      useNegativeContent: useNegativeContent ?? this.useNegativeContent,
      bundleId: bundleId ?? this.bundleId,
      rollScopeMask: rollScopeMask ?? this.rollScopeMask,
    );
  }

  Map<String, dynamic> toJson() => {
    'blockId': blockId,
    if (translation != null) 'translation': translation!.toJson(),
    if (temp != null) ...{'temporary': true, 'temp': temp!.toJson()},
    if (useNegativeContent) 'useNegativeContent': true,
    if (bundleId != null) 'bundleId': bundleId,
    if (bundleId != null) 'rollScopeMask': rollScopeMask,
    'enabled': enabled,
    'locked': locked,
    'evolutionEnabled': evolutionEnabled,
    'settings': settings.toJson(),
    'sequenceCursor': sequenceCursor,
    if (currentRoll != null) 'currentRoll': currentRoll,
    if (lastRollCount != null) 'lastRollCount': lastRollCount,
  };

  factory PillInstance.fromJson(Map<String, dynamic> json) {
    final rawSettings = json['settings'];
    final rawCursor = json['sequenceCursor'];
    return PillInstance(
      blockId: json['blockId'] as String? ?? '',
      temp: json['temp'] is Map
          ? PillTempContent.fromJson(
              Map<String, dynamic>.from(json['temp'] as Map),
            )
          : null,
      translation: json['translation'] is Map
          ? TranslationPill.fromJson(
              Map<String, dynamic>.from(json['translation'] as Map),
            )
          : null,
      useNegativeContent: json['useNegativeContent'] as bool? ?? false,
      bundleId: json['bundleId'] as String?,
      rollScopeMask:
          json['rollScopeMask'] is int &&
              (json['rollScopeMask'] as int) >= 1 &&
              (json['rollScopeMask'] as int) <= 3
          ? json['rollScopeMask'] as int
          : 1,
      enabled: json['enabled'] as bool? ?? true,
      locked: json['locked'] as bool? ?? false,
      evolutionEnabled: json['evolutionEnabled'] as bool? ?? false,
      settings: rawSettings is Map
          ? PillInstanceSettings.fromJson(
              Map<String, dynamic>.from(rawSettings),
            )
          : PillInstanceSettings.fixedDefault,
      currentRoll: json['currentRoll'] as String?,
      sequenceCursor: rawCursor is num && rawCursor.toInt() > 0
          ? rawCursor.toInt()
          : 0,
      lastRollCount:
          json['lastRollCount'] is num &&
              (json['lastRollCount'] as num).toInt() > 0
          ? (json['lastRollCount'] as num).toInt()
          : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PillInstance &&
      other.blockId == blockId &&
      other.translation == translation &&
      other.temp == temp &&
      other.useNegativeContent == useNegativeContent &&
      other.bundleId == bundleId &&
      other.rollScopeMask == rollScopeMask &&
      other.enabled == enabled &&
      other.locked == locked &&
      other.evolutionEnabled == evolutionEnabled &&
      other.settings == settings &&
      other.currentRoll == currentRoll &&
      other.sequenceCursor == sequenceCursor &&
      other.lastRollCount == lastRollCount;

  @override
  int get hashCode => Object.hash(
    blockId,
    translation,
    temp,
    useNegativeContent,
    bundleId,
    rollScopeMask,
    enabled,
    locked,
    evolutionEnabled,
    settings,
    currentRoll,
    sequenceCursor,
    lastRollCount,
  );
}

/// Presentation metadata for a verified tag phrase inside a Chinese reading.
class TranslationTagMark {
  const TranslationTagMark({
    required this.start,
    required this.end,
    required this.tag,
    required this.iconId,
  });

  /// UTF-16 offsets into [TranslationPill.zh], never into generation text.
  final int start;
  final int end;
  final String tag;
  final String iconId;

  Map<String, dynamic> toJson() => {
    'start': start,
    'end': end,
    'tag': tag,
    'icon_id': iconId,
  };

  static TranslationTagMark? fromJson(Map<String, dynamic> json, int length) {
    final start = json['start'];
    final end = json['end'];
    final tag = json['tag'];
    final iconId = json['icon_id'];
    if (start is! int ||
        end is! int ||
        start < 0 ||
        end <= start ||
        end > length ||
        tag is! String ||
        tag.isEmpty ||
        iconId is! String ||
        iconId.isEmpty) {
      return null;
    }
    return TranslationTagMark(start: start, end: end, tag: tag, iconId: iconId);
  }

  @override
  bool operator ==(Object other) =>
      other is TranslationTagMark &&
      other.start == start &&
      other.end == end &&
      other.tag == tag &&
      other.iconId == iconId;

  @override
  int get hashCode => Object.hash(start, end, tag, iconId);
}

/// A reading aid; only [source] participates in image generation.
class TranslationPill {
  const TranslationPill({
    required this.source,
    required this.zh,
    this.marks = const [],
    this.showOriginal = false,
    this.needsReview = false,
    this.languageCode = 'zh',
    this.translationEdited = false,
  });

  final String source;
  final String zh;
  final List<TranslationTagMark> marks;
  final bool showOriginal;
  final bool needsReview;

  /// Legacy blocks without metadata contain Chinese readings.
  final String languageCode;

  /// A quiet edit record; it does not request source review.
  final bool translationEdited;

  TranslationPill copyWith({
    String? source,
    String? zh,
    List<TranslationTagMark>? marks,
    bool? showOriginal,
    bool? needsReview,
    String? languageCode,
    bool? translationEdited,
  }) => TranslationPill(
    source: source ?? this.source,
    zh: zh ?? this.zh,
    marks: marks ?? this.marks,
    showOriginal: showOriginal ?? this.showOriginal,
    needsReview: needsReview ?? this.needsReview,
    languageCode: languageCode ?? this.languageCode,
    translationEdited: translationEdited ?? this.translationEdited,
  );

  Map<String, dynamic> toJson() => {
    'source': source,
    'zh': zh,
    if (marks.isNotEmpty) 'marks': marks.map((mark) => mark.toJson()).toList(),
    if (showOriginal) 'showOriginal': true,
    if (needsReview) 'needsReview': true,
    if (languageCode != 'zh') 'languageCode': languageCode,
    if (translationEdited) 'translationEdited': true,
  };

  factory TranslationPill.fromJson(Map<String, dynamic> json) {
    final zh = json['zh'] as String? ?? '';
    final marks = <TranslationTagMark>[];
    if (json['marks'] case final List rawMarks) {
      for (final raw in rawMarks) {
        if (raw is! Map) continue;
        final mark = TranslationTagMark.fromJson(
          Map<String, dynamic>.from(raw),
          zh.length,
        );
        if (mark == null || (marks.isNotEmpty && mark.start < marks.last.end)) {
          continue;
        }
        marks.add(mark);
      }
    }
    return TranslationPill(
      source: json['source'] as String? ?? '',
      zh: zh,
      marks: List.unmodifiable(marks),
      showOriginal: json['showOriginal'] as bool? ?? false,
      needsReview: json['needsReview'] as bool? ?? false,
      languageCode: PromptTranslationLanguage.isCode(json['languageCode'])
          ? json['languageCode'] as String
          : 'zh',
      translationEdited: json['translationEdited'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TranslationPill &&
      other.source == source &&
      other.zh == zh &&
      _sameMarks(other.marks, marks) &&
      other.showOriginal == showOriginal &&
      other.needsReview == needsReview &&
      other.languageCode == languageCode &&
      other.translationEdited == translationEdited;

  @override
  int get hashCode => Object.hash(
    source,
    zh,
    Object.hashAll(marks),
    showOriginal,
    needsReview,
    languageCode,
    translationEdited,
  );

  static bool _sameMarks(
    List<TranslationTagMark> a,
    List<TranslationTagMark> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// 药丸工作区文档：文本（含标记字符）+ 实例表。
class PillDocument {
  const PillDocument({
    required this.text,
    required this.instances,
    this.sections = const [],
    this.readings = const [],
    this.readingsVisible = true,
  });

  factory PillDocument.empty() => const PillDocument(text: '', instances: {});

  /// 含块标记字符的原始文本。
  final String text;

  /// 标记字符 → 实例。键恒为单个字符（字符串）。
  final Map<String, PillInstance> instances;
  final List<PromptSection> sections;
  final List<PromptReading> readings;
  final bool readingsVisible;

  PillDocument copyWith({
    String? text,
    Map<String, PillInstance>? instances,
    List<PromptSection>? sections,
    List<PromptReading>? readings,
    bool? readingsVisible,
  }) {
    return PillDocument(
      text: text ?? this.text,
      instances: instances ?? this.instances,
      sections:
          sections ??
          PromptSection.rebase(this.sections, this.text, text ?? this.text),
      readings:
          readings ??
          PromptReading.rebase(this.readings, this.text, text ?? this.text),
      readingsVisible: readingsVisible ?? this.readingsVisible,
    );
  }

  Map<String, dynamic> toJson() => {
    'text': text,
    'instances': instances.map((key, value) => MapEntry(key, value.toJson())),
    if (sections.isNotEmpty)
      'sections': sections.map((s) => s.toJson()).toList(),
    if (readings.isNotEmpty)
      'readings': readings.map((r) => r.toJson()).toList(),
    if (!readingsVisible) 'readingsVisible': false,
  };

  factory PillDocument.fromJson(Map<String, dynamic> json) {
    final rawInstances = json['instances'];
    final instances = <String, PillInstance>{};
    if (rawInstances is Map) {
      for (final entry in rawInstances.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is String && key.length == 1 && value is Map) {
          instances[key] = PillInstance.fromJson(
            Map<String, dynamic>.from(value),
          );
        }
      }
    }
    final text = json['text'] as String? ?? '';
    final readings = <PromptReading>[];
    for (final raw
        in json['readings'] is List ? json['readings'] as List : const []) {
      if (raw is! Map) continue;
      final item = PromptReading.fromJson(Map<String, dynamic>.from(raw), text);
      if (item != null &&
          (readings.isEmpty || item.start >= readings.last.end)) {
        readings.add(item);
      }
    }
    return PillDocument(
      text: text,
      instances: instances,
      sections: PromptSection.decode(json['sections'], text),
      readings: List.unmodifiable(readings),
      readingsVisible: json['readingsVisible'] != false,
    );
  }

  @override
  bool operator ==(Object other) {
    if (other is! PillDocument ||
        other.text != text ||
        !const ListEquality<PromptSection>().equals(other.sections, sections) ||
        other.readingsVisible != readingsVisible ||
        !const ListEquality<PromptReading>().equals(other.readings, readings)) {
      return false;
    }
    if (other.instances.length != instances.length) return false;
    for (final entry in instances.entries) {
      if (other.instances[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    text,
    readingsVisible,
    Object.hashAll(sections),
    Object.hashAll(readings),
    Object.hashAll(
      instances.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
  );
}
