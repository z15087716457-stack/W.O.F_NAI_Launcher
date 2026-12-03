import 'dart:math' as math;

import '../../data/models/prompt_block/pill_document.dart';
import '../../data/models/style_explore/explore_run.dart';
import 'nai_weight_syntax.dart';
import 'pill_roll_engine.dart';

/// 进化节奏模式：控制发散探索与收口定型。
enum ExploreEvolutionMode {
  /// 发散探索：高交叉 + 较多换血注入 + 较大权重扰动 + 允许小幅增删画师。
  explore,

  /// 均衡进化（默认）：画师数量保持在父本/块范围，稳步收敛。
  balanced,

  /// 收口精调：0 注入、0 删除，锁定画师组合，仅微调权重配比。
  refine,
}

/// 深度迭代变异配置。默认值对齐 [ExploreEvolutionMode.balanced]：
/// 权重扰动区间 = 父权重 ± [weightAmplitude]（截断到 weightMin/Max）。
class ExploreMutationConfig {
  const ExploreMutationConfig({
    this.mode = ExploreEvolutionMode.balanced,
    this.weightPerturbProbability = 0.70,
    this.weightAmplitude = 0.30,
    this.assignWeightProbability = 0.25,
    this.assignWeightMode = 0.8,
    this.deleteProbability = 0.08,
    this.injectionRatio = 0.10,
    this.crossoverProbability = 0.55,
    this.weightMin = 0.1,
    this.weightMax = 2.0,
    this.dispersion = 0.5,
    this.maxAttempts = 240,
    this.minAtoms,
    this.maxAtoms,
    this.lengthDeltaAllowance = 0,
    this.replaceOnInject = true,
    this.pinnedGenes = const {},
    this.excludedGenes = const {},
    this.stripUnitWeight = true,
  });

  /// 按进化节奏构造配置，叠加目标块权重、长度范围及基因锁定/排除约束。
  factory ExploreMutationConfig.forMode(
    ExploreEvolutionMode mode, {
    double weightMin = 0.1,
    double weightMax = 2.0,
    double assignWeightMode = 0.8,
    double dispersion = 0.5,
    int? minAtoms,
    int? maxAtoms,
    Map<String, String> pinnedGenes = const {},
    Set<String> excludedGenes = const {},
  }) {
    return switch (mode) {
      ExploreEvolutionMode.explore => ExploreMutationConfig(
        mode: mode,
        weightPerturbProbability: 0.75,
        weightAmplitude: 0.40,
        assignWeightProbability: 0.35,
        assignWeightMode: assignWeightMode,
        deleteProbability: 0.12,
        injectionRatio: 0.25,
        crossoverProbability: 0.50,
        weightMin: weightMin,
        weightMax: weightMax,
        dispersion: dispersion,
        minAtoms: minAtoms,
        maxAtoms: maxAtoms,
        lengthDeltaAllowance: 1,
        replaceOnInject: true,
        pinnedGenes: pinnedGenes,
        excludedGenes: excludedGenes,
      ),
      ExploreEvolutionMode.balanced => ExploreMutationConfig(
        mode: mode,
        weightPerturbProbability: 0.70,
        weightAmplitude: 0.30,
        assignWeightProbability: 0.25,
        assignWeightMode: assignWeightMode,
        deleteProbability: 0.08,
        injectionRatio: 0.10,
        crossoverProbability: 0.55,
        weightMin: weightMin,
        weightMax: weightMax,
        dispersion: dispersion,
        minAtoms: minAtoms,
        maxAtoms: maxAtoms,
        lengthDeltaAllowance: 0,
        replaceOnInject: true,
        pinnedGenes: pinnedGenes,
        excludedGenes: excludedGenes,
      ),
      ExploreEvolutionMode.refine => ExploreMutationConfig(
        mode: mode,
        weightPerturbProbability: 0.85,
        weightAmplitude: 0.20,
        assignWeightProbability: 0.20,
        assignWeightMode: assignWeightMode,
        deleteProbability: 0.0,
        injectionRatio: 0.0,
        crossoverProbability: 0.25,
        weightMin: weightMin,
        weightMax: weightMax,
        dispersion: dispersion,
        minAtoms: minAtoms,
        maxAtoms: maxAtoms,
        lengthDeltaAllowance: 0,
        replaceOnInject: true,
        pinnedGenes: pinnedGenes,
        excludedGenes: excludedGenes,
      ),
    };
  }

