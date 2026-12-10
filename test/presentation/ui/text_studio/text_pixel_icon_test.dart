import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_pixel_icon.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_studio_proactive_ui.dart';

void main() {
  group('TextPixelIcon catalog & alias resolution', () {
    test('contains 204 valid 16x16 grids and valid category/alias indices', () {
      expect(kTextPixelIcons.length, 204);
      expect(kTextPixelIconCategoryKeys.length, 11);
      final categorized = <String>{};
      for (final keys in kTextPixelIconCategoryKeys.values) {
        for (final key in keys) {
          expect(kTextPixelIcons.containsKey(key), isTrue, reason: key);
          expect(categorized.add(key), isTrue, reason: 'duplicate $key');
        }
      }
      expect(categorized.length, kTextPixelIcons.length);

      for (final entry in kTextPixelIcons.entries) {
        final grid = entry.value;
        expect(grid.length, kTextPixelIconGridSize, reason: entry.key);
        for (final row in grid) {
          expect(row.length, kTextPixelIconGridSize, reason: entry.key);
          for (final ch in row.split('')) {
            expect(const {'.', '1', '2', '3'}, contains(ch), reason: entry.key);
          }
        }
      }

      expect(kTextPixelIconAliases.length, greaterThanOrEqualTo(300));
      for (final entry in kTextPixelIconAliases.entries) {
        expect(
          kTextPixelIcons.containsKey(entry.value),
          isTrue,
          reason: 'broken alias ${entry.key} -> ${entry.value}',
        );
      }
    });

    test('resolves exact keys, aliases, hyphens/spaces, and fallbacks', () {
      expect(resolveTextPixelIconKey('rucksack'), 'rucksack');
      expect(resolveTextPixelIconKey('  POUCH '), 'pouch');
      expect(resolveTextPixelIconKey('big-bag'), 'rucksack');
      expect(resolveTextPixelIconKey('first aid'), 'medkit');
      expect(resolveTextPixelIconKey('katana'), 'sword');
      expect(resolveTextPixelIconKey('espresso'), 'coffee');
      expect(resolveTextPixelIconKey('ofuda'), 'talisman');
      expect(resolveTextPixelIconKey('nonexistent_xyz', fallback: 'timer'), 'timer');
      expect(resolveTextPixelIconKey(null), 'dice');
    });

    test('resolveNarrativeToneColor clamps custom hex lightness for themes', () {
      final dark = UiColors.fromTheme(GeistTheme.dark);
      final light = UiColors.fromTheme(GeistTheme.light);

      final darkCobalt = resolveNarrativeToneColor(dark, '#0A1020');
      final lightYellow = resolveNarrativeToneColor(light, '#FFFFEE');
      expect(HSLColor.fromColor(darkCobalt).lightness, greaterThanOrEqualTo(0.47));
      expect(HSLColor.fromColor(lightYellow).lightness, lessThanOrEqualTo(0.55));
      expect(resolveNarrativeToneColor(dark, 'danger'), dark.error);
      expect(resolveNarrativeToneColor(dark, 'warn', paused: true), dark.muted);
    });

    testWidgets('paints sample pixel icons and TextProactiveIcon cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                TextPixelIcon(iconKey: 'pouch', color: Color(0xFFFF6B4A), size: 16),
                TextPixelIcon(iconKey: 'backpack', color: Color(0xFF529BFF), size: 18),
                TextPixelIcon(iconKey: 'rucksack', color: Color(0xFF3DD68C), size: 24),
                TextPixelIcon(iconKey: 'talisman', color: Color(0xFFF1A10D), hardPixel: true),
                TextProactiveIcon(iconKey: 'quake', color: Color(0xFFF2555A), size: 16),
                TextProactiveIcon(iconKey: 'unknown_key', color: Color(0xFF9E8CFC)),
              ],
            ),
          ),
        ),
      );
      expect(find.byType(TextPixelIcon), findsNWidgets(6));
      expect(tester.takeException(), isNull);
    });
  });
}
