import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_context_menu.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_glyph.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_popover.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_studio_controls.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_text.dart';

import '../../../helpers/studio_capture_fonts.dart';

void main() {
  testWidgets('StudioCheckbox tristate, StudioSwitchRow, StudioRadioCard, StudioDisclosure, StudioTag, StudioFilterTab', (
    tester,
  ) async {
    bool? tri = false;
    var sw = false;
    var mode = 'root';
    var deletedTag = '';
    var tab = 'all';

    await tester.pumpWidget(
      MaterialApp(
        theme: GeistTheme.dark,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  StudioCheckbox(
                    key: const Key('tri'),
                    value: tri,
                    tristate: true,
                    onChanged: (v) => setState(() => tri = v),
                  ),
                  StudioSwitchRow(
                    key: const Key('sw'),
                    value: sw,
                    bordered: true,
                    title: 'VAE 分块解码',
                    subtitle: '显存不足时降低峰值占用',
                    onChanged: (v) => setState(() => sw = v),
                  ),
                  StudioRadioCard<String>(
                    key: const Key('rad-root'),
                    value: 'root',
                    groupValue: mode,
                    glyph: UiGlyphs.folder,
                    title: '仅删文件夹',
                    onChanged: (v) => setState(() => mode = v),
                  ),
                  StudioRadioCard<String>(
                    key: const Key('rad-del'),
                    value: 'del',
                    groupValue: mode,
                    glyph: UiGlyphs.trash,
                    danger: true,
                    title: '连同词块删除',
                    onChanged: (v) => setState(() => mode = v),
                  ),
                  const StudioDisclosure(
                    key: Key('disc'),
                    title: '高级设置',
                    meta: 'SeedVR2',
                    children: [Text('隐藏的高级内容')],
                  ),
                  StudioTag(
                    label: 'studio_search',
                    onDeleted: () => setState(() => deletedTag = 'studio_search'),
                  ),
                  Row(
                    spacing: 6,
                    children: [
                      StudioFilterTab(
                        key: const Key('tab-all'),
                        label: '全部',
                        selected: tab == 'all',
                        onTap: () => setState(() => tab = 'all'),
                      ),
                      StudioFilterTab(
                        key: const Key('tab-gen'),
                        label: '生图',
                        selected: tab == 'gen',
                        onTap: () => setState(() => tab = 'gen'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    // Tristate checkbox cycles false -> true -> null -> false
    await tester.tap(find.byKey(const Key('tri')));
    await tester.pumpAndSettle();
    expect(tri, isTrue);
    await tester.tap(find.byKey(const Key('tri')));
    await tester.pumpAndSettle();
    expect(tri, isNull);
    await tester.tap(find.byKey(const Key('tri')));
    await tester.pumpAndSettle();
    expect(tri, isFalse);

    // Switch row toggles
    await tester.tap(find.byKey(const Key('sw')));
    await tester.pumpAndSettle();
    expect(sw, isTrue);

    // Radio card switches
    await tester.tap(find.byKey(const Key('rad-del')));
    await tester.pumpAndSettle();
    expect(mode, 'del');

    // Disclosure unmounts children when collapsed and mounts when expanded
    expect(find.text('隐藏的高级内容'), findsNothing);
    await tester.tap(find.byKey(const Key('disc')));
    await tester.pumpAndSettle();
    expect(find.text('隐藏的高级内容'), findsOneWidget);

    // Tag deletion fires
    await tester.tap(find.byType(UiGlyph).last);
    await tester.pumpAndSettle();
    expect(deletedTag, 'studio_search');

    // Filter tab switches
    await tester.tap(find.byKey(const Key('tab-gen')));
    await tester.pumpAndSettle();
    expect(tab, 'gen');
  });

  testWidgets('showStudioContextMenu returns value and dismisses on outside tap', (
    tester,
  ) async {
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: GeistTheme.dark,
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                picked = await showStudioContextMenu<String>(
                  context: context,
                  position: const Offset(40, 40),
                  items: const [
                    StudioContextMenuItem(value: 'copy', label: '复制提示词'),
                    StudioContextMenuItem(
                      value: 'del',
                      label: '删除',
                      danger: true,
                      divider: true,
                    ),
                  ],
                );
              },
              child: const Text('OpenMenu'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('OpenMenu'));
    await tester.pumpAndSettle();
    expect(find.text('复制提示词'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(picked, 'del');

    // Dismiss on outside tap returns null
    await tester.tap(find.text('OpenMenu'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(700, 500));
    await tester.pumpAndSettle();
    expect(picked, isNull);
  });

  testWidgets('StudioAnchoredPopover opens and closes cleanly', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: GeistTheme.light,
        home: Scaffold(
          body: StudioAnchoredPopover(
            trigger: (context, toggle, isOpen) => ElevatedButton(
              onPressed: toggle,
              child: Text(isOpen ? 'ClosePop' : 'OpenPop'),
            ),
            popoverBuilder: (context, close) => const UiPopoverSurface(
              radius: 10,
              padding: EdgeInsets.all(12),
              child: Text('弹层内容'),
            ),
          ),
        ),
      ),
    );

    expect(find.text('弹层内容'), findsNothing);
    await tester.tap(find.text('OpenPop'));
    await tester.pumpAndSettle();
    expect(find.text('弹层内容'), findsOneWidget);
    await tester.tapAt(const Offset(700, 500));
    await tester.pumpAndSettle();
    expect(find.text('弹层内容'), findsNothing);
  });

  testWidgets('capture Batch 2 Geist kit showcase dark & light', (tester) async {
    if (Platform.environment['CAPTURE_BATCH2'] != '1') return;
    await loadStudioCaptureFonts();
    final outDir = Platform.environment['CAPTURE_BATCH2_DIR']!;
    Directory(outDir).createSync(recursive: true);

    for (final dark in [true, false]) {
      await tester.binding.setSurfaceSize(const Size(960, 620));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final boundary = GlobalKey();

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? GeistTheme.dark : GeistTheme.light,
          home: RepaintBoundary(
            key: boundary,
            child: Builder(
              builder: (context) {
                final c = context.ui;
                return Scaffold(
                  backgroundColor: c.page,
                  body: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 20,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 12,
                            children: [
                              Text(
                                'Batch 2 · 折叠与开关',
                                style: UiText.sans(
                                  14,
                                  weight: FontWeight.w600,
                                  color: c.ink,
                                ),
                              ),
                              StudioDisclosure(
                                initiallyExpanded: true,
                                leading: const Icon(
                                  Icons.handyman_outlined,
                                  size: 16,
                                ),
                                title: 'Studio 内置工具',
                                meta: 'extended',
                                children: [
                                  StudioSwitchRow(
                                    value: true,
                                    dense: true,
                                    title: '启用内置 Studio MCP 暴露',
                                    onChanged: (_) {},
                                  ),
                                  const SizedBox(height: 8),
                                  const Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      StudioTag(label: 'studio_search'),
                                      StudioTag(label: 'prompt_inspect'),
                                      StudioTag(label: 'vibe_list'),
                                      StudioTag(
                                        label: 'unsafe_tag',
                                        danger: true,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              StudioCheckRow(
                                value: true,
                                bordered: true,
                                title: '保存时同时写入已编码 Vibe 向量',
                                subtitle: '跨设备导入后免消耗 2 Anlas 重复编码',
                                onChanged: (_) {},
                              ),
                              StudioCheckRow(
                                value: false,
                                bordered: true,
                                title: '导出前剥离原图生成提示词元数据',
                                onChanged: (_) {},
                              ),
                              Row(
                                spacing: 6,
                                children: [
                                  StudioFilterTab(
                                    label: '全部',
                                    selected: true,
                                    onTap: () {},
                                  ),
                                  StudioFilterTab(
                                    label: '生图工作台',
                                    selected: false,
                                    onTap: () {},
                                  ),
                                  StudioFilterTab(
                                    label: '画廊',
                                    selected: false,
                                    onTap: () {},
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 12,
                            children: [
                              Text(
                                'Batch 2 · 单选卡与单色勾选',
                                style: UiText.sans(
                                  14,
                                  weight: FontWeight.w600,
                                  color: c.ink,
                                ),
                              ),
                              StudioRadioCard<String>(
                                value: 'root',
                                groupValue: 'root',
                                glyph: UiGlyphs.folder,
                                title: '仅删文件夹，词块移至根目录',
                                subtitle: '保留 12 个词块，不丢失任何内容',
                                onChanged: (_) {},
                              ),
                              StudioRadioCard<String>(
                                value: 'move',
                                groupValue: 'root',
                                glyph: UiGlyphs.move,
                                title: '将词块移至其他文件夹',
                                subtitle: '目标：常用画风与光影',
                                onChanged: (_) {},
                              ),
                              StudioRadioCard<String>(
                                value: 'delete',
                                groupValue: 'delete',
                                glyph: UiGlyphs.trash,
                                danger: true,
                                title: '连同文件夹内全部词块一并删除',
                                subtitle: '此操作不可撤销，请确认',
                                onChanged: (_) {},
                              ),
                              StudioSwitchRow(
                                value: true,
                                bordered: true,
                                title: '覆盖本地未修改的同名精选词块',
                                subtitle: '检测到 4 项精选包更新',
                                onChanged: (_) {},
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final ro =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final img = await ro.toImage(pixelRatio: 2);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File(
          '$outDir/batch2-kit-${dark ? 'dark' : 'light'}.png',
        ).writeAsBytesSync(bytes!.buffer.asUint8List());
        img.dispose();
      });
    }
  });
}
