import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../../widgets/common/app_toast.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_text.dart';
import 'creator_sequence_controller.dart';
import 'gen_contract.dart';
import 'gen_generate.dart';
import 'gen_page.dart';
import 'gen_parts.dart' show GenIb;

const _repeat =
    'M16 2l3.5 3.5L16 9M19.5 5.5H8a5 5 0 0 0-5 5v1M8 22l-3.5-3.5L8 15M4.5 18.5H16a5 5 0 0 0 5-5v-1';

class CreatorBar extends StatefulWidget {
  const CreatorBar({
    super.key,
    required this.unitCost,
    this.oneTimeCost = 0,
    required this.open,
  });
  final int unitCost;
  final int oneTimeCost;
  final Future<CreatorSession?> Function(
    CreatorPlan plan,
    bool Function() alive,
  )
  open;
  @override
  State<CreatorBar> createState() => _CreatorBarState();
}

class _CreatorBarState extends State<CreatorBar> {
  final _controller = CreatorSequenceController();
  final _numbers = [
    for (final value in [20, 30, 5]) TextEditingController(text: '$value'),
  ];
  UiPopoverAnchor? _anchor;
  bool _opening = false;
  String? _reported;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
  }

  void _changed() {
    if (!mounted) return;
    final c = _controller;
    if (c.error != null && c.error != _reported) {
      AppToast.error(context, c.error!);
    }
    _reported = c.error;
    if (!c.running && c.done == c.plan.count) {
      AppToast.success(context, context.l10n.creatorFinished(c.done));
    }
    setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    _controller.dispose();
    for (final n in _numbers) {
      n.dispose();
    }
    super.dispose();
  }

  CreatorPlan get _plan => CreatorPlan(
    count: int.tryParse(_numbers[0].text) ?? 0,
    delay: int.tryParse(_numbers[1].text) ?? 0,
    spread: int.tryParse(_numbers[2].text) ?? -1,
  );

  Future<void> _start() async {
    final plan = _plan;
    if (_opening || _controller.running || !plan.valid || widget.unitCost < 0) {
      return;
    }
    setState(() {
      _opening = true;
      _anchor = null;
    });
    try {
      final session = await widget.open(plan, () => mounted);
      if (session == null) return;
      if (!mounted) {
        session.close();
        return;
      }
      _controller.start(plan, session);
    } catch (e) {
      if (mounted) {
        AppToast.error(context, e is StateError ? e.message : e.toString());
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  void _open() {
    final box = context.findRenderObject()! as RenderBox;
    setState(
      () => _anchor = UiPopoverAnchor(
        box.localToGlobal(Offset(box.size.width, -10)),
        alignRight: true,
        alignBottom: true,
      ),
    );
  }

  Widget _live() {
    final l = context.l10n, c = context.ui, s = _controller;
    final status = s.paused
        ? (s.retrySave ? l.creatorRetrySave : l.creatorPaused)
        : s.submitting
        ? (s.retrySave ? l.creatorRetrySave : l.generation_generating)
        : l.creatorNext(s.seconds);
    final label = Text(
      status,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: UiText.sans(12, color: s.error != null ? c.error : c.muted),
    );
    return SizedBox(
      height: 40,
      child: Row(
        key: const Key('creator-sequence-live'),
        spacing: 7,
        children: [
          UiGlyph(_repeat, color: c.muted, size: 17),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 6,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  spacing: 5,
                  children: [
                    Flexible(
                      child: Text(
                        l.creatorProgress(s.done, s.plan.count),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          12.5,
                          color: c.ink,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Flexible(
                      child: s.error == null
                          ? label
                          : Tooltip(message: s.error!, child: label),
                    ),
                  ],
                ),
                Container(
                  height: 3,
                  alignment: Alignment.centerLeft,
                  color: c.strong,
                  child: FractionallySizedBox(
                    widthFactor: s.done / s.plan.count,
                    child: ColoredBox(
                      color: s.paused ? c.muted : c.accent,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ],
            ),
          ),
          GenIb(
            size: 30,
            key: const Key('creator-pause'),
            glyph: s.paused ? UiGlyphs.play : UiGlyphs.pause,
            tooltip: s.paused
                ? (s.retrySave ? l.creatorRetrySave : l.explore_resume)
                : l.explore_pause,
            onTap: s.togglePause,
          ),
          GenIb(
            size: 30,
            key: const Key('creator-stop'),
            glyph: UiGlyphs.stop,
            tooltip: l.explore_stop,
            onTap: s.stop,
          ),
        ],
      ),
    );
  }

  Widget _line(int index, String label, String unit) {
    final c = context.ui;
    final field = _numbers[index];
    final min = index == 2 ? 0 : 1;
    final value = int.tryParse(field.text) ?? min;
    Widget adjust(int delta) => GenIb(
      size: 30,
      key: ValueKey('creator-$index-$delta'),
      glyph: delta > 0 ? UiGlyphs.plus : UiGlyphs.minus,
      tooltip: '$label ${delta > 0 ? '+' : '−'}',
      glyphSize: 14,
      onTap: value + delta < min || value + delta > 999
          ? null
          : () {
              setState(() => field.text = '${value + delta}');
            },
    );
    return SizedBox(
      height: 44,
      child: Row(
        spacing: 10,
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              style: UiText.sans(13, color: c.ink),
            ),
          ),
          Container(
            width: 146,
            height: 32,
            decoration: BoxDecoration(
              color: c.control,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: c.border),
            ),
            child: Row(
              children: [
                adjust(-1),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (index == 2)
                        Text('±', style: UiText.mono(12, color: c.muted)),
                      SizedBox(
                        width: 38,
                        child: TextField(
                          key: ValueKey('creator-field-$index'),
                          controller: field,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(3),
                          ],
                          keyboardType: TextInputType.number,
                          style: UiText.mono(13, color: c.ink),
                          cursorColor: c.accent,
                          cursorHeight: 14,
                          textAlign: TextAlign.center,
                          decoration: uiBareDecoration(),
                          onChanged: (_) => setState(() {}),
                          onTap: () => field.selection = TextSelection(
                            baseOffset: 0,
                            extentOffset: field.text.length,
                          ),
                          onSubmitted: (_) => _start(),
                        ),
                      ),
                      Text(unit, style: UiText.sans(11.5, color: c.muted)),
                    ],
                  ),
                ),
                adjust(1),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _panel(BuildContext context, GenGenerateData data) {
    final l = context.l10n, c = context.ui, plan = _plan;
    final wait = plan.spread == 0
        ? '${plan.delay}'
        : '${plan.delay - plan.spread}–${plan.delay + plan.spread}';
    final invalid = plan.spread >= plan.delay && plan.delay > 0;
    final hint = invalid
        ? l.creatorInvalid
        : !plan.valid
        ? l.generation_requestCostInvalid
        : plan.count == 1
        ? l.creatorNoWait
        : l.creatorWait(wait);
    final ready =
        data.state == GenRunState.ready && plan.valid && widget.unitCost >= 0;
    return Material(
      color: Colors.transparent,
      child: Container(
        key: const Key('creator-sequence-options'),
        width: 324,
        padding: const EdgeInsets.fromLTRB(15, 11, 15, 15),
        decoration: BoxDecoration(
          color: c.panel,
          border: Border.all(color: c.border),
          borderRadius: BorderRadius.circular(11),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: c.dark ? 0.32 : .14),
              blurRadius: 22,
              offset: const Offset(0, 7),
            ),
          ],
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                spacing: 9,
                children: [
                  Expanded(
                    child: Row(
                      spacing: 8,
                      children: [
                        Flexible(
                          child: Text(
                            l.creatorTitle,
                            style: UiText.sans(
                              15,
                              weight: FontWeight.w600,
                              color: c.ink,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          l.creatorOne,
                          style: UiText.sans(11.5, color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  GenIb(
                    size: 30,
                    glyph: UiGlyphs.close,
                    tooltip: l.common_close,
                    onTap: () => setState(() => _anchor = null),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _line(0, l.creatorCount, l.creatorImageUnit),
              _line(1, l.creatorDelay, l.creatorSeconds),
              _line(2, l.creatorSpread, l.creatorSeconds),
              const SizedBox(height: 9),
              ColoredBox(color: c.line, child: const SizedBox(height: 1)),
              const SizedBox(height: 12),
              Row(
                spacing: 7,
                children: [
                  UiGlyph(UiGlyphs.clock, size: 14, color: c.muted),
                  Expanded(
                    child: Text(
                      hint,
                      style: UiText.sans(
                        12,
                        color: plan.valid ? c.muted : c.error,
                      ),
                    ),
                  ),
                ],
              ),
              if (widget.unitCost > 0 && plan.valid)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    l.creatorBudget(
                      widget.unitCost +
                          (plan.count - 1) *
                              (widget.unitCost - widget.oneTimeCost),
                    ),
                    style: UiText.sans(12, color: c.muted),
                  ),
                ),
              const SizedBox(height: 12),
              Tooltip(
                message: data.blocked ?? l.creatorHint,
                child: UiPressable(
                  key: const Key('creator-start'),
                  onTap: ready ? () => unawaited(_start()) : null,
                  builder: (context, hover) => Container(
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: ready
                          ? c.ink.withValues(alpha: hover ? 0.88 : 1)
                          : c.control,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 6,
                      children: [
                        UiGlyph(
                          UiGlyphs.play,
                          filled: true,
                          size: 14,
                          color: ready ? c.bg : c.faint,
                        ),
                        Text(
                          l.creatorStart,
                          style: UiText.sans(
                            13,
                            weight: FontWeight.w600,
                            color: ready ? c.bg : c.faint,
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = GenScope.of(context, GenAspect.generate).data.generate;
    if (_controller.running) return _live();
    return UiPopover(
      anchor: _anchor,
      onDismiss: () => setState(() => _anchor = null),
      builder: (ctx) => _panel(ctx, g),
      child: Row(
        spacing: 7,
        children: [
          const Expanded(child: GenGenerateButton()),
          GenIb(
            size: 30,
            key: const Key('creator-sequence-trigger'),
            glyph: _repeat,
            glyphSize: 18,
            tooltip: g.blocked ?? context.l10n.creatorTitle,
            onTap: g.state == GenRunState.ready && !_opening ? _open : null,
          ),
        ],
      ),
    );
  }
}
