import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:super_clipboard/super_clipboard.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../../core/nai_agent/attachment_image.dart';
import '../../core/utils/localization_extension.dart';
import '../../data/models/writing_studio/writing_studio_models.dart';
import '../utils/dropped_file_reader.dart';
import '../utils/nai_agent_image_reader.dart';
import '../utils/writing_attachment_reader.dart';

String _attachmentErrorReason(BuildContext context, Object error) {
  final l = context.l10n;
  return switch (error) {
    FormatException() => l.wsFileTypes,
    AgentImageInputException(code: 'oversized') => l.naiAgent_imageLimit,
    AgentImageInputException(code: 'link_only') => l.naiAgent_linkOnlyImage,
    AgentImageInputException() => l.ag_attachmentBroken,
    _ => l.ag_attachmentBroken,
  };
}

WritingAttachment _normalizeClipboardName(WritingAttachment attachment) {
  if (attachment.bytes == null) return attachment;
  final lower = attachment.name.toLowerCase();
  if (lower != 'image' && lower != 'clipboard.bmp') return attachment;
  final ext = switch (attachment.mimeType) {
    'image/jpeg' => '.jpg',
    'image/webp' => '.webp',
    'image/gif' => '.gif',
    _ => '.png',
  };
  return WritingAttachment.image(
    'clipboard$ext',
    attachment.bytes!,
    attachment.mimeType ?? 'image/png',
  );
}

Future<List<WritingAttachment>> pickStudioAttachments(
  BuildContext context,
  ValueChanged<String> report,
) async {
  final l = context.l10n;
  final selection = await FilePicker.platform
      .pickFiles(
        dialogTitle: l.wsAddFile,
        type: FileType.custom,
        allowedExtensions: writingFileTypes,
        allowMultiple: true,
      )
      .onError<PlatformException>((_, _) {
        report(l.ag_attachmentBroken);
        return null;
      });
  if (selection == null) return const [];
  final files = <WritingAttachment>[];
  for (final file in selection.files) {
    final path = file.path;
    if (path == null) {
      report('${file.name} · ${l.ag_attachmentBroken}');
      continue;
    }
    try {
      files.add(await readWritingAttachment(await readAgentImageFile(path)));
    } on Exception catch (error) {
      if (!context.mounted) break;
      report('${file.name} · ${_attachmentErrorReason(context, error)}');
    }
  }
  return files;
}

/// 读取剪贴板中的图片、本地文件或纯文本：
/// - 优先识别文件 URI（资源管理器复制的文档或图片）和位图/PNG/JPG 截图；
/// - 若剪贴板仅包含纯文本，则回落返回 `text`，由输入框直接插入光标处。
Future<({List<WritingAttachment> attachments, String? text})>
pasteStudioAttachments(
  BuildContext context,
  ValueChanged<String> report, {
  Future<List<DataReader>> Function()? readClipboardItems,
  Future<String?> Function()? readPlainText,
}) async {
  Future<String?> fallbackText() async {
    if (readPlainText != null) return readPlainText();
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    return clip?.text;
  }

  List<DataReader> items;
  try {
    if (readClipboardItems != null) {
      items = await readClipboardItems();
    } else {
      final clipboard = SystemClipboard.instance;
      items = clipboard == null ? const [] : (await clipboard.read()).items;
    }
  } on Object {
    return (attachments: const <WritingAttachment>[], text: await fallbackText());
  }

  final attachments = <WritingAttachment>[];
  var handledAsAttachment = false;

  for (final item in items) {
    final hasFileOrImage =
        item.canProvide(Formats.fileUri) ||
        agentImageReadFormats.any(item.canProvide);
    if (!hasFileOrImage && item.rawReader == null) continue;
    try {
      final raw = await readAgentImage(item, clipboard: true);
      if (raw == null) continue;
      handledAsAttachment = true;
      final parsed = await readWritingAttachment(raw);
      attachments.add(_normalizeClipboardName(parsed));
    } on Exception catch (error) {
      if (hasFileOrImage) {
        handledAsAttachment = true;
        if (context.mounted) {
          report(_attachmentErrorReason(context, error));
        }
      }
    }
  }

  if (attachments.isNotEmpty || handledAsAttachment) {
    return (attachments: attachments, text: null);
  }
  return (attachments: const <WritingAttachment>[], text: await fallbackText());
}

/// 写作输入框拖拽落点：接受桌面/资源管理器拖入的文档或图片文件。
class StudioAttachmentDropRegion extends StatefulWidget {
  const StudioAttachmentDropRegion({
    super.key,
    required this.onDrop,
    required this.onHighlight,
    required this.report,
    required this.child,
  });

  final ValueChanged<List<WritingAttachment>> onDrop;
  final ValueChanged<bool> onHighlight;
  final ValueChanged<String> report;
  final Widget child;

  @override
  State<StudioAttachmentDropRegion> createState() =>
      _StudioAttachmentDropRegionState();
}

class _StudioAttachmentDropRegionState
    extends State<StudioAttachmentDropRegion> {
  Future<void> _handleDrop(PerformDropEvent event) async {
    widget.onHighlight(false);
    // super_drag_and_drop 要求在 onPerformDrop 同步阶段启动读取。
    final pending = <Future<DroppedFileData?>>[];
    for (final item in event.session.items) {
      final reader = item.dataReader;
      if (reader == null) continue;
      final future = readAgentImage(reader, dropping: true);
      future.ignore();
      pending.add(future);
    }
    if (pending.isEmpty) return;

    final files = <WritingAttachment>[];
    for (final future in pending) {
      String? fileName;
      try {
        final raw = await future;
        if (raw == null) continue;
        fileName = p.basename(raw.fileName);
        files.add(await readWritingAttachment(raw));
      } on Exception catch (error) {
        if (!mounted) return;
        final reason = _attachmentErrorReason(context, error);
        widget.report(fileName == null ? reason : '$fileName · $reason');
      }
    }
    if (mounted && files.isNotEmpty) {
      widget.onDrop(files);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DropRegion(
      formats: [Formats.fileUri, ...agentImageReadFormats],
      hitTestBehavior: HitTestBehavior.translucent,
      onDropOver: (event) {
        if (!event.session.allowedOperations.contains(DropOperation.copy)) {
          return DropOperation.none;
        }
        widget.onHighlight(true);
        return DropOperation.copy;
      },
      onDropLeave: (_) => widget.onHighlight(false),
      onDropEnded: (_) => widget.onHighlight(false),
      onPerformDrop: _handleDrop,
      child: widget.child,
    );
  }
}
