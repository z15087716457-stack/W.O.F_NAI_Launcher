import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_fixture.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_kit.dart';

import '../../../helpers/studio_capture_fonts.dart';
import 'settings_test_harness.dart';

const _os = '"Windows 10 Pro" 10.0 (Build 26300)';
const _longId =
    '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';

void main() {
  setUpAll(loadStudioCaptureFonts);

  testWidgets('Windows startup switch works from overview and search', (
    t,
  ) async {
    final d = SettingsFixture.view(page: SettingsPageId.overview);
    expect(d.values.flag(SettingKey.startOnLogin), isFalse);
    final data = d.copyWith(
      values: d.values.copyWith(SettingKey.startOnLogin, false),
    );
    final actions = await pumpSettings(t, data: data);
    final toggle = find.byKey(const Key('quick-startOnLogin'));
    expect(find.text('登录 Windows 后自动启动，并留在系统托盘。'), findsOneWidget);
    await t.ensureVisible(toggle);
    await t.tap(toggle);
    expect(actions.changes, [(SettingKey.startOnLogin, true)]);
    await t.pumpWidget(const SizedBox.shrink());
    await pumpSettings(t, data: data, initialQuery: '托盘');
    expect(find.text('开机自启'), findsWidgets);
  });

  testWidgets(
    'Agent startup switch follows Windows startup and is searchable',
    (t) async {
      const key = SettingKey.agentOpenOnStartup;
      final base = SettingsFixture.view(page: SettingsPageId.overview);
      final data = base.copyWith(
        values: base.values.copyWith(SettingKey.startOnLogin, false),
      );
      final actions = await pumpSettings(t, data: data);
      final startup = find.byKey(const Key('quick-startOnLogin'));
      final agent = find.byKey(const Key('quick-agentOpenOnStartup'));
      expect(t.widget<SettingsSwitch>(agent).value, isFalse);
      expect(t.getTopLeft(agent).dy, greaterThan(t.getBottomLeft(startup).dy));
      await t.ensureVisible(agent);
      await t.tap(agent);
      await t.pumpAndSettle();
      expect(t.widget<SettingsSwitch>(agent).value, isTrue);

      await t.enterText(
        find.byKey(const Key('settings-search-input')),
        '展开 Agent 侧栏',
      );
      await t.pumpAndSettle();
      final searchSwitch = find.byKey(const Key('switch-agentOpenOnStartup'));
      expect(searchSwitch, findsOneWidget);
      await t.tap(searchSwitch);
      expect(actions.changes, [(key, true), (key, false)]);
    },
  );

  testWidgets('长系统信息自动换行，标签不挤压，五语言宽窄与大字号不越界', (t) async {
    for (final locale in ['zh', 'en', 'ja', 'ko', 'zh_TW']) {
      for (final (width, scale) in [
        (1600.0, 1.0),
        (900.0, 1.0),
        (1600.0, 1.5),
      ]) {
        await t.pumpWidget(const SizedBox.shrink());
        await pumpSettings(
          t,
          data: _longSystemData(),
          window: width,
          uiScale: scale,
          height: 1400,
          locale: locale,
          dark: width == 900,
        );
        final card = find.byKey(const Key('about-system'));
        final bounds = t.getRect(card);
        Rect? previous;
        for (final (label, value) in [
          ('OS', _os),
          ('Dart', '3.13.5'),
          ('ID', _longId),
        ]) {
          final labelBox = t.getRect(
            find.descendant(of: card, matching: find.text(label)),
          );
          final valueFinder = find.descendant(
            of: card,
            matching: find.text(value),
          );
          final valueBox = t.getRect(valueFinder);
          expect(valueBox.left - labelBox.right, closeTo(12 * scale, .001));
          expect(valueBox.top, labelBox.top);
          expect(labelBox.left, greaterThan(bounds.left));
          expect(valueBox.right, lessThan(bounds.right));
          expect(valueBox.bottom, lessThan(bounds.bottom));
          expect(labelBox.height, closeTo(17 * scale, 1));
          expect(
            t.renderObject<RenderParagraph>(valueFinder).didExceedMaxLines,
            isFalse,
          );
          if (previous != null) {
            expect(valueBox.top, greaterThan(previous.bottom));
          }
          if (width == 1600 && scale == 1 && value != '3.13.5') {
            expect(valueBox.height, greaterThan(labelBox.height));
          }
          previous = valueBox;
        }
        expect(t.takeException(), isNull);
        final output = Platform.environment['ABOUT_SYSTEM_CAPTURE_DIR'];
        if (output != null) {
          final box = t.renderObject<RenderRepaintBoundary>(
            find.byKey(const Key('settings-capture')),
          );
          await t.runAsync(() async {
            Directory(output).createSync(recursive: true);
            final image = await box.toImage(pixelRatio: 1);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            File(
              '$output/$locale-${width.toInt()}-$scale.png',
            ).writeAsBytesSync(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
      }
    }
  });
}

SettingsViewData _longSystemData() {
  final d = SettingsFixture.view(page: SettingsPageId.about);
  return SettingsViewData(
    page: d.page,
    values: d.values,
    now: d.now,
    version: d.version,
    options: d.options,
    account: d.account,
    canvas: d.canvas,
    shortcuts: d.shortcuts,
    generation: d.generation,
    storage: d.storage,
    dictionaries: d.dictionaries,
    models: d.models,
    agent: d.agent,
    rag: d.rag,
    upscale: d.upscale,
    bridges: d.bridges,
    network: d.network,
    privacy: d.privacy,
    backup: d.backup,
    about: const SettingsAboutData(
      platform: 'Windows x64',
      system: [('OS', _os), ('Dart', '3.13.5'), ('ID', _longId)],
    ),
  );
}
