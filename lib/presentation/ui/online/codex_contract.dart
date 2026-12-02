// 法典图鉴纯 UI 契约：界面（lib/presentation/ui/online/codex_*.dart）只认这里的数据与回调，
// 不 import 任何 provider、service 或 data/models。
import 'package:flutter/material.dart';

import 'online_contract.dart';

enum CodexUiVolume { codex, string, composition, pack }

enum CodexUiDivision { style, post, source }

enum CodexUiMode { browse, siteSearch, favorites, recent }

enum CodexUiView { wall, list }

enum CodexUiFormat { nai, sd, plain }

enum CodexUiChannel { positive, negative }

enum CodexUiTokenTone { plain, artist, up, down, negative }

@immutable
class CodexUiUpdateFilter {
  const CodexUiUpdateFilter({
    required this.id,
    required this.label,
    this.latest = false,
  });

  final String id;
  final String label;
  final bool latest;
}

@immutable
class CodexUiBook {
  const CodexUiBook({
    required this.id,
    required this.volume,
    required this.title,
    this.version = '',
    this.author = '',
    this.entryCount = 0,
    this.imagedCount = 0,
    this.hasOriginal = false,
    this.hasFullOriginal = false,
    this.hasPartialOriginal = false,
    this.nsfw = false,
    this.exampleModel = '',
    this.source = '',
    this.cover,
    this.loaded = false,
    this.updateFilters = const [],
  });

  final String id;
  final CodexUiVolume volume;
  final String title;
  final String version;
  final String author;
  final int entryCount;
  final int imagedCount;
  final bool hasOriginal;
  final bool hasFullOriginal;
  final bool hasPartialOriginal;
  final bool nsfw;
  final String exampleModel;
  final String source;
  final ImageProvider? cover;
  final bool loaded;
  final List<CodexUiUpdateFilter> updateFilters;
}

@immutable
class CodexUiStyleBanner {
  const CodexUiStyleBanner({
    required this.title,
    this.desc = '',
    this.tags = const [],
    this.artistCount = 0,
  });

  final String title;
  final String desc;
  final List<String> tags;
  final int artistCount;
}

@immutable
class CodexUiCrumb {
  const CodexUiCrumb({required this.label, this.pathKey});

  final String label;
  final String? pathKey;
}

@immutable
class CodexUiTreeNode {
  const CodexUiTreeNode({
    required this.key,
    required this.label,
    required this.count,
    this.badge,
    this.subtitle,
    this.children = const [],
  });

  final String key;
  final String label;
  final int count;
  final String? badge;
  final String? subtitle;
  final List<CodexUiTreeNode> children;
}

@immutable
class CodexUiCard {
  const CodexUiCard({
    required this.key,
    required this.codexId,
    required this.entryId,
    required this.title,
    required this.prompt,
    this.negative = '',
    this.note = '',
    this.bookTitle = '',
    this.pathLabel = '',
    this.thumb,
    this.aspect = 0.72,
    this.hasOriginal = false,
    this.characterCount = 0,
    this.mediaCount = 1,
    this.isNew = false,
    this.isNsfw = false,
    this.isR18g = false,
    this.favorited = false,
    this.pickOrder,
    this.styleTag,
    this.postCount,
    this.isSingleArtist = false,
  });

  final String key;
  final String codexId;
  final String entryId;
  final String title;
  final String prompt;
  final String negative;
  final String note;
  final String bookTitle;
  final String pathLabel;
  final ImageProvider? thumb;
  final double aspect;
  final bool hasOriginal;
  final int characterCount;
  final int mediaCount;
  final bool isNew;
  final bool isNsfw;
  final bool isR18g;
  final bool favorited;

  /// 有序多选时的 1-based 顺序号；未选中为 null。
  final int? pickOrder;
  final String? styleTag;
  final int? postCount;
  final bool isSingleArtist;
}

@immutable
class CodexUiMedia {
  const CodexUiMedia({
    this.thumb,
    this.display,
    this.original,
    this.width = 0,
    this.height = 0,
    this.hasOriginal = false,
    this.prompt = '',
    this.negative = '',
  });

