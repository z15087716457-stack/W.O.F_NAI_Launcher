import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nai_launcher/core/utils/localization_extension.dart';
import 'package:nai_launcher/presentation/providers/pill_roll_coordinator.dart';
import 'package:nai_launcher/presentation/providers/pill_workspace_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/utils/prompt_block_bundle_insertion.dart';
import 'package:nai_launcher/presentation/widgets/common/app_toast.dart';
import 'package:nai_launcher/presentation/wiring/blocks_instance_wiring.dart';
import 'package:nai_launcher/presentation/wiring/blocks_preferences.dart';
import 'style_explore_backend.dart';
import 'style_explore_mapping.dart';

Future<int?> insertStyleExploreBlock(
  BuildContext context,
  WidgetRef ref,
  String id, {
  String? scope,
  int? offset,
  bool Function()? alive,
  bool asText = false,
}) async {
  try {
    final original = ref
        .read(promptBlockLibraryNotifierProvider)
        .valueOrNull
        ?.blockById(id);
    if (original == null) throw StateError(context.l10n.blocks_missing);
    final target = ref.read(pillActiveEditorTargetProvider);
    final lane = scope ?? target?.scope ?? PillScopes.main;
    final caret =
        offset ??
        target?.caret ??
        ref.read(pillWorkspaceProvider(lane)).document.text.length;
    final write = ref
        .read(styleExploreBackendProvider)
        .captureDraft(
          alive: () {
            if (!context.mounted ||
                alive?.call() == false ||
                (scope == null &&
                    ref.read(pillActiveEditorTargetProvider) != target)) {
              return false;
            }
            final latest = ref
                .read(promptBlockLibraryNotifierProvider)
                .valueOrNull
                ?.blockById(id);
            return latest != null &&
                latest.copyWith(
                      useCount: original.useCount,
                      updatedAt: original.updatedAt,
                    ) ==
                    original;
          },
        );
    var inserted = 0;
    await write(() {
      if (asText) {
        final nextCaret = insertPromptBlockAsText(
          ref,
          scope: lane,
          offset: caret,
          blockId: id,
        );
        inserted = nextCaret - caret;
        if (target != null && scope == null) {
          ref.read(pillActiveEditorTargetProvider.notifier).state = (
            scope: lane,
            caret: nextCaret,
          );
        }
      } else {
        inserted = insertPromptBlockBundle(
          ref,
          scope: lane,
          offset: caret,
          blockId: id,
        );
      }
      final coordinator = ref.read(pillRollCoordinatorProvider);
      if (ref.exists(pillWorkspaceProvider(PillScopes.main))) {
        coordinator.syncLaneProjection(
          PillScopes.main,
          ref.read(pillWorkspaceProvider(PillScopes.main)).projection,
        );
      }
      if (ref.exists(pillWorkspaceProvider(PillScopes.negative))) {
        coordinator.syncLaneProjection(
          PillScopes.negative,
          ref.read(pillWorkspaceProvider(PillScopes.negative)).projection,
        );
      }
    });
    await ref.read(blocksPreferencesProvider.notifier).recordUse(id);
    return inserted;
  } catch (_) {
    if (context.mounted) {
      AppToast.error(context, context.l10n.styleExplore_operationFailed);
    }
    return null;
  }
}

/// 打开探索页“随机变量”实例卡：直接复用正式的 [BlockInstanceWiring]（含完整
/// V5 预设/目录/临时内容/库定位能力），通过 [commitWrite] 接入探索页草稿备份与并发护栏。
Future<void> openStyleExploreVariable(
  BuildContext context,
  WidgetRef ref,
  int index,
) async {
  final instances = styleExploreVariableInstances(
    ref.read(pillWorkspaceProvider(PillScopes.main)).document,
  );
  if (index < 0 || index >= instances.length) return;
  final marker = instances[index].key;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: Colors.transparent,
      child: BlockInstanceWiring(
        scope: PillScopes.main,
        marker: marker,
        allowEvolutionToggle: true,
        onDismiss: () {
          if (dialogContext.mounted) {
            Navigator.of(dialogContext).pop();
          }
        },
        commitWrite: (write, {required alive, required unchanged}) async {
          final guarded = ref
              .read(styleExploreBackendProvider)
              .captureDraft(alive: () => alive() && unchanged());
          await guarded(write);
          return true;
        },
      ),
    ),
  );
}

/// 快捷切换探索页主提示词中第 [index] 个随机变量的「遗传目标」开关。
Future<void> toggleStyleExploreVariableEvolution(
  BuildContext context,
  WidgetRef ref,
  int index,
) async {
  final doc = ref.read(pillWorkspaceProvider(PillScopes.main)).document;
  final instances = styleExploreVariableInstances(doc);
  if (index < 0 || index >= instances.length) return;
  final marker = instances[index].key;
  final write = ref
      .read(styleExploreBackendProvider)
      .captureDraft(
        alive: () =>
            context.mounted &&
            ref.read(pillWorkspaceProvider(PillScopes.main)).document == doc,
      );
  await write(() {
    ref
        .read(pillWorkspaceProvider(PillScopes.main).notifier)
        .toggleEvolution(marker);
  });
}
