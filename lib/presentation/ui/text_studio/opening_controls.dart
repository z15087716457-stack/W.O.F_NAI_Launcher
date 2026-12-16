import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../../l10n/app_localizations.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_text.dart';
import 'text_studio_engine_badge.dart';

const freeOpeningGlyph =
    'M2 9h10a3 3 0 1 0-3-3M4 13h15a2.5 2.5 0 1 0-2.5-2.5M3 17h10a2 2 0 1 1-2 2';

enum _Symbol {
  slate(UiGlyphs.clapperboard),
  moon('M20.6 14.4A9 9 0 0 1 9.6 3.4a9 9 0 1 0 11 11Z'),
  tower(
    'M4 21V4l10-2v19M2 21h20M14 8l6 2v11M7 7h.1m3 0h.1M7 11h.1m3 0h.1M7 15h.1m3 0h.1M9 21v-3m8-5h.1m-.1 4h.1',
  ),
  mail('M3 5H21V19H3Z M3 6L12 13L21 6'),
  key('M14 13a5.8 5.8 0 1 0-3-3L2 19v3h4v-3h3v-3h2zM16 7h.2'),
  sail('M2 20q2-2 5 0t5 0 5 0 5 0M6 17l-3-4h18l-3 4M12 13V2l7 8h-7M9 5l-5 5h5'),
  compass('M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0ZM16 8l-2 6-6 2 2-6z'),
  lamp('M4 21h16M6 18l2-9h8l2 9zM5 9l7-6 7 6M12 12v3'),
  train(
    'M5 15V6q0-3 3-3h8q3 0 3 3v9q0 3-3 3H8q-3 0-3-3zM5 11h14m-7 0V3M8 14h.5m7 0h.5M8 18l-3 4m11-4 3 4',
  ),
  coffee(
    'M3 9h14v6a5 5 0 0 1-5 5H8a5 5 0 0 1-5-5zM17 10h2a3 3 0 0 1 0 6h-2M6 3v2m4-2v2m4-2v2',
  ),
  world(UiGlyphs.globe),
  map('M3 5L9 3L15 6L21 4V19L15 21L9 18L3 20Z M9 3V18M15 6V21'),
  mountain('M2 19 9 5l5 8 3-5 5 11zM7 10l2 2 2-2'),
  radio(
    'M3 8h18v12H3zM3 8l16-6M14 11v6m3-6v6M10 14a2.5 2.5 0 1 1-5 0 2.5 2.5 0 1 1 5 0',
  ),
  shop('M3 10l2-6h14l2 6q-3 5-6 0-3 5-6 0-3 5-6 0M5 12v8h14v-8M10 20v-5h4v5'),
  spark(UiGlyphs.spark),
  clock(UiGlyphs.clock),
  heart(UiGlyphs.heart),
  actor(UiGlyphs.user),
  book(UiGlyphs.book);

  const _Symbol(this.path);
  final String path;
  String label(AppLocalizations l) => switch (this) {
    slate => l.rpIconSlate,
    moon => l.rpIconMoon,
    tower => l.rpIconTower,
    mail => l.rpIconMail,
    key => l.rpIconKey,
    sail => l.rpIconSail,
    compass => l.rpIconCompass,
    lamp => l.rpIconLamp,
    train => l.rpIconTrain,
    coffee => l.rpIconCoffee,
    world => l.rpIconWorld,
    map => l.gwMarkMap,
    mountain => l.rpIconMountain,
    radio => l.rpFilterRadio,
    shop => l.rpIconShop,
    spark => l.rpIconSpark,
    clock => l.gwMarkClock,
    heart => l.rpIconHeart,
    actor => l.gwMarkActor,
    book => l.rpIconBook,
  };
}

class OpeningIcon extends StatefulWidget {
  const OpeningIcon({
    super.key,
    required this.template,
    this.onChanged,
    this.besideRow,
  });
  final TextScenarioTemplate template;
  final ValueChanged<String>? onChanged;
  final UiPopoverAnchor Function()? besideRow;
  @override
  State<OpeningIcon> createState() => _OpeningIconState();
}

class _OpeningIconState extends State<OpeningIcon> {
  UiPopoverAnchor? anchor;
  void _open() {
    final box = context.findRenderObject()! as RenderBox;
    final target =
        widget.besideRow?.call() ??
        UiPopoverAnchor(box.localToGlobal(Offset(0, box.size.height + 6)));
    setState(() => anchor = target);
  }

