// ignore: depend_on_referenced_packages
import 'package:irondash_message_channel/irondash_message_channel.dart';
// ignore: implementation_imports, depend_on_referenced_packages
import 'package:super_native_extensions/src/native/context.dart';
import 'dart:async';
import 'dart:convert';
import 'package:nai_launcher/presentation/services/image_clipboard_service.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:super_drag_and_drop/super_drag_and_drop.dart' as dnd;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as sqlite;
import 'package:nai_launcher/core/database/connection_pool_holder.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/data/services/gallery/gallery_view_mode.dart';
import 'package:nai_launcher/presentation/providers/gallery_stacks_provider.dart';
import 'package:nai_launcher/presentation/widgets/gallery/timeline/gallery_stack_widgets.dart';
import 'package:nai_launcher/presentation/widgets/gallery/gallery_stack_controls.dart';

import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart' show Diagnosticable;
import 'package:file_picker/file_picker.dart';
import 'package:nai_launcher/data/services/gallery/gallery_filter_service.dart';
import 'package:nai_launcher/data/services/gallery/gallery_group_mode.dart';
import 'package:nai_launcher/presentation/providers/local_gallery_provider.dart';
import 'package:nai_launcher/presentation/providers/gallery_trash_provider.dart';
import 'package:nai_launcher/presentation/router/gallery_navigation_request.dart';
import 'package:flutter/material.dart';
import 'package:nai_launcher/presentation/widgets/common/text_editing_shortcuts.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_controls.dart';
import 'package:nai_launcher/presentation/providers/bulk_operation_provider.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/cache/thumbnail_cache_service.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_config.dart';
import 'package:nai_launcher/data/models/gallery/gallery_category.dart';
import 'package:nai_launcher/data/models/gallery/image_collection.dart';
import 'package:nai_launcher/data/models/gallery/local_image_record.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/models/prompt_block/pill_document.dart'
    hide PromptSection;
import 'package:nai_launcher/data/services/bulk_operation_service.dart';
import 'package:nai_launcher/data/services/gallery/gallery_column_width_store.dart';
import 'package:nai_launcher/data/services/gallery/gallery_delete_pool_store.dart';
import 'package:nai_launcher/data/services/gallery/unified_gallery_service.dart';
import 'package:nai_launcher/data/services/thumbnail_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/collection_provider.dart';
import 'package:nai_launcher/presentation/providers/gallery_category_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_notifier.dart';
import 'package:nai_launcher/presentation/providers/local_gallery_focus_provider.dart';
import 'package:nai_launcher/presentation/providers/selection_mode_provider.dart';
import 'package:nai_launcher/presentation/providers/shortcuts_provider.dart';
import 'package:nai_launcher/presentation/screens/local_gallery/local_gallery_screen.dart';
import 'package:nai_launcher/presentation/themes/app_theme.dart';
import 'package:nai_launcher/presentation/providers/font_provider.dart';
import 'package:nai_launcher/presentation/widgets/drop/image_destination_dialog.dart';
import 'package:nai_launcher/presentation/widgets/gallery/gallery_inspector_panel.dart';
import 'package:nai_launcher/presentation/widgets/gallery/gallery_add_menu_button.dart';
import 'package:nai_launcher/presentation/widgets/gallery/local_gallery_toolbar.dart';
import 'package:nai_launcher/presentation/widgets/common/image_detail/components/detail_prompt_section.dart';
import 'package:nai_launcher/presentation/widgets/common/image_detail/components/detail_prompt_translation.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_icons.dart';
import 'package:nai_launcher/presentation/widgets/prompt/blocks/prompt_block_drag_data.dart';
import 'package:nai_launcher/presentation/widgets/gallery/local_image_card.dart';
import 'package:nai_launcher/presentation/widgets/gallery/timeline/gallery_timeline_view.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/utils/gallery_storage_layout.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/preview_selection_provider.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/canvas/canvas_feed_layout.dart';

import 'package:nai_launcher/presentation/ui/nav/nav_shell.dart';

import '../../wiring/nav_wiring_test.dart'
    show galleryWithNavigation, navShellTestOverrides;
import '../../../helpers/fake_local_gallery_service.dart';
import '../../../helpers/studio_capture_fonts.dart';
import '../../../helpers/light_theme_contrast.dart'
    show InMemoryLocalStorageService;

class _GalleryDrag extends Fake implements dnd.DragSession {}

class _GalleryDropItem extends Fake
    with Diagnosticable
    implements dnd.DropItem {
  _GalleryDropItem(this.localData);
  @override
  final Object? localData;
}

class _GalleryDrop extends Fake with Diagnosticable implements dnd.DropSession {
  _GalleryDrop(Object? data) : items = [_GalleryDropItem(data)];
  @override
  final List<dnd.DropItem> items;
  @override
  Set<dnd.DropOperation> get allowedOperations => {dnd.DropOperation.copy};
}

class _RecordingClipboard extends ImageClipboardService {
  _RecordingClipboard(this.onCopy) : super(stripMetadata: () => false);
  final void Function(String) onCopy;
  @override
  Future<void> copyFile(String path) async => onCopy(path);
}

