import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../models/writing_studio/writing_studio_models.dart';

/// 写作工坊本地文件系统与确定性工具引擎：
/// - 完整替代外部备稿/字数/导出脚本，纯本地 Markdown 目录直连，不污染外部 Git 工作区；
/// - 同时兼容「系列多世界合集」（如 `E:\A.I\Novel`）与「单书独立项目」；
/// - 工具写入层原生强制路径越界拦截、UTF-8 无 BOM + LF 换行，以及资料员 `资料/` 目录硬写锁。
class WritingStudioService {
  WritingStudioService({required Directory dataRoot}) : _dataRoot = dataRoot;

  final Directory _dataRoot;
  static const _uuid = Uuid();
  static const List<int> _utf8Bom = [0xEF, 0xBB, 0xBF];

  static final RegExp chapterFileRe = RegExp(r'^(\d{2,})_(.+)\.md$');
  static final RegExp indexAuxRe = RegExp(r'_(图鉴草稿|.*检查)$');
  static final RegExp _mdHeadingPrefixRe = RegExp(r'^\s*#+\s*', multiLine: true);
  static final RegExp _mdRuleLineRe = RegExp(
    r'^\s*(-{3,}|\*{3,})\s*$',
    multiLine: true,
  );
  static final RegExp _mdInlineNoiseRe = RegExp(r'[*`>]');
  static final RegExp _nonWhitespaceRe = RegExp(r'\S');
  static final RegExp _sectionHeadingRe = RegExp(r'^(#{1,6})\s+(.+?)\s*$');
  static final RegExp _partHeaderRe = RegExp(
    r'^(第[一二三四五六七八九十百零\d]+[部卷篇][　\s]+.+)$',
  );
  static final RegExp _chapterRefInOutlineRe = RegExp(
    r'(?:^|\D)(\d{2,})_[^\s`）)]+\.md|^###\s*(\d{2,})\s*[｜|]|(?:\(|（)(\d{2,})[–\-—~](\d{2,})(?:\)|）)',
    multiLine: true,
  );
  static final RegExp _indexChapSummaryRe = RegExp(
    r'^###\s*(\d{2,})_([^\n（(]+)(?:[（(]([^）)\n]+)[）)])?',
    multiLine: true,
  );
  static final RegExp _locationLineRe = RegExp(
    r'([^\s:`()\[\]<>]+?\.(?:md|txt)):(\d+)(?:[–\-—](\d+))?',
  );
  static final RegExp _shortRefRe = RegExp(
    r'[（(](\d{2,}):(\d+)(?:[–\-—](\d+))?[）)]',
  );

  Directory get managedProjectsDir =>
      Directory(p.join(_dataRoot.path, 'projects'));

  Directory projectSessionDir(String projectId) =>
      Directory(p.join(_dataRoot.path, 'sessions', projectId));

  File get registryFile => File(p.join(_dataRoot.path, 'registry.json'));

  File freeTreeFile(String projectId) =>
      File(p.join(_dataRoot.path, 'trees', '$projectId.json'));

  /// 读取已登记的全部写作项目及偏好（文档字体、Pi/NAI 引擎分栏、全局文风指令、分屏状态）。
  Future<
    ({
      List<WritingProjectEntry> projects,
      String? activeProjectId,
      String? docFontFamily,
      WritingEngineMode engineMode,
      String globalStyleInstruction,
      bool splitViewEnabled,
      double splitRatio,
    })
  >
  loadRegistry() async {
    const empty = (
      projects: <WritingProjectEntry>[],
      activeProjectId: null,
      docFontFamily: null,
      engineMode: WritingEngineMode.pi,
      globalStyleInstruction: '',
      splitViewEnabled: false,
      splitRatio: 0.48,
    );
    try {
      if (!await registryFile.exists()) return empty;
      final raw = await registryFile.readAsString();
      if (raw.trim().isEmpty) return empty;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return empty;
      final list = <WritingProjectEntry>[];
      final rawProjects = decoded['projects'];
      if (rawProjects is List) {
        for (final item in rawProjects) {
          if (item is Map) {
            final entry = WritingProjectEntry.fromJson(
              Map<String, dynamic>.from(item),
            );
            if (entry.id.isNotEmpty && entry.rootPath.isNotEmpty) {
              list.add(entry);
            }
          }
        }
      }
      final activeId = decoded['activeProjectId'] as String?;
      final rawFont = (decoded['docFontFamily'] as String?)?.trim();
      final docFontFamily = (rawFont != null && rawFont.isNotEmpty)
          ? rawFont
          : null;
      final engineMode = WritingEngineMode.fromName(
        decoded['engineMode'] as String?,
      );
      final globalStyleInstruction =
          (decoded['globalStyleInstruction'] as String?) ?? '';
      final splitViewEnabled = decoded['splitViewEnabled'] == true;
      final splitRatio = ((decoded['splitRatio'] as num?)?.toDouble() ?? 0.48)
          .clamp(0.28, 0.72);
      return (
        projects: list,
        activeProjectId: activeId,
        docFontFamily: docFontFamily,
        engineMode: engineMode,
        globalStyleInstruction: globalStyleInstruction,
        splitViewEnabled: splitViewEnabled,
        splitRatio: splitRatio,
      );
    } catch (_) {
      return empty;
    }
  }

  /// 持久化项目登记表与写作工坊偏好（原子替换）。
  Future<void> saveRegistry({
    required List<WritingProjectEntry> projects,
    required String? activeProjectId,
    String? docFontFamily,
    WritingEngineMode engineMode = WritingEngineMode.pi,
    String globalStyleInstruction = '',
    bool splitViewEnabled = false,
    double splitRatio = 0.48,
  }) async {
    await _dataRoot.create(recursive: true);
    final payload = const JsonEncoder.withIndent('  ').convert({
      'version': 2,
      'activeProjectId': activeProjectId,
      'docFontFamily': docFontFamily,
      'engineMode': engineMode.name,
      'globalStyleInstruction': globalStyleInstruction,
      'splitViewEnabled': splitViewEnabled,
      'splitRatio': splitRatio.clamp(0.28, 0.72),
      'projects': [for (final item in projects) item.toJson()],
    });
    final tmp = File('${registryFile.path}.tmp');
    await tmp.writeAsString('$payload\n', flush: true);
    if (await registryFile.exists()) {
      await registryFile.delete();
    }
    await tmp.rename(registryFile.path);
  }

  /// 自动探测本地文件夹属于「系列多世界」还是「单书项目」。
  Future<WritingProjectKind> detectProjectKind(String rootPath) async {
    final bodyDir = Directory(p.join(rootPath, '正文'));
    if (await bodyDir.exists()) {
      var hasSubDir = false;
      var hasTopMd = false;
      await for (final entity in bodyDir.list(followLinks: false)) {
        if (entity is Directory) hasSubDir = true;
        if (entity is File && entity.path.toLowerCase().endsWith('.md')) {
          hasTopMd = true;
        }
      }
      if (hasSubDir) return WritingProjectKind.series;
      if (hasTopMd) return WritingProjectKind.singleBook;
    }
    if (await Directory(p.join(rootPath, '世界图鉴')).exists() ||
        await Directory(p.join(rootPath, '大纲')).exists()) {
      return WritingProjectKind.series;
    }
    return WritingProjectKind.singleBook;
  }

  /// 挂载电脑上已有的本地写作工作区（如 `E:\A.I\Novel`），不改动原目录任何文件。
  Future<WritingProjectEntry> mountExternalFolder(
    String folderPath, {
    String? customName,
  }) async {
    final normalized = p.normalize(p.absolute(folderPath));
    final dir = Directory(normalized);
    if (!await dir.exists()) {
      throw FileSystemException('目录不存在', normalized);
    }
    final kind = await detectProjectKind(normalized);
    final name = (customName?.trim().isNotEmpty == true)
        ? customName!.trim()
        : p.basename(normalized);
    final now = DateTime.now();
    final draft = WritingProjectEntry(
      id: 'wp_${_uuid.v4().substring(0, 12)}',
      name: name,
      rootPath: normalized,
      kind: kind,
      isExternalMount: true,
      createdAt: now,
      updatedAt: now,
    );
    final worlds = await listWorlds(draft);
    return draft.copyWith(
      activeWorld: worlds.isNotEmpty ? worlds.first : null,
    );
  }

