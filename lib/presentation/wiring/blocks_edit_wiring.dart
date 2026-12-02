import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/prompt_block/prompt_block.dart';
import '../providers/prompt_block_library_provider.dart';
import '../ui/blocks/blocks_contract.dart';
import 'blocks_actions.dart';

abstract final class BlocksEditWiring {
  static Future<PromptBlock?> createWithDialog(
    BuildContext context,
    WidgetRef ref, {
    String? initialTitle,
    String? initialContent,
    Uint8List? initialImageBytes,
    String? initialFolderId,
    bool isFavorite = false,
  }) async {
    await ref.read(promptBlockLibraryNotifierProvider.future);
    if (!context.mounted) return null;
    return BlocksActions(ref, context, () => context.mounted).edit(
      isFavorite: isFavorite,
      initialDraft: BlockDraft(
        title: initialTitle ?? '',
        atoms: initialContent == null ? const [] : null,
        text: initialContent,
        folderId: initialFolderId,
        thumb: initialImageBytes == null
            ? null
            : BlockThumb.fromBytes(initialImageBytes),
      ),
    );
  }
}
