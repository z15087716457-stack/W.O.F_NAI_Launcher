import 'dart:io';

import 'package:file/memory.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:nai_launcher/core/autocomplete/autocomplete_providers.dart';
import 'package:nai_launcher/core/autocomplete/completion_models.dart';
import 'package:nai_launcher/core/autocomplete/cooccurrence_completion_source.dart';
import 'package:nai_launcher/core/autocomplete/tag_catalog_repository.dart';
import 'package:nai_launcher/core/autocomplete/unified_tag_repository.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/rag/rag_client.dart';
import 'package:nai_launcher/core/rag/rag_settings.dart';
import 'package:nai_launcher/core/rag/rag_text_search.dart';
import 'package:nai_launcher/core/rag/rag_tag_search.dart';
import 'package:nai_launcher/core/tag_expansion/local_tag_expansion_service.dart';
import 'package:nai_launcher/presentation/providers/local_tag_expansion_provider.dart';
import 'package:nai_launcher/core/tag_expansion/tag_semantics_repository.dart';
import 'package:nai_launcher/presentation/providers/auto_tag_translation_controller.dart';
import 'package:nai_launcher/core/wiki/tag_wiki_repository.dart';
import 'package:nai_launcher/core/wiki/wiki_directory.dart';
import 'package:nai_launcher/core/wiki/wiki_example_repository.dart';
import 'package:nai_launcher/core/wiki/wiki_tag_links.dart';
import 'package:nai_launcher/data/models/prompt_block/prompt_block.dart';
import 'package:nai_launcher/presentation/providers/prompt_block_library_provider.dart';
import 'package:nai_launcher/presentation/providers/rag_provider.dart';
import 'package:nai_launcher/presentation/screens/tag_wiki/tag_wiki_screen.dart';
import 'package:nai_launcher/presentation/widgets/autocomplete/tag_meaning.dart';
import 'package:nai_launcher/presentation/widgets/common/related_tags_icon.dart';
import 'package:nai_launcher/presentation/widgets/common/wiki_example_gallery.dart';
import 'package:nai_launcher/presentation/widgets/tag_expansion/tag_expansion_wrapper.dart';

import 'readme_data.dart';

const _catalogSpecs = [
  ('starry_sky', '星空', 428000, TagCategory.general),
  ('night_sky', '夜空', 316000, TagCategory.general),
  ('milky_way', '银河', 62400, TagCategory.general),
  ('shooting_star', '流星', 48100, TagCategory.general),
  ('glowing', '发光', 265000, TagCategory.general),
  ('moonlight', '月光', 142000, TagCategory.general),
  ('soft_lighting', '柔和光影', 118000, TagCategory.general),
  ('blue_theme', '蓝色调', 154000, TagCategory.general),
  ('glowing_flowers', '发光花朵', 29400, TagCategory.general),
  ('depth_of_field', '景深', 389000, TagCategory.general),
  ('long_hair', '长发', 1820000, TagCategory.general),
  ('night', '夜晚', 612000, TagCategory.general),
  ('flower', '花朵', 745000, TagCategory.general),
];

const _relatedSpecs = [
  ('milky_way', '银河', 62400, TagCategory.general),
  ('shooting_star', '流星', 48100, TagCategory.general),
  ('crescent_moon', '新月', 89200, TagCategory.general),
  ('moonlight', '月光', 142000, TagCategory.general),
  ('lens_flare', '镜头光晕', 94300, TagCategory.general),
  ('water_reflection', '水面反射', 53600, TagCategory.general),
  ('light_particles', '光点粒子', 127000, TagCategory.general),
  ('scenery', '风景', 412000, TagCategory.general),
];

final genericTags = [for (final s in _catalogSpecs) s.$1];

CompletionCandidate _candidateFromSpec(
  (String, String, int, TagCategory) spec, {
  String locale = 'zh',
}) => CompletionCandidate(
  canonicalTag: spec.$1,
  category: spec.$4,
  postCount: spec.$3,
  translation: locale == 'zh' ? spec.$2 : null,
  matchKind: CompletionMatchKind.englishPrefix,
  sources: const {CompletionSourceKind.base},
);

CompletionCandidate tag(String name, {String locale = 'zh'}) {
  for (final s in [..._catalogSpecs, ..._relatedSpecs]) {
    if (s.$1 == name) return _candidateFromSpec(s, locale: locale);
  }
  return CompletionCandidate(
    canonicalTag: name,
    category: TagCategory.general,
    postCount: 180000,
    matchKind: CompletionMatchKind.englishPrefix,
    sources: const {CompletionSourceKind.base},
  );
}

