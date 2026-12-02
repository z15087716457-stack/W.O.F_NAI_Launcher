import 'package:flutter/foundation.dart';

/// 法典图鉴四卷分类（对应 `codexes.json` 的 `type` 字段）。
enum CodexVolumeType {
  codex('codex'),
  string('string'),
  composition('composition'),
  pack('pack');

  const CodexVolumeType(this.key);
  final String key;

  static CodexVolumeType fromKey(String? value) {
    return CodexVolumeType.values.firstWhere(
      (v) => v.key == value,
      orElse: () => CodexVolumeType.codex,
    );
  }
}

/// V5 单画师词典目录分法：按画风 / 按 post 热度 / 按贡献来源。
enum CodexArtistDivision { style, post, source }

/// 法典浏览模式。
enum CodexBrowseMode { browse, siteSearch, favorites, recent }

/// 列表展现形式：瀑布流 / Prompt 速览。
enum CodexViewStyle { wall, list }

/// 提示词语法输出格式。
enum CodexPromptFormat { nai, sd, plain }

/// 中转站通道。
enum CodexRelayChannel { positive, negative }

/// 词条内单个 token 的权重着色分类。
enum CodexTokenTone { plain, artist, up, down, negative }

@immutable
class CodexUpdateFilter {
  const CodexUpdateFilter({
    required this.id,
    required this.label,
    this.latest = false,
  });

  final String id;
  final String label;
  final bool latest;
}

@immutable
class CodexTreeNode {
  const CodexTreeNode({
    required this.name,
    required this.count,
    this.children = const [],
  });

  final String name;
  final int count;
  final List<CodexTreeNode> children;
}

@immutable
class CodexBookMeta {
  const CodexBookMeta({
    required this.id,
    required this.type,
    required this.title,
    this.version = '',
    this.author = '',
    this.entryCount = 0,
    this.imagedCount = 0,
    this.hasOriginal = false,
    this.originalSections = const [],
    this.nsfw = false,
    this.exampleModel = '',
    this.source = '',
    this.dataUrl = '',
    this.fallbackDataUrl = '',
    this.assetBaseUrl = '',
    this.assetPathMode = 'codex',
    this.cover = '',
    this.coverRev = '',
    this.updateFilters = const [],
    this.tree = const [],
    this.aliases = const [],
  });

  final String id;
  final CodexVolumeType type;
  final String title;
  final String version;
  final String author;
  final int entryCount;
  final int imagedCount;
  final bool hasOriginal;
  final List<String> originalSections;
  final bool nsfw;
  final String exampleModel;
  final String source;
  final String dataUrl;
  final String fallbackDataUrl;
  final String assetBaseUrl;
  final String assetPathMode;
  final String cover;
  final String coverRev;
  final List<CodexUpdateFilter> updateFilters;
  final List<CodexTreeNode> tree;
  final List<String> aliases;

  bool get isExternal =>
      dataUrl.startsWith('http://') || dataUrl.startsWith('https://');

  bool get hasAnyOriginal => hasOriginal || originalSections.isNotEmpty;
}

@immutable
class CodexCharacterPrompt {
  const CodexCharacterPrompt({
    required this.label,
    required this.prompt,
    this.negative = '',
  });

  final String label;
  final String prompt;
  final String negative;

  Map<String, dynamic> toJson() => {
    'label': label,
    'prompt': prompt,
    'negative': negative,
  };

  factory CodexCharacterPrompt.fromJson(Map<String, dynamic> json) =>
      CodexCharacterPrompt(
        label: json['label']?.toString() ?? '',
        prompt: json['prompt']?.toString() ?? '',
        negative: json['negative']?.toString() ?? '',
      );
}

@immutable
class CodexImageItem {
  const CodexImageItem({
    required this.path,
    this.original = '',
    this.hasOriginal = false,
    this.width = 0,
    this.height = 0,
    this.rawTag = '',
    this.negative,
    this.characterPrompts,
  });

