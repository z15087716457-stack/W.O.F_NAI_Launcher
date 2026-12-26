import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:nai_launcher/data/services/gallery/scan_config.dart';
import 'package:nai_launcher/data/services/gallery/scan_state_manager.dart';

import '../../../helpers/app_logger_test_isolation.dart';

void main() {
  setUpAll(AppLoggerTestIsolation.setUp);
  tearDownAll(AppLoggerTestIsolation.tearDown);

  test(
    'scan checkpoints survive reopening Hive and remain isolated across roots',
    () async {
      final temp = await Directory.systemTemp.createTemp('scan-checkpoint-');
      final manager = ScanStateManager.instance;
      addTearDown(() async {
        await manager.dispose();
        await Hive.close();
        await temp.delete(recursive: true);
      });
      Future<void> save(String root) => manager.saveCheckpoint(
        ScanCheckpoint(
          rootPath: root,
          scanType: ScanType.full,
          processedPaths: {'$root/done.png'},
          createdAt: DateTime.now(),
        ),
      );

      Hive.init('${temp.path}/one');
      await save('first');
      expect((await manager.loadCheckpoint())?.rootPath, 'first');
      await Hive.close();
      Hive.init('${temp.path}/one');
      expect((await manager.loadCheckpoint())?.processedPaths, {
        'first/done.png',
      });
      await Hive.close();
      Hive.init('${temp.path}/two');
      expect(await manager.loadCheckpoint(), isNull);
      await save('second');
      expect((await manager.loadCheckpoint())?.rootPath, 'second');
    },
  );
}
