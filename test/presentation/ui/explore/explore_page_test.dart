// 画风探索交互：按契约回调断言（界面只发回调，不改数据），焦点 / 多选 / 页签 / 弹窗这些界面自己的状态直接看界面。
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/ui/explore/explore_contract.dart';
import 'package:nai_launcher/presentation/ui/explore/explore_fixture.dart';

import '../../../helpers/studio_capture_fonts.dart';
import 'explore_test_harness.dart';

void main() {
  setUpAll(loadStudioCaptureFonts);

  late RecordingExploreActions rec;
  setUp(() => rec = RecordingExploreActions());

  Future<void> pump(
    WidgetTester t, {
    ExploreViewData? data,
    String locale = 'zh',
    double window = 1600,
    double height = 1000,
  }) => pumpExplore(
    t,
    data: data ?? ExploreFixture.view(),
    actions: rec.actions,
    locale: locale,
    window: window,
    height: height,
  );

  Future<void> key(WidgetTester t, LogicalKeyboardKey k) async {
    await t.sendKeyEvent(k);
    await t.pumpAndSettle();
  }

  Future<void> ctrlKey(WidgetTester t, LogicalKeyboardKey k) async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(k);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
  }

  // 双击判定用真实时钟（同块库），这里真等 0.35 秒。
  Future<void> wait300(WidgetTester t) =>
      t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 350)));

  Finder text(String s) => find.text(s, findRichText: true);

  testWidgets('分组与进化线右键改名可提交或取消', (t) async {
    await pump(t);
    for (final (tab, chip, id, action) in [
      ('candidates', 'filter', 'g1', 'renameGroup'),
      ('evolution', 'line', 'l1', 'renameLine'),
    ]) {
      await tapKey(t, 'explore-tab-$tab');
      Future<void> openRename() async {
        await t.tap(
          find.byKey(Key('explore-$chip-$id')),
          buttons: kSecondaryButton,
        );
        await t.pumpAndSettle();
        await tapKey(t, 'explore-chip-rename');
      }

      await openRename();
      final input = find.byKey(const Key('explore-chip-name'));
      await t.enterText(input, '取消');
      await key(t, LogicalKeyboardKey.escape);
      expect(input, findsNothing);
      expect(rec.calls, isNot(contains('$action:$id:取消')));
      await openRename();
      await t.enterText(input, ' 新名字 ');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(
        rec.calls.where((call) => call == '$action:$id:新名字'),
        hasLength(1),
      );
    }
  });

  group('候选墙', () {
    testWidgets('最新候选排在最前，检查器只显示编号和时间', (t) async {
      await pump(t);
      expect(
        find.textContaining(RegExp(r'第 \d+ 轮|\d+ 轮'), findRichText: true),
        findsNothing,
      );
      expect(text('今天 18:33'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('explore-inspector')),
          matching: find.text('#38'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('单击看检查器，0.3 秒内再点开大图；Esc 关大图', (t) async {
      await pump(t);
      await t.tap(find.byKey(const Key('explore-card-c29')));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('explore-inspector')),
          matching: find.text('#29'),
        ),
        findsOneWidget,
      );
      await t.tap(find.byKey(const Key('explore-card-c29')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('explore-detail')), findsOneWidget);
      await key(t, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key('explore-detail')), findsNothing);
    });

    testWidgets('两次单击隔得久不算双击', (t) async {
      await pump(t);
      await t.tap(find.byKey(const Key('explore-card-c29')));
      await t.pumpAndSettle();
      await wait300(t);
      await t.tap(find.byKey(const Key('explore-card-c29')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('explore-detail')), findsNothing);
    });

    testWidgets('方向键移动焦点，F 收藏、E 开始进化、Del 删除', (t) async {
      await pump(t);
      await key(t, LogicalKeyboardKey.arrowRight);
      expect(
        find.descendant(
          of: find.byKey(const Key('explore-inspector')),
          matching: find.text('#37'),
        ),
        findsOneWidget,
      );
      await key(t, LogicalKeyboardKey.keyF);
      expect(rec.calls.last, 'favorite:c37:true');
      await key(t, LogicalKeyboardKey.delete);
      expect(rec.calls.last, 'delete:c37');
      await key(t, LogicalKeyboardKey.keyE);
      expect(find.byKey(const Key('explore-evolution-dialog')), findsOneWidget);
    });

    testWidgets('数字键归组，0 移出，再按一次同组移出', (t) async {
      await pump(t);
      // #38 在“冷色调”（g1）。
      await key(t, LogicalKeyboardKey.digit2);
      expect(rec.calls.last, 'group:c38:g2');
      await key(t, LogicalKeyboardKey.digit1);
      expect(rec.calls.last, 'group:c38:null');
      await key(t, LogicalKeyboardKey.digit0);
      expect(rec.calls.last, 'group:c38:null');
      await ctrlKey(t, LogicalKeyboardKey.keyC);
      expect(rec.calls.last, 'copy:c38');
    });

    testWidgets('悬停操作条：收藏 / 存为块 / 看大图', (t) async {
      await pump(t);
      await hoverOver(t, find.byKey(const Key('explore-card-c37')));
      await tapKey(t, 'explore-hover-fav-c37');
      expect(rec.calls.last, 'favorite:c37:true');
      await tapKey(t, 'explore-hover-block-c37');
      expect(find.byKey(const Key('explore-block-dialog')), findsOneWidget);
    });

    testWidgets('右键菜单归到新分组：原地输入回车创建', (t) async {
      await pump(t);
      await t.tap(
        find.byKey(const Key('explore-card-c37')),
        buttons: kSecondaryButton,
      );
      await t.pumpAndSettle();
      await tapKey(t, 'explore-menu-new-group');
      await t.enterText(find.byKey(const Key('explore-group-input')), '冷暖对比');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(rec.calls.last, 'newGroup:冷暖对比:c37');
    });

    testWidgets('筛选“收藏”只剩收藏的，空筛选可以一键回到全部', (t) async {
      await pump(t);
      await tapKey(t, 'explore-filter-favorites');
      expect(find.byKey(const Key('explore-card-c37')), findsNothing);
      expect(find.byKey(const Key('explore-card-c27')), findsOneWidget);
      await tapKey(t, 'explore-filter-g2');
      await t.scrollUntilVisible(
        find.byKey(const Key('explore-card-c23')),
        300,
        scrollable: find.descendant(
          of: find.byKey(const Key('explore-wall')),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.byKey(const Key('explore-card-c27')), findsNothing);
    });

    testWidgets('排序切换整个网格，并同步检查器和大图顺序', (t) async {
      await pump(t);
      final newest = t.getTopLeft(find.byKey(const Key('explore-card-c38')));
      await tapKey(t, 'explore-sort');
      expect(t.getTopLeft(find.byKey(const Key('explore-card-c1'))), newest);
      expect(find.byKey(const Key('explore-card-c38')), findsNothing);
      await key(t, LogicalKeyboardKey.enter);
      await key(t, LogicalKeyboardKey.arrowRight);
      expect(
        find.descendant(
          of: find.byKey(const Key('explore-detail-info')),
          matching: find.text('#2'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('失败候选可从卡片菜单重试', (t) async {
      await pump(t, data: ExploreFixture.view(failed: true));
      await t.tap(
        find.byKey(const Key('explore-card-c32')),
        buttons: kSecondaryButton,
      );
      await t.pumpAndSettle();
      await tapKey(t, 'explore-menu-retry');
      expect(rec.calls.last, 'retry');
    });
  });

  group('多选', () {
    testWidgets('多选：点卡片勾选、Shift 连选、Ctrl+A 全选、浮条批量', (t) async {
      await pump(t);
      await tapKey(t, 'explore-select');
      await tapKey(t, 'explore-card-c38');
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tapKey(t, 'explore-card-c35');
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(text('已选 4 张'), findsWidgets);
      await tapKey(t, 'explore-sel-fav');
      expect(rec.calls.last, 'favorite:c38,c37,c36,c35:true');
      await ctrlKey(t, LogicalKeyboardKey.keyA);
      expect(text('已选 38 张'), findsWidgets);
      await tapKey(t, 'explore-sel-close');
      expect(find.byKey(const Key('explore-selection-bar')), findsNothing);
    });

    testWidgets('Ctrl 单击直接进多选；Esc 退出', (t) async {
      await pump(t);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tapKey(t, 'explore-card-c29');
      await tapKey(t, 'explore-card-c33');
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(find.byKey(const Key('explore-selection-bar')), findsOneWidget);
      expect(find.byKey(const Key('explore-inspector-multi')), findsOneWidget);
      await key(t, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key('explore-selection-bar')), findsNothing);
    });

    testWidgets('按收藏筛选后全选，能从所有候选中挑选父本', (t) async {
      await pump(t);
      await tapKey(t, 'explore-filter-favorites');
      await tapKey(t, 'explore-select');
      await tapKey(t, 'explore-select-all');
      expect(text('已选 6 张'), findsWidgets);
      await tapKey(t, 'explore-sel-evo');
      expect(find.byKey(const Key('explore-evolution-dialog')), findsOneWidget);
    });

    testWidgets('删除 → 撤销提示 → 撤销', (t) async {
      await pump(
        t,
        data: ExploreFixture.view(undo: const ExploreUndo(id: 'u', count: 2)),
      );
      expect(text('已删除 2 张'), findsOneWidget);
      await tapKey(t, 'explore-undo-button');
      expect(rec.calls.last, 'undo');
    });
  });

  group('检查器', () {
    testWidgets('检查器：分组胶囊、复制画师串、完整提示词、删除', (t) async {
      await pump(t);
      expect(find.byKey(const Key('explore-insp-group-g2')), findsNothing);
      await tapKey(t, 'explore-inspector-details');
      await t.ensureVisible(find.byKey(const Key('explore-insp-group-g2')));
      await tapKey(t, 'explore-insp-group-g2');
      expect(rec.calls.last, 'group:c38:g2');
      await tapKey(t, 'explore-copy-artists');
      expect(rec.calls.last, 'copy:c38');
      await tapKey(t, 'explore-inspector-prompt-toggle');
      expect(find.byKey(const Key('explore-inspector-prompt')), findsOneWidget);
      await tapKey(t, 'explore-act-apply');
      expect(rec.calls.last, 'apply:c38');
      await tapKey(t, 'explore-inspector-delete');
      expect(rec.calls.last, 'delete:c38');
    });

    testWidgets('检查器左右切换，点图开大图', (t) async {
      await pump(t);
      await tapKey(t, 'explore-inspector-next');
      expect(
        find.descendant(
          of: find.byKey(const Key('explore-inspector')),
          matching: find.text('#37'),
        ),
        findsOneWidget,
      );
      await tapKey(t, 'explore-inspector-open');
      expect(find.byKey(const Key('explore-detail')), findsOneWidget);
    });

    testWidgets('收起检查器回调；窄窗口变抽屉不回调', (t) async {
      await pump(t);
      await tapKey(t, 'explore-inspector-toggle');
      expect(rec.calls.last, 'inspector:false');
      rec.calls.clear();
      await pump(t, window: 1200, height: 860);
      expect(find.byKey(const Key('explore-inspector')), findsNothing);
      await tapKey(t, 'explore-inspector-toggle');
      expect(find.byKey(const Key('explore-drawer')), findsOneWidget);
      expect(rec.calls, isEmpty);
      await tapKey(t, 'explore-drawer-close');
      expect(find.byKey(const Key('explore-drawer')), findsNothing);
    });
  });

  group('进化', () {
    testWidgets('进化页签：勾子代（可选附带保留老父本）→ 培育下一代', (t) async {
      await pump(t);
      await tapKey(t, 'explore-tab-evolution');
      expect(find.byKey(const Key('explore-evo')), findsOneWidget);
      await tapKey(t, 'explore-kid-check-k3-2');
      await tapKey(t, 'explore-kid-check-k3-5');
      await tapKey(t, 'explore-parent-retain-p3-1');
      await tapKey(t, 'explore-breed');
      expect(rec.calls.last, 'breed:l1:k3-2,k3-5|p3-1');
    });

    testWidgets('再生成子代：固定单张生成并支持三档进化节奏切换', (t) async {
      await pump(t);
      await tapKey(t, 'explore-tab-evolution');
      expect(find.byKey(const Key('explore-kids-count-up')), findsNothing);
      expect(find.byKey(const Key('explore-kids-count-down')), findsNothing);
      await tapKey(t, 'explore-mode-refine');
      await tapKey(t, 'explore-generate-children');
      expect(rec.calls.last, 'children:l1:refine');

      await tapKey(t, 'explore-mode-explore');
      await tapKey(t, 'explore-generate-children');
      expect(rec.calls.last, 'children:l1:explore');
    });

    testWidgets('基因锁排、父本移除、原地加自定义父本与空代撤销', (t) async {
      await pump(t);
      await tapKey(t, 'explore-tab-evolution');
      expect(find.byKey(const Key('explore-gene-pool')), findsOneWidget);
      // Fixture 第 3 代默认锁定了 artist:ciloranko → 点击一次切为 excluded。
      await tapKey(t, 'explore-gene-artist:ciloranko');
      expect(rec.calls.last, 'gene:l1:artist:ciloranko:excluded');

      // 悬停父本可移除单个父本。
      await hoverOver(t, find.byKey(const Key('explore-parent-p3-2')));
      await tapKey(t, 'explore-parent-remove-p3-2');
      expect(rec.calls.last, 'removeParent:l1:p3-2');

      // 原地添加自定义父本。
      await tapKey(t, 'explore-add-parent-inline');
      await t.enterText(
        find.descendant(
          of: find.byKey(const Key('explore-add-parent-input')),
          matching: find.byType(EditableText),
        ),
        '0.8::artist:wlop::',
      );
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(rec.calls.last, 'addParent:l1:0.8::artist:wlop::');

      // 切到 l2（第 2 代暂无子代）应出现“撤销本代”与空态生成按钮。
      await tapKey(t, 'explore-line-l2');
      expect(text('第 2 代'), findsOneWidget);
      expect(find.byKey(const Key('explore-undo-gen')), findsOneWidget);
      await tapKey(t, 'explore-undo-gen');
      expect(rec.calls.last, 'undoGen:l2');
    });

    testWidgets('大图查看子代支持 Space / 按钮一键选入下一代，检查器显示移除基因 Diff', (t) async {
      await pump(t);
      await tapKey(t, 'explore-tab-evolution');
      // k3-4 为 injection，带 removedAtoms。
      await tapKey(t, 'explore-kid-k3-4');
      expect(find.byKey(const Key('explore-inspector-removed')), findsOneWidget);
      expect(find.byKey(const Key('explore-act-pick-next')), findsOneWidget);

      await tapKey(t, 'explore-act-open');
      expect(find.byKey(const Key('explore-detail')), findsOneWidget);
      expect(find.byKey(const Key('explore-detail-pick-next')), findsOneWidget);
      // 按 Space 选入下一代，退出大图后已勾选可直接培育。
      await key(t, LogicalKeyboardKey.space);
      await key(t, LogicalKeyboardKey.escape);
      await tapKey(t, 'explore-breed');
      expect(rec.calls.last, 'breed:l1:k3-4');
    });

    testWidgets('历史代默认折叠，点开父本只读但可勾选与补抽', (t) async {
      await pump(t);
      await tapKey(t, 'explore-tab-evolution');
      expect(find.byKey(const Key('explore-kid-k1-1')), findsNothing);
      await tapKey(t, 'explore-gen-1');
      expect(find.byKey(const Key('explore-kid-k1-1')), findsOneWidget);
      expect(find.byKey(const Key('explore-kid-check-k1-1')), findsOneWidget);
      expect(find.byKey(const Key('explore-gen-1-generate')), findsOneWidget);
      await hoverOver(t, find.byKey(const Key('explore-parent-p1-1')));
      expect(find.byKey(const Key('explore-parent-remove-p1-1')), findsNothing);
    });

    testWidgets('开始进化：去掉一个父本、加自定义串、切模式、创建并生成', (t) async {
      await pump(t);
      await tapKey(t, 'explore-select');
      for (final n in [38, 36, 35]) {
        await tapKey(t, 'explore-card-c$n');
      }
      await tapKey(t, 'explore-sel-evo');
      await t.tap(
        find
            .descendant(
              of: find.byKey(const Key('explore-evo-parent-c36')),
              matching: find.byType(GestureDetector),
            )
            .last,
      );
      await t.pumpAndSettle();
      await tapKey(t, 'explore-evo-add-custom');
      await t.enterText(
        find.descendant(
          of: find.byKey(const Key('explore-evo-custom-input')),
          matching: find.byType(EditableText),
        ),
        'artist:rella',
      );
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      await tapKey(t, 'explore-seg-ExploreEvolutionMode.explore');
      await tapKey(t, 'explore-evo-create-generate');
      expect(
        rec.calls.last,
        'evolution:c38,c35:artist:rella:进化线 3:null:1:explore',
      );
      expect(find.byKey(const Key('explore-evolution-dialog')), findsNothing);
    });

    testWidgets('开始进化：无遗传目标时可一键快捷开启，编辑区随机变量也可直切遗传开关', (t) async {
      final base = ExploreFixture.view(
        vars: const [
          ExploreVariable(
            title: '画师池',
            color: ExploreFixture.pink,
            poolSize: 100,
            evolution: false,
          ),
        ],
      );
      await pump(t, data: base);
      await tapKey(t, 'explore-variable-genetic-toggle-0');
      expect(rec.calls.last, 'toggleVarEvo:0');

      await tapKey(t, 'explore-card-c37');
      await key(t, LogicalKeyboardKey.keyE);
      await tapKey(t, 'explore-evo-enable-target-0');
      expect(rec.calls.last, 'toggleVarEvo:0');
    });

    testWidgets('开始进化：加入现有线的当前代', (t) async {
      await pump(t);
      await tapKey(t, 'explore-card-c37');
      await key(t, LogicalKeyboardKey.keyE);
      await tapKey(t, 'explore-seg-_EvoMode.join');
      await tapKey(t, 'explore-evo-create');
      expect(rec.calls.last, 'evolution:c37::null:l2:null:balanced');
    });

    testWidgets('没有进化线时进化页签引导去候选里挑', (t) async {
      final base = ExploreFixture.view();
      final run = base.run!;
      await pump(
        t,
        data: ExploreViewData(
          now: base.now,
          runs: base.runs,
          variables: base.variables,
          run: ExploreRunView(
            id: run.id,
            name: run.name,
            createdAt: run.createdAt,
            candidates: run.candidates,
            groups: run.groups,
          ),
        ),
      );
      await tapKey(t, 'explore-tab-evolution');
      await tapKey(t, 'explore-evo-go-pick');
      expect(find.byKey(const Key('explore-selection-bar')), findsOneWidget);
    });
  });

  group('存为块', () {
    testWidgets('多张合并去重；点 × 去掉一个画师；保存', (t) async {
      await pump(t);
      await tapKey(t, 'explore-select');
      await tapKey(t, 'explore-filter-favorites');
      await tapKey(t, 'explore-card-c27');
      await tapKey(t, 'explore-card-c29');
      await tapKey(t, 'explore-sel-block');
      await tapKey(t, 'explore-block-atom-rurudo');
      await tapKey(t, 'explore-block-folder');
      await tapKey(t, 'explore-block-folder-f-artist');
      await tapKey(t, 'explore-block-save');
      expect(
        rec.calls.last,
        'block:柔光画风 · 400 池 · 精选 2:'
        '0.6::artist:ciloranko::|0.6::artist:ask (askzy)::|'
        '0.8::artist:fuzichoco:::false:f-artist',
      );
    });

    testWidgets('单张可以存完整正向', (t) async {
      await pump(t);
      await tapKey(t, 'explore-act-block');
      await tapKey(t, 'explore-seg-_BlockMode.full');
      expect(find.byKey(const Key('explore-block-full')), findsOneWidget);
      await tapKey(t, 'explore-block-save');
      expect(rec.calls.last, startsWith('block:柔光画风 · 400 池 #38::true:'));
    });
  });

  group('块库侧栏', () {
    testWidgets('贴在编辑列右边、整高 300，舞台让位；窗口窄时检查器改抽屉、不溢出', (t) async {
      for (final window in [1600.0, 1250.0]) {
        await pumpExplore(
          t,
          data: ExploreFixture.view(),
          actions: rec.actions,
          window: window,
          dock: const SizedBox.expand(key: Key('dock-body')),
        );
        await t.pumpAndSettle();
        final editor = t.getRect(find.byKey(const Key('explore-editor')));
        final dock = t.getRect(find.byKey(const Key('explore-dock')));
        expect(dock.left, editor.right);
        expect(dock.top, 0);
        expect(dock.width, 300);
        expect(dock.height, editor.height);
        expect(find.byKey(const Key('dock-body')), findsOneWidget);
        expect(
          find.byKey(const Key('explore-inspector')),
          window == 1600 ? findsOneWidget : findsNothing,
        );
        expect(t.takeException(), isNull);
      }
    });
  });

  group('顶栏与生成', () {
    testWidgets('切换探索：搜索、打开另一个、新建', (t) async {
      await pump(t);
      await tapKey(t, 'explore-run-button');
      expect(find.byKey(const Key('explore-run-menu')), findsOneWidget);
      await t.enterText(
        find.descendant(
          of: find.byKey(const Key('explore-run-search')),
          matching: find.byType(EditableText),
        ),
        '冷色',
      );
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('explore-run-run3')), findsNothing);
      await tapKey(t, 'explore-run-run2');
      expect(rec.calls.last, 'openRun:run2');
      await tapKey(t, 'explore-run-button');
      await tapKey(t, 'explore-new-run');
      expect(rec.calls.last, 'newRun');
    });

    testWidgets('右键标题改名；切换列表里删除要确认', (t) async {
      await pump(t);
      await t.tap(
        find.byKey(const Key('explore-run-button')),
        buttons: kSecondaryButton,
      );
      await t.pumpAndSettle();
      await tapKey(t, 'explore-run-menu-rename-item');
      await t.enterText(find.byKey(const Key('explore-run-rename')), '柔光 v2');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(rec.calls.last, 'renameRun:run1:柔光 v2');

      await tapKey(t, 'explore-run-button');
      await hoverOver(t, find.byKey(const Key('explore-run-run3')));
      await tapKey(t, 'explore-run-more-run3');
      await tapKey(t, 'explore-run-delete-run3');
      expect(find.byKey(const Key('explore-delete-run')), findsOneWidget);
      await tapKey(t, 'explore-confirm-delete');
      expect(rec.calls.last, 'deleteRun:run3');
    });

    testWidgets('取消和删除当前探索后都保留列表的搜索与滚动位置', (t) async {
      final active = ExploreFixture.run();
      final now = ExploreFixture.now;
      final runs = [
        for (var i = 0; i < 20; i++)
          ExploreRunSummary(
            id: i == 8 ? active.id : 'old-$i',
            name: '手动候选 $i',
            updatedAt: now.subtract(Duration(days: 10 + i)),
          ),
        ExploreRunSummary(id: 'other', name: '其他探索', updatedAt: now),
      ];
      await pump(
        t,
        data: ExploreViewData(now: now, runs: runs, run: active),
      );
      await tapKey(t, 'explore-run-button');
      final menu = find.byKey(const Key('explore-run-menu'));
      final search = find.descendant(
        of: menu,
        matching: find.byType(EditableText),
      );
      await t.enterText(search, '手动候选');
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();

      final scrollable = find.descendant(
        of: find.descendant(
          of: menu,
          matching: find.byType(SingleChildScrollView),
        ),
        matching: find.byType(Scrollable),
      );
      final position = t.state<ScrollableState>(scrollable).position;
      const offset = 350.0;
      position.jumpTo(offset);
      await t.pumpAndSettle();

      final activeRow = find.byKey(Key('explore-run-${active.id}'));
      final mouse = await hoverOver(t, activeRow);
      Future<void> openConfirmation() async {
        await mouse.moveTo(t.getCenter(activeRow));
        await t.pumpAndSettle();
        await tapKey(t, 'explore-run-more-${active.id}');
        await tapKey(t, 'explore-run-delete-${active.id}');
        expect(find.byKey(const Key('explore-delete-run')), findsOneWidget);
        expect(menu, findsOneWidget);
      }

      await openConfirmation();
      await key(t, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key('explore-delete-run')), findsNothing);
      expect(position.pixels, offset);
      expect(t.widget<EditableText>(search).focusNode.hasFocus, isTrue);
      expect(rec.calls, isNot(contains('deleteRun:${active.id}')));

      await openConfirmation();
      await tapKey(t, 'explore-confirm-delete');
      expect(rec.calls.last, 'deleteRun:${active.id}');
      await pump(
        t,
        data: ExploreViewData(
          now: now,
          runs: runs.where((run) => run.id != active.id).toList(),
        ),
      );

      expect(menu, findsOneWidget);
      expect(find.byKey(Key('explore-run-${active.id}')), findsNothing);
      expect(find.byKey(const Key('explore-run-other')), findsNothing);
      expect(t.widget<EditableText>(search).controller.text, '手动候选');
      expect(t.widget<EditableText>(search).focusNode.hasFocus, isTrue);
      expect(t.state<ScrollableState>(scrollable).position.pixels, offset);
    });

    testWidgets('生成条：单张抽取仅显示生成中和停止', (t) async {
      await pump(t);
      await tapKey(t, 'explore-generate');
      expect(rec.calls.last, 'generate');
      await pump(t, data: ExploreFixture.view(running: true));
      expect(text('停止生成'), findsOneWidget);
      expect(text('生成中'), findsOneWidget);
      expect(text('生成中 0 / 1'), findsNothing);
      await tapKey(t, 'explore-generate');
      expect(rec.calls.last, 'stop');
      expect(find.byKey(const Key('explore-pause')), findsNothing);
      await tapKey(t, 'explore-stop');
      expect(rec.calls.last, 'stop');
    });

    testWidgets('卡片大小切换', (t) async {
      await pump(t);
      await tapKey(t, 'explore-size-small');
      expect(rec.calls.last, 'size:small');
    });

    testWidgets('随机变量一行点开实例卡', (t) async {
      await pump(t);
      await tapKey(t, 'explore-variable-1');
      expect(rec.calls.last, 'variable:1');
    });
  });

  group('首次使用', () {
    testWidgets('首次使用：三步说明，抽第一张', (t) async {
      await pump(t, data: ExploreFixture.empty());
      expect(find.byKey(const Key('explore-onboarding')), findsOneWidget);
      await tapKey(t, 'explore-onboarding-draw');
      expect(rec.calls.last, 'generate');
    });

    testWidgets('没有随机块：按钮灰掉，引导打开块库', (t) async {
      await pump(t, data: ExploreFixture.empty(vars: const []));
      await tapKey(t, 'explore-onboarding-library');
      expect(rec.calls.last, 'library');
    });
  });

  group('大图', () {
    testWidgets('大图里 F 收藏、数字键归组、左右翻页', (t) async {
      await pump(t);
      await key(t, LogicalKeyboardKey.enter);
      expect(find.byKey(const Key('explore-detail')), findsOneWidget);
      await key(t, LogicalKeyboardKey.keyF);
      expect(rec.calls.last, 'favorite:c38:true');
      await key(t, LogicalKeyboardKey.digit2);
      expect(rec.calls.last, 'group:c38:g2');
      await key(t, LogicalKeyboardKey.arrowRight);
      expect(
        find.descendant(
          of: find.byKey(const Key('explore-detail-info')),
          matching: find.text('#37'),
        ),
        findsOneWidget,
      );
      await tapKey(t, 'explore-detail-delete');
      expect(rec.calls.last, 'delete:c37');
    });

    testWidgets('大图内点击不会劫持焦点，Esc 与方向键仍可用', (t) async {
      await pump(t);
      await key(t, LogicalKeyboardKey.enter);
      expect(find.byKey(const Key('explore-detail')), findsOneWidget);
      await t.tap(find.byKey(const Key('explore-detail-info')));
      await t.pumpAndSettle();
      await key(t, LogicalKeyboardKey.arrowRight);
      expect(
        find.descendant(
          of: find.byKey(const Key('explore-detail-info')),
          matching: find.text('#37'),
        ),
        findsOneWidget,
      );
      await key(t, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key('explore-detail')), findsNothing);
    });
  });

  group('交互与窄屏回归', () {
    testWidgets('当前激活的探索在切换菜单悬停时可打开改名/删除', (t) async {
      await pump(t);
      await tapKey(t, 'explore-run-button');
      await hoverOver(t, find.byKey(const Key('explore-run-run1')));
      expect(find.byKey(const Key('explore-run-more-run1')), findsOneWidget);
      await tapKey(t, 'explore-run-more-run1');
      expect(find.byKey(const Key('explore-run-rename-run1')), findsOneWidget);
      expect(find.byKey(const Key('explore-run-delete-run1')), findsOneWidget);
    });

    testWidgets('存为块弹窗中同画师不同权重不会触发重复 Key 崩溃', (t) async {
      final now = DateTime(2026, 10, 26);
      final data = ExploreViewData(
        now: now,
        run: ExploreRunView(
          id: 'dup-key',
          name: 'Dup',
          createdAt: now,
          candidates: [
            ExploreCandidate(
              key: 'c1',
              number: 1,
              draws: [
                ExploreDraw(
                  title: 'Pool',
                  color: Colors.pink,
                  atoms: [ExploreAtom.parse('0.8::artist:rurudo::')],
                ),
              ],
            ),
            ExploreCandidate(
              key: 'c2',
              number: 2,
              draws: [
                ExploreDraw(
                  title: 'Pool',
                  color: Colors.pink,
                  atoms: [ExploreAtom.parse('1.2::artist:rurudo::')],
                ),
              ],
            ),
          ],
        ),
      );
      await pump(t, data: data);
      await tapKey(t, 'explore-select');
      await tapKey(t, 'explore-card-c1');
      await tapKey(t, 'explore-card-c2');
      await tapKey(t, 'explore-sel-block');
      expect(find.byKey(const Key('explore-block-dialog')), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('开始进化：未按回车的新自定义父本自动提交，并可切换目标进化线', (t) async {
      await pump(t);
      await tapKey(t, 'explore-card-c37');
      await key(t, LogicalKeyboardKey.keyE);
      await tapKey(t, 'explore-seg-_EvoMode.join');
      await tapKey(t, 'explore-evo-join-line-l1');
      await tapKey(t, 'explore-evo-add-custom');
      await t.enterText(
        find.descendant(
          of: find.byKey(const Key('explore-evo-custom-input')),
          matching: find.byType(EditableText),
        ),
        'artist:unsubmitted',
      );
      await t.pumpAndSettle();
      await tapKey(t, 'explore-evo-create');
      expect(
        rec.calls.last,
        'evolution:c37:artist:unsubmitted:null:l1:null:balanced',
      );
    });

    testWidgets('窄窗生成中、小卡片悬停与进化页签均无布局溢出', (t) async {
      await pump(
        t,
        data: ExploreFixture.view(
          running: true,
          cardSize: ExploreCardSize.small,
        ),
        window: 960,
        height: 760,
      );
      await hoverOver(t, find.byKey(const Key('explore-card-c37')));
      expect(t.takeException(), isNull);
      await pump(
        t,
        data: ExploreFixture.view(cardSize: ExploreCardSize.small),
        window: 960,
        height: 760,
      );
      await tapKey(t, 'explore-tab-evolution');
      await t.scrollUntilVisible(
        find.byKey(const Key('explore-kid-check-k3-2')),
        200,
        scrollable: find.descendant(
          of: find.byKey(const Key('explore-evo')),
          matching: find.byType(Scrollable),
        ),
      );
      await tapKey(t, 'explore-kid-check-k3-2');
      await t.ensureVisible(find.byKey(const Key('explore-evo-clear-picked')));
      expect(find.byKey(const Key('explore-evo-clear-picked')), findsOneWidget);
      await tapKey(t, 'explore-evo-clear-picked');
      expect(find.byKey(const Key('explore-evo-clear-picked')), findsNothing);
      // 窄窗英文下展开历史代并跨代勾选，验证补抽控制条与跨代补入条均无溢出。
      await pump(
        t,
        data: ExploreFixture.view(cardSize: ExploreCardSize.small),
        locale: 'en',
        window: 960,
        height: 760,
      );
      await tapKey(t, 'explore-tab-evolution');
      await t.ensureVisible(find.byKey(const Key('explore-gen-2')));
      await t.pumpAndSettle();
      await tapKey(t, 'explore-gen-2');
      await t.drag(find.byKey(const Key('explore-evo')), const Offset(0, -500));
      await t.pumpAndSettle();
      await tapKey(t, 'explore-kid-check-k2-1');
      await t.drag(find.byKey(const Key('explore-evo')), const Offset(0, 900));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('explore-promote-current')), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('进化当前代：悬停自定义父本（无候选图）仍显示移除按钮并可移除', (t) async {
      final now = DateTime(2026, 10, 26);
      final data = ExploreViewData(
        now: now,
        run: ExploreRunView(
          id: 'custom-parent',
          name: 'Custom Parent',
          createdAt: now,
          candidates: [
            ExploreCandidate(
              key: 'c1',
              number: 1,
              draws: [
                ExploreDraw(
                  title: 'Pool',
                  color: Colors.pink,
                  atoms: [ExploreAtom.parse('artist:rurudo')],
                ),
              ],
            ),
          ],
          lines: [
            ExploreLine(
              id: 'l1',
              name: 'Line 1',
              generations: [
                ExploreGeneration(
                  number: 1,
                  parents: [
                    ExploreParent(
                      id: 'p1',
                      candidateKey: 'c1',
                      atoms: [ExploreAtom.parse('artist:rurudo')],
                    ),
                    ExploreParent(
                      id: 'p-custom',
                      atoms: [ExploreAtom.parse('artist:custom_only')],
                    ),
                  ],
                  childKeys: const [],
                  picked: 1,
                ),
              ],
            ),
          ],
        ),
      );
      await pump(t, data: data);
      await tapKey(t, 'explore-tab-evolution');
      await hoverOver(t, find.byKey(const Key('explore-parent-p-custom')));
      expect(
        find.byKey(const Key('explore-parent-remove-p-custom')),
        findsOneWidget,
      );
      await tapKey(t, 'explore-parent-remove-p-custom');
      expect(rec.calls.last, 'removeParent:l1:p-custom');
    });

    testWidgets('历史代打通：补抽子代、独立基因锁排、折叠亮标、一键补入当前代与跨代合育及大图 Space', (t) async {
      await pump(t);
      await tapKey(t, 'explore-tab-evolution');
      final evoScrollable = find.descendant(
        of: find.byKey(const Key('explore-evo')),
        matching: find.byType(Scrollable),
      );
      await t.scrollUntilVisible(
        find.byKey(const Key('explore-gen-2')),
        240,
        scrollable: evoScrollable,
      );
      await tapKey(t, 'explore-gen-2');

      // 历史代父本只读但可勾选，且可调基因锁排与补抽单张子代。
      expect(find.byKey(const Key('explore-gen-2-gene-pool')), findsOneWidget);
      expect(find.byKey(const Key('explore-gen-2-count-up')), findsNothing);
      await t.ensureVisible(find.byKey(const Key('explore-gen-2-mode-explore')));
      await tapKey(t, 'explore-gen-2-mode-explore');
      await tapKey(t, 'explore-gen-2-generate');
      expect(rec.calls.last, 'children:l1:l1-g2:explore');

      final firstGen2Gene = find
          .descendant(
            of: find.byKey(const Key('explore-gen-2-gene-pool')),
            matching: find.byType(Tooltip),
          )
          .first;
      await t.ensureVisible(firstGen2Gene);
      await t.tap(firstGen2Gene);
      await t.pumpAndSettle();
      expect(rec.calls.last, startsWith('gene:l1:l1-g2:'));

      // 勾选第 2 代的 1 张子代与 1 位历史父本，折叠第 2 代后折叠行亮「已选 2」紫标。
      await t.ensureVisible(find.byKey(const Key('explore-parent-retain-p2-1')));
      await tapKey(t, 'explore-parent-retain-p2-1');
      await t.ensureVisible(find.byKey(const Key('explore-kid-check-k2-1')));
      await tapKey(t, 'explore-kid-check-k2-1');
      await t.ensureVisible(find.byKey(const Key('explore-gen-2')));
      await tapKey(t, 'explore-gen-2');
      expect(find.byKey(const Key('explore-gen-2-picked')), findsOneWidget);

      // 回到第 3 代：看到「加入第 3 代父本」，再勾 1 张第 3 代子代后可跨代合育第 4 代。
      await t.scrollUntilVisible(
        find.byKey(const Key('explore-promote-current')),
        -240,
        scrollable: evoScrollable,
      );
      expect(find.byKey(const Key('explore-promote-current')), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('explore-kid-check-k3-1')));
      await tapKey(t, 'explore-kid-check-k3-1');
      await t.ensureVisible(find.byKey(const Key('explore-breed')));
      await tapKey(t, 'explore-breed');
      expect(rec.calls.last, 'breed:l1:k2-1,k3-1|p2-1');

      // 再次展开第 2 代，测试历史代内一键「加入第 3 代父本」与大图 Space 勾选。
      await t.scrollUntilVisible(
        find.byKey(const Key('explore-gen-2')),
        240,
        scrollable: evoScrollable,
      );
      await tapKey(t, 'explore-gen-2');
      await t.ensureVisible(find.byKey(const Key('explore-kid-k2-1')));
      await tapKey(t, 'explore-kid-k2-1');
      await key(t, LogicalKeyboardKey.enter);
      expect(find.byKey(const Key('explore-detail')), findsOneWidget);
      expect(find.byKey(const Key('explore-detail-pick-next')), findsOneWidget);
      await key(t, LogicalKeyboardKey.space);
      await key(t, LogicalKeyboardKey.escape);
      await t.ensureVisible(find.byKey(const Key('explore-gen-2-promote')));
      await tapKey(t, 'explore-gen-2-promote');
      expect(rec.calls.last, 'promote:l1:k2-1');
      expect(t.takeException(), isNull);
    });
  });
}