  /// 当前进化节奏。
  final ExploreEvolutionMode mode;

  /// 每个带 `N::...::` 权重的原子被重采样的概率。
  final double weightPerturbProbability;

  /// 权重扰动区间半宽（Split-Beta 众数 = 父权重）。
  final double weightAmplitude;

  /// 无权重原子被赋予随机权重的概率。
  final double assignWeightProbability;

  /// 赋权时的采样众数。
  final double assignWeightMode;

  /// 每个非锁定原子被删除的概率（子代至少保留 [minAtoms] 或 1 个原子）。
  final double deleteProbability;

  /// 换血注入名额占比（0 表示完全不注入新画师）。
  final double injectionRatio;

  /// 注入之外的名额里，两父本交叉的比例（父本 ≥2 时生效）。
  final double crossoverProbability;

  /// 权重取值范围（扰动/赋权都截断到此区间并 0.1 离散化）。
  final double weightMin;
  final double weightMax;

  /// Split-Beta 左右离散度（0~1，越大越偏离众数）。
  final double dispersion;

  /// 每个名额的去重尝试上限（耗尽则放弃或回退其他算子，不静默重复）。
  final int maxAttempts;

  /// 可选子代原子数下限（通常来自目标随机块设置）。
  final int? minAtoms;

  /// 可选子代原子数上限（通常来自目标随机块与父本长度的护栏）。
  final int? maxAtoms;

  /// 允许交叉/注入相对父本长度上下浮动的原子数（均衡/收口为 0，发散为 1）。
  final int lengthDeltaAllowance;

  /// 注入时优先以 1 换 1 替换旧原子（防画师串无限变长）；仅当长度偏短时才追加。
  final bool replaceOnInject;

  /// 锁定的基因映射：`baseAtomKey -> 代表原子串`（下批子代必保留，不被删除或替换）。
  final Map<String, String> pinnedGenes;

  /// 排除的基因键集合（`baseAtomKey`）：从子代中剥离，且不从注入池中抽取。
  final Set<String> excludedGenes;

  /// 权重离散化后等于 1.0 时自动去掉 `1.0::...::` 外壳，保持提示词清爽。
  final bool stripUnitWeight;
}

/// 变异引擎输入父本。
class ExploreMutationParent {
  const ExploreMutationParent({
    required this.id,
    required this.text,
    this.preference = 1.0,
    this.sourceCandidateId,
  });

  /// 父本条 id（ExploreParent.id）。
  final String id;

  /// 父本串（roll 快照串或自定义串）。
  final String text;

  /// 兼容历史字段（已由选择育种基因频率替代，不再强制要求两两比较）。
  final double preference;

  /// 来源候选 id（子代 lineage.parentCandidateIds 用；自定义串为 null）。
  final String? sourceCandidateId;
}

/// 一个子代产物：变异串 + 实际操作 + 实际使用的父本。
class ExploreMutatedCandidate {
  const ExploreMutatedCandidate({
    required this.text,
    required this.operation,
    required this.parents,
  });

  final String text;

  /// mutation / crossover / injection（按实际操作登记）。
  final ExploreLineageOperation operation;
  final List<ExploreMutationParent> parents;
}

/// 深度迭代变异引擎：纯函数、零 Flutter 依赖，seeded [math.Random] 可复现。
///
/// 选择育种模型：
/// - 支持任意 `count >= 1`，不再强制 `count >= parents.length`，避免父本一多就把交叉吃光。
/// - 名额按比例分配给 **交叉**（共同基因显性保留 + 长度守恒）、**局部变异**（权重微调 +
///   适度删减）与 **换血注入**（替换旧画师为主，防止画师串无限拉长）。
/// - 尊重 `pinnedGenes`（必保基因）与 `excludedGenes`（排除基因）。
/// - 严格去重：产出集合内互不重复，也不与任何原父本串完全重复。
abstract final class ExploreMutationEngine {
  /// 带权重原子的解析：`N::内容::`（含 `.8::` / `1.::`，splitTopLevelAtoms 保证权重段完整）。
  static final RegExp _weightedAtom = RegExp(
    r'^([-+]?(?:\d+(?:\.\d*)?|\.\d+))::(.*)::$',
    dotAll: true,
  );

