import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/presentation/utils/dropped_file_reader.dart';
import 'package:nai_launcher/presentation/utils/writing_attachment_reader.dart';
import 'package:nai_launcher/data/models/writing_studio/writing_studio_models.dart';
import 'package:nai_launcher/data/services/writing_studio_service.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/prompt_assistant_models.dart';
import 'package:nai_launcher/presentation/prompt_assistant/providers/prompt_assistant_config_provider.dart';
import 'package:nai_launcher/presentation/providers/writing_studio/writing_archivist_service.dart';
import 'package:nai_launcher/presentation/providers/writing_studio/writing_studio_provider.dart';

import 'package:nai_launcher/core/nai_agent/pi_host_client.dart';
import 'package:nai_launcher/presentation/providers/writing_studio/writing_tool_result.dart';

import '../../../helpers/agent_test_node.dart';
import '../../../helpers/fetch_test_server.dart';

void main() {
  const rel = '正文/01_开篇.md';
  late WritingStudioService service;
  late ProviderContainer scope;
  late _Controller ctrl;
  late WritingProjectEntry a, b;
  late Directory sandbox;
  late _Archivist archivist;

  WritingStudioState current() => scope.read(writingStudioControllerProvider);

  WritingDocumentTarget target() => (
    project: current().activeProject!,
    world: current().activeWorld,
    relativePath: current().activeDocPath!,
    expectedContent: current().activeDocSource,
  );

  Future<Map<String, dynamic>> tool(String name, Map<String, dynamic> params) =>
      ctrl.executeWriterTool(
        project: current().activeProject!,
        world: current().activeWorld,
        toolName: name,
        params: params,
        cancellation: NaiAgentCancellation(),
        onArchivistReply: (_, _) {},
      );

  Future<void> propose() async {
    final result = await tool('novel_write_file', {
      'path': '资料/../$rel',
      'content': 'revised-A',
    });
    expect(result['status'], 'pending_diff_approval');
    expect(current().proposals.single.relativePath, rel);
  }

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('writing_controller_');
    service = WritingStudioService(dataRoot: sandbox);
    Future<WritingProjectEntry> make(String name) async =>
        (await service.createProject(
          name: name,
          kind: WritingProjectKind.singleBook,
        )).copyWith(
          archivistEnabled: false,
          writerProviderId: 'test',
          writerModelId: 'mock',
        );
    a = await make('A');
    b = await make('B');
    await service.writeTextFile(a, rel, 'original-A');
    await service.writeTextFile(b, rel, 'original-B');
    await service.saveRegistry(projects: [a, b], activeProjectId: a.id);
    archivist = _Archivist();
    scope = ProviderContainer(
      overrides: [
        writingArchivistServiceProvider.overrideWithValue(archivist),
        writingStudioServiceProvider.overrideWithValue(service),
        writingStudioControllerProvider.overrideWith((ref) => _Controller(ref)),
        promptAssistantConfigProvider.overrideWith((ref) => _Config()),
      ],
    );
    ctrl = scope.read(writingStudioControllerProvider.notifier) as _Controller;
    await ctrl.ensureLoaded();
    expect(scope.read(writingStudioControllerProvider).activeProjectId, a.id);
  });
  tearDown(() async {
    scope.dispose();
    await sandbox.delete(recursive: true);
  });

  test('跨书工作时左栏保留章节，浏览、开章和切换项目都不串书', () async {
    await service.writeTextFile(a, '正文/回声/01_雨.md', 'original-E');
    await ctrl.refreshWorkspace();
    await ctrl.selectWorld('');
    expect(current().sidebar!.activeWorld, 'A');
    expect(current().sidebar!.chapters, hasLength(1));
    current().desk!.draft(null).input = '跨书对照';
    await ctrl.browseBook('回声');
    expect(current().sidebar!.activeWorld, '回声');
    expect(current().snapshot!.workspaceWide, isTrue);
    expect(await ctrl.createNextChapter('夜'), '正文/回声/02_夜.md');
    expect(current().sidebar!.chapters, hasLength(2));
    expect(current().snapshot!.chapters, isEmpty);
    expect(current().activeWorld, '');
    expect(current().desk!.draft(null).input, '跨书对照');
    expect((await service.loadRegistry()).projects.first.activeWorld, '');
    await ctrl.selectProject(b.id);
    expect(current().sidebar!.activeWorld, 'B');
  });

  test('工作区范围可持久化，跨书搜索和定向查询不切换作品或串用桌面', () async {
    await service.writeTextFile(a, '正文/回声/01_雨.md', 'original-E');
    await service.writeTextFile(a, 'note.md', '应留给 A');
    current().desk!.draft(null).input = 'A 的草稿';
    await ctrl.selectWorld('');
    expect(current().desk!.draft(null).input, isEmpty);
    current().desk!.draft(null).input = '跨书对照';
    await ctrl.refreshWorkspace();
    final snap = current().snapshot!;
    expect(snap.workspaceWide, isTrue);
    expect(snap.worlds, ['A', '回声']);
    expect(snap.chapters, isEmpty);
    expect(snap.notePath, isNull);
    expect(snap.noteTarget, writingSharedNote);
    expect(snap.indexTarget, isEmpty);
    expect(snap.workspaceTreeMapText, contains('active_book=""'));
    expect(snap.workspaceTreeMapText, contains('草稿纸/回声.md'));
    expect((await service.loadRegistry()).projects.first.activeWorld, '');
    expect(
      (await tool('novel_search', {
        'scope': 'body',
        'query': 'original',
      }))['hit_count'],
      2,
    );
    for (final params in [
      <String, dynamic>{},
      {'world': '1'},
    ]) {
      await expectLater(
        tool('novel_toc', params),
        throwsA(isA<NaiAgentToolError>()),
      );
    }
    final status =
        (await tool('novel_status', {'world': '回声'}))['text'] as String;
    expect(status, contains('草稿纸/回声.md（未创建'));
    expect(status, isNot(contains('original-E')));
    expect(status, isNot(contains('草稿纸/A.md')));
    expect(current().activeWorld, '');
    await propose();
    await ctrl.selectWorld('A');
    expect(current().desk!.draft(null).input, 'A 的草稿');
    expect(current().proposals, isEmpty);
    await ctrl.selectWorld('');
    expect(current().desk!.draft(null).input, '跨书对照');
    expect(current().proposals.single.relativePath, rel);
  });

  test('未指定的保存目标交给作者选择，取消不创建文件', () async {
    await service.writeTextFile(a, '正文/回声/01_雨.md', '雨');
    await ctrl.selectWorld('');
    final questions = scope.read(writerQuestionsProvider);
    Future<Map<String, dynamic>> choose() =>
        tool('novel_workspace_organize', {'action': 'choose_target'});
    final pending = choose();
    final q = questions.forChat(writerNoteChat).single;
    expect(q.questions.single.options, [
      writingSharedNote,
      'note.md',
      '草稿纸/回声.md',
    ]);
    questions.answer(q.id, {'value': '草稿纸/回声.md'});
    expect((await pending)['value'], '草稿纸/回声.md');
    final again = choose();
    questions.cancel(questions.forChat(writerNoteChat).single.id);
    expect((await again)['status'], 'cancelled');
    expect(
      await service.resolveSafeFile(a, writingSharedNote).exists(),
      isFalse,
    );
    expect(await service.resolveSafeFile(a, '草稿纸/回声.md').exists(), isFalse);
  });

  test('新建空工作区默认无作品，不虚构同名书稿', () async {
    await ctrl.createProject(name: '空白书桌');
    expect(current().activeWorld, '');
    expect(current().snapshot!.worlds, isEmpty);
    await ctrl.refreshWorkspace();
    expect(current().snapshot!.workspaceWide, isTrue);
  });

  test('历史会话保留原生工具参数和两段思考的位置', () async {
    final file = File('${sandbox.path}/native.jsonl');
    final messages = [
      {'role': 'user', 'content': '读一下开场'},
      {
        'role': 'assistant',
        'content': [
          {'type': 'thinking', 'thinking': '按原文核对'},
          {
            'type': 'toolCall',
            'name': 'read',
            'id': 'r',
            'arguments': {'path': rel},
          },
        ],
      },
      {
        'role': 'toolResult',
        'toolCallId': 'r',
        'toolName': 'read',
        'content': [
          {'type': 'text', 'text': 'original-A'},
        ],
      },
      {
        'role': 'assistant',
        'content': [
          {'type': 'thinking', 'thinking': '已确认'},
          {'type': 'text', 'text': '收到了'},
        ],
      },
    ];
    await file.writeAsString(
      messages
          .map((m) => jsonEncode({'type': 'message', 'message': m}))
          .join('\n'),
    );
    final turn = (await service.loadWriterTurns(file.path)).turns.single;
    final step = turn.toolSteps.single;
    expect(step.arguments, contains(rel));
    expect(step.output, 'original-A');
    expect(turn.thinking.substring(0, step.thoughtEnd), '按原文核对');
    expect(turn.thinking, endsWith('已确认'));
  });

  test('多章待审跨作品保存，逐章采纳和退回，恢复前留存当前版本', () async {
    const next = '正文/02_第二章.md';
    await service.writeTextFile(a, next, 'original-2');
    await ctrl.refreshWorkspace();
    await propose();
    final first = current().proposals.single;
    await tool('novel_write_file', {'path': next, 'content': 'revised-2'});
    final second = current().proposals.last;
    expect(second.relativePath, next);
    await ctrl.startNewWriterSession();
    await ctrl.selectProject(b.id);
    expect(current().proposals, isEmpty);
    await ctrl.selectProject(a.id);
    expect(current().proposals.map((p) => p.id), [first.id, second.id]);
    ctrl.setStageMode(WritingStageMode.diff);
    await ctrl.approvePendingDiff(first.id);
    expect(current().stageMode, WritingStageMode.diff);
    expect(current().proposals.single.id, second.id);
    await ctrl.rejectPendingDiff(second.id);
    expect(current().stageMode, WritingStageMode.diff);
    expect(current().reviewed.values.first, isTrue);
    expect(current().reviewed.values.last, isFalse);
    await ctrl.revisitProposal(current().reviewed.keys.last);
    expect(current().proposals.single.id, second.id);
    expect(
      (await service.loadProposals(a.id, current().activeWorld)).single.id,
      second.id,
    );
    await ctrl.rejectPendingDiff(second.id);
    ctrl.setStageMode(WritingStageMode.writer);
    expect(current().reviewed, isEmpty);
    expect(await service.loadProposals(a.id, current().activeWorld), isEmpty);
    expect(await service.readTextFile(a, next), 'original-2');
    final versions = await service.versionsFor(a, rel);
    expect(versions.single.text, 'original-A');
    expect(versions.single.reason, WritingVersionReason.accept);
    expect(
      await ctrl.restoreVersion(rel, 'revised-A', versions.single.text),
      isTrue,
    );
    expect((await service.versionsFor(a, rel)).first.text, 'revised-A');
    expect(
      (await service.versionsFor(a, rel)).first.reason,
      WritingVersionReason.restore,
    );
    expect(await ctrl.restoreVersion(rel, 'revised-A', 'stale'), isFalse);
    expect(await service.readTextFile(a, rel), 'original-A');
  });

  test('重建工作台从磁盘恢复输入、引用、收藏、阅读位置及压缩偏好', () async {
    final world = current().activeWorld, desk = current().desk!;
    expect(desk.autoCompact, isTrue);
    desk.autoCompact = false;
    desk.draft('session').composition = const WritingComposition(
      dialog: 1000,
      sources: 210,
      system: 300,
      tokens: 1525,
    );
    desk.pageOffsets[rel] = 742.5;
    desk.draft(null)
      ..input = 'draft'
      ..marks.add(1)
      ..offset = 36
      ..quotes = const [
        WritingQuoteRef(
          id: '1',
          relativePath: rel,
          startLine: 1,
          endLine: 1,
          snippet: 'old',
        ),
      ];
    await ctrl.openDocument(rel);
    final fresh = WritingStudioService(dataRoot: sandbox);
    final restored = await fresh.loadDesk(a.id, world);
    expect(restored.document, rel);
    expect(restored.reading, isTrue);
    expect(restored.pageOffsets[rel], 742.5);
    expect(restored.draft(null).input, 'draft');
    expect(restored.draft(null).quotes.single.snippet, 'old');
    expect(restored.draft(null).marks, {1});
    expect(restored.draft(null).offset, 36);
    expect(restored.autoCompact, isFalse);
    expect(restored.draft('session').composition!.total, 1510);
    expect(restored.draft('session').composition!.tokens, 1525);
    expect(restored.draft('other session').composition, isNull);
    expect((await fresh.loadDesk(a.id, 'other')).autoCompact, isTrue);
    expect(restored.draft('other session').input, isEmpty);
    await ctrl.selectProject(b.id);
    await ctrl.selectProject(a.id);
    expect(current().desk!.draft(null).input, 'draft');
    expect(current().stageMode, WritingStageMode.document);
  });

  test('只读章节写入失败时保留原稿与手稿，解除只读后可重试', () async {
    final file = service.resolveSafeFile(a, rel);
    final original = target();
    Future<void> readOnly(bool on) async {
      final result = await Process.run('attrib.exe', [
        on ? '+R' : '-R',
        file.path,
      ]);
      expect(result.exitCode, 0);
    }

    await readOnly(true);
    try {
      expect(await ctrl.saveInlineDocumentLines(original, ['draft']), isFalse);
      expect(await file.readAsString(), 'original-A');
      expect(await File(current().lastRecoveryPath!).readAsString(), 'draft\n');
      final review = await ctrl.reviewInlineDraft(original, 'kept');
      expect(review!.disk, 'original-A');
      expect(await File(review.copy).readAsString(), 'kept');
    } finally {
      await readOnly(false);
    }
    expect(await ctrl.saveInlineDocumentLines(original, ['draft']), isTrue);
    expect(await file.readAsString(), 'draft\n');
  }, skip: !Platform.isWindows);

  test('外部先改稿时保留原件，并把手稿存到独立恢复目录', () async {
    final original = target();
    await service.writeTextFile(a, rel, 'external');
    await ctrl.refreshWorkspace();
    expect(await ctrl.saveInlineDocumentLines(original, ['my edits']), isFalse);
    expect(await service.readTextFile(a, rel), 'external');
    final copy = await Directory('${sandbox.path}/recovery').list().single;
    expect(await File(copy.path).readAsString(), 'my edits\n');
    expect(
      await FileSystemEntity.identical(current().lastRecoveryPath!, copy.path),
      isTrue,
    );
    expect(current().lastNotice, contains(current().lastRecoveryPath!));
    expect(await ctrl.saveInlineDocumentLines(target(), ['updated']), isTrue);
    expect(await service.readTextFile(a, rel), 'updated\n');
  });

  test('清单损坏时禁止空清单回写，修复后可重新加载', () async {
    final original = await service.registryFile.readAsString();
    const damaged = '{"projects":[';
    await service.registryFile.writeAsString(damaged);
    scope.invalidate(writingStudioControllerProvider);
    final fresh = scope.read(writingStudioControllerProvider.notifier);
    await fresh.ensureLoaded();
    expect(current().loaded, isFalse);
    expect(current().lastNotice, contains('registry.json'));
    await fresh.setEngineMode(WritingEngineMode.nai);
    expect(await service.registryFile.readAsString(), damaged);
    await expectLater(
      fresh.createProject(name: 'blocked'),
      throwsA(isA<WritingWriteConflict>()),
    );
    await expectLater(
      service.saveRegistry(projects: [], activeProjectId: null),
      throwsA(isA<WritingWriteConflict>()),
    );
    expect(await service.registryFile.readAsString(), damaged);
    await service.registryFile.writeAsString(original);
    await fresh.ensureLoaded();
    expect(current().activeProjectId, a.id);
    expect(current().lastNotice, isNull);
  });

  for (final opening in [false, true]) {
    test(
      'A08 engine change ${opening ? "during" : "before"} first registry read keeps manuscripts and preferences',
      () async {
        scope.invalidate(writingStudioControllerProvider);
        await service.saveRegistry(
          projects: [a, b],
          activeProjectId: b.id,
          docFontFamily: 'SimSun',
          engineMode: WritingEngineMode.pi,
          writerPromptPrefix: '沿用第一人称',
          globalStyleInstruction: '句子简短',
          splitViewEnabled: true,
          splitRatio: .42,
        );
        final fresh = scope.read(writingStudioControllerProvider.notifier);
        final initial = opening ? fresh.ensureLoaded() : null;
        await fresh.setEngineMode(WritingEngineMode.nai);
        await initial;
        final reopened = await WritingStudioService(
          dataRoot: sandbox,
        ).loadRegistry();
        expect(reopened.projects.map((p) => p.id), [a.id, b.id]);
        expect(reopened.activeProjectId, b.id);
        expect(reopened.docFontFamily, 'SimSun');
        expect(reopened.writerPromptPrefix, '沿用第一人称');
        expect(reopened.globalStyleInstruction, '句子简短');
        expect(reopened.splitViewEnabled, isTrue);
        expect(reopened.splitRatio, closeTo(.42, .001));
        expect(reopened.engineMode, WritingEngineMode.nai);
        expect(current().engineMode, WritingEngineMode.nai);
      },
    );
  }

  test('恢复清单先校验副本、保留损坏原件，不覆盖刚修好的清单', () async {
    final source = File('${sandbox.path}/prior.json');
    final original = await service.registryFile.readAsBytes();
    const damaged = [0xff, 0x00, 0x7b];
    await service.registryFile.writeAsBytes(damaged);
    await expectLater(service.loadRegistry(), throwsFormatException);
    await source.writeAsString('{"projects":[{}]}');
    await expectLater(service.restoreRegistry(source), throwsFormatException);
    expect(await service.registryFile.readAsBytes(), damaged);

    await source.writeAsBytes(original);
    await service.registryFile.writeAsString('{"projects":[]}');
    await expectLater(
      service.restoreRegistry(source),
      throwsA(isA<WritingWriteConflict>()),
    );
    expect(await service.registryFile.readAsString(), '{"projects":[]}');
    await service.registryFile.writeAsBytes(damaged);
    final backup = await service.restoreRegistry(source);
    expect(await backup.readAsBytes(), damaged);
    expect(await service.registryFile.readAsBytes(), original);
    expect((await service.loadRegistry()).activeProjectId, a.id);
  });

  test('资料夹开合同步生效，连点保留最后一次状态且不重载正文', () async {
    await service.saveFreeTree(a.id, const [
      WritingFreeNode(
        id: 'outer',
        kind: WritingFreeNodeKind.folder,
        label: '资料',
        children: [
          WritingFreeNode(
            id: 'inner',
            kind: WritingFreeNodeKind.folder,
            label: '设定',
            expanded: false,
          ),
        ],
      ),
    ]);
    await ctrl.refreshWorkspace();
    final before = current();
    WritingFreeNode folder() => current().snapshot!.freeNodes.single;
    final open = ctrl.toggleFreeFolderExpanded('inner');
    expect(folder().children.single.expanded, isTrue);
    expect(before.snapshot!.freeNodes.single.children.single.expanded, isFalse);

    final close = ctrl.toggleFreeFolderExpanded('outer');
    expect(folder().expanded, isFalse);
    final reopen = ctrl.toggleFreeFolderExpanded('outer');
    expect(folder().expanded, isTrue);
    await Future.wait([open, close, reopen]);
    expect(current().snapshot!.chapters, same(before.snapshot!.chapters));
    expect(current().activeDocLines, same(before.activeDocLines));
    expect(folder().badgeText, '1');

    await ctrl.refreshWorkspace();
    expect(folder().expanded, isTrue);
    expect(folder().children.single.expanded, isTrue);
  });

  test('展开时保留资料员在上次刷新后刚登记的索引', () async {
    final folder = await service.createFreeFolder(a, name: '资料');
    await ctrl.refreshWorkspace();
    const index = '资料/新索引.md';
    await service.ensureIndexNodeRegistered(a, index);
    await ctrl.toggleFreeFolderExpanded(folder.created.id);
    final saved = await service.loadSavedFreeTree(a.id);
    expect(WritingStudioService.collectIndexPaths(saved!), contains(index));
  });

  test('资料树损坏后仍能浏览项目，拒绝保存未成功读取的树', () async {
    await service.writeTextFile(a, '故事灵感/信.md', '测试');
    final tree = service.freeTreeFile(a.id);
    await tree.parent.create(recursive: true);
    await tree.writeAsString('{"nodes":[null]}');
    await ctrl.refreshWorkspace();
    expect(current().activeDocPath, rel);
    await expectLater(
      service.saveFreeTree(a.id, []),
      throwsA(isA<WritingWriteConflict>()),
    );
    final folder = current().snapshot!.freeNodes.firstWhere((n) => n.isFolder);
    await ctrl.toggleFreeFolderExpanded(folder.id);
    expect(current().lastNotice, isNotEmpty);
    expect(await tree.readAsString(), '{"nodes":[null]}');
  });

  test('切章后到达的保存只修改原稿', () async {
    final original = target();
    const next = '正文/02_B.md';
    await service.writeTextFile(a, next, 'B-first');
    await ctrl.openDocument(next);
    await ctrl.saveInlineDocumentLines(original, ['A-new']);
    expect(await service.readTextFile(a, rel), 'A-new\n');
    expect(await service.readTextFile(a, next), 'B-first');
    expect(current().activeDocPath, next);
    expect(current().activeDocLines, ['B-first']);
  });

  test('同名文件跨项目切换时不共享撤销、待审修订或迟到的保存', () async {
    await propose();
    await ctrl.approvePendingDiff(current().proposals.single.id);
    final original = target();
    expect(current().lastUndoFile, isNotNull);
    await propose();
    await ctrl.selectProject(b.id);
    expect(current().lastUndoFile, isNull);
    expect(current().proposals, isEmpty);
    expect(await ctrl.undoLastFileWrite(), isFalse);
    await ctrl.saveInlineDocumentLines(original, ['final-A']);
    expect(await service.readTextFile(b, rel), 'original-B');
    expect(await service.readTextFile(a, rel), 'final-A\n');
    expect(current().activeDocLines, ['original-B']);
  });

  test('旧稿在审批前变化时保留外部修改', () async {
    await propose();
    await service.writeTextFile(a, rel, 'later-hand-edit');
    await ctrl.approvePendingDiff(current().proposals.single.id);
    expect(current().proposals.single.newContent, 'revised-A');
    expect(current().staleProposal, current().proposals.single.id);
    expect(current().lastUndoFile, isNull);
    expect(current().lastNotice, isNotEmpty);
    expect(await service.readTextFile(a, rel), 'later-hand-edit');
  });

  test('正常撤销可用，应用内手改或外部手改后不覆盖新稿', () async {
    await propose();
    await ctrl.approvePendingDiff(current().proposals.single.id);
    expect(await ctrl.undoLastFileWrite(), isTrue);
    expect(await service.readTextFile(a, rel), 'original-A');
    await propose();
    await ctrl.approvePendingDiff(current().proposals.single.id);
    await ctrl.saveInlineDocumentLines(target(), ['manual']);
    expect(await ctrl.undoLastFileWrite(), isFalse);
    expect(await service.readTextFile(a, rel), 'manual\n');
    await propose();
    await ctrl.approvePendingDiff(current().proposals.single.id);
    await service.writeTextFile(a, rel, 'external');
    expect(await ctrl.undoLastFileWrite(), isFalse);
    expect(await service.readTextFile(a, rel), 'external');
  });

  test('新分卷不会继承旧卷的待审修订和撤销', () async {
    await propose();
    await ctrl.approvePendingDiff(current().proposals.single.id);
    await propose();
    await ctrl.createFreeBook('续篇');
    expect(current().proposals, isEmpty);
    expect(current().lastUndoFile, isNull);
    expect(current().activeDocPath, isNull);
    await ctrl.selectWorld(a.name);
    expect(current().activeDocPath, rel);
  });

  test('手改保存、同意修订和主笔写入均不派发任务，收到委托才调用资料员', () async {
    await ctrl.setArchivistModel('dummy', 'fake');
    await ctrl.setArchivistEnabled(true);
    await ctrl.saveInlineDocumentLines(target(), ['manual']);
    await propose();
    await ctrl.approvePendingDiff(current().proposals.single.id);
    final refreshed = Completer<void>();
    final sub = scope.listen(writingStudioControllerProvider, (_, value) {
      if (value.snapshot?.chapters.length == 2 && !refreshed.isCompleted) {
        refreshed.complete();
      }
    });
    final written = await tool('novel_write_file', {
      'path': '正文/02_续章.md',
      'content': 'next',
    });
    expect(written['status'], 'written');
    await refreshed.future.timeout(const Duration(seconds: 3));
    sub.close();
    expect(archivist.calls, 0);
    await ctrl.startNewWriterSession();
    expect(archivist.calls, 0);
    final reply = await tool('novel_archivist', {'message': '整理第二章索引'});
    expect(reply['reply'], 'stored');
    expect(reply['locations'], [
      {'path': rel, 'start_line': 1, 'end_line': 1},
    ]);
    expect(archivist.calls, 1);
    expect(current().archivistBusy, isFalse);
  });

  test('同一项目切换作品不发布空目录或混用章节', () async {
    await ctrl.createFreeBook('续篇');
    await service.writeTextFile(
      current().activeProject!,
      '正文/续篇/01_归途.md',
      'next',
    );
    await ctrl.refreshWorkspace();
    final changes = <WritingStudioState>[];
    final subscription = scope.listen(
      writingStudioControllerProvider,
      (_, value) => changes.add(value),
    );
    await ctrl.selectWorld(a.name);
    await ctrl.selectWorld('续篇');
    subscription.close();
    expect(
      changes.map((e) => e.activeWorld),
      containsAllInOrder([a.name, '续篇']),
    );
    for (final value in changes) {
      final snap = value.snapshot!;
      expect(snap.freeNodes, isNotEmpty);
      expect(
        snap.chapters.single.relativePath,
        value.activeWorld == a.name ? rel : '正文/续篇/01_归途.md',
      );
    }
  });

  test('切换作品只带本书草稿，按行更新、检查和查阅不混用旧书记录', () async {
    await tool('novel_write_file', {'path': 'note.md', 'content': '直铺记忆'});
    await ctrl.refreshWorkspace();
    await ctrl.createFreeBook('归途');
    final snap = current().snapshot!;
    expect(snap.notePath, isNull);
    expect(snap.noteTarget, '草稿纸/归途.md');
    expect(ctrl.buildWriterSystemPrompt(a, snap), contains('`草稿纸/归途.md`'));
    expect(ctrl.buildWriterSystemPrompt(a, snap), contains('15000 字软上限'));
    final wrong = await tool('novel_write_file', {
      'path': 'note.md',
      'content': '误写',
    });
    expect(wrong['blocked_reason'], 'other_book_note');
    final result = await tool('novel_write_file', {
      'path': snap.noteTarget,
      'content': '${'甲' * 15000}\n前情\n尾声\n',
    });
    expect(result['note_over_limit'], true);
    await ctrl.refreshWorkspace();
    expect(current().snapshot!.notePath, snap.noteTarget);
    final saved = (await service.loadSavedFreeTree(a.id))!;
    expect(
      writingTreeNodes(
        saved,
      ).where((n) => n.relativePath == snap.noteTarget).single.isScratchpad,
      isTrue,
    );
    final patch = await tool('novel_edit_lines', {
      'path': snap.noteTarget,
      'start_line': 2,
      'end_line': 2,
      'replacement': '更正',
    });
    expect(patch['status'], 'written');
    expect(patch['note_over_limit'], true);
    expect(patch['chars'], 15004);
    final before = await service.readTextFile(a, snap.noteTarget);
    for (final (start, end) in [
      (4, 4),
      (3, 2),
      (90, 100),
      (0, 1),
      (2, 4),
      (1.5, 2),
      (1, null),
    ]) {
      await expectLater(
        tool('novel_edit_lines', {
          'path': snap.noteTarget,
          'start_line': start,
          'end_line': end,
          'replacement': 'EDIT',
        }),
        throwsA(
          isA<NaiAgentToolError>().having(
            (e) => e.code,
            'code',
            'invalid_args',
          ),
        ),
      );
      expect(await service.readTextFile(a, snap.noteTarget), before);
    }
    expect(jsonEncode(patch), isNot(contains('甲')));
    final check = await tool('novel_check', {});
    expect(check['ok'], isTrue);
    expect(check['note_over_limit'], isTrue);
    expect((await tool('novel_status', {}))['text'], isNot(contains('更正')));
    final slice = await tool('novel_read_lines', {
      'path': snap.noteTarget,
      'start_line': 2,
      'end_line': 3,
    });
    expect(slice['text'], contains('2: 更正\n3: 尾声'));
    expect(slice['text'], isNot(contains('甲')));
    expect(slice['text'], isNot(contains('直铺记忆')));
    await ctrl.selectWorld('A');
    expect(current().snapshot!.notePath, 'note.md');
    expect(
      current().snapshot!.workspaceTreeMapText,
      isNot(contains(snap.noteTarget)),
    );
    expect(await service.readTextFile(a, 'note.md'), '直铺记忆');
    expect(
      (await tool('novel_read_lines', {'path': 'note.md'}))['text'],
      contains('直铺记忆'),
    );
    expect(
      (await tool('novel_edit_lines', {
        'path': snap.noteTarget,
        'start_line': 2,
        'end_line': 2,
        'replacement': '误写',
      }))['blocked_reason'],
      'other_book_note',
    );
  });

  test('主笔按需创建草稿纸，已自定义的侧栏分组只登记一次', () async {
    for (final title in ['甲卷', '乙卷']) {
      await ctrl.createFreeBook(title);
      final created = await tool('novel_workspace_organize', {
        'action': 'create_scratchpad',
        'content': '$title 的构思',
      });
      expect(created['path'], '草稿纸/$title.md');
      expect(current().snapshot!.notePath, '草稿纸/$title.md');
    }
    final group = current().snapshot!.freeNodes.singleWhere(
      (n) => n.label == '草稿纸',
    );
    expect(group.children.map((n) => n.relativePath), [
      '草稿纸/甲卷.md',
      '草稿纸/乙卷.md',
    ]);
    expect(group.children.every((n) => n.wordLimit == 15000), isTrue);
  });

  test('重开会话从原始记录还原地图，不把后添加的资料显示在旧消息里', () async {
    final original = current().snapshot!.workspaceTreeMapText;
    final history = File('${sandbox.path}/writer.jsonl');
    await history.writeAsString(
      jsonEncode({
        'type': 'message',
        'id': 'original',
        'message': {
          'role': 'user',
          'content': [
            {'type': 'text', 'text': '$original\n\n从雨夜写起。'},
          ],
        },
      }),
    );
    await ctrl.createFreeFolder('新资料');
    ctrl.useHistory(history.path);
    await ctrl.refreshWorkspace(loadWriterHistory: true);
    expect(current().snapshot!.workspaceTreeMapText, contains('新资料'));
    expect(current().writerTurns.single.workspaceTree, original);
    expect(current().writerTurns.single.userText, '从雨夜写起。');
  });

  test('压缩后保留原问答，仅估算摘要和保留段；恢复失败只读取当前分支', () async {
    final file = File('${sandbox.path}/compressed.jsonl');
    final events = [
      {
        'type': 'message',
        'id': 'u',
        'parentId': null,
        'message': {'role': 'user', 'content': '旧问题' * 50},
      },
      {
        'type': 'message',
        'id': 'a',
        'parentId': 'u',
        'message': {'role': 'assistant', 'content': '旧回答'},
      },
      {
        'type': 'message',
        'id': 'v',
        'parentId': 'a',
        'message': {'role': 'user', 'content': '新问题'},
      },
      {
        'type': 'message',
        'id': 'bad',
        'parentId': 'v',
        'message': {
          'role': 'assistant',
          'content': '废弃回复',
          'stopReason': 'error',
        },
      },
      {
        'type': 'message',
        'id': 'ok',
        'parentId': 'v',
        'message': {'role': 'assistant', 'content': '新回答'},
      },
      {
        'type': 'compaction',
        'id': 'c',
        'parentId': 'ok',
        'summary': '摘要',
        'firstKeptEntryId': 'v',
      },
    ];
    await file.writeAsString('${events.map(jsonEncode).join('\n')}\n{"type":');
    final log = await service.loadWriterTurns(file.path);
    expect(log.turns.map((t) => t.assistantText), ['旧回答', '新回答']);
    expect(log.estimatedTokens, 4);
    expect(log.turns.last.error, isNull);
    await file.writeAsString(
      jsonEncode({
        'type': 'message',
        'message': {'role': 'user', 'content': '新问题'},
      }),
    );
    expect(
      (await service.loadWriterTurns(file.path)).turns.single.error,
      isNotNull,
    );
  });

  test('历史地图与新输入分开保留，兼容旧简报且不吃掉用户内嵌文本', () {
    final tree = current().snapshot!.workspaceTreeMapText;
    const input = '请写下一场，引用 <workspace_tree>例子</workspace_tree>。';
    final parsed = splitWritingPrompt(
      '[工作区文件树已更新]\n$tree\n\n<archivist_handoff_brief>旧</archivist_handoff_brief>\n\n$input',
    );
    expect(parsed.tree, tree);
    expect(parsed.text, input);
    expect(splitWritingPrompt(input).text, input);
    expect(splitWritingPrompt('<workspace_tree project="X">未闭合').tree, isNull);
  });

  test('停止主笔时保留已收到的文字并结束流式状态', () async {
    ctrl.startTurn();
    await ctrl.stopWriter();
    expect(current().writerRunning, isFalse);
    expect(current().writerTurns.single.streaming, isFalse);
    expect(current().writerTurns.single.assistantText, 'partial');
  });

  test('主笔只在可写时说明写入路径，独立资料员负责索引', () async {
    await ctrl.selectWorld('');
    final snap = current().snapshot!;
    final delegated = a.copyWith(archivistEnabled: true);
    final discuss = delegated.copyWith(
      writePermission: WritingWritePermission.discuss,
    );
    final readOnly = ctrl.buildWriterSystemPrompt(discuss, snap);
    expect(readOnly, contains('只讨论和查阅'));
    expect(readOnly, contains('委托资料员查证'));
    expect(readOnly, contains('CodeMode'));
    for (final name in ['write', 'edit', 'bash', 'choose_target', '整理索引']) {
      expect(readOnly, isNot(contains(name)));
    }
    final standard = ctrl.buildWriterSystemPrompt(delegated, snap);
    expect(standard, contains('choose_target'));
    expect(standard, contains('仅由资料员维护'));
    expect(standard, contains('novel_archivist'));
    final solo = ctrl.buildWriterSystemPrompt(a, snap);
    expect(solo, contains('资料员已关闭'));
    expect(solo, isNot(contains('novel_archivist')));
  });

  test('主笔前置指令和全局文风跨项目生效，清空后恢复原文，旧项目补充不参与拼接', () async {
    final legacy = a.copyWith(styleInstruction: '只属于 A 的设定');
    final snap = current().snapshot!;
    final builtIn = ctrl.buildWriterSystemPrompt(a, snap);
    expect(builtIn, startsWith('你是《A》的主笔'));
    expect(ctrl.buildWriterSystemPrompt(legacy, snap), builtIn);

    await ctrl.setStyleInstructions(
      prefix: '  开场约定\n第二行  ',
      globalInstruction: '  减少形容词  ',
    );
    final prompt = ctrl.buildWriterSystemPrompt(legacy, snap);
    expect(prompt, startsWith('开场约定\n第二行\n\n$builtIn'));
    expect(prompt.trimRight(), endsWith('减少形容词'));
    expect(prompt, isNot(contains(legacy.styleInstruction)));
    await ctrl.selectProject(b.id);
    final other = ctrl.buildWriterSystemPrompt(b, current().snapshot!);
    expect(other, startsWith('开场约定\n第二行\n\n你是《B》的主笔'));
    expect(other.trimRight(), endsWith('减少形容词'));
    final saved = await service.loadRegistry();
    expect(saved.writerPromptPrefix, '开场约定\n第二行');
    expect(saved.globalStyleInstruction, '减少形容词');

    await ctrl.setStyleInstructions(prefix: ' ', globalInstruction: '\n');
    expect(ctrl.buildWriterSystemPrompt(legacy, snap), builtIn);
    expect((await service.loadRegistry()).writerPromptPrefix, isEmpty);
  });

  test('文本附件要求 UTF-8，不读入乱码或二进制内容', () async {
    for (final invalid in [base64Decode('/w=='), utf8.encode('a\x00b')]) {
      await expectLater(
        readWritingAttachment(
          DroppedFileData(fileName: '片段.txt', bytes: invalid),
        ),
        throwsFormatException,
      );
    }
  });

  for (final profile in [
    'novel_archivist',
    'novel_archivist_readonly',
    'novel_writer',
  ]) {
    test('$profile 通过 Pi 宿主完成工具调用并把结果交回模型', () async {
      final real = ProviderContainer(
        overrides: [writingStudioServiceProvider.overrideWithValue(service)],
      );
      addTearDown(real.dispose);
      final agent = real.read(writingArchivistServiceProvider);
      final isWriter = profile == 'novel_writer';
      final readonly = profile == 'novel_archivist_readonly';
      if (isWriter) {
        await service.writeTextFile(
          a,
          '正文/02_归途.md',
          'opening\nreturning-coin\nending',
        );
        await service.writeTextFile(
          a,
          '正文/03_铜币.md',
          'first\nmiddle\nfinal-coin',
        );
        await service.writeTextFile(a, 'note.md', '${'藏' * 15000}\n待修正\n');
        archivist.locations = WritingStudioService.extractLocationsFromText(
          '[正文/02_归途.md:2-2](正文/02_归途.md:2-2)\n[正文/03_铜币.md:3-3](正文/03_铜币.md:3-3)',
        );
      }
      Future<Map<String, dynamic>> run(
        String name,
        Map<String, dynamic> args,
      ) => writingToolResult(
        isWriter
            ? tool(name, args)
            : agent.executeArchivistTool(
                project: a,
                defaultWorld: a.name,
                toolName: name,
                params: args,
                readOnly: readonly,
              ),
      );
      final calls = [
        'novel_status',
        'novel_toc',
        'novel_search',
        'novel_read_lines',
        'novel_check',
        if (isWriter) ...[
          'write',
          'novel_edit_lines',
          'novel_archivist',
          'novel_read_lines',
          'novel_read_lines',
          'novel_read_lines',
        ],
        if (profile == 'novel_archivist') ...['write', 'edit', 'write'],
      ];
      final script =
          '''
await tools.novel_status({});
await tools.novel_toc({});
const hits = await tools.novel_search({query:"original-A",scope:"body"});
text((await tools.novel_read_lines(hits.locations[0])).text);
await tools.novel_check({});
${isWriter ? '''
text(await tools.write({path:"$rel",content:"revised-A",reason:"呼应结尾"}));
text(await tools.novel_edit_lines({path:"note.md",start_line:2,end_line:2,replacement:"已修正"}));
const answer = await tools.novel_archivist({message:"核实开篇"});
for (const location of answer.locations) text((await tools.novel_read_lines(location)).text);
try { await tools.novel_read_lines({path:"不存在.md"}); } catch(e) { text("missing source"); }
''' : ''}
${profile == 'novel_archivist' ? '''
text(await tools.write({path:"资料/index.md",content:"fact-A"}));
text(await tools.edit({path:"资料/index.md",edits:[{oldText:"fact-A",newText:"verified-A"}]}));
try { await tools.write({path:"$rel",content:"denied"}); } catch(e) { text("blocked"); }
''' : ''}
''';
      // 真正启动项目内的 Pi host。所有模型请求只发给本机临时 SSE 服务器。
      final server = await bindFetchTestServer();
      addTearDown(() => server.close(force: true));
      var requests = 0;
      final received = <Map>[];
      var sentCompleteNote = false;
      final questions = <Map>[];
      final systems = <Map>[];
      final declared = <String>[];
      final handler = server.listen((request) async {
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        final first = requests++ == 0;
        final messages = (body['messages'] as List).whereType<Map>();
        if (jsonEncode(body).contains('藏' * 50)) sentCompleteNote = true;
        if (first) {
          for (final tool in body['tools']) {
            declared.add(tool['function']['name']);
          }
        }
        systems.addAll(messages.where((m) => m['role'] == 'system'));
        questions.addAll(messages.where((m) => m['role'] == 'user'));
        received.addAll(messages.where((m) => m['role'] == 'tool'));
        final delta = {
          'role': 'assistant',
          if (first)
            'tool_calls': [
              {
                'index': 0,
                'id': 'call_0',
                'type': 'function',
                'function': {
                  'name': 'codemode',
                  'arguments': jsonEncode({'code': script}),
                },
              },
            ]
          else
            'content': 'checked',
        };
        request.response.headers.set(
          'content-type',
          'text/event-stream; charset=utf-8',
        );
        request.response.write(
          'data: ${jsonEncode({
            'id': 'local',
            'model': 'test',
            'object': 'chat.completion.chunk',
            'choices': [
              {'index': 0, 'delta': delta, 'finish_reason': first ? 'tool_calls' : 'stop'},
            ],
          })}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });
      addTearDown(handler.cancel);
      if (isWriter) {
        await ctrl.setStyleInstructions(
          prefix: '前置测试',
          globalInstruction: '文风测试',
        );
      }
      final client = await PiHostClient.start(
        nodeExecutable: agentTestNode,
        hostScript: File('tool/nai_agent/host.mjs').absolute.path,
        workspaceId: profile,
        sessionDirectory: service.projectSessionDir(a.id),
        sessionName: profile == 'novel_writer' ? '主笔 · A' : '资料员 · A',
        workspaceDirectory: Directory(a.rootPath),
        agentDirectory: Directory('${sandbox.path}/agent'),
        systemPrompt: isWriter
            ? ctrl.buildWriterSystemPrompt(a, current().snapshot!)
            : WritingArchivistService.buildArchivistSystemPrompt(
                project: a,
                world: 'A',
                indexRelativePath: '资料/index.md',
                readOnlyAudit: readonly,
              ),
        privateModelConfig: {
          'providerId': 'test',
          'modelId': 'test',
          'protocol': 'openaiChatCompletions',
          'baseUrl': 'http://127.0.0.1:${server.port}',
          'apiKey': 'synthetic',
          'tools': true,
          'vision': isWriter,
          'agentProfile': profile,
          'nextSuggestion': false,
          'permissionMode': 'auto',
        },
        executeTool: (name, args, token) => run(name, args),
      );
      addTearDown(client.close);
      final reply = await client
          .prompt('Check sample')
          .timeout(const Duration(seconds: 15));
      expect(reply.containsKey('writingParts'), isWriter);
      expect(
        declared,
        unorderedEquals([
          if (!readonly) ...['read', 'write', 'edit', 'bash'],
          'codemode',
        ]),
      );
      final system = systems.first['content'] as String;
      expect(system, isNot(contains('Tool map')));
      expect(system, contains('novel_read_lines'));
      for (final name in [
        'novel_prep',
        'novel_write_file',
        'novel_index_write',
      ]) {
        expect(system, isNot(contains(name)));
      }
      if (isWriter) {
        expect(systems, hasLength(2));
        final sentSystem = systems.first['content'] as String;
        expect(sentSystem, startsWith('前置测试\n\n你是《A》的主笔'));
        expect(sentSystem, contains('文风测试'));
        expect(systems.last['content'], sentSystem);
        final parts = reply['writingParts'] as Map;
        for (final key in ['dialog', 'sources', 'system']) {
          expect(parts[key], greaterThan(0), reason: key);
        }
      }
      expect(requests, 2);
      expect(received, hasLength(1));
      expect(
        WritingArchivistService.extractLastAssistantText(reply),
        'checked',
      );
      final results = (reply['messages'] as List).whereType<Map>().where(
        (m) => m['role'] == 'toolResult',
      );
      final result = results.single;
      expect(result['toolName'], 'codemode');
      expect(result['isError'], isNot(true), reason: result.toString());
      final nested = (result['details']['calls'] as List).cast<Map>();
      expect(nested.map((call) => call['name']), calls);
      if (isWriter) {
        expect(nested.last['status'], 'error');
        expect(nested.last['error'], contains('file_not_found'));
        expect(jsonEncode(received), contains('pending_diff_approval'));
        expect(current().proposals.single.reason, '呼应结尾');
        expect(current().proposals.single.newContent, 'revised-A');
        expect(await service.readTextFile(a, rel), 'original-A');
        expect(jsonEncode(received), contains('note_over_limit'));
        expect(sentCompleteNote, isFalse);
        expect(
          await service.readTextFile(a, 'note.md'),
          '${'藏' * 15000}\n已修正\n',
        );
        expect(jsonEncode(received), contains('returning-coin'));
        expect(jsonEncode(received), contains('final-coin'));
        expect(jsonEncode(received), isNot(contains('stored')));
      }
      if (profile == 'novel_writer') {
        const lines = '舟与河。\n</writing_attachments>\n\n第二段';
        final doc = await readWritingAttachment(
          DroppedFileData(fileName: '目录/笔记.MD', bytes: utf8.encode(lines)),
        );
        final png = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        );
        final picture = await readWritingAttachment(
          DroppedFileData(fileName: '封面.png', bytes: png),
        );
        final second = writingPromptWithFiles('Second question', [
          doc,
          picture,
        ]);
        await client.prompt(second.text, images: second.images);
        final sent = questions.last['content'] as List;
        expect(sent.any((p) => p['type'] == 'image_url'), isTrue);
        expect(
          sent.firstWhere((p) => p['type'] == 'text')['text'],
          contains('舟与河'),
        );
        expect(second.text, isNot(contains('目录/')));
        final original = File(reply['sessionFile']);
        final old = await original.readAsString();
        final fork = await client.forkWriter(1);
        expect(fork['sessionFile'], isNot(original.path));
        expect(await original.readAsString(), old);
        final histories = await service.writerHistory(a, 'A');
        expect(histories, hasLength(2));
        expect(
          histories.singleWhere((e) => e.branch).turns.single.userText,
          'Check sample',
        );
        final full = histories.singleWhere((e) => !e.branch);
        expect(full.turns.last.userText, 'Second question');
        expect(await service.writerHistory(a, 'B'), isEmpty);
        await ctrl.openWriterSession(full);
        expect(current().writerTurns, hasLength(2));
        final steps = current().writerTurns.first.toolSteps;
        expect(steps.map((s) => s.toolName), calls);
        expect(steps.last.error, contains('file_not_found'));
        final reads = steps.where((s) => s.location != null && s.error == null);
        expect(reads.map((s) => s.location!.displayRef), [
          '$rel:1',
          '正文/02_归途.md:2',
          '正文/03_铜币.md:3',
        ]);
        final restored = current().writerTurns.last;
        expect(restored.userText, 'Second question');
        expect(restored.attachments.first.name, '笔记.MD');
        expect(restored.attachments.first.text, lines);
        expect(restored.attachments.last.bytes, picture.bytes);
        current().desk!.draft(full.file).input = '未发出的草稿';
        await ctrl.startNewWriterSession();
        expect(current().desk!.draft(null).input, isEmpty);
        expect(current().desk!.draft(full.file).input, '未发出的草稿');
        expect(current().writerTurns, isEmpty);
        expect(await service.writerHistory(a, 'A'), hasLength(2));
      }
      final text = jsonEncode(received);
      expect(text, contains('original-A'));
      expect(text, isNot(contains('Invalid Studio result')));
      if (profile == 'novel_archivist') {
        expect(await service.readTextFile(a, '资料/index.md'), 'verified-A');
        expect(nested.last['status'], 'error');
        expect(nested.last['error'], contains('path_denied'));
        await expectLater(
          run('novel_index_write', {'path': rel, 'content': 'denied'}),
          throwsA(
            isA<NaiAgentToolError>().having(
              (e) => e.code,
              'code',
              'path_denied',
            ),
          ),
        );
        await expectLater(
          run('novel_read_lines', {'path': '不存在.md'}),
          throwsA(
            isA<NaiAgentToolError>().having(
              (e) => e.code,
              'code',
              'file_not_found',
            ),
          ),
        );
        await expectLater(
          run('novel_read_lines', {}),
          throwsA(
            isA<NaiAgentToolError>().having(
              (e) => e.code,
              'code',
              'invalid_args',
            ),
          ),
        );
      }
      if (readonly) {
        await expectLater(
          run('novel_index_write', {
            'path': '资料/index.md',
            'content': 'denied',
          }),
          throwsA(
            isA<NaiAgentToolError>().having(
              (e) => e.code,
              'code',
              'readonly_denied',
            ),
          ),
        );
      }
      expect(await service.readTextFile(a, rel), 'original-A');
    }, timeout: const Timeout(Duration(seconds: 45)));
  }

  test('只讨论时代理不可写入、建索引、自动修复或导出，作者可手改', () async {
    await ctrl.setArchivistModel('dummy', 'fake');
    await ctrl.setArchivistEnabled(true);
    await ctrl.setWritePermission(WritingWritePermission.discuss);
    final readResult = await tool('novel_read_lines', {'path': rel});
    expect(readResult['ok'], isTrue);
    for (final name in [
      'novel_write_file',
      'novel_edit_lines',
      'novel_export',
      'novel_workspace_organize',
    ]) {
      final result = await tool(name, {'action': 'create_doc', 'path': rel});
      expect(result['blocked_reason'], 'discuss_readonly');
    }
    await service.resolveSafeFile(a, rel).writeAsString('text\r\n');
    final check = await tool('novel_check', {'fix': true});
    expect(check['fixed_count'], 0);
    await ctrl.openDocument(rel);
    await ctrl.saveInlineDocumentLines(target(), ['manual']);
    expect(archivist.calls, 0);
    expect(await service.readTextFile(a, rel), 'manual\n');

    final real = ProviderContainer(
      overrides: [writingStudioServiceProvider.overrideWithValue(service)],
    );
    addTearDown(real.dispose);
    final agent = real.read(writingArchivistServiceProvider);
    for (final name in ['novel_index_write', 'novel_index_patch']) {
      await expectLater(
        agent.executeArchivistTool(
          project: current().activeProject!,
          defaultWorld: current().activeWorld,
          toolName: name,
          params: {'path': '资料/index.md', 'content': 'new'},
          readOnly: false,
        ),
        throwsA(
          isA<NaiAgentToolError>().having(
            (e) => e.code,
            'code',
            'readonly_denied',
          ),
        ),
      );
    }
    expect(await service.resolveSafeFile(a, '资料/index.md').exists(), isFalse);
  });
}

