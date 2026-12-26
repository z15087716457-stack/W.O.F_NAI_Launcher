import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/presentation/wiring/image_viewer_backend.dart';
import 'package:nai_launcher/presentation/widgets/common/image_detail/image_detail_data.dart';

ImageDetailData source(String key) => GeneratedImageDetailData(
  imageBytes: Uint8List(0),
  id: key,
  metadata: NaiImageMetadata(prompt: key),
);

ImageViewerBackend backend({
  int count = 300,
  int initial = 100,
  Future<NaiImageMetadata?> Function(ImageDetailData)? metadata,
  Future<bool> Function(String)? delete,
  Future<void> Function(String)? restore,
}) => ImageViewerBackend(
  keys: List.generate(count, (i) => '$i'),
  initialKey: '$initial',
  load: (keys) async => keys.map(source).toList(),
  readMetadata: metadata ?? (image) async => image.metadata,
  deleteImage: delete,
  restoreImage: restore,
);

void main() {
  test('initial window retains position and whole range count', () async {
    final data = backend();
    addTearDown(data.dispose);
    await data.initialize();
    expect(
      data.sources.map((i) => i.identifier),
      List.generate(121, (i) => '${i + 40}'),
    );
    expect(data.position, 100);
    expect(data.total, 300);
    expect(data.metadata?.prompt, '100');
  });

  test('forward and backward extension keep the current identity', () async {
    final data = backend();
    addTearDown(data.dispose);
    await data.initialize();
    await data.loadMore(forward: true);
    await data.loadMore(forward: false);
    expect(data.currentKey, '100');
    expect(data.sources.first.identifier, '0');
    expect(data.sources.last.identifier, '220');
  });

  test('step past loaded edge reads the next window', () async {
    final data = backend(initial: 0);
    addTearDown(data.dispose);
    await data.initialize();
    await data.select('60');
    await data.step(1);
    expect(data.currentKey, '61');
    expect(data.sources.any((i) => i.identifier == '61'), isTrue);
    await data.step(-1);
    expect(data.currentKey, '60');
  });

  test('home and end refer to the entire result, not loaded items', () async {
    final data = backend();
    addTearDown(data.dispose);
    await data.initialize();
    await data.jump(last: true);
    expect(data.currentKey, '299');
    expect(data.position, 299);
    await data.step(1);
    expect(data.currentKey, '299');
    await data.jump(last: false);
    expect(data.currentKey, '0');
    await data.step(-1);
    expect(data.currentKey, '0');
  });

  test('late metadata cannot overwrite the latest selected image', () async {
    final slow = Completer<NaiImageMetadata?>();
    final data = backend(
      metadata: (image) => image.identifier == '100'
          ? slow.future
          : Future.value(image.metadata),
    );
    addTearDown(data.dispose);
    final opening = data.initialize();
    await Future<void>.delayed(Duration.zero);
    await data.select('101');
    slow.complete(const NaiImageMetadata(prompt: 'stale'));
    await opening;
    expect(data.currentKey, '101');
    expect(data.metadata?.prompt, '101');
  });

  test(
    'deleting current image selects next, and last selects previous',
    () async {
      final data = backend(count: 3, initial: 1, delete: (_) async => true);
      addTearDown(data.dispose);
      await data.initialize();
      await data.delete('1');
      expect(data.currentKey, '2');
      expect(data.total, 2);
      await data.delete('2');
      expect(data.currentKey, '0');
      expect(data.total, 1);
      await data.delete('0');
      expect(data.total, 0);
      expect(data.currentKey, isNull);
    },
  );

  test('failed soft delete keeps current image and range unchanged', () async {
    final data = backend(delete: (_) async => false);
    addTearDown(data.dispose);
    await data.initialize();
    await data.delete('100');
    expect(data.total, 300);
    expect(data.currentKey, '100');
    expect(data.undoKey, isNull);
  });

  test(
    'undo restores exactly the last deleted image, not older history',
    () async {
      final restored = <String>[];
      final data = backend(
        delete: (_) async => true,
        restore: (key) async => restored.add(key),
      );
      addTearDown(data.dispose);
      await data.initialize();
      await data.delete('100');
      final firstUndo = data.undoId;
      await data.delete('101');
      expect(data.undoId, isNot(firstUndo));
      await data.undoDelete();
      await data.undoDelete();
      expect(restored, ['101']);
      expect(data.currentKey, '101');
      expect(data.total, 299);
      expect(data.keys, isNot(contains('100')));
    },
  );

  test('repeat delete while pending issues one request', () async {
    var calls = 0;
    final gate = Completer<bool>();
    final data = backend(
      delete: (_) {
        calls++;
        return gate.future;
      },
    );
    addTearDown(data.dispose);
    await data.initialize();
    final first = data.delete('100');
    await data.delete('100');
    gate.complete(true);
    await first;
    expect(calls, 1);
    expect(data.total, 299);
  });

  test('failed restoration retains undo for retry', () async {
    var attempts = 0;
    final data = backend(
      delete: (_) async => true,
      restore: (_) async {
        if (++attempts == 1) throw StateError('unavailable');
      },
    );
    addTearDown(data.dispose);
    await data.initialize();
    await data.delete('100');
    await expectLater(data.undoDelete(), throwsStateError);
    expect(data.undoKey, '100');
    await data.undoDelete();
    expect(data.currentKey, '100');
    expect(data.total, 300);
  });

  test(
    'navigation during delete does not overwrite the new selection',
    () async {
      final gate = Completer<bool>();
      final data = backend(delete: (_) => gate.future);
      addTearDown(data.dispose);
      await data.initialize();
      final deleting = data.delete('100');
      await data.select('105');
      gate.complete(true);
      await deleting;
      expect(data.currentKey, '105');
      expect(data.metadata?.prompt, '105');
    },
  );

  test(
    'dismissing undo does not physically delete or restore anything',
    () async {
      final restored = <String>[];
      final data = backend(
        delete: (_) async => true,
        restore: (key) async => restored.add(key),
      );
      addTearDown(data.dispose);
      await data.initialize();
      await data.delete('100');
      data.dismissUndo();
      await data.undoDelete();
      expect(restored, isEmpty);
      expect(data.total, 299);
    },
  );

  test(
    'V3: deleting before window during in-flight forward loadMore does not skip boundary key k7',
    () async {
      final keys = [for (var i = 0; i < 12; i++) 'k$i'];
      Completer<List<ImageDetailData>>? pendingLoad;
      var loadRound = 0;
      final data = ImageViewerBackend(
        keys: keys,
        initialKey: 'k0',
        pageSize: 3,
        load: (batch) {
          loadRound++;
          if (loadRound == 2) {
            pendingLoad = Completer<List<ImageDetailData>>();
            return pendingLoad!.future;
          }
          return Future.value(batch.map(source).toList());
        },
        readMetadata: (_) async => null,
        deleteImage: (_) async => true,
      );
      addTearDown(data.dispose);

      await data.initialize();
      final inflight = data.loadMore(forward: true);
      expect(pendingLoad, isNotNull);

      expect(await data.delete('k0'), isTrue);
      pendingLoad!.complete(['k4', 'k5', 'k6'].map(source).toList());
      await inflight;

      // 连续继续向后分页，键列表与 sources 均必须完整覆盖 k1..k9，不得跳过或重复 k7。
      await data.loadMore(forward: true);
      await data.loadMore(forward: true);
      final ids = data.sources.map((i) => i.identifier).toList();
      expect(data.keys.contains('k7'), isTrue);
      expect(
        ids,
        containsAll(['k1', 'k2', 'k3', 'k4', 'k5', 'k6', 'k7', 'k8', 'k9']),
      );
      expect(ids.toSet().length, ids.length);
    },
  );

  test(
    'V3: deleting before window during in-flight backward loadMore keeps sources aligned',
    () async {
      final keys = [for (var i = 0; i < 12; i++) 'k$i'];
      Completer<List<ImageDetailData>>? pendingLoad;
      var loadRound = 0;
      final data = ImageViewerBackend(
        keys: keys,
        initialKey: 'k8',
        pageSize: 3,
        load: (batch) {
          loadRound++;
          if (loadRound == 2) {
            pendingLoad = Completer<List<ImageDetailData>>();
            return pendingLoad!.future;
          }
          return Future.value(batch.map(source).toList());
        },
        readMetadata: (_) async => null,
        deleteImage: (_) async => true,
      );
      addTearDown(data.dispose);

      await data.initialize();
      final inflight = data.loadMore(forward: false);
      expect(pendingLoad, isNotNull);

      expect(await data.delete('k0'), isTrue);
      pendingLoad!.complete(['k2', 'k3', 'k4'].map(source).toList());
      await inflight;

      await data.loadMore(forward: false);
      await data.loadMore(forward: false);
      final ids = data.sources.map((i) => i.identifier).toList();
      expect(ids.toSet().length, ids.length);
      expect(
        ids,
        containsAll([
          'k1',
          'k2',
          'k3',
          'k4',
          'k5',
          'k6',
          'k7',
          'k8',
          'k9',
          'k10',
          'k11',
        ]),
      );
    },
  );

  test(
    'V3: undoDelete during in-flight forward loadMore invalidates stale window bounds',
    () async {
      final keys = [for (var i = 0; i < 12; i++) 'k$i'];
      Completer<List<ImageDetailData>>? pendingLoad;
      final restoreGate = Completer<void>();
      var loadRound = 0;
      final data = ImageViewerBackend(
        keys: keys,
        initialKey: 'k0',
        pageSize: 3,
        load: (batch) {
          loadRound++;
          if (loadRound == 2) {
            pendingLoad = Completer<List<ImageDetailData>>();
            return pendingLoad!.future;
          }
          return Future.value(batch.map(source).toList());
        },
        readMetadata: (_) async => null,
        deleteImage: (_) async => true,
        restoreImage: (_) => restoreGate.future,
      );
      addTearDown(data.dispose);

      await data.initialize();
      expect(await data.delete('k0'), isTrue);

      final inflight = data.loadMore(forward: true);
      expect(pendingLoad, isNotNull);

      // 恢复期间切换选中项，使 undoDelete 跳过 resetWindow，真实检验过期窗口守卫。
      final undoing = data.undoDelete();
      await data.select('k2');
      restoreGate.complete();
      await undoing;

      pendingLoad!.complete(['k4', 'k5', 'k6'].map(source).toList());
      await inflight;

      await data.loadMore(forward: true);
      await data.loadMore(forward: true);
      final ids = data.sources.map((i) => i.identifier).toList();
      expect(ids.toSet().length, ids.length);
      expect(
        ids,
        containsAll([
          'k0',
          'k1',
          'k2',
          'k3',
          'k4',
          'k5',
          'k6',
          'k7',
          'k8',
          'k9',
        ]),
      );
    },
  );
}
