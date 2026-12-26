import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../providers/local_tag_expansion_provider.dart';
import '../providers/auto_tag_translation_controller.dart';
import '../../core/utils/file_picker_utils.dart';
import '../../core/utils/localization_extension.dart';
import '../../data/datasources/remote/danbooru_api_service.dart';
import '../../data/models/codex_atlas/codex_atlas_models.dart';
import '../../data/models/online_gallery/gallery_item.dart';
import '../../data/models/online_gallery/gallery_source.dart';
import '../../data/services/danbooru_auth_service.dart';
import '../../data/services/gelbooru_auth_service.dart';
import '../../data/services/gallery/online_gallery_download_service.dart';
import '../providers/canvas_settings_provider.dart';
import '../providers/character_prompt_provider.dart';
import '../providers/codex_atlas_provider.dart';
import '../providers/image_generation_provider.dart';
import '../ui/kit/ui_colors.dart';
import '../ui/kit/ui_studio_dialog.dart';
import '../ui/kit/ui_text.dart';
import '../providers/online_favorites_provider.dart';
import '../providers/online_gallery_blacklist_provider.dart';
import '../providers/online_gallery_media_provider.dart';
import '../providers/online_gallery_preferences_provider.dart';
import '../providers/online_gallery_provider.dart';
import '../providers/prompt_block_library_provider.dart';
import '../router/app_router.dart';
import '../ui/online/codex_contract.dart';
import '../ui/online/online_contract.dart';
import '../ui/online/online_page.dart';
import '../widgets/common/app_toast.dart';
import '../widgets/common/visible_tag_readings.dart';
import '../widgets/danbooru_login_dialog.dart';
import '../widgets/gelbooru_credentials_dialog.dart';
import 'codex_mapping.dart';
import 'online_generation_target.dart';
import 'online_mapping.dart';
import 'online_prompt_translation.dart';

export '../providers/online_gallery_media_provider.dart'
    show onlineGalleryDownloadServiceProvider;

final onlineGalleryPlatformProvider = Provider<OnlineGalleryPlatform>(
  (ref) => const OnlineGalleryPlatform(),
);

class OnlineGalleryPlatform {
  const OnlineGalleryPlatform();

