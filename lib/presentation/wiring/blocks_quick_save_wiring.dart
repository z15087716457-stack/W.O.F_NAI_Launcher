import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/localization_extension.dart';
import '../../core/utils/pill_roll_engine.dart';
import '../../data/models/prompt_block/pill_document.dart';
import '../providers/pill_roll_coordinator.dart';
import '../providers/pill_workspace_provider.dart';
import '../providers/prompt_block_library_provider.dart';
import '../ui/blocks/blocks_contract.dart';
import '../utils/prompt_block_bundle_insertion.dart';
import '../utils/prompt_block_bundle_undo.dart';
import '../widgets/common/app_toast.dart';
import '../widgets/prompt/blocks/prompt_block_colors.dart';
import 'blocks_actions.dart';
import 'blocks_generation_target.dart';
import 'blocks_preferences.dart';

Future<void> showBlockQuickSave(
  BuildContext context,
  WidgetRef ref,
  TextEditingController controller, {
  String? scope,
  String? sectionId,
  ValueChanged<String>? onChanged,
}) async {
  final before = controller.value;
  final selection = before.selection;
  if (!selection.isValid || selection.isCollapsed) return;
  final selected = selection.textInside(before.text);
  final atoms = PillRollEngine.splitTopLevelAtoms(selected);
  if (atoms.isEmpty) return;
  final library = ref.read(promptBlockLibraryNotifierProvider).valueOrNull;
  if (library == null) return;
  final guard = ref.read(blocksGenerationTargetProvider);
  final preferencesNotifier = ref.read(blocksPreferencesProvider.notifier);
  final prefs =
      ref.read(blocksPreferencesProvider).valueOrNull ??
      const BlocksPreferences();
  final laneBefore = scope == null
      ? null
      : ref.read(pillWorkspaceProvider(scope)).document;

  final part = sectionId == null ? null : laneBefore?.body(sectionId);
  if (sectionId != null && part?.text != before.text) return;
  final base = part?.start ?? 0;
  var replaceSelection = scope != null && prefs.replaceSelection;
  final host = BlocksActions(ref, context, () => context.mounted);
  final block = await host.edit(
    titleOverride: context.l10n.blocks_saveAsBlock,
    initialDraft: BlockDraft(
      title: atoms.first,
      atoms: atoms,
      color: Color(prefs.quickColor),
    ),
    initialReplaceSelection: scope == null ? null : replaceSelection,
    onReplaceSelectionChanged: scope == null
        ? null
        : (v) => replaceSelection = v,
  );
  if (block == null || !context.mounted) return;

  await host.run(() async {
    await preferencesNotifier.change(
      (p) => p.copyWith(
        quickColor: promptBlockColorFromString(block.color).toARGB32(),
        replaceSelection: scope == null ? p.replaceSelection : replaceSelection,
      ),
    );
    if (!context.mounted) return;
    if (replaceSelection && scope != null) {
      final committed = await guard.commit(
        () {
          final notifier = ref.read(pillWorkspaceProvider(scope).notifier);
          final peerScope = peerPromptScope(scope);
          final replacedText = laneBefore!.text.replaceRange(
            base + selection.start,
            base + selection.end,
            '',
          );
          final removesPairedPeer = laneBefore.instances.entries.any(
            (entry) =>
                entry.value.bundleId != null &&
                !replacedText.contains(entry.key),
          );
          final addsPairedPeer =
              peerScope != null && block.negativeContent.trim().isNotEmpty;
          late int added;
          void replaceInSingleStep() {
            notifier.editAsSingleStep(() {
              notifier.setText(replacedText);
              added = insertPromptBlockBundle(
                ref,
                scope: scope,
                offset: base + selection.start,
                blockId: block.id,
              );
            });
          }

          if (peerScope != null && (removesPairedPeer || addsPairedPeer)) {
            ref.read(promptBlockTransactionCoordinatorProvider).runTransaction(
              () {
                if (removesPairedPeer && addsPairedPeer) {
                  ref
                      .read(pillWorkspaceProvider(peerScope).notifier)
                      .editAsSingleStep(replaceInSingleStep);
                } else {
                  replaceInSingleStep();
                }
              },
            );
          } else {
            replaceInSingleStep();
          }
          final updated = ref.read(pillWorkspaceProvider(scope)).document;
          final next = sectionId == null
              ? updated.text
              : updated.body(sectionId)?.text ?? '';
          controller.value = TextEditingValue(
            text: next,
            selection: TextSelection.collapsed(offset: selection.start + added),
          );
          onChanged?.call(next);
          ref.read(pillActiveEditorTargetProvider.notifier).state = (
            scope: scope,
            caret: base + selection.start + added,
          );
          for (final lane in PillWorkspaceNotifier.activeScopes.toList()) {
            ref
                .read(pillRollCoordinatorProvider)
                .syncLaneProjection(
                  lane,
                  ref.read(pillWorkspaceProvider(lane)).projection,
                );
          }
        },
        alive: () => context.mounted,
        unchanged: () =>
            controller.text == before.text &&
            controller.selection == selection &&
            ref.read(pillWorkspaceProvider(scope)).document == laneBefore,
      );
      if (committed) {
        await preferencesNotifier.recordUse(block.id);
      }
    }
    if (context.mounted) {
      AppToast.success(context, context.l10n.blocks_saveAsBlock);
    }
  });
}