class Tags extends UnifiedTagRepository implements CompletionSource {
  Tags(this.locale)
    : super(
        catalog: TagCatalogRepository(),
        runtime: () async =>
            throw StateError('No real database in README capture'),
      );
  final String locale;

  @override
  Future<List<CompletionCandidate>> browse({
    TagCategory? category,
    bool? hasWiki,
    bool alphabetical = false,
    int offset = 0,
    int limit = 80,
  }) async => [
    for (final s in _catalogSpecs) _candidateFromSpec(s, locale: locale),
  ].skip(offset).take(limit).toList();

  @override
  Future<int> count({TagCategory? category, bool? hasWiki}) async =>
      _catalogSpecs.length;

  @override
  Future<List<CompletionCandidate>> search(CompletionQuery query) async => [
    for (final s in _catalogSpecs)
      if (s.$1.contains(query.token)) _candidateFromSpec(s, locale: locale),
  ];

  @override
  Future<List<CompletionCandidate>> searchContains(
    String input, {
    int limit = 20,
  }) async => [
    for (final s in _catalogSpecs)
      if (s.$1.contains(input) || s.$2.contains(input))
        _candidateFromSpec(s, locale: locale),
  ].take(limit).toList();

  @override
  Future<List<CompletionCandidate>> byNames(Iterable<String> names) async => [
    for (final name in names) tag(name, locale: locale),
  ];
}

class Wiki implements TagWikiRepository {
  Wiki(this.d);
  final ReadmeData d;

  @override
  Future<TagWikiEntry?> find(String name) async => TagWikiEntry(
    tag: name,
    sourceUrl: 'https://example.com/wiki/$name',
    body: d.tr(
      '## 星空\n\n画面中有大量清晰可见的星点与夜空层次，常用于表现晴朗的夜空或梦幻光影场景。\n\n### 示例配图\n\n* !post #11: 花海与深蓝银河夜空\n* !post #12: 暮色水面的暖金柔光\n* !post #13: 开阔仰视晴空构图\n\n### 使用建议\n\n可搭配 [night](wiki:night)、[moonlight](wiki:moonlight) 与 [glowing](wiki:glowing)，增强冷暖光影层次。\n\n### 相关标签\n\n* [night_sky](wiki:night_sky)\n* [milky_way](wiki:milky_way)\n* [shooting_star](wiki:shooting_star)\n* [soft_lighting](wiki:soft_lighting)',
      '## Starry sky\n\nA clear night sky filled with visible stars, often used for atmospheric night scenes and luminous lighting.\n\n### Examples\n\n* !post #11: Glowing flowers under a deep starry sky\n* !post #12: Warm dusk lighting across calm water\n* !post #13: Wide upward sky framing\n\n### Usage\n\nCombine with [night](wiki:night), [moonlight](wiki:moonlight) and [glowing](wiki:glowing) for crisp atmospheric depth.\n\n### Related tags\n\n* [night_sky](wiki:night_sky)\n* [milky_way](wiki:milky_way)\n* [shooting_star](wiki:shooting_star)\n* [soft_lighting](wiki:soft_lighting)',
    ),
  );
}

class Cooccurrence extends CooccurrenceCompletionSource {
  Cooccurrence(this.locale)
    : super.withLoader(
        () async => throw StateError('No real cooccurrence database'),
        catalog: TagCatalogRepository(),
      );
  final String locale;

  @override
  Future<List<CompletionCandidate>> search(CompletionQuery query) async => [
    for (final s in _relatedSpecs) _candidateFromSpec(s, locale: locale),
  ];
}

class Blocks extends PromptBlockLibraryNotifier {
  @override
  Future<PromptBlockLibraryState> build() async =>
      PromptBlockLibraryState(blocks: <PromptBlock>[], folders: []);
}

class Auto extends ChangeNotifier implements AutoTagTranslationController {
  @override
  String? wikiFor(String tag) => null;
  @override
  bool get enabled => false;
  @override
  int get activeRequests => 0;
  @override
  bool isWikiTranslating(String tag) => false;
  @override
  Object? noSuchMethod(Invocation invocation) => null;
}

class EnabledSettings extends RagSettingsController {
  @override
  RagSettings build() => const RagSettings(enabled: true);
}

class FakeRag extends RagController {
  FakeRag(this.locale);
  final String locale;

  @override
  RagStatus build() => const RagStatus(
    phase: 'ready',
    indexed: 53860,
    total: 53860,
    sources: {
      RagSource.wiki: RagStatus(phase: 'ready', indexed: 240, total: 240),
    },
  );

  @override
  Future<List<RagSearchHit>> searchText(
    RagTextQuery query, {
    required RagCancellation cancellation,
    bool throwOnError = false,
  }) async => const [
    RagSearchHit(
      id: 'starry_sky',
      title: 'Starry sky',
      snippet: 'A clear sky filled with stars.',
      section: 'article',
    ),
  ];

