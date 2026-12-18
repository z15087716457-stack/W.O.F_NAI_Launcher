import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/data/models/style_explore/style_book.dart';
import 'package:nai_launcher/data/services/style_book_store.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/style_lab/style_lab_page.dart';

void main() {
  late StyleBook book;
  late StateSetter update;
  late bool busy;
  StyleFrame? saved;
  setUp(() {
    busy = false;
    saved = null;
    book = StyleBook.empty('Frames');
    book.active.add(StyleBlock('ink', 'Ink', true, ['ink']));
  });

  StyleFrame add(int width) {
    final photo = img.Image(width: width, height: 480);
    final frame = StyleFrame(
      StyleSignal([], StyleMode.auto, StyleRoute.local),
      book.scene,
      StyleImage.memory(img.encodePng(photo)),
      width,
      'sky',
    );
    book.active.history.add(frame);
    return frame;
  }

  Future<void> open(WidgetTester t, {bool dark = true}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1440, 900);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: dark ? GeistTheme.dark : GeistTheme.light,
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: StatefulBuilder(
          builder: (context, refresh) {
            update = refresh;
            return StyleLabPage(
              book: book,
              quota: ({required openRight}) => const SizedBox(),
              generate: () => refresh(() => busy = true),
              cancel: () => refresh(() => busy = false),
              changed: () => refresh(() {}),
              pick: () async => null,
              save: (frame) async {
                saved = frame;
                return true;
              },
              blockPicker: (_) => const SizedBox(),
              readBlock: (_) => null,
            );
          },
        ),
      ),
    );
    await waitFor(t, () => stage(t) == (320, 240));
  }

  for (final button in ['like', 'generate']) {
    testWidgets('first $button after saving keeps both decoded images', (
      t,
    ) async {
      final frame = add(320);
      await open(t);
      final dir = Directory.systemTemp.createTempSync('lab-frames-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final before = t
          .widgetList<RawImage>(images)
          .map((i) => i.image)
          .toList();
      await t.runAsync(() => StyleBookStore(dir).save(book));
      expect(frame.image.bytes, isNull);
      expect(File(frame.image.path!).existsSync(), isTrue);
      await t.tap(find.byKey(Key('style-$button')));
      await t.pump();
      expect(button == 'like' ? frame.liked : busy, isTrue);
      expect(stage(t), (320, 240));
      expect(
        t.widgetList<RawImage>(images).map((i) => i.image),
        orderedEquals(before),
      );
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'main image and atmosphere switch together without a dark frame',
    (t) async {
      add(320);
      await open(t);
      update(() => add(480));
      await t.pump();
      await waitFor(t, () {
        final pair = stage(t);
        expect(pair, anyOf((320, 240), (480, 160)));
        expect(
          t.widgetList<RawImage>(images).every((i) => i.image != null),
          isTrue,
        );
        final button = find.byKey(const Key('style-generate'));
        expect(
          t
              .widget<Opacity>(
                find.ancestor(of: button, matching: find.byType(Opacity)).first,
              )
              .opacity,
          1,
        );
        return pair == (480, 160);
      });
      expect(
        t.widgetList<RawImage>(images).map((i) => i.image?.width),
        contains(180),
      );
    },
  );

  testWidgets('save and like target the image that is actually visible', (
    t,
  ) async {
    final first = add(320);
    await open(t, dark: false);
    final next = add(480);
    update(() {});
    await t.pump();
    final visible = stage(t) == (320, 240) ? first : next;
    await t.sendKeyEvent(LogicalKeyboardKey.keyS);
    await t.sendKeyEvent(LogicalKeyboardKey.keyL);
    expect(saved, same(visible));
    expect(book.active.liked.single, same(visible));
    await waitFor(t, () => stage(t) == (480, 160));
    await t.tap(find.byKey(const Key('style-save')));
    await t.pump();
    expect(saved, same(next));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'a superseded image cannot replace a newer result or leak across libraries',
    (t) async {
      add(320);
      await open(t);
      update(() => add(400));
      await t.pump();
      update(() => add(480));
      await t.pump();
      await waitFor(t, () {
        final pair = stage(t);
        expect(pair, anyOf((320, 240), (400, 192), (480, 160)));
        return pair == (480, 160);
      });
      update(() => add(640));
      await t.pump();
      update(() => book.create('Empty'));
      await t.pump();
      expect(images, findsNothing);
      await t.pumpWidget(const SizedBox());
      await waitFor(t, () => imageCache.pendingImageCount == 0);
      await t.pump();
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('compare with a stored picture and return to the current one', (
    t,
  ) async {
    book.active.rate(add(480), StyleVote.like);
    add(320);
    final dir = Directory.systemTemp.createTempSync('lab-compare-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = StyleBookStore(dir);
    await t.runAsync(() async {
      await store.save(book);
      book = await store.load('fallback');
    });
    await open(t);
    final hold = await t.startGesture(
      t.getCenter(find.byKey(const Key('style-compare'))),
    );
    await t.pump();
    await waitFor(t, () {
      final pair = stage(t);
      expect(pair, anyOf((320, 240), (480, 160)));
      return pair == (480, 160);
    });
    await hold.up();
    await t.pump();
    await waitFor(t, () => stage(t) == (320, 240));
    expect(find.byKey(const Key('style-compare-pill')), findsNothing);
    expect(book.active.liked.single, same(book.active.history.first));
  });

  testWidgets('a corrupt result does not keep the old image as the new one', (
    t,
  ) async {
    add(320);
    await open(t);
    late StyleFrame bad;
    update(() {
      bad = add(480);
      bad.image.bytes = Uint8List.fromList([1, 2, 3]);
    });
    await t.pump();
    await waitFor(t, () => stage(t) == (null, null));
    expect(t.takeException(), isNull);
    expect(imageCache.statusForKey(bad.image).pending, isFalse);
    update(() => add(400));
    await t.pump();
    await waitFor(t, () => stage(t) == (400, 192));
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'release during cold comparison leaves the current picture in place',
    (t) async {
      book.active.rate(add(480), StyleVote.like);
      add(320);
      await open(t);
      await t.sendKeyDownEvent(LogicalKeyboardKey.space);
      await t.pump();
      expect(find.byKey(const Key('style-compare-pill')), findsOneWidget);
      expect(stage(t), anyOf((320, 240), (480, 160)));
      await t.sendKeyUpEvent(LogicalKeyboardKey.space);
      await t.pump();
      expect(stage(t), (320, 240));
      await waitFor(t, () => imageCache.pendingImageCount == 0);
      await t.pump();
      expect(find.byKey(const Key('style-compare-pill')), findsNothing);
      expect(stage(t), (320, 240));
    },
  );

  testWidgets(
    'browsing an older frame survives compare hold and jumps to a new result',
    (t) async {
      book.active.rate(add(480), StyleVote.like);
      add(400);
      add(320);
      await open(t);
      await waitFor(t, () => stage(t) == (320, 240));

      final stageFinder = find.byKey(const Key('style-stage-feed'));
      t.binding.handlePointerEvent(
        PointerScrollEvent(
          position: t.getCenter(stageFinder),
          scrollDelta: const Offset(0, 120),
        ),
      );
      await t.pumpAndSettle();
      await waitFor(t, () => stage(t) == (400, 192));
      expect(find.text('2 / 3'), findsOneWidget);

      // Hold Space to peek at the liked frame (480), then release back to 400.
      await t.sendKeyDownEvent(LogicalKeyboardKey.space);
      await t.pump();
      await waitFor(t, () => stage(t) == (480, 160));
      expect(find.byKey(const Key('style-compare-pill')), findsOneWidget);

      await t.sendKeyUpEvent(LogicalKeyboardKey.space);
      await t.pump();
      await waitFor(t, () => stage(t) == (400, 192));
      expect(find.byKey(const Key('style-compare-pill')), findsNothing);
      expect(find.text('2 / 3'), findsOneWidget);

      // Generating a new landscape frame jumps cleanly back to latest and fits
      // the frame shadow to the decoded image ratio (640x480) rather than portrait scene params.
      update(() => add(640));
      await t.pump();
      await waitFor(t, () => stage(t) == (640, 120));
      expect(find.byKey(const Key('style-feed-pill')), findsNothing);
      expect(
        t
            .widget<AspectRatio>(find.byKey(const Key('style-stage-aspect')))
            .aspectRatio,
        closeTo(640 / 480, 0.01),
      );
    },
  );
}

final images = find.descendant(
  of: find.byType(StyleLabPage),
  matching: find.byType(RawImage),
);

// Each source has a different width. Its 160px atmosphere has a corresponding height.
(int?, int?) stage(WidgetTester t) {
  final decoded = t.widgetList<RawImage>(images).map((i) => i.image);
  return (
    decoded.where((i) => (i?.width ?? 0) > 180).firstOrNull?.width,
    decoded.where((i) => i?.width == 160).firstOrNull?.height,
  );
}

Future<void> waitFor(WidgetTester t, bool Function() ready) async {
  for (var i = 0; i < 100; i++) {
    if (ready()) return;
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await t.pump(const Duration(milliseconds: 16));
  }
  fail('Timed out decoding the scene. Last frame: ${stage(t)}');
}
