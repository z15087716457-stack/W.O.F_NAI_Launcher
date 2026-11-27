import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';

import '../../../../core/utils/localization_extension.dart';
import '../../../../data/models/prompt_block/prompt_block_folder.dart';
import '../../../../data/repositories/prompt_block_repository.dart';
import '../../../ui/kit/ui_colors.dart';
import '../../../ui/kit/ui_dialog.dart';
import '../../../ui/kit/ui_glyph.dart';
import '../../../ui/kit/ui_popover.dart';
import '../../../ui/kit/ui_text.dart';

class PromptBlockFolderDeleteDecision {
  const PromptBlockFolderDeleteDecision({
    required this.mode,
    this.destinationFolderId,
  });

  final PromptBlockFolderDeleteMode mode;
  final String? destinationFolderId;
}

class PromptBlockFolderDeleteDialog extends StatefulWidget {
  const PromptBlockFolderDeleteDialog({
    super.key,
    required this.folder,
    required this.destinationPaths,
  });

  final PromptBlockFolder folder;
  final Map<String, String> destinationPaths;

  static Future<PromptBlockFolderDeleteDecision?> show({
    required BuildContext context,
    required PromptBlockFolder folder,
    required Map<String, String> destinationPaths,
  }) {
    return showDialog<PromptBlockFolderDeleteDecision>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: context.ui.dark ? .6 : .45),
      builder: (context) => PromptBlockFolderDeleteDialog(
        folder: folder,
        destinationPaths: destinationPaths,
      ),
    );
  }

  @override
  State<PromptBlockFolderDeleteDialog> createState() =>
      _PromptBlockFolderDeleteDialogState();
}

