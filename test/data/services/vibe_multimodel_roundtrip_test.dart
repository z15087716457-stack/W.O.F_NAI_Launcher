import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/pill_workspace_storage.dart';
import 'package:nai_launcher/core/utils/novelai_vibe_codec.dart';
import 'package:nai_launcher/core/utils/vibe_export_utils.dart';
import 'package:nai_launcher/core/utils/vibe_file_parser.dart';
import 'package:nai_launcher/core/utils/vibe_image_embedder.dart';
import 'package:nai_launcher/core/utils/vibe_library_path_helper.dart';
import 'package:nai_launcher/data/models/vibe/vibe_library_category.dart';
import 'package:nai_launcher/data/models/vibe/vibe_library_entry.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/providers/auth_provider.dart';
import 'package:nai_launcher/data/services/vibe_file_storage_service.dart';
import 'package:nai_launcher/data/services/vibe_import_service.dart';
import 'package:nai_launcher/data/services/vibe_library_import_repository_impl.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/data/services/vibe_metadata_service.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/ui/refs/refs_contract.dart';
import 'package:nai_launcher/presentation/utils/dropped_file_reader.dart';
import 'package:nai_launcher/presentation/wiring/generation_reference_imports.dart';
import 'package:nai_launcher/presentation/wiring/refs_exporter.dart';
import 'package:nai_launcher/presentation/wiring/refs_generation_target.dart';
import 'package:nai_launcher/presentation/wiring/refs_import_session.dart';
import 'package:nai_launcher/presentation/wiring/refs_mapping.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/app_logger_test_isolation.dart';

class _OfflineAuth extends AuthNotifier {
  @override
  AuthState build() => const AuthState();
}

class _IdleGeneration extends ImageGenerationNotifier {
  @override
  ImageGenerationState build() => const ImageGenerationState();
}

class _MemoryRefsDraftBackup extends RefsDraftBackup {
  final List<String> snapshots = <String>[];

  @override
  Future<void> save(String snapshot) async {
    snapshots.add(snapshot);
  }
}

class _FailBundleWriteAdapter extends VibeLibraryEntryAdapter {
  @override
  void write(BinaryWriter writer, VibeLibraryEntry obj) =>
      throw StateError('injected bundle index write failure');
}

class _ClosingHiveOnBundleOverwriteFileStorage extends VibeFileStorageService {
  _ClosingHiveOnBundleOverwriteFileStorage(this.onAfterOverwrite);

  final Future<void> Function() onAfterOverwrite;

  @override
  Future<void> overwriteBundleFile(
    String filePath,
    List<VibeReference> vibes, {
    String defaultModel = NovelAiVibeCodec.defaultModel,
  }) async {
    await super.overwriteBundleFile(
      filePath,
      vibes,
      defaultModel: defaultModel,
    );
    await onAfterOverwrite();
  }
}

Uint8List _makeSolidPng(int r, int g, int b, {int size = 24}) {
  final image = img.Image(width: size, height: size, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(r, g, b, 255));
  return Uint8List.fromList(img.encodePng(image));
}

