import 'package:nai_launcher/core/utils/primary_activator.dart';
import 'dart:async';
import 'dart:io';

import '../../services/image_clipboard_service.dart';

import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:flutter/services.dart';
import '../../widgets/common/text_editing_shortcuts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nai_launcher/core/utils/localization_extension.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/storage_keys.dart';
import '../../../core/shortcuts/default_shortcuts.dart';
import '../../../core/shortcuts/shortcut_config.dart';
import '../../providers/shortcuts_provider.dart';
import '../../ui/kit/ui_context_menu.dart';
import '../../ui/viewer/viewer_contract.dart' show ViewerCommand;
import '../../wiring/image_viewer_mapping.dart' show viewerKeysOf;
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/file_explorer_utils.dart';
import '../../../core/utils/gallery_path_utils.dart';
import '../../../core/utils/zip_utils.dart';
import '../../../data/models/gallery/gallery_category.dart';
import '../../../data/models/gallery/image_collection.dart';
import '../../../data/models/gallery/local_image_record.dart';
import '../../../data/models/gallery/nai_image_metadata.dart';
import '../../../data/repositories/gallery_category_repository.dart';
import '../../../data/repositories/gallery_folder_repository.dart';
import '../../../data/services/gallery/gallery_column_width_store.dart';
import '../../../data/services/gallery/gallery_filter_service.dart';
import '../../../data/services/gallery/gallery_group_mode.dart';
import '../../../data/services/gallery/gallery_nai_only_store.dart';
import '../../../data/services/gallery/gallery_sort_store.dart';
import '../../../data/services/gallery/gallery_thumbnail_quality_store.dart';
import '../../../data/services/gallery/gallery_view_mode_store.dart';
import '../../providers/bulk_operation_provider.dart';
import '../../providers/collection_provider.dart';
import '../../providers/gallery_category_provider.dart';
import '../../providers/gallery_trash_provider.dart';
import '../../providers/image_generation_provider.dart';
import '../../providers/krita/krita_bridge_notifier.dart';
import '../../providers/local_gallery_focus_provider.dart';
import '../../providers/local_gallery_provider.dart';
import '../../providers/gallery_stacks_provider.dart';
import '../../widgets/gallery/gallery_stack_controls.dart';
import '../../providers/selection_mode_provider.dart';
import '../../router/app_router.dart';
import '../../router/gallery_navigation_request.dart';
import '../../services/image_workflow_launcher.dart';
import '../../ui/gallery/gallery_delete_dialog.dart';
import '../../ui/kit/ui_colors.dart';
import '../../ui/kit/ui_glyph.dart';
import '../../ui/kit/ui_text.dart';
import '../../utils/asset_protection_guard.dart';
import '../../utils/gallery_category_label.dart';
import '../../utils/gallery_source_add_flow.dart';
import '../../utils/image_viewer_opener.dart';
import '../../utils/krita_send_helper.dart';
import '../../utils/local_gallery_metadata_resolver.dart';
import '../../utils/local_gallery_reference_factory.dart';
import '../../utils/metadata_import_coordinator.dart';
import '../../utils/precise_ref_library_import_helper.dart';
import '../../widgets/bulk_metadata_edit_dialog.dart';
import '../../widgets/collection_select_dialog.dart';
import '../../widgets/common/app_toast.dart';
import '../../widgets/common/precise_reference_type_dialog.dart';
import '../../widgets/common/prototype_typography_scope.dart';
import '../../widgets/common/themed_confirm_dialog.dart';
import '../../widgets/common/themed_input_dialog.dart';
import '../../widgets/drop/image_destination_dialog.dart';
import '../../widgets/gallery/category_picker_dialog.dart';
import '../../widgets/gallery/date_range_picker_dialog.dart';
import '../../widgets/gallery/gallery_add_menu_button.dart';
import '../../widgets/gallery/gallery_category_tree_view.dart';
import '../../widgets/gallery/gallery_favorite_menu.dart';
import '../../widgets/gallery/gallery_floating_bulk_bar.dart';
import '../../widgets/gallery/gallery_inspector_panel.dart';
import '../../widgets/gallery/gallery_state_views.dart';
import '../../../data/services/gallery/gallery_delete_pool_store.dart';
import '../../widgets/gallery/local_gallery_filter_bar.dart';
import '../../widgets/gallery/local_gallery_toolbar.dart';
import '../../widgets/gallery/local_image_context_menu.dart';
import '../../widgets/gallery/timeline/gallery_timeline_view.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../../widgets/shortcuts/shortcut_aware_widget.dart';

/// 本地画廊屏幕：侧栏 / 连续时间线 / 右侧详情三栏。
class LocalGalleryScreen extends StatelessWidget {
  const LocalGalleryScreen({super.key, this.navigationRequest});

  final GalleryNavigationRequest? navigationRequest;

  @override
  Widget build(BuildContext context) => PrototypeTypographyScope(
    family: 'Geist',
    child: _LocalGalleryContents(navigationRequest: navigationRequest),
  );
}

class _LocalGalleryContents extends ConsumerStatefulWidget {
  const _LocalGalleryContents({this.navigationRequest});

  final GalleryNavigationRequest? navigationRequest;

  @override
  ConsumerState<_LocalGalleryContents> createState() =>
      _LocalGalleryScreenState();
}

class _LocalGalleryScreenState extends ConsumerState<_LocalGalleryContents> {
  static const double _sidebarWidth = 240;
  static const double _minContentWidth = 560;

  final FocusNode _shortcutsFocusNode = FocusNode();
  final FocusNode _searchFocusNode = FocusNode(debugLabel: 'gallery-search');
  final GalleryTimelineController _timelineController =
      GalleryTimelineController();

  bool _showCategoryPanel = true;
  bool _inspectorVisible = true;
  AppLifecycleListener? _lifecycleListener;
  bool _galleryReady = false;
  bool _refreshingFromDisk = false;
  GalleryNavigationRequest? _handledNavigationRequest;

  late final _fileMonitor = ref.read(galleryFileMonitorProvider);
  bool _pageActive = false;
  bool _appActive = true;

