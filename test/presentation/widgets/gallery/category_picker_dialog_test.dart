import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/gallery/gallery_category.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/gallery_category_provider.dart';
import 'package:nai_launcher/presentation/widgets/gallery/category_picker_dialog.dart';
import 'package:nai_launcher/core/utils/gallery_storage_layout.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_icons.dart';

class _MockCategoryNotifier extends GalleryCategoryNotifier {
  final List<GalleryCategory> _categories;

  _MockCategoryNotifier(this._categories);

  @override
  GalleryCategoryState build() => GalleryCategoryState(categories: _categories);
}

void main() {
  testWidgets(
    'default folder uses a translated archive label and is searchable',
    (tester) async {
      final category = GalleryCategory.create(
        name: galleryUncategorizedFolderName,
        folderPath: galleryUncategorizedFolderName,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            galleryCategoryNotifierProvider.overrideWith(
              () => _MockCategoryNotifier([category]),
            ),
          ],
          child: const MaterialApp(
            locale: Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: CategoryPickerDialog(title: '移动到…')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('未分类文件夹'), findsOneWidget);
      expect(find.byIcon(StudioIcons.galleryArchive), findsOneWidget);
      await tester.enterText(find.byType(TextField), '未分类文件夹');
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate((w) => w is Text && w.data == '未分类文件夹'),
        findsOneWidget,
      );
    },
  );
  final now = DateTime.now();
  final List<GalleryCategory> testCategories = [
    GalleryCategory(
      id: 'cat-1',
      name: '2026-09-09',
      folderPath: '2026-09-09',
      sortOrder: 0,
      imageCount: 5,
      createdAt: now,
      updatedAt: now,
    ),
    GalleryCategory(
      id: 'cat-sub-1',
      parentId: 'cat-1',
      name: 'Drafts',
      folderPath: '2026-09-09/Drafts',
      sortOrder: 0,
      imageCount: 2,
      createdAt: now,
      updatedAt: now,
    ),
    GalleryCategory(
      id: 'cat-ext-1',
      name: 'Reference Library',
      folderPath: r'D:\External\Photos',
      sortOrder: 1,
      imageCount: 10,
      createdAt: now,
      updatedAt: now,
    ),
    GalleryCategory(
      id: 'cat-ext-sub-1',
      parentId: 'cat-ext-1',
      name: 'Drafts',
      folderPath: r'D:\External\Photos\Drafts',
      createdAt: now,
      updatedAt: now,
    ),
  ];

  setUp(() {
    CategoryPickerDialog.debugClearSessionExpandedIds();
  });

  Widget buildTestWidget({
    required Widget child,
    List<GalleryCategory>? categories,
  }) {
    return ProviderScope(
      overrides: [
        galleryCategoryNotifierProvider.overrideWith(
          () => _MockCategoryNotifier(categories ?? testCategories),
        ),
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: child),
      ),
    );
  }

  testWidgets(
    'renders collapsed by default: root categories visible, children hidden',
    (tester) async {
      await tester.pumpWidget(
        buildTestWidget(child: const CategoryPickerDialog(title: '移动到…')),
      );
      await tester.pumpAndSettle();

      // 标题
      expect(find.text('移动到…'), findsOneWidget);
      expect(find.text('图库根目录'), findsOneWidget);
      // 根分类可见
      expect(find.text('2026-09-09'), findsOneWidget);
      // 子分类默认收起不可见
      expect(find.text('Drafts'), findsNothing);
      expect(find.text('Reference Library'), findsOneWidget);
      expect(find.text('外部'), findsNothing);
    },
  );

  testWidgets(
    'expanding a category reveals children, tapping again collapses',
    (tester) async {
      await tester.pumpWidget(
        buildTestWidget(child: const CategoryPickerDialog(title: '移动到…')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Drafts'), findsNothing);

      // 点展开箭头 → 子分类出现
      await tester.tap(
        find.byKey(const ValueKey('category_picker_expand_cat-1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Drafts'), findsOneWidget);

      // 再点 → 收起
      await tester.tap(
        find.byKey(const ValueKey('category_picker_expand_cat-1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Drafts'), findsNothing);
    },
  );

  testWidgets('search distinguishes identically named folders by parent path', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildTestWidget(child: const CategoryPickerDialog(title: '移动到…')),
    );
    await tester.pumpAndSettle();

    final searchField = find.byType(TextField);
    expect(searchField, findsOneWidget);

    await tester.enterText(searchField, 'Drafts');
    await tester.pumpAndSettle();

    final localDrafts = find.byKey(
      const ValueKey('category_picker_item_cat-sub-1'),
    );
    final referenceDrafts = find.byKey(
      const ValueKey('category_picker_item_cat-ext-sub-1'),
    );
    expect(
      find.descendant(of: localDrafts, matching: find.text('2026-09-09')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: referenceDrafts,
        matching: find.text('Reference Library'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('category_picker_item_cat-1')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('category_picker_item_cat-ext-1')),
      findsNothing,
    );

    await tester.enterText(searchField, r'reference library\drafts');
    await tester.pumpAndSettle();
    expect(referenceDrafts, findsOneWidget);
    expect(localDrafts, findsNothing);

    await tester.enterText(searchField, 'no matching folder');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('category_picker_root_item')),
      findsNothing,
    );
    expect(find.byType(ListView), findsNothing);
    await tester.tap(find.byTooltip('清除'));
    await tester.pumpAndSettle();
    expect(find.text('图库根目录'), findsOneWidget);
    expect(find.text('Drafts'), findsNothing);
  });

  testWidgets(
    'a short window keeps search and cancel visible while folders scroll',
    (tester) async {
      tester.view.physicalSize = const Size(420, 380);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        buildTestWidget(
          child: const CategoryPickerDialog(title: '复制到…'),
          categories: [
            for (var i = 0; i < 50; i++)
              testCategories.first.copyWith(
                id: 'folder-$i',
                name: 'Folder $i',
                sortOrder: i,
              ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final search = find.byType(TextField);
      final cancel = find.text('取消');
      final root = find.text('图库根目录');
      final before = [
        for (final finder in [search, cancel, root]) tester.getRect(finder),
      ];

      await tester.drag(find.byType(ListView), const Offset(0, -220));
      await tester.pumpAndSettle();
      expect(find.text('Folder 0').hitTestable(), findsNothing);
      expect([
        for (final finder in [search, cancel, root]) tester.getRect(finder),
      ], before);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'three-state return: Escape cancels with desktop search focused',
    (tester) async {
      CategoryPickResult? result;
      var completed = false;

      await tester.pumpWidget(
        buildTestWidget(
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await CategoryPickerDialog.show(
                  context,
                  title: '选择分类',
                );
                completed = true;
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(completed, isTrue);
      expect(result, isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets('three-state return: root item returns category null', (
    tester,
  ) async {
    CategoryPickResult? result;
    var completed = false;

    await tester.pumpWidget(
      buildTestWidget(
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await CategoryPickerDialog.show(context, title: '选择分类');
              completed = true;
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // 点击图库根目录
    await tester.tap(find.byKey(const ValueKey('category_picker_root_item')));
    await tester.pumpAndSettle();

    expect(completed, isTrue);
    expect(result, isNotNull);
    expect(result!.category, isNull);
  });

  testWidgets(
    'three-state return: selecting category returns selected category',
    (tester) async {
      CategoryPickResult? result;
      var completed = false;

      await tester.pumpWidget(
        buildTestWidget(
          child: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await CategoryPickerDialog.show(
                  context,
                  title: '选择分类',
                );
                completed = true;
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // 点击外部分类
      await tester.tap(
        find.byKey(const ValueKey('category_picker_item_cat-ext-1')),
      );
      await tester.pumpAndSettle();

      expect(completed, isTrue);
      expect(result, isNotNull);
      expect(result!.category, isNotNull);
      expect(result!.category!.id, 'cat-ext-1');
      expect(result!.category!.isExternal, isTrue);
    },
  );

  testWidgets('session memory: expansion persists across reopen within run', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildTestWidget(
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () {
              CategoryPickerDialog.show(context, title: '移动到…');
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 第一次打开：默认收起
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Drafts'), findsNothing);

    // 展开 cat-1 → 取消
    await tester.tap(
      find.byKey(const ValueKey('category_picker_expand_cat-1')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Drafts'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    // 再次打开：保持展开（会话记忆）
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Drafts'), findsOneWidget);
  });
}
