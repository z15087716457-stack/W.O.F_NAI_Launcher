import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../providers/character_prompt_provider.dart';
import '../providers/generation/generation_params_notifier.dart';
import '../providers/pill_roll_coordinator.dart';
import '../providers/pill_workspace_provider.dart';

final RegExp _charScopePattern = RegExp(r'^char:(.+):(pos|neg)$');

/// Resolves the positive/negative lane pair that owns [scope], or null if
/// [scope] is not part of a paired prompt scope.
({String positive, String negative})? pairedPromptScopes(String scope) {
  if (scope == PillScopes.main || scope == PillScopes.negative) {
    return (positive: PillScopes.main, negative: PillScopes.negative);
  }
  final match = _charScopePattern.firstMatch(scope);
  if (match == null) return null;
  final characterId = match.group(1)!;
  return (
    positive: PillScopes.charPos(characterId),
    negative: PillScopes.charNeg(characterId),
  );
}

/// Returns the opposite face scope of [scope], or null if unpaired.
String? peerPromptScope(String scope) {
  final pair = pairedPromptScopes(scope);
  if (pair == null) return null;
  return scope == pair.positive ? pair.negative : pair.positive;
}

/// Scoped transaction coordinator for paired positive/negative prompt lanes.
///
/// Every multi-lane operation runs inside [runTransaction] so both lanes bind
/// their `DraftHistory` entries to the exact same `transactionId` without
/// keeping a second shadow history stack.
class PromptBlockTransactionCoordinator {
  PromptBlockTransactionCoordinator(this._ref);

  final Ref _ref;
  String? _activeTransactionId;
  int _depth = 0;

  /// Active shared transaction id during a multi-lane edit, or null outside one.
  String? get activeTransactionId => _activeTransactionId;

  /// Executes [action] under a single shared transaction id. Nested calls
  /// reuse the outer transaction id so compound helpers stay one atomic step.
  T runTransaction<T>(T Function() action) {
    final owns = _depth == 0;
    if (owns) _activeTransactionId = const Uuid().v4();
    _depth++;
    try {
      return action();
    } finally {
      _depth--;
      if (owns) _activeTransactionId = null;
    }
  }

  bool hasWorkspace(String scope) => _ref.exists(pillWorkspaceProvider(scope));

  /// Seeds an unmounted [scope] from existing generation/character plain text
  /// before inserting into it so legacy or externally imported text is never
  /// overwritten by an empty workspace. If the lane is already mounted, this is
  /// a no-op; if persisted/cleared state exists, `seedFromPlainText` guards it.
  void seedScopeFromPlainTextIfUnmounted(String scope) {
    final workspace = pillWorkspaceProvider(scope);
    if (_ref.exists(workspace)) return;
    final plain = _storedPlainTextForScope(scope);
    if (plain == null || plain.isEmpty) return;
    _ref.read(workspace.notifier).seedFromPlainText(plain);
  }

  String? _storedPlainTextForScope(String scope) {
    if (scope == PillScopes.main) {
      if (!_ref.exists(generationParamsNotifierProvider)) return null;
      return _ref.read(generationParamsNotifierProvider).prompt;
    }
    if (scope == PillScopes.negative) {
      if (!_ref.exists(generationParamsNotifierProvider)) return null;
      return _ref.read(generationParamsNotifierProvider).negativePrompt;
    }
    final match = _charScopePattern.firstMatch(scope);
    if (match == null) return null;
    if (!_ref.exists(characterPromptNotifierProvider)) return null;
    final characterId = match.group(1)!;
    final isPositive = match.group(2) == 'pos';
    final config = _ref.read(characterPromptNotifierProvider);
    for (final character in config.characters) {
      if (character.id == characterId) {
        return isPositive ? character.prompt : character.negativePrompt;
      }
    }
    return null;
  }

  /// Pushes [scope]'s latest projection into generation/character state if the
  /// downstream provider is already mounted in this container.
  void syncLaneProjection(String scope) {
    final workspace = pillWorkspaceProvider(scope);
    if (!_ref.exists(workspace)) return;
    PillRollCoordinator.syncLaneProjectionIfPresent(
      _ref,
      scope,
      _ref.read(workspace).projection,
    );
  }
}

final promptBlockTransactionCoordinatorProvider =
    Provider<PromptBlockTransactionCoordinator>(
      PromptBlockTransactionCoordinator.new,
    );