  final ImageProvider? thumb;
  final ImageProvider? display;
  final ImageProvider? original;
  final int width;
  final int height;
  final bool hasOriginal;
  final String prompt;
  final String negative;

  double get aspect => width > 0 && height > 0 ? width / height : 0.72;
}

@immutable
class CodexUiSpecimen {
  const CodexUiSpecimen({
    required this.entryKey,
    required this.codexId,
    required this.entryId,
    required this.label,
    this.thumb,
    this.active = false,
    this.hasOriginal = false,
  });

  final String entryKey;
  final String codexId;
  final String entryId;
  final String label;
  final ImageProvider? thumb;
  final bool active;
  final bool hasOriginal;
}

@immutable
class CodexUiCharPrompt {
  const CodexUiCharPrompt({
    required this.label,
    required this.prompt,
    this.negative = '',
  });

  final String label;
  final String prompt;
  final String negative;
}

@immutable
class CodexUiToken {
  const CodexUiToken({
    required this.index,
    required this.raw,
    required this.display,
    this.zh,
    this.tone = CodexUiTokenTone.plain,
    this.selected = false,
  });

  final int index;
  final String raw;
  final String display;
  final String? zh;
  final CodexUiTokenTone tone;
  final bool selected;
}

@immutable
class CodexUiStringRef {
  const CodexUiStringRef({
    required this.codexId,
    required this.entryId,
    required this.bookTitle,
    required this.weight,
    required this.memberCount,
    this.title = '',
    this.thumb,
  });

  final String codexId;
  final String entryId;
  final String bookTitle;
  final double weight;
  final int memberCount;
  final String title;
  final ImageProvider? thumb;
}

@immutable
class CodexUiArtistRank {
  const CodexUiArtistRank({
    this.rank,
    this.seenAs = '',
    this.sampleEntryKey = '',
    this.sampleSourceLabel = '',
    this.isCurrentSample = false,
  });

  /// Kaloscope 识别名次：1=像，2..10=接近，>10=不确定，null=未评估。
  final int? rank;
  final String seenAs;
  final String sampleEntryKey;
  final String sampleSourceLabel;
  final bool isCurrentSample;
}

@immutable
class CodexUiNearArtist {
  const CodexUiNearArtist({
    required this.entryId,
    required this.title,
    required this.tags,
    required this.groupName,
    required this.post,
    this.thumb,
  });

  final String entryId;
  final String title;
  final String tags;
  final String groupName;
  final int post;
  final ImageProvider? thumb;
}

@immutable
class CodexUiDetail {
  const CodexUiDetail({
    required this.card,
    this.media = const [],
    this.activeMediaIndex = 0,
    this.showOriginal = false,
    this.specimens = const [],
    this.tokens = const [],
    this.promptRaw = '',
    this.promptDisplay = '',
    this.negative = '',
    this.characters = const [],
    this.note = '',
    this.credit = '',
    this.path = const [],
    this.styleParentName,
    this.styleParentPathKey,
    this.styleGroupName,
    this.styleGroupPathKey,
    this.styleGroupDesc = '',
    this.styleTags = const [],
    this.isRepresentative = false,
    this.postCount,
    this.medianWeight,
    this.weightStringCount = 0,
    this.artistRank,
    this.usedInStrings = const [],
    this.nearArtists = const [],
    this.loadingNearArtists = false,
    this.parsedParams,
    this.parsingOriginal = false,
    this.parseError,
    this.sourceUrl = '',
    this.entryTypeLabel = '',
    this.latestBatch = '',
    this.pathCrumbs = const [],
  });