  final String path;
  final String original;
  final bool hasOriginal;
  final int width;
  final int height;
  final String rawTag;
  final String? negative;
  final List<CodexCharacterPrompt>? characterPrompts;

  Map<String, dynamic> toJson() => {
    'path': path,
    'original': original,
    'hasOriginal': hasOriginal,
    'width': width,
    'height': height,
    if (rawTag.isNotEmpty) 'rawTag': rawTag,
    if (negative != null) 'negative': negative,
    if (characterPrompts != null)
      'characterPrompts': [for (final c in characterPrompts!) c.toJson()],
  };

  factory CodexImageItem.fromJson(Map<String, dynamic> json) => CodexImageItem(
    path: json['path']?.toString() ?? '',
    original: json['original']?.toString() ?? '',
    hasOriginal: json['hasOriginal'] == true || json['_hasOriginal'] == true,
    width: (json['width'] as num?)?.toInt() ?? 0,
    height: (json['height'] as num?)?.toInt() ?? 0,
    rawTag: json['rawTag']?.toString() ?? '',
    negative: json['negative']?.toString(),
    characterPrompts: json['characterPrompts'] is List
        ? [
            for (final raw in json['characterPrompts'] as List)
              if (raw is Map)
                CodexCharacterPrompt.fromJson(Map<String, dynamic>.from(raw)),
          ]
        : null,
  );
}

@immutable
class CodexEntry {
  const CodexEntry({
    required this.id,
    required this.codexId,
    required this.title,
    required this.tags,
    this.negative = '',
    this.note = '',
    this.path = const [],
    this.rating = '',
    this.isNew = false,
    this.updateBatches = const [],
    this.image = '',
    this.original = '',
    this.imageWidth = 0,
    this.imageHeight = 0,
    this.assetRev = '',
    this.assetCodexId = '',
    this.credit = '',
    this.images = const [],
    this.characterPrompts = const [],
  });

  final String id;
  final String codexId;
  final String title;
  final String tags;
  final String negative;
  final String note;
  final List<String> path;
  final String rating;
  final bool isNew;
  final List<String> updateBatches;
  final String image;
  final String original;
  final int imageWidth;
  final int imageHeight;
  final String assetRev;
  final String assetCodexId;
  final String credit;
  final List<CodexImageItem> images;
  final List<CodexCharacterPrompt> characterPrompts;

  String get stableKey => '$codexId::$id';
  String get effectiveAssetCodexId =>
      assetCodexId.isNotEmpty ? assetCodexId : codexId;
  bool get hasImage => image.isNotEmpty || images.isNotEmpty;

  List<CodexImageItem> get normalizedImages {
    if (images.isNotEmpty) return images;
    if (image.isNotEmpty) {
      return [
        CodexImageItem(
          path: image,
          original: original,
          hasOriginal: original.isNotEmpty,
          width: imageWidth,
          height: imageHeight,
        ),
      ];
    }
    return const [];
  }

  bool get isNsfw {
    final r = rating.toLowerCase();
    if (r == 'nsfw' || r == 'r18' || r == 'r18g' || r == 'restricted') {
      return true;
    }
    return path.any((seg) => seg.toLowerCase() == 'nsfw');
  }

  bool get isR18g {
    if (rating.toLowerCase() == 'r18g') return true;
    return path.any((seg) {
      final low = seg.toLowerCase();
      return low.contains('r18g') || low.contains('重口');
    });
  }

  bool allowsOriginal(CodexBookMeta? book) {
    if (book == null) return original.isNotEmpty;
    if (book.hasOriginal) {
      // 显式标注“无原图”的子目录即使在整本 hasOriginal=true 时也不含真原图
      if (path.any((seg) => seg.contains('无原图'))) return false;
      return normalizedImages.any((im) => im.hasOriginal && im.original.isNotEmpty);
    }
    final top = path.isNotEmpty ? path.first.trim() : '';
    if (top.isNotEmpty && book.originalSections.contains(top)) {
      return normalizedImages.any((im) => im.hasOriginal && im.original.isNotEmpty);
    }
    return false;
  }