  /// 去掉外层权重包装后的规范化基础标签键（小写，用于交叉/注入/基因锁定判重）。
  static String baseAtomKey(String atom) {
    final trimmed = atom.trim();
    final match = _weightedAtom.firstMatch(trimmed);
    final inner = match == null ? trimmed : match.group(2)!.trim();
    return inner.toLowerCase();
  }

  /// 解析外层数值权重；无权重时返回 null。
  static double? parseAtomWeight(String atom) {
    final match = _weightedAtom.firstMatch(atom.trim());
    if (match == null) return null;
    return double.tryParse(match.group(1)!);
  }

  /// 提取外层权重内的原始内容（保留原始大小写）。
  static String atomContent(String atom) {
    final trimmed = atom.trim();
    final match = _weightedAtom.firstMatch(trimmed);
    return match == null ? trimmed : match.group(2)!.trim();
  }

  /// 生成一轮深度子代串。要求 `parents.isNotEmpty` 且 `count >= 1`；
  /// 返回数量可能少于 [count]（极小去重空间耗尽）。
  static List<ExploreMutatedCandidate> generateDeepCandidates({
    required List<ExploreMutationParent> parents,
    required int count,
    List<String> injectionPool = const [],
    ExploreMutationConfig config = const ExploreMutationConfig(),
    required math.Random rng,
  }) {
    if (parents.isEmpty) {
      throw ArgumentError.value(parents, 'parents', '深度迭代至少需要一个父本');
    }
    if (count < 1) {
      throw ArgumentError.value(count, 'count', '子代数至少为 1');
    }

    final excluded = {
      for (final key in config.excludedGenes) key.trim().toLowerCase(),
    }..remove('');
    final pinned = <String, String>{};
    for (final entry in config.pinnedGenes.entries) {
      final k = entry.key.trim().toLowerCase();
      final raw = entry.value.trim();
      if (k.isEmpty || raw.isEmpty || excluded.contains(k)) continue;
      pinned[k] = raw;
    }

    final parentAtoms = <String, List<String>>{
      for (final parent in parents)
        parent.id: PillRollEngine.splitTopLevelAtoms(parent.text),
    };

    // 注入池规范化：去空、剔除排除基因、按基础键去重（保序）。
    final pool = <String>[];
    final poolSeenKeys = <String>{};
    for (final raw in injectionPool) {
      final atom = raw.trim();
      if (atom.isEmpty) continue;
      final key = baseAtomKey(atom);
      if (key.isEmpty || excluded.contains(key)) continue;
      if (poolSeenKeys.add(key)) pool.add(atom);
    }

    final parentTexts = {
      for (final parent in parents) ...[
        parent.text.trim(),
        parentAtoms[parent.id]!.join(', '),
      ],
    };
    final seen = <String>{};
    final results = <ExploreMutatedCandidate>[];

    bool appendUnique(ExploreMutatedCandidate Function() factory) {
      for (var attempt = 0; attempt < config.maxAttempts; attempt++) {
        final candidate = factory();
        final text = candidate.text.trim();
        if (text.isEmpty) continue;
        if (parentTexts.contains(text) || !seen.add(text)) continue;
        results.add(candidate);
        return true;
      }
      return false;
    }

    final canCrossover =
        parents.length >= 2 && config.crossoverProbability > 0;
    final canInject = pool.isNotEmpty && config.injectionRatio > 0;

    var injectionSlots = 0;
    if (canInject) {
      if (count == 1) {
        injectionSlots = rng.nextDouble() < config.injectionRatio ? 1 : 0;
      } else {
        final rounded = (count * config.injectionRatio).round();
        final floor = config.injectionRatio >= 0.08 && count >= 5 ? 1 : 0;
        final cap = canCrossover && count >= 2 ? count - 1 : count;
        injectionSlots = math.min(cap, math.max(floor, rounded));
      }
    }
    final afterInjection = count - injectionSlots;
    var crossoverSlots = 0;
    if (canCrossover && afterInjection > 0) {
      final rounded = (afterInjection * config.crossoverProbability).round();
      final floor =
          afterInjection >= 2 && config.crossoverProbability >= 0.2 ? 1 : 0;
      crossoverSlots = math.min(afterInjection, math.max(floor, rounded));
    }
    final mutationSlots = afterInjection - crossoverSlots;

    final bag = _ParentBag(parents, rng);

    // 1. 交叉名额（优先于单父本变异，确保种群重组稳定生效）。
    var crossoverExhausted = !canCrossover;
    for (var i = 0; i < crossoverSlots && results.length < count; i++) {
      var filled = false;
      if (!crossoverExhausted) {
        filled = appendUnique(
          () => _crossover(
            parents,
            parentAtoms,
            bag,
            config,
            pinned,
            excluded,
            rng,
          ),
        );
        if (!filled) crossoverExhausted = true;
      }
      if (!filled) {
        appendUnique(() {
          final parent = bag.next();
          return _mutate(
            parent,
            parentAtoms[parent.id]!,
            config,
            pinned,
            excluded,
            rng,
          );
        });
      }
    }

    // 2. 换血注入名额（替换为主，保持画师串长度稳定）。
    var injectionExhausted = !canInject;
    for (var i = 0; i < injectionSlots && results.length < count; i++) {
      var filled = false;
      if (!injectionExhausted) {
        filled = appendUnique(() {
          final parent = bag.next();
          return _inject(
            parent,
            parentAtoms[parent.id]!,
            pool,
            config,
            pinned,
            excluded,
            rng,
          );
        });
        if (!filled) injectionExhausted = true;
      }
      if (!filled) {
        appendUnique(() {
          final parent = bag.next();
          return _mutate(
            parent,
            parentAtoms[parent.id]!,
            config,
            pinned,
            excluded,
            rng,
          );
        });
      }
    }

    // 3. 局部变异名额（以及补足前两步可能回退或未满的余量）。
    var mutationExhausted = false;
    while (results.length < count) {
      var filled = false;
      if (!mutationExhausted) {
        filled = appendUnique(() {
          final parent = bag.next();
          return _mutate(
            parent,
            parentAtoms[parent.id]!,
            config,
            pinned,
            excluded,
            rng,
          );
        });
        if (!filled) mutationExhausted = true;
      }
      if (!filled && !crossoverExhausted) {
        filled = appendUnique(
          () => _crossover(
            parents,
            parentAtoms,
            bag,
            config,
            pinned,
            excluded,
            rng,
          ),
        );
        if (!filled) crossoverExhausted = true;
      }
      if (!filled && !injectionExhausted) {
        filled = appendUnique(() {
          final parent = bag.next();
          return _inject(
            parent,
            parentAtoms[parent.id]!,
            pool,
            config,
            pinned,
            excluded,
            rng,
          );
        });
        if (!filled) injectionExhausted = true;
      }
      if (!filled) break;
    }

    // 保底顺序打散，让用户浏览子代网格时交叉/变异/注入自然交错分布。
    if (results.length > 1 && mutationSlots >= 0) {
      for (var i = results.length - 1; i > 0; i--) {
        final j = rng.nextInt(i + 1);
        final tmp = results[i];
        results[i] = results[j];
        results[j] = tmp;
      }
    }
    return results;
  }

