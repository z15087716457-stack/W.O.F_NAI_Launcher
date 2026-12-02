import 'dart:typed_data';

import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;

import '../../../core/utils/app_logger.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/services/image_metadata_service.dart';
import '../../wiring/blocks_edit_wiring.dart';
import '../common/app_toast.dart';

/// 以拖入块库的图片预填新建块草稿。
class PromptBlockDropHandler {
  static Future<void> handle({
    required BuildContext context,
    required WidgetRef ref,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final l10n = context.l10n;
    try {
      final metadata = await ImageMetadataService().getMetadataFromBytes(bytes);
      if (!context.mounted) return;
      final prompt = metadata?.prompt;
      await BlocksEditWiring.createWithDialog(
        context,
        ref,
        initialTitle: path.basenameWithoutExtension(fileName),
        initialContent: prompt?.isNotEmpty == true ? prompt : null,
        initialImageBytes: bytes,
      );
    } catch (e, stack) {
      AppLogger.e('处理块库拖拽失败', e, stack, 'PromptBlockDropHandler');
      if (context.mounted) {
        AppToast.error(context, l10n.toast_processImageFailed(e.toString()));
      }
    }
  }
}
