import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/providers/krita/bridge_agent_feedback.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_notifier.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_workspace_provider.dart';
import '../../../helpers/studio_capture_fonts.dart';
import '../../../helpers/uiux_frontend_capture.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/external_session.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/widgets/bridge/agent_bridge_indicator.dart';

class _TestStore extends AgentWorkspaceStore {
  _TestStore() : super(Directory('unused'));
  @override
  Future<AgentSettings> readSettings() async =>
      const AgentSettings(selectedWorkspaceId: 'image-id');
}

void main() {
  setUpAll(loadStudioCaptureFonts);

  testWidgets(
    'one click copies the selected image scope without enabling either bridge',
    (t) async {
      String? copied;
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final notifier = KritaBridgeNotifier();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            kritaBridgeNotifierProvider.overrideWith((_) => notifier),
            bridgeAgentFeedbackProvider.overrideWith(
              (_) =>
                  BridgeAgentFeedbackController(const KritaBridgeState(), ''),
            ),
            bridgeClientBundleProvider.overrideWith(
              (_) async => const BridgeClientBundle(
                'tools/studio-bridge.exe',
                available: true,
              ),
            ),
            naiAgentWorkspaceStoreProvider.overrideWithValue(_TestStore()),
          ],
          child: MaterialApp(
            theme: GeistTheme.dark,
            home: Scaffold(
              body: Center(
                child: RepaintBoundary(
                  key: const Key('panel'),
                  child: SizedBox(
                    width: 320,
                    child: Material(child: BridgeAgentPanel(onSettings: () {})),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final capture = find.byKey(const Key('panel'));
      await captureUiuxRegion(
        t,
        capture,
        'image-takeover',
        Offset.zero & t.getSize(capture),
      );
      await t.tap(find.byKey(const Key('bridge-copy-guide')));
      await t.pump();
      expect(copied, contains('--workspace "image-id"'));
      expect(copied, contains('--call studio_context'));
      expect(notifier.state.enabled, isFalse);
      expect(notifier.server, isNull);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );
  for (final locale in AppLocalizations.supportedLocales) {
    test(
      'bridge guide for $locale only advertises supported commands',
      () async {
        final l = await AppLocalizations.delegate.load(locale);
        final guide = bridgeTakeoverGuide(l, 'tools/studio-bridge.exe');
        expect(guide, contains('--base'));
        expect(guide, contains('--call studio_context'));
        expect(guide, isNot(contains('--target studio')));
        final studio = bridgeTakeoverGuide(
          l,
          'tools with spaces/studio-bridge.exe',
          workspaceId: 'image-id',
          project: studioTarget,
        );
        expect(studio, contains('--target studio'));
        expect(studio, contains('AGENTS.md'));
        expect(studio, contains('--guide'));
        expect(studio, isNot(contains('--workspace')));
        expect(studio, isNot(contains('project_id')));
        expect(studio, isNot(contains('--base')));
        for (final scope in ['game', 'writing']) {
          final project = (
            scope: scope,
            id: 'project-id',
            world: scope == 'game' ? '' : '测试 "书" &',
          );
          final text = bridgeTakeoverGuide(
            l,
            'tools with spaces/studio-bridge.exe',
            project: project,
            contextText: '标题',
          );
          final token = RegExp(r'--target (\S+)').firstMatch(text)!.group(1)!;
          expect(
            externalProject(jsonDecode(utf8.decode(base64Url.decode(token)))),
            project,
          );
          expect(
            text,
            contains(
              scope == 'game' ? '--call game_read' : '--call novel_status',
            ),
          );
          expect(text, contains('标题'));
          expect(text, isNot(contains('studio_context')));
          expect(text, isNot(contains('krita-bridge.json')));
        }
        expect(guide, contains('external-mcp.mjs'));
        for (final retired in ['--authorized', 'quote.json', 'cancel <']) {
          expect(guide, isNot(contains(retired)));
        }
      },
    );
  }
}
