import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/nai_agent/agent_tool.dart';
import '../../../../core/utils/localization_extension.dart';
import '../../../../core/utils/prompt_section_plan.dart';
import '../../../../data/models/prompt_block/pill_document.dart';
import '../../../providers/nai_agent/prompt_section_agent.dart';
import '../../../providers/pill_roll_coordinator.dart';
import '../../../providers/pill_workspace_provider.dart';
import '../../../providers/prompt_block_library_provider.dart';
import '../../../ui/gen/gen_page.dart';
import '../../../ui/gen/gen_contract.dart';
import '../../../ui/gen/gen_parts.dart';
import '../../../ui/kit/ui_block_pill.dart';
import '../../../ui/kit/ui_colors.dart';
import '../../../ui/kit/ui_controls.dart';
import '../../../ui/kit/ui_glyph.dart';
import '../../../ui/kit/ui_inputs.dart';
import '../../../ui/kit/ui_menu.dart';
import '../../../ui/kit/ui_popover.dart';
import '../../../ui/kit/ui_text.dart';
import '../blocks/prompt_block_colors.dart';

part 'prompt_section_controls.dart';

class PromptSectionEditor extends ConsumerStatefulWidget {
  const PromptSectionEditor({
    super.key,
    required this.scope,
    required this.target,
    required this.field,
  });
  final String scope;
  final GenEditorTarget target;
  final Widget Function(String? id) field;

  @override
  ConsumerState<PromptSectionEditor> createState() =>
      _PromptSectionEditorState();
}

class _PromptSectionEditorState extends ConsumerState<PromptSectionEditor> {
  final _focus = FocusNode();
  BuildContext? _headerButton;
  void _update(VoidCallback change) => setState(change);

  @override
  void initState() {
    super.initState();
    final state = ref.read(_workspace);
    if (state.document.sections.isNotEmpty) _sync(state.projection);
  }

  final _newTitle = GlobalKey();
  String? _editing, _local, _hint, _hover, _active;
  String _instruction = '';
  bool _preview = false;
  UiPopoverAnchor? _anchor;
  String? _menuId;
  PillDocument? _before, _after;
  NaiAgentCancellation? _busy;
  late final _workspace = pillWorkspaceProvider(widget.scope);
  PillWorkspaceNotifier get lane => ref.read(_workspace.notifier);
  PillDocument get doc => ref.read(_workspace).document;
  bool get reviewing => _after != null;

