import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nai_launcher/core/storage/pill_workspace_storage.dart';
import 'package:nai_launcher/data/models/prompt_block/pill_document.dart';

import '../../helpers/app_logger_test_isolation.dart';

class _ControlledPillWorkspaceStorage extends PillWorkspaceStorage {
  final Map<String, Completer<void>> writeGates = {};
  final List<String> operations = [];
  bool failNextWrite = false;

  @override
  Future<void> writeRaw(String key, String encoded) async {
    operations.add('write:start:$key');
    final gate = writeGates.remove(key);
    if (gate != null) {
      await gate.future;
    }
    if (failNextWrite) {
      failNextWrite = false;
      operations.add('write:fail:$key');
      throw StateError('synthetic write failure');
    }
    await super.writeRaw(key, encoded);
    operations.add('write:done:$key');
  }

  @override
  Future<void> deleteRaw(String key) async {
    operations.add('delete:$key');
    await super.deleteRaw(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppLoggerTestIsolation.setUp);
  tearDownAll(AppLoggerTestIsolation.tearDown);

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('pill_workspace_storage_');
    Hive.init(tempDir.path);
    await Hive.openBox<String>(PillWorkspaceStorage.boxName);
  });

  tearDown(() async {
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'serializes per-scope writes, coalesces stale intermediates, and keeps latest edit',
    () async {
      final storage = _ControlledPillWorkspaceStorage();
      final gate = Completer<void>();
      storage.writeGates['pillworkspace:main'] = gate;

      final first = storage.persist(
        'main',
        const PillDocument(text: 'first', instances: {}),
      );
      final second = storage.persist(
        'main',
        const PillDocument(text: 'second', instances: {}),
      );
      final third = storage.persist(
        'main',
        const PillDocument(text: 'third', instances: {}),
      );

      // First write is blocked; second is superseded by third before it starts.
      expect(storage.operations, ['write:start:pillworkspace:main']);

      gate.complete();
      await Future.wait([first, second, third]);
      await storage.flush(scope: 'main');

      expect(storage.tryLoadSync('main')?.text, 'third');
      expect(
        storage.operations.where((op) => op.startsWith('write:done:')),
        hasLength(2),
      );
    },
  );

  test(
    'rejects stale expectedGeneration after newer persist or deleteScope',
    () async {
      final storage = PillWorkspaceStorage();
      await storage.persist(
        'main',
        const PillDocument(text: 'initial', instances: {}),
      );
      final staleGen = storage.scopeGeneration('main');

      await storage.persist(
        'main',
        const PillDocument(text: 'newer', instances: {}),
      );
      await storage.persist(
        'main',
        const PillDocument(text: 'stale-write', instances: {}),
        expectedGeneration: staleGen,
      );
      await storage.flush(scope: 'main');
      expect(storage.tryLoadSync('main')?.text, 'newer');

      final beforeDeleteGen = storage.scopeGeneration('main');
      await storage.deleteScope('main');
      await storage.persist(
        'main',
        const PillDocument(text: 'resurrected', instances: {}),
        expectedGeneration: beforeDeleteGen,
      );
      await storage.flush(scope: 'main');
      expect(storage.tryLoadSync('main'), isNull);
    },
  );

  test(
    'deleteScope queued after in-flight persist deletes key and new persist after delete wins',
    () async {
      final storage = _ControlledPillWorkspaceStorage();
      final gate1 = Completer<void>();
      storage.writeGates['pillworkspace:char:c1:pos'] = gate1;

      final slowWrite = storage.persist(
        'char:c1:pos',
        const PillDocument(text: 'old-typing', instances: {}),
      );
      final delete = storage.deleteScope('char:c1:pos');

      gate1.complete();
      await Future.wait([slowWrite, delete]);
      await storage.flush();
      expect(storage.tryLoadSync('char:c1:pos'), isNull);

      // Recreating the same scope while an earlier write is in flight supersedes delete.
      final gate2 = Completer<void>();
      storage.writeGates['pillworkspace:char:c1:pos'] = gate2;
      final writeA = storage.persist(
        'char:c1:pos',
        const PillDocument(text: 'before-recreate', instances: {}),
      );
      final deleteMid = storage.deleteScope('char:c1:pos');
      final writeB = storage.persist(
        'char:c1:pos',
        const PillDocument(text: 'recreated', instances: {}),
      );

      gate2.complete();
      await Future.wait([writeA, deleteMid, writeB]);
      await storage.flush();
      expect(storage.tryLoadSync('char:c1:pos')?.text, 'recreated');
    },
  );

  test(
    'write error does not poison decode cache or subsequent writes',
    () async {
      final storage = _ControlledPillWorkspaceStorage();
      await storage.persist(
        'main',
        const PillDocument(text: 'saved-ok', instances: {}),
      );
      await storage.flush(scope: 'main');

      storage.failNextWrite = true;
      await storage.persist(
        'main',
        const PillDocument(text: 'failed-write', instances: {}),
      );
      await storage.flush(scope: 'main');
      expect(storage.tryLoadSync('main')?.text, 'saved-ok');

      await storage.persist(
        'main',
        const PillDocument(text: 'recovered', instances: {}),
      );
      await storage.flush(scope: 'main');
      expect(storage.tryLoadSync('main')?.text, 'recovered');
    },
  );
}
