import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_activity.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_contract.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_fixture.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_panel.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_parts.dart';
import 'package:nai_launcher/presentation/widgets/navigation/window_chrome_layout.dart';
import 'agent_test_harness.dart' show pumpAgent;

AgentTurn _turn(int i, {int lines = 1}) => AgentTurn(
  id: 't$i',
  user: AgentUserMessage(text: 'Q$i', at: DateTime(2026, 10, 19, 12)),
  reply: AgentReply(
    blocks: [AgentTextBlock(List.filled(lines, 'answer $i').join('\n\n'))],
  ),
);

AgentViewData _view(
  List<AgentTurn> thread,
  int revision, {
  String text = '',
  bool hasEarlierHistory = false,
  bool hide = false,
  AgentRunStatus status = AgentRunStatus.idle,
}) {
  final d = AgentFixture.view(AgentScene.chat);
  return AgentViewData(
    now: d.now,
    workspace: d.workspace,
    chat: d.chat,
    workspaces: d.workspaces,
    chats: d.chats,
    composer: AgentComposerData(
      text: text,
      canSend: text.isNotEmpty,
      pending: const [],
    ),
    thread: thread,
    concealReplies: hide,
    hasEarlierHistory: hasEarlierHistory,
    status: status,
    shelf: d.shelf,
    memory: d.memory,
    usage: d.usage,
    models: d.models,
    thinking: d.thinking,
    permission: d.permission,
    mentions: d.mentions,
    skills: d.skills,
    revision: revision,
  );
}

Future<void> _pump(
  WidgetTester tester,
  AgentViewData data, {
  Future<bool> Function()? onLoadEarlier,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(420, 700);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: GeistTheme.light,
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: WindowChromeScope(
          child: AgentPanel(
            data: data,
            actions: AgentFixture.actions(onLoadEarlierHistory: onLoadEarlier),
            initialTab: AgentTab.chat,
          ),
        ),
      ),
    ),
  );
  // A lazy list learns its full extent over a few frames.
  for (var i = 0; i < 6; i++) {
    await tester.pump();
  }
}

ScrollPosition _position(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(
        of: find.byKey(const Key('agent-thread')),
        matching: find.byType(Scrollable),
      ),
    )
    .position;

