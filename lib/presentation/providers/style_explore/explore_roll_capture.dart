import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/pill_roll_engine.dart';
import '../../../data/models/prompt_block/pill_document.dart';
import '../../../data/models/style_explore/explore_run.dart';
import '../pill_workspace_provider.dart';
import '../prompt_block_library_provider.dart';

/// 唯一的“参与遗传/探索的动态块实例”判定口径。
///
/// 所有抓取、守卫、注入池和映射都复用此谓词，避免临时编辑实例（temporary）
/// 一边被选中为深度轮目标、另一边又被 DeepRoundRollGuard 跳过而导致整轮全挂。
bool isExploreGeneticInstance(PillInstance instance) =>
    !instance.temporary &&
    instance.enabled &&
    instance.settings.hasRoll &&
    instance.evolutionEnabled;

/// 按文档正文出现顺序返回所有有效遗传实例（正文非空时自动忽略孤立 key；
/// 正文为空时回退遍历 instances 以兼容纯实例测试夹具）。
Iterable<MapEntry<String, PillInstance>> exploreGeneticInstances(
  PillDocument document,
) sync* {
  if (document.text.isEmpty) {
    for (final entry in document.instances.entries) {
      if (isExploreGeneticInstance(entry.value)) {
        yield entry;
      }
    }
    return;
  }
  final yielded = <String>{};
  for (final unit in document.enabledText.codeUnits) {
    final marker = String.fromCharCode(unit);
    final instance = document.instances[marker];
    if (instance == null || !yielded.add(marker)) continue;
    if (isExploreGeneticInstance(instance)) {
      yield MapEntry(marker, instance);
    }
  }
}

/// 解析深度轮 override 的目标遗传实例 marker（纯函数）：
/// 优先文档中与 [blockId] 相同的启用遗传实例（父本来源实例；随机/顺序
/// 模式均可），找不到回退第一个启用遗传实例；都没有 → null（不允许深度轮）。
String? resolveExploreOverrideMarkerInDocument(
  PillDocument document, {
  String? blockId,
}) {
  String? first;
  for (final entry in exploreGeneticInstances(document)) {
    final instance = entry.value;
    first ??= entry.key;
    if (blockId != null && instance.blockId == blockId) return entry.key;
  }
  return first;
}

/// Ref 版 [resolveExploreOverrideMarkerInDocument]：读 main lane 当前文档。
String? resolveExploreOverrideMarker(Ref ref, {String? blockId}) {
  return resolveExploreOverrideMarkerInDocument(
    ref.read(pillWorkspaceProvider(PillScopes.main)).document,
    blockId: blockId,
  );
}

/// 提取候选的父本串（建家族/建分支用）：
/// 仅按正向（lane == 'pos'）遗传实例顺序合并 rolledText，避免双面块把负向
/// UC 词混进正面进化父本；无有效串时回退正向全文。
String exploreParentStringFor(ExploreCandidate candidate) {
  final snapshot = candidate.rollSnapshot;
  if (snapshot == null) return '';

  final atoms = <String>[];
  for (final instanceRoll in snapshot.instanceRolls) {
    if (instanceRoll.lane != 'pos') continue;
    final rolledText = instanceRoll.rolledText.trim();
    if (rolledText.isEmpty) continue;
    atoms.addAll(PillRollEngine.splitTopLevelAtoms(rolledText));
  }
  return atoms.isEmpty ? snapshot.positive : atoms.join(', ');
}

/// 解析父本集深度轮 override 的目标块 id：
/// 第一个带来源候选的父本，其 roll 快照第一个正向遗传实例的 blockId。
String? exploreTargetBlockIdForParentSet(
  ExploreRun run,
  ExploreParentSet parentSet,
) {
  for (final parent in parentSet.parents) {
    final sourceId = parent.sourceCandidateId;
    if (sourceId == null) continue;
    final rolls = run.candidateById(sourceId)?.rollSnapshot?.instanceRolls;
    if (rolls == null || rolls.isEmpty) continue;
    for (final roll in rolls) {
      if (roll.lane == 'pos') return roll.blockId;
    }
  }
  return null;
}

/// 组装深度轮注入池：优先读当前正向编辑区的活跃遗传实例（支持开 Run 后新启
/// 用进化或更换画师池），若当前区无遗传实例再回退 run.recipeSnapshot.positive。
/// 可选传入 [liveMainDocument] 以避免在 DeepRoundRollGuard 安装前提前物化工作区。
List<String> buildExploreInjectionPool(
  Ref ref,
  ExploreRun run, {
  PillDocument? liveMainDocument,
}) {
  final library = ref.read(promptBlockLibraryNotifierProvider).valueOrNull;
  final liveDoc =
      liveMainDocument ??
      (ref.exists(pillWorkspaceProvider(PillScopes.main))
          ? ref.read(pillWorkspaceProvider(PillScopes.main)).document
          : null);
  final liveGenetic = liveDoc == null
      ? const <MapEntry<String, PillInstance>>[]
      : exploreGeneticInstances(liveDoc).toList();
  final sourceEntries = liveGenetic.isNotEmpty
      ? liveGenetic
      : exploreGeneticInstances(run.recipeSnapshot.positive).toList();

  final pool = <String>[];
  final seen = <String>{};
  for (final entry in sourceEntries) {
    final instance = entry.value;
    final block = library?.blockById(instance.blockId);
    if (block == null) continue;
    final atoms = instance.useNegativeContent
        ? PillRollEngine.splitTopLevelAtoms(block.negativeContent)
        : block.atomsOrSplit;
    for (final atom in atoms) {
      if (seen.add(atom)) pool.add(atom);
    }
  }
  return pool;
}

/// 抓 main/negative 双 lane 当前投影 + 启用遗传实例（随机/顺序均可）的
/// roll 明细。
///
/// lane 合并后探索变量就是主 lane的随机/顺序遗传实例：runner 批量生成与
/// 探索页手动单张登记共用同一份抓取逻辑。投影是同步现值（roll 后
/// 立即可读，不经 generationParams 的 microtask 回写——红线）。
ExploreRollSnapshot captureExploreRollSnapshot(Ref ref) {
  final library = ref.read(promptBlockLibraryNotifierProvider).valueOrNull;
  final positive = ref.read(pillWorkspaceProvider(PillScopes.main));
  final negative = ref.read(pillWorkspaceProvider(PillScopes.negative));
  return ExploreRollSnapshot(
    positive: positive.projection,
    negative: negative.projection,
    instanceRolls: [
      ..._laneInstanceRolls(
        'pos',
        positive,
        ref.read(pillWorkspaceProvider(PillScopes.main).notifier),
        library,
      ),
      ..._laneInstanceRolls(
        'neg',
        negative,
        ref.read(pillWorkspaceProvider(PillScopes.negative).notifier),
        library,
      ),
    ],
  );
}

List<ExploreInstanceRoll> _laneInstanceRolls(
  String lane,
  PillWorkspaceState workspace,
  PillWorkspaceNotifier notifier,
  PromptBlockLibraryState? library,
) {
  return [
    for (final entry in exploreGeneticInstances(workspace.document))
      ExploreInstanceRoll(
        lane: lane,
        marker: entry.key,
        blockId: entry.value.blockId,
        blockTitle: library?.blockById(entry.value.blockId)?.title ?? '',
        rolledText: notifier.effectiveRollFor(entry.key) ?? '',
      ),
  ];
}
