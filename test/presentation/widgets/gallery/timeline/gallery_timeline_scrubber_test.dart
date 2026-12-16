import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:nai_launcher/data/services/gallery/gallery_group_mode.dart';
import 'package:nai_launcher/data/services/gallery/gallery_view_mode.dart';
import 'package:nai_launcher/data/services/gallery/unified_gallery_service.dart';
import 'package:nai_launcher/presentation/widgets/gallery/timeline/gallery_timeline_layout.dart';
import 'package:nai_launcher/presentation/widgets/gallery/timeline/gallery_timeline_scale.dart';
import 'package:nai_launcher/presentation/widgets/gallery/timeline/gallery_timeline_scrubber.dart';

void main() {
  setUpAll(() => initializeDateFormatting());
  final entries = List.generate(
    801,
    (i) => GalleryTimelineEntry(
      path: 'image-$i',
      modifiedAt: DateTime(
        2026,
        8,
        17,
        9,
        47,
      ).subtract(Duration(minutes: i * 19)),
      width: 100 + i % 3 * 50,
      height: 140,
    ),
  );

  test(
    'ruler zooms through calendar days to the actual image minutes, either order',
    () {
      for (final list in [entries, entries.reversed.toList()]) {
        final full = GalleryTimelineScale(list, 0, 800, 600);
        final days = GalleryTimelineScale(list, 140, 500, 600);
        final fine = GalleryTimelineScale(list, 392, 16, 600);
        expect(full.marks('en', 0).first.label, '2026');
        expect(days.marks('en', 0).first.label, matches(r'^8/\d+$'));
        final marks = fine.marks('en', 400);
        expect(marks, hasLength(17));
        expect(marks[8].label, '3:07');
        for (final mark in marks) {
          expect(
            mark.label,
            DateFormat('H:mm').format(list[mark.index].modifiedAt),
          );
        }
      }
    },
  );

  test('only a single-digit hour loses its leading zero', () {
    final photos = [
      for (final hour in [0, 9, 10, 23, 24])
        GalleryTimelineEntry(
          path: 'hour-$hour',
          modifiedAt: DateTime(2026, 8, 17, hour, 7),
        ),
    ];
    final scale = GalleryTimelineScale(photos, 0, 3, 300);
    for (final locale in ['zh', 'en', 'ja']) {
      expect(scale.marks(locale, 1).map((mark) => mark.label), [
        '0:07',
        '9:07',
        '10:07',
        '23:07',
      ]);
    }
  });

  test(
    'dense photos retain individual dots and give the picked photo priority',
    () {
      final batch = List.generate(
        26,
        (i) => GalleryTimelineEntry(
          path: 'batch-$i',
          modifiedAt: DateTime(2026, 2, 10, 6, 3, i),
        ),
      );
      final marks = GalleryTimelineScale(batch, 2, 20, 300).marks('en', 12);
      expect(marks, hasLength(21));
      expect(marks[10].label, '6:03');
      expect(marks.where((mark) => mark.label != null), hasLength(1));
    },
  );

  final rail = find.byKey(const Key('gallery-timeline-scrubber'));
  final thumb = find.byKey(const Key('gallery-timeline-scrubber-thumb'));
  late ScrollController scroll;
  late GalleryTimelineLayout layout;
  final requested = <int>[];
  setUp(() {
    scroll = ScrollController();
    requested.clear();
  });
  tearDown(() => scroll.dispose());

  Future<void> pump(
    WidgetTester t, {
    GalleryGroupMode group = GalleryGroupMode.month,
    GalleryViewMode view = GalleryViewMode.grid,
  }) async {
    layout = computeGalleryTimelineLayout(
      entries: entries,
      viewMode: view,
      groupMode: group,
      width: 800,
      tileSize: 130,
      rightPadding: galleryTimelineRightPadding,
    );
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: SingleChildScrollView(
                  controller: scroll,
                  child: SizedBox(height: layout.extent, width: 800),
                ),
              ),
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: galleryTimelineRightPadding,
                child: GalleryTimelineScrubber(
                  layout: layout,
                  entries: entries,
                  groupMode: group,
                  scrollController: scroll,
                  thumbnail: (i) {
                    requested.add(i);
                    return null;
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await t.pump();
  }

  Future<void> wheel(WidgetTester t, Offset at, double amount) async {
    await t.sendEventToBinding(
      PointerScrollEvent(position: at, scrollDelta: Offset(0, amount)),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 160));
  }

  Future<void> zoom(WidgetTester t, Offset at) async {
    for (var i = 0; i < 3; i++) {
      await wheel(t, at, -200);
    }
    await t.pump(const Duration(milliseconds: 120));
    await t.pump();
  }

  testWidgets(
    'wheel anchors on the photo without scrolling and snaps within a row',
    (t) async {
      await pump(t);
      final anchor = t.getCenter(rail) + const Offset(0, -143);
      final visible = find.descendant(
        of: rail,
        matching: find.textContaining('18:27'),
      );
      await zoom(t, anchor);
      expect(scroll.offset, 0);
      expect(requested.last, 200);
      expect(visible, findsWidgets);
      final row = layout.tiles[200].top;
      expect(layout.tiles[201].top, row);
      for (final i in [200, 201]) {
        final label = DateFormat('H:mm').format(entries[i].modifiedAt);
        final mark = find.descendant(of: rail, matching: find.text(label));
        await t.tap(mark);
        await t.pump();
        expect(scroll.offset, row - layout.headerHeight);
        expect(t.getCenter(thumb).dy, closeTo(t.getCenter(mark).dy, .1));
      }
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('zooming back out and changing groups restore the full scale', (
    t,
  ) async {
    await pump(t);
    final center = t.getCenter(rail);
    final year = find.descendant(of: rail, matching: find.text('2026'));
    await zoom(t, center);
    expect(year, findsNothing);
    expect(thumb, findsNothing);
    // The viewport is outside the zoomed range. The arrow returns to it.
    await t.tapAt(t.getTopRight(rail) + const Offset(-8, 14));
    await t.pump();
    expect(thumb, findsOneWidget);
    expect(scroll.offset, 0);
    await t.tapAt(center);
    await t.pump();
    final picked = scroll.offset;
    for (var i = 0; i < 3; i++) {
      await wheel(t, center, 200);
    }
    expect(year, findsOneWidget);
    expect(scroll.offset, picked);
    await zoom(t, center);
    expect(year, findsNothing);
    await pump(t, group: GalleryGroupMode.day);
    expect(year, findsOneWidget);
    expect(thumb, findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('cancelling a pointer stops auto-pan at the edge', (t) async {
    await pump(t);
    final center = t.getCenter(rail);
    await zoom(t, center);
    final drag = await t.startGesture(center, kind: PointerDeviceKind.mouse);
    await drag.moveTo(t.getBottomRight(rail) - const Offset(6, 4));
    await t.pump();
    await drag.cancel();
    final stopped = scroll.offset;
    await t.pumpAndSettle();
    expect(scroll.offset, stopped);
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final view in GalleryViewMode.values) {
    testWidgets(
      'edge drag follows a stationary pointer, stops in center and on release ($view)',
      (t) async {
        await pump(t, view: view);
        final center = t.getCenter(rail);
        await zoom(t, center);
        final drag = await t.startGesture(
          center,
          kind: PointerDeviceKind.mouse,
        );
        Future<void> advance() async {
          for (var i = 0; i < 24; i++) {
            await t.pump(const Duration(milliseconds: 40));
          }
        }

        await drag.moveTo(t.getBottomRight(rail) - const Offset(6, 1));
        final down = scroll.offset;
        await advance();
        expect(scroll.offset, greaterThan(down));
        await drag.moveTo(center);
        final middle = scroll.offset;
        await advance();
        expect(scroll.offset, middle);
        await drag.moveTo(t.getTopRight(rail) - const Offset(6, 40));
        final up = scroll.offset;
        await advance();
        expect(scroll.offset, lessThan(up));
        await drag.up();
        final released = scroll.offset;
        await advance();
        expect(scroll.offset, released);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'ungrouped results keep the position slider and the grid owns its wheel',
    (t) async {
      await pump(t, group: GalleryGroupMode.none);
      final center = t.getCenter(rail);
      await zoom(t, center);
      expect(requested, isEmpty);
      expect(
        find.descendant(of: rail, matching: find.byType(Text)),
        findsNothing,
      );
      await t.tapAt(center);
      expect(scroll.offset, scroll.position.maxScrollExtent / 2);
      final before = scroll.offset;
      await wheel(t, const Offset(300, 300), 90);
      expect(scroll.offset, greaterThan(before));
    },
  );
}