  Map<String, dynamic> toSnapshotJson() => {
    'id': id,
    'codexId': codexId,
    'title': title,
    'tags': tags,
    'negative': negative,
    'note': note,
    'path': path,
    'rating': rating,
    'isNew': isNew,
    'updateBatches': updateBatches,
    'image': image,
    'original': original,
    'imageWidth': imageWidth,
    'imageHeight': imageHeight,
    'assetRev': assetRev,
    'assetCodexId': assetCodexId,
    'credit': credit,
    'images': [for (final im in images) im.toJson()],
    'characterPrompts': [for (final c in characterPrompts) c.toJson()],
  };

  factory CodexEntry.fromSnapshotJson(Map<String, dynamic> json) => CodexEntry(
    id: json['id']?.toString() ?? '',
    codexId: json['codexId']?.toString() ?? '',
    title: json['title']?.toString() ?? '',
    tags: json['tags']?.toString() ?? '',
    negative: json['negative']?.toString() ?? '',
    note: json['note']?.toString() ?? '',
    path: [
      for (final seg in (json['path'] as List? ?? const [])) seg.toString(),
    ],
    rating: json['rating']?.toString() ?? '',
    isNew: json['isNew'] == true,
    updateBatches: [
      for (final b in (json['updateBatches'] as List? ?? const []))
        b.toString(),
    ],
    image: json['image']?.toString() ?? '',
    original: json['original']?.toString() ?? '',
    imageWidth: (json['imageWidth'] as num?)?.toInt() ?? 0,
    imageHeight: (json['imageHeight'] as num?)?.toInt() ?? 0,
    assetRev: json['assetRev']?.toString() ?? '',
    assetCodexId: json['assetCodexId']?.toString() ?? '',
    credit: json['credit']?.toString() ?? '',
    images: [
      for (final raw in (json['images'] as List? ?? const []))
        if (raw is Map) CodexImageItem.fromJson(Map<String, dynamic>.from(raw)),
    ],
    characterPrompts: [
      for (final raw in (json['characterPrompts'] as List? ?? const []))
        if (raw is Map)
          CodexCharacterPrompt.fromJson(Map<String, dynamic>.from(raw)),
    ],
  );
}

@immutable
class CodexMediaConfig {
  const CodexMediaConfig({
    this.baseUrl = 'https://assets.quicktagcloud.com',
    this.imagePrefix = 'images',
    this.originalPrefix = 'originals',
  });

  final String baseUrl;
  final String imagePrefix;
  final String originalPrefix;
}

@immutable
class CodexAboutLink {
  const CodexAboutLink({
    required this.label,
    required this.url,
    this.desc = '',
  });
  final String label;
  final String url;
  final String desc;
}

@immutable
class CodexAboutInfo {
  const CodexAboutInfo({
    this.intro = '',
    this.links = const [],
    this.credits = const [],
    this.tips = const [],
  });

  final String intro;
  final List<CodexAboutLink> links;
  final List<String> credits;
  final List<String> tips;
}

@immutable
class CodexV2FileMeta {
  const CodexV2FileMeta({required this.sha256, required this.size});
  final String sha256;
  final int size;
}

@immutable
class CodexReleaseInfo {
  const CodexReleaseInfo({
    required this.release,
    required this.publishedAt,
    required this.dataBaseUrl,
    required this.viaProxy,
    required this.fromDiskCache,
    this.v2 = false,
    this.v2Files = const {},
  });

  final String release;
  final String publishedAt;
  final String dataBaseUrl;
  final bool viaProxy;
  final bool fromDiskCache;
  final bool v2;
  final Map<String, CodexV2FileMeta> v2Files;

  String get shortRelease =>
      release.length > 10 ? release.substring(0, 10) : release;
}

