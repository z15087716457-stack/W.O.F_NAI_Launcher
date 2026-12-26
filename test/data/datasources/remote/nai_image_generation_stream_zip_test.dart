import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:msgpack_dart/msgpack_dart.dart' as msgpack;
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/core/utils/zip_utils.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_enhancement_api_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_generation_api_service.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('B20 stream ZIP fallback', () {
    for (final count in [1, 3, 6]) {
      test(
        'delivers all $count images in order matching ordinary ZIP response',
        () async {
          final images = [
            for (var i = 0; i < count; i++)
              _solidPng(
                width: 64 + i * 8,
                height: 64,
                r: 20 + i * 35,
                g: 40 + i * 20,
                b: 80 + i * 15,
              ),
          ];
          final zipBytes = _encodePngZip(images);
          final adapter = _StaticReplyAdapter(
            zipBytes,
            contentType: 'application/x-zip-compressed',
          );
          final params = ImageParams(
            model: 'nai-diffusion-4-5-full',
            prompt: 'synthetic batch $count',
            nSamples: count,
            seed: 52 + count,
            width: 128,
            height: 128,
            vibeReferencesV4: [
              VibeReference(
                displayName: 'preencoded',
                vibeEncoding: base64Encode(const [1, 2, 3, 4]),
                strength: 0.6,
                infoExtracted: 0.7,
              ),
            ],
          );

          final normal = await adapter.api().generateImage(params);
          final chunks = await adapter
              .api()
              .generateImageStream(params)
              .toList();
          final finals = chunks.where((c) => c.hasFinalImage).toList();

          expect(chunks.any((c) => c.hasError), isFalse);
          expect(normal.$1, hasLength(count));
          expect(finals, hasLength(count));
          expect(
            finals.map((c) => c.sampleIndex).toList(),
            List.generate(count, (i) => i),
          );
          for (var i = 0; i < count; i++) {
            expect(finals[i].finalImage, orderedEquals(images[i]));
            expect(finals[i].finalImage, orderedEquals(normal.$1[i]));
            expect(finals[i].vibeEncodings, equals(normal.$2));
            expect(finals[i].vibeEncodings, isNotEmpty);
          }
          expect(adapter.calls, 2);
        },
      );
    }

    test(
      'handles ZIP header split across 1-byte chunks without resend',
      () async {
        final images = [
          for (var i = 0; i < 3; i++)
            _solidPng(width: 64, height: 64, r: i * 80, g: 50, b: 120),
        ];
        final zipBytes = _encodePngZip(images);
        final adapter = _StaticReplyAdapter(
          zipBytes,
          contentType: 'application/x-msgpack',
          chunkPlan: [1, 1, 2, 65536],
        );
        const params = ImageParams(
          prompt: 'split pk header',
          nSamples: 3,
          seed: 7,
          width: 128,
          height: 128,
        );

        final chunks = await adapter.api().generateImageStream(params).toList();
        final finals = chunks.where((c) => c.hasFinalImage).toList();

        expect(chunks.any((c) => c.hasError), isFalse);
        expect(finals.map((c) => c.sampleIndex).toList(), [0, 1, 2]);
        for (var i = 0; i < images.length; i++) {
          expect(finals[i].finalImage, orderedEquals(images[i]));
        }
        expect(adapter.calls, 1);
      },
    );

    test(
      'ignores non-image entries and directories while preserving slots',
      () async {
        final images = [
          for (var i = 0; i < 3; i++)
            _solidPng(width: 64, height: 64, r: 10 + i * 70, g: 90, b: 200),
        ];
        final archive = Archive()
          ..addFile(ArchiveFile('meta/', 0, Uint8List(0))..isFile = false)
          ..addFile(ArchiveFile.string('meta/info.txt', 'hello'))
          ..addFile(ArchiveFile('IMAGE_0.PNG', images[0].length, images[0]))
          ..addFile(ArchiveFile.string('notes.json', '{}'))
          ..addFile(ArchiveFile('sub/frame_1.jpg', images[1].length, images[1]))
          ..addFile(ArchiveFile('frame_2.JPEG', images[2].length, images[2]));
        final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive)!);
        final adapter = _StaticReplyAdapter(
          zipBytes,
          contentType: 'application/x-zip-compressed',
        );
        const params = ImageParams(
          prompt: 'mixed entries',
          nSamples: 3,
          seed: 19,
          width: 128,
          height: 128,
        );

        final chunks = await adapter.api().generateImageStream(params).toList();
        final finals = chunks.where((c) => c.hasFinalImage).toList();

        expect(chunks.any((c) => c.hasError), isFalse);
        expect(finals.map((c) => c.sampleIndex).toList(), [0, 1, 2]);
        for (var i = 0; i < images.length; i++) {
          expect(finals[i].finalImage, orderedEquals(images[i]));
        }
        expect(adapter.calls, 1);
      },
    );

    test(
      'ZipUtils.openImageBatch detaches STORE entry buffers from archive bytes',
      () {
        final images = [
          for (var i = 0; i < 3; i++)
            _solidPng(width: 64, height: 64, r: i * 90, g: 120, b: 40),
        ];
        final zipBytes = _encodePngZip(images, storeUncompressed: true);
        final batch = ZipUtils.openImageBatch(zipBytes);
        try {
          expect(batch.archiveError, isNull);
          expect(batch.totalImageEntries, 3);
          for (var i = 0; i < 3; i++) {
            final entry = batch.readEntry(i);
            expect(entry.isValid, isTrue);
            expect(entry.slotIndex, i);
            expect(entry.data, orderedEquals(images[i]));
            expect(
              identical(entry.data!.buffer, zipBytes.buffer),
              isFalse,
              reason: 'STORE entry must not pin the whole multi-image ZIP',
            );
          }
        } finally {
          batch.close();
        }
      },
    );

    test('inpaint ZIP fallback composites all 3 images in order', () async {
      // Keep both sample points outside the feathered boundary of the mask.
      final source = _solidPng(width: 512, height: 512, r: 10, g: 20, b: 30);
      final mask = _rectMaskPng(
        width: 512,
        height: 512,
        x: 128,
        y: 128,
        rectWidth: 256,
        rectHeight: 256,
      );
      final colors = [(220, 40, 40), (40, 220, 40), (40, 40, 220)];
      final generated = [
        for (final (r, g, b) in colors)
          _solidPng(width: 512, height: 512, r: r, g: g, b: b),
      ];
      final adapter = _StaticReplyAdapter(
        _encodePngZip(generated),
        contentType: 'application/x-zip-compressed',
      );
      final params = ImageParams(
        action: ImageGenerationAction.infill,
        model: 'nai-diffusion-4-5-full-inpainting',
        width: 512,
        height: 512,
        nSamples: 3,
        sourceImage: source,
        maskImage: mask,
      );

      final chunks = await adapter
          .api()
          .generateImageStream(params)
          .toList()
          .timeout(const Duration(seconds: 10));
      final finals = chunks.where((c) => c.hasFinalImage).toList();

      expect(chunks.any((c) => c.hasError), isFalse);
      expect(finals, hasLength(3));
      expect(finals.map((c) => c.sampleIndex).toList(), [0, 1, 2]);
      for (var i = 0; i < 3; i++) {
        final decoded = img.decodePng(finals[i].finalImage!)!;
        // Outside mask stays source color.
        expect(decoded.getPixel(4, 4).r.toInt(), 10);
        expect(decoded.getPixel(4, 4).g.toInt(), 20);
        expect(decoded.getPixel(4, 4).b.toInt(), 30);
        // Inside mask matches the i-th generated image color.
        final (er, eg, eb) = colors[i];
        expect(decoded.getPixel(256, 256).r.toInt(), closeTo(er, 15));
        expect(decoded.getPixel(256, 256).g.toInt(), closeTo(eg, 15));
        expect(decoded.getPixel(256, 256).b.toInt(), closeTo(eb, 15));
      }
      expect(adapter.calls, 1);
    });

    test(
      'cancel after first image stops remaining ZIP inpaint entries',
      () async {
        final source = _solidPng(width: 128, height: 128, r: 10, g: 20, b: 30);
        final mask = _rectMaskPng(
          width: 128,
          height: 128,
          x: 48,
          y: 48,
          rectWidth: 32,
          rectHeight: 32,
        );
        final generated = [
          for (var i = 0; i < 6; i++)
            _solidPng(width: 128, height: 128, r: 30 + i * 35, g: 100, b: 150),
        ];
        final adapter = _StaticReplyAdapter(
          _encodePngZip(generated),
          contentType: 'application/x-zip-compressed',
        );
        final service = adapter.api();
        final params = ImageParams(
          action: ImageGenerationAction.infill,
          model: 'nai-diffusion-4-5-full-inpainting',
          width: 128,
          height: 128,
          nSamples: 6,
          sourceImage: source,
          maskImage: mask,
        );

        final received = <int>[];
        final errors = <String>[];
        await for (final chunk in service.generateImageStream(params)) {
          if (chunk.hasFinalImage) {
            received.add(chunk.sampleIndex);
            if (received.length == 1) {
              service.cancelGeneration();
            }
          } else if (chunk.hasError) {
            errors.add(chunk.error!);
          }
        }

        expect(received, [0]);
        expect(errors, hasLength(1));
        expect(errors.single, contains('Cancelled'));
        expect(adapter.calls, 1);
      },
    );

    test('cancel while receiving ZIP chunks aborts before decoding', () async {
      final images = [
        for (var i = 0; i < 3; i++)
          _solidPng(width: 64, height: 64, r: i * 80, g: 60, b: 40),
      ];
      final zipBytes = _encodePngZip(images);
      final controller = StreamController<Uint8List>();
      final requestStarted = Completer<void>();
      final adapter = _StreamControllerAdapter(controller, requestStarted);
      final service = adapter.api();
      const params = ImageParams(
        prompt: 'cancel mid zip stream',
        nSamples: 3,
        width: 128,
        height: 128,
      );

      final chunksFuture = service.generateImageStream(params).toList();
      await requestStarted.future.timeout(const Duration(seconds: 2));
      final split = zipBytes.length ~/ 2;
      controller.add(Uint8List.sublistView(zipBytes, 0, split));
      await Future<void>.delayed(Duration.zero);
      service.cancelGeneration();
      controller.add(Uint8List.sublistView(zipBytes, split));
      await controller.close();

      final chunks = await chunksFuture.timeout(const Duration(seconds: 2));
      expect(chunks.where((c) => c.hasFinalImage), isEmpty);
      expect(chunks, hasLength(1));
      expect(chunks.single.error, contains('Cancelled'));
      expect(adapter.calls, 1);
    });

    for (final (label, corruptBytes) in [
      ('truncated PK header', Uint8List.fromList([0x50, 0x4B])),
      (
        'truncated ZIP local header',
        Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00, 0x00, 0x00]),
      ),
      (
        'empty ZIP archive',
        Uint8List.fromList(ZipEncoder().encode(Archive())!),
      ),
      (
        'ZIP with only non-image files',
        Uint8List.fromList(
          ZipEncoder().encode(
            Archive()..addFile(ArchiveFile.string('readme.txt', 'no image')),
          )!,
        ),
      ),
    ]) {
      test('$label fails non-retryably without auto-resend', () async {
        final adapter = _StaticReplyAdapter(
          corruptBytes,
          contentType: 'application/x-zip-compressed',
        );
        const params = ImageParams(
          prompt: 'corrupt zip',
          nSamples: 3,
          width: 128,
          height: 128,
        );

        final chunks = await adapter.api().generateImageStream(params).toList();
        expect(chunks.where((c) => c.hasFinalImage), isEmpty);
        expect(chunks.where((c) => c.hasError), hasLength(1));
        final failure = chunks.last.failure!;
        expect(failure.network, isFalse);
        expect(failure.canRetry, isFalse);
        expect(failure.isTransient, isFalse);
        expect(_looksLikeStreamingNotAllowed(failure.message), isFalse);
        expect(adapter.calls, 1);
      });
    }

    for (final storeUncompressed in [true, false]) {
      test(
        'partial corruption (CRC/payload, store=$storeUncompressed) keeps valid slots and fails non-retryably',
        () async {
          final images = [
            for (var i = 0; i < 3; i++)
              _solidPng(
                width: 64 + i * 16,
                height: 64,
                r: 20 + i * 90,
                g: 80,
                b: 140,
              ),
          ];
          final zipBytes = _encodePngZip(
            images,
            storeUncompressed: storeUncompressed,
          );
          _flipByteInLocalEntryPayload(zipBytes, entryIndex: 1);

          final adapter = _StaticReplyAdapter(
            zipBytes,
            contentType: 'application/x-zip-compressed',
          );
          const params = ImageParams(
            prompt: 'partial corrupt',
            nSamples: 3,
            width: 128,
            height: 128,
          );

          final chunks = await adapter
              .api()
              .generateImageStream(params)
              .toList();
          final finals = chunks.where((c) => c.hasFinalImage).toList();
          final errors = chunks.where((c) => c.hasError).toList();

          expect(finals.map((c) => c.sampleIndex).toList(), [0, 2]);
          expect(finals[0].finalImage, orderedEquals(images[0]));
          expect(finals[1].finalImage, orderedEquals(images[2]));
          expect(errors, hasLength(1));
          final failure = errors.single.failure!;
          expect(failure.network, isFalse);
          expect(failure.canRetry, isFalse);
          expect(failure.isTransient, isFalse);
          expect(failure.message, contains('2/3'));
          expect(_looksLikeStreamingNotAllowed(failure.message), isFalse);
          expect(adapter.calls, 1);
        },
      );
    }

    test(
      'empty PNG entry in middle skips slot 1, delivers slots 0 and 2, fails non-retryably',
      () async {
        final image0 = _solidPng(width: 64, height: 64, r: 200, g: 40, b: 40);
        final image2 = _solidPng(width: 64, height: 64, r: 40, g: 40, b: 200);
        final archive = Archive()
          ..addFile(ArchiveFile('image_0.png', image0.length, image0))
          ..addFile(ArchiveFile('image_1.png', 0, Uint8List(0)))
          ..addFile(ArchiveFile('image_2.png', image2.length, image2));
        final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive)!);
        final adapter = _StaticReplyAdapter(
          zipBytes,
          contentType: 'application/x-zip-compressed',
        );
        const params = ImageParams(
          prompt: 'empty entry',
          nSamples: 3,
          width: 128,
          height: 128,
        );

        final chunks = await adapter.api().generateImageStream(params).toList();
        final finals = chunks.where((c) => c.hasFinalImage).toList();
        final errors = chunks.where((c) => c.hasError).toList();

        expect(finals.map((c) => c.sampleIndex).toList(), [0, 2]);
        expect(finals[0].finalImage, orderedEquals(image0));
        expect(finals[1].finalImage, orderedEquals(image2));
        expect(errors, hasLength(1));
        expect(errors.single.failure!.canRetry, isFalse);
        expect(errors.single.failure!.network, isFalse);
        expect(adapter.calls, 1);
      },
    );

    test(
      'inpaint ZIP with corrupt non-PNG middle entry still composites slots 0 and 2',
      () async {
        final source = _solidPng(width: 128, height: 128, r: 15, g: 25, b: 35);
        final mask = _rectMaskPng(
          width: 128,
          height: 128,
          x: 48,
          y: 48,
          rectWidth: 32,
          rectHeight: 32,
        );
        final image0 = _solidPng(width: 128, height: 128, r: 220, g: 30, b: 30);
        final garbage = Uint8List.fromList([
          0xDE,
          0xAD,
          0xBE,
          0xEF,
          0x00,
          0x01,
        ]);
        final image2 = _solidPng(width: 128, height: 128, r: 30, g: 30, b: 220);
        final archive = Archive()
          ..addFile(ArchiveFile('image_0.png', image0.length, image0))
          ..addFile(ArchiveFile('image_1.png', garbage.length, garbage))
          ..addFile(ArchiveFile('image_2.png', image2.length, image2));
        final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive)!);
        final adapter = _StaticReplyAdapter(
          zipBytes,
          contentType: 'application/x-zip-compressed',
        );
        final params = ImageParams(
          action: ImageGenerationAction.infill,
          model: 'nai-diffusion-4-5-full-inpainting',
          width: 128,
          height: 128,
          nSamples: 3,
          sourceImage: source,
          maskImage: mask,
        );

        final chunks = await adapter
            .api()
            .generateImageStream(params)
            .toList()
            .timeout(const Duration(seconds: 10));
        final finals = chunks.where((c) => c.hasFinalImage).toList();
        final errors = chunks.where((c) => c.hasError).toList();

        expect(finals.map((c) => c.sampleIndex).toList(), [0, 2]);
        expect(errors, hasLength(1));
        expect(errors.single.failure!.canRetry, isFalse);
        expect(errors.single.failure!.network, isFalse);
        expect(adapter.calls, 1);
      },
    );

    test(
      'ZIP with fewer images than nSamples delivers available images and fails non-retryably',
      () async {
        final images = [
          _solidPng(width: 64, height: 64, r: 100, g: 20, b: 20),
          _solidPng(width: 64, height: 64, r: 20, g: 100, b: 20),
        ];
        final adapter = _StaticReplyAdapter(
          _encodePngZip(images),
          contentType: 'application/x-zip-compressed',
        );
        const params = ImageParams(
          prompt: 'short count',
          nSamples: 3,
          width: 128,
          height: 128,
        );

        final chunks = await adapter.api().generateImageStream(params).toList();
        final finals = chunks.where((c) => c.hasFinalImage).toList();
        final errors = chunks.where((c) => c.hasError).toList();

        expect(finals.map((c) => c.sampleIndex).toList(), [0, 1]);
        expect(finals[0].finalImage, orderedEquals(images[0]));
        expect(finals[1].finalImage, orderedEquals(images[1]));
        expect(errors, hasLength(1));
        final failure = errors.single.failure!;
        expect(failure.network, isFalse);
        expect(failure.canRetry, isFalse);
        expect(failure.message, contains('2/3'));
        expect(adapter.calls, 1);
      },
    );

    test(
      'ZIP with more valid images than nSamples delivers all images without dropping',
      () async {
        final images = [
          for (var i = 0; i < 3; i++)
            _solidPng(width: 64, height: 64, r: i * 80, g: 100, b: 200),
        ];
        final adapter = _StaticReplyAdapter(
          _encodePngZip(images),
          contentType: 'application/x-zip-compressed',
        );
        const params = ImageParams(
          prompt: 'extra count',
          nSamples: 2,
          width: 128,
          height: 128,
        );

        final chunks = await adapter.api().generateImageStream(params).toList();
        final finals = chunks.where((c) => c.hasFinalImage).toList();

        expect(chunks.any((c) => c.hasError), isFalse);
        expect(finals.map((c) => c.sampleIndex).toList(), [0, 1, 2]);
        for (var i = 0; i < 3; i++) {
          expect(finals[i].finalImage, orderedEquals(images[i]));
        }
        expect(adapter.calls, 1);
      },
    );
  });

  group('normal MessagePack stream control', () {
    for (final index in [-1, 7, 0]) {
      test(
        'invalid or duplicate frame $index does not replace a valid final',
        () async {
          final accepted = _solidPng(
            width: 64,
            height: 64,
            r: 0,
            g: 10,
            b: 220,
          );
          final rejected = _solidPng(
            width: 64,
            height: 64,
            r: 200,
            g: 10,
            b: 0,
          );
          final adapter = _StaticReplyAdapter(
            _encodeMsgpackFrames([
              {'event_type': 'final', 'samp_ix': 0, 'image': accepted},
              {'event_type': 'final', 'samp_ix': index, 'image': rejected},
            ]),
            contentType: 'application/x-msgpack',
          );
          final chunks = await adapter
              .api()
              .generateImageStream(
                ImageParams(
                  prompt: 'invalid slot',
                  width: 128,
                  height: 128,
                  nSamples: index == 7 ? 2 : 1,
                ),
              )
              .toList();
          final finalFrame = chunks.singleWhere((chunk) => chunk.hasFinalImage);
          expect(finalFrame.sampleIndex, 0);
          expect(finalFrame.finalImage, orderedEquals(accepted));
          expect(chunks.last.hasError, isTrue);
          expect(chunks.last.failure!.canRetry, isFalse);
          expect(adapter.calls, 1);
        },
      );
    }
    test(
      'delivers interleaved previews and out-of-order multi-sample finals across arbitrary chunk splits',
      () async {
        final images = [
          for (var i = 0; i < 3; i++)
            _solidPng(width: 64 + i * 8, height: 64, r: i * 70, g: 30, b: 190),
        ];
        final preview = _solidPng(width: 32, height: 32, r: 90, g: 90, b: 90);
        final payload = _encodeMsgpackFrames([
          {
            'event_type': 'intermediate',
            'samp_ix': 1,
            'step_ix': 0,
            'image': preview,
          },
          {
            'event_type': 'intermediate',
            'samp_ix': 0,
            'step_ix': 1,
            'image': preview,
          },
          {'event_type': 'final', 'samp_ix': 2, 'image': images[2]},
          {'event_type': 'final', 'samp_ix': 1, 'image': images[1]},
          {'event_type': 'final', 'samp_ix': 0, 'image': images[0]},
        ]);
        final adapter = _StaticReplyAdapter(
          payload,
          contentType: 'application/x-msgpack',
          chunkPlan: [1, 1, 1, 2, 7, 13, 64, 128, 65536],
        );
        const params = ImageParams(
          prompt: 'normal msgpack',
          nSamples: 3,
          steps: 4,
          width: 128,
          height: 128,
        );

        final chunks = await adapter.api().generateImageStream(params).toList();
        final previews = chunks.where((c) => c.hasPreview).toList();
        final finals = chunks.where((c) => c.hasFinalImage).toList();

        expect(chunks.any((c) => c.hasError), isFalse);
        expect(previews.map((c) => c.sampleIndex).toList(), [1, 0]);
        expect(finals.map((c) => c.sampleIndex).toList(), [2, 1, 0]);
        expect(finals[0].finalImage, orderedEquals(images[2]));
        expect(finals[1].finalImage, orderedEquals(images[1]));
        expect(finals[2].finalImage, orderedEquals(images[0]));
        expect(adapter.calls, 1);
      },
    );

    test(
      'MsgPack stream missing final event still reports missingImages',
      () async {
        final preview = _solidPng(width: 32, height: 32, r: 90, g: 90, b: 90);
        final payload = _encodeMsgpackFrames([
          {
            'event_type': 'intermediate',
            'samp_ix': 0,
            'step_ix': 0,
            'image': preview,
          },
        ]);
        final adapter = _StaticReplyAdapter(
          payload,
          contentType: 'application/x-msgpack',
        );
        const params = ImageParams(
          prompt: 'missing final',
          nSamples: 1,
          width: 128,
          height: 128,
        );

        final chunks = await adapter.api().generateImageStream(params).toList();
        expect(chunks.where((c) => c.hasPreview), hasLength(1));
        expect(chunks.where((c) => c.hasFinalImage), isEmpty);
        expect(chunks.last.error, contains('No final image'));
        expect(adapter.calls, 1);
      },
    );
  });
}

