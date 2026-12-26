import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/storage_keys.dart';
import '../../core/utils/app_logger.dart';
import '../../data/models/codex_atlas/codex_atlas_models.dart';
import '../../data/models/gallery/nai_image_metadata.dart';
import '../../data/services/codex_atlas/codex_atlas_repository.dart';
import 'online_gallery_provider.dart';

/// V5 单画师按热度分段定义（与原站一致）。
@immutable
class CodexPostBand {
  const CodexPostBand({
    required this.id,
    required this.minPost,
    required this.maxPost,
  });

  final String id;
  final int minPost;
  final int? maxPost;

  bool matches(int post) =>
      post >= minPost && (maxPost == null || post <= maxPost!);
}

const List<CodexPostBand> kCodexPostBands = [
  CodexPostBand(id: '2000+', minPost: 2000, maxPost: null),
  CodexPostBand(id: '1000-1999', minPost: 1000, maxPost: 1999),
  CodexPostBand(id: '500-999', minPost: 500, maxPost: 999),
  CodexPostBand(id: '200-499', minPost: 200, maxPost: 499),
  CodexPostBand(id: '50-199', minPost: 50, maxPost: 199),
  CodexPostBand(id: '0-49', minPost: 0, maxPost: 49),
];

@immutable
class CodexImportResult {
  const CodexImportResult({
    required this.addedFavorites,
    required this.addedCollections,
    required this.unresolvedCount,
  });

  final int addedFavorites;
  final int addedCollections;
  final int unresolvedCount;
}

@immutable
class CodexAtlasState {
  const CodexAtlasState({
    this.bootstrapping = false,
    this.bootstrapped = false,
    this.bootstrapError,
    this.release,
    this.codexes = const [],
    this.media = const CodexMediaConfig(),
    this.about = const CodexAboutInfo(),
    this.activeBookId = CodexArtistStyleIndex.styleCodexId,
    this.loadedBooks = const {},
    this.loadingBooks = const {},
    this.bookErrors = const {},
    this.artistStyles,
    this.loadingStyles = false,
    this.artistStrings,
    this.tagZhByBook = const {},
    this.browseMode = CodexBrowseMode.browse,
    this.activeSection,
    this.artistDivision = CodexArtistDivision.style,
    this.selectedPath,
    this.expandedNodes = const {'parent:0'},
    this.query = '',
    this.searchAllSite = false,
    this.updateBatch,
    this.onlyOriginal = false,
    this.onlyChars = false,
    this.viewStyle = CodexViewStyle.wall,
    this.allowNsfw = false,
    this.allowR18g = false,
    this.visibleLimit = 80,
    this.siteSearchLoading = false,
    this.siteSearchLoadedBooks = 0,
    this.siteSearchTotalBooks = 0,
    this.filteredEntries = const [],
    this.selectedKey,
    this.selectedEntry,
    this.activeMediaIndex = 0,
    this.showOriginal = false,
    this.promptFormat = CodexPromptFormat.nai,
    this.showTagZh = false,
    this.selectedTokenIndices = const {},
    this.nearArtistsByIndex = const {},
    this.loadingNearArtists = false,
    this.parsedOriginals = const {},
    this.parsingOriginals = const {},
    this.parseErrors = const {},
    this.picking = false,
    this.pickedKeys = const [],
    this.pickOnly = false,
    this.relayOpen = false,
    this.relayChannel = CodexRelayChannel.positive,
    this.relayFormat = CodexPromptFormat.nai,
    this.relayPool = const [],
    this.relayPlans = const [CodexRelayPlan(id: 'plan_1', name: 'Plan 1')],
    this.activeRelayPlanId = 'plan_1',
    this.favoriteSnapshots = const {},
    this.collections = const [],
    this.activeCollectionId,
    this.recentEntries = const [],
    this.recentQueries = const [],
  });

  final bool bootstrapping;
  final bool bootstrapped;
  final String? bootstrapError;
  final CodexReleaseInfo? release;
  final List<CodexBookMeta> codexes;
  final CodexMediaConfig media;
  final CodexAboutInfo about;

  final String activeBookId;
  final Map<String, CodexBookData> loadedBooks;
  final Set<String> loadingBooks;
  final Map<String, String> bookErrors;

  final CodexArtistStyleIndex? artistStyles;
  final bool loadingStyles;
  final CodexArtistStringsIndex? artistStrings;
  final Map<String, Map<String, String>> tagZhByBook;

  final CodexBrowseMode browseMode;
  final String? activeSection;
  final CodexArtistDivision artistDivision;
  final String? selectedPath;
  final Set<String> expandedNodes;
  final String query;
  final bool searchAllSite;
  final String? updateBatch;
  final bool onlyOriginal;
  final bool onlyChars;
  final CodexViewStyle viewStyle;
  final bool allowNsfw;
  final bool allowR18g;
  final int visibleLimit;
  final bool siteSearchLoading;
  final int siteSearchLoadedBooks;
  final int siteSearchTotalBooks;

  final List<CodexEntry> filteredEntries;

  final String? selectedKey;
  final CodexEntry? selectedEntry;
  final int activeMediaIndex;
  final bool showOriginal;
  final CodexPromptFormat promptFormat;
  final bool showTagZh;
  final Set<int> selectedTokenIndices;
  final Map<int, List<CodexNearArtist>> nearArtistsByIndex;
  final bool loadingNearArtists;
  final Map<String, NaiImageMetadata?> parsedOriginals;
  final Set<String> parsingOriginals;
  final Map<String, String> parseErrors;

  final bool picking;
  final List<String> pickedKeys;
  final bool pickOnly;

  final bool relayOpen;
  final CodexRelayChannel relayChannel;
  final CodexPromptFormat relayFormat;
  final List<CodexRelayPoolItem> relayPool;
  final List<CodexRelayPlan> relayPlans;
  final String activeRelayPlanId;

  final Map<String, CodexEntry> favoriteSnapshots;
  final List<CodexFavoriteCollection> collections;
  final String? activeCollectionId;
  final List<CodexEntry> recentEntries;
  final List<String> recentQueries;

  CodexBookMeta? bookMeta(String id) =>
      codexes.where((b) => b.id == id).firstOrNull;

  CodexBookMeta? get activeBook => bookMeta(activeBookId);
  CodexBookData? get activeBookData => loadedBooks[activeBookId];
  bool get isActiveBookLoading => loadingBooks.contains(activeBookId);
  String? get activeBookError => bookErrors[activeBookId];

  bool get isV5SingleArtistBook =>
      activeBookId == CodexArtistStyleIndex.styleCodexId;

  bool get usesV5SingleDivision =>
      browseMode == CodexBrowseMode.browse &&
      isV5SingleArtistBook &&
      (activeSection == null ||
          activeSection == CodexArtistStyleIndex.singleRootName) &&
      artistStyles != null &&
      !(activeBookData?.isOpeningPreview ?? true);

  CodexRelayPlan get activeRelayPlan => relayPlans.firstWhere(
    (p) => p.id == activeRelayPlanId,
    orElse: () => relayPlans.isNotEmpty
        ? relayPlans.first
        : const CodexRelayPlan(id: 'plan_1', name: 'Plan 1'),
  );

  List<CodexEntry> get visibleEntries => filteredEntries.length <= visibleLimit
      ? filteredEntries
      : filteredEntries.sublist(0, visibleLimit);

  bool get hasMoreVisible => visibleLimit < filteredEntries.length;

  bool isFavorited(String stableKey) =>
      favoriteSnapshots.containsKey(stableKey);

  int get ungroupedFavoriteCount {
    final grouped = <String>{for (final col in collections) ...col.keys};
    return favoriteSnapshots.keys.where((k) => !grouped.contains(k)).length;
  }

  Map<String, String> tagZhFor(String codexId) =>
      tagZhByBook[codexId] ?? const {};

  String parseKeyFor(String stableKey, int mediaIndex) =>
      '$stableKey#$mediaIndex';

