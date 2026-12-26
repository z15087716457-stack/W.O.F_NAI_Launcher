import 'dart:async';

import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:super_clipboard/super_clipboard.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../../../core/utils/list_reorder.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/models/gallery/gallery_category.dart';
import '../../../data/models/gallery/image_collection.dart';
import '../../../data/models/gallery/local_image_record.dart';
import '../../providers/gallery_category_provider.dart'
    show collectionSelectedIdPrefix;
import '../../providers/gallery_scan_progress_provider.dart';
import 'package:nai_launcher/presentation/widgets/common/themed_input.dart';
import 'gallery_scan_progress_panel.dart';
import 'gallery_stack_controls.dart';
import '../../providers/gallery_stacks_provider.dart';
import '../../ui/kit/ui_glyph.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../utils/gallery_category_label.dart';
import '../../utils/internal_drag_protocol.dart'
    show galleryInternalDragPathsFromLocalData, isGalleryInternalDragLocalData;
import '../../ui/kit/ui_context_menu.dart';
import '../common/studio_icons.dart';

/// Gallery category tree view with drag-drop support
class GalleryCategoryTreeView extends StatefulWidget {
  final List<GalleryCategory> categories;
  final int totalImageCount;
  final int favoriteCount;
  final int? trashCount;
  final int? stackCount;
  final String? selectedCategoryId;
  final ValueChanged<String?> onCategorySelected;
  final void Function(String id, String newName)? onCategoryRename;
  final ValueChanged<String>? onCategoryDelete;
  final ValueChanged<String?>? onAddSubCategory;
  final void Function(String categoryId, String? newParentId)? onCategoryMove;
  final void Function(String? parentId, int oldIndex, int newIndex)?
  onCategoryReorder;
  final void Function(String imagePath, String? categoryId)? onImageDrop;
  final void Function(List<String> paths, String? categoryId)? onBatchImageDrop;
  final VoidCallback? onSyncWithFileSystem;

  final Future<void> Function(List<String> paths, ImageCollection? collection)?
  onFavoriteDrop;

  /// 收藏集（渲染在「收藏」下方，'collection:<id>' 选中态；支持文件夹
  /// 无限嵌套，isFolder 节点为纯组织容器）
  final List<ImageCollection> collections;

  /// 新建收藏集/收藏文件夹（parentId=null 为收藏根级；isFolder 区分类型）
  final void Function(String? parentId, bool isFolder)? onCreateCollection;
  final void Function(String id, String newName)? onRenameCollection;
  final ValueChanged<String>? onDeleteCollection;
  final void Function(String? parentId, int oldIndex, int newIndex)?
  onCollectionReorder;
  final void Function(String id, String? newParentId)? onMoveCollection;

  /// 资料库「删除池」入口
  final VoidCallback? onOpenTrash;

  /// 底部索引状态旁的刷新
  final VoidCallback? onRefresh;

  /// 已索引图片总数（底部状态显示）
  final int indexedCount;
  final bool isRefreshing;
  final String? indexError;

  const GalleryCategoryTreeView({
    super.key,
    required this.categories,
    required this.totalImageCount,
    this.favoriteCount = 0,
    this.trashCount,
    this.stackCount,
    this.selectedCategoryId,
    required this.onCategorySelected,
    this.onCategoryRename,
    this.onCategoryDelete,
    this.onAddSubCategory,
    this.onCategoryMove,
    this.onCategoryReorder,
    this.onImageDrop,
    this.onBatchImageDrop,
    this.onFavoriteDrop,
    this.onSyncWithFileSystem,
    this.collections = const [],
    this.onCreateCollection,
    this.onRenameCollection,
    this.onDeleteCollection,
    this.onCollectionReorder,
    this.onMoveCollection,
    this.onOpenTrash,
    this.onRefresh,
    this.indexedCount = 0,
    this.isRefreshing = false,
    this.indexError,
  });

  @override
  State<GalleryCategoryTreeView> createState() =>
      _GalleryCategoryTreeViewState();
}

class _GalleryCategoryTreeViewState extends State<GalleryCategoryTreeView> {
  static const _collectionsSection = 'collections';
  static const _foldersSection = 'folders';

  final Set<String> _expandedIds = {};
  final Set<String> _collapsedSections = {};
  String? _hoveredCategoryId;
  Timer? _autoExpandTimer;

  @override
  void initState() {
    super.initState();
    // 恢复上次关闭时的展开状态（持久化记忆）
    final storage = LocalStorageService();
    _expandedIds.addAll(storage.getGalleryCategoryTreeExpandedIds());
    _collapsedSections.addAll(storage.getGallerySidebarCollapsedSections());
  }

  /// 展开状态持久化（分类与收藏集文件夹混存，id 命名空间不冲突）
  void _persistExpandedIds() {
    LocalStorageService().setGalleryCategoryTreeExpandedIds(
      _expandedIds.toList(),
    );
  }

  void _toggleSection(String section) {
    setState(() {
      if (!_collapsedSections.remove(section)) _collapsedSections.add(section);
    });
    LocalStorageService().setGallerySidebarCollapsedSections(
      _collapsedSections,
    );
  }

  final Set<String> _superDraggingCategoryIds = {};

  @override
  void dispose() {
    _autoExpandTimer?.cancel();
    super.dispose();
  }

  void _startAutoExpandTimer(String categoryId) {
    _autoExpandTimer?.cancel();
    _autoExpandTimer = Timer(const Duration(milliseconds: 800), () {
      if (_hoveredCategoryId == categoryId && mounted) {
        setState(() => _expandedIds.add(categoryId));
        _persistExpandedIds();
      }
    });
  }