  /// 过滤排除基因并按基础键保序去重。
  static List<String> _filterAtoms(List<String> atoms, Set<String> excluded) {
    final out = <String>[];
    final seen = <String>{};
    for (final raw in atoms) {
      final atom = raw.trim();
      if (atom.isEmpty) continue;
      final key = baseAtomKey(atom);
      if (key.isEmpty || excluded.contains(key)) continue;
      if (seen.add(key)) out.add(atom);
    }
    return out;
  }

  /// 确保所有锁定基因都存在于子代中（超长时优先替换非锁定原子，避免额外拉长）。
  static void _enforcePinned(
    List<String> atoms,
    Map<String, String> pinned,
    int? maxLen,
    math.Random rng,
  ) {
    if (pinned.isEmpty) return;
    final present = {for (final a in atoms) baseAtomKey(a)};
    for (final entry in pinned.entries) {
      if (present.contains(entry.key)) continue;
      final cap = maxLen != null ? math.max(maxLen, pinned.length) : null;
      if (cap != null && atoms.length >= cap) {
        final replaceable = [
          for (var i = 0; i < atoms.length; i++)
            if (!pinned.containsKey(baseAtomKey(atoms[i]))) i,
        ];
        if (replaceable.isNotEmpty) {
          final idx = replaceable[rng.nextInt(replaceable.length)];
          present.remove(baseAtomKey(atoms[idx]));
          atoms[idx] = entry.value;
          present.add(entry.key);
          continue;
        }
      }
      atoms.add(entry.value);
      present.add(entry.key);
    }
  }

