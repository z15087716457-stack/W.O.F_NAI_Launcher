import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/gallery/gallery_category.dart';
import '../../providers/gallery_category_provider.dart';
import '../../ui/kit/ui_colors.dart';
import '../../ui/kit/ui_dialog.dart';
import '../../ui/kit/ui_glyph.dart';
import '../../ui/kit/ui_lib_controls.dart';
import '../../ui/kit/ui_popover.dart';
import '../../ui/kit/ui_text.dart';
import '../../utils/gallery_category_label.dart';
import '../common/studio_icons.dart';

/// 取消返回 null，选中图库根目录返回 category 为 null 的结果。
class CategoryPickResult {
  const CategoryPickResult({this.category});

  final GalleryCategory? category;
}

class _CategoryEntry {
  const _CategoryEntry({
    required this.category,
    required this.name,
    required this.parentPath,
    required this.depth,
    required this.hasChildren,
  });

  final GalleryCategory category;
  final String name;
  final String parentPath;
  final int depth;
  final bool hasChildren;
}

class CategoryPickerDialog extends ConsumerStatefulWidget {
  const CategoryPickerDialog({super.key, required this.title});

  final String title;

  /// 会话级展开状态缓存（运行期间跨打开保持）。
  static final Set<String> _sessionExpandedIds = {};

  @visibleForTesting
  static void debugClearSessionExpandedIds() => _sessionExpandedIds.clear();

  static Future<CategoryPickResult?> show(
    BuildContext context, {
    required String title,
  }) {
    return showDialog<CategoryPickResult>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: context.ui.dark ? .6 : .45),
      builder: (context) => CategoryPickerDialog(title: title),
    );
  }

  @override
  ConsumerState<CategoryPickerDialog> createState() =>
      _CategoryPickerDialogState();
}

