import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/pill_roll_engine.dart';
import '../../../core/enums/quality_tag_preset.dart';

part 'prompt_block.freezed.dart';
part 'prompt_block.g.dart';

/// One managed preview and its independent framing.
@freezed
class PromptBlockThumbnail with _$PromptBlockThumbnail {
  const factory PromptBlockThumbnail({
    required String path,
    @Default(0.0) double offsetX,
    @Default(0.0) double offsetY,
    @Default(1.0) double scale,
  }) = _PromptBlockThumbnail;

  factory PromptBlockThumbnail.fromJson(Map<String, dynamic> json) =>
      _$PromptBlockThumbnailFromJson(json);
}

/// 块库标签。颜色属于标签本身，名称用于筛选与复用。
@freezed
class PromptBlockTag with _$PromptBlockTag {
  const factory PromptBlockTag({
    required String name,
    @Default('#FF607D8B') String color,
  }) = _PromptBlockTag;

  factory PromptBlockTag.fromJson(Map<String, dynamic> json) =>
      _$PromptBlockTagFromJson(json);
}

/// 块可选的生图参数。null 表示不改变当前值；空对象等同于不带设置。
@freezed
class PromptBlockGenerationSettings with _$PromptBlockGenerationSettings {
  const PromptBlockGenerationSettings._();

  const factory PromptBlockGenerationSettings({
    String? model,
    int? width,
    int? height,
    int? steps,
    double? scale,
    String? sampler,
    String? noiseSchedule,
    double? cfgRescale,
    QualityTagPreset? qualityPreset,
    String? qualityCustomBlockId,
    int? ucPreset,
    String? ucCustomBlockId,
  }) = _PromptBlockGenerationSettings;

  factory PromptBlockGenerationSettings.fromJson(Map<String, dynamic> json) =>
      _$PromptBlockGenerationSettingsFromJson(json);

  bool get isEmpty =>
      model == null &&
      steps == null &&
      scale == null &&
      sampler == null &&
      noiseSchedule == null &&
      cfgRescale == null &&
      qualityPreset == null &&
      qualityCustomBlockId == null &&
      ucPreset == null &&
      ucCustomBlockId == null;
}

/// 可复用的全局 Prompt 块。
///
/// [content] 是完整纯文本，创建和更新时不得自动拆分、格式化或去重。
@freezed
class PromptBlock with _$PromptBlock {
  const PromptBlock._();

