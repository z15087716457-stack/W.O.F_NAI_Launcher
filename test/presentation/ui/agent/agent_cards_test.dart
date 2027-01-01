import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_activity.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_contract.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_fixture.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_parts.dart';
import 'package:nai_launcher/presentation/ui/agent/agent_thread.dart';

import 'agent_test_harness.dart';
import '../../../helpers/studio_capture_fonts.dart';

final _at = DateTime(2026, 10, 20, 15);

AgentViewData _view(
  List<AgentBlock> blocks, {
  AgentTurnSummary? summary,
  bool live = false,
  int attachments = 2,
  String userText = 'Q',
  ({int attempt, int limit, int? waitId})? retryProgress,
  bool regenerate = true,
}) {
  final b = AgentFixture.view(AgentScene.compose);
  return AgentViewData(
    now: b.now,
    workspace: b.workspace,
    chat: b.chat,
    workspaces: b.workspaces,
    chats: b.chats,
    composer: b.composer,
    thread: [
      AgentTurn(
        id: 't1',
        user: AgentUserMessage(
          text: userText,
          at: _at,
          entryId: 'e1',
          images: [
            for (var i = 1; i <= attachments; i++)
              AgentFixture.img(
                't1/user/$i',
                source: AgentImageSource.attachment,
              ),
          ],
        ),
        reply: AgentReply(
          blocks: blocks,
          live: live,
          canRegenerate: regenerate && !live,
          summary: summary,
        ),
      ),
    ],
    shelf: b.shelf,
    memory: b.memory,
    usage: b.usage,
    models: b.models,
    thinking: b.thinking,
    permission: b.permission,
    mentions: b.mentions,
    skills: b.skills,
    status: live ? AgentRunStatus.working : AgentRunStatus.idle,
    retryProgress: retryProgress,
  );
}

AgentStep _read(String id, {AgentStepStatus status = AgentStepStatus.done}) =>
    AgentStep(
      id: id,
      tool: 'image_read',
      status: status,
      subject: id,
      duration: const Duration(milliseconds: 50),
      at: _at,
      arguments: '{"image_id": "$id"}',
      images: [AgentFixture.img('img-$id', source: AgentImageSource.tool)],
    );

String _plain(List<AgentDiffSegment?> w) => w.map((s) => s?.text ?? '…').join();