@immutable
class CodexBootstrapData {
  const CodexBootstrapData({
    required this.release,
    required this.codexes,
    required this.media,
    required this.about,
  });

  final CodexReleaseInfo release;
  final List<CodexBookMeta> codexes;
  final CodexMediaConfig media;
  final CodexAboutInfo about;
}

@immutable
class CodexBookData {
  const CodexBookData({
    required this.codexId,
    required this.entries,
    required this.tree,
    this.isOpeningPreview = false,
  });

  final String codexId;
  final List<CodexEntry> entries;
  final List<CodexTreeNode> tree;
  final bool isOpeningPreview;

  Map<String, CodexEntry> buildEntryMap() => {
    for (final entry in entries) entry.id: entry,
  };
}

// ============ V5 单画师画风重排 / 相似画师 / 画风串反查 ============

@immutable
class CodexArtistStyleParent {
  const CodexArtistStyleParent({
    required this.index,
    required this.name,
    required this.desc,
    required this.size,
    required this.groups,
  });

  final int index;
  final String name;
  final String desc;
  final int size;
  final List<int> groups;
}

@immutable
class CodexArtistStyleGroup {
  const CodexArtistStyleGroup({
    required this.index,
    required this.name,
    required this.desc,
    required this.tags,
    required this.parent,
    required this.size,
    required this.reps,
    required this.famous,
  });

  final int index;
  final String name;
  final String desc;
  final List<String> tags;
  final int parent;
  final int size;
  final List<int> reps;
  final List<int> famous;
}

@immutable
class CodexArtistStyleRecord {
  const CodexArtistStyleRecord({
    required this.index,
    required this.entryId,
    required this.canonicalEntryId,
    required this.otherIds,
    required this.post,
    required this.groupIndex,
    required this.isFamous,
    required this.isRep,
    this.rank,
    this.rankSampleId = '',
    this.seenAs = '',
  });

  final int index;
  final String entryId;
  final String canonicalEntryId;
  final List<String> otherIds;
  final int post;
  final int groupIndex;
  final bool isFamous;
  final bool isRep;

  /// Kaloscope 识别模型对 NAI v5 例图的画师名次（1=像，2..10=接近，>10=不确定，null=未评估）。
  final int? rank;
  final String rankSampleId;
  final String seenAs;

  List<String> get allEntryIds => [
    canonicalEntryId,
    if (entryId != canonicalEntryId) entryId,
    for (final id in otherIds)
      if (id != canonicalEntryId && id != entryId) id,
  ];
}

class CodexArtistStyleIndex {
  CodexArtistStyleIndex({
    required this.codexId,
    required this.nearRevision,
    required this.nearShard,
    required this.rankModel,
    required this.parents,
    required this.groups,
    required this.artists,
  }) {
    for (final artist in artists) {
      byEntryId[artist.entryId] = artist;
      byEntryId[artist.canonicalEntryId] = artist;
      for (final other in artist.otherIds) {
        byEntryId[other] = artist;
      }
    }
  }

  static const String styleCodexId = 'artist_nai5_personal';
  static const String singleRootName = '单画师词典';

  final String codexId;
  final String nearRevision;
  final int nearShard;
  final String rankModel;
  final List<CodexArtistStyleParent> parents;
  final List<CodexArtistStyleGroup> groups;
  final List<CodexArtistStyleRecord> artists;
  final Map<String, CodexArtistStyleRecord> byEntryId = {};

  CodexArtistStyleRecord? artistForEntry(String entryId) => byEntryId[entryId];

  CodexArtistStyleGroup? groupForArtist(CodexArtistStyleRecord artist) =>
      artist.groupIndex >= 0 && artist.groupIndex < groups.length
      ? groups[artist.groupIndex]
      : null;

  CodexArtistStyleParent? parentForGroup(CodexArtistStyleGroup group) =>
      group.parent >= 0 && group.parent < parents.length
      ? parents[group.parent]
      : null;
}