class _CategoryPickerDialogState extends ConsumerState<CategoryPickerDialog> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _treeScroll = ScrollController();
  final _searchScroll = ScrollController();

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _treeScroll.dispose();
    _searchScroll.dispose();
    super.dispose();
  }

  List<_CategoryEntry> _entries(
    List<GalleryCategory> categories,
    String query,
  ) {
    final tree = categories.buildTree();
    final searching = query.isNotEmpty;
    final pathQuery = query.replaceAll(RegExp(r'\s*[/\\]\s*'), ' / ');
    final searchPath = pathQuery.contains(' / ');
    final entries = <_CategoryEntry>[];

    void visit(String? parentId, int depth, String parentPath) {
      for (final category in tree[parentId] ?? const <GalleryCategory>[]) {
        final name = category.galleryLabel(context);
        final path = parentPath.isEmpty ? name : '$parentPath / $name';
        final hasChildren = tree.containsKey(category.id);
        if (!searching ||
            name.toLowerCase().contains(query) ||
            category.displayName.toLowerCase().contains(query) ||
            (searchPath && path.toLowerCase().contains(pathQuery))) {
          entries.add(
            _CategoryEntry(
              category: category,
              name: name,
              parentPath: parentPath,
              depth: depth,
              hasChildren: hasChildren,
            ),
          );
        }
        if (hasChildren &&
            (searching ||
                CategoryPickerDialog._sessionExpandedIds.contains(
                  category.id,
                ))) {
          visit(category.id, depth + 1, path);
        }
      }
    }

    visit(null, 0, '');
    return entries;
  }

  void _refreshSearch() {
    if (_searchScroll.hasClients) _searchScroll.jumpTo(0);
    setState(() {});
  }

  void _pick(GalleryCategory? category) {
    Navigator.of(context).pop(CategoryPickResult(category: category));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final query = _search.text.trim().toLowerCase();
    final searching = query.isNotEmpty;
    final rootName = l10n.localGallery_destinationRoot;
    final showRoot =
        !searching ||
        rootName.toLowerCase().contains(query) ||
        'root'.contains(query);
    final categories = ref.watch(galleryCategoryNotifierProvider).categories;
    final entries = _entries(categories, query);
    final scroll = searching ? _searchScroll : _treeScroll;

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(16),
      child: UiPopoverSurface(
        key: const ValueKey('category-picker-panel'),
        color: c.panel,
        width: 500,
        radius: 14,
        child: SizedBox(
          height: 540,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              UiDialogHeader(
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: c.accent.withValues(alpha: .10),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SizedBox.square(
                      dimension: 28,
                      child: Center(
                        child: UiGlyph(
                          UiGlyphs.folder,
                          size: 16,
                          color: c.accent,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Semantics(header: true, child: Text(widget.title)),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                child: _searchField(),
              ),
              if (showRoot)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: SizedBox(
                    height: 40,
                    child: Ink(
                      decoration: BoxDecoration(
                        color: c.control,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: _destination(
                        key: const ValueKey('category_picker_root_item'),
                        name: rootName,
                        weight: FontWeight.w600,
                        icon: Icon(
                          StudioIcons.localGallery,
                          size: 17,
                          color: c.accent,
                        ),
                        trailing: UiGlyph(
                          UiGlyphs.arrowRight,
                          size: 14,
                          color: c.muted,
                        ),
                        onTap: () => _pick(null),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: entries.isEmpty && !showRoot
                    ? Center(
                        child: Text(
                          l10n.localGallery_noMatchingResults,
                          style: UiText.sans(13, color: c.muted),
                        ),
                      )
                    : RawScrollbar(
                        controller: scroll,
                        thumbVisibility: true,
                        thumbColor: c.faint,
                        thickness: 4,
                        radius: const Radius.circular(2),
                        crossAxisMargin: 5,
                        child: ScrollConfiguration(
                          behavior: ScrollConfiguration.of(
                            context,
                          ).copyWith(scrollbars: false),
                          child: ListView.builder(
                            key: PageStorageKey<bool>(searching),
                            controller: scroll,
                            primary: false,
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                            itemCount: entries.length,
                            itemExtent: searching ? 49 : 36,
                            itemBuilder: (context, index) => _categoryRow(
                              entries[index],
                              searching: searching,
                            ),
                          ),
                        ),
                      ),
              ),
              UiDialogFooter(
                children: [
                  Expanded(
                    child: Text(
                      l10n.localGallery_chooseDestinationHint,
                      style: UiText.sans(12, color: c.muted),
                    ),
                  ),
                  UiBtn(
                    size: UiBtnSize.small,
                    onTap: () => Navigator.of(context).pop(),
                    children: [Text(l10n.common_cancel)],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _searchField() {
    final c = context.ui;
    final l10n = context.l10n;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: c.line),
    );
    return TextField(
      controller: _search,
      focusNode: _searchFocus,
      autofocus: switch (Theme.of(context).platform) {
        TargetPlatform.windows ||
        TargetPlatform.macOS ||
        TargetPlatform.linux => true,
        _ => false,
      },
      style: UiText.sans(13, color: c.ink),
      cursorColor: c.accent,
      onChanged: (_) => _refreshSearch(),
      decoration: InputDecoration(
        filled: true,
        fillColor: c.control,
        hintText: l10n.localGallery_categoryFilterHint,
        hintStyle: UiText.sans(13, color: c.muted),
        isDense: true,
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(borderSide: BorderSide(color: c.accent)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        prefixIconConstraints: const BoxConstraints.tightFor(width: 36),
        prefixIcon: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: UiGlyph(UiGlyphs.search, size: 15, color: c.muted),
        ),
        suffixIconConstraints: const BoxConstraints.tightFor(
          width: 34,
          height: 34,
        ),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: l10n.common_clear,
                padding: EdgeInsets.zero,
                icon: UiGlyph(UiGlyphs.close, size: 14, color: c.muted),
                onPressed: () {
                  _search.clear();
                  _searchFocus.requestFocus();
                  _refreshSearch();
                },
              ),
      ),
    );
  }

  Widget _categoryRow(_CategoryEntry entry, {required bool searching}) {
    final c = context.ui;
    final l10n = context.l10n;
    final category = entry.category;
    final expanded = CategoryPickerDialog._sessionExpandedIds;
    final isExpanded = expanded.contains(category.id);
    final row = _destination(
      key: ValueKey('category_picker_item_${category.id}'),
      name: entry.name,
      parentPath: searching ? entry.parentPath : '',
      icon: category.isUncategorizedFolder
          ? Icon(StudioIcons.galleryArchive, size: 16, color: c.muted)
          : UiGlyph(UiGlyphs.folder, size: 16, color: c.muted),
      onTap: () => _pick(category),
    );

    if (searching) return row;
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: entry.depth.clamp(0, 6) * 15.0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (entry.hasChildren)
            Semantics(
              expanded: isExpanded,
              child: SizedBox(
                width: 28,
                child: IconButton(
                  key: ValueKey('category_picker_expand_${category.id}'),
                  tooltip: isExpanded
                      ? l10n.common_collapse
                      : l10n.common_expand,
                  padding: EdgeInsets.zero,
                  icon: UiGlyph(
                    isExpanded ? UiGlyphs.chevronDown : UiGlyphs.chevronRight,
                    size: 14,
                    color: c.muted,
                  ),
                  onPressed: () => setState(() {
                    if (isExpanded) {
                      expanded.remove(category.id);
                    } else {
                      expanded.add(category.id);
                    }
                  }),
                ),
              ),
            )
          else
            const SizedBox(width: 28),
          Expanded(child: row),
        ],
      ),
    );
  }

  Widget _destination({
    required Key key,
    required String name,
    required Widget icon,
    required VoidCallback onTap,
    String parentPath = '',
    Widget? trailing,
    FontWeight weight = FontWeight.w400,
  }) {
    final c = context.ui;
    return InkWell(
      key: key,
      borderRadius: BorderRadius.circular(8),
      hoverColor: c.hover,
      focusColor: c.accent.withValues(alpha: .12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          spacing: 9,
          children: [
            icon,
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    name,
                    style: UiText.sans(13, color: c.ink, weight: weight),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (parentPath.isNotEmpty)
                    Tooltip(
                      message: parentPath,
                      child: Text(
                        parentPath,
                        style: UiText.sans(11.5, color: c.muted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
            if (trailing != null) trailing,
          ],
        ),
      ),
    );
  }
}
