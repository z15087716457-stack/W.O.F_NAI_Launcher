import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/models/writing_studio/writing_studio_models.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_text.dart';
import '../text_studio/text_studio_markdown.dart';
import 'writing_studio_contract.dart';
import 'writing_studio_icons.dart';

/// 成品阅读态中的一个逻辑 Markdown 块（严格映射回原始 1-based 行区间，
/// 既可做完整无行号成品书稿渲染，又可精准支持双击入行编辑与资料员跳行高亮）。
class _DocMdBlock {
  const _DocMdBlock({
    required this.startLine,
    required this.endLine,
    required this.markdown,
    required this.topGap,
    this.isHeading = false,
    this.linkMap = const {},
  });

  final int startLine;
  final int endLine;
  final String markdown;
  final double topGap;
  final bool isHeading;
  final Map<String, WritingLocationRef> linkMap;

  bool overlaps(int targetStart, int targetEnd) =>
      endLine >= targetStart && startLine <= targetEnd;
}

/// 中央「稿纸正文」文档舞台：
/// - **默认阅读预览态（#5 / #8）**：彻底隐藏行号与空行占位，以虚拟化 `ListView.builder` 做完整成品 Markdown 渲染
///   （标题、加粗、斜体、引文、列表、表格、分隔线 + 自选系统字体）；`资料/` 索引不再堆叠行下密集胶囊，
///   改为紧贴引文括号后的行内可点橙色小箭头 `↗`；双击正文段落可瞬切原地手改，资料员跳行自动定位高亮。
/// - **手改编辑态（#2 / #3 / #4 / #8）**：同样采用虚拟化 `ListView.builder`（无 `IntrinsicHeight`、按需延迟创建行控制器），
///   按文档最大行号位数收紧行号列宽让左侧暖棕弧形括号紧贴数字，彻底去除灰底/悬停灰块与右侧 6px 凸尾。
class WritingDocumentStage extends StatefulWidget {
  const WritingDocumentStage({
    super.key,
    required this.data,
    required this.actions,
    required this.editing,
    this.fontFamily,
    required this.onEditingChanged,
    required this.onReturnToWriter,
    this.onQuoteSelection,
  });

  final WritingStudioViewData data;
  final WritingStudioActions actions;
  final bool editing;
  final String? fontFamily;
  final ValueChanged<bool> onEditingChanged;
  final VoidCallback onReturnToWriter;
  final ValueChanged<WritingQuoteRef>? onQuoteSelection;

  @override
  State<WritingDocumentStage> createState() => _WritingDocumentStageState();
}

class _WritingDocumentStageState extends State<WritingDocumentStage> {
  final ScrollController _scrollController = ScrollController();

  List<String> _lines = const [];
  List<_DocMdBlock> _previewBlocks = const [];

  /// 仅在进入 `#2` 手改态时按需创建，阅读预览态零控制器开销（根治 600+ 行资料索引卡顿）。
  List<TextEditingController>? _lineControllers;
  List<FocusNode>? _lineFocusNodes;

  int _activeLineIndex = 0;
  String? _loadedDocKey;
  int _loadedChapterCount = -1;
  bool _dirtySinceOpen = false;
  Timer? _autoSaveTimer;
  String _selectedPlainText = '';

  static final RegExp _parenGroupPattern = RegExp(r'([（(])([^）)\n]{3,160})([）)])');
  static final RegExp _chapLineRefPattern = RegExp(
    r'(\d{1,3}):(\d+)(?:[–\-—](\d+))?',
  );
  static final RegExp _orderedListPattern = RegExp(r'^\s*\d+\.\s+');
  static final RegExp _unorderedListPattern = RegExp(r'^\s*[-*+]\s+');
  static final RegExp _hrPattern = RegExp(r'^\s*([-*_])(?:\s*\1){2,}\s*$');

  @override
  void initState() {
    super.initState();
    _syncFromProps(force: true);
    if (widget.editing) {
      _ensureEditorsInitialized();
    }
    _scheduleScrollToHighlight();
  }