  final CodexUiCard card;
  final List<CodexUiMedia> media;
  final int activeMediaIndex;
  final bool showOriginal;
  final List<CodexUiSpecimen> specimens;
  final List<CodexUiToken> tokens;
  final String promptRaw;
  final String promptDisplay;
  final String negative;
  final List<CodexUiCharPrompt> characters;
  final String note;
  final String credit;
  final List<String> path;
  final String? styleParentName;
  final String? styleParentPathKey;
  final String? styleGroupName;
  final String? styleGroupPathKey;
  final String styleGroupDesc;
  final List<String> styleTags;
  final bool isRepresentative;
  final int? postCount;
  final double? medianWeight;
  final int weightStringCount;
  final CodexUiArtistRank? artistRank;
  final List<CodexUiStringRef> usedInStrings;
  final List<CodexUiNearArtist> nearArtists;
  final bool loadingNearArtists;
  final OnlineParams? parsedParams;
  final bool parsingOriginal;
  final String? parseError;
  final String sourceUrl;
  final String entryTypeLabel;
  final String latestBatch;
  final List<CodexUiCrumb> pathCrumbs;

  CodexUiMedia? get currentMedia =>
      media.isEmpty ? null : media[activeMediaIndex.clamp(0, media.length - 1)];

  bool get currentHasOriginal => currentMedia?.hasOriginal == true;
  bool get hasSelectedTokens => tokens.any((t) => t.selected);
  List<CodexUiToken> get selectedTokens =>
      tokens.where((t) => t.selected).toList(growable: false);
}

@immutable
class CodexUiRelayPoolItem {
  const CodexUiRelayPoolItem({
    required this.id,
    required this.title,
    required this.prompt,
    this.hasNegative = false,
    this.thumb,
  });

  final String id;
  final String title;
  final String prompt;
  final bool hasNegative;
  final ImageProvider? thumb;
}

@immutable
class CodexUiRelayBlock {
  const CodexUiRelayBlock({
    required this.id,
    required this.label,
    required this.tag,
    required this.weight,
  });

  final String id;
  final String label;
  final String tag;
  final double weight;
}

@immutable
class CodexUiRelayPlan {
  const CodexUiRelayPlan({
    required this.id,
    required this.name,
    this.positive = const [],
    this.negative = const [],
  });

  final String id;
  final String name;
  final List<CodexUiRelayBlock> positive;
  final List<CodexUiRelayBlock> negative;

  List<CodexUiRelayBlock> blocksFor(CodexUiChannel channel) =>
      channel == CodexUiChannel.positive ? positive : negative;
}

@immutable
class CodexUiRelay {
  const CodexUiRelay({
    this.open = false,
    this.channel = CodexUiChannel.positive,
    this.format = CodexUiFormat.nai,
    this.pool = const [],
    this.plans = const [],
    this.activePlanId = '',
    this.compiledPositive = '',
    this.compiledNegative = '',
  });

  final bool open;
  final CodexUiChannel channel;
  final CodexUiFormat format;
  final List<CodexUiRelayPoolItem> pool;
  final List<CodexUiRelayPlan> plans;
  final String activePlanId;
  final String compiledPositive;
  final String compiledNegative;

  CodexUiRelayPlan? get activePlan =>
      plans.where((p) => p.id == activePlanId).firstOrNull ?? plans.firstOrNull;

  String get activeCompiled => channel == CodexUiChannel.positive
      ? compiledPositive
      : compiledNegative;
}

@immutable
class CodexUiFavCollection {
  const CodexUiFavCollection({
    required this.id,
    required this.name,
    required this.count,
  });

  final String id;
  final String name;
  final int count;
}

@immutable
class CodexUiAboutLink {
  const CodexUiAboutLink({
    required this.label,
    required this.url,
    this.desc = '',
  });

  final String label;
  final String url;
  final String desc;
}

@immutable
class CodexUiAbout {
  const CodexUiAbout({
    this.intro = '',
    this.links = const [],
    this.credits = const [],
    this.tips = const [],
  });

  final String intro;
  final List<CodexUiAboutLink> links;
  final List<String> credits;
  final List<String> tips;
}

