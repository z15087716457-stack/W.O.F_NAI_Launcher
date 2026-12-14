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

  group('WritingStudioService · 原稿保护', () {
    const path = '正文/01_开篇.md';
    late WritingProjectEntry project;

    setUp(() async {
      project = await service.createProject(name: '第一部');
      await service.writeTextFile(project, path, 'original');
    });

    test('显式新建和路径别名都不能替换已有章节', () async {
      const alias = '资料/../正文/01_开篇.md';
      expect(await service.isExistingBodyChapter(project, alias), isTrue);
      await expectLater(
        service.createFreeDocument(
          project,
          name: '开篇',
          kind: WritingFreeNodeKind.doc,
          relativePath: alias,
          initialContent: 'replacement',
        ),
        throwsA(isA<WritingWriteConflict>()),
      );
      expect(await service.readTextFile(project, path), 'original');
    });

    test('GBK 旧稿含 CRLF 时，自动修复和普通写回都保留原始字节', () async {
      const bytes = [35, 32, 0xd6, 0xd0, 0xce, 0xc4, 13, 10];
      final file = service.resolveSafeFile(project, path);
      await file.writeAsBytes(bytes);
      final report = await service.checkWorkspace(project, fix: true);
      expect(report.fixedCount, 0);
      expect(
        report.issues.any((issue) => issue.message.contains('UTF-8')),
        isTrue,
      );
      await expectLater(
        service.writeTextFile(project, path, 'new'),
        throwsA(isA<WritingWriteConflict>()),
      );
      expect(await file.readAsBytes(), bytes);
    });

    test('创建分卷后可切回直铺正文，两个卷各自续写', () async {
      final book = await service.createBookNode(project, name: '续篇');
      final original = await service.inspectWorkspace(
        project,
        world: project.name,
      );
      expect(original.chapters.single.relativePath, path);
      expect(original.worlds, [project.name, book.bookKey]);
      expect(
        WritingStudioService.collectBookKeys(original.freeNodes),
        unorderedEquals(original.worlds),
      );
      expect(
        await service.createNextChapter(
          project,
          world: project.name,
          title: '初见',
        ),
        '正文/02_初见.md',
      );
      expect(
        await service.createNextChapter(
          project,
          world: book.bookKey,
          title: '重逢',
        ),
        '正文/续篇/01_重逢.md',
      );
      final exported = await service.exportBook(project, world: project.name);
      expect(exported.chapterCount, 2);
      final text = await File(exported.txtPath).readAsString();
      expect(text, contains('初见'));
      expect(text, isNot(contains('重逢')));
    });
  });

  group('WritingStudioService · 项目创建与外部目录挂载', () {
    test('跨层排序只修改树，新服务仍能按原路径取回文件', () async {
      final project = await service.createProject(name: '排序');
      final a = (await service.createFreeFolder(project, name: 'A')).created;
      final b = (await service.createFreeFolder(project, name: 'B')).created;
      final doc = await service.createFreeDocument(
        project,
        name: '线索.md',
        kind: WritingFreeNodeKind.doc,
        parentFolderId: a.id,
      );
      await service.writeTextFile(project, doc.relativePath, '原文');
      await service.moveFreeNode(project, nodeId: b.id, targetIndex: 0);
      await service.moveFreeNode(
        project,
        nodeId: doc.created.id,
        targetIndex: 1,
      );
      final reopened = WritingStudioService(dataRoot: dataRoot);
      final snap = await reopened.inspectWorkspace(project);
      expect(snap.freeNodes.map((n) => n.id), [b.id, doc.created.id, a.id]);
      expect(snap.freeNodes[1].relativePath, doc.relativePath);
      expect(await reopened.readTextFile(project, doc.relativePath), '原文');
      await reopened.moveFreeNode(project, nodeId: a.id, targetParentId: b.id);
      await reopened.moveFreeNode(project, nodeId: b.id, targetParentId: a.id);
      final persisted = await service.loadSavedFreeTree(project.id);
      expect(persisted!.first.children.single.id, a.id);
    });

    test('写作工坊 2.0 统一空白项目创建（零强制模板文件）与自由资料区 CRUD / 持久化', () async {
      final project = await service.createProject(
        name: '雾港夜行记',
        customParentDir: p.join(tempRoot.path, 'books'),
      );
      final legacy = WritingProjectEntry.fromJson({
        ...project.toJson(),
        'autoIndexEnabled': true,
      });
      expect(legacy.toJson(), isNot(contains('autoIndexEnabled')));
      expect(legacy.archivistEnabled, project.archivistEnabled);
      expect(project.noteLimit, 15000);
      expect(
        WritingProjectEntry.fromJson({
          ...project.toJson(),
          'noteLimit': 5000,
        }).noteLimit,
        15000,
      );
      expect(
        WritingProjectEntry.fromJson({
          ...project.toJson(),
          'noteLimit': 9000,
        }).noteLimit,
        9000,
      );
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

      // 把草稿纸拖进「世界设定」分组，并折叠分组
      await service.moveFreeNode(
        project,
        nodeId: pad.created.id,
        targetParentId: folder.created.id,
      );
      await service.saveFolderExpansion(
        await service.inspectWorkspace(project),
        folder.created.id,
        false,
      );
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

    test('直铺作品与新增作品独立，兼容旧侧栏，保留自定限额和折叠排序', () async {
      final project = await service.createProject(name: '直铺');
      await service.createNextChapter(project, world: '直铺', title: '开篇');
      await service.writeTextFile(project, 'note.md', '旧书记录');
      await service.saveFreeTree(project.id, const [
        WritingFreeNode(
          id: 'file_note.md',
          kind: WritingFreeNodeKind.scratchpad,
          label: '旧书笔记',
          relativePath: 'note.md',
          wordLimit: 5000,
        ),
      ]);
      final root = await service.inspectWorkspace(project);
      expect(root.noteLimit, 15000);
      expect(root.freeNodes.single.badgeText, '4/15000');
      expect(await service.buildStatusText(project), isNot(contains('旧书记录')));
      expect(
        await service.readTextFile(project, root.notePath!),
        contains('旧书记录'),
      );
      await service.createBookNode(project, name: '新书');
      final other = project.copyWith(activeWorld: '新书');
      final created = await service.createFreeDocument(
        other,
        name: '新书.md',
        kind: WritingFreeNodeKind.scratchpad,
        wordLimit: 7000,
        initialContent: '独立记录',
      );
      expect(created.relativePath, '草稿纸/新书.md');
      final current = await service.inspectWorkspace(other);
      expect(current.noteLimit, 7000);
      expect(current.noteCharCount, 4);
      expect(current.freeNodes.last.children.single.wordLimit, 7000);
      expect((await service.checkWorkspace(other)).noteLimit, 7000);
      expect(await service.readTextFile(other, 'note.md'), '旧书记录');
      await service.saveFolderExpansion(
        current,
        current.freeNodes.last.id,
        false,
      );
      await service.writeTextFile(
        other,
        created.relativePath,
        '独立记录2',
        reason: WritingVersionReason.writer,
      );
      final updated = await service.inspectWorkspace(other);
      expect(updated.freeNodes.last.expanded, isFalse);
      expect(updated.freeNodes.last.children.single.badgeText, '5/7000');
      expect(
        (await service.inspectWorkspace(project, world: '直铺')).notePath,
        'note.md',
      );
    });

    test('系列模板的草稿按书创建，软上限不截断、不算校验错误', () async {
      final project = await service.createProject(
        name: '长篇',
        kind: WritingProjectKind.series,
        initialWorldName: '卷一',
        createStarterScaffold: true,
      );
      final snap = await service.inspectWorkspace(project);
      expect(snap.notePath, '草稿纸/卷一.md');
      final text = '记' * 15000;
      final overLimit = '$text尾';
      await service.writeTextFile(project, snap.notePath!, text);
      expect((await service.checkWorkspace(project)).noteOverLimit, isFalse);
      await service.writeTextFile(project, snap.notePath!, overLimit);
      final report = await service.checkWorkspace(project, fix: true);
      expect(report.ok, isTrue);
      expect(report.noteOverLimit, isTrue);
      expect(report.noteChars, 15001);
      expect(await service.readTextFile(project, snap.notePath!), overLimit);
      expect(
        await service.buildStatusText(project),
        isNot(contains(overLimit)),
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

      // 旧的共用 note.md 仅保留在侧栏，挂载和查询均不替作者分配给任意作品。
      expect(snap.notePath, isNull);
      expect(snap.noteTarget, '草稿纸/奈落.md');
      expect(snap.workspaceTreeMapText, isNot(contains('note.md')));
      final oldNote = snap.freeNodes.singleWhere(
        (n) => n.relativePath == 'note.md',
      );
      expect(oldNote.kind, WritingFreeNodeKind.doc);
      expect(oldNote.label, 'note.md');
      expect(
        (await service.searchFiles(project, '推进第一部', world: '奈落')).hitCount,
        0,
      );
      expect(
        await service.buildStatusText(project, world: '奈落'),
        isNot(contains('当前计划：推进第一部')),
      );
      expect(await Directory(p.join(extDir.path, '草稿纸')).exists(), isFalse);
      expect(await service.readTextFile(project, 'note.md'), '当前计划：推进第一部\n');

      final toc = await service.buildTocText(project, world: '奈落');
      expect(toc, contains('第一部：初入深渊'));
      expect(toc, contains('人物'));
      expect(toc, isNot(contains('第一部走向说明')));
      for (final (path, line, fact) in [
        (snap.personaPath!, 2, '主角基准设定'),
        (snap.outlinePath!, 2, '第一部走向说明'),
        (snap.indexPath!, 4, '银发（01:3）'),
        (snap.chapters.last.relativePath, 3, '电梯停在了十三层'),
      ]) {
        final slice = await service.readLinesFormatted(
          project,
          path,
          startLine: line,
          endLine: line,
        );
        expect(slice.formatted, contains(fact));
        expect(slice.formatted.split('\n'), hasLength(2));
      }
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
        '草稿纸/奈落.md',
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
    test('检测 BOM / CRLF / 跳号，旧的 5000 字草稿限制不再生效', () async {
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
      expect(before.noteOverLimit, isFalse);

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

    test('多世界长篇按需查阅，状态和草稿按作品隔离', () async {
      final realDir = Directory(p.join(tempRoot.path, 'series'));
      for (final name in ['伊奥斯', '奈落', '忘忧夜市', '泊舟']) {
        await Directory(
          p.join(realDir.path, '正文', name),
        ).create(recursive: true);
      }
      for (final name in ['大纲', '资料']) {
        await Directory(p.join(realDir.path, name)).create();
      }
      await File(p.join(realDir.path, 'mio.md')).writeAsString('# 主角');
      await File(p.join(realDir.path, 'note.md')).writeAsString('原共用计划');
      await Directory(p.join(realDir.path, '草稿纸')).create();
      await File(p.join(realDir.path, '草稿纸', '奈落.md')).writeAsString('奈落写作计划');
      await File(p.join(realDir.path, '草稿纸', '泊舟.md')).writeAsString('泊舟写作计划');
      await File(p.join(realDir.path, '大纲', '奈落.md')).writeAsString(
        [
          for (var part = 1; part <= 8; part++)
            '## 第${"一二三四五六七八"[part - 1]}部　形式（${(part * 10 - 9).toString().padLeft(2, "0")}–${part * 10}）\n概要',
        ].join('\n'),
      );
      await File(
        p.join(realDir.path, '资料', '奈落.md'),
      ).writeAsString('已收录：01–80\n\n## 人物\n- 主角（01:3）\n');
      for (var n = 1; n <= 80; n++) {
        await File(
          p.join(
            realDir.path,
            '正文',
            '奈落',
            '${n.toString().padLeft(2, "0")}_夜航.md',
          ),
        ).writeAsString('星光落在船头。\n' * 720);
      }

      final project = await service.mountExternalFolder(realDir.path);
      expect(project.kind, WritingProjectKind.series);
      final snap = await service.inspectWorkspace(project, world: '奈落');
      expect(snap.worlds, containsAll(['伊奥斯', '奈落', '忘忧夜市', '泊舟']));
      expect(snap.personaPath, 'mio.md');
      expect(snap.notePath, '草稿纸/奈落.md');
      expect(
        snap.workspaceTreeMapText,
        contains('[scratchpad] 草稿纸/奈落.md (6/15000)'),
      );
      expect(snap.workspaceTreeMapText, isNot(contains('草稿纸/泊舟.md')));
      expect(snap.outlinePath, '大纲/奈落.md');
      expect(snap.indexPath, '资料/奈落.md');
      expect(snap.chapters.length, greaterThanOrEqualTo(75));
      expect(snap.indexedChapterCount, greaterThanOrEqualTo(75));
      expect(snap.parts.length, 8);

      final note = await service.readLinesFormatted(
        project,
        snap.notePath!,
        endLine: 1,
      );
      expect(note.formatted, contains('奈落写作计划'));
      expect(note.formatted, isNot(contains('泊舟写作计划')));
      expect(note.formatted, isNot(contains('原共用计划')));
      final hits = await service.searchFiles(project, '写作计划', world: '泊舟');
      expect(hits.locations.single.relativePath, '草稿纸/泊舟.md');
      final status = await service.buildStatusText(project, world: '泊舟');
      expect(status, contains('草稿纸/泊舟.md：6/15000'));
      expect(status, isNot(contains('草稿纸/奈落.md')));
      expect(
        status.length + note.formatted.length,
        lessThan(snap.totalWords ~/ 4),
        reason: '概况与按需查阅的片段应远小于 40 万字全书',
      );
    });

    test('registry 持久化保留自选系统字体、引擎分栏、分屏状态、主笔前后指令与旧项目数据', () async {
      final project = (await service.createProject(
        name: '偏好回环测试',
      )).copyWith(styleInstruction: '冷峻第三人称', lastOpenedDocPath: '正文/01_一.md');
      await service.saveRegistry(
        projects: [project],
        activeProjectId: project.id,
        docFontFamily: 'SimSun',
        engineMode: WritingEngineMode.nai,
        writerPromptPrefix: '以当代为背景',
        globalStyleInstruction: '少用感叹号',
        splitViewEnabled: true,
        splitRatio: 0.42,
      );
      final loaded = await service.loadRegistry();
      expect(loaded.projects.length, 1);
      expect(loaded.activeProjectId, project.id);
      expect(loaded.docFontFamily, 'SimSun');
      expect(loaded.engineMode, WritingEngineMode.nai);
      expect(loaded.writerPromptPrefix, '以当代为背景');
      expect(loaded.globalStyleInstruction, '少用感叹号');
      expect(loaded.splitViewEnabled, isTrue);
      expect(loaded.splitRatio, closeTo(0.42, 0.001));
      expect(
        loaded.projects.first.toJson(),
        isNot(contains('autoIndexEnabled')),
      );
      expect(loaded.projects.first.styleInstruction, '冷峻第三人称');
      expect(loaded.projects.first.lastOpenedDocPath, '正文/01_一.md');
    });
  });
}
