import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_text.dart';
import 'writing_studio_contract.dart';

/// 中央「稿纸正文」文档阅读与 **#2 原地无框行编辑** 舞台：
/// - 绝不渲染灰色 `<textarea>` 框或嵌套内滚动条；
/// - 进入手改态（点顶栏「手改」或双击任意行）后，呈现清晰的模式切换视觉信号：
///   行号列右侧出现 `1px` 竖分隔线、行号提亮、当前编辑行轻底色+2px 暖棕左标线、直接定位光标；
/// - 支持 `Enter` 断行插入、`Backspace` 行首合并、`↑/↓` 跨行移动、`Esc` 退出并立即保存 UTF-8 LF。
class WritingDocumentStage extends StatefulWidget {
  const WritingDocumentStage({
    super.key,
    required this.data,
    required this.actions,
    required this.editing,
    required this.serif,
    required this.onEditingChanged,
    required this.onReturnToWriter,
  });

  final WritingStudioViewData data;
  final WritingStudioActions actions;
  final bool editing;
  final bool serif;
  final ValueChanged<bool> onEditingChanged;
  final VoidCallback onReturnToWriter;

  @override
  State<WritingDocumentStage> createState() => _WritingDocumentStageState();
}

class _WritingDocumentStageState extends State<WritingDocumentStage> {
  final ScrollController _scrollController = ScrollController();
  final List<TextEditingController> _lineControllers = [];
  final List<FocusNode> _lineFocusNodes = [];
  int _activeLineIndex = 0;
  String? _loadedDocPath;
  Timer? _autoSaveTimer;
  bool _hasLocalChanges = false;
  int _pendingFocusLine = -1;

  @override
  void initState() {
    super.initState();
    _syncLinesFromWidget(force: true);
  }

  @override
  void didUpdateWidget(covariant WritingDocumentStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final docChanged = oldWidget.data.activeDocPath != widget.data.activeDocPath;
    if (docChanged) {
      if (_hasLocalChanges && oldWidget.data.activeDocPath != null) {
        _autoSaveTimer?.cancel();
        _hasLocalChanges = false;
      }
      _syncLinesFromWidget(force: true);
    } else if (!widget.editing &&
        !_listEquals(oldWidget.data.activeDocLines, widget.data.activeDocLines)) {
      _syncLinesFromWidget(force: true);
    }

    if (!oldWidget.editing && widget.editing) {
      final target = _pendingFocusLine >= 0
          ? _pendingFocusLine
          : ((widget.data.highlightStartLine ?? 1) - 1);
      _pendingFocusLine = -1;
      _focusLine(target.clamp(0, _lineFocusNodes.isEmpty ? 0 : _lineFocusNodes.length - 1));
    } else if (oldWidget.editing && !widget.editing) {
      _flushSaveNow();
    }

    if (oldWidget.data.highlightStartLine != widget.data.highlightStartLine &&
        widget.data.highlightStartLine != null) {
      _scrollToLine(widget.data.highlightStartLine!);
    }
  }

  @override
  void dispose() {
    _autoSaveTimer?.cancel();
    _scrollController.dispose();
    _disposeLineEditors();
    super.dispose();
  }

  void _disposeLineEditors() {
    for (final c in _lineControllers) {
      c.dispose();
    }
    for (final f in _lineFocusNodes) {
      f.dispose();
    }
    _lineControllers.clear();
    _lineFocusNodes.clear();
  }

  void _syncLinesFromWidget({bool force = false}) {
    final path = widget.data.activeDocPath;
    final lines = widget.data.activeDocLines.isEmpty
        ? const ['']
        : widget.data.activeDocLines;
    if (!force && path == _loadedDocPath && _lineControllers.length == lines.length) {
      return;
    }
    _loadedDocPath = path;
    _disposeLineEditors();
    for (var i = 0; i < lines.length; i++) {
      _addEditorAt(i, lines[i]);
    }
    if (_activeLineIndex >= _lineControllers.length) {
      _activeLineIndex = _lineControllers.isEmpty ? 0 : _lineControllers.length - 1;
    }
  }