  void _pick(String key) {
    setState(() => anchor = null);
    if (key != widget.template.icon) widget.onChanged!(key);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.template, c = context.ui, l = context.l10n;
    final field = widget.besideRow == null;
    final chosen = _Symbol.values.where((s) => s.name == t.icon).firstOrNull;
    final symbol =
        chosen ??
        switch (t.id) {
          'tpl_cyber_clinic' => _Symbol.tower,
          'tpl_snow_fortress' => _Symbol.mountain,
          _ => t.mode == TextStoryMode.adventure ? _Symbol.slate : _Symbol.book,
        };
    final fallback = UiGlyph(
      symbol.path,
      size: 18,
      color: c.ink.withValues(alpha: .82),
    );
    final cover = t.coverPath;
    final graphic = cover != null && chosen == null
        ? ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: Image.file(
              File(cover),
              width: 26,
              height: 30,
              fit: BoxFit.cover,
              cacheWidth: 76,
              errorBuilder: (_, _, _) => fallback,
            ),
          )
        : fallback;
    if (widget.onChanged == null) return graphic;
    return UiPopover(
      anchor: anchor,
      onDismiss: () => setState(() => anchor = null),
      builder: (context) => UiPopoverSurface(
        width: 223,
        padding: const EdgeInsets.all(8),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(5, 2, 4, 8),
                child: Text(
                  l.rpOpeningIcon,
                  style: UiText.sans(12, color: c.ink, weight: FontWeight.w600),
                ),
              ),
              Wrap(
                spacing: 3,
                runSpacing: 3,
                children: [
                  for (final item in _Symbol.values)
                    UiIconBox(
                      key: Key('opening-icon-${item.name}'),
                      glyph: item.path,
                      glyphSize: 18,
                      size: 38,
                      tooltip: item.label(l),
                      tone: item == symbol && (chosen != null || cover == null)
                          ? UiIconBoxTone.on
                          : UiIconBoxTone.plain,
                      onTap: () => _pick(item.name),
                    ),
                ],
              ),
              if (cover != null)
                UiBtn(
                  onTap: () => _pick(''),
                  tone: UiBtnTone.ghost,
                  children: [const UiGlyph(UiGlyphs.image), Text(l.wlCovers)],
                ),
            ],
          ),
        ),
      ),
      child: Tooltip(
        message: l.gwIconPick,
        child: UiPressable(
          onTap: _open,
          builder: (_, over) => Container(
            width: field ? 50 : 32,
            height: field ? 36 : 32,
            decoration: BoxDecoration(
              color: over || anchor != null
                  ? c.hover
                  : field
                  ? c.control
                  : null,
              borderRadius: BorderRadius.circular(7),
              border: field ? Border.all(color: c.line) : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 4,
              children: [
                graphic,
                if (field)
                  UiGlyph(UiGlyphs.chevronDown, size: 12, color: c.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class OpeningEngineMark extends StatelessWidget {
  const OpeningEngineMark(this.engine, {super.key});
  final TextStoryEngine engine;
  @override
  Widget build(BuildContext context) {
    final nai = engine == TextStoryEngine.officialNai;
    return Tooltip(
      message: nai
          ? context.l10n.rpOpeningNai
          : context.l10n.textStudio_engineThirdParty,
      child: TextStoryEngineBadge(
        engine: engine,
        forcePiIcon: true,
        size: 13,
        color: nai ? context.ui.accent : context.ui.goldInk,
      ),
    );
  }
}

class OpeningEnginePicker extends StatelessWidget {
  const OpeningEnginePicker({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final TextStoryEngine value;
  final ValueChanged<TextStoryEngine> onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final c = context.ui, l = context.l10n;
      final narrow = constraints.maxWidth < 430;
      Widget card(TextStoryEngine engine) {
        final nai = engine == TextStoryEngine.officialNai;
        final active = value == engine;
        final ink = nai ? c.accent : c.goldInk;
        final badge = TextStoryEngineBadge(
          engine: engine,
          forcePiIcon: true,
          size: narrow ? 20 : 28,
          color: active ? ink : c.muted,
        );
        final label = Text(
          nai ? 'NAI' : 'Pi',
          style: UiText.sans(16, color: c.ink, weight: FontWeight.w600),
        );
        final subtitle = Text(
          nai ? l.rpOpeningNai : l.rpOpeningPi,
          style: UiText.sans(narrow ? 11 : 12, color: c.muted),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        );
        final checked = Container(
          width: 16,
          height: 16,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? ink : c.card,
            border: active ? null : Border.all(color: c.faint),
          ),
          child: active
              ? UiGlyph(UiGlyphs.check, size: 12, color: c.bg, strokeWidth: 2.5)
              : null,
        );
        return Expanded(
          child: Semantics(
            button: true,
            selected: active,
            child: UiPressable(
              key: Key('opening-engine-${engine.name}'),
              onTap: () => onChanged(engine),
              builder: (_, over) => Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(11),
                  color: Color.alphaBlend(
                    ink.withValues(
                      alpha: active
                          ? .09
                          : over
                          ? .05
                          : 0,
                    ),
                    c.card,
                  ),
                  border: Border.all(
                    color: active
                        ? ink
                        : over
                        ? ink.withValues(alpha: .55)
                        : c.border,
                  ),
                ),
                child: CustomPaint(
                  painter: narrow
                      ? null
                      : _Engraving(nai, active ? ink : c.faint, active),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: narrow ? 10 : 14,
                      vertical: 12,
                    ),
                    child: narrow
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 6,
                            children: [
                              Row(
                                spacing: 6,
                                children: [
                                  badge,
                                  Expanded(child: label),
                                  checked,
                                ],
                              ),
                              subtitle,
                            ],
                          )
                        : Row(
                            spacing: 12,
                            children: [
                              badge,
                              Expanded(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 4,
                                  children: [label, subtitle],
                                ),
                              ),
                              checked,
                            ],
                          ),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: narrow ? 8 : 12,
          children: [
            card(TextStoryEngine.officialNai),
            card(TextStoryEngine.thirdParty),
          ],
        ),
      );
    },
  );
}

class _Engraving extends CustomPainter {
  const _Engraving(this.nai, this.ink, this.active);
  final bool nai, active;
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width * .48;
    canvas.save();
    canvas.translate(size.width - width, 0);
    canvas.scale(width / 164, size.height / 72);
    final pen = Paint()..color = ink.withValues(alpha: active ? .72 : .32);
    for (int i = 1; i < 40; i++) {
      canvas.drawCircle(
        Offset(
          (i * i * 219 + i * 73 + 11) % 157.0,
          (i * i * 51 + i * 6 + 7) % 44.0,
        ),
        i % 3 == 0 ? .68 : .38,
        pen,
      );
    }
    if (nai) {
      canvas.drawPath(
        Path()
          ..moveTo(80, 9)
          ..arcToPoint(
            const Offset(91, 21),
            radius: const Radius.circular(9),
            largeArc: true,
            clockwise: false,
          )
          ..quadraticBezierTo(79, 21, 80, 9)
          ..close(),
        pen,
      );
    }
    final x = nai ? 112.0 : 94.0;
    canvas.drawPath(
      Path()
        ..moveTo(x, 12)
        ..lineTo(x + 1, 17)
        ..lineTo(x + 5, 18)
        ..lineTo(x + 1, 19)
        ..lineTo(x, 24)
        ..lineTo(x - 1, 19)
        ..lineTo(x - 5, 18)
        ..lineTo(x - 1, 17)
        ..close(),
      pen,
    );
    pen
      ..style = PaintingStyle.stroke
      ..strokeWidth = .7
      ..shader = LinearGradient(
        colors: [
          ink.withAlpha(0),
          ink.withValues(alpha: active ? .55 : .25),
          ink.withAlpha(0),
        ],
      ).createShader(const Rect.fromLTWH(0, 0, 164, 72));
    for (double i = 0; i < 18; i++) {
      canvas.drawPath(
        nai
            ? (Path()
                ..moveTo(0, 64 + i)
                ..quadraticBezierTo(23, 44 + 2 * i, 43, 51 + 2 * i)
                ..cubicTo(61, 59 + 2 * i, 72, 29 + 2 * i, 86, 34 + 2 * i)
                ..quadraticBezierTo(103, 57 + 2 * i, 126, 45 + 2 * i)
                ..lineTo(164, 30 + 3 * i))
            : (Path()
                ..moveTo(0, 42 + i)
                ..cubicTo(34, 88 - i, 63, 6 + 3 * i, 87, 30 + 2.5 * i)
                ..cubicTo(114, 53 + 2 * i, 117, 83 - i, 164, 43 + i)),
        pen,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Engraving old) =>
      old.nai != nai || old.ink != ink || old.active != active;
}