  /// 资料库：全部图片 / 收藏 / 删除池
  List<Widget> _buildLibraryEntries() {
    final l10n = context.l10n;
    return [
      _SidebarSectionHeader(label: l10n.localGallery_sectionLibrary),
      _buildImageDropTarget(
        categoryId: null,
        child: _CategoryItem(
          key: const Key('gallery-sidebar-all'),
          icon: StudioIcons.galleryImage,
          label: l10n.localGallery_allImages,
          count: widget.totalImageCount,
          isSelected: widget.selectedCategoryId == null,
          showChevronSlot: false,
          onTap: () => widget.onCategorySelected(null),
        ),
      ),
      _favoriteTarget(
        child: _CategoryItem(
          key: const Key('gallery-sidebar-favorites'),
          icon: widget.selectedCategoryId == 'favorites'
              ? StudioIcons.galleryHeartFilled
              : StudioIcons.galleryHeart,
          label: l10n.common_favorite,
          count: widget.favoriteCount,
          isSelected: widget.selectedCategoryId == 'favorites',
          showChevronSlot: false,
          onTap: () => widget.onCategorySelected('favorites'),
        ),
      ),
      if (widget.stackCount != null)
        _CategoryItem(
          key: const Key('gallery-sidebar-stacks'),
          icon: Icons.layers_outlined,
          glyph: galleryStackGlyph,
          label: l10n.galleryStackTitle,
          count: widget.stackCount,
          isSelected: widget.selectedCategoryId == 'stacks',
          showChevronSlot: false,
          onTap: () => widget.onCategorySelected('stacks'),
        ),
      if (widget.onOpenTrash != null)
        _CategoryItem(
          key: const Key('gallery-sidebar-recent'),
          icon: Icons.history_outlined,
          label: l10n.localGallery_recentViews,
          isSelected: widget.selectedCategoryId == 'recent',
          showChevronSlot: false,
          onTap: () => widget.onCategorySelected('recent'),
        ),
      if (widget.onOpenTrash != null)
        _CategoryItem(
          key: const Key('gallery-sidebar-trash'),
          icon: StudioIcons.galleryTrash,
          label: l10n.localGallery_trashTitle,
          count: widget.trashCount,
          isSelected: widget.selectedCategoryId == 'trash',
          showChevronSlot: false,
          onTap: widget.onOpenTrash!,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final collectionsOpen = !_collapsedSections.contains(_collectionsSection);
    final foldersOpen = !_collapsedSections.contains(_foldersSection);

    return Column(
      children: [
        Expanded(
          child: GestureDetector(
            onSecondaryTapUp: widget.onAddSubCategory != null
                ? (details) =>
                      _showEmptyAreaContextMenu(context, details.globalPosition)
                : null,
            behavior: HitTestBehavior.translucent,
            child: ListView(
              key: const Key('gallery-sidebar-list'),
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              children: [
                ..._buildLibraryEntries(),
                _SidebarSectionHeader(
                  key: const Key('gallery-sidebar-section-collections'),
                  label: l10n.localGallery_sectionCollections,
                  expanded: collectionsOpen,
                  onToggle: () => _toggleSection(_collectionsSection),
                  addTooltip: l10n.localGallery_createCollectionTitle,
                  onAdd: widget.onCreateCollection != null
                      ? () => _showCreateCollectionMenu(context, null)
                      : null,
                ),
                if (collectionsOpen) ..._buildCollectionItems(theme),
                _SidebarSectionHeader(
                  key: const Key('gallery-sidebar-section-folders'),
                  label: l10n.localGallery_sectionFolders,
                  expanded: foldersOpen,
                  onToggle: () => _toggleSection(_foldersSection),
                  addTooltip: l10n.localGallery_createCategoryTitle,
                  onAdd: widget.onAddSubCategory != null
                      ? () => widget.onAddSubCategory!(null)
                      : null,
                ),
                if (foldersOpen) ..._buildRootCategoryEntries(theme),
              ],
            ),
          ),
        ),
        // 扫描时显示进度卡，平时显示索引状态与刷新
        Consumer(
          builder: (context, ref, _) {
            final scanning = ref.watch(
              galleryScanProgressProvider.select((s) => s.isScanning),
            );
            if (scanning) return const GalleryScanProgressPanel();
            if (widget.stackCount != null &&
                ref.watch(
                  galleryStacksProvider.select(
                    (s) => s.remaining > 0 || s.failed,
                  ),
                )) {
              return const GalleryStackProgress();
            }
            return _SidebarFooter(
              indexedCount: widget.indexedCount,
              isRefreshing: widget.isRefreshing,
              indexError: widget.indexError,
              onRefresh: widget.onRefresh,
            );
          },
        ),
      ],
    );
  }

  void _showEmptyAreaContextMenu(BuildContext context, Offset position) {
    showStudioContextMenu<void>(
      context: context,
      position: position,
      width: 188,
      items: [
        StudioContextMenuItem(
          icon: StudioIcons.galleryFolderPlus,
          label: context.l10n.localGallery_createCategoryTitle,
          onTap: () => widget.onAddSubCategory?.call(null),
        ),
      ],
    );
  }

  Widget _buildCategoryNode(
    ThemeData theme,
    GalleryCategory category,
    int depth,
  ) {
    final children = widget.categories.getChildren(category.id).sortedByOrder();
    final hasChildren = children.isNotEmpty;
    final isExpanded = _expandedIds.contains(category.id);
    // 外部图库源分类只读：禁用重命名/删除/子分类/移动/移入
    final uncategorized = category.isUncategorizedFolder;
    final isReadOnly = category.isExternal || uncategorized;

    Widget categoryItem = _CategoryItem(
      key: uncategorized ? const Key('gallery-sidebar-uncategorized') : null,
      icon: uncategorized
          ? StudioIcons.galleryArchive
          : StudioIcons.galleryFolder,
      label: category.galleryLabel(context),
      count: category.imageCount,
      isSelected: widget.selectedCategoryId == category.id,
      depth: depth,
      hasChildren: hasChildren,
      isExpanded: isExpanded,
      onTap: () => widget.onCategorySelected(category.id),
      onExpand: hasChildren
          ? () {
              setState(() {
                if (isExpanded) {
                  _expandedIds.remove(category.id);
                } else {
                  _expandedIds.add(category.id);
                }
              });
              _persistExpandedIds();
            }
          : null,
      onRename: !isReadOnly && widget.onCategoryRename != null
          ? (newName) => widget.onCategoryRename!(category.id, newName)
          : null,
      onDelete: !isReadOnly && widget.onCategoryDelete != null
          ? () => widget.onCategoryDelete!(category.id)
          : null,
      onAddSubCategory: !isReadOnly && widget.onAddSubCategory != null
          ? () => widget.onAddSubCategory!(category.id)
          : null,
      onMoveToRoot:
          !isReadOnly &&
              category.parentId != null &&
              widget.onCategoryMove != null
          ? () => widget.onCategoryMove!(category.id, null)
          : null,
      // 拖拽小点：根级条目（含外部图源，用于同级排序）或可移动的内部分类
      showDragHandle: _isDraggableCategory(category, isReadOnly),
    );

    if (_isDraggableCategory(category, isReadOnly)) {
      categoryItem = _buildDraggableCategory(category, categoryItem);
    }

    if (!isReadOnly && widget.onCategoryMove != null) {
      categoryItem = _buildCategoryDragTarget(theme, category, categoryItem);
    }

    // 外部分类也接收图片移入（反向放开）
    categoryItem = _buildImageDropTarget(
      categoryId: category.id,
      child: categoryItem,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        categoryItem,
        if (hasChildren && isExpanded)
          ...children.map(
            (child) => _buildCategoryNode(theme, child, depth + 1),
          ),
      ],
    );
  }

  /// 根级条目是否可拖拽：根级（含外部图源，同级排序）或可移动的内部分类
  bool _isDraggableCategory(GalleryCategory category, bool isReadOnly) {
    if (category.isUncategorizedFolder) {
      return false;
    }
    if (category.parentId == null && widget.onCategoryReorder != null) {
      return true;
    }
    return !isReadOnly && widget.onCategoryMove != null;
  }

  /// 根级分类条目（条目间穿插插入条，支持同级拖拽排序）。
  ///
  /// 未分类使用一个真实目录，历史日期目录继续按原分类访问。
  List<Widget> _buildRootCategoryEntries(ThemeData theme) {
    final roots = widget.categories.rootCategories.sortedByOrder();
    final normal = roots;
    final entries = <Widget>[];

    for (var i = 0; i < normal.length; i++) {
      if (widget.onCategoryReorder != null) {
        final targetIndex = roots.indexOf(normal[i]);
        entries.add(
          _buildInsertStrip<GalleryCategory>(
            canAccept: (dragged) =>
                dragged.parentId == null && dragged.id != normal[i].id,
            onAccept: (dragged) => _handleRootReorder(
              roots,
              dragged,
              targetIndex,
              insertAfter: false,
            ),
          ),
        );
      }
      entries.add(_buildCategoryNode(theme, normal[i], 0));
    }

    // 末尾插入条：允许拖到列表最后
    if (widget.onCategoryReorder != null && normal.isNotEmpty) {
      final targetIndex = roots.indexOf(normal.last);
      entries.add(
        _buildInsertStrip<GalleryCategory>(
          canAccept: (dragged) => dragged.parentId == null,
          onAccept: (dragged) => _handleRootReorder(
            roots,
            dragged,
            targetIndex,
            insertAfter: true,
          ),
        ),
      );
    }

    return entries;
  }

  /// 收藏区条目（树形：文件夹可无限嵌套，同父级内插入条排序）
  List<Widget> _buildCollectionItems(ThemeData theme) {
    return _buildCollectionChildren(theme, null, 0);
  }

  /// 渲染某父级（null=收藏根级平铺）下的收藏子树
  List<Widget> _buildCollectionChildren(
    ThemeData theme,
    String? parentId,
    int depth,
  ) {
    final siblings = widget.collections
        .where((c) => c.parentId == parentId)
        .toList();
    final items = <Widget>[];

    for (var i = 0; i < siblings.length; i++) {
      final node = siblings[i];
      if (widget.onCollectionReorder != null) {
        items.add(
          _buildInsertStrip<ImageCollection>(
            canAccept: (dragged) =>
                dragged.parentId == parentId && dragged.id != node.id,
            onAccept: (dragged) => _handleCollectionReorder(
              parentId,
              siblings,
              dragged,
              i,
              insertAfter: false,
            ),
          ),
        );
      }
      items.add(
        node.isFolder
            ? _buildCollectionFolderNode(theme, node, depth)
            : _buildCollectionRow(theme, node, depth),
      );
    }

    // 末尾插入条：允许拖到该父级列表最后
    if (widget.onCollectionReorder != null && siblings.isNotEmpty) {
      items.add(
        _buildInsertStrip<ImageCollection>(
          canAccept: (dragged) => dragged.parentId == parentId,
          onAccept: (dragged) => _handleCollectionReorder(
            parentId,
            siblings,
            dragged,
            siblings.length - 1,
            insertAfter: true,
          ),
        ),
      );
    }

    return items;
  }

  /// 收藏文件夹节点（展开/收起子树 + 拖入移入 + 递归并集计数）
  Widget _buildCollectionFolderNode(
    ThemeData theme,
    ImageCollection folder,
    int depth,
  ) {
    final selectedId = '$collectionSelectedIdPrefix${folder.id}';
    final hasChildren = widget.collections.any((c) => c.parentId == folder.id);
    final isExpanded = _expandedIds.contains(folder.id);

    Widget row = _CategoryItem(
      icon: StudioIcons.galleryFolder,
      label: folder.name,
      count: folder.imageCount,
      depth: depth,
      hasChildren: hasChildren,
      isExpanded: isExpanded,
      isSelected: widget.selectedCategoryId == selectedId,
      onTap: () => widget.onCategorySelected(selectedId),
      onExpand: hasChildren
          ? () {
              setState(() {
                if (isExpanded) {
                  _expandedIds.remove(folder.id);
                } else {
                  _expandedIds.add(folder.id);
                }
              });
              _persistExpandedIds();
            }
          : null,
      onRename: widget.onRenameCollection != null
          ? (newName) => widget.onRenameCollection!(folder.id, newName)
          : null,
      onAddSubCollection: widget.onCreateCollection != null
          ? () => widget.onCreateCollection!(folder.id, false)
          : null,
      onAddSubFolder: widget.onCreateCollection != null
          ? () => widget.onCreateCollection!(folder.id, true)
          : null,
      onMoveToRoot: folder.parentId != null && widget.onMoveCollection != null
          ? () => widget.onMoveCollection!(folder.id, null)
          : null,
      onDelete: widget.onDeleteCollection != null
          ? () => widget.onDeleteCollection!(folder.id)
          : null,
      showDragHandle:
          widget.onCollectionReorder != null || widget.onMoveCollection != null,
    );

    row = _buildDraggableCollection(theme, folder, row);
    row = _buildCollectionFolderDragTarget(theme, folder, row);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row,
        if (hasChildren && isExpanded)
          ..._buildCollectionChildren(theme, folder.id, depth + 1),
      ],
    );
  }

  Widget _buildCollectionRow(
    ThemeData theme,
    ImageCollection collection,
    int depth,
  ) {
    final selectedId = '$collectionSelectedIdPrefix${collection.id}';

    final row = _CategoryItem(
      icon: StudioIcons.galleryCollection,
      label: collection.name,
      count: collection.imageCount,
      depth: depth,
      isSelected: widget.selectedCategoryId == selectedId,
      onTap: () => widget.onCategorySelected(selectedId),
      onRename: widget.onRenameCollection != null
          ? (newName) => widget.onRenameCollection!(collection.id, newName)
          : null,
      onMoveToRoot:
          collection.parentId != null && widget.onMoveCollection != null
          ? () => widget.onMoveCollection!(collection.id, null)
          : null,
      onDelete: widget.onDeleteCollection != null
          ? () => widget.onDeleteCollection!(collection.id)
          : null,
      showDragHandle: widget.onCollectionReorder != null,
    );

    return _favoriteTarget(
      collection: collection,
      child: _buildDraggableCollection(theme, collection, row),
    );
  }

  Widget _favoriteTarget({ImageCollection? collection, required Widget child}) {
    final onDrop = widget.onFavoriteDrop;
    if (onDrop == null) return child;
    return _FavoriteDropTarget(
      key: ValueKey('gallery-favorite-target-${collection?.id ?? 'root'}'),
      onDrop: (paths) => onDrop(paths, collection),
      child: child,
    );
  }

  /// 收藏集/文件夹的拖拽包装（拖出本体）
  Widget _buildDraggableCollection(
    ThemeData theme,
    ImageCollection node,
    Widget child,
  ) {
    return Draggable<ImageCollection>(
      data: node,
      feedback: _buildDragFeedback(
        theme,
        icon: node.isFolder
            ? StudioIcons.galleryFolder
            : StudioIcons.galleryCollection,
        label: node.name,
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: child),
      onDragStarted: () => HapticFeedback.mediumImpact(),
      onDragEnd: (_) {
        _autoExpandTimer?.cancel();
        setState(() => _hoveredCategoryId = null);
      },
      child: child,
    );
  }

  /// 文件夹节点作为拖入目标（接收收藏集/文件夹移入）
  ///
  /// 拒绝自身、已是直接子项的节点、以及会造成环的移动。
  Widget _buildCollectionFolderDragTarget(
    ThemeData theme,
    ImageCollection folder,
    Widget child,
  ) {
    return DragTarget<ImageCollection>(
      onWillAcceptWithDetails: (details) {
        final dragged = details.data;
        if (dragged.id == folder.id) return false;
        if (dragged.parentId == folder.id) return false;
        if (_wouldCreateCollectionCycle(dragged.id, folder.id)) return false;
        return true;
      },
      onAcceptWithDetails: (details) {
        HapticFeedback.heavyImpact();
        widget.onMoveCollection?.call(details.data.id, folder.id);
        setState(() {
          _expandedIds.add(folder.id);
          _hoveredCategoryId = null;
        });
        _persistExpandedIds();
        _autoExpandTimer?.cancel();
      },
      onMove: (details) {
        if (_hoveredCategoryId != folder.id) {
          setState(() => _hoveredCategoryId = folder.id);
          final hasChildren = widget.collections.any(
            (c) => c.parentId == folder.id,
          );
          if (hasChildren && !_expandedIds.contains(folder.id)) {
            _startAutoExpandTimer(folder.id);
          }
        }
      },
      onLeave: (_) {
        if (_hoveredCategoryId == folder.id) {
          setState(() => _hoveredCategoryId = null);
          _autoExpandTimer?.cancel();
        }
      },
      builder: (context, candidateData, rejectedData) {
        final isAccepting = candidateData.isNotEmpty;
        final isRejected = rejectedData.isNotEmpty;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            color: isAccepting
                ? theme.colorScheme.primary.withValues(alpha: 0.1)
                : Colors.transparent,
            border: isAccepting
                ? Border.all(color: theme.colorScheme.primary, width: 2)
                : isRejected
                ? Border.all(
                    color: theme.colorScheme.error.withValues(alpha: 0.5),
                    width: 1,
                  )
                : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: child,
        );
      },
    );
  }

  /// 把节点移到 [newParentId] 下是否会成环（新父的祖先链含被移节点）
  bool _wouldCreateCollectionCycle(String draggedId, String newParentId) {
    final byId = {for (final c in widget.collections) c.id: c};
    var current = byId[newParentId];
    while (current != null) {
      if (current.id == draggedId) return true;
      current = byId[current.parentId];
    }
    return false;
  }

  void _handleRootReorder(
    List<GalleryCategory> roots,
    GalleryCategory dragged,
    int targetIndex, {
    required bool insertAfter,
  }) {
    final oldIndex = roots.indexWhere((c) => c.id == dragged.id);
    if (oldIndex < 0) return;

    final newIndex = computeReorderInsertIndex(
      oldIndex: oldIndex,
      targetIndex: targetIndex,
      insertAfter: insertAfter,
    );
    if (newIndex == oldIndex) return;

    widget.onCategoryReorder?.call(null, oldIndex, newIndex);
  }

  void _handleCollectionReorder(
    String? parentId,
    List<ImageCollection> siblings,
    ImageCollection dragged,
    int targetIndex, {
    required bool insertAfter,
  }) {
    final oldIndex = siblings.indexWhere((c) => c.id == dragged.id);
    if (oldIndex < 0) return;

    final newIndex = computeReorderInsertIndex(
      oldIndex: oldIndex,
      targetIndex: targetIndex,
      insertAfter: insertAfter,
    );
    if (newIndex == oldIndex) return;

    widget.onCollectionReorder?.call(parentId, oldIndex, newIndex);
  }

  /// 「收藏」行 + 按钮弹出菜单：新建收藏集 / 新建收藏文件夹
  void _showCreateCollectionMenu(BuildContext context, String? parentId) {
    showStudioContextMenu<void>(
      context: context,
      position: const Offset(200, 120),
      width: 188,
      items: [
        StudioContextMenuItem(
          icon: StudioIcons.galleryPlus,
          label: context.l10n.localGallery_createCollectionTitle,
          onTap: () => widget.onCreateCollection?.call(parentId, false),
        ),
        StudioContextMenuItem(
          icon: StudioIcons.galleryFolderPlus,
          label: context.l10n.localGallery_createCollectionFolderTitle,
          onTap: () => widget.onCreateCollection?.call(parentId, true),
        ),
      ],
    );
  }

  /// 条目间插入条：悬停显示主题色细线，松开完成同级插入
  Widget _buildInsertStrip<T extends Object>({
    required bool Function(T data) canAccept,
    required void Function(T data) onAccept,
  }) {
    return DragTarget<T>(
      onWillAcceptWithDetails: (details) => canAccept(details.data),
      onAcceptWithDetails: (details) {
        HapticFeedback.mediumImpact();
        onAccept(details.data);
      },
      builder: (context, candidateData, rejectedData) {
        final isActive = candidateData.isNotEmpty;
        final theme = Theme.of(context);
        return SizedBox(
          height: 6,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              height: isActive ? 3 : 0,
              margin: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: isActive
                    ? theme.colorScheme.primary
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDragFeedback(
    ThemeData theme, {
    required IconData icon,
    required String label,
  }) {
    return Material(
      elevation: 8,
      borderRadius: BorderRadius.circular(8),
      color: theme.colorScheme.surfaceContainerHigh,
      child: Container(
        width: 180,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: theme.colorScheme.primary.withValues(alpha: 0.5),
            width: 1.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDraggableCategory(GalleryCategory category, Widget child) {
    final theme = Theme.of(context);

    return Draggable<GalleryCategory>(
      data: category,
      feedback: _buildDragFeedback(
        theme,
        icon: StudioIcons.galleryFolder,
        label: category.displayName,
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: child),
      onDragStarted: () => HapticFeedback.mediumImpact(),
      onDragEnd: (_) {
        _autoExpandTimer?.cancel();
        setState(() => _hoveredCategoryId = null);
      },
      child: child,
    );
  }

  Widget _buildCategoryDragTarget(
    ThemeData theme,
    GalleryCategory targetCategory,
    Widget child,
  ) {
    return DragTarget<GalleryCategory>(
      onWillAcceptWithDetails: (details) {
        final draggedCategory = details.data;
        if (draggedCategory.id == targetCategory.id) return false;
        if (widget.categories.wouldCreateCycle(
          draggedCategory.id,
          targetCategory.id,
        )) {
          return false;
        }
        if (draggedCategory.parentId == targetCategory.id) return false;
        return true;
      },
      onAcceptWithDetails: (details) {
        HapticFeedback.heavyImpact();
        widget.onCategoryMove?.call(details.data.id, targetCategory.id);
        setState(() {
          _expandedIds.add(targetCategory.id);
          _hoveredCategoryId = null;
        });
        _persistExpandedIds();
        _autoExpandTimer?.cancel();
      },
      onMove: (details) {
        if (_hoveredCategoryId != targetCategory.id) {
          setState(() => _hoveredCategoryId = targetCategory.id);
          final hasChildren = widget.categories
              .getChildren(targetCategory.id)
              .isNotEmpty;
          if (hasChildren && !_expandedIds.contains(targetCategory.id)) {
            _startAutoExpandTimer(targetCategory.id);
          }
        }
      },
      onLeave: (_) {
        if (_hoveredCategoryId == targetCategory.id) {
          setState(() => _hoveredCategoryId = null);
          _autoExpandTimer?.cancel();
        }
      },
      builder: (context, candidateData, rejectedData) {
        final isAccepting = candidateData.isNotEmpty;
        final isRejected = rejectedData.isNotEmpty;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            color: isAccepting
                ? theme.colorScheme.primary.withValues(alpha: 0.1)
                : Colors.transparent,
            border: isAccepting
                ? Border.all(color: theme.colorScheme.primary, width: 2)
                : isRejected
                ? Border.all(
                    color: theme.colorScheme.error.withValues(alpha: 0.5),
                    width: 1,
                  )
                : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: child,
        );
      },
    );
  }

  Widget _buildImageDropTarget({
    required String? categoryId,
    required Widget child,
  }) {
    if (widget.onImageDrop == null) return child;

    // 构建 DragTarget 用于 Flutter 原生拖拽
    final dragTarget = DragTarget<LocalImageRecord>(
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (details) {
        HapticFeedback.heavyImpact();
        widget.onImageDrop?.call(details.data.path, categoryId);
      },
      builder: (context, candidateData, rejectedData) {
        final isAccepting = candidateData.isNotEmpty;
        final isSuperDragging = _superDraggingCategoryIds.contains(
          categoryId ?? '__root__',
        );
        final showDropEffect = isAccepting || isSuperDragging;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            gradient: showDropEffect
                ? LinearGradient(
                    colors: [
                      Colors.green.withValues(alpha: 0.15),
                      Colors.green.withValues(alpha: 0.05),
                    ],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  )
                : null,
            border: showDropEffect
                ? const Border(left: BorderSide(color: Colors.green, width: 4))
                : null,
            borderRadius: showDropEffect ? BorderRadius.circular(8) : null,
          ),
          child: child,
        );
      },
    );

    // 使用 DropRegion 包裹 DragTarget，支持 super_drag_and_drop 跨应用拖拽
    return DropRegion(
      formats: const [Formats.fileUri],
      onDropOver: (event) {
        if (event.session.allowedOperations.contains(DropOperation.copy)) {
          final key = categoryId ?? '__root__';
          if (!_superDraggingCategoryIds.contains(key)) {
            setState(() => _superDraggingCategoryIds.add(key));
          }
          return DropOperation.copy;
        }
        return DropOperation.none;
      },
      onDropLeave: (event) {
        final key = categoryId ?? '__root__';
        if (_superDraggingCategoryIds.contains(key)) {
          setState(() => _superDraggingCategoryIds.remove(key));
        }
      },
      onPerformDrop: (event) async {
        final key = categoryId ?? '__root__';
        if (_superDraggingCategoryIds.contains(key)) {
          setState(() => _superDraggingCategoryIds.remove(key));
        }

        // 处理拖拽的文件
        for (final item in event.session.items) {
          final internalPaths = galleryInternalDragPathsFromLocalData(
            item.localData,
          );
          if (internalPaths != null && internalPaths.isNotEmpty) {
            HapticFeedback.heavyImpact();
            if (internalPaths.length > 1 && widget.onBatchImageDrop != null) {
              widget.onBatchImageDrop!(internalPaths, categoryId);
            } else {
              for (final path in internalPaths) {
                widget.onImageDrop?.call(path, categoryId);
              }
            }
            continue;
          }

          final reader = item.dataReader;
          if (reader == null) continue;

          // 读取文件 URI
          if (reader.canProvide(Formats.fileUri)) {
            final filePath = await _getFilePathFromUri(reader);
            if (filePath != null) {
              HapticFeedback.heavyImpact();
              widget.onImageDrop?.call(filePath, categoryId);
            }
          }
        }
      },
      child: dragTarget,
    );
  }

  /// 从 DataReader 中提取文件路径
  Future<String?> _getFilePathFromUri(DataReader reader) async {
    final completer = Completer<String?>();

    final progress = reader.getValue(
      Formats.fileUri,
      (uri) {
        if (!completer.isCompleted) {
          if (uri == null) {
            completer.complete(null);
            return;
          }
          try {
            final filePath = uri.toFilePath();
            completer.complete(filePath);
          } catch (e) {
            completer.complete(null);
          }
        }
      },
      onError: (e) {
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      },
    );

    if (progress == null) {
      return null;
    }

    // 添加超时保护
    try {
      return await completer.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => null,
      );
    } catch (e) {
      return null;
    }
  }
}

class _FavoriteDropTarget extends StatefulWidget {
  const _FavoriteDropTarget({
    super.key,
    required this.onDrop,
    required this.child,
  });

  final Future<void> Function(List<String>) onDrop;
  final Widget child;

  @override
  State<_FavoriteDropTarget> createState() => _FavoriteDropTargetState();
}

class _FavoriteDropTargetState extends State<_FavoriteDropTarget> {
  bool _active = false;

  void _highlight(bool value) {
    if (mounted && _active != value) setState(() => _active = value);
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return DropRegion(
      formats: const [],
      hitTestBehavior: HitTestBehavior.opaque,
      onDropOver: (event) {
        final session = event.session;
        final valid =
            session.allowedOperations.contains(DropOperation.copy) &&
            session.items.isNotEmpty &&
            session.items.every(
              (item) => isGalleryInternalDragLocalData(item.localData),
            );
        _highlight(valid);
        return valid ? DropOperation.copy : DropOperation.none;
      },
      onDropLeave: (_) => _highlight(false),
      onDropEnded: (_) => _highlight(false),
      onPerformDrop: (event) async {
        _highlight(false);
        if (!mounted || event.acceptedOperation != DropOperation.copy) return;
        final paths = <String>{};
        for (final item in event.session.items) {
          final batch = galleryInternalDragPathsFromLocalData(item.localData);
          if (batch == null) return;
          paths.addAll(batch);
        }
        if (paths.isNotEmpty) await widget.onDrop(paths.toList());
      },
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          color: _active ? color.withValues(alpha: .12) : null,
          border: _active ? Border.all(color: color, width: 1.5) : null,
          borderRadius: BorderRadius.circular(7),
        ),
        child: widget.child,
      ),
    );
  }
}