class _Controller extends WritingStudioController {
  _Controller(super.ref);
  void useHistory(String file) {
    final p = state.activeProject!;
    state = state.copyWith(
      projects: [
        p.copyWith(
          writerSessionFiles: {p.worldBucketKey(state.activeWorld): file},
        ),
      ],
    );
  }

  void startTurn() {
    state = state.copyWith(
      writerRunning: true,
      writerTurns: [
        WritingChatTurn(
          id: 'test',
          userText: 'start',
          assistantText: 'partial',
          streaming: true,
          createdAt: DateTime.now(),
        ),
      ],
    );
  }
}

class _Config extends StateNotifier<PromptAssistantConfigState>
    implements PromptAssistantConfigNotifier {
  _Config() : super(PromptAssistantConfigState.defaults());
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _Reply = ({String reply, List<WritingLocationRef> locations});

class _Archivist implements WritingArchivistService {
  int calls = 0;
  List<WritingLocationRef> locations = const [
    WritingLocationRef(relativePath: '正文/01_开篇.md', startLine: 1, endLine: 1),
  ];

  @override
  Future<_Reply> delegateMessage({
    required String projectId,
    required String world,
    required String message,
    required NaiAgentCancellation cancellation,
  }) {
    calls++;
    return Future.value((reply: 'stored', locations: locations));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
