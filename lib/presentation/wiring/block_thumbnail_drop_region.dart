import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../../core/utils/app_logger.dart';
import '../../core/utils/localization_extension.dart';
import '../providers/image_generation_provider.dart';
import '../ui/blocks/blocks_contract.dart';
import '../utils/dropped_file_reader.dart';
import '../utils/internal_drag_protocol.dart' as internal_drag;
import '../widgets/common/app_toast.dart';

class BlockThumbnailDropRegion extends ConsumerWidget {
  const BlockThumbnailDropRegion({
    super.key,
    required this.child,
    required this.onHover,
    required this.onDrop,
  });

  final Widget child;
  final ValueChanged<bool> onHover;
  final ValueChanged<List<BlockThumb>> onDrop;

  static const _formats = <DataFormat>[
    Formats.fileUri,
    Formats.png,
    Formats.jpeg,
    Formats.webp,
    Formats.gif,
    Formats.bmp,
    Formats.uri,
    Formats.htmlText,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) => DropRegion(
    formats: _formats,
    hitTestBehavior: HitTestBehavior.opaque,
    onDropOver: (event) {
      final accepts =
          event.session.allowedOperations.contains(DropOperation.copy) &&
          event.session.items.any(
            (item) =>
                _formats.any(item.canProvide) ||
                internal_drag.isHistoryInternalDragLocalData(item.localData),
          );
      onHover(accepts);
      return accepts ? DropOperation.copy : DropOperation.none;
    },
    onDropLeave: (_) => onHover(false),
    onDropEnded: (_) => onHover(false),
    onPerformDrop: (event) async {
      onHover(false);
      // Start the native reads before the OS drop callback returns.
      final pending = [
        for (final item in event.session.items)
          Future<DroppedFileData?>.sync(() {
            if (internal_drag.isHistoryInternalDragLocalData(item.localData)) {
              final image = internal_drag.resolveInternalHistoryDropPayload(
                item.localData,
                ref.read(imageGenerationNotifierProvider),
              );
              if (image != null) return image;
            }
            final reader = item.dataReader;
            return reader == null
                ? null
                : DroppedFileReader.capture(
                    reader,
                    logTag: 'BlockThumbnailDrop',
                  );
          }).onError((Object error, StackTrace _) {
            AppLogger.w(
              'Failed to read dropped image: $error',
              'BlockThumbnailDrop',
            );
            return null;
          }),
      ];
      unawaited(_appendImages(context, pending));
    },
    child: child,
  );

  Future<void> _appendImages(
    BuildContext context,
    List<Future<DroppedFileData?>> pending,
  ) async {
    final files = await Future.wait(pending);
    if (!context.mounted) return;
    final images = [
      for (final file in files)
        if (file != null) BlockThumb.fromBytes(file.bytes),
    ];
    if (images.isEmpty) {
      AppToast.error(context, context.l10n.toast_unreadableDroppedImageSource);
    } else {
      onDrop(images);
    }
  }
}
