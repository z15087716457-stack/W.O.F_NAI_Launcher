import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'character_prompt_provider.dart';
import 'generation/generation_params_notifier.dart';
import 'pill_workspace_provider.dart';

/// 块实例随机的全局 roll 协调器（P2.5，roll 时机 4 = 每次生成入队后）。
///
/// 重 roll 所有活跃 lane 的随机实例，并把变化 lane 的新投影**主动推送**
/// 到外部汇点（生成参数/角色配置）——编辑器被 tab 切换卸载后 onChanged
/// 链断开，不推的话下一张生成会用陈旧提示词。推送目标内部
/// `syncFromPlainText(投影)` 与投影等价，天然无回环。
///
/// **抑制**：探索 run 批量生成期间 runner 独占 roll 时机（每张 roll 时机
/// 与快照/发送严格对齐），主生成/桥接等外部路径的入队 roll 全部挂起，
/// 防止药丸显示的 currentRoll 被刷成与本张快照无关的值。计数式挂起/
/// 恢复配对使用。
class PillRollCoordinator {
  const PillRollCoordinator(this._ref);

  static final RegExp _charScopePattern = RegExp(r'^char:(.+):(pos|neg)$');

  final Ref _ref;

  /// 抑制计数（>0 时 rollAllLanesAndSync 秒退）。
  static int _suppressCount = 0;

  /// 当前是否处于抑制期（测试与调试可读）。
  static bool get isRollSuppressed => _suppressCount > 0;

  /// 挂起全局 roll（与 [releaseRollSuppression] 配对）。
  static void suppressRoll() => _suppressCount++;

  /// 恢复全局 roll；计数有下限保护，重复调用安全。
  static void releaseRollSuppression() {
    if (_suppressCount > 0) _suppressCount--;
  }

  /// 测试专用：强制清零抑制计数（用例间隔离）。
  @visibleForTesting
  static void resetRollSuppression() => _suppressCount = 0;

  /// 全部活跃 lane roll + 同步；没有任何随机实例时秒退（零开销）。
  /// 抑制期（探索 run 批量生成中）整体秒退：roll 时机归探索 runner 独占。
  ///
  /// 返回「本次 roll 出新投影」的 scope→投影表：生成批次循环直接取用，
  /// 绕开 updatePrompt 的 microtask 延迟（读完即重建参数，等不到下一拍）。
  Map<String, String> rollAllLanesAndSync() {
    if (isRollSuppressed) return const {};
    final rolled = <String, String>{};
    // 快照一份再遍历：推送过程可能触发 forgetScope 改动注册表
    final scopes = PillWorkspaceNotifier.activeScopes.toList();
    for (final scope in scopes) {
      final provider = pillWorkspaceProvider(scope);
      if (!_ref.exists(provider)) continue;
      final changed = _ref.read(provider.notifier).rollAllRandom();
      if (!changed) continue;
      final projection = _ref.read(provider).projection;
      rolled[scope] = projection;
      syncLaneProjection(scope, projection);
    }
    return rolled;
  }

  /// Immediately persists any debounced base/negative prompt edits.
  void flushPromptPersist() {
    if (_ref.exists(generationParamsNotifierProvider)) {
      _ref.read(generationParamsNotifierProvider.notifier).flushPromptPersist();
    }
  }

  /// 块库编辑等非 roll 变更也可调用，确保未挂载编辑器的 lane 同步到生成状态。
  void syncLaneProjection(
    String scope,
    String projection, {
    bool immediate = false,
  }) {
    if (scope == PillScopes.main) {
      final notifier = _ref.read(generationParamsNotifierProvider.notifier);
      if (immediate) {
        notifier.updatePromptImmediately(projection);
      } else {
        notifier.updatePromptFromPill(projection);
      }
      _markLaneProjectionSynced(scope, projection);
      return;
    }
    if (scope == PillScopes.negative) {
      final notifier = _ref.read(generationParamsNotifierProvider.notifier);
      if (immediate) {
        notifier.updateNegativePromptImmediately(projection);
      } else {
        notifier.updateNegativePromptFromPill(projection);
      }
      _markLaneProjectionSynced(scope, projection);
      return;
    }
    final charMatch = _charScopePattern.firstMatch(scope);
    if (charMatch == null) return;
    final id = charMatch.group(1)!;
    final isPositive = charMatch.group(2) == 'pos';
    final config = _ref.read(characterPromptNotifierProvider);
    for (final character in config.characters) {
      if (character.id != id) continue;
      final current = isPositive ? character.prompt : character.negativePrompt;
      if (current != projection) {
        final updated = isPositive
            ? character.copyWith(prompt: projection)
            : character.copyWith(negativePrompt: projection);
        _ref
            .read(characterPromptNotifierProvider.notifier)
            .updateCharacter(updated, syncPillLanes: false);
      }
      _markLaneProjectionSynced(
        scope,
        projection,
        characterSavePending: current != projection,
      );
      return;
    }
    // 角色已删：lane 是残留（forgetScope 之外的路径），静默跳过
  }

