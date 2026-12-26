import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/pill_workspace_storage.dart';
import 'package:nai_launcher/core/utils/vibe_library_path_helper.dart';
import 'package:nai_launcher/data/models/vibe/vibe_library_entry.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/services/vibe_file_storage_service.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/l10n/app_localizations_zh.dart';
import 'package:nai_launcher/presentation/screens/generation/handlers/vibe_import_handler.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/app_logger_test_isolation.dart';

class _SwitchableFailVibeFileStorage extends VibeFileStorageService {
  bool failOverwrite = false;
  int? failSaveOnCall;
  int _saveCalls = 0;

  void resetSaveCalls() {
    _saveCalls = 0;
  }

  @override
  Future<String> saveVibeToFile(
    VibeReference vibe, {
    String? customName,
    String defaultModel = 'nai-diffusion-4-full',
    Map<String, dynamic>? preservedEncodings,
  }) async {
    _saveCalls++;
    if (_saveCalls == failSaveOnCall) {
      throw const FileSystemException('Simulated disk write failure');
    }
    return super.saveVibeToFile(
      vibe,
      customName: customName,
      defaultModel: defaultModel,
      preservedEncodings: preservedEncodings,
    );
  }

  @override
  Future<void> overwriteVibeFile(
    String filePath,
    VibeReference vibe, {
    required String displayName,
    String defaultModel = 'nai-diffusion-4-full',
    Map<String, dynamic>? preservedEncodings,
  }) async {
    if (failOverwrite) {
      throw const FileSystemException('Simulated overwrite failure');
    }
    return super.overwriteVibeFile(
      filePath,
      vibe,
      displayName: displayName,
      defaultModel: defaultModel,
      preservedEncodings: preservedEncodings,
    );
  }
}

Uint8List _makeSolidPng(int r, int g, int b, {int size = 16}) {
  final image = img.Image(width: size, height: size, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(r, g, b, 255));
  return Uint8List.fromList(img.encodePng(image));
}

