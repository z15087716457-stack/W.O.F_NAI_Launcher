import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/ui/blocks/blocks_contract.dart';
import 'package:nai_launcher/presentation/ui/blocks/blocks_dock.dart';

import '../../../helpers/studio_capture_fonts.dart';
import 'blocks_test_harness.dart';

BlockData _block(String id, {bool image = false, bool many = false}) =>
    BlockData(
      id: id,
      title: many ? '艺术家：示例，抓拍，2025年，极具美感' : 'visual novel art',
      color: const Color(0xFF607D8B),
      atoms: many
          ? List.generate(11, (i) => 'example content $i')
          : const ['visual novel art'],
      thumb: image ? BlockThumb(blocksTestImage('c12')) : null,
      createdAt: DateTime(2026, 10, 14),
      updatedAt: DateTime(2026, 10, 14),
    );

BlocksDockGroup _group(
  String id,
  List<BlockData> blocks, {
  bool expanded = true,
}) => BlocksDockGroup(
  id: id,
  name: id,
  count: blocks.length,
  blocks: blocks,
  expanded: expanded,
);

void main() {
  setUpAll(loadStudioCaptureFonts);
  late RecordingBlocks rec;
  setUp(() => rec = RecordingBlocks());

  Future<void> pump(
    WidgetTester tester,
    BlocksDockViewData data, {
    double top = 0,
    double width = 300,
    double height = 1000,
    bool dark = false,
    String locale = 'zh',
  }) => pumpBlocks(
    tester,
    Padding(
      padding: EdgeInsets.only(left: 48, top: top),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: width,
            child: BlocksDock(data: data, actions: rec.dock),
          ),
          const Spacer(),
        ],
      ),
    ),
    window: 1000,
    height: height,
    dark: dark,
    locale: locale,
    rail: false,
  );

  Future<void> capture(WidgetTester tester, String name) async {
    if (Platform.environment['CAPTURE_BLOCKS_DOCK'] != '1') return;
    debugDisableShadows = false;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const Key('blocks-capture')),
    );
    boundary.markNeedsPaint();
    await tester.pump();
    try {
      await tester.runAsync(() async {
        final box = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const Key('blocks-capture')),
        );
        final image = await box.toImage();
        final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        final file = File('.dart_tool/blocks-dock-20261014/captures/$name.png');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes.buffer.asUint8List());
        image.dispose();
      });
    } finally {
      debugDisableShadows = true;
    }
  }

  for (final dark in [false, true]) {
    for (final (name, image, many) in [
      ('short', false, false),
      ('many', false, true),
      ('thumbnail', true, true),
    ]) {
      testWidgets(
        'preview uses actual height and joins both centers $name $dark',
        (tester) async {
          final block = _block(name, image: image, many: many);
          await pump(
            tester,
            BlocksDockViewData(
              total: 1,
              groups: [
                _group('group', [block]),
              ],
            ),
            top: 260,
            dark: dark,
          );
          final pill = find.byKey(Key('dock-pill-$name'));
          await hoverOver(tester, pill);
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pumpAndSettle();
          final card = tester.getRect(
            find.byKey(const Key('block-hover-card')),
          );
          final anchor = tester.getRect(pill);
          expect(card.center.dy, closeTo(anchor.center.dy, .1));
          expect(card.left, closeTo(358, .1));
          final connector = find.byKey(const Key('dock-preview-connector'));
          final painter =
              tester.widget<CustomPaint>(connector).painter as dynamic;
          final origin = tester.getTopLeft(connector);
          expect(origin + (painter.start as Offset), anchor.centerRight);
          expect(origin + (painter.end as Offset), card.centerLeft);
          await capture(tester, '$name-${dark ? 'dark' : 'light'}');
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'switching between different card heights never reuses the old anchor',
    (tester) async {
      final short = _block('short');
      final tall = _block('tall', image: true, many: true);
      await pump(
        tester,
        BlocksDockViewData(
          total: 2,
          groups: [
            _group('short', [short]),
            _group('tall', [tall]),
          ],
        ),
        top: 260,
      );
      final mouse = await hoverOver(
        tester,
        find.byKey(const Key('dock-pill-short')),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      final first = tester.getRect(find.byKey(const Key('block-hover-card')));
      await mouse.moveTo(
        tester.getCenter(find.byKey(const Key('dock-pill-tall'))),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      final second = tester.getRect(find.byKey(const Key('block-hover-card')));
      expect(second.height, greaterThan(first.height));
      expect(
        second.center.dy,
        closeTo(
          tester.getCenter(find.byKey(const Key('dock-pill-tall'))).dy,
          .1,
        ),
      );
    },
  );

  testWidgets(
    'a tall preview near the top stays visible and the line ends at its center',
    (tester) async {
      final b = _block('tall', image: true, many: true);
      await pump(
        tester,
        BlocksDockViewData(
          total: 1,
          groups: [
            _group('group', [b]),
          ],
        ),
        height: 600,
      );
      await hoverOver(tester, find.byKey(const Key('dock-pill-tall')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      final card = tester.getRect(find.byKey(const Key('block-hover-card')));
      expect(card.top, greaterThanOrEqualTo(8));
      expect(card.bottom, lessThanOrEqualTo(592));
      final connector = find.byKey(const Key('dock-preview-connector'));
      final painter = tester.widget<CustomPaint>(connector).painter as dynamic;
      expect(
        tester.getTopLeft(connector) + (painter.end as Offset),
        card.centerLeft,
      );
      await capture(tester, 'preview-top-edge');
    },
  );

  testWidgets(
    'folder rows preserve directory order and collapse state including empty folders',
    (tester) async {
      final input = [
        _group('empty-a', []),
        _group('content-a', [_block('a')], expanded: false),
        _group('empty-b', []),
        _group('content-b', [_block('b')]),
      ];
      await pump(tester, BlocksDockViewData(total: 2, groups: input));
      final tops = [
        for (final group in input)
          tester.getTopLeft(find.byKey(Key('dock-group-${group.id}'))).dy,
      ];
      expect(tops, orderedEquals([...tops]..sort()));
      expect(find.byKey(const Key('dock-pill-a')), findsNothing);
      expect(find.byKey(const Key('dock-group-all-empty-a')), findsNothing);
      await capture(tester, 'folders-in-directory-order');
    },
  );

  testWidgets('search and folder focus keep the tree scroll position', (
    tester,
  ) async {
    final groups = [
      for (var i = 0; i < 24; i++) _group('folder$i', [_block('b$i')]),
    ];
    await pump(
      tester,
      BlocksDockViewData(total: 24, groups: groups),
      height: 500,
    );
    final row = find.byKey(const Key('dock-group-folder0'));
    ScrollPosition position() => tester
        .state<ScrollableState>(
          find.ancestor(of: row, matching: find.byType(Scrollable)),
        )
        .position;
    position().jumpTo(180);
    await tester.pump();
    await pump(
      tester,
      const BlocksDockViewData(total: 24, query: 'search'),
      height: 500,
    );
    expect(row, findsNothing);
    await pump(
      tester,
      BlocksDockViewData(total: 24, groups: groups),
      height: 500,
    );
    expect(position().pixels, 180);
    await pump(
      tester,
      BlocksDockViewData(
        total: 24,
        filter: const BlocksDockFilter.folder('folder9'),
        groups: [groups[9]],
      ),
      height: 500,
    );
    expect(row, findsNothing);
    await pump(
      tester,
      BlocksDockViewData(total: 24, groups: groups),
      height: 500,
    );
    expect(position().pixels, 180);
  });

  testWidgets(
    'large groups expand in place and hand off the wheel at both ends',
    (tester) async {
      await pump(
        tester,
        BlocksDockViewData(
          total: 117,
          groups: [
            _group('画师集 / 画师集', [
              for (var i = 0; i < 97; i++) _block('artist$i'),
            ]),
            for (var i = 0; i < 20; i++) _group('角色 $i', [_block('oc$i')]),
          ],
        ),
        height: 900,
        dark: true,
      );
      final expand = find.widgetWithText(TextButton, '展开剩余 85 个');
      final collapse = find.widgetWithText(TextButton, '收起更多');
      final first = find.byKey(const Key('dock-pill-artist0'));
      final last = find.byKey(const Key('dock-pill-artist96'));
      final verticalScrolls = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );
      final outer = tester
          .state<ScrollableState>(verticalScrolls.first)
          .position;
      final firstPosition = tester.getTopLeft(first);
      expect(last, findsNothing);
      await capture(tester, 'group-preview');
      await tester.tap(expand);
      await tester.pumpAndSettle();

      final inner = tester
          .state<ScrollableState>(verticalScrolls.last)
          .position;
      final viewport = find.byType(RawScrollbar);
      final point = tester.getCenter(viewport);
      expect(inner.viewportDimension, 360);
      expect(tester.getTopLeft(first), firstPosition);
      expect(last.hitTestable(), findsNothing);
      expect(
        tester.getTopLeft(collapse).dy,
        greaterThan(tester.getRect(viewport).bottom),
      );
      expect(rec.calls, isEmpty);
      await capture(tester, 'group-expanded');

      Future<void> wheel(double dy, {Duration? settle}) async {
        await tester.sendEventToBinding(
          PointerScrollEvent(position: point, scrollDelta: Offset(0, dy)),
        );
        if (settle != null) {
          await tester.pump(settle);
        } else {
          await tester.pumpAndSettle();
        }
      }

      await hoverOver(tester, first);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const Key('block-hover-card')), findsOneWidget);
      await wheel(100);
      expect(inner.pixels, 100);
      expect(outer.pixels, 0);
      expect(find.byKey(const Key('block-hover-card')), findsNothing);

      // 快速滑到底部时，短时间内的惯性余量全部被边缘缓冲吸收，不带走外侧栏。
      await wheel(10000, settle: const Duration(milliseconds: 40));
      expect(inner.pixels, inner.maxScrollExtent);
      expect(outer.pixels, 0);
      await wheel(100, settle: const Duration(milliseconds: 40));
      await wheel(100, settle: const Duration(milliseconds: 40));
      await wheel(100, settle: const Duration(milliseconds: 40));
      expect(outer.pixels, 0);
      await tester.pumpAndSettle();
      await tester.tap(last.hitTestable());
      expect(rec.calls.last, 'dock.insert:artist96');

      // 停顿后若只是轻碰 1～2 格，仍会被缓冲挡住；继续滚才顺畅交接给外侧栏。
      await tester.pump(const Duration(milliseconds: 1000));
      await wheel(80);
      expect(outer.pixels, 0);
      await wheel(80);
      expect(outer.pixels, 0);
      await wheel(80);
      expect(outer.pixels, 80);
      // 交接后连续向下滚动保持直通，不再卡顿。
      await wheel(80, settle: const Duration(milliseconds: 80));
      expect(outer.pixels, 160);

      // 反向滚回顶部时内部立即响应，触顶后的余量同样先被缓冲吸收。
      await wheel(-10000, settle: const Duration(milliseconds: 40));
      expect(inner.pixels, 0);
      expect(outer.pixels, 160);
      await wheel(-100, settle: const Duration(milliseconds: 40));
      await wheel(-100, settle: const Duration(milliseconds: 40));
      expect(outer.pixels, 160);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 1000));
      await wheel(-80);
      expect(outer.pixels, 160);
      await wheel(-80);
      expect(outer.pixels, 160);
      await wheel(-80);
      expect(outer.pixels, 80);
      await wheel(-80, settle: const Duration(milliseconds: 80));
      expect(outer.pixels, 0);

      tester.view.physicalSize = const Size(1000, 600);
      await tester.pumpAndSettle();
      expect(
        inner.viewportDimension,
        closeTo(outer.viewportDimension / 2, .01),
      );
      await tester.tap(collapse);
      await tester.pumpAndSettle();
      expect(expand, findsOneWidget);
      expect(last, findsNothing);
      expect(viewport, findsNothing);
      await tester.tap(find.text('全部 97'));
      expect(rec.calls.last, 'dock.filter:false:画师集 / 画师集');
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets(
    'active outer dock scrolling passes smoothly over an expanded group at edge',
    (tester) async {
      await pump(
        tester,
        BlocksDockViewData(
          total: 117,
          groups: [
            _group('画师集 / 画师集', [
              for (var i = 0; i < 97; i++) _block('artist$i'),
            ]),
            for (var i = 0; i < 20; i++) _group('角色 $i', [_block('oc$i')]),
          ],
        ),
        height: 900,
        dark: true,
      );
      await tester.tap(find.widgetWithText(TextButton, '展开剩余 85 个'));
      await tester.pumpAndSettle();

      final verticalScrolls = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );
      final outer = tester
          .state<ScrollableState>(verticalScrolls.first)
          .position;
      final inner = tester
          .state<ScrollableState>(verticalScrolls.last)
          .position;
      final viewport = find.byType(RawScrollbar);
      final belowViewport = Offset(
        tester.getCenter(viewport).dx,
        tester.getRect(viewport).bottom + 60,
      );

      // 先在外侧栏区域向下滚动一段，再从外侧栏向上连续滚动，鼠标滑入停在顶部的展开分组时应直通不卡住。
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: belowViewport,
          scrollDelta: const Offset(0, 240),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(outer.pixels, 240);
      expect(inner.pixels, 0);

      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: belowViewport,
          scrollDelta: const Offset(0, -80),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(outer.pixels, 160);

      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(viewport),
          scrollDelta: const Offset(0, -80),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(outer.pixels, 80);
      expect(inner.pixels, 0);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets(
    'short groups fit naturally and a selected folder shows all blocks',
    (tester) async {
      final groups = [
        _group('folder', [for (var i = 0; i < 13; i++) _block('f$i')]),
        _group('small', [for (var i = 0; i < 12; i++) _block('s$i')]),
      ];
      await pump(tester, BlocksDockViewData(total: 25, groups: groups));
      final expand = find.widgetWithText(TextButton, '展开剩余 1 个');
      final last = find.byKey(const Key('dock-pill-f12'));
      expect(find.byType(TextButton), findsOneWidget);
      expect(find.byKey(const Key('dock-pill-s11')), findsOneWidget);
      await tester.tap(expand);
      await tester.pumpAndSettle();
      final scrollbar = tester.widget<RawScrollbar>(find.byType(RawScrollbar));
      expect(scrollbar.controller!.position.maxScrollExtent, 0);
      expect(tester.getSize(find.byType(RawScrollbar)).height, lessThan(360));
      expect(last.hitTestable(), findsOneWidget);

      await pump(
        tester,
        BlocksDockViewData(
          total: 13,
          filter: const BlocksDockFilter.folder('folder'),
          groups: [groups.first],
        ),
      );
      expect(last.hitTestable(), findsOneWidget);
      expect(find.text('全部 13'), findsNothing);
      expect(find.byType(TextButton), findsNothing);
      expect(find.byType(RawScrollbar), findsNothing);
    },
  );

  testWidgets(
    'vertical wheel slides chips both ways and never moves All or the body',
    (tester) async {
      await pump(
        tester,
        BlocksDockViewData(
          total: 40,
          chips: [
            for (var i = 0; i < 20; i++)
              BlocksDockChip(id: 'c$i', name: 'Category $i', count: 2),
          ],
          groups: [
            for (var i = 0; i < 40; i++) _group('g$i', [_block('b$i')]),
          ],
        ),
      );
      final scroll = tester
          .widget<SingleChildScrollView>(
            find.byKey(const Key('dock-chips-scroll')),
          )
          .controller!;
      final bodyFinder = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );
      final body = tester.state<ScrollableState>(bodyFinder.first).position;
      final all = tester.getRect(find.byKey(const Key('dock-chip-all')));
      final divider = tester.getRect(
        find.byKey(const Key('dock-chips-divider')),
      );
      final point = tester.getCenter(
        find.byKey(const Key('dock-chips-scroll')),
      );
      for (final delta in [
        const Offset(0, 120),
        const Offset(80, 0),
        const Offset(0, -60),
      ]) {
        final before = scroll.offset;
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: point,
            scrollDelta: delta,
            kind: PointerDeviceKind.mouse,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          scroll.offset,
          closeTo(before + (delta.dx == 0 ? delta.dy : delta.dx), .1),
        );
        expect(body.pixels, 0);
        expect(tester.getRect(find.byKey(const Key('dock-chip-all'))), all);
        expect(
          tester.getRect(find.byKey(const Key('dock-chips-divider'))),
          divider,
        );
      }
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: point,
          scrollDelta: const Offset(0, 10000),
        ),
      );
      await tester.pumpAndSettle();
      expect(scroll.offset, scroll.position.maxScrollExtent);
      await tester.tap(find.byKey(const Key('dock-chip-all')));
      expect(rec.calls.last, 'dock.filter:false:null');
      await capture(tester, 'chips-scrolled-to-end');
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: point,
          scrollDelta: const Offset(0, -10000),
        ),
      );
      await tester.pumpAndSettle();
      expect(scroll.offset, 0);
    },
  );

  testWidgets('scrolling the block list dismisses the old hover connector', (
    tester,
  ) async {
    await pump(
      tester,
      BlocksDockViewData(
        total: 30,
        groups: [
          for (var i = 0; i < 30; i++) _group('g$i', [_block('b$i')]),
        ],
      ),
      height: 600,
    );
    final pill = find.byKey(const Key('dock-pill-b0'));
    await hoverOver(tester, pill);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('block-hover-card')), findsOneWidget);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(pill),
        scrollDelta: const Offset(0, 80),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('block-hover-card')), findsNothing);
    expect(find.byKey(const Key('dock-preview-connector')), findsNothing);
  });

  for (final locale in ['zh', 'zh_TW', 'en', 'ja', 'ko']) {
    for (final dark in [false, true]) {
      testWidgets('fixed All and divider fit a narrow sidebar $locale $dark', (
        tester,
      ) async {
        await pump(
          tester,
          BlocksDockViewData(
            total: 1,
            chips: const [
              BlocksDockChip(id: 'empty', name: 'Empty category', count: 0),
              BlocksDockChip(id: 'full', name: 'Full category', count: 1),
            ],
            groups: [
              _group('full', [_block('a')]),
            ],
          ),
          width: 300,
          locale: locale,
          dark: dark,
        );
        expect(
          tester.getRect(find.byKey(const Key('dock-chip-all'))).right,
          lessThan(
            tester.getRect(find.byKey(const Key('dock-chips-divider'))).left,
          ),
        );
        expect(
          tester.getTopLeft(find.byKey(const Key('dock-chip-full'))).dx,
          lessThan(
            tester.getTopLeft(find.byKey(const Key('dock-chip-empty'))).dx,
          ),
        );
        expect(tester.takeException(), isNull);
      });
    }
  }
}
