import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/style_explore/style_book.dart';
import 'package:nai_launcher/data/services/style_book_store.dart';
import 'package:nai_launcher/main.dart' show scheduleStyleLabStartup;
import 'package:nai_launcher/presentation/wiring/style_lab_wiring.dart';

void main() {
  testWidgets(
    'main startup rotates the library without opening the page, once per container',
    (tester) async {
      late Directory root;
      late File previous;
      late StyleBookStore store;
      await tester.runAsync(() async {
        root = await Directory.systemTemp.createTemp('style_launch_');
        addTearDown(() => root.delete(recursive: true));
        final book = StyleBook.empty('Test');
        final lib = book.active..favoritesOnly = true;
        lib.add(StyleBlock('ink', 'Ink', true, ['a', 'b', 'c']));
        lib.present(
          StylePlanner.propose(lib.blocks, [], lib.mode, lib.randomState),
          book.scene,
          StyleImage.memory(Uint8List.fromList([1])),
          1,
          'old',
        );
        await StyleBookStore(root).save(book);
        previous = File(lib.current!.image.path!);
        store = StyleBookStore(root);
      });
      final container = ProviderContainer(
        overrides: [styleBookStoreProvider.overrideWith((_) async => store)],
      );
      addTearDown(container.dispose);
      final ready = Completer<void>();
      scheduleStyleLabStartup(container, ready.future);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(previous.existsSync(), isTrue);
      expect(container.exists(styleLabProvider), isFalse);
      expect(container.exists(styleBookStoreProvider), isFalse);
      ready.complete();
      await tester.pump();
      expect(container.exists(styleBookStoreProvider), isTrue);
      // IO and the isolate run on the real clock, while the post-frame
      // callback and its completion futures run on the widget-test clock.
      Future<void> drain(Future<void> operation) async {
        var done = false;
        unawaited(
          operation.then((_) {
            done = true;
          }),
        );
        for (var i = 0; i < 150 && !done; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        expect(done, isTrue);
      }

      await drain(store.flush());
      expect(previous.existsSync(), isFalse);
      expect(container.exists(styleLabProvider), isFalse);
      expect(container.exists(styleBookStoreProvider), isTrue);
      final book = (await tester.runAsync(() => store.load('test')))!;
      final lib = book.active;
      expect(lib.history, isEmpty);
      expect(lib.favoritesOnly, isFalse);
      expect(lib.learningHistory, hasLength(1));
      lib.present(
        StylePlanner.propose(
          lib.blocks,
          lib.learningHistory,
          lib.mode,
          lib.randomState,
        ),
        book.scene,
        StyleImage.memory(Uint8List.fromList([2])),
        2,
        'new',
      );
      await drain(store.save(book));
      scheduleStyleLabStartup(container, ready.future);
      await tester.pumpWidget(const SizedBox.shrink());
      await drain(store.flush());
      await tester.runAsync(() async {
        final current = (await store.load('test')).active.current!;
        expect(current.seed, 2);
        expect(File(current.image.path!).existsSync(), true);
      });
    },
  );
}
