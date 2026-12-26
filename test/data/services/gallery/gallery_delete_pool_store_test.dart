import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/data/services/gallery/gallery_delete_pool_store.dart';
import 'package:nai_launcher/data/services/gallery/gallery_trash_service.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

String _windowsPathVariant(String original, {bool upper = false}) {
  final swapped = original.replaceAll(r'\', '/');
  if (Platform.isWindows && swapped.length >= 2 && swapped[1] == ':') {
    final drive = swapped[0];
    final flipped = drive == drive.toUpperCase()
        ? drive.toLowerCase()
        : drive.toUpperCase();
    final variant = '$flipped${swapped.substring(1)}';
    return upper ? variant.toUpperCase() : variant;
  }
  return swapped;
}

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

  test(
    'failed deletion rolls back new rows and reloads the durable pool',
    () async {
      final previous = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance = _RejectStore({
        'flutter.${StorageKeys.galleryDeletePool}': jsonEncode(['old']),
      });
      addTearDown(() => SharedPreferencesStorePlatform.instance = previous);
      await (await SharedPreferences.getInstance()).reload();
      final deleted = {'old'};
      final trash = GalleryTrashService(
        restoreIndex: (paths) async => deleted.removeAll(paths),
      );
      await expectLater(
        trash.delete([
          'old',
          'new',
        ], markDeleted: (paths) async => deleted.addAll(paths)),
        throwsStateError,
      );
      expect(deleted, {'old'});
      expect(await store.load(), ['old']);
    },
  );

  test(
    'relocation retains original identity across failed undo and replacement',
    () async {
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
      final trash = GalleryTrashService(
        restoreIndex: (_) async => throw StateError('offline'),
      );
      await expectLater(trash.undoDelete([path]), throwsStateError);
      expect(await store.cleanupPendingFiles(), 0);
      expect(File(path).readAsStringSync(), 'replacement');
    },
  );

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
  test(
    'same-length replacement with original mtime survives startup cleanup',
    () async {
      final temp = await Directory.systemTemp.createTemp('pool_content_');
      addTearDown(() => temp.delete(recursive: true));
      final file = File(p.join(temp.path, 'same.png'));
      await file.writeAsString('original');
      final timestamp = DateTime.utc(2026, 1, 2);
      await file.setLastModified(timestamp);
      final before = await file.stat();
      await store.addAll([file.path]);
      await file.writeAsString('replaced');
      await file.setLastModified(timestamp);
      final after = await file.stat();
      expect((after.size, after.modified), (before.size, before.modified));
      expect(await store.cleanupPendingFiles(), 0);
      expect(await store.load(), [file.path]);
      expect(await file.readAsString(), 'replaced');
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

  test(
    'Windows path variants clear all equivalent pool entries on restore, undoDelete, and roll back on failure',
    () async {
      final temp = await Directory.systemTemp.createTemp('win_pool_variants_');
      addTearDown(() => temp.delete(recursive: true));

      final restoredFile = await File(
        p.join(temp.path, 'restored.png'),
      ).writeAsString('restored');
      final undoneFile = await File(
        p.join(temp.path, 'undone.png'),
      ).writeAsString('undone');
      final rollbackFile = await File(
        p.join(temp.path, 'rollback.png'),
      ).writeAsString('rollback');

      String liveStamp(File file) {
        final stat = file.statSync();
        return '${stat.size}:${stat.modified.microsecondsSinceEpoch}';
      }

      final restoredSlash = _windowsPathVariant(restoredFile.path);
      final undoneSlash = _windowsPathVariant(undoneFile.path);
      final rollbackSlash = _windowsPathVariant(rollbackFile.path);

      // 模拟历史残留的多份 Windows 等价路径条目
      SharedPreferences.setMockInitialValues({
        StorageKeys.galleryDeletePool: jsonEncode({
          restoredFile.path: liveStamp(restoredFile),
          restoredSlash: liveStamp(restoredFile),
          undoneFile.path: liveStamp(undoneFile),
          undoneSlash: liveStamp(undoneFile),
          rollbackFile.path: liveStamp(rollbackFile),
          rollbackSlash: liveStamp(rollbackFile),
        }),
      });

      final restoredIndexPaths = <String>[];
      final trash = GalleryTrashService(
        restoreIndex: (paths) async => restoredIndexPaths.addAll(paths),
      );

      final restoredUpper = _windowsPathVariant(restoredFile.path, upper: true);
      final restoreResult = await trash.restore([restoredUpper]);
      expect(
        restoreResult,
        unorderedEquals([restoredFile.path, restoredSlash]),
      );
      expect(
        restoredIndexPaths,
        containsAll([restoredFile.path, restoredSlash]),
      );

      final undoneUpper = _windowsPathVariant(undoneFile.path, upper: true);
      await trash.undoDelete([undoneUpper]);
      expect(restoredIndexPaths, containsAll([undoneFile.path, undoneSlash]));

      final failingTrash = GalleryTrashService(
        restoreIndex: (_) async => throw StateError('index offline'),
      );
      final rollbackUpper = _windowsPathVariant(rollbackFile.path, upper: true);
      await expectLater(
        failingTrash.restore([rollbackUpper]),
        throwsStateError,
      );
      expect(
        await store.load(),
        unorderedEquals([rollbackFile.path, rollbackSlash]),
      );

      // 已恢复与已撤销文件在下次启动清理后保留，失败回滚项仍按原特征清理
      await store.cleanupPendingFiles();
      expect(await restoredFile.exists(), isTrue);
      expect(await undoneFile.exists(), isTrue);
      expect(await rollbackFile.exists(), isFalse);
      expect(await store.load(), isEmpty);
    },
    skip: !Platform.isWindows,
  );

  test(
    'Windows path variants cannot bypass replacement or legacy protection',
    () async {
      final temp = await Directory.systemTemp.createTemp('win_pool_replace_');
      addTearDown(() => temp.delete(recursive: true));

      final replaced = await File(
        p.join(temp.path, 'replaced.png'),
      ).writeAsString('original');
      await store.addAll([replaced.path]);

      await replaced.writeAsString('new replacement payload');
      replaced.setLastModifiedSync(
        DateTime.now().add(const Duration(seconds: 5)),
      );

      final variant = _windowsPathVariant(replaced.path);
      final marked = <String>[];
      final trash = GalleryTrashService(restoreIndex: (_) async {});
      await trash.delete([
        variant,
      ], markDeleted: (paths) async => marked.addAll(paths));
      await store.addAll([variant]);

      expect(marked, isEmpty);
      expect(await store.load(), [replaced.path]);
      expect(await store.purge([variant]), isEmpty);
      expect(await store.cleanupPendingFiles(), 0);
      expect(await replaced.readAsString(), 'new replacement payload');

      // 历史池若同时含无特征/旧特征与新特征的等价键，清理与迁移都必须保持保守不删
      final legacy = await File(
        p.join(temp.path, 'legacy.png'),
      ).writeAsString('legacy');
      final legacyStat = await legacy.stat();
      final replacedStat = await replaced.stat();
      SharedPreferences.setMockInitialValues({
        StorageKeys.galleryDeletePool: jsonEncode({
          legacy.path: null,
          _windowsPathVariant(
            legacy.path,
          ): '${legacyStat.size}:${legacyStat.modified.microsecondsSinceEpoch}',
          replaced.path: '1:1',
          variant:
              '${replacedStat.size}:${replacedStat.modified.microsecondsSinceEpoch}',
        }),
      });

      expect(await store.cleanupPendingFiles(), 0);
      expect(await legacy.exists(), isTrue);
      expect(await replaced.exists(), isTrue);
    },
    skip: !Platform.isWindows,
  );

  test(
    'relocateDirectory and relocatePaths preserve legacy null stamp, replacement protection, and rollback',
    () async {
      final temp = await Directory.systemTemp.createTemp('pool_relocate_safe_');
      addTearDown(() => temp.delete(recursive: true));

      final oldDir = await Directory(p.join(temp.path, 'old')).create();
      final legacy = await File(
        p.join(oldDir.path, 'legacy.png'),
      ).writeAsString('legacy');
      final replaced = await File(
        p.join(oldDir.path, 'replaced.png'),
      ).writeAsString('old');
      final normal = await File(
        p.join(oldDir.path, 'normal.png'),
      ).writeAsString('delete-me');

      SharedPreferences.setMockInitialValues({
        StorageKeys.galleryDeletePool: jsonEncode([legacy.path]),
      });
      await store.addAll([replaced.path, normal.path]);

      await replaced.writeAsString('brand new replacement');
      replaced.setLastModifiedSync(
        DateTime.now().add(const Duration(seconds: 5)),
      );

      final renamedDir = await oldDir.rename(p.join(temp.path, 'renamed'));
      await store.relocateDirectory(oldDir.path, renamedDir.path);

      final renamedLegacy = File(p.join(renamedDir.path, 'legacy.png'));
      final renamedReplaced = File(p.join(renamedDir.path, 'replaced.png'));
      final renamedNormal = File(p.join(renamedDir.path, 'normal.png'));

      final finalDir = await renamedDir.rename(p.join(temp.path, 'final'));
      final finalLegacy = File(p.join(finalDir.path, 'legacy.png'));
      final finalReplaced = File(p.join(finalDir.path, 'replaced.png'));
      final finalNormal = File(p.join(finalDir.path, 'normal.png'));

      final moves = {
        renamedLegacy.path: finalLegacy.path,
        renamedReplaced.path: finalReplaced.path,
        renamedNormal.path: finalNormal.path,
      };

      // 回调失败时删除池必须完整回滚到迁移前状态
      await expectLater(
        store.relocatePaths(
          moves,
          onRelocated: () async => throw StateError('rebind failed'),
        ),
        throwsStateError,
      );
      expect(
        await store.load(),
        unorderedEquals([
          renamedLegacy.path,
          renamedReplaced.path,
          renamedNormal.path,
        ]),
      );

      await store.relocatePaths(moves, onRelocated: () async {});
      expect(
        await store.load(),
        unorderedEquals([
          finalLegacy.path,
          finalReplaced.path,
          finalNormal.path,
        ]),
      );

      // 仅未替换且具原特征的 normal.png 可物理删除；legacy 与 replaced 均受保护
      expect(await store.cleanupPendingFiles(), 1);
      expect(await finalNormal.exists(), isFalse);
      expect(await finalLegacy.exists(), isTrue);
      expect(await finalReplaced.exists(), isTrue);
      expect(await finalReplaced.readAsString(), 'brand new replacement');
      expect(
        await store.load(),
        unorderedEquals([finalLegacy.path, finalReplaced.path]),
      );
    },
  );
}
