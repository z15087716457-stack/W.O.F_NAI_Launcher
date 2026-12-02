import '../../core/constants/api_constants.dart';
import '../../data/models/codex_atlas/codex_atlas_models.dart';
import '../../data/models/gallery/nai_image_metadata.dart';
import '../../l10n/app_localizations.dart';
import '../providers/codex_atlas_provider.dart';
import '../ui/online/codex_contract.dart';
import '../ui/online/online_contract.dart';
import 'online_mapping.dart';

CodexUiVolume _volume(CodexVolumeType v) => switch (v) {
  CodexVolumeType.codex => CodexUiVolume.codex,
  CodexVolumeType.string => CodexUiVolume.string,
  CodexVolumeType.composition => CodexUiVolume.composition,
  CodexVolumeType.pack => CodexUiVolume.pack,
};

CodexUiDivision _division(CodexArtistDivision d) => switch (d) {
  CodexArtistDivision.style => CodexUiDivision.style,
  CodexArtistDivision.post => CodexUiDivision.post,
  CodexArtistDivision.source => CodexUiDivision.source,
};

CodexUiMode _mode(CodexBrowseMode m) => switch (m) {
  CodexBrowseMode.browse => CodexUiMode.browse,
  CodexBrowseMode.siteSearch => CodexUiMode.siteSearch,
  CodexBrowseMode.favorites => CodexUiMode.favorites,
  CodexBrowseMode.recent => CodexUiMode.recent,
};

CodexUiView _viewStyle(CodexViewStyle v) => switch (v) {
  CodexViewStyle.wall => CodexUiView.wall,
  CodexViewStyle.list => CodexUiView.list,
};

CodexUiFormat _format(CodexPromptFormat f) => switch (f) {
  CodexPromptFormat.nai => CodexUiFormat.nai,
  CodexPromptFormat.sd => CodexUiFormat.sd,
  CodexPromptFormat.plain => CodexUiFormat.plain,
};

CodexUiChannel _channel(CodexRelayChannel c) => switch (c) {
  CodexRelayChannel.positive => CodexUiChannel.positive,
  CodexRelayChannel.negative => CodexUiChannel.negative,
};

CodexUiTokenTone _tone(CodexTokenTone t) => switch (t) {
  CodexTokenTone.plain => CodexUiTokenTone.plain,
  CodexTokenTone.artist => CodexUiTokenTone.artist,
  CodexTokenTone.up => CodexUiTokenTone.up,
  CodexTokenTone.down => CodexUiTokenTone.down,
  CodexTokenTone.negative => CodexUiTokenTone.negative,
};

String _postBandLabel(AppLocalizations l10n, String id) => switch (id) {
  '2000+' => l10n.codex_postBandTop,
  '1000-1999' => l10n.codex_postBandHot,
  '500-999' => l10n.codex_postBandWarm,
  '200-499' => l10n.codex_postBandMid,
  '50-199' => l10n.codex_postBandNiche,
  _ => l10n.codex_postBandRare,
};

String? _shortModel(String? model) => switch (model) {
  final String m when m.contains('diffusion-5') => 'V5',
  final String m when m.contains('diffusion-4-5') => 'V4.5',
  final String m when m.contains('diffusion-4') => 'V4',
  final String m when m.contains('diffusion-3') => 'V3',
  _ => model,
};

OnlineParams _mapParams(NaiImageMetadata metadata) => OnlineParams(
  model:
      ImageModels.modelDisplayNames[metadata.model] ??
      metadata.model ??
      metadata.source,
  shortModel: _shortModel(metadata.model),
  width: metadata.width,
  height: metadata.height,
  seed: metadata.seed,
  sampler: metadata.displaySampler,
  steps: metadata.steps,
  cfg: metadata.scale,
);

