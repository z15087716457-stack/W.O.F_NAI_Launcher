import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_fixture.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_fixture_editor.dart';
import 'package:nai_launcher/presentation/widgets/common/prompt_translation_guide.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_menu.dart';
import '../../../helpers/studio_capture_fonts.dart';
import 'gen_test_harness.dart';

void main() {
  setUpAll(loadStudioCaptureFonts);
  for (final locale in ['zh', 'zh_TW', 'en', 'ja', 'ko']) {
    for (final dark in [false, true]) {
      testWidgets(
        'lightweight menu $locale dark=$dark keeps just modes and guide',
        (t) async {
          final calls = <String>[];
          final data = GenFixture.view().copyWith(
            prompt: const GenPromptData(
              translate: GenTranslate(
                mode: PromptTranslationMode.inline,
                hasTranslations: true,
                showing: true,
                route: 'Model',
              ),
              tools: GenPromptTools(translatePinned: true),
            ),
          );
          await pumpGen(
            t,
            data: data,
            actions: GenActions.logging(calls.add),
            slots: GenSlots(
              editor: GenFixtureEditor.builder,
              translationGuide: (_, back) =>
                  PromptTranslationGuide(onBack: back),
            ),
            window: 760,
            height: 760,
            locale: locale,
            dark: dark,
          );
          await t.tap(find.byKey(const Key('gen-translate-menu')));
          await t.pumpAndSettle();
          final l = AppLocalizations.of(t.element(find.byType(UiMenu)))!;
          final menu = t.widget<UiMenu>(find.byType(UiMenu));
          expect(menu.items[0].label, l.promptReading_mode);
          expect(menu.items[0].checked, isTrue);
          expect(menu.items[1].label, l.promptReading_blocks);
          expect(menu.items[1].checked, isFalse);
          expect(menu.items, hasLength(3));
          expect(menu.items[2].label, l.promptTranslation_tutorial);
          expect(menu.items[0].subtitle, l.promptReading_modeSubtitle);
          for (final name in ['auto', 'new', 'adjust', 'clear']) {
            expect(find.byKey(Key('gen-translate-$name')), findsNothing);
          }
          expect(find.text('Model'), findsNothing);
          expect(find.text(l.gen_translateSettings), findsNothing);
          await t.tap(find.byKey(const Key('gen-translation-tutorial')));
          await t.pumpAndSettle();
          expect(find.text(l.promptReading_guide), findsOneWidget);
          await t.tap(find.byKey(const Key('translation-guide-back')));
          await t.pumpAndSettle();
          await t.tap(find.text(l.promptReading_blocks));
          await t.pumpAndSettle();
          expect(
            calls,
            contains('onTranslationMode(PromptTranslationMode.blocks)'),
          );
          expect(t.takeException(), isNull);
        },
      );
    }
  }

  for (final route in [null, 'Configured']) {
    for (final showing in [true, false]) {
      testWidgets(
        'local toggle never runs a task or opens settings: $route $showing',
        (t) async {
          final calls = <String>[];
          await pumpGen(
            t,
            data: GenFixture.view().copyWith(
              prompt: GenPromptData(
                translate: GenTranslate(
                  mode: PromptTranslationMode.inline,
                  showing: showing,
                  route: route,
                ),
                tools: const GenPromptTools(translatePinned: true),
              ),
            ),
            actions: GenActions.logging(calls.add),
          );
          await t.tap(find.byKey(const Key('gen-translate-run')));
          await t.pumpAndSettle();
          expect(calls, ['onToggleTranslation']);
          expect(t.takeException(), isNull);
        },
      );
    }
  }

  for (final dark in [false, true]) {
    testWidgets('local translation native menu capture dark=$dark', (t) async {
      await pumpGen(
        t,
        data: GenFixture.view().copyWith(
          prompt: const GenPromptData(
            translate: GenTranslate(
              mode: PromptTranslationMode.inline,
              route: 'Model',
            ),
            tools: GenPromptTools(translatePinned: true),
          ),
        ),
        window: 760,
        height: 760,
        dark: dark,
      );
      await t.tap(find.byKey(const Key('gen-translate-menu')));
      await t.pumpAndSettle();
      final menu = t.getRect(find.byType(UiMenu));
      expect(menu.width, 280);
      expect(menu.left, greaterThanOrEqualTo(0));
      expect(menu.right, lessThanOrEqualTo(712));
      final directory = Platform.environment['AUTO_TRANSLATION_CAPTURES'];
      if (directory != null) {
        debugDisableShadows = false;
        await t.pump();
        final boundary = t.renderObject<RenderRepaintBoundary>(
          find.byKey(const Key('gen-capture')),
        );
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory(directory).create(recursive: true);
          await File(
            '$directory/menu-${dark ? 'dark' : 'light'}.png',
          ).writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
        debugDisableShadows = true;
      }
      expect(t.takeException(), isNull);
    });
  }
}
