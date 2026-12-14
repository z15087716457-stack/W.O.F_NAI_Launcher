part of 'text_studio_models.dart';

/// [scene] includes the prose digest as well as the retry index. [branch]
/// points to the leaf where the reader made a choice about an earlier scene.
typedef StoryArtPoint = ({String story, String branch, String scene});

String _sceneVersion(TextStoryBlock block) =>
    '${TextWorldline.key(block)}@${sha256.convert(utf8.encode(block.activeText))}';

class StoryArtPage {
  const StoryArtPage({
    this.suggested = false,
    this.title = '',
    this.prompt = '',
    this.candidates = const [],
    this.adopted = const [],
    this.collapsed = false,
  });
  final String title, prompt;
  final List<String> candidates, adopted;
  final bool collapsed, suggested;

  factory StoryArtPage.legacy(TextSceneIllustration? original) =>
      original == null
      ? const StoryArtPage()
      : StoryArtPage(
          title: original.title,
          prompt: original.prompt,
          collapsed: original.collapsed,
          candidates: original.paths,
          adopted: original.paths,
        );

  StoryArtPage copyWith({
    bool? suggested,
    String? title,
    String? prompt,
    List<String>? candidates,
    List<String>? adopted,
    bool? collapsed,
  }) => StoryArtPage(
    suggested: suggested ?? this.suggested,
    title: title ?? this.title,
    prompt: prompt ?? this.prompt,
    candidates: candidates ?? this.candidates,
    adopted: adopted ?? this.adopted,
    collapsed: collapsed ?? this.collapsed,
  );
  StoryArtPage offer(Iterable<String> files) =>
      copyWith(candidates: {...candidates, ...files}.toList());
  TextSceneIllustration? get picture => adopted.isEmpty
      ? null
      : TextSceneIllustration(
          title: title,
          imagePath: adopted.first,
          additional: adopted.skip(1).toList(),
          collapsed: collapsed,
        );
  Map<String, dynamic> toJson() => {
    if (suggested) 'suggested': true,
    'title': title,
    'prompt': prompt,
    'candidates': candidates,
    'adopted': adopted,
    'collapsed': collapsed,
  };
  factory StoryArtPage.fromJson(Map<String, dynamic> data) => StoryArtPage(
    suggested: data['suggested'] ?? false,
    title: data['title'],
    prompt: data['prompt'],
    candidates: List<String>.from(data['candidates']),
    adopted: List<String>.from(data['adopted']),
    collapsed: data['collapsed'],
  );
}

class StoryAlbum {
  const StoryAlbum({this.pages = const {}, this.suggestions = true});

  /// Leaf key -> prose version -> draft and ordered selection. No copy of
  /// the shared text, no private image path in the GM or export projection.
  final Map<String, Map<String, StoryArtPage>> pages;
  final bool suggestions;
  bool get empty => pages.isEmpty && suggestions;
  StoryAlbum suggest(bool enabled) =>
      StoryAlbum(pages: pages, suggestions: enabled);
  StoryAlbum write(StoryArtPoint point, StoryArtPage page) => StoryAlbum(
    suggestions: suggestions,
    pages: {
      ...pages,
      point.branch: {...?pages[point.branch], point.scene: page},
    },
  );
  Map<String, StoryArtPage> onPath(List<TextStoryBlock> path) {
    if (pages.isEmpty) return const {};
    return {for (final step in path) ...?pages[TextWorldline.key(step)]};
  }

  StoryArtPage at(TextStory story, TextStoryBlock block) {
    final key = _sceneVersion(block);
    for (final step in story.blocks.reversed) {
      final version = pages[TextWorldline.key(step)]?[key];
      if (version != null) return version;
    }
    return StoryArtPage.legacy(block.originalArt);
  }

  Map<String, dynamic> toJson() => {'suggestions': suggestions, 'pages': pages};
  factory StoryAlbum.fromJson(Map<String, dynamic> data) => StoryAlbum(
    suggestions: data['suggestions'],
    pages: {
      for (final row in (data['pages'] as Map<String, dynamic>).entries)
        row.key: {
          for (final item in (row.value as Map<String, dynamic>).entries)
            item.key: StoryArtPage.fromJson(item.value),
        },
    },
  );
}