  void generate(BuildContext context) => context.go(AppRoutes.generation);
  Future<void> copy(String value) =>
      Clipboard.setData(ClipboardData(text: value));
  Future<void> open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !['http', 'https'].contains(uri.scheme)) return;
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw StateError(currentL10n.common_error);
    }
  }

  Future<void> login(BuildContext context, OnlineSource source) async {
    if (source != OnlineSource.danbooru && source != OnlineSource.gelbooru) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) => source == OnlineSource.danbooru
          ? const DanbooruLoginDialog()
          : const GelbooruCredentialsDialog(),
    );
  }

  Future<void> download(
    BuildContext context,
    OnlineGalleryDownloadService service,
    List<GalleryItem> items,
    Future<GalleryDetail> Function(GalleryItem) resolve, {
    required bool all,
    required int mediaIndex,
  }) async {
    final l10n = context.l10n;
    final directory = await FilePickerUtils.pickDirectoryModal(
      dialogTitle: l10n.onlineGallery_chooseDownloadDirectory,
    );
    if (directory == null || !context.mounted) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    final progress = ValueNotifier<(int, int)>((0, 0));
    final route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Center(
        child: Material(
          type: MaterialType.transparency,
          child: StudioDialogFrame(
            width: 360,
            title: l10n.onlineGallery_chooseDownloadDirectory,
            showCloseButton: false,
            showHeaderDivider: false,
            body: ValueListenableBuilder<(int, int)>(
              valueListenable: progress,
              builder: (_, value, _) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: value.$2 == 0 ? null : value.$1 / value.$2,
                      minHeight: 6,
                      color: ctx.ui.ink,
                      backgroundColor: ctx.ui.control,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '${value.$1} / ${value.$2}',
                    textAlign: TextAlign.right,
                    style: UiText.mono(12, color: ctx.ui.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    unawaited(navigator.push(route));
    try {
      final (success, failed) = await service.download(
        items: items,
        directory: directory,
        resolve: resolve,
        all: all,
        mediaIndex: mediaIndex,
        progress: (done, total) => progress.value = (done, total),
      );
      if (context.mounted) {
        if (failed == 0) {
          AppToast.success(
            context,
            l10n.onlineGallery_downloadSelectedCompleted(success, failed),
          );
        } else {
          AppToast.warning(
            context,
            l10n.onlineGallery_downloadSelectedCompleted(success, failed),
          );
        }
      }
    } finally {
      if (route.isActive && navigator.mounted) navigator.removeRoute(route);
      await route.completed;
      progress.dispose();
    }
  }
}

class OnlineWiring extends ConsumerStatefulWidget {
  const OnlineWiring({super.key});
  @override
  ConsumerState<OnlineWiring> createState() => _OnlineWiringState();
}

class _OnlineWiringState extends ConsumerState<OnlineWiring>
    with VisibleTagReadings<OnlineWiring> {
  late final _displayed = ref.read(onlineGallerySelectionProvider);
  String? _selectedKey;
  String? _selectionCacheKey;
  GalleryDetail? _detail;
  OnlineGalleryErrorCode? _detailError;
  int _selectionGeneration = 0;
  int _sendGeneration = 0;
  bool _sending = false;
  bool _downloading = false;
  String? _collectionId;
  int? _authorId;
  String _favoritesFilter = '';
  final Map<String, double> _localOffsets = {};

  OnlineGalleryNotifier get _gallery =>
      ref.read(onlineGalleryNotifierProvider.notifier);
  OnlineFavoritesNotifier get _favorites =>
      ref.read(onlineFavoritesNotifierProvider.notifier);
  OnlineGalleryPreferencesNotifier get _preferences =>
      ref.read(onlineGalleryPreferencesProvider.notifier);
  CodexAtlasNotifier get _codex => ref.read(codexAtlasProvider.notifier);
  OnlineGalleryPlatform get _platform =>
      ref.read(onlineGalleryPlatformProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _run(() async {
        await _preferences.ready;
        if (!mounted) return;
        await _favorites.bindSource(GallerySourceId.aiTag);
        if (!mounted) return;
        final remembered = ref
            .read(onlineGalleryPreferencesProvider)
            .lastSource;
        if (remembered != null) {
          final target = gallerySource(remembered);
          if (ref.read(onlineGalleryNotifierProvider).currentSourceId !=
              target) {
            await _gallery.setActiveSource(target);
            if (!mounted) return;
          }
        }
        final blacklist = ref.read(
          onlineGalleryBlacklistNotifierProvider.notifier,
        );
        unawaited(blacklist.syncOnStartup());
        final state = ref.read(onlineGalleryNotifierProvider);
        if (state.currentSourceId == GallerySourceId.codexAtlas) {
          unawaited(_codex.ensureBootstrapped());
        } else if (state.posts.isEmpty) {
          await _gallery.loadPosts();
        }
      }),
    );
  }

  @override
  void dispose() {
    _displayed.select(null);
    super.dispose();
  }

  void _run(Future<dynamic> Function() operation) {
    if (!mounted) return;
    unawaited(() async {
      try {
        await operation();
      } catch (error) {
        if (mounted) {
          AppToast.error(
            context,
            error is StateError
                ? error.message.toString()
                : onlineError(context.l10n, _gallery.errorCodeFor(error)),
          );
        }
      }
    }());
  }

  bool _local(OnlineGalleryState state) =>
      state.viewMode == GalleryViewMode.favorites &&
      state.currentSourceId == GallerySourceId.aiTag;
  String _localKey(OnlineGalleryState state) =>
      '${state.currentCacheKey}:$_collectionId:$_favoritesFilter';

  List<GalleryItem> _items() {
    final state = ref.read(onlineGalleryNotifierProvider);
    return _local(state)
        ? onlineLocalFavorites(
            ref.read(onlineFavoritesNotifierProvider),
            collectionId: _collectionId,
            filter: _favoritesFilter,
          )
        : state.posts;
  }

  GalleryItem? _item(String key) {
    final item = _items().where((item) => item.stableKey == key).firstOrNull;
    return item == null ? null : _gallery.cachedDetailFor(item)?.item ?? item;
  }

  void _clearSelection() {
    _selectionGeneration++;
    _sendGeneration++;
    setState(() {
      _selectedKey = null;
      _detail = null;
      _detailError = null;
    });
  }

  Future<void> _select(String key) async {
    final item = _item(key);
    if (item == null) return;
    final generation = ++_selectionGeneration;
    final gallery = _gallery;
    setState(() {
      _selectedKey = key;
      final state = ref.read(onlineGalleryNotifierProvider);
      _selectionCacheKey = _local(state)
          ? _localKey(state)
          : state.currentCacheKey;
      _detail = gallery.cachedDetailFor(item);
      _detailError = null;
    });
    try {
      final detail = await gallery.loadDetail(item);
      if (mounted && generation == _selectionGeneration) {
        setState(() => _detail = detail);
      }
    } catch (error) {
      if (mounted && generation == _selectionGeneration) {
        setState(() => _detailError = gallery.errorCodeFor(error));
      }
    }
  }

  Future<void> _search(OnlineQuery query) async {
    final state = ref.read(onlineGalleryNotifierProvider);
    _clearSelection();
    if (_local(state)) {
      setState(() => _favoritesFilter = query.favoritesFilter);
      return;
    }
    final source = onlineSource(state.currentSourceId);
    final work = state.currentSourceId == GallerySourceId.aiTag
        ? query.work
        : query.tags.join(' ');
    for (final recent in [
      OnlineRecent(kind: OnlineRecentKind.work, text: work),
      OnlineRecent(kind: OnlineRecentKind.prompt, text: query.prompt),
    ]) {
      _run(() => _preferences.addRecent(source, recent));
    }
    await _gallery.submitQuery(
      query: work,
      prompt: query.prompt,
      fuzzy: query.fuzzy,
    );
  }

  Future<List<OnlineSuggestion>> _suggest(
    String fragment, {
    required bool prompt,
  }) async {
    if (!mounted || fragment.trim().isEmpty) return const [];
    final service = ref.read(localTagExpansionServiceProvider);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final items = await service.search(fragment, locale: locale, limit: 8);
    if (!mounted) return const [];
    return [
      for (final item in items.take(8))
        OnlineSuggestion(
          item.canonicalTag,
          translation:
              ref.read(autoTagTranslationProvider).nameFor(item.canonicalTag) ??
              item.translation,
          count: item.postCount,
        ),
    ];
  }

  void _returnFromAuthor() {
    _authorId = null;
    _clearSelection();
    _gallery.returnFromAiTagAuthorSearch();
  }

  Future<void> _authorWorks(
    int id, {
    String? name,
    bool profile = false,
  }) async {
    if (id <= 0 || (profile && _authorId == id)) return;
    _authorId = profile ? id : null;
    final state = ref.read(onlineGalleryNotifierProvider);
    _clearSelection();
    if (!profile) {
      _run(
        () => _preferences.addRecent(
          OnlineSource.aiTag,
          OnlineRecent(
            kind: OnlineRecentKind.author,
            text: name == null || name.isEmpty ? '$id' : '$id · $name',
          ),
        ),
      );
    }
    await _gallery.searchAiTagAuthor(
      id,
      drafts: OnlineGalleryQueryDrafts(
        searchQuery: state.searchQuery,
        searchPrompt: state.promptQuery,
        popularQuery: state.popularQuery,
        popularPrompt: state.popularPromptQuery,
      ),
    );
  }

  Future<void> _tagTap(String tag) async {
    final fromProfile = _authorId != null;
    if (fromProfile) _returnFromAuthor();
    final state = ref.read(onlineGalleryNotifierProvider);
    final ranking = state.viewMode == GalleryViewMode.popular;
    final work = fromProfile
        ? ''
        : ranking
        ? state.popularQuery
        : state.searchQuery;
    final prompt = fromProfile
        ? ''
        : ranking
        ? state.popularPromptQuery
        : state.promptQuery;
    final tags = work
        .split(RegExp(r'\s+'))
        .where((value) => value.isNotEmpty)
        .toList();
    final next = tags.contains(tag)
        ? work
        : work.isEmpty
        ? tag
        : '$work $tag';
    _clearSelection();
    _run(
      () => _preferences.addRecent(
        onlineSource(state.currentSourceId),
        OnlineRecent(kind: OnlineRecentKind.work, text: next),
      ),
    );
    await _gallery.submitQuery(
      query: next,
      prompt: prompt,
      fuzzy: state.fuzzySearchEnabled,
    );
  }

  Future<void> _recent(OnlineRecent recent) async {
    if (recent.kind == OnlineRecentKind.author) {
      final id = int.tryParse(recent.text.split(' · ').first);
      if (id != null) {
        await _authorWorks(
          id,
          name: recent.text.split(' · ').skip(1).join(' · '),
        );
      }
      return;
    }
    final state = ref.read(onlineGalleryNotifierProvider);
    final ranking = state.viewMode == GalleryViewMode.popular;
    final work = recent.kind == OnlineRecentKind.work
        ? recent.text
        : ranking
        ? state.popularQuery
        : state.searchQuery;
    await _search(
      OnlineQuery(
        work: work,
        tags: work
            .split(RegExp(r'\s+'))
            .where((tag) => tag.isNotEmpty)
            .toList(),
        prompt: recent.kind == OnlineRecentKind.prompt
            ? recent.text
            : ranking
            ? state.popularPromptQuery
            : state.promptQuery,
        fuzzy: state.fuzzySearchEnabled,
      ),
    );
  }

  Future<void> _toggleFavorite(String key) async {
    final item = _item(key);
    if (item == null) return;
    if (item.sourceId == GallerySourceId.aiTag) {
      await _favorites.toggleFavorite(item);
    } else if (item.sourceId == GallerySourceId.danbooru) {
      if (!ref.read(danbooruAuthProvider).isLoggedIn) {
        await _platform.login(context, OnlineSource.danbooru);
        return;
      }
      await _gallery.toggleFavorite(item);
    }
  }

  Future<void> _favoriteMany(
    List<String> keys,
    String? collectionId, {
    String? newCollection,
  }) async {
    final items = keys.map(_item).whereType<GalleryItem>().toList();
    if (items.isEmpty) return;
    final favorites = _favorites;
    final gallery = _gallery;
    if (items.first.sourceId == GallerySourceId.aiTag) {
      if (newCollection != null) {
        collectionId = await favorites.createCollection(newCollection);
      }
      for (final item in items) {
        if (!mounted) return;
        if (!ref
            .read(onlineFavoritesNotifierProvider)
            .isFavorite(item.sourceId, item.id)) {
          await favorites.toggleFavorite(item);
        }
        if (!mounted) return;
        await favorites.moveToCollection(
          item.id,
          collectionId?.isEmpty == true ? null : collectionId,
        );
      }
    } else if (items.first.sourceId == GallerySourceId.danbooru) {
      if (!ref.read(danbooruAuthProvider).isLoggedIn) {
        await _platform.login(context, OnlineSource.danbooru);
        return;
      }
      for (final item in items) {
        if (!mounted) return;
        if (!gallery.isFavorited(item)) await gallery.addFavorite(item);
      }
    }
  }

  Future<void> _copy(List<String> keys) async {
    final items = keys.map(_item).whereType<GalleryItem>().toList();
    final gallery = _gallery;
    final platform = _platform;
    final text = <String>[];
    final mediaIndex = keys.length == 1 ? _displayed.indexFor(keys.single) : 0;
    for (final item in items) {
      if (!mounted) return;
      final prompt = item.sourceId == GallerySourceId.aiTag
          ? (await gallery.loadDetail(item)).promptForMedia(mediaIndex)
          : item.tags.join(', ');
      if (prompt != null && prompt.isNotEmpty) text.add(prompt);
    }
    if (!mounted || items.isEmpty) return;
    if (text.isEmpty) {
      AppToast.warning(context, context.l10n.online_noPrompt);
      return;
    }
    await platform.copy(text.join('\n\n'));
    if (mounted) AppToast.success(context, context.l10n.onlineGallery_copied);
  }

  Future<void> _send(
    String key,
    OnlineSendMode mode, {
    bool remember = false,
  }) async {
    final item = _item(key);
    if (item == null || _sending) return;
    final target = ref.read(onlineGenerationTargetProvider);
    final mediaIndex = _displayed.indexFor(key);
    final snapshot = target.capture();
    final gallery = _gallery;
    final platform = _platform;
    final preferences = _preferences;
    final generation = ++_sendGeneration;
    _sending = true;
    try {
      final detail = await gallery.loadDetail(item);
      if (!mounted || generation != _sendGeneration) return;
      await target.apply(
        detail,
        mode,
        mediaIndex: mediaIndex,
        snapshot: snapshot,
        alive: () => mounted && generation == _sendGeneration,
      );
      if (!mounted) return;
      if (remember) await preferences.rememberSend(mode);
      if (mounted) platform.generate(context);
    } finally {
      _sending = false;
    }
  }

  Future<void> _download(
    List<String> keys, {
    bool all = false,
    int mediaIndex = 0,
  }) async {
    if (_downloading) return;
    final items = keys.map(_item).whereType<GalleryItem>().toList();
    if (items.isEmpty) return;
    _downloading = true;
    try {
      final gallery = _gallery;
      await _platform.download(
        context,
        ref.read(onlineGalleryDownloadServiceProvider),
        items,
        gallery.loadDetail,
        all: all,
        mediaIndex: mediaIndex,
      );
    } finally {
      _downloading = false;
    }
  }

  void _accountChanged(GallerySourceId source) {
    _gallery.invalidateRemoteFavorites(source);
    final state = ref.read(onlineGalleryNotifierProvider);
    if (state.currentSourceId == source) {
      _clearSelection();
      if (state.viewMode == GalleryViewMode.favorites) {
        _run(() => _gallery.loadPosts(refresh: true));
      }
    }
  }

  Future<void> _codexCopy(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      if (mounted) AppToast.warning(context, context.l10n.online_noPrompt);
      return;
    }
    await _platform.copy(trimmed);
    if (mounted) AppToast.success(context, context.l10n.onlineGallery_copied);
  }

  Future<void> _codexSendEntry(
    String entryKey,
    OnlineSendMode mode, {
    bool remember = false,
    String? promptOverride,
  }) async {
    if (_sending) return;
    final codexState = ref.read(codexAtlasProvider);
    final entry = _codex.findEntryByStableKey(entryKey);
    if (entry == null) return;
    final imgs = entry.normalizedImages;
    final mediaIdx = imgs.isEmpty
        ? 0
        : codexState.activeMediaIndex.clamp(0, imgs.length - 1);
    final activeImg = imgs.isNotEmpty ? imgs[mediaIdx] : null;
    final prompt =
        promptOverride ??
        (activeImg != null && activeImg.rawTag.isNotEmpty
            ? activeImg.rawTag
            : entry.tags);
    final negative = activeImg?.negative ?? entry.negative;
    final chars = activeImg?.characterPrompts ?? entry.characterPrompts;
    final parseKey = codexState.parseKeyFor(entry.stableKey, mediaIdx);
    final metadata = codexState.parsedOriginals[parseKey];

    final target = ref.read(onlineGenerationTargetProvider);
    final snapshot = target.capture();
    final platform = _platform;
    final preferences = _preferences;
    final generation = ++_sendGeneration;
    _sending = true;
    try {
      await target.applyCodex(
        prompt: prompt,
        negative: negative,
        characters: chars,
        metadata: metadata,
        mode: mode,
        snapshot: snapshot,
        alive: () => mounted && generation == _sendGeneration,
      );
      if (!mounted) return;
      if (remember) await preferences.rememberSend(mode);
      if (mounted) platform.generate(context);
    } finally {
      _sending = false;
    }
  }

  Future<void> _codexSendRelay(OnlineSendMode mode) async {
    if (_sending) return;
    final plan = ref.read(codexAtlasProvider).activeRelayPlan;
    final pos = codexCompileRelayBlocks(plan.positive, CodexPromptFormat.nai);
    final neg = codexCompileRelayBlocks(plan.negative, CodexPromptFormat.nai);
    if (pos.isEmpty && neg.isEmpty) return;
    final target = ref.read(onlineGenerationTargetProvider);
    final snapshot = target.capture();
    final platform = _platform;
    final generation = ++_sendGeneration;
    _sending = true;
    try {
      await target.applyCodex(
        prompt: pos,
        negative: neg,
        mode: mode,
        snapshot: snapshot,
        alive: () => mounted && generation == _sendGeneration,
      );
      if (mounted) platform.generate(context);
    } finally {
      _sending = false;
    }
  }

  Future<void> _codexSaveRelayAsBlock(String title) async {
    final plan = ref.read(codexAtlasProvider).activeRelayPlan;
    final pos = codexCompileRelayBlocks(plan.positive, CodexPromptFormat.nai);
    final neg = codexCompileRelayBlocks(plan.negative, CodexPromptFormat.nai);
    if (pos.isEmpty) return;
    final block = await ref
        .read(promptBlockLibraryNotifierProvider.notifier)
        .createBlock(
          title: title.trim().isNotEmpty ? title.trim() : plan.name,
          content: pos,
          negativeContent: neg,
        );
    if (mounted) {
      AppToast.success(
        context,
        context.l10n.codex_relaySavedBlock(block.title),
      );
    }
  }

  Future<void> _codexDownloadEntry(
    String entryKey, {
    bool original = false,
    int mediaIndex = 0,
  }) async {
    if (_downloading) return;
    final entry = _codex.findEntryByStableKey(entryKey);
    if (entry == null) return;
    final codexState = ref.read(codexAtlasProvider);
    final book = codexState.bookMeta(entry.codexId);
    final imgs = entry.normalizedImages;
    if (imgs.isEmpty) return;
    final idx = mediaIndex.clamp(0, imgs.length - 1);
    final mediaList = <GalleryMedia>[
      for (var i = 0; i < imgs.length; i++)
        () {
          final img = imgs[i];
          final useOrig =
              original &&
              entry.allowsOriginal(book) &&
              img.hasOriginal &&
              img.original.isNotEmpty;
          final imgUrl = _codex.repository.imageUrl(
            entry.effectiveAssetCodexId,
            useOrig ? img.original : img.path,
            original: useOrig,
            assetRev: entry.assetRev,
            book: book,
          );
          return GalleryMedia(
            id: '${entry.id}#$i',
            previewUrl: imgUrl,
            displayUrl: imgUrl,
            downloadUrl: imgUrl,
            width: img.width > 0 ? img.width : entry.imageWidth,
            height: img.height > 0 ? img.height : entry.imageHeight,
            extension: useOrig ? 'png' : null,
          );
        }(),
    ];
    final media = mediaList[idx];
    if (media.downloadUrl.isEmpty) return;
    final item = GalleryItem(
      id: entry.stableKey.hashCode & 0x7fffffff,
      sourceId: GallerySourceId.codexAtlas,
      site: GallerySourceId.codexAtlas.key,
      title: entry.title,
      cover: media,
    );
    _downloading = true;
    try {
      await _platform.download(
        context,
        ref.read(onlineGalleryDownloadServiceProvider),
        [item],
        (it) async => GalleryDetail(item: it, media: mediaList),
        all: false,
        mediaIndex: idx,
      );
    } finally {
      _downloading = false;
    }
  }

  Future<void> _codexExportFavorites() async {
    final jsonStr = _codex.exportFavoritesJson();
    final path = await FilePicker.platform.saveFile(
      dialogTitle: context.l10n.codex_favExport,
      fileName: 'codex_atlas_favorites.json',
      type: FileType.custom,
      allowedExtensions: const ['json'],
      lockParentWindow: true,
    );
    if (path == null || path.isEmpty) return;
    await File(path).writeAsString(jsonStr, flush: true);
    if (mounted) AppToast.success(context, context.l10n.codex_favExported);
  }

  Future<void> _codexImportFavorites() async {
    final picked = await FilePicker.platform.pickFiles(
      dialogTitle: context.l10n.codex_favImport,
      type: FileType.custom,
      allowedExtensions: const ['json'],
      lockParentWindow: true,
    );
    final filePath = picked?.files.singleOrNull?.path;
    if (filePath == null || filePath.isEmpty) return;
    try {
      final raw = await File(filePath).readAsString();
      final res = await _codex.importFavoritesJson(raw);
      if (mounted) {
        AppToast.success(
          context,
          context.l10n.codex_favImported(
            res.addedFavorites,
            res.addedCollections,
          ),
        );
      }
    } on FormatException {
      if (mounted) AppToast.error(context, context.l10n.codex_favImportFailed);
    }
  }

  CodexActions _buildCodexActions() => CodexActions(
    onRefresh: () => _run(() => _codex.refresh()),
    onSelectBook: (id) => _run(() => _codex.selectBook(id)),
    onModeChanged: (m) => _codex.setBrowseMode(switch (m) {
      CodexUiMode.browse => CodexBrowseMode.browse,
      CodexUiMode.siteSearch => CodexBrowseMode.siteSearch,
      CodexUiMode.favorites => CodexBrowseMode.favorites,
      CodexUiMode.recent => CodexBrowseMode.recent,
    }),
    onSectionChanged: _codex.setSection,
    onDivisionChanged: (d) => _codex.setArtistDivision(switch (d) {
      CodexUiDivision.style => CodexArtistDivision.style,
      CodexUiDivision.post => CodexArtistDivision.post,
      CodexUiDivision.source => CodexArtistDivision.source,
    }),
    onPathSelected: _codex.selectPath,
    onToggleNode: _codex.toggleExpandedNode,
    onQueryChanged: (q) => _codex.setQuery(q),
    onQuerySubmitted: (q) => _codex.setQuery(q, recordHistory: true),
    onSearchScopeChanged: _codex.setSearchAllSite,
    onUpdateBatchChanged: _codex.setUpdateBatch,
    onOnlyOriginalChanged: _codex.setOnlyOriginal,
    onOnlyCharsChanged: _codex.setOnlyChars,
    onClearFilters: _codex.clearFilters,
    onViewStyleChanged: (v) => _codex.setViewStyle(
      v == CodexUiView.list ? CodexViewStyle.list : CodexViewStyle.wall,
    ),
    onAllowNsfwChanged: _codex.setAllowNsfw,
    onAllowR18gChanged: _codex.setAllowR18g,
    onLoadMore: _codex.loadMoreVisible,
    onRandomExplore: () => _codex.randomExplore(),
    onSelectEntry: (key) {
      final entry = _codex.findEntryByStableKey(key);
      if (entry != null) _codex.selectEntry(entry);
    },
    onClearSelection: _codex.clearSelection,
    onSelectMedia: _codex.selectMediaIndex,
    onShowOriginalChanged: _codex.setShowOriginal,
    onParseOriginal: () => _run(() async {
      final s = ref.read(codexAtlasProvider);
      final sel = s.selectedEntry;
      if (sel == null) return;
      await _codex.parseOriginalMetadata(sel, mediaIndex: s.activeMediaIndex);
    }),
    onPromptFormatChanged: (f) => _codex.setPromptFormat(
      f == CodexUiFormat.sd ? CodexPromptFormat.sd : CodexPromptFormat.nai,
    ),
    onShowTagZhChanged: _codex.setShowTagZh,
    onToggleToken: _codex.togglePromptToken,
    onClearTokens: _codex.clearPromptTokens,
    onJumpToEntry: (cid, eid) => _run(() => _codex.jumpToEntry(cid, eid)),
    onSetPicking: _codex.setPicking,
    onTogglePick: _codex.togglePickKey,
    onAddPicked: _codex.addPickedKeys,
    onSetPickOnly: _codex.setPickOnly,
    onClearPicked: _codex.clearPicked,
    onAddPickedToRelay: () {
      final n = _codex.addPickedToRelay();
      if (n > 0 && mounted) {
        AppToast.success(context, context.l10n.codex_addedToRelay);
      }
    },
    onFavoritePicked: (colId, {newCollection}) => _codex.favoriteKeys(
      ref.read(codexAtlasProvider).pickedKeys,
      collectionId: colId,
      newCollectionName: newCollection,
    ),
    onCopyPicked: () => _run(() async {
      final entries = _codex.resolveEntriesByKeys(
        ref.read(codexAtlasProvider).pickedKeys,
      );
      final joined = entries
          .map((e) => e.tags.trim())
          .where((t) => t.isNotEmpty)
          .join(', ');
      await _codexCopy(joined);
    }),
    onToggleFavorite: (key) {
      final entry = _codex.findEntryByStableKey(key);
      if (entry != null) _codex.toggleFavorite(entry);
    },
    onSelectCollection: _codex.selectCollection,
    onCreateCollection: _codex.createCollection,
    onRenameCollection: _codex.renameCollection,
    onDeleteCollection: _codex.deleteCollection,
    onExportFavorites: () => _run(_codexExportFavorites),
    onImportFavorites: () => _run(_codexImportFavorites),
    onClearRecent: _codex.clearRecentEntries,
    onToggleRelay: _codex.setRelayOpen,
    onAddToRelay: (key, {alsoAddToPlan = false}) {
      final entry = _codex.findEntryByStableKey(key);
      if (entry != null) {
        _codex.addEntryToRelay(entry, alsoAddToPlan: alsoAddToPlan);
        if (mounted) AppToast.success(context, context.l10n.codex_addedToRelay);
      }
    },
    onAddTokensToRelay: (tokens) {
      _codex.addRawTokensToRelay(tokens);
      if (mounted) AppToast.success(context, context.l10n.codex_addedToRelay);
    },
    onRemoveFromRelayPool: _codex.removeFromRelayPool,
    onClearRelayPool: _codex.clearRelayPool,
    onAddPoolItemToPlan: (itemId) {
      final item = ref
          .read(codexAtlasProvider)
          .relayPool
          .where((p) => p.id == itemId)
          .firstOrNull;
      if (item != null) _codex.addPoolItemToPlan(item);
    },
    onStepRelayWeight: _codex.stepRelayBlockWeight,
    onMoveRelayBlock: _codex.moveRelayBlock,
    onRemoveRelayBlock: _codex.removeRelayBlock,
    onDeduplicateRelay: _codex.deduplicateRelayChannel,
    onClearRelayChannel: _codex.clearRelayChannel,
    onCreateRelayPlan: _codex.createRelayPlan,
    onRenameRelayPlan: _codex.renameRelayPlan,
    onDeleteRelayPlan: _codex.deleteRelayPlan,
    onSelectRelayPlan: _codex.selectRelayPlan,
    onRelayChannelChanged: (ch) => _codex.setRelayChannel(
      ch == CodexUiChannel.negative
          ? CodexRelayChannel.negative
          : CodexRelayChannel.positive,
    ),
    onRelayFormatChanged: (f) => _codex.setRelayFormat(switch (f) {
      CodexUiFormat.nai => CodexPromptFormat.nai,
      CodexUiFormat.sd => CodexPromptFormat.sd,
      CodexUiFormat.plain => CodexPromptFormat.plain,
    }),
    onCopyText: (t) => _run(() => _codexCopy(t)),
    onSendEntry: (key, mode, {remember = false, promptOverride}) => _run(
      () => _codexSendEntry(
        key,
        mode,
        remember: remember,
        promptOverride: promptOverride,
      ),
    ),
    onSendRelay: (mode) => _run(() => _codexSendRelay(mode)),
    onSaveRelayAsBlock: (title) => _run(() => _codexSaveRelayAsBlock(title)),
    onDownloadEntry: (key, {original = false, mediaIndex = 0}) => _run(
      () =>
          _codexDownloadEntry(key, original: original, mediaIndex: mediaIndex),
    ),
    onOpenUrl: (url) => _run(() => _platform.open(url)),
    onAddPoolItemToNegativePlan: (itemId) {
      final item = ref
          .read(codexAtlasProvider)
          .relayPool
          .where((p) => p.id == itemId)
          .firstOrNull;
      if (item != null) {
        _codex.setRelayChannel(CodexRelayChannel.negative);
        _codex.addPoolItemToPlan(item, channel: CodexRelayChannel.negative);
      }
    },
    onSendPicked: () => _run(() async {
      if (_sending) return;
      final picked = _codex.resolveEntriesByKeys(
        ref.read(codexAtlasProvider).pickedKeys,
      );
      final joined = picked
          .map((e) => e.tags.trim())
          .where((t) => t.isNotEmpty)
          .join(', ');
      if (joined.isEmpty) return;
      final target = ref.read(onlineGenerationTargetProvider);
      final snapshot = target.capture();
      final platform = _platform;
      final generation = ++_sendGeneration;
      _sending = true;
      try {
        await target.applyCodex(
          prompt: joined,
          mode: OnlineSendMode.append,
          snapshot: snapshot,
          alive: () => mounted && generation == _sendGeneration,
        );
        if (!mounted) return;
        _codex.setPicking(false);
        platform.generate(context);
      } finally {
        _sending = false;
      }
    }),
  );

  @override
  Widget build(BuildContext context) {
    ref.listen(danbooruAuthProvider, (previous, next) {
      if (previous?.credentials != next.credentials ||
          previous?.user?.id != next.user?.id ||
          previous?.isLoggedIn != next.isLoggedIn) {
        _accountChanged(GallerySourceId.danbooru);
      }
    });
    ref.listen(gelbooruAuthProvider, (previous, next) {
      if (previous?.credentials?.userId != next.credentials?.userId ||
          previous?.credentials?.apiKey != next.credentials?.apiKey ||
          previous?.isAuthenticated != next.isAuthenticated) {
        _accountChanged(GallerySourceId.gelbooru);
      }
    });
    ref.watch(onlineGalleryNotifierProvider.select((s) => s.contentIdentity));
    final state = ref.read(onlineGalleryNotifierProvider);
    final saved = ref.watch(onlineFavoritesNotifierProvider);
    final preferences = ref.watch(onlineGalleryPreferencesProvider);
    final blacklist = ref.watch(onlineGalleryBlacklistNotifierProvider);
    final params = ref.watch(generationParamsNotifierProvider);
    final characters = ref.watch(characterPromptNotifierProvider);
    final cacheKey = _local(state) ? _localKey(state) : state.currentCacheKey;
    final selected = _selectionCacheKey == cacheKey
        ? _items().where((item) => item.stableKey == _selectedKey).firstOrNull
        : null;
    _displayed.select(selected);
    observeTagReadings(
      selected == null || selected.sourceId == GallerySourceId.aiTag
          ? const []
          : _detail?.item.tags ?? const [],
    );
    final isCodex = state.currentSourceId == GallerySourceId.codexAtlas;
    final codexData = isCodex
        ? mapCodexViewData(
            state: ref.watch(codexAtlasProvider),
            notifier: _codex,
            l10n: context.l10n,
          )
        : null;
    final data = onlineViewData(
      state: state,
      saved: saved,
      preferences: preferences,
      blacklist: blacklist,
      danbooru: ref.watch(danbooruAuthProvider),
      gelbooru: ref.watch(gelbooruAuthProvider),
      l10n: context.l10n,
      collectionId: _collectionId,
      authorId:
          state.viewMode == GalleryViewMode.search &&
              state.searchQuery == '$_authorId'
          ? _authorId
          : null,
      favoritesFilter: _favoritesFilter,
      selectedKey: selected?.stableKey,
      detail: selected == null
          ? null
          : _detailError != null
          ? OnlineDetail(
              key: selected.stableKey,
              error: onlineError(context.l10n, _detailError),
            )
          : _detail == null
          ? OnlineDetail(key: selected.stableKey, loading: true)
          : onlineDetail(_detail!, saved, translation: tagReading),
      cachedDetail: _gallery.cachedDetailFor,
      promptLength: params.prompt.length,
      characterCount: characters.characters.length,
      reducedMotion: ref.watch(canvasReducedMotionNotifierProvider),
      localOffset: _localOffsets[cacheKey] ?? 0,
      codex: codexData,
    );
    return Material(
      type: MaterialType.transparency,
      child: OnlineGalleryPage(
        data: data,
        actions: OnlineActions(
          translationBuilder: buildOnlineTranslation,
          codexActions: isCodex ? _buildCodexActions() : null,
          onSourceChanged: (source) => _run(() async {
            _returnFromAuthor();
            final target = gallerySource(source);
            await _gallery.setActiveSource(target);
            if (!mounted) return;
            if (ref.read(onlineGalleryNotifierProvider).currentSourceId ==
                target) {
              unawaited(_preferences.setLastSource(source));
            }
            if (source == OnlineSource.codexAtlas) {
              unawaited(_codex.ensureBootstrapped());
            }
          }),
          onModeChanged: (mode) => _run(() {
            _returnFromAuthor();
            return _gallery.setViewMode(galleryMode(mode));
          }),
          onSearch: (query) => _run(() => _search(query)),
          onSuggest: _suggest,
          onRecent: (recent) => _run(() => _recent(recent)),
          onClearRecent: () => _run(
            () => _preferences.clearRecent(
              onlineSource(
                ref.read(onlineGalleryNotifierProvider).currentSourceId,
              ),
            ),
          ),
          onNaiOnlyChanged: (value) =>
              _run(() => _gallery.setAiTagNaiOnly(value)),
          onModelChanged: (value) =>
              _run(() => _gallery.setAiTagModelVersion(galleryModel(value))),
          onTimeRangeChanged: (value) =>
              _run(() => _gallery.setAiTagTimeRange(value)),
          onRatingsChanged: (value) =>
              _run(() => _gallery.setRatings(value.map(galleryRating).toSet())),
          onDateRangeChanged: (value) =>
              _run(() => _gallery.setDateRange(value?.start, value?.end)),
          onRankPeriodChanged: (value) =>
              _run(() => _gallery.setAiTagPopularPeriod(value)),
          onRankScaleChanged: (value) => _run(
            () => _gallery.setPopularScale(PopularScale.values[value.index]),
          ),
          onRankDateChanged: (value) =>
              _run(() => _gallery.setPopularDate(value)),
          onCollectionSelected: (value) => _run(() async {
            _returnFromAuthor();
            setState(() => _collectionId = value);
            await _gallery.setViewMode(GalleryViewMode.favorites);
          }),
          onAuthorSelected: (id) => _run(() => _authorWorks(id, profile: true)),
          onCreateCollection: (name) async =>
              mounted ? _favorites.createCollection(name) : '',
          onRenameCollection: (id, name) =>
              _run(() => _favorites.renameCollection(id, name)),
          onDeleteCollection: (id) => _run(() async {
            final favorites = _favorites;
            await favorites.deleteCollection(id);
            if (mounted && _collectionId == id) {
              setState(() => _collectionId = null);
            }
          }),
          onMoveToCollection: (keys, id) => _run(() async {
            final items = keys
                .map(_item)
                .whereType<GalleryItem>()
                .where((item) => item.sourceId == GallerySourceId.aiTag)
                .toList();
            final favorites = _favorites;
            for (final item in items) {
              await favorites.moveToCollection(
                item.id,
                id?.isEmpty == true ? null : id,
              );
            }
          }),
          onUnfavoriteAuthor: (id) => _run(() async {
            if (await _favorites.removeAuthor(id) &&
                mounted &&
                _authorId == id) {
              _returnFromAuthor();
            }
          }),
          onReturn: () => _run(() async => _returnFromAuthor()),
          onBlacklistAdd: (tag) => _run(() async {
            final gallery = _gallery;
            await ref
                .read(onlineGalleryBlacklistNotifierProvider.notifier)
                .addLocalTag(tag);
            if (mounted) await gallery.refresh();
          }),
          onBlacklistRemove: (tag) => _run(() async {
            final gallery = _gallery;
            await ref
                .read(onlineGalleryBlacklistNotifierProvider.notifier)
                .removeLocalTag(tag);
            if (mounted) await gallery.refresh();
          }),
          onDanbooruSyncChanged: (value) => _run(() async {
            final blacklist = ref.read(
              onlineGalleryBlacklistNotifierProvider.notifier,
            );
            await blacklist.setAutoSyncOnStartup(value);
            if (value) await blacklist.syncNow();
            if (mounted) await _gallery.refresh();
          }),
          onCardSizeChanged: (value) =>
              _run(() => _preferences.setCardSize(value)),
          onSidebarChanged: (value) =>
              _run(() => _preferences.setSidebar(value)),
          onInspectorChanged: (value) =>
              _run(() => _preferences.setInspector(value)),
          onSelect: (key) => _run(() => _select(key)),
          onMediaChanged: _displayed.setMedia,
          onLoadMore: () => _run(() => _gallery.loadMore()),
          onRetryPage: () => _run(() => _gallery.retryAppend()),
          onRetry: () => _run(
            () => _local(ref.read(onlineGalleryNotifierProvider))
                ? _favorites.refresh()
                : _gallery.loadPosts(refresh: true),
          ),
          onJumpToPage: (page) => _run(() => _gallery.goToPage(page)),
          onRefresh: () => _run(
            () => _local(ref.read(onlineGalleryNotifierProvider))
                ? _favorites.refresh()
                : _gallery.refresh(),
          ),
          onScrollOffset: (value) => _run(() async {
            final state = ref.read(onlineGalleryNotifierProvider);
            if ((_local(state) ? _localKey(state) : state.currentCacheKey) !=
                cacheKey) {
              return;
            }
            if (_local(state)) {
              _localOffsets[_localKey(state)] = value;
            } else {
              _gallery.saveScrollOffset(value);
            }
          }),
          onToggleFavorite: (key) => _run(() => _toggleFavorite(key)),
          onFavoriteMany: (keys, id, {newCollection}) =>
              _run(() => _favoriteMany(keys, id, newCollection: newCollection)),
          onCopyPrompt: (keys) => _run(() => _copy(keys)),
          onDownload: (keys, {all = false, mediaIndex = 0}) =>
              _run(() => _download(keys, all: all, mediaIndex: mediaIndex)),
          onSend: (key, mode, {remember = false}) =>
              _run(() => _send(key, mode, remember: remember)),
          onOpenInBrowser: (key) => _run(() async {
            final item = _item(key);
            if (item != null) await _platform.open(item.postUrl);
          }),
          onTagTap: (tag) => _run(() => _tagTap(tag)),
          onToggleAuthorFavorite: (key) => _run(() async {
            final item = _item(key);
            if (item != null &&
                item.sourceId == GallerySourceId.aiTag &&
                item.uploaderId > 0) {
              final followed = await _favorites.toggleAuthor(
                item.uploaderId,
                item.author ?? '',
              );
              if (!followed && mounted && _authorId == item.uploaderId) {
                _returnFromAuthor();
              }
            }
          }),
          onOnlyAuthor: (key) => _run(() async {
            final item = _item(key);
            if (item != null &&
                item.sourceId == GallerySourceId.aiTag &&
                _authorId != item.uploaderId) {
              await _authorWorks(item.uploaderId, name: item.author);
            }
          }),
          onLogin: (source) => _run(() => _platform.login(context, source)),
          onApiKeyHelp: (source) => _run(
            () => _platform.open(
              source == OnlineSource.gelbooru
                  ? 'https://gelbooru.com/index.php?page=account&s=options'
                  : 'https://danbooru.donmai.us/profile',
            ),
          ),
        ),
      ),
    );
  }
}
