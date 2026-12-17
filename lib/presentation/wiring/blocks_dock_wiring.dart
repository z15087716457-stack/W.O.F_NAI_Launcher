import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/localization_extension.dart';
import '../providers/layout_state_provider.dart';
import '../providers/pill_workspace_provider.dart';
import '../providers/prompt_block_library_provider.dart';
import '../providers/prompt_block_palette_provider.dart';
import '../ui/blocks/blocks_contract.dart';
import '../ui/blocks/blocks_dock.dart';
import '../widgets/prompt/blocks/prompt_block_drag_data.dart';
import 'blocks_actions.dart';
import 'blocks_library_backend.dart';
import 'blocks_mapping.dart';
import 'blocks_preferences.dart';
import '../../core/rag/rag_settings.dart';
import '../../core/rag/rag_text_search.dart';
import '../providers/rag_provider.dart';
import 'blocks_rag_wiring.dart';
import 'generation_blocks_dock.dart';

// Keep the tree through page changes, with a fresh state on each app launch.
final _expandedDockFoldersProvider = StateProvider<Set<String>>((ref) => {});

class BlocksDockWiring extends ConsumerStatefulWidget {
  const BlocksDockWiring({
    super.key,
    this.fallbackScope = PillScopes.main,
    this.onInsert,
    this.onInsertWithMode,
    this.selection,
  });
  final BlocksDockSelection? selection;
  final String fallbackScope;
  final Future<void> Function(String id)? onInsert;
  final Future<void> Function(String id, BlockInsertMode mode)?
  onInsertWithMode;
  @override
  ConsumerState<BlocksDockWiring> createState() => _BlocksDockWiringState();
}

class _BlocksDockWiringState extends ConsumerState<BlocksDockWiring> {
  String _query = '';
  BlocksDockFilter _filter = const BlocksDockFilter.all();
  Set<String>? _pickerFolders;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(promptBlockLibraryNotifierProvider);
    final prefs =
        ref.watch(blocksPreferencesProvider).valueOrNull ??
        const BlocksPreferences();
    final library =
        state.valueOrNull ??
        PromptBlockLibraryState(blocks: const [], folders: const []);
    final picker = widget.selection;
    final expandedFolders = picker == null
        ? ref.watch(_expandedDockFoldersProvider)
        : _pickerFolders ??
              {
                ...ref.read(_expandedDockFoldersProvider),
                if (library.folders.isEmpty) '',
              };
    final filter =
        _filter.folderId != null &&
            !_filter.isUncategorized &&
            library.folderById(_filter.folderId!) == null
        ? const BlocksDockFilter.all()
        : _filter;
    final scope = filter.favorites
        ? const BlocksScope.favorites()
        : filter.isUncategorized
        ? const BlocksScope.uncategorized()
        : filter.folderId == null
        ? const BlocksScope.all()
        : BlocksScope.folder(filter.folderId!);
    final searching = _query.trim().isNotEmpty;
    Iterable<String> searchIds() {
      final blocks = filter.favorites
          ? library.favoriteBlocks
          : filter.isUncategorized
          ? library.blocksInFolder(null)
          : filter.isAll
          ? library.blocks
          : library.blocksInFolderTree(filter.folderId);
      return blocks.map((block) => block.id);
    }

    final semantic = !searching
        ? const <RagSearchHit>[]
        : ref
                  .watch(
                    ragTextSearchProvider(
                      RagTextQuery(
                        source: RagSource.blocks,
                        query: _query.trim(),
                        allowed: searchIds(),
                      ),
                    ),
                  )
                  .asData
                  ?.value ??
              const <RagSearchHit>[];
    // Browsing a large library only needs the visible folder rows. Avoid
    // splitting every block's contents again for each selection.
    final data = picker != null && !searching
        ? null
        : mapBlocksLibrary(
            library,
            preferences: prefs.copyWith(scope: scope),
            query: _query,
            semanticIds: semantic.map((hit) => hit.id).toList(),
          );
    final folders = data?.folders ?? blockFoldersOf(library, expandedFolders);
    final host = BlocksActions(ref, context, () => mounted && context.mounted);
    final backend = ref.read(blocksLibraryBackendProvider);
    Future<void> edit(String? id) async {
      await ref.read(promptBlockLibraryNotifierProvider.future);
      if (mounted) {
        await host.edit(
          id: id,
          folderId: filter.isUncategorized ? null : filter.folderId,
        );
      }
    }