  /// 局部变异：剥离排除基因 + 权重微调/赋权 + 可选删除非锁定冗余基因 + 保障锁定基因。
  static ExploreMutatedCandidate _mutate(
    ExploreMutationParent parent,
    List<String> rawAtoms,
    ExploreMutationConfig config,
    Map<String, String> pinned,
    Set<String> excluded,
    math.Random rng,
  ) {
    final atoms = _filterAtoms(rawAtoms, excluded);
    final source = atoms.isEmpty && pinned.isNotEmpty
        ? pinned.values.toList()
        : atoms;
    final minKeep = math.max(
      math.max(1, pinned.length),
      math.min(source.length, config.minAtoms ?? 1),
    );

    final kept = <String>[];
    var remaining = source.length;
    for (final atom in source) {
      final key = baseAtomKey(atom);
      final isPinned = pinned.containsKey(key);
      final canDelete =
          !isPinned &&
          config.deleteProbability > 0 &&
          (kept.length + remaining - 1) >= minKeep;
      remaining--;
      if (canDelete && rng.nextDouble() < config.deleteProbability) {
        continue;
      }
      kept.add(_perturbAtom(atom, config, rng));
    }
    if (kept.isEmpty && source.isNotEmpty) {
      kept.add(_perturbAtom(source[rng.nextInt(source.length)], config, rng));
    }
    _enforcePinned(kept, pinned, config.maxAtoms, rng);

    var text = kept.join(', ');
    final normalizedParent = rawAtoms.join(', ');
    // 若与父本完全一致，强制微调一处权重（带 0.1 步进避让，防止采样恰好落回原值）。
    if ((text == parent.text.trim() || text == normalizedParent) &&
        kept.isNotEmpty) {
      final index = rng.nextInt(kept.length);
      kept[index] = _forceChangeWeight(kept[index], config, rng);
      text = kept.join(', ');
    }
    return ExploreMutatedCandidate(
      text: text,
      operation: ExploreLineageOperation.mutation,
      parents: [parent],
    );
  }

  /// 单原子扰动：带权重的按概率重采样，无权重的按概率赋权。
  static String _perturbAtom(
    String atom,
    ExploreMutationConfig config,
    math.Random rng,
  ) {
    final match = _weightedAtom.firstMatch(atom);
    if (match != null) {
      if (rng.nextDouble() >= config.weightPerturbProbability) return atom;
      return _perturbWeightedAtom(match, config, rng);
    }
    if (rng.nextDouble() < config.assignWeightProbability) {
      return _assignWeight(atom, config, rng);
    }
    return atom;
  }

  /// 强制改写单原子权重，确保产出不同于原串。
  static String _forceChangeWeight(
    String atom,
    ExploreMutationConfig config,
    math.Random rng,
  ) {
    final match = _weightedAtom.firstMatch(atom);
    final candidate = match != null
        ? _perturbWeightedAtom(match, config, rng)
        : _assignWeight(atom, config, rng);
    if (candidate != atom) return candidate;

    final content = atomContent(atom);
    final currentWeight = parseAtomWeight(atom) ?? 1.0;
    final up = PillRollEngine.discretizeWeight(
      currentWeight + 0.1,
      config.weightMin,
      config.weightMax,
    );
    final down = PillRollEngine.discretizeWeight(
      currentWeight - 0.1,
      config.weightMin,
      config.weightMax,
    );
    final options = <String>[
      for (final w in [up, down])
        if ((w - currentWeight).abs() >= 0.05)
          _formatAtom(content, w, config.stripUnitWeight),
    ]..removeWhere((s) => s == atom);
    if (options.isNotEmpty) {
      return options[rng.nextInt(options.length)];
    }
    return candidate;
  }