  /// 在启动器托管目录（或指定父目录）新建统一空白写作项目（默认仅创建根目录与 `正文/`，不强塞固定模板文件）。
  Future<WritingProjectEntry> createProject({
    required String name,
    WritingProjectKind kind = WritingProjectKind.singleBook,
    String? initialWorldName,
    String? customParentDir,
    bool createStarterScaffold = false,
  }) async {
    final cleanName = name.trim().isEmpty ? '未命名作品' : name.trim();
    final safeFolder = _sanitizeFolderName(cleanName);
    final baseDir = customParentDir != null && customParentDir.trim().isNotEmpty
        ? Directory(customParentDir.trim())
        : managedProjectsDir;
    await baseDir.create(recursive: true);

    var targetPath = p.join(baseDir.path, safeFolder);
    var suffix = 2;
    while (await Directory(targetPath).exists()) {
      targetPath = p.join(baseDir.path, '${safeFolder}_$suffix');
      suffix++;
    }
    await Directory(targetPath).create(recursive: true);

    final now = DateTime.now();
    final world = kind == WritingProjectKind.series
        ? ((initialWorldName?.trim().isNotEmpty == true)
              ? initialWorldName!.trim()
              : '第一世界')
        : cleanName;

    if (!createStarterScaffold) {
      // 写作工坊 2.0 统一空白书桌：仅建干净的 `正文/`，自由资料区留白交由作者或模型按需生长
      await Directory(p.join(targetPath, '正文')).create(recursive: true);
      return WritingProjectEntry(
        id: 'wp_${_uuid.v4().substring(0, 12)}',
        name: cleanName,
        rootPath: p.normalize(p.absolute(targetPath)),
        kind: WritingProjectKind.singleBook,
        isExternalMount:
            customParentDir != null && customParentDir.trim().isNotEmpty,
        activeWorld: null,
        createdAt: now,
        updatedAt: now,
      );
    }

    // 兼容旧版模板脚手架（仅显式请求时生成）
    await Directory(p.join(targetPath, '资料')).create(recursive: true);
    await Directory(p.join(targetPath, '参考图')).create(recursive: true);
    await Directory(p.join(targetPath, '故事灵感')).create(recursive: true);
    await Directory(p.join(targetPath, '导出')).create(recursive: true);

    if (kind == WritingProjectKind.series) {
      await Directory(p.join(targetPath, '正文', world)).create(recursive: true);
      await Directory(p.join(targetPath, '大纲')).create(recursive: true);
      await Directory(p.join(targetPath, '世界图鉴')).create(recursive: true);
      await _writeUtf8Lf(
        File(p.join(targetPath, '人设.md')),
        '# $cleanName · 核心人设\n\n## 外貌\n\n待补充。\n\n## 性格与底色\n\n待补充。\n',
      );
      await _writeUtf8Lf(
        File(p.join(targetPath, 'note.md')),
        '# $world · 当前工作区\n\n## 当前进度\n\n- 刚开档，准备起草第一章。\n\n## 下一章要点\n\n- 待与主笔对齐切口与基调。\n\n## 待回收伏笔\n\n- 暂无。\n',
      );
      await _writeUtf8Lf(
        File(p.join(targetPath, '大纲', '$world.md')),
        '# $world·大纲\n\n> 正文才是事实，这里是计划。每写完一部，将 `note.md` 的要点归并回来。\n\n## 形式与基调\n\n- 视角与文风待定。\n\n## 第一部　开端\n\n- 第 01 章要点待补。\n',
      );
      await _writeUtf8Lf(
        File(p.join(targetPath, '资料', '$world.md')),
        '# $world·资料索引\n\n> 资料员维护，只记正文已写出的内容。已收录：暂无\n\n## 章节摘要\n\n## 人物\n\n## 地点\n\n## 规矩与设定（正文已揭示的）\n\n## 物品与去向\n\n## 约定、悬念与未解的问题\n',
      );
    } else {
      await Directory(p.join(targetPath, '正文')).create(recursive: true);
      await _writeUtf8Lf(
        File(p.join(targetPath, '人设.md')),
        '# $cleanName · 人物设定\n\n## 主角\n\n待补充。\n',
      );
      await _writeUtf8Lf(
        File(p.join(targetPath, 'note.md')),
        '# $cleanName · 工作草稿纸\n\n## 当前进度\n\n- 刚开档，准备起草第一章。\n\n## 下一章要点\n\n- 待补充。\n',
      );
      await _writeUtf8Lf(
        File(p.join(targetPath, '大纲.md')),
        '# $cleanName·大纲\n\n> 正文才是事实，这里是计划。\n\n## 第一卷　起篇\n\n- 第 01 章要点待补。\n',
      );
      await _writeUtf8Lf(
        File(p.join(targetPath, '资料', '索引.md')),
        '# $cleanName·资料索引\n\n> 资料员维护，只记正文已写出的内容。已收录：暂无\n\n## 章节摘要\n\n## 人物\n\n## 地点\n\n## 规矩与设定（正文已揭示的）\n\n## 物品与去向\n\n## 约定、悬念与未解的问题\n',
      );
    }

    return WritingProjectEntry(
      id: 'wp_${_uuid.v4().substring(0, 12)}',
      name: cleanName,
      rootPath: p.normalize(p.absolute(targetPath)),
      kind: kind,
      isExternalMount:
          customParentDir != null && customParentDir.trim().isNotEmpty,
      activeWorld: kind == WritingProjectKind.series ? world : null,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// 在系列项目中新建一个世界目录与大纲/索引文件。
  Future<void> createWorldInSeries(
    WritingProjectEntry project,
    String worldName,
  ) async {
    final clean = _sanitizeFolderName(worldName.trim());
    if (clean.isEmpty) {
      throw ArgumentError('世界名不能为空');
    }
    await Directory(p.join(project.rootPath, '正文', clean)).create(
      recursive: true,
    );
    await Directory(p.join(project.rootPath, '大纲')).create(recursive: true);
    await Directory(p.join(project.rootPath, '资料')).create(recursive: true);
    final outline = File(p.join(project.rootPath, '大纲', '$clean.md'));
    if (!await outline.exists()) {
      await _writeUtf8Lf(
        outline,
        '# $clean·大纲\n\n> 正文才是事实，这里是计划。\n\n## 第一部　开端\n\n- 待补充。\n',
      );
    }
    final index = File(p.join(project.rootPath, '资料', '$clean.md'));
    if (!await index.exists()) {
      await _writeUtf8Lf(
        index,
        '# $clean·资料索引\n\n> 资料员维护，只记正文已写出的内容。已收录：暂无\n\n## 章节摘要\n\n## 人物\n\n## 地点\n\n## 规矩与设定（正文已揭示的）\n\n## 物品与去向\n\n## 约定、悬念与未解的问题\n',
      );
    }
  }

  /// 新建下一连续编号章节文件（UTF-8 无 BOM + LF）。
  Future<String> createNextChapter(
    WritingProjectEntry project, {
    required String world,
    required String title,
    String? initialBody,
  }) async {
    final snapshot = await inspectWorkspace(project, world: world);
    final nextNum = snapshot.nextChapterNumber.toString().padLeft(2, '0');
    final safeTitle = _sanitizeFolderName(
      title.trim().isEmpty ? '未命名章节' : title.trim(),
    );
    final useSubdir = await _usesBookSubdir(
      project,
      snapshot.activeWorld,
      freeNodes: snapshot.freeNodes,
    );
    final relPath = useSubdir
        ? '正文/${snapshot.activeWorld}/${nextNum}_$safeTitle.md'
        : '正文/${nextNum}_$safeTitle.md';
    final heading =
        '# 第${_chineseNumeral(snapshot.nextChapterNumber)}章　${title.trim().isEmpty ? '未命名章节' : title.trim()}';
    final content = initialBody != null && initialBody.trim().isNotEmpty
        ? '$heading\n\n${initialBody.trim()}\n'
        : '$heading\n\n';
    await writeTextFile(project, relPath, content);
    return relPath;
  }

  /// 精准中文字数统计（去 Markdown 标记后的非空白字符数，与 `工具/字数.ps1` / `备稿.py` 一致）。
  static int measureChars(String text) {
    if (text.isEmpty) return 0;
    var cleaned = text.replaceAll(_mdHeadingPrefixRe, '');
    cleaned = cleaned.replaceAll(_mdRuleLineRe, '');
    cleaned = cleaned.replaceAll(_mdInlineNoiseRe, '');
    return _nonWhitespaceRe.allMatches(cleaned).length;
  }

  /// 解析 Markdown 指定层级标题的 1-based 行号闭区间（跳过代码块）。
  static List<WritingMarkdownSection> parseMarkdownSections(
    List<String> lines,
    Set<int> levels,
  ) {
    final headers = <(int start, int level, String title)>[];
    var inFence = false;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.trimLeft().startsWith('```')) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      final m = _sectionHeadingRe.firstMatch(line);
      if (m != null) {
        final lvl = m.group(1)!.length;
        if (levels.contains(lvl)) {
          headers.add((i + 1, lvl, m.group(2)!));
        }
      }
    }
    final total = lines.length;
    final out = <WritingMarkdownSection>[];
    for (var i = 0; i < headers.length; i++) {
      final (start, lvl, title) = headers[i];
      var end = total;
      for (var j = i + 1; j < headers.length; j++) {
        final (nextStart, nextLvl, _) = headers[j];
        if (nextLvl <= lvl) {
          end = nextStart - 1;
          break;
        }
      }
      out.add(
        WritingMarkdownSection(
          level: lvl,
          title: title,
          startLine: start,
          endLine: end < start ? start : end,
        ),
      );
    }
    return out;
  }

  /// 列出项目下的全部作品/卷册/世界名（支持传统系列多世界 + 自由资料区 `book` 组件）。
  Future<List<String>> listWorlds(WritingProjectEntry project) async {
    final names = <String>{};
    final bodyDir = Directory(p.join(project.rootPath, '正文'));
    if (await bodyDir.exists()) {
      await for (final e in bodyDir.list(followLinks: false)) {
        if (e is Directory) names.add(p.basename(e.path));
      }
    }
    final savedTree = await loadSavedFreeTree(project.id);
    if (savedTree != null) {
      names.addAll(collectBookKeys(savedTree));
    }
    if (project.kind == WritingProjectKind.series) {
      final outlineDir = Directory(p.join(project.rootPath, '大纲'));
      if (await outlineDir.exists()) {
        await for (final e in outlineDir.list(followLinks: false)) {
          if (e is File && e.path.toLowerCase().endsWith('.md')) {
            names.add(p.basenameWithoutExtension(e.path));
          }
        }
      }
      final indexDir = Directory(p.join(project.rootPath, '资料'));
      if (await indexDir.exists()) {
        await for (final e in indexDir.list(followLinks: false)) {
          if (e is File && e.path.toLowerCase().endsWith('.md')) {
            final stem = p.basenameWithoutExtension(e.path);
            if (!indexAuxRe.hasMatch(stem)) names.add(stem);
          }
        }
      }
    }
    if (names.isEmpty) {
      return [project.name];
    }
    final list = names.toList()..sort();
    return list;
  }

  // ───────── 写作工坊 2.0：自由资料区树持久化、无侵入自发现与 CRUD ─────────

  /// 读取保存在启动器数据目录的自由资料区树（`null` 表示尚未自定义，需无侵入自发现）。
  Future<List<WritingFreeNode>?> loadSavedFreeTree(String projectId) async {
    try {
      final f = freeTreeFile(projectId);
      if (!await f.exists()) return null;
      final raw = await f.readAsString();
      if (raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final rawNodes = decoded['nodes'];
      if (rawNodes is! List) return const [];
      return [
        for (final item in rawNodes)
          if (item is Map)
            WritingFreeNode.fromJson(Map<String, dynamic>.from(item)),
      ];
    } catch (_) {
      return null;
    }
  }

  /// 原子持久化自由资料区树（存在 `writing-studio-data/trees/<projectId>.json`，绝不污染外部目录）。
  Future<void> saveFreeTree(
    String projectId,
    List<WritingFreeNode> nodes,
  ) async {
    final file = freeTreeFile(projectId);
    await file.parent.create(recursive: true);
    final payload = const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'nodes': [for (final n in nodes) n.toJson()],
    });
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString('$payload\n', flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await tmp.rename(file.path);
  }

  /// 递归收集树中所有标记为 `index` 的相对路径集合（供资料员灵活写锁与内联橙色跳转使用）。
  static Set<String> collectIndexPaths(
    List<WritingFreeNode> nodes, {
    String? fallbackIndexPath,
  }) {
    final out = <String>{};
    void walk(List<WritingFreeNode> list) {
      for (final n in list) {
        if (n.kind == WritingFreeNodeKind.indexDoc &&
            n.relativePath != null &&
            n.relativePath!.trim().isNotEmpty) {
          out.add(n.relativePath!.trim().replaceAll('\\', '/'));
        }
        if (n.children.isNotEmpty) walk(n.children);
      }
    }

    walk(nodes);
    if (fallbackIndexPath != null && fallbackIndexPath.trim().isNotEmpty) {
      out.add(fallbackIndexPath.trim().replaceAll('\\', '/'));
    }
    return out;
  }

  /// 递归收集树中所有 `book` 作品/卷册切换器键。
  static List<String> collectBookKeys(List<WritingFreeNode> nodes) {
    final out = <String>[];
    final seen = <String>{};
    void walk(List<WritingFreeNode> list) {
      for (final n in list) {
        if (n.kind == WritingFreeNodeKind.book) {
          final key = (n.bookKey ?? n.label).trim();
          if (key.isNotEmpty && seen.add(key)) out.add(key);
        }
        if (n.children.isNotEmpty) walk(n.children);
      }
    }

    walk(nodes);
    return out;
  }

  /// 递归查找自由树中匹配某 `id` 的节点。
  static WritingFreeNode? findFreeNodeById(
    List<WritingFreeNode> nodes,
    String id,
  ) {
    for (final n in nodes) {
      if (n.id == id) return n;
      if (n.children.isNotEmpty) {
        final hit = findFreeNodeById(n.children, id);
        if (hit != null) return hit;
      }
    }
    return null;
  }

  Future<List<WritingFreeNode>> _ensureBaseFreeTree(
    WritingProjectEntry project, {
    required List<String> worlds,
    required String activeWorld,
  }) async {
    final saved = await loadSavedFreeTree(project.id);
    if (saved != null) return saved;
    return _discoverFreeTreeFromDisk(
      project,
      worlds: worlds,
      activeWorld: activeWorld,
    );
  }

