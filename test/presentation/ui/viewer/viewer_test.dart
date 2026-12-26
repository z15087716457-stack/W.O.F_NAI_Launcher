// 大图查看器交互：每个回调、快捷键和界面自己的状态（缩放、抽屉、快捷键表、确认框、计时器）。
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/ui/viewer/viewer_contract.dart';
import 'package:nai_launcher/presentation/ui/viewer/viewer_fixture.dart';
import 'package:nai_launcher/presentation/ui/viewer/viewer_page.dart'
    show ViewerPageScope;

import 'package:nai_launcher/presentation/ui/viewer/viewer_prompt.dart';
import 'package:nai_launcher/presentation/ui/viewer/viewer_zoom.dart';
import '../../../helpers/studio_capture_fonts.dart';
import 'viewer_test_harness.dart';

void main() {
  setUpAll(loadStudioCaptureFonts);

  late RecordingViewerActions rec;
  setUp(() => rec = RecordingViewerActions());

  Future<void> key(
    WidgetTester t,
    LogicalKeyboardKey k, {
    bool ctrl = false,
    bool shift = false,
  }) async {
    if (ctrl) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(k);
    if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (ctrl) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
  }

  Future<void> pump(
    WidgetTester t,
    ViewerViewData data, {
    double window = 1600,
    double height = 1000,
    double rail = viewerRail,
  }) => pumpViewer(
    t,
    data: data,
    actions: rec.actions,
    window: window,
    height: height,
    rail: rail,
  );

  /// 卸掉页面，取消撤销 / 提示计时器。
  Future<void> done(WidgetTester t) => t.pumpWidget(const SizedBox());

  String zoomLabel(WidgetTester t) {
    final texts = t.widgetList<Text>(
      find.descendant(
        of: find.byKey(const Key('viewer-zoom-menu')),
        matching: find.byType(Text),
      ),
    );
    return texts.first.data!;
  }

  testWidgets('返回：按钮和 Esc 区分键盘', (t) async {
    await pump(t, ViewerFixture.gallery());
    await tapKey(t, 'viewer-back');
    await key(t, LogicalKeyboardKey.escape);
    expect(rec.calls, containsAllInOrder(['close:false', 'close:true']));
    await done(t);
  });

  testWidgets(
    'trash preview keeps browsing but hides library mutations and shortcuts',
    (t) async {
      final base = ViewerFixture.gallery();
      await pump(
        t,
        ViewerViewData(
          mode: base.mode,
          items: base.items,
          currentKey: base.currentKey,
          now: base.now,
          position: base.position,
          total: base.total,
          detail: base.detail,
          actions: const {
            ViewerAction.copyImage,
            ViewerAction.copyPath,
            ViewerAction.copyAllPrompts,
            ViewerAction.showInFolder,
          },
          libraryReadOnly: true,
        ),
      );
      expect(find.byKey(const Key('viewer-info-delete')), findsNothing);
      expect(find.byKey(const Key('viewer-info-favorite')), findsNothing);
      expect(find.text('详情'), findsOneWidget);
      expect(find.text('生成结果'), findsNothing);
      expect(find.byKey(const Key('viewer-footer')), findsNothing);
      await tapKey(t, 'viewer-info-folder');
      expect(rec.calls.last, 'action:${base.currentKey}:showInFolder');
      await t.tapAt(
        t.getCenter(find.byKey(const Key('viewer-image'))),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      expect(find.byKey(const Key('viewer-more-copyImage')), findsOneWidget);
      expect(find.byKey(const Key('viewer-more-collections')), findsNothing);
      expect(find.byKey(const Key('viewer-more-delete')), findsNothing);
      await key(t, LogicalKeyboardKey.escape);
      await key(t, LogicalKeyboardKey.keyF);
      await key(t, LogicalKeyboardKey.delete);
      expect(
        rec.calls.where(
          (c) => c.startsWith('favorite:') || c.startsWith('delete:'),
        ),
        isEmpty,
      );
      await done(t);
    },
  );

  testWidgets('左右键 / Home End / 箭头 / 胶片条', (t) async {
    await pump(t, ViewerFixture.gallery());
    await key(t, LogicalKeyboardKey.arrowLeft);
    await key(t, LogicalKeyboardKey.arrowRight);
    await key(t, LogicalKeyboardKey.home);
    await key(t, LogicalKeyboardKey.end);
    await tapKey(t, 'viewer-prev');
    await tapKey(t, 'viewer-next');
    await tapKey(t, 'viewer-film-16');
    expect(rec.calls.where((c) => !c.startsWith('caption')), [
      'step:-1',
      'step:1',
      'jump:false',
      'jump:true',
      'step:-1',
      'step:1',
      'select:16',
    ]);
    await done(t);
  });

  testWidgets('范围头上没有上一张箭头', (t) async {
    await pump(t, ViewerFixture.gallery(position: 0));
    expect(find.byKey(const Key('viewer-prev')), findsNothing);
    expect(find.byKey(const Key('viewer-next')), findsOneWidget);
    await done(t);
  });

  testWidgets('顶栏位置和范围', (t) async {
    await pump(t, ViewerFixture.nometa());
    expect(find.textContaining('38,016'), findsOneWidget);
    expect(find.text('氛围图 · 按修改时间'), findsOneWidget);
    await done(t);
  });

  testWidgets('宽窗口 I 回调信息栏开关，窗口按钮位置随之报告', (t) async {
    await pump(t, ViewerFixture.gallery());
    expect(rec.calls, contains('caption:false'));
    await key(t, LogicalKeyboardKey.keyI);
    await tapKey(t, 'viewer-info-toggle');
    expect(rec.calls.where((c) => c.startsWith('info')), [
      'info:false',
      'info:false',
    ]);
    await pump(t, ViewerFixture.gallery(infoOpen: false));
    expect(find.byKey(const Key('viewer-info')), findsNothing);
    expect(rec.calls.last, 'caption:true');
    await done(t);
  });

  testWidgets('窄窗口信息栏是抽屉：I 开关、Esc 先关抽屉', (t) async {
    await pump(t, ViewerFixture.gallery(), window: 1100, height: 760);
    expect(find.byKey(const Key('viewer-drawer')), findsNothing);
    expect(rec.calls, contains('caption:true'));
    await key(t, LogicalKeyboardKey.keyI);
    expect(find.byKey(const Key('viewer-drawer')), findsOneWidget);
    await key(t, LogicalKeyboardKey.escape);
    expect(find.byKey(const Key('viewer-drawer')), findsNothing);
    expect(rec.calls, isNot(contains('close:true')));
    await tapKey(t, 'viewer-info-toggle');
    await tapKey(t, 'viewer-drawer-close');
    expect(find.byKey(const Key('viewer-drawer')), findsNothing);
    expect(rec.calls.where((c) => c.startsWith('info')), isEmpty);
    await done(t);
  });

  testWidgets('收藏：F 直接切换，心形打开收藏集', (t) async {
    await pump(t, ViewerFixture.gallery());
    await key(t, LogicalKeyboardKey.keyF);
    expect(rec.calls.last, 'favorite:08:false');
    await tapKey(t, 'viewer-info-favorite');
    expect(find.byKey(const Key('viewer-collections')), findsOneWidget);
    await tapKey(t, 'viewer-col-artists');
    await tapKey(t, 'viewer-col-wof');
    await tapKey(t, 'viewer-col-favorite');
    expect(find.byKey(const Key('viewer-collections')), findsOneWidget);
    await tapKey(t, 'viewer-col-new');
    expect(find.byKey(const Key('viewer-collections')), findsNothing);
    expect(rec.calls.sublist(rec.calls.length - 4), [
      'collection:08:artists:true',
      'collection:08:wof:false',
      'favorite:08:false',
      'newCollection:08',
    ]);
    await done(t);
  });

  testWidgets('删除：快捷键和详情按钮都先确认移入删除池', (t) async {
    await pump(t, ViewerFixture.gallery());
    await key(t, LogicalKeyboardKey.delete);
    expect(find.byKey(const Key('gallery-delete-dialog')), findsOneWidget);
    expect(rec.calls.where((c) => c.startsWith('delete')), isEmpty);
    await key(t, LogicalKeyboardKey.escape);
    expect(find.byKey(const Key('gallery-delete-dialog')), findsNothing);
    expect(rec.calls, isNot(contains('close:true')));
    await tapKey(t, 'viewer-info-delete');
    expect(rec.calls.where((c) => c.startsWith('delete')), isEmpty);
    await tapKey(t, 'gallery-delete-confirm');
    expect(find.byKey(const Key('gallery-delete-dialog')), findsNothing);
    expect(rec.calls.where((c) => c.startsWith('delete')), ['delete:08']);
    await done(t);
  });

  testWidgets('撤销：Ctrl Z / 按钮；6 秒后自动收起', (t) async {
    await pump(t, ViewerFixture.deleted());
    expect(find.byKey(const Key('viewer-undo')), findsOneWidget);
    await key(t, LogicalKeyboardKey.keyZ, ctrl: true);
    await tapKey(t, 'viewer-undo-button');
    expect(rec.calls.where((c) => c == 'undo'), hasLength(2));
    await t.pump(const Duration(seconds: 6));
    expect(rec.calls.last, 'dismissUndo');
    await done(t);
  });

  testWidgets('缩放：+ / 0 / 1 / 菜单 / 双击；放大后有小地图和一次性提示', (t) async {
    await pump(t, ViewerFixture.gallery());
    expect(zoomLabel(t), startsWith('适应 · '));
    expect(find.byKey(const Key('viewer-minimap')), findsNothing);
    await key(t, LogicalKeyboardKey.digit1);
    expect(zoomLabel(t), '100%');
    expect(find.byKey(const Key('viewer-zoom-hint')), findsOneWidget);
    await key(t, LogicalKeyboardKey.equal);
    expect(zoomLabel(t), '125%');
    expect(find.byKey(const Key('viewer-minimap')), findsOneWidget);
    // 能拖动时收起左右箭头，回到适应再出来。
    expect(find.byKey(const Key('viewer-next')), findsNothing);
    await key(t, LogicalKeyboardKey.digit0);
    expect(zoomLabel(t), startsWith('适应'));
    expect(find.byKey(const Key('viewer-next')), findsOneWidget);
    await tapKey(t, 'viewer-zoom-menu');
    await tapKey(t, 'viewer-zoom-400');
    expect(zoomLabel(t), '400%');
    await tapKey(t, 'viewer-zoom-out');
    expect(zoomLabel(t), '320%');
    await tapKey(t, 'viewer-actual');
    expect(zoomLabel(t), '100%');
    final view = find.byKey(const Key('viewer-view'));
    await t.tap(view);
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(view);
    await t.pumpAndSettle();
    expect(zoomLabel(t), startsWith('适应'));
    await t.pump(const Duration(seconds: 4));
    expect(rec.calls, contains('zoomHintSeen'));
    expect(find.byKey(const Key('viewer-zoom-hint')), findsNothing);
    await done(t);
  });

  testWidgets('看过提示就不再出；滚轮以鼠标处缩放', (t) async {
    await pump(t, ViewerFixture.gallery(zoomHintSeen: true));
    final center = t.getCenter(find.byKey(const Key('viewer-view')));
    final g = TestPointer(1, PointerDeviceKind.mouse);
    await t.sendEventToBinding(g.hover(center));
    await t.sendEventToBinding(g.scroll(const Offset(0, -100)));
    await t.pumpAndSettle();
    expect(zoomLabel(t), isNot(startsWith('适应')));
    expect(find.byKey(const Key('viewer-zoom-hint')), findsNothing);
    await done(t);
  });

  testWidgets('默认适应最多放大到 120%，固定 100% 可离开适应', (t) async {
    final item = ViewerItem(
      key: 'small',
      width: 400,
      height: 280,
      image: ViewerFixture.item('08').image,
    );
    await pump(
      t,
      ViewerViewData(
        mode: ViewerMode.generation,
        items: [item],
        currentKey: item.key,
        now: DateTime(2026),
        zoomHintSeen: true,
      ),
    );

    final stage = find.byKey(const Key('viewer-view'));
    final image = find.byKey(const Key('viewer-image'));
    final zoom = ViewerPageScope.of(t.element(stage)).controller.zoom;
    final fit = zoom.scale;
    final fitted = t.getSize(image);
    expect(zoom.fitted, isTrue);
    expect(fit, 1.2);
    expect(zoomLabel(t), '适应 · 120%');
    expect(fitted.width / item.width, closeTo(fit, 1e-6));
    expect(fitted.height / item.height, closeTo(fit, 1e-6));
    expect(fitted.width, lessThan(t.getSize(stage).width));
    expect(fitted.height, lessThan(t.getSize(stage).height));

    await tapKey(t, 'viewer-zoom-out');
    expect(zoom.fitted, isFalse);
    expect(zoom.scale, closeTo(fit / ViewerZoom.step, 1e-6));
    await tapKey(t, 'viewer-zoom-out');
    expect(zoom.scale, closeTo(fit / ViewerZoom.step / ViewerZoom.step, 1e-6));

    await tapKey(t, 'viewer-zoom-menu');
    await tapKey(t, 'viewer-zoom-100');
    expect(zoomLabel(t), '100%');
    t.view.physicalSize = const Size(1400, 420);
    await t.pumpAndSettle();
    expect(t.getSize(image), const Size(400, 280));
    expect(zoomLabel(t), '100%');

    await key(t, LogicalKeyboardKey.digit0);
    expect(zoom.fitted, isTrue);
    expect(zoom.scale, lessThan(fit));
    expect(t.getSize(image).height, lessThan(t.getSize(stage).height));

    await key(t, LogicalKeyboardKey.digit1);
    await pump(t, ViewerFixture.gallery(zoomHintSeen: true));
    expect(zoom.fitted, isTrue);
    expect(zoom.scale, lessThan(1));
    await done(t);
  });

  testWidgets('固定 100% 与适应同倍率时仍保留固定档', (t) async {
    final zoom = ViewerZoom();
    addTearDown(zoom.dispose);
    const image = Size(400, 280);
    zoom.layout(image: image, view: image, fit: 1);
    zoom.setScale(1);
    expect(zoom.fitted, isFalse);
    zoom.layout(image: image, view: image * 1.2, fit: 1.2);
    expect(zoom.scale, 1);
    await t.pump();
  });

  testWidgets('触控板双指缩放和平移复用查看器相机', (t) async {
    await pump(t, ViewerFixture.gallery(zoomHintSeen: true));
    await key(t, LogicalKeyboardKey.digit1);
    expect(zoomLabel(t), '100%');
    final stage = find.byKey(const Key('viewer-view'));
    final center = t.getCenter(stage);
    final zoom = ViewerPageScope.of(t.element(stage)).controller.zoom;
    final trackpad = TestPointer(1, PointerDeviceKind.trackpad);
    await t.sendEventToBinding(trackpad.panZoomStart(center));
    await t.sendEventToBinding(trackpad.panZoomUpdate(center, scale: 1.5));
    await t.sendEventToBinding(trackpad.panZoomUpdate(center, scale: 2));
    final beforePan = zoom.center;
    await t.sendEventToBinding(
      trackpad.panZoomUpdate(center, pan: const Offset(0, 40), scale: 2),
    );
    await t.sendEventToBinding(
      trackpad.panZoomUpdate(center, pan: const Offset(0, 80), scale: 2),
    );
    await t.sendEventToBinding(trackpad.panZoomEnd());
    await t.pumpAndSettle();
    expect(zoomLabel(t), '200%');
    expect(zoom.center.dy, lessThan(beforePan.dy));

    await t.sendEventToBinding(trackpad.panZoomStart(center));
    await t.sendEventToBinding(trackpad.panZoomUpdate(center, scale: .5));
    await t.sendEventToBinding(trackpad.panZoomEnd());
    await t.pumpAndSettle();
    expect(zoomLabel(t), '100%');
    await done(t);
  });

  testWidgets('复用参数：Ctrl R / 主按钮；没有元数据时灰掉', (t) async {
    await pump(t, ViewerFixture.gallery());
    await key(t, LogicalKeyboardKey.keyR, ctrl: true);
    await tapKey(t, 'viewer-primary');
    expect(rec.calls.where((c) => c.startsWith('action')), [
      'action:08:reuse',
      'action:08:reuse',
    ]);

    rec.calls.clear();
    await pump(t, ViewerFixture.nometa());
    expect(find.byKey(const Key('viewer-info-nometa')), findsOneWidget);
    await key(t, LogicalKeyboardKey.keyR, ctrl: true);
    await tapKey(t, 'viewer-primary');
    await key(t, LogicalKeyboardKey.keyC, ctrl: true);
    expect(
      rec.calls.where((c) => c.startsWith('action') || c.startsWith('copy')),
      isEmpty,
    );
    await tapKey(t, 'viewer-tile-img2img');
    expect(rec.calls.last, 'action:04:img2img');
    await done(t);
  });

  Future<void> hoverTranslate(WidgetTester t, String name) async {
    final target = find.byKey(Key(name));
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(t.getCenter(target));
    await t.pump();
    await tapKey(t, name);
    await mouse.removePointer();
    await t.pump();
  }

  Future<void> captureFeedback(WidgetTester t, String name) async {
    if (Platform.environment['CAPTURE_R6_FEEDBACK'] != '1') return;
    await t.runAsync(() async {
      final boundary = t.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('viewer-capture')),
      );
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final file = File('.dart_tool/feedback-r6-20261015/captures/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(data!.buffer.asUint8List());
    });
  }

  testWidgets('各提示词独立悬停显示翻译，负面接线，定位格下留 2px', (t) async {
    await pump(t, ViewerFixture.gallery(current: '29', favorite: false));
    expect(
      find.byKey(const Key('viewer-translate-prompt0')).hitTestable(),
      findsNothing,
    );
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    final main = find.byKey(const Key('viewer-info-prompt'));
    await mouse.moveTo(t.getCenter(main));
    await t.pump();
    expect(
      find.byKey(const Key('viewer-translate-prompt0')).hitTestable(),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('viewer-translate-character0')).hitTestable(),
      findsNothing,
    );
    final role = find.byKey(const Key('viewer-info-character-0'));
    await t.ensureVisible(role);
    await mouse.moveTo(t.getCenter(role));
    await t.pump();
    expect(
      find.byKey(const Key('viewer-translate-character0')).hitTestable(),
      findsOneWidget,
    );
    final grid = find
        .descendant(of: role, matching: find.byType(ViewerPositionGrid))
        .first;
    final box = find
        .descendant(of: role, matching: find.byType(ViewerPromptBox))
        .first;
    expect(t.getTopLeft(box).dy - t.getBottomLeft(grid).dy, closeTo(2, .01));
    await captureFeedback(t, 'viewer-role-hover');
    await mouse.moveTo(Offset.zero);
    await t.pump();
    expect(
      find.byKey(const Key('viewer-translate-character0')).hitTestable(),
      findsNothing,
    );
    await mouse.removePointer();
    await hoverTranslate(t, 'viewer-translate-negative0');
    expect(rec.calls, contains('translate:29:negative'));
    await done(t);
  });

  testWidgets('复制和翻译按段走；Ctrl C 复制主提示词', (t) async {
    await pump(t, ViewerFixture.gallery(current: '29', favorite: false));
    await key(t, LogicalKeyboardKey.keyC, ctrl: true);
    await tapKey(t, 'viewer-copy-seed');
    await tapKey(t, 'viewer-copy-prompt0');
    await hoverTranslate(t, 'viewer-translate-prompt0');
    await t.ensureVisible(find.byKey(const Key('viewer-copy-character2')));
    await t.pumpAndSettle();
    await tapKey(t, 'viewer-copy-character2');
    await hoverTranslate(t, 'viewer-translate-character1');
    await t.ensureVisible(find.byKey(const Key('viewer-copy-negative0')));
    await t.pumpAndSettle();
    await tapKey(t, 'viewer-copy-negative0');
    expect(
      rec.calls.where((c) => c.startsWith('copy') || c.startsWith('translate')),
      [
        'copy:29:prompt',
        'copy:29:seed',
        'copy:29:prompt',
        'translate:29:prompt',
        'copy:29:character(2)',
        'translate:29:character(1)',
        'copy:29:negative',
      ],
    );
    expect(find.text('位置 C3'), findsNothing);
    expect(find.text('C3'), findsWidgets);
    await done(t);
  });

  testWidgets(
    '鼠标框选复制提示词片段，取消选择后复制主提示词',
    (t) async {
      final writes = <String>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          writes.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await pump(t, ViewerFixture.gallery(current: '09', list: ['09']));
      final modifier = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      Future<void> copy() async {
        await t.sendKeyDownEvent(modifier);
        await t.sendKeyEvent(LogicalKeyboardKey.keyC);
        await t.sendKeyUpEvent(modifier);
        await t.pumpAndSettle();
      }

      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer();
      for (final (section, selected) in [
        ('prompt', 'artist:shion(mirudakemann)::,0.6::artist:ciloranko'),
        ('character-0', 'from side,skull'),
        ('negative', 'artistic error, film grain'),
      ]) {
        final rich = find.descendant(
          of: find.byKey(Key('viewer-info-$section')),
          matching: find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText().contains(selected),
          ),
        );
        await t.ensureVisible(rich);
        await t.pumpAndSettle();
        final paragraph = t.renderObject<RenderParagraph>(rich);
        final start = paragraph.text.toPlainText().indexOf(selected);
        Offset caret(int offset) => paragraph.localToGlobal(
          paragraph.getOffsetForCaret(TextPosition(offset: offset), Rect.zero) +
              const Offset(0, 6),
        );
        await mouse.down(caret(start));
        await mouse.moveTo(caret(start + selected.length));
        await mouse.up();
        await t.pump();
        await copy();
        expect(writes, [selected]);
        expect(rec.calls.where((c) => c.startsWith('copy:')), isEmpty);
        writes.clear();
        await t.pump(kDoubleTapTimeout);
        await mouse.down(caret(start));
        await mouse.up();
      }
      await t.pump();
      await copy();
      expect(rec.calls.last, 'copy:09:prompt');
      expect(writes, isEmpty);
      await mouse.removePointer();
      await done(t);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
    }),
  );

  testWidgets('译文替换原文显示；失败显示原因', (t) async {
    await pump(
      t,
      ViewerFixture.gallery(
        current: '29',
        translations: {
          ViewerPart.prompt: const ViewerTranslation(text: '官方插画，视觉小说 CG'),
          const ViewerPart.character(0): const ViewerTranslation(error: '额度用完'),
        },
      ),
    );
    expect(
      find.textContaining('官方插画，视觉小说 CG', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('翻译失败：额度用完'), findsOneWidget);
    await done(t);
  });

  testWidgets('提示词折叠：展开全部 / 收起', (t) async {
    await pump(t, ViewerFixture.gallery());
    Future<void> toggle() async {
      await t.ensureVisible(find.byKey(const Key('viewer-prompt-more')));
      await t.pumpAndSettle();
      await tapKey(t, 'viewer-prompt-more');
    }

    expect(find.text('展开全部'), findsOneWidget);
    await toggle();
    expect(find.text('展开全部'), findsNothing);
    expect(find.text('收起'), findsOneWidget);
    await toggle();
    expect(find.text('展开全部'), findsOneWidget);
    await done(t);
  });

  testWidgets('操作格：Krita 没连接时灰掉', (t) async {
    await pump(t, ViewerFixture.gallery());
    for (final a in [
      'img2img',
      'styleTransfer',
      'preciseRef',
      'saveToRefLibrary',
      'upscale',
      'krita',
    ]) {
      await tapKey(t, 'viewer-tile-$a');
    }
    expect(rec.calls.where((c) => c.startsWith('action')), [
      'action:08:img2img',
      'action:08:styleTransfer',
      'action:08:preciseRef',
      'action:08:saveToRefLibrary',
      'action:08:upscale',
    ]);
    await done(t);
  });

  testWidgets('更多菜单：每一项都回调，收藏集子菜单在旁边展开', (t) async {
    await pump(t, ViewerFixture.gallery());
    for (final a in [
      'copyImage',
      'copyPath',
      'copyAllPrompts',
      'saveAsBlock',
      'moveTo',
      'copyTo',
    ]) {
      await tapKey(t, 'viewer-info-more');
      await tapKey(t, 'viewer-more-$a');
      expect(find.byKey(const Key('viewer-more')), findsNothing);
      expect(rec.calls.last, 'action:08:$a');
    }
    await tapKey(t, 'viewer-info-more');
    await tapKey(t, 'viewer-more-collections');
    expect(find.byKey(const Key('viewer-collections')), findsOneWidget);
    await tapKey(t, 'viewer-col-travel');
    expect(rec.calls.last, 'collection:08:travel:true');
    await tapKey(t, 'viewer-more-delete');
    await tapKey(t, 'gallery-delete-confirm');
    expect(rec.calls.last, 'delete:08');
    await tapKey(t, 'viewer-info-folder');
    expect(rec.calls.last, 'action:08:showInFolder');
    await done(t);
  });

  testWidgets('图片右键复用更多菜单，重复打开后 Esc 只关菜单', (t) async {
    await pump(t, ViewerFixture.gallery());
    final image = find.byKey(const Key('viewer-image'));
    final menu = find.byKey(const Key('viewer-more'));
    final picture = t.getRect(image);
    final mouse = await t.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await mouse.addPointer(location: picture.center);
    addTearDown(mouse.removePointer);

    Future<void> rightClick(Offset point) async {
      await mouse.moveTo(point);
      await mouse.down(point);
      await mouse.up();
      await t.pumpAndSettle();
    }

    final stage = t.getRect(find.byKey(const Key('viewer-view')));
    await rightClick(stage.topLeft + const Offset(16, 16));
    expect(menu, findsNothing);

    await rightClick(picture.center);
    expect(t.getTopLeft(menu), picture.center);
    expect(ViewerPageScope.of(t.element(image)).controller.moreOpen, isFalse);
    await tapKey(t, 'viewer-more-copyImage');
    expect(rec.calls.last, 'action:08:copyImage');
    expect(menu, findsNothing);

    await rightClick(picture.bottomRight - const Offset(3, 3));
    expect(
      t.getRect(menu).bottom,
      lessThanOrEqualTo(t.view.physicalSize.height - 4),
    );
    await key(t, LogicalKeyboardKey.escape);
    expect(menu, findsNothing);
    expect(rec.calls, isNot(contains('close:true')));
    await done(t);
  });

  testWidgets('快捷键表：? 开关，Esc 只关表', (t) async {
    await pump(t, ViewerFixture.gallery());
    await key(t, LogicalKeyboardKey.slash, shift: true);
    expect(find.byKey(const Key('viewer-help')), findsOneWidget);
    await key(t, LogicalKeyboardKey.escape);
    expect(find.byKey(const Key('viewer-help')), findsNothing);
    expect(rec.calls, isNot(contains('close:true')));
    await key(t, LogicalKeyboardKey.slash, shift: true);
    await key(t, LogicalKeyboardKey.slash, shift: true);
    expect(find.byKey(const Key('viewer-help')), findsNothing);
    await done(t);
  });

  testWidgets('快捷键按设置显示和生效', (t) async {
    final d = ViewerFixture.gallery();
    await pump(
      t,
      ViewerViewData(
        mode: d.mode,
        items: d.items,
        currentKey: d.currentKey,
        now: d.now,
        position: d.position,
        total: d.total,
        detail: d.detail,
        actions: d.actions,
        keys: const {
          ViewerCommand.reuse: [
            SingleActivator(LogicalKeyboardKey.keyU, control: true),
          ],
        },
      ),
    );
    expect(find.text('Ctrl U'), findsOneWidget);
    await key(t, LogicalKeyboardKey.keyR, ctrl: true);
    expect(rec.calls.where((c) => c.startsWith('action')), isEmpty);
    await key(t, LogicalKeyboardKey.keyU, ctrl: true);
    expect(rec.calls.last, 'action:08:reuse');
    await done(t);
  });

  testWidgets('全屏：F11 进出；全屏里 Esc 先退出全屏，I 开抽屉', (t) async {
    await pump(t, ViewerFixture.gallery());
    await key(t, LogicalKeyboardKey.f11);
    await tapKey(t, 'viewer-fullscreen');
    expect(rec.calls.where((c) => c.startsWith('fullscreen')), [
      'fullscreen:true',
      'fullscreen:true',
    ]);

    rec.calls.clear();
    await pump(t, ViewerFixture.gallery(fullscreen: true), rail: 0);
    expect(find.byKey(const Key('viewer-topbar')), findsNothing);
    expect(find.byKey(const Key('viewer-info')), findsNothing);
    expect(find.byKey(const Key('viewer-fullscreen-badge')), findsOneWidget);
    await key(t, LogicalKeyboardKey.keyI);
    expect(find.byKey(const Key('viewer-drawer')), findsOneWidget);
    await key(t, LogicalKeyboardKey.escape);
    expect(find.byKey(const Key('viewer-drawer')), findsNothing);
    await key(t, LogicalKeyboardKey.escape);
    await tapKey(t, 'viewer-fullscreen-exit');
    expect(
      rec.calls.where(
        (c) => c.startsWith('fullscreen') || c.startsWith('close'),
      ),
      ['fullscreen:false', 'fullscreen:false'],
    );
    await done(t);
  });

  testWidgets('全屏：鼠标静止 2 秒藏起控件，移到底部浮出胶片条', (t) async {
    await pump(t, ViewerFixture.gallery(fullscreen: true), rail: 0);
    final g = await t.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: const Offset(800, 400));
    addTearDown(g.removePointer);
    await g.moveTo(const Offset(810, 400));
    await t.pump();
    expect(find.byKey(const Key('viewer-fullscreen-badge')), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(find.byKey(const Key('viewer-fullscreen-badge')), findsNothing);
    expect(find.byKey(const Key('viewer-filmstrip')), findsNothing);
    await g.moveTo(const Offset(800, 960));
    await t.pump();
    expect(find.byKey(const Key('viewer-filmstrip')), findsOneWidget);
    await done(t);
  });

  testWidgets('生成结果：保存 / Ctrl S；没有收藏和删除', (t) async {
    await pump(t, ViewerFixture.generation());
    expect(find.text('未保存'), findsOneWidget);
    expect(find.byKey(const Key('viewer-info-favorite')), findsNothing);
    expect(find.byKey(const Key('viewer-info-delete')), findsNothing);
    await key(t, LogicalKeyboardKey.keyS, ctrl: true);
    await tapKey(t, 'viewer-primary');
    await key(t, LogicalKeyboardKey.keyF);
    await key(t, LogicalKeyboardKey.delete);
    for (final a in ['copyImage', 'saveAsBlock', 'reuse']) {
      await tapKey(t, 'viewer-tile-$a');
    }
    expect(
      rec.calls.where(
        (c) =>
            c.startsWith('action') ||
            c.startsWith('favorite') ||
            c.startsWith('delete'),
      ),
      [
        'action:16:save',
        'action:16:save',
        'action:16:copyImage',
        'action:16:saveAsBlock',
        'action:16:reuse',
      ],
    );

    rec.calls.clear();
    await pump(t, ViewerFixture.generation(saved: {'16'}));
    expect(find.text('已保存'), findsWidgets);
    await key(t, LogicalKeyboardKey.keyS, ctrl: true);
    await tapKey(t, 'viewer-primary');
    expect(rec.calls.where((c) => c.startsWith('action')), isEmpty);
    await done(t);
  });

  testWidgets('读原图：模糊缩略图 + 读取条；元数据骨架', (t) async {
    await pump(
      t,
      ViewerFixture.gallery(
        current: '16',
        loading: true,
        status: ViewerMetaStatus.loading,
      ),
    );
    expect(find.byKey(const Key('viewer-loading')), findsOneWidget);
    expect(find.textContaining('读取原图 · 1.95 MB'), findsOneWidget);
    expect(find.byKey(const Key('viewer-info-loading')), findsOneWidget);
    expect(zoomLabel(t), '适应 · —');
    await done(t);
  });

  testWidgets('找不到文件：打开文件夹 / 下一张', (t) async {
    await pump(t, ViewerFixture.gallery(current: '16', missing: true));
    expect(find.byKey(const Key('viewer-missing')), findsOneWidget);
    await tapKey(t, 'viewer-missing-folder');
    await tapKey(t, 'viewer-missing-next');
    expect(rec.calls.where((c) => !c.startsWith('caption')), [
      'action:16:showInFolder',
      'step:1',
    ]);
    await done(t);
  });

  testWidgets(
    'read-only gallery preserves Vibe details without the save action',
    (t) async {
      final data = ViewerFixture.generation(current: '41');
      await pump(
        t,
        ViewerViewData(
          mode: ViewerMode.gallery,
          libraryReadOnly: true,
          currentKey: data.currentKey,
          items: data.items,
          detail: data.detail,
          actions: readOnlyGalleryActions,
          now: data.now,
        ),
      );
      await t.ensureVisible(find.byKey(const Key('viewer-info-vibes')));
      await t.pumpAndSettle();
      expect(find.text(data.detail!.vibes.first.name), findsOneWidget);
      expect(find.text('存入 Vibe 库'), findsNothing);
      await key(t, LogicalKeyboardKey.keyR, ctrl: true);
      await key(t, LogicalKeyboardKey.delete);
      await key(t, LogicalKeyboardKey.keyF);
      expect(rec.calls.where((v) => !v.startsWith('caption')), isEmpty);
      await done(t);
    },
  );

  testWidgets('Vibe：存入 Vibe 库', (t) async {
    await pump(t, ViewerFixture.generation(current: '41'));
    await t.ensureVisible(find.byKey(const Key('viewer-info-vibes')));
    await t.pumpAndSettle();
    await t.tap(find.text('存入 Vibe 库'));
    await t.pumpAndSettle();
    expect(rec.calls.last, 'saveVibe:41:0');
    await done(t);
  });

  testWidgets('胶片条滚到边缘续读', (t) async {
    await pump(t, ViewerFixture.gallery());
    final strip = find.byKey(const Key('viewer-filmstrip'));
    final g = TestPointer(2, PointerDeviceKind.mouse);
    await t.sendEventToBinding(g.hover(t.getCenter(strip)));
    await t.sendEventToBinding(g.scroll(const Offset(0, 4000)));
    await t.pumpAndSettle();
    expect(rec.calls, contains('more:true'));
    await done(t);
  });
}