    final groups = <BlocksDockGroup>[];
    if (!searching && !filter.favorites) {
      final folderId = filter.folderId;
      if (folderId != null) {
        final blocks = filter.isUncategorized
            ? library.blocksInFolder(null)
            : library.blocksInFolderTree(folderId);
        groups.add(
          BlocksDockGroup(
            id: folderId,
            name: filter.isUncategorized
                ? context.l10n.blocks_uncategorized
                : library.folderPath(folderId),
            count: blocks.length,
            blocks: blocks.map((b) => blockDataOf(b, library)).toList(),
          ),
        );
      } else {
        final root = library.blocksInFolder(null);
        final rootExpanded = expandedFolders.contains('');
        groups.add(
          BlocksDockGroup(
            id: '',
            name: context.l10n.blocks_uncategorized,
            count: root.length,
            expanded: rootExpanded,
            blocks: rootExpanded
                ? root.map((b) => blockDataOf(b, library)).toList()
                : const [],
          ),
        );

        // 与块管理页共用深度优先的目录顺序和子树计数。
        final expandedParents = <String>{};
        for (final folder in folders) {
          if (folder.parentId != null &&
              !expandedParents.contains(folder.parentId)) {
            continue;
          }
          final expanded = expandedFolders.contains(folder.id);
          if (expanded) expandedParents.add(folder.id);
          groups.add(
            BlocksDockGroup(
              id: folder.id,
              name: folder.name,
              count: folder.count,
              depth: folder.depth,
              hasChildren: folder.hasChildren,
              expanded: expanded,
              blocks: expanded
                  ? library
                        .blocksInFolder(folder.id)
                        .map((b) => blockDataOf(b, library))
                        .toList()
                  : const [],
            ),
          );
        }
      }
    }
    List<BlockData> recent() {
      if (picker != null && (searching || !filter.isAll)) return const [];
      final previouslyUsed =
          library.blocks.where((block) => block.useCount > 0).toList()
            ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return recentBlocks(library, [
        ...prefs.recentIds,
        ...previouslyUsed.map((block) => block.id),
      ]).take(8).map((b) => blockDataOf(b, library)).toList();
    }

    void insert(String id, BlockInsertMode mode) => host.run(() {
      final byMode = widget.onInsertWithMode;
      if (byMode != null) return byMode(id, mode);
      final target = widget.onInsert;
      if (target != null) return target(id);
      return insertGenerationDockBlock(
        ref,
        id,
        fallbackScope: widget.fallbackScope,
        asText: mode == BlockInsertMode.text,
      );
    });

    return Material(
      type: MaterialType.transparency,
      child: BlocksDock(
        selection: picker,
        data: BlocksDockViewData(
          total: library.blocks.length,
          loading: state.isLoading,
          query: _query,
          filter: filter,
          insertMode: prefs.dockInsertMode,
          chips: [
            for (final f in folders.where((folder) => folder.depth == 0))
              BlocksDockChip(id: f.id, name: f.name, count: f.count),
          ],
          favorites: picker != null && (searching || filter.folderId != null)
              ? const []
              : library.favoriteBlocks
                    .map((b) => blockDataOf(b, library))
                    .toList(),
          recent: recent(),
          groups: groups,
          results: data?.blocks ?? const [],
          rag: blocksRagStatus(ref, context),
        ),
        actions: BlocksDockActions(
          onQueryChanged: (value) => setState(() => _query = value),
          onFilterChanged: (value) => setState(() {
            _filter = value;
            _query = '';
          }),
          onInsert:
              picker?.onToggle ?? (id) => insert(id, prefs.dockInsertMode),
          onInsertWithMode: picker == null ? insert : null,
          onInsertModeChanged: picker != null
              ? null
              : (mode) =>
                    host.preference((p) => p.copyWith(dockInsertMode: mode)),
          dragDataOf: (id) => PromptBlockDragData(
            blockId: id,
            insertAsText: prefs.dockInsertMode == BlockInsertMode.text,
          ),
          onCreate: () => host.run(() => edit(null)),
          onEdit: (id) => host.run(() => edit(id)),
          onOpenLibrary: () => host.showInLibrary(null),
          onShowInLibrary: host.showInLibrary,
          onClose: () => host.run(
            () => ref
                .read(layoutStateNotifierProvider.notifier)
                .setBlockLibraryPanelExpanded(false),
          ),
          onToggleGroup: (id, expanded) {
            Set<String> toggle(Set<String> current) =>
                expanded ? {...current, id} : (Set.of(current)..remove(id));
            if (picker != null) {
              setState(() => _pickerFolders = toggle(expandedFolders));
            } else {
              ref.read(_expandedDockFoldersProvider.notifier).update(toggle);
            }
          },
          onSetFavorite: (id, value) => host.run(
            () => backend.serialize(
              () => backend.notifier.setFavorite([id], value),
            ),
          ),
          onAddToPalette: (id) => host.run(
            () => ref
                .read(promptBlockPaletteNotifierProvider.notifier)
                .addBlock(id),
          ),
        ),
      ),
    );
  }
}