  Future<List<WritingFreeNode>> _discoverFreeTreeFromDisk(
    WritingProjectEntry project, {
    required List<String> worlds,
    required String activeWorld,
  }) async {
    final rootDir = Directory(project.rootPath);
    if (!await rootDir.exists()) return const [];
    final out = <WritingFreeNode>[];

    // 1. 若 `正文/` 下存在子目录（系列多世界或多卷项目），生成可折叠「世界作品」作品切换分组
    final bodyDir = Directory(p.join(project.rootPath, '正文'));
    final bookSubdirs = <String>[];
    if (await bodyDir.exists()) {
      await for (final e in bodyDir.list(followLinks: false)) {
        if (e is Directory) bookSubdirs.add(p.basename(e.path));
      }
    }
    if (project.kind == WritingProjectKind.series && worlds.isNotEmpty) {
      for (final w in worlds) {
        if (!bookSubdirs.contains(w)) bookSubdirs.add(w);
      }
    }
    bookSubdirs.sort();
    if (bookSubdirs.isNotEmpty) {
      out.add(
        WritingFreeNode(
          id: 'folder_books',
          kind: WritingFreeNodeKind.folder,
          label: '世界作品',
          expanded: true,
          children: [
            for (final w in bookSubdirs)
              WritingFreeNode(
                id: 'book_$w',
                kind: WritingFreeNodeKind.book,
                label: w,
                bookKey: w,
              ),
          ],
        ),
      );
    }

    // 2. 根目录 `.md` / `.txt` 文件（人设优先、note.md 识别为草稿纸、大纲与其余文档紧随）
    final topFiles = <File>[];
    final subDirs = <Directory>[];
    await for (final e in rootDir.list(followLinks: false)) {
      final base = p.basename(e.path);
      if (base.startsWith('.')) continue;
      if (e is File) {
        final ext = p.extension(base).toLowerCase();
        if (ext == '.md' || ext == '.txt') topFiles.add(e);
      } else if (e is Directory) {
        if (const {'正文', '导出', '参考图', '工具', 'node_modules'}.contains(base)) {
          continue;
        }
        subDirs.add(e);
      }
    }
    int topRank(String name) {
      final low = name.toLowerCase();
      if (low == 'mio.md' || low == '人设.md' || low == 'persona.md') return 0;
      if (low == 'note.md') return 1;
      if (low == '大纲.md') return 2;
      return 3;
    }

    topFiles.sort((a, b) {
      final ra = topRank(p.basename(a.path));
      final rb = topRank(p.basename(b.path));
      if (ra != rb) return ra.compareTo(rb);
      return p.basename(a.path).compareTo(p.basename(b.path));
    });
    for (final f in topFiles) {
      final base = p.basename(f.path);
      final isNote = base.toLowerCase() == 'note.md';
      out.add(
        WritingFreeNode(
          id: 'file_$base',
          kind: isNote ? WritingFreeNodeKind.scratchpad : WritingFreeNodeKind.doc,
          label: isNote ? '草稿纸 $base' : base,
          relativePath: base,
          wordLimit: isNote ? project.noteLimit : null,
        ),
      );
    }

    // 3. `资料/` 目录 → `index` 组件节点
    final indexDir = Directory(p.join(project.rootPath, '资料'));
    if (await indexDir.exists()) {
      final idxFiles = <String>[];
      await for (final e in indexDir.list(followLinks: false)) {
        if (e is File) {
          final ext = p.extension(e.path).toLowerCase();
          if (ext == '.md' || ext == '.txt') {
            idxFiles.add('资料/${p.basename(e.path)}');
          }
        }
      }
      idxFiles.sort((a, b) {
        final aMatch = p.basenameWithoutExtension(a) == activeWorld ? 0 : 1;
        final bMatch = p.basenameWithoutExtension(b) == activeWorld ? 0 : 1;
        if (aMatch != bMatch) return aMatch.compareTo(bMatch);
        return a.compareTo(b);
      });
      if (idxFiles.length == 1) {
        final rel = idxFiles.first;
        out.add(
          WritingFreeNode(
            id: 'idx_$rel',
            kind: WritingFreeNodeKind.indexDoc,
            label: p.basename(rel),
            relativePath: rel,
          ),
        );
      } else if (idxFiles.length > 1) {
        out.add(
          WritingFreeNode(
            id: 'folder_资料',
            kind: WritingFreeNodeKind.folder,
            label: '资料索引',
            expanded: true,
            children: [
              for (final rel in idxFiles)
                WritingFreeNode(
                  id: 'idx_$rel',
                  kind: WritingFreeNodeKind.indexDoc,
                  label: p.basename(rel),
                  relativePath: rel,
                ),
            ],
          ),
        );
      }
    }

    // 4. 其余包含 `.md`/`.txt` 的子目录（如 `大纲/`、`世界图鉴/`、`故事灵感/`）
    subDirs.sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
    for (final d in subDirs) {
      final dirName = p.basename(d.path);
      if (dirName == '资料') continue;
      final files = await _listRelativeFiles(
        project.rootPath,
        dirName,
        extensions: const {'.md', '.txt'},
      );
      if (files.isEmpty) continue;
      out.add(
        WritingFreeNode(
          id: 'folder_$dirName',
          kind: WritingFreeNodeKind.folder,
          label: dirName,
          expanded: dirName != '故事灵感' && files.length <= 4,
          children: [
            for (final rel in files)
              WritingFreeNode(
                id: 'doc_$rel',
                kind: WritingFreeNodeKind.doc,
                label: p.basename(rel),
                relativePath: rel,
              ),
          ],
        ),
      );
    }

    return out;
  }

  Future<List<WritingFreeNode>> _hydrateFreeTree(
    WritingProjectEntry project,
    List<WritingFreeNode> nodes,
  ) async {
    Future<WritingFreeNode> hydrateOne(WritingFreeNode node) async {
      switch (node.kind) {
        case WritingFreeNodeKind.folder:
          final hydratedChildren = <WritingFreeNode>[
            for (final c in node.children) await hydrateOne(c),
          ];
          return node.copyWith(
            children: hydratedChildren,
            badgeText: hydratedChildren.isEmpty
                ? ''
                : '${hydratedChildren.length}',
          );
        case WritingFreeNodeKind.book:
          final key = (node.bookKey ?? node.label).trim();
          final chDir = Directory(p.join(project.rootPath, '正文', key));
          var chapCount = 0;
          if (await chDir.exists()) {
            await for (final e in chDir.list(followLinks: false)) {
              if (e is File && e.path.toLowerCase().endsWith('.md')) {
                chapCount++;
              }
            }
          }
          return node.copyWith(
            badgeText: chapCount > 0 ? '$chapCount 章' : '空',
          );
        case WritingFreeNodeKind.indexDoc:
          final rel = node.relativePath;
          if (rel == null || rel.isEmpty) return node;
          final f = File(p.join(project.rootPath, rel));
          if (!await f.exists()) return node.copyWith(wordCount: 0, badgeText: '');
          final raw = await _readUtf8Text(f);
          final words = measureChars(raw);
          var cov = '';
          for (final line in _splitLines(raw).take(10)) {
            final m = RegExp(r'已收录[：:]\s*([^\s（()）\n]+)').firstMatch(line);
            if (m != null) {
              cov = m.group(1)!.trim();
              break;
            }
          }
          return node.copyWith(wordCount: words, badgeText: cov);
        case WritingFreeNodeKind.doc:
        case WritingFreeNodeKind.scratchpad:
          final rel = node.relativePath;
          if (rel == null || rel.isEmpty) return node;
          final f = File(p.join(project.rootPath, rel));
          if (!await f.exists()) return node.copyWith(wordCount: 0);
          final raw = await _readUtf8Text(f);
          final words = measureChars(raw);
          return node.copyWith(
            wordCount: words,
            badgeText: node.wordLimit != null
                ? '$words/${node.wordLimit}'
                : (words > 0 ? '$words 字' : ''),
          );
      }
    }

    return [for (final n in nodes) await hydrateOne(n)];
  }

  /// 在自由资料区新建折叠分组。
  Future<({List<WritingFreeNode> nodes, WritingFreeNode created})>
  createFreeFolder(
    WritingProjectEntry project, {
    required String name,
    String? parentFolderId,
  }) async {
    final label = name.trim().isEmpty ? '新建分组' : name.trim();
    final snap = await inspectWorkspace(project);
    final created = WritingFreeNode(
      id: 'fld_${_uuid.v4().substring(0, 8)}',
      kind: WritingFreeNodeKind.folder,
      label: label,
      expanded: true,
    );
    final next = _insertNode(snap.freeNodes, created, parentId: parentFolderId);
    await saveFreeTree(project.id, next);
    return (nodes: next, created: created);
  }

  /// 在自由资料区新建文档 / 索引 / 草稿纸文件（同步落盘 UTF-8 LF，并在树中登记）。
  Future<
    ({
      List<WritingFreeNode> nodes,
      WritingFreeNode created,
      String relativePath,
    })
  >
  createFreeDocument(
    WritingProjectEntry project, {
    required String name,
    required WritingFreeNodeKind kind,
    String? parentFolderId,
    String? relativePath,
    String? initialContent,
    int? wordLimit,
  }) async {
    assert(
      kind == WritingFreeNodeKind.doc ||
          kind == WritingFreeNodeKind.indexDoc ||
          kind == WritingFreeNodeKind.scratchpad,
    );
    final snap = await inspectWorkspace(project);
    final rawName = name.trim().isEmpty ? '未命名文档' : name.trim();
    final hasExt = rawName.toLowerCase().endsWith('.md') ||
        rawName.toLowerCase().endsWith('.txt');
    final fileName = hasExt ? rawName : '$rawName.md';

    String rel;
    if (relativePath != null && relativePath.trim().isNotEmpty) {
      rel = relativePath.trim().replaceAll('\\', '/');
    } else if (kind == WritingFreeNodeKind.indexDoc) {
      rel = '资料/${_sanitizeFileNamePreserveExt(fileName)}';
    } else if (parentFolderId != null) {
      final parent = findFreeNodeById(snap.freeNodes, parentFolderId);
      final folderSafe = parent != null
          ? _sanitizeFolderName(parent.label)
          : '';
      rel = folderSafe.isNotEmpty
          ? '$folderSafe/${_sanitizeFileNamePreserveExt(fileName)}'
          : _sanitizeFileNamePreserveExt(fileName);
    } else {
      rel = _sanitizeFileNamePreserveExt(fileName);
    }

    // 避免覆盖已有同名文件（除非显式传入目标路径且文件不存在）
    var candidate = rel;
    var suffix = 2;
    if (relativePath == null) {
      while (await resolveSafeFile(project, candidate).exists()) {
        final ext = p.extension(rel);
        final stem = rel.substring(0, rel.length - ext.length);
        candidate = '${stem}_$suffix$ext';
        suffix++;
      }
      rel = candidate;
    }

    final file = resolveSafeFile(project, rel);
    if (!await file.exists()) {
      final titleStem = p.basenameWithoutExtension(rel);
      final defaultBody = switch (kind) {
        WritingFreeNodeKind.indexDoc =>
          '# $titleStem\n\n> 资料员维护，只记正文已写出的内容。已收录：暂无\n\n## 章节摘要\n\n## 人物\n\n## 地点\n\n## 规矩与设定\n\n## 物品与去向\n\n## 约定与悬念\n',
        WritingFreeNodeKind.scratchpad =>
          '# $titleStem\n\n## 当前进度\n\n- \n\n## 下一步要点\n\n- \n',
        _ => '# $titleStem\n\n',
      };
      await _writeUtf8Lf(file, initialContent ?? defaultBody);
    } else if (initialContent != null && initialContent.isNotEmpty) {
      await _writeUtf8Lf(file, initialContent);
    }

    final created = WritingFreeNode(
      id: 'node_${_uuid.v4().substring(0, 8)}',
      kind: kind,
      label: rawName,
      relativePath: rel,
      wordLimit: kind == WritingFreeNodeKind.scratchpad
          ? (wordLimit ?? project.noteLimit)
          : wordLimit,
    );
    final next = _insertNode(snap.freeNodes, created, parentId: parentFolderId);
    await saveFreeTree(project.id, next);
    return (nodes: next, created: created, relativePath: rel);
  }

  /// 在自由资料区新建一个「作品 / 卷册（book）」切换器组件并准备 `正文/<bookKey>/`。
  Future<
    ({
      List<WritingFreeNode> nodes,
      WritingFreeNode created,
      String bookKey,
    })
  >
  createBookNode(
    WritingProjectEntry project, {
    required String name,
    String? parentFolderId,
  }) async {
    final cleanLabel = name.trim().isEmpty ? '新作品' : name.trim();
    final safeKey = _sanitizeFolderName(cleanLabel);
    if (safeKey.isEmpty) {
      throw ArgumentError('作品名不能为空');
    }
    await Directory(p.join(project.rootPath, '正文', safeKey)).create(
      recursive: true,
    );
    final snap = await inspectWorkspace(project);
    final created = WritingFreeNode(
      id: 'book_${_uuid.v4().substring(0, 8)}',
      kind: WritingFreeNodeKind.book,
      label: cleanLabel,
      bookKey: safeKey,
    );
    final next = _insertNode(snap.freeNodes, created, parentId: parentFolderId);
    await saveFreeTree(project.id, next);
    return (nodes: next, created: created, bookKey: safeKey);
  }

