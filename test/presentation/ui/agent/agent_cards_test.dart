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
          text: 'Q',
          at: _at,
          entryId: 'e1',
          images: [
            AgentFixture.img('t1/user/1', source: AgentImageSource.attachment),
            AgentFixture.img('t1/user/2', source: AgentImageSource.attachment),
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

  testWidgets('改动卡默认只显示改动附近，点「展开全部」看全文', (t) async {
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
    String text() => t
        .widget<RichText>(
          find.descendant(
            of: find.byKey(const Key('agent-diff-text-d')),
            matching: find.byType(RichText),
          ),
        )
        .text
        .toPlainText();
    expect(text(), contains('tag30'));
    expect(text(), isNot(contains('tag5,')));
    await t.tap(find.byKey(const Key('agent-diff-more-d')));
    await t.pump();
    expect(text(), contains('tag5,'));
    expect(text(), contains('tag30'));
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
    expect(find.text('200ms'), findsOneWidget);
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

  testWidgets('标签结果卡：点一下复制，默认全展开且末尾可缩回 6 项', (t) async {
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
    expect(find.byKey(const Key('agent-tag-q-tag19')), findsOneWidget);
    expect(find.byKey(const Key('agent-tags-less-q')), findsOneWidget);
    expect(find.byKey(const Key('agent-tags-more-q')), findsNothing);
    await t.tap(find.byKey(const Key('agent-tag-q-yd_(orange_maru)')));
    await t.pump();
    expect(copied, ['yd_(orange_maru)']);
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

  testWidgets('批量查词合并去重、默认展示 30 项且可展开更多或缩回 6 项，保留失败明细', (t) async {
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
    expect(find.text('term29'), findsOneWidget);
    expect(find.text('term30'), findsNothing);
    expect(find.byKey(const Key('agent-tags-more-bulk0')), findsOneWidget);
    expect(find.byKey(const Key('agent-tags-less-bulk0')), findsOneWidget);
    expect(
      find.textContaining('查询参数有误 · bad', findRichText: true),
      findsOneWidget,
    );
    await t.tap(find.byKey(const Key('agent-tags-more-bulk0')));
    await t.pump();
    expect(find.text('term33'), findsOneWidget);
    expect(find.text('shared'), findsOneWidget);
    await t.tap(find.byKey(const Key('agent-tags-less-bulk0')));
    await t.pump();
    expect(find.text('term5'), findsOneWidget);
    expect(find.text('term6'), findsNothing);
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

  testWidgets('分开的回复复制仍包含压缩前后正文，运行中保留工作提示', (t) async {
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
    expect(find.byKey(const Key('agent-live-slogan')), findsOneWidget);
    expect(
      t.getRect(find.byType(AgentCard).last).top,
      greaterThan(t.getRect(find.byType(AgentCompactionView)).bottom),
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
