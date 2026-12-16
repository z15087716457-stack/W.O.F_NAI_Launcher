import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_contract.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_fixture.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_header.dart';
import 'package:nai_launcher/presentation/ui/gen/gen_parts.dart';

import '../../../helpers/studio_capture_fonts.dart';
import '../../../helpers/uiux_frontend_capture.dart';
import 'gen_test_harness.dart';

void main() {
  setUpAll(loadStudioCaptureFonts);
  GenViewData data({required bool? turbo, bool furry = false}) =>
      GenFixture.view().copyWith(
        model: turbo == null
            ? ImageModels.animeDiffusionV5Curated
            : turbo == true
            ? ImageModels.animeDiffusionV5FullMedium
            : ImageModels.animeDiffusionV5Full,
        displayModel: turbo == null
            ? ImageModels.animeDiffusionV5Curated
            : ImageModels.animeDiffusionV5Full,
        models: const [
          GenModel(id: ImageModels.animeDiffusionV5Full, name: 'V5 Full'),
          GenModel(id: ImageModels.animeDiffusionV5Curated, name: 'V5 Curated'),
        ],
        turbo: turbo,
        clearTurbo: turbo == null,
        furry: furry,
        prompt: GenPromptData(negativeSupported: turbo != true),
        params: GenParamsData(
          steps: turbo == true ? 14 : 37,
          fixedSampling: turbo == true,
          cfgRescaleSupported: turbo != true,
          sampler: Samplers.kEulerAncestral,
        ),
      );
  for (final locale in AppLocalizations.supportedLocales) {
    for (final dark in [false, true]) {
      for (final width in [1100.0, 1600.0]) {
        testWidgets('Turbo capsule $locale dark=$dark width=$width', (t) async {
          final r = GenRecorder();
          for (final furry in [false, true]) {
            for (final active in <bool?>[false, true, null]) {
              await pumpGen(
                t,
                data: data(turbo: active, furry: furry),
                actions: r.actions,
                locale: locale.toString(),
                dark: dark,
                window: width,
                height: 760,
              );
              final capsule = find.byKey(const Key('gen-model-capsule'));
              final bounds = t.getRect(capsule);
              expect(t.getSize(find.byKey(const Key('gen-mode'))).height, 26);
              final model = t.getRect(find.byKey(const Key('gen-model')));
              final quota = t.getRect(find.byKey(const Key('gen-quota')));
              expect(model.left - bounds.left, closeTo(4, .01));
              expect(quota.left - bounds.right, greaterThanOrEqualTo(6));
              expect(
                find.descendant(of: capsule, matching: find.text('Model')),
                findsNothing,
              );
              expect(
                t.getSize(find.byKey(const Key('gen-mode'))).width,
                closeTo(furry ? 68.164 : 73.312, .02),
              );
              expect(t.getSize(find.byKey(const Key('gen-header'))).height, 37);
              expect(
                find.descendant(
                  of: capsule,
                  matching: find.text(furry ? 'Furry' : 'Anime'),
                ),
                findsOneWidget,
              );
              expect(
                find.descendant(
                  of: capsule,
                  matching: find.text(
                    active == null ? 'V5 Curated' : 'V5 Full',
                  ),
                ),
                findsOneWidget,
              );
              await t.tap(find.byKey(const Key('gen-mode')));
              await t.pumpAndSettle();
              expect(r.last('onFurryChanged'), 'onFurryChanged(${!furry})');
              final count = r.calls
                  .where((s) => s.startsWith('onTurboChanged'))
                  .length;
              await t.tap(find.byKey(const Key('gen-turbo')));
              await t.pumpAndSettle();
              expect(
                r.calls.where((s) => s.startsWith('onTurboChanged')).length,
                count + (active == null ? 0 : 1),
              );
              if (active != null) {
                expect(r.last('onTurboChanged'), 'onTurboChanged(${!active})');
              }
              final negative = t.widget<GenTab>(
                find.byKey(const Key('gen-tab-negative')),
              );
              expect(negative.onTap == null, active == true);
              expect(t.takeException(), isNull);
              if (locale.languageCode == 'zh' &&
                  locale.countryCode == null &&
                  width == 1100) {
                await captureUiuxRegion(
                  t,
                  find.byKey(const Key('gen-capture')),
                  'turbo-${furry ? 'furry-' : ''}${active ?? 'unavailable'}-${dark ? 'dark' : 'light'}',
                  t.getRect(find.byKey(const Key('gen-header'))),
                );
              }
            }
          }
        });
      }
    }
  }
  for (final locale in AppLocalizations.supportedLocales) {
    for (final dark in [false, true]) {
      testWidgets('pre-V5 keeps original mode capsule $locale dark=$dark', (
        t,
      ) async {
        final recorder = GenRecorder();
        for (final model in const [
          GenModel(id: ImageModels.animeDiffusionV45Full, name: 'V4.5 Full'),
          GenModel(
            id: ImageModels.animeDiffusionV45Curated,
            name: 'V4.5 Curated',
          ),
          GenModel(id: ImageModels.animeDiffusionV4Full, name: 'V4 Full'),
          GenModel(id: ImageModels.animeDiffusionV4Curated, name: 'V4 Curated'),
        ]) {
          for (final furry in [false, true]) {
            await pumpGen(
              t,
              data: GenFixture.view(
                v45: true,
              ).copyWith(model: model.id, models: [model], furry: furry),
              actions: recorder.actions,
              locale: locale.toString(),
              dark: dark,
            );
            final mode = find.byKey(const Key('gen-mode'));
            expect(find.byKey(const Key('gen-turbo')), findsNothing);
            expect(
              find.descendant(
                of: mode,
                matching: find.text(furry ? 'Furry' : 'Anime'),
              ),
              findsOneWidget,
            );
            expect(
              t.getSize(mode).width,
              closeTo(furry ? 68.164 : 73.312, .02),
            );
            await t.tap(mode);
            await t.pumpAndSettle();
            expect(
              recorder.last('onFurryChanged'),
              'onFurryChanged(${!furry})',
            );
            expect(t.takeException(), isNull);
            if (locale == const Locale('zh') &&
                !furry &&
                model.id == ImageModels.animeDiffusionV45Full) {
              await captureUiuxRegion(
                t,
                find.byKey(const Key('gen-capture')),
                'legacy-v45-${dark ? 'dark' : 'light'}',
                t.getRect(find.byKey(const Key('gen-header'))),
              );
            }
          }
        }
      });
    }
  }
  testWidgets('V3 keeps its original header without mode or Turbo', (t) async {
    await pumpGen(t, data: GenFixture.v3());
    expect(find.byKey(const Key('gen-mode')), findsNothing);
    expect(find.byKey(const Key('gen-turbo')), findsNothing);
    expect(t.takeException(), isNull);
  });
  testWidgets('character negative selection survives Full Turbo Full', (
    t,
  ) async {
    const key = Key('gen-character-tab-neg-0');
    GenTab negative() => t.widget<GenTab>(find.byKey(key));
    await pumpGen(t, data: data(turbo: false));
    await tapKey(t, 'gen-character-tab-neg-0');
    expect(negative().selected, isTrue);
    await pumpGen(t, data: data(turbo: true));
    expect(negative().selected, isFalse);
    expect(negative().onTap, isNull);
    await pumpGen(t, data: data(turbo: false));
    expect(negative().selected, isTrue);
    expect(negative().onTap, isNotNull);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'Turbo drawer hides fixed controls and preserves adjustable guidance',
    (t) async {
      await pumpGen(t, data: data(turbo: true));
      await tapKey(t, 'gen-params-toggle');
      expect(find.byKey(const Key('gen-drawer-steps')), findsNothing);
      expect(find.byKey(const Key('gen-drawer-sampler')), findsNothing);
      expect(find.byKey(const Key('gen-drawer-rescale')), findsNothing);
      expect(find.byKey(const Key('gen-drawer-scale')), findsOneWidget);
      expect(find.byType(GenHeader), findsOneWidget);
    },
  );

  testWidgets('Turbo button is disabled when blocked by active precise references', (
    t,
  ) async {
    final recorder = GenRecorder();
    await pumpGen(
      t,
      data: data(turbo: false).copyWith(turboBlockedByPrecise: true),
      actions: recorder.actions,
    );
    await t.tap(find.byKey(const Key('gen-turbo')));
    await t.pumpAndSettle();
    expect(recorder.calls.where((s) => s.startsWith('onTurboChanged')), isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('V5 precise reference section renders outfit type, prefer-same-outfit toggle, 0-5 strength, hides fidelity, and shows inpaint warning', (
    t,
  ) async {
    final recorder = GenRecorder();
    final thumb = GenFixture.view().canvas.focus!.tiles.first.image!;
    await pumpGen(
      t,
      data: data(turbo: false).copyWith(
        refs: GenRefsData(
          precise: GenPreciseData(
            supportsOutfit: true,
            showFidelity: false,
            strengthMax: 5.0,
            suspendedForInpaint: true,
            list: [
              GenPrecise(
                id: 'p1',
                thumb: thumb,
                type: GenPreciseType.character,
                strength: 2.0,
              ),
            ],
          ),
        ),
      ),
      actions: recorder.actions,
    );
    await tapKey(t, 'gen-ref-precise-row');
    expect(find.byKey(const Key('gen-precise-inpaint-warn')), findsOneWidget);
    expect(find.byKey(const Key('gen-precise-outfit-toggle-p1')), findsOneWidget);
    expect(find.byKey(const Key('gen-precise-fidelity-p1')), findsNothing);
    expect(find.text('服装'), findsOneWidget);

    await tapKey(t, 'gen-precise-outfit-toggle-p1');
    expect(
      recorder.calls.where((s) => s.startsWith('onPreciseChanged')),
      hasLength(1),
    );
    expect(t.takeException(), isNull);
  });
}