  @override
  Future<List<CompletionCandidate>> searchTags({
    required String query,
    required Set<String> existing,
    required RagCancellation cancellation,
    int limit = 40,
    RagTagSearchOptions tagOptions = const RagTagSearchOptions(),
    bool throwOnError = false,
  }) async => [
    for (final s in _catalogSpecs.take(10))
      _candidateFromSpec(
        s,
        locale: locale,
      ).copyWith(retrievalOrigins: const ['rag:semantic'], score: .92),
  ];
}

class _ReadmeWikiImageCache extends Fake implements BaseCacheManager {
  _ReadmeWikiImageCache(this.filesById);
  final Map<String, Uint8List> filesById;

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) async* {
    final match = RegExp(r'/(\d+)\.').firstMatch(url);
    final id = match?.group(1) ?? '11';
    final bytes = filesById[id] ?? filesById.values.first;
    yield FileInfo(
      MemoryFileSystem().file('wiki-$id.jpg')..writeAsBytesSync(bytes),
      FileSource.Cache,
      DateTime(2030),
      url,
    );
  }

  @override
  Future<void> removeFile(String key) async {}
}

Map<String, dynamic> _postMeta(int id) => {
  'id': id,
  'media_asset': {
    'variants': [
      {'type': '360x360', 'url': 'https://cdn.donmai.us/post/$id.jpg'},
      {'type': '720x720', 'url': 'https://cdn.donmai.us/post/$id.webp'},
    ],
  },
};

List<Override> overrides(ReadmeData d) {
  final sampleBytes = <String, Uint8List>{
    '11': File('.dart_tool/readme-shots/images/s07.jpg').readAsBytesSync(),
    '12': File('.dart_tool/readme-shots/images/s02.jpg').readAsBytesSync(),
    '13': File('.dart_tool/readme-shots/images/s18.jpg').readAsBytesSync(),
  };
  final tagsRepo = Tags(d.locale);
  final relatedRepo = Cooccurrence(d.locale);
  return [
    ragSettingsProvider.overrideWith(EnabledSettings.new),
    ragControllerProvider.overrideWith(() => FakeRag(d.locale)),
    unifiedTagRepositoryProvider.overrideWith((ref) => tagsRepo),
    tagWikiRepositoryProvider.overrideWith((ref) => Wiki(d)),
    cooccurrenceCompletionSourceProvider.overrideWithValue(relatedRepo),
    autoTagTranslationProvider.overrideWith((ref) => Auto()),
    wikiTagLinksProvider.overrideWithValue(
      WikiTagLinks(exactLookup: (_) async => {}),
    ),
    tagMeaningProfileProvider.overrideWith((ref, canonical) async {
      if (d.locale != 'zh') return null;
      return TagSemanticProfile(
        tag: canonical,
        coreZh: '星空',
        synonymsZh: const ['繁星夜空', '满天星辰', '星夜'],
        summaryZh: '布满清晰星点的夜空场景，常与银河、月光、发光花朵等冷调氛围词组合。',
        sourceCategory: 0,
        sourcePostCount: 428000,
      );
    }),
    wikiExampleImageCacheProvider.overrideWithValue(
      _ReadmeWikiImageCache(sampleBytes),
    ),
    wikiExampleRepositoryProvider.overrideWithValue(
      WikiExampleRepository(
        fetchWiki: (name, {cancelToken}) async => {
          'body': (await Wiki(d).find(name))?.body ?? '',
        },
        fetchPosts: (ids, {cancelToken}) async => [
          for (final id in ids) _postMeta(id),
        ],
      ),
    ),
    promptBlockLibraryNotifierProvider.overrideWith(Blocks.new),
    localTagExpansionServiceProvider.overrideWithValue(
      LocalTagExpansionService(
        catalog: tagsRepo,
        relatedTags: relatedRepo,
        substringSearch: (s, {limit = 20}) =>
            tagsRepo.searchContains(s, limit: limit),
        popularSearch: ({limit = 12}) async => [
          for (final s in _catalogSpecs.take(limit))
            _candidateFromSpec(s, locale: d.locale),
        ],
      ),
    ),
  ];
}

void setUpSemanticFakes() {
  setUp(() async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({
      StorageKeys.hasSeenLocalGalleryTip: true,
    });
    await Hive.openBox(StorageKeys.settingsBox, bytes: Uint8List(0));
  });
  tearDown(Hive.close);
}

