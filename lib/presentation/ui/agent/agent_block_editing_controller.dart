import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../core/nai_agent/agent_block_text.dart';
import '../../../core/utils/localization_extension.dart';
import '../../widgets/prompt/blocks/prompt_block_colors.dart';
import '../kit/ui_block_pill.dart';

class AgentBlockEditingController extends TextEditingController {
  AgentBlockEditingController([String prompt = '']) {
    loadPrompt(prompt);
  }

  final _blocks = <String, AgentBlockReference>{};

  void loadPrompt(String prompt) {
    final draft = AgentBlockText.fromPrompt(prompt);
    _blocks
      ..clear()
      ..addAll(draft.blocks);
    value = TextEditingValue(
      text: draft.text,
      selection: TextSelection.collapsed(offset: draft.text.length),
    );
  }

  String toPrompt({bool trim = false}) =>
      AgentBlockText(trim ? text.trim() : text, _blocks).toPrompt();

  Future<void> copySelection(
    EditableTextState editor, {
    required bool cut,
    required SelectionChangedCause cause,
  }) async {
    final selected = selection;
    if (!selected.isValid || selected.isCollapsed) return;
    final plain = selected.textInside(text);
    final visible = AgentBlockText(
      plain,
      _blocks,
    ).toPrompt(includeBlocks: false);
    if (visible == plain) {
      if (cut) {
        editor.cutSelection(cause);
      } else {
        editor.copySelection(cause);
      }
      return;
    }
    final clipboard = Clipboard.setData(ClipboardData(text: visible));
    if (cut) {
      editor.userUpdateTextEditingValue(
        TextEditingValue(
          text: text.replaceRange(selected.start, selected.end, ''),
          selection: TextSelection.collapsed(offset: selected.start),
        ),
        cause,
      );
    }
    if (cause == SelectionChangedCause.toolbar) editor.hideToolbar();
    await clipboard;
  }

  ContextMenuButtonItem selectionMenuItem(
    ContextMenuButtonItem item,
    EditableTextState editor,
  ) => switch (item.type) {
    ContextMenuButtonType.copy || ContextMenuButtonType.cut => item.copyWith(
      onPressed: () => unawaited(
        copySelection(
          editor,
          cut: item.type == ContextMenuButtonType.cut,
          cause: SelectionChangedCause.toolbar,
        ),
      ),
    ),
    _ => item,
  };

  void insertBlocks(TextRange range, List<AgentBlockReference> blocks) {
    final markers = StringBuffer();
    for (final block in blocks) {
      final marker = AgentBlockText.nextMarker(text, _blocks);
      _blocks[marker] = block;
      markers.write(marker);
    }
    value = TextEditingValue(
      text: text.replaceRange(range.start, range.end, markers.toString()),
      selection: TextSelection.collapsed(offset: range.start + markers.length),
    );
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (_blocks.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final children = <InlineSpan>[];
    final composing = withComposing && value.isComposingRangeValid
        ? value.composing
        : TextRange.empty;
    void addText(int start, int end) {
      if (start == end) return;
      if (!composing.isValid ||
          composing.end <= start ||
          composing.start >= end) {
        children.add(TextSpan(text: text.substring(start, end)));
        return;
      }
      final from = composing.start.clamp(start, end);
      final to = composing.end.clamp(start, end);
      children.addAll([
        if (start < from) TextSpan(text: text.substring(start, from)),
        TextSpan(
          text: text.substring(from, to),
          style: const TextStyle(decoration: TextDecoration.underline),
        ),
        if (to < end) TextSpan(text: text.substring(to, end)),
      ]);
    }

    var start = 0;
    for (var i = 0; i < text.length; i++) {
      final reference = _blocks[text[i]];
      if (reference == null) continue;
      addText(start, i);
      final block = reference.block;
      children.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: UiBlockPill(
              label: block.title.trim().isEmpty
                  ? context.l10n.promptBlockLibrary_unnamedBlock
                  : block.title,
              color: promptBlockColorFromString(block.color),
              icon: block.iconName,
              paired: block.negativeContent.isNotEmpty,
              look:
                  BlockAppearance.values.asNameMap()[block.appearance] ??
                  BlockAppearance.classic,
              translationMark: context.l10n.blocks_translationMark,
            ),
          ),
        ),
      );
      start = i + 1;
    }
    addText(start, text.length);
    return TextSpan(style: style, children: children);
  }
}