  void _addEditorAt(int index, String text) {
    final ctrl = TextEditingController(text: text);
    final node = FocusNode();
    node.addListener(() {
      if (node.hasFocus && mounted) {
        final idx = _lineFocusNodes.indexOf(node);
        if (idx >= 0 && idx != _activeLineIndex) {
          setState(() => _activeLineIndex = idx);
        }
      }
    });
    _lineControllers.insert(index, ctrl);
    _lineFocusNodes.insert(index, node);
  }

  void _focusLine(int index, {int? offset}) {
    if (index < 0 || index >= _lineFocusNodes.length) return;
    setState(() => _activeLineIndex = index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || index >= _lineFocusNodes.length) return;
      final ctrl = _lineControllers[index];
      final targetOffset = (offset ?? ctrl.text.length).clamp(0, ctrl.text.length);
      ctrl.selection = TextSelection.collapsed(offset: targetOffset);
      _lineFocusNodes[index].requestFocus();
    });
  }

  void _scrollToLine(int lineNo) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final approxOffset = ((lineNo - 4).clamp(0, 100000) * 30.0);
      final maxScroll = _scrollController.position.maxScrollExtent;
      _scrollController.animateTo(
        approxOffset.clamp(0.0, maxScroll),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _scheduleAutoSave() {
    _hasLocalChanges = true;
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(const Duration(milliseconds: 650), _flushSaveNow);
  }

  void _flushSaveNow() {
    _autoSaveTimer?.cancel();
    _autoSaveTimer = null;
    if (!_hasLocalChanges) return;
    _hasLocalChanges = false;
    final lines = [for (final c in _lineControllers) c.text];
    widget.actions.onSaveInlineLines(lines);
  }

  void _enterEditAtLine(int index) {
    _pendingFocusLine = index;
    if (!widget.editing) {
      widget.onEditingChanged(true);
    } else {
      _focusLine(index);
    }
  }

  KeyEventResult _handleLineKey(int index, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _flushSaveNow();
      widget.onEditingChanged(false);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      final ctrl = _lineControllers[index];
      final sel = ctrl.selection;
      final splitPos = sel.isValid ? sel.start.clamp(0, ctrl.text.length) : ctrl.text.length;
      final before = ctrl.text.substring(0, splitPos);
      final after = ctrl.text.substring(
        sel.isValid ? sel.end.clamp(splitPos, ctrl.text.length) : splitPos,
      );
      ctrl.text = before;
      setState(() {
        _addEditorAt(index + 1, after);
      });
      _scheduleAutoSave();
      _focusLine(index + 1, offset: 0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace && index > 0) {
      final ctrl = _lineControllers[index];
      final sel = ctrl.selection;
      if (sel.isValid && sel.isCollapsed && sel.start == 0) {
        final prevCtrl = _lineControllers[index - 1];
        final joinOffset = prevCtrl.text.length;
        prevCtrl.text = prevCtrl.text + ctrl.text;
        final removedCtrl = _lineControllers.removeAt(index);
        final removedNode = _lineFocusNodes.removeAt(index);
        removedCtrl.dispose();
        removedNode.dispose();
        setState(() {
          _activeLineIndex = index - 1;
        });
        _scheduleAutoSave();
        _focusLine(index - 1, offset: joinOffset);
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.arrowUp && index > 0) {
      final col = _lineControllers[index].selection.baseOffset;
      _focusLine(index - 1, offset: col < 0 ? null : col);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown &&
        index + 1 < _lineControllers.length) {
      final col = _lineControllers[index].selection.baseOffset;
      _focusLine(index + 1, offset: col < 0 ? null : col);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// 解析索引文档中的短引用，例如 `（07:39-41）`、`（01:21–31）` 或 `(02:118)`，允许直接跳转对应正文行。
  List<WritingLocationRef> _extractInlineIndexRefs(String line) {
    final chapters = widget.data.snapshot?.chapters ?? const <WritingChapterInfo>[];
    if (chapters.isEmpty) return const [];
    final results = <WritingLocationRef>[];
    final matches = RegExp(
      r'[（(](\d{2,3}):(\d+)(?:[–\-—](\d+))?[）)]',
    ).allMatches(line);
    for (final m in matches) {
      final numStr = m.group(1)!.padLeft(2, '0');
      final start = int.tryParse(m.group(2)!) ?? 1;
      final end = int.tryParse(m.group(3) ?? '') ?? start;
      final ch = chapters.where((c) => c.numberLabel == numStr).firstOrNull;
      if (ch != null) {
        results.add(
          WritingLocationRef(
            relativePath: ch.relativePath,
            startLine: start,
            endLine: end,
            description: '索引出处 $numStr:$start${end == start ? '' : '-$end'}',
          ),
        );
      }
    }
    return results;
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final d = widget.data;
    final docPath = d.activeDocPath;
    if (docPath == null) {
      return Center(
        child: Text(
          '从左侧目录选择任意章节、大纲、人设或资料索引即可阅读与原地手改',
          style: UiText.sans(13, color: c.faint),
        ),
      );
    }

    final archAccent = WritingArchivistPalette.accent(c);
    final archText = WritingArchivistPalette.text(c);
    final isIndexFile = docPath.startsWith('资料/');
    final isBodyFile = docPath.startsWith('正文/');
    final totalChars = d.activeDocLines.fold<int>(
      0,
      (sum, line) => sum + line.replaceAll(RegExp(r'\s+'), '').length,
    );
    final baseStyle = UiText.sans(
      15,
      color: c.ink.withValues(alpha: 0.92),
    ).copyWith(height: 1.85);
    final lineStyle = widget.serif
        ? baseStyle.copyWith(fontFamily: 'Noto Serif SC')
        : baseStyle;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 资料员跳行定位横幅
        if (d.highlightStartLine != null)
          Container(
            key: const Key('writing-jump-banner'),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            decoration: BoxDecoration(
              color: WritingArchivistPalette.bannerBg(c),
              border: Border(
                bottom: BorderSide(color: WritingArchivistPalette.border(c)),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.my_location_rounded, size: 14, color: archAccent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${d.jumpBannerReason ?? '行号定位'} · L${d.highlightStartLine}${d.highlightEndLine != null && d.highlightEndLine != d.highlightStartLine ? '-L${d.highlightEndLine}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(12, color: archText, weight: FontWeight.w500),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: widget.onReturnToWriter,
                  child: Text(
                    '回主笔写作',
                    style: UiText.sans(11.5, color: archText),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: widget.actions.onClearJumpHighlight,
                  child: Text(
                    '清除高亮',
                    style: UiText.sans(11.5, color: c.muted),
                  ),
                ),
              ],
            ),
          ),

        // 稿纸正文主卷轴（无任何外框，整页唯一滚动条）
        Expanded(
          child: Scrollbar(
            controller: _scrollController,
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(32, 24, 32, 96),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 740),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 文档头部元信息（编辑态与阅读态清晰区分）
                      Container(
                        padding: const EdgeInsets.only(bottom: 12),
                        margin: const EdgeInsets.only(bottom: 18),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: widget.editing
                                  ? archAccent.withValues(alpha: 0.35)
                                  : c.border,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                docPath,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: UiText.mono(
                                  11.5,
                                  color: widget.editing ? archText : c.faint,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            if (d.activeDocEditedDirty && isBodyFile) ...[
                              InkWell(
                                key: const Key('writing-recheck-pill'),
                                onTap: widget.actions.onNotifyArchivistRecheck,
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: WritingArchivistPalette.soft(c),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: WritingArchivistPalette.border(c),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.menu_book_outlined,
                                        size: 12,
                                        color: archAccent,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        '已自动保存 · 通知资料员重核行号',
                                        style: UiText.sans(
                                          11,
                                          color: archText,
                                          weight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                            ],
                            Text(
                              widget.editing
                                  ? '$totalChars 字 · UTF-8 LF · 原地行编辑（回车换行 · Esc 退出）'
                                  : '$totalChars 字 · UTF-8 LF · 双击任意行原地手改',
                              style: UiText.mono(
                                11,
                                color: widget.editing ? archAccent : c.faint,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // 逐行渲染（无框，行号与文本 1:1 严格对齐）
                      for (var i = 0; i < _lineControllers.length; i++)
                        _buildLineRow(
                          context: context,
                          index: i,
                          lineNo: i + 1,
                          lineStyle: lineStyle,
                          isIndexFile: isIndexFile,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLineRow({
    required BuildContext context,
    required int index,
    required int lineNo,
    required TextStyle lineStyle,
    required bool isIndexFile,
  }) {
    final c = context.ui;
    final d = widget.data;
    final archAccent = WritingArchivistPalette.accent(c);
    final isHighlighted =
        d.highlightStartLine != null &&
        lineNo >= d.highlightStartLine! &&
        lineNo <= (d.highlightEndLine ?? d.highlightStartLine!);
    final isActiveEdit = widget.editing && index == _activeLineIndex;
    final text = _lineControllers[index].text;
    final isHeading = text.startsWith('#');
    final effectiveStyle = isHeading
        ? lineStyle.copyWith(
            fontSize: text.startsWith('# ') ? 20 : 16.5,
            fontWeight: FontWeight.w700,
            color: c.ink,
          )
        : lineStyle;

    Color rowBg = Colors.transparent;
    Color? leftMarker;
    if (isHighlighted) {
      rowBg = WritingArchivistPalette.soft(c);
      leftMarker = archAccent;
    } else if (isActiveEdit) {
      rowBg = c.dark ? const Color(0xFF171717) : c.hover;
      leftMarker = archAccent.withValues(alpha: 0.78);
    }

    final inlineRefs = (!widget.editing && isIndexFile)
        ? _extractInlineIndexRefs(text)
        : const <WritingLocationRef>[];

    return Container(
      key: ValueKey('writing-doc-line-$lineNo'),
      decoration: BoxDecoration(
        color: rowBg,
        borderRadius: BorderRadius.circular(4),
        border: leftMarker != null
            ? Border(left: BorderSide(color: leftMarker, width: 2))
            : null,
      ),
      padding: EdgeInsets.only(left: leftMarker != null ? 2 : 4, right: 6),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 左侧真实行号 + 编辑态竖向 gutter 分隔线（清晰区分编辑模式与阅读模式）
            Container(
              width: 44,
              padding: const EdgeInsets.only(right: 10, top: 4),
              decoration: widget.editing
                  ? BoxDecoration(
                      border: Border(
                        right: BorderSide(
                          color: isActiveEdit
                              ? archAccent.withValues(alpha: 0.48)
                              : c.border,
                        ),
                      ),
                    )
                  : null,
              alignment: Alignment.topRight,
              child: Text(
                '$lineNo',
                style: UiText.mono(
                  11,
                  color: isActiveEdit
                      ? archAccent
                      : (widget.editing ? c.muted : c.faint.withValues(alpha: 0.72)),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: widget.editing
                  ? Focus(
                      onKeyEvent: (_, event) => _handleLineKey(index, event),
                      child: TextField(
                        controller: _lineControllers[index],
                        focusNode: _lineFocusNodes[index],
                        maxLines: null,
                        keyboardType: TextInputType.text,
                        style: effectiveStyle,
                        cursorColor: archAccent,
                        onChanged: (value) {
                          if (value.contains('\n') || value.contains('\r')) {
                            final parts = value
                                .replaceAll('\r\n', '\n')
                                .replaceAll('\r', '\n')
                                .split('\n');
                            _lineControllers[index].text = parts.first;
                            setState(() {
                              for (var k = 1; k < parts.length; k++) {
                                _addEditorAt(index + k, parts[k]);
                              }
                            });
                            _scheduleAutoSave();
                            _focusLine(
                              index + parts.length - 1,
                              offset: parts.last.length,
                            );
                            return;
                          }
                          _scheduleAutoSave();
                        },
                        decoration: const InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(vertical: 2),
                        ),
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onDoubleTap: () => _enterEditAtLine(index),
                            child: SelectableText(
                              text.isEmpty ? ' ' : text,
                              style: effectiveStyle,
                            ),
                          ),
                          if (inlineRefs.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3, bottom: 2),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  for (final loc in inlineRefs)
                                    InkWell(
                                      onTap: () =>
                                          widget.actions.onJumpToLocation(loc),
                                      borderRadius: BorderRadius.circular(4),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: WritingArchivistPalette.soft(c),
                                          borderRadius:
                                              BorderRadius.circular(4),
                                          border: Border.all(
                                            color:
                                                WritingArchivistPalette.border(
                                                  c,
                                                ),
                                          ),
                                        ),
                                        child: Text(
                                          '跳行 ${loc.displayRef} ↗',
                                          style: UiText.mono(
                                            10.5,
                                            color: WritingArchivistPalette.text(
                                              c,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 中央「修订 Diff」审阅舞台（常规写入模式下改旧章触发的落盘门禁）。
class WritingDiffStage extends StatelessWidget {
  const WritingDiffStage({
    super.key,
    required this.diff,
    required this.archivistEnabled,
    required this.onApprove,
    required this.onReject,
  });

  final WritingPendingDiff? diff;
  final bool archivistEnabled;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    if (diff == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.difference_outlined, size: 32, color: c.faint),
            const SizedBox(height: 10),
            Text(
              '当前没有待确认的修订 Diff',
              style: UiText.sans(13.5, color: c.muted, weight: FontWeight.w500),
            ),
            const SizedBox(height: 4),
            Text(
              '在「常规写入」模式下，主笔修改已有旧章时会先在此展示红绿对照等待确认。',
              style: UiText.sans(12, color: c.faint),
            ),
          ],
        ),
      );
    }

    final d = diff!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 顶部审阅确认横幅（单行不换行按钮）
        Container(
          key: const Key('writing-diff-banner'),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          decoration: BoxDecoration(
            color: c.warnBg,
            border: Border(
              bottom: BorderSide(color: c.warn.withValues(alpha: 0.32)),
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.compare_arrows_rounded, size: 16, color: c.warn),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '待确认修订 · ${d.relativePath}（+${d.addedCount} / -${d.removedCount}）',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        12.5,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      d.reason,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(11.5, color: c.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton(
                onPressed: onReject,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  side: BorderSide(color: c.border),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                child: Text(
                  '退回重改',
                  maxLines: 1,
                  softWrap: false,
                  style: UiText.sans(12, color: c.ink),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('writing-diff-approve-btn'),
                onPressed: onApprove,
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: c.ink,
                  foregroundColor: c.bg,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                ),
                child: Text(
                  archivistEnabled ? '确认写入并重核行号' : '确认写入文件',
                  maxLines: 1,
                  softWrap: false,
                  style: UiText.sans(12, weight: FontWeight.w600, color: c.bg),
                ),
              ),
            ],
          ),
        ),
        // 红绿对照行
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            itemCount: d.diffLines.length,
            itemBuilder: (context, idx) {
              final line = d.diffLines[idx];
              final isAdd = line.kind == WritingDiffLineKind.added;
              final isRem = line.kind == WritingDiffLineKind.removed;
              final bg = isAdd
                  ? c.ok.withValues(alpha: c.dark ? 0.13 : 0.12)
                  : (isRem
                        ? c.error.withValues(alpha: c.dark ? 0.14 : 0.11)
                        : Colors.transparent);
              final prefix = isAdd ? '+' : (isRem ? '-' : ' ');
              final markerColor = isAdd ? c.ok : (isRem ? c.error : c.faint);
              return Container(
                color: bg,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 38,
                      child: Text(
                        '${line.lineNumber}',
                        textAlign: TextAlign.right,
                        style: UiText.mono(11, color: c.faint),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      prefix,
                      style: UiText.mono(
                        12.5,
                        color: markerColor,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SelectableText(
                        line.text.isEmpty ? ' ' : line.text,
                        style: UiText.sans(
                          13.5,
                          color: isRem ? c.muted : c.ink,
                        ).copyWith(height: 1.65),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
