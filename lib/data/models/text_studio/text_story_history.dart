import 'text_studio_models.dart';

/// 退回、重发与分叉共用同一个历史截面。end 是保留的段落数。
class TextStoryHistory {
  TextStoryHistory._(this.blocks, this.compactions);

  factory TextStoryHistory.take(TextStory story, int end) {
    final blocks = List<TextStoryBlock>.unmodifiable(story.blocks.take(end));
    final ids = {for (final block in blocks) block.id};
    return TextStoryHistory._(
      blocks,
      List.unmodifiable(
        story.compactions.where((c) => ids.contains(c.upToBlockId)),
      ),
    );
  }

  final List<TextStoryBlock> blocks;
  final List<TextStoryCompactionCheckpoint> compactions;

  String? get piLeaf {
    // A pending player input may follow the last committed checkpoint.
    final checkpoint = compactions.lastOrNull;
    for (final block in blocks.reversed) {
      if (checkpoint?.upToBlockId == block.id &&
          checkpoint?.piEntryId != null) {
        return checkpoint!.piEntryId;
      }
      final entry = block.activePiEntryId ?? block.piUserEntryId;
      if (entry != null && entry.isNotEmpty) return entry;
    }
    return null;
  }
}