bool _looksLikeStreamingNotAllowed(String error) {
  final lower = error.toLowerCase();
  return lower.contains('streaming is not allowed') ||
      lower.contains('streaming not allowed') ||
      lower.contains('stream is not allowed') ||
      lower.contains('stream not allowed');
}

Uint8List _encodePngZip(
  List<Uint8List> images, {
  bool storeUncompressed = false,
}) {
  final archive = Archive();
  for (final (i, image) in images.indexed) {
    final file = storeUncompressed
        ? ArchiveFile.noCompress('image_$i.png', image.length, image)
        : ArchiveFile('image_$i.png', image.length, image);
    archive.addFile(file);
  }
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

void _flipByteInLocalEntryPayload(
  Uint8List zipBytes, {
  required int entryIndex,
}) {
  final view = ByteData.sublistView(zipBytes);
  var offset = 0;
  for (var current = 0; current <= entryIndex; current++) {
    final sig = view.getUint32(offset, Endian.little);
    expect(
      sig,
      0x04034b50,
      reason: 'Expected local file header signature for entry $current',
    );
    final compSize = view.getUint32(offset + 18, Endian.little);
    final fnLen = view.getUint16(offset + 26, Endian.little);
    final exLen = view.getUint16(offset + 28, Endian.little);
    final dataStart = offset + 30 + fnLen + exLen;
    expect(compSize, greaterThan(0), reason: 'Entry $current must have data');
    if (current == entryIndex) {
      zipBytes[dataStart + (compSize ~/ 2)] ^= 0xFF;
      return;
    }
    offset = dataStart + compSize;
  }
  fail('Entry index $entryIndex out of range');
}

Uint8List _encodeMsgpackFrames(List<Map<String, Object?>> messages) {
  final builder = BytesBuilder(copy: false);
  for (final message in messages) {
    final encoded = msgpack.serialize(message);
    builder
      ..add((ByteData(4)..setUint32(0, encoded.length)).buffer.asUint8List())
      ..add(encoded);
  }
  return builder.takeBytes();
}

Uint8List _solidPng({
  required int width,
  required int height,
  required int r,
  required int g,
  required int b,
}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(r, g, b));
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _rectMaskPng({
  required int width,
  required int height,
  required int x,
  required int y,
  required int rectWidth,
  required int rectHeight,
}) {
  final mask = img.Image(width: width, height: height);
  img.fill(mask, color: img.ColorRgba8(0, 0, 0, 255));
  for (var py = y; py < y + rectHeight; py++) {
    for (var px = x; px < x + rectWidth; px++) {
      mask.setPixelRgba(px, py, 255, 255, 255, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(mask));
}

class _StaticReplyAdapter implements HttpClientAdapter {
  _StaticReplyAdapter(
    this.bytes, {
    required this.contentType,
    this.chunkPlan = const [65536],
  });

  final Uint8List bytes;
  final String contentType;
  final List<int> chunkPlan;
  int calls = 0;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    await requestStream?.drain<void>();
    final chunks = <Uint8List>[];
    var offset = 0;
    var planIdx = 0;
    while (offset < bytes.length) {
      final size = chunkPlan[min(planIdx, chunkPlan.length - 1)];
      final end = min(offset + size, bytes.length);
      chunks.add(Uint8List.sublistView(bytes, offset, end));
      offset = end;
      planIdx++;
    }
    return ResponseBody(
      Stream.fromIterable(chunks),
      200,
      headers: {
        Headers.contentTypeHeader: [contentType],
      },
    );
  }

  NAIImageGenerationApiService api() {
    final dio = Dio()..httpClientAdapter = this;
    final endpoints = NaiApiEndpointService();
    return NAIImageGenerationApiService(
      dio,
      NAIImageEnhancementApiService(dio, endpoints),
      endpoints,
    );
  }
}

class _StreamControllerAdapter implements HttpClientAdapter {
  _StreamControllerAdapter(this.controller, this.requestStarted);

  final StreamController<Uint8List> controller;
  final Completer<void> requestStarted;
  int calls = 0;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    await requestStream?.drain<void>();
    if (!requestStarted.isCompleted) requestStarted.complete();
    return ResponseBody(
      controller.stream,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/x-zip-compressed'],
      },
    );
  }

  NAIImageGenerationApiService api() {
    final dio = Dio()..httpClientAdapter = this;
    final endpoints = NaiApiEndpointService();
    return NAIImageGenerationApiService(
      dio,
      NAIImageEnhancementApiService(dio, endpoints),
      endpoints,
    );
  }
}