class _CategoryItem extends StatefulWidget {
  final String? glyph;
  final IconData icon;
  final String label;
  final int? count;
  final bool isSelected;
  final int depth;
  final bool hasChildren;
  final bool isExpanded;
  final VoidCallback onTap;
  final VoidCallback? onExpand;
  final void Function(String)? onRename;
  final VoidCallback? onDelete;
  final VoidCallback? onAddSubCategory;
  final VoidCallback? onAddSubCollection;
  final VoidCallback? onAddSubFolder;
  final VoidCallback? onMoveToRoot;

  /// 是否显示拖拽小点（悬停时；与 onRename 解耦，外部图源根级排序也显示）
  final bool showDragHandle;

  /// 树形行预留展开箭头位，资料库行不需要
  final bool showChevronSlot;

  const _CategoryItem({
    this.glyph,
    super.key,
    required this.icon,
    required this.label,
    this.count,
    required this.isSelected,
    this.depth = 0,
    this.hasChildren = false,
    this.isExpanded = false,
    required this.onTap,
    this.onExpand,
    this.onRename,
    this.onDelete,
    this.onAddSubCategory,
    this.onAddSubCollection,
    this.onAddSubFolder,
    this.onMoveToRoot,
    this.showDragHandle = false,
    this.showChevronSlot = true,
  });