  void _markLaneProjectionSynced(
    String scope,
    String projection, {
    bool characterSavePending = false,
  }) {
    final provider = pillWorkspaceProvider(scope);
    if (_ref.exists(provider)) {
      _ref
          .read(provider.notifier)
          .markProjectionSynced(
            projection,
            characterSavePending: characterSavePending,
          );
    }
  }

  /// Microtask fallback used when an editor blurs, deactivates, or switches
  /// scopes before its post-frame projection callback has fired.
  static void syncLaneProjectionIfPresent(
    Ref ref,
    String scope,
    String projection, {
    bool flushPrompt = false,
  }) {
    if (scope == PillScopes.main || scope == PillScopes.negative) {
      if (!ref.exists(generationParamsNotifierProvider)) return;
      final notifier = ref.read(generationParamsNotifierProvider.notifier);
      if (scope == PillScopes.main) {
        notifier.updatePromptFromPill(projection);
      } else {
        notifier.updateNegativePromptFromPill(projection);
      }
      final provider = pillWorkspaceProvider(scope);
      if (ref.exists(provider)) {
        ref.read(provider.notifier).markProjectionSynced(projection);
      }
      if (flushPrompt) {
        // Run after update*FromPill's microtask populates _pendingLastPrompt.
        Future.microtask(() {
          if (ref.exists(generationParamsNotifierProvider)) {
            ref
                .read(generationParamsNotifierProvider.notifier)
                .flushPromptPersist();
          }
        });
      }
      return;
    }

    final charMatch = _charScopePattern.firstMatch(scope);
    if (charMatch == null) return;
    if (!ref.exists(characterPromptNotifierProvider)) return;
    final id = charMatch.group(1)!;
    final isPositive = charMatch.group(2) == 'pos';
    final config = ref.read(characterPromptNotifierProvider);
    for (final character in config.characters) {
      if (character.id != id) continue;
      final updated = isPositive
          ? character.copyWith(prompt: projection)
          : character.copyWith(negativePrompt: projection);
      ref
          .read(characterPromptNotifierProvider.notifier)
          .updateCharacter(updated, syncPillLanes: false);
      final provider = pillWorkspaceProvider(scope);
      if (ref.exists(provider)) {
        ref
            .read(provider.notifier)
            .markProjectionSynced(projection, characterSavePending: true);
      }
      return;
    }
  }

  /// Flushes any unsynced projection and pending plain-text persistence for
  /// [scope] before storage boxes close (exit / restart).
  ///
  /// When [syncProjection] is false, this never pushes [projection] over newer
  /// external writes; it only drains already-queued persistence.
  static Future<void> flushLaneProjection(
    Ref ref,
    String scope,
    String projection, {
    required bool syncProjection,
    required bool flushCharacterStore,
  }) async {
    if (scope == PillScopes.main || scope == PillScopes.negative) {
      if (!ref.exists(generationParamsNotifierProvider)) return;
      // Drain any update*FromPill microtask already queued before shutdown.
      await Future<void>.microtask(() {});
      if (!ref.exists(generationParamsNotifierProvider)) return;
      final notifier = ref.read(generationParamsNotifierProvider.notifier);
      if (syncProjection) {
        final params = ref.read(generationParamsNotifierProvider);
        final current = scope == PillScopes.main
            ? params.prompt
            : params.negativePrompt;
        if (current != projection) {
          if (scope == PillScopes.main) {
            notifier.updatePromptFromPill(projection);
          } else {
            notifier.updateNegativePromptFromPill(projection);
          }
          await Future<void>.microtask(() {});
        }
        final provider = pillWorkspaceProvider(scope);
        if (ref.exists(provider)) {
          ref.read(provider.notifier).markProjectionSynced(projection);
        }
      }
      await notifier.flushPendingGenerationState();
      return;
    }

    final charMatch = _charScopePattern.firstMatch(scope);
    if (charMatch == null) return;
    if (!ref.exists(characterPromptNotifierProvider)) return;
    final id = charMatch.group(1)!;
    final isPositive = charMatch.group(2) == 'pos';

    if (syncProjection) {
      final config = ref.read(characterPromptNotifierProvider);
      for (final character in config.characters) {
        if (character.id != id) continue;
        final current = isPositive
            ? character.prompt
            : character.negativePrompt;
        if (current != projection) {
          final updated = isPositive
              ? character.copyWith(prompt: projection)
              : character.copyWith(negativePrompt: projection);
          ref
              .read(characterPromptNotifierProvider.notifier)
              .updateCharacter(updated, syncPillLanes: false);
        }
        final provider = pillWorkspaceProvider(scope);
        if (ref.exists(provider)) {
          ref.read(provider.notifier).markProjectionSynced(projection);
        }
        break;
      }
    }

    if (syncProjection || flushCharacterStore) {
      await ref
          .read(characterPromptNotifierProvider.notifier)
          .flushPendingSave();
    }
  }
}

final pillRollCoordinatorProvider = Provider<PillRollCoordinator>(
  (ref) => PillRollCoordinator(ref),
);
