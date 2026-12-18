import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../data/services/metadata/unified_metadata_parser.dart';
import '../utils/nai_resolution_adapter.dart';

const agentAttachmentMaxBytes = 64 * 1024 * 1024;
const agentAttachmentMaxPixels = 64000000;

class AgentImageInputException implements Exception {
  const AgentImageInputException(this.code);
  final String code;
  @override
  String toString() => 'AgentImageInputException($code)';
}

String? agentImageMime(Uint8List bytes) {
  if (bytes.length < 12) return null;
  if (bytes[0] == 137 && bytes[1] == 80 && bytes[2] == 78 && bytes[3] == 71) {
    return 'image/png';
  }
  if (bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255) {
    return 'image/jpeg';
  }
  final header = String.fromCharCodes(bytes.take(12));
  if (header.startsWith('GIF87a') || header.startsWith('GIF89a')) {
    return 'image/gif';
  }
  if (header.startsWith('RIFF') && header.endsWith('WEBP')) return 'image/webp';
  if (bytes[0] == 66 && bytes[1] == 77) return 'image/bmp';
  return null;
}

class AgentAttachmentImageInfo {
  const AgentAttachmentImageInfo({
    required this.mimeType,
    required this.width,
    required this.height,
    this.metadata,
  });
  final String mimeType;
  final int width, height;
  final Map<String, dynamic>? metadata;
}

Map<String, dynamic>? readNaiAttachmentMetadata(
  Uint8List bytes, {
  img.Image? decoded,
}) {
  if (!{
    'image/png',
    'image/jpeg',
    'image/webp',
  }.contains(agentImageMime(bytes))) {
    return null;
  }
  final texts = decoded?.textData ?? const <String, String>{};
  final textFingerprint = [
    'Software',
    'Source',
  ].any((key) => (texts[key] ?? '').toLowerCase().contains('novelai'));
  const marker = 'NovelAI';
  var encodedFingerprint = false;
  for (
    var i = bytes.indexOf(78);
    i >= 0 && i + marker.length <= bytes.length;
    i = bytes.indexOf(78, i + 1)
  ) {
    if (String.fromCharCodes(bytes.sublist(i, i + marker.length)) == marker) {
      encodedFingerprint = true;
      break;
    }
  }
  final image =
      decoded ??
      (textFingerprint || encodedFingerprint
          ? null
          : img.decodeImage(bytes, frame: 0));
  final stealthFingerprint = image != null && _hasStealthPayload(image);
  if (!textFingerprint && !encodedFingerprint && !stealthFingerprint) {
    return null;
  }
  final result = UnifiedMetadataParser.parseFromImageBytes(bytes);
  final metadata = result.metadata;
  if (metadata == null) return null;
  final confirmed =
      '${metadata.software ?? ''} ${metadata.source ?? ''}'
          .toLowerCase()
          .contains('novelai') ||
      (metadata.model ?? '').startsWith('nai-diffusion-') ||
      (stealthFingerprint &&
          (result.sourceFormat ?? '').contains('stealth_pngcomp'));
  if (!confirmed) return null;
  dynamic compact(dynamic value) {
    if (value is Map) {
      return {
        for (final entry in value.entries)
          if (entry.key != 'rawJson' &&
              entry.value != null &&
              entry.value != '' &&
              !(entry.value is Iterable && (entry.value as Iterable).isEmpty) &&
              !(entry.value is Map && (entry.value as Map).isEmpty))
            entry.key: compact(entry.value),
      };
    }
    if (value is List) return value.map(compact).toList();
    return value;
  }

  return Map<String, dynamic>.from(compact(metadata.toJson()) as Map);
}

/// Validates off the UI thread. Original bytes are never re-encoded here.
Future<AgentAttachmentImageInfo> inspectAgentAttachment(Uint8List bytes) async {
  if (bytes.length > agentAttachmentMaxBytes) {
    throw const AgentImageInputException('oversized');
  }
  return Isolate.run(() {
    final mime = agentImageMime(bytes);
    final size = NaiResolutionAdapter.readImageSize(bytes);
    if (mime == null || size == null) {
      throw const AgentImageInputException('invalid');
    }
    if (size.$1 * size.$2 > agentAttachmentMaxPixels) {
      throw const AgentImageInputException('oversized');
    }
    img.Image? decoded;
    try {
      decoded = img.decodeImage(bytes, frame: 0);
      if (decoded == null) {
        throw const AgentImageInputException('invalid');
      }
    } catch (_) {
      throw const AgentImageInputException('invalid');
    }
    final metadata = readNaiAttachmentMetadata(bytes, decoded: decoded);
    return AgentAttachmentImageInfo(
      mimeType: mime,
      width: size.$1,
      height: size.$2,
      metadata: metadata,
    );
  });
}

/// Produce a fresh display image. Neither the original container nor decoded
/// metadata is copied. The original attachment stays intact for explicit reads.
Future<Uint8List> agentAttachmentVisualBytes(Uint8List bytes, String mime) =>
    Isolate.run(() => _visualCopy(bytes, mime));

Uint8List _visualCopy(Uint8List bytes, String mime) {
  final size = NaiResolutionAdapter.readImageSize(bytes);
  if (bytes.length > agentAttachmentMaxBytes ||
      size == null ||
      size.$1 * size.$2 > agentAttachmentMaxPixels ||
      agentImageMime(bytes) != mime) {
    throw const AgentImageInputException('invalid');
  }
  try {
    final frame = img.decodeImage(bytes, frame: 0);
    if (frame == null ||
        frame.width * frame.height > agentAttachmentMaxPixels) {
      throw const AgentImageInputException('invalid');
    }
    // NovelAI can store a compressed payload directly in alpha, column first.
    // Erase the complete channel payload before orientation changes. Do not
    // inflate it or inspect its content during a visual-only read.
    final decoded = frame.convert(
      format: img.Format.uint8,
      numChannels: frame.hasAlpha ? 4 : 3,
    );
    if (_hasStealthPayload(decoded)) {
      for (final pixel in decoded) {
        final alpha = pixel.a.toInt();
        pixel.a = alpha >= 254 ? 255 : alpha & 0xfe;
      }
    }
    final oriented = img.bakeOrientation(decoded);
    final channels = oriented.hasAlpha ? 4 : 3;
    final pixels = img.Image.fromBytes(
      width: oriented.width,
      height: oriented.height,
      bytes: oriented.getBytes().buffer,
      numChannels: channels,
    );
    return img.encodePng(pixels);
  } catch (_) {
    throw const AgentImageInputException('invalid');
  }
}

bool _hasStealthPayload(img.Image image) {
  const magic = 'stealth_pngcomp';
  if (!image.hasAlpha || image.width * image.height < magic.length * 8) {
    return false;
  }
  int index = 0;
  for (final expected in magic.codeUnits) {
    var value = 0;
    for (var i = 0; i < 8; i++, index++) {
      value =
          (value << 1) |
          (image
                  .getPixel(index ~/ image.height, index % image.height)
                  .a
                  .toInt() &
              1);
    }
    if (value != expected) return false;
  }
  return true;
}