/// 将领域态 `CodexAtlasState` 投影为纯 UI 契约 `CodexViewData`。
CodexViewData mapCodexViewData({
  required CodexAtlasState state,
  required CodexAtlasNotifier notifier,
  required AppLocalizations l10n,
}) {
  final repo = notifier.repository;
  final activeBook = state.activeBook;
  final activeData = state.activeBookData;
  final styles = state.artistStyles;

  final books = [
    for (final b in state.codexes)
      CodexUiBook(
        id: b.id,
        volume: _volume(b.type),
        title: b.title,
        version: b.version,
        author: b.author,
        entryCount: b.entryCount,
        imagedCount: b.imagedCount,
        hasOriginal: b.hasAnyOriginal,
        hasFullOriginal: b.hasOriginal,
        hasPartialOriginal: !b.hasOriginal && b.originalSections.isNotEmpty,
        nsfw: b.nsfw,
        exampleModel: b.exampleModel,
        source: b.source,
        cover: b.cover.isNotEmpty
            ? onlineImage(
                repo.imageUrl(
                  b.id,
                  b.cover,
                  assetRev: b.coverRev,
                  book: b,
                ),
              )
            : null,
        loaded:
            state.loadedBooks[b.id] != null &&
            !state.loadedBooks[b.id]!.isOpeningPreview,
        updateFilters: [
          for (final u in b.updateFilters)
            CodexUiUpdateFilter(id: u.id, label: u.label, latest: u.latest),
        ],
      ),
  ];

  // 目录树构建
  final treeNodes = _buildTreeNodes(state, l10n);

  // 顶部分区列表
  final rootTree = activeData?.tree ?? activeBook?.tree ?? const [];
  final sections = [for (final node in rootTree) node.name];

  // 挑画师序号映射
  final pickOrderMap = <String, int>{
    for (var i = 0; i < state.pickedKeys.length; i++) state.pickedKeys[i]: i + 1,
  };

  CodexUiCard mapCard(CodexEntry entry) {
    final book = state.bookMeta(entry.codexId);
    final imgs = entry.normalizedImages;
    final first = imgs.firstOrNull;
    final w = first != null && first.width > 0 ? first.width : entry.imageWidth;
    final h =
        first != null && first.height > 0 ? first.height : entry.imageHeight;
    final aspect = w > 0 && h > 0 ? w / h : 0.72;
    final thumbUrl = entry.image.isNotEmpty
        ? repo.imageUrl(
            entry.effectiveAssetCodexId,
            entry.image,
            original: false,
            assetRev: entry.assetRev,
            book: book,
          )
        : '';
    String? styleTag;
    int? postCount;
    var isSingleArtist = false;
    if (entry.codexId == CodexArtistStyleIndex.styleCodexId && styles != null) {
      final rec = styles.artistForEntry(entry.id);
      if (rec != null) {
        isSingleArtist = true;
        postCount = rec.post;
        styleTag = styles.groupForArtist(rec)?.name;
      }
    }
    return CodexUiCard(
      key: entry.stableKey,
      codexId: entry.codexId,
      entryId: entry.id,
      title: entry.title,
      prompt: entry.tags,
      negative: entry.negative,
      note: entry.note,
      bookTitle: book?.title ?? entry.codexId,
      pathLabel: entry.path.join(' / '),
      thumb: onlineImage(thumbUrl),
      aspect: aspect,
      hasOriginal: entry.allowsOriginal(book),
      characterCount: entry.characterPrompts.length,
      mediaCount: imgs.isEmpty ? 0 : imgs.length,
      isNew: entry.isNew,
      isNsfw: entry.isNsfw,
      isR18g: entry.isR18g,
      favorited: state.isFavorited(entry.stableKey),
      pickOrder: pickOrderMap[entry.stableKey],
      styleTag: styleTag,
      postCount: postCount,
      isSingleArtist: isSingleArtist,
    );
  }

  final visibleCards = [
    for (final entry in state.visibleEntries) mapCard(entry),
  ];

  // 检查器详情
  CodexUiDetail? detail;
  final sel = state.selectedEntry;
  if (sel != null) {
    final book = state.bookMeta(sel.codexId);
    final card = mapCard(sel);
    final imgs = sel.normalizedImages;
    final mediaIdx = imgs.isEmpty
        ? 0
        : state.activeMediaIndex.clamp(0, imgs.length - 1);
    final uiMedia = [
      for (final im in imgs)
        () {
          final previewUrl = repo.imageUrl(
            sel.effectiveAssetCodexId,
            im.path,
            original: false,
            assetRev: sel.assetRev,
            book: book,
          );
          final allowOrig =
              sel.allowsOriginal(book) && im.hasOriginal && im.original.isNotEmpty;
          final origUrl = allowOrig
              ? repo.imageUrl(
                  sel.effectiveAssetCodexId,
                  im.original,
                  original: true,
                  assetRev: sel.assetRev,
                  book: book,
                )
              : '';
          return CodexUiMedia(
            thumb: onlineImage(previewUrl),
            display: onlineImage(previewUrl),
            original: onlineImage(origUrl),
            width: im.width > 0 ? im.width : sel.imageWidth,
            height: im.height > 0 ? im.height : sel.imageHeight,
            hasOriginal: allowOrig,
            prompt: im.rawTag.isNotEmpty ? im.rawTag : sel.tags,
            negative: im.negative ?? sel.negative,
          );
        }(),
    ];

    final activeMediaItem = imgs.isNotEmpty ? imgs[mediaIdx] : null;
    final promptRaw =
        activeMediaItem != null && activeMediaItem.rawTag.isNotEmpty
        ? activeMediaItem.rawTag
        : sel.tags;
    final promptDisplay = state.promptFormat == CodexPromptFormat.sd
        ? codexNaiToSd(promptRaw)
        : promptRaw;
    final rawTokens = codexSplitPromptTokens(promptRaw);
    final tagZhMap = state.tagZhFor(sel.codexId);
    final uiTokens = [
      for (var i = 0; i < rawTokens.length; i++)
        CodexUiToken(
          index: i,
          raw: rawTokens[i],
          display: state.promptFormat == CodexPromptFormat.sd
              ? codexNaiToSd(rawTokens[i])
              : rawTokens[i],
          zh: state.showTagZh
              ? codexLookupTagZh(rawTokens[i], tagZhMap)
              : null,
          tone: _tone(codexTokenTone(rawTokens[i])),
          selected: state.selectedTokenIndices.contains(i),
        ),
    ];

    final negativeText = activeMediaItem?.negative ?? sel.negative;
    final charList = activeMediaItem?.characterPrompts ?? sel.characterPrompts;

    // 多样本
    final specimens = [
      for (final sp in notifier.specimensFor(sel))
        CodexUiSpecimen(
          entryKey: sp.entry.stableKey,
          codexId: sp.entry.codexId,
          entryId: sp.entry.id,
          label: sp.sourceLabel,
          thumb: onlineImage(
            repo.imageUrl(
              sp.entry.effectiveAssetCodexId,
              sp.entry.image,
              assetRev: sp.entry.assetRev,
              book: book,
            ),
          ),
          active: sp.entry.id == sel.id,
          hasOriginal: sp.hasOriginal,
        ),
    ];

    // 画风元数据与 NAI v5 识别评估
    String? styleParentName;
    String? styleGroupName;
    String styleGroupDesc = '';
    int? styleParentIndex;
    int? styleGroupIndex;
    var styleTags = const <String>[];
    var isRepresentative = false;
    int? postCount;
    CodexUiArtistRank? artistRank;
    if (sel.codexId == CodexArtistStyleIndex.styleCodexId && styles != null) {
      final rec = styles.artistForEntry(sel.id);
      if (rec != null) {
        postCount = rec.post;
        isRepresentative = rec.isRep || rec.isFamous;
        final g = styles.groupForArtist(rec);
        if (g != null) {
          styleGroupName = g.name;
          styleGroupIndex = g.index;
          styleGroupDesc = g.desc;
          styleTags = g.tags;
          final p = styles.parentForGroup(g);
          styleParentName = p?.name;
          styleParentIndex = p?.index;
        }
        final sampleEntry = rec.rankSampleId.isNotEmpty
            ? notifier.lookupEntry(
                CodexArtistStyleIndex.styleCodexId,
                rec.rankSampleId,
              )
            : null;
        final sampleLabel = sampleEntry != null && sampleEntry.path.length > 1
            ? sampleEntry.path[1].replaceAll(RegExp(r'\(.*?\)|（.*?）'), '').trim()
            : '';
        artistRank = CodexUiArtistRank(
          rank: sampleEntry != null ? rec.rank : null,
          seenAs: rec.seenAs,
          sampleEntryKey: sampleEntry?.stableKey ?? '',
          sampleSourceLabel: sampleLabel,
          isCurrentSample: sampleEntry?.id == sel.id,
        );
      }
    }

    // 反查用过 TA 的画风串 + 常用权重中位数
    final weightStats = notifier.artistWeightStatsFor(sel);
    final usedInStrings = [
      for (final ref in notifier.artistStringsFor(sel))
        () {
          final targetEntry = notifier.lookupEntry(ref.codexId, ref.entryId);
          return CodexUiStringRef(
            codexId: ref.codexId,
            entryId: ref.entryId,
            bookTitle: state.bookMeta(ref.codexId)?.title ?? ref.codexId,
            title: targetEntry?.title ?? '',
            weight: ref.weight,
            memberCount: ref.memberCount,
            thumb: onlineImage(
              repo.imageUrl(
                ref.assetCodexId,
                ref.image,
                assetRev: ref.assetRev,
                book: state.bookMeta(ref.codexId),
              ),
            ),
          );
        }(),
    ];

    // Kaloscope 3.0 相似画风
    final nearArtists = [
      for (final n in notifier.nearArtistsFor(sel))
        CodexUiNearArtist(
          entryId: n.entryId,
          title: n.title,
          tags: n.tags,
          groupName: n.groupName,
          post: n.post,
          thumb: onlineImage(
            repo.imageUrl(
              CodexArtistStyleIndex.styleCodexId,
              n.image,
              assetRev: n.assetRev,
              book: state.bookMeta(CodexArtistStyleIndex.styleCodexId),
            ),
          ),
        ),
    ];

    final parseKey = state.parseKeyFor(sel.stableKey, mediaIdx);
    final parsedMeta = state.parsedOriginals[parseKey];
    final hasParsedKey = state.parsedOriginals.containsKey(parseKey);
    final parseError = state.parseErrors[parseKey] ??
        (hasParsedKey && parsedMeta == null
            ? l10n.codex_parseOriginalEmpty
            : null);

    final entryTypeLabel = card.isSingleArtist
        ? l10n.codex_typeSingleArtist
        : switch (book?.type) {
            CodexVolumeType.string => l10n.codex_typeStyleString,
            CodexVolumeType.composition => l10n.codex_typeComposition,
            CodexVolumeType.pack => l10n.codex_typePack,
            _ => l10n.codex_typeCodex,
          };

    final pathCrumbs = <CodexUiCrumb>[
      if (card.isSingleArtist &&
          state.artistDivision == CodexArtistDivision.style &&
          styleParentName != null) ...[
        CodexUiCrumb(
          label: styleParentName,
          pathKey: styleParentIndex != null ? 'parent:$styleParentIndex' : null,
        ),
        if (styleGroupName != null)
          CodexUiCrumb(
            label: styleGroupName,
            pathKey: styleGroupIndex != null ? 'group:$styleGroupIndex' : null,
          ),
      ] else
        for (var i = 0; i < sel.path.length; i++)
          CodexUiCrumb(
            label: sel.path[i],
            pathKey: 'path:${sel.path.sublist(0, i + 1).join('\u0000')}',
          ),
    ];

    detail = CodexUiDetail(
      card: card,
      media: uiMedia,
      activeMediaIndex: mediaIdx,
      showOriginal: state.showOriginal,
      specimens: specimens,
      tokens: uiTokens,
      promptRaw: promptRaw,
      promptDisplay: promptDisplay,
      negative: negativeText,
      characters: [
        for (final ch in charList)
          CodexUiCharPrompt(
            label: ch.label,
            prompt: ch.prompt,
            negative: ch.negative,
          ),
      ],
      note: sel.note,
      credit: sel.credit,
      path: sel.path,
      styleParentName: styleParentName,
      styleParentPathKey: styleParentIndex != null
          ? 'parent:$styleParentIndex'
          : null,
      styleGroupName: styleGroupName,
      styleGroupPathKey: styleGroupIndex != null
          ? 'group:$styleGroupIndex'
          : null,
      styleGroupDesc: styleGroupDesc,
      styleTags: styleTags,
      isRepresentative: isRepresentative,
      postCount: postCount,
      medianWeight: weightStats?.median,
      weightStringCount: weightStats?.count ?? 0,
      artistRank: artistRank,
      usedInStrings: usedInStrings,
      nearArtists: nearArtists,
      loadingNearArtists: state.loadingNearArtists,
      parsedParams: parsedMeta != null ? _mapParams(parsedMeta) : null,
      parsingOriginal: state.parsingOriginals.contains(parseKey),
      parseError: parseError,
      sourceUrl:
          'https://novelai.quicktagcloud.com/?c=${Uri.encodeQueryComponent(sel.codexId)}&id=${Uri.encodeQueryComponent(sel.id)}',
      entryTypeLabel: entryTypeLabel,
      latestBatch: sel.updateBatches.isNotEmpty ? sel.updateBatches.last : '',
      pathCrumbs: pathCrumbs,
    );
  }

  // Tag 中转站映射
  final activePlan = state.activeRelayPlan;
  final relay = CodexUiRelay(
    open: state.relayOpen,
    channel: _channel(state.relayChannel),
    format: _format(state.relayFormat),
    pool: [
      for (final p in state.relayPool)
        CodexUiRelayPoolItem(
          id: p.id,
          title: p.title,
          prompt: p.prompt,
          hasNegative: p.negative.trim().isNotEmpty,
          thumb: onlineImage(p.thumbUrl),
        ),
    ],
    plans: [
      for (final plan in state.relayPlans)
        CodexUiRelayPlan(
          id: plan.id,
          name: plan.name,
          positive: [
            for (final b in plan.positive)
              CodexUiRelayBlock(
                id: b.id,
                label: b.label,
                tag: b.tag,
                weight: b.weight,
              ),
          ],
          negative: [
            for (final b in plan.negative)
              CodexUiRelayBlock(
                id: b.id,
                label: b.label,
                tag: b.tag,
                weight: b.weight,
              ),
          ],
        ),
    ],
    activePlanId: activePlan.id,
    compiledPositive: codexCompileRelayBlocks(
      activePlan.positive,
      state.relayFormat,
    ),
    compiledNegative: codexCompileRelayBlocks(
      activePlan.negative,
      state.relayFormat,
    ),
  );

  // V5 画风大类/小组描述横幅
  CodexUiStyleBanner? styleBanner;
  if (state.browseMode == CodexBrowseMode.browse &&
      state.usesV5SingleDivision &&
      state.artistDivision == CodexArtistDivision.style &&
      styles != null &&
      state.selectedPath != null) {
    final key = state.selectedPath!;
    if (key.startsWith('parent:')) {
      final pIdx = int.tryParse(key.substring(7));
      final parent = pIdx != null
          ? styles.parents.where((p) => p.index == pIdx).firstOrNull
          : null;
      if (parent != null) {
        styleBanner = CodexUiStyleBanner(
          title: parent.name,
          desc: parent.desc,
          artistCount: parent.size,
        );
      }
    } else if (key.startsWith('group:')) {
      final gIdx = int.tryParse(key.substring(6));
      final group = gIdx != null && gIdx >= 0 && gIdx < styles.groups.length
          ? styles.groups[gIdx]
          : null;
      if (group != null) {
        final parent = styles.parentForGroup(group);
        styleBanner = CodexUiStyleBanner(
          title: parent != null ? '${parent.name} › ${group.name}' : group.name,
          desc: group.desc,
          tags: group.tags,
          artistCount: group.size,
        );
      }
    }
  }

  // 顶部筛选行面包屑
  final breadcrumbs = _buildBreadcrumbs(state, activeBook, styles, l10n);
  final totalSiteEntries = state.codexes.fold<int>(
    0,
    (sum, b) => sum + b.entryCount,
  );
  final showCharFilter =
      state.browseMode == CodexBrowseMode.siteSearch ||
      state.searchAllSite ||
      state.activeBookId == 'suozhang_nai5' ||
      state.activeBookId == 'nai5_community_pack' ||
      (activeData?.entries.any((e) => e.characterPrompts.isNotEmpty) ?? false);

  return CodexViewData(
    bootstrapping: state.bootstrapping,
    bootstrapError: state.bootstrapError,
    releaseShort: state.release?.shortRelease ?? '',
    viaProxy: state.release?.viaProxy ?? false,
    fromDiskCache: state.release?.fromDiskCache ?? false,
    codexes: books,
    activeBookId: state.activeBookId,
    activeBookLoading: state.isActiveBookLoading,
    activeBookOpeningPreview: activeData?.isOpeningPreview ?? false,
    activeBookError: state.activeBookError,
    mode: _mode(state.browseMode),
    sections: sections,
    activeSection: state.activeSection,
    supportsV5Division: state.usesV5SingleDivision,
    division: _division(state.artistDivision),
    tree: treeNodes,
    selectedPath: state.selectedPath,
    expandedNodes: state.expandedNodes,
    query: state.query,
    searchAllSite: state.searchAllSite,
    updateBatch: state.updateBatch,
    onlyOriginal: state.onlyOriginal,
    onlyChars: state.onlyChars,
    viewStyle: _viewStyle(state.viewStyle),
    allowNsfw: state.allowNsfw,
    allowR18g: state.allowR18g,
    totalFiltered: state.filteredEntries.length,
    items: visibleCards,
    hasMore: state.hasMoreVisible,
    siteSearchLoading: state.siteSearchLoading,
    siteSearchLoadedBooks: state.siteSearchLoadedBooks,
    siteSearchTotalBooks: state.siteSearchTotalBooks,
    selectedKey: state.selectedKey,
    detail: detail,
    promptFormat: _format(state.promptFormat),
    showTagZh: state.showTagZh,
    picking: state.picking,
    pickedKeys: state.pickedKeys,
    pickOnly: state.pickOnly,
    relay: relay,
    totalFavorites: state.favoriteSnapshots.length,
    ungroupedFavorites: state.ungroupedFavoriteCount,
    collections: [
      for (final col in state.collections)
        CodexUiFavCollection(
          id: col.id,
          name: col.name,
          count: col.keys.where(state.favoriteSnapshots.containsKey).length,
        ),
    ],
    activeCollectionId: state.activeCollectionId,
    recentCount: state.recentEntries.length,
    about: CodexUiAbout(
      intro: state.about.intro,
      links: [
        for (final l in state.about.links)
          CodexUiAboutLink(label: l.label, url: l.url, desc: l.desc),
      ],
      credits: state.about.credits,
      tips: state.about.tips,
    ),
    styleBanner: styleBanner,
    breadcrumbs: breadcrumbs,
    totalSiteEntries: totalSiteEntries,
    showCharFilter: showCharFilter,
  );
}

