import 'package:flutter/material.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../l10n/app_localizations.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_text.dart';
import 'jacket.dart';

const readingRibbon =
    'M6 4.5A1.5 1.5 0 0 1 7.5 3h9A1.5 1.5 0 0 1 18 4.5V21l-6-4-6 4z';
const readingSheet =
    'M13.5 3H6.6A1.6 1.6 0 0 0 5 4.6v14.8A1.6 1.6 0 0 0 6.6 21h10.8a1.6 1.6 0 0 0 1.6-1.6V8.5zM13.5 3v5.5H19M8.6 12h6.8M8.6 15.5h4.6';

enum ReadingPaper {
  white(Color(0xfffbfaf7), Color(0xff292726), Color(0xff865826)),
  tea(Color(0xff251e15), Color(0xffede4d7), Color(0xffd3b079)),
  night(Color(0xff101011), Color(0xffe2e1df), Color(0xffd7b885)),
  parchment(Color(0xfffae6bd), Color(0xff483221), Color(0xff865022)),
  rice(Color(0xfff1f5e9), Color(0xff333c35), Color(0xff526b57)),
  carbon(Color(0xff202326), Color(0xffd8dbdc), Color(0xffd1b889));

  const ReadingPaper(this.bg, this.ink, this.accent);
  final Color bg, ink, accent;
  Color get muted => Color.lerp(bg, ink, .74)!;
  bool get dark => this == tea || this == night || this == carbon;
  String title(AppLocalizations l) => switch (this) {
    white => l.wlWhite,
    tea => l.wlTea,
    night => l.wlNight,
    parchment => l.wlParchment,
    rice => l.wlRice,
    carbon => l.wlCarbon,
  };

  // Old paper 0 followed the app, 1 was warm brown, 2 inverted the theme.
  static ReadingPaper restore(int? value, bool dark) => switch (value) {
    1 => tea,
    2 => dark ? white : night,
    final int i when i >= 10 && i < 10 + values.length => values[i - 10],
    _ => dark ? night : white,
  };

  ThemeData themeFor(ThemeData base) => base.copyWith(
    colorScheme: base.colorScheme.copyWith(
      brightness: dark ? Brightness.dark : Brightness.light,
      onSurface: ink,
      surface: bg,
      primary: accent,
      onSurfaceVariant: muted,
      surfaceContainerLow: Color.lerp(
        bg,
        dark ? Colors.white : Colors.black,
        .035,
      ),
      surfaceContainer: Color.lerp(bg, dark ? Colors.white : Colors.black, .07),
      surfaceContainerHigh: Color.lerp(bg, ink, .1),
      surfaceContainerHighest: Color.lerp(bg, ink, .075),
      outlineVariant: Color.lerp(bg, ink, .17),
    ),
  );

  Widget _tile(String file, double opacity, double scale) => Image.asset(
    'assets/images/$file.png',
    repeat: ImageRepeat.repeat,
    fit: BoxFit.none,
    scale: scale,
    color: this == carbon ? null : bg,
    colorBlendMode: BlendMode.modulate,
    opacity: AlwaysStoppedAnimation(opacity),
    excludeFromSemantics: true,
  );

  Widget surface(Widget child) => ColoredBox(
    color: bg,
    child: Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (this == parchment) ...[
                _tile('cream-paper', .81, 158 / 220),
                _tile('handmade-paper', .81, 100 / 146),
              ],
              if (this == rice) _tile('rice-paper-3', .82, 250 / 280),
              if (this == carbon) _tile('black-paper', .22, 1),
            ],
          ),
        ),
        child,
      ],
    ),
  );
}

class PaperPicker extends StatelessWidget {
  const PaperPicker({
    super.key,
    required this.selected,
    required this.preview,
    required this.onPreview,
    required this.onSelect,
  });
  final ReadingPaper selected;
  final ReadingPaper? preview;
  final ValueChanged<ReadingPaper?> onPreview;
  final ValueChanged<ReadingPaper> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    return UiPopoverSurface(
      width: 314,
      padding: const EdgeInsets.all(14),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  l.wlPaperTitle,
                  style: UiText.sans(14, weight: FontWeight.w600, color: c.ink),
                ),
                const Spacer(),
                Text(
                  (preview ?? selected).title(l),
                  style: UiText.sans(12, color: c.muted),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (final row in [0, 3])
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final paper in ReadingPaper.values.skip(row).take(3))
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Semantics(
                          button: true,
                          selected: selected == paper,
                          child: MouseRegion(
                            onEnter: (_) => onPreview(paper),
                            onExit: (_) => onPreview(null),
                            child: InkWell(
                              onFocusChange: (v) => onPreview(v ? paper : null),
                              onTap: () => onSelect(paper),
                              borderRadius: BorderRadius.circular(8),
                              child: Column(
                                children: [
                                  Container(
                                    height: 56,
                                    clipBehavior: Clip.antiAlias,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    foregroundDecoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: selected == paper
                                            ? paper.accent
                                            : preview == paper
                                            ? c.ink
                                            : c.border,
                                        width: selected == paper ? 1.6 : 1,
                                      ),
                                    ),
                                    child: paper.surface(
                                      Stack(
                                        alignment: Alignment.center,
                                        children: [
                                          Text(
                                            l.wlSample,
                                            style: literaryType(17, paper.ink),
                                          ),
                                          if (selected == paper)
                                            Positioned(
                                              right: 4,
                                              bottom: 4,
                                              child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                  color: paper.accent,
                                                  shape: BoxShape.circle,
                                                ),
                                                child: Padding(
                                                  padding: const EdgeInsets.all(
                                                    2,
                                                  ),
                                                  child: UiGlyph(
                                                    UiGlyphs.check,
                                                    size: 11,
                                                    color: paper.bg,
                                                    strokeWidth: 2.7,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    paper.title(l),
                                    overflow: TextOverflow.ellipsis,
                                    style: UiText.sans(
                                      12,
                                      color: paper == selected
                                          ? c.ink
                                          : c.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
