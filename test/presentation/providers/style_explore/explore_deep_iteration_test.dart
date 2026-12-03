import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/style_explore_run_storage.dart';
import 'package:nai_launcher/data/models/prompt_block/pill_document.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block.dart';
import 'package:nai_launcher/data/models/style_explore/explore_run.dart';
import 'package:nai_launcher/data/services/explore_run_image_store.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/style_explore/explore_roll_capture.dart';
import 'package:nai_launcher/presentation/providers/style_explore/explore_run_provider.dart';

class _FakeLibraryNotifier extends PromptBlockLibraryNotifier {
  _FakeLibraryNotifier(this.blocks);

  final List<PromptBlock> blocks;

  @override
  Future<PromptBlockLibraryState> build() async =>
      PromptBlockLibraryState(blocks: blocks, folders: const []);
}

final _captureExploreRollSnapshotProvider = Provider<ExploreRollSnapshot>(
  (ref) => captureExploreRollSnapshot(ref),
);

void main() {
  late Directory hiveDirectory;
  late StyleExploreRunStorage runStorage;

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp(
      'explore_deep_iteration_test_',
    );
    Hive.init(hiveDirectory.path);
    await Hive.openBox(StorageKeys.settingsBox);
    await Hive.openBox<String>(StorageKeys.promptWorkspaceStateBox);
    runStorage = StyleExploreRunStorage();
    await runStorage.init();
  });

  setUp(() async {
    await runStorage.clear();
    await Hive.box(StorageKeys.settingsBox).clear();
    await Hive.box<String>(StorageKeys.promptWorkspaceStateBox).clear();
    PillWorkspaceNotifier.rng = Random();
  });

  tearDownAll(() async {
    await runStorage.close();
    await Hive.close();
    if (await hiveDirectory.exists()) {
      await hiveDirectory.delete(recursive: true);
    }
  });

  ExploreParamsSnapshot snapshot() => const ExploreParamsSnapshot(
    model: 'nai-diffusion-4-5-full',
    width: 832,
    height: 1216,
    steps: 28,
    scale: 5.0,
    sampler: 'k_euler_ancestral',
    seed: -1,
    ucPreset: 0,
    qualityToggle: true,
    smea: false,
    smeaDyn: false,
    cfgRescale: 0,
    noiseSchedule: 'karras',
    varietyPlus: false,
    decrisp: false,
  );

  ProviderContainer container({List<PromptBlock> blocks = const []}) {
    final c = ProviderContainer(
      overrides: [
        styleExploreRunStorageProvider.overrideWithValue(runStorage),
        exploreRunImageStoreProvider.overrideWithValue(
          ExploreRunImageStore(rootPathResolver: () async => null),
        ),
        promptBlockLibraryNotifierProvider.overrideWith(
          () => _FakeLibraryNotifier(blocks),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<ExploreRun> createRun(ProviderContainer c) {
    return c
        .read(exploreRunListNotifierProvider.notifier)
        .create(
          name: '深度任务',
          recipeSnapshot: const ExploreRecipeSnapshot(
            positive: PillDocument(text: 'pos', instances: {}),
            negative: PillDocument(text: 'neg', instances: {}),
          ),
          paramsSnapshot: snapshot(),
          targetCount: 3,
        );
  }

  Future<ExploreRun> reload(ProviderContainer c, String runId) async {
    return (await c.read(
      exploreRunListNotifierProvider.future,
    )).runById(runId)!;
  }

  ExploreCandidate doneCandidate(
    String id,
    String roundId, {
    String? mutatedText,
    int generation = 2,
  }) {
    return ExploreCandidate(
      id: id,
      roundId: roundId,
      generation: const ExploreCandidateGeneration(
        status: ExploreCandidateGenerationStatus.done,
        filePath: '/tmp/x.png',
        seed: 1,
      ),
      lineage: ExploreLineage(
        operation: ExploreLineageOperation.mutation,
        generation: generation,
        mutatedText: mutatedText,
      ),
    );
  }

  /// 家族种子数据：root 父本集（gen1）+ 深度轮（gen2，三个完成候选）。
  Future<ExploreRun> seedFamilyRun(
    ProviderContainer c, {
    List<ExploreCandidate>? deepCandidates,
    ExploreRoundStatus deepRoundStatus = ExploreRoundStatus.generated,
  }) async {
    final created = await createRun(c);
    const rootSet = ExploreParentSet(
      id: 'ps-1',
      familyId: 'fam-1',
      generation: 1,
      status: ExploreParentSetStatus.active,
      parents: [
        ExploreParent(
          id: 'rp-1',
          sourceCandidateId: 'src-1',
          artistString: 'root:a',
          preference: 1.5,
        ),
        ExploreParent(id: 'rp-2', artistString: 'root:b'),
      ],
    );
    final family = ExploreFamily(
      id: 'fam-1',
      name: '家族甲',
      createdAt: DateTime.utc(2026, 9, 1),
      rootParentSetId: 'ps-1',
      activeParentSetId: 'ps-1',
    );
    final deepRound = ExploreRound(
      id: 'dr-1',
      number: 1,
      phase: ExploreRoundPhase.deep,
      status: deepRoundStatus,
      createdAt: DateTime.utc(2026, 9, 1),
      targetCount: 3,
      candidateIds: const ['c-1', 'c-2', 'c-3'],
      familyId: 'fam-1',
      parentSetId: 'ps-1',
      generation: 2,
    );
    final candidates =
        deepCandidates ??
        [
          doneCandidate('c-1', 'dr-1', mutatedText: 'mut:a'),
          doneCandidate('c-2', 'dr-1', mutatedText: 'mut:b'),
          doneCandidate('c-3', 'dr-1', mutatedText: 'mut:c'),
        ];
    return c
        .read(exploreRunListNotifierProvider.notifier)
        .overwrite(
          created.copyWith(
            status: ExploreRunStatus.generated,
            parentSets: [rootSet],
            families: [family],
            rounds: [deepRound],
            candidates: candidates,
          ),
        );
  }

  group('exploreParentStringFor（父本串提取）', () {
    test('仅合并正向遗传实例，负向 UC 块不混入正面父本', () {
      const candidate = ExploreCandidate(
        id: 'c',
        roundId: 'r',
        rollSnapshot: ExploreRollSnapshot(
          positive: 'full positive',
          negative: 'neg',
          instanceRolls: [
            ExploreInstanceRoll(
              lane: 'pos',
              marker: 'pos-1',
              blockId: 'b-1',
              blockTitle: '个人池',
              rolledText: '  artist:a, artist:b  ',
            ),
            ExploreInstanceRoll(
              lane: 'pos',
              marker: 'pos-2',
              blockId: 'b-2',
              blockTitle: '精品池',
              rolledText: 'artist:c',
            ),
            ExploreInstanceRoll(
              lane: 'neg',
              marker: 'neg-1',
              blockId: 'b-3',
              blockTitle: '负向池',
              rolledText: 'bad hands, ugly',
            ),
          ],
        ),
        lineage: ExploreLineage(operation: ExploreLineageOperation.basicRoll),
      );

      expect(
        exploreParentStringFor(candidate),
        'artist:a, artist:b, artist:c',
      );
    });

    test('保留单实例旧输出并保护权重串内部逗号', () {
      const single = ExploreCandidate(
        id: 'single',
        roundId: 'r',
        rollSnapshot: ExploreRollSnapshot(
          positive: 'full positive',
          negative: 'neg',
          instanceRolls: [
            ExploreInstanceRoll(
              lane: 'pos',
              marker: 'm',
              blockId: 'b-1',
              blockTitle: '池',
              rolledText: 'rolled text',
            ),
          ],
        ),
        lineage: ExploreLineage(operation: ExploreLineageOperation.basicRoll),
      );
      expect(exploreParentStringFor(single), 'rolled text');

      const weighted = ExploreCandidate(
        id: 'weighted',
        roundId: 'r',
        rollSnapshot: ExploreRollSnapshot(
          positive: 'full positive',
          negative: 'neg',
          instanceRolls: [
            ExploreInstanceRoll(
              lane: 'pos',
              marker: 'm',
              blockId: 'b-1',
              blockTitle: '池',
              rolledText: '0.7::artist:a, 1girl::',
            ),
            ExploreInstanceRoll(
              lane: 'pos',
              marker: 'm-2',
              blockId: 'b-2',
              blockTitle: '池 2',
              rolledText: 'artist:b',
            ),
          ],
        ),
        lineage: ExploreLineage(operation: ExploreLineageOperation.basicRoll),
      );
      expect(
        exploreParentStringFor(weighted),
        '0.7::artist:a, 1girl::, artist:b',
      );
    });

    test('过滤空实例和空原子，全部为空时回退正向全文', () {
      const emptyRoll = ExploreCandidate(
        id: 'empty',
        roundId: 'r',
        rollSnapshot: ExploreRollSnapshot(
          positive: 'full positive',
          negative: 'neg',
          instanceRolls: [
            ExploreInstanceRoll(
              lane: 'pos',
              marker: 'm-1',
              blockId: 'b-1',
              blockTitle: '池',
              rolledText: '  ',
            ),
            ExploreInstanceRoll(
              lane: 'pos',
              marker: 'm-2',
              blockId: 'b-2',
              blockTitle: '池 2',
              rolledText: ' ,  ',
            ),
            ExploreInstanceRoll(
              lane: 'pos',
              marker: 'm-3',
              blockId: 'b-3',
              blockTitle: '池 3',
              rolledText: ' artist:a , ',
            ),
            ExploreInstanceRoll(
              lane: 'neg',
              marker: 'm-4',
              blockId: 'b-4',
              blockTitle: '负向池',
              rolledText: 'lowres',
            ),
          ],
        ),
        lineage: ExploreLineage(operation: ExploreLineageOperation.basicRoll),
      );
      expect(exploreParentStringFor(emptyRoll), 'artist:a');

      const noRolls = ExploreCandidate(
        id: 'no-rolls',
        roundId: 'r',
        rollSnapshot: ExploreRollSnapshot(
          positive: 'full positive',
          negative: 'neg',
        ),
        lineage: ExploreLineage(operation: ExploreLineageOperation.basicRoll),
      );
      expect(exploreParentStringFor(noRolls), 'full positive');

      const noSnapshot = ExploreCandidate(
        id: 'no-snapshot',
        roundId: 'r',
        lineage: ExploreLineage(operation: ExploreLineageOperation.basicRoll),
      );
      expect(exploreParentStringFor(noSnapshot), '');
    });
  });

  group('createFamily（建家族）', () {
    test('创建家族 + 第一代活跃父本集；串去重去空、来源保留', () async {
      final c = container();
      final created = await createRun(c);
      final family = await c
          .read(exploreRunListNotifierProvider.notifier)
          .createFamily(
            created.id,
            name: '  柔光主线  ',
            parents: const [
              (sourceCandidateId: 'cand-1', artistString: 'artist:a'),
              (sourceCandidateId: 'cand-2', artistString: ' artist:a '),
              (sourceCandidateId: 'cand-3', artistString: ''),
              (sourceCandidateId: null, artistString: 'artist:x'),
            ],
          );

      expect(family.name, '柔光主线');
      final run = await reload(c, created.id);
      expect(run.families, hasLength(1));
      expect(run.parentSets, hasLength(1));
      final set = run.parentSets.single;
      expect(set.generation, 1);
      expect(set.status, ExploreParentSetStatus.active);
      expect(set.familyId, family.id);
      expect(family.rootParentSetId, set.id);
      expect(family.activeParentSetId, set.id);
      // 去重去空后剩 2 个父本；来源候选 id 保留。
      expect(set.parents, hasLength(2));
      expect(set.parents[0].artistString, 'artist:a');
      expect(set.parents[0].sourceCandidateId, 'cand-1');
      expect(set.parents[1].artistString, 'artist:x');
      expect(set.parents[1].sourceCandidateId, isNull);
      expect(set.parents[0].preference, 1.0);
    });

    test('建家族消费候选的完整多池父本串', () async {
      final c = container();
      final created = await createRun(c);
      const candidate = ExploreCandidate(
        id: 'source-candidate',
        roundId: 'manual-round',
        rollSnapshot: ExploreRollSnapshot(
          positive: 'full positive',
          negative: 'neg',
          instanceRolls: [
            ExploreInstanceRoll(
              lane: 'pos',
              marker: 'pos-1',
              blockId: 'b-1',
              blockTitle: '个人池',
              rolledText: 'artist:personal',
            ),
            ExploreInstanceRoll(
              lane: 'pos',
              marker: 'pos-2',
              blockId: 'b-2',
              blockTitle: '精品池',
              rolledText: 'artist:curated',
            ),
          ],
        ),
        lineage: ExploreLineage(operation: ExploreLineageOperation.manual),
      );
      final parentString = exploreParentStringFor(candidate);

      final family = await c
          .read(exploreRunListNotifierProvider.notifier)
          .createFamily(
            created.id,
            name: '多池家族',
            parents: [
              (sourceCandidateId: candidate.id, artistString: parentString),
            ],
          );

      final run = await reload(c, created.id);
      expect(
        run.parentSetById(family.rootParentSetId)!.parents.single.artistString,
        'artist:personal, artist:curated',
      );
    });

    test('全部空串抛 StateError；空名称回退默认名', () async {
      final c = container();
      final created = await createRun(c);
      expect(
        () => c
            .read(exploreRunListNotifierProvider.notifier)
            .createFamily(
              created.id,
              name: 'x',
              parents: const [(sourceCandidateId: null, artistString: '  ')],
            ),
        throwsStateError,
      );

      final family = await c
          .read(exploreRunListNotifierProvider.notifier)
          .createFamily(
            created.id,
            name: '  ',
            defaultName: 'Evolution line 1',
            parents: const [
              (sourceCandidateId: null, artistString: 'artist:a'),
            ],
          );
      expect(family.name, 'Evolution line 1');
    });
  });

  group('createBranch（选择育种建下一代）', () {
    test('默认仅保留勾选子代（自然淘汰老父本，不强制回交第 1 代），旧置 used', () async {
      final c = container();
      final run = await seedFamilyRun(c);
      final newSet = await c
          .read(exploreRunListNotifierProvider.notifier)
          .createBranch(
            run.id,
            familyId: 'fam-1',
            selectedCandidateIds: const ['c-1', 'c-3'],
            branchName: ' 支线 ',
          );

      expect(newSet.generation, 2);
      expect(newSet.status, ExploreParentSetStatus.active);
      expect(newSet.branchName, '支线');
      // 仅含选中的两个子代，不再强行塞入 root:a / root:b。
      expect(newSet.parents, hasLength(2));
      expect(newSet.parents[0].artistString, 'mut:a');
      expect(newSet.parents[0].sourceCandidateId, 'c-1');
      expect(newSet.parents[1].artistString, 'mut:c');
      expect(newSet.parents[1].sourceCandidateId, 'c-3');

      final after = await reload(c, run.id);
      expect(
        after.parentSetById('ps-1')!.status,
        ExploreParentSetStatus.used,
        reason: '旧活跃集置 used',
      );
      expect(after.familyById('fam-1')!.activeParentSetId, newSet.id);
      expect(after.familyById('fam-1')!.rootParentSetId, 'ps-1');
    });

    test('支持可选保留当前代指定父本（精英留种）并继承基因锁排', () async {
      final c = container();
      final run = await seedFamilyRun(c);
      final notifier = c.read(exploreRunListNotifierProvider.notifier);
      await notifier.updateActiveSetGenes(
        run.id,
        familyId: 'fam-1',
        pinnedGenes: const ['mut:a', 'root:a', 'ghost:gone'],
        excludedGenes: const ['artist:banned', 'mut:c'],
      );
      final newSet = await notifier.createBranch(
        run.id,
        familyId: 'fam-1',
        selectedCandidateIds: const ['c-1', 'c-3'],
        retainedParentIds: const ['rp-1'],
      );

      expect(newSet.parents.map((p) => p.artistString), [
        'mut:a',
        'mut:c',
        'root:a',
      ]);
      expect(newSet.parents[2].id, isNot('rp-1'));
      expect(newSet.parents[2].sourceCandidateId, 'src-1');
      // 仍存在的锁定基因保留，已消失的裁剪；被显式选入的排除基因解除，其余排除延续。
      expect(newSet.pinnedGenes, containsAll(['mut:a', 'root:a']));
      expect(newSet.pinnedGenes, isNot(contains('ghost:gone')));
      expect(newSet.excludedGenes, ['artist:banned']);
    });

    test('建分支在缺少 mutatedText 时消费完整多池父本串', () async {
      final c = container();
      const parentCandidate = ExploreCandidate(
        id: 'c-1',
        roundId: 'dr-1',
        rollSnapshot: ExploreRollSnapshot(
          positive: 'full positive',
          negative: 'neg',
          instanceRolls: [
            ExploreInstanceRoll(
              lane: 'pos',
              marker: 'pos-1',
              blockId: 'b-1',
              blockTitle: '个人池',
              rolledText: 'artist:personal',
            ),
            ExploreInstanceRoll(
              lane: 'pos',
              marker: 'pos-2',
              blockId: 'b-2',
              blockTitle: '精品池',
              rolledText: 'artist:curated',
            ),
          ],
        ),
        generation: ExploreCandidateGeneration(
          status: ExploreCandidateGenerationStatus.done,
          filePath: '/tmp/parent.png',
        ),
        lineage: ExploreLineage(
          operation: ExploreLineageOperation.mutation,
          generation: 2,
        ),
      );
      final run = await seedFamilyRun(
        c,
        deepCandidates: [
          parentCandidate,
          doneCandidate('c-2', 'dr-1', mutatedText: 'mut:b'),
          doneCandidate('c-3', 'dr-1', mutatedText: 'mut:c'),
        ],
      );

      final newSet = await c
          .read(exploreRunListNotifierProvider.notifier)
          .createBranch(
            run.id,
            familyId: 'fam-1',
            selectedCandidateIds: const ['c-1'],
          );

      expect(
        newSet.parents.first.artistString,
        'artist:personal, artist:curated',
      );
      expect(newSet.parents.first.sourceCandidateId, 'c-1');
    });

    test('不变量：拒绝进化线之外的候选，但支持同进化线跨代子代与历史父本混编', () async {
      final c = container();
      final run = await seedFamilyRun(c);
      final notifier = c.read(exploreRunListNotifierProvider.notifier);
      final manual = await notifier.addManualCandidates(run.id, count: 1);
      await expectLater(
        notifier.createBranch(
          run.id,
          familyId: 'fam-1',
          selectedCandidateIds: ['c-1', manual.single.id],
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('当前进化线'),
          ),
        ),
      );

      // 先建第 2 代并模拟第 2 代已产出子代 c-21，再从第 1 代子代 c-3 + 第 1 代父本 rp-2 + 第 2 代子代 c-21 跨代培育第 3 代。
      final gen2 = await notifier.createBranch(
        run.id,
        familyId: 'fam-1',
        selectedCandidateIds: const ['c-1'],
      );
      await notifier.transform(run.id, (current) {
        final dr2 = ExploreRound(
          id: 'dr-2',
          number: current.rounds.length + 1,
          phase: ExploreRoundPhase.deep,
          status: ExploreRoundStatus.generated,
          createdAt: DateTime.utc(2026, 9, 2),
          targetCount: 1,
          candidateIds: const ['c-21'],
          familyId: 'fam-1',
          parentSetId: gen2.id,
          generation: 3,
        );
        return current.copyWith(
          rounds: [...current.rounds, dr2],
          candidates: [
            ...current.candidates,
            doneCandidate('c-21', 'dr-2', mutatedText: 'mut:g2'),
          ],
        );
      });

      final gen3 = await notifier.createBranch(
        run.id,
        familyId: 'fam-1',
        selectedCandidateIds: const ['c-21', 'c-3'],
        retainedParentIds: const ['rp-2'],
      );
      expect(gen3.generation, 3);
      expect(gen3.parents.map((p) => p.artistString), [
        'mut:g2',
        'mut:c',
        'root:b',
      ]);
      expect(gen3.parents[1].sourceCandidateId, 'c-3');
      expect(gen3.parents[2].sourceCandidateId, isNull);
    });

    test('不变量：当前代轮次全完成', () async {
      final c = container();
      final candidates = [
        doneCandidate('c-1', 'dr-1', mutatedText: 'mut:a'),
        doneCandidate('c-2', 'dr-1', mutatedText: 'mut:b'),
        const ExploreCandidate(
          id: 'c-3',
          roundId: 'dr-1',
          lineage: ExploreLineage(
            operation: ExploreLineageOperation.mutation,
            generation: 2,
            mutatedText: 'mut:c',
          ),
        ),
      ];
      final run = await seedFamilyRun(c, deepCandidates: candidates);
      await expectLater(
        c
            .read(exploreRunListNotifierProvider.notifier)
            .createBranch(
              run.id,
              familyId: 'fam-1',
              selectedCandidateIds: const ['c-1'],
            ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('未完成'),
          ),
        ),
      );
    });

    test('不变量：空选择拒绝', () async {
      final c = container();
      final run = await seedFamilyRun(c);
      await expectLater(
        c
            .read(exploreRunListNotifierProvider.notifier)
            .createBranch(
              run.id,
              familyId: 'fam-1',
              selectedCandidateIds: const [],
            ),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', contains('至少')),
        ),
      );
    });
  });

  group('父本删减、空代撤销与基因锁排', () {
    test('removeParentFromActiveSet 移除父本并裁剪失效锁定基因，剩 1 个时拒绝', () async {
      final c = container();
      final run = await seedFamilyRun(c);
      final notifier = c.read(exploreRunListNotifierProvider.notifier);
      await notifier.updateActiveSetGenes(
        run.id,
        familyId: 'fam-1',
        pinnedGenes: const ['root:a', 'root:b'],
        excludedGenes: const [],
      );
      final afterRemove = await notifier.removeParentFromActiveSet(
        run.id,
        familyId: 'fam-1',
        parentId: 'rp-1',
      );
      expect(afterRemove.parents.map((p) => p.id), ['rp-2']);
      expect(afterRemove.pinnedGenes, ['root:b']);

      await expectLater(
        notifier.removeParentFromActiveSet(
          run.id,
          familyId: 'fam-1',
          parentId: 'rp-2',
        ),
        throwsStateError,
      );
    });

    test('undoEmptyGeneration 撤销尚未生图的新一代并恢复上一代为活跃代', () async {
      final c = container();
      final run = await seedFamilyRun(c);
      final notifier = c.read(exploreRunListNotifierProvider.notifier);
      // 第 1 代拒绝撤销。
      await expectLater(
        notifier.undoEmptyGeneration(run.id, familyId: 'fam-1'),
        throwsStateError,
      );

      final gen2 = await notifier.createBranch(
        run.id,
        familyId: 'fam-1',
        selectedCandidateIds: const ['c-1'],
      );
      expect(gen2.generation, 2);

      final restored = await notifier.undoEmptyGeneration(
        run.id,
        familyId: 'fam-1',
      );
      expect(restored.id, 'ps-1');
      expect(restored.status, ExploreParentSetStatus.active);
      final latest = await reload(c, run.id);
      expect(latest.familyById('fam-1')!.activeParentSetId, 'ps-1');
      expect(latest.parentSets, hasLength(1));
    });

    test('updateActiveSetGenes 规范化小写去重并保持锁定与排除互斥', () async {
      final c = container();
      final run = await seedFamilyRun(c);
      final updated = await c
          .read(exploreRunListNotifierProvider.notifier)
          .updateActiveSetGenes(
            run.id,
            familyId: 'fam-1',
            pinnedGenes: const [' Artist:A ', 'artist:a'],
            excludedGenes: const ['artist:a', 'ARTIST:B', ''],
          );
      expect(updated.pinnedGenes, ['artist:a']);
      expect(updated.excludedGenes, ['artist:b']);
    });

    test('setActiveSetGeneState 并发连续切换不同基因不会互相覆盖', () async {
      final c = container();
      final run = await seedFamilyRun(c);
      final notifier = c.read(exploreRunListNotifierProvider.notifier);
      await Future.wait([
        notifier.setActiveSetGeneState(
          run.id,
          familyId: 'fam-1',
          geneKey: 'root:a',
          pinned: true,
          excluded: false,
        ),
        notifier.setActiveSetGeneState(
          run.id,
          familyId: 'fam-1',
          geneKey: 'root:b',
          pinned: false,
          excluded: true,
        ),
      ]);
      final after = await reload(c, run.id);
      final active = after.parentSetById('ps-1')!;
      expect(active.pinnedGenes, ['root:a']);
      expect(active.excludedGenes, ['root:b']);
    });

    test('setParentSetGeneState 支持独立修改历史代基因锁排且不影响活跃代', () async {
      final c = container();
      final run = await seedFamilyRun(c);
      final notifier = c.read(exploreRunListNotifierProvider.notifier);
      final gen2 = await notifier.createBranch(
        run.id,
        familyId: 'fam-1',
        selectedCandidateIds: const ['c-1'],
      );
      final updatedHist = await notifier.setParentSetGeneState(
        run.id,
        familyId: 'fam-1',
        parentSetId: 'ps-1',
        geneKey: 'root:b',
        pinned: false,
        excluded: true,
      );
      expect(updatedHist.id, 'ps-1');
      expect(updatedHist.excludedGenes, ['root:b']);
      final latest = await reload(c, run.id);
      expect(latest.parentSetById(gen2.id)!.excludedGenes, isEmpty);
    });

    test('promoteToActiveSet 支持单向将历史子代和历史父本补入当前代并自动解除排除', () async {
      final c = container();
      final run = await seedFamilyRun(c);
      final notifier = c.read(exploreRunListNotifierProvider.notifier);
      final gen2 = await notifier.createBranch(
        run.id,
        familyId: 'fam-1',
        selectedCandidateIds: const ['c-1'],
      );
      await notifier.setActiveSetGeneState(
        run.id,
        familyId: 'fam-1',
        geneKey: 'mut:c',
        pinned: false,
        excluded: true,
      );
      final promoted = await notifier.promoteToActiveSet(
        run.id,
        familyId: 'fam-1',
        candidateIds: const ['c-3'],
        parentIds: const ['rp-2'],
      );
      expect(promoted.id, gen2.id);
      expect(promoted.parents.map((p) => p.artistString), [
        'mut:a',
        'mut:c',
        'root:b',
      ]);
      expect(promoted.excludedGenes, isEmpty);
    });
  });

  group('谱系数据组装', () {
    test('exploreFamilyGenerations 按代排序，候选堆/轮次归位', () async {
      final c = container();
      final run = await seedFamilyRun(c);
      // 建分支后追加第二代父本集（无轮次）。
      final newSet = await c
          .read(exploreRunListNotifierProvider.notifier)
          .createBranch(
            run.id,
            familyId: 'fam-1',
            selectedCandidateIds: const ['c-1'],
          );
      final after = await reload(c, run.id);
      final family = after.familyById('fam-1')!;
      final generations = exploreFamilyGenerations(after, family);

      expect(generations, hasLength(2));
      expect(generations[0].parentSet.id, 'ps-1');
      expect(generations[0].parentSet.generation, 1);
      expect(generations[0].rounds.map((r) => r.id), ['dr-1']);
      expect(generations[0].pile.map((p) => p.id), [
        'c-1',
        'c-2',
        'c-3',
      ], reason: '第一代父本集的候选堆 = 其深度轮产出');
      expect(generations[1].parentSet.id, newSet.id);
      expect(generations[1].rounds, isEmpty);
      expect(generations[1].pile, isEmpty);
    });

    test('exploreParentSetRoundsComplete 判定', () async {
      final c = container();
      final run = await seedFamilyRun(c);
      final set = run.parentSetById('ps-1')!;
      expect(exploreParentSetRoundsComplete(run, set), isTrue);

      // 有 pending 候选 → 未完成。
      final withPending = run.copyWith(
        candidates: [
          for (final candidate in run.candidates)
            candidate.id == 'c-3'
                ? candidate.copyWith(
                    generation: const ExploreCandidateGeneration(
                      status: ExploreCandidateGenerationStatus.pending,
                    ),
                  )
                : candidate,
        ],
      );
      expect(exploreParentSetRoundsComplete(withPending, set), isFalse);

      // 轮次仍在 generating → 未完成。
      final generating = run.copyWith(
        rounds: [
          for (final round in run.rounds)
            round.copyWith(status: ExploreRoundStatus.generating),
        ],
      );
      expect(exploreParentSetRoundsComplete(generating, set), isFalse);
    });
  });

  group('setInstanceRollOverride（物化语义）', () {
    const marker = '\uE000';

    test('override 后投影采用变异串，currentRoll 更新', () async {
      final block = PromptBlock(
        id: 'b-1',
        title: '画风池',
        content: 'alpha, beta',
        createdAt: DateTime.utc(2026, 9, 1),
        updatedAt: DateTime.utc(2026, 9, 1),
      );
      final c = container(blocks: [block]);
      await c.read(promptBlockLibraryNotifierProvider.future);
      PillWorkspaceNotifier.rng = Random(1);
      final notifier = c.read(pillWorkspaceProvider(PillScopes.main).notifier);
      notifier.restoreDocument(
        const PillDocument(
          text: 'base, \uE000',
          instances: {
            marker: PillInstance(
              blockId: 'b-1',
              evolutionEnabled: true,
              settings: PillInstanceSettings(mode: PillRollMode.random),
            ),
          },
        ),
      );
      final before = c.read(pillWorkspaceProvider(PillScopes.main));
      expect(before.projection, isNot('base, mutated text'));

      notifier.setInstanceRollOverride(marker, 'mutated text');
      final after = c.read(pillWorkspaceProvider(PillScopes.main));
      expect(after.document.instances[marker]!.currentRoll, 'mutated text');
      expect(after.projection, 'base, mutated text');
    });

    test('未知 marker 静默忽略，状态不变', () {
      final c = container();
      final notifier = c.read(pillWorkspaceProvider(PillScopes.main).notifier);
      final before = c.read(pillWorkspaceProvider(PillScopes.main));
      notifier.setInstanceRollOverride('no-such', 'x');
      final after = c.read(pillWorkspaceProvider(PillScopes.main));
      expect(after, same(before));
    });
  });

  group('目标实例解析', () {
    test('resolveExploreOverrideMarkerInDocument 优先同 blockId，回退第一个', () {
      const document = PillDocument(
        text: '\uE001 x \uE002',
        instances: {
          '\uE001': PillInstance(
            blockId: 'b-1',
            evolutionEnabled: true,
            settings: PillInstanceSettings(mode: PillRollMode.random),
          ),
          '\uE002': PillInstance(
            blockId: 'b-2',
            evolutionEnabled: true,
            settings: PillInstanceSettings(mode: PillRollMode.random),
          ),
        },
      );
      // 同 blockId 命中第二个实例。
      expect(
        resolveExploreOverrideMarkerInDocument(document, blockId: 'b-2'),
        '\uE002',
      );
      // 无匹配 blockId 回退第一个随机实例。
      expect(
        resolveExploreOverrideMarkerInDocument(document, blockId: 'b-9'),
        '\uE001',
      );
      // 固定模式实例不参与。
      const fixedOnly = PillDocument(
        text: '\uE003',
        instances: {'\uE003': PillInstance(blockId: 'b-1')},
      );
      expect(resolveExploreOverrideMarkerInDocument(fixedOnly), isNull);
    });

    test(
      'roll capture only keeps enabled random evolution instances',
      () async {
        final block = PromptBlock(
          id: 'b-1',
          title: '画风池',
          content: 'alpha, beta',
          createdAt: DateTime.utc(2026, 9, 1),
          updatedAt: DateTime.utc(2026, 9, 1),
        );
        final c = container(blocks: [block]);
        await c.read(promptBlockLibraryNotifierProvider.future);
        c
            .read(pillWorkspaceProvider(PillScopes.main).notifier)
            .restoreDocument(
              const PillDocument(
                text: '\uE000 \uE001 \uE002 \uE003',
                instances: {
                  '\uE000': PillInstance(
                    blockId: 'b-1',
                    evolutionEnabled: true,
                    settings: PillInstanceSettings(mode: PillRollMode.random),
                  ),
                  '\uE001': PillInstance(
                    blockId: 'b-1',
                    settings: PillInstanceSettings(mode: PillRollMode.random),
                  ),
                  '\uE002': PillInstance(
                    blockId: 'b-1',
                    enabled: false,
                    evolutionEnabled: true,
                    settings: PillInstanceSettings(mode: PillRollMode.random),
                  ),
                  '\uE003': PillInstance(
                    blockId: 'b-1',
                    evolutionEnabled: true,
                  ),
                },
              ),
            );

        final snapshot = c.read(_captureExploreRollSnapshotProvider);
        expect(snapshot.instanceRolls.map((roll) => roll.marker), ['\uE000']);
      },
    );

    test('exploreTargetBlockIdForParentSet 取第一个有来源父本的块 id', () {
      final run = ExploreRun(
        id: 'r',
        name: 'n',
        status: ExploreRunStatus.generated,
        createdAt: DateTime.utc(2026, 9, 1),
        updatedAt: DateTime.utc(2026, 9, 1),
        targetCount: 1,
        recipeSnapshot: const ExploreRecipeSnapshot(
          positive: PillDocument(text: '', instances: {}),
          negative: PillDocument(text: '', instances: {}),
        ),
        paramsSnapshot: snapshot(),
        candidates: const [
          ExploreCandidate(
            id: 'src-1',
            roundId: 'rd',
            rollSnapshot: ExploreRollSnapshot(
              positive: 'p',
              negative: 'n',
              instanceRolls: [
                ExploreInstanceRoll(
                  lane: 'pos',
                  marker: 'm',
                  blockId: 'b-7',
                  blockTitle: 't',
                  rolledText: 'x',
                ),
              ],
            ),
            lineage: ExploreLineage(
              operation: ExploreLineageOperation.basicRoll,
            ),
          ),
        ],
        parentSets: const [
          ExploreParentSet(
            id: 'ps',
            familyId: 'f',
            generation: 1,
            status: ExploreParentSetStatus.active,
            parents: [
              ExploreParent(id: 'p-0', artistString: 'custom'),
              ExploreParent(
                id: 'p-1',
                sourceCandidateId: 'src-1',
                artistString: 'x',
              ),
            ],
          ),
        ],
      );
      final parentSet = run.parentSets.single;
      expect(exploreTargetBlockIdForParentSet(run, parentSet), 'b-7');
      // 无来源父本 → null。
      const customOnly = ExploreParentSet(
        id: 'ps2',
        familyId: 'f',
        generation: 1,
        status: ExploreParentSetStatus.active,
        parents: [ExploreParent(id: 'p-0', artistString: 'custom')],
      );
      expect(exploreTargetBlockIdForParentSet(run, customOnly), isNull);
    });
  });
}
