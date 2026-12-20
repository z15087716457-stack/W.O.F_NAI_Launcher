// 画布视觉通道基准截图（中文浅色 / 深色）：固定种子与测试历史，锁定主题和三列弹层。
// 基准在 Windows + 内置真实字体下生成，其他系统跳过。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_contract.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_geometry.dart';
import 'package:nai_launcher/presentation/ui/channel/channel_shader_worlds.dart';

import '../../../helpers/studio_capture_fonts.dart';
import '../gen/gen_test_harness.dart' show precacheGen;
import 'channel_test_harness.dart';

typedef _Pump = Future<void> Function(WidgetTester t, bool dark);

void main() {
  setUpAll(loadStudioCaptureFonts);
  final skip = !Platform.isWindows;

  _Pump canvas({
    ChannelSettings? s,
    bool overview = false,
    bool generating = false,
    double? focusY,
    double? focusScale,
    bool popover = false,
  }) => (t, dark) async {
    // The seeded shuffle changes with the catalog. A random golden must
    // also work on its own, before any fixed-theme test warms up the GPU.
    if (s != null && s.mode != ChannelMode.off) {
      final active = ChannelEnv.of(s).activeTheme;
      if (active.isShaderWorld) {
        final engine = ChannelShaderEngine.instance;
        await t.runAsync(() => engine.ensureLoaded(active));
        expect(engine.isReady(active), isTrue);
      }
    }
    await pumpChannel(
      t,
      settings: s,
      dark: dark,
      overview: overview,
      generating: generating,
      focusY: focusY,
      focusScale: focusScale,
    );
    if (popover) {
      // Wait for the actual WebP cards even on the first, cold-cache render.
      await precacheGen(t, [
        for (final theme in ChannelSettings.shaderWorlds)
          AssetImage(ChannelShaderWorldSpec.thumbnailAsset(theme)),
      ]);
      await tapKey(t, 'gen-display');
      await tapKey(t, 'gen-channel-details');
    }
  };

  ChannelSettings fixed(ChannelTheme th) =>
      channelSettings(mode: ChannelMode.fixed, fixed: th);

  final all = channelSettings(pool: ChannelSettings.allThemes);
  final scenes = <(String, _Pump, bool)>[
    for (final th in ChannelTheme.values) (th.name, canvas(s: fixed(th)), true),
    ('random', canvas(s: all), true),
    ('overview', canvas(s: all, overview: true), false),
    ('transition', canvas(s: all, focusY: 4012, focusScale: .35), false),
    ('popover', canvas(s: all, popover: true), true),
    (
      'popover-fixed',
      canvas(s: fixed(ChannelTheme.aurora), popover: true),
      false,
    ),
    (
      'popover-off',
      canvas(s: channelSettings(mode: ChannelMode.off), popover: true),
      false,
    ),
  ];

  for (final (file, pump, alsoDark) in scenes) {
    for (final dark in [false, if (alsoDark) true]) {
      final name = dark ? '$file-dark' : file;
      testWidgets('golden v3/$name', skip: skip, (t) async {
        await pump(t, dark);
        await expectLater(
          find.byKey(const Key('gen-capture')),
          matchesGoldenFile('goldens/v3/$name.png'),
        );
      });
    }
  }
}
