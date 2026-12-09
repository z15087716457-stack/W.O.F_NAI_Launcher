import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;

import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_text.dart';

/// 解决 CommonMark 在中文标点/括号紧贴 `**` 时（如 `**面板（6 张卡） **`、`「**供体栏**」`）
/// 无法识别右边界导致裸露星号的问题。
class _CjkStrongSyntax extends md.InlineSyntax {
  _CjkStrongSyntax() : super(r'\*\*((?:(?!\*\*).)+?)\*\*');

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final raw = match[1] ?? '';
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    final children = parser.document.parseInline(trimmed);
    parser.addNode(md.Element('strong', children));
    return true;
  }
}

/// 文本工作区通用 Markdown 渲染组件（用于幕后对话、面板文本卡、展开的工匠/工具详情卡）：
/// - 复用项目内置 `flutter_markdown_plus` + Geist 主题配色；
/// - 内置 CJK `**加粗**` 容错语法；
/// - 支持可选中复制与流式尾光标附加。
class TextStudioMarkdown extends StatelessWidget {
  const TextStudioMarkdown({
    super.key,
    required this.data,
    this.fontSize = 13.5,
    this.lineHeight = 1.65,
    this.textColor,
    this.selectable = true,
    this.shrinkWrapWidth = false,
    this.trailingCaret,
  });

  final String data;
  final double fontSize;
  final double lineHeight;
  final Color? textColor;
  final bool selectable;
  /// 为 true 时让内容按最长行实际像素宽度精准收缩（用于靠右对齐的玩家消息），
  /// 避开 `SelectableText` 撑满可用宽度，同时经外层 `SelectionArea` 保留选中复制能力。
  final bool shrinkWrapWidth;
  final Widget? trailingCaret;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final fg = textColor ?? c.ink;
    final bodyStyle = UiText.sans(fontSize, color: fg, height: lineHeight);
    final monoStyle = UiText.mono(
      (fontSize - 1.5).clamp(10.5, 14.0),
      color: fg,
      height: 1.5,
    );

