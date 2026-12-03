import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:nai_launcher/core/utils/explore_mutation_engine.dart';
import 'package:nai_launcher/core/utils/pill_roll_engine.dart';
import 'package:nai_launcher/data/models/style_explore/explore_run.dart';

ExploreMutationParent _parent(String id, String text) {
  return ExploreMutationParent(id: id, text: text);
}

List<String> _atoms(String text) => PillRollEngine.splitTopLevelAtoms(text);

void main() {
  group('seeded 确定性', () {
    final parents = [
      _parent('p1', '0.8::artist:a::, 1girl'),
      _parent('p2', 'artist:b, 1.2::artist:c::, scenic'),
    ];

    List<String> fingerprint(int seed) {
      return ExploreMutationEngine.generateDeepCandidates(
        parents: parents,
        count: 8,
        injectionPool: const ['artist:x', 'artist:y'],
        rng: Random(seed),
      ).map((c) {
        final parentIds = c.parents.map((p) => p.id).join('+');
        return '${c.operation.name}|$parentIds|${c.text}';
      }).toList();
    }

    test('同一 seed 产出完全一致', () {
      expect(fingerprint(42), fingerprint(42));
    });

    test('不同 seed 产出不同', () {
      expect(fingerprint(42), isNot(fingerprint(7)));
    });
  });

  group('参数校验与自由出图数', () {
    test('空父本或 count < 1 抛 ArgumentError', () {
      expect(
        () => ExploreMutationEngine.generateDeepCandidates(
          parents: const [],
          count: 3,
          rng: Random(1),
        ),
        throwsArgumentError,
      );
      expect(
        () => ExploreMutationEngine.generateDeepCandidates(
          parents: [_parent('p1', 'a')],
          count: 0,
          rng: Random(1),
        ),
        throwsArgumentError,
      );
    });

    test('支持 count < parents.length（不强制出图数 ≥ 父本数，且不饿死交叉）', () {
      final parents = [
        for (var i = 1; i <= 6; i++)
          _parent('p$i', '0.8::artist:a$i::, artist:b$i, artist:c$i'),
      ];
      final results = ExploreMutationEngine.generateDeepCandidates(
        parents: parents,
        count: 3,
        injectionPool: const ['artist:x', 'artist:y'],
        rng: Random(7),
      );
      expect(results, hasLength(3));
      expect(
        results.any((c) => c.operation == ExploreLineageOperation.crossover),
        isTrue,
        reason: '6 父本只抽 3 张时仍应正常分配交叉名额',
      );
    });
  });

  group('权重扰动与去 1.0 壳', () {
    for (final weight in [-3.0, 0.0, 0.1, 2.0, 3.0]) {
      test('父权重 $weight 先限制到输出范围再扰动', () {
        final results = ExploreMutationEngine.generateDeepCandidates(
          parents: [_parent('p', '$weight::artist:a::')],
          count: 1,
          config: const ExploreMutationConfig(
            weightPerturbProbability: 1,
            deleteProbability: 0,
            assignWeightProbability: 0,
          ),
          rng: Random(42),
        );
        expect(results, hasLength(1));
        final text = results.single.text;
        final actual = ExploreMutationEngine.parseAtomWeight(text) ?? 1.0;
        final center = weight.clamp(0.1, 2.0);
        expect(
          actual,
          inInclusiveRange(max(0.1, center - 0.3), min(2.0, center + 0.3)),
        );
        expect(text, contains('artist:a'));
      });
    }

    test('范围外父权重在零幅度时使用自定义边界', () {
      for (final (input, expected) in [(4.0, 1.5), (-2.0, 0.5)]) {
        final results = ExploreMutationEngine.generateDeepCandidates(
          parents: [_parent('p', '$input::artist:a::')],
          count: 1,
          config: const ExploreMutationConfig(
            weightMin: 0.5,
            weightMax: 1.5,
            weightAmplitude: 0,
            weightPerturbProbability: 1,
            deleteProbability: 0,
          ),
          rng: Random(42),
        );
        expect(results.single.text, '$expected::artist:a::');
      }
    });

    test('权重恰好落到 1.0 时自动去掉 1.0::...:: 外壳', () {
      final results = ExploreMutationEngine.generateDeepCandidates(
        parents: [_parent('p', '1.2::artist:a::')],
        count: 1,
        config: const ExploreMutationConfig(
          weightMin: 1.0,
          weightMax: 1.0,
          weightAmplitude: 0,
          weightPerturbProbability: 1,
          deleteProbability: 0,
        ),
        rng: Random(1),
      );
      expect(results.single.text, 'artist:a');
    });

    test('以父权重为众数在 ±幅度内重采样，0.1 网格，内容不变', () {
      final results = ExploreMutationEngine.generateDeepCandidates(
        parents: [_parent('p1', '0.8::artist:a::, 0.8::artist:b::')],
        count: 4,
        config: const ExploreMutationConfig(
          weightPerturbProbability: 1.0,
          weightAmplitude: 0.3,
          deleteProbability: 0,
          assignWeightProbability: 0,
        ),
        rng: Random(11),
      );
      expect(results, hasLength(4));
      for (final child in results) {
        expect(child.operation, ExploreLineageOperation.mutation);
        final atoms = _atoms(child.text);
        expect(atoms, hasLength(2));
        for (var i = 0; i < 2; i++) {
          final weight = ExploreMutationEngine.parseAtomWeight(atoms[i]) ?? 1.0;
          expect(weight, inInclusiveRange(0.5, 1.1));
          expect(
            (weight * 10).roundToDouble() / 10,
            weight,
            reason: '权重落在 0.1 网格',
          );
          expect(
            ExploreMutationEngine.atomContent(atoms[i]),
            i == 0 ? 'artist:a' : 'artist:b',
          );
        }
      }
    });

    test('删除保底：子代至少保留一个原子', () {
      final results = ExploreMutationEngine.generateDeepCandidates(
        parents: [_parent('p1', 'alpha, beta, gamma')],
        count: 3,
        config: const ExploreMutationConfig(
          weightPerturbProbability: 0,
          deleteProbability: 1.0,
          assignWeightProbability: 1.0,
        ),
        rng: Random(9),
      );
      expect(results, hasLength(3));
      for (final child in results) {
        expect(_atoms(child.text), hasLength(1));
      }
    });

    test('单原子无权重父本强制改一处（赋权）', () {
      final results = ExploreMutationEngine.generateDeepCandidates(
        parents: [_parent('p1', 'solo')],
        count: 1,
        config: const ExploreMutationConfig(
          weightPerturbProbability: 0,
          deleteProbability: 0,
          assignWeightProbability: 0,
        ),
        rng: Random(2),
      );
      expect(results, hasLength(1));
      expect(results.single.text, isNot('solo'));
      expect(ExploreMutationEngine.atomContent(results.single.text), 'solo');
    });
  });

  group('收敛式交叉与长度守恒', () {
    test('两父本长度皆为 3 时，均衡交叉结果严格维持长度 3（不再膨胀到 4~5）', () {
      final results = ExploreMutationEngine.generateDeepCandidates(
        parents: [
          _parent('p1', 'artist:a1, artist:a2, artist:a3'),
          _parent('p2', 'artist:b1, artist:b2, artist:b3'),
        ],
        count: 8,
        config: ExploreMutationConfig.forMode(
          ExploreEvolutionMode.balanced,
          minAtoms: 2,
          maxAtoms: 3,
        ),
        rng: Random(21),
      );
      expect(results, hasLength(8));
      final crossovers = results
          .where((c) => c.operation == ExploreLineageOperation.crossover)
          .toList();
      expect(crossovers, isNotEmpty);
      const setA = {'artist:a1', 'artist:a2', 'artist:a3'};
      const setB = {'artist:b1', 'artist:b2', 'artist:b3'};
      for (final child in crossovers) {
        final atoms = _atoms(child.text);
        expect(atoms, hasLength(3), reason: '交叉不得超出父本长度: ${child.text}');
        final keys = atoms.map(ExploreMutationEngine.baseAtomKey).toSet();
        expect(keys.intersection(setA), isNotEmpty);
        expect(keys.intersection(setB), isNotEmpty);
        expect(keys, hasLength(atoms.length));
      }
    });

    test('两父本共有基因在交叉中显性高概率保留，推动收敛', () {
      var keptShared = 0;
      var totalCross = 0;
      for (var seed = 0; seed < 20; seed++) {
        final results = ExploreMutationEngine.generateDeepCandidates(
          parents: [
            _parent('p1', '0.8::artist:shared::, artist:a1, artist:a2'),
            _parent('p2', '1.2::artist:shared::, artist:b1, artist:b2'),
          ],
          count: 6,
          config: const ExploreMutationConfig(
            crossoverProbability: 1.0,
            injectionRatio: 0.0,
          ),
          rng: Random(seed),
        );
        for (final child in results) {
          if (child.operation != ExploreLineageOperation.crossover) continue;
          totalCross++;
          final keys = _atoms(
            child.text,
          ).map(ExploreMutationEngine.baseAtomKey).toSet();
          if (keys.contains('artist:shared')) keptShared++;
        }
      }
      expect(totalCross, greaterThan(20));
      expect(keptShared / totalCross, greaterThan(0.8));
    });
  });

  group('换血注入（替换为主，绝不拉长）', () {
    test('父本已有 ≥2 个画师时，注入为 1 换 1 替换，长度不变', () {
      final results = ExploreMutationEngine.generateDeepCandidates(
        parents: [_parent('p1', 'artist:a, artist:b, artist:c')],
        count: 4,
        injectionPool: const ['artist:x', 'artist:y', 'artist:z', 'artist:w'],
        config: const ExploreMutationConfig(
          injectionRatio: 1.0,
          replaceOnInject: true,
        ),
        rng: Random(13),
      );
      expect(results, hasLength(4));
      final injections = results
          .where((c) => c.operation == ExploreLineageOperation.injection)
          .toList();
      expect(injections, isNotEmpty);
      const pool = {'artist:x', 'artist:y', 'artist:z', 'artist:w'};
      for (final child in injections) {
        final atoms = _atoms(child.text);
        expect(atoms, hasLength(3), reason: '1 换 1 换血长度应维持 3: ${child.text}');
        final keys = atoms.map(ExploreMutationEngine.baseAtomKey).toSet();
        expect(keys.intersection(pool), hasLength(1));
        expect(
          keys.intersection({'artist:a', 'artist:b', 'artist:c'}),
          hasLength(2),
        );
      }
    });

    test('单画师父本允许补位新增，但仍受上限约束', () {
      final results = ExploreMutationEngine.generateDeepCandidates(
        parents: [_parent('p1', 'artist:a')],
        count: 2,
        injectionPool: const ['artist:x', 'artist:y', 'artist:z'],
        config: const ExploreMutationConfig(
          injectionRatio: 1.0,
          minAtoms: 2,
          maxAtoms: 2,
        ),
        rng: Random(19),
      );
      final injections = results
          .where((c) => c.operation == ExploreLineageOperation.injection)
          .toList();
      expect(injections, isNotEmpty);
      for (final child in injections) {
        expect(_atoms(child.text), hasLength(2));
      }
    });

    test('池被父本覆盖时注入名额自动回退变异，不产出重复', () {
      final results = ExploreMutationEngine.generateDeepCandidates(
        parents: [_parent('p1', 'artist:a, artist:b')],
        count: 3,
        injectionPool: const ['artist:a'],
        config: const ExploreMutationConfig(
          injectionRatio: 1.0,
          maxAttempts: 8,
        ),
        rng: Random(17),
      );
      expect(results, hasLength(3));
      expect(
        results.where((c) => c.operation == ExploreLineageOperation.injection),
        isEmpty,
      );
      expect(results.map((c) => c.text).toSet(), hasLength(3));
    });
  });

  group('三档进化模式与基因锁定/排除', () {
    test('收口模式（refine）：0 注入、0 删除，仅微调权重', () {
      final results = ExploreMutationEngine.generateDeepCandidates(
        parents: [_parent('p1', '0.8::artist:a::, 1.1::artist:b::, artist:c')],
        count: 6,
        injectionPool: const ['artist:new1', 'artist:new2', 'artist:new3'],
        config: ExploreMutationConfig.forMode(ExploreEvolutionMode.refine),
        rng: Random(55),
      );
      expect(results, hasLength(6));
      for (final child in results) {
        expect(child.operation, ExploreLineageOperation.mutation);
        final keys = _atoms(
          child.text,
        ).map(ExploreMutationEngine.baseAtomKey).toSet();
        expect(keys, {'artist:a', 'artist:b', 'artist:c'});
      }
    });

    test('锁定基因在变异、交叉和换血注入中始终保留', () {
      final results = ExploreMutationEngine.generateDeepCandidates(
        parents: [
          _parent('p1', '0.9::artist:soul::, artist:a, artist:b'),
          _parent('p2', 'artist:c, artist:d, artist:e'),
        ],
        count: 10,
        injectionPool: const ['artist:x', 'artist:y', 'artist:z'],
        config: ExploreMutationConfig.forMode(
          ExploreEvolutionMode.explore,
          pinnedGenes: const {'artist:soul': '0.9::artist:soul::'},
        ),
        rng: Random(88),
      );
      expect(results, hasLength(10));
      for (final child in results) {
        final keys = _atoms(
          child.text,
        ).map(ExploreMutationEngine.baseAtomKey).toSet();
        expect(
          keys,
          contains('artist:soul'),
          reason: '锁定基因必须出现在每个子代中: ${child.text}',
        );
      }
    });

    test('排除基因从子代彻底剥离，且不会从注入池中抽回', () {
      final results = ExploreMutationEngine.generateDeepCandidates(
        parents: [
          _parent('p1', 'artist:good1, artist:bad, artist:good2'),
          _parent('p2', 'artist:good3, 1.2::artist:bad::, artist:good4'),
        ],
        count: 8,
        injectionPool: const ['artist:bad', '0.7::artist:bad::', 'artist:fresh'],
        config: ExploreMutationConfig.forMode(
          ExploreEvolutionMode.explore,
          excludedGenes: const {'artist:bad'},
        ),
        rng: Random(66),
      );
      expect(results, hasLength(8));
      for (final child in results) {
        final keys = _atoms(
          child.text,
        ).map(ExploreMutationEngine.baseAtomKey).toSet();
        expect(
          keys,
          isNot(contains('artist:bad')),
          reason: '排除基因不得再出现: ${child.text}',
        );
      }
    });
  });

  group('去重与语法保护', () {
    test('交叉与注入按裸画师名去重，不会产出同画师不同权重冲突', () {
      final results = ExploreMutationEngine.generateDeepCandidates(
        parents: [
          _parent('p1', '0.8::artist:foo::, artist:bar'),
          _parent('p2', '1.2::artist:foo::, artist:baz'),
        ],
        count: 8,
        injectionPool: const ['artist:foo', '0.9::artist:foo::', 'artist:new'],
        config: const ExploreMutationConfig(
          crossoverProbability: 0.7,
          injectionRatio: 0.3,
        ),
        rng: Random(77),
      );
      expect(results, hasLength(8));
      for (final child in results) {
        final keys = _atoms(child.text)
            .map(ExploreMutationEngine.baseAtomKey)
            .toList();
        expect(
          keys.toSet(),
          hasLength(keys.length),
          reason: '不应出现同名画师多权重冲突: ${child.text}',
        );
      }
    });

    test('交叉空间耗尽时自动回退变异补齐请求张数', () {
      final results = ExploreMutationEngine.generateDeepCandidates(
        parents: [
          _parent('p1', 'artist:a, artist:b'),
          _parent('p2', 'artist:a, artist:b'),
        ],
        count: 6,
        config: const ExploreMutationConfig(
          crossoverProbability: 1.0,
          injectionRatio: 0.0,
        ),
        rng: Random(99),
      );
      expect(results, hasLength(6));
      expect(results.map((c) => c.text).toSet(), hasLength(6));
    });

    test('V5 XML 容器内逗号与顶层权重 span 不被破坏', () {
      final atoms = PillRollEngine.splitTopLevelAtoms(
        '1.2::artist:a, 0.8::artist:b::, <artists>artist:c, artist:d</artists>, artist:e',
      );
      expect(atoms, [
        '1.2::artist:a',
        '0.8::artist:b::',
        '<artists>artist:c, artist:d</artists>',
        'artist:e',
      ]);
    });
  });
}
