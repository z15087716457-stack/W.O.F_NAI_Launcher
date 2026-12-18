import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../kit/ui_battery.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_text.dart';
import '../kit/ui_tip.dart';
import 'gen_contract.dart';
import 'gen_format.dart';
import 'gen_page.dart';
import 'gen_parts.dart';

/// 左栏顶栏（原型 `.lh`）：最小 37 高、对称内边距 8 / 4、下边线。
/// 左：模型胶囊（点模型名弹菜单，点 Anime / Furry 切模式）；右：额度胶囊。
/// 左栏折叠改由右边缘向左拖过阈值触发，顶栏留出完整空间给双胶囊并排。
class GenHeader extends StatefulWidget {
  const GenHeader({super.key});

  @override
  State<GenHeader> createState() => _GenHeaderState();
}

class _GenHeaderState extends State<GenHeader> {
  final _headerKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      key: const Key('gen-header'),
      constraints: const BoxConstraints(minHeight: 37),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: KeyedSubtree(
        key: _headerKey,
        child: WindowHeaderDragSurface(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: 4,
                spacing: 6,
                children: [
                  const _ModelCapsule(),
                  _QuotaCapsule(leftBoundaryKey: _headerKey),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 胶囊外框（原型 `.cap`）：28 高、1px `--capb` 描边、圆角 8、窗口底、12 号字。
class _Capsule extends StatelessWidget {
  const _Capsule({super.key, required this.children, this.fillColor});
  final Color? fillColor;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      height: 28,
      decoration: BoxDecoration(
        color: fillColor ?? c.bg,
        border: Border.all(color: GenFormat.capsuleBorder(c)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: DefaultTextStyle.merge(
        style: UiText.sans(12, color: c.ink),
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

/// 胶囊里的竖分隔（原型 `.vs`）：1 × 16，比描边略深。
class _Vs extends StatelessWidget {
  const _Vs();

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      width: 1,
      height: 16,
      color: Color.lerp(GenFormat.capsuleBorder(c), Colors.black, .1),
    );
  }
}

class _ModelCapsule extends StatelessWidget {
  const _ModelCapsule();

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final scope = GenScope.of(context, GenAspect.header);
    final data = scope.data;
    final furry = data.furry;
    final open = scope.controller.popoverTag == #model;
    return _Capsule(
      key: const Key('gen-model-capsule'),
      children: [
        const SizedBox(width: 3),
        Builder(
          builder: (context) => UiPressable(
            key: const Key('gen-model'),
            onTap: () => scope.controller.openPopover(
              genBelow(context, dy: 6),
              (_) => const GenModelMenu(),
              tag: #model,
            ),
            builder: (context, hover) => Container(
              height: 22,
              margin: const EdgeInsets.only(right: 3),
              padding: const EdgeInsets.only(left: 7, right: 4),
              decoration: BoxDecoration(
                color: hover || open ? Color.lerp(c.ink, c.bg, .14) : c.ink,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                spacing: 5,
                children: [
                  // 素材是纯黑剪影，按反色内胆底色着色。
                  GenNaiIcon('novelai-icon.svg', size: 13, color: c.bg),
                  Text(
                    data.currentModel.name,
                    style: UiText.sans(
                      12,
                      weight: FontWeight.w700,
                      color: c.bg,
                    ),
                  ),
                  UiGlyph(
                    UiGlyphs.chevronDown,
                    size: 14,
                    strokeWidth: 2.4,
                    color: c.bg,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (furry != null) ...[
          if (data.turboVisible) const _TurboButton(),
          const _Vs(),
          UiPressable(
            key: const Key('gen-mode'),
            onTap: () => scope.actions.onFurryChanged(!furry),
            builder: (context, hover) {
              final mode = Row(
                spacing: 5,
                children: [
                  GenNaiIcon(
                    furry ? 'furry' : 'sakura',
                    size: 13,
                    color: hover ? c.ink : c.muted,
                  ),
                  Text(
                    furry ? 'Furry' : 'Anime',
                    style: UiText.sans(
                      12,
                      weight: FontWeight.w700,
                      color: hover ? c.ink : c.muted,
                    ),
                  ),
                ],
              );
              return Tooltip(
                message: context.l10n.gen_modeTip,
                child: Padding(
                  padding: const EdgeInsets.only(left: 10, right: 9),
                  child: SizedBox(height: 26, child: mode),
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

class _TurboButton extends StatelessWidget {
  const _TurboButton();

  @override
  Widget build(BuildContext context) {
    final scope = GenScope.of(context, GenAspect.header);
    final blockedByPrecise = scope.data.turboBlockedByPrecise;
    final enabled =
        scope.data.turbo != null &&
        !blockedByPrecise &&
        scope.actions.onTurboChanged != null;
    final active = scope.data.turbo == true;
    final c = context.ui;
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(right: 3),
      child: Tooltip(
        message: blockedByPrecise
            ? l.gen_turboBlockedByPrecise
            : !enabled
            ? l.gen_turboUnavailable
            : active
            ? l.gen_turboDisable
            : l.gen_turboEnable,
        child: Semantics(
          button: true,
          enabled: enabled,
          toggled: active,
          label: 'Turbo (Medium Effort)',
          child: UiPressable(
            key: const Key('gen-turbo'),
            onTap: enabled
                ? () => scope.actions.onTurboChanged!(!active)
                : null,
            builder: (context, hover) => Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: active
                    ? c.warnBg
                    : hover && enabled
                    ? c.hover
                    : c.control,
                borderRadius: BorderRadius.circular(6),
              ),
              alignment: Alignment.center,
              child: UiGlyph(
                active ? UiGlyphs.bolt : UiGlyphs.boltOff,
                size: 14,
                color: active
                    ? c.warn
                    : enabled
                    ? c.muted
                    : c.faint,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuotaCapsule extends StatelessWidget {
  const _QuotaCapsule({this.leftBoundaryKey});
  final GlobalKey? leftBoundaryKey;

  @override
  Widget build(BuildContext context) {
    final scope = GenScope.of(context, GenAspect.header);
    return GenQuotaCapsule(
      quota: scope.data.quota,
      cost: GenScope.of(context, GenAspect.generate).data.generate.cost,
      steps: GenScope.of(context, GenAspect.params).data.params.steps,
      onRefresh: scope.actions.onOpenQuota,
      onSettings: scope.actions.onOpenQuotaSettings,
      onDismissLowNotice: scope.actions.onDismissLowNotice,
      minLeftBoundaryKey: leftBoundaryKey,
    );
  }
}

/// Both canvases display the same account but quote their own next request.
class GenQuotaCapsule extends StatefulWidget {
  const GenQuotaCapsule({
    super.key,
    required this.quota,
    required this.cost,
    required this.steps,
    required this.onRefresh,
    this.onSettings,
    this.onDismissLowNotice,
    this.openRight = false,
    this.fillColor,
    this.minLeftBoundaryKey,
  });
  final GenQuota quota;
  final int? cost;
  final int steps;
  final VoidCallback onRefresh;
  final VoidCallback? onSettings, onDismissLowNotice;
  final bool openRight;
  final Color? fillColor;
  final GlobalKey? minLeftBoundaryKey;

  @override
  State<GenQuotaCapsule> createState() => _QuotaCapsuleState();
}

/// 额度胶囊：电芯 + 百分比 | Anlas。悬停 300ms 展开额度卡（可移入卡片操作），
/// 移开 160ms 后收起；常规刚跌破提醒阈值时在胶囊下方轻提示一次。
class _QuotaCapsuleState extends State<GenQuotaCapsule>
    with SingleTickerProviderStateMixin {
  var _card = false;
  var _overCapsule = false;
  var _overCard = false;
  Timer? _open;
  Timer? _close;
  Timer? _notice;
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  var _pulses = 0;
  bool? _wasCritical;

  @override
  void initState() {
    super.initState();
    _pulse.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _pulse.reverse();
      } else if (status == AnimationStatus.dismissed && --_pulses > 0) {
        _pulse.forward();
      }
    });
  }

  @override
  void dispose() {
    _open?.cancel();
    _close?.cancel();
    _notice?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  void _hover(bool capsule, bool inside) {
    if (capsule) {
      _overCapsule = inside;
    } else {
      _overCard = inside;
    }
    if (_overCapsule || _overCard) {
      _close?.cancel();
      if (!_card) {
        _open?.cancel();
        _open = Timer(const Duration(milliseconds: 300), () {
          if (!mounted) return;
          setState(() => _card = true);
          widget.onDismissLowNotice?.call();
        });
      }
    } else {
      _open?.cancel();
      _close?.cancel();
      _close = Timer(const Duration(milliseconds: 160), () {
        if (mounted && _card) setState(() => _card = false);
      });
    }
  }

  void _syncCritical(bool critical) {
    if (_wasCritical == false && critical) {
      final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (!reduce) {
        _pulses = 3;
        _pulse.forward(from: 0);
      }
    }
    _wasCritical = critical;
  }

  void _syncNotice(GenQuota q) {
    if (q.lowNotice == null) {
      _notice?.cancel();
      _notice = null;
      return;
    }
    _notice ??= Timer(const Duration(seconds: 8), () {
      _notice = null;
      widget.onDismissLowNotice?.call();
    });
  }

  static const _cardWidth = 304.0;
  static const _edgeMargin = 8.0;

  ({Alignment target, Alignment follower, double dx}) _resolvePlacement({
    required bool preferRight,
    required double popoverWidth,
  }) {
    final box = context.findRenderObject();
    final overlayObj = Overlay.maybeOf(context)?.context.findRenderObject();
    var openRight = preferRight;
    var dx = 0.0;
    if (box is RenderBox &&
        box.hasSize &&
        overlayObj is RenderBox &&
        overlayObj.hasSize) {
      final capsuleLeft = overlayObj
          .globalToLocal(box.localToGlobal(Offset.zero))
          .dx;
      final capsuleRight = overlayObj
          .globalToLocal(box.localToGlobal(box.size.bottomRight(Offset.zero)))
          .dx;
      final viewportW = overlayObj.size.width;
      var minLeft = _edgeMargin;
      final boundaryObj = widget.minLeftBoundaryKey?.currentContext
          ?.findRenderObject();
      if (boundaryObj is RenderBox && boundaryObj.hasSize) {
        final headerLeft = overlayObj
            .globalToLocal(boundaryObj.localToGlobal(Offset.zero))
            .dx;
        minLeft = math.max(minLeft, headerLeft + _edgeMargin);
      }
      final maxRight = viewportW - _edgeMargin;
      final fitsRight = capsuleLeft + popoverWidth <= maxRight;
      final fitsLeft = capsuleRight - popoverWidth >= minLeft;
      if (openRight) {
        if (!fitsRight && fitsLeft) openRight = false;
      } else {
        if (!fitsLeft && fitsRight) openRight = true;
      }
      final rawLeft = openRight ? capsuleLeft : capsuleRight - popoverWidth;
      final clampedLeft = rawLeft.clamp(
        _edgeMargin,
        math.max(_edgeMargin, maxRight - popoverWidth),
      );
      dx = clampedLeft - rawLeft;
    }
    return (
      target: openRight ? Alignment.bottomLeft : Alignment.bottomRight,
      follower: openRight ? Alignment.topLeft : Alignment.topRight,
      dx: dx,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final q = widget.quota;
    final l = context.l10n;
    final battery = q.battery;
    final showBattery = q.showsBattery;
    final cellStyle = q.batteryStyle == GenBatteryStyle.cell;
    final exhausted = battery?.exhausted ?? false;
    final critical =
        showBattery &&
        battery != null &&
        !battery.exhausted &&
        !battery.usingReserve &&
        battery.active < 5;
    _syncCritical(critical);
    _syncNotice(q);
    final balance = q.anlas == null
        ? l.gen_balanceUnknown
        : GenFormat.thousands(q.anlas!);
    final anlasColor = exhausted && q.batteryApplies ? c.amber : c.ink;
    final capsule = UiPressable(
      key: const Key('gen-quota'),
      onTap: widget.onRefresh,
      builder: (context, hover) => _Capsule(
        fillColor: widget.fillColor,
        children: [
          if (showBattery) ...[
            AnimatedBuilder(
              animation: _pulse,
              builder: (context, child) => Container(
                key: const Key('gen-quota-battery'),
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: Color.lerp(
                    hover || _card ? c.hover : null,
                    c.error.withValues(alpha: .14),
                    _pulse.value,
                  ),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: child,
              ),
              child: Row(
                spacing: 5,
                children: [
                  if (cellStyle)
                    UiBatteryGlyph(battery: battery!, sheen: _card),
                  _CapsulePercent(battery: battery!),
                  if (exhausted)
                    Container(
                      height: 16,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.amber.withValues(alpha: .14),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        l.battery_billed,
                        style: UiText.sans(
                          10,
                          weight: FontWeight.w600,
                          color: c.amber,
                          height: 1,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const _Vs(),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              spacing: 4,
              children: [
                GenNaiIcon('anlas', size: 12, color: anlasColor),
                Text(
                  balance,
                  style: UiText.mono(
                    12,
                    weight: FontWeight.w600,
                    color: anlasColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    final UiTip? tip;
    if (_card) {
      final placement = _resolvePlacement(
        preferRight: widget.openRight,
        popoverWidth: _cardWidth,
      );
      tip = UiTip(
        targetAnchor: placement.target,
        followerAnchor: placement.follower,
        anchor: Offset(placement.dx, 8),
        bare: true,
        interactive: true,
        onHover: (inside) => _hover(false, inside),
        child: GenQuotaCard(
          quota: q,
          steps: widget.steps,
          cost: widget.cost,
          onRefresh: widget.onRefresh,
          onSettings: widget.onSettings,
        ),
      );
    } else if (q.lowNotice != null && showBattery) {
      final placement = _resolvePlacement(preferRight: true, popoverWidth: 220);
      tip = UiTip(
        targetAnchor: placement.target,
        followerAnchor: placement.follower,
        anchor: Offset(placement.dx, 8),
        child: Row(
          key: const Key('gen-quota-low-notice'),
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            UiBatteryGlyph(battery: battery!, width: 16),
            Text(l.battery_lowNotice(q.lowNotice!)),
          ],
        ),
      );
    } else {
      tip = null;
    }
    return UiTipHost(
      tip: tip,
      child: MouseRegion(
        onEnter: (_) => _hover(true, true),
        onExit: (_) => _hover(true, false),
        child: Listener(
          onPointerDown: (_) {
            _open?.cancel();
            if (_card) setState(() => _card = false);
          },
          child: capsule,
        ),
      ),
    );
  }
}

/// 胶囊里的百分比：Geist Mono 数字 + 缩小变淡的 %；低于 20% 或用备用时数字跟着变色。
class _CapsulePercent extends StatelessWidget {
  const _CapsulePercent({required this.battery});
  final UiBattery battery;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final b = battery;
    final tinted = b.exhausted || b.usingReserve || b.active < 20;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: UiBatteryFormat.number(b.active),
            style: UiText.mono(
              12,
              weight: FontWeight.w600,
              letterSpacing: -.12,
              color: tinted ? b.color(c) : c.ink,
            ),
          ),
          TextSpan(
            text: '%',
            style: UiText.mono(10.5, weight: FontWeight.w500, color: c.faint),
          ),
        ],
      ),
    );
  }
}

/// 悬停额度卡（原型 `.qc`，宽 304）：大号百分比 + 状态、20 格电芯 + 备用电池、
/// 回充 / 回满 / 可出图、本次生成的扣费、Anlas 订阅与付费分段、额度设置入口。
class GenQuotaCard extends StatelessWidget {
  const GenQuotaCard({
    super.key,
    required this.quota,
    required this.steps,
    required this.cost,
    required this.onRefresh,
    this.onSettings,
  });
  final GenQuota quota;
  final int steps;
  final int? cost;
  final VoidCallback onRefresh;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    final q = quota;
    final cost = this.cost;
    final b = q.battery;
    final idle = !q.batteryApplies;
    final now = DateTime.now();
    final mutedNote = UiText.sans(11, color: c.faint);
    final sunk = Color.lerp(c.raised, c.control, .45)!;
    Widget kv(String k, Widget v, [String? s, Key? key]) => SizedBox(
      key: key,
      height: 26,
      child: Row(
        spacing: 8,
        children: [
          SizedBox(
            width: 64,
            child: Text(
              k,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UiText.sans(12, color: c.muted),
            ),
          ),
          v,
          if (s != null)
            Expanded(
              child: Text(
                s,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: mutedNote,
              ),
            ),
        ],
      ),
    );
    Text mono(String v, [Color? color]) => Text(
      v,
      style: UiText.mono(12, weight: FontWeight.w500, color: color ?? c.ink),
    );
    Widget note(String text, {required bool error}) => Container(
      margin: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: error ? c.error.withValues(alpha: .10) : sunk,
        border: error ? null : Border.all(color: c.line),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: UiGlyph(
              error ? UiGlyphs.alert : UiGlyphs.infoCircle,
              size: 14,
              color: error ? c.error : c.muted,
            ),
          ),
          Expanded(
            child: Text(
              text,
              style: UiText.sans(
                11.5,
                height: 1.5,
                color: error ? Color.lerp(c.error, c.ink, .15) : c.muted,
              ),
            ),
          ),
        ],
      ),
    );

    final rows = <Widget>[];
    if (b != null) {
      if (idle) {
        rows.add(
          kv(
            l.battery_remaining,
            mono('${UiBatteryFormat.number(b.regular)}%'),
            l.battery_remainingHint,
          ),
        );
      } else if (b.exhausted) {
        final free = b.untilFree;
        rows.add(
          kv(
            l.battery_resume,
            mono(free == null ? '—' : '≈ ${UiBatteryFormat.duration(l, free)}'),
            l.battery_resumeHint,
          ),
        );
      } else if (b.usingReserve) {
        rows
          ..add(
            kv(
              l.battery_reserveLabel,
              mono('${UiBatteryFormat.number(b.reserve)}%', c.quotaReserve),
              l.battery_reserveNoRecharge,
            ),
          )
          ..add(
            kv(
              l.battery_regularRecharge,
              mono('+${UiBatteryFormat.rate(b.perHour)}%/h'),
              b.secondsPerPercent > 0
                  ? l.battery_perPercent(
                      UiBatteryFormat.duration(
                        l,
                        Duration(seconds: b.secondsPerPercent),
                      ),
                    )
                  : null,
            ),
          );
      } else {
        final full = b.untilFull;
        rows
          ..add(
            kv(
              l.battery_rate,
              mono('+${UiBatteryFormat.rate(b.perHour)}%/h'),
              l.battery_perDay(b.perDay.toStringAsFixed(1)),
            ),
          )
          ..add(
            kv(
              l.battery_toFull,
              mono(
                b.regular >= 100
                    ? l.battery_isFull
                    : full == null
                    ? '—'
                    : UiBatteryFormat.duration(l, full),
              ),
              full == null ? null : l.battery_fullAt(_eta(now.add(full), now)),
            ),
          );
      }
      if (!idle && !b.exhausted) {
        rows.add(
          kv(
            l.battery_images,
            mono(
              l.battery_imagesValue(
                GenFormat.thousands(b.imagesLeftFor(steps: steps)),
              ),
            ),
            l.battery_imagesHint(steps),
            const Key('gen-quota-images'),
          ),
        );
      }
    }

    Widget requestValue() {
      final small = UiText.sans(11, color: c.faint);
      if (cost == null) return Text('…', style: small);
      if (cost == 0) {
        final hint = idle || b == null
            ? l.battery_noBattery
            : l.battery_costPercent(
                    UiBattery.percentPerImageFor(
                      steps: steps,
                    ).toStringAsFixed(2),
                  ) +
                  (b.usingReserve ? ' ${l.battery_reserveShort}' : '');
        return Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Text(
              l.battery_free,
              style: UiText.mono(12, weight: FontWeight.w600, color: c.ok),
            ),
            Text('· $hint', style: small),
          ],
        );
      }
      final billedByBattery = b != null && !idle && b.exhausted;
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Text(
            GenFormat.thousands(cost),
            style: UiText.mono(12, weight: FontWeight.w600, color: c.amber),
          ),
          GenNaiIcon('anlas', size: 10, color: c.amber),
          if (b != null && !idle && !billedByBattery)
            Text('· ${l.battery_overFree}', style: small),
        ],
      );
    }

    final sub = q.subscriptionAnlas;
    final buy = q.purchasedAnlas;
    final resets = q.anlasResetsAt;
    Widget legend(Color dot, String label, int value, String? side) => SizedBox(
      height: 22,
      child: Row(
        spacing: 7,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: dot,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Text(label, style: UiText.sans(11.5, color: c.muted)),
          Text(
            GenFormat.thousands(value),
            style: UiText.mono(11.5, weight: FontWeight.w500, color: c.ink),
          ),
          const Spacer(),
          if (side != null) Text(side, style: mutedNote),
        ],
      ),
    );

    return UiPopoverSurface(
      key: const Key('gen-quota-card'),
      width: 304,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 9, 8, 0),
            child: Row(
              spacing: 7,
              children: [
                Text(
                  b == null ? 'Anlas' : l.battery_title,
                  style: UiText.sans(
                    12,
                    weight: FontWeight.w600,
                    color: c.muted,
                  ),
                ),
                if (b != null) const UiMini('Opus', tone: UiMiniTone.accent),
                const Spacer(),
                Text(
                  UiBatteryFormat.updated(l, q.updatedAt, now),
                  style: mutedNote,
                ),
                Tooltip(
                  message: l.battery_refresh,
                  child: UiPressable(
                    key: const Key('gen-quota-refresh'),
                    onTap: onRefresh,
                    builder: (context, hover) => Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: hover ? c.hover : null,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: UiGlyph(
                        UiGlyphs.refresh,
                        size: 13,
                        color: c.muted,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (b != null) ...[
            Opacity(
              opacity: idle ? .4 : 1,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    UiBatteryNumber(
                      b.active,
                      color: idle
                          ? c.muted
                          : b.usingReserve
                          ? c.quotaReserve
                          : b.exhausted
                          ? c.error
                          : c.ink,
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: UiBatteryStatus(battery: b),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (idle)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
                child: UiBatteryStatus(battery: b, idle: true, size: 11.5),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: UiBatteryPack(battery: b, dim: idle),
            ),
            Opacity(
              opacity: idle ? .4 : 1,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                child: Row(
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: '${l.battery_regularLabel} '),
                          TextSpan(
                            text: '${UiBatteryFormat.number(b.regular)}%',
                            style: UiText.mono(
                              11,
                              weight: FontWeight.w500,
                              color: c.muted,
                            ),
                          ),
                          if (b.regular > 100)
                            TextSpan(
                              text:
                                  ' · ${l.battery_overflow('${UiBatteryFormat.number(b.regular - 100)}%')}',
                              style: UiText.sans(11, color: c.ok),
                            ),
                        ],
                      ),
                      style: mutedNote,
                    ),
                    const Spacer(),
                    if (b.hasReserve)
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: '${l.battery_reserveLabel} '),
                            TextSpan(
                              text: '${UiBatteryFormat.number(b.reserve)}%',
                              style: UiText.mono(
                                11,
                                weight: FontWeight.w500,
                                color: c.quotaReserve,
                              ),
                            ),
                          ],
                        ),
                        style: mutedNote,
                      )
                    else
                      Text(l.battery_reserveInactive, style: mutedNote),
                  ],
                ),
              ),
            ),
            if (b.exhausted && !idle)
              note(l.battery_exhaustedNote, error: true),
            if (idle) note(l.battery_legacyNote, error: false),
            if (rows.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: c.line)),
                ),
                child: Column(children: rows),
              ),
            Container(
              key: const Key('gen-quota-request'),
              margin: const EdgeInsets.symmetric(horizontal: 10),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: sunk,
                border: Border.all(color: c.line),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Text(
                    l.battery_thisRequest,
                    style: UiText.sans(11.5, color: c.muted),
                  ),
                  const Spacer(),
                  requestValue(),
                ],
              ),
            ),
          ],
          Container(
            margin: EdgeInsets.only(top: b == null ? 8 : 10),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            decoration: b == null
                ? null
                : BoxDecoration(
                    border: Border(top: BorderSide(color: c.line)),
                  ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 6,
                  children: [
                    if (b != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          'Anlas',
                          style: UiText.sans(12, color: c.muted),
                        ),
                      ),
                    Text(
                      q.anlas == null
                          ? l.gen_balanceUnknown
                          : GenFormat.thousands(q.anlas!),
                      style: UiText.mono(
                        17,
                        weight: FontWeight.w500,
                        letterSpacing: -.34,
                        color: c.ink,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
                if (sub != null && buy != null) ...[
                  const SizedBox(height: 8),
                  UiAnlasSplitBar(subscription: sub, purchased: buy),
                  const SizedBox(height: 6),
                  legend(
                    c.amber,
                    l.anlas_subscription,
                    sub,
                    resets == null
                        ? null
                        : l.battery_anlasResets(_monthDay(resets)),
                  ),
                  legend(
                    Color.lerp(c.control, c.amber, .4)!,
                    l.anlas_purchased,
                    buy,
                    l.battery_anlasForever,
                  ),
                ],
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.fromLTRB(14, 7, 10, 8),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.line)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l.battery_footerHint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: mutedNote,
                  ),
                ),
                if (onSettings != null)
                  UiPressable(
                    key: const Key('gen-quota-settings'),
                    onTap: onSettings,
                    builder: (context, hover) => Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 2,
                        children: [
                          Text(
                            l.battery_settings,
                            style: UiText.sans(
                              11,
                              weight: FontWeight.w500,
                              color: hover
                                  ? Color.lerp(c.accent, c.ink, .2)
                                  : c.accent,
                            ),
                          ),
                          UiGlyph(
                            UiGlyphs.chevronRight,
                            size: 12,
                            color: c.accent,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  static String _monthDay(DateTime t) => '${_two(t.month)}-${_two(t.day)}';

  static String _eta(DateTime at, DateTime now) {
    final clock = '${_two(at.hour)}:${_two(at.minute)}';
    final sameDay =
        at.year == now.year && at.month == now.month && at.day == now.day;
    return sameDay ? clock : '${_monthDay(at)} $clock';
  }
}

/// 模型菜单：“新模型 / 旧模型”两组，每项名字 + 一行说明，当前项打勾。
class GenModelMenu extends StatelessWidget {
  const GenModelMenu({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final scope = GenScope.of(context, GenAspect.header);
    final data = scope.data;
    final l = context.l10n;
    Widget header(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
      child: Text(
        t,
        style: UiText.sans(11, weight: FontWeight.w600, color: c.faint),
      ),
    );
    Widget item(GenModel m) {
      final on = m.id == (data.displayModel ?? data.model);
      return UiPressable(
        key: Key('gen-model-${m.id}'),
        onTap: () {
          scope.controller.closePopover();
          if (!on) scope.actions.onModelChanged(m.id);
        },
        builder: (context, hover) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: hover ? c.control : null,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            spacing: 10,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      m.name,
                      style: UiText.sans(
                        13,
                        weight: on ? FontWeight.w600 : FontWeight.w500,
                        color: c.ink,
                      ),
                    ),
                    if (m.description != null)
                      Text(
                        m.description!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(11.5, color: c.muted),
                      ),
                  ],
                ),
              ),
              if (on)
                UiGlyph(
                  UiGlyphs.check,
                  size: 14,
                  strokeWidth: 2.4,
                  color: c.accent,
                ),
            ],
          ),
        ),
      );
    }

    final newer = data.models.where((m) => !m.legacy).toList();
    final legacy = data.models.where((m) => m.legacy).toList();
    return UiPopoverSurface(
      width: 260,
      padding: const EdgeInsets.all(4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (newer.isNotEmpty) header(l.gen_modelsNew),
              for (final m in newer) item(m),
              if (legacy.isNotEmpty) header(l.gen_modelsLegacy),
              for (final m in legacy) item(m),
            ],
          ),
        ),
      ),
    );
  }
}