Widget wikiScene(ReadmeData d) => ProviderScope(
  overrides: overrides(d),
  child: TagWikiScreen(
    directory: WikiDirectory(
      roots: [
        WikiDirectoryNode(
          label: d.tr('场景与光影', 'Scenes & lighting'),
          group: 'scenes',
          children: const [],
        ),
      ],
      groups: {
        'scenes': WikiDirectoryGroup(
          title: d.tr('场景与光影', 'Scenes & lighting'),
          members: genericTags,
          children: const [],
          sourceUrl: 'https://example.com',
        ),
      },
    ),
  ),
);

Future<void> prepareWiki(WidgetTester t) async {
  await t.enterText(find.byKey(const Key('wiki-search')), 'sky');
  await t.pump(const Duration(milliseconds: 300));
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 30));
  }
  await t.tap(find.byKey(const Key('wiki-row-starry_sky')));
  for (var i = 0; i < 20; i++) {
    await t.pump(const Duration(milliseconds: 30));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  expect(find.byKey(const Key('rag-badge-wiki')), findsWidgets);
}

class ExpansionHost extends StatefulWidget {
  const ExpansionHost({super.key, required this.d});
  final ReadmeData d;
  @override
  State<ExpansionHost> createState() => _ExpansionHostState();
}

class _ExpansionHostState extends State<ExpansionHost> {
  final controller = TextEditingController(
    text: '1girl, solo, starry sky, glowing flowers',
  );
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: Padding(
      padding: const EdgeInsets.only(left: 48, top: 36),
      child: SizedBox(
        width: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.d.tr(
                '标签扩展 · 语义检索、关联侧栏与小百科配图',
                'Tag expansion · Semantic search, related panel & mini-Wiki',
              ),
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 16),
            TagExpansionWrapper(
              controller: controller,
              relatedFromPrompt: true,
              child: TextField(
                key: const Key('sample-editor'),
                controller: controller,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget expansionScene(ReadmeData d) => ProviderScope(
  overrides: overrides(d),
  child: ExpansionHost(d: d),
);

Future<void> prepareExpansion(WidgetTester t) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.tap(find.byKey(const Key('sample-editor')));
  await t.pump();
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pump(const Duration(milliseconds: 300));
  await t.enterText(find.byKey(const Key('tag-expansion-search')), 'night sky');
  await t.pump(const Duration(milliseconds: 400));
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 40));
  }
  // Open mini-Wiki for starry_sky by tapping its row in search results.
  final starryRow = find.descendant(
    of: find.byKey(const Key('tag-expansion-results')),
    matching: find.text('starry sky'),
  );
  expect(starryRow, findsWidgets);
  // Hover starry_sky row to reveal the related-tags icon and open the related sidebar.
  final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: t.getCenter(starryRow.first));
  await t.pump(const Duration(milliseconds: 150));
  final relatedIcons = find.descendant(
    of: find.byKey(const Key('tag-expansion-results')),
    matching: find.byType(RelatedTagsIcon),
  );
  // Tap the RelatedTagsIcon on the hovered starry_sky row.
  final starryRect = t.getRect(starryRow.first);
  Finder? targetIcon;
  for (var i = 0; i < relatedIcons.evaluate().length; i++) {
    final f = relatedIcons.at(i);
    final r = t.getRect(f);
    if ((r.center.dy - starryRect.center.dy).abs() < 36 &&
        r.center.dx > starryRect.left) {
      targetIcon = f;
      break;
    }
  }
  if (targetIcon != null) {
    await t.tap(targetIcon);
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 40));
    }
  }
  await mouse.removePointer();
  // Tap starry_sky row to open mini-Wiki (with its example image panel open by default).
  await t.tap(starryRow.first);
  for (var i = 0; i < 15; i++) {
    await t.pump(const Duration(milliseconds: 40));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  // Ensure image panel is open, then click the first thumbnail for side preview.
  if (find.byKey(const Key('tag-expansion-image-panel')).evaluate().isEmpty &&
      find.byKey(const Key('wiki-images-toggle')).evaluate().isNotEmpty) {
    await t.tap(find.byKey(const Key('wiki-images-toggle')));
    for (var i = 0; i < 15; i++) {
      await t.pump(const Duration(milliseconds: 40));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
  }
  final firstThumb = find.byKey(const Key('wiki-example-open-11'));
  expect(firstThumb, findsOneWidget);
  await t.tap(firstThumb);
  for (var i = 0; i < 30; i++) {
    await t.pump(const Duration(milliseconds: 30));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
  }
  await t.pumpAndSettle();
  expect(find.byKey(const Key('tag-expansion-related-panel')), findsOneWidget);
  expect(find.byKey(const Key('tag-expansion-wiki-panel')), findsOneWidget);
  expect(find.byKey(const Key('tag-expansion-image-panel')), findsOneWidget);
  expect(find.byKey(const Key('wiki-image-preview-panel')), findsOneWidget);
}
