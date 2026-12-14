import 'dart:io';
import 'dart:convert';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/data/services/gallery/gallery_trash_service.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:nai_launcher/data/services/gallery/gallery_delete_pool_store.dart';

class _RejectStore extends InMemorySharedPreferencesStore {
  _RejectStore(super.data) : super.withData();
  @override
  Future<bool> setValue(String type, String key, Object value) async => false;
}

/// 删除池 store 单元测试（SharedPreferences mock + 真实临时文件）
void main() {
  const store = GalleryDeletePoolStore();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('load returns empty list when nothing stored', () async {
    expect(await store.load(), isEmpty);
  });

  test('addAll persists paths and deduplicates', () async {
    await store.addAll(['a.png', 'b.png']);
    await store.addAll(['b.png', 'c.png']);

    final paths = await store.load();
    expect(paths, ['a.png', 'b.png', 'c.png']);
  });

  test(
    'failed undo keeps its pending paths recoverable without adding nonmembers',
    () async {
      await store.addAll(['a.png', 'b.png']);
      await expectLater(
        store.restore(['a.png', 'not-pending.png'], () async {
          expect(await store.load(), ['b.png']);
          throw StateError('index unavailable');
        }),
        throwsStateError,
      );
      expect(await store.load(), unorderedEquals(['a.png', 'b.png']));
    },
  );

  test('removeAll is idempotent and removes only requested paths', () async {
    await store.addAll(['a.png', 'b.png', 'c.png']);

    await store.removeAll(['b.png', 'missing.png']);
    expect(await store.load(), ['a.png', 'c.png']);

    // 幂等：再删一次无变化
    await store.removeAll(['b.png']);
    expect(await store.load(), ['a.png', 'c.png']);
  });

  test(
    'restore preserves other pending files and removes cleanup before exposing index',
    () async {
      await store.addAll(['a.png', 'b.png']);
      var restored = false;
      await store.restore(['a.png'], () async {
        expect(await store.load(), ['b.png']);
        restored = true;
      });
      expect(restored, true);
      expect(await store.load(), ['b.png']);
    },
  );

  test('rejected durable pool write never exposes restored index', () async {
    await store.addAll(['a.png']);
    final platform = SharedPreferencesStorePlatform.instance;
    SharedPreferencesStorePlatform.instance = _RejectStore({});
    var restored = false;
    try {
      await expectLater(
        store.restore(['a.png'], () async => restored = true),
        throwsStateError,
      );
      expect(restored, false);
    } finally {
      SharedPreferencesStorePlatform.instance = platform;
    }
  });

  test('failed deletion rolls back new rows and reloads the durable pool', () async {
    final previous = SharedPreferencesStorePlatform.instance;
    SharedPreferencesStorePlatform.instance = _RejectStore({
      'flutter.${StorageKeys.galleryDeletePool}': jsonEncode(['old']),
    });
    addTearDown(() => SharedPreferencesStorePlatform.instance = previous);
    await (await SharedPreferences.getInstance()).reload();
    final deleted = {'old'};
    final trash = GalleryTrashService(restoreIndex: (paths) async => deleted.removeAll(paths));
    await expectLater(
      trash.delete(['old', 'new'], markDeleted: (paths) async => deleted.addAll(paths)),
      throwsStateError,
    );
    expect(deleted, {'old'});
    expect(await store.load(), ['old']);
  });

  test('relocation retains original identity across failed undo and replacement', () async {
    final dir = await Directory.systemTemp.createTemp('trash-relocation-');
    addTearDown(() => dir.delete(recursive: true));
    final old = await Directory('${dir.path}/old').create();
    final original = File('${old.path}/image.png')..writeAsStringSync('old');
    await store.addAll([original.path]);
    final moved = await old.rename('${dir.path}/new');
    await store.relocateDirectory(old.path, moved.path);
    final path = (await store.load()).single;
    expect(File(path).readAsStringSync(), 'old');
    File(path).writeAsStringSync('replacement');
    final trash = GalleryTrashService(restoreIndex: (_) async => throw StateError('offline'));
    await expectLater(trash.undoDelete([path]), throwsStateError);
    expect(await store.cleanupPendingFiles(), 0);
    expect(File(path).readAsStringSync(), 'replacement');
  });

  test('clear empties the pool', () async {
    await store.addAll(['a.png']);
    await store.clear();
    expect(await store.load(), isEmpty);
  });

  test('corrupted stored value degrades to empty pool', () async {
    SharedPreferences.setMockInitialValues({
      'gallery_delete_pool_v1': 'not-json[',
    });
    expect(await store.load(), isEmpty);
  });

  test(
    'cleanupPendingFiles deletes existing files and keeps failures',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'gallery_delete_pool_store_',
      );
      RandomAccessFile? raf;
      try {
        final existing = File('${tempDir.path}/existing.png');
        await existing.writeAsBytes([1, 2, 3]);

        // 打开中的文件在 Windows 上无法删除 → 应保留在池中下次再试
        final locked = File('${tempDir.path}/locked.png');
        await locked.writeAsBytes([1]);
        raf = await locked.open(mode: FileMode.write);

        await store.addAll([
          existing.path,
          '${tempDir.path}/missing.png', // 不存在 = 成功
          locked.path, // 占用 → 失败保留
        ]);

        final deleted = await store.cleanupPendingFiles();

        expect(deleted, 2); // existing + missing
        expect(await existing.exists(), isFalse);
        // locked 保留在池中，下次再试
        expect(await store.load(), [locked.path]);

        // 占用解除后再次清理成功，池清空
        await raf.close();
        raf = null;
        expect(await store.cleanupPendingFiles(), 1);
        expect(await store.load(), isEmpty);
      } finally {
        await raf?.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    },
  );
  for (final startup in [true, false]) {
    test('purge preserves replacement, startup=$startup', () async {
      final temp = await Directory.systemTemp.createTemp('wof_audit_only_');
      final f = File('${temp.path}/portrait.png');
      final archived = File('${temp.path}/archived.png');
      addTearDown(() async {
        if (await f.exists()) await f.delete();
        if (await archived.exists()) await archived.delete();
        await temp.delete();
      });
      await f.writeAsString('original');
      await store.addAll([f.path]);
      await f.rename(archived.path);
      await f.writeAsString('new and different version');
      if (startup) {
        await store.cleanupPendingFiles();
      } else {
        await GalleryTrashService(restoreIndex: (_) async {}).purge([f.path]);
      }
      expect(await store.load(), [f.path]);
      expect(await f.exists(), isTrue);
    });
  }

  test(
    'legacy paths cannot authorize cleanup until restored and selected again',
    () async {
      final temp = await Directory.systemTemp.createTemp('legacy_pool_');
      final file = await File(
        '${temp.path}/old.png',
      ).writeAsString('different');
      addTearDown(() => temp.delete(recursive: true));
      SharedPreferences.setMockInitialValues({
        StorageKeys.galleryDeletePool: jsonEncode([file.path]),
      });
      expect(await store.cleanupPendingFiles(), 0);
      await store.addAll([file.path]);
      expect(await store.purge([file.path]), isEmpty);
      expect(await file.exists(), isTrue);
      await store.restore([file.path], () async {});
      await store.addAll([file.path]);
      expect(await store.cleanupPendingFiles(), 1);
    },
  );
}