    final trimmed = data.replaceFirst(RegExp(r'^[\r\n]+'), '');
    if (trimmed.isEmpty) {
      if (trailingCaret == null) return const SizedBox.shrink();
      // 包入 Text.rich + WidgetSpan：锁定 2px 细光标不被外层 Expanded 拉满整行，并保持与正文一致的行框高度让左侧竖线精确对齐底端
      return Text.rich(
        TextSpan(
          style: bodyStyle,
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: trailingCaret!,
            ),
          ],
        ),
        strutStyle: StrutStyle.fromTextStyle(bodyStyle, forceStrutHeight: true),
      );
    }

    final useOuterSelectionArea =
        shrinkWrapWidth && selectable && trailingCaret == null;
    final mdWidget = MarkdownBody(
      data: trimmed,
      selectable: useOuterSelectionArea ? false : selectable,
      fitContent: true,
      softLineBreak: true,
      extensionSet: md.ExtensionSet.gitHubFlavored,
      inlineSyntaxes: [_CjkStrongSyntax()],
      styleSheet: MarkdownStyleSheet(
        p: bodyStyle,
        pPadding: EdgeInsets.zero,
        blockSpacing: 8,
        h1: UiText.sans(
          fontSize + 4,
          weight: FontWeight.w700,
          color: c.ink,
          height: 1.35,
        ),
        h2: UiText.sans(
          fontSize + 2.5,
          weight: FontWeight.w700,
          color: c.ink,
          height: 1.4,
        ),
        h3: UiText.sans(
          fontSize + 1,
          weight: FontWeight.w600,
          color: c.ink,
          height: 1.45,
        ),
        h4: UiText.sans(
          fontSize,
          weight: FontWeight.w600,
          color: c.ink,
          height: 1.45,
        ),
        h1Padding: const EdgeInsets.only(top: 6, bottom: 6),
        h2Padding: const EdgeInsets.only(top: 6, bottom: 5),
        h3Padding: const EdgeInsets.only(top: 5, bottom: 4),
        strong: bodyStyle.copyWith(fontWeight: FontWeight.w700, color: c.ink),
        em: bodyStyle.copyWith(fontStyle: FontStyle.italic),
        del: bodyStyle.copyWith(
          decoration: TextDecoration.lineThrough,
          color: c.muted,
        ),
        listBullet: UiText.sans(fontSize, color: c.muted, height: lineHeight),
        listIndent: 18,
        listBulletPadding: const EdgeInsets.only(right: 6),
        blockquote: bodyStyle.copyWith(color: c.muted),
        blockquotePadding: const EdgeInsets.fromLTRB(12, 6, 10, 6),
        blockquoteDecoration: BoxDecoration(
          color: c.control.withValues(alpha: .55),
          borderRadius: const BorderRadius.horizontal(right: Radius.circular(6)),
          border: Border(left: BorderSide(color: c.strong, width: 2.5)),
        ),
        code: monoStyle.copyWith(
          backgroundColor: c.control,
          color: c.ink,
        ),
        codeblockPadding: const EdgeInsets.all(10),
        codeblockDecoration: BoxDecoration(
          color: c.bg,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: c.border),
        ),
        horizontalRuleDecoration: BoxDecoration(
          border: Border(top: BorderSide(color: c.border)),
        ),
        tableHead: bodyStyle.copyWith(fontWeight: FontWeight.w600),
        tableBody: bodyStyle,
        tableBorder: TableBorder.all(color: c.border, width: 0.8),
        tableCellsPadding: const EdgeInsets.symmetric(
          horizontal: 8,
          vertical: 5,
        ),
      ),
    );

    if (trailingCaret == null) {
      return useOuterSelectionArea ? SelectionArea(child: mdWidget) : mdWidget;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        mdWidget,
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: trailingCaret!,
        ),
      ],
    );
  }
}

/// 故事正文专属 Markdown + 世界书关键词高亮 + 流式尾光标混合渲染器：
/// - 完整保留 `Aa` 阅读字体（衬线/无衬线）、字号与舒适行高；
/// - 支持加粗、斜体、删除线、行内代码、标题、无序/有序列表、引文块与场景分隔线；
/// - 每一个文本叶子均实时保留世界书关键词绿线下划线与点击跳转交互；
/// - 流式输出时在末尾最后一段紧贴字尾挂入闪烁/常亮细光标。
class TextStudioProseMarkdown extends StatelessWidget {
  const TextStudioProseMarkdown({
    super.key,
    required this.rawText,
    required this.baseStyle,
    required this.activeLorebooks,
    required this.onTapLoreKeyword,
    this.trailingCaret,
  });