  Map<GenEditorTarget, ValueChanged<UiPopoverAnchor>>? _menus;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _menus = context.getInheritedWidgetOfExactType<GenScope>()?.sectionMenus;
    _menus?[widget.target] = _openActions;
  }

  void _openActions(UiPopoverAnchor anchor) {
    if (!mounted || reviewing) return;
    setState(() {
      _menuId = null;
      _preview = false;
      if (_busy == null) _local = null;
      _anchor = anchor;
    });
  }

  @override
  void dispose() {
    if (_menus?[widget.target] == _openActions) _menus?.remove(widget.target);
    _busy?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _sync(String value) {
    if (ref.read(_workspace.notifier).hasUnresolvedLibraryBlocks) return;
    final capturedScope = widget.scope;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          widget.scope != capturedScope ||
          ref.read(_workspace.notifier).hasUnresolvedLibraryBlocks ||
          ref.read(_workspace).projection != value) {
        return;
      }
      ref
          .read(pillRollCoordinatorProvider)
          .syncLaneProjection(capturedScope, value);
    });
  }

  void _notice(String message) => setState(() => _hint = message);
  void _reset() {
    _busy?.cancel();
    setState(() {
      _busy = null;
      _before = null;
      _after = null;
      _local = null;
      _preview = false;
      _instruction = '';
      _hint = null;
    });
  }

  void _commit(PillDocument next) {
    lane.closeTypingGroup();
    lane.replaceIfCurrent(doc, next);
    setState(() {
      _hint = null;
      _editing = null;
    });
  }

  void _rename(String id) {
    setState(() {
      _editing = id;
      _active = id;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _newTitle.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  void _submitTitle(String id, String title) {
    if (_editing != id) return;
    setState(() => _editing = null);
    final current = doc.body(id)?.header;
    if (current != null && title != current.title && validSectionTitle(title)) {
      _commit(doc.changeSection(current.copyWith(title: title.trim())));
    }
  }

  void _insert({int? position, int? index}) {
    final pos = position ?? doc.text.length;
    if (!doc.canSplit(pos)) {
      _notice(context.l10n.promptSection_invalid);
      return;
    }
    final next = doc.addSection(
      pos,
      context.l10n.promptSection_new,
      index: index,
    );
    final id = next.sections.firstWhere((s) => doc.body(s.id) == null).id;
    _commit(next);
    _rename(id);
  }

  void _split() {
    final target = ref.read(pillActiveEditorTargetProvider);
    final pos = target?.scope == widget.scope
        ? target!.caret.clamp(0, doc.text.length)
        : 0;
    final current = _active == null ? null : doc.body(_active!);
    final index = current == null || pos < current.start || pos > current.end
        ? null
        : doc.sections.indexWhere((s) => s.id == current.id) + 1;
    _insert(position: pos, index: index);
  }

  void _remove(String? id) {
    if (!doc.canRemoveSection(id)) {
      _notice(context.l10n.promptSection_disabled);
      return;
    }
    _commit(doc.removeSection(id));
  }

  void _power(PromptSection item) =>
      _commit(doc.changeSection(item.copyWith(enabled: !item.enabled)));

  void _showMenu(BuildContext button, String? id) {
    final box = button.findRenderObject()! as RenderBox;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final up =
        MediaQuery.sizeOf(context).height - rect.bottom < 280 && rect.top > 265;
    setState(() {
      _menuId = id;
      _anchor = UiPopoverAnchor(
        up ? rect.topRight : rect.bottomRight,
        alignRight: true,
        alignBottom: up,
      );
    });
  }

  void _closeMenu() => setState(() => _anchor = null);

  Future<void> _request() async {
    if (_busy != null) return;
    final before = doc;
    final id = _local;
    if (id != null && _instruction.trim().isEmpty) return;
    final library = ref.read(promptBlockLibraryNotifierProvider).valueOrNull;
    final plan = PromptSectionPlan(
      before,
      locale: Localizations.localeOf(context).toLanguageTag(),
      scope: widget.scope,
      id: id,
      instruction: _instruction.trim(),
      blockTitles: {
        if (id == null)
          for (final entry in before.instances.entries)
            if (library?.blockById(entry.value.blockId)?.title
                case final title?)
              entry.key: title,
      },
    );
    final stop = NaiAgentCancellation();
    _focus.requestFocus();
    setState(() {
      _busy = stop;
      _hint = null;
    });
    try {
      final reply = await ref.read(promptSectionAgentProvider)(plan, stop);
      if (!mounted || stop.isCancelled) return;
      if (doc != before) {
        _notice(context.l10n.promptSection_stale);
        return;
      }
      final next = plan.parse(reply);
      if (next == before) {
        _notice(context.l10n.promptSection_same);
        return;
      }
      if (id == null) {
        // Organization is a single metadata-only edit. Never accept new text.
        if (next.text != before.text ||
            next.enabledText != before.enabledText ||
            !lane.replaceIfCurrent(before, next)) {
          _notice(context.l10n.promptSection_stale);
          return;
        }
        _focus.requestFocus();
      } else {
        setState(() {
          _before = before;
          _after = next;
        });
      }
    } catch (_) {
      if (mounted && !stop.isCancelled) {
        _notice(context.l10n.promptSection_failed);
      }
    } finally {
      if (mounted && !stop.isCancelled) setState(() => _busy = null);
    }
  }

  void _apply() {
    final ok = lane.replaceIfCurrent(_before!, _after!);
    _reset();
    if (!ok) _notice(context.l10n.promptSection_stale);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.ui;
    // Plain text edits stay on the existing controller fast path.
    ref.watch(
      _workspace.select(
        (w) =>
            w.document.sections.isNotEmpty ||
                _preview ||
                _anchor != null ||
                reviewing
            ? w
            : null,
      ),
    );
    final state = ref.read(_workspace);
    ref.listen(_workspace, (previous, next) {
      if (next.document.sections.isNotEmpty ||
          previous?.document.sections.isNotEmpty == true) {
        if (previous?.projection != next.projection) _sync(next.projection);
      }
    });
    final shown = _after ?? state.document;
    final area = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_hint != null)
          _line(_hint!, [
            _button(l.common_close, () => setState(() => _hint = null)),
          ]),
        if (_preview) ...[
          _line(l.promptSection_preview, [
            _icon(
              UiGlyphs.copy,
              l.common_copy,
              () => Clipboard.setData(ClipboardData(text: state.projection)),
            ),
            _button(l.common_close, _reset),
          ]),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: SelectableText(
              state.projection,
              style: UiText.sans(13, color: c.ink, height: 1.65),
            ),
          ),
          Text(l.promptSection_proof, style: UiText.sans(11, color: c.muted)),
        ] else ...[
          if (!reviewing && shown.sections.isEmpty)
            widget.field(null)
          else
            for (final body in shown.bodies) _section(shown, body),
        ],
      ],
    );
    return UiPopover(
      anchor: _anchor,
      onDismiss: _closeMenu,
      builder: (_) => _menu(),
      child: Focus(
        focusNode: _focus,
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.escape) {
            if (_editing != null) {
              setState(() => _editing = null);
            } else if (reviewing ||
                _preview ||
                _busy != null ||
                _local != null) {
              _reset();
            } else {
              return KeyEventResult.ignored;
            }
          } else if (reviewing ||
              _preview ||
              _busy != null ||
              _local != null ||
              _editing != null) {
            return KeyEventResult.ignored;
          } else if (_focus.hasPrimaryFocus &&
              event.logicalKey == LogicalKeyboardKey.keyZ &&
              HardwareKeyboard.instance.isControlPressed) {
            if (HardwareKeyboard.instance.isShiftPressed) {
              lane.redo();
            } else {
              lane.undo();
            }
          } else if (event.logicalKey == LogicalKeyboardKey.enter &&
              HardwareKeyboard.instance.isControlPressed) {
            _split();
          } else if (event.logicalKey == LogicalKeyboardKey.f2 &&
              _active != null &&
              doc.body(_active!)?.header != null) {
            _rename(_active!);
          } else {
            return KeyEventResult.ignored;
          }
          return KeyEventResult.handled;
        },
        child: LayoutBuilder(
          builder: (_, limits) => limits.hasBoundedHeight
              ? SingleChildScrollView(child: area)
              : area,
        ),
      ),
    );
  }

  Widget _section(PillDocument shown, PromptSectionBody part) {
    final s = part.header;
    final c = context.ui;
    final folded = s != null && s.collapsed && !(reviewing && _local == s.id);
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (s != null) _header(s, folded),
        if (_busy != null && _local == part.id)
          _line(context.l10n.promptSection_busy, [
            _icon(UiGlyphs.close, context.l10n.common_cancel, _reset),
          ]),
        if (!reviewing && _busy == null && _local == part.id)
          Padding(
            padding: const EdgeInsets.only(left: 17, bottom: 6),
            child: Row(
              children: [
                Expanded(
                  child: UiTextInput(
                    value: _instruction,
                    autofocus: true,
                    height: 29,
                    hint: context.l10n.promptSection_instruction,
                    submitOnBlur: false,
                    onChanged: (s) => _instruction = s,
                    onSubmitted: (s) {
                      _instruction = s;
                      _request();
                    },
                  ),
                ),
                _icon(UiGlyphs.close, context.l10n.common_cancel, _reset),
                _icon(
                  UiGlyphs.enter,
                  context.l10n.promptSection_request,
                  _request,
                  key: const Key('section-request'),
                  accent: true,
                ),
              ],
            ),
          ),
        if (!folded)
          AbsorbPointer(
            absorbing: reviewing,
            child: Padding(
              padding: EdgeInsets.only(left: s == null ? 0 : 17, bottom: 7),
              child: Opacity(
                opacity: s?.enabled == false ? .47 : 1,
                child: reviewing && part.id == _local
                    ? _readOnly(shown, part)
                    : Focus(
                        onFocusChange: (on) {
                          if (on) _active = part.id;
                        },
                        child: widget.field(part.id),
                      ),
              ),
            ),
          ),
      ],
    );
    if (s == null || reviewing) {
      return KeyedSubtree(key: ValueKey(part.id), child: content);
    }
    return DragTarget<({String scope, String id})>(
      key: ValueKey('section-${s.id}'),
      onWillAcceptWithDetails: (details) =>
          details.data.scope == widget.scope && details.data.id != s.id,
      onAcceptWithDetails: (details) => _commit(
        doc.moveSection(
          details.data.id,
          doc.sections.indexWhere((item) => item.id == s.id),
        ),
      ),
      builder: (_, over, __) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5),
          color: over.isEmpty ? null : c.accent.withValues(alpha: .1),
        ),
        child: content,
      ),
    );
  }

  Widget _readOnly(PillDocument shown, PromptSectionBody part) {
    final library = ref.watch(promptBlockLibraryNotifierProvider).valueOrNull;
    final spans = <InlineSpan>[];
    var start = 0;
    for (final match in RegExp(r'[\uE000-\uF8FF]').allMatches(part.text)) {
      spans.add(TextSpan(text: part.text.substring(start, match.start)));
      start = match.end;
      final instance = shown.instances[match[0]];
      if (instance == null) continue;
      final block = library?.blockById(instance.blockId);
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: UiBlockPill(
            label:
                block?.title ??
                instance.temp?.title ??
                instance.translation?.source ??
                context.l10n.blocks_tempLabel,
            disabled: !instance.enabled,
            color: promptBlockColorFromString(
              block?.color ?? instance.temp?.color ?? '#FF569FE5',
            ),
          ),
        ),
      );
    }
    spans.add(TextSpan(text: part.text.substring(start)));
    return Text.rich(
      TextSpan(children: spans),
      style: UiText.sans(13, color: context.ui.ink, height: 1.65),
    );
  }
}
