import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_context_usage.dart';

void main() {
  testWidgets(
    'Context usage distinguishes unknown, zero, near-full and over-limit windows',
    (tester) async {
      Future<void> show(int? used, int? limit, {double? threshold}) async {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: GeistTheme.dark,
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 244,
                  child: UiContextUsage(
                    used: used,
                    limit: limit,
                    threshold: threshold,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await show(24, null);
      expect(find.text('窗口大小未知'), findsOneWidget);
      expect(find.text('0%'), findsNothing);
      await show(null, 1000000);
      expect(find.text('等模型返回用量后显示'), findsOneWidget);
      expect(find.text('估算'), findsNothing);
      await show(0, 1000000);
      expect(find.text('0%'), findsOneWidget);
      expect(find.text('剩余 1,000,000 tokens'), findsOneWidget);
      final colors = UiColors.fromTheme(GeistTheme.dark);
      await show(8000, 10000, threshold: .8);
      expect(tester.widget<Text>(find.text('80.0%')).style!.color, colors.warn);
      await show(10500, 10000);
      expect(
        tester.widget<Text>(find.text('105.0%')).style!.color,
        colors.error,
      );
      expect(find.text('剩余 0 tokens'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