@immutable
class CodexViewData {
  const CodexViewData({
    this.bootstrapping = false,
    this.bootstrapError,
    this.releaseShort = '',
    this.viaProxy = false,
    this.fromDiskCache = false,
    this.codexes = const [],
    this.activeBookId = '',
    this.activeBookLoading = false,
    this.activeBookOpeningPreview = false,
    this.activeBookError,
    this.mode = CodexUiMode.browse,
    this.sections = const [],
    this.activeSection,
    this.supportsV5Division = false,
    this.division = CodexUiDivision.style,
    this.tree = const [],
    this.selectedPath,
    this.expandedNodes = const {},
    this.query = '',
    this.searchAllSite = false,
    this.updateBatch,
    this.onlyOriginal = false,
    this.onlyChars = false,
    this.viewStyle = CodexUiView.wall,
    this.allowNsfw = false,
    this.allowR18g = false,
    this.totalFiltered = 0,
    this.items = const [],
    this.hasMore = false,
    this.siteSearchLoading = false,
    this.siteSearchLoadedBooks = 0,
    this.siteSearchTotalBooks = 0,
    this.selectedKey,
    this.detail,
    this.promptFormat = CodexUiFormat.nai,
    this.showTagZh = false,
    this.picking = false,
    this.pickedKeys = const [],
    this.pickOnly = false,
    this.relay = const CodexUiRelay(),
    this.totalFavorites = 0,
    this.ungroupedFavorites = 0,
    this.collections = const [],
    this.activeCollectionId,
    this.recentCount = 0,
    this.about = const CodexUiAbout(),
    this.styleBanner,
    this.breadcrumbs = const [],
    this.totalSiteEntries = 0,
    this.showCharFilter = true,
  });

  final bool bootstrapping;
  final String? bootstrapError;
  final String releaseShort;
  final bool viaProxy;
  final bool fromDiskCache;

  final List<CodexUiBook> codexes;
  final String activeBookId;
  final bool activeBookLoading;
  final bool activeBookOpeningPreview;
  final String? activeBookError;

  final CodexUiMode mode;
  final List<String> sections;
  final String? activeSection;
  final bool supportsV5Division;
  final CodexUiDivision division;
  final List<CodexUiTreeNode> tree;
  final String? selectedPath;
  final Set<String> expandedNodes;

  final String query;
  final bool searchAllSite;
  final String? updateBatch;
  final bool onlyOriginal;
  final bool onlyChars;
  final CodexUiView viewStyle;
  final bool allowNsfw;
  final bool allowR18g;

  final int totalFiltered;
  final List<CodexUiCard> items;
  final bool hasMore;
  final bool siteSearchLoading;
  final int siteSearchLoadedBooks;
  final int siteSearchTotalBooks;

  final String? selectedKey;
  final CodexUiDetail? detail;
  final CodexUiFormat promptFormat;
  final bool showTagZh;

  final bool picking;
  final List<String> pickedKeys;
  final bool pickOnly;

  final CodexUiRelay relay;

  final int totalFavorites;
  final int ungroupedFavorites;
  final List<CodexUiFavCollection> collections;
  final String? activeCollectionId;
  final int recentCount;
  final CodexUiAbout about;
  final CodexUiStyleBanner? styleBanner;
  final List<String> breadcrumbs;
  final int totalSiteEntries;
  final bool showCharFilter;

  CodexUiBook? get activeBook =>
      codexes.where((b) => b.id == activeBookId).firstOrNull;
}