@immutable
class CodexSpecimen {
  const CodexSpecimen({
    required this.entry,
    required this.sourceLabel,
    required this.hasOriginal,
  });

  final CodexEntry entry;
  final String sourceLabel;
  final bool hasOriginal;
}

@immutable
class CodexNearArtist {
  const CodexNearArtist({
    required this.artistIndex,
    required this.entryId,
    required this.title,
    required this.tags,
    required this.groupName,
    required this.post,
    required this.image,
    required this.assetRev,
  });

  final int artistIndex;
  final String entryId;
  final String title;
  final String tags;
  final String groupName;
  final int post;
  final String image;
  final String assetRev;
}

@immutable
class CodexArtistStringRef {
  const CodexArtistStringRef({
    required this.codexId,
    required this.entryId,
    required this.weight,
    required this.memberCount,
    required this.image,
    required this.assetRev,
    required this.assetCodexId,
    this.title = '',
  });

  final String codexId;
  final String entryId;
  final double weight;
  final int memberCount;
  final String image;
  final String assetRev;
  final String assetCodexId;
  final String title;
}

@immutable
class CodexArtistWeightStats {
  const CodexArtistWeightStats({required this.count, required this.median});

  final int count;
  final double median;
}

class CodexArtistStringsIndex {
  CodexArtistStringsIndex({
    required this.byArtistKey,
    this.byArtistKeyN45 = const {},
    this.statsByArtistKey = const {},
    this.statsByArtistKeyN45 = const {},
  });

  final Map<String, List<CodexArtistStringRef>> byArtistKey;
  final Map<String, List<CodexArtistStringRef>> byArtistKeyN45;
  final Map<String, CodexArtistWeightStats> statsByArtistKey;
  final Map<String, CodexArtistWeightStats> statsByArtistKeyN45;

  List<CodexArtistStringRef> lookupForTags(String tags, {bool v45 = false}) {
    final key = normalizeArtistLookupKey(tags);
    if (key.isEmpty) return const [];
    final map = v45 ? byArtistKeyN45 : byArtistKey;
    return map[key] ?? const [];
  }

  CodexArtistWeightStats? statsForTags(String tags, {bool v45 = false}) {
    final key = normalizeArtistLookupKey(tags);
    if (key.isEmpty) return null;
    final map = v45 ? statsByArtistKeyN45 : statsByArtistKey;
    return map[key];
  }

  static String normalizeArtistLookupKey(String raw) {
    final match = RegExp(r'artist\s*:\s*([^,\n:]+)', caseSensitive: false)
        .firstMatch(raw);
    final core = (match?.group(1) ?? raw)
        .replaceAll(RegExp(r'^[\{\[\(\s]+|[\}\]\)\s]+$'), '')
        .replaceAll('_', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
    return core;
  }
}

// ============ Tag 中转站（拼串工作台） ============

@immutable
class CodexRelayPoolItem {
  const CodexRelayPoolItem({
    required this.id,
    required this.codexId,
    required this.title,
    required this.prompt,
    this.negative = '',
    this.thumbUrl = '',
  });

  final String id;
  final String codexId;
  final String title;
  final String prompt;
  final String negative;
  final String thumbUrl;

  Map<String, dynamic> toJson() => {
    'id': id,
    'codexId': codexId,
    'title': title,
    'prompt': prompt,
    'negative': negative,
    'thumbUrl': thumbUrl,
  };

  factory CodexRelayPoolItem.fromJson(Map<String, dynamic> json) =>
      CodexRelayPoolItem(
        id: json['id']?.toString() ?? '',
        codexId: json['codexId']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        prompt: json['prompt']?.toString() ?? '',
        negative: json['negative']?.toString() ?? '',
        thumbUrl: json['thumbUrl']?.toString() ?? '',
      );
}

@immutable
class CodexRelayBlock {
  const CodexRelayBlock({
    required this.id,
    required this.label,
    required this.tag,
    this.weight = 1.0,
  });

  final String id;
  final String label;
  final String tag;
  final double weight;