List<String> _buildBreadcrumbs(
  CodexAtlasState state,
  CodexBookMeta? activeBook,
  CodexArtistStyleIndex? styles,
  AppLocalizations l10n,
) {
  if (state.browseMode == CodexBrowseMode.favorites) {
    final colName = state.activeCollectionId == null
        ? l10n.online_all
        : state.activeCollectionId == ''
        ? l10n.online_ungrouped
        : state.collections
                  .where((c) => c.id == state.activeCollectionId)
                  .firstOrNull
                  ?.name ??
              l10n.online_all;
    return [l10n.codex_modeFavorites, colName];
  }
  if (state.browseMode == CodexBrowseMode.recent) {
    return [l10n.codex_modeRecent];
  }
  if (state.browseMode == CodexBrowseMode.siteSearch || state.searchAllSite) {
    return [l10n.codex_scopeSite];
  }
  final out = <String>[
    if (activeBook != null) activeBook.title,
  ];
  if (state.usesV5SingleDivision) {
    final divLabel = switch (state.artistDivision) {
      CodexArtistDivision.style => l10n.codex_divStyle,
      CodexArtistDivision.post => l10n.codex_divPost,
      CodexArtistDivision.source => l10n.codex_divSource,
    };
    out.add('${l10n.codex_typeSingleArtist} · $divLabel');
  } else if (state.activeSection != null) {
    out.add(state.activeSection!);
  }
  final path = state.selectedPath;
  if (path != null && path.isNotEmpty) {
    if (path.startsWith('parent:') && styles != null) {
      final pIdx = int.tryParse(path.substring(7));
      final p = pIdx != null
          ? styles.parents.where((x) => x.index == pIdx).firstOrNull
          : null;
      if (p != null) out.add(p.name);
    } else if (path.startsWith('group:') && styles != null) {
      final gIdx = int.tryParse(path.substring(6));
      if (gIdx != null && gIdx >= 0 && gIdx < styles.groups.length) {
        final g = styles.groups[gIdx];
        final p = styles.parentForGroup(g);
        if (p != null) out.add(p.name);
        out.add(g.name);
      }
    } else if (path.startsWith('band:')) {
      out.add(_postBandLabel(l10n, path.substring(5)));
    } else if (path.startsWith('path:')) {
      for (final seg in path.substring(5).split('\u0000')) {
        if (seg.isNotEmpty && (out.isEmpty || out.last != seg)) {
          out.add(seg);
        }
      }
    }
  }
  return out;
}