  /// 权重扰动：以父权重为众数 Split-Beta 重采样，区间 = 父权重 ± 幅度
  /// （截断到 weightMin/Max），0.1 离散化；权重为 1.0 时自动去壳。
  static String _perturbWeightedAtom(
    Match match,
    ExploreMutationConfig config,
    math.Random rng,
  ) {
    final parentWeight = double.parse(
      match.group(1)!,
    ).clamp(config.weightMin, config.weightMax).toDouble();
    final content = match.group(2)!.trim();
    final lo = math.max(
      config.weightMin,
      parentWeight - config.weightAmplitude,
    );
    final hi = math.min(
      config.weightMax,
      parentWeight + config.weightAmplitude,
    );
    final sampled = PillRollEngine.sampleSplitBetaWeight(
      PillInstanceSettings(
        weightEnabled: true,
        weightMin: lo,
        weightMax: hi,
        weightAverage: parentWeight,
        leftDispersion: config.dispersion,
        rightDispersion: config.dispersion,
      ),
      rng,
    );
    final w = PillRollEngine.discretizeWeight(sampled, lo, hi);
    return _formatAtom(content, w, config.stripUnitWeight);
  }

  /// 给无权重原子赋随机权重（众数 = assignWeightMode）。
  static String _assignWeight(
    String atom,
    ExploreMutationConfig config,
    math.Random rng,
  ) {
    final sampled = PillRollEngine.sampleSplitBetaWeight(
      PillInstanceSettings(
        weightEnabled: true,
        weightMin: config.weightMin,
        weightMax: config.weightMax,
        weightAverage: config.assignWeightMode
            .clamp(config.weightMin, config.weightMax)
            .toDouble(),
        leftDispersion: config.dispersion,
        rightDispersion: config.dispersion,
      ),
      rng,
    );
    final w = PillRollEngine.discretizeWeight(
      sampled,
      config.weightMin,
      config.weightMax,
    );
    return _formatAtom(atom.trim(), w, config.stripUnitWeight);
  }

  static String _formatAtom(String content, double w, bool stripUnit) {
    if (stripUnit && (w - 1.0).abs() < 0.05) {
      return content;
    }
    return NaiWeightSyntax.wrap(w.toStringAsFixed(1), content);
  }