Future<void> _deleteDirectoryWithRetry(Directory dir) async {
  for (var attempt = 0; attempt < 10; attempt++) {
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
      return;
    } on FileSystemException {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppLoggerTestIsolation.setUp);
  tearDownAll(AppLoggerTestIsolation.tearDown);

  test('单个来自库的 Vibe 会匹配到可覆盖的原始条目', () {
    final imageBytes = Uint8List.fromList(const [1, 2, 3, 4]);
    final entry = VibeLibraryEntry(
      id: 'library-entry',
      name: 'Library Vibe',
      vibeDisplayName: 'Library Vibe',
      vibeEncoding: 'encoded-before',
      thumbnail: imageBytes,
      rawImageData: imageBytes,
      strength: 0.6,
      infoExtracted: 0.2,
      sourceTypeIndex: VibeSourceType.naiv4vibe.index,
      createdAt: DateTime(2026, 4, 15),
    );

    final candidate = findOriginalLibraryEntryForOverwrite(
      [entry.toVibeReference()],
      [entry],
    );

    expect(candidate?.id, 'library-entry');
  });

  test('多个 Vibe 保存到库时不会显示覆盖原条目的入口', () {
    final entries = [
      VibeLibraryEntry(
        id: 'library-entry',
        name: 'Library Vibe',
        vibeDisplayName: 'Library Vibe',
        vibeEncoding: 'encoded-before',
        thumbnail: Uint8List.fromList(const [1, 2, 3, 4]),
        rawImageData: Uint8List.fromList(const [1, 2, 3, 4]),
        strength: 0.6,
        infoExtracted: 0.2,
        sourceTypeIndex: VibeSourceType.naiv4vibe.index,
        createdAt: DateTime(2026, 4, 15),
      ),
    ];

    final candidate = findOriginalLibraryEntryForOverwrite([
      entries.first.toVibeReference(),
      entries.first.toVibeReference().copyWith(displayName: 'Other'),
    ], entries);

    expect(candidate, isNull);
  });

  test('空编码条目按原图内容核对，不会把不同原图误判为可覆盖对象', () {
    final rawA = Uint8List.fromList(const [1, 2, 3, 4]);
    final rawB = Uint8List.fromList(const [5, 6, 7, 8]);
    final existing = VibeLibraryEntry(
      id: 'raw-entry',
      name: 'shared.png',
      vibeDisplayName: 'shared.png',
      vibeEncoding: '',
      thumbnail: rawA,
      rawImageData: rawA,
      sourceTypeIndex: VibeSourceType.rawImage.index,
      createdAt: DateTime(2026, 4, 15),
    );

    final differentImageCandidate = findOriginalLibraryEntryForOverwrite(
      [
        VibeReference(
          displayName: 'shared.png',
          vibeEncoding: '',
          thumbnail: rawB,
          rawImageData: rawB,
          sourceType: VibeSourceType.rawImage,
        ),
      ],
      [existing],
    );
    expect(differentImageCandidate, isNull);

    final sameImageCandidate = findOriginalLibraryEntryForOverwrite(
      [
        VibeReference(
          displayName: 'shared.png',
          vibeEncoding: '',
          thumbnail: rawA,
          rawImageData: rawA,
          sourceType: VibeSourceType.rawImage,
        ),
      ],
      [existing],
    );
    expect(sameImageCandidate?.id, 'raw-entry');
  });

  test('无原图且编码不同的同名条目与 Bundle 不会被判为可覆盖对象', () {
    final encodedOnlyEntry = VibeLibraryEntry(
      id: 'encoded-only',
      name: 'StyleA',
      vibeDisplayName: 'StyleA',
      vibeEncoding: 'ENC_OLD',
      sourceTypeIndex: VibeSourceType.naiv4vibe.index,
      createdAt: DateTime(2026, 4, 15),
    );
    final bundleEntry = VibeLibraryEntry(
      id: 'bundle-entry',
      name: 'BundleA',
      vibeDisplayName: 'BundleA',
      vibeEncoding: 'ENC_SAME',
      bundledVibeNames: const ['Child1', 'Child2'],
      sourceTypeIndex: VibeSourceType.naiv4vibebundle.index,
      createdAt: DateTime(2026, 4, 15),
    );

    expect(
      findOriginalLibraryEntryForOverwrite(
        const [
          VibeReference(
            displayName: 'StyleA',
            vibeEncoding: 'ENC_NEW',
            sourceType: VibeSourceType.naiv4vibe,
          ),
        ],
        [encodedOnlyEntry],
      ),
      isNull,
    );

    expect(
      findOriginalLibraryEntryForOverwrite(
        const [
          VibeReference(
            displayName: 'BundleA',
            vibeEncoding: 'ENC_SAME',
            sourceType: VibeSourceType.naiv4vibe,
          ),
        ],
        [bundleEntry],
      ),
      isNull,
    );
  });

  test('只要存在无法重编码的 Vibe，保存到库时就不显示信息提取调节项', () {
    final imageBytes = Uint8List.fromList(const [1, 2, 3, 4]);
    final withRaw = VibeReference(
      displayName: 'With Raw',
      vibeEncoding: 'encoded-before',
      rawImageData: imageBytes,
      thumbnail: imageBytes,
      strength: 0.6,
      infoExtracted: 0.2,
      sourceType: VibeSourceType.naiv4vibe,
    );
    final encodedOnly = VibeReference(
      displayName: 'Encoded Only',
      vibeEncoding: 'encoded-before',
      thumbnail: imageBytes,
      strength: 0.6,
      infoExtracted: 0.2,
      sourceType: VibeSourceType.naiv4vibe,
    );

    expect(shouldShowInfoExtractedForLibrarySave([withRaw]), isTrue);
    expect(
      shouldShowInfoExtractedForLibrarySave([withRaw, encodedOnly]),
      isFalse,
    );
    expect(shouldShowInfoExtractedForLibrarySave([encodedOnly]), isFalse);
  });

  test('外部图片立即编码后仍保留原图以支持后续信息提取调节', () {
    final imageBytes = Uint8List.fromList(const [9, 8, 7, 6]);
    final rawVibe = VibeReference(
      displayName: 'raw-image.png',
      vibeEncoding: '',
      thumbnail: imageBytes,
      rawImageData: imageBytes,
      strength: 0.42,
      infoExtracted: 0.33,
      sourceType: VibeSourceType.rawImage,
    );

    final encoded = buildEncodedImportVibe(
      rawVibe,
      'encoded-after',
      model: ImageModels.animeDiffusionV45Full,
    );

    expect(encoded.vibeEncoding, 'encoded-after');
    expect(encoded.sourceType, VibeSourceType.naiv4vibe);
    expect(encoded.rawImageData, imageBytes);
    expect(encoded.canReencodeFromRawSource, isTrue);
    expect(encoded.infoExtracted, 0.33);
    expect(encoded.encodingModel, ImageModels.animeDiffusionV45Full);
    expect(shouldShowInfoExtractedForLibrarySave([encoded]), isTrue);
  });

  group('saveToLibrary 隔离持久化与生命周期保护', () {
    late Directory root;
    late Directory vibesDir;
    late _SwitchableFailVibeFileStorage fileStorage;
    late VibeLibraryStorageService vibeStorage;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      root = await Directory.systemTemp.createTemp('vibe_import_handler_test_');
      vibesDir = Directory(p.join(root.path, 'vibes'));
      await vibesDir.create(recursive: true);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => root.path,
          );

      Hive.init(p.join(root.path, 'hive'));
      for (final box in [
        StorageKeys.settingsBox,
        StorageKeys.historyBox,
        StorageKeys.statisticsCacheBox,
      ]) {
        await Hive.openBox(box);
      }
      await Hive.openBox<String>(PillWorkspaceStorage.boxName);
      VibeLibraryPathHelper.instance.clearCache();
      await LocalStorageService().setSetting(
        StorageKeys.vibeLibrarySavePath,
        vibesDir.path,
      );

      fileStorage = _SwitchableFailVibeFileStorage();
      vibeStorage = VibeLibraryStorageService(fileStorage: fileStorage);
      await vibeStorage.init();
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
      VibeLibraryPathHelper.instance.clearCache();
      await vibeStorage.close();
      await Hive.close();
      await _deleteDirectoryWithRetry(root);
    });

    VibeReference vibe(String name, int color, {String? model}) {
      final bytes = _makeSolidPng(color, 80, 70);
      return VibeReference(
        displayName: name,
        vibeEncoding: 'encoded-$color',
        encodingModel: model ?? ImageModels.animeDiffusionV45Full,
        thumbnail: bytes,
        rawImageData: bytes,
        sourceType: VibeSourceType.naiv4vibe,
      );
    }

    Future<VibeLibraryEntry> seed(
      String name,
      int color, {
      String? model,
    }) async {
      final entry = await vibeStorage.saveEntry(
        VibeLibraryEntry.fromVibeReference(
          name: name,
          vibeData: vibe(name, color, model: model),
        ),
      );
      return (await vibeStorage.getEntryRecord(entry.id))!;
    }

    test('批次前缀和子项重名均保留原件，重复子项另存', () async {
      final prefix = await seed('Portrait', 1);
      final child = await seed('Portrait - First', 2);
      final before = {
        for (final entry in [prefix, child])
          entry.id: await File(entry.filePath!).readAsBytes(),
      };
      await vibeStorage.savePreparedVibes(
        name: 'Portrait',
        vibes: [vibe('First', 3), vibe('First', 4), vibe('Second', 5)],
      );
      for (final entry in [prefix, child]) {
        expect(await vibeStorage.getEntryRecord(entry.id), entry);
        expect(await File(entry.filePath!).readAsBytes(), before[entry.id]);
      }
      final saved = await vibeStorage.getAllEntries();
      expect(
        saved.map((e) => e.name),
        unorderedEquals([
          'Portrait',
          'Portrait - First',
          'Portrait - First (2)',
          'Portrait - First (3)',
          'Portrait - Second',
        ]),
      );
      expect(saved.map((e) => e.filePath).toSet(), hasLength(5));
      for (final entry in saved) {
        expect(await File(entry.filePath!).exists(), isTrue);
      }
    });

    test('同名单条不能覆盖 Bundle', () async {
      final bundle = await vibeStorage.saveBundleEntry([
        vibe('A', 5),
        vibe('B', 6),
      ], name: 'SharedPack');
      final bytes = await File(bundle.filePath!).readAsBytes();
      await vibeStorage.savePreparedVibes(
        name: 'SharedPack',
        vibes: [vibe('C', 7)],
      );
      expect(
        (await vibeStorage.findEntryByName('SharedPack (2)'))!.isBundle,
        isFalse,
      );
      expect(await File(bundle.filePath!).readAsBytes(), bytes);
      expect((await vibeStorage.getEntryRecord(bundle.id))!.isBundle, isTrue);
    });

    test('第二项写入失败撤销本次新增的文件和索引，原件完全保留', () async {
      final original = await seed('Batch', 9);
      final originalBytes = await File(original.filePath!).readAsBytes();
      fileStorage.resetSaveCalls();
      fileStorage.failSaveOnCall = 2;
      await expectLater(
        vibeStorage.savePreparedVibes(
          name: 'Batch',
          vibes: [vibe('A', 1), vibe('B', 2)],
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect((await vibeStorage.getAllEntries()).single.id, original.id);
      expect(
        vibesDir.listSync().whereType<File>().single.path,
        original.filePath,
      );
      expect(await File(original.filePath!).readAsBytes(), originalBytes);
    });

    test('明确覆盖同步模型与强度，失败和过期选择都不动原件', () async {
      final old = await seed(
        'Hero Style',
        10,
        model: ImageModels.animeDiffusionV4Full,
      );
      final file = File(old.filePath!);
      final original = await file.readAsBytes();
      final updated = vibe(
        'Hero Style',
        10,
      ).copyWith(strength: 0.9, vibeEncoding: 'NEW_V45_ENCODING');
      final candidate = await vibeStorage.findOverwriteCandidate([updated]);
      expect(candidate?.id, old.id);
      Future<void> overwrite() => vibeStorage.savePreparedVibes(
        name: old.name,
        vibes: [updated],
        overwrite: candidate,
      );
      fileStorage.failOverwrite = true;
      await expectLater(overwrite(), throwsA(isA<FileSystemException>()));
      expect(await file.readAsBytes(), original);
      expect(await vibeStorage.getEntryRecord(old.id), old);
      fileStorage.failOverwrite = false;
      await overwrite();
      for (final entry in [
        await vibeStorage.getEntrySnapshot(old.id),
        await vibeStorage.getEntry(old.id),
      ]) {
        expect(entry?.encodingModel, ImageModels.animeDiffusionV45Full);
        expect(entry?.vibeEncoding, updated.vibeEncoding);
        expect(entry?.strength, 0.9);
      }
      final encodings =
          jsonDecode(await file.readAsString())['encodings'] as Map;
      expect(encodings.keys, containsAll(['v4full', 'v4-5full']));
      final changed = await file.readAsBytes();
      await expectLater(overwrite(), throwsStateError);
      expect(await file.readAsBytes(), changed);
    });

    test('两个并发导出抢同一路径不会互相覆盖', () async {
      final paths = await Future.wait([
        for (var i = 0; i < 6; i++) fileStorage.saveVibeToFile(vibe('same', i)),
      ]);
      expect(paths.toSet(), hasLength(6));
      for (final (i, path) in paths.indexed) {
        expect(await File(path).readAsString(), contains('encoded-$i'));
      }
    });
  });

  testWidgets('保存对话框在取消、Esc、确认与反向动画帧中安全释放控制器', (tester) async {
    final l10n = AppLocalizationsZh();
    const vibe = VibeReference(
      displayName: 'CancelSafe',
      vibeEncoding: 'encoded',
    );
    final candidate = VibeLibraryEntry.fromVibeReference(
      name: 'CancelSafe',
      vibeData: vibe,
    );
    Future<SaveVibeToLibraryResult?>? pending;
    await tester.pumpWidget(
      MaterialApp(
        theme: GeistTheme.light,
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => pending = showVibeLibrarySaveDialog(context, [
                vibe,
              ], overwriteCandidate: candidate),
              child: const Text('OPEN_SAVE'),
            ),
          ),
        ),
      ),
    );
    for (final action in ['cancel', 'escape', 'save', 'overwrite']) {
      await tester.tap(find.text('OPEN_SAVE'));
      await tester.pumpAndSettle();
      if (action == 'escape') {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        if (action == 'overwrite') {
          await tester.tap(find.text(l10n.vibe_import_overwriteOriginalParams));
          await tester.pump();
        }
        await tester.tap(
          find.text(action == 'cancel' ? l10n.common_cancel : l10n.common_save),
        );
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final result = await pending;
      if (action == 'save' || action == 'overwrite') {
        expect(result?.name, 'CancelSafe');
        expect(result?.overwriteOriginal, action == 'overwrite');
      } else {
        expect(result, isNull);
      }
    }
  });
}