  CodexRelayBlock copyWith({String? label, String? tag, double? weight}) =>
      CodexRelayBlock(
        id: id,
        label: label ?? this.label,
        tag: tag ?? this.tag,
        weight: weight ?? this.weight,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'tag': tag,
    'weight': weight,
  };

  factory CodexRelayBlock.fromJson(Map<String, dynamic> json) =>
      CodexRelayBlock(
        id: json['id']?.toString() ?? '',
        label: json['label']?.toString() ?? '',
        tag: json['tag']?.toString() ?? '',
        weight: (json['weight'] as num?)?.toDouble() ?? 1.0,
      );
}

@immutable
class CodexRelayPlan {
  const CodexRelayPlan({
    required this.id,
    required this.name,
    this.positive = const [],
    this.negative = const [],
  });

  final String id;
  final String name;
  final List<CodexRelayBlock> positive;
  final List<CodexRelayBlock> negative;

  List<CodexRelayBlock> blocksFor(CodexRelayChannel channel) =>
      channel == CodexRelayChannel.positive ? positive : negative;

  CodexRelayPlan copyWith({
    String? name,
    List<CodexRelayBlock>? positive,
    List<CodexRelayBlock>? negative,
  }) => CodexRelayPlan(
    id: id,
    name: name ?? this.name,
    positive: positive ?? this.positive,
    negative: negative ?? this.negative,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'positive': [for (final b in positive) b.toJson()],
    'negative': [for (final b in negative) b.toJson()],
  };

  factory CodexRelayPlan.fromJson(Map<String, dynamic> json) => CodexRelayPlan(
    id: json['id']?.toString() ?? '',
    name: json['name']?.toString() ?? '',
    positive: [
      for (final raw in (json['positive'] as List? ?? const []))
        if (raw is Map)
          CodexRelayBlock.fromJson(Map<String, dynamic>.from(raw)),
    ],
    negative: [
      for (final raw in (json['negative'] as List? ?? const []))
        if (raw is Map)
          CodexRelayBlock.fromJson(Map<String, dynamic>.from(raw)),
    ],
  );
}

// ============ 法典本地收藏（支持字符串 ID 与原站 JSON 备份兼容） ============

@immutable
class CodexFavoriteCollection {
  const CodexFavoriteCollection({
    required this.id,
    required this.name,
    this.keys = const {},
  });

  final String id;
  final String name;
  final Set<String> keys;

  CodexFavoriteCollection copyWith({String? name, Set<String>? keys}) =>
      CodexFavoriteCollection(
        id: id,
        name: name ?? this.name,
        keys: keys ?? this.keys,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'keys': keys.toList(growable: false),
  };

