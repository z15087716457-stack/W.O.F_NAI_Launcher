import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/writing_studio/writing_studio_models.dart';
import 'package:nai_launcher/data/services/writing_studio_service.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempRoot;
  late Directory dataRoot;
  late WritingStudioService service;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('writing_studio_test_');
    dataRoot = Directory(p.join(tempRoot.path, 'writing-studio-data'));
    service = WritingStudioService(dataRoot: dataRoot);
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  group('WritingStudioService · 项目创建与外部目录挂载', () {
    test('写作工坊 2.0 统一空白项目创建（零强制模板文件）与自由资料区 CRUD / 持久化', () async {
      final project = await service.createProject(
        name: '雾港夜行记',
        customParentDir: p.join(tempRoot.path, 'books'),
      );
      expect(project.autoIndexEnabled, isTrue);
      final blankSnap = await service.inspectWorkspace(project);
      expect(blankSnap.personaPath, isNull);
      expect(blankSnap.notePath, isNull);
      expect(blankSnap.outlinePath, isNull);
      expect(blankSnap.indexPath, isNull);
      expect(blankSnap.freeNodes, isEmpty);
      expect(blankSnap.chapters, isEmpty);
      expect(blankSnap.workspaceTreeMapText, contains('<workspace_tree'));

      // 自由资料区按需新建分组、文档、索引、草稿纸、作品切换器，并验证拖拽移入与防环
      final folder = await service.createFreeFolder(project, name: '世界设定');
      final doc = await service.createFreeDocument(
        project,
        name: '主角小传.md',
        kind: WritingFreeNodeKind.doc,
        parentFolderId: folder.created.id,
      );
      final customIdx = await service.createFreeDocument(
        project,
        name: '全书事实表.md',
        kind: WritingFreeNodeKind.indexDoc,
        relativePath: '全书事实表.md',
      );
      final pad = await service.createFreeDocument(
        project,
        name: '临时草稿.txt',
        kind: WritingFreeNodeKind.scratchpad,
        wordLimit: 3000,
      );
      final book = await service.createBookNode(project, name: '第一卷_雾港');

      // 把草稿纸拖进「世界设定」分组，并折叠再展开
      await service.moveFreeNode(
        project,
        nodeId: pad.created.id,
        targetParentId: folder.created.id,
      );
      await service.toggleFreeFolderExpanded(project, folder.created.id);
      await service.renameFreeNode(project, doc.created.id, '主角档案');

      final snap = await service.inspectWorkspace(project, world: book.bookKey);
      expect(snap.indexRelativePaths, contains(customIdx.relativePath));
      final loadedFolder = snap.freeNodes.firstWhere(
        (n) => n.id == folder.created.id,
      );
      expect(loadedFolder.expanded, isFalse);
      expect(loadedFolder.children.length, 2);
      expect(loadedFolder.children.first.label, '主角档案');
      expect(snap.workspaceTreeMapText, contains('[book:active] ${book.bookKey}'));

      // 在新建作品下创建首章，落到 正文/<bookKey>/01_雨夜来电.md
      final rel = await service.createNextChapter(
        project,
        world: book.bookKey,
        title: '雨夜来电',
      );
      expect(rel, '正文/${book.bookKey}/01_雨夜来电.md');
      final snap2 = await service.inspectWorkspace(project, world: book.bookKey);
      expect(snap2.chapters.length, 1);
      expect(snap2.chapters.first.number, 1);
      expect(snap2.chapters.first.numberLabel, '01');
      expect(snap2.chapters.first.displayTitle, '雨夜来电');

      // 灵活资料员写锁：放行自由资料区标记为 indexDoc 的自定义路径，同时严禁写入正文与普通文档
      await service.writeTextFile(
        project,
        '全书事实表.md',
        '# 事实表\n\n已收录：01–01\n',
        archivistOnly: true,
        allowedIndexPaths: snap2.indexRelativePaths,
      );
      await expectLater(
        service.writeTextFile(
          project,
          rel,
          'hack body',
          archivistOnly: true,
          allowedIndexPaths: snap2.indexRelativePaths,
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('显式请求旧版脚手架时仍可生成完整 UTF-8 LF 骨架', () async {
      final project = await service.createProject(
        name: '经典骨架测试',
        kind: WritingProjectKind.singleBook,
        customParentDir: p.join(tempRoot.path, 'books'),
        createStarterScaffold: true,
      );
      expect(project.kind, WritingProjectKind.singleBook);
      final snap = await service.inspectWorkspace(project);
      expect(snap.personaPath, '人设.md');
      expect(snap.notePath, 'note.md');
      expect(snap.outlinePath, '大纲.md');
      expect(snap.indexPath, '资料/索引.md');
      expect(snap.chapters, isEmpty);
    });

    test('外部挂载系列多世界目录（类 E:\\A.I\\Novel 结构）零污染且自动识别多世界', () async {
      final extDir = Directory(p.join(tempRoot.path, 'external_novel'));
      await Directory(p.join(extDir.path, '正文', '奈落')).create(recursive: true);
      await Directory(p.join(extDir.path, '正文', '泊舟')).create(recursive: true);
      await Directory(p.join(extDir.path, '大纲')).create(recursive: true);
      await Directory(p.join(extDir.path, '资料')).create(recursive: true);
      await File(p.join(extDir.path, 'mio.md')).writeAsString('# 澪\n主角基准设定\n');
      await File(p.join(extDir.path, 'note.md')).writeAsString('当前计划：推进第一部\n');
      await File(p.join(extDir.path, '大纲', '奈落.md')).writeAsString(
        '## 第一部：初入深渊（01–02）\n第一部走向说明\n',
      );
      await File(p.join(extDir.path, '资料', '奈落.md')).writeAsString(
        '已收录：01–01\n\n## 人物\n- 澪：银发（01:3）\n',
      );
      await File(p.join(extDir.path, '正文', '奈落', '01_坠落.md')).writeAsString(
        '# 第一章 坠落\n\n雨水顺着铁梯往下滴。\n\n她抬头看见那盏灯。\n',
      );
      await File(p.join(extDir.path, '正文', '奈落', '02_回声.md')).writeAsString(
        '# 第二章 回声\n\n电梯停在了十三层。\n',
      );

      final beforeEntries = extDir.listSync().map((e) => p.basename(e.path)).toSet();
      final project = await service.mountExternalFolder(extDir.path);
      final afterEntries = extDir.listSync().map((e) => p.basename(e.path)).toSet();

      expect(project.kind, WritingProjectKind.series);
      expect(afterEntries, equals(beforeEntries), reason: '挂载外部目录绝不能写入多余配置');

      final snap = await service.inspectWorkspace(project, world: '奈落');
      expect(snap.worlds, containsAll(['奈落', '泊舟']));
      expect(snap.personaPath, 'mio.md');
      expect(snap.chapters.length, 2);
      expect(snap.indexedChapterCount, 1);
      expect(snap.chapters[0].indexed, isTrue);
      expect(snap.chapters[1].indexed, isFalse);

      // 切片备稿：包含人设、note、大纲当前节与上章末尾
      final prep = await service.buildPrepText(
        project,
        world: '奈落',
        outlineQueries: const ['第一部'],
        indexQueries: const ['人物'],
        tailLines: 10,
      );
      expect(prep, contains('主角基准设定'));
      expect(prep, contains('当前计划：推进第一部'));
      expect(prep, contains('电梯停在了十三层'));
      expect(prep, contains('第一部走向说明'));
      expect(prep, contains('银发（01:3）'));
    });
  });

  group('WritingStudioService · 资料员物理写锁与安全边界', () {
    test('archivistOnly 严格拒绝写入正文/大纲/note/越界路径/zip，仅放行 资料/', () async {
      final project = await service.createProject(
        name: '边界测试',
        kind: WritingProjectKind.singleBook,
        customParentDir: p.join(tempRoot.path, 'books'),
      );
      await service.createNextChapter(
        project,
        world: project.name,
        title: '测试章',
      );

      // 放行 资料/ 写入
      final okWrite = await service.writeTextFile(
        project,
        '资料/索引.md',
        '已收录：01–01\n',
        archivistOnly: true,
      );
      expect(okWrite.relativePath, '资料/索引.md');

      // 拒绝写入正文、大纲、草稿纸、越界路径与 zip
      for (final forbidden in [
        '正文/01_测试章.md',
        '大纲.md',
        'note.md',
        '../escape.md',
        '资料/../正文/01_测试章.md',
        '资料/archive.zip',
      ]) {
        await expectLater(
          service.writeTextFile(
            project,
            forbidden,
            'hack',
            archivistOnly: true,
          ),
          throwsA(anyOf(isA<StateError>(), isA<Exception>(), isA<ArgumentError>())),
          reason: '资料员绝不可写入 $forbidden',
        );
      }
    });
  });

  group('WritingStudioService · 校验修复、搜索、Diff 与原生 EPUB/TXT 导出', () {
    test('检测 BOM / CRLF / note 超限 / 跳号，fix=true 自动修复编码与行尾', () async {
      final project = await service.createProject(
        name: '格式测试',
        kind: WritingProjectKind.singleBook,
        customParentDir: p.join(tempRoot.path, 'books'),
      );
      // 写入带 UTF-8 BOM + CRLF 的 01 章与跳号 03 章
      final ch1 = File(p.join(project.rootPath, '正文', '01_一.md'));
      await ch1.writeAsBytes([
        0xEF,
        0xBB,
        0xBF,
        ...utf8.encode('# 第一章 一\r\n\r\n正文第一段。\r\n'),
      ]);
      final ch3 = File(p.join(project.rootPath, '正文', '03_三.md'));
      await ch3.writeAsString('# 第三章 三\n\n跳号测试。\n');
      await File(
        p.join(project.rootPath, 'note.md'),
      ).writeAsString('字' * 5100);

      final before = await service.checkWorkspace(project, fix: false);
      expect(before.ok, isFalse);
      expect(before.noteChars, 5100);
      expect(before.issues.any((i) => i.message.contains('BOM')), isTrue);
      expect(before.issues.any((i) => i.message.contains('CRLF')), isTrue);
      expect(before.issues.any((i) => i.message.contains('断档')), isTrue);
      expect(before.issues.any((i) => i.message.contains('5000')), isTrue);

      final after = await service.checkWorkspace(project, fix: true);
      expect(after.fixedCount, greaterThanOrEqualTo(1));
      final rawBytes = await ch1.readAsBytes();
      expect(rawBytes.take(3).toList(), isNot([0xEF, 0xBB, 0xBF]));
      expect(utf8.decode(rawBytes).contains('\r\n'), isFalse);
    });

    test('位置清单解析、LCS Diff 计算与原生 EPUB 3 / TXT 导出验证', () async {
      final project = await service.createProject(
        name: '导出之书',
        kind: WritingProjectKind.singleBook,
        customParentDir: p.join(tempRoot.path, 'books'),
      );
      await service.writeTextFile(
        project,
        '正文/01_启程.md',
        '# 第一章 启程\n\n她推开木门，风卷进雨丝。\n\n手里攥着一枚黄铜钥匙。\n',
      );
      await service.writeTextFile(
        project,
        '正文/02_夜航.md',
        '# 第二章 夜航\n\n灯塔在雾里闪烁了三次。\n',
      );

      final snap = await service.inspectWorkspace(project);
      final locs = WritingStudioService.extractLocationsFromText(
        '结论：钥匙首次出现于第一章（01:21–31）。\n位置清单：\n[正文/01_启程.md:3-5](正文/01_启程.md:3-5)\n',
        chapters: snap.chapters,
      );
      expect(locs.length, 2);
      expect(locs[0].relativePath, '正文/01_启程.md');
      expect(locs[0].startLine, 3);
      expect(locs[0].endLine, 5);
      expect(locs[1].startLine, 21);
      expect(locs[1].endLine, 31);

      final diff = WritingStudioService.computeDiffLines(
        '第一行\n旧句\n第三行\n',
        '第一行\n新句\n第三行\n',
      );
      expect(diff.any((d) => d.kind == WritingDiffLineKind.removed && d.text == '旧句'), isTrue);
      expect(diff.any((d) => d.kind == WritingDiffLineKind.added && d.text == '新句'), isTrue);

      final exported = await service.exportBook(project);
      expect(exported.chapterCount, 2);
      expect(await File(exported.txtPath).exists(), isTrue);
      expect(await File(exported.epubPath).exists(), isTrue);

      final txt = await File(exported.txtPath).readAsString();
      expect(txt, contains('第一章 启程'));
      expect(txt, contains('灯塔在雾里闪烁了三次'));

      final epubBytes = await File(exported.epubPath).readAsBytes();
      final archive = ZipDecoder().decodeBytes(epubBytes);
      final names = archive.files.map((f) => f.name).toSet();
      expect(names, contains('mimetype'));
      expect(names, contains('META-INF/container.xml'));
      expect(names, contains('OEBPS/content.opf'));
      expect(names, contains('OEBPS/chap_001.xhtml'));
      expect(names, contains('OEBPS/chap_002.xhtml'));
    });

    test('真实工作区只读挂载自检（若本机存在 E:/A.I/Novel 则验证扫描与切片备稿，零写入）', () async {
      final realDir = Directory('E:/A.I/Novel');
      if (!await realDir.exists()) return;

      final project = await service.mountExternalFolder(realDir.path);
      expect(project.kind, WritingProjectKind.series);
      final snap = await service.inspectWorkspace(project, world: '奈落');
      expect(snap.worlds, containsAll(['伊奥斯', '奈落', '忘忧夜市', '泊舟']));
      expect(snap.personaPath, 'mio.md');
      expect(snap.notePath, 'note.md');
      expect(snap.outlinePath, '大纲/奈落.md');
      expect(snap.indexPath, '资料/奈落.md');
      expect(snap.chapters.length, greaterThanOrEqualTo(75));
      expect(snap.indexedChapterCount, greaterThanOrEqualTo(75));
      expect(snap.parts.length, 8);

      final prep = await service.buildPrepText(
        project,
        world: '奈落',
        outlineQueries: const ['形式'],
        indexQueries: const ['人物'],
        tailLines: 20,
      );
      expect(prep, contains('mio.md'));
      expect(prep, contains('note.md'));
      expect(
        prep.length,
        lessThan(snap.totalWords ~/ 4),
        reason: '切片备稿应远小于 40 万字全书',
      );
    });

    test('registry 持久化保留自选系统字体、引擎分栏、分屏状态与全局/项目文风指令', () async {
      final project = (await service.createProject(
        name: '偏好回环测试',
      )).copyWith(
        autoIndexEnabled: false,
        styleInstruction: '冷峻第三人称',
        lastOpenedDocPath: '正文/01_一.md',
      );
      await service.saveRegistry(
        projects: [project],
        activeProjectId: project.id,
        docFontFamily: 'SimSun',
        engineMode: WritingEngineMode.nai,
        globalStyleInstruction: '少用感叹号',
        splitViewEnabled: true,
        splitRatio: 0.42,
      );
      final loaded = await service.loadRegistry();
      expect(loaded.projects.length, 1);
      expect(loaded.activeProjectId, project.id);
      expect(loaded.docFontFamily, 'SimSun');
      expect(loaded.engineMode, WritingEngineMode.nai);
      expect(loaded.globalStyleInstruction, '少用感叹号');
      expect(loaded.splitViewEnabled, isTrue);
      expect(loaded.splitRatio, closeTo(0.42, 0.001));
      expect(loaded.projects.first.autoIndexEnabled, isFalse);
      expect(loaded.projects.first.styleInstruction, '冷峻第三人称');
      expect(loaded.projects.first.lastOpenedDocPath, '正文/01_一.md');
    });
  });
}
