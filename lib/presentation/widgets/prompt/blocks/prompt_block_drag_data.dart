import '../../../../data/models/prompt_block/pill_document.dart';

/// 拖入生成页时使用的最小块引用。
///
/// 正文和标题必须从当前块库读取，避免拖拽快照与库状态分叉。
class PromptBlockDragData {
  const PromptBlockDragData({
    required this.blockId,
    this.translation,
    this.temp,
    this.instanceMarker,
    this.paletteIndex,
    this.blockIds,
    this.sourceCollectionId,
    this.sourceFavorites = false,
    this.insertAsText = false,
  });

  final String blockId;

  /// Dragging an inline translation into the palette creates a new library
  /// block on drop. The source inline pill is never moved.
  final TranslationPill? translation;
  final PillTempContent? temp;

  /// 管理页批量拖动使用；生成提示词的落点仍只取 blockId。
  final List<String>? blockIds;
  final String? sourceCollectionId;
  final bool sourceFavorites;

  /// 为 true 时拖放进提示词框直接展开插入纯文本，而不插入块胶囊实例。
  final bool insertAsText;

  List<String> get transferIds => blockIds ?? [blockId];

  /// 药丸编辑器专用：文内拖动时已存在实例的定位信息。
  /// null 表示从块库拖入的新块。
  final PillInstanceDragRef? instanceMarker;

  /// 颜料版内部拖序用：该块在板上的当前下标；null = 非颜料版来源。
  /// 药丸编辑器不读此字段。
  final int? paletteIndex;
}

/// 文内拖动药丸的定位信息：标记字符 + 第几次出现
/// （粘贴会产生同一字符的多处出现，仅靠字符无法区分拖的是哪一份）。
class PillInstanceDragRef {
  const PillInstanceDragRef({
    required this.marker,
    required this.occurrence,
    this.scope,
  });

  final String marker;
  final int occurrence;
  final String? scope;
}
