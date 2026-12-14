import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';

void main() {
  test('A29 writing and adventure labels stay legible on both papers', () {
    for (final theme in [GeistTheme.light, GeistTheme.dark]) {
      final c = UiColors.fromTheme(theme);
      final ink = c.goldInk.computeLuminance();
      for (final surface in [
        c.bg,
        c.panel,
        c.card,
        c.control,
        c.raised,
        c.hover,
      ]) {
        final paper = surface.computeLuminance();
        final contrast =
            (math.max(paper, ink) + .05) / (math.min(paper, ink) + .05);
        expect(
          contrast,
          greaterThanOrEqualTo(4.5),
          reason: '${theme.brightness} / $surface',
        );
      }
    }
  });
}