  CodexAtlasState copyWith({
    bool? bootstrapping,
    bool? bootstrapped,
    String? bootstrapError,
    bool clearBootstrapError = false,
    CodexReleaseInfo? release,
    List<CodexBookMeta>? codexes,
    CodexMediaConfig? media,
    CodexAboutInfo? about,
    String? activeBookId,
    Map<String, CodexBookData>? loadedBooks,
    Set<String>? loadingBooks,
    Map<String, String>? bookErrors,
    CodexArtistStyleIndex? artistStyles,
    bool? loadingStyles,
    CodexArtistStringsIndex? artistStrings,
    Map<String, Map<String, String>>? tagZhByBook,
    CodexBrowseMode? browseMode,
    String? activeSection,
    bool clearActiveSection = false,
    CodexArtistDivision? artistDivision,
    String? selectedPath,
    bool clearSelectedPath = false,
    Set<String>? expandedNodes,
    String? query,
    bool? searchAllSite,
    String? updateBatch,
    bool clearUpdateBatch = false,
    bool? onlyOriginal,
    bool? onlyChars,
    CodexViewStyle? viewStyle,
    bool? allowNsfw,
    bool? allowR18g,
    int? visibleLimit,
    bool? siteSearchLoading,
    int? siteSearchLoadedBooks,
    int? siteSearchTotalBooks,
    List<CodexEntry>? filteredEntries,
    String? selectedKey,
    bool clearSelected = false,
    CodexEntry? selectedEntry,
    int? activeMediaIndex,
    bool? showOriginal,
    CodexPromptFormat? promptFormat,
    bool? showTagZh,
    Set<int>? selectedTokenIndices,
    Map<int, List<CodexNearArtist>>? nearArtistsByIndex,
    bool? loadingNearArtists,
    Map<String, NaiImageMetadata?>? parsedOriginals,
    Set<String>? parsingOriginals,
    Map<String, String>? parseErrors,
    bool? picking,
    List<String>? pickedKeys,
    bool? pickOnly,
    bool? relayOpen,
    CodexRelayChannel? relayChannel,
    CodexPromptFormat? relayFormat,
    List<CodexRelayPoolItem>? relayPool,
    List<CodexRelayPlan>? relayPlans,
    String? activeRelayPlanId,
    Map<String, CodexEntry>? favoriteSnapshots,
    List<CodexFavoriteCollection>? collections,
    String? activeCollectionId,
    bool clearActiveCollection = false,
    List<CodexEntry>? recentEntries,
    List<String>? recentQueries,
  }) => CodexAtlasState(
    bootstrapping: bootstrapping ?? this.bootstrapping,
    bootstrapped: bootstrapped ?? this.bootstrapped,
    bootstrapError: clearBootstrapError
        ? null
        : (bootstrapError ?? this.bootstrapError),
    release: release ?? this.release,
    codexes: codexes ?? this.codexes,
    media: media ?? this.media,
    about: about ?? this.about,
    activeBookId: activeBookId ?? this.activeBookId,
    loadedBooks: loadedBooks ?? this.loadedBooks,
    loadingBooks: loadingBooks ?? this.loadingBooks,
    bookErrors: bookErrors ?? this.bookErrors,
    artistStyles: artistStyles ?? this.artistStyles,
    loadingStyles: loadingStyles ?? this.loadingStyles,
    artistStrings: artistStrings ?? this.artistStrings,
    tagZhByBook: tagZhByBook ?? this.tagZhByBook,
    browseMode: browseMode ?? this.browseMode,
    activeSection: clearActiveSection
        ? null
        : (activeSection ?? this.activeSection),
    artistDivision: artistDivision ?? this.artistDivision,
    selectedPath: clearSelectedPath
        ? null
        : (selectedPath ?? this.selectedPath),
    expandedNodes: expandedNodes ?? this.expandedNodes,
    query: query ?? this.query,
    searchAllSite: searchAllSite ?? this.searchAllSite,
    updateBatch: clearUpdateBatch ? null : (updateBatch ?? this.updateBatch),
    onlyOriginal: onlyOriginal ?? this.onlyOriginal,
    onlyChars: onlyChars ?? this.onlyChars,
    viewStyle: viewStyle ?? this.viewStyle,
    allowNsfw: allowNsfw ?? this.allowNsfw,
    allowR18g: allowR18g ?? this.allowR18g,
    visibleLimit: visibleLimit ?? this.visibleLimit,
    siteSearchLoading: siteSearchLoading ?? this.siteSearchLoading,
    siteSearchLoadedBooks: siteSearchLoadedBooks ?? this.siteSearchLoadedBooks,
    siteSearchTotalBooks: siteSearchTotalBooks ?? this.siteSearchTotalBooks,
    filteredEntries: filteredEntries ?? this.filteredEntries,
    selectedKey: clearSelected ? null : (selectedKey ?? this.selectedKey),
    selectedEntry: clearSelected ? null : (selectedEntry ?? this.selectedEntry),
    activeMediaIndex: activeMediaIndex ?? this.activeMediaIndex,
    showOriginal: showOriginal ?? this.showOriginal,
    promptFormat: promptFormat ?? this.promptFormat,
    showTagZh: showTagZh ?? this.showTagZh,
    selectedTokenIndices: selectedTokenIndices ?? this.selectedTokenIndices,
    nearArtistsByIndex: nearArtistsByIndex ?? this.nearArtistsByIndex,
    loadingNearArtists: loadingNearArtists ?? this.loadingNearArtists,
    parsedOriginals: parsedOriginals ?? this.parsedOriginals,
    parsingOriginals: parsingOriginals ?? this.parsingOriginals,
    parseErrors: parseErrors ?? this.parseErrors,
    picking: picking ?? this.picking,
    pickedKeys: pickedKeys ?? this.pickedKeys,
    pickOnly: pickOnly ?? this.pickOnly,
    relayOpen: relayOpen ?? this.relayOpen,
    relayChannel: relayChannel ?? this.relayChannel,
    relayFormat: relayFormat ?? this.relayFormat,
    relayPool: relayPool ?? this.relayPool,
    relayPlans: relayPlans ?? this.relayPlans,
    activeRelayPlanId: activeRelayPlanId ?? this.activeRelayPlanId,
    favoriteSnapshots: favoriteSnapshots ?? this.favoriteSnapshots,
    collections: collections ?? this.collections,
    activeCollectionId: clearActiveCollection
        ? null
        : (activeCollectionId ?? this.activeCollectionId),
    recentEntries: recentEntries ?? this.recentEntries,
    recentQueries: recentQueries ?? this.recentQueries,
  );
}

final codexAtlasProvider =
    StateNotifierProvider<CodexAtlasNotifier, CodexAtlasState>(
      (ref) => CodexAtlasNotifier(ref.watch(codexAtlasRepositoryProvider)),
    );

class CodexAtlasNotifier extends StateNotifier<CodexAtlasState> {
  CodexAtlasNotifier(this.repository) : super(const CodexAtlasState()) {
    ready = _restorePersisted();
  }

  static const int _pageStep = 80;
  static const int _maxRecentEntries = 40;
  static const int _maxRecentQueries = 10;

  final CodexAtlasRepository repository;
  late final Future<void> ready;

  final Map<String, Map<String, CodexEntry>> _entryLookup = {};
  final Random _random = Random();
  CancelToken? _bootstrapCancel;
  int _bookGeneration = 0;
  int _siteSearchGeneration = 0;
  int _nearGeneration = 0;
  int _idSeq = 0;

  String _nextId(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}_${++_idSeq}';

  @override
  void dispose() {
    _bootstrapCancel?.cancel('Disposed');
    super.dispose();
  }

  // ============ 持久化读写 ============

  Future<void> _restorePersisted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      var next = state;

      final stateRaw = prefs.getString(StorageKeys.onlineGalleryCodexState);
      if (stateRaw != null && stateRaw.isNotEmpty) {
        try {
          final json = jsonDecode(stateRaw);
          if (json is Map) {
            final bookId = json['activeBookId']?.toString();
            final divName = json['artistDivision']?.toString();
            final viewName = json['viewStyle']?.toString();
            final fmtName = json['promptFormat']?.toString();
            next = next.copyWith(
              activeBookId: bookId != null && bookId.isNotEmpty ? bookId : null,
              artistDivision: CodexArtistDivision.values
                  .where((v) => v.name == divName)
                  .firstOrNull,
              viewStyle: CodexViewStyle.values
                  .where((v) => v.name == viewName)
                  .firstOrNull,
              allowNsfw: json['allowNsfw'] == true,
              allowR18g: json['allowR18g'] == true,
              promptFormat: CodexPromptFormat.values
                  .where(
                    (v) => v.name == fmtName && v != CodexPromptFormat.plain,
                  )
                  .firstOrNull,
              showTagZh: json['showTagZh'] == true,
            );
          }
        } catch (_) {}
      }

      final relayRaw = prefs.getString(StorageKeys.onlineGalleryCodexRelay);
      if (relayRaw != null && relayRaw.isNotEmpty) {
        try {
          final json = jsonDecode(relayRaw);
          if (json is Map) {
            final pool = [
              for (final raw in (json['pool'] as List? ?? const []))
                if (raw is Map)
                  CodexRelayPoolItem.fromJson(Map<String, dynamic>.from(raw)),
            ];
            final plans = [
              for (final raw in (json['plans'] as List? ?? const []))
                if (raw is Map)
                  CodexRelayPlan.fromJson(Map<String, dynamic>.from(raw)),
            ];
            final effectivePlans = plans.isNotEmpty
                ? plans
                : const [CodexRelayPlan(id: 'plan_1', name: 'Plan 1')];
            final activePlanId = json['activePlanId']?.toString();
            final channelName = json['channel']?.toString();
            final fmtName = json['format']?.toString();
            next = next.copyWith(
              relayOpen: json['relayOpen'] == true,
              relayChannel: CodexRelayChannel.values
                  .where((c) => c.name == channelName)
                  .firstOrNull,
              relayFormat: CodexPromptFormat.values
                  .where((f) => f.name == fmtName)
                  .firstOrNull,
              relayPool: List.unmodifiable(pool),
              relayPlans: List.unmodifiable(effectivePlans),
              activeRelayPlanId: effectivePlans.any((p) => p.id == activePlanId)
                  ? activePlanId
                  : effectivePlans.first.id,
            );
          }
        } catch (_) {}
      }

