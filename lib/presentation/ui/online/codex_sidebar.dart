import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_text.dart';
import 'codex_contract.dart';
import 'codex_popovers.dart';
import 'online_page.dart';
import 'online_parts.dart';
import 'online_sidebar.dart';

enum _CodexSidePop { none, source, blacklist }

/// 法典图鉴左栏（248px）：严格对齐原型——来源切换卡、4 种浏览入口、
/// 淡紫书目切换卡、蓝色高亮目录树 / V5 三分法、全站四卷概览、
/// 以及底部固定 `[ NSFW | R18G  (i) ]` 紧凑门禁胶囊与黑名单。
class CodexSidebar extends StatefulWidget {
  const CodexSidebar({
    super.key,
    required this.codex,
    required this.actions,
  });

  final CodexViewData codex;
  final CodexActions actions;

  @override
  State<CodexSidebar> createState() => _CodexSidebarState();
}

class _CodexSidebarState extends State<CodexSidebar> {
  var _pop = _CodexSidePop.none;
  UiPopoverAnchor? _anchor;
  String? _editingCollection;

  void _open(_CodexSidePop pop, UiPopoverAnchor anchor) => setState(() {
    _pop = pop;
    _anchor = anchor;
  });

  void _close() => setState(() => _pop = _CodexSidePop.none);

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final scope = OnlineScope.of(context);
    final data = scope.data;
    final codex = widget.codex;
    final a = widget.actions;

    return UiPopover(
      anchor: _pop == _CodexSidePop.none ? null : _anchor,
      onDismiss: _close,
      builder: (_) => _pop == _CodexSidePop.source
          ? OnlineSourcePopover(onClose: _close)
          : const OnlineBlacklistPopover(),
      child: Container(
        key: const Key('codex-sidebar'),
        width: 248,
        decoration: BoxDecoration(
          color: c.panel,
          border: Border(right: BorderSide(color: c.line)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 52,
              child: Padding(
                padding: const EdgeInsets.only(left: 16, right: 8),
                child: Row(
                  children: [
                    Text(
                      l10n.online_title,
                      style: UiText.sans(
                        14,
                        weight: FontWeight.w700,
                        color: c.ink,
                      ),
                    ),
                    const Spacer(),
                    UiIconBox(
                      glyph: UiGlyphs.doubleLeft,
                      glyphSize: 16,
                      tooltip: l10n.online_collapseSidebar,
                      onTap: () => scope.actions.onSidebarChanged(false),
                    ),
                  ],
                ),
              ),
            ),
            Builder(
              builder: (ctx) => OnlineSourceCard(
                status: data.status,
                subtitleOverride: codex.codexes.isNotEmpty
                    ? '${l10n.codex_capBooks} · ${l10n.codex_sourceSubtitle}'
                    : l10n.codex_sourceSubtitle,
                onTap: () => _open(
                  _CodexSidePop.source,
                  UiPopoverAnchor(
                    (ctx.findRenderObject()! as RenderBox).localToGlobal(
                      const Offset(10, 40),
                    ),
                  ),
                ),
              ),
            ),
            OnlineSectionTitle(children: [Text(l10n.online_sectionBrowse)]),
            _CodexNavRow(
              key: const Key('codex-mode-browse'),
              glyph: UiGlyphs.book,
              label: l10n.codex_modeBrowse,
              selected: codex.mode == CodexUiMode.browse,
              trailing: codex.codexes.isNotEmpty
                  ? Text(
                      '${codex.codexes.length}',
                      style: UiText.mono(11, color: c.faint),
                    )
                  : null,
              onTap: () => a.onModeChanged(CodexUiMode.browse),
            ),
            _CodexNavRow(
              key: const Key('codex-mode-siteSearch'),
              glyph: UiGlyphs.globe,
              label: l10n.codex_modeSiteSearch,
              selected: codex.mode == CodexUiMode.siteSearch,
              trailing: codex.totalSiteEntries > 0
                  ? Container(
                      height: 18,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.evoBg,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        codexFormatCount(codex.totalSiteEntries),
                        style: UiText.mono(
                          10,
                          weight: FontWeight.w600,
                          color: c.evo,
                        ),
                      ),
                    )
                  : null,
              onTap: () => a.onModeChanged(CodexUiMode.siteSearch),
            ),
            _CodexNavRow(
              key: const Key('codex-mode-favorites'),
              glyph: UiGlyphs.heartLib,
              label: l10n.codex_modeFavorites,
              selected: codex.mode == CodexUiMode.favorites,
              trailing: Text(
                '${codex.totalFavorites}',
                style: UiText.mono(11, color: c.faint),
              ),
              onTap: () => a.onModeChanged(CodexUiMode.favorites),
            ),
            _CodexNavRow(
              key: const Key('codex-mode-recent'),
              glyph: UiGlyphs.clock,
              label: l10n.codex_modeRecent,
              selected: codex.mode == CodexUiMode.recent,
              trailing: codex.recentCount > 0
                  ? Text(
                      '${codex.recentCount}',
                      style: UiText.mono(11, color: c.faint),
                    )
                  : null,
              onTap: () => a.onModeChanged(CodexUiMode.recent),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
              child: Divider(height: 1, thickness: 1, color: c.line),
            ),
            Expanded(
              child: Semantics(
                label: l10n.codex_sectionDirectory,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(top: 2, bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (codex.mode == CodexUiMode.browse) ...[
                      _buildBookCard(context),
                      ..._buildDirectory(context),
                    ],
                    if (codex.mode == CodexUiMode.siteSearch)
                      ..._buildSiteSearchOverview(context),
                    if (codex.mode == CodexUiMode.favorites)
                      ..._buildFavorites(context),
                    if (codex.mode == CodexUiMode.recent &&
                        codex.recentCount > 0)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                        child: UiBtn(
                          size: UiBtnSize.small,
                          expand: true,
                          onTap: a.onClearRecent,
                          children: [
                            const UiGlyph(UiGlyphs.trash, size: 12),
                            Text(l10n.codex_clearRecent),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              ),
            ),
            // 底部固定区：紧凑 [ NSFW 开关 | R18G 开关  (i) ] 胶囊 + 黑名单
            _buildFooter(context),
          ],
        ),
      ),
    );
  }