@immutable
class CodexActions {
  const CodexActions({
    required this.onRefresh,
    required this.onSelectBook,
    required this.onModeChanged,
    required this.onSectionChanged,
    required this.onDivisionChanged,
    required this.onPathSelected,
    required this.onToggleNode,
    required this.onQueryChanged,
    required this.onQuerySubmitted,
    required this.onSearchScopeChanged,
    required this.onUpdateBatchChanged,
    required this.onOnlyOriginalChanged,
    required this.onOnlyCharsChanged,
    required this.onClearFilters,
    required this.onViewStyleChanged,
    required this.onAllowNsfwChanged,
    required this.onAllowR18gChanged,
    required this.onLoadMore,
    required this.onRandomExplore,
    required this.onSelectEntry,
    required this.onClearSelection,
    required this.onSelectMedia,
    required this.onShowOriginalChanged,
    required this.onParseOriginal,
    required this.onPromptFormatChanged,
    required this.onShowTagZhChanged,
    required this.onToggleToken,
    required this.onClearTokens,
    required this.onJumpToEntry,
    required this.onSetPicking,
    required this.onTogglePick,
    required this.onAddPicked,
    required this.onSetPickOnly,
    required this.onClearPicked,
    required this.onAddPickedToRelay,
    required this.onFavoritePicked,
    required this.onCopyPicked,
    required this.onToggleFavorite,
    required this.onSelectCollection,
    required this.onCreateCollection,
    required this.onRenameCollection,
    required this.onDeleteCollection,
    required this.onExportFavorites,
    required this.onImportFavorites,
    required this.onClearRecent,
    required this.onToggleRelay,
    required this.onAddToRelay,
    required this.onAddTokensToRelay,
    required this.onRemoveFromRelayPool,
    required this.onClearRelayPool,
    required this.onAddPoolItemToPlan,
    required this.onStepRelayWeight,
    required this.onMoveRelayBlock,
    required this.onRemoveRelayBlock,
    required this.onDeduplicateRelay,
    required this.onClearRelayChannel,
    required this.onCreateRelayPlan,
    required this.onRenameRelayPlan,
    required this.onDeleteRelayPlan,
    required this.onSelectRelayPlan,
    required this.onRelayChannelChanged,
    required this.onRelayFormatChanged,
    required this.onCopyText,
    required this.onSendEntry,
    required this.onSendRelay,
    required this.onSaveRelayAsBlock,
    required this.onDownloadEntry,
    required this.onOpenUrl,
    this.onAddPoolItemToNegativePlan,
    this.onSendPicked,
  });

  final VoidCallback onRefresh;
  final ValueChanged<String> onSelectBook;
  final ValueChanged<CodexUiMode> onModeChanged;
  final ValueChanged<String?> onSectionChanged;
  final ValueChanged<CodexUiDivision> onDivisionChanged;
  final ValueChanged<String?> onPathSelected;
  final ValueChanged<String> onToggleNode;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String> onQuerySubmitted;
  final ValueChanged<bool> onSearchScopeChanged;
  final ValueChanged<String?> onUpdateBatchChanged;
  final ValueChanged<bool> onOnlyOriginalChanged;
  final ValueChanged<bool> onOnlyCharsChanged;
  final VoidCallback onClearFilters;
  final ValueChanged<CodexUiView> onViewStyleChanged;
  final ValueChanged<bool> onAllowNsfwChanged;
  final ValueChanged<bool> onAllowR18gChanged;
  final VoidCallback onLoadMore;
  final VoidCallback onRandomExplore;

  final ValueChanged<String> onSelectEntry;
  final VoidCallback onClearSelection;
  final ValueChanged<int> onSelectMedia;
  final ValueChanged<bool> onShowOriginalChanged;
  final VoidCallback onParseOriginal;
  final ValueChanged<CodexUiFormat> onPromptFormatChanged;
  final ValueChanged<bool> onShowTagZhChanged;
  final ValueChanged<int> onToggleToken;
  final VoidCallback onClearTokens;
  final void Function(String codexId, String entryId) onJumpToEntry;

  final ValueChanged<bool> onSetPicking;
  final ValueChanged<String> onTogglePick;
  final ValueChanged<Iterable<String>> onAddPicked;
  final ValueChanged<bool> onSetPickOnly;
  final VoidCallback onClearPicked;
  final VoidCallback onAddPickedToRelay;
  final void Function(String? collectionId, {String? newCollection})
      onFavoritePicked;
  final VoidCallback onCopyPicked;

  final ValueChanged<String> onToggleFavorite;
  final ValueChanged<String?> onSelectCollection;
  final ValueChanged<String> onCreateCollection;
  final void Function(String id, String name) onRenameCollection;
  final ValueChanged<String> onDeleteCollection;
  final VoidCallback onExportFavorites;
  final VoidCallback onImportFavorites;
  final VoidCallback onClearRecent;

