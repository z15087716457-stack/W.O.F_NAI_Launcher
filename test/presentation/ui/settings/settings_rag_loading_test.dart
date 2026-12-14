import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_kit.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_controls.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_fixture.dart';
import '../../../helpers/studio_capture_fonts.dart';
import 'settings_test_harness.dart';

void main() {
  testWidgets(
    'partially built sources report searchable counts independently of progress',
    (t) async {
      final base = SettingsFixture.view(page: SettingsPageId.rag);
      await pumpSettings(
        t,
        data: base.copyWith(
          values: base.values.copyWith(SettingKey.ragEnabled, true),
          rag: const SettingsRagData(
            runtimeReady: true,
            sources: [
              SettingsRagSource(
                kind: SettingsRagSourceKind.tags,
                state: SettingsRagState.paused,
                done: 3,
                total: 15,
                searchable: true,
              ),
              SettingsRagSource(
                kind: SettingsRagSourceKind.wiki,
                state: SettingsRagState.error,
              ),
              SettingsRagSource(
                kind: SettingsRagSourceKind.blocks,
                state: SettingsRagState.empty,
              ),
              SettingsRagSource(
                kind: SettingsRagSourceKind.gallery,
                state: SettingsRagState.ready,
                done: 1,
                total: 1,
                searchable: true,
              ),
            ],
          ),
        ),
      );
      expect(find.text('2/4 个来源可检索'), findsOneWidget);
    },
  );
  testWidgets('所有来源就绪时收起重复统计，保留逐项管理', (t) async {
    final base = SettingsFixture.view(page: SettingsPageId.rag);
    await pumpSettings(
      t,
      data: base.copyWith(
        values: base.values.copyWith(SettingKey.ragEnabled, true),
        rag: SettingsRagData(
          runtimeReady: true,
          sources: [
            for (final kind in SettingsRagSourceKind.values)
              SettingsRagSource(
                kind: kind,
                state: SettingsRagState.ready,
                searchable: true,
                done: 1,
                total: 1,
              ),
          ],
        ),
      ),
    );
    final l = AppLocalizations.of(t.element(find.byType(SettingsHost)))!;
    expect(find.text(l.set_rgProgress), findsNothing);
    expect(find.byKey(const Key('rag-more-tags')), findsOneWidget);
  });
  testWidgets('runtime green, no indexed data', (t) async {
    final base = SettingsFixture.view(page: SettingsPageId.rag);
    await pumpSettings(
      t,
      dark: true,
      window: 1260,
      height: 860,
      data: base.copyWith(
        values: base.values.copyWith(SettingKey.ragEnabled, true),
        rag: SettingsRagData(
          runtimeReady: true,
          runtime: const SettingsRagStep(
            value: 'Python',
            tone: SettingsTone.ok,
          ),
          embedder: const SettingsRagStep(
            value: 'EmbeddingGemma 2',
            tone: SettingsTone.ok,
          ),
          device: const SettingsRagStep(value: 'CPU'),
          error: 'rag_runtime_error',
          sources: [
            for (final k in SettingsRagSourceKind.values)
              SettingsRagSource(
                kind: k,
                state: k == SettingsRagSourceKind.tags
                    ? SettingsRagState.error
                    : SettingsRagState.empty,
                error: k == SettingsRagSourceKind.tags
                    ? 'rag_runtime_error'
                    : null,
              ),
          ],
        ),
      ),
    );
    expect(find.text('尚无可检索内容'), findsOneWidget);
    expect(find.text('rag_runtime_error'), findsNothing);
    expect(find.byTooltip('rag_runtime_error'), findsWidgets);
  });
  testWidgets(
    'retrying a partial build keeps vectors and opens a continuation plan',
    (t) async {
      final base = SettingsFixture.view(page: SettingsPageId.rag);
      final rec = await pumpSettings(
        t,
        data: base.copyWith(
          rag: const SettingsRagData(
            runtimeReady: true,
            sources: [
              SettingsRagSource(
                kind: SettingsRagSourceKind.tags,
                state: SettingsRagState.error,
                done: 254816,
                total: 1004466,
                error: 'rag_runtime_error',
              ),
            ],
          ),
        ),
      );
      final l = AppLocalizations.of(t.element(find.byType(SettingsHost)))!;
      await t.tap(find.widgetWithText(SettingsBtn, l.set_retry));
      expect(rec.calls, ['ragBuild:tags']);
      expect(find.textContaining('254,816'), findsOneWidget);
    },
  );

  setUpAll(loadStudioCaptureFonts);
  testWidgets(
    'finished verification has ready controls, no build badge or pause',
    (t) async {
      final base = SettingsFixture.view(page: SettingsPageId.rag);
      await pumpSettings(
        t,
        data: base.copyWith(
          values: base.values.copyWith(SettingKey.ragEnabled, true),
          rag: const SettingsRagData(
            runtimeReady: true,
            indexBusy: false,
            sources: [
              SettingsRagSource(
                kind: SettingsRagSourceKind.tags,
                state: SettingsRagState.ready,
                searchable: true,
                done: 638024,
                total: 638024,
              ),
              SettingsRagSource(
                kind: SettingsRagSourceKind.blocks,
                state: SettingsRagState.ready,
                searchable: true,
                done: 727,
                total: 727,
              ),
              SettingsRagSource(
                kind: SettingsRagSourceKind.wiki,
                state: SettingsRagState.empty,
              ),
              SettingsRagSource(
                kind: SettingsRagSourceKind.gallery,
                state: SettingsRagState.empty,
              ),
            ],
          ),
        ),
      );
      final l = AppLocalizations.of(t.element(find.byType(SettingsHost)))!;
      expect(find.text(l.set_rgSearchableCount(2, 4)), findsOneWidget);
      expect(find.text(l.set_rgBuilding), findsNothing);
      expect(find.text(l.set_rgPartial), findsNothing);
      expect(find.text(l.set_pause), findsNothing);
      expect(find.byType(SettingsSwitch), findsOneWidget);
      for (final kind in [
        SettingsRagSourceKind.tags,
        SettingsRagSourceKind.blocks,
      ]) {
        final more = find.byKey(Key('rag-more-${kind.name}'));
        expect(more, findsOneWidget);
        expect(t.widget<SettingsMoreButton>(more).enabled, true);
      }
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'unread indexes are loading rather than empty; known counts survive reconnect',
    (t) async {
      for (final locale in ['zh', 'zh_TW', 'en', 'ja', 'ko']) {
        for (final dark in [false, true]) {
          for (final width in [900.0, 1280.0]) {
            final base = SettingsFixture.view(page: SettingsPageId.rag);
            final rec = await pumpSettings(
              t,
              locale: locale,
              dark: dark,
              window: width,
              data: base.copyWith(
                values: base.values.copyWith(SettingKey.ragEnabled, true),
                rag: SettingsRagData(
                  runtimeReady: true,
                  initializing: true,
                  initializationPhase: 'restoring',
                  initializationProcessed: 256,
                  initializationTotal: 736159,
                  sources: [
                    for (final kind in SettingsRagSourceKind.values)
                      SettingsRagSource(
                        kind: kind,
                        state: SettingsRagState.loading,
                        known: false,
                      ),
                  ],
                ),
              ),
            );
            final l = AppLocalizations.of(
              t.element(find.byType(SettingsHost)),
            )!;
            expect(find.text(l.set_rgEmpty), findsNothing);
            expect(find.text(l.set_rgBuild), findsNothing);
            expect(find.text('0%'), findsNothing);
            expect(find.text(l.set_rgNoSearchable), findsNothing);
            expect(find.text(l.set_rgPartial), findsNothing);
            expect(find.text(l.set_rgLoading), findsWidgets);
            expect(
              find.text(l.set_rgRestoring('256', '736,159')),
              findsOneWidget,
            );
            for (final kind in SettingsRagSourceKind.values) {
              expect(find.byKey(Key('rag-more-${kind.name}')), findsNothing);
            }
            expect(rec.calls, isEmpty);
            expect(t.takeException(), isNull);
            final output = Platform.environment['RAG_STARTUP_CAPTURE'];
            if (output != null) {
              final box = t.renderObject<RenderRepaintBoundary>(
                find.byKey(const Key('settings-capture')),
              );
              await t.runAsync(() async {
                final bitmap = await box.toImage(pixelRatio: 1);
                final bytes = await bitmap.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                Directory(output).createSync(recursive: true);
                File(
                  '$output/$locale-${dark ? 'dark' : 'light'}-${width.toInt()}.png',
                ).writeAsBytesSync(bytes!.buffer.asUint8List());
                bitmap.dispose();
              });
            }
          }
        }
      }
      await t.pumpWidget(const SizedBox.shrink());
      final base = SettingsFixture.view(page: SettingsPageId.rag);
      await pumpSettings(
        t,
        data: base.copyWith(
          rag: const SettingsRagData(
            initializing: true,
            runtimeReady: true,
            sources: [
              SettingsRagSource(
                kind: SettingsRagSourceKind.tags,
                state: SettingsRagState.loading,
                done: 638024,
                total: 638024,
              ),
            ],
          ),
        ),
      );
      expect(find.textContaining('638,024'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('failed unread status has a retry and no zero count', (t) async {
    final base = SettingsFixture.view(page: SettingsPageId.rag);
    final rec = await pumpSettings(
      t,
      data: base.copyWith(
        rag: const SettingsRagData(
          runtimeReady: true,
          error: 'initialization_timeout',
          sources: [
            SettingsRagSource(
              kind: SettingsRagSourceKind.tags,
              state: SettingsRagState.error,
              known: false,
              error: 'initialization_timeout',
            ),
          ],
        ),
      ),
    );
    final l = AppLocalizations.of(t.element(find.byType(SettingsHost)))!;
    expect(find.text(l.set_rgLoadingTimeout), findsNWidgets(2));
    expect(find.text('0%'), findsNothing);
    expect(find.text(l.set_rgBuild), findsNothing);
    expect(find.text(l.set_retry), findsOneWidget);
    expect(find.text(l.set_rgNoSearchable), findsNothing);
    expect(find.text(l.set_rgNotReady), findsOneWidget);
    expect(
      t
          .widget<SettingsBtn>(find.widgetWithText(SettingsBtn, l.set_retry))
          .onTap,
      isNotNull,
    );
    expect(find.byKey(const Key('rag-more-tags')), findsNothing);
    await t.tap(find.widgetWithText(SettingsBtn, l.set_retry));
    expect(rec.calls, ['ragRefresh']);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'settings search never turns an unread failure into zero percent',
    (t) async {
      final base = SettingsFixture.view(page: SettingsPageId.rag);
      await pumpSettings(
        t,
        initialQuery: 'rag',
        data: base.copyWith(
          rag: const SettingsRagData(
            error: 'initialization_timeout',
            sources: [
              SettingsRagSource(
                kind: SettingsRagSourceKind.tags,
                state: SettingsRagState.error,
                known: false,
              ),
            ],
          ),
        ),
      );
      expect(find.text('0%'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