void main() {
  setUpAll(loadStudioCaptureFonts);
  setUp(AgentAppear.reset);
  testWidgets(
    'elapsed and stage summaries align to the reply margin, with no empty icon slot',
    (t) async {
      final stage = AgentStepsBlock(
        [
          for (var i = 0; i < 9; i++)
            AgentStep(
              id: 'edit$i',
              tool: 'edit',
              editedFileKey: 'src/file${i % 7}.dart',
              status: AgentStepStatus.done,
            ),
          for (var i = 0; i < 22; i++)
            AgentStep(
              id: 'cmd$i',
              tool: 'bash',
              status: AgentStepStatus.done,
              arguments: 'shell $i',
            ),
          const AgentStep(
            id: 'edit-unknown',
            tool: 'write',
            status: AgentStepStatus.done,
            subject: 'a shortened label',
          ),
        ],
        codeMode: const AgentCodeMode(
          id: 'pass',
          status: AgentStepStatus.done,
          source: 'sample',
        ),
      );
      final blocks = <AgentBlock>[
        const AgentTextBlock('先检查改动。'),
        stage,
        const AgentTextBlock('正在复核结果。'),
        const AgentStepsBlock([
          AgentStep(
            id: 'last',
            tool: 'powershell',
            status: AgentStepStatus.done,
          ),
        ]),
        const AgentTextBlock('最终回复。'),
        const AgentDiffBlock(
          AgentPromptDiff(
            id: 'result',
            field: AgentPromptField.prompt,
            segments: [AgentDiffSegment('a', AgentDiffKind.added)],
          ),
        ),
      ];
      final text = find.text('已编辑 7 个文件  ·  已运行 22 条命令');
      final elapsed = find.text('用时 9 分钟 37 秒');
      final chip = find.byKey(const ValueKey('agent-code-pass'));
      Future<void> draw(bool live) async {
        await pumpAgent(
          t,
          width: 320,
          height: 1080,
          data: _view(
            blocks,
            live: live,
            attachments: 0,
            summary: const AgentTurnSummary(
              took: Duration(minutes: 9, seconds: 37),
              changes: 1,
              toolCalls: 33,
            ),
          ),
        );
        await t.pump(const Duration(milliseconds: 300));
        expect(t.takeException(), isNull);
      }

      await draw(true);
      expect(text, findsOneWidget);
      final margin = t.getTopLeft(find.text('先检查改动。', findRichText: true)).dx;
      final icon = find.descendant(
        of: chip,
        matching: find.byType(AgentActivityIcon),
      );
      expect(t.getTopLeft(icon).dx, closeTo(margin, 1));
      expect(t.getTopLeft(text).dx - t.getTopRight(icon).dx, closeTo(6, 1));
      expect(t.getCenter(text).dy, closeTo(t.getCenter(icon).dy, 1));
      final line = t.renderObject<RenderParagraph>(
        find.descendant(of: text, matching: find.byType(RichText)),
      );
      Rect glyph(int start, int end) => line
          .getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: end),
          )
          .single
          .toRect();
      for (final number in RegExp(
        r'[0-9]+',
      ).allMatches(line.text.toPlainText())) {
        final left = glyph(number.start - 2, number.start - 1);
        final count = glyph(number.start, number.end);
        final right = glyph(number.end + 1, number.end + 2);
        expect(count.left - left.right, greaterThan(0));
        expect(count.left - left.right, closeTo(right.left - count.right, .1));
      }
      expect(elapsed, findsNothing);
      await draw(false);
      expect(elapsed, findsOneWidget);
      expect(t.getTopLeft(elapsed).dx, closeTo(margin, 1));
      expect(
        t.getTopLeft(elapsed).dx,
        closeTo(t.getTopLeft(find.text('最终回复。', findRichText: true)).dx, 1),
      );
      expect(text, findsNothing);
      expect(find.text('先检查改动。'), findsNothing);
      expect(find.text('最终回复。', findRichText: true), findsOneWidget);
      expect(find.byKey(const Key('agent-diff-result')), findsOneWidget);
      expect(find.textContaining('用时'), findsOneWidget);
      expect(find.text('改动 1 处'), findsOneWidget);
      await t.tap(elapsed);
      await t.pump();
      expect(text, findsOneWidget);
      expect(find.text('已运行 1 条命令'), findsOneWidget);
      expect(
        t.getTopLeft(find.text('已运行 1 条命令')).dx,
        closeTo(t.getTopLeft(text).dx, 1),
      );
      expect(t.getTopLeft(elapsed).dx, closeTo(margin, 1));
      await t.tap(chip);
      await t.pump();
      expect(find.byKey(const ValueKey('commands-cmd0')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('commands-cmd0')));
      await t.pump();
      expect(find.text('shell 21'), findsOneWidget);
      await t.tap(elapsed);
      await t.pump();
      expect(text, findsNothing);
      expect(find.byKey(const Key('agent-diff-result')), findsOneWidget);
    },
  );

  testWidgets(
    'a single stage opens its details directly and preserves a manual inspection',
    (t) async {
      const steps = AgentStepsBlock([
        AgentStep(
          id: 'one',
          tool: 'bash',
          status: AgentStepStatus.done,
          arguments: 'sample',
        ),
      ]);
      await pumpAgent(
        t,
        data: _view(
          [steps, const AgentTextBlock('完成。')],
          attachments: 0,
          summary: const AgentTurnSummary(took: Duration(seconds: 43)),
        ),
      );
      expect(find.text('用时 43 秒'), findsOneWidget);
      expect(find.textContaining('用时'), findsOneWidget);
      await t.tap(find.text('用时 43 秒'));
      await t.pump();
      expect(find.byKey(const Key('agent-step-one')), findsOneWidget);
      await t.tap(find.byKey(const Key('agent-step-one')));
      await t.pump();
      expect(find.text('sample'), findsOneWidget);
      final sampleTop = t.getTopLeft(find.text('sample'));
      await pumpAgent(
        t,
        data: _view(
          [
            steps,
            const AgentTextBlock('过渡。'),
            const AgentStepsBlock([
              AgentStep(
                id: 'two',
                tool: 'powershell',
                status: AgentStepStatus.done,
              ),
            ]),
            const AgentTextBlock('完成。'),
          ],
          attachments: 0,
          summary: const AgentTurnSummary(took: Duration(seconds: 58)),
        ),
      );
      expect(find.text('sample'), findsOneWidget);
      expect(find.text('用时 58 秒'), findsOneWidget);
      expect(t.getTopLeft(find.text('sample')), sampleTop);
    },
  );

  testWidgets(
    'one elapsed row restores replies, commands and tool previews in order',
    (t) async {
      const summary = AgentTurnSummary(took: Duration(minutes: 6, seconds: 6));
      final blocks = <AgentBlock>[
        const AgentTextBlock('先检查设置。'),
        const AgentStepsBlock([
          AgentStep(id: 'cmd', tool: 'bash', status: AgentStepStatus.done),
        ]),
        const AgentTextBlock('核对标签。'),
        const AgentStepsBlock([
          AgentStep(
            id: 'tag',
            tool: 'tag_query',
            status: AgentStepStatus.done,
            tags: [AgentTagHit(tag: 'ocean')],
          ),
        ]),
        const AgentTextBlock('再对照参考图。'),
        AgentStepsBlock([_read('a'), _read('b')]),
        const AgentTextBlock('检查完成。'),
      ];
      final elapsed = find.text('用时 6 分钟 6 秒');
      final finalText = find.text('检查完成。', findRichText: true);
      final stages = [
        find.text('先检查设置。', findRichText: true),
        find.text('已运行 1 条命令'),
        find.text('核对标签。', findRichText: true),
        find.byKey(const Key('agent-tag-tag-ocean')),
        find.text('再对照参考图。', findRichText: true),
        find.byKey(const Key('agent-step-images-a')),
      ];
      Future<void> draw(bool live) => pumpAgent(
        t,
        width: 320,
        height: 1130,
        data: _view(blocks, attachments: 0, live: live, summary: summary),
      );
      void checkOrder() {
        expect(find.text('查看过程'), findsNothing);
        var top = 0.0;
        for (final item in [...stages, finalText]) {
          expect(item, findsOneWidget);
          final y = t.getTopLeft(item).dy;
          expect(y, greaterThan(top));
          top = y;
        }
      }

      await draw(true);
      expect(elapsed, findsNothing);
      checkOrder();
      await draw(false);
      for (var i = 0; i < 2; i++) {
        expect(elapsed, findsOneWidget);
        expect(finalText, findsOneWidget);
        for (final item in stages) {
          expect(item, findsNothing);
        }
        await t.tap(elapsed);
        await t.pumpAndSettle();
        checkOrder();
        expect(
          t.getTopLeft(elapsed).dy,
          lessThan(t.getTopLeft(stages.first).dy),
        );
        final photos = find.text('已查看 2 张图片');
        await t.tap(photos);
        await t.pumpAndSettle();
        expect(stages.last, findsNothing);
        expect(finalText, findsOneWidget);
        await t.tap(photos);
        await t.pumpAndSettle();
        checkOrder();
        await t.tap(elapsed);
        await t.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'unmeasured batches name their actual calls and expose source-only scripts',
    (t) async {
      await pumpAgent(
        t,
        width: 320,
        data: _view([
          AgentStepsBlock([
            for (var i = 0; i < 3; i++)
              AgentStep(
                id: 'd$i',
                tool: 'studio_context',
                status: AgentStepStatus.done,
              ),
          ]),
          const AgentTextBlock('接着读文件。'),
          AgentStepsBlock(
            [
              for (var i = 0; i < 2; i++)
                AgentStep(
                  id: 'f$i',
                  tool: 'read',
                  status: AgentStepStatus.done,
                ),
            ],
            codeMode: const AgentCodeMode(
              id: 'files',
              source: '',
              status: AgentStepStatus.done,
            ),
          ),
          const AgentTextBlock('最后核对脚本。'),
          const AgentStepsBlock(
            [],
            codeMode: AgentCodeMode(
              id: 'source',
              source: 'return 1',
              status: AgentStepStatus.done,
            ),
          ),
          const AgentTextBlock('核对完毕。'),
        ], attachments: 0),
      );
      expect(find.text('查看过程'), findsNothing);
      expect(find.text('查看脚本'), findsOneWidget);
      for (final (label, id) in [
        ('读取草稿 · 3 次调用', 'd2'),
        ('读文件 · 2 次调用', 'f1'),
      ]) {
        final head = find.text(label);
        await t.tap(head);
        await t.pumpAndSettle();
        expect(head, findsOneWidget);
        expect(find.byKey(Key('agent-step-$id')), findsOneWidget);
        await t.tap(head);
        await t.pumpAndSettle();
      }
      await t.tap(find.text('查看脚本'));
      await t.pumpAndSettle();
      expect(find.byType(AgentCodeBlock), findsOneWidget);
    },
  );

  testWidgets('keep standalone answers and failed image reads visible', (
    t,
  ) async {
    for (final failed in [true, false]) {
      await pumpAgent(
        t,
        data: _view(
          [
            const AgentTextBlock('检查一下。'),
            if (failed) ...[
              const AgentStepsBlock([
                AgentStep(
                  id: 'cmd',
                  tool: 'bash',
                  status: AgentStepStatus.done,
                ),
              ]),
              AgentStepsBlock([
                _read('failed', status: AgentStepStatus.failed),
              ]),
            ] else
              const AgentStepsBlock([
                AgentStep(
                  id: 'answer',
                  tool: 'tag_query',
                  status: AgentStepStatus.done,
                  tags: [AgentTagHit(tag: 'ocean')],
                ),
              ]),
            const AgentTextBlock('结果。'),
          ],
          attachments: 0,
          summary: const AgentTurnSummary(took: Duration(seconds: 8)),
        ),
      );
      expect(find.byKey(const Key('agent-turn-elapsed')), findsNothing);
      expect(
        find.byKey(
          Key(failed ? 'agent-step-failed' : 'agent-tag-answer-ocean'),
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets(
    'a direct draft read between scripts stays in the same failed timeline',
    (t) async {
      const done = AgentStepStatus.done;
      const blocks = <AgentBlock>[
        AgentThinkingBlock('读草稿'),
        AgentStepsBlock(
          [],
          codeMode: AgentCodeMode(id: 'a', source: 'first()', status: done),
        ),
        AgentThinkingBlock('看提示词'),
        AgentStepsBlock(
          [],
          codeMode: AgentCodeMode(id: 'b', source: 'second()', status: done),
        ),
        AgentThinkingBlock('核对提示词组'),
        AgentStepsBlock([
          AgentStep(
            id: 'draft',
            tool: 'studio_context',
            subject: 'summary',
            status: done,
            result: 'draft result',
          ),
        ]),
        AgentStepsBlock(
          [
            AgentStep(id: 'one', tool: 'prompt_set', status: done),
            AgentStep(id: 'two', tool: 'studio_context', status: done),
            AgentStep(id: 'three', tool: 'prompt_set', status: done),
          ],
          codeMode: AgentCodeMode(
            id: 'last',
            source: 'last()',
            status: AgentStepStatus.failed,
            errorText: 'script error',
          ),
        ),
      ];
      for (final live in [true, false]) {
        await pumpAgent(
          t,
          width: 320,
          height: 1080,
          data: _view(
            blocks,
            live: live,
            attachments: 0,
            summary: const AgentTurnSummary(took: Duration(seconds: 32)),
          ),
        );
        final head = find.text('调用失败');
        expect(head, findsOneWidget);
        expect(find.byKey(const Key('agent-code-a')), findsOneWidget);
        expect(find.byKey(const Key('agent-code-last')), findsNothing);
        expect(find.text('查看脚本'), findsNothing);
        expect(find.byType(AgentThinking), findsNothing);
        expect(find.byType(AgentStepRow), findsNothing);
        expect(
          find.textContaining('summary', findRichText: true),
          findsNothing,
        );
        expect(
          find.byKey(const Key('agent-step-three')).hitTestable(),
          findsOneWidget,
        );
        await t.tap(head);
        await t.pump();
        expect(find.text('查看脚本'), findsNWidgets(3));
        expect(find.byType(AgentThinking), findsNWidgets(3));
        expect(find.text('script error'), findsOneWidget);
        final rows = [
          for (final key in [
            'code-source-a',
            'code-source-b',
            'step-draft',
            'step-one',
            'step-two',
            'step-three',
            'code-source-last',
          ])
            t.getTopLeft(find.byKey(Key('agent-$key'))).dy,
        ];
        expect(rows, orderedEquals(rows.toList()..sort()));
        // The expanded detail survives closing the parent and switching
        // from the live reply to its completed history.
        if (live) {
          await t.tap(find.byKey(const Key('agent-step-draft')));
          await t.pump();
        }
        expect(find.text('draft result'), findsOneWidget);
        await t.tap(head);
        await t.pump();
        expect(find.text('draft result'), findsNothing);
      }
    },
  );

  testWidgets(
    'real replies split runs and whitespace keeps both tool orders together',
    (t) async {
      const done = AgentStepStatus.done;
      AgentStepsBlock draft(String id) => AgentStepsBlock([
        AgentStep(id: id, tool: 'studio_context', status: done),
      ]);
      AgentStepsBlock script(String id) => AgentStepsBlock([
        AgentStep(id: '$id/read', tool: 'read', status: done),
      ], codeMode: AgentCodeMode(id: id, source: 'read()', status: done));
      final blocks = [
        draft('first'),
        const AgentTextBlock('  \n '),
        const AgentThinkingBlock('先核对'),
        script('one'),
        const AgentTextBlock('核对完毕。'),
        script('two'),
        draft('middle'),
        const AgentTextBlock('再看一遍。'),
        draft('third'),
        script('three'),
        const AgentTextBlock('最终回复。'),
      ];
      final head = find.text('读取草稿  ·  读文件');
      final middle = find.text('读文件  ·  读取草稿');
      final answer = find.text('最终回复。', findRichText: true);
      Future<void> draw(bool live) => pumpAgent(
        t,
        width: 320,
        height: 970,
        data: _view(
          blocks,
          live: live,
          attachments: 0,
          summary: const AgentTurnSummary(took: Duration(seconds: 44)),
        ),
      );
      void checkStages() {
        expect(head, findsNWidgets(2));
        expect(middle, findsOneWidget);
        final order = [
          head.at(0),
          find.text('核对完毕。', findRichText: true),
          middle,
          find.text('再看一遍。', findRichText: true),
          head.at(1),
          answer,
        ].map((f) => t.getTopLeft(f).dy).toList();
        expect(order, orderedEquals(order.toList()..sort()));
      }

      await draw(true);
      checkStages();
      await draw(false);
      expect(head, findsNothing);
      expect(middle, findsNothing);
      expect(answer, findsOneWidget);
      await t.tap(find.text('用时 44 秒'));
      await t.pumpAndSettle();
      checkStages();
      await t.tap(middle);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('agent-step-two/read')), findsOneWidget);
      expect(find.byKey(const Key('agent-step-middle')), findsOneWidget);
      expect(find.text('查看脚本'), findsOneWidget);
    },
  );

  testWidgets('multiple native batches group on either side of a result card', (
    t,
  ) async {
    const done = AgentStepStatus.done;
    await pumpAgent(
      t,
      data: _view(
        const [
          AgentStepsBlock([
            AgentStep(id: 'before', tool: 'studio_context', status: done),
          ]),
          AgentThinkingBlock('先核对'),
          AgentStepsBlock([
            AgentStep(id: 'edit', tool: 'prompt_update', status: done),
          ]),
          AgentDiffBlock(
            AgentPromptDiff(
              id: 'keep',
              field: AgentPromptField.prompt,
              segments: [AgentDiffSegment('sea', AgentDiffKind.added)],
            ),
          ),
          AgentStepsBlock([AgentStep(id: 'after', tool: 'read', status: done)]),
          AgentStepsBlock(
            [],
            codeMode: AgentCodeMode(
              id: 'script',
              status: done,
              source: 'verify()',
            ),
          ),
          AgentTextBlock('已核对。'),
        ],
        attachments: 0,
        summary: const AgentTurnSummary(took: Duration(seconds: 8)),
      ),
    );
    final before = find.byKey(const Key('agent-code-before'));
    final card = find.byKey(const Key('agent-diff-keep'));
    final after = find.byKey(const Key('agent-code-after'));
    expect(t.getTopLeft(before).dy, lessThan(t.getTopLeft(card).dy));
    expect(t.getTopLeft(card).dy, lessThan(t.getTopLeft(after).dy));
    expect(find.byType(AgentThinking), findsNothing);
    expect(find.text('查看脚本'), findsNothing);
    await t.tap(before);
    await t.pump();
    expect(find.byType(AgentThinking), findsOneWidget);
    expect(card, findsOneWidget);
    expect(find.text('查看脚本'), findsNothing);
  });

  testWidgets('no success rollup for errors or incomplete history', (t) async {
    for (final failure in [true, false]) {
      await pumpAgent(
        t,
        data: _view(
          [
            AgentStepsBlock(
              const [],
              codeMode: AgentCodeMode(
                id: 'partial',
                status: failure ? AgentStepStatus.failed : AgentStepStatus.done,
                source: '',
                incomplete: !failure,
              ),
            ),
            const AgentTextBlock('还有一项没有完成。'),
          ],
          attachments: 0,
          summary: const AgentTurnSummary(took: Duration(minutes: 2)),
        ),
      );
      expect(find.byKey(const Key('agent-turn-elapsed')), findsNothing);
      expect(find.text('用时 2 分钟'), findsNothing);
      if (failure) expect(find.text('调用失败'), findsOneWidget);
    }
  });

  testWidgets(
    'Wiki pairings follow only matching co-occurrence evidence in this turn',
    (t) async {
      await pumpAgent(
        t,
        width: 320,
        height: 1150,
        data: _view([
          const AgentStepsBlock([
            AgentStep(
              id: 'w',
              tool: 'wiki_query',
              status: AgentStepStatus.done,
              lookup: AgentLookup(total: 2),
              tags: [
                AgentTagHit(tag: 'sun glitter', summary: '水面波光'),
                AgentTagHit(tag: 'train', summary: '列车'),
              ],
            ),
            AgentStep(
              id: 'links',
              tool: 'tag_related',
              status: AgentStepStatus.done,
              lookup: AgentLookup(total: 2),
              tags: [
                AgentTagHit(tag: 'ripples', sources: ['sun_glitter']),
                AgentTagHit(tag: 'clouds', sources: ['sky']),
              ],
            ),
          ]),
        ], attachments: 0),
      );
      expect(find.text('搭配建议'), findsOneWidget);
      await t.tap(find.text('搭配建议'));
      await t.pump();
      expect(find.byKey(const Key('agent-tag-w-ripples')), findsOneWidget);
      expect(find.byKey(const Key('agent-tag-w-clouds')), findsNothing);
      await t.tap(find.text('搭配建议'));
      await t.pump();
      expect(find.byKey(const Key('agent-tag-w-ripples')), findsNothing);
    },
  );

  testWidgets(
    'mixed scripts nest only their adjacent shell calls and preserve details',
    (t) async {
      await pumpAgent(
        t,
        width: 320,
        height: 1100,
        data: _view([
          const AgentStepsBlock(
            [
              AgentStep(
                id: 'ctx',
                tool: 'studio_context',
                status: AgentStepStatus.done,
              ),
              AgentStep(
                id: 'c1',
                tool: 'bash',
                status: AgentStepStatus.done,
                arguments: 'cmd1',
              ),
              AgentStep(
                id: 'c2',
                tool: 'powershell',
                status: AgentStepStatus.done,
                arguments: 'cmd2',
              ),
              AgentStep(
                id: 'after',
                tool: 'read',
                status: AgentStepStatus.done,
              ),
            ],
            codeMode: AgentCodeMode(
              id: 'mixed',
              source: '',
              status: AgentStepStatus.done,
            ),
          ),
        ], attachments: 0),
      );
      expect(find.text('已运行 4 条命令'), findsNothing);
      await t.tap(find.byKey(const ValueKey('agent-code-mixed')));
      await t.pump();
      expect(find.text('已运行 2 条命令'), findsOneWidget);
      await t.tap(find.text('已运行 2 条命令'));
      await t.pump();
      expect(find.text('cmd1'), findsOneWidget);
      expect(find.text('cmd2'), findsOneWidget);
      expect(find.byKey(const Key('agent-step-after')), findsOneWidget);
    },
  );

  testWidgets(
    'position comparison switches coordinates without editing the draft',
    (t) async {
      await pumpAgent(
        t,
        width: 320,
        data: _view([
          const AgentPositionBlock(
            id: 'p',
            aspect: 1.5,
            marks: [
              AgentPositionMark(
                index: 0,
                name: 'Alice',
                before: Offset(.25, .5),
                after: Offset(.75, .5),
              ),
            ],
          ),
        ], attachments: 0),
      );
      final mark = find.byKey(const Key('agent-position-dot-0'));
      final button = find.byKey(const Key('agent-compare-p'));
      final end = t.getCenter(mark);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(t.getCenter(mark).dx, lessThan(end.dx));
      await t.tap(button);
      await t.pumpAndSettle();
      expect(t.getCenter(mark), end);
    },
  );

  testWidgets(
    'read-only search is shown once, edits keep it inside the process',
    (t) async {
      int built = 0;
      final search = AgentStepsBlock(
        [
          for (final id in ['q1', 'q2'])
            AgentStep(
              id: id,
              tool: 'tag_query',
              status: AgentStepStatus.done,
              lookup: const AgentLookup(total: 1),
              tags: const [
                AgentTagHit(
                  tag: 'clear water',
                  translation: '清澈水面',
                  count: 320,
                ),
              ],
              resultBuilder: () {
                built++;
                return 'result $id';
              },
            ),
        ],
        codeMode: const AgentCodeMode(
          id: 'lookup',
          source: 'lookup()',
          status: AgentStepStatus.done,
        ),
      );
      final tag = find.byKey(const Key('agent-tag-q1-clear water'));
      final head = find.byKey(const ValueKey('agent-code-lookup'));
      await pumpAgent(
        t,
        data: _view([search, const AgentTextBlock('完成')], attachments: 0),
      );
      expect(tag, findsOneWidget);
      await t.tap(head);
      await t.pump();
      expect(built, 0, reason: 'standalone answers keep raw calls closed');
      await t.tap(find.text('查询标签'));
      await t.pump();
      expect(tag, findsOneWidget);
      expect(find.text('result q2'), findsOneWidget);
      await t.tap(find.text('查询标签'));
      await t.pump();
      await t.tap(head);
      await t.pump();
      built = 0;
      await pumpAgent(
        t,
        width: 320,
        data: _view([
          search,
          const AgentThinkingBlock('核对构图'),
          AgentStepsBlock(
            [_read('photo')],
            codeMode: const AgentCodeMode(
              id: 'photo',
              source: 'read()',
              status: AgentStepStatus.done,
            ),
          ),
          const AgentDiffBlock(
            AgentPromptDiff(
              id: 'd',
              field: AgentPromptField.prompt,
              segments: [AgentDiffSegment('clear water', AgentDiffKind.added)],
            ),
          ),
        ], attachments: 0),
      );
      expect(tag, findsNothing);
      expect(find.text('已查看 1 张图片  ·  已查标签 2 次'), findsOneWidget);
      expect(find.byKey(const Key('agent-diff-d')), findsOneWidget);
      await t.tap(head);
      await t.pump();
      expect(find.text('查看脚本'), findsNWidgets(2));
      expect(tag, findsOneWidget);
      expect(find.byKey(const Key('agent-step-images-photo')), findsOneWidget);
      expect(built, 0);
      await t.tap(
        find.descendant(
          of: find.byKey(const Key('agent-lookup-q1')),
          matching: find.text('调用详情'),
        ),
      );
      await t.pump();
      expect(find.text('result q1'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'process previews the first five hits and keeps a manually closed batch closed',
    (t) async {
      final head = find.byKey(const ValueKey('agent-code-tags'));
      final table = find.byKey(const Key('agent-step-tags-q0'));
      Future<void> draw(int queries, {bool done = false}) async {
        await pumpAgent(
          t,
          width: 320,
          height: 930,
          data: _view(
            [
              AgentStepsBlock(
                [
                  for (var i = 0; i < queries; i++)
                    AgentStep(
                      id: 'q$i',
                      tool: 'tag_query',
                      status: AgentStepStatus.done,
                      tags: [
                        for (var j = 0; j < (i == 0 ? 5 : 6); j++)
                          AgentTagHit(tag: 'cloud_${i}_$j'),
                      ],
                    ),
                  if (done)
                    const AgentStep(
                      id: 'edit',
                      tool: 'prompt_update',
                      status: AgentStepStatus.done,
                    ),
                ],
                codeMode: AgentCodeMode(
                  id: 'tags',
                  status: done ? AgentStepStatus.done : AgentStepStatus.running,
                  source: 'lookup()',
                ),
              ),
            ],
            live: !done,
            attachments: 0,
          ),
        );
      }

      await draw(30);
      expect(table, findsNothing);
      await t.tap(head);
      await t.pump();
      expect(table, findsOneWidget);
      expect(find.text('+174'), findsOneWidget);
      expect(find.byKey(const Key('agent-tag-q0-cloud_4_0')), findsOneWidget);
      expect(find.byKey(const Key('agent-tag-q0-cloud_5_0')), findsNothing);
      await t.tap(find.text('查询标签'));
      await t.pump();
      await draw(31);
      expect(table, findsNothing);
      await draw(31, done: true);
      expect(table, findsNothing);
      await t.tap(head);
      await t.pump();
      await t.tap(head);
      await t.pump();
      expect(table, findsNothing);
      await t.tap(find.text('查询标签'));
      await t.pump();
      expect(find.text('+180'), findsOneWidget);
      await t.tap(find.text('+180'));
      await t.pump();
      expect(find.text('+156'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'default previews do not pin old steps outside the process window',
    (t) async {
      Future<void> draw(int count) async {
        await pumpAgent(
          t,
          height: 1100,
          data: _view(
            [
              AgentStepsBlock(
                [
                  const AgentStep(
                    id: 'wiki',
                    tool: 'wiki_query',
                    status: AgentStepStatus.done,
                    tags: [
                      AgentTagHit(tag: 'cloud'),
                      AgentTagHit(tag: 'sky'),
                      AgentTagHit(tag: 'sun'),
                    ],
                  ),
                  for (var i = 0; i < count; i++)
                    AgentStep(
                      id: 'r$i',
                      tool: 'read',
                      status: AgentStepStatus.done,
                    ),
                ],
                codeMode: const AgentCodeMode(
                  id: 'long',
                  source: 'read()',
                  status: AgentStepStatus.running,
                ),
              ),
            ],
            live: true,
            attachments: 0,
          ),
        );
      }

      await draw(1);
      await t.tap(find.byKey(const ValueKey('agent-code-long')));
      await t.pump();
      expect(find.byKey(const Key('agent-tag-wiki-sky')), findsOneWidget);
      expect(find.byKey(const Key('agent-tag-wiki-sun')), findsNothing);
      await draw(17);
      expect(find.byKey(const Key('agent-lookup-wiki')), findsNothing);
      await t.tap(find.text('还有 3 步'));
      await t.pump();
      expect(find.byKey(const Key('agent-tag-wiki-sky')), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'commands use the terminal and actual calls, with stable details',
    (t) async {
      Future<void> draw(AgentStepStatus state) async {
        final live = state == AgentStepStatus.running;
        await pumpAgent(
          t,
          width: 320,
          dark: true,
          animate: live,
          data: _view(
            [
              AgentStepsBlock(
                [
                  for (final (i, tool) in [
                    'bash',
                    'powershell',
                    'bash',
                  ].indexed)
                    AgentStep(
                      id: 'cmd$i',
                      tool: tool,
                      status: i == 2 ? state : AgentStepStatus.done,
                      arguments: 'command $i',
                      duration: const Duration(milliseconds: 12),
                    ),
                ],
                codeMode: AgentCodeMode(
                  id: 'cmd',
                  status: state,
                  source: 'run()',
                  planned: const ['bash', 'bash', 'bash', 'bash'],
                ),
              ),
            ],
            live: live,
            attachments: 0,
          ),
        );
        await t.pump(const Duration(milliseconds: 380));
      }

      await draw(AgentStepStatus.running);
      expect(find.text('正在执行 3 条命令'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('agent-activity-run-running')),
        findsOneWidget,
      );
      expect(find.textContaining('12ms'), findsNothing);
      expect(find.byKey(const Key('agent-step-cmd1')), findsNothing);
      await t.tap(find.byKey(const ValueKey('agent-code-cmd')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 230));
      await t.tap(find.byKey(const Key('agent-step-cmd1')));
      await t.pump();
      await draw(AgentStepStatus.done);
      expect(find.text('已运行 3 条命令'), findsOneWidget);
      expect(find.text('command 1'), findsOneWidget);
      await draw(AgentStepStatus.failed);
      expect(find.text('调用失败'), findsOneWidget);
      expect(find.textContaining('已运行'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'CodeMode previews the stream, follows real calls, folds and reopens history',
    (t) async {
      Future<void> render({
        bool writing = false,
        bool done = false,
        bool failed = false,
        List<AgentStep> steps = const [],
        List<String> plan = const ['read', 'read'],
      }) async {
        final code = AgentCodeMode(
          id: 'x',
          source: 'await tools.read({});',
          writing: writing,
          identified: 1,
          status: failed
              ? AgentStepStatus.failed
              : done
              ? AgentStepStatus.done
              : AgentStepStatus.running,
          planned: done || failed ? const [] : plan,
        );
        await pumpAgent(
          t,
          width: 320,
          data: _view([
            const AgentThinkingBlock('先检查文件'),
            AgentStepsBlock(steps, codeMode: code),
          ], live: !failed && !done),
        );
        await t.pump();
        expect(t.takeException(), isNull);
      }

      final key = find.byKey(const ValueKey('agent-code-x'));
      const read = AgentStep(
        id: 'r',
        tool: 'read',
        status: AgentStepStatus.done,
        arguments: 'arg',
      );
      await render(writing: true);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(key, findsOneWidget);
      expect(t.widget<Semantics>(key).properties.label, '已编排 1 个工具');
      expect(find.textContaining('CodeMode'), findsNothing);
      expect(find.byType(AgentCodeBlock), findsNothing);
      await render();
      expect(find.text('正在执行'), findsOneWidget);
      expect(find.byType(AgentStepRow), findsNothing);
      await render(
        steps: const [
          read,
          AgentStep(id: 'other', tool: 'bash', status: AgentStepStatus.running),
        ],
      );
      expect(find.textContaining('待执行'), findsNothing);
      expect(find.byKey(const Key('agent-step-r')), findsOneWidget);
      expect(find.text('正在执行 1 条命令'), findsOneWidget);
      await render(done: true, steps: const [read]);
      expect(find.text('查看过程'), findsNothing);
      expect(find.byType(AgentStepRow), findsNothing);
      expect(find.text('读文件'), findsOneWidget);
      expect(find.text('arg'), findsNothing);
      await t.tap(key);
      await t.pump();
      expect(find.text('读文件'), findsOneWidget);
      expect(find.text('arg'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('agent-code-source-x')));
      await t.pump();
      expect(find.byType(AgentCodeBlock), findsOneWidget);
      await render(
        failed: true,
        steps: const [
          AgentStep(id: 'bad', tool: 'read', status: AgentStepStatus.failed),
        ],
      );
      expect(find.byKey(const Key('agent-step-bad')), findsOneWidget);
    },
  );

  testWidgets(
    'recent calls stay mounted between execution, thought and the next script',
    (t) async {
      final head = find.byKey(const ValueKey('agent-code-first'));
      final first = find.byKey(const Key('agent-step-r0'));
      final last = find.byKey(const Key('agent-step-r5'));
      const next = AgentStepsBlock(
        [],
        codeMode: AgentCodeMode(
          id: 'next',
          source: 'next()',
          status: AgentStepStatus.running,
          writing: true,
          identified: 1,
          planned: ['tag_query'],
        ),
      );
      Future<void> render({
        bool running = false,
        List<AgentBlock> rest = const [],
        bool live = true,
      }) async {
        final state = running ? AgentStepStatus.running : AgentStepStatus.done;
        await pumpAgent(
          t,
          width: 320,
          animate: true,
          data: _view(
            [
              AgentStepsBlock(
                [
                  for (var i = 0; i < 6; i++)
                    AgentStep(
                      id: 'r$i',
                      tool: 'read',
                      status: i == 5 ? state : AgentStepStatus.done,
                      arguments: 'input $i',
                    ),
                ],
                codeMode: AgentCodeMode(
                  id: 'first',
                  source: 'read()',
                  status: state,
                ),
              ),
              ...rest,
            ],
            live: live,
            attachments: 0,
          ),
        );
        await t.pump(const Duration(milliseconds: 40));
      }

      await render(running: true);
      await t.pump(const Duration(milliseconds: 600));
      final row = t.element(last);
      final before = t.getRect(last);
      void expectPreview() {
        expect(t.element(last), same(row));
        expect(t.getRect(last), before);
        expect(first, findsNothing);
        expect(find.text('查看脚本'), findsNothing);
        expect(find.text('input 5'), findsNothing);
        expect(find.byKey(const Key('agent-live-slogan')), findsNothing);
      }

      await render();
      expectPreview();
      await render(rest: const [AgentThinkingBlock('核对文件', live: true)]);
      expectPreview();
      expect(find.text('思考中 · 4 字'), findsOneWidget);
      await render(rest: const [AgentThinkingBlock('核对文件'), next]);
      expectPreview();
      expect(t.widget<Semantics>(head).properties.label, '已编排 1 个工具');
      await t.tap(head);
      await t.pump();
      await t.pump(const Duration(milliseconds: 250));
      expect(first, findsOneWidget);
      expect(find.text('查看脚本'), findsNWidgets(2));
      await t.tap(head);
      await t.pump();
      expect(first, findsNothing);
      await t.tap(last);
      await t.pump();
      await t.pump(const Duration(milliseconds: 250));
      expect(find.text('input 5'), findsOneWidget);
      await t.tap(head);
      await t.pump();
      await render(rest: const [AgentTextBlock('完成。')]);
      expect(last, findsNothing);
      await render(rest: const [AgentTextBlock('完成。')], live: false);
      await t.pumpAndSettle();
      expect(last, findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'opening +N keeps the first image in place and jump-to-latest resumes following',
    (t) async {
      await pumpAgent(
        t,
        width: 320,
        height: 650,
        data: _view([
          AgentTextBlock(List.filled(7, '这是调整后的建议。').join('\n')),
        ], attachments: 16),
      );
      await t.pumpAndSettle();
      final first = find.byKey(const ValueKey('t1/user/1'));
      final before = t.getTopLeft(first);
      final jump = find.byKey(const Key('agent-jump-latest'));
      expect(jump, findsNothing);
      await t.tap(find.text('+14'));
      await t.pumpAndSettle();
      expect(first.hitTestable(), findsOneWidget);
      expect(t.getTopLeft(first), before);
      await t.tap(jump);
      await t.pumpAndSettle();
      expect(jump, findsNothing);
      expect(
        find.byKey(const Key('agent-regenerate')).hitTestable(),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'opening and closing a long CodeMode timeline preserves its header',
    (t) async {
      final steps = [
        for (var i = 0; i < 12; i++)
          AgentStep(id: 'read$i', tool: 'read', status: AgentStepStatus.done),
      ];
      final code = AgentStepsBlock(
        steps,
        codeMode: const AgentCodeMode(
          id: 'cm',
          status: AgentStepStatus.done,
          source: 'for (...) {...}',
        ),
      );
      await pumpAgent(
        t,
        width: 320,
        height: 650,
        animate: true,
        data: _view([
          code,
          AgentTextBlock(List.filled(9, '这是调整后的建议。').join('\n')),
        ], attachments: 0),
      );
      await t.pumpAndSettle();
      final head = find.byKey(const ValueKey('agent-code-cm'));
      final top = t.getTopLeft(head);
      await t.tap(head);
      await t.pumpAndSettle();
      expect(t.getTopLeft(head), top);
      expect(head.hitTestable(), findsOneWidget);
      expect(find.byKey(const Key('agent-jump-latest')), findsOneWidget);
      await t.tap(head);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('agent-jump-latest')), findsNothing);
    },
  );

  testWidgets(
    'a later long answer cannot scroll a manually opened detail away',
    (t) async {
      Future<void> render(bool live) async {
        await pumpAgent(
          t,
          width: 320,
          height: 650,
          data: _view(
            [
              AgentStepsBlock(
                const [
                  AgentStep(
                    id: 'r',
                    tool: 'read',
                    status: AgentStepStatus.done,
                    arguments: 'args',
                  ),
                ],
                codeMode: AgentCodeMode(
                  id: 'cm',
                  source: 'await tools.read({});',
                  status: live ? AgentStepStatus.running : AgentStepStatus.done,
                ),
              ),
              if (!live) AgentTextBlock(List.filled(30, '一段长回复').join('\n')),
            ],
            attachments: 0,
            live: live,
          ),
        );
      }

      await render(true);
      final row = find.byKey(const Key('agent-step-r'));
      final jump = find.byKey(const Key('agent-jump-latest'));
      await t.tap(row);
      await t.pump();
      final top = t.getTopLeft(row);
      expect(jump, findsNothing);
      await render(false);
      await t.pumpAndSettle();
      expect(t.getTopLeft(row), top);
      expect(find.text('args').hitTestable(), findsOneWidget);
      await t.tap(jump);
      await t.pumpAndSettle();
      expect(
        find.byKey(const Key('agent-regenerate')).hitTestable(),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'no filler row before or during a reply, with thought and retry actions intact',
    (t) async {
      Future<void> draw(List<AgentBlock> blocks, {bool retry = false}) async {
        await pumpAgent(
          t,
          width: 320,
          data: _view(
            blocks,
            live: true,
            attachments: 0,
            retryProgress: retry ? (attempt: 2, limit: 5, waitId: 17) : null,
          ),
        );
      }

      await draw(const []);
      expect(find.byType(AgentWorkingLine), findsNothing);
      expect(find.byType(AgentCard), findsNothing);
      await draw(const [AgentTextBlock('正在输出的正文')]);
      await t.pump(const Duration(seconds: 4));
      expect(find.text('正在输出的正文', findRichText: true), findsOneWidget);
      expect(find.byType(AgentWorkingLine), findsNothing);
      expect(find.byKey(const Key('agent-live')), findsNothing);
      const thinking = [AgentThinkingBlock('核对🌊', live: true)];
      await draw(thinking);
      expect(find.text('思考中 · 3 字'), findsOneWidget);
      expect(find.byKey(const Key('agent-live')), findsNothing);
      await draw(thinking, retry: true);
      expect(find.byKey(const Key('agent-retry-now')), findsOneWidget);
      expect(find.text('2/5'), findsOneWidget);
      expect(find.byKey(const Key('agent-live-elapsed')), findsNothing);
    },
  );

  testWidgets(
    'collapsed timeline counts only the current thought without crossfading digits',
    (t) async {
      Future<void> draw(String text) async {
        await pumpAgent(
          t,
          width: 320,
          animate: true,
          data: _view(
            [
              const AgentThinkingBlock('之前这段不累计'),
              const AgentStepsBlock(
                [
                  AgentStep(
                    id: 'cmd',
                    tool: 'bash',
                    status: AgentStepStatus.done,
                  ),
                ],
                codeMode: AgentCodeMode(
                  id: 'cm',
                  status: AgentStepStatus.done,
                  source: '',
                ),
              ),
              AgentThinkingBlock(text, live: true),
            ],
            live: true,
            attachments: 0,
          ),
        );
        await t.pump(const Duration(milliseconds: 30));
      }

      await draw('');
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('思考中'), findsOneWidget);
      final star = find.byKey(const ValueKey('agent-activity-think-running'));
      final element = t.element(star);
      await draw('先看🌊');
      expect(find.text('思考中 · 3 字'), findsOneWidget);
      await draw('先看🌊再检查');
      expect(find.text('思考中 · 3 字'), findsNothing);
      expect(find.text('思考中 · 6 字'), findsOneWidget);
      expect(t.element(star), same(element));
      expect(find.byKey(const Key('agent-step-cmd')), findsOneWidget);
      expect(find.byKey(const Key('agent-live')), findsNothing);
      await t.tap(find.byKey(const ValueKey('agent-code-cm')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 240));
      expect(find.text('已思考 · 7 字'), findsOneWidget);
      expect(find.text('收起过程'), findsOneWidget);
      expect(find.text('思考中 · 6 字'), findsOneWidget);
      await draw('先看🌊再检查光线');
      expect(find.text('思考中 · 8 字'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('agent-code-cm')));
      await t.pump();
      expect(find.text('思考中 · 8 字'), findsOneWidget);
      expect(find.text('收起过程'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('reading position survives reasoning moving under a script', (
    t,
  ) async {
    final text = List.filled(60, '核对草稿').join('\n');
    Future<void> render(bool script) async {
      await pumpAgent(
        t,
        data: _view(
          [
            AgentThinkingBlock(text, live: !script),
            if (script)
              const AgentStepsBlock(
                [],
                codeMode: AgentCodeMode(
                  id: 'cm',
                  status: AgentStepStatus.running,
                  writing: true,
                  source: 'await tools.read({});',
                ),
              ),
          ],
          live: true,
          attachments: 0,
        ),
      );
      await t.pump();
    }

    await render(false);
    final header = find.byKey(const Key('agent-thinking'));
    await t.tap(header);
    await t.pump();
    final scroll = find.byKey(const Key('agent-thinking-scroll'));
    ScrollController controller() =>
        t.widget<SingleChildScrollView>(scroll).controller!;
    controller().jumpTo(112);
    await t.pump();
    await render(true);
    expect(scroll, findsOneWidget);
    expect(controller().offset, closeTo(112, .1));
    await t.tap(header);
    await t.pump();
    await render(false);
    expect(scroll, findsNothing);
  });

  testWidgets('opened tool details survive a moving window and completion', (
    t,
  ) async {
    Future<void> render(int count, {bool done = false}) async {
      final rows = [
        for (var i = 0; i < count; i++)
          AgentStep(
            id: 'r$i',
            tool: 'read',
            status: AgentStepStatus.done,
            arguments: 'args$i',
          ),
      ];
      await pumpAgent(
        t,
        data: _view(
          [
            AgentStepsBlock(
              rows,
              codeMode: AgentCodeMode(
                id: 'cm',
                source: 'await tools.read({});',
                status: done ? AgentStepStatus.done : AgentStepStatus.running,
              ),
            ),
          ],
          live: !done,
          attachments: 0,
        ),
      );
    }

    await render(1);
    await t.tap(find.byKey(const Key('agent-step-r0')));
    await t.pump();
    expect(find.text('args0'), findsOneWidget);
    await render(16);
    expect(find.text('args0'), findsOneWidget);
    await render(16, done: true);
    expect(find.text('args0'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('agent-code-cm')));
    await t.pump();
    expect(find.text('args0'), findsNothing);
  });

  testWidgets(
    'a stopped script and its cancelled child have distinct labels from failure',
    (t) async {
      await pumpAgent(
        t,
        data: _view([
          const AgentStepsBlock(
            [
              AgentStep(
                id: 'stopped',
                tool: 'read',
                status: AgentStepStatus.failed,
                failureCode: 'cancelled',
              ),
            ],
            codeMode: AgentCodeMode(
              id: 'cm',
              source: 'await tools.read({});',
              status: AgentStepStatus.failed,
              cancelled: true,
            ),
          ),
        ]),
      );
      expect(find.textContaining('已停止'), findsOneWidget);
      expect(find.textContaining('失败'), findsNothing);
    },
  );

  testWidgets(
    'image-only messages align right and keep the full gallery behind +N',
    (t) async {
      await pumpAgent(
        t,
        width: 320,
        height: 1020,
        data: _view(
          [const AgentTextBlock('收到')],
          attachments: 16,
          userText: '',
        ),
      );
      final user = find.byKey(const Key('agent-user-e1'));
      final thumbs = find.descendant(
        of: user,
        matching: find.byType(AgentThumb),
      );
      expect(thumbs, findsNWidgets(3));
      expect(t.getRect(thumbs.last).right, closeTo(t.getRect(user).right, 1));
      expect(t.widget<AgentThumb>(thumbs.first).group, hasLength(16));
      await t.tap(find.text('+14'));
      await t.pumpAndSettle();
      expect(thumbs, findsNWidgets(16));
      await t.tap(
        find.descendant(of: user, matching: find.byType(AgentButton)),
      );
      await t.pumpAndSettle();
      expect(find.text('+14'), findsOneWidget);
      await t.tap(thumbs.first);
      await t.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'right user bubble has a 36px gap and the last action clears the floating input',
    (t) async {
      await pumpAgent(t, width: 380, data: _view([const AgentTextBlock('回复')]));
      final bubble = find
          .ancestor(of: find.text('Q'), matching: find.byType(DecoratedBox))
          .first;
      final reply = find.byType(AgentMarkdown);
      expect(t.getRect(bubble).right, closeTo(380 - 17, 1));
      expect(t.getRect(reply).top - t.getRect(bubble).bottom, closeTo(36, 1));
      expect(find.text('你'), findsNothing);
      expect(find.byKey(const Key('agent-composer-backdrop')), findsNothing);
      await pumpAgent(
        t,
        width: 380,
        height: 600,
        animate: true,
        data: _view([AgentTextBlock(List.filled(24, '一段长文').join('\n'))]),
      );
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('agent-composer-backdrop')), findsOneWidget);
      final field = find.byKey(const Key('agent-input'));
      await t.enterText(field, '第一行\n第二行\n第三行');
      await t.pumpAndSettle();
      expect(
        t.getRect(find.byKey(const Key('agent-regenerate'))).bottom,
        lessThan(
          t.getRect(find.byKey(const Key('agent-composer-surface'))).top,
        ),
      );
    },
  );

  testWidgets('重连次数只在当前重试期间展示', (t) async {
    // Retry progress refreshes the thread independently of the composer.
    final rec = AgentRecorder();
    final actions = AgentFixture.actions(
      record: (name, [arg]) => rec.calls.add((name, arg)),
    );
    for (final dark in [false, true]) {
      for (final attempt in [1, 5, 0]) {
        rec.calls.clear();
        await pumpAgent(
          t,
          actions: actions,
          width: 320,
          height: 600,
          dark: dark,
          data: _view(
            const [],
            live: true,
            retryProgress: attempt == 0
                ? null
                : (
                    attempt: attempt,
                    limit: 5,
                    waitId: attempt == 5 ? 17 : null,
                  ),
          ),
        );
        await t.pump(const Duration(milliseconds: 350));
        if (attempt == 0) {
          expect(find.text('5/5'), findsNothing);
        } else {
          expect(find.text('$attempt/5'), findsOneWidget);
        }
        final retryNow = find.byKey(const Key('agent-retry-now'));
        expect(retryNow, attempt == 5 ? findsOneWidget : findsNothing);
        expect(t.takeException(), isNull);
        final out = Platform.environment['NAI_RETRY_CAPTURE'];
        if (out != null && attempt == 5) {
          await t.runAsync(() async {
            final boundary = t.renderObject<RenderRepaintBoundary>(
              find.byKey(const Key('agent-capture')),
            );
            final pixels = await boundary.toImage();
            final png = await pixels.toByteData(format: ui.ImageByteFormat.png);
            pixels.dispose();
            await File(
              '$out/retry-$dark.png',
            ).writeAsBytes(png!.buffer.asUint8List());
          });
        }
        if (attempt == 5) {
          await t.tap(retryNow);
          await t.pump();
          expect(rec.last('retryNow'), 17);
          await t.tap(find.byKey(const Key('agent-stop')));
          await t.pump();
          expect(rec.names, contains('stop'));
        }
      }
    }
  });

  group('提示词改动窗口', () {
    List<AgentDiffSegment> prompt(int n, Map<int, AgentDiffKind> marks) => [
      for (var i = 0; i < n; i++)
        AgentDiffSegment(
          't$i${i == n - 1 ? '' : ', '}',
          marks[i] ?? AgentDiffKind.same,
        ),
    ];

    test('改动在后半段：前面省略、前后各留 3 个', () {
      final w = agentDiffWindow(prompt(30, {20: AgentDiffKind.removed}));
      expect(w.first, isNull);
      final text = _plain(w);
      expect(text, contains('t17'));
      expect(text, contains('t23'));
      expect(text, isNot(contains('t16,')));
      expect(text, isNot(contains('t24')));
      expect(
        w.whereType<AgentDiffSegment>().any(
          (s) => s.kind == AgentDiffKind.removed,
        ),
        isTrue,
      );
    });

    test('开头和结尾都改：中间长段省略，两处都看得到', () {
      final w = agentDiffWindow(
        prompt(40, {1: AgentDiffKind.added, 37: AgentDiffKind.added}),
      );
      expect(w.where((s) => s == null), hasLength(1));
      final text = _plain(w);
      expect(text, startsWith('t0'));
      expect(text, endsWith('t39'));
    });

    test('只隔一个没改的 tag 不省略；全都没改原样返回', () {
      final w = agentDiffWindow(
        prompt(9, {1: AgentDiffKind.added, 8: AgentDiffKind.added}),
      );
      expect(w, isNot(contains(null)));
      final same = prompt(5, {});
      expect(agentDiffWindow(same), same);
    });
  });

  testWidgets('改动卡分行显示增删，展开全文仅显示写入内容', (t) async {
    final segs = [
      for (var i = 0; i < 40; i++)
        AgentDiffSegment(
          'tag$i, ',
          i == 30 ? AgentDiffKind.removed : AgentDiffKind.same,
        ),
    ];
    await pumpAgent(
      t,
      data: _view([
        AgentDiffBlock(
          AgentPromptDiff(
            id: 'd',
            field: AgentPromptField.prompt,
            segments: segs,
          ),
        ),
      ]),
    );
    expect(find.text('tag30'), findsOneWidget);
    expect(find.textContaining('tag5,'), findsNothing);
    await t.tap(find.byKey(const Key('agent-diff-more-d')));
    await t.pump();
    expect(find.textContaining('tag5,'), findsOneWidget);
    expect(find.textContaining('tag30'), findsNothing);
  });

  testWidgets('连续看图合成一组，缩略图排一起，点开组内左右切换', (t) async {
    await pumpAgent(
      t,
      data: _view([
        AgentStepsBlock([_read('a'), _read('b'), _read('c'), _read('d')]),
        const AgentTextBlock('ok'),
      ]),
    );
    expect(find.byKey(const Key('agent-read-group-a')), findsOneWidget);
    expect(find.text('查看图片 · 4 张'), findsOneWidget);
    expect(find.text('200ms'), findsNothing);
    final strip = find.byKey(const Key('agent-step-images-a'));
    expect(
      find.descendant(of: strip, matching: find.byType(AgentThumb)),
      findsNWidgets(4),
    );
    // 一行排开（不是每张一整行）。
    final ys = {
      for (final e
          in find
              .descendant(of: strip, matching: find.byType(AgentThumb))
              .evaluate())
        t.getTopLeft(find.byWidget(e.widget)).dy,
    };
    expect(ys, hasLength(1));
    await t.tap(find.byKey(const Key('agent-image-img-b')));
    await t.pump();
    expect(find.byKey(const Key('agent-zoom')), findsOneWidget);
    expect(find.text('2 / 4'), findsOneWidget);
    await t.tap(find.byKey(const Key('agent-zoom-next')));
    await t.pump();
    expect(find.text('3 / 4'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    expect(find.text('2 / 4'), findsOneWidget);
  });

  testWidgets('只看一张时和普通步骤一样；失败的单独显示不并入', (t) async {
    await pumpAgent(
      t,
      data: _view([
        AgentStepsBlock([
          _read('a'),
          _read('x', status: AgentStepStatus.failed),
          _read('b'),
        ]),
      ]),
    );
    expect(find.byKey(const Key('agent-step-a')), findsOneWidget);
    expect(find.byKey(const Key('agent-step-x')), findsOneWidget);
    expect(find.byKey(const Key('agent-step-b')), findsOneWidget);
    expect(find.textContaining('查看图片 ·'), findsNothing);
  });

  testWidgets('标签结果卡：点一下复制，默认 8 项，展开后可缩回', (t) async {
    final copied = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpAgent(
      t,
      height: 1000,
      data: _view([
        AgentStepsBlock([
          AgentStep(
            id: 'q',
            tool: 'tag_query',
            status: AgentStepStatus.done,
            at: _at,
            tags: [
              const AgentTagHit(
                tag: 'yd_(orange_maru)',
                category: AgentTagCategory.artist,
                count: 2311,
              ),
              for (var i = 0; i < 20; i++)
                AgentTagHit(tag: 'tag$i', count: 100 - i),
            ],
          ),
        ]),
      ]),
    );
    expect(find.byKey(const Key('agent-step-tags-q')), findsOneWidget);
    expect(find.byKey(const Key('agent-tag-q-tag19')), findsNothing);
    expect(find.byKey(const Key('agent-tag-q-tag6')), findsOneWidget);
    expect(find.byKey(const Key('agent-tags-more-q')), findsOneWidget);
    await t.tap(find.byKey(const Key('agent-tag-q-yd_(orange_maru)')));
    await t.pump();
    expect(copied, ['yd_(orange_maru)']);
    await t.tap(find.byKey(const Key('agent-copy-tags-q')));
    await t.pump();
    expect(copied.last.split(', '), hasLength(21));
    await t.tap(find.byKey(const Key('agent-tags-more-q')));
    await t.pump();
    expect(find.byKey(const Key('agent-tag-q-tag19')), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('agent-tags-less-q')));
    await t.pump();
    await t.tap(find.byKey(const Key('agent-tags-less-q')));
    await t.pump();
    expect(find.byKey(const Key('agent-tag-q-tag19')), findsNothing);
    expect(find.byKey(const Key('agent-tags-more-q')), findsOneWidget);
    await t.tap(find.byKey(const Key('agent-tags-more-q')));
    await t.pump();
    expect(find.byKey(const Key('agent-tag-q-tag19')), findsOneWidget);
    expect(find.byKey(const Key('agent-tags-less-q')), findsOneWidget);
  });

  testWidgets('共现结果独立于过程折叠，保留输入、相关度和单步明细', (t) async {
    await t.runAsync(loadStudioCaptureFonts);
    await pumpAgent(
      t,
      width: 320,
      data: _view([
        AgentStepsBlock([
          for (var i = 0; i < 3; i++)
            AgentStep(
              id: 'read$i',
              tool: 'studio_context',
              status: AgentStepStatus.done,
            ),
          const AgentStep(
            id: 'r',
            tool: 'tag_related',
            status: AgentStepStatus.done,
            subject: 'rain · umbrella',
            lookup: AgentLookup(total: 1),
            arguments: '{"tags":["rain","umbrella"]}',
            tags: [
              AgentTagHit(
                tag: 'raincoat',
                count: 321,
                translation: '雨衣',
                score: .234,
                support: 2,
                sources: ['rain', 'umbrella'],
              ),
            ],
          ),
        ]),
        const AgentTextBlock('完成'),
      ]),
    );
    final fold = find.byKey(const Key('agent-fold-0'));
    final hit = find.byKey(const Key('agent-tag-r-raincoat'));
    expect(fold, findsOneWidget);
    expect(hit, findsOneWidget);
    expect(find.text('rain · umbrella', findRichText: true), findsOneWidget);
    expect(find.text('tag_related', findRichText: true), findsNothing);
    await t.tap(fold);
    await t.pump();
    expect(find.byKey(const Key('agent-step-read0')), findsOneWidget);
    expect(hit, findsOneWidget);
    await t.tap(fold);
    await t.pump();
    await t.tap(find.byKey(const Key('agent-lookup-toggle-r')));
    await t.pump();
    expect(hit, findsNothing);
    await t.tap(find.byKey(const Key('agent-lookup-toggle-r')));
    await t.pump();
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(t.getCenter(hit));
    await t.pump(const Duration(milliseconds: 700));
    await t.pump(const Duration(milliseconds: 200));
    expect(
      find.textContaining('关联分 0.234', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('来自 2 个输入标签', findRichText: true),
      findsOneWidget,
    );
    await mouse.removePointer();
    await t.tap(find.byKey(const Key('agent-lookup-details-r')));
    await t.pump();
    expect(find.text('{"tags":["rain","umbrella"]}'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('普通步骤出错时显示原因，取消单独标识', (t) async {
    await t.runAsync(loadStudioCaptureFonts);
    await pumpAgent(
      t,
      width: 320,
      data: _view([
        const AgentStepsBlock([
          AgentStep(
            id: 'err',
            tool: 'prompt_update',
            status: AgentStepStatus.failed,
            failureCode: 'version_conflict',
            result: 'technical details',
          ),
          AgentStep(
            id: 'cancelled',
            tool: 'generation_run',
            status: AgentStepStatus.failed,
            failureCode: 'cancelled',
          ),
        ]),
      ]),
    );
    expect(
      find.textContaining('请求与当前状态冲突', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('已取消'), findsOneWidget);
    expect(find.text('technical details'), findsNothing);
    await t.tap(find.byKey(const Key('agent-step-err')));
    await t.pump();
    expect(find.text('technical details'), findsOneWidget);
  });

  testWidgets('批量查词合并去重、默认展示 8 项且可分批展开或缩回，保留失败明细', (t) async {
    await t.runAsync(loadStudioCaptureFonts);
    await pumpAgent(
      t,
      width: 340,
      height: 1100,
      data: _view([
        AgentStepsBlock([
          for (var i = 0; i < 34; i++)
            AgentStep(
              id: 'bulk$i',
              tool: 'tag_query',
              status: AgentStepStatus.done,
              subject: 'term$i',
              arguments: 'input$i',
              lookup: const AgentLookup(total: 2),
              tags: [
                AgentTagHit(tag: 'term$i'),
                const AgentTagHit(tag: 'shared'),
              ],
            ),
          const AgentStep(
            id: 'bad',
            tool: 'tag_query',
            status: AgentStepStatus.failed,
            subject: 'bad',
            lookup: AgentLookup(issue: AgentLookupIssue.invalid),
            result: 'validation',
          ),
        ]),
      ]),
    );
    expect(find.byKey(const Key('agent-lookup-bulk0')), findsOneWidget);
    expect(find.byKey(const Key('agent-lookup-bulk1')), findsNothing);
    expect(find.text('35 项'), findsOneWidget);
    expect(find.text('term7'), findsOneWidget);
    expect(find.text('term8'), findsNothing);
    expect(find.byKey(const Key('agent-tags-more-bulk0')), findsOneWidget);
    expect(find.byKey(const Key('agent-tags-less-bulk0')), findsNothing);
    expect(
      find.textContaining('查询参数有误 · bad', findRichText: true),
      findsOneWidget,
    );
    await t.tap(find.byKey(const Key('agent-tags-more-bulk0')));
    await t.pump();
    expect(find.text('term31'), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('agent-tags-more-bulk0')));
    await t.pump();
    await t.tap(find.byKey(const Key('agent-tags-more-bulk0')));
    await t.pump();
    expect(find.text('term33'), findsOneWidget);
    expect(find.text('shared'), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('agent-tags-less-bulk0')));
    await t.pump();
    await t.tap(find.byKey(const Key('agent-tags-less-bulk0')));
    await t.pump();
    expect(find.text('term5'), findsOneWidget);
    expect(find.text('term8'), findsNothing);
    expect(find.text('term33'), findsNothing);
    expect(find.byKey(const Key('agent-tags-more-bulk0')), findsOneWidget);
    await t.tap(find.byKey(const Key('agent-lookup-details-bulk0')));
    await t.pump();
    expect(find.byKey(const Key('agent-step-bad')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('无共现、词库未识别、未保存和无效请求分开说明', (t) async {
    await t.runAsync(loadStudioCaptureFonts);
    for (final (lookup, text) in [
      (const AgentLookup(total: 0), '没有找到关联标签'),
      (
        const AgentLookup(total: 0, missing: ['not_a_tag']),
        '未识别的标签 · not_a_tag',
      ),
      (const AgentLookup(total: 42), '未保留结果预览'),
      (const AgentLookup(issue: AgentLookupIssue.omitted), '未保留结果预览'),
      (const AgentLookup(issue: AgentLookupIssue.relatedLimit), '50'),
    ]) {
      await pumpAgent(
        t,
        data: _view([
          AgentStepsBlock([
            AgentStep(
              id: 'r',
              tool: 'tag_related',
              subject: 'input',
              lookup: lookup,
              status: lookup.issue == AgentLookupIssue.relatedLimit
                  ? AgentStepStatus.failed
                  : AgentStepStatus.done,
            ),
          ]),
        ]),
      );
      expect(find.textContaining(text, findRichText: true), findsOneWidget);
      expect(find.byKey(const Key('agent-step-tags-r')), findsNothing);
    }
  });

  for (final locale in ['zh', 'en', 'zh_TW', 'ja', 'ko']) {
    testWidgets('Wiki 摘要和语义分类在窄栏中可用 $locale', (t) async {
      await t.runAsync(loadStudioCaptureFonts);
      final summary = 'Rain falling across a street. ' * 8;
      await pumpAgent(
        t,
        locale: locale,
        width: 320,
        height: 1120,
        dark: locale != 'en',
        data: _view([
          AgentStepsBlock([
            AgentStep(
              id: 'wiki',
              tool: 'wiki_query',
              status: AgentStepStatus.done,
              subject: 'rain',
              lookup: const AgentLookup(total: 1, missing: ['unlisted']),
              tags: [AgentTagHit(tag: 'rain', summary: summary)],
            ),
            AgentStep(
              id: 'semantic',
              tool: 'studio_search',
              status: AgentStepStatus.done,
              subject: 'rain on glass',
              lookup: const AgentLookup(
                source: 'tags',
                total: 1,
                issue: AgentLookupIssue.partial,
              ),
              tags: [AgentTagHit(tag: 'water_drop_' * 18, count: 12345678)],
            ),
            const AgentStep(
              id: 'gallery',
              tool: 'studio_search',
              status: AgentStepStatus.done,
              lookup: AgentLookup(
                source: 'gallery',
                total: 1,
                documents: [(title: 'scene.png', summary: null)],
              ),
            ),
            const AgentStep(
              id: 'block',
              tool: 'studio_search',
              status: AgentStepStatus.done,
              lookup: AgentLookup(
                source: 'blocks',
                total: 1,
                documents: [(title: 'Rain', summary: 'Street after rain')],
              ),
            ),
          ]),
        ]),
      );
      expect(find.text('scene.png', findRichText: true), findsOneWidget);
      expect(find.text('Street after rain'), findsOneWidget);
      expect(find.byKey(const Key('agent-step-tags-semantic')), findsOneWidget);
      expect(t.widget<Text>(find.text(summary)).maxLines, 2);
      final toggle = find.byKey(const Key('agent-summary-wiki-0'));
      await t.tap(toggle);
      await t.pump();
      expect(t.widget<Text>(find.text(summary)).maxLines, isNull);
      await t.tap(toggle);
      await t.pump();
      expect(t.widget<Text>(find.text(summary)).maxLines, 2);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('设置改动卡：旧→新、撤销、去设置；设置页没有的项不给跳转', (t) async {
    final rec = await pumpAgent(
      t,
      data: _view([
        const AgentSettingsBlock(
          id: 's',
          changes: [
            AgentSettingChange(
              key: 'font_family',
              label: '字体',
              before: '系统默认',
              after: 'Noto Sans SC',
              anchor: (section: 'appearance', anchor: 'fontFamily'),
            ),
            AgentSettingChange(
              key: 'tag_expansion_result_limit',
              label: 'tag_expansion_result_limit',
              before: '20',
              after: '40',
            ),
          ],
        ),
      ]),
    );
    expect(find.text('应用设置'), findsOneWidget);
    expect(find.text('2 项'), findsOneWidget);
    await t.tap(find.byKey(const Key('agent-setting-go-s-font_family')));
    await t.pump();
    expect(rec.last('openSettingAt'), 'appearance#fontFamily');
    expect(
      find.byKey(const Key('agent-setting-go-s-tag_expansion_result_limit')),
      findsNothing,
    );
    await t.tap(find.byKey(const Key('agent-diff-undo-s')));
    await t.pump();
    expect(rec.last('undoDiff'), 's');
  });

  testWidgets('画廊卡：一句话 + 缩略图，最多 8 张其余「+N」；不能撤销的不给按钮', (t) async {
    await pumpAgent(
      t,
      data: _view([
        AgentGalleryBlock(
          id: 'g',
          action: AgentGalleryAction.favorite,
          count: 11,
          undoable: true,
          images: [for (var i = 0; i < 9; i++) AgentFixture.img('g$i')],
        ),
        AgentGalleryBlock(
          id: 'c',
          action: AgentGalleryAction.copy,
          count: 1,
          target: '风景',
          images: [AgentFixture.img('c0')],
        ),
      ]),
    );
    expect(find.text('已收藏 11 张'), findsOneWidget);
    expect(find.text('+3'), findsOneWidget);
    expect(find.byKey(const Key('agent-image-g8')), findsNothing);
    expect(find.byKey(const Key('agent-diff-undo-g')), findsOneWidget);
    expect(find.text('已复制 1 张到「风景」'), findsOneWidget);
    expect(find.byKey(const Key('agent-diff-undo-c')), findsNothing);
  });

  testWidgets('批量图库卡折叠文件明细，保留失败和整批撤销', (t) async {
    await t.runAsync(loadStudioCaptureFonts);
    final rec = await pumpAgent(
      t,
      width: 340,
      dark: true,
      data: _view([
        AgentGalleryBlock(
          id: 'batch',
          action: AgentGalleryAction.delete,
          count: 118,
          undoable: true,
          items: List.generate(118, (i) => 'scene-$i.png'),
          failures: const ['gallery:119 · image_conflict'],
          remaining: 1,
          images: [for (var i = 0; i < 6; i++) AgentFixture.img('batch-$i')],
        ),
      ]),
    );
    expect(find.text('已移到回收区 118 张'), findsOneWidget);
    expect(find.text('1 张失败'), findsOneWidget);
    expect(find.text('1 张未处理'), findsOneWidget);
    expect(find.text('scene-0.png'), findsNothing);
    expect(find.text('+114'), findsOneWidget);
    final destination = Platform.environment['NAI_AGENT_GALLERY_CAPTURE'];
    Future<void> capture(String name) async {
      if (destination == null) return;
      final boundary = t.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('agent-capture')),
      );
      final pixels = await boundary.toImage();
      final png = await pixels.toByteData(format: ui.ImageByteFormat.png);
      pixels.dispose();
      await File(
        '$destination/$name.png',
      ).writeAsBytes(png!.buffer.asUint8List());
    }

    await t.runAsync(() => capture('gallery-batch-collapsed'));
    await t.tap(find.text('明细'));
    await t.pump();
    expect(find.text('scene-0.png'), findsOneWidget);
    expect(find.text('gallery:119 · image_conflict'), findsOneWidget);
    await t.runAsync(() => capture('gallery-batch-expanded'));
    await t.tap(find.byKey(const Key('agent-diff-undo-batch')));
    await t.pump();
    expect(rec.last('undoDiff'), 'batch');
    expect(t.takeException(), isNull);
  });

  testWidgets('资料员嵌套查证默认合并，展开后能查看失败步骤', (t) async {
    await pumpAgent(
      t,
      data: _view(const [
        AgentStepsBlock([
          AgentStep(
            id: 'a',
            tool: 'novel_search',
            status: AgentStepStatus.done,
          ),
          AgentStep(
            id: 'b',
            tool: 'novel_read_lines',
            status: AgentStepStatus.failed,
            result: 'file_not_found',
          ),
          AgentStep(
            id: 'c',
            tool: 'novel_read_lines',
            status: AgentStepStatus.running,
          ),
        ]),
      ], live: true),
    );
    expect(find.textContaining('1 项失败', findRichText: true), findsOneWidget);
    expect(find.byKey(const Key('agent-step-b')), findsNothing);
    await t.tap(find.textContaining('工作记录', findRichText: true));
    await t.pump(const Duration(milliseconds: 260));
    final failed = find.byKey(const Key('agent-step-b'));
    expect(failed, findsOneWidget);
    await t.tap(failed);
    await t.pump();
    expect(
      find.textContaining('file_not_found', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('图库分批调用在展开过程里仍共用一行进度', (t) async {
    await pumpAgent(
      t,
      data: _view(const [
        AgentStepsBlock([
          AgentStep(
            id: 'one',
            tool: 'gallery_manage',
            status: AgentStepStatus.done,
            galleryRequested: 50,
            galleryCompleted: 50,
          ),
          AgentStep(
            id: 'two',
            tool: 'gallery_manage',
            status: AgentStepStatus.running,
            galleryRequested: 50,
          ),
        ]),
      ], live: true),
    );
    expect(
      find.textContaining('已处理 50 / 100 张', findRichText: true),
      findsOneWidget,
    );
    expect(find.byKey(const Key('agent-step-one')), findsNothing);
    await t.tap(find.textContaining('已处理 50 / 100 张', findRichText: true));
    await t.pump();
    expect(find.byKey(const Key('agent-step-one')), findsOneWidget);
    expect(find.byKey(const Key('agent-step-two')), findsOneWidget);
  });

  testWidgets('压缩分隔线：点开看摘要和原 token 数', (t) async {
    await pumpAgent(
      t,
      data: _view([
        const AgentTextBlock('前面'),
        AgentCompactionBlock(
          summary: '用户在整理画廊',
          tokensBefore: 182345,
          at: _at,
          auto: true,
        ),
        const AgentTextBlock('后面'),
      ]),
    );
    final divider = find.byType(AgentCompactionView);
    expect(
      find.ancestor(of: divider, matching: find.byType(AgentCard)),
      findsNothing,
    );
    expect(find.byType(AgentCard), findsNWidgets(2));
    expect(find.text('上下文快满了，之前的对话已自动压缩'), findsOneWidget);
    expect(find.byKey(const Key('agent-compaction-summary')), findsNothing);
    await t.tap(find.text('上下文快满了，之前的对话已自动压缩'));
    await t.pump();
    expect(find.byKey(const Key('agent-compaction-summary')), findsOneWidget);
    expect(find.text('用户在整理画廊'), findsOneWidget);
    expect(find.text('原 182k token'), findsOneWidget);
  });

  for (final width in [300.0, 420.0]) {
    for (final locale in ['zh', 'en']) {
      testWidgets('独立压缩行居中 $locale @ $width', (t) async {
        await pumpAgent(
          t,
          width: width,
          locale: locale,
          data: _view([
            const AgentTextBlock('Before'),
            AgentCompactionBlock(summary: 'Summary', auto: true, at: _at),
            const AgentTextBlock('After'),
          ]),
        );
        final divider = find.byType(AgentCompactionView);
        final label = find.descendant(of: divider, matching: find.byType(Text));
        expect(t.getCenter(label).dx, closeTo(t.getCenter(divider).dx, 1));
        expect(
          t.getRect(find.byType(AgentCard).first).bottom,
          lessThan(t.getRect(divider).top),
        );
        expect(
          t.getRect(divider).bottom,
          lessThan(t.getRect(find.byType(AgentCard).last).top),
        );
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('末尾连续压缩行放在用时栏外，不产生空回复卡', (t) async {
    final rec = await pumpAgent(
      t,
      data: _view([
        const AgentTextBlock('Completed answer'),
        AgentCompactionBlock(summary: 'First summary', at: _at),
        AgentCompactionBlock(summary: 'Second summary', at: _at),
      ], summary: const AgentTurnSummary(took: Duration(seconds: 168))),
    );
    expect(find.byType(AgentCard), findsOneWidget);
    expect(find.byType(AgentCompactionView), findsNWidgets(2));
    expect(find.text('用时 2m 48s'), findsOneWidget);
    expect(
      t.getRect(find.byType(AgentCard)).bottom,
      lessThan(t.getRect(find.byType(AgentCompactionView).first).top),
    );
    await t.tap(find.byKey(const Key('agent-regenerate')));
    await t.pump();
    expect(rec.names, contains('regenerate'));
  });

  testWidgets('复制包含压缩前后正文，压缩行末尾不追加空卡或轮播提示', (t) async {
    final copied = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final compact = AgentCompactionBlock(summary: 'Summary', at: _at);
    await pumpAgent(
      t,
      data: _view([
        const AgentTextBlock('Before'),
        compact,
        const AgentTextBlock('After'),
      ]),
    );
    final card = find.ancestor(
      of: find.byKey(const Key('agent-regenerate')),
      matching: find.byType(AgentCard),
    );
    await t.tap(find.descendant(of: card, matching: find.byTooltip('复制')));
    await t.pump();
    expect(copied, ['Before\n\nAfter']);
    await pumpAgent(
      t,
      data: _view(
        [const AgentTextBlock('Before'), compact],
        live: true,
        regenerate: false,
      ),
    );
    expect(find.byType(AgentWorkingLine), findsNothing);
    expect(find.byType(AgentCard), findsOneWidget);
    expect(
      t.getRect(find.byType(AgentCard)).bottom,
      lessThan(t.getRect(find.byType(AgentCompactionView)).top),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('一轮小结：一行淡字，没有的项不写；进行中不显示', (t) async {
    await pumpAgent(
      t,
      data: _view(
        [const AgentTextBlock('好了')],
        summary: const AgentTurnSummary(
          took: Duration(seconds: 72),
          changes: 3,
          toolCalls: 5,
        ),
      ),
    );
    final line = find.byKey(const Key('agent-turn-summary-t1'));
    expect(line, findsOneWidget);
    expect(
      find.descendant(of: line, matching: find.text('用时 1m 12s · 改动 3 处')),
      findsOneWidget,
    );
    final tip = t.widget<Tooltip>(
      find.descendant(of: line, matching: find.byType(Tooltip)),
    );
    expect(tip.message, contains('工具 5 次'));
    await pumpAgent(
      t,
      data: _view(
        [const AgentTextBlock('好了')],
        live: true,
        summary: const AgentTurnSummary(changes: 3),
      ),
    );
    expect(find.byKey(const Key('agent-turn-summary-t1')), findsNothing);
  });

  testWidgets('原地编辑历史消息：改字、去图，发送后从这句重来；取消什么都不动', (t) async {
    final rec = await pumpAgent(t, data: _view([const AgentTextBlock('答')]));
    final line = find.byKey(const Key('agent-user-e1'));
    // 悬停出现铅笔。
    final g = await t.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: t.getCenter(line));
    await t.pump();
    await t.tap(find.byKey(const Key('agent-edit-e1')));
    await t.pump();
    final box = find.byKey(const Key('agent-edit-text-e1'));
    expect(box, findsOneWidget);
    expect(find.text('发送后，这条之后的对话会被替换'), findsOneWidget);
    // 取消：不调任何操作。
    await t.tap(find.byKey(const Key('agent-edit-cancel-e1')));
    await t.pump();
    expect(box, findsNothing);
    expect(rec.names, isNot(contains('resendFrom')));
    // 双击进入编辑，Esc 也能取消。
    await t.tap(find.text('Q'));
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.text('Q'));
    await t.pump();
    expect(box, findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(box, findsNothing);
    // 改字 + 去掉一张图，Ctrl+Enter 发送。
    await t.tap(find.byKey(const Key('agent-edit-e1')));
    await t.pump();
    await t.enterText(box, '  改过的问题  ');
    await t.tap(find.byKey(const Key('agent-edit-remove-t1/user/1')));
    await t.pump();
    await t.tap(find.byKey(const Key('agent-edit-send-e1')));
    await t.pump();
    final sent = rec.last('resendFrom')! as (String, String, List<String>);
    expect(sent.$1, 'e1');
    expect(sent.$2, '改过的问题');
    expect(sent.$3, ['t1/user/2']);
    expect(box, findsNothing);
    await g.removePointer();
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('运行中不给编辑', (t) async {
    await pumpAgent(t, data: _view([const AgentTextBlock('答')], live: true));
    final g = await t.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(
      location: t.getCenter(find.byKey(const Key('agent-user-e1'))),
    );
    await t.pump();
    expect(find.byKey(const Key('agent-edit-e1')), findsNothing);
    await g.removePointer();
  });

  testWidgets('省略文字：截断时才有悬停全文', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              SizedBox(
                width: 80,
                child: AgentOverflowText(
                  'a very long label that will not fit',
                  key: Key('long'),
                ),
              ),
              SizedBox(
                width: 400,
                child: AgentOverflowText('short', key: Key('short')),
              ),
            ],
          ),
        ),
      ),
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('long')),
        matching: find.byType(Tooltip),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('short')),
        matching: find.byType(Tooltip),
      ),
      findsNothing,
    );
  });

  testWidgets('新内容进场：最后一轮新出现的一节先透明再显示；打开时已有的不动', (t) async {
    // 打开聊天：已有内容直接显示。
    final first = [const AgentTextBlock('一')];
    await pumpAgentAnimated(t, _view(first, live: true));
    Opacity? fade(String text) => t
        .widgetList<Opacity>(
          find.ancestor(of: find.text(text), matching: find.byType(Opacity)),
        )
        .firstOrNull;
    expect(fade('一')?.opacity ?? 1, 1);
    // 之后新出现一节：开始是半透明，动画结束变实。
    await pumpAgentAnimated(
      t,
      _view([...first, const AgentTextBlock('二')], live: true),
      settle: false,
    );
    await t.pump(const Duration(milliseconds: 60));
    expect(fade('二')!.opacity, lessThan(1));
    await t.pump(const Duration(milliseconds: 400));
    expect(fade('二')?.opacity ?? 1, 1);
    await t.pumpWidget(const SizedBox());
  });
}