  @override
  State<_CategoryItem> createState() => _CategoryItemState();
}

class _CategoryItemState extends State<_CategoryItem> {
  bool _isHovering = false;
  bool _isEditing = false;
  late TextEditingController _editController;

  @override
  void initState() {
    super.initState();
    _editController = TextEditingController(text: widget.label);
  }

  @override
  void didUpdateWidget(covariant _CategoryItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.label != widget.label && !_isEditing) {
      _editController.text = widget.label;
    }
  }

  @override
  void dispose() {
    _editController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final indent = 6.0 + widget.depth * 14.0;
    // 下划线开头的系统/杂项文件夹降低存在感
    final dim = widget.label.startsWith('_') && !widget.isSelected;
    final count = widget.count;

    final row = SizedBox(
      height: 30,
      child: Padding(
        padding: EdgeInsets.only(left: indent, right: 8),
        child: Row(
          children: [
            if (widget.showChevronSlot)
              SizedBox(
                width: 16,
                child: widget.hasChildren
                    ? GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onExpand,
                        child: Icon(
                          widget.isExpanded
                              ? StudioIcons.galleryChevronDown
                              : StudioIcons.galleryChevronRight,
                          size: 15,
                          color: colors.onSurfaceVariant,
                        ),
                      )
                    : null,
              ),
            const SizedBox(width: 3),
            if (widget.glyph != null)
              UiGlyph(
                widget.glyph!,
                size: 16,
                color: widget.isSelected
                    ? colors.onSurface
                    : colors.onSurfaceVariant,
              )
            else
              Icon(
                widget.icon,
                size: 16,
                color: widget.isSelected
                    ? colors.onSurface
                    : colors.onSurfaceVariant,
              ),
            const SizedBox(width: 8),
            Expanded(
              child: _isEditing
                  ? ThemedInput(
                      controller: _editController,
                      autofocus: true,
                      style: const TextStyle(fontSize: 13),
                      decoration: const InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                      onSubmitted: (value) {
                        if (value.trim().isNotEmpty) {
                          widget.onRename?.call(value.trim());
                        }
                        setState(() => _isEditing = false);
                      },
                      onTapOutside: (_) => setState(() => _isEditing = false),
                    )
                  : Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 13,
                        fontWeight: widget.isSelected
                            ? FontWeight.w500
                            : FontWeight.w400,
                        color: colors.onSurface,
                      ),
                    ),
            ),
            if (_isHovering && widget.showDragHandle)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(
                  Icons.drag_indicator,
                  size: 14,
                  color: colors.outline.withValues(alpha: 0.6),
                ),
              ),
            if (count != null)
              Text(
                NumberFormat.decimalPattern(locale).format(count),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'Geist Mono',
                  fontSize: 12,
                  height: 0,
                  color: colors.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
          ],
        ),
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovering = true),
      onExit: (_) => setState(() => _isHovering = false),
      child: GestureDetector(
        onSecondaryTapUp: widget.onRename != null
            ? (details) => _showContextMenu(context, details.globalPosition)
            : null,
        child: Opacity(
          opacity: dim ? 0.55 : 1,
          child: Material(
            color: widget.isSelected
                ? colors.surfaceContainerHighest
                : _isHovering
                ? colors.surfaceContainerHighest.withValues(alpha: 0.55)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            child: InkWell(
              onTap: widget.onTap,
              borderRadius: BorderRadius.circular(6),
              hoverColor: Colors.transparent,
              child: Stack(
                children: [
                  row,
                  if (widget.isSelected)
                    Positioned(
                      left: 0,
                      top: 7,
                      bottom: 7,
                      width: 2,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.primary,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showContextMenu(BuildContext context, Offset position) {
    final items = <StudioContextMenuItem<void>>[
      if (widget.onRename != null)
        StudioContextMenuItem(
          icon: StudioIcons.galleryEdit,
          label: context.l10n.common_rename,
          onTap: () => Future.delayed(const Duration(milliseconds: 100), () {
            if (mounted) setState(() => _isEditing = true);
          }),
        ),
      if (widget.onAddSubCategory != null)
        StudioContextMenuItem(
          icon: StudioIcons.galleryFolderPlus,
          label: context.l10n.localGallery_createSubCategoryTitle,
          onTap: widget.onAddSubCategory,
        ),
      if (widget.onAddSubCollection != null)
        StudioContextMenuItem(
          icon: StudioIcons.galleryPlus,
          label: context.l10n.localGallery_createCollectionTitle,
          onTap: widget.onAddSubCollection,
        ),
      if (widget.onAddSubFolder != null)
        StudioContextMenuItem(
          icon: StudioIcons.galleryFolderPlus,
          label: context.l10n.localGallery_createCollectionFolderTitle,
          onTap: widget.onAddSubFolder,
        ),
      if (widget.onMoveToRoot != null)
        StudioContextMenuItem(
          icon: StudioIcons.galleryMove,
          label: context.l10n.localGallery_moveToRoot,
          onTap: widget.onMoveToRoot,
        ),
      if (widget.onDelete != null)
        StudioContextMenuItem(
          icon: StudioIcons.galleryTrash,
          label: context.l10n.common_delete,
          danger: true,
          divider:
              widget.onRename != null ||
              widget.onAddSubCategory != null ||
              widget.onAddSubCollection != null ||
              widget.onAddSubFolder != null ||
              widget.onMoveToRoot != null,
          onTap: widget.onDelete,
        ),
    ];
    if (items.isEmpty) return;
    showStudioContextMenu<void>(
      context: context,
      position: position,
      width: 196,
      items: items,
    );
  }
}

/// 侧栏分组标题（资料库 / 收藏集 / 文件夹）：可收起，右侧可带新建按钮。
class _SidebarSectionHeader extends StatefulWidget {
  const _SidebarSectionHeader({
    super.key,
    required this.label,
    this.expanded,
    this.onToggle,
    this.onAdd,
    this.addTooltip,
  });

  final String label;

  /// null 表示不可收起
  final bool? expanded;
  final VoidCallback? onToggle;
  final VoidCallback? onAdd;
  final String? addTooltip;

  @override
  State<_SidebarSectionHeader> createState() => _SidebarSectionHeaderState();
}

class _SidebarSectionHeaderState extends State<_SidebarSectionHeader> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final collapsible = widget.expanded != null && widget.onToggle != null;
    final label = Text(
      widget.label,
      style: theme.textTheme.labelSmall?.copyWith(
        fontSize: 12,
        color: colors.onSurfaceVariant,
        fontWeight: FontWeight.w400,
      ),
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 2, left: 8),
        child: SizedBox(
          height: 26,
          child: Row(
            children: [
              if (collapsible)
                InkWell(
                  onTap: widget.onToggle,
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        label,
                        const SizedBox(width: 2),
                        AnimatedOpacity(
                          opacity: _hovered || widget.expanded == false ? 1 : 0,
                          duration: const Duration(milliseconds: 120),
                          child: Icon(
                            widget.expanded!
                                ? StudioIcons.galleryChevronDown
                                : StudioIcons.galleryChevronRight,
                            size: 14,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                label,
              const Spacer(),
              if (widget.onAdd != null)
                IconButton(
                  onPressed: widget.onAdd,
                  tooltip: widget.addTooltip,
                  icon: const Icon(StudioIcons.galleryPlus, size: 16),
                  color: colors.onSurfaceVariant,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 24,
                    height: 24,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 侧栏底部：索引状态与刷新
class _SidebarFooter extends StatelessWidget {
  const _SidebarFooter({
    required this.indexedCount,
    required this.isRefreshing,
    required this.indexError,
    this.onRefresh,
  });

  final int indexedCount;
  final bool isRefreshing;
  final String? indexError;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final status = isRefreshing
        ? l10n.localGallery_indexingLocalImages
        : indexError ??
              l10n.localGallery_indexSynced(
                NumberFormat.decimalPattern(locale).format(indexedCount),
              );
    return Container(
      key: const Key('gallery-sidebar-footer'),
      height: 40,
      padding: const EdgeInsets.only(left: 16, right: 6),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          if (isRefreshing)
            const SizedBox.square(
              dimension: 8,
              child: CircularProgressIndicator(strokeWidth: 1),
            )
          else
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: indexError != null
                    ? colors.error
                    : theme.brightness == Brightness.dark
                    ? const Color(0xFF3FCF7E)
                    : const Color(0xFF2FB26A),
                shape: BoxShape.circle,
              ),
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              status,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          if (onRefresh != null)
            IconButton(
              key: const Key('gallery-sidebar-refresh'),
              onPressed: isRefreshing ? null : onRefresh,
              tooltip: l10n.localGallery_refreshTooltip,
              icon: const Icon(StudioIcons.galleryRefresh, size: 16),
              color: colors.onSurfaceVariant,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 28, height: 28),
              padding: EdgeInsets.zero,
            ),
        ],
      ),
    );
  }
}
