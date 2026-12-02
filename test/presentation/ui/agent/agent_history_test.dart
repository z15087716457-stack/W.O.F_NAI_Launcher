import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_contract.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_fixture.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_panel.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_parts.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_answered_questions.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/agent_history_mapper.dart';
import '../../../helpers/studio_capture_fonts.dart';
import '../../../helpers/uiux_frontend_capture.dart';
import 'agent_test_harness.dart';

final _at = DateTime(2026, 10, 24, 11, 4);
final _qa = AgentAnsweredQuestionsBlock(
  at: _at,
  questions: const [
    AgentAnsweredQuestion(
      question: '现在就办的话，走哪条？',
      answer: '拆块 + 建服装柜块（推荐）',
      kind: AgentAnswerKind.option,
    ),
    AgentAnsweredQuestion(
      question: '临时块要不要带上原块的随机项？',
      answer: '不用，临时块只保留当前这一项，随机的以后再说。',
      kind: AgentAnswerKind.free,
    ),
  ],
);
AgentViewData _data(
  List<AgentTurn> turns, {
  List<AgentHistoryEntry>? history,
  List<AgentHistoryEntry> historyIndex = const [],
  bool detachedHistory = false,
  AgentChatInfo? chat,
}) {
  final d = AgentFixture.view(AgentScene.chat);
  return AgentViewData(
    now: d.now,
    workspace: d.workspace,
    chat: chat ?? d.chat,
    workspaces: d.workspaces,
    chats: d.chats,
    composer: const AgentComposerData(text: '', pending: []),
    thread: turns,
    shelf: d.shelf,
    usage: d.usage,
    models: d.models,
    thinking: d.thinking,
    permission: d.permission,
    mentions: d.mentions,
    skills: d.skills,
    memory: d.memory,
    history: history ?? agentHistoryEntries(turns),
    historyIndex: historyIndex,
    historyVersion: historyIndex.isEmpty ? null : 'v1',
    detachedHistory: detachedHistory,
  );
}

AgentTurn _turn(int i, {List<AgentBlock>? blocks}) => AgentTurn(
  id: 't$i',
  user: AgentUserMessage(
    text: 'Message $i',
    at: _at.add(Duration(minutes: i)),
  ),
  reply: AgentReply(
    blocks:
        blocks ??
        [AgentTextBlock(List.filled(i % 3 + 1, 'Answer $i').join('\n\n'))],
  ),
);
Future<void> _frames(WidgetTester t, [int n = 80]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 20));
  }
}

