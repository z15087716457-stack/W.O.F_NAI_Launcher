import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/rag/rag_runtime_probe.dart';
import 'package:nai_launcher/core/rag/rag_settings.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/rag_model_download_provider.dart';
import 'package:nai_launcher/presentation/providers/rag_provider.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_fixture.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_rag.dart';
import '../../../helpers/studio_capture_fonts.dart';
import 'settings_test_harness.dart';

const _source = RagStatus(
  runtimeReady: true,
  phase: 'partial',
  indexed: 1004753,
  total: 1004890,
  pending: true,
  partial: true,
  sources: {
    RagSource.wiki: RagStatus(
      phase: 'paused',
      indexed: 32,
      total: 313845,
      partial: true,
    ),
    RagSource.blocks: RagStatus(
      phase: 'ready',
      indexed: 1155,
      total: 1155,
      complete: true,
    ),
    RagSource.gallery: RagStatus(
      phase: 'partial',
      indexed: 170823,
      total: 171702,
      partial: true,
      pending: true,
      channels: {
        'visual': RagChannelStatus(pending: true),
        'parameters': RagChannelStatus(pending: true),
      },
      details: {
        'images': 55253,
        'visual_indexed': 54979,
        'parameters_indexed': 115844,
        'parameter_chunks': 116449,
        'skipped': 4,
      },
    ),
  },
);

SettingsViewData project(RagStatus status, {int? bytes}) {
  final base = SettingsFixture.view(page: SettingsPageId.rag);
  return base.copyWith(
    values: base.values.copyWith(SettingKey.ragEnabled, true),
    rag: settingsRagData(
      const RagSettings(enabled: true),
      status,
      const AsyncData(
        RagRuntimeInfo(python: 'runtime/Scripts/python.exe', ready: true),
      ),
      const RagModelDownloadState(),
      const SettingsRagSessionState(),
      true,
      indexBytes: bytes,
    ),
  );
}

Future<void> capture(WidgetTester t, String name) async {
  final output = Platform.environment['RAG_SYNC_CAPTURE'];
  if (output == null) return;
  final boundary = t.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('settings-capture')),
  );
  await t.runAsync(() async {
    final bitmap = await boundary.toImage();
    final bytes = await bitmap.toByteData(format: ui.ImageByteFormat.png);
    Directory(output).createSync(recursive: true);
    File('$output/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    bitmap.dispose();
  });
}

void main() {
  setUpAll(loadStudioCaptureFonts);
  testWidgets(
    'pending sync reuses searchable data and separates both gallery totals',
    (t) async {
      final view = project(_source, bytes: 5718601672);
      final rec = await pumpSettings(
        t,
        data: view,
        window: 1460,
        height: 1160,
        dark: true,
      );
      final l = AppLocalizations.of(t.element(find.byType(SettingsHost)))!;
      expect(find.text(l.set_rgSearchableCount(4, 4)), findsOneWidget);
      expect(find.text(l.set_rgPending), findsNWidgets(2));
      expect(find.text(l.set_pvSyncNow), findsNWidgets(2));
      expect(find.text(l.set_rgPaused), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('99%'), findsNWidgets(2));
      expect(find.text('<1%'), findsOneWidget);
      expect(find.textContaining('115,844 / 116,449'), findsOneWidget);
      expect(find.text('5.3 GB'), findsOneWidget);
      expect(find.byKey(const Key('rag-error')), findsNothing);
      expect(find.text(l.set_rgError), findsNothing);
      await capture(t, 'sync-dark');
      await t.tap(find.byKey(const Key('rag-build-gallery')));
      expect(rec.calls, ['ragBuild:gallery']);
    },
  );
  testWidgets(
    'one channel fails, other channel stays usable. No duplicated global error or fake size',
    (t) async {
      final status = _source.copyWith(
        indexError: 'rag_runtime_error',
        pending: false,
        sources: {
          ..._source.sources,
          RagSource.gallery: _source
              .forSource(RagSource.gallery)
              .copyWith(
                pending: false,
                indexError: 'invalid_embeddings',
                indexed: 171428,
                details: const {
                  'images': 55253,
                  'visual_indexed': 54979,
                  'skipped': 4,
                  'parameters_indexed': 116449,
                  'parameter_chunks': 116449,
                },
                channels: const {
                  'visual': RagChannelStatus(error: 'invalid_embeddings'),
                  'parameters': RagChannelStatus(complete: true),
                },
              ),
        },
      );
      final data = project(status, bytes: 0);
      for (final locale in ['zh', 'en', 'ja', 'ko', 'zh_TW']) {
        final rec = await pumpSettings(
          t,
          data: data,
          window: 1000,
          height: 1350,
          locale: locale,
        );
        final l = AppLocalizations.of(t.element(find.byType(SettingsHost)))!;
        expect(find.text(l.set_rgSearchableCount(4, 4)), findsOneWidget);
        expect(find.text(l.set_rgBadVectors), findsOneWidget);
        expect(find.text(l.set_rgIndexFailed), findsOneWidget);
        expect(find.text(l.set_rgUsable), findsNWidgets(2));
        expect(find.byKey(const Key('rag-error')), findsNothing);
        expect(find.text('0 B'), findsNothing);
        expect(t.takeException(), isNull);
        if (locale == 'zh' || locale == 'en') {
          await capture(t, 'failure-$locale');
        }
        expect(rec.calls, isEmpty);
      }
    },
  );
  testWidgets(
    'completed gallery accounts for skips without scheduling another sync',
    (t) async {
      final status = _source.copyWith(
        phase: 'ready',
        complete: true,
        indexed: _source.total,
        pending: false,
        partial: false,
        sources: {
          ..._source.sources,
          RagSource.gallery: _source
              .forSource(RagSource.gallery)
              .copyWith(
                phase: 'ready',
                complete: true,
                pending: false,
                partial: false,
                indexed: 171698,
                details: const {
                  'images': 55253,
                  'visual_indexed': 55249,
                  'skipped': 4,
                  'parameters_indexed': 116449,
                  'parameter_chunks': 116449,
                },
                channels: const {
                  'visual': RagChannelStatus(complete: true),
                  'parameters': RagChannelStatus(complete: true),
                },
              ),
        },
      );
      final data = project(status, bytes: 5718601672);
      final rec = await pumpSettings(
        t,
        data: data,
        window: 1460,
        height: 1160,
        dark: true,
      );
      final l = AppLocalizations.of(t.element(find.byType(SettingsHost)))!;
      expect(find.text(l.set_rgPending), findsNothing);
      expect(find.text(l.set_rgUsable), findsOneWidget);
      expect(
        find.text(l.localGallery_indexSynced(l.set_rgSkipped('4'))),
        findsOneWidget,
      );
      expect(find.text(l.set_rgError), findsNothing);
      await capture(t, 'synced-dark');
      await t.tap(find.text(l.set_retry));
      expect(rec.calls, ['ragBuild:gallery']);
    },
  );

  testWidgets(
    'active verification uses saved count and exposes pause instead of retry',
    (t) async {
      final data = project(
        _source.copyWith(busy: true, phase: 'checking', processed: 1),
      );
      final rec = await pumpSettings(t, data: data, window: 1260, height: 1100);
      final l = AppLocalizations.of(t.element(find.byType(SettingsHost)))!;
      expect(find.text(l.set_rgUpdating), findsOneWidget);
      expect(find.textContaining('1,004,753'), findsOneWidget);
      await capture(t, 'updating');
      await t.tap(find.text(l.set_pause));
      expect(rec.calls, ['ragPause:tags']);
    },
  );
}