List<CodexUiTreeNode> _buildTreeNodes(
  CodexAtlasState state,
  AppLocalizations l10n,
) {
  if (state.usesV5SingleDivision && state.artistStyles != null) {
    final styles = state.artistStyles!;
    if (state.artistDivision == CodexArtistDivision.style) {
      return [
        for (final parent in styles.parents)
          CodexUiTreeNode(
            key: 'parent:${parent.index}',
            label: parent.name,
            count: parent.size,
            subtitle: parent.desc,
            children: [
              for (final gIdx in parent.groups)
                if (gIdx >= 0 && gIdx < styles.groups.length)
                  CodexUiTreeNode(
                    key: 'group:$gIdx',
                    label: styles.groups[gIdx].name,
                    count: styles.groups[gIdx].size,
                    subtitle: styles.groups[gIdx].desc,
                  ),
            ],
          ),
      ];
    }
    if (state.artistDivision == CodexArtistDivision.post) {
      return [
        for (final band in kCodexPostBands)
          CodexUiTreeNode(
            key: 'band:${band.id}',
            label: _postBandLabel(l10n, band.id),
            count: styles.artists.where((a) => band.matches(a.post)).length,
          ),
      ];
    }
  }

  final rawTree =
      state.activeBookData?.tree ?? state.activeBook?.tree ?? const [];
  List<CodexTreeNode> roots = rawTree;
  var prefix = const <String>[];
  if (state.activeSection != null) {
    final secNode = rawTree
        .where((n) => n.name == state.activeSection)
        .firstOrNull;
    if (secNode != null && secNode.children.isNotEmpty) {
      roots = secNode.children;
      prefix = [secNode.name];
    }
  }

  CodexUiTreeNode convert(CodexTreeNode node, List<String> path) {
    final nextPath = [...path, node.name];
    return CodexUiTreeNode(
      key: 'path:${nextPath.join('\u0000')}',
      label: node.name,
      count: node.count,
      children: [
        for (final ch in node.children) convert(ch, nextPath),
      ],
    );
  }

  return [for (final node in roots) convert(node, prefix)];
}