  @override
  void didUpdateWidget(covariant WritingDocumentStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final docChanged = oldWidget.data.activeDocPath != widget.data.activeDocPath;
    final chaptersChanged =
        (oldWidget.data.snapshot?.chapters.length ?? 0) !=
        (widget.data.snapshot?.chapters.length ?? 0);
    final linesChanged = !_listEquals(
      oldWidget.data.activeDocLines,
      widget.data.activeDocLines,
    );

    if (docChanged) {
      if (_dirtySinceOpen) {
        _flushSaveNow();
      }
      _selectedPlainText = '';
      _disposeEditors();
      _syncFromProps(force: true);
      if (widget.editing) {
        _ensureEditorsInitialized();
      }
    } else if (linesChanged && !_dirtySinceOpen) {
      _syncFromProps(force: true);
      if (widget.editing) {
        _disposeEditors();
        _ensureEditorsInitialized();
      }
    } else if (chaptersChanged) {
      _rebuildPreviewBlocks();
    }

    if (oldWidget.editing != widget.editing) {
      _selectedPlainText = '';
      if (widget.editing) {
        _ensureEditorsInitialized();
        final target = _activeLineIndex.clamp(
          0,
          (_lineFocusNodes?.length ?? 1) - 1,
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              _lineFocusNodes != null &&
              target < _lineFocusNodes!.length) {
            _lineFocusNodes![target].requestFocus();
          }
        });
      } else {
        if (_dirtySinceOpen) {
          _flushSaveNow();
        }
        _captureLinesFromEditors();
        _disposeEditors();
        _rebuildPreviewBlocks();
      }
    }

    if (oldWidget.data.highlightStartLine != widget.data.highlightStartLine ||
        docChanged) {
      _scheduleScrollToHighlight();
    }
  }

  @override
  void dispose() {
    _autoSaveTimer?.cancel();
    if (_dirtySinceOpen) {
      _flushSaveNow();
    }
    _disposeEditors();
    _scrollController.dispose();
    super.dispose();
  }

  bool _listEquals(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _syncFromProps({bool force = false}) {
    final docKey = widget.data.activeDocPath;
    final chapterCount = widget.data.snapshot?.chapters.length ?? 0;
    if (!force &&
        docKey == _loadedDocKey &&
        chapterCount == _loadedChapterCount) {
      return;
    }
    _loadedDocKey = docKey;
    _loadedChapterCount = chapterCount;
    _dirtySinceOpen = false;
    final raw = widget.data.activeDocLines;
    _lines = raw.isEmpty ? [''] : List<String>.from(raw);
    _activeLineIndex = _activeLineIndex.clamp(0, _lines.length - 1);
    _rebuildPreviewBlocks();
  }

  void _ensureEditorsInitialized() {
    if (_lineControllers != null && _lineControllers!.length == _lines.length) {
      return;
    }
    _disposeEditors();
    _lineControllers = [];
    _lineFocusNodes = [];
    for (var i = 0; i < _lines.length; i++) {
      _addEditorAt(i, _lines[i]);
    }
  }

  void _captureLinesFromEditors() {
    final ctrls = _lineControllers;
    if (ctrls == null) return;
    _lines = [for (final c in ctrls) c.text];
    if (_lines.isEmpty) _lines = [''];
  }

  void _disposeEditors() {
    if (_lineControllers != null) {
      for (final c in _lineControllers!) {
        c.dispose();
      }
      _lineControllers = null;
    }
    if (_lineFocusNodes != null) {
      for (final f in _lineFocusNodes!) {
        f.dispose();
      }
      _lineFocusNodes = null;
    }
  }

  void _addEditorAt(int index, String text) {
    final ctrl = TextEditingController(text: text);
    final node = FocusNode();
    node.addListener(() {
      if (node.hasFocus && mounted) {
        final idx = _lineFocusNodes?.indexOf(node) ?? -1;
        if (idx >= 0 && idx != _activeLineIndex) {
          setState(() => _activeLineIndex = idx);
        }
      }
    });
    _lineControllers!.insert(index, ctrl);
    _lineFocusNodes!.insert(index, node);
  }

  void _scheduleAutoSave() {
    _dirtySinceOpen = true;
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(const Duration(milliseconds: 520), _flushSaveNow);
  }

  void _flushSaveNow() {
    _autoSaveTimer?.cancel();
    if (!_dirtySinceOpen) return;
    _dirtySinceOpen = false;
    _captureLinesFromEditors();
    widget.actions.onSaveInlineLines(List<String>.from(_lines));
  }

  void _scheduleScrollToHighlight() {
    final targetLine = widget.data.highlightStartLine;
    if (targetLine == null || targetLine <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      double estimated;
      if (widget.editing) {
        estimated = ((targetLine - 4).clamp(0, _lines.length) * 32.0);
      } else {
        var blockIdx = 0;
        for (var i = 0; i < _previewBlocks.length; i++) {
          if (_previewBlocks[i].endLine >= targetLine) {
            blockIdx = i;
            break;
          }
        }
        estimated = (blockIdx - 2).clamp(0, _previewBlocks.length) * 46.0;
      }
      final maxExt = _scrollController.position.maxScrollExtent;
      _scrollController.animateTo(
        estimated.clamp(0.0, maxExt),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _enterEditAtLine(int index) {
    final clamped = index.clamp(0, _lines.length - 1);
    setState(() {
      _activeLineIndex = clamped;
    });
    if (!widget.editing) {
      widget.onEditingChanged(true);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _ensureEditorsInitialized();
      if (_lineFocusNodes != null && clamped < _lineFocusNodes!.length) {
        _lineFocusNodes![clamped].requestFocus();
      }
    });
  }

  void _focusLine(int index, {int? offset}) {
    final ctrls = _lineControllers;
    final nodes = _lineFocusNodes;
    if (ctrls == null || nodes == null || ctrls.isEmpty) return;
    final clamped = index.clamp(0, ctrls.length - 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _lineFocusNodes == null || clamped >= _lineFocusNodes!.length) {
        return;
      }
      _lineFocusNodes![clamped].requestFocus();
      final ctrl = _lineControllers![clamped];
      final targetOffset = (offset ?? ctrl.text.length).clamp(
        0,
        ctrl.text.length,
      );
      ctrl.selection = TextSelection.collapsed(offset: targetOffset);
    });
  }

  KeyEventResult _handleLineKey(int index, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final ctrls = _lineControllers;
    final nodes = _lineFocusNodes;
    if (ctrls == null || nodes == null || index >= ctrls.length) {
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.escape) {
      _flushSaveNow();
      widget.onEditingChanged(false);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      final ctrl = ctrls[index];
      final sel = ctrl.selection;
      final splitAt = sel.isValid ? sel.start : ctrl.text.length;
      final before = ctrl.text.substring(0, splitAt);
      final after = ctrl.text.substring(sel.isValid ? sel.end : splitAt);
      ctrl.text = before;
      setState(() {
        _addEditorAt(index + 1, after);
        _lines.insert(index + 1, after);
        _lines[index] = before;
        _activeLineIndex = index + 1;
      });
      _scheduleAutoSave();
      _focusLine(index + 1, offset: 0);
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.backspace && index > 0) {
      final ctrl = ctrls[index];
      final sel = ctrl.selection;
      if (sel.isCollapsed && sel.start == 0) {
        final prev = ctrls[index - 1];
        final prevLen = prev.text.length;
        final merged = prev.text + ctrl.text;
        prev.text = merged;
        final removedCtrl = ctrls.removeAt(index);
        final removedNode = nodes.removeAt(index);
        setState(() {
          _lines.removeAt(index);
          _lines[index - 1] = merged;
          _activeLineIndex = index - 1;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          removedCtrl.dispose();
          removedNode.dispose();
        });
        _scheduleAutoSave();
        _focusLine(index - 1, offset: prevLen);
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.arrowUp && index > 0) {
      final ctrl = ctrls[index];
      final sel = ctrl.selection;
      if (sel.isCollapsed && sel.start == 0) {
        _focusLine(index - 1);
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.arrowDown && index < ctrls.length - 1) {
      final ctrl = ctrls[index];
      final sel = ctrl.selection;
      if (sel.isCollapsed && sel.start == ctrl.text.length) {
        _focusLine(index + 1, offset: 0);
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  /// 将原始文档行切分为逻辑 Markdown 块（仅在文档变化或切出编辑态时计算一次）。
  /// 对于 `资料/` 或任意标记为 `index` 的索引文件，将括号内的 `(01:15)` / `（01:15、20:207–231）`
  /// 原位渲染为括号内橙色超链接 `（01:15↗）` / `（01:15↗、20:207–231↗）`。
  void _rebuildPreviewBlocks() {
    final docPath = widget.data.activeDocPath ?? '';
    final isIndexFile =
        docPath.startsWith('资料/') ||
        docPath.contains('/资料/') ||
        (widget.data.snapshot?.indexRelativePaths.contains(docPath) ?? false);
    final chaptersByNum = <int, String>{};
    for (final ch in widget.data.snapshot?.chapters ?? const <WritingChapterInfo>[]) {
      final num = ch.number;
      if (num != null) {
        chaptersByNum[num] = ch.relativePath;
      }
    }

    final blocks = <_DocMdBlock>[];
    final total = _lines.length;
    var i = 0;

    while (i < total) {
      final line = _lines[i];
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        i++;
        continue;
      }

      // 1. 围栏代码块 ```
      if (trimmed.startsWith('```') || trimmed.startsWith('~~~')) {
        final fence = trimmed.startsWith('```') ? '```' : '~~~';
        final start = i;
        i++;
        while (i < total && !_lines[i].trim().startsWith(fence)) {
          i++;
        }
        if (i < total) i++;
        blocks.add(
          _makePreviewBlock(
            startLine: start + 1,
            endLine: i,
            raw: _lines.sublist(start, i).join('\n'),
            topGap: blocks.isEmpty ? 0 : 12,
            isIndexFile: false,
            chaptersByNum: chaptersByNum,
          ),
        );
        continue;
      }

      // 2. ATX 标题 # / ## / ### ...
      if (trimmed.startsWith('#')) {
        final isMajor = trimmed.startsWith('# ') || trimmed.startsWith('## ');
        blocks.add(
          _makePreviewBlock(
            startLine: i + 1,
            endLine: i + 1,
            raw: line,
            topGap: blocks.isEmpty ? 0 : (isMajor ? 22 : 16),
            isHeading: true,
            isIndexFile: isIndexFile,
            chaptersByNum: chaptersByNum,
          ),
        );
        i++;
        continue;
      }

      // 3. 分隔线 --- / *** / ___
      if (_hrPattern.hasMatch(line)) {
        blocks.add(
          _DocMdBlock(
            startLine: i + 1,
            endLine: i + 1,
            markdown: '---',
            topGap: blocks.isEmpty ? 0 : 14,
          ),
        );
        i++;
        continue;
      }

      // 4. 表格块（连续 | 行）
      if (trimmed.startsWith('|')) {
        final start = i;
        while (i < total && _lines[i].trim().startsWith('|')) {
          i++;
        }
        blocks.add(
          _makePreviewBlock(
            startLine: start + 1,
            endLine: i,
            raw: _lines.sublist(start, i).join('\n'),
            topGap: blocks.isEmpty ? 0 : 14,
            isIndexFile: isIndexFile,
            chaptersByNum: chaptersByNum,
          ),
        );
        continue;
      }

      // 5. 引用块（连续 > 行）
      if (trimmed.startsWith('>')) {
        final start = i;
        while (i < total && _lines[i].trim().startsWith('>')) {
          i++;
        }
        blocks.add(
          _makePreviewBlock(
            startLine: start + 1,
            endLine: i,
            raw: _lines.sublist(start, i).join('\n'),
            topGap: blocks.isEmpty ? 0 : 12,
            isIndexFile: isIndexFile,
            chaptersByNum: chaptersByNum,
          ),
        );
        continue;
      }

      // 6. 列表项（单条独立成块：既保证 600+ 行资料索引轻量化虚拟滚动，又让跳行高亮精确到单条）
      if (_unorderedListPattern.hasMatch(line) ||
          _orderedListPattern.hasMatch(line)) {
        final start = i;
        i++;
        // 吸收缩进续行
        while (i < total &&
            _lines[i].trim().isNotEmpty &&
            (_lines[i].startsWith('  ') || _lines[i].startsWith('\t')) &&
            !_unorderedListPattern.hasMatch(_lines[i]) &&
            !_orderedListPattern.hasMatch(_lines[i])) {
          i++;
        }
        blocks.add(
          _makePreviewBlock(
            startLine: start + 1,
            endLine: i,
            raw: _lines.sublist(start, i).join('\n'),
            topGap: blocks.isEmpty ? 0 : 7,
            isIndexFile: isIndexFile,
            chaptersByNum: chaptersByNum,
          ),
        );
        continue;
      }

      // 7. 普通正文段落（合并连续非空普通行）
      final start = i;
      i++;
      while (i < total) {
        final next = _lines[i];
        final nextTrim = next.trim();
        if (nextTrim.isEmpty ||
            nextTrim.startsWith('#') ||
            nextTrim.startsWith('```') ||
            nextTrim.startsWith('~~~') ||
            nextTrim.startsWith('|') ||
            nextTrim.startsWith('>') ||
            _hrPattern.hasMatch(next) ||
            _unorderedListPattern.hasMatch(next) ||
            _orderedListPattern.hasMatch(next)) {
          break;
        }
        i++;
      }
      blocks.add(
        _makePreviewBlock(
          startLine: start + 1,
          endLine: i,
          raw: _lines.sublist(start, i).join('\n'),
          topGap: blocks.isEmpty ? 0 : 13,
          isIndexFile: isIndexFile,
          chaptersByNum: chaptersByNum,
        ),
      );
    }

    _previewBlocks = blocks;
  }

  _DocMdBlock _makePreviewBlock({
    required int startLine,
    required int endLine,
    required String raw,
    required double topGap,
    bool isHeading = false,
    required bool isIndexFile,
    required Map<int, String> chaptersByNum,
  }) {
    if (!isIndexFile || chaptersByNum.isEmpty) {
      return _DocMdBlock(
        startLine: startLine,
        endLine: endLine,
        markdown: raw,
        topGap: topGap,
        isHeading: isHeading,
      );
    }

    final links = <String, WritingLocationRef>{};
    var seq = 0;
    final transformed = raw.replaceAllMapped(_parenGroupPattern, (groupMatch) {
      final openParen = groupMatch.group(1)!;
      final inner = groupMatch.group(2)!;
      final closeParen = groupMatch.group(3)!;
      var replacedAny = false;
      final nextInner = inner.replaceAllMapped(_chapLineRefPattern, (m) {
        final chapNum = int.tryParse(m.group(1) ?? '');
        final start = int.tryParse(m.group(2) ?? '');
        if (chapNum == null || start == null) return m.group(0)!;
        final end = int.tryParse(m.group(3) ?? '') ?? start;
        final rel = chaptersByNum[chapNum];
        if (rel == null) return m.group(0)!;
        final token = 'writing-loc://$seq';
        seq++;
        replacedAny = true;
        links[token] = WritingLocationRef(
          relativePath: rel,
          startLine: start,
          endLine: end,
        );
        // #2 箭头置入括号内，整段 `章:行↗` 化为行内橙色可点超链接
        return '[${m.group(0)}↗]($token)';
      });
      if (!replacedAny) return groupMatch.group(0)!;
      return '$openParen$nextInner$closeParen';
    });

    return _DocMdBlock(
      startLine: startLine,
      endLine: endLine,
      markdown: transformed,
      topGap: topGap,
      isHeading: isHeading,
      linkMap: links,
    );
  }

  WritingQuoteRef _buildQuoteRefFromSelection(String rawText) {
    final docPath = widget.data.activeDocPath ?? '';
    final cleaned = rawText.trim();
    final pieces = cleaned
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    var startLine = 1;
    var endLine = 1;
    if (pieces.isNotEmpty && _lines.isNotEmpty) {
      final firstNeedle = pieces.first.length > 24
          ? pieces.first.substring(0, 24)
          : pieces.first;
      final lastNeedle = pieces.last.length > 24
          ? pieces.last.substring(0, 24)
          : pieces.last;
      for (var i = 0; i < _lines.length; i++) {
        if (_lines[i].contains(firstNeedle)) {
          startLine = i + 1;
          endLine = i + 1;
          break;
        }
      }
      for (var i = startLine - 1; i < _lines.length; i++) {
        if (_lines[i].contains(lastNeedle)) {
          endLine = i + 1;
          break;
        }
      }
    }
    return WritingQuoteRef(
      id: 'q_${DateTime.now().microsecondsSinceEpoch}',
      relativePath: docPath,
      startLine: startLine,
      endLine: endLine < startLine ? startLine : endLine,
      snippet: cleaned.length > 360 ? '${cleaned.substring(0, 360)}…' : cleaned,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final d = widget.data;
    final docPath = d.activeDocPath;
    if (docPath == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.description_outlined,
              size: 30,
              color: c.faint.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 10),
            Text(
              '从左侧选择任意章节、大纲、人物、草稿纸或资料索引即可阅读与原地手改',
              style: UiText.sans(13, color: c.muted),
            ),
          ],
        ),
      );
    }

    final archAccent = WritingArchivistPalette.accent(c);
    final archText = WritingArchivistPalette.text(c);
    final isBodyFile =
        docPath.startsWith('正文/') || docPath.contains('/正文/');

    final baseStyle = UiText.sans(
      14.5,
      color: c.ink,
      height: 1.85,
    );
    final effectiveFont =
        widget.fontFamily != null && widget.fontFamily!.trim().isNotEmpty
        ? widget.fontFamily!.trim()
        : null;
    final lineStyle = effectiveFont != null
        ? baseStyle.copyWith(fontFamily: effectiveFont)
        : baseStyle;

    final totalChars = _lines.fold<int>(
      0,
      (sum, l) => sum + l.replaceAll(RegExp(r'\s+'), '').length,
    );

    if (widget.editing) {
      _ensureEditorsInitialized();
    }

    final gutterWidth = _lines.length >= 1000
        ? 40.0
        : (_lines.length >= 100 ? 32.0 : 26.0);

    final itemCount = widget.editing
        ? _lines.length + 1
        : _previewBlocks.length + 1;

    return Column(
      children: [
        // 资料员跳行回溯条（仅在跳行定位时出现）
        if (d.highlightStartLine != null)
          Container(
            key: const Key('writing-jump-banner'),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
            decoration: BoxDecoration(
              color: WritingArchivistPalette.bannerBg(c),
              border: Border(
                bottom: BorderSide(color: WritingArchivistPalette.border(c)),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.my_location_rounded, size: 13.5, color: archAccent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '已定位至 $docPath 第 ${d.highlightStartLine}${d.highlightEndLine != null && d.highlightEndLine != d.highlightStartLine ? '–${d.highlightEndLine}' : ''} 行'
                    '${d.jumpBannerReason != null && d.jumpBannerReason!.isNotEmpty ? ' · ${d.jumpBannerReason}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(12, color: archText),
                  ),
                ),
                const SizedBox(width: 10),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: widget.onReturnToWriter,
                  child: Text(
                    '返回主笔写作',
                    style: UiText.sans(
                      11.5,
                      color: archAccent,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '关闭定位高亮',
                  onPressed: widget.actions.onClearJumpHighlight,
                  icon: Icon(Icons.close_rounded, size: 15, color: c.faint),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 24,
                    minHeight: 24,
                  ),
                ),
              ],
            ),
          ),

        // 稿纸主体：全面虚拟化 ListView.builder（#1 强制满宽左对齐 + 阅读态划选浮条）
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: () {
                  final listView = Scrollbar(
                    controller: _scrollController,
                    child: ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(32, 24, 32, 96),
                      itemCount: itemCount,
                      itemBuilder: (context, itemIndex) {
                        if (itemIndex == 0) {
                          return Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 740),
                              child: SizedBox(
                                width: double.infinity,
                                child: _buildDocumentHeader(
                                  context: context,
                                  docPath: docPath,
                                  totalChars: totalChars,
                                  isBodyFile: isBodyFile,
                                ),
                              ),
                            ),
                          );
                        }

                        if (widget.editing) {
                          final lineIndex = itemIndex - 1;
                          return Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 740),
                              child: SizedBox(
                                width: double.infinity,
                                child: _buildEditLineRow(
                                  context: context,
                                  index: lineIndex,
                                  lineNo: lineIndex + 1,
                                  gutterWidth: gutterWidth,
                                  lineStyle: lineStyle,
                                ),
                              ),
                            ),
                          );
                        }

                        final block = _previewBlocks[itemIndex - 1];
                        return Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 740),
                            child: SizedBox(
                              width: double.infinity,
                              child: _buildPreviewBlock(
                                context: context,
                                block: block,
                                fontFamily: effectiveFont,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  );
                  if (widget.editing) return listView;
                  return SelectionArea(
                    onSelectionChanged: (content) {
                      final next = content?.plainText.trim() ?? '';
                      if (next != _selectedPlainText && mounted) {
                        setState(() => _selectedPlainText = next);
                      }
                    },
                    child: listView,
                  );
                }(),
              ),
              // 阅读态划选段落浮条（引用给主笔 / 资料员核查 / 复制）
              if (!widget.editing && _selectedPlainText.isNotEmpty)
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: 20,
                  child: Center(
                    child: Container(
                      key: const Key('writing-selection-floating-bar'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: c.panel,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: c.strong),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: c.dark ? 0.48 : 0.14,
                            ),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 4,
                        children: [
                          if (widget.onQuoteSelection != null)
                            _SelectionBarBtn(
                              key: const Key('writing-selection-quote-btn'),
                              icon: WritingWriterIcon(size: 13, color: c.ink),
                              label: '引用给主笔',
                              color: c.ink,
                              onTap: () {
                                final ref = _buildQuoteRefFromSelection(
                                  _selectedPlainText,
                                );
                                setState(() => _selectedPlainText = '');
                                widget.onQuoteSelection!(ref);
                              },
                            ),
                          if (d.archivistEnabled &&
                              widget.actions.onAskArchivistAboutSelection !=
                                  null)
                            _SelectionBarBtn(
                              key: const Key('writing-selection-archivist-btn'),
                              icon: WritingArchivistIcon(
                                size: 13,
                                color: archAccent,
                              ),
                              label: '资料员核查',
                              color: archText,
                              onTap: () {
                                final ref = _buildQuoteRefFromSelection(
                                  _selectedPlainText,
                                );
                                setState(() => _selectedPlainText = '');
                                widget.actions.onOpenArchivistDock();
                                widget.actions.onAskArchivistAboutSelection!(
                                  ref,
                                );
                              },
                            ),
                          _SelectionBarBtn(
                            icon: Icon(
                              Icons.copy_rounded,
                              size: 13,
                              color: c.muted,
                            ),
                            label: '复制',
                            color: c.muted,
                            onTap: () {
                              unawaited(
                                Clipboard.setData(
                                  ClipboardData(text: _selectedPlainText),
                                ),
                              );
                              setState(() => _selectedPlainText = '');
                            },
                          ),
                          InkWell(
                            onTap: () =>
                                setState(() => _selectedPlainText = ''),
                            borderRadius: BorderRadius.circular(5),
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Icon(
                                Icons.close_rounded,
                                size: 13.5,
                                color: c.faint,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDocumentHeader({
    required BuildContext context,
    required String docPath,
    required int totalChars,
    required bool isBodyFile,
  }) {
    final c = context.ui;
    final d = widget.data;
    final archAccent = WritingArchivistPalette.accent(c);
    final archText = WritingArchivistPalette.text(c);

    return Container(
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
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
                    WritingArchivistIcon(size: 12, color: archAccent),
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
                : '$totalChars 字 · UTF-8 LF · 双击段落原地手改',
            style: UiText.mono(
              11,
              color: widget.editing ? archAccent : c.faint,
            ),
          ),
        ],
      ),
    );
  }

  /// #5 / #8 成品阅读态块：完全无行号、完整 Markdown 渲染、`资料/` 行内橙色 `↗` 零延迟点击跳转。
  Widget _buildPreviewBlock({
    required BuildContext context,
    required _DocMdBlock block,
    required String? fontFamily,
  }) {
    final c = context.ui;
    final d = widget.data;
    final archAccent = WritingArchivistPalette.accent(c);
    final archText = WritingArchivistPalette.text(c);
    final jumpOrange = c.dark
        ? const Color(0xFFE58A3C)
        : const Color(0xFFC96818);

    final isHighlighted =
        d.highlightStartLine != null &&
        block.overlaps(
          d.highlightStartLine!,
          d.highlightEndLine ?? d.highlightStartLine!,
        );

    final mdBody = TextStudioMarkdown(
      data: block.markdown,
      fontSize: 15,
      lineHeight: 1.9,
      fontFamily: fontFamily,
      textColor: c.ink,
      linkColor: block.linkMap.isNotEmpty ? jumpOrange : archAccent,
      linkUnderline: block.linkMap.isEmpty,
      onTapLink: (text, href, title) {
        if (href == null) return;
        final loc = block.linkMap[href];
        if (loc != null) {
          widget.actions.onJumpToLocation(loc);
        }
      },
    );

    Widget content = mdBody;
    // 含行内跳行链接的索引行不叠外层 onDoubleTap，确保点击橙色 ↗ 0ms 即时响应；
    // 普通正文/大纲/笔记段落双击即进入对应行源码手改。
    if (block.linkMap.isEmpty) {
      content = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onDoubleTap: () => _enterEditAtLine(block.startLine - 1),
        child: mdBody,
      );
    }

    if (isHighlighted) {
      content = Container(
        key: ValueKey('writing-preview-hl-${block.startLine}'),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: BoxDecoration(
          color: WritingArchivistPalette.soft(c),
          borderRadius: BorderRadius.circular(6),
          border: Border(
            left: BorderSide(color: archAccent, width: 2.5),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            content,
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                block.startLine == block.endLine
                    ? 'L${block.startLine}'
                    : 'L${block.startLine}–${block.endLine}',
                style: UiText.mono(10, color: archText.withValues(alpha: 0.8)),
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      key: ValueKey('writing-preview-block-${block.startLine}'),
      padding: EdgeInsets.only(top: block.topGap),
      child: content,
    );
  }

  /// #2 / #3 / #4 / #8 手改源码态单行：无 IntrinsicHeight、无灰底/悬停灰块、
  /// 右侧对齐顶线零凸尾、保留紧贴紧致行号列的左侧暖棕弧形括号。
  Widget _buildEditLineRow({
    required BuildContext context,
    required int index,
    required int lineNo,
    required double gutterWidth,
    required TextStyle lineStyle,
  }) {
    final c = context.ui;
    final d = widget.data;
    final archAccent = WritingArchivistPalette.accent(c);
    final isHighlighted =
        d.highlightStartLine != null &&
        lineNo >= d.highlightStartLine! &&
        lineNo <= (d.highlightEndLine ?? d.highlightStartLine!);
    final isActiveEdit = index == _activeLineIndex;
    final ctrl = _lineControllers![index];
    final text = ctrl.text;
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
      leftMarker = archAccent.withValues(alpha: 0.82);
    }

    return Container(
      key: ValueKey('writing-doc-line-$lineNo'),
      decoration: BoxDecoration(
        color: rowBg,
        borderRadius: BorderRadius.circular(4),
        border: leftMarker != null
            ? Border(left: BorderSide(color: leftMarker, width: 2))
            : null,
      ),
      padding: EdgeInsets.only(left: leftMarker != null ? 2 : 4, right: 0),
      child: Stack(
        children: [
          // 竖向行号分隔线（用 Positioned 取代 IntrinsicHeight，滚动零双倍布局）
          Positioned(
            left: gutterWidth,
            top: 0,
            bottom: 0,
            width: 1,
            child: IgnorePointer(
              child: ColoredBox(
                color: isActiveEdit
                    ? archAccent.withValues(alpha: 0.48)
                    : c.border,
              ),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 动态收紧的行号列，让左侧暖棕括号紧贴数字
              Container(
                width: gutterWidth,
                padding: const EdgeInsets.only(right: 8, top: 4),
                alignment: Alignment.topRight,
                child: Text(
                  '$lineNo',
                  style: UiText.mono(
                    11,
                    color: isActiveEdit ? archAccent : c.muted,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Focus(
                  onKeyEvent: (_, event) => _handleLineKey(index, event),
                  child: TextField(
                    controller: ctrl,
                    focusNode: _lineFocusNodes![index],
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
                        ctrl.text = parts.first;
                        setState(() {
                          _lines[index] = parts.first;
                          for (var k = 1; k < parts.length; k++) {
                            _addEditorAt(index + k, parts[k]);
                            _lines.insert(index + k, parts[k]);
                          }
                        });
                        _scheduleAutoSave();
                        _focusLine(
                          index + parts.length - 1,
                          offset: parts.last.length,
                        );
                        return;
                      }
                      _lines[index] = value;
                      _scheduleAutoSave();
                    },
                    decoration: uiBareDecoration().copyWith(
                      fillColor: Colors.transparent,
                      hoverColor: Colors.transparent,
                      contentPadding: const EdgeInsets.symmetric(vertical: 2),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 修订 Diff 审批舞台（当主笔修改已有旧章且处于「常规写入」模式时呈现）。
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
            Icon(
              Icons.check_circle_outline_rounded,
              size: 30,
              color: c.faint.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 10),
            Text(
              '当前没有待审阅的旧章修订 Diff',
              style: UiText.sans(13.5, weight: FontWeight.w500, color: c.muted),
            ),
            const SizedBox(height: 4),
            Text(
              '当主笔在「常规写入」模式下大幅修改已有章节时，会在这里展示逐行红绿对照供你一键确认。',
              style: UiText.sans(12, color: c.faint),
            ),
          ],
        ),
      );
    }

    final d = diff!;
    return Column(
      children: [
        Container(
          key: const Key('writing-diff-banner'),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          decoration: BoxDecoration(
            color: c.panel,
            border: Border(bottom: BorderSide(color: c.border)),
          ),
          child: Row(
            children: [
              Icon(Icons.difference_outlined, size: 16, color: c.amber),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${d.relativePath} · ${d.reason}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        13,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '+${d.addedCount} 行  -${d.removedCount} 行'
                      '${archivistEnabled ? ' · 确认写入后将自动通知资料员复核行号' : ''}',
                      style: UiText.mono(11, color: c.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton(
                onPressed: onReject,
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: c.border),
                  foregroundColor: c.muted,
                ),
                child: const Text('驳回修订'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('writing-diff-approve-btn'),
                onPressed: onApprove,
                style: FilledButton.styleFrom(
                  backgroundColor: c.ink,
                  foregroundColor: c.bg,
                ),
                child: Text(
                  archivistEnabled ? '确认写入并重核行号' : '确认写入磁盘',
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(28, 18, 28, 48),
            itemCount: d.diffLines.length,
            itemBuilder: (ctx, i) {
              final h = d.diffLines[i];
              final isAdd = h.kind == WritingDiffLineKind.added;
              final isDel = h.kind == WritingDiffLineKind.removed;
              final bg = isAdd
                  ? c.ok.withValues(alpha: 0.12)
                  : (isDel
                        ? c.error.withValues(alpha: 0.12)
                        : Colors.transparent);
              final prefix = isAdd ? '+' : (isDel ? '-' : ' ');
              final prefixColor = isAdd
                  ? c.ok
                  : (isDel ? c.error : c.faint);
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 780),
                  child: SizedBox(
                    width: double.infinity,
                    child: Container(
                      color: bg,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 2,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 38,
                            child: Text(
                              h.lineNumber > 0 ? '${h.lineNumber}' : '',
                              textAlign: TextAlign.right,
                              style: UiText.mono(10.5, color: c.faint),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            prefix,
                            style: UiText.mono(
                              12.5,
                              color: prefixColor,
                              weight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: SelectableText(
                              h.text.isEmpty ? ' ' : h.text,
                              style: UiText.sans(
                                13.5,
                                color: isDel
                                    ? c.muted.withValues(alpha: 0.85)
                                    : c.ink,
                                height: 1.65,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SelectionBarBtn extends StatelessWidget {
  const _SelectionBarBtn({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final Widget icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            icon,
            Text(
              label,
              style: UiText.sans(11.5, weight: FontWeight.w500, color: color),
            ),
          ],
        ),
      ),
    );
  }
}
