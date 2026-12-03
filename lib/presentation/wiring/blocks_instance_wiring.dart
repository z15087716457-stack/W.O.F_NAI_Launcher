import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/localization_extension.dart';
import '../../core/utils/pill_roll_engine.dart';
import '../../data/models/prompt_block/pill_document.dart';
import '../../data/models/prompt_block/prompt_block.dart';
import '../providers/pill_roll_coordinator.dart';
import '../providers/pill_workspace_provider.dart';
import '../providers/prompt_block_library_provider.dart';
import '../ui/blocks/blocks_contract.dart';
import '../ui/blocks/blocks_instance.dart';
import '../utils/prompt_block_instance_bundle.dart';
import '../utils/prompt_block_instance_display.dart';
import 'blocks_actions.dart';
import 'blocks_generation_target.dart';
import 'blocks_mapping.dart';

List<BlockDrawn> blockDrawnOf(String text) => [
  for (final atom in PillRollEngine.splitTopLevelAtoms(text))
    if (RegExp(r'^([-+]?\d+(?:\.\d+)?)::([\s\S]*)::$').firstMatch(atom)
        case final match?)
      BlockDrawn(match.group(2)!.trim(), double.parse(match.group(1)!))
    else
      BlockDrawn(atom),
];

typedef BlockInstanceCommit =
    Future<bool> Function(
      FutureOr<void> Function() write, {
      required bool Function() alive,
      required bool Function() unchanged,
    });

