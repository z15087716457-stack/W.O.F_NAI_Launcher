import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:nai_launcher/core/shortcuts/shortcut_config.dart';
import 'package:nai_launcher/data/services/gallery/gallery_filter_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/local_gallery_provider.dart';
import 'package:nai_launcher/presentation/providers/shortcuts_provider.dart';
import 'package:nai_launcher/presentation/providers/tips_provider.dart';
import 'package:nai_launcher/presentation/widgets/gallery/local_gallery_toolbar.dart';

class _FakeShortcutConfigNotifier extends ShortcutConfigNotifier {
  @override
  Future<ShortcutConfig> build() async => ShortcutConfig.createDefault();
}

class _FakeLocalGalleryNotifier extends LocalGalleryNotifier {
  @override
  LocalGalleryState build() => const LocalGalleryState();

  @override
  Future<void> setSearchQuery(String query) async {
    state = state.copyWith(
      filterCriteria: state.filterCriteria.copyWith(searchQuery: query),
    );
  }

  @override
  Future<void> clearAllFilters() async {
    final c = state.filterCriteria;
    state = state.copyWith(
      filterCriteria: FilterCriteria(
        categoryId: c.categoryId,
        categoryFolderPath: c.categoryFolderPath,
        collectionId: c.collectionId,
        showFavoritesOnly: c.showFavoritesOnly,
        naiOnly: c.naiOnly,
      ),
    );
  }
}

void main() {
  testWidgets(
    'C26: external clearAllFilters clears search TextEditingController and accepts next search',
    (tester) async {
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);

      late _FakeLocalGalleryNotifier notifier;
      final container = ProviderContainer(
        overrides: [
          localGalleryNotifierProvider.overrideWith(() {
            notifier = _FakeLocalGalleryNotifier();
            return notifier;
          }),
          shortcutConfigNotifierProvider.overrideWith(
            _FakeShortcutConfigNotifier.new,
          ),
          tipEpochProvider.overrideWith((ref) => Stream<int>.value(0)),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('zh'),
            home: Scaffold(
              body: LocalGalleryToolbar(
                searchFocusNode: focusNode,
                inspectorVisible: false,
                inspectorAvailable: false,
                onToggleInspector: () {},
                onOpenFolder: () {},
                onRefresh: () {},
                showCategoryPanel: false,
                onToggleCategoryPanel: () {},
              ),
            ),
          ),
        ),
      );

      final fieldFinder = find.byType(TextField);
      expect(fieldFinder, findsOneWidget);

      await tester.enterText(fieldFinder, 'dragon');
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        container.read(localGalleryNotifierProvider).filterCriteria.searchQuery,
        'dragon',
      );
      expect(tester.widget<TextField>(fieldFinder).controller?.text, 'dragon');

      // 外部执行清空全部筛选
      await notifier.clearAllFilters();
      await tester.pumpAndSettle();

      expect(
        container.read(localGalleryNotifierProvider).filterCriteria.searchQuery,
        isEmpty,
      );
      expect(tester.widget<TextField>(fieldFinder).controller?.text, isEmpty);

      // 清空后下一次搜索应正常生效
      await tester.enterText(fieldFinder, 'cat');
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        container.read(localGalleryNotifierProvider).filterCriteria.searchQuery,
        'cat',
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