class _PromptBlockFolderDeleteDialogState
    extends State<PromptBlockFolderDeleteDialog> {
  final _search = TextEditingController();
  final _destinationScroll = ScrollController();
  var _mode = PromptBlockFolderDeleteMode.moveContentsToRoot;
  String? _destinationFolderId;

  @override
  void dispose() {
    _search.dispose();
    _destinationScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final movingToFolder =
        _mode == PromptBlockFolderDeleteMode.moveContentsToFolder;
    final deletingBlocks = _mode == PromptBlockFolderDeleteMode.deleteContents;
    final hasDestinations = widget.destinationPaths.isNotEmpty;
    final destination = movingToFolder ? _destinationFolderId : null;
    final confirmEnabled = !movingToFolder || destination != null;
    final title = l10n.promptBlockLibrary_deleteFolderTitle(
      widget.folder.name.isEmpty
          ? l10n.promptBlockLibrary_unnamedFolder
          : widget.folder.name,
    );

    return Dialog(
      semanticsRole: SemanticsRole.alertDialog,
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(16),
      child: UiPopoverSurface(
        color: c.panel,
        width: 480,
        radius: 14,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UiDialogHeader(
              height: 56,
              children: [
                _actionIcon(UiGlyphs.folder, c.ink, c.control),
                Expanded(
                  child: Tooltip(
                    message: title,
                    excludeFromSemantics: true,
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: RadioGroup<PromptBlockFolderDeleteMode>(
                  groupValue: _mode,
                  onChanged: (value) {
                    if (value != null) setState(() => _mode = value);
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          l10n.promptBlockLibrary_deleteFolderDescription,
                          style: UiText.sans(13, color: c.muted),
                        ),
                      ),
                      _option(
                        PromptBlockFolderDeleteMode.moveContentsToRoot,
                        glyph: UiGlyphs.archive,
                        title: l10n.promptBlockLibrary_moveContentsToRoot,
                      ),
                      _option(
                        PromptBlockFolderDeleteMode.moveContentsToFolder,
                        glyph: UiGlyphs.folder,
                        title: l10n.promptBlockLibrary_moveContentsToFolder,
                        subtitle: hasDestinations
                            ? widget.destinationPaths[destination]
                            : l10n.promptBlockLibrary_noDestinationFolders,
                        enabled: hasDestinations,
                      ),
                      _option(
                        PromptBlockFolderDeleteMode.deleteContents,
                        glyph: UiGlyphs.trash,
                        title: l10n.promptBlockLibrary_deleteContents,
                        subtitle: l10n.promptBlockLibrary_deleteContentsWarning,
                      ),
                      if (movingToFolder) _destinationPicker(),
                    ],
                  ),
                ),
              ),
            ),
            UiDialogFooter(
              children: [
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: TextButton.styleFrom(foregroundColor: c.muted),
                        child: Text(l10n.common_cancel),
                      ),
                      FilledButton(
                        onPressed: confirmEnabled
                            ? () => Navigator.of(context).pop(
                                PromptBlockFolderDeleteDecision(
                                  mode: _mode,
                                  destinationFolderId: destination,
                                ),
                              )
                            : null,
                        style: FilledButton.styleFrom(
                          backgroundColor: deletingBlocks ? c.error : c.brand,
                          foregroundColor: deletingBlocks
                              ? c.onError
                              : c.onBrand,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: Text(
                          deletingBlocks
                              ? l10n.promptBlockLibrary_deleteFolderAndBlocks
                              : l10n.promptBlockLibrary_moveBlocksAndDeleteFolder,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _option(
    PromptBlockFolderDeleteMode value, {
    required String glyph,
    required String title,
    String? subtitle,
    bool enabled = true,
  }) {
    final c = context.ui;
    final selected = _mode == value;
    final destructive = value == PromptBlockFolderDeleteMode.deleteContents;
    final accent = destructive ? c.error : c.accent;
    final iconColor = selected || destructive ? accent : c.muted;
    return Material(
      type: MaterialType.transparency,
      child: RadioListTile<PromptBlockFolderDeleteMode>(
        value: value,
        enabled: enabled,
        selected: selected,
        activeColor: accent,
        selectedTileColor: accent.withValues(alpha: .09),
        controlAffinity: ListTileControlAffinity.trailing,
        secondary: _actionIcon(
          glyph,
          enabled ? iconColor : c.faint,
          selected || destructive ? accent.withValues(alpha: .12) : c.control,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(9),
          side: BorderSide(
            color: selected ? accent.withValues(alpha: .6) : c.line,
          ),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
        horizontalTitleGap: 10,
        minLeadingWidth: 30,
        minVerticalPadding: 8,
        minTileHeight: 52,
        titleAlignment: ListTileTitleAlignment.center,
        title: Text(
          title,
          style: UiText.sans(
            13,
            weight: FontWeight.w600,
            color: enabled ? c.ink : c.faint,
          ),
        ),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle,
                maxLines:
                    value == PromptBlockFolderDeleteMode.moveContentsToFolder &&
                        enabled
                    ? 1
                    : null,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(
                  12,
                  color: selected && destructive ? c.error : c.muted,
                ),
              ),
      ),
    );
  }

  Widget _destinationPicker() {
    const rowHeight = 35.0;
    const visibleRows = 4;
    final c = context.ui;
    final l10n = context.l10n;
    final query = _search.text.trim().toLowerCase().replaceAll(
      RegExp(r'\s*[/\\]\s*'),
      ' / ',
    );
    final matches = widget.destinationPaths.entries
        .where((entry) => entry.value.toLowerCase().contains(query))
        .toList();
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: c.line),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        TextField(
          controller: _search,
          style: UiText.sans(13, color: c.ink),
          decoration: InputDecoration(
            labelText: l10n.promptBlockLibrary_destinationFolder,
            hintText: l10n.promptBlockLibrary_searchDestinationFolders,
            filled: true,
            fillColor: c.raised,
            isDense: true,
            border: border,
            enabledBorder: border,
            focusedBorder: border.copyWith(
              borderSide: BorderSide(color: c.accent),
            ),
            prefixIcon: Icon(Icons.search, size: 17, color: c.muted),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: l10n.common_clear,
                    icon: Icon(Icons.close, size: 16, color: c.muted),
                    onPressed: () {
                      _search.clear();
                      _refreshDestinations();
                    },
                  ),
          ),
          onChanged: (_) => _refreshDestinations(),
        ),
        SizedBox(
          height:
              rowHeight * math.min(visibleRows, widget.destinationPaths.length),
          child: matches.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 10,
                  ),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Text(
                      l10n.promptBlockLibrary_noMatchingDestinationFolders,
                      style: UiText.sans(12, color: c.muted),
                    ),
                  ),
                )
              : RawScrollbar(
                  controller: _destinationScroll,
                  thumbVisibility: matches.length > visibleRows,
                  thumbColor: c.faint,
                  thickness: 4,
                  radius: const Radius.circular(2),
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(
                      context,
                    ).copyWith(scrollbars: false),
                    child: ListView.builder(
                      controller: _destinationScroll,
                      primary: false,
                      itemExtent: rowHeight,
                      itemCount: matches.length,
                      itemBuilder: (context, index) =>
                          _destinationRow(matches[index]),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _destinationRow(MapEntry<String, String> entry) {
    final c = context.ui;
    final MapEntry(key: id, value: path) = entry;
    final selected = _destinationFolderId == id;
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        selected: selected,
        selectedTileColor: c.accent.withValues(alpha: .09),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
        minLeadingWidth: 16,
        horizontalTitleGap: 8,
        leading: UiGlyph(
          UiGlyphs.folder,
          size: 15,
          color: selected ? c.accent : c.muted,
        ),
        title: Tooltip(
          message: path,
          excludeFromSemantics: true,
          child: Text(
            path,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiText.sans(13, color: selected ? c.accent : c.ink),
          ),
        ),
        trailing: selected
            ? UiGlyph(UiGlyphs.check, size: 15, color: c.accent)
            : null,
        onTap: () => setState(() => _destinationFolderId = id),
      ),
    );
  }

  void _refreshDestinations() {
    if (_destinationScroll.hasClients) _destinationScroll.jumpTo(0);
    setState(() {});
  }

  Widget _actionIcon(String glyph, Color ink, Color background) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: SizedBox.square(
        dimension: 30,
        child: Center(child: UiGlyph(glyph, size: 16, color: ink)),
      ),
    );
  }
}
