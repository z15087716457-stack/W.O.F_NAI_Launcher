import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/creation_statistics.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/writing_studio_service.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late WritingStudioService service;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('creation_report_');
    service = WritingStudioService(dataRoot: root);
  });
  tearDown(() async => root.delete(recursive: true));

  test('首次扫描不回填旧稿，增量跨进程保留，重复扫描不翻倍', () async {
    final project = await service.createProject(name: '星轨');
    await service.saveRegistry(
      projects: [project],
      activeProjectId: project.id,
    );
    final file = File(p.join(project.rootPath, '正文', '01_开篇.md'));
    await file.writeAsString('繁星满天');
    final first = await service.loadCreationStatistics();
    expect(first.books.single.chapters.single.wordCount, 4);
    expect(first.activity, isEmpty);
    await file.writeAsString('繁星满天星轨');
    await service.loadCreationStatistics();
    final stat = await WritingStudioService(
      dataRoot: root,
    ).loadCreationStatistics();
    expect(stat.activity.single.words, 2);
    expect(stat.started.length, 1);
    final now = DateTime.now();
    final r = CreationReport(stat, now.year, CreationTab.overview, today: now);
    expect(r.days.last.words, 2);
    expect(r.words, 6);
    expect(r.csvBytes.take(3), [239, 187, 191]);
    if (r.days.length > 1) {
      expect(r.csv().split('\n')[1].split(',')[1], isEmpty);
    }
  });

  test('同步仅追加已确认的新资料，保留目录排序和折叠，重复确认无副作用', () async {
    final project = await service.createProject(name: '暮潮');
    Future<void> write(String path) async {
      final f = File(p.join(project.rootPath, path));
      await f.create(recursive: true);
      await f.writeAsString('资料');
    }

    await write('设定/港口.md');
    await write('人物.md');
    final s = await service.inspectWorkspace(project);
    await service.saveFreeTree(project.id, s.freeNodes);
    await write('设定/水手.txt');
    await write('正文/01_海岸.md');
    await write('导出/样稿.md');
    final paths = await service.unlistedFiles(s);
    expect(paths, ['设定/水手.txt']);
    await write('未确认.md');
    final folder = s.freeNodes.firstWhere((e) => e.isFolder);
    await service.saveFreeTree(project.id, [
      folder.copyWith(expanded: false),
      s.freeNodes.firstWhere((e) => !e.isFolder),
    ]);
    expect(await service.syncFiles(s, paths), 1);
    expect(await service.syncFiles(s, paths), 0);
    final tree = (await service.loadSavedFreeTree(project.id))!;
    expect(tree.first.expanded, isFalse);
    expect(tree.first.children.map((e) => e.relativePath), [
      '设定/港口.md',
      '设定/水手.txt',
    ]);
    expect(await service.unlistedFiles(s), ['未确认.md']);
    final directions = ExternalWriting.instructions(s);
    for (final value in [
      project.rootPath,
      '暮潮',
      '正文',
      'note.md',
      '15000',
      'UTF-8',
      'LF',
      '版本快照',
    ]) {
      expect(directions, contains(value));
    }
  });

  test('Pi 只采集已完成请求的用量，不记录内容或累计上下文事件', () async {
    final meter = service.history.meter(Creator.archivist, 'id');
    void send(String type) => meter({
      'type': 'event',
      'event': {
        'type': type,
        'message': {
          'role': 'assistant',
          'model': 'model-a',
          'content': '不要持久化',
          'usage': {'input': 35, 'output': 10, 'cacheRead': 55},
        },
        'assistantMessageEvent': {'type': 'text_delta'},
      },
    });
    send('message_start');
    send('message_update');
    send('message_end');
    meter({'type': 'usage', 'input': 10000});
    final s = await service.loadCreationStatistics();
    expect(s.usage.single.role, Creator.archivist);
    expect(s.usage.single.latency, isNotNull);
    expect(TokenTotals(s.usage).total, 100);
    expect(
      await File(p.join(root.path, 'metrics', 'creation.jsonl')).readAsString(),
      isNot(contains('不要持久化')),
    );
  });

  test('续写计入总字数，但不把续写文本块当成章节', () async {
    final now = DateTime.now();
    final s = TextStory(
      id: 'a',
      title: 'A',
      mode: TextStoryMode.story,
      createdAt: now,
      updatedAt: now,
      blocks: [
        TextStoryBlock(
          id: '1',
          source: TextBlockSource.ai,
          branches: const ['花开'],
          createdAt: now,
        ),
      ],
    );
    final report = CreationReport(
      (await service.loadCreationStatistics()).withStories([s]),
      now.year,
      CreationTab.writing,
      today: now,
    );
    expect(report.words, 2);
    expect(report.chapters, isEmpty);
  });

  test('闰年日期、跨年和分支不重复计入继承的回合', () async {
    final now = DateTime(2024, 3);
    TextStoryBlock ai(String id, DateTime at) => TextStoryBlock(
      id: id,
      source: TextBlockSource.ai,
      branches: const ['潮声'],
      createdAt: at,
    );
    final a = TextStory(
      id: 'a',
      title: 'A',
      mode: TextStoryMode.adventure,
      createdAt: now,
      updatedAt: now,
      blocks: [ai('0', DateTime(2023, 12, 31)), ai('1', DateTime(2024, 2, 29))],
    );
    final b = a.copyWith(
      id: 'b',
      forkedAt: now,
      forkedFromStoryId: 'a',
      forkedAtBlockIndex: 1,
      blocks: [...a.blocks, ai('2', now)],
    );
    final s = (await service.loadCreationStatistics()).withStories([a, b]);
    final report = CreationReport(s, 2024, CreationTab.adventure, today: now);
    expect(report.days.length, 61);
    expect(report.turns.length, 2);
    expect(report.forks.single.story, 'b');
    expect(report.active.first.date.day, 29);
    expect(
      CreationReport(
        s,
        2024,
        CreationTab.adventure,
        id: 'b',
        today: now,
      ).turns.length,
      1,
    );
    expect(
      CreationReport(s, 2023, CreationTab.adventure, today: now).turns.length,
      1,
    );
  });
}