void main() {
  testWidgets(
    'A24 concealed replies reveal one turn, leaving the other out of the tree',
    (tester) async {
      await _pump(tester, _view([_turn(1), _turn(2)], 1, hide: true));
      expect(find.text('查看内容'), findsNWidgets(2));
      expect(find.textContaining('answer', findRichText: true), findsNothing);
      await tester.tap(find.text('查看内容').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('answer 1', findRichText: true), findsNothing);
      expect(find.textContaining('answer 2', findRichText: true), findsWidgets);
      await tester.tap(find.text('重新隐藏'));
      await tester.pumpAndSettle();
      expect(find.textContaining('answer', findRichText: true), findsNothing);
    },
  );

  testWidgets('scrolling up loads a page without moving the reading anchor', (
    tester,
  ) async {
    final recent = [for (var i = 48; i < 72; i++) _turn(i, lines: 3)];
    var requested = 0;
    Future<bool> load() async {
      requested++;
      return true;
    }

    await _pump(
      tester,
      _view(recent, 1, hasEarlierHistory: true),
      onLoadEarlier: load,
    );
    final thread = find.byKey(const Key('agent-thread'));
    _position(tester).jumpTo(_position(tester).minScrollExtent + 90);
    await tester.pump();
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(thread),
        scrollDelta: const Offset(0, -80),
      ),
    );
    await tester.pump();
    expect(requested, 0);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(thread),
        scrollDelta: const Offset(0, -30),
      ),
    );
    await tester.pump();
    expect(requested, 1);
    final anchor = find.text('Q48');
    final before = tester.getTopLeft(anchor);
    final held = _position(tester).pixels;
    final loaded = [
      for (var i = 24; i < 48; i++) _turn(i, lines: i % 5 + 1),
      ...recent,
    ];
    await _pump(
      tester,
      _view(loaded, 1, hasEarlierHistory: true),
      onLoadEarlier: load,
    );
    expect(_position(tester).pixels, held);
    expect(tester.getTopLeft(anchor), before);
    expect(_position(tester).minScrollExtent, lessThan(held - 500));
    await tester.tap(find.byKey(const Key('agent-history-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('agent-history')),
        matching: find.text('加载更早记录'),
      ),
    );
    await tester.pump();
    expect(requested, 2);
    await _pump(
      tester,
      _view([
        for (var i = 0; i < 24; i++) _turn(i, lines: i % 4 + 1),
        ...loaded,
      ], 1),
    );
    expect(_position(tester).pixels, held);
    expect(tester.getTopLeft(anchor), before);
    expect(find.text('加载更早记录'), findsNothing);
  });

  testWidgets(
    'finishing a long run keeps the viewport while reading above the bottom',
    (tester) async {
      final earlier = [for (var i = 0; i < 7; i++) _turn(i, lines: 7)];
      AgentTurn last({required bool live}) => AgentTurn(
        id: 't7',
        user: AgentUserMessage(text: 'running question', at: DateTime(2026)),
        reply: AgentReply(
          live: live,
          canRegenerate: !live,
          blocks: [
            AgentStepsBlock([
              for (var i = 0; i < 20; i++)
                AgentStep(
                  id: 'step$i',
                  tool: 'write',
                  status: AgentStepStatus.done,
                ),
            ]),
          ],
        ),
      );
      await _pump(
        tester,
        _view(
          [...earlier, last(live: true)],
          1,
          status: AgentRunStatus.working,
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final more = find.byKey(const Key('agent-steps-more'));
      await tester.ensureVisible(more);
      await tester.pump();
      expect(more.hitTestable(), findsOneWidget);
      await tester.tap(more);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('agent-step-step0')), findsOneWidget);
      expect(find.text('收起早先步骤'), findsOneWidget);
      await tester.tap(more);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('agent-step-step0')), findsNothing);
      await tester.tap(more);
      await tester.pump(const Duration(milliseconds: 300));
      _position(tester).jumpTo(_position(tester).maxScrollExtent - 80);
      await tester.pump();
      final held = _position(tester).pixels;
      expect(find.byKey(const Key('agent-jump-latest')), findsOneWidget);
      await _pump(tester, _view([...earlier, last(live: false)], 2));
      await tester.pumpAndSettle();
      expect(_position(tester).pixels, held);
      expect(find.byKey(const Key('agent-fold-0')), findsNothing);
      await tester.tap(find.byKey(const Key('agent-jump-latest')));
      await tester.pumpAndSettle();
      expect(_position(tester).pixels, _position(tester).maxScrollExtent);
      expect(find.byKey(const Key('agent-fold-0')), findsOneWidget);
    },
  );

  for (final variant in ['multi-stage', 'open lookup', 'near bottom']) {
    testWidgets('completion keeps the same paragraph on screen ($variant)', (
      tester,
    ) async {
      AgentAppear.reset();
      final lines = [for (var i = 0; i < 35; i++) 'Reading paragraph $i'];
      final lookup = variant == 'open lookup';
      final multi = variant == 'multi-stage';
      final table = find.byKey(const Key('agent-step-tags-q'));
      final latest = find.byKey(const Key('agent-jump-latest'));

      Future<void> render(int revision, {bool live = true}) async {
        final turn = AgentTurn(
          id: 'current',
          renderKey: revision,
          user: AgentUserMessage(text: 'Question', at: DateTime(2026)),
          reply: AgentReply(
            live: live,
            canRegenerate: !live,
            summary: live
                ? null
                : const AgentTurnSummary(took: Duration(seconds: 42)),
            blocks: [
              if (multi) ...[
                const AgentTextBlock('First I will check the files.'),
                const AgentStepsBlock([
                  AgentStep(
                    id: 'cmd',
                    tool: 'bash',
                    status: AgentStepStatus.done,
                  ),
                ]),
              ],
              if (lookup)
                const AgentStepsBlock(
                  [
                    AgentStep(
                      id: 'q',
                      tool: 'tag_query',
                      status: AgentStepStatus.done,
                      tags: [AgentTagHit(tag: 'cloud')],
                    ),
                  ],
                  codeMode: AgentCodeMode(
                    id: 'lookup',
                    source: 'lookup()',
                    status: AgentStepStatus.done,
                  ),
                ),
              if (revision > 0) AgentTextBlock(lines.join('\n\n')),
            ],
          ),
        );
        await _pump(
          tester,
          _view(
            [turn],
            revision,
            status: live ? AgentRunStatus.working : AgentRunStatus.idle,
          ),
        );
      }

      if (lookup) {
        await render(0);
        await tester.tap(find.byKey(const ValueKey('agent-code-lookup')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(table, findsOneWidget);
      }
      await render(1);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      final position = _position(tester);
      final gap = variant == 'near bottom' ? 12.0 : 320.0;
      if (position.extentAfter > gap) {
        position.jumpTo(position.maxScrollExtent);
        await tester.pump();
      }
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(find.byKey(const Key('agent-thread'))),
          scrollDelta: Offset(0, -gap),
        ),
      );
      await tester.pump();
      expect(latest, findsOneWidget);
      final paragraph = find.text(lines[21], findRichText: true);
      final before = tester.getTopLeft(paragraph);
      final viewport = tester.getRect(find.byKey(const Key('agent-thread')));
      expect(viewport.contains(before), isTrue);
      expect(before.dy, lessThan(tester.getTopLeft(latest).dy));
      final held = position.pixels;
      final tableTop = lookup ? tester.getTopLeft(table) : null;

      await render(2, live: false);
      for (final ms in [0, 16, 60, 120, 300]) {
        await tester.pump(Duration(milliseconds: ms));
        expect(tester.getTopLeft(paragraph), before);
        expect(position.pixels, held);
        if (lookup) expect(tester.getTopLeft(table), tableTop);
      }
      expect(latest, findsOneWidget);
      if (multi) {
        expect(find.byKey(const Key('agent-turn-elapsed')), findsNothing);
      }
      await tester.tap(latest);
      await tester.pumpAndSettle();
      expect(position.extentAfter, closeTo(0, .5));
      expect(latest, findsNothing);
      if (multi) {
        expect(find.byKey(const Key('agent-turn-elapsed')), findsOneWidget);
      }
      if (lookup) {
        expect(table, findsOneWidget);
        expect(
          tester.getTopLeft(table).dy,
          greaterThan(tester.getTopLeft(paragraph).dy),
        );
      }
    });
  }

  testWidgets(
    'a newly streamed tool keeps its details after the entrance fade',
    (t) async {
      AgentAppear.reset();
      Future<void> draw(int rev) => pumpAgent(
        t,
        animate: true,
        data: _view(
          [
            AgentTurn(
              id: 'stream',
              user: AgentUserMessage(text: 'Q', at: DateTime(2026)),
              reply: AgentReply(
                live: true,
                blocks: [
                  const AgentTextBlock('Start'),
                  if (rev > 0)
                    const AgentStepsBlock(
                      [
                        AgentStep(
                          id: 'file',
                          tool: 'read',
                          status: AgentStepStatus.running,
                          arguments: 'input.txt',
                        ),
                      ],
                      codeMode: AgentCodeMode(
                        id: 'batch',
                        source: 'read()',
                        status: AgentStepStatus.running,
                      ),
                    ),
                ],
              ),
            ),
          ],
          rev,
          status: AgentRunStatus.working,
        ),
      );
      await draw(0);
      await t.pump();
      await draw(1);
      await t.pump(const Duration(milliseconds: 180));
      final head = find.byKey(const Key('agent-code-batch'));
      final row = find.byKey(const Key('agent-step-file'));
      await t.tap(row);
      await t.pump();
      final original = t.element(head);
      await t.pump(const Duration(milliseconds: 300));
      expect(t.element(head), same(original));
      expect(find.text('input.txt'), findsOneWidget);
    },
  );

  for (final mode in ['following', 'reading', 'short', 'last chunk']) {
    testWidgets('stable painted position across tools and completion ($mode)', (
      t,
    ) async {
      AgentAppear.reset();
      const frame = Duration(milliseconds: 16);
      const done = AgentStepStatus.done;
      final tool = AgentStepsBlock(
        [
          for (var i = 0; i < 5; i++)
            AgentStep(id: 'call-$i', tool: 'studio_context', status: done),
        ],
        codeMode: const AgentCodeMode(
          id: 'batch',
          source: 'run()',
          status: done,
        ),
      );
      final marker = find.text('before tools', findRichText: true);
      final line = find.text('answer line 1', findRichText: true);
      final completed = find.byKey(const Key('agent-turn-elapsed'));
      double top(Finder f) => t.getTopLeft(f).dy;
      var revision = 0;
      Future<void> update(int lines, {bool live = true}) async {
        final turn = AgentTurn(
          id: 'stream',
          renderKey: ++revision,
          user: AgentUserMessage(text: 'check', at: DateTime(2026)),
          reply: AgentReply(
            live: live,
            canRegenerate: !live,
            summary: live
                ? null
                : const AgentTurnSummary(took: Duration(seconds: 10)),
            blocks: [
              AgentTextBlock(List.filled(28, 'earlier reply').join('\n\n')),
              const AgentTextBlock('before tools'),
              tool,
              if (lines > 0)
                AgentTextBlock(
                  [
                    for (var i = 1; i <= lines; i++) 'answer line $i',
                  ].join('\n\n'),
                ),
            ],
          ),
        );
        await pumpAgent(
          t,
          animate: true,
          height: 660,
          data: _view(
            [turn],
            revision,
            status: live ? AgentRunStatus.working : AgentRunStatus.idle,
          ),
        );
      }

      await update(0);
      for (var i = 0; i < 5; i++) {
        await t.pump(frame);
      }
      final pos = _position(t);
      if (mode == 'reading') {
        await t.sendEventToBinding(
          PointerScrollEvent(
            position: t.getCenter(find.byKey(const Key('agent-thread'))),
            scrollDelta: const Offset(0, -8),
          ),
        );
        await t.pump();
        expect(pos.extentAfter, closeTo(8, .5));
      }
      final y = top(marker);
      await update(1);
      for (var i = 0; i < 15; i++) {
        expect(
          top(marker),
          closeTo(y, .5),
          reason: 'preview to first line, frame $i',
        );
        await t.pump(frame);
      }
      if (mode == 'reading') {
        await update(1, live: false);
        await t.pumpAndSettle();
        expect(top(marker), closeTo(y, .5));
        expect(pos.extentAfter, closeTo(8, .5));
        expect(completed, findsNothing);
        return;
      }
      if (mode != 'short') {
        await update(20);
        for (var i = 0; i < 14; i++) {
          await t.pump(frame);
        }
        final before = top(line);
        await update(21);
        expect(top(line), closeTo(before, .5));
        await t.pump(frame);
        expect(top(line), lessThan(before));
        expect(top(line), greaterThan(before - 14));
        if (mode == 'following') {
          for (var i = 0; i < 14; i++) {
            await t.pump(frame);
          }
        }
      }
      final held = top(line);
      await update(
        mode == 'short'
            ? 1
            : mode == 'last chunk'
            ? 22
            : 21,
        live: false,
      );
      expect(completed, findsOneWidget);
      expect(top(line), closeTo(held, .5), reason: 'first completed frame');
      var previous = held;
      for (var i = 0; i < 18; i++) {
        await t.pump(frame);
        final current = top(line);
        expect(
          current,
          lessThanOrEqualTo(previous + .5),
          reason: 'no reversal at frame $i',
        );
        if (mode == 'following') expect(current, closeTo(held, .5));
        previous = current;
        expect(pos.extentAfter, closeTo(0, .5));
      }
      expect(
        find.byKey(const Key('agent-regenerate')).hitTestable(),
        findsOneWidget,
      );
    });
  }

  testWidgets('first message sits at the top, not the bottom', (tester) async {
    await _pump(tester, _view([_turn(1)], 1));
    final list = tester.getRect(find.byKey(const Key('agent-thread')));
    final q = tester.getRect(find.text('Q1'));
    expect(q.top - list.top, lessThan(60));
    expect(find.byKey(const Key('agent-jump-latest')), findsNothing);
  });

  testWidgets('follows new content at bottom; scrolling up stops following '
      'and shows the jump button, which returns and resumes following', (
    tester,
  ) async {
    final turns = [for (var i = 0; i < 6; i++) _turn(i, lines: 6)];
    await _pump(tester, _view(turns, 1));
    var pos = _position(tester);
    expect(pos.maxScrollExtent, greaterThan(0));
    expect(pos.pixels, pos.maxScrollExtent, reason: 'opens at the latest');

    await _pump(tester, _view([...turns, _turn(6, lines: 6)], 2));
    pos = _position(tester);
    expect(pos.pixels, pos.maxScrollExtent, reason: 'follows while at bottom');

    await tester.drag(
      find.byKey(const Key('agent-thread')),
      const Offset(0, 400),
    );
    await tester.pump();
    expect(find.byKey(const Key('agent-jump-latest')), findsOneWidget);
    final held = _position(tester).pixels;

    await _pump(tester, _view([...turns, _turn(6, lines: 6), _turn(7)], 3));
    pos = _position(tester);
    expect(pos.pixels, held, reason: 'no auto-follow after scrolling up');
    expect(pos.pixels, lessThan(pos.maxScrollExtent));

    await tester.tap(find.byKey(const Key('agent-jump-latest')));
    await tester.pumpAndSettle();
    pos = _position(tester);
    expect(pos.pixels, pos.maxScrollExtent);
    expect(find.byKey(const Key('agent-jump-latest')), findsNothing);

    await _pump(
      tester,
      _view([...turns, _turn(6, lines: 6), _turn(7), _turn(8, lines: 8)], 4),
    );
    pos = _position(tester);
    expect(pos.pixels, pos.maxScrollExtent, reason: 'following resumed');
  });

  testWidgets(
    'typing keeps the reading position; sending returns to latest and resumes following',
    (tester) async {
      final turns = [for (var i = 0; i < 6; i++) _turn(i, lines: 6)];
      await _pump(tester, _view(turns, 1, text: 'message'));
      final thread = find.byKey(const Key('agent-thread'));
      final input = find.byKey(const Key('agent-input'));
      await tester.drag(thread, const Offset(0, 400));
      await tester.pumpAndSettle();
      final held = _position(tester).pixels;
      expect(held, lessThan(_position(tester).maxScrollExtent));

      await tester.tap(input);
      await tester.pump();
      expect(
        _position(tester).pixels,
        held,
        reason: 'focus alone keeps the reading position',
      );
      const composing = TextEditingValue(
        text: 'ni',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      );
      tester.testTextInput.updateEditingValue(composing);
      await tester.pumpAndSettle();
      expect(
        _position(tester).pixels,
        held,
        reason: 'typing keeps the reading position',
      );
      expect(tester.widget<TextField>(input).controller!.value, composing);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        _position(tester).pixels,
        held,
        reason: 'IME candidate confirmation is not a send',
      );
      tester.testTextInput.updateEditingValue(
        composing.copyWith(composing: TextRange.empty),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(_position(tester).pixels, held, reason: 'a newline is not a send');

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_position(tester).pixels, _position(tester).maxScrollExtent);
      expect(find.byKey(const Key('agent-jump-latest')), findsNothing);

      await _pump(tester, _view([...turns, _turn(6, lines: 8)], 2, text: 'ni'));
      expect(
        _position(tester).pixels,
        _position(tester).maxScrollExtent,
        reason: 'new content follows after sending',
      );

      await tester.drag(thread, const Offset(0, 400));
      await tester.pumpAndSettle();
      final reading = _position(tester).pixels;
      tester.testTextInput.updateEditingValue(
        composing.copyWith(selection: const TextSelection.collapsed(offset: 1)),
      );
      await tester.pumpAndSettle();
      expect(
        _position(tester).pixels,
        reading,
        reason: 'selection alone does not jump',
      );

      await tester.enterText(input, 'pasted text\nsecond line');
      await tester.pumpAndSettle();
      expect(
        _position(tester).pixels,
        reading,
        reason: 'pasting does not jump either',
      );
      await tester.tap(find.byKey(const Key('agent-send')));
      await tester.pumpAndSettle();
      expect(_position(tester).pixels, _position(tester).maxScrollExtent);

      await tester.drag(thread, const Offset(0, 400));
      await tester.pumpAndSettle();
      final beforeEmptySend = _position(tester).pixels;
      await _pump(tester, _view([...turns, _turn(6, lines: 8)], 2));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        _position(tester).pixels,
        beforeEmptySend,
        reason: 'an empty composer cannot send or jump',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('thinking block collapses to one line and expands', (
    tester,
  ) async {
    const thinking = AgentThinkingBlock('先读当前草稿，再对照规则。');
    await _pump(
      tester,
      _view([
        AgentTurn(
          id: 't',
          user: AgentUserMessage(text: 'Q', at: DateTime(2026, 10, 19)),
          reply: const AgentReply(blocks: [thinking, AgentTextBlock('answer')]),
        ),
      ], 1),
    );
    expect(find.textContaining('已思考', findRichText: true), findsOneWidget);
    expect(find.textContaining('13 字', findRichText: true), findsOneWidget);
    expect(find.byKey(const Key('agent-thinking-text')), findsNothing);
    await tester.tap(find.byKey(const Key('agent-thinking')));
    await tester.pump();
    expect(find.byKey(const Key('agent-thinking-text')), findsOneWidget);
    expect(find.text(thinking.text), findsOneWidget);
  });

  test('step durations under a second show milliseconds', () {
    expect(agentDuration(const Duration(milliseconds: 8)), '8ms');
    expect(agentDuration(const Duration(milliseconds: 508)), '508ms');
    expect(agentDuration(const Duration(milliseconds: 6172)), '6.2s');
    expect(agentDuration(const Duration(seconds: 64)), '1m 04s');
  });

  for (final state in AgentDiffState.values) {
    testWidgets('diff header status sits at the right edge ($state)', (
      tester,
    ) async {
      await _pump(
        tester,
        _view([
          AgentTurn(
            id: 't',
            user: AgentUserMessage(text: 'Q', at: DateTime(2026, 10, 19)),
            reply: AgentReply(
              blocks: [
                AgentDiffBlock(
                  AgentPromptDiff(
                    id: 'd',
                    field: AgentPromptField.prompt,
                    segments: const [AgentDiffSegment('a, b')],
                    state: state,
                  ),
                ),
              ],
            ),
          ),
        ], 1),
      );
      final diff = tester.getRect(find.byKey(const Key('agent-diff-d')));
      final trailing = state == AgentDiffState.applied
          ? find.byKey(const Key('agent-diff-undo-d'))
          : find.text(state == AgentDiffState.undone ? '已撤销' : '已写入');
      expect(tester.getRect(trailing).right, closeTo(diff.right, 1));
    });
  }

  testWidgets('params card and change summary: rows, undo, undo all', (
    tester,
  ) async {
    final calls = <(String, Object?)>[];
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 700);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: GeistTheme.light,
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: WindowChromeScope(
            child: AgentPanel(
              data: _view([
                AgentTurn(
                  id: 't',
                  user: AgentUserMessage(text: 'Q', at: DateTime(2026, 10, 20)),
                  reply: const AgentReply(
                    blocks: [
                      AgentChangeSummaryBlock(
                        id: 'all',
                        ids: ['d', 'p'],
                        added: 3,
                        removed: 1,
                      ),
                      AgentDiffBlock(
                        AgentPromptDiff(
                          id: 'd',
                          field: AgentPromptField.prompt,
                          segments: [
                            AgentDiffSegment('a', AgentDiffKind.added),
                          ],
                        ),
                      ),
                      AgentParamBlock(
                        id: 'p',
                        changes: [
                          AgentParamChange(
                            AgentParam.steps,
                            AgentParamValue.text('28'),
                            AgentParamValue.text('32'),
                          ),
                          AgentParamChange(
                            AgentParam.seed,
                            AgentParamValue.word(AgentParamWord.random),
                            AgentParamValue.text('1814808702'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ], 1),
              actions: AgentFixture.actions(
                record: (name, [arg]) => calls.add((name, arg)),
              ),
              initialTab: AgentTab.chat,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('本次改动 · 2 处'), findsOneWidget);
    expect(find.text('生图参数'), findsOneWidget);
    expect(find.text('2 项'), findsOneWidget);
    final steps = find.byKey(const Key('agent-param-p-steps'));
    expect(
      find.descendant(of: steps, matching: find.text('步数')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('agent-param-p-seed')),
        matching: find.textContaining('随机'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('agent-diff-undo-p')));
    await tester.pump();
    expect(calls.last, ('undoDiff', 'p'));
    await tester.tap(find.byKey(const Key('agent-diff-undo-all')));
    await tester.pump();
    expect(calls.last.$1, 'undoDiffs');
    expect(calls.last.$2, ['d', 'p']);
    expect(find.text('全部撤销'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('unnamed character diffs are titled 角色 N', (tester) async {
    AgentDiffBlock block(String id, AgentPromptField field, int index) =>
        AgentDiffBlock(
          AgentPromptDiff(
            id: id,
            field: field,
            label: '',
            characterIndex: index,
            segments: const [AgentDiffSegment('girl', AgentDiffKind.added)],
          ),
        );
    await _pump(
      tester,
      _view([
        AgentTurn(
          id: 't',
          user: AgentUserMessage(text: 'Q', at: DateTime(2026, 10, 20)),
          reply: AgentReply(
            blocks: [
              block('c0', AgentPromptField.character, 0),
              block('n1', AgentPromptField.characterNegative, 1),
            ],
          ),
        ),
      ], 1),
    );
    expect(find.text('角色 1'), findsOneWidget);
    expect(find.text('角色 2 · 角色负面'), findsOneWidget);
  });

  testWidgets('position card: free-coordinate board, legend lists only moves', (
    tester,
  ) async {
    await _pump(
      tester,
      _view([
        AgentTurn(
          id: 't',
          user: AgentUserMessage(text: 'Q', at: DateTime(2026, 10, 19)),
          reply: const AgentReply(
            blocks: [
              AgentPositionBlock(
                id: 'p',
                customBefore: false,
                customAfter: true,
                aspect: 832 / 1216,
                marks: [
                  AgentPositionMark(
                    index: 0,
                    name: 'Alice',
                    before: Offset(.1, .1),
                    after: Offset(.7, .5),
                  ),
                  AgentPositionMark(
                    index: 1,
                    name: 'Bob',
                    after: Offset(.1, .9),
                  ),
                  AgentPositionMark(
                    index: 2,
                    name: 'Cat',
                    before: Offset(.5, .1),
                    after: Offset(.5, .1),
                  ),
                  AgentPositionMark(
                    index: 3,
                    name: 'Dan',
                    before: Offset(.4, .4),
                    after: Offset(.45, .42),
                  ),
                ],
              ),
            ],
          ),
        ),
      ], 1),
    );
    final card = find.byKey(const Key('agent-position-p'));
    expect(card, findsOneWidget);
    final board = tester.getRect(
      find.byKey(const Key('agent-position-board-p')),
    );
    expect(board.height, closeTo(150, .5));
    expect(board.width, closeTo(150 * 832 / 1216, .5));
    // 圆点按坐标落在板子上（不再吸附到格子）。
    final alice = tester.getCenter(
      find.byKey(const Key('agent-position-dot-0')),
    );
    expect(alice.dx, closeTo(board.left + board.width * .7, 1));
    expect(alice.dy, closeTo(board.top + board.height * .5, 1));
    // 没动的角色也画在板上，但图例只列动过的，其余合成一行。
    expect(find.byKey(const Key('agent-position-dot-2')), findsOneWidget);
    expect(find.byKey(const Key('agent-position-legend-2')), findsNothing);
    for (final t in [
      '角色位置',
      'AI 选择 → 自定义',
      '已调整',
      'Alice',
      '左上',
      '右中',
      'Bob',
      '未定位',
      '左下',
      'Dan',
      '正中 · 微调', // 同一方位里小幅移动
      '其余 1 人位置未变',
    ]) {
      expect(
        find.descendant(of: card, matching: find.text(t)),
        findsOneWidget,
        reason: t,
      );
    }
    for (final t in ['B3', 'D3', 'A5', 'C1']) {
      expect(find.text(t), findsNothing, reason: '不再显示 5×5 格名');
    }
    expect(
      tester.getRect(find.text('已调整')).right,
      closeTo(tester.getRect(card).right, 1),
    );
  });

  testWidgets('position card with 22 characters keeps every dot readable', (
    tester,
  ) async {
    await _pump(
      tester,
      _view([
        AgentTurn(
          id: 't',
          user: AgentUserMessage(text: 'Q', at: DateTime(2026, 10, 20)),
          reply: AgentReply(
            blocks: [
              AgentPositionBlock(
                id: 'p',
                customBefore: true,
                customAfter: true,
                aspect: 1,
                marks: [
                  for (var i = 0; i < 22; i++)
                    () {
                      // 前两个挤在同一点，其余按行排开；只有 0 号移动过。
                      final at = i < 2
                          ? const Offset(.5, .5)
                          : Offset((i % 5 + .5) / 5, (i ~/ 5 + .5) / 5);
                      return AgentPositionMark(
                        index: i,
                        before: i == 0 ? const Offset(.9, .9) : at,
                        after: at,
                      );
                    }(),
                ],
              ),
            ],
          ),
        ),
      ], 1),
    );
    final board = tester.getRect(
      find.byKey(const Key('agent-position-board-p')),
    );
    expect(board.width, closeTo(180, .5), reason: '人多时板子放大');
    final dots = [
      for (var i = 0; i < 22; i++)
        tester.getRect(find.byKey(Key('agent-position-dot-$i'))),
    ];
    expect(dots.first.width, 13, reason: '人多时圆点缩小');
    for (final d in dots) {
      expect(board.inflate(.5).contains(d.topLeft), isTrue);
      expect(board.inflate(.5).contains(d.bottomRight), isTrue);
    }
    // 重合的两个圆点被推开，编号不叠在一起。
    expect(
      (dots[0].center - dots[1].center).distance,
      greaterThanOrEqualTo(13),
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('agent-position-board-p')),
        matching: find.text('22'),
      ),
      findsOneWidget,
    );
    // 图例只有一行变化 + 一行汇总，不会拉成 22 行。
    expect(find.byKey(const Key('agent-position-legend-0')), findsOneWidget);
    expect(find.byKey(const Key('agent-position-legend-5')), findsNothing);
    expect(find.text('其余 21 人位置未变'), findsOneWidget);
  });

  testWidgets('position card under AI choice skips the board', (tester) async {
    await _pump(
      tester,
      _view([
        AgentTurn(
          id: 't',
          user: AgentUserMessage(text: 'Q', at: DateTime(2026, 10, 19)),
          reply: const AgentReply(
            blocks: [
              AgentPositionBlock(
                id: 'p',
                customBefore: true,
                customAfter: false,
                marks: [
                  AgentPositionMark(
                    index: 0,
                    name: 'Alice',
                    before: Offset(.5, .5),
                    after: Offset(.5, .5),
                  ),
                ],
              ),
            ],
          ),
        ),
      ], 1),
    );
    expect(find.text('自定义 → AI 选择'), findsOneWidget);
    expect(find.text('当前为 AI 选择，坐标不生效，由模型自行安排位置。'), findsOneWidget);
    expect(find.byKey(const Key('agent-position-board-p')), findsNothing);
  });

  testWidgets(
    'B6·10.1: expanded live thinking auto-follows bottom, detaches on wheel-up, and re-attaches at bottom',
    (tester) async {
      String lines(int count) => [
        for (var i = 1; i <= count; i++)
          'Step $i: analyzing reasoning chain carefully for layout and logic.',
      ].join('\n\n');

      AgentViewData liveView(int count, int rev) => _view(
        [
          AgentTurn(
            id: 't-think',
            user: AgentUserMessage(text: 'Think', at: DateTime(2026, 12, 8)),
            reply: AgentReply(
              live: true,
              blocks: [AgentThinkingBlock(lines(count), live: true)],
            ),
          ),
        ],
        rev,
        status: AgentRunStatus.working,
      );

      await _pump(tester, liveView(30, 1));
      await tester.tap(find.byKey(const Key('agent-thinking')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();

      final scrollFinder = find.byKey(const Key('agent-thinking-scroll'));
      expect(scrollFinder, findsOneWidget);
      final scroll = tester
          .widget<SingleChildScrollView>(scrollFinder)
          .controller!;
      expect(scroll.position.maxScrollExtent, greaterThan(100));
      expect(scroll.offset, closeTo(scroll.position.maxScrollExtent, 1.0));

      // Streaming more thinking text continues sticking to the bottom
      await _pump(tester, liveView(45, 2));
      await tester.pump();
      final maxAfterGrow = scroll.position.maxScrollExtent;
      expect(scroll.offset, closeTo(maxAfterGrow, 1.0));

      // Scrolling up via mouse wheel detaches auto-follow
      final center = tester.getCenter(scrollFinder);
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: center,
          scrollDelta: const Offset(0, -180),
        ),
      );
      await tester.pump();
      final offsetAfterWheelUp = scroll.offset;
      expect(offsetAfterWheelUp, lessThan(maxAfterGrow - 50));

      // More thinking arrives -> stays detached at user's reading position
      await _pump(tester, liveView(60, 3));
      await tester.pump();
      expect(scroll.offset, closeTo(offsetAfterWheelUp, 1.0));

      // Scrolling back to bottom re-attaches auto-follow
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
      await _pump(tester, liveView(75, 4));
      await tester.pump();
      expect(scroll.offset, closeTo(scroll.position.maxScrollExtent, 1.0));
    },
  );
}