      final favRaw = prefs.getString(StorageKeys.onlineGalleryCodexFavorites);
      if (favRaw != null && favRaw.isNotEmpty) {
        try {
          final json = jsonDecode(favRaw);
          if (json is Map) {
            final snapshots = <String, CodexEntry>{};
            for (final raw in (json['snapshots'] as List? ?? const [])) {
              if (raw is Map) {
                final entry = CodexEntry.fromSnapshotJson(
                  Map<String, dynamic>.from(raw),
                );
                if (entry.id.isNotEmpty && entry.codexId.isNotEmpty) {
                  snapshots[entry.stableKey] = entry;
                }
              }
            }
            final collections = [
              for (final raw in (json['collections'] as List? ?? const []))
                if (raw is Map)
                  CodexFavoriteCollection.fromJson(
                    Map<String, dynamic>.from(raw),
                  ),
            ];
            next = next.copyWith(
              favoriteSnapshots: Map.unmodifiable(snapshots),
              collections: List.unmodifiable(collections),
            );
          }
        } catch (_) {}
      }

      final recentRaw = prefs.getString(StorageKeys.onlineGalleryCodexRecent);
      if (recentRaw != null && recentRaw.isNotEmpty) {
        try {
          final json = jsonDecode(recentRaw);
          if (json is Map) {
            final entries = [
              for (final raw in (json['entries'] as List? ?? const []))
                if (raw is Map)
                  CodexEntry.fromSnapshotJson(Map<String, dynamic>.from(raw)),
            ].take(_maxRecentEntries).toList();
            final queries = [
              for (final q in (json['queries'] as List? ?? const []))
                if (q != null && q.toString().trim().isNotEmpty)
                  q.toString().trim(),
            ].take(_maxRecentQueries).toList();
            next = next.copyWith(
              recentEntries: List.unmodifiable(entries),
              recentQueries: List.unmodifiable(queries),
            );
          }
        } catch (_) {}
      }