Map<String, dynamic> _buildDualModelSingleMap({
  required String name,
  required String v45Encoding,
  required String v4Encoding,
  Uint8List? rawImage,
  Uint8List? thumbnail,
  double strength = 0.6,
  double infoExtracted = 0.7,
}) {
  final map = NovelAiVibeCodec.buildSingleMap(
    VibeReference(
      displayName: name,
      vibeEncoding: v45Encoding,
      encodingModel: ImageModels.animeDiffusionV45Full,
      rawImageData: rawImage,
      thumbnail: thumbnail ?? rawImage,
      strength: strength,
      infoExtracted: infoExtracted,
      sourceType: VibeSourceType.naiv4vibe,
    ),
    name: name,
    fallbackModel: ImageModels.animeDiffusionV45Full,
    includeThumbnail: (thumbnail ?? rawImage) != null,
  );
  final variantKey = rawImage != null
      ? NovelAiVibeCodec.encodingParamsKey({
          'information_extracted': infoExtracted,
        })
      : 'unknown';
  (map['encodings'] as Map<String, dynamic>)['v4full'] = {
    variantKey: {
      'encoding': v4Encoding,
      'params': {'information_extracted': infoExtracted},
    },
  };
  return map;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppLoggerTestIsolation.setUp);
  tearDownAll(AppLoggerTestIsolation.tearDown);

  late Directory rootDir;
  late Directory hiveDir;
  late Directory vibesDir;
  late Directory exportDir;
  late VibeLibraryStorageService storage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    rootDir = await Directory.systemTemp.createTemp('vibe_multimodel_a09_');
    hiveDir = await Directory(p.join(rootDir.path, 'hive')).create();
    vibesDir = await Directory(p.join(rootDir.path, 'vibes')).create();
    exportDir = await Directory(p.join(rootDir.path, 'export')).create();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => rootDir.path,
        );
    Hive.init(hiveDir.path);
    for (final box in [
      StorageKeys.settingsBox,
      StorageKeys.historyBox,
      StorageKeys.statisticsCacheBox,
    ]) {
      await Hive.openBox(box);
    }
    await Hive.openBox<String>(PillWorkspaceStorage.boxName);
    final entryAdapter = VibeLibraryEntryAdapter();
    final categoryAdapter = VibeLibraryCategoryAdapter();
    if (!Hive.isAdapterRegistered(entryAdapter.typeId)) {
      Hive.registerAdapter(entryAdapter);
    }
    if (!Hive.isAdapterRegistered(categoryAdapter.typeId)) {
      Hive.registerAdapter(categoryAdapter);
    }
    VibeLibraryPathHelper.instance.clearCache();
    await VibeLibraryPathHelper.instance.setPath(vibesDir.path);
    storage = VibeLibraryStorageService(
      thumbnailNormalizer: (bytes) async => bytes,
    );
    await storage.init();
  });

  tearDown(() async {
    await storage.close();
    await VibeLibraryPathHelper.instance.resetToDefault();
    VibeLibraryPathHelper.instance.clearCache();
    await Hive.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    if (await rootDir.exists()) {
      await rootDir.delete(recursive: true);
    }
  });

  group('A09 (#88): multi-model Vibe import, conversion and model switch', () {
    test(
      'UI import, bundle/PNG/encoded/vibeFile exports and re-imports preserve both V4 and V4.5 encodings byte-for-byte',
      () async {
        const encV45 = 'V45_RAW_ENCODING_BYTES_ALPHA==';
        const encV4 = 'V4_RAW_ENCODING_BYTES_BETA==';
        final rawImg = _makeSolidPng(30, 110, 220);

        final dualMap = _buildDualModelSingleMap(
          name: 'DualStyle',
          v45Encoding: encV45,
          v4Encoding: encV4,
          rawImage: rawImg,
        );
        final originalBytes = Uint8List.fromList(
          utf8.encode(NovelAiVibeCodec.encodeJson(dualMap)),
        );
        final originalCopy = Uint8List.fromList(originalBytes);

        // 1) 通过 RefsImportSession 在 V4.5 与 V4 下分别预检，均识别为当前模型就绪。
        final sessionV4 = await RefsImportSession.prepare([
          DroppedFileData(
            fileName: 'DualStyle.naiv4vibe',
            bytes: originalBytes,
          ),
        ], model: ImageModels.animeDiffusionV4Full);
        expect(sessionV4.draft.rows.single.encodedForCurrent, isTrue);

        final session = await RefsImportSession.prepare([
          DroppedFileData(
            fileName: 'DualStyle.naiv4vibe',
            bytes: originalBytes,
          ),
        ], model: ImageModels.animeDiffusionV45Full);
        expect(session.draft.rows.single.encodedForCurrent, isTrue);

        final importer = VibeImportService(
          repository: VibeLibraryStorageImportRepository(storage),
        );
        final importResult = await session.execute(
          RefsImportPlan(
            rows: [
              RefsImportRowPlan(
                id: session.draft.rows.single.id,
                name: 'DualStyle',
              ),
            ],
          ),
          importer,
          alive: () => true,
        );
        expect(importResult.success, 1);
        expect(originalBytes, originalCopy);

        final entry = (await storage.findEntryByName('DualStyle'))!;
        final storedJson =
            jsonDecode(await File(entry.filePath!).readAsString())
                as Map<String, dynamic>;
        expect(
          NovelAiVibeCodec.selectEncodingForModel(
            storedJson,
            preferredModel: ImageModels.animeDiffusionV45Full,
            fallbackToOtherModel: false,
          )?.encoding,
          encV45,
        );
        expect(
          NovelAiVibeCodec.selectEncodingForModel(
            storedJson,
            preferredModel: ImageModels.animeDiffusionV4Full,
            fallbackToOtherModel: false,
          )?.encoding,
          encV4,
        );

        // 2) 重命名后导出 .naiv4vibe：导出副本同步新名称且原件不被改动。
        final renamed = await storage.renameEntry(entry.id, 'RenamedDual');
        expect(renamed.isSuccess, isTrue);
        final fullEntry = (await storage.getEntry(entry.id))!;
        final diskBeforeExport = await File(fullEntry.filePath!).readAsBytes();

        final vibeOut = await RefsExporter.build(
          [fullEntry],
          RefsExportPlan(
            keys: [fullEntry.id],
            format: RefsExportFormat.vibeFile,
            folder: exportDir.path,
          ),
          model: ImageModels.animeDiffusionV45Full,
        );
        final vibeOutJson =
            jsonDecode(utf8.decode(vibeOut.single.bytes))
                as Map<String, dynamic>;
        expect(vibeOutJson['name'], 'RenamedDual');
        expect(
          (vibeOutJson['encodings'] as Map).keys,
          containsAll(['v4-5full', 'v4full']),
        );

        // 3) 导出为 Bundle 并重新导入（整包 + 拆分），双模型逐字节一致。
        final bundleOut = await RefsExporter.build(
          [fullEntry],
          RefsExportPlan(
            keys: [fullEntry.id],
            format: RefsExportFormat.bundle,
            folder: exportDir.path,
          ),
          model: ImageModels.animeDiffusionV45Full,
        );
        final bundleJson =
            jsonDecode(utf8.decode(bundleOut.single.bytes))
                as Map<String, dynamic>;
        final bundleChild = (bundleJson['vibes'] as List).single as Map;
        expect(
          (bundleChild['encodings'] as Map).keys,
          containsAll(['v4-5full', 'v4full']),
        );

        final reimportBundle = await RefsImportSession.prepare([
          DroppedFileData(
            fileName: bundleOut.single.name,
            bytes: bundleOut.single.bytes,
          ),
        ], model: ImageModels.animeDiffusionV4Full);
        await reimportBundle.execute(
          RefsImportPlan(
            rows: [
              RefsImportRowPlan(
                id: reimportBundle.draft.rows.single.id,
                name: 'ReimportedBundle',
                bundle: RefsBundleImport.whole,
              ),
            ],
          ),
          importer,
          alive: () => true,
        );
        final reimportedBundleEntry = (await storage.findEntryByName(
          'ReimportedBundle',
        ))!;
        final reimportedBundleItems = await VibeFileStorageService()
            .loadDetailedVibesFromFile(
              reimportedBundleEntry.filePath!,
              preferredModel: ImageModels.animeDiffusionV4Full,
            );
        expect(reimportedBundleItems.single.vibe.vibeEncoding, encV4);
        expect(
          NovelAiVibeCodec.selectEncodingForModel(
            {'encodings': reimportedBundleItems.single.encodings},
            preferredModel: ImageModels.animeDiffusionV45Full,
            fallbackToOtherModel: false,
          )?.encoding,
          encV45,
        );

        // 4) 导出为载体 PNG 并重新导入，双模型逐字节一致。
        final pngOut = await RefsExporter.build(
          [fullEntry],
          RefsExportPlan(
            keys: [fullEntry.id],
            format: RefsExportFormat.png,
            folder: exportDir.path,
          ),
          model: ImageModels.animeDiffusionV45Full,
        );
        final pngPayload = VibeImageEmbedder.extractNaiDataFromPng(
          pngOut.single.bytes,
        )!;
        final pngChild =
            ((pngPayload['vibes'] as List).single as Map<String, dynamic>);
        expect(
          NovelAiVibeCodec.selectEncodingForModel(
            pngChild,
            preferredModel: ImageModels.animeDiffusionV45Full,
            fallbackToOtherModel: false,
          )?.encoding,
          encV45,
        );
        expect(
          NovelAiVibeCodec.selectEncodingForModel(
            pngChild,
            preferredModel: ImageModels.animeDiffusionV4Full,
            fallbackToOtherModel: false,
          )?.encoding,
          encV4,
        );

        final reimportPng = await RefsImportSession.prepare([
          DroppedFileData(
            fileName: pngOut.single.name,
            bytes: pngOut.single.bytes,
          ),
        ], model: ImageModels.animeDiffusionV4Full);
        await reimportPng.execute(
          RefsImportPlan(
            rows: [
              RefsImportRowPlan(
                id: reimportPng.draft.rows.single.id,
                name: 'ReimportedPng',
              ),
            ],
          ),
          importer,
          alive: () => true,
        );
        final reimportedPngEntry = (await storage.findEntryByName(
          'ReimportedPng',
        ))!;
        final pngStoredJson =
            jsonDecode(await File(reimportedPngEntry.filePath!).readAsString())
                as Map<String, dynamic>;
        expect(
          NovelAiVibeCodec.selectEncodingForModel(
            pngStoredJson,
            preferredModel: ImageModels.animeDiffusionV45Full,
            fallbackToOtherModel: false,
          )?.encoding,
          encV45,
        );
        expect(
          NovelAiVibeCodec.selectEncodingForModel(
            pngStoredJson,
            preferredModel: ImageModels.animeDiffusionV4Full,
            fallbackToOtherModel: false,
          )?.encoding,
          encV4,
        );

        // 5) 导出为纯编码 JSON 并经 VibeImportService.importFromEncoding 再导入。
        final encodedOut = await RefsExporter.build(
          [fullEntry],
          RefsExportPlan(
            keys: [fullEntry.id],
            format: RefsExportFormat.encoded,
            folder: exportDir.path,
          ),
          model: ImageModels.animeDiffusionV45Full,
        );
        final encodedText = utf8.decode(encodedOut.single.bytes);
        final encodedJson = jsonDecode(encodedText) as Map<String, dynamic>;
        final encodedEntry =
            (encodedJson['vibes'] as List).single as Map<String, dynamic>;
        expect(
          (encodedEntry['encodings'] as Map).keys,
          containsAll(['v4-5full', 'v4full']),
        );

        final reimportEncoded = await importer.importFromEncoding(
          items: [
            VibeEncodingImportItem(
              source: 'ReimportedEncoded',
              encoding: encodedText,
            ),
          ],
          conflictResolution: ConflictResolution.rename,
        );
        expect(reimportEncoded.successCount, 1);
        final encodedStoredJson =
            jsonDecode(
                  await File(
                    reimportEncoded.importedEntries.single.filePath!,
                  ).readAsString(),
                )
                as Map<String, dynamic>;
        expect(
          NovelAiVibeCodec.selectEncodingForModel(
            encodedStoredJson,
            preferredModel: ImageModels.animeDiffusionV45Full,
            fallbackToOtherModel: false,
          )?.encoding,
          encV45,
        );
        expect(
          NovelAiVibeCodec.selectEncodingForModel(
            encodedStoredJson,
            preferredModel: ImageModels.animeDiffusionV4Full,
            fallbackToOtherModel: false,
          )?.encoding,
          encV4,
        );

        // 6) ZIP 归档导出也保留双模型。
        final zipBytes = await VibeExportUtils.buildVibeZipArchiveBytes([
          fullEntry,
        ]);
        final archive = ZipDecoder().decodeBytes(zipBytes);
        final zipVibeJson =
            jsonDecode(utf8.decode(archive.files.single.content as List<int>))
                as Map<String, dynamic>;
        expect(
          (zipVibeJson['encodings'] as Map).keys,
          containsAll(['v4-5full', 'v4full']),
        );

        // 5b) 纯编码 JSON 往返不重复塞入多余 'unknown' 变体。
        expect((encodedStoredJson['encodings']['v4-5full'] as Map).length, 1);
        expect((encodedStoredJson['encodings']['v4full'] as Map).length, 1);

        // 整个导出链路从未改写原库文件字节。
        expect(await File(fullEntry.filePath!).readAsBytes(), diskBeforeExport);
      },
    );

    test(
      'encoded JSON without top-level model and buildSingleMap with null encodingModel never misassign V4.5 encoding to v4full',
      () async {
        const encV45 = 'V45_ONLY_NO_MODEL_FIELD==';
        final modelLessJson = jsonEncode({
          'vibes': [
            {
              'name': 'ModelLessV45',
              'encoding': encV45,
              'strength': 0.65,
              'information_extracted': 0.7,
              'encodings': {
                'v4-5full': {
                  'hash_key_v45': {
                    'encoding': encV45,
                    'params': {'information_extracted': 0.7},
                  },
                },
              },
            },
          ],
        });

        final parsed = await VibeFileParser.fromJsonDetailed(
          'model_less.json',
          Uint8List.fromList(utf8.encode(modelLessJson)),
        );
        expect(parsed, hasLength(1));
        expect(parsed.single.vibe.vibeEncoding, encV45);
        expect(
          parsed.single.vibe.encodingModel,
          ImageModels.animeDiffusionV45Full,
        );
        expect(parsed.single.encodings!.keys, ['v4-5full']);
        expect(parsed.single.encodings!.containsKey('v4full'), isFalse);
        expect((parsed.single.encodings!['v4-5full'] as Map).keys, [
          'hash_key_v45',
        ]);

        // buildSingleMap 在 encodingModel 为空且 fallbackModel 为 V4 Full 时，
        // 若 preservedEncodings 已明确归属 v4-5full，不得伪造 v4full 键。
        final built = NovelAiVibeCodec.buildSingleMap(
          const VibeReference(
            displayName: 'NullModelV45',
            vibeEncoding: encV45,
            encodingModel: null,
            sourceType: VibeSourceType.naiv4vibe,
          ),
          fallbackModel: ImageModels.animeDiffusionV4Full,
          preservedEncodings: parsed.single.encodings,
        );
        expect((built['encodings'] as Map).keys, ['v4-5full']);
        expect((built['encodings'] as Map).containsKey('v4full'), isFalse);
        expect(
          (built['importInfo'] as Map)['model'],
          ImageModels.animeDiffusionV45Full,
        );
        expect(NovelAiVibeCodec.validateSingleMap(built), isTrue);
      },
    );

    test(
      'bundle split/pick, overwrite replace, notifier repo, decoder, metadata service and model-id/key compatibility preserve all models without duplicate encoding',
      () async {
        const child1V45 = 'CHILD1_V45==';
        const child1V4 = 'CHILD1_V4==';
        const child2V45 = 'CHILD2_V45==';
        const child2V4 = 'CHILD2_V4==';
        final raw1 = _makeSolidPng(20, 80, 160);
        final raw2 = _makeSolidPng(180, 60, 40);

        final bundleBytes = Uint8List.fromList(
          utf8.encode(
            NovelAiVibeCodec.encodeJson({
              'identifier': NovelAiVibeCodec.bundleIdentifier,
              'version': NovelAiVibeCodec.version,
              'vibes': [
                _buildDualModelSingleMap(
                  name: 'ChildOne',
                  v45Encoding: child1V45,
                  v4Encoding: child1V4,
                  rawImage: raw1,
                ),
                _buildDualModelSingleMap(
                  name: 'ChildTwo',
                  v45Encoding: child2V45,
                  v4Encoding: child2V4,
                  rawImage: raw2,
                ),
              ],
            }),
          ),
        );

        final importer = VibeImportService(
          repository: VibeLibraryStorageImportRepository(storage),
        );

        // 1) RefsImportSession 拆分导入（RefsBundleImport.split）保留双模型。
        final splitSession = await RefsImportSession.prepare([
          DroppedFileData(
            fileName: 'DualPack.naiv4vibebundle',
            bytes: bundleBytes,
          ),
        ], model: ImageModels.animeDiffusionV4Full);
        final splitResult = await splitSession.execute(
          RefsImportPlan(
            rows: [
              RefsImportRowPlan(
                id: splitSession.draft.rows.single.id,
                name: 'DualPack',
                bundle: RefsBundleImport.split,
              ),
            ],
          ),
          importer,
          alive: () => true,
        );
        expect(splitResult.success, 2);

        final splitChild2 = (await storage.findEntryByName(
          'DualPack - ChildTwo',
        ))!;
        final splitChild2Json =
            jsonDecode(await File(splitChild2.filePath!).readAsString())
                as Map<String, dynamic>;
        expect(
          (splitChild2Json['encodings'] as Map).keys,
          containsAll(['v4-5full', 'v4full']),
        );

        // 2) RefsImportSession 挑子项（RefsBundleImport.pick）+ 同名覆盖（overwrite）保留双模型。
        final pickSession = await RefsImportSession.prepare([
          DroppedFileData(
            fileName: 'DualPack.naiv4vibebundle',
            bytes: bundleBytes,
          ),
        ], model: ImageModels.animeDiffusionV45Full);
        final pickResult = await pickSession.execute(
          RefsImportPlan(
            rows: [
              RefsImportRowPlan(
                id: pickSession.draft.rows.single.id,
                name: 'DualPack',
                bundle: RefsBundleImport.pick,
                picked: const [1],
                duplicate: RefsDuplicate.overwrite,
              ),
            ],
          ),
          importer,
          alive: () => true,
        );
        expect(pickResult.success, 1);
        final overwrittenChild2 = (await storage.findEntryByName(
          'DualPack - ChildTwo',
        ))!;
        final overwrittenJson =
            jsonDecode(await File(overwrittenChild2.filePath!).readAsString())
                as Map<String, dynamic>;
        expect(
          (overwrittenJson['encodings'] as Map).keys,
          containsAll(['v4-5full', 'v4full']),
        );

        // 3) VibeLibraryNotifierImportRepository 透传 preservedEncodings。
        final notifierRepo = VibeLibraryNotifierImportRepository(
          onGetAllEntries: storage.getAllEntries,
          onFindEntryByName: storage.findEntryByName,
          onSaveEntry: storage.saveEntry,
          onSaveEntryWithEncodings:
              (entry, {Map<String, dynamic>? preservedEncodings}) => storage
                  .saveEntry(entry, preservedEncodings: preservedEncodings),
          onSaveBundleEntry: storage.saveBundleEntry,
          onSaveBundleEntryWithEncodings:
              (
                vibes, {
                required String name,
                String? categoryId,
                List<String>? tags,
                VibeLibraryEntry? replaceEntry,
                List<Map<String, dynamic>?>? preservedEncodings,
              }) => storage.saveBundleEntry(
                vibes,
                name: name,
                categoryId: categoryId,
                tags: tags,
                replaceEntry: replaceEntry,
                preservedEncodings: preservedEncodings,
              ),
        );
        final notifierImporter = VibeImportService(repository: notifierRepo);
        final notifierSaved = await notifierImporter.importPrepared(
          name: 'NotifierDualBundle',
          references: await VibeFileParser.fromBundle(
            'DualPack.naiv4vibebundle',
            bundleBytes,
            preferredModel: ImageModels.animeDiffusionV4Full,
          ),
          bundle: true,
          preservedEncodings: [
            for (final item in await VibeFileParser.fromBundleDetailed(
              'DualPack.naiv4vibebundle',
              bundleBytes,
              preferredModel: ImageModels.animeDiffusionV4Full,
            ))
              item.encodings,
          ],
        );
        expect(notifierSaved.successCount, 1);
        final bundleEntry = notifierSaved.importedEntries.single;

        // 4) 副模型 V4 Full 与 Inpainting 下读取有原图双模型 Bundle 均不再触发重复付费重编码；
        //    切到 Curated 仍准确要求编码，绝不跨模型混配。
        final v4BundleVibes = await VibeFileStorageService()
            .extractVibesFromBundle(
              bundleEntry.filePath!,
              preferredModel: ImageModels.animeDiffusionV4Full,
            );
        expect(v4BundleVibes[0].vibeEncoding, child1V4);
        expect(v4BundleVibes[1].vibeEncoding, child2V4);
        expect(
          v4BundleVibes[0].needsEncodingForModel(
            ImageModels.animeDiffusionV4Full,
          ),
          isFalse,
        );
        expect(
          v4BundleVibes[0].needsEncodingForModel(
            ImageModels.animeDiffusionV4FullInpainting,
          ),
          isFalse,
        );
        expect(
          v4BundleVibes[0].needsEncodingForModel(
            ImageModels.animeDiffusionV4Curated,
          ),
          isTrue,
        );
        expect(
          v4BundleVibes[0].needsEncodingForModel(
            ImageModels.animeDiffusionV45Full,
          ),
          isTrue,
        );

        // 5) GenerationReferenceDecoder.vibes 与 VibeMetadataService 均按当前模型取编码并保留多模型。
        final decodedForV4 = await const GenerationReferenceDecoder().vibes(
          GenerationReferenceFile('DualPack.naiv4vibebundle', bundleBytes),
          preferredModel: ImageModels.animeDiffusionV4Full,
        );
        expect(decodedForV4[0].vibeEncoding, child1V4);
        expect(decodedForV4[1].vibeEncoding, child2V4);

        final embeddedPng = await VibeExportUtils.buildEmbeddedPngBytes(
          vibes: v4BundleVibes,
          carrierImageBytes: raw1,
          defaultModel: ImageModels.animeDiffusionV4Full,
          preservedEncodings: await VibeFileStorageService().loadFileEncodings(
            bundleEntry.filePath!,
          ),
        );
        final metadataItems = await VibeMetadataService()
            .extractAllVibesDetailedFromImage(
              embeddedPng,
              preferredModel: ImageModels.animeDiffusionV4Full,
            );
        expect(metadataItems, hasLength(2));
        expect(metadataItems[0].vibe.vibeEncoding, child1V4);
        expect(
          metadataItems[0].encodedModels,
          containsAll([
            ImageModels.animeDiffusionV45Full,
            ImageModels.animeDiffusionV4Full,
          ]),
        );

        // 6) readFileEncodingsSync 对 .png 非 JSON 路径直接短路返回空列表。
        final pngPath = p.join(exportDir.path, 'carrier.png');
        await File(pngPath).writeAsBytes(embeddedPng, flush: true);
        expect(VibeFileStorageService.readFileEncodingsSync(pngPath), isEmpty);
      },
    );

    test(
      'RefsExporter syncs updated preview thumbnail, falls back when filePath is missing or PNG, and keeps thumbnail-only unencoded bundle children exportable to PNG',
      () async {
        const encV45 = 'EXP_V45==';
        const encV4 = 'EXP_V4==';
        final rawImg = _makeSolidPng(10, 40, 90);
        final updatedCover = _makeSolidPng(230, 190, 20);
        final dualBytes = Uint8List.fromList(
          utf8.encode(
            NovelAiVibeCodec.encodeJson(
              _buildDualModelSingleMap(
                name: 'CoverSync',
                v45Encoding: encV45,
                v4Encoding: encV4,
                rawImage: rawImg,
              ),
            ),
          ),
        );
        final entry = await storage.importOriginalVibeFile(
          dualBytes,
          parsed: await VibeFileParser.parseFile(
            'CoverSync.naiv4vibe',
            dualBytes,
          ),
          name: 'CoverSync',
          bundle: false,
        );
        final diskBefore = await File(entry.filePath!).readAsBytes();
        await storage.updateEntryThumbnail(entry.id, updatedCover);
        final withNewCover = (await storage.getEntry(
          entry.id,
        ))!.copyWith(thumbnail: updatedCover);

        final exported = await RefsExporter.build(
          [withNewCover],
          RefsExportPlan(
            keys: [withNewCover.id],
            format: RefsExportFormat.vibeFile,
            folder: exportDir.path,
            thumbnails: true,
          ),
          model: ImageModels.animeDiffusionV45Full,
        );
        final exportedJson =
            jsonDecode(utf8.decode(exported.single.bytes))
                as Map<String, dynamic>;
        expect(
          exportedJson['thumbnail'],
          NovelAiVibeCodec.imageDataUri(updatedCover),
        );
        expect(
          (exportedJson['encodings'] as Map).keys,
          containsAll(['v4-5full', 'v4full']),
        );
        expect(await File(entry.filePath!).readAsBytes(), diskBefore);

        // 失链路径 / PNG 路径安全回退，不抛出 PathNotFoundException / FormatException。
        final missingPathEntry = withNewCover.copyWith(
          filePath: p.join(exportDir.path, 'does_not_exist.naiv4vibe'),
        );
        final missingExport = await RefsExporter.build(
          [missingPathEntry],
          RefsExportPlan(
            keys: [missingPathEntry.id],
            format: RefsExportFormat.vibeFile,
            folder: exportDir.path,
          ),
          model: ImageModels.animeDiffusionV45Full,
        );
        expect(
          NovelAiVibeCodec.validateSingleMap(
            jsonDecode(utf8.decode(missingExport.single.bytes))
                as Map<String, dynamic>,
          ),
          isTrue,
        );

        final pngPath = p.join(exportDir.path, 'legacy_carrier.png');
        await File(pngPath).writeAsBytes(rawImg, flush: true);
        final pngPathEntry = withNewCover.copyWith(filePath: pngPath);
        final pngPathExport = await RefsExporter.build(
          [pngPathEntry],
          RefsExportPlan(
            keys: [pngPathEntry.id],
            format: RefsExportFormat.vibeFile,
            folder: exportDir.path,
          ),
          model: ImageModels.animeDiffusionV45Full,
        );
        expect(
          NovelAiVibeCodec.validateSingleMap(
            jsonDecode(utf8.decode(pngPathExport.single.bytes))
                as Map<String, dynamic>,
          ),
          isTrue,
        );

        // 仅含 thumbnail 的未编码子项在 thumbnails: false 导出 PNG 时不抛 StateError。
        final thumbOnlyBundle =
            VibeLibraryEntry.fromVibeReference(
              name: 'ThumbOnlyBundle',
              vibeData: VibeReference(
                displayName: 'UnencodedThumbChild',
                vibeEncoding: '',
                thumbnail: rawImg,
                sourceType: VibeSourceType.rawImage,
              ),
            ).copyWith(
              bundleId: 'thumb-only',
              bundledVibeNames: const ['UnencodedThumbChild'],
              bundledVibeEncodings: const [''],
              bundledVibePreviews: [rawImg],
              bundledVibeStrengths: const [0.6],
              bundledVibeInfoExtracted: const [0.7],
            );
        final pngExport = await RefsExporter.build(
          [thumbOnlyBundle],
          RefsExportPlan(
            keys: [thumbOnlyBundle.id],
            format: RefsExportFormat.png,
            folder: exportDir.path,
            thumbnails: false,
          ),
          model: ImageModels.animeDiffusionV45Full,
        );
        expect(pngExport.single.bytes, isNotEmpty);
      },
    );

    test(
      'saveBundleChildParams preserves dual-model encodings on encoding-only bundle and rolls back bundle bytes when Hive commit fails',
      () async {
        const c1V45 = 'BUNDLE_ENC_C1_V45==';
        const c1V4 = 'BUNDLE_ENC_C1_V4==';
        const c2V45 = 'BUNDLE_ENC_C2_V45==';
        const c2V4 = 'BUNDLE_ENC_C2_V4==';
        final bundleBytes = Uint8List.fromList(
          utf8.encode(
            NovelAiVibeCodec.encodeJson({
              'identifier': NovelAiVibeCodec.bundleIdentifier,
              'version': NovelAiVibeCodec.version,
              'vibes': [
                _buildDualModelSingleMap(
                  name: 'EncChild1',
                  v45Encoding: c1V45,
                  v4Encoding: c1V4,
                  rawImage: null,
                ),
                _buildDualModelSingleMap(
                  name: 'EncChild2',
                  v45Encoding: c2V45,
                  v4Encoding: c2V4,
                  rawImage: null,
                ),
              ],
            }),
          ),
        );

        final bundleEntry = await storage.importOriginalVibeFile(
          bundleBytes,
          parsed: await VibeFileParser.fromBundle(
            'EncOnlyBundle.naiv4vibebundle',
            bundleBytes,
          ),
          name: 'EncOnlyBundle',
          bundle: true,
        );

        // 正常改参保存子项 1 的 strength，两条子项的 V4.5 + V4 编码均完整保留。
        final updated = await storage.saveBundleChildParams(
          bundleEntry.id,
          childIndex: 1,
          strength: 0.85,
          infoExtracted: 0.7,
        );
        expect(updated, isNotNull);
        final savedJson =
            jsonDecode(await File(bundleEntry.filePath!).readAsString())
                as Map<String, dynamic>;
        final savedChildren = (savedJson['vibes'] as List)
            .cast<Map<String, dynamic>>();
        expect(
          NovelAiVibeCodec.selectEncodingForModel(
            savedChildren[0],
            preferredModel: ImageModels.animeDiffusionV45Full,
            fallbackToOtherModel: false,
          )?.encoding,
          c1V45,
        );
        expect(
          NovelAiVibeCodec.selectEncodingForModel(
            savedChildren[0],
            preferredModel: ImageModels.animeDiffusionV4Full,
            fallbackToOtherModel: false,
          )?.encoding,
          c1V4,
        );
        expect(
          NovelAiVibeCodec.selectEncodingForModel(
            savedChildren[1],
            preferredModel: ImageModels.animeDiffusionV45Full,
            fallbackToOtherModel: false,
          )?.encoding,
          c2V45,
        );
        expect(
          NovelAiVibeCodec.selectEncodingForModel(
            savedChildren[1],
            preferredModel: ImageModels.animeDiffusionV4Full,
            fallbackToOtherModel: false,
          )?.encoding,
          c2V4,
        );

        // Hive 提交失败时，磁盘 Bundle 文件自动逐字节回滚到修改前状态。
        final bytesBeforeFault = await File(
          bundleEntry.filePath!,
        ).readAsBytes();
        Hive.registerAdapter(_FailBundleWriteAdapter(), override: true);
        try {
          await expectLater(
            storage.saveBundleChildParams(
              bundleEntry.id,
              childIndex: 1,
              strength: 0.25,
              infoExtracted: 0.7,
            ),
            throwsA(
              isA<StateError>().having(
                (e) => e.message,
                'cause',
                'injected bundle index write failure',
              ),
            ),
          );
        } finally {
          Hive.registerAdapter(VibeLibraryEntryAdapter(), override: true);
        }
        expect(
          await File(bundleEntry.filePath!).readAsBytes(),
          bytesBeforeFault,
        );
        expect(
          (await storage.getEntryRecord(
            bundleEntry.id,
          ))!.bundledVibeStrengths![1],
          0.85,
        );
        await storage.close();

        // Also exercise an error after replacing the file but before the
        // writer returns to the index commit.
        final faultyStorage = VibeLibraryStorageService(
          fileStorage: _ClosingHiveOnBundleOverwriteFileStorage(() async {
            throw HiveError('injected failure after publishing file');
          }),
          thumbnailNormalizer: (bytes) async => bytes,
        );
        await faultyStorage.init();
        await expectLater(
          faultyStorage.saveBundleChildParams(
            bundleEntry.id,
            childIndex: 1,
            strength: 0.25,
            infoExtracted: 0.7,
          ),
          throwsA(isA<HiveError>()),
        );
        expect(
          await File(bundleEntry.filePath!).readAsBytes(),
          bytesBeforeFault,
        );
        await faultyStorage.close();
        // 恢复正常 storage 供 tearDown 清理。
        storage = VibeLibraryStorageService(
          thumbnailNormalizer: (bytes) async => bytes,
        );
        await storage.init();
      },
    );

    test(
      'switching active model between V4.5 and V4 selects matching encoding for both raw-backed and encoding-only dual-model entries without losing secondary encodings on param save',
      () async {
        const encRawV45 = 'ENC_RAW_V45';
        const encRawV4 = 'ENC_RAW_V4';
        const encOnlyV45 = 'ENC_ONLY_V45';
        const encOnlyV4 = 'ENC_ONLY_V4';
        final rawImg = _makeSolidPng(90, 180, 70);

        final rawDualBytes = Uint8List.fromList(
          utf8.encode(
            NovelAiVibeCodec.encodeJson(
              _buildDualModelSingleMap(
                name: 'RawDual',
                v45Encoding: encRawV45,
                v4Encoding: encRawV4,
                rawImage: rawImg,
              ),
            ),
          ),
        );
        final encOnlyDualBytes = Uint8List.fromList(
          utf8.encode(
            NovelAiVibeCodec.encodeJson(
              _buildDualModelSingleMap(
                name: 'EncOnlyDual',
                v45Encoding: encOnlyV45,
                v4Encoding: encOnlyV4,
                rawImage: null,
              ),
            ),
          ),
        );

        final rawEntry = await storage.importOriginalVibeFile(
          rawDualBytes,
          parsed: await VibeFileParser.parseFile(
            'RawDual.naiv4vibe',
            rawDualBytes,
          ),
          name: 'RawDual',
          bundle: false,
        );
        final encOnlyEntry = await storage.importOriginalVibeFile(
          encOnlyDualBytes,
          parsed: await VibeFileParser.parseFile(
            'EncOnlyDual.naiv4vibe',
            encOnlyDualBytes,
          ),
          name: 'EncOnlyDual',
          bundle: false,
        );

        final rawReloaded = (await storage.getEntry(rawEntry.id))!;
        final encOnlyReloaded = (await storage.getEntry(encOnlyEntry.id))!;

        final rawStatus = RefsVibeStatus.fromEntry(rawReloaded);
        expect(
          rawStatus.encoding(ImageModels.animeDiffusionV45Full),
          RefsEncoding.ready,
        );
        expect(
          rawStatus.encoding(ImageModels.animeDiffusionV4Full),
          RefsEncoding.ready,
        );
        expect(
          rawStatus.encoding(ImageModels.animeDiffusionV45Curated),
          RefsEncoding.reencode,
        );

        final encOnlyStatus = RefsVibeStatus.fromEntry(encOnlyReloaded);
        expect(
          encOnlyStatus.encoding(ImageModels.animeDiffusionV45Full),
          RefsEncoding.ready,
        );
        expect(
          encOnlyStatus.encoding(ImageModels.animeDiffusionV4Full),
          RefsEncoding.ready,
        );
        expect(
          encOnlyStatus.encoding(ImageModels.animeDiffusionV45Curated),
          RefsEncoding.unusable,
        );

        final container = ProviderContainer(
          overrides: [
            vibeLibraryStorageServiceProvider.overrideWithValue(storage),
            authNotifierProvider.overrideWith(_OfflineAuth.new),
            imageGenerationNotifierProvider.overrideWith(_IdleGeneration.new),
            refsDraftBackupProvider.overrideWithValue(_MemoryRefsDraftBackup()),
          ],
        );
        addTearDown(container.dispose);

        // V4.5 下添加：取得 V4.5 编码。
        container
            .read(generationParamsNotifierProvider.notifier)
            .updateModel(ImageModels.animeDiffusionV45Full);
        final addedV45 = await container
            .read(refsGenerationTargetProvider)
            .addVibes([encOnlyEntry.id], replace: true, alive: () => true);
        expect(addedV45.count, 1);
        expect(
          container
              .read(generationParamsNotifierProvider)
              .vibeReferencesV4
              .single
              .vibeEncoding,
          encOnlyV45,
        );

        // 切到 V4 Full 下添加：无原图双模型条目也可用，并精确取出 V4 编码！
        container
            .read(generationParamsNotifierProvider.notifier)
            .updateModel(ImageModels.animeDiffusionV4Full);
        final addedV4 = await container
            .read(refsGenerationTargetProvider)
            .addVibes([encOnlyEntry.id], replace: true, alive: () => true);
        expect(addedV4.count, 1);
        final v4Ref = container
            .read(generationParamsNotifierProvider)
            .vibeReferencesV4
            .single;
        expect(v4Ref.vibeEncoding, encOnlyV4);
        expect(v4Ref.encodingModel, ImageModels.animeDiffusionV4Full);

        // 模拟冷启动/重建（清空内存 _origins/vibeOrigins）：tray() 经 RefsVibeStatus.fingerprints
        // 仍能精确识别副模型 V4 编码的 inGeneration 归属。
        final coldTarget = RefsGenerationTarget(
          container.read(refsGenerationTargetProvider).ref,
          _MemoryRefsDraftBackup(),
        );
        final coldTray = coldTarget.tray(
          RefsKind.vibe,
          statuses: {
            encOnlyEntry.id: RefsVibeStatus.fromEntry(encOnlyReloaded),
          },
        );
        expect(coldTray.items.single.entryKey, encOnlyEntry.id);

        // 切到不存在编码的 V4.5 Curated 下仍明确拒绝。
        container
            .read(generationParamsNotifierProvider.notifier)
            .updateModel(ImageModels.animeDiffusionV45Curated);
        await expectLater(
          container
              .read(refsGenerationTargetProvider)
              .addVibes([encOnlyEntry.id], replace: true, alive: () => true),
          throwsStateError,
        );

        // 在副模型 V4 下修改无原图双模型条目的 strength 并保存参数，不得丢失 V4.5 编码。
        final v4Loaded = (await storage.getEntry(
          encOnlyEntry.id,
          preferredModel: ImageModels.animeDiffusionV4Full,
        ))!;
        await storage.saveEntryParams(
          encOnlyEntry.id,
          strength: 0.85,
          infoExtracted: v4Loaded.infoExtracted,
          persistedVibeData: v4Loaded.toVibeReference().copyWith(
            strength: 0.85,
          ),
        );
        final afterSaveJson =
            jsonDecode(await File(encOnlyEntry.filePath!).readAsString())
                as Map<String, dynamic>;
        expect(
          NovelAiVibeCodec.selectEncodingForModel(
            afterSaveJson,
            preferredModel: ImageModels.animeDiffusionV45Full,
            fallbackToOtherModel: false,
          )?.encoding,
          encOnlyV45,
        );
        expect(
          NovelAiVibeCodec.selectEncodingForModel(
            afterSaveJson,
            preferredModel: ImageModels.animeDiffusionV4Full,
            fallbackToOtherModel: false,
          )?.encoding,
          encOnlyV4,
        );
      },
    );
  });
}