Future<void> _capture(WidgetTester t, String name) async {
  if (Platform.environment['CAPTURE_AGENT'] != '1') return;
  final boundary = t.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('agent-capture')),
  );
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory(
      'E:/A.I/NovelAI/.devin/runs/fix-batch-1024/agent-capture',
    );
    await dir.create(recursive: true);
    await File(
      '${dir.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(loadStudioCaptureFonts);
  testWidgets(
    'history jumps to an unloaded turn and returns to the latest window',
    (t) async {
      final chat = AgentFixture.chats.first;
      final oldest = _turn(0);
      final newest = _turn(80);
      final index = [
        AgentHistoryEntry(
          id: 't0/history/user',
          turnId: oldest.id,
          kind: AgentHistoryKind.user,
          title: oldest.user.text,
          sourceId: 'saved-u0',
          number: 1,
        ),
        AgentHistoryEntry(
          id: 't80/history/user',
          turnId: newest.id,
          kind: AgentHistoryKind.user,
          title: newest.user.text,
          sourceId: 'saved-u80',
          number: 81,
        ),
      ];
      var oldestOpened = false;
      var returned = false;
      var indexRequests = 0;
      final actions = AgentFixture.actions(
        onLoadHistoryIndex: () async {
          indexRequests++;
          return true;
        },
        onOpenHistoryEntry: (id) async {
          expect(id, 'saved-u0');
          oldestOpened = true;
          return true;
        },
        onHistoryFollowChanged: (following) {
          if (following && oldestOpened) returned = true;
        },
      );
      await pumpAgent(
        t,
        data: _data([newest], chat: chat, historyIndex: index),
        actions: actions,
      );
      final thread = find.byKey(const Key('agent-thread'));
      final oldMessage = find.descendant(
        of: thread,
        matching: find.text('Message 0'),
      );
      expect(oldMessage, findsNothing);
      await t.tap(find.byKey(const Key('agent-history-toggle')));
      await t.pumpAndSettle();
      expect(indexRequests, 1);
      await t.tap(find.byKey(const Key('agent-history-entry-t0/history/user')));
      await pumpAgent(
        t,
        data: _data(
          [oldest],
          chat: chat,
          historyIndex: index,
          detachedHistory: true,
        ),
        actions: actions,
      );
      await t.pumpAndSettle();
      expect(oldestOpened, isTrue);
      expect(oldMessage, findsOneWidget);
      expect(
        find.byKey(const Key('agent-history-entry-t80/history/user')),
        findsOneWidget,
      );
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('agent-jump-latest')));
      await pumpAgent(
        t,
        data: _data([newest], chat: chat, historyIndex: index),
        actions: actions,
      );
      await t.pumpAndSettle();
      expect(returned, isTrue);
      expect(oldMessage, findsNothing);
      expect(find.byKey(const Key('agent-jump-latest')), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('history updates in place and closes after switching chats', (
    t,
  ) async {
    final chat = AgentFixture.chats.first;
    await pumpAgent(t, data: _data([_turn(0)], chat: chat));
    await t.tap(find.byKey(const Key('agent-history-toggle')));
    await _frames(t);
    await pumpAgent(t, data: _data([_turn(0), _turn(1)], chat: chat));
    await _frames(t);
    expect(
      find.byKey(const Key('agent-history-entry-t1/history/user')),
      findsOneWidget,
    );
    await pumpAgent(t, data: _data([_turn(2)], chat: AgentFixture.chats[1]));
    await _frames(t);
    expect(find.byKey(const Key('agent-history')), findsNothing);
    await t.tap(find.byKey(const Key('agent-history-toggle')));
    await _frames(t);
    expect(
      find.byKey(const Key('agent-history-entry-t2/history/user')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('agent-history-entry-t0/history/user')),
      findsNothing,
    );
    expect(t.takeException(), isNull);
  });
  for (final (locale, dark) in [('zh', false), ('en', true)]) {
    testWidgets(
      '$locale prompt-set viewer covers history and preserves it on close',
      (t) async {
        debugDisableShadows = false;
        final set = AgentFixture.promptSet();
        await pumpAgent(
          t,
          data: _data([
            _turn(
              0,
              blocks: [
                AgentPromptSetBlock(
                  setId: set.setId,
                  revision: set.revision,
                  data: set,
                ),
              ],
            ),
          ]),
          width: 1200,
          height: 900,
          locale: locale,
          dark: dark,
        );
        final panel = t.widget<AgentPanel>(find.byType(AgentPanel));
        final app = t.widget<MaterialApp>(find.byType(MaterialApp));
        await t.pumpWidget(
          RepaintBoundary(
            key: const Key('agent-capture'),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: app.theme,
              locale: app.locale,
              supportedLocales: app.supportedLocales,
              localizationsDelegates: app.localizationsDelegates,
              builder: app.builder,
              home: Scaffold(
                body: Row(
                  children: [
                    const Expanded(child: ColoredBox(color: Color(0xFF282828))),
                    SizedBox(width: 420, child: panel),
                  ],
                ),
              ),
            ),
          ),
        );
        await _frames(t);
        await t.runAsync(() async {
          final context = t.element(find.byType(Scaffold));
          for (final image in set.images.values.expand((images) => images)) {
            await precacheImage(image.image, context);
          }
        });
        for (var i = 0; i < 2; i++) {
          await t.tap(find.byKey(const Key('agent-ps-next')));
          await _frames(t);
        }
        final thumb = find
            .descendant(
              of: find.byKey(Key('agent-ps-${set.setId}')),
              matching: find.byType(Image),
            )
            .first;
        await t.ensureVisible(thumb);
        await _frames(t);
        await t.tap(find.byKey(const Key('agent-history-toggle')));
        await _frames(t);
        await t.enterText(
          find.byKey(const Key('agent-history-search')),
          'Message',
        );
        await _frames(t);
        final history = find.byKey(const Key('agent-history'));
        final historyRect = t.getRect(history);
        expect(historyRect.right, lessThanOrEqualTo(780));
        final boundary = find.byKey(const Key('agent-capture'));
        Future<void> capture(String suffix) => captureUiuxRegion(
          t,
          boundary,
          '$locale-$suffix',
          t.getRect(boundary),
        );
        await capture('history');
        await t.tap(thumb);
        await _frames(t);
        expect(find.byKey(const Key('agent-zoom')), findsOneWidget);
        await capture('zoom');
        expect(history, findsOneWidget);
        expect(history.hitTestable(), findsNothing);
        await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await _frames(t);
        expect(find.text('2 / 2'), findsOneWidget);
        // This point used to hit the history flyout instead of the viewer.
        await t.tapAt(historyRect.center);
        await _frames(t);
        expect(find.byKey(const Key('agent-zoom')), findsNothing);
        expect(history.hitTestable(), findsOneWidget);
        expect(
          t
              .widget<TextField>(find.byKey(const Key('agent-history-search')))
              .controller!
              .text,
          'Message',
        );
        expect(t.getRect(history), historyRect);
        await capture('restored');
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await _frames(t);
        expect(history, findsNothing);
        expect(t.takeException(), isNull);
        debugDisableShadows = true;
      },
    );
  }
  testWidgets('a summary-only split turn has no fabricated user bubble', (
    t,
  ) async {
    await pumpAgent(
      t,
      data: _data([
        AgentTurn(
          id: 'split',
          user: AgentUserMessage(text: '', at: _at),
          reply: AgentReply(
            blocks: [
              AgentCompactionBlock(
                summary: 'Kept summary',
                at: _at,
                tokensBefore: 100,
              ),
            ],
          ),
        ),
      ]),
    );
    await _frames(t, 3);
    expect(find.byKey(const Key('agent-compaction')), findsOneWidget);
    expect(find.byType(AgentCard), findsNothing);
    expect(
      find.byKey(Key('agent-user-${_at.millisecondsSinceEpoch}')),
      findsNothing,
    );
    expect(t.takeException(), isNull);
  });
  // 10-27：历史按钮只随内容宽，打开后也不铺满页签与圆环之间的空白；贴着上下文圆环。
  for (final width in [420.0, 300.0]) {
    testWidgets('history toggle hugs content next to usage ring ($width)', (
      t,
    ) async {
      await pumpAgent(t, data: _data([_turn(0)]), width: width);
      await t.tap(find.byKey(const Key('agent-history-toggle')));
      await t.pump();
      final button = t.getRect(find.byKey(const Key('agent-history-toggle')));
      final usage = t.getRect(find.byKey(const Key('agent-usage')));
      expect(button.width, lessThan(80));
      expect(usage.left - button.right, inInclusiveRange(0, 6));
      expect(t.takeException(), isNull);
    });
  }
  testWidgets(
    'history opens without a modal barrier, searches, jumps through lazy turns, and Esc closes',
    (t) async {
      final turns = List.generate(45, (i) => _turn(i));
      await pumpAgent(t, data: _data(turns), height: 700);
      await _frames(t, 8);
      final barriers = find.byType(ModalBarrier).evaluate().length;
      await t.tap(find.byKey(const Key('agent-history-toggle')));
      await t.pump();
      expect(find.byKey(const Key('agent-history')), findsOneWidget);
      expect(find.byType(ModalBarrier).evaluate().length, barriers);
      await t.enterText(
        find.byKey(const Key('agent-history-search')),
        'Message 1',
      );
      await t.pump();
      await t.tap(find.byKey(const Key('agent-history-entry-t1/history/user')));
      await _frames(t);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(find.byKey(const Key('agent-history')), findsNothing);
      final viewport = t.getRect(find.byKey(const Key('agent-thread')));
      expect(viewport.overlaps(t.getRect(find.text('Message 1'))), true);
      // Keyboard selection and Enter jump forward to an unmounted target.
      await t.tap(find.byKey(const Key('agent-history-toggle')));
      await t.pump();
      await t.enterText(
        find.byKey(const Key('agent-history-search')),
        'Message 4',
      );
      await t.pump();
      // 初始无选中：第一次 ↓ 选中第一条（Message 4），第二次到 Message 40。
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await _frames(t);
      await t.tap(find.byKey(const Key('agent-history-close')));
      await t.pump();
      expect(viewport.overlaps(t.getRect(find.text('Message 40'))), true);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'card jump targets its block without the retired compaction toast or branching',
    (t) async {
      final compact = AgentCompactionBlock(
        summary: 'Earlier conversation summary',
        at: _at,
        tokensBefore: 42000,
      );
      final turns = [
        _turn(
          0,
          blocks: [
            compact,
            AgentTextBlock(
              List.filled(35, 'Long intermediate answer').join('\n\n'),
            ),
            _qa,
          ],
        ),
      ];
      final history = [
        const AgentHistoryEntry(
          id: 'old',
          turnId: 't0',
          kind: AgentHistoryKind.user,
          title: 'Old question',
          blockIndex: 0,
        ),
        ...agentHistoryEntries(turns),
      ];
      await pumpAgent(t, data: _data(turns, history: history), height: 700);
      await _frames(t, 8);
      await t.tap(find.byKey(const Key('agent-history-toggle')));
      await t.pump();
      await t.enterText(
        find.byKey(const Key('agent-history-search')),
        'Old question',
      );
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await _frames(t);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(
        t
            .getRect(find.byKey(const Key('agent-thread')))
            .overlaps(t.getRect(find.byKey(const Key('agent-compaction')))),
        true,
      );
      expect(find.text('这段在压缩之前，点看摘要'), findsNothing);
      await t.tap(find.byKey(const Key('agent-compaction')));
      await t.pump();
      expect(find.text('Earlier conversation summary'), findsOneWidget);
      await t.tap(find.byKey(const Key('agent-history-toggle')));
      await t.pump();
      await t.enterText(find.byKey(const Key('agent-history-search')), '现在就办');
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await _frames(t);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(
        t
            .getRect(find.byKey(const Key('agent-thread')))
            .overlaps(t.getRect(find.byType(AgentAnsweredQuestionsView))),
        true,
      );
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('left dock opens outwards and closing panel removes overlay', (
    t,
  ) async {
    await pumpAgent(t, data: _data([_turn(0)]), width: 920);
    final panel = t.widget<AgentPanel>(find.byType(AgentPanel));
    final app = t.widget<MaterialApp>(find.byType(MaterialApp));
    var pageTaps = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: app.theme,
        locale: app.locale,
        supportedLocales: app.supportedLocales,
        localizationsDelegates: app.localizationsDelegates,
        home: Scaffold(
          body: Row(
            children: [
              SizedBox(width: 420, child: panel),
              Expanded(
                child: GestureDetector(
                  onTap: () => pageTaps++,
                  behavior: HitTestBehavior.opaque,
                  child: const SizedBox.expand(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await t.pump();
    await t.tap(find.byKey(const Key('agent-history-toggle')));
    await t.pump();
    expect(t.getRect(find.byKey(const Key('agent-history'))).left, 420);
    await t.tapAt(const Offset(850, 400));
    await t.pump();
    expect(pageTaps, 1);
    expect(find.byKey(const Key('agent-history')), findsOneWidget);
    await t.tap(find.byKey(const Key('agent-close')));
    await t.pump();
    expect(find.byKey(const Key('agent-history')), findsNothing);
    expect(t.takeException(), isNull);
  });
  testWidgets('answered card stays directly visible outside tools', (t) async {
    await pumpAgent(
      t,
      data: _data([
        _turn(
          0,
          blocks: [
            const AgentStepsBlock([
              AgentStep(
                id: 's',
                tool: 'studio_context',
                status: AgentStepStatus.done,
              ),
            ]),
            _qa,
          ],
        ),
      ]),
    );
    expect(find.byType(AgentAnsweredQuestionsView), findsOneWidget);
    expect(find.text('向你提问 · 已回答'), findsOneWidget);
    expect(find.text(_qa.questions.last.answer), findsOneWidget);
    expect(find.text(_qa.questions.first.answer), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  for (final dark in [false, true]) {
    testWidgets('capture answered and history ${dark ? 'dark' : 'light'}', (
      t,
    ) async {
      final compact = AgentCompactionBlock(
        summary: '之前已确认只修改当前实例，块库保持不变。',
        tokensBefore: 131000,
        at: _at,
        auto: true,
      );
      final turns = [
        _turn(
          0,
          blocks: [
            compact,
            const AgentTextBlock('会先把那个块标成临时块：它和块库断开，只改这一处。'),
            _qa,
          ],
        ),
        _turn(
          1,
          blocks: [
            AgentPromptSetBlock(
              setId: 'fedcba543210',
              revision: 1,
              data: AgentFixture.promptSet(ordered: false),
            ),
          ],
        ),
        _turn(2),
      ];
      await pumpAgent(
        t,
        data: _data(turns),
        width: 920,
        height: 850,
        dark: dark,
      );
      // Dock the actual panel on the right to exercise the external flyout.
      final panel = t.widget<AgentPanel>(find.byType(AgentPanel));
      final app = t.widget<MaterialApp>(find.byType(MaterialApp));
      await t.pumpWidget(
        RepaintBoundary(
          key: const Key('agent-capture'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: app.theme,
            locale: app.locale,
            supportedLocales: app.supportedLocales,
            localizationsDelegates: app.localizationsDelegates,
            home: Scaffold(
              body: Row(
                children: [
                  const Expanded(child: Center(child: Text('Studio'))),
                  SizedBox(width: 520, child: panel),
                ],
              ),
            ),
          ),
        ),
      );
      await _frames(t, 12);
      final list = t.widget<ScrollView>(find.byKey(const Key('agent-thread')));
      list.controller!.jumpTo(0);
      await _frames(t, 12);
      await _capture(t, 'answered-${dark ? 'dark' : 'light'}');
      await t.tap(find.byKey(const Key('agent-history-toggle')));
      await t.pump();
      await _frames(t, 12);
      expect(
        t.getRect(find.byKey(const Key('agent-history'))).right,
        t.getRect(find.byKey(const Key('agent-panel'))).left,
      );
      await _capture(t, 'history-${dark ? 'dark' : 'light'}');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(t.takeException(), isNull);
    });
  }
}