  Widget _buildBookCard(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final codex = widget.codex;
    final a = widget.actions;
    final book = codex.activeBook;

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
      child: Tooltip(
        message: l10n.codex_switchBook,
        child: UiPressable(
          key: const Key('codex-book-card'),
          onTap: () => showCodexBookModal(
            context,
            data: codex,
            actions: a,
          ),
          builder: (context, hover) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
            decoration: BoxDecoration(
              color: Color.alphaBlend(
                c.evo.withValues(alpha: hover ? .12 : .07),
                c.raised,
              ),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: Color.alphaBlend(
                  c.evo.withValues(alpha: hover ? .45 : .26),
                  c.line,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 5,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    if (book != null)
                      Container(
                        height: 18,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: c.evoBg,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          codexVolumeLabel(context, book.volume),
                          style: UiText.sans(
                            10.5,
                            weight: FontWeight.w600,
                            color: c.evo,
                          ),
                        ),
                      ),
                    Expanded(
                      child: Text(
                        book?.title ?? l10n.codex_sourceName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          12.5,
                          weight: FontWeight.w700,
                          color: c.ink,
                        ),
                      ),
                    ),
                    UiGlyph(
                      UiGlyphs.chevronDown,
                      size: 14,
                      color: c.muted,
                    ),
                  ],
                ),
                if (book != null)
                  Wrap(
                    spacing: 5,
                    runSpacing: 3,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        l10n.codex_bookEntries(book.entryCount),
                        style: UiText.mono(11, color: c.muted),
                      ),
                      if (book.version.isNotEmpty) ...[
                        Text('·', style: UiText.sans(11, color: c.faint)),
                        Text(
                          book.version,
                          style: UiText.mono(11, color: c.muted),
                        ),
                      ],
                      if (book.hasFullOriginal)
                        UiMini(
                          l10n.codex_bookHasOriginal,
                          tone: UiMiniTone.ok,
                        )
                      else if (book.hasPartialOriginal)
                        UiMini(l10n.codex_bookPartialOriginal),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildSiteSearchOverview(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final codex = widget.codex;
    final volumes = <(CodexUiVolume, String)>[
      (CodexUiVolume.codex, UiGlyphs.book),
      (CodexUiVolume.string, UiGlyphs.palette),
      (CodexUiVolume.composition, UiGlyphs.grid),
      (CodexUiVolume.pack, UiGlyphs.image),
    ];
    return [
      OnlineSectionTitle(children: [Text(l10n.codex_scopeSite)]),
      for (final (vol, glyph) in volumes)
        () {
          final books = codex.codexes.where((b) => b.volume == vol).toList();
          final total = books.fold<int>(0, (s, b) => s + b.entryCount);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
            child: SizedBox(
              height: 29,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  spacing: 8,
                  children: [
                    UiGlyph(glyph, size: 13, color: c.muted),
                    Expanded(
                      child: Text(
                        l10n.codex_siteVolumeRow(
                          codexVolumeLabel(context, vol),
                          books.length,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(12, color: c.muted),
                      ),
                    ),
                    Text(
                      codexFormatCount(total),
                      style: UiText.mono(11, color: c.faint),
                    ),
                  ],
                ),
              ),
            ),
          );
        }(),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: Text(
          l10n.codex_siteSearchHint,
          style: UiText.sans(11, color: c.faint, height: 1.55),
        ),
      ),
    ];
  }

  Widget _buildFooter(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final scope = OnlineScope.of(context);
    final data = scope.data;
    final codex = widget.codex;
    final a = widget.actions;

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          Semantics(
            label: l10n.codex_gateSection,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: c.raised,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: c.line),
              ),
              child: Row(
                spacing: 6,
                children: [
                  Tooltip(
                    message: l10n.codex_gateNsfw,
                    child: _CompactGateToggle(
                      key: const Key('codex-gate-nsfw'),
                      label: 'NSFW',
                      value: codex.allowNsfw,
                      activeColor: c.warn,
                      onTap: () => a.onAllowNsfwChanged(!codex.allowNsfw),
                    ),
                  ),
                  Container(width: 1, height: 14, color: c.line),
                  Tooltip(
                    message: l10n.codex_gateR18g,
                    child: _CompactGateToggle(
                      key: const Key('codex-gate-r18g'),
                      label: 'R18G',
                      value: codex.allowR18g,
                      activeColor: c.error,
                      onTap: () => a.onAllowR18gChanged(!codex.allowR18g),
                    ),
                  ),
                  const Spacer(),
                  UiIconBox(
                    key: const Key('codex-about-btn'),
                    glyph: UiGlyphs.infoCircle,
                    size: 22,
                    glyphSize: 14,
                    tooltip: l10n.codex_aboutSite,
                    onTap: () => showCodexAboutDialog(
                      context,
                      data: codex,
                      actions: a,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Builder(
            builder: (ctx) => _CodexNavRow(
              margin: EdgeInsets.zero,
              height: 31,
              glyph: UiGlyphs.ban,
              glyphSize: 15,
              label: l10n.online_blacklist,
              trailing: Text(
                l10n.online_blacklistCount(data.blacklist.tags.length),
                style: UiText.sans(11.5, color: c.faint),
              ),
              onTap: () {
                final box = ctx.findRenderObject()! as RenderBox;
                _open(
                  _CodexSidePop.blacklist,
                  UiPopoverAnchor(
                    box.localToGlobal(Offset(10, box.size.height - 56)),
                    alignBottom: true,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildDirectory(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final codex = widget.codex;
    final a = widget.actions;

    return [
      if (codex.supportsV5Division) ...[
        _buildSectionRow(
          context,
          label: codex.sections.isNotEmpty
              ? codex.sections.first
              : l10n.codex_allEntries,
          selected: codex.selectedPath == null &&
              (codex.activeSection == null ||
                  (codex.sections.isNotEmpty &&
                      codex.activeSection == codex.sections.first)),
          count: codex.activeBook?.entryCount ?? codex.totalFiltered,
          expanded: true,
          onTap: () {
            if (codex.sections.isNotEmpty) {
              a.onSectionChanged(codex.sections.first);
            } else {
              a.onPathSelected(null);
            }
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 3, 10, 6),
          child: SizedBox(
            width: double.infinity,
            child: UiSeg<CodexUiDivision>(
              key: const Key('codex-division-seg'),
              values: CodexUiDivision.values,
              selected: codex.division,
              labelOf: (v) => switch (v) {
                CodexUiDivision.style => l10n.codex_divStyle,
                CodexUiDivision.post => l10n.codex_divPost,
                CodexUiDivision.source => l10n.codex_divSource,
              },
              onChanged: a.onDivisionChanged,
            ),
          ),
        ),
        for (final node in codex.tree) ..._buildTreeNode(context, node, 1),
        if (codex.sections.length > 1)
          for (final sec in codex.sections.skip(1))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _buildSectionRow(
                context,
                label: sec,
                selected: codex.activeSection == sec,
                expanded: false,
                onTap: () => a.onSectionChanged(sec),
              ),
            ),
      ] else ...[
        if (codex.sections.length > 1 && codex.activeSection != null)
          for (final sec in codex.sections) ...[
            _buildSectionRow(
              context,
              label: sec,
              selected: codex.activeSection == sec && codex.selectedPath == null,
              expanded: codex.activeSection == sec,
              onTap: () => a.onSectionChanged(sec),
            ),
            if (codex.activeSection == sec)
              for (final node in codex.tree) ..._buildTreeNode(context, node, 1),
          ]
        else ...[
          _buildSectionRow(
            context,
            label: l10n.codex_allEntries,
            selected: codex.selectedPath == null && codex.activeSection == null,
            count: codex.activeBook?.entryCount ?? codex.totalFiltered,
            expanded: false,
            showChev: false,
            onTap: () => a.onPathSelected(null),
          ),
          for (final node in codex.tree) ..._buildTreeNode(context, node, 0),
        ],
      ],
      if (codex.selectedPath != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 12, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: UiPressable(
              onTap: () => a.onPathSelected(null),
              builder: (context, hover) => Text(
                l10n.codex_clearDir,
                style: UiText.sans(
                  11.5,
                  color: hover ? c.ink : c.accent,
                ),
              ),
            ),
          ),
        ),
    ];
  }

  Widget _buildSectionRow(
    BuildContext context, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
    int? count,
    bool expanded = false,
    bool showChev = true,
  }) {
    final c = context.ui;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: UiPressable(
        onTap: onTap,
        builder: (context, hover) => Container(
          height: 29,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: selected
                ? c.accent.withValues(alpha: .13)
                : (hover ? c.hover : null),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            spacing: 5,
            children: [
              if (showChev)
                UiGlyph(
                  expanded ? UiGlyphs.chevronDown : UiGlyphs.chevronRight,
                  size: 12,
                  color: selected ? c.accent : c.faint,
                ),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    12.5,
                    weight: FontWeight.w600,
                    color: selected ? c.accent : c.ink,
                  ),
                ),
              ),
              if (count != null)
                Text(
                  codexFormatCount(count),
                  style: UiText.mono(
                    10.5,
                    color: selected ? c.accent : c.faint,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildTreeNode(
    BuildContext context,
    CodexUiTreeNode node,
    int depth,
  ) {
    final c = context.ui;
    final codex = widget.codex;
    final a = widget.actions;
    final hasChildren = node.children.isNotEmpty;
    final expanded = codex.expandedNodes.contains(node.key);
    final selected = codex.selectedPath == node.key;
    final leftPad = depth == 0 ? 8.0 : (depth == 1 ? 14.0 : 28.0);

    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        child: UiPressable(
          key: Key('codex-tree-${node.key}'),
          onTap: () {
            a.onPathSelected(node.key);
            if (hasChildren && !expanded) a.onToggleNode(node.key);
          },
          builder: (context, hover) => Container(
            height: 29,
            padding: EdgeInsets.only(left: leftPad, right: 8),
            decoration: BoxDecoration(
              color: selected
                  ? c.accent.withValues(alpha: .13)
                  : (hover ? c.hover : null),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Row(
              spacing: 5,
              children: [
                if (hasChildren)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => a.onToggleNode(node.key),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: UiGlyph(
                        expanded ? UiGlyphs.chevronDown : UiGlyphs.chevronRight,
                        size: 12,
                        color: selected ? c.accent : c.faint,
                      ),
                    ),
                  )
                else if (depth <= 1)
                  const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    node.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      depth >= 2 ? 12 : 12.5,
                      weight: selected
                          ? FontWeight.w600
                          : (depth == 0 ? FontWeight.w600 : FontWeight.w400),
                      color: selected
                          ? c.accent
                          : (depth >= 2 ? c.muted : c.ink),
                    ),
                  ),
                ),
                Text(
                  codexFormatCount(node.count),
                  style: UiText.mono(
                    10.5,
                    color: selected ? c.accent : c.faint,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      if (hasChildren && expanded)
        for (final child in node.children)
          ..._buildTreeNode(context, child, depth + 1),
    ];
  }

  List<Widget> _buildFavorites(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final codex = widget.codex;
    final a = widget.actions;

    return [
      OnlineSectionTitle(
        children: [
          Text(l10n.online_collections),
          const Spacer(),
          UiPressable(
            onTap: () => setState(() => _editingCollection = ''),
            builder: (context, hover) => Tooltip(
              message: l10n.online_newCollection,
              child: UiGlyph(
                UiGlyphs.plus,
                size: 14,
                color: hover ? c.ink : c.faint,
              ),
            ),
          ),
        ],
      ),
      _CodexNavRow(
        glyph: UiGlyphs.grid,
        glyphSize: 14,
        label: l10n.online_all,
        selected: codex.activeCollectionId == null,
        trailing: Text(
          '${codex.totalFavorites}',
          style: UiText.mono(11, color: c.faint),
        ),
        onTap: () => a.onSelectCollection(null),
      ),
      _CodexNavRow(
        glyph: UiGlyphs.folder,
        glyphSize: 14,
        label: l10n.online_ungrouped,
        selected: codex.activeCollectionId == '',
        trailing: Text(
          '${codex.ungroupedFavorites}',
          style: UiText.mono(11, color: c.faint),
        ),
        onTap: () => a.onSelectCollection(''),
      ),
      for (final col in codex.collections)
        _editingCollection == col.id
            ? _InlineNameInput(
                initial: col.name,
                onDone: (v) {
                  setState(() => _editingCollection = null);
                  if (v != null && v.isNotEmpty && v != col.name) {
                    a.onRenameCollection(col.id, v);
                  }
                },
              )
            : _CodexNavRow(
                glyph: UiGlyphs.folder,
                glyphSize: 14,
                label: col.name,
                selected: codex.activeCollectionId == col.id,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    Text('${col.count}', style: UiText.mono(11, color: c.faint)),
                    UiPressable(
                      onTap: () => a.onDeleteCollection(col.id),
                      builder: (context, hover) => UiGlyph(
                        UiGlyphs.close,
                        size: 11,
                        color: hover ? c.error : c.faint,
                      ),
                    ),
                  ],
                ),
                onTap: () => a.onSelectCollection(col.id),
              ),
      if (_editingCollection == '')
        _InlineNameInput(
          initial: '',
          onDone: (v) {
            setState(() => _editingCollection = null);
            if (v != null && v.isNotEmpty) a.onCreateCollection(v);
          },
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
        child: Row(
          spacing: 6,
          children: [
            Expanded(
              child: UiBtn(
                size: UiBtnSize.small,
                expand: true,
                onTap: codex.totalFavorites > 0 ? a.onExportFavorites : null,
                children: [
                  const UiGlyph(UiGlyphs.download, size: 12),
                  Flexible(
                    child: Text(
                      l10n.codex_favExport,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: UiBtn(
                size: UiBtnSize.small,
                expand: true,
                onTap: a.onImportFavorites,
                children: [
                  const UiGlyph(UiGlyphs.upload, size: 12),
                  Flexible(
                    child: Text(
                      l10n.codex_favImport,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ];
  }
}

class _CodexNavRow extends StatelessWidget {
  const _CodexNavRow({
    super.key,
    required this.glyph,
    required this.label,
    required this.onTap,
    this.glyphSize = 15,
    this.selected = false,
    this.trailing,
    this.margin = const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
    this.height = 31,
  });

  final String glyph;
  final double glyphSize;
  final String label;
  final bool selected;
  final Widget? trailing;
  final VoidCallback onTap;
  final EdgeInsetsGeometry margin;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Padding(
      padding: margin,
      child: UiPressable(
        onTap: onTap,
        builder: (context, hover) => Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: selected ? c.control : (hover ? c.hover : null),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            spacing: 8,
            children: [
              UiGlyph(
                glyph,
                size: glyphSize,
                color: selected ? c.accent : c.muted,
              ),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    13,
                    weight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: c.ink,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactGateToggle extends StatelessWidget {
  const _CompactGateToggle({
    super.key,
    required this.label,
    required this.value,
    required this.activeColor,
    required this.onTap,
  });

  final String label;
  final bool value;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return UiPressable(
      onTap: onTap,
      builder: (context, hover) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          color: hover ? c.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            Text(
              label,
              style: UiText.sans(
                11.5,
                weight: FontWeight.w500,
                color: hover || value ? c.ink : c.muted,
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 28,
              height: 16,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: value ? activeColor : c.strong,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Align(
                alignment:
                    value ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Color(0x40000000),
                        blurRadius: 2,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineNameInput extends StatefulWidget {
  const _InlineNameInput({required this.initial, required this.onDone});
  final String initial;
  final ValueChanged<String?> onDone;

  @override
  State<_InlineNameInput> createState() => _InlineNameInputState();
}

class _InlineNameInputState extends State<_InlineNameInput> {
  late final _ctrl = TextEditingController(text: widget.initial);
  final _focus = FocusNode();
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _finish(_ctrl.text.trim());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _finish(String? value) {
    if (_finished) return;
    _finished = true;
    widget.onDone(value);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: Focus(
        onKeyEvent: (_, ev) {
          if (ev is KeyDownEvent &&
              ev.logicalKey == LogicalKeyboardKey.escape) {
            _finish(null);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: c.raised,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: c.accent),
          ),
          child: TextField(
            controller: _ctrl,
            focusNode: _focus,
            style: UiText.sans(12.5, color: c.ink),
            cursorColor: c.accent,
            cursorHeight: 14,
            decoration: uiBareDecoration(
              hintText: context.l10n.online_collectionNameHint,
              hintStyle: UiText.sans(12, color: c.faint),
            ),
            onSubmitted: (v) => _finish(v.trim()),
          ),
        ),
      ),
    );
  }
}