class BlockInstanceWiring extends ConsumerWidget {
  const BlockInstanceWiring({
    super.key,
    required this.scope,
    required this.marker,
    required this.onDismiss,
    this.allowEvolutionToggle = false,
    this.occurrence = 0,
    this.commitWrite,
  });
  final String scope;
  final String marker;
  final int occurrence;
  final VoidCallback onDismiss;
  final bool allowEvolutionToggle;
  final BlockInstanceCommit? commitWrite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(pillWorkspaceProvider(scope));
    final instance = workspace.document.instances[marker];
    final library =
        ref.watch(promptBlockLibraryNotifierProvider).valueOrNull ??
        PromptBlockLibraryState(blocks: const [], folders: const []);
    if (instance == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onDismiss());
      return const SizedBox.shrink();
    }
    final bundle = readPromptBlockInstanceBundle(ref, scope, marker);
    for (final member in bundle.members) {
      ref.watch(pillWorkspaceProvider(member.scope));
    }
    final block = library.blockById(instance.blockId);
    final source = bundle.members.firstWhere(
      (m) => m.instance.settings.hasRoll,
      orElse: () => BundleMember(scope, marker, instance),
    );
    final settings = source.instance.settings;
    final atoms = instance.useNegativeContent
        ? block?.negativeAtomsOrSplit ?? <String>[]
        : block?.atomsOrSplit ?? <String>[];
    final send = ref
        .read(pillWorkspaceProvider(scope).notifier)
        .projectionForMarker(marker);
    final index = atoms.isEmpty
        ? 0
        : (instance.sequenceCursor -
                  (instance.lastRollCount ?? instance.settings.countMin)) %
              atoms.length;
    final host = BlocksActions(ref, context, () => context.mounted);
    final updates = [
      for (final member in bundle.members)
        (
          ref.read(pillWorkspaceProvider(member.scope).notifier),
          member.marker,
          member.instance,
          member.scope,
        ),
    ];
    bool current() =>
        context.mounted &&
        updates.every(
          (entry) => identical(
            ref
                .read(pillWorkspaceProvider(entry.$4))
                .document
                .instances[entry.$2],
            entry.$3,
          ),
        );
    void syncLanes() {
      final coordinator = ref.read(pillRollCoordinatorProvider);
      for (final entry in updates) {
        final laneProvider = pillWorkspaceProvider(entry.$4);
        if (ref.exists(laneProvider)) {
          coordinator.syncLaneProjection(
            entry.$4,
            ref.read(laneProvider).projection,
          );
        }
      }
    }

    void each(
      void Function(PillWorkspaceNotifier, String, PillInstance) action,
    ) {
      if (!current()) return;
      for (final entry in updates) {
        action(entry.$1, entry.$2, entry.$3);
      }
      syncLanes();
    }

    Future<bool> commit(
      FutureOr<void> Function() write, {
      required bool Function() alive,
      required bool Function() unchanged,
    }) {
      final custom = commitWrite;
      if (custom != null) {
        return custom(write, alive: alive, unchanged: unchanged);
      }
      return ref
          .read(blocksGenerationTargetProvider)
          .commit(write, alive: alive, unchanged: unchanged);
    }

    final standalone = isStandaloneTemp(instance);
    final missing = standalone
        ? standaloneTempBlock(instance, context.l10n.blocks_tempLabel)
        : PromptBlock.create(
            id: instance.blockId,
            title: context.l10n.blocks_missing,
            content: '',
          );
    Future<void> expand([String? content, String? negative]) =>
        host.run(() async {
          final applied = await commit(
            () {
              ref
                  .read(pillWorkspaceProvider(scope).notifier)
                  .expandMarker(
                    marker,
                    occurrence: occurrence,
                    tempContent: content,
                    tempNegativeContent: negative,
                  );
              syncLanes();
            },
            alive: () => context.mounted,
            unchanged: current,
          );
          if (applied && context.mounted) onDismiss();
        });
    return Material(
      type: MaterialType.transparency,
      child: BlockInstanceCard(
        data: BlockInstanceViewData(
          block: blockDataOf(
            instance.temporary
                ? (block ?? missing).copyWith(
                    content: instance.temp!.content,
                    atoms: null,
                    negativeContent: instance.temp!.negativeContent ?? '',
                    negativeAtoms: null,
                  )
                : block ?? missing,
            library,
          ),
          settings: toBlockRollSettings(
            instance.temporary ? PillInstanceSettings.fixedDefault : settings,
          ),
          temporary: instance.temporary,
          standalone: standalone,
          tempContent: instance.temp?.content,
          tempNegativeContent: instance.temp?.negativeContent,
          tempTranslations: instance.temp?.translations ?? const [],
          tempNegativeTranslations:
              instance.temp?.negativeTranslations ?? const [],
          originalContent: instance.temp?.originalContent,
          originalNegativeContent: instance.temp?.originalNegativeContent,
          editedAt: instance.temp?.editedAt,
          editedBy: instance.temp?.editedBy,
          folders: instance.temporary
              ? blockFoldersOf(library, const {})
              : const [],
          locked: source.instance.locked,
          enabled: instance.enabled,
          drawn: blockDrawnOf(send),
          send: send,
          skipped:
              !instance.temporary &&
              instance.settings.hasRoll &&
              instance.currentRoll == '' &&
              instance.enabled,
          seqIndex: index,
          seqCount: instance.lastRollCount ?? instance.settings.countMin,
          prevText: atoms.isEmpty ? null : atoms[(index - 1) % atoms.length],
          nextText: atoms.isEmpty ? null : atoms[(index + 1) % atoms.length],
          side: block?.negativeContent.isNotEmpty == true
              ? (bundle.mask == 3
                    ? BlockScopeSide.both
                    : bundle.mask == 2
                    ? BlockScopeSide.negative
                    : BlockScopeSide.positive)
              : null,
          evolution: allowEvolutionToggle
              ? source.instance.evolutionEnabled
              : null,
          missing: block == null && !standalone,
          catalog: blocksParamCatalogWithReader(ref.read),
        ),
        actions: BlockInstanceActions(
          onEditTempContent: (content, negative) => host.run(() async {
            await commit(
              () {
                ref
                    .read(pillWorkspaceProvider(scope).notifier)
                    .editTempContent(
                      marker,
                      content,
                      negative,
                      occurrence: occurrence,
                    );
                syncLanes();
              },
              alive: () => context.mounted,
              unchanged: current,
            );
            if (context.mounted) onDismiss();
          }),
          onRevertTemp: !instance.temporary || standalone
              ? null
              : () => host.run(() async {
                  await commit(
                    () {
                      ref
                          .read(pillWorkspaceProvider(scope).notifier)
                          .revertTemp(marker);
                      syncLanes();
                    },
                    alive: () => context.mounted,
                    unchanged: current,
                  );
                }),
          onSaveTempAsNewBlock: !instance.temporary
              ? null
              : (title, folderId) => host.run(() async {
                  final notifier = ref.read(
                    pillWorkspaceProvider(scope).notifier,
                  );
                  final allowed = await commit(
                    () {},
                    alive: () => context.mounted,
                    unchanged: current,
                  );
                  if (allowed) {
                    await notifier.saveTempAsNewBlock(
                      marker,
                      title: title,
                      folderId: folderId,
                    );
                  }
                }),
          onReroll: () {
            if (!current()) return;
            if (commitWrite != null) {
              unawaited(
                host.run(
                  () => commit(
                    () {
                      rollPromptBlockBundle(ref, scope, marker);
                      syncLanes();
                    },
                    alive: () => context.mounted,
                    unchanged: current,
                  ),
                ),
              );
            } else {
              rollPromptBlockBundle(ref, scope, marker);
              syncLanes();
            }
          },
          onStep: (delta) {
            if (!current()) return;
            if (commitWrite != null) {
              unawaited(
                host.run(
                  () => commit(
                    () {
                      rollPromptBlockBundle(
                        ref,
                        scope,
                        marker,
                        direction: delta,
                      );
                      syncLanes();
                    },
                    alive: () => context.mounted,
                    unchanged: current,
                  ),
                ),
              );
            } else {
              rollPromptBlockBundle(ref, scope, marker, direction: delta);
              syncLanes();
            }
          },
          onLockChanged: (value) {
            if (!current()) return;
            void apply() => each((n, marker, i) {
              if (i.locked != value) n.toggleLocked(marker);
            });
            if (commitWrite != null) {
              unawaited(
                host.run(
                  () => commit(apply, alive: () => context.mounted, unchanged: current),
                ),
              );
            } else {
              apply();
            }
          },
          onEnabledChanged: (value) {
            if (!current()) return;
            void apply() => each((n, marker, i) {
              if (i.enabled != value) n.toggleEnabled(marker);
            });
            if (commitWrite != null) {
              unawaited(
                host.run(
                  () => commit(apply, alive: () => context.mounted, unchanged: current),
                ),
              );
            } else {
              apply();
            }
          },
          onEvolutionChanged: !allowEvolutionToggle
              ? null
              : (value) {
                  if (!settings.hasRoll || !instance.enabled || !current()) {
                    return;
                  }
                  unawaited(
                    host.run(
                      () => commit(
                        () {
                          // 仅在正向主框启用遗传标记，禁止向负向 UC 框传播。
                          for (final entry in updates) {
                            if (entry.$4 == PillScopes.main &&
                                entry.$3.evolutionEnabled != value) {
                              entry.$1.toggleEvolution(entry.$2);
                            }
                          }
                        },
                        alive: () => context.mounted,
                        unchanged: current,
                      ),
                    ),
                  );
                },
          onModeChanged: (mode) {
            if (!current()) return;
            void apply() => each(
              (n, marker, i) => n.updateInstanceSettings(
                marker,
                settings.copyWith(
                  mode:
                      bundle.isPaired &&
                          bundle.mask & (i.useNegativeContent ? 2 : 1) == 0
                      ? PillRollMode.fixed
                      : PillRollMode.values.byName(mode.name),
                ),
              ),
            );
            if (commitWrite != null) {
              unawaited(
                host.run(
                  () => commit(apply, alive: () => context.mounted, unchanged: current),
                ),
              );
            } else {
              apply();
            }
          },
          onSaveSettings: (value) {
            if (!current()) return;
            void apply() => each(
              (n, marker, i) => n.updateInstanceSettings(
                marker,
                toPillSettings(value).copyWith(
                  mode:
                      bundle.isPaired &&
                          bundle.mask & (i.useNegativeContent ? 2 : 1) == 0
                      ? PillRollMode.fixed
                      : PillRollMode.values.byName(value.mode.name),
                ),
              ),
            );
            if (commitWrite != null) {
              unawaited(
                host.run(
                  () => commit(apply, alive: () => context.mounted, unchanged: current),
                ),
              );
            } else {
              apply();
            }
          },
          onSideChanged: (side) {
            if (!current()) return;
            void apply() {
              updatePromptBlockBundleScope(
                ref,
                scope,
                marker,
                side == BlockScopeSide.both
                    ? 3
                    : side == BlockScopeSide.negative
                    ? 2
                    : 1,
              );
              syncLanes();
            }

            if (commitWrite != null) {
              unawaited(
                host.run(
                  () => commit(apply, alive: () => context.mounted, unchanged: current),
                ),
              );
            } else {
              apply();
            }
          },
          onEditBlock: () {
            if (block != null) host.edit(id: block.id);
          },
          onExpand: expand,
          onExpandTempContent: expand,
          onRemove: () {
            if (current()) {
              removePromptBlockBundle(ref, scope, marker);
              onDismiss();
            }
          },
          onApplyParams: () {
            if (block != null) host.applyParams(block.id);
          },
          onShowInLibrary: () {
            onDismiss();
            host.showInLibrary(instance.blockId);
          },
          onCopySend: () =>
              host.run(() => Clipboard.setData(ClipboardData(text: send))),
          sample: (rules, times) {
            final rng = Random();
            var cursor = instance.sequenceCursor;
            return List.generate(times.clamp(0, 100), (_) {
              final s = toPillSettings(rules);
              if (s.mode == PillRollMode.fixed) {
                return [for (final atom in atoms) BlockDrawn(atom)];
              }
              if (s.mode == PillRollMode.sequential) {
                final result = PillRollEngine.rollInstanceSequential(
                  settings: s,
                  atoms: atoms,
                  cursor: cursor,
                  rng: rng,
                );
                cursor = result.$2;
                return blockDrawnOf(result.$1);
              }
              return blockDrawnOf(
                PillRollEngine.rollInstance(
                  settings: s,
                  atoms: atoms,
                  rng: rng,
                ),
              );
            });
          },
        ),
      ),
    );
  }
}
