import 'package:nai_launcher/core/utils/primary_activator.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/nai_agent/agent_block_text.dart';
import '../../../core/utils/localization_extension.dart';
import '../../widgets/common/continuous_text_selection.dart';
import '../../widgets/prompt/blocks/prompt_block_drag_data.dart';
import '../blocks/blocks_page.dart' show BlocksCardDrag;
import '../kit/ui_colors.dart';
import '../kit/ui_composer_glass.dart';
import '../kit/ui_controls.dart' show UiPressable, UiSpinner;
import '../kit/ui_lib_controls.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_text.dart';
import '../kit/ui_tip.dart';
import 'agent_block_editing_controller.dart';
import 'agent_contract.dart';
import 'agent_glyphs.dart';
import 'agent_parts.dart';
import 'agent_popovers.dart';
import 'agent_scope.dart';
import 'agent_thread_navigation.dart';

/// 输入区：快捷任务 / 排队行 / 输入框（附件、`@` 引用、`/` 技能）/ 控制条。
class AgentComposer extends StatefulWidget {
  const AgentComposer({super.key, required this.chatId, this.dropping = false});

  /// 换聊天时整体重建输入框文字。
  final String chatId;
  final bool dropping;

  @override
  State<AgentComposer> createState() => AgentComposerState();
}

class _PasteIntent extends Intent {
  const _PasteIntent();
}

class AgentComposerState extends State<AgentComposer> {
  static final _atMentionPattern = RegExp(r'(?:^|\s)@([^\s@]*)$');
  static final _slashCommandPattern = RegExp(r'(?:^|\n)/([^\s/]*)$');

  final _text = AgentBlockEditingController();
  final _isEmpty = ValueNotifier<bool>(true);
  final _isBlank = ValueNotifier<bool>(true);
  final _focus = FocusNode(debugLabel: 'agent-composer');
  final _panelKey = GlobalKey();
  final _inputAreaKey = GlobalKey();

  /// 积木分类下面板顶部的搜索框；与 `@查询` 同时生效。
  final _blockSearch = TextEditingController();
  final _blockSearchFocus = FocusNode(debugLabel: 'agent-block-search');

  /// 最近一次交给 [AgentActions.onComposerChanged] 的文字；外部改写（编辑消息、放回输入框）才同步回来。
  String? _sent;

  // `@` / `/` 候选
  ({int start, String query, bool slash})? _trigger;
  var _index = 0;
  AgentMentionKind? _category;

  UiPopoverAnchor? _attach, _model, _permission;
  final _modelKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _text.addListener(_detect);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final external = AgentScope.composerOf(context).data.composer.text;
    if (external != _sent) {
      _sent = external;
      _text.loadPrompt(external);
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _isEmpty.dispose();
    _isBlank.dispose();
    _focus.dispose();
    _blockSearch.dispose();
    _blockSearchFocus.dispose();
    super.dispose();
  }

  // ───────── 文字 ─────────

  void _changed() {
    final value = _text.toPrompt();
    _sent = value;
    AgentScope.composerOf(context).actions.onComposerChanged(value);
  }

  void _detect() {
    final v = _text.value;
    final empty = v.text.isEmpty;
    if (_isEmpty.value != empty) _isEmpty.value = empty;
    final blank = empty || v.text.trim().isEmpty;
    if (_isBlank.value != blank) _isBlank.value = blank;
    if (!v.selection.isValid || !v.selection.isCollapsed) {
      _closeMention();
      return;
    }
    final before = v.text.substring(0, v.selection.baseOffset);
    final at = _atMentionPattern.firstMatch(before);
    final slash = _slashCommandPattern.firstMatch(before);
    final m = at ?? slash;
    if (m == null) {
      _closeMention();
      return;
    }
    final start = before.length - m.group(1)!.length - 1;
    final next = (start: start, query: m.group(1)!, slash: at == null);
    if (_trigger != next) {
      setState(() {
        if (_trigger?.query != next.query || _trigger?.slash != next.slash) {
          _index = 0;
        }
        _trigger = next;
      });
    }
  }

  void _toggleMention() {
    if (_toggleBareMention()) return;
    final v = _text.value;
    final before = v.selection.isValid
        ? v.text.substring(0, v.selection.start)
        : v.text;
    insert(
      before.isEmpty || before.endsWith(' ') || before.endsWith('\n')
          ? '@'
          : ' @',
    );
  }