  final String rawText;
  final TextStyle baseStyle;
  final List<TextLorebookEntry> activeLorebooks;
  final ValueChanged<TextLorebookEntry> onTapLoreKeyword;
  final Widget? trailingCaret;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final text = rawText.replaceFirst(RegExp(r'^[\r\n]+'), '');
    if (text.isEmpty) {
      if (trailingCaret == null) return const SizedBox.shrink();
      return Text.rich(
        TextSpan(
          style: baseStyle,
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: trailingCaret!,
            ),
          ],
        ),
        strutStyle: StrutStyle.fromTextStyle(baseStyle, forceStrutHeight: true),
      );
    }

    final keywordMap = <String, TextLorebookEntry>{};
    for (final entry in activeLorebooks) {
      if (!entry.shouldHighlightInProse || entry.useRegex) continue;
      for (final k in entry.keys) {
        final trimmed = k.trim();
        if (trimmed.isNotEmpty) keywordMap[trimmed] = entry;
      }
    }
    RegExp? keywordPattern;
    if (keywordMap.isNotEmpty) {
      final sortedKeys = keywordMap.keys.toList()
        ..sort((a, b) => b.length.compareTo(a.length));
      keywordPattern = RegExp(
        sortedKeys.map(RegExp.escape).join('|'),
        caseSensitive: false,
      );
    }

    final doc = md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      inlineSyntaxes: [_CjkStrongSyntax()],
      encodeHtml: false,
    );
    final nodes = doc.parseLines(text.split(RegExp(r'\r?\n')));
    if (nodes.isEmpty) {
      return _buildRichParagraph(
        c,
        _buildTextSpans(c, text, baseStyle, keywordMap, keywordPattern),
        attachCaret: trailingCaret != null,
      );
    }

    final widgets = <Widget>[];
    for (var i = 0; i < nodes.length; i++) {
      final isLast = i == nodes.length - 1;
      widgets.add(
        _buildBlockNode(
          c,
          nodes[i],
          baseStyle,
          keywordMap,
          keywordPattern,
          attachCaret: isLast && trailingCaret != null,
        ),
      );
    }

    final content = widgets.length == 1
        ? widgets.first
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: widgets,
          );
    return trailingCaret == null ? SelectionArea(child: content) : content;
  }

  Widget _buildBlockNode(
    UiColors c,
    md.Node node,
    TextStyle style,
    Map<String, TextLorebookEntry> keywordMap,
    RegExp? keywordPattern, {
    required bool attachCaret,
  }) {
    if (node is md.Text) {
      return _buildRichParagraph(
        c,
        _buildTextSpans(c, node.text, style, keywordMap, keywordPattern),
        attachCaret: attachCaret,
      );
    }
    if (node is! md.Element) return const SizedBox.shrink();

    switch (node.tag) {
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        final delta = switch (node.tag) {
          'h1' => 4.5,
          'h2' => 3.0,
          'h3' => 1.5,
          _ => 0.5,
        };
        final headingStyle = style.copyWith(
          fontWeight: FontWeight.w700,
          fontSize: (style.fontSize ?? 15.5) + delta,
          height: 1.45,
        );
        return Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2),
          child: _buildRichParagraph(
            c,
            _buildInlineNodes(
              c,
              node.children ?? const [],
              headingStyle,
              keywordMap,
              keywordPattern,
            ),
            attachCaret: attachCaret,
          ),
        );

      case 'hr':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Container(height: 1, color: c.border),
        );

      case 'blockquote':
        final children = node.children ?? const [];
        return Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 10, 6),
          decoration: BoxDecoration(
            color: c.control.withValues(alpha: .48),
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(6),
            ),
            border: Border(left: BorderSide(color: c.strong, width: 2.5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              for (var i = 0; i < children.length; i++)
                _buildBlockNode(
                  c,
                  children[i],
                  style.copyWith(color: c.muted),
                  keywordMap,
                  keywordPattern,
                  attachCaret: attachCaret && i == children.length - 1,
                ),
            ],
          ),
        );

      case 'pre':
        final codeText = node.textContent.trimRight();
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: c.border),
          ),
          child: _buildRichParagraph(
            c,
            [
              TextSpan(
                text: codeText,
                style: UiText.mono(
                  ((style.fontSize ?? 15.5) - 2.5).clamp(11.0, 14.0),
                  color: c.ink,
                  height: 1.5,
                ),
              ),
            ],
            attachCaret: attachCaret,
          ),
        );

      case 'ul':
      case 'ol':
        final items = (node.children ?? const []).whereType<md.Element>().toList();
        final ordered = node.tag == 'ol';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            for (var i = 0; i < items.length; i++)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      ordered ? '${i + 1}.' : '•',
                      style: style.copyWith(color: c.muted),
                    ),
                  ),
                  Expanded(
                    child: _buildRichParagraph(
                      c,
                      _buildInlineNodes(
                        c,
                        items[i].children ?? const [],
                        style,
                        keywordMap,
                        keywordPattern,
                      ),
                      attachCaret: attachCaret && i == items.length - 1,
                    ),
                  ),
                ],
              ),
          ],
        );

      case 'p':
      default:
        return _buildRichParagraph(
          c,
          _buildInlineNodes(
            c,
            node.children ?? const [],
            style,
            keywordMap,
            keywordPattern,
          ),
          attachCaret: attachCaret,
        );
    }
  }

  List<InlineSpan> _buildInlineNodes(
    UiColors c,
    List<md.Node> nodes,
    TextStyle style,
    Map<String, TextLorebookEntry> keywordMap,
    RegExp? keywordPattern,
  ) {
    final spans = <InlineSpan>[];
    for (final node in nodes) {
      if (node is md.Text) {
        spans.addAll(
          _buildTextSpans(c, node.text, style, keywordMap, keywordPattern),
        );
      } else if (node is md.Element) {
        switch (node.tag) {
          case 'strong':
            spans.addAll(
              _buildInlineNodes(
                c,
                node.children ?? const [],
                style.copyWith(fontWeight: FontWeight.w700),
                keywordMap,
                keywordPattern,
              ),
            );
          case 'em':
            spans.addAll(
              _buildInlineNodes(
                c,
                node.children ?? const [],
                style.copyWith(fontStyle: FontStyle.italic),
                keywordMap,
                keywordPattern,
              ),
            );
          case 'del':
            spans.addAll(
              _buildInlineNodes(
                c,
                node.children ?? const [],
                style.copyWith(
                  decoration: TextDecoration.lineThrough,
                  color: c.muted,
                ),
                keywordMap,
                keywordPattern,
              ),
            );
          case 'code':
            spans.add(
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: c.control,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: c.border),
                  ),
                  child: Text(
                    node.textContent,
                    style: UiText.mono(
                      ((style.fontSize ?? 15.5) - 2).clamp(11.0, 14.5),
                      color: c.ink,
                      height: 1.3,
                    ),
                  ),
                ),
              ),
            );
          case 'br':
            spans.add(const TextSpan(text: '\n'));
          case 'p':
            spans.addAll(
              _buildInlineNodes(
                c,
                node.children ?? const [],
                style,
                keywordMap,
                keywordPattern,
              ),
            );
          default:
            spans.addAll(
              _buildInlineNodes(
                c,
                node.children ?? const [],
                style,
                keywordMap,
                keywordPattern,
              ),
            );
        }
      }
    }
    return spans;
  }

  List<InlineSpan> _buildTextSpans(
    UiColors c,
    String text,
    TextStyle style,
    Map<String, TextLorebookEntry> keywordMap,
    RegExp? keywordPattern,
  ) {
    if (text.isEmpty) return const [];
    if (keywordPattern == null) {
      return [TextSpan(text: text, style: style)];
    }
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in keywordPattern.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(
          TextSpan(text: text.substring(cursor, match.start), style: style),
        );
      }
      final matched = match.group(0)!;
      final matchedEntry = keywordMap.entries
          .firstWhere(
            (e) => e.key.toLowerCase() == matched.toLowerCase(),
            orElse: () => keywordMap.entries.first,
          )
          .value;
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => onTapLoreKeyword(matchedEntry),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: c.ok.withValues(alpha: c.dark ? .07 : .06),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(2),
                  ),
                  border: Border(
                    bottom: BorderSide(
                      color: c.ok.withValues(alpha: .42),
                      width: 1.2,
                    ),
                  ),
                ),
                child: Text(
                  matched,
                  style: style.copyWith(height: 1.28),
                ),
              ),
            ),
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: style));
    }
    return spans;
  }

  Widget _buildRichParagraph(
    UiColors c,
    List<InlineSpan> spans, {
    required bool attachCaret,
  }) {
    final all = <InlineSpan>[
      ...spans,
      if (attachCaret && trailingCaret != null)
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: trailingCaret!,
        ),
    ];
    return Text.rich(TextSpan(style: baseStyle, children: all));
  }
}