      state = next;
    } catch (e, stack) {
      AppLogger.w('Failed to restore Codex Atlas prefs: $e', 'CodexAtlas');
      AppLogger.d('$stack', 'CodexAtlas');
    }
  }

  void _persistPrefs() {
    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          StorageKeys.onlineGalleryCodexState,
          jsonEncode({
            'activeBookId': state.activeBookId,
            'artistDivision': state.artistDivision.name,
            'viewStyle': state.viewStyle.name,
            'allowNsfw': state.allowNsfw,
            'allowR18g': state.allowR18g,
            'promptFormat': state.promptFormat.name,
            'showTagZh': state.showTagZh,
          }),
        );
      } catch (_) {}
    }());
  }

  void _persistRelay() {
    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          StorageKeys.onlineGalleryCodexRelay,
          jsonEncode({
            'relayOpen': state.relayOpen,
            'channel': state.relayChannel.name,
            'format': state.relayFormat.name,
            'activePlanId': state.activeRelayPlanId,
            'pool': [for (final p in state.relayPool) p.toJson()],
            'plans': [for (final p in state.relayPlans) p.toJson()],
          }),
        );
      } catch (_) {}
    }());
  }

  void _persistFavorites() {
    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          StorageKeys.onlineGalleryCodexFavorites,
          jsonEncode({
            'snapshots': [
              for (final e in state.favoriteSnapshots.values)
                e.toSnapshotJson(),
            ],
            'collections': [for (final c in state.collections) c.toJson()],
          }),
        );
      } catch (_) {}
    }());
  }

  void _persistRecent() {
    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          StorageKeys.onlineGalleryCodexRecent,
          jsonEncode({
            'entries': [
              for (final e in state.recentEntries) e.toSnapshotJson(),
            ],
            'queries': state.recentQueries,
          }),
        );
      } catch (_) {}
    }());
  }

  // ============ 引导与书目加载 ============

  Future<void> ensureBootstrapped({bool forceRefresh = false}) async {
    await ready;
    if (!mounted) return;
    if (state.bootstrapped && !forceRefresh) {
      if (state.activeBook != null &&
          !state.loadedBooks.containsKey(state.activeBookId) &&
          !state.isActiveBookLoading) {
        unawaited(_loadBookFlow(state.activeBook!));
      }
      return;
    }
    if (state.bootstrapping && !forceRefresh) return;

    _bootstrapCancel?.cancel('Refreshing Codex Atlas');
    final cancel = CancelToken();
    _bootstrapCancel = cancel;

    state = state.copyWith(bootstrapping: true, clearBootstrapError: true);
    try {
      final boot = await repository.bootstrap(
        forceRefresh: forceRefresh,
        cancelToken: cancel,
      );
      if (!mounted || cancel.isCancelled) return;
      final previousRelease = state.release?.release;
      final releaseChanged =
          previousRelease != null && previousRelease != boot.release.release;
      if (releaseChanged) {
        _entryLookup.clear();
      }
      var targetId = state.activeBookId;
      final existing = boot.codexes.where((b) => b.id == targetId).firstOrNull;
      if (existing == null || (existing.nsfw && !state.allowNsfw)) {
        final fallback =
            boot.codexes
                .where(
                  (b) =>
                      b.id == CodexArtistStyleIndex.styleCodexId &&
                      (!b.nsfw || state.allowNsfw),
                )
                .firstOrNull ??
            boot.codexes.where((b) => !b.nsfw || state.allowNsfw).firstOrNull ??
            boot.codexes.firstOrNull;
        if (fallback != null) targetId = fallback.id;
      }

      state = state.copyWith(
        bootstrapping: false,
        bootstrapped: true,
        release: boot.release,
        codexes: boot.codexes,
        media: boot.media,
        about: boot.about,
        activeBookId: targetId,
        loadedBooks: releaseChanged ? const {} : null,
        bookErrors: releaseChanged ? const {} : null,
        nearArtistsByIndex: releaseChanged ? const {} : null,
      );

      final targetBook = state.bookMeta(targetId);
      if (targetBook != null) {
        unawaited(_loadBookFlow(targetBook));
      }
      if (state.showTagZh) {
        unawaited(_ensureTagZhLoaded(targetId));
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel || !mounted) return;
      state = state.copyWith(
        bootstrapping: false,
        bootstrapError: e.message ?? e.toString(),
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        bootstrapping: false,
        bootstrapError: e.toString(),
      );
    }
  }

  Future<void> refresh() => ensureBootstrapped(forceRefresh: true);

  Future<void> selectBook(String codexId) async {
    await ready;
    if (!mounted) return;
    final book = state.bookMeta(codexId);
    if (book == null) return;
    if (book.nsfw && !state.allowNsfw) return;

    state = state.copyWith(
      activeBookId: codexId,
      browseMode: CodexBrowseMode.browse,
      searchAllSite: false,
      clearActiveSection: true,
      clearSelectedPath: true,
      clearUpdateBatch: true,
      visibleLimit: _pageStep,
      clearSelected: true,
      activeMediaIndex: 0,
      showOriginal: false,
      selectedTokenIndices: const {},
      pickOnly: false,
    );
    _persistPrefs();
    _recomputeFiltered();
    await _loadBookFlow(book);
    if (state.showTagZh) {
      unawaited(_ensureTagZhLoaded(codexId));
    }
  }

  Future<void> _loadBookFlow(CodexBookMeta book) async {
    final existing = state.loadedBooks[book.id];
    final isV5 = book.id == CodexArtistStyleIndex.styleCodexId;
    if (isV5) {
      unawaited(_ensureV5AuxLoaded());
    } else if (book.id == 'artist_nai45_personal') {
      unawaited(_ensureArtistStringsLoaded());
    }
    if (existing != null && !existing.isOpeningPreview) {
      _recomputeFiltered();
      return;
    }

    final gen = ++_bookGeneration;
    final nextLoading = {...state.loadingBooks, book.id};
    final nextErrors = Map<String, String>.from(state.bookErrors)
      ..remove(book.id);
    state = state.copyWith(
      loadingBooks: Set.unmodifiable(nextLoading),
      bookErrors: Map.unmodifiable(nextErrors),
    );

    try {
      // 如果完整书不在本地缓存，先拉轻量 opening 预览秒开
      final cachedFull = await repository.hasCachedBook(book.id);
      if (!cachedFull && !book.isExternal) {
        try {
          final preview = await repository.loadOpeningPreview(book);
          if (mounted &&
              preview != null &&
              !state.loadedBooks.containsKey(book.id)) {
            _entryLookup[book.id] = preview.buildEntryMap();
            state = state.copyWith(
              loadedBooks: Map.unmodifiable({
                ...state.loadedBooks,
                book.id: preview,
              }),
            );
            _recomputeFiltered();
          }
        } catch (_) {}
      }

      final full = await repository.loadBook(book);
      if (!mounted) return;
      _entryLookup[book.id] = full.buildEntryMap();
      final updatedLoading = {...state.loadingBooks}..remove(book.id);
      var updatedSelected = state.selectedEntry;
      if (updatedSelected != null && updatedSelected.codexId == book.id) {
        updatedSelected =
            _entryLookup[book.id]?[updatedSelected.id] ?? updatedSelected;
      }
      state = state.copyWith(
        loadedBooks: Map.unmodifiable({...state.loadedBooks, book.id: full}),
        loadingBooks: Set.unmodifiable(updatedLoading),
        selectedEntry: updatedSelected,
      );
      _recomputeFiltered();
      if (gen == _bookGeneration &&
          state.selectedEntry == null &&
          state.filteredEntries.isNotEmpty) {
        // 默认不强抢焦点，用户点击即看；但若已有选中且是 V5，补拉相似画师
      } else if (state.selectedEntry != null &&
          state.selectedEntry!.codexId == CodexArtistStyleIndex.styleCodexId) {
        unawaited(_loadNearArtistsFor(state.selectedEntry!));
      }
    } catch (e) {
      if (!mounted) return;
      final updatedLoading = {...state.loadingBooks}..remove(book.id);
      state = state.copyWith(
        loadingBooks: Set.unmodifiable(updatedLoading),
        bookErrors: Map.unmodifiable({
          ...state.bookErrors,
          book.id: e.toString(),
        }),
      );
    }
  }

  Future<void> _ensureV5AuxLoaded() async {
    if (state.artistStyles == null && !state.loadingStyles) {
      state = state.copyWith(loadingStyles: true);
      try {
        final styles = await repository.loadArtistStyles();
        if (!mounted) return;
        state = state.copyWith(artistStyles: styles, loadingStyles: false);
        _recomputeFiltered();
        if (state.selectedEntry != null &&
            state.selectedEntry!.codexId ==
                CodexArtistStyleIndex.styleCodexId) {
          unawaited(_loadNearArtistsFor(state.selectedEntry!));
        }
      } catch (e) {
        AppLogger.w('Failed to load artist_styles.json: $e', 'CodexAtlas');
        if (mounted) state = state.copyWith(loadingStyles: false);
      }
    }
    await _ensureArtistStringsLoaded();
  }

  Future<void> _ensureArtistStringsLoaded() async {
    if (state.artistStrings == null) {
      try {
        final strings = await repository.loadArtistStrings();
        if (mounted) state = state.copyWith(artistStrings: strings);
      } catch (e) {
        AppLogger.w('Failed to load artist_strings.json: $e', 'CodexAtlas');
      }
    }
  }

  Future<void> _ensureTagZhLoaded(String codexId) async {
    if (state.tagZhByBook.containsKey(codexId)) return;
    try {
      final map = await repository.loadTagZh(codexId);
      if (!mounted) return;
      state = state.copyWith(
        tagZhByBook: Map.unmodifiable({...state.tagZhByBook, codexId: map}),
      );
    } catch (_) {}
  }

  // ============ 导航、筛选与搜索 ============

  void setBrowseMode(CodexBrowseMode mode) {
    final allSite = mode == CodexBrowseMode.siteSearch;
    state = state.copyWith(
      browseMode: mode,
      searchAllSite: allSite,
      visibleLimit: _pageStep,
      pickOnly: false,
    );
    _recomputeFiltered();
    if (allSite) {
      unawaited(_ensureAllUnlockedBooksLoaded());
    }
  }

  void setSection(String? section) {
    state = state.copyWith(
      browseMode: CodexBrowseMode.browse,
      searchAllSite: false,
      activeSection: section,
      clearActiveSection: section == null,
      clearSelectedPath: true,
      visibleLimit: _pageStep,
    );
    _recomputeFiltered();
  }

  void setArtistDivision(CodexArtistDivision division) {
    if (state.artistDivision == division) return;
    state = state.copyWith(
      artistDivision: division,
      clearSelectedPath: true,
      visibleLimit: _pageStep,
    );
    _persistPrefs();
    _recomputeFiltered();
  }

  void selectPath(String? pathKey) {
    final isStylePath =
        pathKey != null &&
        (pathKey.startsWith('parent:') || pathKey.startsWith('group:'));
    final isBandPath = pathKey != null && pathKey.startsWith('band:');
    var nextExpanded = state.expandedNodes;
    if (isStylePath &&
        pathKey.startsWith('group:') &&
        state.artistStyles != null) {
      final idx = int.tryParse(pathKey.substring(6));
      if (idx != null && idx >= 0 && idx < state.artistStyles!.groups.length) {
        final parentIdx = state.artistStyles!.groups[idx].parent;
        nextExpanded = Set.unmodifiable({
          ...state.expandedNodes,
          'parent:$parentIdx',
        });
      }
    }
    state = state.copyWith(
      browseMode: CodexBrowseMode.browse,
      searchAllSite: false,
      activeBookId: isStylePath || isBandPath
          ? CodexArtistStyleIndex.styleCodexId
          : null,
      clearActiveSection: isStylePath || isBandPath,
      artistDivision: isStylePath
          ? CodexArtistDivision.style
          : (isBandPath ? CodexArtistDivision.post : null),
      selectedPath: pathKey,
      clearSelectedPath: pathKey == null,
      expandedNodes: nextExpanded,
      visibleLimit: _pageStep,
    );
    _recomputeFiltered();
  }

  void toggleExpandedNode(String nodeKey) {
    final next = {...state.expandedNodes};
    if (!next.remove(nodeKey)) next.add(nodeKey);
    state = state.copyWith(expandedNodes: Set.unmodifiable(next));
  }

  void setQuery(String query, {bool recordHistory = false}) {
    final trimmed = query.trim();
    var recentQueries = state.recentQueries;
    if (recordHistory && trimmed.isNotEmpty) {
      recentQueries = List.unmodifiable(
        [
          trimmed,
          ...state.recentQueries.where((q) => q != trimmed),
        ].take(_maxRecentQueries),
      );
    }
    state = state.copyWith(
      query: query,
      visibleLimit: _pageStep,
      recentQueries: recentQueries,
    );
    if (recordHistory && trimmed.isNotEmpty) _persistRecent();
    _recomputeFiltered();
    if (state.searchAllSite || state.browseMode == CodexBrowseMode.siteSearch) {
      unawaited(_ensureAllUnlockedBooksLoaded());
    }
  }

  void setSearchAllSite(bool value) {
    final nextMode = value
        ? CodexBrowseMode.siteSearch
        : (state.browseMode == CodexBrowseMode.siteSearch
              ? CodexBrowseMode.browse
              : state.browseMode);
    state = state.copyWith(
      searchAllSite: value,
      browseMode: nextMode,
      visibleLimit: _pageStep,
    );
    _recomputeFiltered();
    if (value) {
      unawaited(_ensureAllUnlockedBooksLoaded());
    }
  }

  void setUpdateBatch(String? batchId) {
    state = state.copyWith(
      updateBatch: batchId,
      clearUpdateBatch: batchId == null,
      visibleLimit: _pageStep,
    );
    _recomputeFiltered();
  }

  void setOnlyOriginal(bool value) {
    if (state.onlyOriginal == value) return;
    state = state.copyWith(onlyOriginal: value, visibleLimit: _pageStep);
    _recomputeFiltered();
  }

  void setOnlyChars(bool value) {
    if (state.onlyChars == value) return;
    state = state.copyWith(onlyChars: value, visibleLimit: _pageStep);
    _recomputeFiltered();
  }

  void setViewStyle(CodexViewStyle style) {
    if (state.viewStyle == style) return;
    state = state.copyWith(viewStyle: style);
    _persistPrefs();
  }

  void setAllowNsfw(bool value) {
    if (state.allowNsfw == value) return;
    var nextR18g = state.allowR18g;
    if (!value) nextR18g = false;
    state = state.copyWith(
      allowNsfw: value,
      allowR18g: nextR18g,
      visibleLimit: _pageStep,
    );
    _persistPrefs();
    // 如果当前所在书是 NSFW 且刚关闭了开关，自动切回安全书
    final book = state.activeBook;
    if (!value && book != null && book.nsfw) {
      final safe = state.codexes.where((b) => !b.nsfw).firstOrNull;
      if (safe != null) {
        unawaited(selectBook(safe.id));
        return;
      }
    }
    _recomputeFiltered();
  }

  void setAllowR18g(bool value) {
    if (state.allowR18g == value) return;
    state = state.copyWith(
      allowR18g: value,
      allowNsfw: value ? true : state.allowNsfw,
      visibleLimit: _pageStep,
    );
    _persistPrefs();
    _recomputeFiltered();
  }

  void clearFilters() {
    state = state.copyWith(
      query: '',
      clearSelectedPath: true,
      clearActiveSection: true,
      clearUpdateBatch: true,
      onlyOriginal: false,
      onlyChars: false,
      pickOnly: false,
      visibleLimit: _pageStep,
    );
    _recomputeFiltered();
  }

  void loadMoreVisible() {
    if (!state.hasMoreVisible) return;
    state = state.copyWith(visibleLimit: state.visibleLimit + _pageStep);
  }

  Future<void> _ensureAllUnlockedBooksLoaded() async {
    final targets = state.codexes
        .where((b) => !b.nsfw || state.allowNsfw)
        .toList(growable: false);
    if (targets.isEmpty) return;
    final pending = targets
        .where(
          (b) =>
              state.loadedBooks[b.id] == null ||
              state.loadedBooks[b.id]!.isOpeningPreview,
        )
        .toList(growable: false);
    if (pending.isEmpty) {
      state = state.copyWith(
        siteSearchLoading: false,
        siteSearchLoadedBooks: targets.length,
        siteSearchTotalBooks: targets.length,
      );
      return;
    }

    final gen = ++_siteSearchGeneration;
    var loadedCount = targets.length - pending.length;
    state = state.copyWith(
      siteSearchLoading: true,
      siteSearchLoadedBooks: loadedCount,
      siteSearchTotalBooks: targets.length,
    );

    const batchSize = 3;
    for (var i = 0; i < pending.length; i += batchSize) {
      if (!mounted || gen != _siteSearchGeneration) return;
      final batch = pending.skip(i).take(batchSize).toList();
      await Future.wait(
        batch.map((book) async {
          try {
            final data = await repository.loadBook(book);
            if (!mounted || gen != _siteSearchGeneration) return;
            _entryLookup[book.id] = data.buildEntryMap();
            state = state.copyWith(
              loadedBooks: Map.unmodifiable({
                ...state.loadedBooks,
                book.id: data,
              }),
            );
          } catch (_) {}
          loadedCount++;
        }),
      );
      if (!mounted || gen != _siteSearchGeneration) return;
      state = state.copyWith(siteSearchLoadedBooks: loadedCount);
      _recomputeFiltered();
    }
    if (mounted && gen == _siteSearchGeneration) {
      state = state.copyWith(siteSearchLoading: false);
      _recomputeFiltered();
    }
  }

  // ============ 选中、多样本、相似画师、原图解析 ============

  void selectEntry(CodexEntry entry, {bool recordRecent = true}) {
    final resolved = _entryLookup[entry.codexId]?[entry.id] ?? entry;
    var recent = state.recentEntries;
    if (recordRecent) {
      recent = List.unmodifiable(
        [
          resolved,
          ...state.recentEntries.where(
            (e) => e.stableKey != resolved.stableKey,
          ),
        ].take(_maxRecentEntries),
      );
    }
    state = state.copyWith(
      selectedKey: resolved.stableKey,
      selectedEntry: resolved,
      activeMediaIndex: 0,
      showOriginal: false,
      selectedTokenIndices: const {},
      recentEntries: recent,
    );
    if (recordRecent) _persistRecent();
    if (state.showTagZh) {
      unawaited(_ensureTagZhLoaded(resolved.codexId));
    }
    if (resolved.codexId == CodexArtistStyleIndex.styleCodexId) {
      unawaited(_loadNearArtistsFor(resolved));
    }
  }

  void clearSelection() {
    state = state.copyWith(
      clearSelected: true,
      activeMediaIndex: 0,
      showOriginal: false,
      selectedTokenIndices: const {},
    );
  }

  void selectMediaIndex(int index) {
    state = state.copyWith(
      activeMediaIndex: index,
      showOriginal: false,
      selectedTokenIndices: const {},
    );
  }

  void setShowOriginal(bool value) {
    state = state.copyWith(showOriginal: value);
  }

  void setPromptFormat(CodexPromptFormat format) {
    if (format == CodexPromptFormat.plain) return;
    state = state.copyWith(promptFormat: format);
    _persistPrefs();
  }

  void setShowTagZh(bool value) {
    if (state.showTagZh == value) return;
    state = state.copyWith(showTagZh: value);
    _persistPrefs();
    if (value) {
      unawaited(_ensureTagZhLoaded(state.activeBookId));
      final sel = state.selectedEntry;
      if (sel != null && sel.codexId != state.activeBookId) {
        unawaited(_ensureTagZhLoaded(sel.codexId));
      }
    }
  }

  void togglePromptToken(int index) {
    final next = {...state.selectedTokenIndices};
    if (!next.remove(index)) next.add(index);
    state = state.copyWith(selectedTokenIndices: Set.unmodifiable(next));
  }

  void clearPromptTokens() {
    if (state.selectedTokenIndices.isEmpty) return;
    state = state.copyWith(selectedTokenIndices: const {});
  }

  static const List<String> _specimenSourceOrder = [
    '花枝鱼',
    'AgIzT',
    '九七',
    '雨燕',
    'nax.moe',
    'MayRain',
    'wwuumm',
  ];

  static int _specimenRank(String label) {
    final clean = label.replaceAll(RegExp(r'\(.*?\)|（.*?）'), '').trim();
    final idx = _specimenSourceOrder.indexWhere(
      (s) => s.toLowerCase() == clean.toLowerCase(),
    );
    return idx >= 0 ? idx : _specimenSourceOrder.length;
  }

  CodexEntry? lookupEntry(String codexId, String entryId) =>
      _entryLookup[codexId]?[entryId];

  /// 同画师多套画风样本（仅 V5 单画师词典生效，按原站来源顺序排布）。
  List<CodexSpecimen> specimensFor(CodexEntry entry) {
    if (entry.codexId != CodexArtistStyleIndex.styleCodexId) return const [];
    final styles = state.artistStyles;
    final map = _entryLookup[entry.codexId];
    if (styles == null || map == null) return const [];
    final record = styles.artistForEntry(entry.id);
    if (record == null) return const [];
    final book = state.bookMeta(entry.codexId);
    final out = <CodexSpecimen>[];
    final seen = <String>{};
    for (final id in record.allEntryIds) {
      if (!seen.add(id)) continue;
      final e = map[id];
      if (e == null) continue;
      final label = e.path.length > 1
          ? e.path[1]
          : (e.path.isNotEmpty ? e.path.first : e.id);
      out.add(
        CodexSpecimen(
          entry: e,
          sourceLabel: label,
          hasOriginal: e.allowsOriginal(book),
        ),
      );
    }
    out.sort(
      (a, b) =>
          _specimenRank(a.sourceLabel).compareTo(_specimenRank(b.sourceLabel)),
    );
    return out;
  }

  /// 反查：有哪些画风串用到了这位画师。
  List<CodexArtistStringRef> artistStringsFor(CodexEntry entry) {
    final index = state.artistStrings;
    if (index == null) return const [];
    return index.lookupForTags(
      entry.tags,
      v45: entry.codexId == 'artist_nai45_personal',
    );
  }

  /// 常用权重中位数与出场画风串总数。
  CodexArtistWeightStats? artistWeightStatsFor(CodexEntry entry) {
    final index = state.artistStrings;
    if (index == null) return null;
    return index.statsForTags(
      entry.tags,
      v45: entry.codexId == 'artist_nai45_personal',
    );
  }

  /// Kaloscope 3.0 相似画风画师（已缓存则同步返回）。
  List<CodexNearArtist> nearArtistsFor(CodexEntry entry) {
    if (entry.codexId != CodexArtistStyleIndex.styleCodexId) return const [];
    final record = state.artistStyles?.artistForEntry(entry.id);
    if (record == null) return const [];
    return state.nearArtistsByIndex[record.index] ?? const [];
  }

  Future<void> _loadNearArtistsFor(CodexEntry entry) async {
    final styles = state.artistStyles;
    final map = _entryLookup[CodexArtistStyleIndex.styleCodexId];
    if (styles == null || map == null) return;
    final record = styles.artistForEntry(entry.id);
    if (record == null) return;
    if (state.nearArtistsByIndex.containsKey(record.index)) return;

    final gen = ++_nearGeneration;
    state = state.copyWith(loadingNearArtists: true);
    try {
      final near = await repository.loadNearArtists(
        record.index,
        v5EntryMap: map,
      );
      if (!mounted || gen != _nearGeneration) return;
      state = state.copyWith(
        loadingNearArtists: false,
        nearArtistsByIndex: Map.unmodifiable({
          ...state.nearArtistsByIndex,
          record.index: near,
        }),
      );
    } catch (_) {
      if (mounted && gen == _nearGeneration) {
        state = state.copyWith(loadingNearArtists: false);
      }
    }
  }

  /// 跨书或同书跳转到指定词条（供相似画师、用过 TA 的画风串、最近浏览使用）。
  Future<bool> jumpToEntry(String codexId, String entryId) async {
    final book = state.bookMeta(codexId);
    if (book == null) return false;
    if (book.nsfw && !state.allowNsfw) return false;
    if (state.loadedBooks[codexId] == null ||
        state.loadedBooks[codexId]!.isOpeningPreview) {
      await _loadBookFlow(book);
    }
    if (!mounted) return false;
    final target = _entryLookup[codexId]?[entryId];
    if (target == null) return false;
    if (state.activeBookId != codexId ||
        state.browseMode != CodexBrowseMode.browse) {
      state = state.copyWith(
        activeBookId: codexId,
        browseMode: CodexBrowseMode.browse,
        searchAllSite: false,
        clearActiveSection: true,
        clearSelectedPath: true,
        clearUpdateBatch: true,
        query: '',
        visibleLimit: _pageStep,
      );
      _persistPrefs();
      _recomputeFiltered();
    }
    selectEntry(target);
    return true;
  }

  /// 随机漫游：从当前筛选列表（或当前法典）随机挑一张并选中。
  CodexEntry? randomExplore() {
    final pool = state.filteredEntries.isNotEmpty
        ? state.filteredEntries
        : (state.activeBookData?.entries
                  .where(
                    (e) =>
                        (state.allowNsfw || !e.isNsfw) &&
                        (state.allowR18g || !e.isR18g),
                  )
                  .toList() ??
              const <CodexEntry>[]);
    if (pool.isEmpty) return null;
    final picked = pool[_random.nextInt(pool.length)];
    selectEntry(picked);
    return picked;
  }

  /// 按需拉取 PNG 原图并解析 NAI 生成参数。
  Future<NaiImageMetadata?> parseOriginalMetadata(
    CodexEntry entry, {
    int mediaIndex = 0,
  }) async {
    final key = state.parseKeyFor(entry.stableKey, mediaIndex);
    if (state.parsedOriginals.containsKey(key)) {
      return state.parsedOriginals[key];
    }
    if (state.parsingOriginals.contains(key)) return null;

    final nextParsing = {...state.parsingOriginals, key};
    final nextErrors = Map<String, String>.from(state.parseErrors)..remove(key);
    state = state.copyWith(
      parsingOriginals: Set.unmodifiable(nextParsing),
      parseErrors: Map.unmodifiable(nextErrors),
    );
    try {
      final meta = await repository.parseOriginalMetadata(
        entry,
        mediaIndex: mediaIndex,
        book: state.bookMeta(entry.codexId),
      );
      if (!mounted) return meta;
      final done = {...state.parsingOriginals}..remove(key);
      state = state.copyWith(
        parsingOriginals: Set.unmodifiable(done),
        parsedOriginals: Map.unmodifiable({
          ...state.parsedOriginals,
          key: meta,
        }),
      );
      return meta;
    } catch (e) {
      if (!mounted) return null;
      final done = {...state.parsingOriginals}..remove(key);
      state = state.copyWith(
        parsingOriginals: Set.unmodifiable(done),
        parseErrors: Map.unmodifiable({
          ...state.parseErrors,
          key: e.toString(),
        }),
      );
      return null;
    }
  }

  // ============ 挑画师（有序多选） ============

  void setPicking(bool value) {
    state = state.copyWith(
      picking: value,
      pickedKeys: value ? state.pickedKeys : const [],
      pickOnly: value ? state.pickOnly : false,
    );
    _recomputeFiltered();
  }

  void togglePickKey(String stableKey) {
    final next = state.pickedKeys.toSet();
    if (!next.remove(stableKey)) next.add(stableKey);
    _updatePickedKeys(next);
  }

  void addPickedKeys(Iterable<String> keys) =>
      _updatePickedKeys({...state.pickedKeys, ...keys});

  void _updatePickedKeys(Set<String> keys) {
    state = state.copyWith(picking: true, pickedKeys: List.unmodifiable(keys));
    if (state.pickOnly) _recomputeFiltered();
  }

  void setPickOnly(bool value) {
    if (state.pickOnly == value) return;
    state = state.copyWith(pickOnly: value, visibleLimit: _pageStep);
    _recomputeFiltered();
  }

  void clearPicked() {
    state = state.copyWith(pickedKeys: const [], pickOnly: false);
    _recomputeFiltered();
  }

  List<CodexEntry> resolveEntriesByKeys(Iterable<String> stableKeys) {
    final out = <CodexEntry>[];
    for (final key in stableKeys) {
      final entry = findEntryByStableKey(key);
      if (entry != null) out.add(entry);
    }
    return out;
  }

  CodexEntry? findEntryByStableKey(String stableKey) {
    final sep = stableKey.indexOf('::');
    if (sep > 0) {
      final cid = stableKey.substring(0, sep);
      final eid = stableKey.substring(sep + 2);
      final loaded = _entryLookup[cid]?[eid];
      if (loaded != null) return loaded;
    }
    if (state.selectedEntry?.stableKey == stableKey) return state.selectedEntry;
    if (state.favoriteSnapshots[stableKey] case final fav?) return fav;
    return state.recentEntries
        .where((e) => e.stableKey == stableKey)
        .firstOrNull;
  }

  // ============ Tag 中转站（拼串工作台） ============

  void setRelayOpen(bool open) {
    if (state.relayOpen == open) return;
    state = state.copyWith(relayOpen: open);
    _persistRelay();
  }

  void setRelayChannel(CodexRelayChannel channel) {
    if (state.relayChannel == channel) return;
    state = state.copyWith(relayChannel: channel);
    _persistRelay();
  }

  void setRelayFormat(CodexPromptFormat format) {
    if (state.relayFormat == format) return;
    state = state.copyWith(relayFormat: format);
    _persistRelay();
  }

  void addEntryToRelay(
    CodexEntry entry, {
    bool alsoAddToPlan = false,
    bool openDock = true,
    String? customPrompt,
    String? customLabel,
  }) {
    final prompt = (customPrompt ?? entry.tags).trim();
    if (prompt.isEmpty) return;
    final book = state.bookMeta(entry.codexId);
    final thumbUrl = entry.image.isNotEmpty
        ? repository.imageUrl(
            entry.effectiveAssetCodexId,
            entry.image,
            assetRev: entry.assetRev,
            book: book,
          )
        : '';
    final item = CodexRelayPoolItem(
      id: '${entry.stableKey}::${prompt.hashCode}',
      codexId: entry.codexId,
      title: (customLabel ?? entry.title).trim().isNotEmpty
          ? (customLabel ?? entry.title).trim()
          : prompt,
      prompt: prompt,
      negative: entry.negative,
      thumbUrl: thumbUrl,
    );
    final pool = [
      item,
      ...state.relayPool.where((p) => p.prompt != item.prompt),
    ];
    state = state.copyWith(
      relayOpen: openDock ? true : state.relayOpen,
      relayPool: List.unmodifiable(pool),
    );
    if (alsoAddToPlan) {
      addPoolItemToPlan(item);
    } else {
      _persistRelay();
    }
  }

  void removeFromRelayPool(String itemId) {
    state = state.copyWith(
      relayPool: List.unmodifiable(
        state.relayPool.where((item) => item.id != itemId),
      ),
    );
    _persistRelay();
  }

  void clearRelayPool() {
    state = state.copyWith(relayPool: const []);
    _persistRelay();
  }

  void addPoolItemToPlan(
    CodexRelayPoolItem item, {
    CodexRelayChannel? channel,
  }) {
    final targetChannel = channel ?? state.relayChannel;
    final rawText =
        targetChannel == CodexRelayChannel.negative &&
            item.negative.trim().isNotEmpty
        ? item.negative.trim()
        : item.prompt.trim();
    if (rawText.isEmpty) return;
    final block = CodexRelayBlock(
      id: _nextId('blk'),
      label: item.title,
      tag: rawText,
      weight: 1.0,
    );
    _updateActivePlan((plan) {
      return targetChannel == CodexRelayChannel.positive
          ? plan.copyWith(
              positive: List.unmodifiable([...plan.positive, block]),
            )
          : plan.copyWith(
              negative: List.unmodifiable([...plan.negative, block]),
            );
    });
  }

  int addPickedToRelay() {
    final entries = resolveEntriesByKeys(state.pickedKeys);
    if (entries.isEmpty) return 0;
    var added = 0;
    for (final entry in entries) {
      if (entry.tags.trim().isEmpty) continue;
      addEntryToRelay(entry, alsoAddToPlan: true, openDock: true);
      added++;
    }
    return added;
  }

  void addRawTokensToRelay(List<String> tokens, {CodexRelayChannel? channel}) {
    final targetChannel = channel ?? state.relayChannel;
    final clean = tokens
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    if (clean.isEmpty) return;
    _updateActivePlan((plan) {
      final blocks = [
        for (final t in clean)
          CodexRelayBlock(id: _nextId('blk'), label: t, tag: t, weight: 1.0),
      ];
      return targetChannel == CodexRelayChannel.positive
          ? plan.copyWith(
              positive: List.unmodifiable([...plan.positive, ...blocks]),
            )
          : plan.copyWith(
              negative: List.unmodifiable([...plan.negative, ...blocks]),
            );
    }, openDock: true);
  }

  void stepRelayBlockWeight(String blockId, double delta) {
    _updateActivePlan((plan) {
      List<CodexRelayBlock> update(List<CodexRelayBlock> list) => [
        for (final b in list)
          if (b.id == blockId)
            b.copyWith(
              weight: (((b.weight + delta).clamp(-2.0, 5.0)) * 20).round() / 20,
            )
          else
            b,
      ];
      return state.relayChannel == CodexRelayChannel.positive
          ? plan.copyWith(positive: List.unmodifiable(update(plan.positive)))
          : plan.copyWith(negative: List.unmodifiable(update(plan.negative)));
    });
  }

  void moveRelayBlock(String blockId, int delta) {
    _updateActivePlan((plan) {
      List<CodexRelayBlock> reorder(List<CodexRelayBlock> list) {
        final copy = List<CodexRelayBlock>.from(list);
        final idx = copy.indexWhere((b) => b.id == blockId);
        if (idx < 0) return list;
        final nextIdx = (idx + delta).clamp(0, copy.length - 1);
        if (nextIdx == idx) return list;
        final item = copy.removeAt(idx);
        copy.insert(nextIdx, item);
        return copy;
      }

      return state.relayChannel == CodexRelayChannel.positive
          ? plan.copyWith(positive: List.unmodifiable(reorder(plan.positive)))
          : plan.copyWith(negative: List.unmodifiable(reorder(plan.negative)));
    });
  }

  void removeRelayBlock(String blockId) {
    _updateActivePlan((plan) {
      return state.relayChannel == CodexRelayChannel.positive
          ? plan.copyWith(
              positive: List.unmodifiable(
                plan.positive.where((b) => b.id != blockId),
              ),
            )
          : plan.copyWith(
              negative: List.unmodifiable(
                plan.negative.where((b) => b.id != blockId),
              ),
            );
    });
  }

  void deduplicateRelayChannel() {
    _updateActivePlan((plan) {
      List<CodexRelayBlock> dedup(List<CodexRelayBlock> list) {
        final seen = <String>{};
        return [
          for (final b in list)
            if (seen.add(b.tag.trim().toLowerCase())) b,
        ];
      }

      return state.relayChannel == CodexRelayChannel.positive
          ? plan.copyWith(positive: List.unmodifiable(dedup(plan.positive)))
          : plan.copyWith(negative: List.unmodifiable(dedup(plan.negative)));
    });
  }

  void clearRelayChannel() {
    _updateActivePlan((plan) {
      return state.relayChannel == CodexRelayChannel.positive
          ? plan.copyWith(positive: const [])
          : plan.copyWith(negative: const []);
    });
  }

  void createRelayPlan(String name) {
    final clean = name.trim();
    if (clean.isEmpty) return;
    final plan = CodexRelayPlan(id: _nextId('plan'), name: clean);
    state = state.copyWith(
      relayPlans: List.unmodifiable([...state.relayPlans, plan]),
      activeRelayPlanId: plan.id,
      relayOpen: true,
    );
    _persistRelay();
  }

  void renameRelayPlan(String id, String name) {
    final clean = name.trim();
    if (clean.isEmpty) return;
    state = state.copyWith(
      relayPlans: List.unmodifiable([
        for (final p in state.relayPlans)
          p.id == id ? p.copyWith(name: clean) : p,
      ]),
    );
    _persistRelay();
  }

  void deleteRelayPlan(String id) {
    if (state.relayPlans.length <= 1) return;
    final next = state.relayPlans.where((p) => p.id != id).toList();
    state = state.copyWith(
      relayPlans: List.unmodifiable(next),
      activeRelayPlanId: state.activeRelayPlanId == id
          ? next.first.id
          : state.activeRelayPlanId,
    );
    _persistRelay();
  }

  void selectRelayPlan(String id) {
    if (!state.relayPlans.any((p) => p.id == id)) return;
    state = state.copyWith(activeRelayPlanId: id);
    _persistRelay();
  }

  void _updateActivePlan(
    CodexRelayPlan Function(CodexRelayPlan) transform, {
    bool openDock = false,
  }) {
    final current = state.activeRelayPlan;
    final updated = transform(current);
    final plans = [
      for (final p in state.relayPlans) p.id == current.id ? updated : p,
    ];
    state = state.copyWith(
      relayPlans: List.unmodifiable(plans),
      relayOpen: openDock ? true : state.relayOpen,
    );
    _persistRelay();
  }

  // ============ 收藏夹、合集与 JSON 导入导出 ============

  void toggleFavorite(CodexEntry entry) {
    final key = entry.stableKey;
    final next = Map<String, CodexEntry>.from(state.favoriteSnapshots);
    var nextCols = state.collections;
    if (next.containsKey(key)) {
      next.remove(key);
      nextCols = List.unmodifiable([
        for (final col in state.collections)
          col.keys.contains(key)
              ? col.copyWith(keys: Set.unmodifiable({...col.keys}..remove(key)))
              : col,
      ]);
    } else {
      final ordered = <String, CodexEntry>{key: entry, ...next};
      next
        ..clear()
        ..addAll(ordered);
    }
    state = state.copyWith(
      favoriteSnapshots: Map.unmodifiable(next),
      collections: nextCols,
    );
    _persistFavorites();
    if (state.browseMode == CodexBrowseMode.favorites) {
      _recomputeFiltered();
    }
  }

  void favoriteKeys(
    List<String> stableKeys, {
    String? collectionId,
    String? newCollectionName,
  }) {
    String? targetCol = collectionId;
    var nextCols = List<CodexFavoriteCollection>.from(state.collections);
    if (newCollectionName != null && newCollectionName.trim().isNotEmpty) {
      final created = CodexFavoriteCollection(
        id: _nextId('col'),
        name: newCollectionName.trim(),
      );
      nextCols.add(created);
      targetCol = created.id;
    }

    final nextFavs = Map<String, CodexEntry>.from(state.favoriteSnapshots);
    for (final key in stableKeys) {
      final entry = findEntryByStableKey(key);
      if (entry != null && !nextFavs.containsKey(key)) {
        nextFavs[key] = entry;
      }
    }
    if (targetCol != null && targetCol.isNotEmpty) {
      nextCols = [
        for (final col in nextCols)
          col.id == targetCol
              ? col.copyWith(
                  keys: Set.unmodifiable({...col.keys, ...stableKeys}),
                )
              : col,
      ];
    }
    state = state.copyWith(
      favoriteSnapshots: Map.unmodifiable(nextFavs),
      collections: List.unmodifiable(nextCols),
    );
    _persistFavorites();
    if (state.browseMode == CodexBrowseMode.favorites) {
      _recomputeFiltered();
    }
  }

  void selectCollection(String? collectionId) {
    state = state.copyWith(
      browseMode: CodexBrowseMode.favorites,
      searchAllSite: false,
      activeCollectionId: collectionId,
      clearActiveCollection: collectionId == null,
      visibleLimit: _pageStep,
    );
    _recomputeFiltered();
  }

  String createCollection(String name) {
    final clean = name.trim();
    if (clean.isEmpty) return '';
    final col = CodexFavoriteCollection(id: _nextId('col'), name: clean);
    state = state.copyWith(
      collections: List.unmodifiable([...state.collections, col]),
    );
    _persistFavorites();
    return col.id;
  }

  void renameCollection(String id, String name) {
    final clean = name.trim();
    if (clean.isEmpty) return;
    state = state.copyWith(
      collections: List.unmodifiable([
        for (final c in state.collections)
          c.id == id ? c.copyWith(name: clean) : c,
      ]),
    );
    _persistFavorites();
  }

  void deleteCollection(String id) {
    state = state.copyWith(
      collections: List.unmodifiable(
        state.collections.where((c) => c.id != id),
      ),
      clearActiveCollection: state.activeCollectionId == id,
    );
    _persistFavorites();
    if (state.browseMode == CodexBrowseMode.favorites) {
      _recomputeFiltered();
    }
  }

  void clearRecentEntries() {
    state = state.copyWith(recentEntries: const []);
    _persistRecent();
    if (state.browseMode == CodexBrowseMode.recent) {
      _recomputeFiltered();
    }
  }

  /// 导出收藏（同时保留原站 `favorites: {codexId: [ids]}` 结构与完整快照，支持跨设备恢复）。
  String exportFavoritesJson() {
    final byBook = <String, List<String>>{};
    for (final entry in state.favoriteSnapshots.values) {
      byBook.putIfAbsent(entry.codexId, () => []).add(entry.id);
    }
    return const JsonEncoder.withIndent('  ').convert({
      'schema': 'wof-codex-atlas-favorites-v1',
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'favorites': byBook,
      'collections': [for (final c in state.collections) c.toJson()],
      'snapshots': [
        for (final e in state.favoriteSnapshots.values) e.toSnapshotJson(),
      ],
    });
  }

  /// 导入收藏 JSON（兼容本启动器导出与 quicktagcloud 原站备份格式）。
  Future<CodexImportResult> importFavoritesJson(String rawJson) async {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) {
      throw const FormatException('Favorites JSON must be an object');
    }
    final map = Map<String, dynamic>.from(decoded);
    final nextFavs = Map<String, CodexEntry>.from(state.favoriteSnapshots);
    final nextCols = List<CodexFavoriteCollection>.from(state.collections);
    var addedFavs = 0;
    var addedCols = 0;
    var unresolved = 0;

    // 1. 优先读完整快照
    if (map['snapshots'] is List) {
      for (final raw in map['snapshots'] as List) {
        if (raw is! Map) continue;
        final entry = CodexEntry.fromSnapshotJson(
          Map<String, dynamic>.from(raw),
        );
        if (entry.id.isEmpty || entry.codexId.isEmpty) continue;
        if (!nextFavs.containsKey(entry.stableKey)) {
          nextFavs[entry.stableKey] = entry;
          addedFavs++;
        }
      }
    }

    // 2. 兼容 {favorites: {codexId: [entryId, ...]}} 或顶层 {codexId: [entryId, ...]}
    final favMap = map['favorites'] is Map
        ? Map<String, dynamic>.from(map['favorites'] as Map)
        : map;
    for (final item in favMap.entries) {
      if (item.value is! List) continue;
      final codexId = item.key;
      if (codexId == 'snapshots' || codexId == 'collections') continue;
      final ids = [
        for (final rawId in item.value as List)
          if (rawId != null && rawId.toString().trim().isNotEmpty)
            rawId.toString().trim(),
      ];
      if (ids.isEmpty) continue;
      final missing = ids
          .where((id) => !nextFavs.containsKey('$codexId::$id'))
          .toList();
      if (missing.isEmpty) continue;
      final book = state.bookMeta(codexId);
      if (book != null &&
          (_entryLookup[codexId] == null ||
              (state.loadedBooks[codexId]?.isOpeningPreview ?? true))) {
        try {
          final loaded = await repository.loadBook(book);
          if (mounted) {
            _entryLookup[codexId] = loaded.buildEntryMap();
            state = state.copyWith(
              loadedBooks: Map.unmodifiable({
                ...state.loadedBooks,
                codexId: loaded,
              }),
            );
          }
        } catch (_) {}
      }
      final lookup = _entryLookup[codexId];
      for (final id in missing) {
        final found = lookup?[id];
        if (found != null) {
          nextFavs[found.stableKey] = found;
          addedFavs++;
        } else {
          unresolved++;
        }
      }
    }

    // 3. 合并合集：同 ID 收藏集按并集规则保留既有顺序并补入新增成员。
    if (map['collections'] is List) {
      final indexById = {
        for (var i = 0; i < nextCols.length; i++) nextCols[i].id: i,
      };
      for (final raw in map['collections'] as List) {
        if (raw is! Map) continue;
        final col = CodexFavoriteCollection.fromJson(
          Map<String, dynamic>.from(raw),
        );
        if (col.name.isEmpty) continue;
        final existingIndex = indexById[col.id];
        if (existingIndex == null) {
          indexById[col.id] = nextCols.length;
          nextCols.add(col);
          addedCols++;
        } else {
          final existing = nextCols[existingIndex];
          final mergedKeys = {...existing.keys, ...col.keys};
          if (mergedKeys.length > existing.keys.length) {
            nextCols[existingIndex] = existing.copyWith(keys: mergedKeys);
          }
        }
      }
    }

    if (mounted) {
      state = state.copyWith(
        favoriteSnapshots: Map.unmodifiable(nextFavs),
        collections: List.unmodifiable(nextCols),
      );
      _persistFavorites();
      if (state.browseMode == CodexBrowseMode.favorites) {
        _recomputeFiltered();
      }
    }
    return CodexImportResult(
      addedFavorites: addedFavs,
      addedCollections: addedCols,
      unresolvedCount: unresolved,
    );
  }

  // ============ 核心过滤与排序引擎 ============

  void _recomputeFiltered() {
    final s = state;
    final favKeys = s.favoriteSnapshots.keys.toSet();
    final pickedSet = s.pickedKeys.toSet();
    final query = s.query.trim();
    final out = <CodexEntry>[];

    bool passesCommon(
      CodexEntry entry,
      CodexBookMeta? book, {
      String extraPath = '',
    }) {
      if (!s.allowNsfw && entry.isNsfw) return false;
      if (!s.allowR18g && entry.isR18g) return false;
      if (s.picking && s.pickOnly && !pickedSet.contains(entry.stableKey)) {
        return false;
      }
      final hasOrig = entry.allowsOriginal(book);
      if (s.onlyOriginal && !hasOrig) return false;
      if (s.onlyChars && entry.characterPrompts.isEmpty) return false;
      if (query.isNotEmpty &&
          !codexMatchesQuery(
            entry,
            query,
            isFavorite: favKeys.contains(entry.stableKey),
            hasOriginal: hasOrig,
            extraPathText: extraPath,
            bookTitle: book?.title ?? '',
          )) {
        return false;
      }
      return true;
    }

    switch (s.browseMode) {
      case CodexBrowseMode.favorites:
        Set<String>? allowSet;
        if (s.activeCollectionId != null) {
          if (s.activeCollectionId!.isEmpty) {
            final grouped = <String>{
              for (final col in s.collections) ...col.keys,
            };
            allowSet = s.favoriteSnapshots.keys
                .where((k) => !grouped.contains(k))
                .toSet();
          } else {
            final col = s.collections
                .where((c) => c.id == s.activeCollectionId)
                .firstOrNull;
            allowSet = col?.keys ?? const {};
          }
        }
        for (final entry in s.favoriteSnapshots.values) {
          if (allowSet != null && !allowSet.contains(entry.stableKey)) {
            continue;
          }
          final book = s.bookMeta(entry.codexId);
          if (book != null && book.nsfw && !s.allowNsfw) continue;
          if (passesCommon(entry, book)) out.add(entry);
        }

      case CodexBrowseMode.recent:
        for (final entry in s.recentEntries) {
          final book = s.bookMeta(entry.codexId);
          if (book != null && book.nsfw && !s.allowNsfw) continue;
          if (passesCommon(entry, book)) out.add(entry);
        }

      case CodexBrowseMode.siteSearch:
        final styles = s.artistStyles;
        final v5Map = _entryLookup[CodexArtistStyleIndex.styleCodexId];
        for (final book in s.codexes) {
          if (book.nsfw && !s.allowNsfw) continue;
          final data = s.loadedBooks[book.id];
          if (data == null) continue;
          if (book.id == CodexArtistStyleIndex.styleCodexId &&
              styles != null &&
              v5Map != null &&
              !data.isOpeningPreview) {
            // V5 单画师去重检索，附带画风聚类名方便按画风关键词搜到
            final seenCanonical = <String>{};
            for (final artist in styles.artists) {
              final entry =
                  v5Map[artist.canonicalEntryId] ?? v5Map[artist.entryId];
              if (entry == null || !seenCanonical.add(entry.id)) continue;
              final g = styles.groupForArtist(artist);
              final p = g != null ? styles.parentForGroup(g) : null;
              final extra =
                  '${p?.name ?? ''} ${g?.name ?? ''} ${g?.tags.join(' ') ?? ''}';
              if (passesCommon(entry, book, extraPath: extra)) {
                out.add(entry);
              }
            }
          } else {
            for (final entry in data.entries) {
              if (passesCommon(entry, book)) out.add(entry);
            }
          }
        }

      case CodexBrowseMode.browse:
        final book = s.activeBook;
        final data = s.activeBookData;
        if (book == null || data == null || (book.nsfw && !s.allowNsfw)) {
          break;
        }
        final batch = s.updateBatch;
        if (s.usesV5SingleDivision &&
            s.artistDivision != CodexArtistDivision.source) {
          final styles = s.artistStyles!;
          final map = _entryLookup[book.id] ?? data.buildEntryMap();
          final selPath = s.selectedPath;
          final matchedRecords = <(CodexArtistStyleRecord, CodexEntry)>[];

          for (final artist in styles.artists) {
            final g = styles.groupForArtist(artist);
            final p = g != null ? styles.parentForGroup(g) : null;
            if (s.artistDivision == CodexArtistDivision.style &&
                selPath != null) {
              if (selPath.startsWith('parent:')) {
                final parentIdx = int.tryParse(selPath.substring(7));
                if (g == null || g.parent != parentIdx) continue;
              } else if (selPath.startsWith('group:')) {
                final groupIdx = int.tryParse(selPath.substring(6));
                if (artist.groupIndex != groupIdx) continue;
              }
            } else if (s.artistDivision == CodexArtistDivision.post &&
                selPath != null &&
                selPath.startsWith('band:')) {
              final bandId = selPath.substring(5);
              final band = kCodexPostBands
                  .where((b) => b.id == bandId)
                  .firstOrNull;
              if (band != null && !band.matches(artist.post)) continue;
            }
            final entry = map[artist.canonicalEntryId] ?? map[artist.entryId];
            if (entry == null) continue;
            if (batch != null && !entry.updateBatches.contains(batch)) continue;
            final extra =
                '${p?.name ?? ''} ${g?.name ?? ''} ${g?.tags.join(' ') ?? ''}';
            if (passesCommon(entry, book, extraPath: extra)) {
              matchedRecords.add((artist, entry));
            }
          }

          if (s.artistDivision == CodexArtistDivision.style) {
            matchedRecords.sort((a, b) {
              final fa = a.$1.isFamous ? 1 : 0;
              final fb = b.$1.isFamous ? 1 : 0;
              if (fa != fb) return fb - fa;
              final ra = a.$1.isRep ? 1 : 0;
              final rb = b.$1.isRep ? 1 : 0;
              if (ra != rb) return rb - ra;
              return b.$1.post.compareTo(a.$1.post);
            });
          } else {
            matchedRecords.sort((a, b) => b.$1.post.compareTo(a.$1.post));
          }
          for (final pair in matchedRecords) {
            out.add(pair.$2);
          }
        } else {
          final section = s.activeSection;
          final pathFilter =
              s.selectedPath != null && s.selectedPath!.startsWith('path:')
              ? s.selectedPath!
                    .substring(5)
                    .split('\u0000')
                    .where((seg) => seg.isNotEmpty)
                    .toList(growable: false)
              : const <String>[];

          for (final entry in data.entries) {
            if (section != null &&
                (entry.path.isEmpty || entry.path.first != section)) {
              continue;
            }
            if (pathFilter.isNotEmpty) {
              if (entry.path.length < pathFilter.length) continue;
              var ok = true;
              for (var i = 0; i < pathFilter.length; i++) {
                if (entry.path[i] != pathFilter[i]) {
                  ok = false;
                  break;
                }
              }
              if (!ok) continue;
            }
            if (batch != null && !entry.updateBatches.contains(batch)) continue;
            if (passesCommon(entry, book)) out.add(entry);
          }
        }
    }

    state = state.copyWith(filteredEntries: List.unmodifiable(out));
  }
}