  @JsonSerializable(explicitToJson: true)
  const factory PromptBlock({
    /// 稳定唯一标识。
    required String id,

    /// 复制链的原始身份；旧数据以自身 id 作为同源身份。
    @JsonKey(includeIfNull: false) String? lineageId,

    /// 仅用于界面显示的标题。
    required String title,

    /// 供 Prompt 展开的完整纯文本正文。
    required String content,

    /// Optional reading text; the legacy Zh key is retained for old libraries.
    @JsonKey(includeIfNull: false) String? readingTranslationZh,

    /// Visual tag annotations; never part of [content] or generation text.
    @JsonKey(includeIfNull: false)
    List<Map<String, dynamic>>? readingTranslationMarks,

    /// Source changed after the last Chinese reading was reviewed.
    @Default(false) bool readingTranslationNeedsReview,

    @Default('zh') String readingTranslationLanguageCode,
    @Default(false) bool readingTranslationEdited,

    /// 与正面内容同属一个块；旧块缺键时为空。
    @Default('') String negativeContent,

    /// 负面原子列表；null 时按顶层逗号切分 [negativeContent]。
    @JsonKey(includeIfNull: false) List<String>? negativeAtoms,

    /// 可选生图参数，只在用户显式应用时写入当前生图状态。
    @JsonKey(includeIfNull: false)
    PromptBlockGenerationSettings? generationSettings,

    /// 二级管理标签；旧块缺键时为空。
    @Default(<PromptBlockTag>[]) List<PromptBlockTag> tags,

    /// 显式原子列表（FEAT-79）：非 null 时随机池/顺序幕/注入池抽取
    /// 直接按它切，原子内逗号自由；null = 旧块或纯文本新建，
    /// 回退顶层逗号切分（见 [atomsOrSplit]）。保存时与 [content]
    /// 保持 `atoms.join(', ')` 同步，插入/搜索/预览全部只读 content。
    @JsonKey(includeIfNull: false) List<String>? atoms,

    /// 所属文件夹；null 表示根目录。
    String? folderId,

    /// 稳定保存的显示颜色，例如 #FF607D8B。
    @Default('#FF607D8B') String color,

    /// Visual skin. Old blocks keep the classic appearance.
    @Default('classic') String appearance,

    /// 自定义图标名（预设表键，见 prompt_block_icons.dart）；null 用默认图标。
    @JsonKey(includeIfNull: false) String? iconName,

    /// 预览图路径（用户数据目录 prompt_block_thumbnails/ 内的压缩预览图）；null 无图。
    @JsonKey(includeIfNull: false) String? thumbnail,

    /// 预览图水平偏移（-1.0 ~ 1.0），与词库条目同坐标系。
    @Default(0.0) double thumbnailOffsetX,

    /// 预览图垂直偏移（-1.0 ~ 1.0）。
    @Default(0.0) double thumbnailOffsetY,

    /// 预览图缩放比例（1.0 ~ 3.0）。
    @Default(1.0) double thumbnailScale,

    /// Images after the cover; the legacy fields above remain the first image.
    @Default(<PromptBlockThumbnail>[])
    List<PromptBlockThumbnail> additionalThumbnails,

    /// 成功插入提示词的次数（点击/拖拽同一汇点计数）。
    @Default(0) int useCount,

    /// 是否加入收藏。
    @Default(false) bool isFavorite,

    /// 替换移动后供既有提示词实例继续解析的隐藏来源；不在块库列表显示。
    @Default(false) bool isArchived,

    /// 同一文件夹内的用户排序值。
    @Default(0) int sortOrder,

    /// 创建时间。
    required DateTime createdAt,

    /// 更新时间。
    required DateTime updatedAt,

    /// 导入来源文件的绝对路径；手动创建的块为 null。
    @JsonKey(includeIfNull: false) String? sourcePath,

    /// 导入来源文件内容在读取时刻的 SHA-256 十六进制摘要。
    @JsonKey(includeIfNull: false) String? sourceHash,

    /// 上次从来源文件读取内容的时间。
    @JsonKey(includeIfNull: false) DateTime? importedAt,
  }) = _PromptBlock;

  factory PromptBlock.fromJson(Map<String, dynamic> json) =>
      _$PromptBlockFromJson(json);

  /// 创建新块。
  ///
  /// 注意：标题会去除首尾空白，正文 [content] 原样保留。
  factory PromptBlock.create({
    required String title,
    required String content,
    String? folderId,
    String color = '#FF607D8B',
    String appearance = 'classic',
    String? readingTranslationZh,
    List<Map<String, dynamic>>? readingTranslationMarks,
    bool readingTranslationNeedsReview = false,
    String readingTranslationLanguageCode = 'zh',
    bool readingTranslationEdited = false,
    String? iconName,
    String? thumbnail,
    double thumbnailOffsetX = 0.0,
    double thumbnailOffsetY = 0.0,
    double thumbnailScale = 1.0,
    List<PromptBlockThumbnail> additionalThumbnails = const [],
    int useCount = 0,
    bool isFavorite = false,
    bool isArchived = false,
    int sortOrder = 0,
    String? id,
    String? lineageId,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? sourcePath,
    String? sourceHash,
    DateTime? importedAt,
    List<String>? atoms,
    String negativeContent = '',
    List<String>? negativeAtoms,
    PromptBlockGenerationSettings? generationSettings,
    List<PromptBlockTag> tags = const [],
  }) {
    final created = createdAt ?? DateTime.now();
    return PromptBlock(
      atoms: atoms,
      negativeContent: negativeContent,
      negativeAtoms: negativeAtoms,
      generationSettings: generationSettings,
      tags: tags,
      id: id ?? const Uuid().v4(),
      lineageId: lineageId,
      title: title.trim(),
      content: content,
      readingTranslationZh: readingTranslationZh,
      readingTranslationMarks: readingTranslationMarks,
      readingTranslationNeedsReview: readingTranslationNeedsReview,
      readingTranslationLanguageCode: readingTranslationLanguageCode,
      readingTranslationEdited: readingTranslationEdited,
      folderId: folderId,
      color: color,
      appearance: appearance,
      iconName: iconName,
      thumbnail: thumbnail,
      thumbnailOffsetX: thumbnailOffsetX,
      thumbnailOffsetY: thumbnailOffsetY,
      thumbnailScale: thumbnailScale,
      additionalThumbnails: additionalThumbnails,
      useCount: useCount,
      isFavorite: isFavorite,
      isArchived: isArchived,
      sortOrder: sortOrder,
      createdAt: created,
      updatedAt: updatedAt ?? created,
      sourcePath: sourcePath,
      sourceHash: sourceHash,
      importedAt: importedAt,
    );
  }