  /// 收敛式两父本交叉：
  /// - 共同基因（两父本皆有）显性高概率保留，并对权重做中值混合/微调；
  /// - 差异基因按长度护栏重组（默认落在 `[min(lenA, lenB), max(lenA, lenB)]` 内，
  ///   并受目标块 `minAtoms..maxAtoms` 约束），彻底消除交叉导致画师串越拼越长。
  static ExploreMutatedCandidate _crossover(
    List<ExploreMutationParent> parents,
    Map<String, List<String>> parentAtoms,
    _ParentBag bag,
    ExploreMutationConfig config,
    Map<String, String> pinned,
    Set<String> excluded,
    math.Random rng,
  ) {
    final (first, second) = bag.nextPair();
    final atomsA = _filterAtoms(parentAtoms[first.id]!, excluded);
    final atomsB = _filterAtoms(parentAtoms[second.id]!, excluded);

    final mapA = <String, String>{for (final a in atomsA) baseAtomKey(a): a};
    final mapB = <String, String>{for (final a in atomsB) baseAtomKey(a): a};
    final sharedKeys = <String>[
      for (final k in mapA.keys)
        if (mapB.containsKey(k)) k,
    ];
    final onlyA = <String>[
      for (final a in atomsA)
        if (!mapB.containsKey(baseAtomKey(a))) a,
    ];
    final onlyB = <String>[
      for (final a in atomsB)
        if (!mapA.containsKey(baseAtomKey(a))) a,
    ];

    final allKeys = <String>{...mapA.keys, ...mapB.keys, ...pinned.keys};
    if (allKeys.isEmpty) {
      return ExploreMutatedCandidate(
        text: first.text,
        operation: ExploreLineageOperation.crossover,
        parents: [first, second],
      );
    }

    final lenA = math.max(1, atomsA.length);
    final lenB = math.max(1, atomsB.length);
    var loLen = math.max(1, math.min(lenA, lenB) - config.lengthDeltaAllowance);
    var hiLen = math.max(loLen, math.max(lenA, lenB) + config.lengthDeltaAllowance);
    if (config.minAtoms != null) {
      loLen = math.max(loLen, config.minAtoms!);
    }
    if (config.maxAtoms != null) {
      hiLen = math.min(hiLen, math.max(config.maxAtoms!, pinned.length));
    }
    loLen = math.max(loLen, pinned.length);
    hiLen = math.min(hiLen, allKeys.length);
    loLen = math.min(loLen, hiLen);
    final targetLen = hiLen <= loLen
        ? math.max(1, hiLen)
        : loLen + rng.nextInt(hiLen - loLen + 1);

    final selected = <String, String>{};

    // 1. 锁定基因必保。
    for (final entry in pinned.entries) {
      final a = mapA[entry.key];
      final b = mapB[entry.key];
      if (a != null && b != null) {
        selected[entry.key] = _blendSharedAtom(a, b, config, rng);
      } else {
        selected[entry.key] = a ?? b ?? entry.value;
      }
    }

    // 2. 共同基因显性高概率保留（收口 100%，其余 90%），推动种群自然收敛。
    final keepSharedProb = config.mode == ExploreEvolutionMode.refine ? 1.0 : 0.90;
    final shuffledShared = [...sharedKeys];
    _shuffle(shuffledShared, rng);
    for (final key in shuffledShared) {
      if (selected.containsKey(key) || selected.length >= targetLen) continue;
      if (rng.nextDouble() <= keepSharedProb) {
        selected[key] = _blendSharedAtom(mapA[key]!, mapB[key]!, config, rng);
      }
    }

    // 3. 差异基因重组：若两侧皆有且剩余槽位 ≥2，保证各至少取 1 个。
    final poolA = [...onlyA];
    final poolB = [...onlyB];
    _shuffle(poolA, rng);
    _shuffle(poolB, rng);
    poolA.removeWhere((a) => selected.containsKey(baseAtomKey(a)));
    poolB.removeWhere((a) => selected.containsKey(baseAtomKey(a)));

    if (selected.length < targetLen && poolA.isNotEmpty && poolB.isNotEmpty) {
      final pickA = poolA.removeLast();
      selected[baseAtomKey(pickA)] = pickA;
      if (selected.length < targetLen) {
        final pickB = poolB.removeLast();
        selected[baseAtomKey(pickB)] = pickB;
      }
    }

    final remaining = <String>[
      ...poolA,
      ...poolB,
      for (final key in shuffledShared)
        if (!selected.containsKey(key))
          _blendSharedAtom(mapA[key]!, mapB[key]!, config, rng),
    ];
    _shuffle(remaining, rng);
    for (final atom in remaining) {
      if (selected.length >= targetLen) break;
      selected.putIfAbsent(baseAtomKey(atom), () => atom);
    }

    // 保序输出：先按 A 中顺序，再按 B 中顺序，最后补齐额外锁定基因。
    final ordered = <String>[];
    final emitted = <String>{};
    for (final a in atomsA) {
      final k = baseAtomKey(a);
      final chosen = selected[k];
      if (chosen != null && emitted.add(k)) ordered.add(chosen);
    }
    for (final b in atomsB) {
      final k = baseAtomKey(b);
      final chosen = selected[k];
      if (chosen != null && emitted.add(k)) ordered.add(chosen);
    }
    for (final entry in selected.entries) {
      if (emitted.add(entry.key)) ordered.add(entry.value);
    }

    var text = ordered.join(', ');
    if ((text == first.text.trim() || text == second.text.trim()) &&
        ordered.isNotEmpty) {
      final idx = rng.nextInt(ordered.length);
      ordered[idx] = _forceChangeWeight(ordered[idx], config, rng);
      text = ordered.join(', ');
    }

    return ExploreMutatedCandidate(
      text: text,
      operation: ExploreLineageOperation.crossover,
      parents: [first, second],
    );
  }

  /// 混合两父本共有的同一画师：取平均权重并带轻量 ±0.1 抖动，或随机取一方。
  static String _blendSharedAtom(
    String atomA,
    String atomB,
    ExploreMutationConfig config,
    math.Random rng,
  ) {
    final wA = parseAtomWeight(atomA);
    final wB = parseAtomWeight(atomB);
    if (wA == null && wB == null) {
      return rng.nextDouble() < config.assignWeightProbability * 0.5
          ? _assignWeight(atomA, config, rng)
          : atomA;
    }
    final effA = wA ?? 1.0;
    final effB = wB ?? 1.0;
    final content = atomContent(atomA);
    final avg = (effA + effB) / 2.0;
    final jitter = rng.nextBool() ? 0.0 : (rng.nextBool() ? 0.1 : -0.1);
    final w = PillRollEngine.discretizeWeight(
      (avg + jitter).clamp(config.weightMin, config.weightMax).toDouble(),
      config.weightMin,
      config.weightMax,
    );
    return _formatAtom(content, w, config.stripUnitWeight);
  }