  final ValueChanged<bool> onToggleRelay;
  final void Function(String entryKey, {bool alsoAddToPlan}) onAddToRelay;
  final ValueChanged<List<String>> onAddTokensToRelay;
  final ValueChanged<String> onRemoveFromRelayPool;
  final VoidCallback onClearRelayPool;
  final ValueChanged<String> onAddPoolItemToPlan;
  final void Function(String blockId, double delta) onStepRelayWeight;
  final void Function(String blockId, int delta) onMoveRelayBlock;
  final ValueChanged<String> onRemoveRelayBlock;
  final VoidCallback onDeduplicateRelay;
  final VoidCallback onClearRelayChannel;
  final ValueChanged<String> onCreateRelayPlan;
  final void Function(String id, String name) onRenameRelayPlan;
  final ValueChanged<String> onDeleteRelayPlan;
  final ValueChanged<String> onSelectRelayPlan;
  final ValueChanged<CodexUiChannel> onRelayChannelChanged;
  final ValueChanged<CodexUiFormat> onRelayFormatChanged;

  final ValueChanged<String> onCopyText;
  final void Function(
    String entryKey,
    OnlineSendMode mode, {
    bool remember,
    String? promptOverride,
  })
  onSendEntry;
  final void Function(OnlineSendMode mode) onSendRelay;
  final ValueChanged<String> onSaveRelayAsBlock;
  final void Function(String entryKey, {bool original, int mediaIndex})
      onDownloadEntry;
  final ValueChanged<String> onOpenUrl;
  final ValueChanged<String>? onAddPoolItemToNegativePlan;
  final VoidCallback? onSendPicked;

  static final CodexActions none = CodexActions(
    onRefresh: () {},
    onSelectBook: (_) {},
    onModeChanged: (_) {},
    onSectionChanged: (_) {},
    onDivisionChanged: (_) {},
    onPathSelected: (_) {},
    onToggleNode: (_) {},
    onQueryChanged: (_) {},
    onQuerySubmitted: (_) {},
    onSearchScopeChanged: (_) {},
    onUpdateBatchChanged: (_) {},
    onOnlyOriginalChanged: (_) {},
    onOnlyCharsChanged: (_) {},
    onClearFilters: () {},
    onViewStyleChanged: (_) {},
    onAllowNsfwChanged: (_) {},
    onAllowR18gChanged: (_) {},
    onLoadMore: () {},
    onRandomExplore: () {},
    onSelectEntry: (_) {},
    onClearSelection: () {},
    onSelectMedia: (_) {},
    onShowOriginalChanged: (_) {},
    onParseOriginal: () {},
    onPromptFormatChanged: (_) {},
    onShowTagZhChanged: (_) {},
    onToggleToken: (_) {},
    onClearTokens: () {},
    onJumpToEntry: (_, _) {},
    onSetPicking: (_) {},
    onTogglePick: (_) {},
    onAddPicked: (_) {},
    onSetPickOnly: (_) {},
    onClearPicked: () {},
    onAddPickedToRelay: () {},
    onFavoritePicked: (_, {newCollection}) {},
    onCopyPicked: () {},
    onToggleFavorite: (_) {},
    onSelectCollection: (_) {},
    onCreateCollection: (_) {},
    onRenameCollection: (_, _) {},
    onDeleteCollection: (_) {},
    onExportFavorites: () {},
    onImportFavorites: () {},
    onClearRecent: () {},
    onToggleRelay: (_) {},
    onAddToRelay: (_, {alsoAddToPlan = false}) {},
    onAddTokensToRelay: (_) {},
    onRemoveFromRelayPool: (_) {},
    onClearRelayPool: () {},
    onAddPoolItemToPlan: (_) {},
    onStepRelayWeight: (_, _) {},
    onMoveRelayBlock: (_, _) {},
    onRemoveRelayBlock: (_) {},
    onDeduplicateRelay: () {},
    onClearRelayChannel: () {},
    onCreateRelayPlan: (_) {},
    onRenameRelayPlan: (_, _) {},
    onDeleteRelayPlan: (_) {},
    onSelectRelayPlan: (_) {},
    onRelayChannelChanged: (_) {},
    onRelayFormatChanged: (_) {},
    onCopyText: (_) {},
    onSendEntry: (_, _, {remember = false, promptOverride}) {},
    onSendRelay: (_) {},
    onSaveRelayAsBlock: (_) {},
    onDownloadEntry: (_, {original = false, mediaIndex = 0}) {},
    onOpenUrl: (_) {},
  );
}
