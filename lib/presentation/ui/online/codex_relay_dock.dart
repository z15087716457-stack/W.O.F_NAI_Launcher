import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_text.dart';
import 'codex_contract.dart';
import 'online_contract.dart';

/// 底部「Tag 中转站（拼串工作台）」：严格对齐原型——
/// 收起时完全隐藏不占空间（由顶部工具栏中转站图标 + 角标开关）；
/// 展开时 256px 三栏布局：
///   左列（250px）：紧凑胶囊素材芯片池（含「负」直入按钮）
///   中列（弹性）：多方案加权拼串轨道（支持逐条 ±0.05 调权、去重、清空）
///   右列（290px）：多行可复制输出预览 + NAI/SD/纯词 + 追加到生图 / 复制 / 存积木
class CodexRelayDock extends StatefulWidget {
  const CodexRelayDock({
    super.key,
    required this.relay,
    required this.actions,
  });

  final CodexUiRelay relay;
  final CodexActions actions;

  @override
  State<CodexRelayDock> createState() => _CodexRelayDockState();
}

class _CodexRelayDockState extends State<CodexRelayDock> {
  bool _creatingPlan = false;
  final _planCtrl = TextEditingController();

  @override
  void dispose() {
    _planCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;
    final relay = widget.relay;
    final a = widget.actions;

    // 对齐原型：收起时彻底隐藏，不常驻底部占视野
    if (!relay.open) return const SizedBox.shrink();

    final activePlan = relay.activePlan;
    final posCount = activePlan?.positive.length ?? 0;
    final negCount = activePlan?.negative.length ?? 0;
    final blocks = activePlan?.blocksFor(relay.channel) ?? const [];
    final compiled = relay.activeCompiled;

    return Container(
      key: const Key('codex-relay-dock'),
      height: 256,
      decoration: BoxDecoration(
        color: c.panel,
        border: Border(top: BorderSide(color: c.line)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: c.dark ? .26 : .10),
            blurRadius: 24,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 顶栏 38px：标题 + 方案标签 + 新方案 + 正负通道切换 + 关闭
          Container(
            height: 38,
            padding: const EdgeInsets.fromLTRB(14, 0, 10, 0),
            decoration: BoxDecoration(
              color: c.raised,
              border: Border(bottom: BorderSide(color: c.line)),
            ),
            child: Row(
              spacing: 8,
              children: [
                UiGlyph(UiGlyphs.inbox, size: 15, color: c.evo),
                Text(
                  l10n.codex_relayTitle,
                  style: UiText.sans(13, weight: FontWeight.w700, color: c.ink),
                ),
                const UiVSep(),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 4,
                      children: [
                        for (final plan in relay.plans)
                          _PlanTab(
                            plan: plan,
                            active: plan.id == relay.activePlanId,
                            canDelete: relay.plans.length > 1,
                            onSelect: () => a.onSelectRelayPlan(plan.id),
                            onDelete: () => a.onDeleteRelayPlan(plan.id),
                          ),
                        if (_creatingPlan)
                          Container(
                            width: 112,
                            height: 22,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            alignment: Alignment.centerLeft,
                            decoration: BoxDecoration(
                              color: c.panel,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(color: c.accent),
                            ),
                            child: TextField(
                              controller: _planCtrl,
                              autofocus: true,
                              style: UiText.sans(11.5, color: c.ink),
                              decoration: uiBareDecoration(
                                hintText: l10n.codex_relayPlanHint,
                                hintStyle: UiText.sans(11, color: c.faint),
                              ),
                              onSubmitted: (v) {
                                final text = v.trim();
                                setState(() {
                                  _creatingPlan = false;
                                  _planCtrl.clear();
                                });
                                if (text.isNotEmpty) a.onCreateRelayPlan(text);
                              },
                            ),
                          )
                        else
                          UiBtn(
                            size: UiBtnSize.small,
                            tone: UiBtnTone.ghost,
                            onTap: () => setState(() => _creatingPlan = true),
                            children: [
                              const UiGlyph(UiGlyphs.plus, size: 11),
                              Text(l10n.codex_relayNewPlan),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
                UiSeg<CodexUiChannel>(
                  values: CodexUiChannel.values,
                  selected: relay.channel,
                  labelOf: (ch) => ch == CodexUiChannel.positive
                      ? '${l10n.codex_relayPositive} ($posCount)'
                      : '${l10n.codex_relayNegative} ($negCount)',
                  onChanged: a.onRelayChannelChanged,
                ),
                UiIconBox(
                  glyph: UiGlyphs.close,
                  size: 26,
                  glyphSize: 14,
                  onTap: () => a.onToggleRelay(false),
                ),
              ],
            ),
          ),
          // 三栏主体：250px 素材池 | 弹性权重拼装区 | 290px 多行输出与生图直连
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 760;
                final poolW = narrow ? 190.0 : 250.0;
                final outW = narrow ? 230.0 : 290.0;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 左列：紧凑素材芯片池
                    Container(
                      width: poolW,
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                      decoration: BoxDecoration(
                        border: Border(right: BorderSide(color: c.line)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 6,
                        children: [
                          Row(
                            spacing: 6,
                            children: [
                              Text(
                                '${l10n.codex_relayPool}（${relay.pool.length}）',
                                style: UiText.sans(
                                  11,
                                  weight: FontWeight.w600,
                                  color: c.muted,
                                ),
                              ),
                              if (!narrow)
                                Expanded(
                                  child: Text(
                                    l10n.codex_relayPoolHint,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: UiText.sans(11, color: c.faint),
                                  ),
                                )
                              else
                                const Spacer(),
                              if (relay.pool.isNotEmpty)
                                UiPressable(
                                  onTap: a.onClearRelayPool,
                                  builder: (context, hover) => Text(
                                    l10n.codex_relayClear,
                                    style: UiText.sans(
                                      11,
                                      color: hover ? c.error : c.faint,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          Expanded(
                            child: relay.pool.isEmpty
                                ? Text(
                                    l10n.codex_relayPoolEmpty,
                                    style: UiText.sans(
                                      11,
                                      color: c.faint,
                                      height: 1.5,
                                    ),
                                  )
                                : SingleChildScrollView(
                                    child: Wrap(
                                      spacing: 5,
                                      runSpacing: 5,
                                      children: [
                                        for (final item in relay.pool)
                                          _PoolChip(
                                            item: item,
                                            negLabel: l10n.codex_relayNegShort,
                                            onAdd: () =>
                                                a.onAddPoolItemToPlan(item.id),
                                            onAddNegative: item.hasNegative &&
                                                    a.onAddPoolItemToNegativePlan !=
                                                        null
                                                ? () => a
                                                    .onAddPoolItemToNegativePlan!(
                                                    item.id,
                                                  )
                                                : null,
                                            onRemove: () => a
                                                .onRemoveFromRelayPool(item.id),
                                          ),
                                      ],
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ),
                    // 中列：实时权重拼装区
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                        decoration: BoxDecoration(
                          border: Border(right: BorderSide(color: c.line)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 6,
                          children: [
                            Row(
                              spacing: 6,
                              children: [
                                Text(
                                  '${l10n.codex_relayComposer}（${blocks.length}）',
                                  style: UiText.sans(
                                    11,
                                    weight: FontWeight.w600,
                                    color: c.muted,
                                  ),
                                ),
                                const Spacer(),
                                if (blocks.length > 1)
                                  UiPressable(
                                    onTap: a.onDeduplicateRelay,
                                    builder: (context, hover) => Text(
                                      l10n.codex_relayDedup,
                                      style: UiText.sans(
                                        11,
                                        color: hover ? c.ink : c.muted,
                                      ),
                                    ),
                                  ),
                                if (blocks.isNotEmpty)
                                  UiPressable(
                                    onTap: a.onClearRelayChannel,
                                    builder: (context, hover) => Text(
                                      l10n.codex_relayClear,
                                      style: UiText.sans(
                                        11,
                                        color: hover ? c.error : c.faint,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            Expanded(
                              child: blocks.isEmpty
                                  ? Text(
                                      l10n.codex_relayComposerEmpty,
                                      style: UiText.sans(
                                        11,
                                        color: c.faint,
                                        height: 1.5,
                                      ),
                                    )
                                  : SingleChildScrollView(
                                      child: Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          for (var i = 0; i < blocks.length; i++)
                                            _WeightBlockChip(
                                              block: blocks[i],
                                              canLeft: i > 0,
                                              canRight: i < blocks.length - 1,
                                              onStep: (d) => a.onStepRelayWeight(
                                                blocks[i].id,
                                                d,
                                              ),
                                              onMove: (d) => a.onMoveRelayBlock(
                                                blocks[i].id,
                                                d,
                                              ),
                                              onRemove: () =>
                                                  a.onRemoveRelayBlock(
                                                    blocks[i].id,
                                                  ),
                                            ),
                                        ],
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // 右列：多行输出预览 + NAI/SD/纯词 + 生图直连
                    Container(
                      width: outW,
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 6,
                        children: [
                          Row(
                            spacing: 6,
                            children: [
                              Text(
                                l10n.codex_relayOutputTitle,
                                style: UiText.sans(
                                  11,
                                  weight: FontWeight.w600,
                                  color: c.muted,
                                ),
                              ),
                              const Spacer(),
                              UiSeg<CodexUiFormat>(
                                values: CodexUiFormat.values,
                                selected: relay.format,
                                labelOf: (f) => switch (f) {
                                  CodexUiFormat.nai => 'NAI',
                                  CodexUiFormat.sd => 'SD',
                                  CodexUiFormat.plain => l10n.codex_relayPlain,
                                },
                                onChanged: a.onRelayFormatChanged,
                              ),
                            ],
                          ),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: c.raised,
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(color: c.line),
                              ),
                              child: SingleChildScrollView(
                                child: SelectableText(
                                  compiled.isNotEmpty
                                      ? compiled
                                      : l10n.codex_relayOutputEmpty,
                                  style: UiText.mono(
                                    11.5,
                                    color: compiled.isNotEmpty
                                        ? c.ink
                                        : c.faint,
                                    height: 1.55,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Row(
                            spacing: 5,
                            children: [
                              Expanded(
                                child: Tooltip(
                                  message: l10n.codex_relaySendGen,
                                  child: UiBtn(
                                    size: UiBtnSize.small,
                                    tone: UiBtnTone.primary,
                                    expand: true,
                                    onTap: relay.compiledPositive.isEmpty &&
                                            relay.compiledNegative.isEmpty
                                        ? null
                                        : () =>
                                            a.onSendRelay(OnlineSendMode.append),
                                    children: [
                                      const UiGlyph(UiGlyphs.send, size: 12),
                                      Flexible(
                                        child: Text(
                                          l10n.codex_relayAppendGen,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              UiBtn(
                                size: UiBtnSize.small,
                                onTap: compiled.isEmpty
                                    ? null
                                    : () => a.onCopyText(compiled),
                                children: [
                                  const UiGlyph(UiGlyphs.copy, size: 12),
                                  Text(l10n.common_copy),
                                ],
                              ),
                              UiBtn(
                                size: UiBtnSize.small,
                                onTap: relay.compiledPositive.isEmpty
                                    ? null
                                    : () => a.onSaveRelayAsBlock(
                                        activePlan?.name ??
                                            l10n.codex_relayTitle,
                                      ),
                                children: [Text(l10n.codex_relaySaveBlock)],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PoolChip extends StatelessWidget {
  const _PoolChip({
    required this.item,
    required this.negLabel,
    required this.onAdd,
    required this.onRemove,
    this.onAddNegative,
  });

  final CodexUiRelayPoolItem item;
  final String negLabel;
  final VoidCallback onAdd;
  final VoidCallback? onAddNegative;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return UiPressable(
      onTap: onAdd,
      builder: (context, hover) => Container(
        height: 27,
        padding: const EdgeInsets.fromLTRB(5, 0, 4, 0),
        decoration: BoxDecoration(
          color: c.raised,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: hover ? c.accent : c.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            if (item.thumb != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Image(
                  image: item.thumb!,
                  width: 16,
                  height: 16,
                  fit: BoxFit.cover,
                ),
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 128),
              child: Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(11.5, color: c.ink),
              ),
            ),
            if (onAddNegative != null)
              GestureDetector(
                onTap: onAddNegative,
                child: Container(
                  height: 18,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.weightNeg,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    negLabel,
                    style: UiText.sans(
                      10,
                      weight: FontWeight.w600,
                      color: c.weightNegInk,
                    ),
                  ),
                ),
              ),
            GestureDetector(
              onTap: onRemove,
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: UiGlyph(UiGlyphs.close, size: 10, color: c.faint),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlanTab extends StatelessWidget {
  const _PlanTab({
    required this.plan,
    required this.active,
    required this.canDelete,
    required this.onSelect,
    required this.onDelete,
  });

  final CodexUiRelayPlan plan;
  final bool active;
  final bool canDelete;
  final VoidCallback onSelect;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return UiPressable(
      onTap: onSelect,
      builder: (context, hover) => Container(
        height: 22,
        padding: EdgeInsets.only(left: 7, right: canDelete ? 4 : 7),
        decoration: BoxDecoration(
          color: active
              ? c.accent.withValues(alpha: .11)
              : (hover ? c.hover : Colors.transparent),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: active
                ? c.accent.withValues(alpha: .6)
                : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Text(
              plan.name,
              style: UiText.sans(
                11,
                weight: active ? FontWeight.w600 : FontWeight.w400,
                color: active ? c.accent : c.muted,
              ),
            ),
            if (canDelete)
              GestureDetector(
                onTap: onDelete,
                child: UiGlyph(UiGlyphs.close, size: 10, color: c.faint),
              ),
          ],
        ),
      ),
    );
  }
}

class _WeightBlockChip extends StatelessWidget {
  const _WeightBlockChip({
    required this.block,
    required this.canLeft,
    required this.canRight,
    required this.onStep,
    required this.onMove,
    required this.onRemove,
  });

  final CodexUiRelayBlock block;
  final bool canLeft;
  final bool canRight;
  final ValueChanged<double> onStep;
  final ValueChanged<int> onMove;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final (bg, fg, border) = block.weight < 0
        ? (c.weightNeg, c.weightNegInk, c.weightNegInk.withValues(alpha: .35))
        : block.weight > 1.001
        ? (c.weightUp, c.weightUpInk, c.weightUpInk.withValues(alpha: .35))
        : block.weight < 0.999
        ? (c.weightDown, c.weightDownInk, c.weightDownInk.withValues(alpha: .35))
        : (c.raised, c.ink, c.line);

    return Tooltip(
      message: block.tag,
      child: Container(
        height: 28,
        padding: const EdgeInsets.fromLTRB(8, 0, 5, 0),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 155),
              child: Text(
                block.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiText.mono(11.5, weight: FontWeight.w500, color: fg),
              ),
            ),
            Text(
              block.weight.toStringAsFixed(2),
              style: UiText.mono(
                11,
                weight: FontWeight.w600,
                color: fg.withValues(alpha: .85),
              ),
            ),
            _MiniStepBtn(
              text: '−',
              fg: fg,
              onTap: () => onStep(-0.05),
            ),
            _MiniStepBtn(
              text: '+',
              fg: fg,
              onTap: () => onStep(0.05),
            ),
            if (canLeft)
              _MiniStepBtn(
                text: '‹',
                fg: fg.withValues(alpha: .7),
                onTap: () => onMove(-1),
              ),
            if (canRight)
              _MiniStepBtn(
                text: '›',
                fg: fg.withValues(alpha: .7),
                onTap: () => onMove(1),
              ),
            _MiniStepBtn(
              text: '×',
              fg: fg.withValues(alpha: .75),
              onTap: onRemove,
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniStepBtn extends StatelessWidget {
  const _MiniStepBtn({
    required this.text,
    required this.fg,
    required this.onTap,
  });

  final String text;
  final Color fg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return UiPressable(
      onTap: onTap,
      builder: (context, hover) => Container(
        width: 18,
        height: 18,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: hover ? Colors.grey.withValues(alpha: .22) : null,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          text,
          style: UiText.sans(12, weight: FontWeight.w700, color: fg),
        ),
      ),
    );
  }
}
