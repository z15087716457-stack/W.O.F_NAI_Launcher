import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/data/models/vibe/vibe_library_entry.dart';
import 'package:nai_launcher/data/services/metadata/unified_metadata_parser.dart';
import 'package:nai_launcher/presentation/ui/refs/refs_contract.dart';
import 'package:nai_launcher/presentation/wiring/refs_exporter.dart';

Uint8List _pngWithCorruptAuxChunk({
  required String commentJson,
  required String auxChunkType,
  required List<int> auxPayload,
}) {
  final base = Uint8List.fromList(
    img.encodePng(img.Image(width: 8, height: 8)),
  );
  final withComment = UnifiedMetadataParser.embedTextChunkOnly(
    base,
    'Comment',
    commentJson,
  );
  // Insert the corrupted auxiliary text chunk immediately before IEND.
  final iendOffset = withComment.length - 12;
  final out = BytesBuilder(copy: false)
    ..add(withComment.sublist(0, iendOffset));
  final typeBytes = ascii.encode(auxChunkType);
  final lenBytes = ByteData(4)..setUint32(0, auxPayload.length, Endian.big);
  final crcInput = BytesBuilder(copy: false)
    ..add(typeBytes)
    ..add(auxPayload);
  final crcBytes = ByteData(4)
    ..setUint32(0, getCrc32(crcInput.toBytes()), Endian.big);
  out
    ..add(lenBytes.buffer.asUint8List())
    ..add(typeBytes)
    ..add(auxPayload)
    ..add(crcBytes.buffer.asUint8List())
    ..add(withComment.sublist(iendOffset));
  return out.toBytes();
}

void main() {
  group('#95 PNG corrupt auxiliary text chunk isolation', () {
    final commentJson = jsonEncode({
      'prompt': '1girl, intact metadata',
      'seed': 959595,
    });

    test('invalid zTXt chunk does not block readable Comment chunk', () {
      final corruptZtxt = <int>[
        ...latin1.encode('BadZtxt'),
        0,
        99, // invalid compression method
        1,
        2,
        3,
      ];
      final bytes = _pngWithCorruptAuxChunk(
        commentJson: commentJson,
        auxChunkType: 'zTXt',
        auxPayload: corruptZtxt,
      );
      final parsed = UnifiedMetadataParser.parseFromImageBytes(bytes);
      expect(parsed.success, isTrue, reason: parsed.errorMessage);
      expect(parsed.metadata?.seed, 959595);
      expect(parsed.metadata?.prompt, '1girl, intact metadata');

      final extracted = UnifiedMetadataParser.extractPngTextData(bytes);
      expect(extracted.containsKey('Comment'), isTrue);
      expect(extracted.containsKey('BadZtxt'), isFalse);
    });

    test('invalid iTXt chunk does not block readable Comment chunk', () {
      final corruptItxt = <int>[
        ...latin1.encode('BadItxt'),
        0,
        1, // compressed
        0,
        0, // empty language tag
        0, // empty translated keyword
        0x78,
        0x9c,
        0xde,
        0xad, // invalid zlib payload
      ];
      final bytes = _pngWithCorruptAuxChunk(
        commentJson: commentJson,
        auxChunkType: 'iTXt',
        auxPayload: corruptItxt,
      );
      final parsed = UnifiedMetadataParser.parseFromImageBytes(bytes);
      expect(parsed.success, isTrue, reason: parsed.errorMessage);
      expect(parsed.metadata?.seed, 959595);
      expect(parsed.metadata?.prompt, '1girl, intact metadata');
    });
  });

  group('R5B RefsExporter.export atomic collision safety', () {
    test(
      'four concurrent same-name exports preserve all four distinct encodings',
      () async {
        final dir = await Directory.systemTemp.createTemp('wave3_r5b_');
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });

        final entries = [
          for (var i = 0; i < 4; i++)
            VibeLibraryEntry(
              id: 'entry-$i',
              name: 'same-name',
              vibeDisplayName: 'same-name',
              vibeEncoding: 'encoding-payload-$i',
              encodingModel: ImageModels.animeDiffusionV45Full,
              createdAt: DateTime(2026, 12, 1),
            ),
        ];
        final plan = RefsExportPlan(
          keys: const ['ignored'],
          folder: dir.path,
          format: RefsExportFormat.vibeFile,
        );

        final results = await Future.wait([
          for (final entry in entries)
            RefsExporter.export(
              [entry],
              plan,
              model: ImageModels.animeDiffusionV45Full,
            ),
        ]);
        final allPaths = results.expand((list) => list).toList();
        expect(allPaths, hasLength(4));
        expect(allPaths.toSet(), hasLength(4));

        final readEncodings = <String>{};
        for (final filePath in allPaths) {
          final json =
              jsonDecode(await File(filePath).readAsString())
                  as Map<String, dynamic>;
          final encodings = json['encodings'] as Map<String, dynamic>;
          final v45 = encodings['v4-5full'] as Map<String, dynamic>;
          final variant = v45.values.single as Map<String, dynamic>;
          readEncodings.add(variant['encoding'] as String);
        }
        expect(readEncodings, {
          'encoding-payload-0',
          'encoding-payload-1',
          'encoding-payload-2',
          'encoding-payload-3',
        });
      },
    );

    test('existing directory with same name does not block export', () async {
      final dir = await Directory.systemTemp.createTemp('wave3_r5b_dir_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final blockingDir = Directory('${dir.path}/same-name.naiv4vibe');
      await blockingDir.create();

      final entry = VibeLibraryEntry(
        id: 'entry-dir',
        name: 'same-name',
        vibeDisplayName: 'same-name',
        vibeEncoding: 'dir-safe-encoding',
        encodingModel: ImageModels.animeDiffusionV45Full,
        createdAt: DateTime(2026, 12, 1),
      );
      final paths = await RefsExporter.export(
        [entry],
        RefsExportPlan(
          keys: const ['entry-dir'],
          folder: dir.path,
          format: RefsExportFormat.vibeFile,
        ),
        model: ImageModels.animeDiffusionV45Full,
      );
      expect(paths, hasLength(1));
      expect(await blockingDir.exists(), isTrue);
      expect(paths.single, isNot(blockingDir.path));
      expect(
        await File(paths.single).readAsString(),
        contains('dir-safe-encoding'),
      );
    });
  });
}