  /// 用于空标题块的界面兜底名称。
  String get displayTitle => title.isNotEmpty ? title : '未命名块';

  String get lineageKey => lineageId ?? id;

  /// 内容预览（截取前 100 个字符），供补全建议与选择器列表展示。
  String get contentPreview {
    final preview = content.isNotEmpty ? content : negativeContent;
    if (preview.length > 100) {
      return '${preview.substring(0, 100)}...';
    }
    return preview;
  }

  /// 是否已挂预览图。
  bool get hasThumbnail => thumbnail != null && thumbnail!.isNotEmpty;

  List<PromptBlockThumbnail> get thumbnails => [
    if (hasThumbnail)
      PromptBlockThumbnail(
        path: thumbnail!,
        offsetX: thumbnailOffsetX,
        offsetY: thumbnailOffsetY,
        scale: thumbnailScale,
      ),
    ...additionalThumbnails,
  ];

  PromptBlock withThumbnails(List<PromptBlockThumbnail> images) {
    final cover = images.firstOrNull;
    return copyWith(
      thumbnail: cover?.path,
      thumbnailOffsetX: cover?.offsetX ?? 0,
      thumbnailOffsetY: cover?.offsetY ?? 0,
      thumbnailScale: cover?.scale ?? 1,
      additionalThumbnails: images.skip(1).toList(),
    );
  }

  /// 抽取用原子列表（FEAT-79）：显式 [atoms] 非 null 时原样返回
  /// （含空列表=无原子，不再 fallback）；null 回退顶层逗号切分——
  /// 随机池/顺序幕/注入池统一从这取原子集合。
  List<String> get atomsOrSplit =>
      atoms ?? PillRollEngine.splitTopLevelAtoms(content);

  List<String> get negativeAtomsOrSplit =>
      negativeAtoms ?? PillRollEngine.splitTopLevelAtoms(negativeContent);

  /// 返回更新时间已刷新的副本，不改变其他字段。
  PromptBlock touched({DateTime? at}) =>
      copyWith(updatedAt: at ?? DateTime.now());
}

/// Prompt 块列表操作。
extension PromptBlockListExtension on List<PromptBlock> {
  /// 获取指定文件夹的直属块，并按用户顺序排列。
  List<PromptBlock> childrenOf(String? folderId) {
    final result = where((block) => block.folderId == folderId).toList();
    result.sort(_comparePromptBlocks);
    return result;
  }

  /// 按文件夹、排序值和稳定 ID 排列，避免依赖 Hive 枚举顺序。
  List<PromptBlock> sortedByFolderAndOrder() {
    final result = [...this];
    result.sort(_comparePromptBlocks);
    return result;
  }
}

int _comparePromptBlocks(PromptBlock a, PromptBlock b) {
  final folderComparison = _compareNullableStrings(a.folderId, b.folderId);
  if (folderComparison != 0) return folderComparison;

  final orderComparison = a.sortOrder.compareTo(b.sortOrder);
  if (orderComparison != 0) return orderComparison;
  return a.id.compareTo(b.id);
}

int _compareNullableStrings(String? a, String? b) {
  if (a == b) return 0;
  if (a == null) return -1;
  if (b == null) return 1;
  return a.compareTo(b);
}