  void _updateFileMonitoring() =>
      _fileMonitor.setActive(_galleryReady && _pageActive && _appActive);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pageActive = TickerMode.valuesOf(context).enabled;
    _updateFileMonitoring();
  }

  late final Map<String, VoidCallback> _shortcuts = {
    ShortcutIds.previousPage: () => _timelineController.scrollByViewport(-1),
    ShortcutIds.nextPage: () => _timelineController.scrollByViewport(1),
    ShortcutIds.refreshGallery: _refreshGallery,
    ShortcutIds.focusSearch: _focusSearch,
    ShortcutIds.enterSelectionMode: () => unawaited(_selectAllResults()),
    ShortcutIds.clearFilter: _clearFilters,
    ShortcutIds.toggleCategoryPanel: _toggleCategoryPanel,
    ShortcutIds.jumpToDate: () => unawaited(_jumpToDate()),
    ShortcutIds.openFolder: _openGalleryFolder,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _restoreGalleryPreferences();
      await _initializeGallery();
      if (!mounted) return;
      _galleryReady = true;
      try {
        await _fileMonitor.start();
      } catch (error) {
        if (!mounted) return;
        ref
            .read(localGalleryNotifierProvider.notifier)
            .reportFileChangeError(error);
      }
      if (!mounted) return;
      _updateFileMonitoring();
      await _applyNavigationRequest();
      if (mounted && widget.navigationRequest?.addFolder != true) {
        await _showFirstTimeTip();
      }
    });

    _appActive =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _lifecycleListener = AppLifecycleListener(
      onStateChange: (state) {
        _appActive = state == AppLifecycleState.resumed;
        _updateFileMonitoring();
      },
    );
  }

  @override
  void didUpdateWidget(_LocalGalleryContents oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_galleryReady &&
        !identical(oldWidget.navigationRequest, widget.navigationRequest)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_applyNavigationRequest());
      });
    }
  }

  Future<void> _applyNavigationRequest() async {
    final request = widget.navigationRequest;
    if (request == null || identical(request, _handledNavigationRequest)) {
      return;
    }
    _handledNavigationRequest = request;
    final criteria = request.criteria;
    if (criteria != null) {
      ref.read(galleryCategoryNotifierProvider.notifier).selectCategory(null);
      await ref
          .read(localGalleryNotifierProvider.notifier)
          .applyExternalFilter(criteria);
    }
    if (mounted &&
        identical(request, widget.navigationRequest) &&
        request.addFolder) {
      await _importFolder();
    }
  }

  @override
  void dispose() {
    _fileMonitor.setActive(false);
    _lifecycleListener?.dispose();
    _shortcutsFocusNode.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _refreshGallery() async {
    if (_refreshingFromDisk) return;
    setState(() => _refreshingFromDisk = true);
    try {
      await ref.read(localGalleryNotifierProvider.notifier).refreshFromDisk();
      if (!mounted) return;
      await _fileMonitor.updateRoots();
      if (!mounted) return;
      await ref
          .read(galleryCategoryNotifierProvider.notifier)
          .syncWithFileSystem();
    } finally {
      if (mounted) setState(() => _refreshingFromDisk = false);
    }
  }

  void _focusSearch() {
    _searchFocusNode.requestFocus();
  }

  /// Ctrl+A：选中当前结果的全部图片（进入多选）
  Future<void> _selectAllResults() async {
    final paths = await ref
        .read(localGalleryNotifierProvider.notifier)
        .getFilteredImagePaths();
    if (!mounted) return;
    final notifier = ref.read(localGallerySelectionNotifierProvider.notifier);
    notifier.enter();
    notifier.replaceSelection(paths);
  }

  void _clearFilters() {
    ref.read(localGalleryNotifierProvider.notifier).clearAllFilters();
  }

  void _toggleInspector() {
    setState(() => _inspectorVisible = !_inspectorVisible);
    unawaited(const GalleryInspectorVisibilityStore().save(_inspectorVisible));
  }

  @override
  Widget build(BuildContext context) {
    final bulkOpState = ref.watch(bulkOperationNotifierProvider);
    final categoryState = ref.watch(galleryCategoryNotifierProvider);
    ref.listen(galleryCategoryNotifierProvider.select((value) => value.error), (
      previous,
      error,
    ) {
      if (error == null) return;
      AppToast.error(context, error.localized(context.l10n));
      ref.read(galleryCategoryNotifierProvider.notifier).clearError();
    });
    // 当前查看的图片离开数据集（删除、换文件夹、筛选）时清空详情
    ref.listen(localGalleryNotifierProvider.select((s) => s.timeline), (
      previous,
      timeline,
    ) {
      final selected = ref
          .read(localGallerySelectionNotifierProvider)
          .selectedIds;
      if (selected.isNotEmpty) {
        final visible = selected
            .where((p) => timeline.indexOfPath(p) >= 0)
            .toList();
        if (visible.length != selected.length) {
          final selection = ref.read(
            localGallerySelectionNotifierProvider.notifier,
          );
          if (visible.isEmpty) {
            selection.exit();
          } else {
            selection.replaceSelection(visible);
          }
        }
      }
      final focused = ref.read(localGalleryFocusNotifierProvider);
      if (focused != null && timeline.indexOfPath(focused) < 0) {
        ref.read(localGalleryFocusNotifierProvider.notifier).clear();
      }
    });
    final theme = Theme.of(context);
    final state = ref.watch(
      localGalleryNotifierProvider.select(
        (s) => (
          error: s.error,
          collectionId: s.filterCriteria.collectionId,
          totalCount: s.totalCount,
        ),
      ),
    );

    final reuse = ref.watch(
      shortcutConfigNotifierProvider.select(
        (config) => viewerKeysOf(
          config.valueOrNull ?? ShortcutConfig.createDefault(),
        )[ViewerCommand.reuse]?.firstOrNull,
      ),
    );
    return PageShortcuts(
      contextType: ShortcutContext.gallery,
      shortcuts: _shortcuts,
      child: KeyboardListener(
        focusNode: _shortcutsFocusNode,
        autofocus: true,
        onKeyEvent: (event) => _handleKeyEvent(event, bulkOpState, reuse),
        child: Scaffold(
          backgroundColor: theme.colorScheme.surface,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final showSidebar =
                  _showCategoryPanel && constraints.maxWidth > 800;
              final pageWidth =
                  constraints.maxWidth - (showSidebar ? _sidebarWidth : 0);
              final inspectorAvailable =
                  pageWidth - galleryInspectorWidth >= _minContentWidth;
              final showInspector = _inspectorVisible && inspectorAvailable;
              return Row(
                children: [
                  if (showSidebar)
                    _buildSidebar(theme, categoryState, state.error),
                  Expanded(
                    child: Column(
                      children: [
                        LibraryWindowHeader(
                          inlineDragWidth: 17,
                          showCaptionDivider: true,
                          dragBelowCaptions: true,
                          child: LocalGalleryToolbar(
                            searchFocusNode: _searchFocusNode,
                            inspectorVisible: _inspectorVisible,
                            inspectorAvailable: inspectorAvailable,
                            onToggleInspector: _toggleInspector,
                            onOpenFolder: _openGalleryFolder,
                            onRefresh: _refreshGallery,
                            showCategoryPanel: _showCategoryPanel,
                            onToggleCategoryPanel: _toggleCategoryPanel,
                            onUndo: bulkOpState.canUndo ? _undo : null,
                            onRedo: bulkOpState.canRedo ? _redo : null,
                          ),
                        ),
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  children: [
                                    if (ref.watch(
                                          localGalleryNotifierProvider.select(
                                            (s) => s.browseScope,
                                          ),
                                        ) ==
                                        GalleryBrowseScope.trash)
                                      _buildTrashToolbar()
                                    else
                                      const LocalGalleryFilterBar(),
                                    Expanded(
                                      child: _buildBody(
                                        state.error,
                                        state.collectionId,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (showInspector)
                                SizedBox(
                                  width: galleryInspectorWidth,
                                  child: GalleryInspectorPanel(
                                    onReveal: _timelineController.reveal,
                                    reuseShortcut: reuse,
                                    onRestore:
                                        ref.watch(
                                              localGalleryNotifierProvider
                                                  .select((s) => s.browseScope),
                                            ) ==
                                            GalleryBrowseScope.trash
                                        ? (path) => _restoreTrash([path])
                                        : null,
                                    onAction: (record, action) =>
                                        _handleImageAction(record, action),
                                    onOpenViewer: _openViewerForPath,
                                    onClose: _toggleInspector,
                                    onFavoriteMenu: _showFavoriteMenu,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildSidebar(
    ThemeData theme,
    GalleryCategoryState categoryState,
    LocalGalleryError? error,
  ) {
    final collectionState = ref.watch(collectionNotifierProvider);
    final totalCount = ref.watch(
      localGalleryNotifierProvider.select((s) => s.totalCount),
    );
    // 「收藏」节点计数=收藏表计数：根-子集模型下子集成员必已入根
    // （进集合自动心形 + 启动迁移补写），收藏表即全集，不再叠加集合计数。
    final favoriteTotal = ref.watch(galleryFavoriteCountProvider).value ?? 0;
    final trashCount = ref.watch(galleryTrashCountProvider).value;

    return Container(
      width: _sidebarWidth,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border(right: BorderSide(color: theme.dividerColor)),
      ),
      child: Column(
        children: [
          SizedBox(
            height: localGalleryToolbarHeight,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                if (WindowChromeScope.activeOf(context))
                  const Positioned.fill(
                    child: WindowDragArea(key: Key('gallery-sidebar-drag')),
                  ),
                Padding(
                  padding: const EdgeInsets.only(left: 16, right: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: IgnorePointer(
                          child: Text(
                            context.l10n.localGallery_title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      GalleryAddMenuButton(
                        onCreateCategory: _createCategory,
                        onImportFolder: _importFolder,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Transform.translate(
              offset: const Offset(0, -1),
              child: GalleryCategoryTreeView(
                categories: categoryState.categories,
                totalImageCount: totalCount,
                favoriteCount: favoriteTotal,
                trashCount: trashCount,
                stackCount: ref.watch(
                  galleryStacksProvider.select((s) => s.book.sizes.length),
                ),
                selectedCategoryId: categoryState.selectedCategoryId,
                onCategorySelected: _handleCategorySelected,
                onCategoryRename: (id, newName) => ref
                    .read(galleryCategoryNotifierProvider.notifier)
                    .renameCategory(id, newName),
                onCategoryDelete: _handleCategoryDelete,
                onAddSubCategory: _handleAddSubCategory,
                onCategoryMove: (categoryId, newParentId) => ref
                    .read(galleryCategoryNotifierProvider.notifier)
                    .moveCategory(categoryId, newParentId),
                onCategoryReorder: (parentId, oldIndex, newIndex) => ref
                    .read(galleryCategoryNotifierProvider.notifier)
                    .reorderCategories(parentId, oldIndex, newIndex),
                onImageDrop: _handleImageDrop,
                onBatchImageDrop: _handleBatchImageDrop,
                onFavoriteDrop: _handleFavoriteDrop,
                onSyncWithFileSystem: _handleSyncWithFileSystem,
                collections: collectionState.collections,
                onCreateCollection: _createCollection,
                onRenameCollection: _handleRenameCollection,
                onDeleteCollection: _handleDeleteCollection,
                onCollectionReorder: _handleCollectionReorder,
                onMoveCollection: _handleMoveCollection,
                onOpenTrash: () => _handleCategorySelected('trash'),
                onRefresh: _refreshGallery,
                indexedCount: totalCount,
                isRefreshing: _refreshingFromDisk,
                indexError: error?.code == LocalGalleryErrorCode.refreshFailed
                    ? error?.localized(context.l10n)
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(LocalGalleryError? error, String? collectionId) {
    if (error != null) {
      return GalleryErrorView(
        error: error.localized(context.l10n),
        onRetry: _refreshGallery,
      );
    }

    return Stack(
      children: [
        Positioned.fill(
          child: GalleryTimelineView(
            controller: _timelineController,
            onOpenViewer: _openViewerAt,
            onContextMenu: (record, position) =>
                _showImageContextMenu(record, position),
            onUseImage: _importImageMetadata,
            onFavoriteMenu: _showFavoriteMenu,
            onClearFilters: _clearFilters,
            onImportFolder: _importFolder,
            onDeleteRequested: () => unawaited(_deleteFocusedOrSelected()),
          ),
        ),
        Positioned(
          left: 16,
          right: galleryTimelineRightPadding,
          bottom: 20,
          child: Center(
            child: GalleryFloatingBulkBar(
              onSelectAllResults: _selectAllResults,
              onMove: _moveSelectedToCategory,
              onCopy: _copySelectedToCategory,
              onPack: _packSelectedImages,
              onEditMetadata: _editSelectedMetadata,
              onAddToCollection: _addSelectedToCollection,
              onRemoveFromCollection: collectionId != null
                  ? _removeSelectedFromCollection
                  : null,
              onDelete: _deleteSelectedImages,
              onRestore:
                  ref.watch(
                        localGalleryNotifierProvider.select(
                          (s) => s.browseScope,
                        ),
                      ) ==
                      GalleryBrowseScope.trash
                  ? () => _restoreTrash(
                      ref
                          .read(localGallerySelectionNotifierProvider)
                          .selectedIds
                          .toList(),
                    )
                  : null,
            ),
          ),
        ),
      ],
    );
  }

  void _showFavoriteMenu(LocalImageRecord record, Offset anchor) {
    unawaited(
      showGalleryFavoriteMenu(
        context,
        ref: ref,
        record: record,
        anchor: anchor,
      ),
    );
  }

  bool _trashBusy = false;

  Widget _buildTrashToolbar() {
    final l = context.l10n;
    final c = context.ui;
    ButtonStyle actionStyle({bool danger = false}) => OutlinedButton.styleFrom(
      backgroundColor: c.raised,
      foregroundColor: danger ? c.error : c.ink,
      disabledForegroundColor: c.faint,
      side: BorderSide(
        color: danger && !_trashBusy ? c.error.withValues(alpha: .35) : c.line,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      textStyle: UiText.sans(12, weight: FontWeight.w500),
      minimumSize: const Size(0, 28),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return SizedBox(
      height: localGalleryFilterBarHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          spacing: 8,
          children: [
            Expanded(
              child: Text(
                l.localGallery_trashHint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            OutlinedButton.icon(
              key: const Key('gallery-trash-restore-all'),
              style: actionStyle(),
              onPressed: _trashBusy
                  ? null
                  : () async => _restoreTrash(
                      await const GalleryDeletePoolStore().load(),
                    ),
              icon: const UiGlyph(UiGlyphs.undo, size: 14),
              label: Text(l.localGallery_trashRestoreAll),
            ),
            OutlinedButton.icon(
              key: const Key('gallery-trash-purge-all'),
              style: actionStyle(danger: true),
              onPressed: _trashBusy
                  ? null
                  : () async => _purgeTrash(
                      await const GalleryDeletePoolStore().load(),
                    ),
              icon: const UiGlyph(UiGlyphs.trash, size: 14),
              label: Text(l.localGallery_trashDeleteAll),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _restoreTrash(List<String> paths) async {
    if (_trashBusy || paths.isEmpty) return;
    setState(() => _trashBusy = true);
    try {
      final restored = await ref
          .read(galleryTrashServiceProvider)
          .restore(paths);
      await ref
          .read(localGalleryNotifierProvider.notifier)
          .clearRecentlyDeleted(restored);
      ref.read(localGallerySelectionNotifierProvider.notifier).exit();
      await ref
          .read(localGalleryNotifierProvider.notifier)
          .refresh(scan: false);
      await ref.read(galleryCategoryNotifierProvider.notifier).refresh();
      if (mounted) {
        final requestedCount = paths.map(galleryFilePathKey).toSet().length;
        final restoredCount = restored.map(galleryFilePathKey).toSet().length;
        if (restoredCount < requestedCount) {
          AppToast.warning(context, context.l10n.localGallery_trashSkipped);
        } else {
          AppToast.success(
            context,
            context.l10n.localGallery_trashRestored(restored.length),
          );
        }
      }
    } catch (error) {
      if (mounted) {
        AppToast.error(context, context.l10n.localGallery_trashRestoreFailed);
      }
    } finally {
      if (mounted) setState(() => _trashBusy = false);
    }
  }

  Future<void> _purgeTrash(List<String> paths) async {
    if (_trashBusy || paths.isEmpty || !mounted) return;
    final l = context.l10n;
    final confirmed = await GalleryDeleteDialog.show(
      context,
      count: paths.length,
      permanent: true,
    );
    if (!confirmed || !mounted || _trashBusy) return;
    setState(() => _trashBusy = true);
    try {
      final trash = ref.read(galleryTrashServiceProvider);
      final removed = await trash.purge(paths);
      final released = await trash.releaseReplaced(paths);
      ref.read(localGallerySelectionNotifierProvider.notifier).exit();
      await ref.read(localGalleryNotifierProvider.notifier).reloadTimeline();
      if (mounted) {
        final cleared = {
          ...removed,
          ...released,
        }.map(galleryFilePathKey).toSet();
        if (cleared.length < paths.map(galleryFilePathKey).toSet().length) {
          AppToast.warning(context, l.localGallery_trashSkipped);
        } else if (released.isNotEmpty) {
          AppToast.warning(context, l.localGallery_trashSkipped);
        } else {
          AppToast.success(
            context,
            l.localGallery_trashDeletedForever(removed.length),
          );
        }
      }
    } catch (error) {
      if (mounted) AppToast.error(context, l.common_error);
    } finally {
      if (mounted) setState(() => _trashBusy = false);
    }
  }

  /// Delete 键：多选时删除选中内容，否则删除当前查看的图片
  Future<void> _deleteFocusedOrSelected() async {
    final selection = ref.read(localGallerySelectionNotifierProvider);
    if (selection.isActive && selection.selectedIds.isNotEmpty) {
      await _deleteSelectedImages();
      return;
    }
    final focused = ref.read(localGalleryFocusNotifierProvider);
    if (focused == null) return;
    if (ref.read(localGalleryNotifierProvider).browseScope ==
        GalleryBrowseScope.trash) {
      await _purgeTrash([focused]);
      return;
    }
    final records = await ref
        .read(localGalleryNotifierProvider.notifier)
        .loadRecords([focused]);
    if (records.isEmpty || !mounted) return;
    await _moveImagesToDeletePool([records.first]);
  }

  void _openViewerForPath(String path) {
    final index = ref
        .read(localGalleryNotifierProvider)
        .timeline
        .indexOfPath(path);
    if (index >= 0) unawaited(_openViewerAt(index));
  }

  /// 打开大图：以当前图片为中心读取前后各 60 张的完整记录供左右切换
  Future<void> _openViewerAt(int index) async {
    final gallery = ref.read(localGalleryNotifierProvider);
    final criteria = gallery.filterCriteria;
    final category = ref.read(galleryCategoryNotifierProvider).selectedCategory;
    final collections = ref.read(collectionNotifierProvider).collections;
    final collection = collections
        .where((entry) => entry.id == criteria.collectionId)
        .firstOrNull;
    unawaited(
      ImageViewerOpener.showGallery(
        context,
        initialIndex: index,
        scopeName: gallery.browseScope == GalleryBrowseScope.trash
            ? context.l10n.localGallery_trashTitle
            : gallery.browseScope == GalleryBrowseScope.recent
            ? context.l10n.localGallery_recentViews
            : gallery.browseScope == GalleryBrowseScope.stacks
            ? context.l10n.galleryStackTitle
            : collection?.name ??
                  category?.galleryLabel(context) ??
                  (criteria.searchQuery.isEmpty ? null : criteria.searchQuery),
      ),
    );
  }

  Future<void> _createCategory() async {
    final name = await ThemedInputDialog.show(
      context: context,
      title: context.l10n.localGallery_createCategoryTitle,
      hintText: context.l10n.localGallery_createCategoryHint,
      confirmText: context.l10n.localGallery_createCategoryConfirm,
      cancelText: context.l10n.common_cancel,
    );
    if (name != null && name.isNotEmpty) {
      await ref
          .read(galleryCategoryNotifierProvider.notifier)
          .createCategory(name, parentId: null);
    }
  }

  Future<void> _importFolder() async {
    final addedPath = await GallerySourceAddFlow.pickAndAdd(
      context: context,
      ref: ref,
    );
    if (addedPath == null || !mounted) return;

    final categoryState = ref.read(galleryCategoryNotifierProvider);
    final importedRoot = categoryState.categories.firstWhereOrNull(
      (category) =>
          category.isExternal &&
          category.parentId == null &&
          galleryFilePathsEqual(category.folderPath, addedPath),
    );
    if (importedRoot == null) return;

    // The user asked to see the imported images immediately. Reset only
    // session filters; keep the persisted NAI-only preference and view mode.
    ref
        .read(galleryCategoryNotifierProvider.notifier)
        .selectCategory(importedRoot.id);
    await ref
        .read(localGalleryNotifierProvider.notifier)
        .showImportedCategory(importedRoot.id, importedRoot.folderPath);
  }

  /// 新建收藏集/收藏文件夹（parentId=null 为收藏根级）
  Future<void> _createCollection(String? parentId, bool isFolder) async {
    final name = await ThemedInputDialog.show(
      context: context,
      title: isFolder
          ? context.l10n.localGallery_createCollectionFolderTitle
          : context.l10n.localGallery_createCollectionTitle,
      hintText: isFolder
          ? context.l10n.localGallery_createCollectionFolderHint
          : context.l10n.localGallery_createCollectionHint,
      confirmText: isFolder
          ? context.l10n.localGallery_createCollectionFolderConfirm
          : context.l10n.localGallery_createCollectionConfirm,
      cancelText: context.l10n.common_cancel,
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    await ref
        .read(collectionNotifierProvider.notifier)
        .createCollection(name.trim(), parentId: parentId, isFolder: isFolder);
  }

  Future<void> _handleRenameCollection(String id, String newName) async {
    if (newName.trim().isEmpty) return;
    await ref
        .read(collectionNotifierProvider.notifier)
        .renameCollection(id, newName.trim());
  }

  Future<void> _handleMoveCollection(String id, String? newParentId) async {
    await ref
        .read(collectionNotifierProvider.notifier)
        .moveCollection(id, newParentId);
  }

  Future<void> _handleDeleteCollection(String id) async {
    final collectionState = ref.read(collectionNotifierProvider);
    final collection = collectionState.collections
        .where((c) => c.id == id)
        .firstOrNull;
    final name = collection?.name ?? id;

    // 非空文件夹禁止删除：提示先清空子项
    if (collection != null && collection.isFolder) {
      final hasChildren = collectionState.collections.any(
        (c) => c.parentId == id,
      );
      if (hasChildren) {
        if (!mounted) return;
        await ThemedConfirmDialog.show(
          // ignore: use_build_context_synchronously
          context: context,
          title: context.l10n.localGallery_deleteCollectionFolderNonEmptyTitle,
          content: context.l10n
              .localGallery_deleteCollectionFolderNonEmptyContent(name),
          confirmText: context.l10n.common_confirm,
          cancelText: context.l10n.common_cancel,
          type: ThemedConfirmDialogType.warning,
          icon: Icons.folder_off_outlined,
        );
        return;
      }
    }

    final confirmed = await ThemedConfirmDialog.show(
      // ignore: use_build_context_synchronously
      context: context,
      title: context.l10n.common_confirmDelete,
      content: collection != null && collection.isFolder
          ? context.l10n.localGallery_deleteCollectionFolderContent(name)
          : context.l10n.localGallery_deleteCollectionContent(name),
      confirmText: context.l10n.common_delete,
      cancelText: context.l10n.common_cancel,
      type: ThemedConfirmDialogType.danger,
      icon: Icons.delete_outline,
    );
    if (!confirmed || !mounted) return;

    await ref.read(collectionNotifierProvider.notifier).deleteCollection(id);

    // 若画廊正按该收藏集/文件夹过滤，回到「全部」
    final filterState = ref.read(localGalleryNotifierProvider);
    if (filterState.filterCriteria.collectionId == id ||
        ref.read(galleryCategoryNotifierProvider).selectedCategoryId ==
            '$collectionSelectedIdPrefix$id') {
      _handleCategorySelected(null);
    }
  }

  Future<void> _handleCollectionReorder(
    String? parentId,
    int oldIndex,
    int newIndex,
  ) async {
    await ref
        .read(collectionNotifierProvider.notifier)
        .reorder(parentId, oldIndex, newIndex);
  }

  int _categoryRequest = 0;
  Future<void> _handleCategorySelected(String? id) async {
    final request = ++_categoryRequest;
    ref.read(localGallerySelectionNotifierProvider.notifier).exit();
    ref.read(localGalleryFocusNotifierProvider.notifier).clear();
    final gallery = ref.read(localGalleryNotifierProvider);
    final scope = switch (id) {
      'stacks' => GalleryBrowseScope.stacks,
      'recent' => GalleryBrowseScope.recent,
      'trash' => GalleryBrowseScope.trash,
      _ => GalleryBrowseScope.library,
    };
    final stacks = ref.read(galleryStacksProvider);
    stacks.collapse();
    if (id == 'stacks' && !stacks.enabled) unawaited(stacks.enable(true));
    final categoryState = ref.read(galleryCategoryNotifierProvider);
    final category = id != null ? categoryState.categories.findById(id) : null;
    final categoryBase = category != null && !category.isExternal
        ? await GalleryCategoryRepository.instance.getRootPath()
        : null;
    if (!mounted || request != _categoryRequest) return;
    final resolvedCategoryPath = category == null
        ? null
        : category.isExternal || isAbsoluteGalleryPath(category.folderPath)
        ? category.folderPath
        : categoryBase == null || categoryBase.isEmpty
        ? category.folderPath
        : path.join(categoryBase, category.folderPath);
    final collection = id != null && isCollectionSelectedId(id)
        ? id.substring(collectionSelectedIdPrefix.length)
        : null;
    final criteria = scope == gallery.browseScope
        ? gallery.filterCriteria
        : FilterCriteria(naiOnly: gallery.filterCriteria.naiOnly);
    await ref
        .read(localGalleryNotifierProvider.notifier)
        .setBrowseScope(
          scope,
          filterCriteria: criteria.copyWith(
            showFavoritesOnly: id == 'favorites',
            categoryId: category?.id,
            categoryFolderPath: resolvedCategoryPath,
            clearCategoryId: category == null,
            clearCategoryFolderPath: category == null,
            collectionId: collection,
            clearCollectionId: collection == null,
          ),
        );
    if (!mounted || request != _categoryRequest) return;
    ref.read(galleryCategoryNotifierProvider.notifier).selectCategory(id);
  }

  Future<void> _handleCategoryDelete(String id) async {
    final confirmed = await ThemedConfirmDialog.show(
      context: context,
      title: context.l10n.common_confirmDelete,
      content: context.l10n.localGallery_categoryDeleteContent,
      confirmText: context.l10n.common_delete,
      cancelText: context.l10n.common_cancel,
      type: ThemedConfirmDialogType.danger,
      icon: Icons.delete_outline,
    );
    if (confirmed && mounted) {
      await ref
          .read(galleryCategoryNotifierProvider.notifier)
          .deleteCategory(id, deleteFolder: false);
    }
  }

  Future<void> _handleAddSubCategory(String? parentId) async {
    final name = await ThemedInputDialog.show(
      context: context,
      title: parentId == null
          ? context.l10n.localGallery_createCategoryTitle
          : context.l10n.localGallery_createSubCategoryTitle,
      hintText: context.l10n.localGallery_createCategoryHint,
      confirmText: context.l10n.localGallery_createCategoryConfirm,
      cancelText: context.l10n.common_cancel,
    );
    if (name != null && name.isNotEmpty) {
      await ref
          .read(galleryCategoryNotifierProvider.notifier)
          .createCategory(name, parentId: parentId);
    }
  }

  ToastController? _favoriteDropNotice;

  Future<void> _handleFavoriteDrop(
    List<String> paths,
    ImageCollection? collection,
  ) async {
    final added = await ref
        .read(localGalleryNotifierProvider.notifier)
        .addFavorites(paths, collectionId: collection?.id);
    if (!mounted) return;
    final l = context.l10n;
    _favoriteDropNotice?.dismiss();
    _favoriteDropNotice = null;
    if (added == null) {
      AppToast.error(context, l.localGallery_addToCollectionFailed);
      return;
    }
    final message = switch ((collection, added)) {
      (null, 0) => l.online_favorited,
      (null, _) => l.ag_galleryFavorite(added),
      (_, 0) => l.localGallery_alreadyInCollection,
      (final target?, _) => l.localGallery_addedToCollection(
        added,
        target.name,
      ),
    };
    _favoriteDropNotice = AppToast.showOnOverlay(
      Overlay.maybeOf(context, rootOverlay: true),
      message,
      added == 0 ? ToastType.info : ToastType.success,
    );
  }

  Future<void> _handleImageDrop(String imagePath, String? categoryId) async {
    final l10n = context.l10n;

    final targetCategory = categoryId != null
        ? ref
              .read(galleryCategoryNotifierProvider)
              .categories
              .findById(categoryId)
        : null;

    final newPath = await GalleryCategoryRepository.instance
        .moveImageToCategory(imagePath, targetCategory);
    if (newPath != null) {
      await ref
          .read(localGalleryNotifierProvider.notifier)
          .refresh(scan: false);
      await ref.read(galleryCategoryNotifierProvider.notifier).refresh();
      if (mounted) {
        AppToast.success(context, l10n.localGallery_imageMovedToCategory);
      }
    } else {
      if (mounted) {
        AppToast.error(context, l10n.localGallery_moveImagesFailed);
      }
    }
  }

  Future<void> _handleSyncWithFileSystem() async {
    await ref
        .read(galleryCategoryNotifierProvider.notifier)
        .syncWithFileSystem();
    if (mounted) {
      AppToast.success(context, context.l10n.localGallery_categoriesSynced);
    }
  }

  Future<void> _reuseFocused() async {
    final path = ref.read(localGalleryFocusNotifierProvider);
    if (path == null) return;
    final gallery = ref.read(localGalleryNotifierProvider.notifier);
    final record =
        gallery.cachedRecord(path) ??
        (await gallery.loadRecords([path])).firstOrNull;
    if (mounted &&
        record != null &&
        ref.read(localGalleryFocusNotifierProvider) == path) {
      await _handleImageAction(
        record,
        LocalImageContextAction.sendToTextToImage,
      );
    }
  }

  void _handleKeyEvent(
    KeyEvent event,
    BulkOperationState bulkOpState,
    SingleActivator? reuse,
  ) {
    if (event is! KeyDownEvent || hasEditableTextFocus) return;
    // Badge and inspector actions can leave focus outside the timeline.
    if (event.logicalKey == LogicalKeyboardKey.escape &&
        ModalRoute.of(context)?.isCurrent == true) {
      if (ref.read(localGallerySelectionNotifierProvider).isActive) {
        ref.read(localGallerySelectionNotifierProvider.notifier).exit();
      } else {
        _timelineController.collapseFocusedStack();
      }
      return;
    }

    if (reuse != null &&
        reuse.accepts(event, HardwareKeyboard.instance) &&
        ref.read(localGalleryNotifierProvider).browseScope !=
            GalleryBrowseScope.trash) {
      unawaited(_reuseFocused());
      return;
    }

    final isCtrlPressed = HardwareKeyboard.instance.isPrimaryPressed;
    if (!isCtrlPressed) return;

    if (event.logicalKey == LogicalKeyboardKey.keyZ) {
      if (HardwareKeyboard.instance.isShiftPressed) {
        if (bulkOpState.canRedo) _redo();
      } else {
        if (bulkOpState.canUndo) _undo();
      }
    } else if (event.logicalKey == LogicalKeyboardKey.keyY &&
        bulkOpState.canRedo) {
      _redo();
    }
  }

  Future<void> _initializeGallery() async {
    if (mounted) {
      await ref.read(localGalleryNotifierProvider.notifier).initialize();
      await ref.read(collectionNotifierProvider.notifier).initialize();
      _showFirstTimeIndexTipIfNeeded();
    }
  }

  void _showFirstTimeIndexTipIfNeeded() {
    final state = ref.read(localGalleryNotifierProvider);
    final imageCount = state.firstTimeIndexCount;
    if (imageCount != null && mounted) {
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted) {
          AppToast.info(
            context,
            context.l10n.localGallery_firstIndexHint(imageCount),
          );
        }
      });
    }
  }

  Future<void> _showFirstTimeTip() async {
    final prefs = await SharedPreferences.getInstance();
    final hasSeenTip =
        prefs.getBool(StorageKeys.hasSeenLocalGalleryTip) ?? false;

    if (hasSeenTip || !mounted) return;

    await prefs.setBool(StorageKeys.hasSeenLocalGalleryTip, true);
    await Future.delayed(const Duration(milliseconds: 500));

    if (!mounted) return;

    await ThemedConfirmDialog.showInfo(
      context: context,
      title: context.l10n.localGallery_firstTimeTipTitle,
      content: context.l10n.localGallery_firstTimeTipContent,
      confirmText: context.l10n.localGallery_gotIt,
      icon: Icons.lightbulb_outline,
    );
  }

  Future<void> _openGalleryFolder() async {
    try {
      final rootPath = await GalleryFolderRepository.instance.getRootPath();
      if (rootPath == null || rootPath.isEmpty) {
        if (mounted) {
          AppToast.info(context, context.l10n.localGallery_saveDirectoryNotSet);
        }
        return;
      }

      final dir = Directory(rootPath);
      if (!await dir.exists()) {
        if (mounted) {
          AppToast.info(context, context.l10n.localGallery_folderNotFound);
        }
        return;
      }

      await Process.start('explorer', [rootPath]);
    } catch (e) {
      if (mounted) {
        AppToast.error(
          context,
          context.l10n.localGallery_openFolderFailed('$e'),
        );
      }
    }
  }

  Future<void> _undo() async {
    final bulk = ref.read(bulkOperationNotifierProvider.notifier);
    final stack = bulk.undoStackEdit;
    await bulk.undo();
    if (!mounted) return;
    if (stack) {
      if (ref.read(bulkOperationNotifierProvider).error != null) {
        AppToast.error(context, context.l10n.galleryStackFailed);
      } else {
        AppToast.info(context, context.l10n.localGallery_undone);
      }
      return;
    }
    await ref.read(localGalleryNotifierProvider.notifier).refresh();
    // 撤销后侧栏计数恢复：收藏集走 DB 重查；分类计数是文件系统口径，
    // 重新数一遍（撤销是低频操作，成本可接受）。
    await ref.read(collectionNotifierProvider.notifier).refresh();
    await ref.read(galleryCategoryNotifierProvider.notifier).refresh();
    if (mounted) AppToast.info(context, context.l10n.localGallery_undone);
  }

  Future<void> _redo() async {
    final bulk = ref.read(bulkOperationNotifierProvider.notifier);
    final stack = bulk.redoStackEdit;
    await bulk.redo();
    if (!mounted) return;
    if (stack) {
      if (ref.read(bulkOperationNotifierProvider).error != null) {
        AppToast.error(context, context.l10n.galleryStackFailed);
      } else {
        AppToast.info(context, context.l10n.localGallery_redone);
      }
      return;
    }
    await ref.read(localGalleryNotifierProvider.notifier).refresh();
    if (mounted) AppToast.info(context, context.l10n.localGallery_redone);
  }

  Future<void> _deleteSelectedImages() async {
    if (ref.read(localGalleryNotifierProvider).browseScope ==
        GalleryBrowseScope.trash) {
      await _purgeTrash(
        ref.read(localGallerySelectionNotifierProvider).selectedIds.toList(),
      );
      return;
    }
    final selectionState = ref.read(localGallerySelectionNotifierProvider);
    // 从数据库获取所有选中项的完整记录（支持跨页）
    final service = await ref
        .read(localGalleryNotifierProvider.notifier)
        .getService();
    final selectedImages = await service.getRecordsByPaths(
      selectionState.selectedIds.toList(),
    );
    await _moveImagesToDeletePool(selectedImages, exitSelection: true);
  }

  Future<void> _moveImagesToDeletePool(
    List<LocalImageRecord> images, {
    bool exitSelection = false,
  }) async {
    if (images.isEmpty || !mounted) return;
    final confirmed = await GalleryDeleteDialog.show(
      context,
      count: images.length,
      fileName: images.length == 1 ? path.basename(images.single.path) : null,
    );
    if (!confirmed || !mounted) return;

    // 软删：DB is_deleted=1 + 入删除池 + 内存即时移除，无物理 IO，
    // 瞬时完成；文件在下次启动时彻底清理。
    final imagePaths = images.map((image) => image.path).toList();
    final result = await ref
        .read(bulkOperationNotifierProvider.notifier)
        .bulkDelete(imagePaths);

    if (exitSelection) {
      ref.read(localGallerySelectionNotifierProvider.notifier).exit();
    }

    // 兜底重载：从（已摘除被删文件的）服务层内存列表重读条目，
    // 保证视图与内存状态一致——即使内存即时移除被任何竞态吞掉。
    if (result.success > 0) {
      await ref.read(localGalleryNotifierProvider.notifier).reloadTimeline();
    }

    // 计数联动（内存/DB 层面，不等启动）：收藏集计数走 DB 重查，
    // 分类计数是文件系统口径，软删文件仍在盘上，做内存级减计数。
    await ref.read(collectionNotifierProvider.notifier).refresh();
    await ref
        .read(galleryCategoryNotifierProvider.notifier)
        .applyDeletedPaths(imagePaths);

    if (mounted && result.success > 0) {
      _showDeletePoolSnackBar(result.success);
    }
  }

  /// 删除池 SnackBar：短时轻提示（撤销入口在工具栏垃圾桶里）。
  void _showDeletePoolSnackBar(int count) {
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(context.l10n.localGallery_deletedToPool(count)),
          duration: const Duration(milliseconds: 900),
        ),
      );
  }

  Future<void> _packSelectedImages() async {
    final selectionState = ref.read(localGallerySelectionNotifierProvider);

    // 从数据库获取所有选中项的完整记录（支持跨页）
    final service = await ref
        .read(localGalleryNotifierProvider.notifier)
        .getService();
    final selectedImages = await service.getRecordsByPaths(
      selectionState.selectedIds.toList(),
    );

    if (selectedImages.isEmpty || !mounted) return;

    final defaultName = 'images_${DateTime.now().millisecondsSinceEpoch}';
    final outputPath = await FilePicker.platform.saveFile(
      dialogTitle: context.l10n.localGallery_saveZipArchive,
      fileName: '$defaultName.zip',
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );

    if (outputPath == null || !mounted) return;

    final requestedPath = outputPath.endsWith('.zip')
        ? outputPath
        : '$outputPath.zip';
    final finalPath = AssetProtectionGuard.shouldPreventOverwrite(ref)
        ? await AssetProtectionGuard.resolveNonOverwritingPath(requestedPath)
        : requestedPath;

    if (!mounted) return;
    AppToast.info(
      context,
      context.l10n.localGallery_packingImages(selectedImages.length),
    );

    final imagePaths = selectedImages.map((img) => img.path).toList();
    final success = await ZipUtils.createZipFromImages(imagePaths, finalPath);

    if (mounted) {
      if (success) {
        AppToast.success(
          context,
          context.l10n.localGallery_packedImages(selectedImages.length),
        );
        ref.read(localGallerySelectionNotifierProvider.notifier).exit();
      } else {
        AppToast.error(context, context.l10n.localGallery_packFailed);
      }
    }
  }

  Future<void> _editSelectedMetadata() async {
    final selectionState = ref.read(localGallerySelectionNotifierProvider);
    if (selectionState.selectedIds.isEmpty || !mounted) return;
    showBulkMetadataEditDialog(context);
  }

  Future<void> _executeMoveToCategory(
    List<String> paths, {
    GalleryCategory? targetCategory,
    String? categoryId,
  }) async {
    if (paths.isEmpty) return;
    if (!mounted) return;

    final resolvedTargetCategory =
        targetCategory ??
        (categoryId != null
            ? ref
                  .read(galleryCategoryNotifierProvider)
                  .categories
                  .findById(categoryId)
            : null);

    final movedCount = await GalleryCategoryRepository.instance
        .moveImagesToCategory(paths, resolvedTargetCategory);

    if (mounted) {
      if (movedCount > 0) {
        AppToast.info(
          context,
          context.l10n.localGallery_movedImages(movedCount),
        );
        ref.read(localGallerySelectionNotifierProvider.notifier).exit();
        await ref
            .read(localGalleryNotifierProvider.notifier)
            .refresh(scan: false);
        await ref.read(galleryCategoryNotifierProvider.notifier).refresh();
      } else {
        AppToast.info(context, context.l10n.localGallery_moveImagesFailed);
      }
    }
  }

  Future<void> _handleBatchImageDrop(
    List<String> paths,
    String? categoryId,
  ) async {
    await _executeMoveToCategory(paths, categoryId: categoryId);
  }

  Future<void> _moveSelectedToCategory() async {
    final selectionState = ref.read(localGallerySelectionNotifierProvider);
    final l10n = context.l10n;

    // 从数据库获取所有选中项的完整记录（支持跨页）
    final service = await ref
        .read(localGalleryNotifierProvider.notifier)
        .getService();
    final selectedImages = await service.getRecordsByPaths(
      selectionState.selectedIds.toList(),
    );

    if (selectedImages.isEmpty) return;
    if (!mounted) return;

    final pickResult = await CategoryPickerDialog.show(
      context,
      title: l10n.localGallery_moveTo,
    );
    if (pickResult == null || !mounted) return;

    final imagePaths = selectedImages.map((img) => img.path).toList();
    await _executeMoveToCategory(
      imagePaths,
      targetCategory: pickResult.category,
    );
  }

  Future<void> _copySelectedToCategory() async {
    final selectionState = ref.read(localGallerySelectionNotifierProvider);
    final l10n = context.l10n;

    final service = await ref
        .read(localGalleryNotifierProvider.notifier)
        .getService();
    final selectedImages = await service.getRecordsByPaths(
      selectionState.selectedIds.toList(),
    );

    if (selectedImages.isEmpty) return;
    if (!mounted) return;

    final pickResult = await CategoryPickerDialog.show(
      context,
      title: l10n.localGallery_copyTo,
    );
    if (pickResult == null || !mounted) return;
    final targetCategory = pickResult.category;

    final imagePaths = selectedImages.map((img) => img.path).toList();
    final copiedCount = await GalleryCategoryRepository.instance
        .copyImagesToCategory(imagePaths, targetCategory);

    if (mounted) {
      if (copiedCount > 0) {
        AppToast.success(
          context,
          context.l10n.localGallery_copySuccess(copiedCount),
        );
        ref.read(localGallerySelectionNotifierProvider.notifier).exit();
        await ref.read(localGalleryNotifierProvider.notifier).refresh();
        await ref.read(galleryCategoryNotifierProvider.notifier).refresh();
      } else {
        AppToast.error(context, context.l10n.localGallery_copyFailed);
      }
    }
  }

  Future<void> _addSelectedToCollection() async {
    final selectionState = ref.read(localGallerySelectionNotifierProvider);

    // 从数据库获取所有选中项的完整记录（支持跨页）
    final service = await ref
        .read(localGalleryNotifierProvider.notifier)
        .getService();
    final selectedImages = await service.getRecordsByPaths(
      selectionState.selectedIds.toList(),
    );

    if (selectedImages.isEmpty || !mounted) return;

    final result = await CollectionSelectDialog.show(
      context,
      theme: Theme.of(context),
    );

    if (result == null) return;

    final imagePaths = selectedImages.map((img) => img.path).toList();
    final addResult = await ref
        .read(collectionNotifierProvider.notifier)
        .addImagesToCollection(result.collectionId, imagePaths);

    if (mounted) {
      if (addResult.added > 0) {
        AppToast.success(
          context,
          context.l10n.localGallery_addedToCollection(
            addResult.added,
            result.collectionName,
          ),
        );
        ref.read(localGallerySelectionNotifierProvider.notifier).exit();
      } else if (addResult.alreadyIn > 0) {
        // 没有新插入但成员关系已达成（重复添加）不算失败
        AppToast.info(context, context.l10n.localGallery_alreadyInCollection);
        ref.read(localGallerySelectionNotifierProvider.notifier).exit();
      } else {
        AppToast.info(context, context.l10n.localGallery_addToCollectionFailed);
      }
    }
  }

  Future<void> _removeSelectedFromCollection() async {
    final selectionState = ref.read(localGallerySelectionNotifierProvider);

    // 从数据库获取所有选中项的完整记录（支持跨页）
    final service = await ref
        .read(localGalleryNotifierProvider.notifier)
        .getService();
    final selectedImages = await service.getRecordsByPaths(
      selectionState.selectedIds.toList(),
    );

    if (selectedImages.isEmpty || !mounted) return;

    final imagePaths = selectedImages.map((img) => img.path).toList();
    // 「收藏」根条目标注：选中图片中是心形收藏（根成员）的张数
    final favoriteCountInSelection = selectedImages
        .where((img) => img.isFavorite)
        .length;

    final result = await CollectionSelectDialog.show(
      context,
      theme: Theme.of(context),
      isRemoveMode: true,
      selectedImagePaths: imagePaths,
      favoriteCountInSelection: favoriteCountInSelection,
    );

    if (result == null) return;

    if (result.isFavoriteRoot) {
      // 「收藏」根：批量取消心形收藏（同时移出所有集合）。
      // 服务层在变更内部重放过过滤，Notifier 只重载当前页并保持页码。
      final removedCount = await ref
          .read(localGalleryNotifierProvider.notifier)
          .unfavoriteImages(imagePaths);

      if (mounted) {
        if (removedCount > 0) {
          AppToast.success(
            context,
            context.l10n.localGallery_removedFromFavorites(removedCount),
          );
          ref.read(localGallerySelectionNotifierProvider.notifier).exit();
        } else {
          AppToast.info(context, context.l10n.localGallery_notInCollection);
        }
      }
      return;
    }

    final removedCount = await ref
        .read(collectionNotifierProvider.notifier)
        .removeImagesFromCollection(result.collectionId, imagePaths);

    // 画廊正按该集合过滤时重放当前页，让移除的图片即时消失
    if (ref.read(localGalleryNotifierProvider).filterCriteria.collectionId ==
        result.collectionId) {
      await ref
          .read(localGalleryNotifierProvider.notifier)
          .refresh(scan: false);
    }

    if (mounted) {
      if (removedCount > 0) {
        AppToast.success(
          context,
          context.l10n.localGallery_removedFromCollection(
            removedCount,
            result.collectionName,
          ),
        );
        ref.read(localGallerySelectionNotifierProvider.notifier).exit();
      } else {
        AppToast.info(context, context.l10n.localGallery_notInCollection);
      }
    }
  }

  Future<void> _sendToImg2Img(LocalImageRecord record) async {
    try {
      final file = File(record.path);
      if (!await file.exists()) {
        if (mounted) {
          AppToast.info(context, context.l10n.localGallery_imageFileMissing);
        }
        return;
      }

      final imageBytes = await file.readAsBytes();
      ImageWorkflowLauncher.openImageToImage(ref, imageBytes);

      if (mounted) {
        context.go(AppRoutes.home);
        AppToast.success(context, context.l10n.localGallery_sentToImageToImage);
      }
    } catch (e) {
      if (mounted) {
        AppToast.error(context, context.l10n.localGallery_sendFailed('$e'));
      }
    }
  }

  Future<void> _sendToUpscale(LocalImageRecord record) async {
    try {
      final file = File(record.path);
      if (!await file.exists()) {
        if (mounted) {
          AppToast.info(context, context.l10n.localGallery_imageFileMissing);
        }
        return;
      }

      ImageWorkflowLauncher.openUpscale(ref, await file.readAsBytes());

      if (mounted) {
        context.go(AppRoutes.home);
        AppToast.info(context, context.l10n.gallery_upscalePanelLoaded);
      }
    } catch (e) {
      if (mounted) {
        AppToast.error(context, context.l10n.gallery_readImageFailed('$e'));
      }
    }
  }

  Future<void> _sendToStyleTransfer(LocalImageRecord record) async {
    try {
      final file = File(record.path);
      if (!await file.exists()) {
        if (mounted) {
          AppToast.info(context, context.l10n.localGallery_imageFileMissing);
        }
        return;
      }

      if (!mounted || _warnIfStyleReferenceLimitReached()) return;

      final imageBytes = await file.readAsBytes();
      if (!mounted || _warnIfStyleReferenceLimitReached()) return;
      final currentCount = ref
          .read(generationParamsNotifierProvider)
          .vibeReferencesV4
          .length;
      final paramsNotifier = ref.read(
        generationParamsNotifierProvider.notifier,
      );
      paramsNotifier.addVibeReference(
        LocalGalleryReferenceFactory.createRawStyleReference(
          fileName: path.basename(record.path),
          imageBytes: imageBytes,
        ),
      );

      if (mounted) {
        context.go(AppRoutes.home);
        AppToast.success(
          context,
          currentCount == 0
              ? context.l10n.drop_addedToVibe
              : context.l10n.toast_appendedStyleReferences(1),
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.error(context, context.l10n.localGallery_sendFailed('$e'));
      }
    }
  }

  bool _warnIfStyleReferenceLimitReached() {
    const maxCount = 16;
    if (ref.read(generationParamsNotifierProvider).vibeReferencesV4.length <
        maxCount) {
      return false;
    }

    AppToast.warning(context, context.l10n.toast_styleReferenceLimit(maxCount));
    return true;
  }

  Future<void> _sendToPreciseReference(LocalImageRecord record) async {
    try {
      final file = File(record.path);
      if (!await file.exists()) {
        if (mounted) {
          AppToast.info(context, context.l10n.localGallery_imageFileMissing);
        }
        return;
      }

      if (!mounted) return;
      final selectedType = await PreciseReferenceTypeDialog.show(context);
      if (selectedType == null || !mounted) return;

      final imageBytes = await file.readAsBytes();
      if (!mounted) return;
      unawaited(
        ref
            .read(generationParamsNotifierProvider.notifier)
            .addPreciseReferenceFromImage(
              imageBytes,
              type: selectedType,
              strength: 1.0,
              fidelity: 1.0,
            ),
      );

      if (mounted) {
        context.go(AppRoutes.home);
        AppToast.success(context, context.l10n.drop_addedToCharacterRef);
      }
    } catch (e) {
      if (mounted) {
        AppToast.error(context, context.l10n.localGallery_sendFailed('$e'));
      }
    }
  }

  Future<void> _saveToPreciseRefLibrary(LocalImageRecord record) async {
    try {
      final file = File(record.path);
      if (!await file.exists()) {
        if (mounted) {
          AppToast.info(context, context.l10n.localGallery_imageFileMissing);
        }
        return;
      }

      final imageBytes = await file.readAsBytes();
      if (!mounted) return;
      await saveBytesToPreciseRefLibrary(
        ref,
        context,
        imageBytes,
        suggestedName: path.basenameWithoutExtension(record.path),
      );
    } catch (e) {
      if (mounted) {
        AppToast.error(context, context.l10n.localGallery_sendFailed('$e'));
      }
    }
  }

  Future<void> _importImageMetadata(LocalImageRecord record) async {
    try {
      final file = File(record.path);
      if (!await file.exists()) {
        if (mounted) {
          AppToast.info(context, context.l10n.localGallery_imageFileMissing);
        }
        return;
      }
      final imageBytes = await file.readAsBytes();
      final metadata = await resolveLocalGalleryMetadata(record);
      if (!mounted) return;
      final result = await ImageDestinationDialog.show(
        context,
        imageBytes: imageBytes,
        fileName: path.basename(record.path),
        metadata: metadata,
      );
      if (result == null || !mounted) return;
      switch (result.destination) {
        case ImageDestination.img2img:
          await _sendToImg2Img(record);
          return;
        case ImageDestination.vibeTransfer:
        case ImageDestination.vibeTransferRaw:
          await _sendToStyleTransfer(record);
          return;
        case ImageDestination.characterReference:
          await _sendToPreciseReference(record);
          return;
        case ImageDestination.vibeTransferReuse:
        case ImageDestination.saveToVibeLibrary:
          // Encoded Vibe actions are offered by the dropped-file flow only.
          return;
        case ImageDestination.extractMetadata:
          break;
      }
      final selection = result.selection;
      if (selection == null || metadata == null) return;

      final appliedCount =
          await MetadataImportCoordinator.applyOfficialSelection(
            read: ref.read,
            metadata: metadata,
            selection: selection,
          );
      if (!mounted) return;

      AppToast.success(
        context,
        context.l10n.metadataImport_appliedCount(appliedCount),
      );
      context.go(AppRoutes.home);
    } catch (e, stack) {
      AppLogger.e('导入图片元数据失败', e, stack, 'LocalGallery');
      if (mounted) {
        AppToast.error(
          context,
          context.l10n.localGallery_importParamsFailed('$e'),
        );
      }
    }
  }

  Future<void> _sendToKrita(LocalImageRecord record) async {
    try {
      final file = File(record.path);
      if (!await file.exists()) {
        if (mounted) {
          AppToast.info(context, context.l10n.localGallery_imageFileMissing);
        }
        return;
      }

      final imageBytes = await file.readAsBytes();
      if (!mounted) return;
      KritaSendHelper.sendImageBytes(
        context,
        ref,
        imageBytes,
        name: path.basename(record.path),
      );
    } catch (e) {
      if (mounted) {
        AppToast.error(
          context,
          context.l10n.localGallery_sendToKritaFailed('$e'),
        );
      }
    }
  }

  Future<void> _showImageContextMenu(
    LocalImageRecord record,
    Offset position,
  ) async {
    if (ref.read(localGalleryNotifierProvider).browseScope ==
        GalleryBrowseScope.trash) {
      final action = await showStudioContextMenu<String>(
        context: context,
        position: position,
        width: 176,
        items: [
          StudioContextMenuItem(
            value: 'restore',
            label: context.l10n.localGallery_trashRestore,
          ),
          StudioContextMenuItem(
            value: 'purge',
            label: context.l10n.localGallery_deleteForever,
            danger: true,
          ),
        ],
      );
      if (!mounted) return;
      if (action == 'restore') await _restoreTrash([record.path]);
      if (action == 'purge') await _purgeTrash([record.path]);
      return;
    }
    final metadata = record.metadata;
    final group = stackFor(ref, record.path);
    final action = await LocalImageContextMenu.show(
      context,
      position: position,
      hasStack: group != null,
      isCover: group?.cover.path == record.path,
      partial: group?.partial ?? false,
      hasImportableMetadata: metadata?.hasData == true,
      hasPrompt: metadata?.fullPrompt.isNotEmpty == true,
      hasSeed: metadata?.seed != null,
      canPlaceOnCanvas: !ref.read(imageGenerationNotifierProvider).isGenerating,
      isKritaConnected:
          ref.read(kritaBridgeNotifierProvider).status ==
          KritaBridgeStatus.connected,
    );

    if (action == null || !context.mounted) return;
    await _handleImageAction(record, action, metadata: metadata);
  }

  Future<void> _handleImageAction(
    LocalImageRecord record,
    LocalImageContextAction action, {
    NaiImageMetadata? metadata,
  }) async {
    if (ref.read(localGalleryNotifierProvider).browseScope ==
            GalleryBrowseScope.trash &&
        action == LocalImageContextAction.delete) {
      await _purgeTrash([record.path]);
      return;
    }
    final availableMetadata = metadata ?? record.metadata;

    switch (action) {
      case LocalImageContextAction.selectStack:
      case LocalImageContextAction.pinStack:
      case LocalImageContextAction.detachStack:
      case LocalImageContextAction.splitStack:
        final g = stackFor(ref, record.path);
        if (g == null) return;
        final stacks = ref.read(galleryStacksProvider);
        if (action == LocalImageContextAction.selectStack) {
          selectGalleryStack(ref, g);
        } else {
          await applyStackEdit(
            context,
            ref,
            action == LocalImageContextAction.pinStack
                ? stacks.pin(g.id, record.path)
                : stacks.detach(
                    action == LocalImageContextAction.detachStack
                        ? {record.path}
                        : g.paths.toSet(),
                  ),
          );
        }
      case LocalImageContextAction.details:
        _openViewerForPath(record.path);
      case LocalImageContextAction.sendToTextToImage:
        await _importImageMetadata(record);
      case LocalImageContextAction.sendToImg2Img:
        await _sendToImg2Img(record);
      case LocalImageContextAction.sendToStyleTransfer:
        await _sendToStyleTransfer(record);
      case LocalImageContextAction.sendToPreciseReference:
        await _sendToPreciseReference(record);
      case LocalImageContextAction.saveToPreciseRefLibrary:
        await _saveToPreciseRefLibrary(record);
      case LocalImageContextAction.sendToKrita:
        await _sendToKrita(record);
      case LocalImageContextAction.upscale:
        await _sendToUpscale(record);
      case LocalImageContextAction.importMetadata:
        await _importImageMetadata(record);
      case LocalImageContextAction.placeOnCanvas:
        await _placeOnCanvas(record);
      case LocalImageContextAction.copyImage:
        try {
          if (!await File(record.path).exists()) {
            if (mounted) {
              AppToast.error(context, context.l10n.gallery_fileMissing);
            }
            return;
          }
          await ref.read(imageClipboardServiceProvider).copyFile(record.path);
          if (mounted) {
            AppToast.success(context, context.l10n.gallery_copiedToClipboard);
          }
        } catch (e) {
          if (mounted) {
            AppToast.error(context, context.l10n.gallery_copyFailed('$e'));
          }
        }
      case LocalImageContextAction.copyPrompt:
        if (availableMetadata?.fullPrompt.isNotEmpty == true) {
          await Clipboard.setData(
            ClipboardData(text: availableMetadata!.fullPrompt),
          );
          if (mounted) {
            AppToast.success(context, context.l10n.localGallery_promptCopied);
          }
        }
      case LocalImageContextAction.copySeed:
        if (availableMetadata?.seed != null) {
          await Clipboard.setData(
            ClipboardData(text: availableMetadata!.seed.toString()),
          );
          if (mounted) {
            AppToast.success(context, context.l10n.localGallery_seedCopied);
          }
        }
      case LocalImageContextAction.showInFolder:
        await _openFileInFolder(record.path);
      case LocalImageContextAction.moveTo:
        await _moveSingleImage(record);
      case LocalImageContextAction.copyTo:
        await _copySingleImage(record);
      case LocalImageContextAction.delete:
        await _moveImagesToDeletePool([record]);
    }
  }

  Future<void> _placeOnCanvas(LocalImageRecord record) async {
    if (ref.read(imageGenerationNotifierProvider).isGenerating) return;
    try {
      final file = File(record.path);
      if (!await file.exists()) {
        if (mounted) {
          AppToast.info(context, context.l10n.localGallery_imageFileMissing);
        }
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted || ref.read(imageGenerationNotifierProvider).isGenerating) {
        return;
      }
      if (!ImageWorkflowLauncher.placeOnCanvas(ref, bytes)) {
        AppToast.error(context, context.l10n.img2img_decodeSourceFailed);
        return;
      }
      context.go(AppRoutes.home);
    } catch (error) {
      if (mounted) {
        AppToast.error(context, context.l10n.gallery_readImageFailed('$error'));
      }
    }
  }

  Future<void> _moveSingleImage(LocalImageRecord record) async {
    final l10n = context.l10n;
    final imagePath = record.path;

    final pickResult = await CategoryPickerDialog.show(
      context,
      title: l10n.localGallery_moveTo,
    );
    if (pickResult == null || !mounted) return;
    final targetCategory = pickResult.category;

    final movedPath = await GalleryCategoryRepository.instance
        .moveImageToCategory(imagePath, targetCategory);
    if (movedPath != null) {
      await ref
          .read(localGalleryNotifierProvider.notifier)
          .refresh(scan: false);
      await ref.read(galleryCategoryNotifierProvider.notifier).refresh();
      if (mounted) {
        AppToast.success(context, l10n.localGallery_imageMovedToCategory);
      }
    } else {
      if (mounted) {
        AppToast.error(context, l10n.localGallery_moveImagesFailed);
      }
    }
  }

  Future<void> _copySingleImage(LocalImageRecord record) async {
    final l10n = context.l10n;
    final imagePath = record.path;

    final pickResult = await CategoryPickerDialog.show(
      context,
      title: l10n.localGallery_copyTo,
    );
    if (pickResult == null || !mounted) return;
    final targetCategory = pickResult.category;

    final copiedPath = await GalleryCategoryRepository.instance
        .copyImageToCategory(imagePath, targetCategory);
    if (copiedPath != null) {
      // 成功后 refresh() 让新副本入扫描视野
      await ref.read(localGalleryNotifierProvider.notifier).refresh();
      await ref.read(galleryCategoryNotifierProvider.notifier).refresh();
      if (mounted) {
        AppToast.success(context, l10n.localGallery_copySuccess(1));
      }
    } else {
      if (mounted) {
        AppToast.error(context, l10n.localGallery_copyFailed);
      }
    }
  }

  Future<void> _openFileInFolder(String filePath) async {
    try {
      await FileExplorerUtils.revealFile(filePath);
    } catch (e) {
      if (mounted) {
        AppToast.error(
          context,
          context.l10n.localGallery_cannotOpenFolder('$e'),
        );
      }
    }
  }

  void _toggleCategoryPanel() {
    setState(() => _showCategoryPanel = !_showCategoryPanel);
  }

  /// 恢复持久化的画廊偏好：视图模式 / 缩略图大小 / 质量 / 排序 / 分组 /
  /// 详情面板 / NAI-only 过滤
  Future<void> _restoreGalleryPreferences() async {
    final notifier = ref.read(localGalleryNotifierProvider.notifier);

    final viewMode = await const GalleryViewModeStore().load();
    final columnWidth = await const GalleryColumnWidthStore().load();
    final sort = await const GallerySortStore().load();
    final naiOnly = await const GalleryNaiOnlyStore().load();
    final thumbnailQuality = await const GalleryThumbnailQualityStore().load();
    final groupMode = await const GalleryGroupModeStore().load();
    final inspectorVisible = await const GalleryInspectorVisibilityStore()
        .load();
    if (!mounted) return;

    setState(() => _inspectorVisible = inspectorVisible);
    notifier.setViewMode(viewMode);
    notifier.setColumnWidth(columnWidth);
    notifier.setGroupMode(groupMode);
    await notifier.setThumbnailQuality(thumbnailQuality);
    // 排序：持久化优先，无记录时保持默认（修改时间 新→旧）
    if (sort != null) {
      await notifier.setSort(sort.field, sort.direction);
    }
    // NAI-only 是过滤条件：恢复后需重新应用过滤（进画廊即默认只看 NAI 图）
    await notifier.setNaiOnly(naiOnly);
  }

  /// Ctrl+G：选一天，时间线滚动到该日（按时间排序时）；其他排序下改为按日期筛选
  Future<void> _jumpToDate() async {
    final state = ref.read(localGalleryNotifierProvider);
    final result = await showGalleryDateRangePicker(
      context,
      initialStart: state.filterCriteria.dateStart,
      initialEnd: state.filterCriteria.displayDateEnd,
    );
    if (result == null || !mounted) return;
    final date = result.start ?? result.end;
    if (date != null && state.isTimeSorted) {
      _timelineController.jumpToDate(date);
      return;
    }
    await ref
        .read(localGalleryNotifierProvider.notifier)
        .setDateRange(result.start, result.end);
  }
}