/// 本地画廊三栏布局：深浅主题、多语言、宽窄窗口下的实际渲染回归。
///
/// `CAPTURE_LOCAL_GALLERY=1` 时把画面写到 `.dart_tool/local-gallery-captures/`；
/// `GALLERY_CAPTURE_IMAGES=<目录>` 可指定带 manifest.json 的真实缩略图样本。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setContextOverride(
    MockMessageChannelContext()
      ..registerMockMethodCallHandler('DropManager', (_) async => null)
      ..registerMockMethodCallHandler('DragManager', (_) async => null),
  );
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('dev.irondash.engine_context'),
        (_) async => 1,
      );

  late Directory tempDir;
  late List<LocalImageRecord> records;
  late Map<String, (int, int)> dimensions;

  setUpAll(() async {
    await loadStudioCaptureFonts();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    tempDir = await Directory.systemTemp.createTemp('nai_gallery_layout_');
    (records, dimensions) = await _prepareImages(tempDir);
  });

  tearDownAll(() async {
    ThumbnailService.instance.cancelAll();
    try {
      await tempDir.delete(recursive: true);
    } on FileSystemException {
      // 图片句柄可能尚未释放
    }
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({
      StorageKeys.hasSeenLocalGalleryTip: true,
    });
  });

  for (final dark in [true, false]) {
    testWidgets('inspector hover arrows follow the stack strip dark=$dark', (
      tester,
    ) async {
      final stacks = GalleryStacks(
        initial: GalleryStackBook([
          for (var i = 1; i <= 13; i += 2)
            {'stack': 'odd', 'file_path': records[i].path},
        ]),
      );
      final container = await _pumpScreen(
        tester,
        records: records,
        dimensions: dimensions,
        locale: Locale(dark ? 'zh' : 'en'),
        dark: dark,
        size: dark ? const Size(1480, 930) : const Size(1300, 655),
        extraOverrides: [galleryStacksProvider.overrideWith((ref) => stacks)],
      );
      final gallery = container.read(localGalleryNotifierProvider.notifier);
      gallery.setGroupMode(GalleryGroupMode.none);
      gallery.setColumnWidth(160);
      await _settle(tester);
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is LocalImageCard && w.record.path == records[1].path,
        ),
      );
      await _settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      expect(stacks.open, isEmpty);
      final preview = find.byKey(const Key('gallery-inspector-preview'));
      final next = find.byKey(const Key('gallery-inspector-next'));
      final prev = find.byKey(const Key('gallery-inspector-prev'));
      final bounds = tester.getRect(preview);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: bounds.center);
      addTearDown(mouse.removePointer);
      await _settle(tester);
      expect(tester.widget<UiPressable>(prev).onTap, isNull);
      expect(tester.getCenter(next).dy, bounds.center.dy);
      expect(tester.getCenter(prev).dy, bounds.center.dy);
      await mouse.moveTo(tester.getCenter(next));
      await tester.pump();
      await _capture(tester, 'inspector-first-$dark');
      Future<void> click(Finder finder) async {
        final target = tester.getCenter(finder);
        await mouse.moveTo(target);
        await mouse.down(target);
        await mouse.up();
        await tester.pump();
      }

      await click(next);
      await _settle(tester);
      expect(stacks.open, {'odd'});
      expect(
        container.read(localGalleryFocusNotifierProvider),
        records[3].path,
      );
      expect(tester.getRect(preview), bounds);
      expect(tester.widget<UiPressable>(prev).onTap, isNotNull);
      await _capture(tester, 'inspector-middle-$dark');
      for (var i = 5; i <= 13; i += 2) {
        await click(next);
        expect(
          container.read(localGalleryFocusNotifierProvider),
          records[i].path,
        );
      }
      await _settle(tester);
      expect(tester.widget<UiPressable>(next).onTap, isNull);
      await _capture(tester, 'inspector-last-$dark');
      final last = find.byKey(ValueKey('strip:${records[13].path}'));
      // The active outline paints over the thumbnail. Check the full bounds
      // first, then click the same thumbnail after moving the outline away.
      expect(tester.getRect(last).right, lessThanOrEqualTo(bounds.right));
      expect(tester.getRect(last).left, greaterThanOrEqualTo(bounds.left));
      await click(prev);
      expect(
        container.read(localGalleryFocusNotifierProvider),
        records[11].path,
      );
      expect(last.hitTestable(), findsOneWidget);
      await click(last);
      expect(
        container.read(localGalleryFocusNotifierProvider),
        records[13].path,
      );
      expect(
        container.read(localGallerySelectionNotifierProvider).selectedIds,
        isEmpty,
      );
      await mouse.moveTo(bounds.bottomCenter + const Offset(0, 10));
      await _settle(tester);
      expect(prev, findsNothing);
      expect(next, findsNothing);
      await _capture(tester, 'inspector-rest-$dark');

      // With stacks flattened, the next result is the adjacent timeline
      // entry, even when the current image also belongs to a stack.
      await stacks.enable(false);
      container
          .read(localGallerySelectionNotifierProvider.notifier)
          .enterAndSelect(records[0].path);
      await mouse.moveTo(bounds.center);
      await _settle(tester);
      await click(next);
      expect(
        container.read(localGalleryFocusNotifierProvider),
        records[14].path,
      );
      expect(
        container.read(localGallerySelectionNotifierProvider).selectedIds,
        {records[0].path},
      );
      expect(stacks.open, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets(
    'gallery stacks through the actual sidebar, timeline and inspector',
    (tester) async {
      final stacks = GalleryStacks(
        initial: GalleryStackBook([
          for (final i in [1, 2, 3, 4, 5])
            {'stack': 'short', 'file_path': records[i].path},
          for (var i = 7; i < 24; i++)
            {'stack': 'long', 'file_path': records[i].path},
        ]),
      );
      final container = await _pumpScreen(
        tester,
        records: records,
        dimensions: dimensions,
        locale: const Locale('zh'),
        dark: true,
        size: const Size(1760, 990),
        extraOverrides: [galleryStacksProvider.overrideWith((ref) => stacks)],
      );
      final gallery = container.read(localGalleryNotifierProvider.notifier);
      gallery.setGroupMode(GalleryGroupMode.none);
      gallery.setColumnWidth(184);
      await _settle(tester);
      Finder card(int i) => find.byWidgetPredicate(
        (w) => w is LocalImageCard && w.record.path == records[i].path,
      );
      expect(card(1), findsOneWidget);
      expect(card(2), findsNothing);
      expect(find.byKey(const Key('gallery-sidebar-stacks')), findsOneWidget);
      await _capture(tester, 'stacks-collapsed');
      await tester.tap(find.byTooltip('展开图组').first);
      await _settle(tester);
      expect(card(2), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      expect(card(2), findsNothing);
      await tester.tap(card(1));
      await _settle(tester);
      expect(find.byKey(const ValueKey('drawer:short')), findsOneWidget);
      expect(find.byType(StackDrawerShell), findsOneWidget);
      expect(find.byType(StackBar), findsNothing);
      expect(find.text('收起图组'), findsNothing);
      expect(card(2), findsOneWidget);
      await tester.tap(card(2));
      await _settle(tester);
      expect(
        container.read(localGalleryFocusNotifierProvider),
        records[2].path,
      );
      await _capture(tester, 'stacks-compact');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      expect(card(2), findsNothing);
      expect(
        container.read(localGalleryFocusNotifierProvider),
        records[1].path,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await _settle(tester);
      final dialog = find.byKey(const Key('gallery-delete-dialog'));
      expect(dialog, findsOneWidget);
      expect(
        find.descendant(
          of: dialog,
          matching: find.text(File(records[1].path).uri.pathSegments.last),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('取消').last);
      await _settle(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(card(1));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await _settle(tester);
      expect(
        container.read(localGallerySelectionNotifierProvider).selectedIds,
        records.skip(1).take(5).map((r) => r.path).toSet(),
      );
      await _capture(tester, 'stacks-selected');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      final originalCover = tester.getTopLeft(card(7));
      await tester.tap(card(7));
      await _settle(tester);
      expect(
        tester.getTopLeft(card(7).first).dy,
        closeTo(originalCover.dy - 5, 6),
      );
      expect(find.byKey(const ValueKey('drawer:long')), findsOneWidget);
      // 抽屉顶部不再常驻冗长文字栏，底部也不再留多余「收起图组」条
      expect(find.byType(StackBar), findsNothing);
      expect(find.text('收起图组'), findsNothing);
      expect(card(8), findsOneWidget);
      await _settle(tester, rounds: 20);
      expect(
        find.descendant(of: card(8), matching: find.byType(Image)),
        findsWidgets,
      );
      await _capture(tester, 'stacks-long');
      // A drawer repeats its cover. The duplicate tile must not eat Left.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(
        container.read(localGalleryFocusNotifierProvider),
        records[6].path,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(
        container.read(localGalleryFocusNotifierProvider),
        records[7].path,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(
        container.read(localGalleryFocusNotifierProvider),
        records[8].path,
      );
      final scroll = tester
          .widget<SingleChildScrollView>(
            find.byKey(const Key('gallery-timeline-scroll')),
          )
          .controller!;
      scroll.jumpTo(320);
      await _settle(tester);
      // 仅多行大组滚过封面后浮现极简吸顶条
      expect(find.byKey(const ValueKey('sticky-bar:long')), findsOneWidget);
      await _capture(tester, 'stacks-sticky');
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('sticky-bar:long')),
          matching: find.text('收起'),
        ),
      );
      await _settle(tester);
      expect(find.byType(StackDrawerShell), findsNothing);
      expect(find.byType(StackBar), findsNothing);
      expect(
        container.read(localGalleryFocusNotifierProvider),
        records[7].path,
      );
      expect(card(7).hitTestable(), findsOneWidget);
      gallery.setViewMode(GalleryViewMode.masonry);
      await _settle(tester);
      await tester.tap(card(7));
      await _settle(tester, rounds: 26);
      expect(find.byKey(const ValueKey('drawer:long')), findsOneWidget);
      await _capture(tester, 'stacks-masonry');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 28));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _settle(tester);
      expect(
        container.read(localGalleryFocusNotifierProvider),
        records[24].path,
      );
      expect(card(8), findsNothing);
      await tester.tap(card(7));
      await _settle(tester);
      expect(find.byKey(const ValueKey('drawer:long')), findsOneWidget);
      await tester.tap(find.byType(GalleryStackButton));
      await _settle(tester);
      await _capture(tester, 'stacks-menu');
      await tester.tap(find.text('平铺显示').last);
      await _settle(tester);
      expect(card(2), findsOneWidget);
      expect(find.byType(StackDrawerShell), findsNothing);
      await tester.tap(find.byKey(const Key('gallery-sidebar-stacks')));
      await _settle(tester);
      expect(container.read(localGalleryNotifierProvider).timeline.length, 22);
      expect((await gallery.getFilteredImagePaths()).length, 22);
      expect(card(0), findsNothing);
      expect(card(1), findsOneWidget);
      expect(card(2), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'gallery stack drawers are strictly single-open, never recreate covers, and auto-reveal bottom rows',
    (tester) async {
      final stacks = GalleryStacks(
        initial: GalleryStackBook([
          for (final i in [0, 1, 2])
            {'stack': 'small_a', 'file_path': records[i].path},
          for (var i = 4; i < 16; i++)
            {'stack': 'drawer_a', 'file_path': records[i].path},
          for (var i = 18; i < 30; i++)
            {'stack': 'drawer_b', 'file_path': records[i].path},
        ]),
      );
      final container = await _pumpScreen(
        tester,
        records: records,
        dimensions: dimensions,
        locale: const Locale('zh'),
        dark: true,
        size: const Size(1760, 990),
        extraOverrides: [galleryStacksProvider.overrideWith((ref) => stacks)],
      );
      final gallery = container.read(localGalleryNotifierProvider.notifier);
      gallery.setGroupMode(GalleryGroupMode.none);
      gallery.setColumnWidth(184);
      await _settle(tester);

      Finder card(int i) => find.byWidgetPredicate(
        (w) => w is LocalImageCard && w.record.path == records[i].path,
      );

      // 展开 3 张小组 small_a：走纯向下紧凑抽屉
      await tester.tap(card(0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 95));
      await _capture(tester, 'stacks-dark-mid-open');
      await _settle(tester);
      await _capture(tester, 'stacks-dark-compact-3');
      expect(find.byKey(const ValueKey('drawer:small_a')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('stack-drawer-fx:small_a')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('stack-drawer-collapse:small_a')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('stack-drawer-menu:small_a')),
        findsOneWidget,
      );
      expect(stacks.open, {'small_a'});

      // 记录 drawer_a 封面的 State 实例与按下时不会闪暗到 0.3 透明
      final coverAElement = tester.element(card(4).first);
      final coverAState = (coverAElement as StatefulElement).state;
      final downGesture = await tester.startGesture(
        tester.getCenter(card(4).first),
      );
      await tester.pump();
      expect(
        find.ancestor(
          of: card(4).first,
          matching: find.byWidgetPredicate(
            (w) => w is Opacity && w.opacity < 0.99,
          ),
        ),
        findsNothing,
      );
      await downGesture.up();
      await _settle(tester);

      // 展开 drawer_a 后：small_a 自动互斥收起，封面卡片 State 未被销毁重建
      expect(stacks.open, {'drawer_a'});
      expect(find.byKey(const ValueKey('drawer:small_a')), findsNothing);
      expect(find.byKey(const ValueKey('drawer:drawer_a')), findsOneWidget);
      expect(
        (tester.element(card(4).first) as StatefulElement).state,
        same(coverAState),
      );

      // 点开 drawer_b 时：drawer_a 自动收起，只显示一个下侧抽屉
      final scroll = tester
          .widget<SingleChildScrollView>(
            find.byKey(const Key('gallery-timeline-scroll')),
          )
          .controller!;
      while ((card(18).evaluate().isEmpty ||
              tester.getCenter(card(18).first).dy > 820) &&
          scroll.offset < scroll.position.maxScrollExtent) {
        scroll.jumpTo(
          (scroll.offset + 250).clamp(0.0, scroll.position.maxScrollExtent),
        );
        await _settle(tester, rounds: 3);
      }
      final coverBTopBefore = tester.getTopLeft(card(18).first).dy;
      await tester.tap(card(18).first);
      await _settle(tester);

      expect(stacks.open, {'drawer_b'});
      expect(find.byKey(const ValueKey('drawer:drawer_a')), findsNothing);
      expect(find.byKey(const ValueKey('drawer:drawer_b')), findsOneWidget);
      // 抽屉 A 在上方自动收起后，抽屉 B 封面仍稳稳锚定在视口内而非飞出屏幕
      expect(
        tester.getTopLeft(card(18).first).dy,
        inInclusiveRange(0.0, coverBTopBefore + 12),
      );

      // 锚定后继续小幅滚动：吸顶抽屉条应实时响应滚动（不被旧锚定偏移冻结）
      final scrollOriginY = tester
          .getTopLeft(find.byKey(const Key('gallery-timeline-scroll')))
          .dy;
      final drawerLocalTop =
          tester.getRect(find.byKey(const ValueKey('drawer:drawer_b'))).top -
          scrollOriginY;
      final prevScrollOffset = scroll.offset;
      final targetScroll = (prevScrollOffset + drawerLocalTop + 40).clamp(
        0.0,
        scroll.position.maxScrollExtent,
      );
      if (targetScroll > prevScrollOffset + drawerLocalTop + 10) {
        scroll.jumpTo(targetScroll);
        await tester.pump();
        expect(
          find.byKey(const ValueKey('sticky-bar:drawer_b')),
          findsOneWidget,
        );
        scroll.jumpTo(prevScrollOffset);
        await _settle(tester, rounds: 3);
      }

      // 点连接带右上角 ^ 微按钮收起 drawer_b 时封面不销毁重建，并经过逆向收回动画
      final coverBState =
          (tester.element(card(18).first) as StatefulElement).state;
      await tester.tap(
        find.byKey(const ValueKey('stack-drawer-collapse:drawer_b')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      await _capture(tester, 'stacks-dark-mid-close');
      // 动画中途抽屉仍存在以播放逆向像素上吸效
      expect(find.byKey(const ValueKey('drawer:drawer_b')), findsOneWidget);
      await _settle(tester);
      expect(stacks.open, isEmpty);
      expect(find.byKey(const ValueKey('drawer:drawer_b')), findsNothing);
      expect(
        (tester.element(card(18).first) as StatefulElement).state,
        same(coverBState),
      );

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'bottom-row stack expansion auto-reveals drawer first row and renders Fusion B in light/dark themes',
    (tester) async {
      // 造一个靠底部的 3 张堆叠，验证点击后自动向下滚出抽屉第一行，同时封面不被顶出视口
      final bottomStacks = GalleryStacks(
        initial: GalleryStackBook([
          for (var i = records.length - 4; i < records.length - 1; i++)
            {'stack': 'bottom_grp', 'file_path': records[i].path},
        ]),
      );
      final container = await _pumpScreen(
        tester,
        records: records,
        dimensions: dimensions,
        locale: const Locale('zh'),
        dark: false,
        size: const Size(1280, 620),
        extraOverrides: [
          galleryStacksProvider.overrideWith((ref) => bottomStacks),
        ],
      );
      final gallery = container.read(localGalleryNotifierProvider.notifier);
      gallery.setGroupMode(GalleryGroupMode.none);
      gallery.setColumnWidth(180);
      await _settle(tester);

      final scroll = tester
          .widget<SingleChildScrollView>(
            find.byKey(const Key('gallery-timeline-scroll')),
          )
          .controller!;
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await _settle(tester, rounds: 4);

      final coverIndex = records.length - 4;
      Finder card(int i) => find.byWidgetPredicate(
        (w) => w is LocalImageCard && w.record.path == records[i].path,
      );
      final viewportRect = tester.getRect(
        find.byKey(const Key('gallery-timeline-scroll')),
      );
      expect(card(coverIndex), findsOneWidget);

      await tester.tap(card(coverIndex));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await _capture(tester, 'stacks-light-mid-open');
      await _settle(tester);

      final drawerFinder = find.byKey(const ValueKey('drawer:bottom_grp'));
      expect(drawerFinder, findsOneWidget);
      final coverRect = tester.getRect(card(coverIndex).first);
      final firstMemberRect = tester.getRect(card(coverIndex + 1).first);
      // 封面仍在视口顶部以下，且抽屉第一行成员也已滚进视口可见区
      expect(coverRect.top, greaterThanOrEqualTo(viewportRect.top - 1));
      expect(
        firstMemberRect.bottom,
        lessThanOrEqualTo(viewportRect.bottom + 2),
      );
      await _capture(tester, 'stacks-light-bottom-compact');

      // 主动收起抓一帧逆向像素上吸截图
      await tester.tap(card(coverIndex).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      await _capture(tester, 'stacks-light-mid-close');
      await _settle(tester);
      expect(drawerFinder, findsNothing);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'wheel during gallery drag retargets the stack and keeps the source',
    (tester) async {
      final ds = GalleryDataSource();
      await tester.runAsync(() async {
        sqlite.sqfliteFfiInit();
        sqlite.databaseFactory = sqlite.databaseFactoryFfi;
        await ConnectionPoolHolder.initialize(
          dbPath: '${tempDir.path}/wheel-stack.db',
          maxConnections: 3,
        );
        await ds.initialize();
        for (final r in records) {
          await ds.upsertImage(
            filePath: r.path,
            fileName: File(r.path).uri.pathSegments.last,
            fileSize: r.size,
            createdAt: r.modifiedAt,
            modifiedAt: r.modifiedAt,
          );
        }
      });
      addTearDown(() async {
        await ds.dispose();
        await ConnectionPoolHolder.dispose();
      });
      final container = await _pumpScreen(
        tester,
        records: records,
        dimensions: dimensions,
        locale: const Locale('en'),
        dark: false,
        size: const Size(1360, 640),
      );
      final gallery = container.read(localGalleryNotifierProvider.notifier);
      gallery.setGroupMode(GalleryGroupMode.none);
      gallery.setViewMode(GalleryViewMode.grid);
      gallery.setColumnWidth(160);
      await _settle(tester);
      Finder card(int i) => find.byWidgetPredicate(
        (w) => w is LocalImageCard && w.record.path == records[i].path,
      );
      final scroll = tester
          .widget<SingleChildScrollView>(
            find.byKey(const Key('gallery-timeline-scroll')),
          )
          .controller!;
      final host = find.byType(GalleryStackDropRegion);
      final tiles = tester
          .widget<GalleryStackDropRegion>(host)
          .display
          .layout
          .tiles;
      final first = tiles.first;
      final row = tiles.indexWhere((tile) => tile.top > first.top);
      final source = tiles.lastIndexWhere(
        (tile) =>
            tile.left == first.left &&
            tile.top - first.top <= scroll.position.maxScrollExtent,
      );
      expect(source, greaterThan(row * 2));
      final start = tiles[source].top - first.top;
      scroll.jumpTo(start);
      await _settle(tester);
      final drag = tester.widget<dnd.DragItemWidget>(
        find.descendant(
          of: card(source),
          matching: find.byType(dnd.DragItemWidget),
        ),
      );
      final point = tester.getCenter(card(source));
      final payload = await drag.dragItemProvider(
        dnd.DragItemRequest(location: point, session: _GalleryDrag()),
      );
      final drop = _GalleryDrop(payload!.localData);
      final position = dnd.DropPosition(
        global: point,
        local: point - tester.getTopLeft(host),
      );
      final region = tester.widget<dnd.DropRegion>(
        find.descendant(of: host, matching: find.byType(dnd.DropRegion)).first,
      );
      final monitor = tester.widget<dnd.DropMonitor>(
        find.descendant(of: host, matching: find.byType(dnd.DropMonitor)).first,
      );
      final switches = <bool>[];
      const channel = MethodChannel('com.nailauncher/window_control');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'setGalleryDragWheel') {
          switches.add(call.arguments as bool);
        }
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      Future<dnd.DropOperation> over(_GalleryDrop session) async {
        final result = await region.onDropOver(
          dnd.DropOverEvent(session: session, position: position),
        );
        monitor.onDropOver!(
          dnd.MonitorDropOverEvent(
            session: session,
            position: position,
            isInside: true,
          ),
        );
        await tester.pump();
        return result;
      }

      Future<void> wheel(double dy) async {
        await tester.sendEventToBinding(
          PointerScrollEvent(position: point, scrollDelta: Offset(0, dy)),
        );
        await tester.pump();
      }

      expect(
        await over(_GalleryDrop({'source': 'external'})),
        dnd.DropOperation.none,
      );
      expect(switches, isEmpty);
      expect(await over(drop), dnd.DropOperation.none); // Cannot drop on self.
      if (Platform.isWindows) expect(switches, [true]);
      final dy = tiles[row].top - first.top;
      await wheel(-dy);
      expect(scroll.offset, closeTo(start - dy, .01));
      final hint = find.textContaining('Create stack · 2');
      expect(hint, findsOneWidget);
      expect(await over(drop), dnd.DropOperation.copy);
      monitor.onDropOver!(
        dnd.MonitorDropOverEvent(
          session: drop,
          position: position,
          isInside: false,
        ),
      );
      await tester.pump();
      expect(hint, findsNothing);
      if (Platform.isWindows) expect(switches, [true, false]);
      expect(await over(drop), dnd.DropOperation.copy);
      monitor.onDropEnded!(dnd.DropEvent(session: drop));
      await tester.pump();
      expect(hint, findsNothing);
      if (Platform.isWindows) expect(switches, [true, false, true, false]);
      expect(await over(drop), dnd.DropOperation.copy);
      await wheel(dy);
      expect(scroll.offset, closeTo(start, .01));
      expect(hint, findsNothing);
      await wheel(-start - 80);
      await _settle(tester, rounds: 4);
      expect(scroll.offset, 0);
      expect(tester.getCenter(card(0)), point);
      expect(hint, findsOneWidget);
      await _capture(tester, 'wheel-new-target');
      final accepted = await over(drop);
      expect(accepted, dnd.DropOperation.copy);
      var done = false;
      unawaited(
        region
            .onPerformDrop(
              dnd.PerformDropEvent(
                session: drop,
                position: position,
                acceptedOperation: accepted,
              ),
            )
            .then((_) => done = true),
      );
      for (var i = 0; i < 90 && !done; i++) {
        await _settle(tester, rounds: 1);
      }
      expect(done, isTrue);
      await _settle(tester);
      final book = container.read(galleryStacksProvider).book;
      final id = book.idFor(records[source].path)!;
      expect(book.idFor(records[0].path), id);
      expect(book.sizes[id], 2);
      expect(book.idFor(records[source - row].path), isNull);
      expect(hint, findsNothing);
      if (Platform.isWindows) {
        expect(switches, [true, false, true, false, true, false]);
      }
      await _capture(tester, 'wheel-merged');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'favorites accept single, stack and selection without moving files',
    (tester) async {
      final ds = GalleryDataSource();
      final sample = records
          .take(9)
          .map((r) => r.copyWith(isFavorite: false))
          .toList();
      String path(int i) => sample[i].path;
      final originals = [
        for (final r in sample) File(r.path).readAsBytesSync(),
      ];
      late String collection;
      late String folder;
      await tester.runAsync(() async {
        sqlite.sqfliteFfiInit();
        sqlite.databaseFactory = sqlite.databaseFactoryFfi;
        await ConnectionPoolHolder.initialize(
          dbPath: '${tempDir.path}/favorite-stack.db',
          maxConnections: 3,
        );
        await ds.initialize();
        for (final r in sample) {
          await ds.upsertImage(
            filePath: r.path,
            fileName: File(r.path).uri.pathSegments.last,
            fileSize: r.size,
            createdAt: r.modifiedAt,
            modifiedAt: r.modifiedAt,
          );
        }
        folder = await ds.createCollection('旅行', isFolder: true);
        collection = await ds.createCollection('日落', parentId: folder);
        expect(
          await ds.addFavoritePaths({path(6)}, collectionId: folder),
          isNull,
        );
        expect(
          await ds.addFavoritePaths({path(6)}, collectionId: 'missing'),
          isNull,
        );
        expect(
          await ds.addFavoritePaths({
            path(6),
            'missing',
          }, collectionId: collection),
          isNull,
        );
        expect(await ds.getFavoriteCount(), 0);
      });
      addTearDown(() async {
        await ds.dispose();
        await ConnectionPoolHolder.dispose();
      });
      final stacks = GalleryStacks();
      await tester.runAsync(
        () => stacks.merge({path(1), path(2), path(3)}, path(1)).execute(),
      );
      final container = await _pumpScreen(
        tester,
        records: sample,
        dimensions: dimensions,
        locale: const Locale('zh'),
        dark: true,
        size: const Size(1480, 840),
        realCollections: true,
        serviceOverride: _IndexedFavorites(sample, ds),
        extraOverrides: [galleryStacksProvider.overrideWith((ref) => stacks)],
      );
      final gallery = container.read(localGalleryNotifierProvider.notifier);
      gallery.setGroupMode(GalleryGroupMode.none);
      gallery.setViewMode(GalleryViewMode.grid);
      gallery.setColumnWidth(160);
      await _settle(tester);
      Finder card(int i) => find.byWidgetPredicate(
        (w) => w is LocalImageCard && w.record.path == path(i),
      );
      Finder sidebar(String id) => find.descendant(
        of: find.byKey(ValueKey('gallery-favorite-target-$id')),
        matching: find.byType(dnd.DropRegion),
      );
      final root = sidebar('root');
      final leaf = sidebar(collection);
      expect(sidebar(folder), findsNothing);
      expect(leaf, findsNothing);
      final folderRow = find
          .ancestor(of: find.text('旅行'), matching: find.byType(Row))
          .first;
      await tester.tap(
        find.descendant(of: folderRow, matching: find.byType(Icon)).first,
      );
      await _settle(tester, rounds: 4);
      expect(root, findsOneWidget);
      expect(leaf, findsOneWidget);
      expect(card(2), findsNothing);
      final grid = find
          .descendant(
            of: find.byType(GalleryStackDropRegion),
            matching: find.byType(dnd.DropRegion),
          )
          .first;
      Future<void> drop(
        int index,
        Finder target, {
        int? onto,
        String? shot,
      }) async {
        final drag = tester.widget<dnd.DragItemWidget>(
          find.descendant(
            of: card(index),
            matching: find.byType(dnd.DragItemWidget),
          ),
        );
        final item = await drag.dragItemProvider(
          dnd.DragItemRequest(
            location: tester.getCenter(card(index)),
            session: _GalleryDrag(),
          ),
        );
        final session = _GalleryDrop(item!.localData);
        final region = tester.widget<dnd.DropRegion>(target);
        final point = tester.getCenter(onto == null ? target : card(onto));
        final position = dnd.DropPosition(
          global: point,
          local: point - tester.getTopLeft(target),
        );
        expect(
          await region.onDropOver(
            dnd.DropOverEvent(
              session: _GalleryDrop({'source': 'external', 'path': path(6)}),
              position: position,
            ),
          ),
          dnd.DropOperation.none,
        );
        final accepted = await region.onDropOver(
          dnd.DropOverEvent(session: session, position: position),
        );
        expect(accepted, dnd.DropOperation.copy);
        await tester.pump();
        if (shot != null) await _capture(tester, shot);
        var done = false;
        final operation = region
            .onPerformDrop(
              dnd.PerformDropEvent(
                session: session,
                position: position,
                acceptedOperation: accepted,
              ),
            )
            .whenComplete(() => done = true);
        for (int i = 0; i < 90 && !done; i++) {
          await _settle(tester, rounds: 1);
        }
        expect(done, isTrue);
        await operation;
        await _settle(tester, rounds: 5);
        expect(tester.takeException(), isNull);
      }

      Future<void> verify(Set<int> favorites, Set<int> members) async {
        await tester.runAsync(() async {
          expect(
            await ds.getFavoriteFilePaths(),
            unorderedEquals(favorites.map(path)),
          );
          final ids = await ds.getImageIdsByPaths(members.map(path).toList());
          expect(
            await ds.getCollectionImageIds(collection),
            unorderedEquals(ids.values),
          );
        });
        expect(
          container.read(galleryFavoriteCountProvider).value,
          favorites.length,
        );
        expect(
          container
              .read(collectionNotifierProvider)
              .collections
              .singleWhere((e) => e.id == collection)
              .imageCount,
          members.length,
        );
      }

      await drop(0, root, shot: 'favorite-single');
      expect(tester.widget<LocalImageCard>(card(0)).record.isFavorite, isTrue);
      await drop(0, root);
      await verify({0}, {});
      await drop(1, leaf, shot: 'favorite-stack');
      await drop(1, leaf);
      await drop(1, root);
      await verify({0, 1, 2, 3}, {1, 2, 3});
      expect(stacks.book.sizes[stacks.book.idFor(path(1))], 3);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(card(4));
      await tester.tap(card(5));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await _settle(tester, rounds: 4);
      await drop(4, root);
      await verify({0, 1, 2, 3, 4, 5}, {1, 2, 3});
      await tester.tap(find.byKey(const Key('gallery-sidebar-favorites')));
      await _settle(tester);
      expect(card(6), findsNothing);
      expect(
        await gallery.addFavorites([
          path(6),
          path(4),
        ], collectionId: collection),
        isNull,
      );
      await drop(0, leaf);
      await verify({0, 1, 2, 3, 4, 5}, {0, 1, 2, 3});
      await drop(4, grid, onto: 5);
      expect(stacks.book.sizes[stacks.book.idFor(path(5))], 2);
      await drop(0, grid, onto: 1);
      expect(stacks.book.sizes[stacks.book.idFor(path(1))], 4);
      expect(stacks.book.idFor(path(0)), stacks.book.idFor(path(1)));
      await verify({0, 1, 2, 3, 4, 5}, {0, 1, 2, 3});
      await _capture(tester, 'favorites-merged');
      // A stack can span multiple filters. Dragging its visible cover in
      // Favorites must never add the hidden, non-favorite member.
      final destination = stacks.book.idFor(path(1))!;
      await tester.runAsync(
        () => stacks
            .merge({path(1), path(6)}, path(1), destination: destination)
            .execute(),
      );
      await _settle(tester);
      expect(stacks.book.sizes[destination], 5);
      expect(card(6), findsNothing);
      await drop(1, leaf);
      await verify({0, 1, 2, 3, 4, 5}, {0, 1, 2, 3});
      expect(find.text('已收藏 1 张'), findsNothing);
      expect(find.text('所选图片已在该集合中'), findsOneWidget);
      await tester.tap(find.byKey(const Key('gallery-sidebar-all')));
      await _settle(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(card(7));
      await tester.tap(card(8));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await _settle(tester, rounds: 4);
      await drop(7, leaf, shot: 'nested-collection-batch');
      await verify({0, 1, 2, 3, 4, 5, 7, 8}, {0, 1, 2, 3, 7, 8});
      await tester.tap(find.text('日落').first);
      await _settle(tester);
      final scope = container.read(localGalleryNotifierProvider);
      expect(scope.filterCriteria.collectionId, collection);
      expect(scope.filteredCount, 6);
      expect(
        scope.timeline.entries.map((e) => e.path),
        unorderedEquals([0, 1, 2, 3, 7, 8].map(path)),
      );
      expect(card(4), findsNothing);
      await drop(7, grid, onto: 8);
      expect(stacks.book.sizes[stacks.book.idFor(path(8))], 2);
      await drop(8, grid, onto: 1);
      expect(stacks.book.sizes[destination], 7);
      expect(stacks.book.idFor(path(6)), destination);
      expect(
        container.read(galleryVisibleStacksProvider)[destination]!.paths,
        unorderedEquals([0, 1, 2, 3, 7, 8].map(path)),
      );
      await verify({0, 1, 2, 3, 4, 5, 7, 8}, {0, 1, 2, 3, 7, 8});
      await _settle(tester);
      await _capture(tester, 'nested-collection-merged');
      for (var i = 0; i < sample.length; i++) {
        expect(File(path(i)).readAsBytesSync(), orderedEquals(originals[i]));
      }
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('gallery stacks multi-drag from cards to SQLite and undo', (
    tester,
  ) async {
    final ds = GalleryDataSource();
    await tester.runAsync(() async {
      sqlite.sqfliteFfiInit();
      sqlite.databaseFactory = sqlite.databaseFactoryFfi;
      await ConnectionPoolHolder.initialize(
        dbPath: '${tempDir.path}/stack-test.db',
        maxConnections: 3,
      );
      await ds.initialize();
      for (final r in records.take(6)) {
        await ds.upsertImage(
          filePath: r.path,
          fileName: File(r.path).uri.pathSegments.last,
          fileSize: r.size,
          createdAt: r.modifiedAt,
          modifiedAt: r.modifiedAt,
        );
      }
    });
    addTearDown(() async {
      await ds.dispose();
      await ConnectionPoolHolder.dispose();
    });
    final container = await _pumpScreen(
      tester,
      records: records,
      dimensions: dimensions,
      locale: const Locale('en'),
      dark: false,
      size: const Size(1420, 880),
      withNavigation: true,
    );
    final gallery = container.read(localGalleryNotifierProvider.notifier);
    gallery.setGroupMode(GalleryGroupMode.none);
    gallery.setViewMode(GalleryViewMode.grid);
    gallery.setColumnWidth(160);
    await _settle(tester);
    Finder card(int i) => find.byWidgetPredicate(
      (w) => w is LocalImageCard && w.record.path == records[i].path,
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(card(0));
    await tester.tap(card(1));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _settle(tester);
    final drag = tester.widget<dnd.DragItemWidget>(
      find.descendant(of: card(0), matching: find.byType(dnd.DragItemWidget)),
    );
    final payload = await drag.dragItemProvider(
      dnd.DragItemRequest(
        location: tester.getCenter(card(0)),
        session: _GalleryDrag(),
      ),
    );
    final session = _GalleryDrop(payload!.localData);
    final regionFinder = find
        .descendant(
          of: find.byType(GalleryStackDropRegion),
          matching: find.byType(dnd.DropRegion),
        )
        .first;
    final region = tester.widget<dnd.DropRegion>(regionFinder);
    final target = tester.getCenter(card(2));
    final position = dnd.DropPosition(
      global: target,
      local: target - tester.getTopLeft(regionFinder),
    );
    final accepted = await region.onDropOver(
      dnd.DropOverEvent(session: session, position: position),
    );
    expect(accepted, dnd.DropOperation.copy);
    await tester.pump();
    expect(find.textContaining('Create stack · 3'), findsOneWidget);
    await _capture(tester, 'stacks-drag');
    void expectGalleryVisible() {
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(
        tester.widget<NavShell>(find.byType(NavShell)).data.tasks,
        isEmpty,
      );
      expect(card(2), findsOneWidget);
    }

    expectGalleryVisible();
    var completed = false;
    final completion = region.onPerformDrop(
      dnd.PerformDropEvent(
        session: session,
        position: position,
        acceptedOperation: accepted,
      ),
    );
    // SQLite runs on a real isolate, while Riverpod and UndoRedoHistory
    // use the widget binding's clock. Pump both until the edit is visible.
    unawaited(
      completion.then((_) {
        completed = true;
      }),
    );
    await tester.pump();
    expectGalleryVisible();
    await _capture(tester, 'stacks-released');
    for (var i = 0; i < 90 && !completed; i++) {
      await _settle(tester, rounds: 1);
      expectGalleryVisible();
    }
    expect(completed, isTrue);
    await _settle(tester);
    final stacks = container.read(galleryStacksProvider);
    expect(stacks.book.sizes.values.single, 3);
    expect(card(0), findsNothing);
    expect(card(1), findsNothing);
    expect(card(2), findsOneWidget);
    expect(
      container.read(localGallerySelectionNotifierProvider).isActive,
      isFalse,
    );
    expectGalleryVisible();
    await _capture(tester, 'stacks-merged');
    await tester.tap(find.text('Undo').last);
    await _settle(tester, rounds: 24);
    expect(stacks.book.ids, isEmpty);
    expectGalleryVisible();
    expect(card(0), findsOneWidget);
    expect(card(1), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _settle(tester, rounds: 24);
    expectGalleryVisible();
    expect(stacks.book.sizes.values.single, 3);
    expect(card(0), findsNothing);
    expect(card(1), findsNothing);
    await tester.pump(const Duration(seconds: 10));
    expectGalleryVisible();

    // Toolbar merges have no drop target. Selection order must not pin
    // an older image, unlike an explicit drop onto a single image.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(card(5));
    await tester.tap(card(3));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _settle(tester);
    await tester.tap(find.byKey(const Key('gallery-bulk-stack')));
    await _settle(tester, rounds: 24);
    final id = stacks.book.idFor(records[3].path)!;
    expect(stacks.book.pins.containsKey(id), isFalse);
    final group = container.read(galleryVisibleStacksProvider)[id]!;
    expect(group.cover.path, records[3].path);
    expect(container.read(localGalleryFocusNotifierProvider), group.cover.path);
    expect(card(5), findsNothing);
    expectGalleryVisible();
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'sidebar navigation restores all and favorites through recent browsing',
    (tester) async {
      final container = await _pumpScreen(
        tester,
        records: records.map((r) => r.copyWith(isFavorite: true)).toList(),
        dimensions: dimensions,
        locale: const Locale('zh'),
        dark: true,
        size: const Size(1600, 700),
      );
      final scroll = find.byKey(const Key('gallery-timeline-scroll'));
      ScrollController controller() =>
          tester.widget<SingleChildScrollView>(scroll).controller!;
      final allOffset = controller().position.maxScrollExtent * .6;
      expect(allOffset, greaterThan(0));
      controller().jumpTo(allOffset);
      await _settle(tester);
      await tester.tap(find.byKey(const Key('gallery-sidebar-favorites')));
      await _settle(tester);
      expect(controller().offset, 0);
      final favoriteOffset = controller().position.maxScrollExtent * .25;
      controller().jumpTo(favoriteOffset);
      await _settle(tester);
      await tester.tap(find.byKey(const Key('gallery-sidebar-recent')));
      await _settle(tester);
      await tester.tap(find.byKey(const Key('gallery-sidebar-all')));
      await _settle(tester);
      expect(controller().offset, closeTo(allOffset, .01));
      await tester.tap(find.byKey(const Key('gallery-sidebar-favorites')));
      await _settle(tester);
      expect(controller().offset, closeTo(favoriteOffset, .01));
      expect(
        container.read(localGallerySelectionNotifierProvider).selectedIds,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'recent and trash reuse the gallery without a dialog or sidebar shift',
    (tester) async {
      const pool = GalleryDeletePoolStore();
      final trashRow = find.byKey(const Key('gallery-sidebar-trash'));
      Finder trashCount(String count) =>
          find.descendant(of: trashRow, matching: find.text(count));
      final container = await _pumpScreen(
        tester,
        records: records,
        dimensions: dimensions,
        locale: const Locale('zh'),
        dark: true,
        size: const Size(1600, 1000),
        extraOverrides: [
          galleryTrashTimelineProvider.overrideWith(
            (ref) async => [
              for (final r in records.take(2))
                GalleryTimelineEntry(
                  path: r.path,
                  modifiedAt: r.modifiedAt,
                  width: dimensions[r.path]?.$1,
                  height: dimensions[r.path]?.$2,
                ),
            ],
          ),
        ],
      );
      final gallery = container.read(localGalleryNotifierProvider.notifier);
      expect(trashCount('0'), findsOneWidget);
      final pendingPaths = records.take(2).map((r) => r.path).toList();
      await tester.runAsync(() => pool.addAll(pendingPaths));
      await _settle(tester);
      expect(trashCount('2'), findsOneWidget);
      final beforeTitle = tester.getTopLeft(
        find.byKey(const Key('gallery-toolbar-sort')),
      );
      await tester.runAsync(() => gallery.recordViewed(records.first.path));
      await tester.tap(find.byKey(const Key('gallery-sidebar-recent')));
      await _settle(tester);
      expect(
        container.read(localGalleryNotifierProvider).browseScope,
        GalleryBrowseScope.recent,
      );
      expect(find.byType(GalleryTimelineView), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        container
            .read(localGalleryNotifierProvider)
            .timeline
            .entries
            .single
            .path,
        records.first.path,
      );
      await _capture(tester, 'recent-gallery');
      await tester.tap(trashRow);
      await _settle(tester);
      expect(trashCount('2'), findsOneWidget);
      expect(
        container.read(localGalleryNotifierProvider).browseScope,
        GalleryBrowseScope.trash,
      );
      for (final key in [
        'gallery-trash-restore-all',
        'gallery-trash-purge-all',
      ]) {
        expect(
          tester.widget<OutlinedButton>(find.byKey(Key(key))).onPressed,
          isNotNull,
        );
      }
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        tester.getTopLeft(find.byKey(const Key('gallery-toolbar-sort'))).dy,
        beforeTitle.dy,
      );
      final cards = tester.widgetList<LocalImageCard>(
        find.byType(LocalImageCard),
      );
      expect(cards.length, 2);
      expect(
        cards.every(
          (c) =>
              c.onFavoriteToggle == null &&
              c.onUseImage == null &&
              c.dragWrapper == null,
        ),
        isTrue,
      );
      await tester.tap(_cardFor(records.first));
      await _settle(tester);
      expect(find.byKey(const Key('gallery-inspector-reuse')), findsNothing);
      expect(find.text('恢复'), findsOneWidget);
      await tester.tap(_cardFor(records.first), buttons: kSecondaryMouseButton);
      await _settle(tester);
      expect(find.text('彻底删除'), findsOneWidget);
      await tester.tap(find.text('彻底删除'));
      await _settle(tester);
      expect(find.text('文件会立即从磁盘删除，无法恢复。'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await _settle(tester);
      expect(
        await tester.runAsync(() => File(records.first.path).exists()),
        isTrue,
      );
      await _capture(tester, 'trash-gallery');
      await tester.tap(find.byKey(const Key('gallery-sidebar-all')));
      await _settle(tester);
      expect(
        container.read(localGalleryNotifierProvider).browseScope,
        GalleryBrowseScope.library,
      );
      expect(
        container.read(localGallerySelectionNotifierProvider).selectedIds,
        isEmpty,
      );
      expect(container.read(localGalleryFocusNotifierProvider), isNull);
      await pool.restore([pendingPaths.first], () async {});
      await _settle(tester);
      expect(trashCount('1'), findsOneWidget);
      await pool.removeAll([pendingPaths.last]);
      await _settle(tester);
      expect(trashCount('0'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('单张和批量移入删除池只确认一次', (tester) async {
    final operations = _RecordingBulkOperations();
    final container = await _pumpScreen(
      tester,
      records: records,
      dimensions: dimensions,
      locale: const Locale('zh'),
      dark: true,
      size: const Size(1600, 1000),
      extraOverrides: [
        bulkOperationNotifierProvider.overrideWith(() => operations),
      ],
    );
    final dialog = find.byKey(const Key('gallery-delete-dialog'));
    final confirm = find.byKey(const Key('gallery-delete-confirm'));
    final first = records.first;
    await tester.tap(_cardFor(first), buttons: kSecondaryMouseButton);
    await _settle(tester);
    await tester.tap(find.text('删除'));
    await _settle(tester);
    expect(find.text('将这张图片移入删除池？'), findsOneWidget);
    expect(operations.deleted, isEmpty);
    await tester.tap(confirm);
    await _settle(tester);
    expect(dialog, findsNothing);
    expect(operations.deleted, [
      [first.path],
    ]);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 300));

    final paths = records.take(2).map((record) => record.path).toList();
    container.read(localGallerySelectionNotifierProvider.notifier)
      ..enter()
      ..selectAll(paths);
    await tester.pump();
    await tester.tap(find.byKey(const Key('gallery-bulk-delete')));
    await _settle(tester);
    expect(find.text('将 2 张图片移入删除池？'), findsOneWidget);
    expect(operations.deleted, hasLength(1));
    await _capture(tester, 'gallery-delete-confirm');
    await tester.tap(confirm);
    await _settle(tester);
    expect(dialog, findsNothing);
    expect(operations.deleted, [
      [first.path],
      paths,
    ]);
    expect(
      container.read(localGallerySelectionNotifierProvider).isActive,
      false,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'gallery shortcuts respect search focus and reuse opens only the selected image',
    (tester) async {
      final bulk = _RecordingBulkOperations();
      final container = await _pumpScreen(
        tester,
        records: records,
        dimensions: dimensions,
        locale: const Locale('zh'),
        dark: false,
        size: const Size(1600, 1000),
        extraOverrides: [
          bulkOperationNotifierProvider.overrideWith(() => bulk),
        ],
      );
      final field = find
          .descendant(
            of: find.byType(LocalGalleryToolbar),
            matching: find.byType(TextField),
          )
          .first;
      await tester.tap(field);
      await tester.pump();
      Future<void> type(String text) async {
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          ),
        );
        await tester.pump(const Duration(milliseconds: 550));
      }

      Future<void> key(LogicalKeyboardKey key, {bool shift = false}) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(key);
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
      }

      final controller = tester.widget<TextField>(field).controller!;
      await type('blue');
      await type('blue eyes');
      await key(LogicalKeyboardKey.keyZ);
      expect(controller.text, 'blue');
      await key(LogicalKeyboardKey.keyY);
      expect(controller.text, 'blue eyes');
      await key(LogicalKeyboardKey.keyZ);
      await key(LogicalKeyboardKey.keyZ, shift: true);
      expect(controller.text, 'blue eyes');
      expect(bulk.calls, isEmpty);
      await type('');
      await _settle(tester);
      final target = records.first;
      container
          .read(localGalleryFocusNotifierProvider.notifier)
          .focus(target.path);
      await key(LogicalKeyboardKey.keyR);
      await _settle(tester);
      expect(find.byType(ImageDestinationDialog), findsNothing);
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pump();
      tester
          .widget<KeyboardListener>(find.byType(KeyboardListener).first)
          .focusNode
          .requestFocus();
      await tester.pump();
      await key(LogicalKeyboardKey.keyZ);
      await _settle(tester);
      await key(LogicalKeyboardKey.keyY);
      await _settle(tester);
      expect(bulk.calls, ['undo', 'redo']);
      expect(container.read(localGalleryFocusNotifierProvider), target.path);
      await key(LogicalKeyboardKey.keyR);
      await _settle(tester, rounds: 20);
      final dialog = find.byType(ImageDestinationDialog);
      expect(
        tester.widget<ImageDestinationDialog>(dialog).fileName,
        'image_0.png',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(container.read(localGalleryFocusNotifierProvider), target.path);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(minutes: 1));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  final cases = <(Locale, bool, Size, String)>[
    (const Locale('zh'), false, const Size(1600, 1000), 'zh-light-wide'),
    (const Locale('zh'), true, const Size(1600, 1000), 'zh-dark-wide'),
    (const Locale('zh'), true, const Size(1920, 1080), 'zh-dark-1080p'),
    (const Locale('en'), false, const Size(1600, 1000), 'en-light-wide'),
    (const Locale('ja'), true, const Size(1600, 1000), 'ja-dark-wide'),
    (const Locale('ko'), false, const Size(1366, 768), 'ko-light-laptop'),
    (const Locale('zh'), false, const Size(1100, 760), 'zh-light-narrow'),
    (
      const Locale('zh', 'TW'),
      false,
      const Size(1600, 1000),
      'zh-TW-light-wide',
    ),
    (const Locale('zh', 'TW'), true, const Size(1600, 1000), 'zh-TW-dark-wide'),
  ];

  testWidgets('sidebar refresh shows disk results before the index is synced', (
    tester,
  ) async {
    final service = _PausedRefreshGallery([records.first], records[1].path);
    final container = await _pumpScreen(
      tester,
      records: records,
      dimensions: dimensions,
      locale: const Locale('zh'),
      dark: false,
      size: const Size(1600, 1000),
      serviceOverride: service,
    );
    final button = find.byKey(const Key('gallery-sidebar-refresh'));

    expect(find.text('索引已同步 · 1'), findsOneWidget);
    await tester.tap(button);
    await _settle(tester);
    expect(find.text('索引本地图片中...'), findsOneWidget);
    expect(tester.widget<IconButton>(button).onPressed, isNull);
    expect(container.read(localGalleryNotifierProvider).timeline.length, 2);

    service.finishIndex.complete();
    await _settle(tester);
    expect(find.text('索引已同步 · 2'), findsOneWidget);
    expect(tester.widget<IconButton>(button).onPressed, isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('repeated app focus changes do not reload the gallery', (
    tester,
  ) async {
    final container = await _pumpScreen(
      tester,
      records: records,
      dimensions: dimensions,
      locale: const Locale('zh'),
      dark: false,
      size: const Size(1600, 1000),
    );
    final service =
        container.read(galleryServiceProvider) as FakeLocalGalleryService;
    final timelineRequests = service.timelineRequests;
    final before = container.read(localGalleryNotifierProvider).timeline;
    for (var i = 0; i < 3; i++) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump(const Duration(seconds: 6));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 6));
    }
    expect(service.refreshCount, 0);
    expect(service.timelineRequests, timelineRequests);
    expect(container.read(localGalleryNotifierProvider).timeline, same(before));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets(
    'gallery context action imports original onto canvas and navigates home',
    (tester) async {
      final generation = _CanvasImportGeneration();
      final router = GoRouter(
        initialLocation: '/gallery',
        routes: [
          GoRoute(
            path: '/gallery',
            builder: (context, state) => const LocalGalleryScreen(),
          ),
          GoRoute(
            path: '/',
            builder: (context, state) =>
                const Scaffold(body: Text('canvas-home')),
          ),
        ],
      );
      addTearDown(router.dispose);
      final container = await _pumpScreen(
        tester,
        records: records,
        dimensions: dimensions,
        locale: const Locale('zh'),
        dark: false,
        size: const Size(1600, 1000),
        router: router,
        extraOverrides: [
          imageGenerationNotifierProvider.overrideWith(() => generation),
          localStorageServiceProvider.overrideWith(
            (ref) => InMemoryLocalStorageService(),
          ),
        ],
      );
      final draft = container.read(generationParamsNotifierProvider);
      final record = records.first;
      final original = await tester.runAsync(
        () => File(record.path).readAsBytes(),
      );
      await tester.tap(_cardFor(record), buttons: kSecondaryMouseButton);
      await _settle(tester);
      expect(find.text('放入画布'), findsOneWidget);
      await _capture(tester, 'canvas-context-action');
      await tester.tap(find.text('放入画布'));
      await _settle(tester);
      expect(find.text('canvas-home'), findsOneWidget);
      final image = container
          .read(imageGenerationNotifierProvider)
          .currentImages
          .single;
      expect(image.bytes, original);
      expect(image.filePath, isNull);
      expect(container.read(generationPreviewSelectionProvider), image.id);
      expect(
        container.read(canvasHistoryFocusRequestProvider)!.imageId,
        image.id,
      );
      expect(container.read(generationParamsNotifierProvider), same(draft));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(minutes: 1));
    },
  );

  testWidgets(
    'context copy uses captured original once and permits character-only Prompt',
    (tester) async {
      final record = records.first.copyWith(
        metadata: const NaiImageMetadata(
          prompt: '',
          characterPrompts: ['blue eyes'],
        ),
      );
      final copies = <String>[];
      final clipboard = _RecordingClipboard(copies.add);
      final container = await _pumpScreen(
        tester,
        records: [record, ...records.skip(1)],
        dimensions: dimensions,
        locale: const Locale('en'),
        dark: false,
        size: const Size(1600, 1000),
        extraOverrides: [
          imageClipboardServiceProvider.overrideWithValue(clipboard),
        ],
      );
      await tester.tap(_cardFor(record), buttons: kSecondaryMouseButton);
      await _settle(tester);
      final prompt = tester.widget<UiPressable>(
        find.ancestor(
          of: find.text('Copy Prompt'),
          matching: find.byType(UiPressable),
        ),
      );
      expect(prompt.onTap, isNotNull);
      final button = tester.widget<UiPressable>(
        find.ancestor(
          of: find.text('Copy image'),
          matching: find.byType(UiPressable),
        ),
      );
      button.onTap!();
      await tester.pump();
      for (var i = 0; i < 10 && copies.isEmpty; i++) {
        await tester.runAsync(
          () async => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(find.byKey(const Key('image-action-menu')), findsNothing);
      expect(copies, [record.path]);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(minutes: 1));
    },
  );

  for (final (locale, dark, width) in [
    (const Locale('zh'), true, 1440.0),
    (const Locale('en'), false, 1000.0),
    (const Locale('ja'), true, 1120.0),
  ]) {
    testWidgets(
      'gallery time rail zoom and photo preview ${locale.languageCode}',
      (tester) async {
        final dated = [
          for (final (i, record) in records.indexed)
            record.copyWith(
              modifiedAt: DateTime(2026, 8, 17, 9, 47).subtract(
                Duration(minutes: i * 17 + const [0, 7, -4, 2, 10][i % 5]),
              ),
            ),
        ];
        final container = await _pumpScreen(
          tester,
          records: dated,
          dimensions: dimensions,
          locale: locale,
          dark: dark,
          size: Size(width, 720),
        );
        container
            .read(localGalleryNotifierProvider.notifier)
            .setGroupMode(GalleryGroupMode.month);
        await _settle(tester, rounds: 4);
        final rail = find.byKey(const Key('gallery-timeline-scrubber'));
        final scroll = tester
            .widget<SingleChildScrollView>(
              find.byKey(const Key('gallery-timeline-scroll')),
            )
            .controller!;
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        final center = tester.getCenter(rail);
        await mouse.addPointer(location: center);
        await mouse.moveTo(center);
        await tester.pump();
        final before = scroll.offset;
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: center,
            scrollDelta: const Offset(0, -200),
          ),
        );
        await _settle(tester);
        expect(scroll.offset, before);
        expect(
          container.read(localGalleryNotifierProvider).groupMode,
          GalleryGroupMode.month,
        );
        final time = find.descendant(of: rail, matching: find.text('4:07'));
        expect(time, findsOneWidget);
        await mouse.moveTo(tester.getCenter(time));
        await _settle(tester, rounds: 8);
        expect(
          find.descendant(of: rail, matching: find.textContaining(' 4:07')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: rail, matching: find.byType(Image)),
          findsOneWidget,
        );
        await _capture(tester, 'rail-preview-${locale.languageCode}');
        await mouse.down(tester.getCenter(time));
        await tester.pump();
        await mouse.up();
        await _settle(tester);
        expect(scroll.offset, greaterThan(before));
        expect(
          tester
              .getCenter(
                find.byKey(const Key('gallery-timeline-scrubber-thumb')),
              )
              .dy,
          closeTo(tester.getCenter(time).dy, 1),
        );
        await _capture(tester, 'rail-picked-${locale.languageCode}');
        await mouse.removePointer();
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.pump(const Duration(minutes: 1));
      },
    );
  }

  for (final (locale, dark, size, name) in cases) {
    testWidgets('local gallery three-pane layout $name', (tester) async {
      final container = await _pumpScreen(
        tester,
        records: records,
        dimensions: dimensions,
        locale: locale,
        dark: dark,
        size: size,
      );

      if (size.width > 800) {
        await _capture(tester, '$name-header');
        final l = AppLocalizations.of(
          tester.element(find.byType(LocalGalleryScreen)),
        )!;
        final title = find.text(l.localGallery_title);
        final toolbar = find.byType(LocalGalleryToolbar);
        final rowCenter = tester.getCenter(toolbar).dy;
        final breadcrumb = find.descendant(
          of: toolbar,
          matching: find.text(l.localGallery_allImages),
        );
        expect(tester.getCenter(breadcrumb).dy, closeTo(rowCenter, .6));
        expect(tester.getCenter(title).dy, closeTo(rowCenter, .6));
        expect(
          tester.getCenter(find.byType(GalleryAddMenuButton)).dy,
          closeTo(rowCenter, .6),
        );
        final add = find.byType(GalleryAddMenuButton);
        final addIcon = find.descendant(of: add, matching: find.byType(Icon));
        final addInk = find.descendant(
          of: add,
          matching: find.byWidgetPredicate((w) => w is InkResponse),
        );
        expect(tester.getRect(addIcon).center, tester.getRect(addInk).center);
      }

      // 单击第二张：进入查看，详情面板显示参数
      final cards = find.byType(LocalImageCard);
      expect(cards, findsWidgets);
      await tester.tap(cards.at(1));
      await _settle(tester);
      expect(container.read(localGalleryFocusNotifierProvider), isNotNull);

      final inspector = find.byType(GalleryInspectorPanel);
      if (size.width >= 1300) {
        expect(inspector, findsOneWidget);
        for (final button
            in tester
                .widgetList<IconButton>(
                  find.descendant(
                    of: inspector,
                    matching: find.byType(IconButton),
                  ),
                )
                .where(
                  (b) => b.style?.fixedSize?.resolve({}) == const Size(32, 32),
                )) {
          final host = find.byWidget(button);
          final icon = find.descendant(of: host, matching: find.byType(Icon));
          final ink = find.descendant(
            of: host,
            matching: find.byWidgetPredicate((w) => w is InkResponse),
          );
          expect(tester.getRect(icon).center, tester.getRect(ink).center);
        }
        expect(
          find.byKey(const Key('gallery-inspector-reuse')),
          findsOneWidget,
        );
      } else {
        expect(inspector, findsNothing);
      }

      // 悬停第五张：底部渐变与操作按钮
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(tester.getCenter(cards.at(4)));
      await _settle(tester, rounds: 4);

      expect(tester.takeException(), isNull);
      await _capture(tester, name);

      // 多选：底部浮动操作条
      container
          .read(localGallerySelectionNotifierProvider.notifier)
          .enterAndSelect(records[2].path);
      container
          .read(localGallerySelectionNotifierProvider.notifier)
          .select(records[3].path);
      await _settle(tester, rounds: 4);
      expect(
        find.byKey(const Key('gallery-floating-bulk-bar')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await _capture(tester, '$name-selection');

      // 只有一张图的那天：保持目标行高靠左，不被拉满整行；悬停按钮在右下角
      container.read(localGallerySelectionNotifierProvider.notifier).exit();
      final position = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(GalleryTimelineView),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      final lone = _cardFor(records[_loneIndex]);
      while (lone.evaluate().isEmpty &&
          position.pixels < position.maxScrollExtent) {
        position.jumpTo(
          (position.pixels + 300).clamp(0.0, position.maxScrollExtent),
        );
        await _settle(tester, rounds: 2);
      }
      await Scrollable.ensureVisible(
        tester.element(lone),
        alignment: 0.4,
        duration: Duration.zero,
      );
      await _settle(tester, rounds: 4);
      final loneCard = tester.widget<LocalImageCard>(lone);
      expect(loneCard.height, GalleryColumnWidthStore.defaultColumnWidth);
      final (w, h) = dimensions[records[_loneIndex].path]!;
      expect(loneCard.width, closeTo(loneCard.height * w / h, 0.5));
      await gesture.moveTo(tester.getCenter(lone));
      await _settle(tester, rounds: 4);
      expect(tester.takeException(), isNull);
      await _capture(tester, '$name-lone');

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(minutes: 1));
    });
  }

  testWidgets(
    'card arrow opens the shared import dialog and cancellation preserves gallery state',
    (tester) async {
      final container = await _pumpScreen(
        tester,
        records: records,
        dimensions: dimensions,
        locale: const Locale('zh'),
        dark: false,
        size: const Size(1600, 1000),
      );
      final focusBefore = container.read(localGalleryFocusNotifierProvider);
      final recordBefore = records[1];
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(
        location: tester.getCenter(_cardFor(recordBefore)),
      );
      await tester.pumpAndSettle();
      final arrow = find.descendant(
        of: _cardFor(recordBefore),
        matching: find.byIcon(StudioIcons.gallerySend),
      );
      expect(arrow, findsOneWidget);
      await tester.tap(arrow);
      await _settle(tester, rounds: 20);
      expect(find.byType(ImageDestinationDialog), findsOneWidget);
      expect(find.byType(MenuItemButton), findsNothing);
      final dialog = tester.widget<ImageDestinationDialog>(
        find.byType(ImageDestinationDialog),
      );
      expect(dialog.metadata?.prompt, recordBefore.metadata?.prompt);
      expect(dialog.fileName, 'image_1.png');
      await _capture(tester, 'card-arrow-import-dialog');
      await tester.tap(find.byTooltip('关闭').last);
      await tester.pumpAndSettle();
      expect(find.byType(ImageDestinationDialog), findsNothing);
      expect(container.read(localGalleryFocusNotifierProvider), focusBefore);
      expect(records[1], recordBefore);
      expect(tester.takeException(), isNull);
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(minutes: 1));
    },
  );

  testWidgets(
    'inspector translates each field independently and stores at the click point',
    (tester) async {
      final disableShadows = debugDisableShadows;
      debugDisableShadows = false;
      addTearDown(() => debugDisableShadows = disableShadows);
      final metadata = records[1].metadata!.copyWith(
        prompt: '1.5::blue eyes, white hair ::, scenery',
        characterPrompts: ['girl, 1.3::long hair::'],
        negativePrompt: 'lowres, 0.8::bad quality::',
      );
      final samples = [...records];
      samples[1] = samples[1].copyWith(metadata: metadata);
      final requests = <String>[];
      final container = await _pumpScreen(
        tester,
        records: samples,
        dimensions: dimensions,
        locale: const Locale('zh'),
        dark: false,
        size: const Size(1600, 1000),
        translator: (doc, _) async {
          requests.add(doc.text);
          return PillDocument(
            text: '\uE000',
            instances: {
              '\uE000': PillInstance(
                blockId: '',
                translation: TranslationPill(
                  source: doc.text,
                  zh: '测试译文：${doc.text}',
                  languageCode: 'zh',
                ),
              ),
            },
          );
        },
      );
      await tester.tap(_cardFor(samples[1]));
      await _settle(tester);
      expect(find.byType(PromptSection), findsAtLeastNWidgets(1));
      expect(requests, isEmpty);
      await _capture(tester, 'feedback-aligned-original');
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      for (var i = 0; i < 3; i++) {
        final field = ['positive', 'character-0', 'negative'][i];
        final section = find.byKey(
          ValueKey('gallery-prompt-${samples[1].path}-$field'),
        );
        await tester.scrollUntilVisible(
          section,
          200,
          scrollable: find
              .descendant(
                of: find.byType(GalleryInspectorPanel),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await Scrollable.ensureVisible(tester.element(section), alignment: .3);
        await tester.pumpAndSettle();
        await mouse.moveTo(tester.getCenter(section));
        await tester.pumpAndSettle();
        final button = find
            .descendant(
              of: section,
              matching: find.byKey(const Key('detail-prompt-translate')),
            )
            .hitTestable();
        expect(button, findsOneWidget);
        await _capture(tester, 'feedback-hover-field-$i');
        await tester.tap(button);
        await tester.pumpAndSettle();
        await _capture(tester, 'feedback-blocks-field-$i');
      }
      expect(requests, [
        metadata.prompt,
        metadata.characterPrompts.single,
        metadata.negativePrompt,
      ]);
      final section = find.byType(PromptSection).first;
      await Scrollable.ensureVisible(tester.element(section), alignment: .3);
      await tester.pumpAndSettle();
      final block = find.descendant(
        of: section,
        matching: find.byWidgetPredicate(
          (w) => w is Draggable<PromptBlockDragData>,
        ),
      );
      expect(
        tester
            .widget<Draggable<PromptBlockDragData>>(block)
            .data!
            .translation!
            .source,
        metadata.prompt,
      );
      await tester.tap(block);
      await tester.pumpAndSettle();
      expect(find.text('存入积木'), findsOneWidget);
      expect(find.byIcon(StudioIcons.promptBlockPalette), findsOneWidget);
      expect(
        tester
            .getSize(
              find.descendant(
                of: find.byKey(const Key('image-action-menu')),
                matching: find.byType(UiPressable),
              ),
            )
            .width,
        lessThan(190),
      );
      await _capture(tester, 'feedback-gallery-store');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(minutes: 1));
      debugDisableShadows = disableShadows;
    },
  );

  testWidgets(
    'statistics navigation survives preference restoration and retained gallery updates',
    (tester) async {
      final criteria = FilterCriteria(
        naiOnly: false,
        indexedDate: true,
        dateEndExclusive: true,
        dateStart: DateTime(2026, 10, 5),
        dateEnd: DateTime(2026, 10, 12),
        filterMinSteps: 28,
        filterMaxSteps: 28,
      );
      final navigation = ValueNotifier<GalleryNavigationRequest?>(
        GalleryNavigationRequest(criteria: criteria),
      );
      addTearDown(navigation.dispose);
      final container = await _pumpScreen(
        tester,
        records: records,
        dimensions: dimensions,
        locale: const Locale('zh'),
        dark: false,
        size: const Size(1600, 1000),
        navigation: navigation,
      );
      expect(
        container.read(localGalleryNotifierProvider).filterCriteria,
        criteria,
      );
      final next = criteria.copyWith(filterMinSteps: 20, filterMaxSteps: 20);
      navigation.value = GalleryNavigationRequest(criteria: next);
      await _settle(tester);
      expect(container.read(localGalleryNotifierProvider).filterCriteria, next);
      await container
          .read(localGalleryNotifierProvider.notifier)
          .clearAllFilters();
      expect(
        container.read(localGalleryNotifierProvider).hasSessionFilters,
        isFalse,
      );
      navigation.value = null;
      await _settle(tester, rounds: 2);
      expect(
        container.read(localGalleryNotifierProvider).hasSessionFilters,
        isFalse,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(minutes: 1));
    },
  );

  testWidgets(
    'statistics navigation opens existing folder flow once per request without native IO',
    (tester) async {
      final picker = _CancelledFolderPicker();
      FilePicker.platform = picker;
      final navigation = ValueNotifier<GalleryNavigationRequest?>(
        GalleryNavigationRequest(addFolder: true),
      );
      addTearDown(navigation.dispose);
      final container = await _pumpScreen(
        tester,
        records: records,
        dimensions: dimensions,
        locale: const Locale('zh'),
        dark: false,
        size: const Size(1600, 1000),
        navigation: navigation,
      );
      expect(picker.calls, 1);
      container.read(localGalleryFocusNotifierProvider.notifier).clear();
      await _settle(tester, rounds: 2);
      expect(picker.calls, 1);
      navigation.value = GalleryNavigationRequest(addFolder: true);
      await _settle(tester);
      expect(picker.calls, 2);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(minutes: 1));
    },
  );
}

class _CancelledFolderPicker extends FilePicker {
  var calls = 0;
  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async {
    calls++;
    return null;
  }
}

final _captureKey = GlobalKey();

/// 样本里独占一天的那张（真实样本中是 1920×1088 横图）
const _loneIndex = 10;

Finder _cardFor(LocalImageRecord record) => find.byWidgetPredicate(
  (widget) => widget is LocalImageCard && widget.record.path == record.path,
);

/// Use the temporary SQLite favorites as the source for the fixture timeline.
class _IndexedFavorites extends FakeLocalGalleryService {
  _IndexedFavorites(this.samples, this.db) : super(samples);
  final List<LocalImageRecord> samples;
  final GalleryDataSource db;

  @override
  Future<int> getFavoriteCount() => db.getFavoriteCount();

  int? _collectionCount;
  @override
  int get filteredCount => _collectionCount ?? super.filteredCount;

  @override
  Future<List<GalleryTimelineEntry>> getTimelineEntries() async {
    final timeline = await super.getTimelineEntries();
    _collectionCount = null;
    final id = currentFilter.collectionId;
    if (id == null) return timeline;
    final result = await GalleryFilterService(db).applyFilters([
      for (final e in timeline) File(e.path),
    ], FilterCriteria(collectionId: id, naiOnly: false));
    final visible = result.files.map((file) => file.path).toSet();
    final matches = timeline.where((e) => visible.contains(e.path)).toList();
    _collectionCount = matches.length;
    return matches;
  }

  @override
  Future<void> applyFilter(FilterCriteria criteria) async {
    final favorites = (await db.getFavoriteFilePaths()).toSet();
    for (final r in samples) {
      if (favorites.contains(r.path) != await super.isFavorite(r.path)) {
        await super.toggleFavorite(r.path);
      }
    }
    await super.applyFilter(criteria);
  }
}

class _PausedRefreshGallery extends FakeLocalGalleryService {
  _PausedRefreshGallery(super.records, this.newPath);

  final String newPath;
  final finishIndex = Completer<void>();

  @override
  Future<void> refresh({
    bool scan = true,
    Future<void> Function()? onFilesRefreshed,
  }) async {
    await addNewImageImmediately(newPath);
    await super.refresh(scan: scan, onFilesRefreshed: onFilesRefreshed);
    await finishIndex.future;
  }
}

class _RecordingBulkOperations extends BulkOperationNotifier {
  final calls = <String>[];
  final deleted = <List<String>>[];
  @override
  BulkOperationState build() =>
      const BulkOperationState(canUndo: true, canRedo: true);
  @override
  Future<BulkOperationResult> bulkDelete(List<String> imagePaths) async {
    deleted.add(imagePaths);
    return (success: imagePaths.length, failed: 0, errors: <String>[]);
  }

  @override
  Future<void> undo() async {
    calls.add('undo');
  }

  @override
  Future<void> redo() async {
    calls.add('redo');
  }
}

Future<ProviderContainer> _pumpScreen(
  WidgetTester tester, {
  required List<LocalImageRecord> records,
  required Map<String, (int, int)> dimensions,
  required Locale locale,
  required bool dark,
  required Size size,
  Future<PillDocument> Function(PillDocument, String)? translator,
  ValueNotifier<GalleryNavigationRequest?>? navigation,
  GoRouter? router,
  List<Override> extraOverrides = const [],
  FakeLocalGalleryService? serviceOverride,
  bool withNavigation = false,
  bool realCollections = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final service =
      serviceOverride ??
      FakeLocalGalleryService(records, dimensions: dimensions);
  final container = ProviderContainer(
    overrides: [
      ...extraOverrides,
      if (withNavigation) ...navShellTestOverrides(),
      galleryFileMonitorProvider.overrideWith(
        (ref) => fakeGalleryFileMonitor(),
      ),
      if (translator != null)
        detailPromptTranslatorProvider.overrideWithValue(translator),
      galleryServiceProvider.overrideWith(
        () => FakeGalleryServiceNotifier(service),
      ),
      galleryCategoryNotifierProvider.overrideWith(_FakeCategoryNotifier.new),
      if (!realCollections)
        collectionNotifierProvider.overrideWith(_FakeCollectionNotifier.new),
      shortcutConfigNotifierProvider.overrideWith(
        _FakeShortcutConfigNotifier.new,
      ),
      kritaBridgeNotifierProvider.overrideWith(
        (ref) => _TestKritaBridgeNotifier(),
      ),
    ],
  );
  final theme = AppTheme.getTheme(
    AppStyle.geist,
    dark ? Brightness.dark : Brightness.light,
    fontConfig: FontConfig.defaultFont,
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: router != null
          ? MaterialApp.router(
              debugShowCheckedModeBanner: false,
              locale: locale,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: theme,
              routerConfig: router,
              builder: (context, child) => RepaintBoundary(
                key: _captureKey,
                child: TextEditingShortcuts(
                  child: WindowChromeScope(child: _CaptionStub(child: child!)),
                ),
              ),
            )
          : MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: locale,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: theme,
              builder: (context, child) => RepaintBoundary(
                key: _captureKey,
                child: TextEditingShortcuts(
                  child: WindowChromeScope(child: _CaptionStub(child: child!)),
                ),
              ),
              home: withNavigation
                  ? galleryWithNavigation(const LocalGalleryScreen())
                  : navigation == null
                  ? const LocalGalleryScreen()
                  : ValueListenableBuilder<GalleryNavigationRequest?>(
                      valueListenable: navigation,
                      builder: (context, request, _) =>
                          LocalGalleryScreen(navigationRequest: request),
                    ),
            ),
    ),
  );
  await _settle(tester, rounds: 30);
  return container;
}

/// 交替推进真实事件循环与假异步区：缩略图存在性检查与解码都是真实 IO。
Future<void> _settle(WidgetTester tester, {int rounds = 12}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (Platform.environment['CAPTURE_LOCAL_GALLERY'] != '1') return;
  await tester.runAsync(() async {
    final boundary =
        _captureKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory(
      Platform.environment['LOCAL_GALLERY_CAPTURE_DIR'] ??
          (Platform.environment['GALLERY_FOLLOWUP_CAPTURE'] == '1'
              ? '.dart_tool/gallery-followup-captures/gallery'
              : Platform.environment['GALLERY_FEEDBACK_CAPTURE'] == '1'
              ? '.dart_tool/gallery-feedback-captures/gallery'
              : '.dart_tool/local-gallery-captures'),
    )..createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

/// 在右上角画出窗口按钮占位，便于核对标题栏避让。
class _CaptionStub extends StatelessWidget {
  const _CaptionStub({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    return Stack(
      children: [
        Positioned.fill(child: child),
        Positioned(
          top: 0,
          right: 0,
          width: WindowChromeScope.controlsWidth,
          height: WindowChromeScope.height,
          child: IgnorePointer(
            child: Row(
              children: [
                for (final icon in [
                  Icons.remove,
                  Icons.crop_square,
                  Icons.close,
                ])
                  Expanded(child: Icon(icon, size: 14, color: color)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TestKritaBridgeNotifier extends KritaBridgeNotifier {
  @override
  Future<void> close() async {}
}

class _CanvasImportGeneration extends ImageGenerationNotifier {
  @override
  ImageGenerationState build() => const ImageGenerationState();
}

class _FakeShortcutConfigNotifier extends ShortcutConfigNotifier {
  @override
  Future<ShortcutConfig> build() async => ShortcutConfig.createDefault();
}

class _FakeCollectionNotifier extends CollectionNotifier {
  @override
  CollectionState build() {
    final now = DateTime(2026, 9, 1);
    return CollectionState(
      collections: [
        ImageCollection(
          id: 'wof',
          name: 'W.O.F',
          createdAt: now,
          isFolder: true,
          imageCount: 77,
        ),
        ImageCollection(
          id: 'artists',
          name: '画师收藏集',
          createdAt: now,
          parentId: 'wof',
        ),
        ImageCollection(
          id: 'travel',
          name: '旅行',
          createdAt: now,
          parentId: 'wof',
          imageCount: 77,
        ),
      ],
    );
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refresh() async {}
}

class _FakeCategoryNotifier extends GalleryCategoryNotifier {
  @override
  Future<void> applyDeletedPaths(List<String> paths) async {}

  @override
  GalleryCategoryState build() {
    final now = DateTime(2026, 9, 1);
    GalleryCategory category(
      String id,
      String name,
      int count, {
      String? parent,
      int order = 0,
    }) => GalleryCategory(
      id: id,
      name: name,
      folderPath: parent == null ? name : '$parent/$name',
      parentId: parent,
      imageCount: count,
      sortOrder: order,
      createdAt: now,
      updatedAt: now,
    );
    return GalleryCategoryState(
      categories: [
        category('root', '01_图库', 48809),
        category('v3', 'NAI 3', 375, parent: 'root', order: 0),
        category('v4', 'NAI 4', 749, parent: 'root', order: 1),
        category('v45', 'NAI 4.5', 27049, parent: 'root', order: 2),
        category('v45r', 'R18', 7217, parent: 'v45', order: 0),
        category('v45n', '正常向', 19832, parent: 'v45', order: 1),
        category('v5', 'NAI 5', 17543, parent: 'root', order: 3),
        category('misc', '_杂物', 0, parent: 'root', order: 4),
        category('explore', 'style_explore_runs', 32, order: 1),
        category('uncategorized', galleryUncategorizedFolderName, 32, order: 1),
        category('d1', '2026-09-09', 3, order: 2),
        category('d2', '2026-09-13', 2, order: 3),
        category('d3', '2026-09-21', 1, order: 4),
      ],
    );
  }

  @override
  Future<void> refresh() async {}

  @override
  Future<void> syncWithFileSystem() async {}
}

/// 准备样本：有 `GALLERY_CAPTURE_IMAGES` 时读真实缩略图与清单，否则生成色块图。
/// 每张图同时写好三档缩略图，卡片直接命中缓存而不进生成 isolate。
Future<(List<LocalImageRecord>, Map<String, (int, int)>)> _prepareImages(
  Directory dir,
) async {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day, 14);
  // 样本按时间倒序：今天 6 张、昨天 4 张、前天只有 [_loneIndex] 一张、更早 31 张
  final dates = [
    for (var i = 0; i < 6; i++) today.subtract(Duration(minutes: i * 7)),
    for (var i = 0; i < 4; i++)
      today.subtract(Duration(days: 1, minutes: i * 9)),
    today.subtract(const Duration(days: 2)),
    for (var i = 0; i < 31; i++)
      today.subtract(Duration(days: 3 + i ~/ 9, minutes: i * 11)),
  ];

  final source = Platform.environment['GALLERY_CAPTURE_IMAGES'];
  final samples = <(List<int>, int, int, Map<String, dynamic>)>[];
  if (source != null && File('$source/manifest.json').existsSync()) {
    final manifest =
        jsonDecode(File('$source/manifest.json').readAsStringSync()) as List;
    for (final item in manifest.cast<Map<String, dynamic>>()) {
      final file = File('$source/${item['src']}');
      if (!file.existsSync()) continue;
      samples.add((
        file.readAsBytesSync(),
        int.parse('${item['w']}'),
        int.parse('${item['h']}'),
        item,
      ));
    }
  }
  if (samples.isEmpty) {
    const sizes = [(832, 1216), (1216, 832), (1024, 1024)];
    for (var i = 0; i < 42; i++) {
      final (w, h) = sizes[i % 3];
      final image = img.Image(width: w ~/ 8, height: h ~/ 8);
      img.fill(
        image,
        color: img.ColorRgb8(
          60 + (i * 37) % 180,
          80 + (i * 53) % 150,
          100 + (i * 29) % 140,
        ),
      );
      samples.add((img.encodeJpg(image), w, h, const {}));
    }
  }

  final thumbs = Directory(
    '${dir.path}${Platform.pathSeparator}${ThumbnailCacheService.thumbsDirName}'
    '${Platform.pathSeparator}${ThumbnailCacheService.cacheVersionDirName}',
  )..createSync(recursive: true);
  final records = <LocalImageRecord>[];
  final dimensions = <String, (int, int)>{};
  for (var i = 0; i < samples.length && i < dates.length; i++) {
    final (bytes, w, h, meta) = samples[i];
    final path = '${dir.path}${Platform.pathSeparator}image_$i.png';
    File(path).writeAsBytesSync(bytes);
    for (final size in ThumbnailSize.values) {
      File(
        '${thumbs.path}${Platform.pathSeparator}'
        '${ThumbnailCacheService.buildThumbnailFileNameForTest(path, size: size)}',
      ).writeAsBytesSync(bytes);
    }
    dimensions[path] = (w, h);
    final ver = meta['ver'] as String?;
    records.add(
      LocalImageRecord(
        path: path,
        size: 1400000 + i * 3917,
        modifiedAt: dates[i],
        isFavorite: i % 7 == 3,
        metadata: NaiImageMetadata(
          prompt:
              (meta['prompt'] as String?) ??
              '1girl, solo, silver hair, blue eyes, black capelet, '
                  'outdoors, ocean, very aesthetic, masterpiece, no text',
          negativePrompt:
              (meta['uc'] as String?) ??
              'lowres, artistic error, film grain, scan artifacts, worst '
                  'quality, bad quality, jpeg artifacts, very displeasing, '
                  'chromatic aberration, multiple views, logo',
          seed: int.tryParse('${meta['seed']}') ?? 1313949686 + i,
          steps: int.tryParse('${meta['steps']}') ?? 23,
          scale: double.tryParse('${meta['scale']}') ?? 4.5,
          sampler: (meta['sampler'] as String?) ?? 'k_euler_ancestral',
          width: w,
          height: h,
          model: switch (ver) {
            'V4.5' => 'nai-diffusion-4-5-full',
            'NAI' => null,
            _ => 'nai-diffusion-5-full',
          },
          characterPrompts: _characterPrompts(meta['chars']),
        ),
      ),
    );
  }
  return (records, dimensions);
}

/// 清单里的角色提示词可能是列表或 Python 风格的列表字符串。
List<String> _characterPrompts(Object? raw) {
  if (raw is List) return [for (final item in raw) '$item'];
  if (raw is! String || raw.length < 4) return const [];
  return [raw.substring(2, raw.length - 2)];
}