  /// 再选一次引用时，撤掉光标前的空 @ 和补上的空格。
  bool _toggleBareMention() {
    final t = _trigger;
    final v = _text.value;
    if (t == null || t.slash || t.query.isNotEmpty) return false;
    if (!v.selection.isValid || !v.selection.isCollapsed) return false;
    final caret = v.selection.baseOffset;
    if (caret != t.start + 1 || v.text[t.start] != '@') return false;
    var start = t.start;
    if (start > 0 &&
        v.text[start - 1] == ' ' &&
        (start == 1 || v.text[start - 2] != ' ')) {
      start--;
    }
    final next = v.text.replaceRange(start, caret, '');
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start),
    );
    _focus.requestFocus();
    _changed();
    return true;
  }

  void _closeMention() {
    if (_blockSearch.text.isNotEmpty) _blockSearch.clear();
    if (_blockSearchFocus.hasFocus) _focus.requestFocus();
    if (_trigger != null) setState(() => _trigger = null);
  }

  List<AgentMention> _mentions() {
    final t = _trigger!;
    final scope = AgentScope.composerOf(context);
    return AgentMentionPanel.filter(
      [...?scope.slots.readDraftMentions?.call(), ...scope.data.mentions],
      t.query,
      _category,
      search: _category == AgentMentionKind.block ? _blockSearch.text : '',
    );
  }

  KeyEventResult _panelKeys(FocusNode node, KeyEvent event) {
    final n = _candidateCount();
    return agentPanelKeys(
      event,
      up: () => setState(() => _index = n == 0 ? 0 : (_index - 1) % n),
      down: () => setState(() => _index = n == 0 ? 0 : (_index + 1) % n),
      pick: n == 0 ? _closeMention : _pickIndex,
      tab: () {
        if (_trigger!.slash) {
          if (n > 0) _pickIndex();
          return;
        }
        const order = [
          null,
          AgentMentionKind.prompt,
          AgentMentionKind.image,
          AgentMentionKind.block,
        ];
        _setCategory(order[(order.indexOf(_category) + 1) % order.length]);
      },
      close: _closeMention,
    );
  }

  void _setCategory(AgentMentionKind? v) {
    setState(() {
      _category = v;
      _index = 0;
    });
    if (v != AgentMentionKind.block) {
      _blockSearch.clear();
      if (_blockSearchFocus.hasFocus) _focus.requestFocus();
    }
  }

  Widget _blockSearchBox(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: agentSunk(c),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: _blockSearchFocus.hasFocus ? c.accent : c.line,
          ),
        ),
        child: Row(
          spacing: 7,
          children: [
            AgentIcon(AgentGlyphs.search, size: 13, color: c.faint),
            Expanded(
              child: Focus(
                onKeyEvent: _panelKeys,
                onFocusChange: (_) => setState(() {}),
                child: TextField(
                  key: const Key('agent-block-search'),
                  controller: _blockSearch,
                  focusNode: _blockSearchFocus,
                  style: UiText.sans(12.5, color: c.ink, height: 1.3),
                  cursorColor: c.accent,
                  cursorWidth: 1.5,
                  onChanged: (_) => setState(() => _index = 0),
                  decoration: uiBareDecoration(
                    hintText: l.ag_mentionSearchBlocks,
                    hintStyle: UiText.sans(12.5, color: c.faint, height: 1.3),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 打开模型 / 思考档位弹层（`/model` `/thinking`）。
  void openModelPicker() {
    final ctx = _modelKey.currentContext;
    if (ctx == null) return;
    final scope = AgentScope.of(ctx);
    if (scope.data.models.isEmpty) {
      scope.actions.onOpenModelSettings();
      return;
    }
    setState(() => _model = _above(ctx, right: true));
  }

  /// 在光标处插入（[replace] = 换掉全部）。
  void insert(String text, {bool replace = false}) {
    final v = _text.value;
    final String next;
    final int caret;
    if (replace || v.text.trim().isEmpty) {
      next = text;
      caret = text.length;
    } else {
      final sel = v.selection.isValid
          ? v.selection
          : TextSelection.collapsed(offset: v.text.length);
      next = v.text.replaceRange(sel.start, sel.end, text);
      caret = sel.start + text.length;
    }
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: caret),
    );
    _focus.requestFocus();
    _changed();
  }

  void _pickMention(AgentMention mention) {
    final readBlock = AgentScope.composerOf(context).slots.readBlock;
    if (mention.kind == AgentMentionKind.block && readBlock != null) {
      _detect();
      final trigger = _trigger;
      if (trigger == null) return;
      final block = readBlock(mention.id.replaceFirst('block/', ''));
      if (block == null) {
        AgentScope.of(context).toast(context.l10n.promptBlockPill_missing);
        return;
      }
      _insertBlocks(
        TextRange(start: trigger.start, end: _text.selection.baseOffset),
        [block],
      );
      return;
    }
    _pick(
      '@${mention.label} ',
      mention.kind == AgentMentionKind.image ? mention.id : null,
    );
  }

  void _insertBlocks(TextRange range, List<AgentBlockReference> blocks) {
    _text.insertBlocks(range, blocks);
    _focus.requestFocus();
    _changed();
  }

  List<String> _dropBlockIds(Object data) => switch (data) {
    PromptBlockDragData(:final blockId, temp: null, translation: null)
        when blockId.isNotEmpty =>
      [blockId],
    BlocksCardDrag(:final ids) => ids,
    _ => const [],
  };

  EditableTextState? _editorState() {
    EditableTextState? editor;
    void visit(Element node) {
      if (node case StatefulElement(state: final EditableTextState state)) {
        editor = state;
      } else if (editor == null) {
        node.visitChildren(visit);
      }
    }

    final root = _inputAreaKey.currentContext;
    if (root is Element) root.visitChildren(visit);
    return editor;
  }

  int _dropOffset(Offset globalPosition) {
    final field = _editorState()?.renderEditable;
    if (field == null ||
        field.globalToLocal(globalPosition).dy > field.size.height) {
      return _text.text.length;
    }
    return field
        .getPositionForPoint(globalPosition)
        .offset
        .clamp(0, _text.text.length);
  }

  Widget _blockDropZone(
    AgentBlockReference? Function(String id)? readBlock,
    Widget child,
  ) {
    if (readBlock == null) return child;
    return DragTarget<Object>(
      onWillAcceptWithDetails: (details) =>
          _dropBlockIds(details.data).isNotEmpty,
      onAcceptWithDetails: (details) {
        final blocks = _dropBlockIds(details.data).map(readBlock).toList();
        if (blocks.contains(null)) {
          AgentScope.of(context).toast(context.l10n.promptBlockPill_missing);
          return;
        }
        final offset = _dropOffset(details.offset);
        _insertBlocks(
          TextRange.collapsed(offset),
          blocks.cast<AgentBlockReference>(),
        );
      },
      builder: (context, candidates, _) => Stack(
        children: [
          child,
          if (candidates.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: context.ui.accent),
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _copySelection(CopySelectionTextIntent intent) {
    final editor = _editorState();
    if (editor != null) {
      unawaited(
        _text.copySelection(
          editor,
          cut: intent.collapseSelection,
          cause: intent.cause,
        ),
      );
    }
  }

  void _pick(String insertText, String? imageId) {
    _detect();
    final t = _trigger;
    if (t == null) return;
    final v = _text.value;
    final end = v.selection.baseOffset;
    final next = v.text.replaceRange(t.start, end, insertText);
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: t.start + insertText.length),
    );
    _changed();
    if (imageId != null) {
      final s = AgentScope.composerOf(context);
      unawaited(s.run(() => s.actions.onAttachImage(imageId)));
    }
  }

  /// `/` 选中：无参 Studio 命令直接执行并清掉 `/查询`；其余替换成插入文本。
  void _command(AgentSlashCommand cmd) {
    final s = AgentScope.composerOf(context);
    if (cmd.executesOnSelect && s.actions.onSelectSlashCommand != null) {
      _detect();
      final t = _trigger;
      if (t != null) {
        final v = _text.value;
        final next = v.text.replaceRange(t.start, v.selection.baseOffset, '');
        _text.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: t.start),
        );
        _changed();
      }
      unawaited(s.run(() => s.actions.onSelectSlashCommand!(cmd)));
      return;
    }
    _pick(cmd.insertion, null);
  }

  int _candidateCount() {
    final t = _trigger!;
    final d = AgentScope.composerOf(context).data;
    return t.slash
        ? AgentMentionPanel.filterCommands(d, t.query).length
        : _mentions().length;
  }

  void _pickIndex() {
    final t = _trigger!;
    final d = AgentScope.composerOf(context).data;
    if (t.slash) {
      final list = AgentMentionPanel.filterCommands(d, t.query);
      if (_index < list.length) _command(list[_index]);
    } else {
      final list = _mentions();
      if (_index < list.length) _pickMention(list[_index]);
    }
  }

  // ───────── 键盘 ─────────

  bool get _composing =>
      _text.value.composing.isValid && !_text.value.composing.isCollapsed;

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (_composing) return KeyEventResult.ignored;
    if (_trigger != null) return _panelKeys(node, event);
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.tab &&
        !HardwareKeyboard.instance.isShiftPressed &&
        _suggestion != null) {
      final s = AgentScope.composerOf(context);
      unawaited(s.run(s.actions.onAcceptSuggestion!));
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.enter) {
      return KeyEventResult.ignored;
    }
    final k = HardwareKeyboard.instance;
    if (k.isShiftPressed || k.isAltPressed) return KeyEventResult.ignored;
    final enterSends = AgentScope.composerOf(context).data.composer.enterSends;
    if (enterSends || k.isControlPressed || k.isMetaPressed) {
      _send(steer: false, fromKeyboard: true);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// 下一句建议：只在输入框为空时有效。
  String? get _suggestion {
    final s = AgentScope.composerOf(context);
    final text = s.data.composer.suggestion;
    if (text == null || text.isEmpty || _text.text.isNotEmpty) return null;
    if (s.actions.onAcceptSuggestion == null) return null;
    return text;
  }

  void _send({required bool steer, bool fromKeyboard = false}) {
    final s = AgentScope.composerOf(context);
    if (!s.data.composer.canSend) return;
    // 回车键仍需尊重中文输入法候选态，防止按回车选字误发；鼠标主动点击发送/排队按钮时直接结束组合态并发送。
    if (fromKeyboard && _composing) return;
    if (_composing) {
      _text.value = _text.value.copyWith(composing: TextRange.empty);
      _changed();
    }
    unawaited(AgentNavigationScope.of(context)?.latest?.call());
    unawaited(s.run(() => s.actions.onSend(steer: steer)));
  }

  Future<void> _paste() async {
    final s = AgentScope.composerOf(context);
    final text = await s.actions.onPaste();
    if (text != null && mounted) insert(text);
  }

  static UiPopoverAnchor _above(BuildContext context, {bool right = false}) {
    final box = context.findRenderObject()! as RenderBox;
    final corner = right
        ? box.size.topRight(const Offset(0, -6))
        : box.size.topLeft(const Offset(0, -6));
    return UiPopoverAnchor(
      box.localToGlobal(corner),
      alignBottom: true,
      alignRight: right,
    );
  }

  // ───────── 构建 ─────────

  @override
  Widget build(BuildContext context) {
    final s = AgentScope.composerOf(context);
    final d = s.data;
    final comp = d.composer;
    final c = context.ui;
    final l = context.l10n;
    return Container(
      key: const Key('agent-composer'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),

      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (_trigger != null)
            AgentMentionPanel(
              key: _panelKey,
              query: _trigger!.query,
              slash: _trigger!.slash,
              index: _index,
              category: _category,
              onCategory: _setCategory,
              onPick: _pickMention,
              onCommand: _command,
              search: _category == AgentMentionKind.block
                  ? _blockSearchBox(context)
                  : null,
              searchText: _category == AgentMentionKind.block
                  ? _blockSearch.text
                  : '',
            ),
          if (d.notices.isNotEmpty) _Notices(lines: d.notices),
          for (final q in comp.queue) _QueueLine(item: q),
          _blockDropZone(
            s.slots.readBlock,
            _ComposerSurface(
              dropping: widget.dropping,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (comp.attachments.isNotEmpty || comp.importing > 0)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final a in comp.attachments)
                            _AttachmentChip(attachment: a),
                          if (comp.importing > 0)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 6,
                              children: [
                                const AgentStepDot(kind: AgentDotKind.running),
                                Text(
                                  l.ag_importing(comp.importing),
                                  style: UiText.sans(11.5, color: c.muted),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ValueListenableBuilder<bool>(
                    valueListenable: _isEmpty,
                    builder: (context, _, _) {
                      final suggestion = _suggestion;
                      return Shortcuts(
                        shortcuts: const {
                          PrimaryActivator(LogicalKeyboardKey.keyV):
                              _PasteIntent(),
                          SingleActivator(LogicalKeyboardKey.keyV, meta: true):
                              _PasteIntent(),
                        },
                        child: Actions(
                          actions: {
                            _PasteIntent: CallbackAction<_PasteIntent>(
                              onInvoke: (_) {
                                unawaited(_paste());
                                return null;
                              },
                            ),
                            PasteTextIntent: CallbackAction<PasteTextIntent>(
                              onInvoke: (_) {
                                unawaited(_paste());
                                return null;
                              },
                            ),
                            CopySelectionTextIntent:
                                CallbackAction<CopySelectionTextIntent>(
                                  onInvoke: _copySelection,
                                ),
                          },
                          child: Focus(
                            onKeyEvent: _key,
                            child: ContinuousTextSelection(
                              key: _inputAreaKey,
                              child: TextField(
                                key: const Key('agent-input'),
                                controller: _text,
                                focusNode: _focus,
                                minLines: 1,
                                maxLines: 8,
                                onChanged: (_) => _changed(),
                                style: UiText.sans(
                                  13.5,
                                  color: c.ink,
                                  height: 1.6,
                                ),
                                cursorColor: c.accent,
                                cursorWidth: 1.5,
                                contextMenuBuilder: (context, editable) =>
                                    AdaptiveTextSelectionToolbar.buttonItems(
                                      anchors: editable.contextMenuAnchors,
                                      buttonItems: [
                                        for (final item
                                            in editable.contextMenuButtonItems)
                                          if (item.type ==
                                              ContextMenuButtonType.paste)
                                            ContextMenuButtonItem(
                                              type: ContextMenuButtonType.paste,
                                              onPressed: () {
                                                ContextMenuController.removeAny();
                                                unawaited(_paste());
                                              },
                                            )
                                          else
                                            _text.selectionMenuItem(
                                              item,
                                              editable,
                                            ),
                                      ],
                                    ),
                                decoration:
                                    agentBareInput(
                                      padding: const EdgeInsets.fromLTRB(
                                        12,
                                        10,
                                        12,
                                        4,
                                      ),
                                      constraints: const BoxConstraints(
                                        minHeight: 44,
                                      ),
                                      hint: suggestion == null
                                          ? l.ag_placeholder
                                          : null,
                                      hintMaxLines: 1,
                                      hintStyle: UiText.sans(
                                        13.5,
                                        color: c.faint,
                                        height: 1.6,
                                      ),
                                    ).copyWith(
                                      hint: suggestion == null
                                          ? null
                                          : _SuggestionHint(suggestion),
                                    ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  if (comp.blocked == AgentSendBlock.noModel)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 2),
                      child: Text(
                        l.ag_noModel,
                        style: UiText.sans(11.5, color: c.warn),
                      ),
                    ),
                  _bar(context),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bar(BuildContext context) {
    final s = AgentScope.composerOf(context);
    final d = s.data;
    final comp = d.composer;
    final c = context.ui;
    final l = context.l10n;
    final running = d.status != AgentRunStatus.idle;
    final compacting = d.status == AgentRunStatus.compacting;
    final model = d.models.where((m) => m.selected).firstOrNull;
    final thinking = d.thinking.options
        .where((o) => o.$1 == d.thinking.selected)
        .firstOrNull
        ?.$2;
    return LayoutBuilder(
      builder: (context, box) {
        final narrow = box.maxWidth < 340;
        if (_model != null) {
          // 宽度随侧栏布局变化，窗口只改高度时也要在布局完成后重读按钮位置。
          MediaQuery.sizeOf(context);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final trigger = _modelKey.currentContext;
            if (!mounted || _model == null || trigger == null) return;
            final next = _above(trigger, right: true);
            if (next != _model) setState(() => _model = next);
          });
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 6, 6),
          child: Row(
            spacing: narrow ? 2 : 4,
            children: [
              UiPopover(
                anchor: _attach,
                onDismiss: () => setState(() => _attach = null),
                builder: (_) => _attachMenu(context),
                child: Builder(
                  builder: (context) => AgentIconButton(
                    key: const Key('agent-attach'),
                    glyph: AgentGlyphs.plus,
                    tooltip: '@ ${l.ag_mention} · ${l.ag_attach}',
                    active: _attach != null,
                    onPressed: () => setState(() => _attach = _above(context)),
                  ),
                ),
              ),
              UiPopover(
                anchor: _permission,
                onDismiss: () => setState(() => _permission = null),
                builder: (_) => AgentPermissionPopover(
                  onClose: () => setState(() => _permission = null),
                ),
                child: Builder(
                  builder: (context) => _ComposerPicker(
                    key: const Key('agent-permission'),
                    open: _permission != null,
                    compact: narrow,
                    label: agentPermissionLabel(context, d.permission),
                    color: d.permission == AgentPermissionMode.bypass
                        ? c.error
                        : null,
                    tooltip: agentPermissionHint(context, d.permission),
                    onTap: d.permissionLocked
                        ? null
                        : () => setState(() => _permission = _above(context)),
                  ),
                ),
              ),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: UiPopover(
                    key: _modelKey,
                    anchor: _model,
                    onDismiss: () => setState(() => _model = null),
                    builder: (_) => const AgentModelPopover(),
                    child: _ComposerPicker(
                      key: const Key('agent-model'),
                      open: _model != null,
                      compact: narrow,
                      label: model?.label ?? l.ag_modelNone,
                      detail: thinking,
                      color: model == null ? c.warn : null,
                      tooltip: model?.chatGptUsageUrl == null
                          ? l.ag_modelPicker
                          : l.naiAgent_chatGptUsingPlan,
                      onTap: openModelPicker,
                    ),
                  ),
                ),
              ),
              if (compacting)
                Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: c.control,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 5,
                    children: [
                      const UiSpinner(size: 10),
                      Text(
                        l.ag_compacting,
                        style: UiText.sans(
                          11.5,
                          color: c.ink,
                          weight: FontWeight.w500,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                )
              else if (running)
                ValueListenableBuilder<bool>(
                  valueListenable: _isBlank,
                  builder: (context, isBlank, _) {
                    if (isBlank && comp.attachments.isEmpty) {
                      return AgentButton(
                        key: const Key('agent-stop'),
                        label: l.ag_stop,
                        glyph: AgentGlyphs.stop,
                        style: AgentButtonStyle.danger,
                        height: 28,
                        onPressed: () => s.run(s.actions.onStop),
                      );
                    }
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 4,
                      children: [
                        AgentIconButton(
                          key: const Key('agent-stop'),
                          glyph: AgentGlyphs.stop,
                          tooltip: l.ag_stop,
                          color: c.error,
                          onPressed: () => s.run(s.actions.onStop),
                        ),
                        _QueueSend(
                          enabled: comp.canSend,
                          onSend: (steer) => _send(steer: steer),
                        ),
                      ],
                    );
                  },
                )
              else
                _SendButton(
                  key: const Key('agent-send'),
                  tooltip: '${l.ag_send}  ${comp.enterSends ? '↵' : 'Ctrl ↵'}',
                  onPressed: comp.canSend ? () => _send(steer: false) : null,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _attachMenu(BuildContext context) {
    final s = AgentScope.composerOf(context);
    final c = context.ui;
    final l = context.l10n;
    void close() => setState(() => _attach = null);
    Widget row(
      Key key,
      String glyph,
      String label,
      VoidCallback? onTap,
    ) => AgentPopRow(
      key: key,
      onTap: onTap == null
          ? null
          : () {
              close();
              onTap();
            },
      child: Row(
        spacing: 9,
        children: [
          AgentIcon(glyph, size: 14, color: onTap == null ? c.faint : c.muted),
          Flexible(
            child: AgentOverflowText(
              label,
              style: UiText.sans(12.5, color: onTap == null ? c.faint : c.ink),
            ),
          ),
        ],
      ),
    );
    return UiPopoverSurface(
      width: 248,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            row(
              const Key('agent-mention'),
              AgentGlyphs.at,
              l.ag_mention,
              _toggleMention,
            ),
            row(
              const Key('agent-attach-file'),
              AgentGlyphs.folder,
              l.ag_attachFile,
              () => s.run(s.actions.onPickImages),
            ),
            if (s.data.composer.showAttachCanvas)
              row(
                const Key('agent-attach-canvas'),
                AgentGlyphs.image,
                l.ag_attachCanvas,
                s.data.composer.canAttachCanvas
                    ? () => s.run(s.actions.onAttachCanvas)
                    : null,
              ),
            row(
              const Key('agent-attach-paste'),
              AgentGlyphs.copy,
              l.ag_attachPaste,
              () => unawaited(_paste()),
            ),
          ],
        ),
      ),
    );
  }
}

class _SuggestionHint extends StatelessWidget {
  const _SuggestionHint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    // Reserve space for the keycap on the right, but anchor it at the inline
    // caret. A normal-width WidgetSpan can wrap onto a line all by itself.
    return Padding(
      padding: const EdgeInsets.only(right: 38),
      child: Text.rich(
        TextSpan(
          text: text,
          children: const [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: SizedBox(
                width: 0,
                height: 18,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [Positioned(left: 6, child: AgentKey('Tab'))],
                ),
              ),
            ),
          ],
        ),
        key: const Key('agent-inline-hint'),
        style: UiText.sans(13.5, color: context.ui.faint, height: 1.6),
        maxLines: 8,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// The input alone samples the scrolling content. Keep the editable subtree
/// mounted during a drop and fully remove the filter for reduced motion.
class _ComposerSurface extends StatelessWidget {
  const _ComposerSurface({required this.dropping, required this.child});
  final bool dropping;
  final Widget child;
  static final _filter = buildTextStudioGlassFilter(
    sigma: 20,
    saturation: 1.52,
  );
  static const _corners = BorderRadius.all(Radius.circular(18));

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final frosted =
        !MediaQuery.disableAnimationsOf(context) &&
        !MediaQuery.highContrastOf(context) &&
        TickerMode.valuesOf(context).enabled;
    final content = DecoratedBox(
      decoration: BoxDecoration(
        color: frosted
            ? TextStudioGlassStyle.composerFill(c, frosted: true)
            : c.card,
      ),
      child: Stack(
        children: [
          Padding(padding: const EdgeInsets.all(1), child: child),
          Positioned(
            left: 14,
            top: 0,
            right: 14,
            height: 1,
            child: IgnorePointer(
              child: ColoredBox(color: TextStudioGlassStyle.topHighlight(c)),
            ),
          ),
          if (dropping) const Positioned.fill(child: _DropOverlay()),
        ],
      ),
    );
    return AnimatedContainer(
      key: const Key('agent-composer-surface'),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 120),
      decoration: BoxDecoration(
        borderRadius: _corners,
        boxShadow: [
          ...TextStudioGlassStyle.composerShadows(c),
          if (dropping)
            BoxShadow(color: c.accent.withValues(alpha: .11), spreadRadius: 3),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: _corners,
        border: Border.all(
          color: dropping
              ? c.accent
              : MediaQuery.highContrastOf(context)
              ? c.strong
              : TextStudioGlassStyle.rim(c),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: frosted
          ? BackdropFilter(
              key: const Key('agent-composer-backdrop'),
              filter: _filter,
              child: content,
            )
          : content,
    );
  }
}

/// Use the surface's own clip and border so the hint never overlaps the draft.
class _DropOverlay extends StatelessWidget {
  const _DropOverlay();

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return IgnorePointer(
      child: ColoredBox(
        key: const Key('agent-drop'),
        color: Color.alphaBlend(c.accent.withValues(alpha: .06), c.card),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 8,
            children: [
              AgentIcon(AgentGlyphs.image, size: 18, color: c.accent),
              Flexible(
                child: Text(
                  context.l10n.ag_dropHint,
                  textAlign: TextAlign.center,
                  style: UiText.sans(
                    13,
                    weight: FontWeight.w500,
                    color: c.accent,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 底栏文字选择器。模型名占用剩余宽度，思考档位按实际字宽排在右侧。
class _ComposerPicker extends StatelessWidget {
  const _ComposerPicker({
    super.key,
    required this.label,
    required this.tooltip,
    required this.onTap,
    required this.open,
    required this.compact,
    this.color,
    this.detail,
  });

  final String label;
  final String tooltip;
  final VoidCallback? onTap;
  final bool open;
  final bool compact;
  final Color? color;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final gap = compact ? 2.0 : 4.0;
    return Tooltip(
      message: '${[label, ?detail].join(' · ')}\n$tooltip',
      waitDuration: const Duration(milliseconds: 500),
      child: UiPressable(
        onTap: onTap,
        builder: (context, hover) {
          final active = open || hover;
          return Container(
            height: 28,
            padding: EdgeInsets.symmetric(horizontal: gap),
            child: LayoutBuilder(
              builder: (context, box) => Row(
                mainAxisSize: MainAxisSize.min,
                spacing: gap,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        11.5,
                        weight: FontWeight.w500,
                        color: color ?? (active ? c.accent : c.ink),
                        height: 1.2,
                      ),
                    ),
                  ),
                  // 停止和排队并排时优先留出模型名，悬停仍能看到完整档位。
                  if (detail != null && box.maxWidth >= 88)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
                      child: Text(
                        detail!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(11.5, color: c.faint, height: 1.2),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  const _SendButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
  });

  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final enabled = onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      child: Tooltip(
        message: tooltip,
        waitDuration: const Duration(milliseconds: 500),
        child: UiPressable(
          onTap: onPressed,
          builder: (context, hover) => Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: !enabled
                  ? c.border
                  : hover
                  ? Color.lerp(c.ink, c.bg, .14)
                  : c.ink,
            ),
            child: AgentIcon(
              AgentGlyphs.send,
              size: 18,
              stroke: 2.4,
              color: enabled ? c.bg : c.faint,
            ),
          ),
        ),
      ),
    );
  }
}

/// 运行中有文字：排队发送 + 下拉「作为引导插入」。
class _QueueSend extends StatefulWidget {
  const _QueueSend({required this.enabled, required this.onSend});
  final bool enabled;
  final ValueChanged<bool> onSend;

  @override
  State<_QueueSend> createState() => _QueueSendState();
}

class _QueueSendState extends State<_QueueSend> {
  UiPopoverAnchor? _menu;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    Widget row(Key key, String glyph, String title, String hint, bool steer) =>
        AgentPopRow(
          key: key,
          height: 50,
          onTap: () {
            setState(() => _menu = null);
            widget.onSend(steer);
          },
          child: Row(
            spacing: 9,
            children: [
              AgentIcon(glyph, size: 14, color: c.muted),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: UiText.sans(
                        12.5,
                        weight: FontWeight.w500,
                        color: c.ink,
                      ),
                    ),
                    Text(
                      hint,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(11, color: c.faint, height: 1.3),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
    return UiPopover(
      anchor: _menu,
      onDismiss: () => setState(() => _menu = null),
      builder: (_) => UiPopoverSurface(
        width: 268,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              row(
                const Key('agent-send-queue'),
                AgentGlyphs.clock,
                l.ag_sendQueue,
                l.ag_sendQueueHint,
                false,
              ),
              row(
                const Key('agent-send-steer'),
                AgentGlyphs.steer,
                l.ag_sendSteer,
                l.ag_sendSteerHint,
                true,
              ),
            ],
          ),
        ),
      ),
      child: Builder(
        builder: (context) => Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 2,
          children: [
            AgentIconButton(
              key: const Key('agent-send-more'),
              glyph: AgentGlyphs.chevron,
              small: true,
              active: _menu != null,
              tooltip: '${l.ag_sendQueue} · ${l.ag_sendSteer}',
              onPressed: widget.enabled
                  ? () => setState(
                      () => _menu = AgentComposerState._above(
                        context,
                        right: true,
                      ),
                    )
                  : null,
            ),
            _SendButton(
              key: const Key('agent-send'),
              tooltip: l.ag_sendQueue,
              onPressed: widget.enabled ? () => widget.onSend(false) : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _QueueLine extends StatelessWidget {
  const _QueueLine({required this.item});
  final AgentQueued item;

  @override
  Widget build(BuildContext context) {
    final s = AgentScope.composerOf(context);
    final c = context.ui;
    final l = context.l10n;
    final recovered = item.kind == AgentQueueKind.recovered;
    return Container(
      key: Key('agent-queue-${item.id}'),
      height: 34,
      padding: const EdgeInsets.only(left: 10, right: 4),
      decoration: BoxDecoration(
        color: agentSunk(c),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: recovered ? c.warn.withValues(alpha: .5) : c.border,
        ),
      ),
      child: Row(
        spacing: 8,
        children: [
          AgentIcon(
            switch (item.kind) {
              AgentQueueKind.queued => AgentGlyphs.clock,
              AgentQueueKind.steer => AgentGlyphs.steer,
              AgentQueueKind.recovered => AgentGlyphs.undo,
            },
            size: 14,
            color: recovered ? c.warn : c.faint,
          ),
          Text(switch (item.kind) {
            AgentQueueKind.queued => l.ag_queued,
            AgentQueueKind.steer => l.ag_steering,
            AgentQueueKind.recovered => l.ag_recovered,
          }, style: UiText.sans(12, color: recovered ? c.warn : c.faint)),
          Expanded(
            child: Text(
              AgentBlockText.visibleText(item.text).replaceAll('\n', ' '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UiText.sans(12, color: c.ink),
            ),
          ),
          if (recovered)
            AgentButton(
              label: l.ag_queueRestore,
              style: AgentButtonStyle.ghost,
              height: 24,
              onPressed: () => s.run(() => s.actions.onRestoreQueued(item.id)),
            )
          else ...[
            if (item.kind == AgentQueueKind.queued)
              AgentButton(
                key: Key('agent-queue-steer-${item.id}'),
                label: l.ag_queueSteer,
                style: AgentButtonStyle.ghost,
                height: 24,
                onPressed: () => s.run(() => s.actions.onSteerQueued(item.id)),
              ),
            AgentIconButton(
              small: true,
              glyph: AgentGlyphs.pen,
              tooltip: l.ag_queueEdit,
              onPressed: () => s.rename(
                title: l.ag_queueEdit,
                value: item.text,
                editBlocks: true,
                save: (v) => s.actions.onEditQueued(item.id, v),
              ),
            ),
          ],
          AgentIconButton(
            key: Key('agent-queue-withdraw-${item.id}'),
            small: true,
            glyph: AgentGlyphs.close,
            tooltip: l.ag_queueWithdraw,
            onPressed: () => s.run(() => s.actions.onWithdrawQueued(item.id)),
          ),
        ],
      ),
    );
  }
}

class _AttachmentChip extends StatefulWidget {
  const _AttachmentChip({required this.attachment});
  final AgentAttachment attachment;

  @override
  State<_AttachmentChip> createState() => _AttachmentChipState();
}

class _AttachmentChipState extends State<_AttachmentChip> {
  var _hover = false;

  /// 鼠标在缩略图上 / 在信息卡里；两处都离开一小会儿才收起，
  /// 免得从缩略图移到卡片中途经过空隙时闪掉。
  var _onChip = false, _onCard = false;
  Timer? _leave;

  void _track({bool? chip, bool? card}) {
    _onChip = chip ?? _onChip;
    _onCard = card ?? _onCard;
    _leave?.cancel();
    if (_onChip || _onCard) {
      if (!_hover) setState(() => _hover = true);
      return;
    }
    _leave = Timer(const Duration(milliseconds: 150), () {
      if (mounted && !_onChip && !_onCard) setState(() => _hover = false);
    });
  }

  @override
  void dispose() {
    _leave?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AgentScope.composerOf(context);
    final c = context.ui;
    final l = context.l10n;
    final a = widget.attachment;
    final size = a.width != null && a.height != null
        ? '${a.width}×${a.height}'
        : null;
    return UiTipHost(
      tip: _hover
          ? UiTip(
              anchor: const Offset(0, -8),
              followerAnchor: Alignment.bottomLeft,
              width: 300,
              interactive: a.metadata != null,
              onHover: (inside) => _track(card: inside),
              child: _AttachmentInfo(attachment: a, size: size),
            )
          : null,
      child: MouseRegion(
        cursor: a.image == null
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        onEnter: (_) => _track(chip: true),
        onExit: (_) => _track(chip: false),
        child: GestureDetector(
          onTap: a.image == null
              ? null
              : () {
                  final images = [
                    for (final item in s.data.composer.attachments)
                      if (item.image != null)
                        AgentImage(
                          id: item.id,
                          image: item.image!,
                          width: item.width,
                          height: item.height,
                          label: item.name,
                          source: AgentImageSource.attachment,
                        ),
                  ];
                  setState(() => _hover = false);
                  s.zoom(
                    images.firstWhere((image) => image.id == a.id),
                    group: images,
                  );
                },
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                key: Key('agent-attachment-${a.id}'),
                width: 48,
                height: 48,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: c.control,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: c.border),
                ),
                child: a.image == null
                    ? Center(
                        child: AgentIcon(
                          AgentGlyphs.alert,
                          size: 16,
                          color: c.faint,
                        ),
                      )
                    : Image(
                        image: a.image!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Center(
                          child: AgentIcon(
                            AgentGlyphs.alert,
                            size: 16,
                            color: c.faint,
                          ),
                        ),
                      ),
              ),
              if (a.metadata != null)
                Positioned(
                  left: 3,
                  bottom: 3,
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: const BoxDecoration(
                      color: Color(0x99000000),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: const AgentIcon(
                      AgentGlyphs.info,
                      size: 10,
                      color: Colors.white,
                    ),
                  ),
                ),
              if (_hover)
                Positioned(
                  right: -5,
                  top: -5,
                  child: GestureDetector(
                    key: Key('agent-attachment-remove-${a.id}'),
                    onTap: () =>
                        s.run(() => s.actions.onRemoveAttachment(a.id)),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: Tooltip(
                        message: l.ag_attachmentRemove,
                        child: Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            color: c.ink,
                            shape: BoxShape.circle,
                            border: Border.all(color: c.card, width: 1.5),
                          ),
                          alignment: Alignment.center,
                          child: AgentIcon(
                            AgentGlyphs.close,
                            size: 10,
                            color: c.bg,
                            stroke: 2.2,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 附件悬停卡：文件名、尺寸和图片自带的生成信息。内容多时卡内滚动（最高 360），
/// 文字可选中复制；不整段贴元数据 JSON。
class _AttachmentInfo extends StatefulWidget {
  const _AttachmentInfo({required this.attachment, required this.size});
  final AgentAttachment attachment;
  final String? size;

  @override
  State<_AttachmentInfo> createState() => _AttachmentInfoState();
}

class _AttachmentInfoState extends State<_AttachmentInfo> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final a = widget.attachment;
    final m = a.metadata;
    final sub = UiTipStyle.secondary(context);
    final ink = context.ui.tipInk;
    final mono = UiText.mono(
      11,
      color: ink.withValues(alpha: .82),
      height: 1.45,
    );
    final label = UiText.sans(
      11,
      weight: FontWeight.w600,
      color: ink.withValues(alpha: .62),
    );
    final params = [
      if (m?.steps != null) l.ag_imageInfoSteps(m!.steps!),
      if (m?.scale != null) 'CFG ${_trim(m!.scale!)}',
      if (m?.cfgRescale != null && m!.cfgRescale! > 0)
        l.ag_imageInfoRescale(_trim(m.cfgRescale!)),
      ?m?.sampler,
    ];
    final extra = [?m?.noiseSchedule, ?m?.smea];
    Widget block(String title, String body) => Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 1,
        children: [
          Text(title, style: label),
          Text(body, style: mono),
        ],
      ),
    );
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        Text(
          a.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: UiTipStyle.strong(context),
        ),
        if (a.image == null)
          Text(l.ag_attachmentBroken, style: sub)
        else if (widget.size != null || m?.model != null)
          Text([?m?.model, ?widget.size].join(' · '), style: sub),
        if (params.isNotEmpty) Text(params.join(' · '), style: sub),
        if (extra.isNotEmpty) Text(extra.join(' · '), style: sub),
        if (m?.seed != null)
          Text(l.ag_imageInfoSeed(m!.seed!.toString()), style: sub),
        if (m != null && m.characters > 0)
          Text(l.ag_imageInfoCharacters(m.characters), style: sub),
        if (m?.prompt != null) block(l.ag_field_prompt, m!.prompt!),
        if (m?.negative != null) block(l.ag_field_negative, m!.negative!),
        if (m != null)
          for (final (i, ch) in m.characterPrompts.indexed) ...[
            if (ch.prompt.isNotEmpty) block(l.gen_characterN(i + 1), ch.prompt),
            if (ch.negative != null)
              block(
                '${l.gen_characterN(i + 1)} · ${l.ag_field_characterNegative}',
                ch.negative!,
              ),
          ],
      ],
    );
    if (m == null) {
      return KeyedSubtree(
        key: Key('agent-attachment-info-${a.id}'),
        child: content,
      );
    }
    return ConstrainedBox(
      key: Key('agent-attachment-info-${a.id}'),
      constraints: const BoxConstraints(maxHeight: 360),
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: RawScrollbar(
          controller: _scroll,
          thumbVisibility: true,
          thickness: 4,
          radius: const Radius.circular(2),
          thumbColor: ink.withValues(alpha: .28),
          padding: const EdgeInsets.only(right: -8),
          child: SingleChildScrollView(
            key: Key('agent-attachment-info-scroll-${a.id}'),
            controller: _scroll,
            child: SelectionArea(child: content),
          ),
        ),
      ),
    );
  }

  static String _trim(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';
}

class _Notices extends StatelessWidget {
  const _Notices({required this.lines});
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final s = AgentScope.composerOf(context);
    final c = context.ui;
    final l = context.l10n;
    return Container(
      key: const Key('agent-notices'),
      padding: const EdgeInsets.fromLTRB(10, 7, 4, 7),
      decoration: BoxDecoration(
        color: c.accent.withValues(alpha: .06),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.accent.withValues(alpha: .2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: AgentIcon(AgentGlyphs.info, size: 14, color: c.accent),
          ),
          Expanded(
            child: Text(
              lines.join('\n'),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: UiText.sans(12, color: c.ink, height: 1.5),
            ),
          ),
          AgentButton(
            label: l.ag_dismiss,
            style: AgentButtonStyle.ghost,
            height: 22,
            onPressed: s.actions.onDismissNotices,
          ),
        ],
      ),
    );
  }
}
