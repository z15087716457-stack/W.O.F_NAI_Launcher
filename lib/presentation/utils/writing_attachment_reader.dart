import 'dart:convert';

import 'package:path/path.dart' as p;

import '../../core/nai_agent/attachment_image.dart';
import '../../core/network/prompt_image_upload.dart';
import '../../data/models/writing_studio/writing_studio_models.dart';
import 'dropped_file_reader.dart';

const _documents = ['txt', 'md', 'markdown', 'csv', 'json'];
const writingFileTypes = [
  ..._documents,
  'png',
  'jpg',
  'jpeg',
  'webp',
  'gif',
  'bmp',
];

Future<WritingAttachment> readWritingAttachment(DroppedFileData source) async {
  final name = p.basename(source.fileName);
  final bytes = source.bytes;
  final ext = p.extension(name).toLowerCase();
  if (ext.isNotEmpty && _documents.contains(ext.substring(1))) {
    final text = utf8.decode(bytes);
    if (text.contains('\x00')) throw const FormatException();
    return WritingAttachment.document(name, text);
  }
  final info = await inspectAgentAttachment(bytes);
  final image = await optimizePromptAssistantImagePartForUpload(
    PromptAssistantImagePart(
      bytes: await agentAttachmentVisualBytes(bytes, info.mimeType),
      mimeType: info.mimeType == 'image/bmp' ? 'image/png' : info.mimeType,
    ),
  );
  if (image.bytes.length > promptAssistantImageUploadMaxBytes) {
    throw const AgentImageInputException('oversized');
  }
  return WritingAttachment.image(name, image.bytes, image.mimeType);
}