  factory CodexFavoriteCollection.fromJson(Map<String, dynamic> json) =>
      CodexFavoriteCollection(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        keys: {
          for (final k in (json['keys'] as List? ?? const [])) k.toString(),
        },
      );
}

// ============ 语法转换、分词与高级检索工具 ============

String codexNaiToSd(String prompt) {
  var result = prompt.replaceAllMapped(
    RegExp(r'(-?\d+(?:\.\d+)?)::((?:(?!::).)+)::'),
    (m) => '(${m[2]!.trim()}:${m[1]})',
  );
  result = result.replaceAllMapped(
    RegExp(r'\{\{([^}]+)\}\}'),
    (m) => '((${m[1]}))',
  );
  result = result.replaceAllMapped(
    RegExp(r'\{([^}]+)\}'),
    (m) => '(${m[1]})',
  );
  return result;
}

List<String> codexSplitPromptTokens(String prompt) {
  if (prompt.trim().isEmpty) return const [];
  final out = <String>[];
  final buf = StringBuffer();
  var inWeight = false;
  for (var i = 0; i < prompt.length; i++) {
    final ch = prompt[i];
    if (ch == ':' && i + 1 < prompt.length && prompt[i + 1] == ':') {
      buf.write('::');
      i++;
      inWeight = !inWeight;
      continue;
    }
    if ((ch == ',' || ch == '\n') && !inWeight) {
      final token = buf.toString().trim();
      if (token.isNotEmpty) out.add(token);
      buf.clear();
      continue;
    }
    buf.write(ch);
  }
  final tail = buf.toString().trim();
  if (tail.isNotEmpty) out.add(tail);
  return out;
}

CodexTokenTone codexTokenTone(String token) {
  final trimmed = token.trim();
  final weightMatch = RegExp(r'^(-?\d+(?:\.\d+)?)::').firstMatch(trimmed);
  if (weightMatch != null) {
    final v = double.tryParse(weightMatch.group(1) ?? '') ?? 1.0;
    if (v < 0) return CodexTokenTone.negative;
    if (v > 1.0) return CodexTokenTone.up;
    if (v < 1.0) return CodexTokenTone.down;
  }
  if (trimmed.startsWith('{')) return CodexTokenTone.up;
  if (trimmed.startsWith('[')) return CodexTokenTone.down;
  if (trimmed.toLowerCase().contains('artist:')) return CodexTokenTone.artist;
  return CodexTokenTone.plain;
}

String codexCleanTagForZh(String token) {
  return token
      .replaceFirst(RegExp(r'^-?\d+(?:\.\d+)?::'), '')
      .replaceFirst(RegExp(r'::$'), '')
      .replaceAll(RegExp(r'^[\{\[\(\s]+|[\}\]\)\s]+$'), '')
      .replaceAll('_', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();
}

/// 查找单个 token 或多词权重块（如 `2::a,b,c::`）的中文释义。
String? codexLookupTagZh(String token, Map<String, String> tagZhMap) {
  if (tagZhMap.isEmpty) return null;
  final clean = codexCleanTagForZh(token);
  if (clean.isEmpty) return null;
  final direct = tagZhMap[clean];
  if (direct != null && direct.isNotEmpty) return direct;

  if (clean.contains(',')) {
    final seen = <String>{};
    final parts = <String>[];
    for (final rawSeg in clean.split(',')) {
      final seg = codexCleanTagForZh(rawSeg);
      if (seg.isEmpty) continue;
      final hit = tagZhMap[seg];
      if (hit != null && hit.isNotEmpty && seen.add(hit)) {
        parts.add(hit);
      }
    }
    if (parts.isNotEmpty) return parts.join('、');
  }

  if (clean.startsWith('artist:')) {
    final bare = clean.substring(7).trim();
    if (bare.isNotEmpty) {
      final hit = tagZhMap[bare];
      if (hit != null && hit.isNotEmpty) return hit;
    }
  }
  return null;
}

String codexFormatWeight(double w) {
  final fixed = w.toStringAsFixed(2);
  if (fixed.endsWith('0')) {
    final one = fixed.substring(0, fixed.length - 1);
    return one.endsWith('.0') ? one.substring(0, one.length - 2) : one;
  }
  return fixed;
}

String codexCompileRelayBlocks(
  List<CodexRelayBlock> blocks,
  CodexPromptFormat format,
) {
  if (blocks.isEmpty) return '';
  if (format == CodexPromptFormat.plain) {
    return blocks
        .map((b) => b.tag.trim())
        .where((t) => t.isNotEmpty)
        .join(', ');
  }
  final nai = blocks
      .map((b) {
        final tag = b.tag.trim();
        if (tag.isEmpty) return '';
        if ((b.weight - 1.0).abs() < 0.001) return tag;
        return '${codexFormatWeight(b.weight)}::$tag::';
      })
      .where((t) => t.isNotEmpty)
      .join(', ');
  return format == CodexPromptFormat.sd ? codexNaiToSd(nai) : nai;
}

String _normSearch(String value) =>
    value.replaceAll('_', ' ').replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

/// 高级搜索匹配：支持 `title:` `prompt:` `tag:` `negative:` `neg:` `note:`
/// `path:` `has:original` `has:image` `fav:true` `-排除词` 以及多词 AND。
bool codexMatchesQuery(
  CodexEntry entry,
  String query, {
  required bool isFavorite,
  required bool hasOriginal,
  String extraPathText = '',
  String bookTitle = '',
}) {
  final trimmed = query.trim();
  if (trimmed.isEmpty) return true;
  final parts = trimmed.split(RegExp(r'[\s，]+')).where((s) => s.isNotEmpty);
  for (final raw in parts) {
    final negated = raw.startsWith('-') && raw.length > 1;
    final token = (negated ? raw.substring(1) : raw).toLowerCase();
    final colon = token.indexOf(':');
    bool matched;
    if (colon > 0) {
      final field = token.substring(0, colon);
      final value = _normSearch(token.substring(colon + 1));
      switch (field) {
        case 'title' || '标题':
          matched = _normSearch(entry.title).contains(value);
        case 'prompt' || 'prompts' || 'tag' || 'tags' || '正向' || '标签':
          final charPos = entry.characterPrompts.map((c) => c.prompt).join(' ');
          matched = _normSearch('${entry.tags} $charPos').contains(value);
        case 'negative' || 'neg' || '负面' || '负面词':
          final charNeg =
              entry.characterPrompts.map((c) => c.negative).join(' ');
          matched = _normSearch('${entry.negative} $charNeg').contains(value);
        case 'note' || '备注':
          matched = _normSearch(entry.note).contains(value);
        case 'path' || '目录' || '路径':
          matched = _normSearch(
            '${entry.path.join('/')} $extraPathText',
          ).contains(value);
        case 'codex' || 'book' || '法典':
          matched = _normSearch(
            '${entry.codexId} $bookTitle',
          ).contains(value);
        case 'has' || 'image' || '图片':
          if (value == 'original' || value == 'png' || value == '原图') {
            matched = hasOriginal;
          } else if (value == 'image' ||
              value == 'img' ||
              value == 'true' ||
              value == '1' ||
              value == '有图') {
            matched = entry.hasImage;
          } else if (value == 'noimage' ||
              value == 'none' ||
              value == 'false' ||
              value == '0' ||
              value == '无图') {
            matched = !entry.hasImage;
          } else {
            matched = true;
          }
        case 'fav' || 'favorite' || '收藏':
          final want = value == 'true' || value == '1' || value == 'yes' || value == '是';
          matched = isFavorite == want;
        default:
          // 例如 `artist:ciloranko` 这种 Danbooru 带冒号的 tag 本身
          matched = _matchesDefault(
            entry,
            _normSearch(token),
            extraPathText: extraPathText,
            bookTitle: bookTitle,
          );
      }
    } else {
      matched = _matchesDefault(
        entry,
        _normSearch(token),
        extraPathText: extraPathText,
        bookTitle: bookTitle,
      );
    }
    if (negated ? matched : !matched) return false;
  }
  return true;
}

bool _matchesDefault(
  CodexEntry entry,
  String needle, {
  required String extraPathText,
  required String bookTitle,
}) {
  if (needle.isEmpty) return true;
  if (_normSearch(entry.title).contains(needle)) return true;
  if (_normSearch(entry.tags).contains(needle)) return true;
  if (entry.negative.isNotEmpty && _normSearch(entry.negative).contains(needle)) {
    return true;
  }
  if (entry.note.isNotEmpty && _normSearch(entry.note).contains(needle)) {
    return true;
  }
  if (entry.path.isNotEmpty &&
      _normSearch(entry.path.join(' ')).contains(needle)) {
    return true;
  }
  if (extraPathText.isNotEmpty && _normSearch(extraPathText).contains(needle)) {
    return true;
  }
  if (bookTitle.isNotEmpty && _normSearch(bookTitle).contains(needle)) {
    return true;
  }
  for (final c in entry.characterPrompts) {
    if (_normSearch(c.prompt).contains(needle)) return true;
  }
  return false;
}
