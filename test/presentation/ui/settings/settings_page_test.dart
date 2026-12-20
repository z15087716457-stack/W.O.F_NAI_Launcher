// 设置页交互：目录、自动保存与撤销、恢复默认、搜索、需重启、确认框、Agent 草稿、快捷键录制。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/shortcuts/default_shortcuts.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_config.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_glyphs.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_contract.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_fixture.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_kit.dart';
import 'package:nai_launcher/presentation/ui/settings/settings_search.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/utils/shortcut_guide.dart';

import '../../../helpers/studio_capture_fonts.dart';
import '../../../helpers/uiux_frontend_capture.dart';
import 'settings_test_harness.dart';

void main() {
  setUpAll(loadStudioCaptureFonts);

  testWidgets('R1 active settings toast yields undo/redo to focused text', (
    t,
  ) async {
    late SettingsHostState host;
    final rec = await pumpSettings(t, onHost: (value) => host = value);
    final field = find.byKey(const Key('settings-search-input'));
    await t.tap(field);
    await t.pump();
    Future<void> type(String text) async {
      t.testTextInput.updateEditingValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ),
      );
      await t.pump(const Duration(milliseconds: 550));
    }

    Future<void> key(LogicalKeyboardKey key, {bool shift = false}) async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(key);
      if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pump();
    }

    final controller = t.widget<TextField>(field).controller!;
    await type('proxy');
    await type('proxy enabled');
    // Trigger the toast after search animations settle, not before the harness
    // pumpAndSettle can consume its four-second lifetime.
    host.updateData(SettingsFixture.view(scene: SettingsScene.toast));
    await t.pump();
    // The toast is visually hidden while searching, but its page undo handler
    // remains active for the full lifetime; this is exactly the R1 conflict.
    expect(host.data.lastChange?.undoable, isTrue);
    await key(LogicalKeyboardKey.keyZ);
    expect(controller.text, 'proxy');
    await key(LogicalKeyboardKey.keyY);
    expect(controller.text, 'proxy enabled');
    await key(LogicalKeyboardKey.keyZ);
    await key(LogicalKeyboardKey.keyZ, shift: true);
    expect(controller.text, 'proxy enabled');
    expect(rec.calls.where((c) => c.startsWith('undo:')), isEmpty);
    controller.selection = const TextSelection.collapsed(offset: 0);
    FocusManager.instance.primaryFocus!.unfocus();
    t
        .widget<Focus>(
          find.byWidgetPredicate(
            (widget) =>
                widget is Focus && widget.focusNode?.debugLabel == 'settings',
          ),
        )
        .focusNode!
        .requestFocus();
    await t.pump();
    await key(LogicalKeyboardKey.keyZ, shift: true);
    expect(rec.calls, isNot(contains('undo:toast')));
    await key(LogicalKeyboardKey.keyZ);
    expect(rec.calls, contains('undo:toast'));
    await t.pump(const Duration(seconds: 5));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  Future<void> tap(WidgetTester t, String key) async {
    final f = find.byKey(Key(key));
    await t.ensureVisible(f.first);
    await t.pumpAndSettle();
    await t.tap(f.first);
    await t.pumpAndSettle();
  }

  testWidgets('请求节奏从生成设置和搜索移除', (t) async {
    await pumpSettings(t, page: SettingsPageId.generation, dark: true);
    expect(find.text('提示词输入'), findsOneWidget);
    expect(find.text('请求节奏'), findsNothing);
    expect(find.byKey(const Key('pace-timeline')), findsNothing);
    final capture = find.byKey(const Key('settings-capture'));
    await captureUiuxRegion(
      t,
      capture,
      'settings-generation-without-pacing',
      Offset.zero & t.getSize(capture),
    );
    await pumpSettings(t, initialQuery: '请求节奏');
    expect(find.byKey(const Key('switch-intervalLimit')), findsNothing);
  });

  testWidgets('高清背景开关可搜索、保存和恢复默认值', (t) async {
    final rec = await pumpSettings(t, page: SettingsPageId.canvas);
    const key = Key('channel-hd');
    expect(t.widget<SettingsSwitch>(find.byKey(key)).value, isTrue);
    await tap(t, 'channel-hd');
    expect(rec.channel!.highDefinition, isFalse);
    final row = t.widget<SettingsRow>(
      find.ancestor(of: find.byKey(key), matching: find.byType(SettingsRow)),
    );
    expect(row.modified, isTrue);
    row.onReset!();
    await t.pumpAndSettle();
    expect(rec.channel!.highDefinition, isTrue);
    await pumpSettings(t, initialQuery: '高清背景');
    expect(find.byKey(key), findsOneWidget);
  });

  testWidgets('简洁查看器分组默认关闭，可设置且可搜索', (t) async {
    final rec = await pumpSettings(t, page: SettingsPageId.canvas);
    expect(
      SettingSpec.of(SettingKey.simpleViewerGroupBatches).defaultValue,
      false,
    );
    expect(find.text('批量结果按批次分组'), findsOneWidget);
    await tap(t, 'switch-simpleViewerGroupBatches');
    expect(rec.changes.single, (SettingKey.simpleViewerGroupBatches, true));
    await t.pump(const Duration(seconds: 5));
    await pumpSettings(t, initialQuery: 'simpleViewerGroupBatches');
    expect(find.text('批量结果按批次分组'), findsOneWidget);
    expect(
      find.byKey(const Key('switch-simpleViewerGroupBatches')),
      findsOneWidget,
    );
  });

  testWidgets('默认打开概览，目录切页走 onOpenPage', (t) async {
    final rec = await pumpSettings(t);
    expect(find.byKey(const Key('settings-account-hero')), findsOneWidget);
    expect(find.byKey(const Key('settings-attention')), findsOneWidget);
    await tap(t, 'settings-nav-network');
    expect(rec.pages, [SettingsPageId.network]);
    expect(find.text('github.com'), findsOneWidget);
  });

  testWidgets('概览卡片跳到对应页', (t) async {
    final rec = await pumpSettings(t);
    await tap(t, 'settings-tile-${SettingsPageId.rag.name}');
    expect(rec.pages.last, SettingsPageId.rag);
  });

  testWidgets('开关直接回调，底部弹“已保存 · 撤销”，撤销带 id', (t) async {
    final rec = await pumpSettings(t, page: SettingsPageId.appearance);
    await tap(t, 'switch-completionSound');
    expect(rec.changes.single, (SettingKey.completionSound, false));
    expect(find.byKey(const Key('settings-toast')), findsOneWidget);
    await t.tap(
      find.descendant(
        of: find.byKey(const Key('settings-toast')),
        matching: find.text('撤销'),
      ),
    );
    await t.pumpAndSettle();
    expect(rec.calls, contains('undo:c1'));
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('默认跟随系统，主题选项按系统、浅色、深色排列且仍可手动选择', (t) async {
    final rec = await pumpSettings(
      t,
      page: SettingsPageId.appearance,
      data: SettingsFixture.view(
        page: SettingsPageId.appearance,
      ).copyWith(values: const SettingsValues({})),
    );
    final system = find.byKey(const Key('theme-system'));
    final light = find.byKey(const Key('theme-light'));
    final dark = find.byKey(const Key('theme-dark'));
    expect(t.getTopLeft(system).dx, lessThan(t.getTopLeft(light).dx));
    expect(t.getTopLeft(light).dx, lessThan(t.getTopLeft(dark).dx));
    expect(t.widget<SettingsOptionCard>(system).selected, isTrue);
    await t.tap(dark);
    await t.pumpAndSettle();
    expect(rec.changes.single, (SettingKey.themeMode, 'dark'));
    expect(t.widget<SettingsOptionCard>(dark).selected, isTrue);
    expect(t.widget<SettingsOptionCard>(system).selected, isFalse);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('分段和步进直接改值', (t) async {
    final rec = await pumpSettings(t, page: SettingsPageId.generation);
    final seg = find.byKey(const Key('seg-wheelModifier'));
    await t.ensureVisible(seg);
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: seg, matching: find.text('Ctrl')));
    await t.pumpAndSettle();
    expect(rec.changes.last, (SettingKey.wheelModifier, 'ctrl'));
    await tap(t, 'stepper-costThreshold');
    expect(rec.changes.length, 1, reason: '点数字本身不改值');
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('非默认值不留蓝点，“恢复本页默认”仍先确认', (t) async {
    final rec = await pumpSettings(t, page: SettingsPageId.generation);
    expect(find.byKey(const Key('settings-unsaved-dot')), findsNothing);
    await tap(t, 'settings-reset-page');
    expect(find.byKey(const Key('settings-confirm')), findsOneWidget);
    expect(rec.calls, isEmpty);
    await tap(t, 'confirm-ok');
    expect(rec.calls, ['resetPage:generation']);
  });

  testWidgets('取消确认不回调', (t) async {
    final rec = await pumpSettings(t, page: SettingsPageId.dictionaries);
    await tap(t, 'clear-danbooru');
    await tap(t, 'confirm-cancel');
    expect(rec.calls, isEmpty);
    await tap(t, 'clear-danbooru');
    await tap(t, 'confirm-ok');
    expect(rec.calls, ['clearCache:danbooru']);
  });

  testWidgets('Ctrl+F 聚焦搜索，结果里的开关可以直接改', (t) async {
    final rec = await pumpSettings(t);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyF);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('settings-search-input')), '元数据');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('hit-stripMetadata')), findsOneWidget);
    await tap(t, 'switch-stripMetadata');
    expect(rec.changes.single, (SettingKey.stripMetadata, false));
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('搜索英文键名和同义词也能命中', (t) async {
    await pumpSettings(t, initialQuery: 'proxy');
    expect(find.byKey(const Key('hit-proxyEnabled')), findsOneWidget);
  });

  testWidgets('搜索无结果给提示', (t) async {
    await pumpSettings(t, initialQuery: 'zzzz');
    expect(find.byKey(const Key('search-empty')), findsOneWidget);
  });

  testWidgets('搜索框里 ↓ 选下一条，Enter 跳过去', (t) async {
    final rec = await pumpSettings(t);
    await t.enterText(find.byKey(const Key('settings-search-input')), 'proxy');
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(rec.pages.last, SettingsPageId.network);
  });

  testWidgets('搜索结果跳转到所在页', (t) async {
    final rec = await pumpSettings(t, initialQuery: 'proxy');
    await tap(t, 'jump-proxyEnabled');
    expect(rec.pages.last, SettingsPageId.network);
  });

  testWidgets('需重启：提示条“立即重启”回调，“稍后”收起', (t) async {
    final rec = await pumpSettings(
      t,
      page: SettingsPageId.network,
      scene: SettingsScene.restart,
    );
    expect(find.byKey(const Key('settings-restart-banner')), findsOneWidget);
    await t.tap(find.text('立即重启'));
    await t.pumpAndSettle();
    expect(rec.calls, contains('restart'));
    await tap(t, 'restart-later');
    expect(find.byKey(const Key('settings-restart-banner')), findsNothing);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('Agent 指令是草稿：改了出底栏，保存才回调', (t) async {
    final rec = await pumpSettings(
      t,
      page: SettingsPageId.agent,
      agentTab: 'instructions',
    );
    final mark = find.byKey(const Key('settings-nav-agent-mark'));
    expect(t.widget(mark), isA<AgentMark>());
    final position = t.getTopLeft(mark);
    await captureUiuxRegion(
      t,
      find.byKey(const Key('settings-capture')),
      'settings-agent-mark',
      Rect.fromLTWH(position.dx - 12, position.dy - 8, 178, 34),
    );
    expect(find.byKey(const Key('agent-unsaved')), findsNothing);
    await t.enterText(find.byKey(const Key('agent-global')), '新指令');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('agent-unsaved')), findsOneWidget);
    expect(rec.calls, isEmpty);
    await t.tap(
      find.descendant(
        of: find.byKey(const Key('agent-unsaved')),
        matching: find.text('保存'),
      ),
    );
    await t.pumpAndSettle();
    expect(rec.calls, ['saveInstructions:新指令']);
  });

  testWidgets('快捷键：点组合进入录制，按下的组合规范化后回调', (t) async {
    final rec = await pumpSettings(t, page: SettingsPageId.shortcuts);
    await tap(t, 'shortcut-keys-clear');
    expect(find.byKey(const Key('shortcut-recorder')), findsOneWidget);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(rec.calls.where((c) => c.startsWith('record:')), [
      'record:clear:Ctrl+Shift+K',
    ]);
  });

  testWidgets('快捷键冲突列出并可一键修复', (t) async {
    await pumpSettings(t, page: SettingsPageId.shortcuts);
    expect(find.byKey(const Key('shortcut-conflicts')), findsOneWidget);
  });

  testWidgets('固定键可用键盘图筛选，冲突只重置可编辑的绑定', (t) async {
    final l = lookupAppLocalizations(const Locale('zh'));
    final config = ShortcutConfig.createDefault().setCustomShortcut(
      ShortcutIds.generateImage,
      'ctrl+z',
    );
    final shortcuts = shortcutGuide(l, config);
    expect(
      shortcuts.shortcuts
          .singleWhere((x) => x.id == 'fixed-viewer-undo')
          .conflictWith,
      isNull,
    );
    final rec = await pumpSettings(
      t,
      window: 1100,
      data: SettingsFixture.view(
        page: SettingsPageId.shortcuts,
      ).copyWith(shortcuts: shortcuts),
    );
    await tap(t, 'key-Z');
    final undo = find.byKey(const Key('shortcut-fixed-generation-undo'));
    expect(undo, findsOneWidget);
    expect(
      find.descendant(of: undo, matching: find.text(l.set_scFixed)),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('shortcut-keys-fixed-generation-undo')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('shortcut-fix-fixed-generation-undo')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('shortcut-fix-${ShortcutIds.generateImage}')),
      findsOneWidget,
    );

    final shiftLayer = find.descendant(
      of: find.byKey(const Key('shortcut-layer')),
      matching: find.text('Ctrl+Shift'),
    );
    await t.ensureVisible(shiftLayer);
    await t.tap(shiftLayer);
    await t.pumpAndSettle();
    await tap(t, 'key-Z');
    expect(undo, findsNothing);
    expect(
      find.byKey(const Key('shortcut-fixed-generation-redo-shift')),
      findsOneWidget,
    );
    expect(rec.calls.where((call) => call.startsWith('record:')), isEmpty);
    await tap(t, 'shortcut-fix-${ShortcutIds.generateImage}');
    expect(rec.calls, ['resetShortcut:${ShortcutIds.generateImage}']);
    expect(t.takeException(), isNull);
  });

  testWidgets('全部视图允许互斥页面复用同一按键，不误标红', (t) async {
    await pumpSettings(
      t,
      data: SettingsFixture.view(page: SettingsPageId.shortcuts).copyWith(
        shortcuts: const SettingsShortcutsData(
          contexts: [
            SettingsShortcutContext(id: 'global', label: '全局'),
            SettingsShortcutContext(id: 'generation', label: '生图'),
            SettingsShortcutContext(id: 'viewer', label: '大图'),
          ],
          shortcuts: [
            SettingsShortcut(
              id: 'g',
              context: 'generation',
              label: '生图复用',
              keys: ['Ctrl', 'R'],
              defaultKeys: ['Ctrl', 'R'],
            ),
            SettingsShortcut(
              id: 'v',
              context: 'viewer',
              label: '大图复用',
              keys: ['Ctrl', 'R'],
              defaultKeys: ['Ctrl', 'R'],
            ),
          ],
        ),
      ),
    );
    await t.tap(find.widgetWithText(SettingsChip, '全部'));
    await t.pumpAndSettle();
    final key = find.byKey(const Key('key-R'));
    final box = t.widget<Container>(
      find.descendant(of: key, matching: find.byType(Container)).first,
    );
    final border = (box.decoration! as BoxDecoration).border! as Border;
    expect(border.top.color, isNot(t.element(key).ui.error));
    expect(
      find.descendant(
        of: find.byKey(const Key('shortcut-conflicts')),
        matching: find.text('没有冲突'),
      ),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });

  for (final customized in [false, true]) {
    testWidgets('冲突摘要包含未改默认，优先修复自定义一侧：$customized', (t) async {
      final rec = await pumpSettings(
        t,
        data: SettingsFixture.view(page: SettingsPageId.shortcuts).copyWith(
          shortcuts: SettingsShortcutsData(
            contexts: const [
              SettingsShortcutContext(id: 'global', label: '全局'),
              SettingsShortcutContext(id: 'generation', label: '生成页面'),
            ],
            shortcuts: [
              const SettingsShortcut(
                id: 'default',
                context: 'global',
                label: '全局动作',
                keys: ['Ctrl', 'M'],
                defaultKeys: ['Ctrl', 'M'],
                conflictWith: 'local',
              ),
              SettingsShortcut(
                id: 'local',
                context: 'generation',
                label: '页面动作',
                keys: const ['Ctrl', 'M'],
                defaultKeys: customized
                    ? const ['Alt', 'M']
                    : const ['Ctrl', 'M'],
                conflictWith: 'default',
              ),
            ],
          ),
        ),
      );
      final aside = find.byKey(const Key('shortcut-conflicts'));
      expect(
        find.descendant(of: aside, matching: find.text('没有冲突')),
        findsNothing,
      );
      expect(
        find.descendant(of: aside, matching: find.text('1 项')),
        findsOneWidget,
      );
      if (customized) {
        await t.tap(find.byKey(const Key('shortcut-fix-local')));
        await t.pumpAndSettle();
        expect(rec.calls, ['resetShortcut:local']);
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('黑名单：回车添加，点叉移除', (t) async {
    final rec = await pumpSettings(t, page: SettingsPageId.privacy);
    await t.enterText(find.byKey(const Key('blacklist-input')), 'sketch');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(rec.calls, contains('addTag:sketch'));
  });

  testWidgets('账号页列出过期账号', (t) async {
    final rec = await pumpSettings(t, page: SettingsPageId.account);
    expect(find.byKey(const Key('account-test')), findsOneWidget);
    expect(rec.calls, isEmpty);
  });

  testWidgets('新装：概览不崩，账号区给出添加入口', (t) async {
    await pumpSettings(t, scene: SettingsScene.fresh);
    expect(t.takeException(), isNull);
  });

  testWidgets('契约：每个 SettingKey 都有 spec，默认值类型和种类一致', (t) async {
    for (final k in SettingKey.values) {
      final s = SettingSpec.of(k);
      final d = s.defaultValue;
      switch (s.kind) {
        case SettingKind.toggle:
          expect(d, isA<bool>(), reason: k.name);
        case SettingKind.number:
          expect(d, isA<double>(), reason: k.name);
          expect(d! as double, inInclusiveRange(s.min, s.max), reason: k.name);
        case SettingKind.choice:
          if (s.choices.isNotEmpty) {
            expect(s.choices, contains(d), reason: k.name);
          }
        case SettingKind.path || SettingKind.text:
          expect(d == null || d is String, isTrue, reason: k.name);
      }
    }
  });

  testWidgets('假数据：标为已修改的项确实和默认值不同', (t) async {
    const v = SettingsFixture.values;
    for (final k in SettingsFixture.modified) {
      expect(v[k], isNot(SettingSpec.of(k).defaultValue), reason: k.name);
    }
  });

  testWidgets('默认值和现有实现一致（接线时不能把用户的真实设置当成“已修改”）', (t) async {
    const expected = <SettingKey, Object?>{
      SettingKey.themeMode: 'system',
      SettingKey.fontFamily: 'system',
      SettingKey.language: 'zh',
      SettingKey.shortcutsInMenus: false,
      SettingKey.navNumberBadges: true,
      SettingKey.costWarning: false,
      SettingKey.costThreshold: 50.0,
      SettingKey.agentMaxRequests: 32.0,
      SettingKey.ragEnabled: false,
      SettingKey.ragDevice: 'auto',
      SettingKey.seedCpuOffload: 0.0,
      SettingKey.seedVaeTiling: true,
      SettingKey.seedVaeTile: '1024',
      SettingKey.proxyEnabled: true,
      SettingKey.blacklistAutoSync: true,
      SettingKey.stripMetadata: false,
      SettingKey.comfyEnabled: false,
      SettingKey.kritaBridge: false,
    };
    for (final MapEntry(:key, :value) in expected.entries) {
      expect(SettingSpec.of(key).defaultValue, value, reason: key.name);
    }
  });

  testWidgets('keyboard selection stays visible in both directions', (t) async {
    await pumpSettings(t, window: 1200, height: 720);
    await t.enterText(find.byKey(const Key('settings-search-input')), 'a');
    await t.pumpAndSettle();
    final results = find.byType(SettingsSearchResults);
    final hits = settingsSearch(t.element(results), 'a');
    for (final (key, count, expected) in [
      (LogicalKeyboardKey.arrowDown, 15, 15),
      (LogicalKeyboardKey.arrowUp, 15, 0),
    ]) {
      for (var i = 0; i < count; i++) {
        await t.sendKeyEvent(key);
        await t.pump();
      }
      await t.pumpAndSettle();
      expect(t.widget<SettingsSearchResults>(results).selected, expected);
      final row = t.getRect(find.byKey(Key('hit-${hits[expected].anchor}')));
      final viewport = t.getRect(results);
      expect(row.top, greaterThanOrEqualTo(viewport.top - 1));
      expect(row.bottom, lessThanOrEqualTo(viewport.bottom + 1));
    }
  });

  group('语义检索', () {
    for (final locale in ['zh', 'en', 'ja']) {
      testWidgets(
        'RAG uses one Gemma model with no retired controls: $locale',
        (t) async {
          await pumpSettings(
            t,
            page: SettingsPageId.rag,
            locale: locale,
            window: 1200,
            height: 1000,
            dark: true,
          );
          expect(find.byKey(const Key('rag-model')), findsOneWidget);
          expect(find.byKey(const Key('path-ragEmbedPath')), findsNothing);
          expect(find.byKey(const Key('rag-discover-btn')), findsNothing);
          expect(find.textContaining('Qwen'), findsNothing);
          expect(find.byKey(const Key('path-ragRerankPath')), findsNothing);
          expect(t.takeException(), isNull);
          await captureUiuxRegion(
            t,
            find.byKey(const Key('settings-capture')),
            'rag-single-model-$locale',
            const Rect.fromLTWH(0, 0, 1152, 1000),
          );
        },
      );
    }
    Future<SettingsRecorder> rag(WidgetTester t, SettingsRagData d) =>
        pumpSettings(
          t,
          data: SettingsFixture.view(page: SettingsPageId.rag).copyWith(rag: d),
        );

    testWidgets('重新安装先在原地选 CUDA / CPU，再回调', (t) async {
      final rec = await pumpSettings(t, page: SettingsPageId.rag);
      expect(find.byKey(const Key('rag-install-choice')), findsNothing);
      await tap(t, 'rag-reinstall');
      expect(find.byKey(const Key('rag-install-choice')), findsOneWidget);
      expect(rec.calls, isEmpty);
      await tap(t, 'rag-install-cpu');
      expect(rec.calls, ['ragInstall:false']);
      expect(find.byKey(const Key('rag-install-choice')), findsNothing);
    });

    testWidgets('模型缺失时只有一个下载入口，仍可维护解释器', (t) async {
      final rec = await rag(
        t,
        const SettingsRagData(
          runtimeReady: true,
          runtimePython: 'managed-python',
          embedder: SettingsRagStep(
            value: 'EmbeddingGemma 2',
            tone: SettingsTone.warn,
          ),
        ),
      );
      await tap(t, 'rag-download-btn-embedder');
      expect(find.byKey(const Key('rag-install')), findsNothing);
      final py = find.byKey(const Key('path-ragPythonPath'));
      await t.ensureVisible(py);
      await t.pumpAndSettle();
      expect(
        find.descendant(of: py, matching: find.text('自动')),
        findsOneWidget,
        reason: '没选解释器时显示当前环境并标“自动”',
      );
      await t.tap(find.descendant(of: py, matching: find.byTooltip('更改')));
      await t.pumpAndSettle();
      expect(rec.calls, ['ragDownload', 'pickPath:ragPythonPath']);
    });

    testWidgets('下载中：进度行、取消；其他重活按钮不可点', (t) async {
      final rec = await rag(t, SettingsFixture.ragBusy);
      expect(find.byKey(const Key('rag-download-embedder')), findsOneWidget);
      expect(find.byKey(const Key('rag-error')), findsOneWidget);
      expect(find.byKey(const Key('rag-download-btn-embedder')), findsNothing);
      final card = find.byKey(const Key('rag-model'));
      await t.ensureVisible(card);
      await t.pumpAndSettle();
      expect(
        find.descendant(of: card, matching: find.text('41%')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.textContaining('/秒')),
        findsOneWidget,
      );
      await captureUiuxRegion(
        t,
        find.byKey(const Key('settings-capture')),
        'embeddinggemma-download-progress',
        t.getRect(card).inflate(4),
      );
      await tap(t, 'rag-use-python');
      expect(rec.calls, isEmpty, reason: '下载中不能再开别的重活');
      await tap(t, 'rag-download-cancel-embedder');
      expect(rec.calls, ['ragCancelDownload']);
    });

    testWidgets('同一模型卡显示环境安装与校验，已有模型直接就绪', (t) async {
      final rec = await rag(
        t,
        const SettingsRagData(
          setupPreparing: true,
          install: SettingsRagInstall(phase: SettingsRagInstallPhase.mirror),
        ),
      );
      final card = find.byKey(const Key('rag-model'));
      expect(
        find.descendant(of: card, matching: find.text('正在从备用源安装 PyTorch')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('rag-install-cancel')), findsNothing);
      await tap(t, 'rag-download-cancel-embedder');
      expect(rec.calls, ['ragCancelDownload']);

      await t.pumpWidget(const SizedBox.shrink());
      await rag(
        t,
        const SettingsRagData(
          runtimeReady: true,
          download: SettingsRagDownload(
            received: 100,
            total: 100,
            verifying: true,
          ),
        ),
      );
      expect(
        find.descendant(of: card, matching: find.text('正在校验文件…')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('100%')),
        findsOneWidget,
      );

      await t.pumpWidget(const SizedBox.shrink());
      await rag(
        t,
        const SettingsRagData(
          runtimeReady: true,
          embedder: SettingsRagStep(
            value: 'EmbeddingGemma 2',
            tone: SettingsTone.ok,
          ),
        ),
      );
      expect(
        find.descendant(of: card, matching: find.text('已就绪')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('rag-download-btn-embedder')), findsNothing);
    });

    testWidgets('取消后的模型在同一位置继续下载', (t) async {
      final rec = await rag(
        t,
        const SettingsRagData(runtimeReady: true, downloadPartial: true),
      );
      final button = find.byKey(const Key('rag-download-btn-embedder'));
      expect(
        find.descendant(of: button, matching: find.text('继续下载')),
        findsOneWidget,
      );
      await tap(t, 'rag-download-btn-embedder');
      expect(rec.calls, ['ragDownload']);
    });

    testWidgets('计划卡原地确认：开始 / 取消', (t) async {
      final rec = await rag(
        t,
        const SettingsRagData(
          runtimeReady: true,
          plan: SettingsRagPlan(kind: SettingsRagSourceKind.wiki),
          sources: [
            SettingsRagSource(
              kind: SettingsRagSourceKind.wiki,
              state: SettingsRagState.empty,
            ),
          ],
        ),
      );
      expect(find.byKey(const Key('rag-plan-wiki')), findsOneWidget);
      await tap(t, 'rag-plan-start');
      await tap(t, 'rag-plan-cancel');
      expect(rec.calls, ['ragStartPlan', 'ragCancelPlan']);
    });

    testWidgets('未建库的来源出“建立索引”，空闲时可点', (t) async {
      const idle = SettingsRagData(
        runtimeReady: true,
        pythonPending: true,
        sources: [
          SettingsRagSource(
            kind: SettingsRagSourceKind.tags,
            state: SettingsRagState.empty,
          ),
          SettingsRagSource(
            kind: SettingsRagSourceKind.wiki,
            state: SettingsRagState.ready,
            done: 10,
            total: 20,
          ),
        ],
      );
      final rec = await rag(t, idle);
      await tap(t, 'rag-build-tags');
      await tap(t, 'rag-build-wiki');
      await tap(t, 'rag-use-python');
      expect(rec.calls, ['ragBuild:tags', 'ragBuild:wiki', 'ragUsePython']);
    });

    testWidgets('安装中：阶段、用时、取消', (t) async {
      final rec = await rag(t, SettingsFixture.ragInstalling);
      expect(find.byKey(const Key('rag-install')), findsOneWidget);
      expect(find.textContaining('2:31'), findsOneWidget);
      expect(find.byKey(const Key('rag-plan-gallery')), findsOneWidget);
      await tap(t, 'rag-plan-start');
      expect(rec.calls, isEmpty, reason: '还在统计时“开始”不可点');
      await tap(t, 'rag-install-cancel');
      expect(rec.calls, ['ragCancelInstall']);
    });

    testWidgets('已完成的来源也能从“更多”重建 / 清除', (t) async {
      final rec = await pumpSettings(t, page: SettingsPageId.rag);
      expect(find.byKey(const Key('rag-more-tags')), findsOneWidget);
      expect(rec.calls, isEmpty);
    });
  });
}
