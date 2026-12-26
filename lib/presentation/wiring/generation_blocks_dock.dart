import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/pill_roll_coordinator.dart';
import '../providers/pill_workspace_provider.dart';
import '../utils/prompt_block_bundle_insertion.dart';
import '../utils/prompt_block_bundle_undo.dart';
import 'blocks_preferences.dart';
import 'generation_backend.dart';

Future<void> insertGenerationDockBlock(
  WidgetRef ref,
  String id, {
  required String fallbackScope,
  bool asText = false,
}) async {
  final recent = ref.read(blocksPreferencesProvider.notifier);
  final target = ref.read(pillActiveEditorTargetProvider);
  final scope = target?.scope ?? fallbackScope;
  final write = ref
      .read(generationBackendProvider)
      .captureDraft(
        nextRequest: true,
        alive: () =>
            ref.context.mounted &&
            ref.read(pillActiveEditorTargetProvider) == target,
      );
  await write(() {
    final coordinator = ref.read(promptBlockTransactionCoordinatorProvider);
    coordinator.seedScopeFromPlainTextIfUnmounted(scope);
    final lane = pillWorkspaceProvider(scope);
    final offset = (target?.caret ?? ref.read(lane).document.text.length).clamp(
      0,
      ref.read(lane).document.text.length,
    );
    if (asText) {
      final nextCaret = insertPromptBlockAsText(
        ref,
        scope: scope,
        offset: offset,
        blockId: id,
      );
      if (target != null) {
        ref.read(pillActiveEditorTargetProvider.notifier).state = (
          scope: scope,
          caret: nextCaret,
        );
      }
    } else {
      insertPromptBlockBundle(
        ref,
        scope: scope,
        offset: offset,
        blockId: id,
        appendAsTag: target == null,
      );
    }
    ref
        .read(pillRollCoordinatorProvider)
        .syncLaneProjection(scope, ref.read(lane).projection);
    final otherScope = peerPromptScope(scope);
    if (otherScope != null && ref.exists(pillWorkspaceProvider(otherScope))) {
      ref
          .read(pillRollCoordinatorProvider)
          .syncLaneProjection(
            otherScope,
            ref.read(pillWorkspaceProvider(otherScope)).projection,
          );
    }
  });
  await recent.recordUse(id);
}