  /// 确保某个索引文件路径已登记在自由资料区树中（例如资料员首次自动创建 `资料/索引.md` 后）。
  Future<void> ensureIndexNodeRegistered(
    WritingProjectEntry project,
    String relativePath,
  ) async {
    final norm = relativePath.trim().replaceAll('\\', '/');
    if (norm.isEmpty) return;
    final saved = await loadSavedFreeTree(project.id);
    if (saved == null) return; // 未自定义时下次 inspect 会自动发现
    if (collectIndexPaths(saved).contains(norm)) return;
    final created = WritingFreeNode(
      id: 'idx_${_uuid.v4().substring(0, 8)}',
      kind: WritingFreeNodeKind.indexDoc,
      label: p.basename(norm),
      relativePath: norm,
    );
    final next = [...saved, created];
    await saveFreeTree(project.id, next);
  }

  /// 切换文件夹展开状态并持久化。
  Future<List<WritingFreeNode>> toggleFreeFolderExpanded(
    WritingProjectEntry project,
    String nodeId,
  ) async {
    final snap = await inspectWorkspace(project);
    final next = _mapNodes(
      snap.freeNodes,
      (n) => n.id == nodeId && n.isFolder
          ? n.copyWith(expanded: !n.expanded)
          : n,
    );
    await saveFreeTree(project.id, next);
    return next;
  }

  /// 重命名自由资料区节点标签并持久化。
  Future<List<WritingFreeNode>> renameFreeNode(
    WritingProjectEntry project,
    String nodeId,
    String newLabel,
  ) async {
    final trimmed = newLabel.trim();
    if (trimmed.isEmpty) return (await inspectWorkspace(project)).freeNodes;
    final snap = await inspectWorkspace(project);
    final next = _mapNodes(
      snap.freeNodes,
      (n) => n.id == nodeId ? n.copyWith(label: trimmed) : n,
    );
    await saveFreeTree(project.id, next);
    return next;
  }

  /// 变更节点语义组件类型（例如把普通文档升级为 `index` 索引或带上限的 `scratchpad` 草稿纸）。
  Future<List<WritingFreeNode>> setFreeNodeKind(
    WritingProjectEntry project,
    String nodeId,
    WritingFreeNodeKind kind, {
    int? wordLimit,
    bool clearWordLimit = false,
  }) async {
    final snap = await inspectWorkspace(project);
    final next = _mapNodes(
      snap.freeNodes,
      (n) => n.id == nodeId
          ? n.copyWith(
              kind: kind,
              wordLimit: wordLimit,
              clearWordLimit: clearWordLimit,
            )
          : n,
    );
    await saveFreeTree(project.id, next);
    return next;
  }

  /// 行内拖拽移动自由资料区节点（支持排序、拖入文件夹或拖出至顶层，自动防环）。
  Future<List<WritingFreeNode>> moveFreeNode(
    WritingProjectEntry project, {
    required String nodeId,
    String? targetParentId,
    int? targetIndex,
  }) async {
    if (nodeId == targetParentId) {
      return (await inspectWorkspace(project)).freeNodes;
    }
    final snap = await inspectWorkspace(project);
    final moving = findFreeNodeById(snap.freeNodes, nodeId);
    if (moving == null) return snap.freeNodes;
    if (targetParentId != null &&
        _containsNodeId(moving.children, targetParentId)) {
      // 防止把文件夹拖进自己的子孙里形成死循环
      return snap.freeNodes;
    }
    final without = _removeNodeById(snap.freeNodes, nodeId);
    final next = _insertNode(
      without,
      moving,
      parentId: targetParentId,
      index: targetIndex,
    );
    await saveFreeTree(project.id, next);
    return next;
  }