extension StoryPictures on TextStory {
  StoryArtPoint artPoint(TextStoryBlock block) => (
    story: id,
    branch: TextWorldline.key(blocks.last),
    scene: _sceneVersion(block),
  );

  /// Presentation projection. Never assign it back to storage.
  Set<String> get recommendedPictures {
    if (!timeline.album.suggestions || timeline.album.pages.isEmpty) {
      return const {};
    }
    final pages = timeline.album.onPath(blocks);
    final keys = {
      for (final e in pages.entries)
        if (e.value.suggested) e.key.split('@').first,
    };
    return {
      for (final b in blocks)
        if (keys.contains(TextWorldline.key(b)) &&
            pages[_sceneVersion(b)]?.suggested == true)
          TextWorldline.key(b),
    };
  }

  List<TextStoryBlock> get illustratedBlocks {
    final pages = timeline.album.onPath(blocks);
    if (pages.isEmpty &&
        !blocks.any((b) => b.illustration != null && b.originalArt == null)) {
      return blocks;
    }
    final ids = {for (final version in pages.keys) version.split('@').first};
    return [
      for (final block in blocks)
        block.withPicture(
          ids.contains(TextWorldline.key(block))
              ? pages[_sceneVersion(block)]
              : null,
        ),
    ];
  }

  /// The album can also locate art on a parked line. Include its actual
  /// picture on the selected version without changing the live line.
  Iterable<TextStoryBlock> get albumEntries sync* {
    final seen = <(String, String?)>{};
    final edges = timeline.edges(this);
    final result = <TextStoryBlock>[];
    void add(TextStoryBlock b, TextSceneIllustration? picture) {
      if (picture == null) return;
      for (final file in picture.paths.isEmpty ? [null] : picture.paths) {
        if (!seen.add((TextWorldline.key(b), file))) continue;
        result.add(b.copyWith(illustration: picture.copyWith(imagePath: file)));
      }
    }

    for (final b in illustratedBlocks) {
      add(b, b.illustration);
    }
    for (final e in timeline.parked.values) {
      add(e.block, e.block.originalArt);
    }
    final active = {for (final b in blocks) TextWorldline.key(b)};
    for (final row in timeline.album.pages.entries) {
      if (active.contains(row.key)) continue;
      for (final item in row.value.entries) {
        final key = item.key.split('@').first;
        final split = key.lastIndexOf(':');
        final b = edges[key.substring(0, split)]?.block;
        if (b == null) continue;
        final variant = b.copyWith(
          branchIndex: int.parse(key.substring(split + 1)),
        );
        if (item.key == _sceneVersion(variant)) {
          add(variant, item.value.picture);
        }
      }
    }
    final order = {for (final (i, b) in result.indexed) b: i};
    result.sort((a, b) {
      final byTime = a.createdAt.compareTo(b.createdAt);
      return byTime == 0 ? order[a]!.compareTo(order[b]!) : byTime;
    });
    yield* result;
  }

  /// Earlier prompts deliberately omit current memories, world book,
  /// director notes, later costume changes and other routes.
  String cameraBrief(TextStoryBlock block) {
    final i = blocks.indexWhere((b) => b.id == block.id);
    if (i < 0) return '';
    final text = TextNarrativeStageParser.stripNarrativeStageMarkup(
      block.activeText,
    ).trim();
    final stage = block.stageVisualSnapshotAfter;
    return [
      text,
      if (stage != null && stage.isNotEmpty) stage.toCompactContextSummary(),
    ].join('\n');
  }
}

extension StoryArtVersion on TextStoryBlock {
  TextSceneIllustration? get originalArt =>
      (illustrationVersion ?? branchIndex) == branchIndex ? illustration : null;
  TextStoryBlock withPicture(StoryArtPage? page) {
    if (page == null && originalArt == illustration) return this;
    final value = page == null ? originalArt : page.picture;
    return copyWith(illustration: value, clearIllustration: value == null);
  }
}