  /// 换血注入：以「1 换 1 替换旧原子」为主，彻底防止画师串越注越长；
  /// 仅当父本原子数偏少（低于下限或全为锁定基因且未达上限）时才纯追加 1 个。
  static ExploreMutatedCandidate _inject(
    ExploreMutationParent parent,
    List<String> rawAtoms,
    List<String> pool,
    ExploreMutationConfig config,
    Map<String, String> pinned,
    Set<String> excluded,
    math.Random rng,
  ) {
    final atoms = _filterAtoms(rawAtoms, excluded);
    _enforcePinned(atoms, pinned, config.maxAtoms, rng);

    final existingBaseKeys = {for (final atom in atoms) baseAtomKey(atom)};
    final available = [
      for (final atom in pool)
        if (!existingBaseKeys.contains(baseAtomKey(atom)) &&
            !excluded.contains(baseAtomKey(atom)))
          atom,
    ];
    if (available.isEmpty) {
      return ExploreMutatedCandidate(
        text: parent.text,
        operation: ExploreLineageOperation.injection,
        parents: [parent],
      );
    }

    final incomingRaw = available[rng.nextInt(available.length)];
    final minLen = math.max(1, config.minAtoms ?? 2);
    final maxLen = config.maxAtoms != null
        ? math.max(config.maxAtoms!, pinned.length)
        : math.max(atoms.length + config.lengthDeltaAllowance, 2);
    final replaceable = [
      for (var i = 0; i < atoms.length; i++)
        if (!pinned.containsKey(baseAtomKey(atoms[i]))) i,
    ];

    final shouldReplace =
        config.replaceOnInject &&
        replaceable.isNotEmpty &&
        (atoms.length >= minLen || atoms.length >= maxLen);

    if (shouldReplace) {
      final idx = replaceable[rng.nextInt(replaceable.length)];
      final hadWeight = parseAtomWeight(atoms[idx]) != null;
      final incoming = hadWeight && rng.nextDouble() < 0.5
          ? _assignWeight(incomingRaw, config, rng)
          : incomingRaw;
      atoms[idx] = incoming;
    } else if (atoms.length < maxLen) {
      final incoming = rng.nextDouble() < config.assignWeightProbability
          ? _assignWeight(incomingRaw, config, rng)
          : incomingRaw;
      atoms.insert(rng.nextInt(atoms.length + 1), incoming);
    } else {
      return ExploreMutatedCandidate(
        text: parent.text,
        operation: ExploreLineageOperation.injection,
        parents: [parent],
      );
    }

    return ExploreMutatedCandidate(
      text: atoms.join(', '),
      operation: ExploreLineageOperation.injection,
      parents: [parent],
    );
  }

  static void _shuffle<T>(List<T> list, math.Random rng) {
    for (var i = list.length - 1; i > 0; i--) {
      final j = rng.nextInt(i + 1);
      final tmp = list[i];
      list[i] = list[j];
      list[j] = tmp;
    }
  }
}

/// 洗牌轮询抽父袋：保证父本被均衡使用且无最低出图数限制。
class _ParentBag {
  _ParentBag(this._parents, this._rng);

  final List<ExploreMutationParent> _parents;
  final math.Random _rng;
  final List<ExploreMutationParent> _queue = [];

  ExploreMutationParent next() {
    if (_queue.isEmpty) {
      _queue.addAll(_parents);
      ExploreMutationEngine._shuffle(_queue, _rng);
    }
    return _queue.removeLast();
  }

  (ExploreMutationParent, ExploreMutationParent) nextPair() {
    final first = next();
    final others = [
      for (final p in _parents)
        if (p.id != first.id) p,
    ];
    final second = others[_rng.nextInt(others.length)];
    return (first, second);
  }
}