  /// 从自由资料区移除节点（默认仅移出侧栏树；仅显式确认且非外部挂载时才可选删除托管文件，绝不删 `正文/`）。
  Future<List<WritingFreeNode>> removeFreeNode(
    WritingProjectEntry project,
    String nodeId, {
    bool deleteFileOnDisk = false,
  }) async {
    final snap = await inspectWorkspace(project);
    final target = findFreeNodeById(snap.freeNodes, nodeId);
    if (target == null) return snap.freeNodes;
    final next = _removeNodeById(snap.freeNodes, nodeId);
    await saveFreeTree(project.id, next);
    if (deleteFileOnDisk &&
        !project.isExternalMount &&
        target.relativePath != null &&
        !target.relativePath!.startsWith('正文/')) {
      try {
        final f = resolveSafeFile(project, target.relativePath!);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    return next;
  }

  /// 构建首轮静默注入给主笔/资料员的紧凑 `<workspace_tree>` 文件树地图（约 120–250 tok）。
  static String buildWorkspaceTreeMap(WritingWorkspaceSnapshot snap) {
    final buf = StringBuffer()
      ..writeln(
        '<workspace_tree project="${snap.project.name}" active_book="${snap.activeWorld}">',
      );
    buf.writeln('[自由资料区]');
    if (snap.freeNodes.isEmpty) {
      buf.writeln('- （空白书桌，可按需用 novel_workspace_organize 创建分组、文档、索引、草稿纸或作品）');
    } else {
      void writeTree(List<WritingFreeNode> nodes, String indent) {
        for (final n in nodes) {
          final tag = switch (n.kind) {
            WritingFreeNodeKind.folder => 'folder',
            WritingFreeNodeKind.doc => 'doc',
            WritingFreeNodeKind.indexDoc => 'index',
            WritingFreeNodeKind.scratchpad => 'scratchpad',
            WritingFreeNodeKind.book =>
              (n.bookKey ?? n.label) == snap.activeWorld
                  ? 'book:active'
                  : 'book',
          };
          final target = n.relativePath ?? n.bookKey ?? n.label;
          final meta = <String>[
            if (n.badgeText.isNotEmpty) n.badgeText,
            if (n.kind == WritingFreeNodeKind.indexDoc && n.wordCount > 0)
              '${n.wordCount}字',
          ];
          final metaStr = meta.isEmpty ? '' : ' (${meta.join(', ')})';
          buf.writeln('$indent- [$tag] $target$metaStr');
          if (n.children.isNotEmpty) {
            writeTree(n.children, '$indent  ');
          }
        }
      }

      writeTree(snap.freeNodes, '');
    }
    buf.writeln(
      '[正文区 · ${snap.activeWorld} (${snap.chapters.length}章 · ${snap.totalWords}字)]',
    );
    if (snap.chapters.isEmpty) {
      buf.writeln('- （暂无正文章节）');
    } else if (snap.chapters.length <= 14) {
      for (final ch in snap.chapters) {
        buf.writeln('- ${ch.relativePath} (${ch.wordCount}字)');
      }
    } else {
      for (final ch in snap.chapters.take(2)) {
        buf.writeln('- ${ch.relativePath} (${ch.wordCount}字)');
      }
      buf.writeln('- ...（中间省略 ${snap.chapters.length - 10} 章）...');
      for (final ch in snap.chapters.skip(snap.chapters.length - 8)) {
        buf.writeln('- ${ch.relativePath} (${ch.wordCount}字)');
      }
    }
    buf.write('</workspace_tree>');
    return buf.toString();
  }

  /// 扫描并生成工作区完整快照。
  Future<WritingWorkspaceSnapshot> inspectWorkspace(
    WritingProjectEntry project, {
    String? world,
  }) async {
    final rootDir = Directory(project.rootPath);
    if (!await rootDir.exists()) {
      return WritingWorkspaceSnapshot(
        project: project,
        worlds: const [],
        activeWorld: world ?? project.activeWorld ?? project.name,
        missingRoot: true,
      );
    }

    final worlds = await listWorlds(project);
    final activeWorld =
        (world != null && (worlds.isEmpty || worlds.contains(world)))
        ? world
        : (project.activeWorld != null && worlds.contains(project.activeWorld)
              ? project.activeWorld!
              : (worlds.isNotEmpty ? worlds.first : project.name));

    // 自动定位人设文件（优先 mio.md / 人设.md / persona.md）
    String? personaPath;
    var personaChars = 0;
    for (final candidate in const [
      'mio.md',
      '人设.md',
      '人物.md',
      'persona.md',
      'character.md',
    ]) {
      final f = File(p.join(project.rootPath, candidate));
      if (await f.exists()) {
        personaPath = candidate;
        personaChars = measureChars(await _readUtf8Text(f));
        break;
      }
    }

    // note.md
    final noteFile = File(p.join(project.rootPath, 'note.md'));
    String? notePath;
    var noteChars = 0;
    if (await noteFile.exists()) {
      notePath = 'note.md';
      noteChars = measureChars(await _readUtf8Text(noteFile));
    }

    // 大纲路径
    final outlineRel = await _resolveOutlineRelativePath(project, activeWorld);
    var outlineSections = const <WritingMarkdownSection>[];
    String outlineRaw = '';
    if (outlineRel != null) {
      outlineRaw = await _readUtf8Text(
        File(p.join(project.rootPath, outlineRel)),
      );
      outlineSections = parseMarkdownSections(
        _splitLines(outlineRaw),
        const {2},
      );
    }

    // 自由资料区树（无侵入自发现或持久化加载 + 实时字数/覆盖率水合）
    final rawFreeTree = await _ensureBaseFreeTree(
      project,
      worlds: worlds,
      activeWorld: activeWorld,
    );
    final hydratedFreeTree = await _hydrateFreeTree(project, rawFreeTree);
    final treeIndexPaths = collectIndexPaths(hydratedFreeTree);

    // 资料索引路径（优先匹配当前世界的 index 节点或传统 `资料/<world>.md`）
    final indexRel =
        await _resolveIndexRelativePath(
          project,
          activeWorld,
          freeIndexPaths: treeIndexPaths,
        );
    final allIndexPaths = collectIndexPaths(
      hydratedFreeTree,
      fallbackIndexPath: indexRel,
    );
    var indexSections = const <WritingMarkdownSection>[];
    var indexCoverage = '';
    final indexedNums = <int>{};
    final povByChapNum = <int, String>{};
    if (indexRel != null) {
      final idxRaw = await _readUtf8Text(
        File(p.join(project.rootPath, indexRel)),
      );
      final idxLines = _splitLines(idxRaw);
      indexSections = parseMarkdownSections(idxLines, const {2, 3});
      for (final line in idxLines.take(10)) {
        final m = RegExp(r'已收录[：:]\s*([^\s（()）\n]+)').firstMatch(line);
        if (m != null) {
          indexCoverage = m.group(1)!.trim();
          final range = RegExp(
            r'(\d+)\s*[–—\-~至]\s*(\d+)',
          ).firstMatch(indexCoverage);
          if (range != null) {
            final start = int.tryParse(range.group(1)!);
            final end = int.tryParse(range.group(2)!);
            if (start != null && end != null && end >= start) {
              for (var n = start; n <= end && n - start < 2000; n++) {
                indexedNums.add(n);
              }
            }
          }
          break;
        }
      }
      for (final m in _indexChapSummaryRe.allMatches(idxRaw)) {
        final numVal = int.tryParse(m.group(1) ?? '');
        if (numVal != null) {
          indexedNums.add(numVal);
          final pov = (m.group(3) ?? '').trim();
          if (pov.isNotEmpty) {
            povByChapNum[numVal] = pov.split(RegExp(r'[，,；;（(]')).first.trim();
          }
        }
      }
    }

    // 世界图鉴 / 故事灵感 / 参考图
    final compendiums = await _listRelativeFiles(
      project.rootPath,
      '世界图鉴',
      extensions: const {'.md'},
    );
    final ideas = await _listRelativeFiles(
      project.rootPath,
      '故事灵感',
      extensions: const {'.md', '.txt'},
    );
    final refImages = await _listRelativeFiles(
      project.rootPath,
      '参考图',
      extensions: const {'.png', '.jpg', '.jpeg', '.webp'},
    );

    // 扫描正文卷章（支持单书直铺 `正文/` 与作品切换器 `正文/<activeWorld>/`）
    final useSubdir = await _usesBookSubdir(
      project,
      activeWorld,
      freeNodes: hydratedFreeTree,
    );
    final chapters = await _scanChapters(
      project,
      activeWorld,
      useBookSubdir: useSubdir,
      indexedNums: indexedNums,
      povByChapNum: povByChapNum,
    );
    final parts = _groupChaptersByOutline(chapters, outlineRaw, outlineSections);
    final totalWords = chapters.fold<int>(0, (s, c) => s + c.wordCount);

    final snap = WritingWorkspaceSnapshot(
      project: project,
      worlds: worlds,
      activeWorld: activeWorld,
      personaPath: personaPath,
      personaCharCount: personaChars,
      notePath: notePath,
      noteCharCount: noteChars,
      outlinePath: outlineRel,
      outlineSections: outlineSections,
      indexPath: indexRel,
      indexCoverageLabel: indexCoverage,
      indexSections: indexSections,
      compendiumFiles: compendiums,
      ideaFiles: ideas,
      referenceImages: refImages,
      chapters: chapters,
      parts: parts,
      totalWords: totalWords,
      freeNodes: hydratedFreeTree,
      indexRelativePaths: allIndexPaths,
    );
    return WritingWorkspaceSnapshot(
      project: snap.project,
      worlds: snap.worlds,
      activeWorld: snap.activeWorld,
      personaPath: snap.personaPath,
      personaCharCount: snap.personaCharCount,
      notePath: snap.notePath,
      noteCharCount: snap.noteCharCount,
      outlinePath: snap.outlinePath,
      outlineSections: snap.outlineSections,
      indexPath: snap.indexPath,
      indexCoverageLabel: snap.indexCoverageLabel,
      indexSections: snap.indexSections,
      compendiumFiles: snap.compendiumFiles,
      ideaFiles: snap.ideaFiles,
      referenceImages: snap.referenceImages,
      chapters: snap.chapters,
      parts: snap.parts,
      totalWords: snap.totalWords,
      freeNodes: snap.freeNodes,
      indexRelativePaths: snap.indexRelativePaths,
      workspaceTreeMapText: buildWorkspaceTreeMap(snap),
    );
  }

  /// 安全解析项目内相对路径（严禁 `..` 逃逸；`archivistOnly` 时正文严格只读，仅放行已标记索引文件与 `资料/`）。
  File resolveSafeFile(
    WritingProjectEntry project,
    String relativePath, {
    bool archivistOnly = false,
    Set<String> allowedIndexPaths = const {},
  }) {
    final cleaned = relativePath.trim().replaceAll('\\', '/');
    if (cleaned.isEmpty || p.isAbsolute(cleaned)) {
      throw ArgumentError('必须传入项目内相对路径：$relativePath');
    }
    final rootAbs = p.normalize(p.absolute(project.rootPath));
    final targetAbs = p.normalize(p.join(rootAbs, cleaned));
    final relFromRoot = p.relative(targetAbs, from: rootAbs).replaceAll('\\', '/');
    if (relFromRoot.isEmpty ||
        relFromRoot == '.' ||
        relFromRoot.startsWith('../') ||
        relFromRoot == '..' ||
        p.isAbsolute(relFromRoot)) {
      throw StateError('安全拦截：路径越出写作项目根目录 ($relativePath)');
    }
    // 保护常见备份压缩包不被误改
    if (relFromRoot.toLowerCase().endsWith('.zip')) {
      throw StateError('安全拦截：禁止写入或覆盖备份压缩包 ($relFromRoot)');
    }
    if (archivistOnly) {
      if (relFromRoot == '正文' || relFromRoot.startsWith('正文/')) {
        throw StateError(
          '权限硬红线：资料员正文严格只读，禁止写入正文目录（被拒路径：$relFromRoot）',
        );
      }
      final normalizedAllowed = {
        for (final pth in allowedIndexPaths) pth.trim().replaceAll('\\', '/'),
      };
      if (!relFromRoot.startsWith('资料/') &&
          !normalizedAllowed.contains(relFromRoot)) {
        throw StateError(
          '权限硬红线：资料员正文只读，仅允许写入已标记为「索引」的文件或 资料/ 目录（被拒路径：$relFromRoot）',
        );
      }
    }
    return File(targetAbs);
  }

  /// 判断一个相对路径是否属于「已存在的正文章节」（用于 `standard` 审批权判断是否弹 Diff）。
  Future<bool> isExistingBodyChapter(
    WritingProjectEntry project,
    String relativePath,
  ) async {
    final norm = relativePath.trim().replaceAll('\\', '/');
    if (!norm.startsWith('正文/') || !norm.toLowerCase().endsWith('.md')) {
      return false;
    }
    final file = resolveSafeFile(project, norm);
    return file.exists();
  }

  /// 读取纯文本文件内容（自动剥离 UTF-8 BOM 并统一 LF）。
  Future<String> readTextFile(
    WritingProjectEntry project,
    String relativePath,
  ) async {
    final file = resolveSafeFile(project, relativePath);
    if (!await file.exists()) {
      throw FileSystemException('文件不存在', relativePath);
    }
    return _readUtf8Text(file);
  }

  /// 按 1-based 行号区间读取并格式化输出（保证模型拿到的行号 100% 准确）。
  Future<({int totalLines, int startLine, int endLine, String formatted})>
  readLinesFormatted(
    WritingProjectEntry project,
    String relativePath, {
    int startLine = 1,
    int? endLine,
  }) async {
    final text = await readTextFile(project, relativePath);
    final lines = _splitLines(text);
    final total = lines.length;
    if (total == 0) {
      return (totalLines: 0, startLine: 1, endLine: 0, formatted: '（空文件）');
    }
    final s = startLine.clamp(1, total);
    final e = (endLine ?? (s + 119)).clamp(s, total);
    final buf = StringBuffer()
      ..writeln('=== ${relativePath.replaceAll('\\', '/')}:$s-$e（共 $total 行）===');
    for (var i = s; i <= e; i++) {
      buf.writeln('$i: ${lines[i - 1]}');
    }
    return (
      totalLines: total,
      startLine: s,
      endLine: e,
      formatted: buf.toString().trimRight(),
    );
  }

  /// 原子写入 UTF-8 无 BOM + LF 文本文件。
  Future<({String relativePath, int chars, int lines, String? previousContent})>
  writeTextFile(
    WritingProjectEntry project,
    String relativePath,
    String content, {
    bool archivistOnly = false,
    Set<String> allowedIndexPaths = const {},
  }) async {
    final file = resolveSafeFile(
      project,
      relativePath,
      archivistOnly: archivistOnly,
      allowedIndexPaths: allowedIndexPaths,
    );
    String? prev;
    if (await file.exists()) {
      prev = await _readUtf8Text(file);
    }
    final normalized = _normalizeLf(content);
    await _writeUtf8Lf(file, normalized);
    return (
      relativePath: relativePath.replaceAll('\\', '/'),
      chars: measureChars(normalized),
      lines: _splitLines(normalized).length,
      previousContent: prev,
    );
  }

  /// 按 1-based 闭区间替换指定行（用于精准修稿或索引补丁）。
  Future<({String oldContent, String newContent})> previewEditLines(
    WritingProjectEntry project,
    String relativePath, {
    required int startLine,
    required int endLine,
    required String replacement,
  }) async {
    final oldContent = await readTextFile(project, relativePath);
    final lines = _splitLines(oldContent);
    if (lines.isEmpty) {
      return (oldContent: oldContent, newContent: _normalizeLf(replacement));
    }
    final s = startLine.clamp(1, lines.length);
    final e = endLine.clamp(s, lines.length);
    final repLines = replacement.isEmpty
        ? const <String>[]
        : _splitLines(_normalizeLf(replacement));
    final nextLines = [
      ...lines.sublist(0, s - 1),
      ...repLines,
      ...lines.sublist(e),
    ];
    final nextContent = '${nextLines.join('\n')}\n';
    return (oldContent: oldContent, newContent: nextContent);
  }

  /// 等价于 `备稿.py status`。
  Future<String> buildStatusText(
    WritingProjectEntry project, {
    String? world,
  }) async {
    final worlds = await listWorlds(project);
    final targets = (world != null && world.trim().isNotEmpty)
        ? worlds.where((w) => w == world.trim()).toList()
        : worlds;
    final buf = StringBuffer()..writeln('=== 写作工作区总览（${project.name}）===');
    for (final w in targets) {
      final snap = await inspectWorkspace(project, world: w);
      final latest = snap.chapters.isNotEmpty
          ? snap.chapters.last.fileName
          : '（暂无正文）';
      final flags = [
        if (snap.outlinePath != null) '大纲' else '无大纲',
        if (snap.indexPath != null) '索引(${snap.indexCoverageLabel.isEmpty ? '${snap.indexedChapterCount}章' : snap.indexCoverageLabel})' else '无索引',
        if (snap.compendiumFiles.any((f) => p.basenameWithoutExtension(f) == w))
          '已归档'
        else
          '未归档',
      ];
      buf.writeln(
        '- $w：${snap.chapters.length} 章 / ${snap.totalWords} 字 | 最新：$latest | ${flags.join(' / ')}',
      );
    }
    final noteFile = File(p.join(project.rootPath, 'note.md'));
    final noteChars = await noteFile.exists()
        ? measureChars(await _readUtf8Text(noteFile))
        : 0;
    final warn = noteChars > project.noteLimit ? ' [超出上限，需精简]' : '';
    buf.writeln('\nnote.md：$noteChars / ${project.noteLimit} 字$warn');
    return buf.toString().trimRight();
  }

  /// 等价于 `备稿.py toc`。
  Future<String> buildTocText(
    WritingProjectEntry project, {
    String? world,
  }) async {
    final snap = await inspectWorkspace(project, world: world);
    final buf = StringBuffer();
    if (snap.outlinePath != null) {
      buf.writeln('【${snap.activeWorld}·大纲】${snap.outlinePath}');
      for (final s in snap.outlineSections) {
        buf.writeln('  ## ${s.title}  [L${s.startLine}-L${s.endLine}]');
      }
    } else {
      buf.writeln('【${snap.activeWorld}·大纲】不存在');
    }
    buf.writeln();
    if (snap.indexPath != null) {
      buf.writeln('【${snap.activeWorld}·资料索引】${snap.indexPath}');
      for (final s in snap.indexSections) {
        final indent = s.level >= 3 ? '    ' : '  ';
        final prefix = '#' * s.level;
        buf.writeln('$indent$prefix ${s.title}  [L${s.startLine}-L${s.endLine}]');
      }
    } else {
      buf.writeln('【${snap.activeWorld}·资料索引】不存在');
    }
    return buf.toString().trimRight();
  }

  /// 等价于 `备稿.py prep`：一次性按需切片备稿（人设 + 草稿纸 + 大纲指定部 + 索引指定节 + 上章末尾 N 行）。
  Future<String> buildPrepText(
    WritingProjectEntry project, {
    String? world,
    List<String> outlineQueries = const [],
    List<String> indexQueries = const [],
    int tailLines = 60,
    String? chapterNumber,
    bool includeTail = true,
    bool includePersona = true,
    bool includeNote = true,
  }) async {
    final snap = await inspectWorkspace(project, world: world);
    final buf = StringBuffer();

    if (includePersona && snap.personaPath != null) {
      final raw = await readTextFile(project, snap.personaPath!);
      buf
        ..writeln('=== 核心人设：${snap.personaPath}（${snap.personaCharCount} 字）===')
        ..writeln(raw.trim())
        ..writeln();
    }

    if (includeNote && snap.notePath != null) {
      final raw = await readTextFile(project, snap.notePath!);
      final warn = snap.noteOverLimit ? ' [超出 ${project.noteLimit} 字上限]' : '';
      buf
        ..writeln('=== 工作草稿纸：note.md（${snap.noteCharCount}/${project.noteLimit} 字$warn）===')
        ..writeln(raw.trim())
        ..writeln();
    }

    if (includeTail) {
      if (snap.chapters.isEmpty) {
        buf.writeln('=== 上一章末尾：${snap.activeWorld} 暂无章节文件 ===\n');
      } else {
        WritingChapterInfo target = snap.chapters.last;
        if (chapterNumber != null && chapterNumber.trim().isNotEmpty) {
          final want = int.tryParse(chapterNumber.trim());
          final found = snap.chapters.where((c) => c.number == want).firstOrNull;
          if (found != null) target = found;
        }
        final raw = await readTextFile(project, target.relativePath);
        final lines = _splitLines(raw);
        final n = tailLines.clamp(1, 300);
        final start = (lines.length - n + 1).clamp(1, lines.length);
        buf.writeln(
          '=== 上一章末尾：${target.relativePath}:$start-${lines.length}（共 ${lines.length} 行）===',
        );
        for (var i = start; i <= lines.length; i++) {
          buf.writeln('$i: ${lines[i - 1]}');
        }
        buf.writeln();
      }
    }

    if (snap.outlinePath != null) {
      final raw = await readTextFile(project, snap.outlinePath!);
      final lines = _splitLines(raw);
      if (outlineQueries.isNotEmpty) {
        buf.writeln('=== 大纲选节（${snap.outlinePath}）===');
        final matched = _matchSections(snap.outlineSections, outlineQueries);
        if (matched.isEmpty) {
          buf.writeln('[提示] 未匹配到指定大纲节，以下为目录：');
          for (final s in snap.outlineSections) {
            buf.writeln('  ## ${s.title}  [L${s.startLine}-L${s.endLine}]');
          }
        } else {
          for (final sec in matched) {
            _writeSectionSlice(buf, snap.outlinePath!, sec, lines);
          }
        }
      } else {
        buf.writeln('=== 大纲目录（可用 outline_queries 精准展开）===');
        for (final s in snap.outlineSections) {
          buf.writeln('  ## ${s.title}  [L${s.startLine}-L${s.endLine}]');
        }
        buf.writeln();
      }
    }

    if (snap.indexPath != null) {
      final raw = await readTextFile(project, snap.indexPath!);
      final lines = _splitLines(raw);
      if (snap.indexCoverageLabel.isNotEmpty) {
        buf.writeln('=== 资料索引已收录：${snap.indexCoverageLabel} ===\n');
      }
      if (indexQueries.isNotEmpty) {
        buf.writeln('=== 资料索引选节（${snap.indexPath}）===');
        final matched = _matchSections(snap.indexSections, indexQueries);
        if (matched.isEmpty) {
          buf.writeln('[提示] 未匹配到指定索引节，以下为二级目录：');
          for (final s in snap.indexSections.where((e) => e.level == 2)) {
            buf.writeln('  ## ${s.title}  [L${s.startLine}-L${s.endLine}]');
          }
        } else {
          for (final sec in matched) {
            _writeSectionSlice(buf, snap.indexPath!, sec, lines);
          }
        }
      } else {
        buf.writeln('=== 资料索引目录（可用 index_queries 精准展开）===');
        for (final s in snap.indexSections.where((e) => e.level == 2)) {
          buf.writeln('  ## ${s.title}  [L${s.startLine}-L${s.endLine}]');
        }
        buf.writeln();
      }
    }

    return buf.toString().trimRight();
  }

  /// 等价于 `备稿.py search`：确定性全文/索引/大纲检索，返回精确路径与行号。
  Future<({int hitCount, bool truncated, String formatted, List<WritingLocationRef> locations})>
  searchFiles(
    WritingProjectEntry project,
    String query, {
    String? world,
    String scope = 'all', // body | index | outline | all
    int contextLines = 0,
    int maxHits = 50,
    bool fixedString = false,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return (
        hitCount: 0,
        truncated: false,
        formatted: '搜索词不能为空。',
        locations: const <WritingLocationRef>[],
      );
    }
    final snap = await inspectWorkspace(project, world: world);
    final files = <String>[];
    final seenFiles = <String>{};
    void addFile(String? rel) {
      if (rel == null || rel.isEmpty) return;
      if (seenFiles.add(rel)) files.add(rel);
    }

    if (scope == 'index' || scope == 'all') {
      addFile(snap.indexPath);
      for (final idx in snap.indexRelativePaths) {
        addFile(idx);
      }
    }
    if (scope == 'outline' || scope == 'all') {
      addFile(snap.outlinePath);
    }
    if (scope == 'body' || scope == 'all') {
      for (final c in snap.chapters) {
        addFile(c.relativePath);
      }
    }
    if (scope == 'all') {
      addFile(snap.notePath);
      void collectDocs(List<WritingFreeNode> nodes) {
        for (final n in nodes) {
          if (n.relativePath != null) addFile(n.relativePath);
          if (n.children.isNotEmpty) collectDocs(n.children);
        }
      }

      collectDocs(snap.freeNodes);
    }

    RegExp matcher;
    if (fixedString) {
      matcher = RegExp(RegExp.escape(trimmed), caseSensitive: false);
    } else {
      try {
        matcher = RegExp(trimmed, caseSensitive: false);
      } catch (_) {
        matcher = RegExp(RegExp.escape(trimmed), caseSensitive: false);
      }
    }

    final buf = StringBuffer();
    final locs = <WritingLocationRef>[];
    var hits = 0;
    var truncated = false;
    final ctx = contextLines.clamp(0, 5);
    final limit = maxHits.clamp(1, 200);

    for (final rel in files) {
      final raw = await readTextFile(project, rel);
      final lines = _splitLines(raw);
      for (var i = 0; i < lines.length; i++) {
        if (!matcher.hasMatch(lines[i])) continue;
        if (hits >= limit) {
          truncated = true;
          break;
        }
        hits++;
        final ln = i + 1;
        locs.add(
          WritingLocationRef(
            relativePath: rel,
            startLine: ln,
            endLine: ln,
            description: lines[i].trim(),
          ),
        );
        if (ctx == 0) {
          buf.writeln('$rel:$ln: ${lines[i]}');
        } else {
          final s = (ln - ctx).clamp(1, lines.length);
          final e = (ln + ctx).clamp(1, lines.length);
          buf.writeln('--- $rel:$ln ---');
          for (var k = s; k <= e; k++) {
            final mark = k == ln ? '>' : ' ';
            buf.writeln('$mark $k: ${lines[k - 1]}');
          }
        }
      }
      if (truncated) break;
    }

    if (hits == 0) {
      return (
        hitCount: 0,
        truncated: false,
        formatted: '未找到匹配项（范围：$scope，查询：$trimmed，已检索 ${files.length} 个文件）。',
        locations: const <WritingLocationRef>[],
      );
    }
    if (truncated) {
      buf.writeln('\n[已达到单次上限 $limit 条，可缩小 scope 或更精确的关键词]');
    }
    return (
      hitCount: hits,
      truncated: truncated,
      formatted: buf.toString().trimRight(),
      locations: locs,
    );
  }

  /// 等价于 `备稿.py check [--fix]`：校验连续编号、首行 `# `、UTF-8 无 BOM + LF 与 `note.md` 字数红线。
  Future<WritingCheckReport> checkWorkspace(
    WritingProjectEntry project, {
    String? world,
    bool fix = false,
  }) async {
    final snap = await inspectWorkspace(project, world: world);
    final issues = <WritingCheckIssue>[];
    var fixedCount = 0;

    final filesToCheckEncoding = <String>[
      if (snap.personaPath != null) snap.personaPath!,
      if (snap.notePath != null) snap.notePath!,
      if (snap.outlinePath != null) snap.outlinePath!,
      if (snap.indexPath != null) snap.indexPath!,
      for (final c in snap.chapters) c.relativePath,
    ];

    for (final rel in filesToCheckEncoding) {
      final f = resolveSafeFile(project, rel);
      if (!await f.exists()) continue;
      final bytes = await f.readAsBytes();
      final hasBom =
          bytes.length >= 3 &&
          bytes[0] == _utf8Bom[0] &&
          bytes[1] == _utf8Bom[1] &&
          bytes[2] == _utf8Bom[2];
      final hasCrlf = _containsCrlf(bytes);
      if (hasBom || hasCrlf) {
        if (fix) {
          final text = _normalizeLf(await _readUtf8Text(f));
          await _writeUtf8Lf(f, text);
          fixedCount++;
        } else {
          issues.add(
            WritingCheckIssue(
              relativePath: rel,
              message:
                  '编码/换行不规范（${[if (hasBom) '含 UTF-8 BOM', if (hasCrlf) '含 CRLF'].join('、')}）',
              fixable: true,
            ),
          );
        }
      }
    }

    // 检查章节编号连续性与首行 `# ` 标题
    var expected = 1;
    for (final ch in snap.chapters) {
      if (ch.number == null) {
        issues.add(
          WritingCheckIssue(
            relativePath: ch.relativePath,
            message: '文件名不符合 NN_标题.md 规范',
          ),
        );
      } else {
        if (ch.number != expected) {
          issues.add(
            WritingCheckIssue(
              relativePath: ch.relativePath,
              message: '编号断档或重复：期望 ${expected.toString().padLeft(2, '0')}，实际 ${ch.numberLabel}',
            ),
          );
          expected = ch.number!;
        }
        expected++;
      }
      final raw = await readTextFile(project, ch.relativePath);
      final firstNonEmpty = _splitLines(raw)
          .firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
      if (!firstNonEmpty.trimLeft().startsWith('# ')) {
        issues.add(
          WritingCheckIssue(
            relativePath: ch.relativePath,
            message: '首行缺少规范 `# 章节标题`',
          ),
        );
      }
    }

    if (snap.noteOverLimit) {
      issues.add(
        WritingCheckIssue(
          relativePath: 'note.md',
          message: '草稿纸超出字数上限（${snap.noteCharCount} / ${project.noteLimit} 字），请精简或归并进大纲',
        ),
      );
    }

    return WritingCheckReport(
      world: snap.activeWorld,
      chapterCount: snap.chapters.length,
      totalWords: snap.totalWords,
      noteChars: snap.noteCharCount,
      noteLimit: project.noteLimit,
      issues: issues,
      fixedCount: fixedCount,
    );
  }

  /// 简洁逐行 Diff 算法（用于大改已有旧章确认视图）。
  static List<WritingDiffLine> computeDiffLines(
    String oldText,
    String newText,
  ) {
    final a = _splitLines(_normalizeLf(oldText));
    final b = _splitLines(_normalizeLf(newText));
    final m = a.length;
    final n = b.length;

    // 针对超长文档的公共前后缀裁剪，保持 Diff 毫秒级响应
    var prefix = 0;
    while (prefix < m && prefix < n && a[prefix] == b[prefix]) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < (m - prefix) &&
        suffix < (n - prefix) &&
        a[m - 1 - suffix] == b[n - 1 - suffix]) {
      suffix++;
    }

    final aMid = a.sublist(prefix, m - suffix);
    final bMid = b.sublist(prefix, n - suffix);
    final result = <WritingDiffLine>[];

    // 仅展示变动周边最多 2 行上下文，简洁可读
    final ctxBeforeStart = (prefix - 2).clamp(0, prefix);
    for (var i = ctxBeforeStart; i < prefix; i++) {
      result.add(
        WritingDiffLine(
          lineNumber: i + 1,
          kind: WritingDiffLineKind.context,
          text: a[i],
        ),
      );
    }

    if (aMid.length * bMid.length <= 200000) {
      // 标准 LCS
      final dp = List.generate(
        aMid.length + 1,
        (_) => List<int>.filled(bMid.length + 1, 0),
      );
      for (var i = aMid.length - 1; i >= 0; i--) {
        for (var j = bMid.length - 1; j >= 0; j--) {
          if (aMid[i] == bMid[j]) {
            dp[i][j] = dp[i + 1][j + 1] + 1;
          } else {
            dp[i][j] = dp[i + 1][j] >= dp[i][j + 1]
                ? dp[i + 1][j]
                : dp[i][j + 1];
          }
        }
      }
      var i = 0;
      var j = 0;
      while (i < aMid.length && j < bMid.length) {
        if (aMid[i] == bMid[j]) {
          result.add(
            WritingDiffLine(
              lineNumber: prefix + i + 1,
              kind: WritingDiffLineKind.context,
              text: aMid[i],
            ),
          );
          i++;
          j++;
        } else if (dp[i + 1][j] >= dp[i][j + 1]) {
          result.add(
            WritingDiffLine(
              lineNumber: prefix + i + 1,
              kind: WritingDiffLineKind.removed,
              text: aMid[i],
            ),
          );
          i++;
        } else {
          result.add(
            WritingDiffLine(
              lineNumber: prefix + j + 1,
              kind: WritingDiffLineKind.added,
              text: bMid[j],
            ),
          );
          j++;
        }
      }
      while (i < aMid.length) {
        result.add(
          WritingDiffLine(
            lineNumber: prefix + i + 1,
            kind: WritingDiffLineKind.removed,
            text: aMid[i],
          ),
        );
        i++;
      }
      while (j < bMid.length) {
        result.add(
          WritingDiffLine(
            lineNumber: prefix + j + 1,
            kind: WritingDiffLineKind.added,
            text: bMid[j],
          ),
        );
        j++;
      }
    } else {
      for (var i = 0; i < aMid.length; i++) {
        result.add(
          WritingDiffLine(
            lineNumber: prefix + i + 1,
            kind: WritingDiffLineKind.removed,
            text: aMid[i],
          ),
        );
      }
      for (var j = 0; j < bMid.length; j++) {
        result.add(
          WritingDiffLine(
            lineNumber: prefix + j + 1,
            kind: WritingDiffLineKind.added,
            text: bMid[j],
          ),
        );
      }
    }

    final ctxAfterEnd = (m - suffix + 2).clamp(m - suffix, m);
    for (var i = m - suffix; i < ctxAfterEnd; i++) {
      result.add(
        WritingDiffLine(
          lineNumber: i + 1,
          kind: WritingDiffLineKind.context,
          text: a[i],
        ),
      );
    }

    return result;
  }

  /// 从资料员汇报或正文索引中提取精确的 `路径:起-止行` 位置清单。
  static List<WritingLocationRef> extractLocationsFromText(
    String text, {
    List<WritingChapterInfo> chapters = const [],
  }) {
    final seen = <String>{};
    final out = <WritingLocationRef>[];
    for (final rawLine in _splitLines(text)) {
      final trimmed = rawLine.trim();
      for (final m in _locationLineRe.allMatches(trimmed)) {
        final path = m.group(1)!.replaceAll('\\', '/');
        final s = int.tryParse(m.group(2) ?? '') ?? 1;
        final e = int.tryParse(m.group(3) ?? '') ?? s;
        final key = '$path:$s-$e';
        if (seen.add(key)) {
          out.add(
            WritingLocationRef(relativePath: path, startLine: s, endLine: e),
          );
        }
      }
    }
    // 也解析内联短格式如 `（02:118）`、`（07:39-41）`
    if (chapters.isNotEmpty) {
      for (final m in _shortRefRe.allMatches(text)) {
        final chapNum = int.tryParse(m.group(1) ?? '');
        final s = int.tryParse(m.group(2) ?? '') ?? 1;
        final e = int.tryParse(m.group(3) ?? '') ?? s;
        final ch = chapters.where((c) => c.number == chapNum).firstOrNull;
        if (ch == null) continue;
        final key = '${ch.relativePath}:$s-$e';
        if (seen.add(key)) {
          out.add(
            WritingLocationRef(
              relativePath: ch.relativePath,
              startLine: s,
              endLine: e,
              description: ch.displayTitle,
            ),
          );
        }
      }
    }
    return out;
  }

  /// 一键原生导出手机阅读器通用 `.txt` 与标准 EPUB 3 `.epub`（不依赖 Python）。
  Future<WritingExportResult> exportBook(
    WritingProjectEntry project, {
    String? world,
    String? coverRelativePath,
    String? subtitle,
    String? description,
  }) async {
    final snap = await inspectWorkspace(project, world: world);
    if (snap.chapters.isEmpty) {
      throw StateError('当前作品《${snap.activeWorld}》暂无可导出的正文章节。');
    }

    final exportDir = Directory(p.join(project.rootPath, '导出'));
    await exportDir.create(recursive: true);
    final safeBase = _sanitizeFolderName(snap.activeWorld);
    final txtFile = File(p.join(exportDir.path, '$safeBase.txt'));
    final epubFile = File(p.join(exportDir.path, '$safeBase.epub'));

    final fullTitle =
        (project.kind == WritingProjectKind.series ||
            snap.activeWorld != project.name)
        ? '${project.name}：${snap.activeWorld}'
        : snap.activeWorld;

    // 1. 生成干净的 TXT
    final txtBuf = StringBuffer()
      ..writeln(fullTitle)
      ..writeln(
        subtitle?.trim().isNotEmpty == true
            ? subtitle!.trim()
            : '共 ${snap.chapters.length} 章 · ${snap.totalWords} 字',
      )
      ..writeln('=' * 40)
      ..writeln();

    final epubChapters = <({String id, String fileName, String title, String partTitle, List<String> paragraphs})>[];
    var chapIdx = 0;

    for (final part in snap.parts) {
      if (snap.parts.length > 1) {
        txtBuf
          ..writeln()
          ..writeln('【${part.title}】')
          ..writeln('-' * 32)
          ..writeln();
      }
      for (final ch in part.chapters) {
        chapIdx++;
        final raw = await readTextFile(project, ch.relativePath);
        final lines = _splitLines(raw);
        var title = ch.displayTitle;
        var bodyStart = 0;
        for (var i = 0; i < lines.length; i++) {
          final s = lines[i].trim();
          if (s.isEmpty) continue;
          if (s.startsWith('#')) {
            title = s.replaceFirst(RegExp(r'^#+\s*'), '').trim();
            bodyStart = i + 1;
          }
          break;
        }
        final paragraphs = <String>[
          for (final line in lines.sublist(bodyStart))
            if (line.trim().isNotEmpty) line.trim(),
        ];
        txtBuf.writeln(title);
        txtBuf.writeln();
        for (final para in paragraphs) {
          txtBuf.writeln('　　$para');
        }
        txtBuf.writeln('\n');

        final id = 'chap_${chapIdx.toString().padLeft(3, '0')}';
        epubChapters.add((
          id: id,
          fileName: '$id.xhtml',
          title: title,
          partTitle: snap.parts.length > 1 ? part.title : '',
          paragraphs: paragraphs,
        ));
      }
    }
    await _writeUtf8Lf(txtFile, txtBuf.toString());

    // 2. 构建标准 EPUB 3 压缩包
    final archive = Archive();
    final mimetypeBytes = utf8.encode('application/epub+zip');
    archive.addFile(
      ArchiveFile.noCompress('mimetype', mimetypeBytes.length, mimetypeBytes),
    );
    _addUtf8ArchiveFile(
      archive,
      'META-INF/container.xml',
      '''<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''',
    );

    _addUtf8ArchiveFile(
      archive,
      'OEBPS/style.css',
      '''body { font-family: serif; line-height: 1.8; margin: 1.2em; }
h1 { font-size: 1.35em; margin: 1.2em 0 0.8em; }
p { text-indent: 2em; margin: 0.45em 0; }
.part { text-align: center; margin: 2em 0 1em; font-size: 1.15em; color: #555; }''',
    );

    // 可选封面
    String? coverHref;
    String? coverMime;
    final chosenCover =
        coverRelativePath ??
        (snap.referenceImages.isNotEmpty ? snap.referenceImages.first : null);
    if (chosenCover != null) {
      final coverFile = resolveSafeFile(project, chosenCover);
      if (await coverFile.exists()) {
        final ext = p.extension(chosenCover).toLowerCase();
        coverMime = ext == '.png' ? 'image/png' : 'image/jpeg';
        coverHref = 'cover$ext';
        final cBytes = await coverFile.readAsBytes();
        archive.addFile(ArchiveFile('OEBPS/$coverHref', cBytes.length, cBytes));
      }
    }

    for (final ch in epubChapters) {
      final bodyHtml = StringBuffer();
      if (ch.partTitle.isNotEmpty &&
          epubChapters.firstWhere((e) => e.partTitle == ch.partTitle).id ==
              ch.id) {
        bodyHtml.writeln('<div class="part">${_xmlEscape(ch.partTitle)}</div>');
      }
      bodyHtml.writeln('<h1>${_xmlEscape(ch.title)}</h1>');
      for (final para in ch.paragraphs) {
        bodyHtml.writeln('<p>${_xmlEscape(para)}</p>');
      }
      _addUtf8ArchiveFile(
        archive,
        'OEBPS/${ch.fileName}',
        '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="zh-CN">
<head><meta charset="UTF-8"/><title>${_xmlEscape(ch.title)}</title><link rel="stylesheet" type="text/css" href="style.css"/></head>
<body>
${bodyHtml.toString()}
</body>
</html>''',
      );
    }

    final navItems = epubChapters
        .map((c) => '<li><a href="${c.fileName}">${_xmlEscape(c.title)}</a></li>')
        .join('\n      ');
    _addUtf8ArchiveFile(
      archive,
      'OEBPS/nav.xhtml',
      '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="zh-CN">
<head><meta charset="UTF-8"/><title>目录</title></head>
<body>
  <nav epub:type="toc" id="toc">
    <h1>目录</h1>
    <ol>
      $navItems
    </ol>
  </nav>
</body>
</html>''',
    );

    final bookUuid = 'urn:uuid:${_uuid.v4()}';
    final nowIso = '${DateTime.now().toUtc().toIso8601String().split('.').first}Z';
    final manifestItems = [
      '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>',
      '<item id="css" href="style.css" media-type="text/css"/>',
      if (coverHref != null && coverMime != null)
        '<item id="cover-image" href="$coverHref" media-type="$coverMime" properties="cover-image"/>',
      for (final c in epubChapters)
        '<item id="${c.id}" href="${c.fileName}" media-type="application/xhtml+xml"/>',
    ].join('\n    ');
    final spineItems = [
      for (final c in epubChapters) '<itemref idref="${c.id}"/>',
    ].join('\n    ');

    _addUtf8ArchiveFile(
      archive,
      'OEBPS/content.opf',
      '''<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="pub-id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="pub-id">$bookUuid</dc:identifier>
    <dc:title>${_xmlEscape(fullTitle)}</dc:title>
    <dc:language>zh-CN</dc:language>
    <dc:description>${_xmlEscape(description ?? '由 W.O.F 写作工坊导出 · 共 ${snap.chapters.length} 章 · ${snap.totalWords} 字')}</dc:description>
    <meta property="dcterms:modified">$nowIso</meta>
  </metadata>
  <manifest>
    $manifestItems
  </manifest>
  <spine>
    $spineItems
  </spine>
</package>''',
    );

    final zipBytes = ZipEncoder().encode(archive);
    if (zipBytes == null) {
      throw StateError('EPUB 打包失败');
    }
    await epubFile.writeAsBytes(zipBytes, flush: true);

    return WritingExportResult(
      world: snap.activeWorld,
      chapterCount: snap.chapters.length,
      totalWords: snap.totalWords,
      txtPath: txtFile.path,
      epubPath: epubFile.path,
    );
  }

  // ───────── 私有辅助 ─────────

  Future<String?> _resolveOutlineRelativePath(
    WritingProjectEntry project,
    String world,
  ) async {
    final candidates = project.kind == WritingProjectKind.series
        ? ['大纲/$world.md', '大纲.md']
        : ['大纲.md', '大纲/$world.md'];
    for (final rel in candidates) {
      if (await File(p.join(project.rootPath, rel)).exists()) return rel;
    }
    return null;
  }

  Future<String?> _resolveIndexRelativePath(
    WritingProjectEntry project,
    String world, {
    Set<String> freeIndexPaths = const {},
  }) async {
    final candidates = [
      if (project.kind == WritingProjectKind.series || world != project.name)
        '资料/$world.md',
      '资料/索引.md',
      '资料/$world.md',
    ];
    for (final rel in candidates) {
      if (await File(p.join(project.rootPath, rel)).exists()) return rel;
    }
    // 若自由资料区存在任意标记为 index 的自定义文件，优先匹配当前作品名，其次取首个存在的索引文件
    if (freeIndexPaths.isNotEmpty) {
      for (final rel in freeIndexPaths) {
        if (p.basenameWithoutExtension(rel).contains(world) &&
            await File(p.join(project.rootPath, rel)).exists()) {
          return rel;
        }
      }
      for (final rel in freeIndexPaths) {
        if (await File(p.join(project.rootPath, rel)).exists()) return rel;
      }
    }
    return null;
  }

  Future<bool> _usesBookSubdir(
    WritingProjectEntry project,
    String world, {
    List<WritingFreeNode> freeNodes = const [],
  }) async {
    if (project.kind == WritingProjectKind.series) return true;
    final w = world.trim();
    if (w.isEmpty) return false;
    if (collectBookKeys(freeNodes).contains(w)) return true;
    return Directory(p.join(project.rootPath, '正文', w)).exists();
  }

  Future<List<String>> _listRelativeFiles(
    String rootPath,
    String subDir, {
    required Set<String> extensions,
  }) async {
    final dir = Directory(p.join(rootPath, subDir));
    if (!await dir.exists()) return const [];
    final out = <String>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final ext = p.extension(entity.path).toLowerCase();
      if (extensions.contains(ext)) {
        out.add('$subDir/${p.basename(entity.path)}');
      }
    }
    out.sort();
    return out;
  }

  Future<List<WritingChapterInfo>> _scanChapters(
    WritingProjectEntry project,
    String world, {
    required bool useBookSubdir,
    required Set<int> indexedNums,
    required Map<int, String> povByChapNum,
  }) async {
    final dir = useBookSubdir
        ? Directory(p.join(project.rootPath, '正文', world))
        : Directory(p.join(project.rootPath, '正文'));
    if (!await dir.exists()) return const [];

    final files = <File>[];
    await for (final e in dir.list(followLinks: false)) {
      if (e is File && e.path.toLowerCase().endsWith('.md')) {
        files.add(e);
      }
    }
    files.sort((a, b) {
      final na = chapterFileRe.firstMatch(p.basename(a.path));
      final nb = chapterFileRe.firstMatch(p.basename(b.path));
      final ka = na != null ? int.parse(na.group(1)!) : 999999;
      final kb = nb != null ? int.parse(nb.group(1)!) : 999999;
      if (ka != kb) return ka.compareTo(kb);
      return p.basename(a.path).compareTo(p.basename(b.path));
    });

    final out = <WritingChapterInfo>[];
    for (final f in files) {
      final name = p.basename(f.path);
      final m = chapterFileRe.firstMatch(name);
      final numVal = m != null ? int.tryParse(m.group(1)!) : null;
      final fallbackTitle = m != null
          ? m.group(2)!
          : p.basenameWithoutExtension(name);
      final bytes = await f.readAsBytes();
      final hasBom =
          bytes.length >= 3 &&
          bytes[0] == _utf8Bom[0] &&
          bytes[1] == _utf8Bom[1] &&
          bytes[2] == _utf8Bom[2];
      final hasCrlf = _containsCrlf(bytes);
      final raw = _decodeUtf8Bytes(bytes);
      final words = measureChars(raw);
      final rel = useBookSubdir ? '正文/$world/$name' : '正文/$name';
      out.add(
        WritingChapterInfo(
          relativePath: rel,
          fileName: name,
          number: numVal,
          displayTitle: fallbackTitle,
          wordCount: words,
          povLabel: numVal != null ? (povByChapNum[numVal] ?? '') : '',
          indexed: numVal != null && indexedNums.contains(numVal),
          hasBom: hasBom,
          hasCrlf: hasCrlf,
        ),
      );
    }
    return out;
  }

  List<WritingChapterPart> _groupChaptersByOutline(
    List<WritingChapterInfo> chapters,
    String outlineRaw,
    List<WritingMarkdownSection> sections,
  ) {
    if (chapters.isEmpty) return const [];
    final partSpecs = <(String title, int startNum, int endNum)>[];
    final outlineLines = _splitLines(outlineRaw);

    for (final sec in sections) {
      if (!_partHeaderRe.hasMatch(sec.title.trim())) continue;
      final slice = outlineLines
          .sublist(
            (sec.startLine - 1).clamp(0, outlineLines.length),
            sec.endLine.clamp(0, outlineLines.length),
          )
          .join('\n');
      var minN = 999999;
      var maxN = -1;
      // 检查标题自身里的范围，例如 `第一部　井口与灯（01–14）` 或 `第一部　井口与灯·分章（01–14，约 6.5 万字）`
      final titleRange = RegExp(
        r'[（(]\s*(\d{2,})\s*[–\-—~]\s*(\d{2,})(?:[，,\s）)])',
      ).firstMatch(sec.title);
      if (titleRange != null) {
        minN = int.tryParse(titleRange.group(1)!) ?? minN;
        maxN = int.tryParse(titleRange.group(2)!) ?? maxN;
      } else {
        for (final m in _chapterRefInOutlineRe.allMatches(slice)) {
          final a = int.tryParse(m.group(1) ?? m.group(2) ?? m.group(3) ?? '');
          final b = int.tryParse(m.group(4) ?? '');
          if (a != null) {
            if (a < minN) minN = a;
            if (a > maxN) maxN = a;
          }
          if (b != null && b > maxN) maxN = b;
        }
      }
      if (maxN >= minN && minN < 999999) {
        final rawTitle = sec.title.trim();
        final cleanTitle = rawTitle
            .replaceFirst(RegExp(r'[·・]?分章.*$'), '')
            .replaceFirst(RegExp(r'[（(][^）)]*[）)]\s*$'), '')
            .trim();
        partSpecs.add((
          cleanTitle.isEmpty ? rawTitle : cleanTitle,
          minN,
          maxN,
        ));
      }
    }

    if (partSpecs.isEmpty) {
      return [
        WritingChapterPart(id: 'all', title: '全部章节', chapters: chapters),
      ];
    }

    final parts = <WritingChapterPart>[];
    final assigned = <String>{};
    for (var i = 0; i < partSpecs.length; i++) {
      final (title, s, e) = partSpecs[i];
      final group = chapters.where((c) {
        final n = c.number;
        return n != null && n >= s && n <= e;
      }).toList();
      if (group.isNotEmpty) {
        for (final c in group) {
          assigned.add(c.relativePath);
        }
        parts.add(
          WritingChapterPart(id: 'part_$i', title: title, chapters: group),
        );
      }
    }
    final remaining = chapters
        .where((c) => !assigned.contains(c.relativePath))
        .toList();
    if (remaining.isNotEmpty) {
      parts.add(
        WritingChapterPart(id: 'part_rest', title: '其余章节', chapters: remaining),
      );
    }
    return parts;
  }

  List<WritingMarkdownSection> _matchSections(
    List<WritingMarkdownSection> sections,
    List<String> queries,
  ) {
    final matched = <WritingMarkdownSection>[];
    final seen = <(int, int)>{};
    for (final q in queries) {
      final low = q.trim().toLowerCase();
      if (low.isEmpty) continue;
      for (final s in sections) {
        if (s.title.toLowerCase().contains(low)) {
          final key = (s.startLine, s.endLine);
          if (seen.add(key)) matched.add(s);
        }
      }
    }
    return matched;
  }

  void _writeSectionSlice(
    StringBuffer buf,
    String relPath,
    WritingMarkdownSection sec,
    List<String> lines,
  ) {
    buf.writeln(
      '--- $relPath:${sec.startLine}-${sec.endLine} (${'#' * sec.level} ${sec.title}) ---',
    );
    for (var i = sec.startLine; i <= sec.endLine && i <= lines.length; i++) {
      buf.writeln('$i: ${lines[i - 1]}');
    }
    buf.writeln();
  }

  static Future<String> _readUtf8Text(File file) async {
    final bytes = await file.readAsBytes();
    return _decodeUtf8Bytes(bytes);
  }

  static String _decodeUtf8Bytes(List<int> bytes) {
    var offset = 0;
    if (bytes.length >= 3 &&
        bytes[0] == _utf8Bom[0] &&
        bytes[1] == _utf8Bom[1] &&
        bytes[2] == _utf8Bom[2]) {
      offset = 3;
    }
    final decoded = utf8.decode(
      offset == 0 ? bytes : bytes.sublist(offset),
      allowMalformed: true,
    );
    return _normalizeLf(decoded);
  }

  static String _normalizeLf(String s) =>
      s.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  static List<String> _splitLines(String text) {
    if (text.isEmpty) return const [];
    final normalized = _normalizeLf(text);
    final lines = normalized.split('\n');
    if (lines.isNotEmpty && lines.last.isEmpty && normalized.endsWith('\n')) {
      lines.removeLast();
    }
    return lines;
  }

  static bool _containsCrlf(List<int> bytes) {
    for (var i = 0; i < bytes.length; i++) {
      if (bytes[i] == 0x0D) return true;
    }
    return false;
  }

  static Future<void> _writeUtf8Lf(File file, String content) async {
    await file.parent.create(recursive: true);
    final bytes = utf8.encode(_normalizeLf(content));
    await file.writeAsBytes(bytes, flush: true);
  }

  static String _sanitizeFolderName(String name) => name
      .replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')
      .replaceAll(RegExp(r'\s+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');

  static String _sanitizeFileNamePreserveExt(String name) {
    final ext = p.extension(name);
    final stem = ext.isEmpty ? name : name.substring(0, name.length - ext.length);
    final safeStem = _sanitizeFolderName(stem);
    return '${safeStem.isEmpty ? 'untitled' : safeStem}${ext.toLowerCase()}';
  }

  static List<WritingFreeNode> _mapNodes(
    List<WritingFreeNode> nodes,
    WritingFreeNode Function(WritingFreeNode) fn,
  ) => [
    for (final n in nodes)
      fn(
        n.children.isEmpty
            ? n
            : n.copyWith(children: _mapNodes(n.children, fn)),
      ),
  ];

  static bool _containsNodeId(List<WritingFreeNode> nodes, String id) {
    for (final n in nodes) {
      if (n.id == id) return true;
      if (n.children.isNotEmpty && _containsNodeId(n.children, id)) return true;
    }
    return false;
  }

  static List<WritingFreeNode> _removeNodeById(
    List<WritingFreeNode> nodes,
    String id,
  ) => [
    for (final n in nodes)
      if (n.id != id)
        n.children.isEmpty
            ? n
            : n.copyWith(children: _removeNodeById(n.children, id)),
  ];

  static List<WritingFreeNode> _insertNode(
    List<WritingFreeNode> nodes,
    WritingFreeNode item, {
    String? parentId,
    int? index,
  }) {
    if (parentId == null) {
      final list = List<WritingFreeNode>.from(nodes);
      final idx = index == null ? list.length : index.clamp(0, list.length);
      list.insert(idx, item);
      return list;
    }
    var inserted = false;
    List<WritingFreeNode> walk(List<WritingFreeNode> cur) => [
      for (final n in cur)
        if (n.id == parentId && n.isFolder)
          () {
            inserted = true;
            final kids = List<WritingFreeNode>.from(n.children);
            final idx =
                index == null ? kids.length : index.clamp(0, kids.length);
            kids.insert(idx, item);
            return n.copyWith(expanded: true, children: kids);
          }()
        else if (n.children.isNotEmpty)
          n.copyWith(children: walk(n.children))
        else
          n,
    ];
    final next = walk(nodes);
    if (!inserted) {
      return [...next, item];
    }
    return next;
  }

  static void _addUtf8ArchiveFile(
    Archive archive,
    String name,
    String content,
  ) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  static String _xmlEscape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String _chineseNumeral(int n) {
    const digits = ['零', '一', '二', '三', '四', '五', '六', '七', '八', '九'];
    if (n <= 0) return '$n';
    if (n < 10) return digits[n];
    if (n < 20) return n == 10 ? '十' : '十${digits[n % 10]}';
    if (n < 100) {
      final t = n ~/ 10;
      final u = n % 10;
      return '${digits[t]}十${u == 0 ? '' : digits[u]}';
    }
    return '$n';
  }
}
