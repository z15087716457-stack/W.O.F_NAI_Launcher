import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/services/gallery/gallery_group_mode.dart';
import 'package:nai_launcher/data/services/gallery/gallery_view_mode.dart';
import 'package:nai_launcher/data/services/gallery/unified_gallery_service.dart';
import 'package:nai_launcher/presentation/providers/gallery_stacks_provider.dart';
import 'package:nai_launcher/presentation/providers/local_gallery_provider.dart';
import 'package:nai_launcher/presentation/widgets/gallery/timeline/gallery_stack_layout.dart';
import 'package:nai_launcher/presentation/widgets/gallery/timeline/gallery_stack_widgets.dart';

void main() {
  final entries = List.generate(
    55,
    (i) => GalleryTimelineEntry(
      path: 'image$i.png',
      modifiedAt: DateTime(2026, 12, 20).subtract(Duration(hours: i * 42)),
      width: i % 3 == 0 ? 1040 : 832,
      height: 1216,
    ),
  );
  final book = GalleryStackBook([
    for (final i in [0, 1, 45])
      {'file_path': entries[i].path, 'stack': 'a', 'pinned': i == 45 ? 1 : 0},
    for (var i = 4; i < 14; i++) {'file_path': entries[i].path, 'stack': 'b'},
    for (var i = 15; i < 29; i++) {'file_path': entries[i].path, 'stack': 'c'},
  ]);
  final timeline = GalleryTimeline(entries, datasetId: 1);
  final groups = book.project(entries);

  test('masonry fills the remaining columns before a full-width expansion', () {
    final library = [
      for (final i in [4, 0, 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13])
        entries[i],
    ];
    final visible = book.project(library);
    final view = GalleryStackLayout.build(
      state: LocalGalleryState(
        timeline: GalleryTimeline(library, datasetId: 7),
        viewMode: GalleryViewMode.masonry,
        groupMode: GalleryGroupMode.none,
        columnWidth: 190,
      ),
      width: 705,
      book: book,
      groups: visible,
      open: {'b'},
    );
    final panel = view.frames['b']!;
    expect(
      view.layout.tiles
          .where((r) => r.top == view.layout.tiles.first.top)
          .length,
      3,
    );
    expect(view.layout.tiles.first.bottom, lessThan(panel.bounds.top));
  });

  test('detached sources cannot inflate gallery stack counts', () {
    final active = GalleryStackBook(
      [
        for (final i in [0, 1, 2, 3, 4])
          {
            'file_path': entries[i].path,
            'stack': i < 3 ? 'visible' : 'detached',
          },
      ],
      tracked: [entries[0].path, entries[1].path, entries[4].path],
    );
    expect(active.sizes, {'visible': 2});
    expect(active.ids.length, 2);
  });
  for (final mode in GalleryViewMode.values) {
    test(
      '$mode: downward drawers, Scheme A alignment, dates, scroll window and hit test',
      () {
        for (final width in [330.0, 685.0, 1130.0, 1940.0]) {
          for (final dates in [GalleryGroupMode.month, GalleryGroupMode.none]) {
            final state = LocalGalleryState(
              timeline: timeline,
              viewMode: mode,
              groupMode: dates,
              columnWidth: 190,
            );
            final view = GalleryStackLayout.build(
              state: state,
              width: width,
              book: book,
              groups: groups,
              open: {'a', 'b', 'c'},
            );
            final layout = view.layout;
            // 所有图组统一纯向下展开：未撑满单行走紧凑居中抽屉，撑满或多行自动通栏
            if (width <= 330) {
              expect(view.frames['a']!.compact, isFalse);
            } else if (width >= 1130) {
              expect(view.frames['a']!.compact, isTrue);
            }
            if (width <= 1130) {
              expect(view.frames['b']!.compact, isFalse);
            }
            expect(view.frames['c']!.compact, isFalse);
            expect(view.entries.first.path, entries[45].path);
            expect(view.entries.first.modifiedAt, entries.first.modifiedAt);
            expect(
              layout.sections.expand((s) => s.paths!).toSet(),
              entries.map((e) => e.path).toSet(),
            );
            expect(
              layout.sections.fold<int>(0, (a, s) => a + s.count),
              entries.length,
            );
            expect(layout.tiles.length, view.entries.length);
            for (final (i, r) in layout.tiles.indexed) {
              expect(r.left, greaterThanOrEqualTo(15.999));
              expect(r.right, lessThanOrEqualTo(width - 55.999));
              expect(r.width, greaterThan(0));
              expect(r.bottom, lessThanOrEqualTo(layout.extent));
              expect(layout.indexAt(r.center), i);
              for (final other in layout.tiles.skip(i + 1)) {
                expect(
                  r.overlaps(other),
                  isFalse,
                  reason: '$r overlaps $other',
                );
              }
            }
            for (final f in view.frames.values) {
              expect(f.bounds.left, greaterThanOrEqualTo(15.999));
              expect(f.bounds.right, lessThanOrEqualTo(width - 55.999));
              expect(f.anchorRelX, inInclusiveRange(0.0, f.bounds.width));
              final junction = Rect.fromLTWH(
                f.bounds.left,
                f.bounds.top,
                f.bounds.width,
                stackJunctionHeight,
              );
              expect(layout.tiles.any(junction.overlaps), isFalse);
            }
          }
        }
      },
    );
  }

  test(
    'Scheme A aligns compact single-row drawers under left, center and right covers',
    () {
      // 满行共 9 个槽位（左右各 1 个 2 张堆叠、中间 1 个 3 张堆叠、穿插 6 张单图），确保 R 紧贴行尾右缘
      final rowEntries = List.generate(
        13,
        (i) => GalleryTimelineEntry(
          path: 'row-$i.png',
          modifiedAt: DateTime(2026, 12, 25, 12).subtract(Duration(minutes: i)),
          width: 832,
          height: 1216,
        ),
      );
      final rowBook = GalleryStackBook([
        for (final i in [0, 1]) {'file_path': rowEntries[i].path, 'stack': 'L'},
        for (final i in [5, 6, 7])
          {'file_path': rowEntries[i].path, 'stack': 'C'},
        for (final i in [11, 12])
          {'file_path': rowEntries[i].path, 'stack': 'R'},
      ]);
      final rowGroups = rowBook.project(rowEntries);
      final state = LocalGalleryState(
        timeline: GalleryTimeline(rowEntries, datasetId: 99),
        viewMode: GalleryViewMode.justified,
        groupMode: GalleryGroupMode.none,
        columnWidth: 180,
      );
      const width = 1200.0; // content area [16, 1144], contentWidth = 1128

      final leftView = GalleryStackLayout.build(
        state: state,
        width: width,
        book: rowBook,
        groups: rowGroups,
        open: {'L'},
      );
      final leftFrame = leftView.frames['L']!;
      expect(leftFrame.compact, isTrue);
      expect(leftFrame.bounds.left, closeTo(16.0, 0.01));
      expect(
        leftFrame.bounds.left + leftFrame.anchorRelX,
        closeTo(leftView.layout.tiles[leftFrame.coverIndex].center.dx, 0.5),
      );

      final centerView = GalleryStackLayout.build(
        state: state,
        width: width,
        book: rowBook,
        groups: rowGroups,
        open: {'C'},
      );
      final centerFrame = centerView.frames['C']!;
      final centerCover = centerView.layout.tiles[centerFrame.coverIndex];
      expect(centerFrame.compact, isTrue);
      expect(centerFrame.bounds.center.dx, closeTo(centerCover.center.dx, 1.0));
      expect(
        centerFrame.anchorRelX,
        closeTo(centerFrame.bounds.width / 2, 1.0),
      );

      final rightView = GalleryStackLayout.build(
        state: state,
        width: width,
        book: rowBook,
        groups: rowGroups,
        open: {'R'},
      );
      final rightFrame = rightView.frames['R']!;
      final rightCover = rightView.layout.tiles[rightFrame.coverIndex];
      expect(rightCover.right, closeTo(width - 56.0, 1.0));
      expect(rightFrame.compact, isTrue);
      expect(rightFrame.bounds.right, closeTo(width - 56.0, 0.01));
      expect(
        rightFrame.bounds.left + rightFrame.anchorRelX,
        closeTo(rightCover.center.dx, 0.5),
      );
    },
  );

  test('filtered stacks never select or show the hidden cover', () {
    final matches = entries.take(4).toList();
    final filtered = book.project(matches);
    final stack = filtered['a']!;
    expect(stack.cover.path, entries.first.path);
    expect(stack.partial, isTrue);
    expect(stack.paths, [entries[0].path, entries[1].path]);
    expect(book.project([entries[0]]), isEmpty);
    final scope = GalleryTimeline(matches, datasetId: 2);
    final view = GalleryStackLayout.build(
      state: LocalGalleryState(timeline: scope),
      width: 820,
      book: book,
      groups: filtered,
      open: {},
    );
    expect(view.entries.length, 3);
    expect(view.pathsAt(0), stack.paths);
    expect(view.indexOf(entries[1].path, scope), 0);
    expect(view.indexOf(entries[45].path, scope), -1);
  });

  test(
    'native gallery payload: selected drop, stack merge, single move and external rejection',
    () {
      StackDropPlan? drop(
        List<int> inputs,
        int target, {
        String source = 'gallery_internal',
      }) => StackDropPlan.resolve(
        data: {
          'source': source,
          'path': entries[inputs.first].path,
          'paths': [for (final i in inputs) entries[i].path],
        },
        target: entries[target].path,
        group: groups[book.idFor(entries[target].path)],
        timeline: timeline,
      );
      expect(drop([2], 3)!.cover, entries[3].path);
      expect(drop([2, 3, 30], 3)!.paths.length, 3);
      expect(drop([2, 3, 30], 31)!.paths.length, 4);
      expect(drop([2], 2), isNull);
      expect(drop([2], 3, source: 'history_internal'), isNull);
      expect(drop([0], 1), isNull);
      expect(drop([0], 4)!.paths.length, 11);
      final merge = drop([4, 5, 6, 7, 8, 9, 10, 11, 12, 13], 1)!;
      expect(merge.paths.length, 13);
      expect(merge.destination, 'a');
      expect(merge.cover, entries[45].path);
    },
  );

  test('50k photos remain virtualized inside a large open stack', () {
    final all = List.generate(
      50000,
      (i) => GalleryTimelineEntry(
        path: 'photo-$i',
        modifiedAt: entries.first.modifiedAt,
        width: 832,
        height: 1216,
      ),
    );
    final book = GalleryStackBook([
      for (final e in all.take(5000)) {'file_path': e.path, 'stack': 'big'},
    ]);
    final state = LocalGalleryState(
      timeline: GalleryTimeline(all, datasetId: 4),
    );
    final view = GalleryStackLayout.build(
      state: state,
      width: 1360,
      book: book,
      groups: book.project(all),
      open: {'big'},
    );
    expect(view.layout.tiles.length, 50001);
    final indices = view.layout.indicesIn(10000, 10900);
    expect(indices.length, inInclusiveRange(10, 60));
    expect(indices.every((i) => i <= 5000), isTrue);
    expect(view.layout.indexAt(view.layout.tiles.last.center), 50000);
  });

  test('GalleryStacks strictly allows only one open stack at a time', () {
    final stacks = GalleryStacks(initial: book);

    stacks.toggle('a');
    expect(stacks.open, {'a'});

    // 任意新图组展开都会互斥收起前一个图组（不再区分大小图组）
    stacks.toggle('b');
    expect(stacks.open, {'b'});

    stacks.toggle('c');
    expect(stacks.open, {'c'});

    // 再次点击同一图组收起
    stacks.toggle('c');
    expect(stacks.open, isEmpty);
  });

  test(
    'cached GalleryStackBase supports animated drawerHeights clipping and lower row shift',
    () {
      for (final mode in GalleryViewMode.values) {
        final state = LocalGalleryState(
          timeline: timeline,
          viewMode: mode,
          groupMode: GalleryGroupMode.month,
          columnWidth: 190,
        );
        final base = GalleryStackBase.build(
          state: state,
          width: 1130,
          book: book,
          groups: groups,
        );
        final collapsed = base.resolve(const {});
        final full = base.resolve({'b'});
        final fullFrame = full.frames['b']!;
        final partialHeight = fullFrame.fullBounds.height * 0.35;
        final mid = base.resolve({'b'}, drawerHeights: {'b': partialHeight});
        final midFrame = mid.frames['b']!;

        expect(midFrame.bounds.height, closeTo(partialHeight, 0.01));
        expect(
          midFrame.fullBounds.height,
          closeTo(fullFrame.fullBounds.height, 0.01),
        );
        expect(mid.layout.extent, greaterThan(collapsed.layout.extent));
        expect(mid.layout.extent, lessThan(full.layout.extent));

        // 被剪裁在 partialHeight 以下的抽屉成员不应出现在可见查询中
        final visibleInPanel = mid.layout.indicesIn(
          midFrame.bounds.top,
          midFrame.bounds.bottom + 400,
        );
        for (final i in visibleInPanel) {
          if (i >= midFrame.first && i <= midFrame.last) {
            expect(mid.layout.tiles[i].top, lessThan(midFrame.bounds.bottom));
          }
        }
      }
    },
  );
}
