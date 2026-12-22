import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:synchronized/synchronized.dart';
import 'package:uuid/uuid.dart';

import '../../core/nai_agent/agent_tool.dart';
import '../../core/utils/localization_extension.dart';
import '../models/creation_statistics.dart';
import '../models/writing_studio/writing_studio_models.dart';

part 'creation_history.dart';
part 'writing_external.dart';
part 'writing_workspace_history.dart';

typedef WritingProjectRegistry = ({
  List<WritingProjectEntry> projects,
  String? activeProjectId,
  String? docFontFamily,
  WritingEngineMode engineMode,
  String writerPromptPrefix,
  String globalStyleInstruction,
  bool splitViewEnabled,
  double splitRatio,
});

class WritingPathDenied extends StateError {
  WritingPathDenied(super.message);
}

class WritingWriteConflict implements Exception {
  const WritingWriteConflict(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 写作工坊本地文件系统与确定性工具引擎：
/// - 本地检索、字数统计和导出，纯本地 Markdown 目录直连，不污染外部 Git 工作区；
/// - 同时兼容「系列多世界合集」（如 `E:\A.I\Novel`）与「单书独立项目」；
/// - 工具写入层原生强制路径越界拦截、UTF-8 无 BOM + LF 换行，以及资料员 `资料/` 目录硬写锁。
class WritingStudioService {
  WritingStudioService({required Directory dataRoot}) : _dataRoot = dataRoot;

  final Directory _dataRoot;
  final _writes = Lock();
  late final history = CreationHistory(_dataRoot);
  final _unreadable = <String, List<int>?>{};
  static const _uuid = Uuid();
  static const List<int> _utf8Bom = [0xEF, 0xBB, 0xBF];

  static final RegExp chapterFileRe = RegExp(r'^(\d{2,})_(.+)\.md$');
  static final RegExp indexAuxRe = RegExp(r'_(图鉴草稿|.*检查)$');
  static final RegExp _mdHeadingPrefixRe = RegExp(
    r'^\s*#+\s*',
    multiLine: true,
  );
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
  Future<WritingProjectRegistry> loadRegistry() async {
    const empty = (
      projects: <WritingProjectEntry>[],
      activeProjectId: null,
      docFontFamily: null,
      engineMode: WritingEngineMode.pi,
      writerPromptPrefix: '',
      globalStyleInstruction: '',
      splitViewEnabled: false,
      splitRatio: 0.48,
    );
    return _readMetadata(registryFile, empty, _decodeRegistry);
  }

  WritingProjectRegistry _decodeRegistry(Map<String, dynamic> decoded) {
    final list = (decoded['projects'] as List)
        .cast<Map<String, dynamic>>()
        .map(WritingProjectEntry.fromJson)
        .toList();
    if (list.any((entry) => entry.id.isEmpty || entry.rootPath.isEmpty)) {
      throw const FormatException('Invalid project entry');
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
      writerPromptPrefix: decoded['writerPromptPrefix'] as String? ?? '',
      globalStyleInstruction: globalStyleInstruction,
      splitViewEnabled: splitViewEnabled,
      splitRatio: splitRatio,
    );
  }

  /// 用户选定可读副本后，保留失败原件。选择期间已修复的清单不可覆盖。
  Future<File> restoreRegistry(File source) => _writes.synchronized(() async {
    final file = registryFile;
    final damaged = _unreadable[file.path];
    final bytes = await source.readAsBytes();
    _decodeRegistry(jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>);
    if (damaged == null ||
        !const ListEquality<int>().equals(damaged, await file.readAsBytes())) {
      throw WritingWriteConflict(currentL10n.writing_fileChanged);
    }
    final backup = _recoveryFile('registry.json');
    await _writeBytes(backup, damaged);
    await _writeBytes(file, bytes);
    return backup;
  });

  /// 不存在才使用初始值。曾经读取失败的文件，必须先重新读成功才能写回。
  Future<T> _readMetadata<T>(
    File file,
    T missing,
    T Function(Map<String, dynamic>) decode,
  ) async {
    _unreadable[file.path] = null;
    var result = missing;
    if (await file.exists()) {
      final bytes = await file.readAsBytes();
      _unreadable[file.path] = bytes;
      result = decode(jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>);
    }
    _unreadable.remove(file.path);
    return result;
  }

  /// 持久化项目登记表与写作工坊偏好（原子替换）。
  Future<void> saveRegistry({
    required List<WritingProjectEntry> projects,
    required String? activeProjectId,
    String? docFontFamily,
    WritingEngineMode engineMode = WritingEngineMode.pi,
    String writerPromptPrefix = '',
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
      'writerPromptPrefix': writerPromptPrefix,
      'globalStyleInstruction': globalStyleInstruction,
      'splitViewEnabled': splitViewEnabled,
      'splitRatio': splitRatio.clamp(0.28, 0.72),
      'projects': [for (final item in projects) item.toJson()],
    });
    await _saveJson(registryFile, payload);
  }

  Future<void> _saveJson(File file, String payload) =>
      _writes.synchronized(() => _writeJson(file, payload));

  Future<void> _writeJson(File file, String payload) {
    if (_unreadable.containsKey(file.path)) {
      throw WritingWriteConflict(
        '${currentL10n.textStudio_storageReadFailed} ${file.path}',
      );
    }
    return _writeUtf8Lf(file, '$payload\n');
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
    return draft.copyWith(activeWorld: '');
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
        File(p.join(targetPath, writingNotePath(world))),
        '# $world · 当前工作区\n\n## 当前进度\n\n- 刚开档，准备起草第一章。\n\n## 下一章要点\n\n- 待与主笔对齐切口与基调。\n\n## 待回收伏笔\n\n- 暂无。\n',
      );
      await _writeUtf8Lf(
        File(p.join(targetPath, '大纲', '$world.md')),
        '# $world·大纲\n\n> 正文才是事实，这里是计划。每写完一部，将草稿纸的要点归并回来。\n\n## 形式与基调\n\n- 视角与文风待定。\n\n## 第一部　开端\n\n- 第 01 章要点待补。\n',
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
    await Directory(
      p.join(project.rootPath, '正文', clean),
    ).create(recursive: true);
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
    if (snapshot.workspaceWide) {
      throw ArgumentError('Specify a book before creating a chapter.');
    }
    final nextNum = snapshot.nextChapterNumber.toString().padLeft(2, '0');
    final safeTitle = _sanitizeFolderName(
      title.trim().isEmpty ? '未命名章节' : title.trim(),
    );
    final relPath = '${snapshot.bodyDirectory}/${nextNum}_$safeTitle.md';
    final heading =
        '# 第${_chineseNumeral(snapshot.nextChapterNumber)}章　${title.trim().isEmpty ? '未命名章节' : title.trim()}';
    final content = initialBody != null && initialBody.trim().isNotEmpty
        ? '$heading\n\n${initialBody.trim()}\n'
        : '$heading\n\n';
    await writeTextFile(project, relPath, content, createOnly: true);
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
  Future<List<String>> listWorlds(WritingProjectEntry project) async =>
      (await _bookLayout(project)).worlds;

  Future<
    ({List<String> worlds, String? rootBook, List<WritingFreeNode>? savedTree})
  >
  _bookLayout(WritingProjectEntry project) async {
    var hasRootChapters = false;
    final names = <String>{};
    final bodyDir = Directory(p.join(project.rootPath, '正文'));
    if (await bodyDir.exists()) {
      await for (final e in bodyDir.list(followLinks: false)) {
        if (e is Directory) names.add(p.basename(e.path));
        if (e is File && e.path.toLowerCase().endsWith('.md')) {
          hasRootChapters = true;
        }
      }
    }
    // 旧项目的直铺章节和新增的分卷可以共存。遇到同名子目录时给直铺卷单独取名。
    String? rootBook;
    if (hasRootChapters) {
      rootBook = project.name;
      var suffix = 1;
      while (names.contains(rootBook)) {
        rootBook = '${project.name} ($suffix)';
        suffix++;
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
    if (names.isEmpty &&
        project.kind == WritingProjectKind.singleBook &&
        project.activeWorld != '') {
      rootBook = project.name;
    }
    if (rootBook != null) names.remove(rootBook);
    final worlds = names.toList()..sort();
    if (rootBook != null) worlds.insert(0, rootBook);
    if (worlds.isEmpty && project.activeWorld != '') worlds.add(project.name);
    return (worlds: worlds, rootBook: rootBook, savedTree: savedTree);
  }

  // ───────── 写作工坊 2.0：自由资料区树持久化、无侵入自发现与 CRUD ─────────

  /// 读取保存在启动器数据目录的自由资料区树（`null` 表示尚未自定义，需无侵入自发现）。
  Future<List<WritingFreeNode>?> loadSavedFreeTree(String projectId) async {
    try {
      return await _readMetadata<List<WritingFreeNode>?>(
        freeTreeFile(projectId),
        null,
        (decoded) => (decoded['nodes'] as List)
            .cast<Map<String, dynamic>>()
            .map(WritingFreeNode.fromJson)
            .toList(),
      );
    } catch (_) {
      // 仍允许从工作目录发现文档，保留损坏的资料树供修复。
      return null;
    }
  }

  /// 原子持久化自由资料区树（存在 `writing-studio-data/trees/<projectId>.json`，绝不污染外部目录）。
  Future<void> saveFreeTree(String projectId, List<WritingFreeNode> nodes) =>
      _writes.synchronized(() => _writeFreeTree(projectId, nodes));

  Future<void> _writeFreeTree(String projectId, List<WritingFreeNode> nodes) {
    final payload = const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'nodes': [for (final n in nodes) n.toJson()],
    });
    return _writeJson(freeTreeFile(projectId), payload);
  }

  /// 递归收集树中所有标记为 `index` 的相对路径集合（供资料员灵活写锁与内联橙色跳转使用）。
  static Set<String> collectIndexPaths(
    List<WritingFreeNode> nodes, {
    String? fallbackIndexPath,
  }) {
    return {
      for (final n in writingTreeNodes(nodes))
        if (n.isIndex && n.relativePath?.trim().isNotEmpty == true)
          normalizeRelativePath(n.relativePath!),
      if (fallbackIndexPath != null && fallbackIndexPath.trim().isNotEmpty)
        normalizeRelativePath(fallbackIndexPath),
    };
  }

  /// 保留侧栏顺序并去重。
  static List<String> collectBookKeys(List<WritingFreeNode> nodes) =>
      writingTreeNodes(nodes)
          .where((n) => n.isBook)
          .map((n) => (n.bookKey ?? n.label).trim())
          .where((key) => key.isNotEmpty)
          .toSet()
          .toList();

  static WritingFreeNode? findFreeNodeById(
    List<WritingFreeNode> nodes,
    String id,
  ) => writingTreeNodes(nodes).firstWhereOrNull((n) => n.id == id);

  Future<List<WritingFreeNode>> _discoverFreeTreeFromDisk(
    WritingProjectEntry project, {
    required List<String> worlds,
    required String activeWorld,
  }) async {
    final rootDir = Directory(project.rootPath);
    if (!await rootDir.exists()) return const [];
    final out = <WritingFreeNode>[];

    // 1. 若 `正文/` 下存在子目录（系列多世界或多卷项目），生成可折叠「世界作品」作品切换分组
    if (worlds.isNotEmpty) {
      out.add(
        WritingFreeNode(
          id: 'folder_books',
          kind: WritingFreeNodeKind.folder,
          label: '世界作品',
          expanded: true,
          children: [
            for (final w in worlds)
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
          kind: isNote
              ? WritingFreeNodeKind.scratchpad
              : WritingFreeNodeKind.doc,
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
    String? rootBook,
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
          final chDir = Directory(
            p.join(project.rootPath, '正文', key == rootBook ? null : key),
          );
          var chapCount = 0;
          if (await chDir.exists()) {
            await for (final e in chDir.list(followLinks: false)) {
              if (e is File && e.path.toLowerCase().endsWith('.md')) {
                chapCount++;
              }
            }
          }
          return node.copyWith(badgeText: chapCount > 0 ? '$chapCount 章' : '空');
        case WritingFreeNodeKind.indexDoc:
          final rel = node.relativePath;
          if (rel == null || rel.isEmpty) return node;
          final f = File(p.join(project.rootPath, rel));
          if (!await f.exists()) {
            return node.copyWith(wordCount: 0, badgeText: '');
          }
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
          // 系列旧版的共用 note.md 保留为普通文档，避免与当前作品草稿混淆。
          if (rootBook == null && rel.toLowerCase() == 'note.md') {
            node = node.copyWith(
              kind: WritingFreeNodeKind.doc,
              label: node.label == '草稿纸 $rel' ? rel : node.label,
              clearWordLimit: true,
            );
          } else if (isWritingNotePath(rel)) {
            final oldDefault =
                node.id == 'file_note.md' && node.wordLimit == 5000;
            node = node.copyWith(
              kind: WritingFreeNodeKind.scratchpad,
              wordLimit: oldDefault
                  ? project.noteLimit
                  : node.wordLimit ?? project.noteLimit,
            );
          }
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
    final hasExt =
        rawName.toLowerCase().endsWith('.md') ||
        rawName.toLowerCase().endsWith('.txt');
    final fileName = hasExt ? rawName : '$rawName.md';

    String rel;
    if (relativePath != null && relativePath.trim().isNotEmpty) {
      rel = normalizeRelativePath(relativePath);
    } else if (kind == WritingFreeNodeKind.scratchpad &&
        parentFolderId == null &&
        (fileName == 'note.md' || fileName == p.basename(snap.noteTarget))) {
      rel = snap.noteTarget;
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
      await writeTextFile(
        project,
        rel,
        initialContent ?? defaultBody,
        createOnly: true,
      );
    } else if (initialContent != null && initialContent.isNotEmpty) {
      throw WritingWriteConflict(currentL10n.writing_fileChanged);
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
    final next = _insertDocument(snap.freeNodes, created, parentFolderId);
    await saveFreeTree(project.id, next);
    return (nodes: next, created: created, relativePath: rel);
  }

  static List<WritingFreeNode> _insertDocument(
    List<WritingFreeNode> nodes,
    WritingFreeNode item,
    String? parentId,
  ) {
    if (parentId == null && item.relativePath!.startsWith('草稿纸/')) {
      final folder = writingTreeNodes(nodes).firstWhereOrNull(
        (n) => n.isFolder && (n.id == 'folder_草稿纸' || n.label == '草稿纸'),
      );
      if (folder == null) {
        return [
          ...nodes,
          WritingFreeNode(
            id: 'folder_草稿纸',
            label: '草稿纸',
            kind: WritingFreeNodeKind.folder,
            children: [item],
          ),
        ];
      }
      parentId = folder.id;
    }
    return _insertNode(nodes, item, parentId: parentId);
  }

  /// 在自由资料区新建一个「作品 / 卷册（book）」切换器组件并准备 `正文/<bookKey>/`。
  Future<
    ({List<WritingFreeNode> nodes, WritingFreeNode created, String bookKey})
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
    final snap = await inspectWorkspace(project);
    if (collectBookKeys(snap.freeNodes).contains(safeKey) ||
        (snap.chapters.isNotEmpty && snap.activeWorld == safeKey)) {
      throw WritingWriteConflict(currentL10n.writing_fileChanged);
    }
    await Directory(
      p.join(project.rootPath, '正文', safeKey),
    ).create(recursive: true);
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
    final norm = normalizeRelativePath(relativePath);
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

  static List<WritingFreeNode> withFolderExpanded(
    List<WritingFreeNode> nodes,
    String nodeId,
    bool expanded,
  ) => _mapNodes(
    nodes,
    (n) => n.id == nodeId && n.isFolder ? n.copyWith(expanded: expanded) : n,
  );

  /// 只在最新资料树中更新开合，避免覆盖资料员刚登记的索引。
  Future<void> saveFolderExpansion(
    WritingWorkspaceSnapshot snap,
    String nodeId,
    bool expanded,
  ) => _writes.synchronized(() async {
    final id = snap.project.id;
    final nodes = await loadSavedFreeTree(id) ?? snap.freeNodes;
    await _writeFreeTree(id, withFolderExpanded(nodes, nodeId, expanded));
  });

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

    final (:worlds, :rootBook, :savedTree) = await _bookLayout(project);
    final selected = world ?? project.activeWorld;
    final activeWorld = selected == null
        ? worlds.firstOrNull ?? ''
        : worlds.contains(selected)
        ? selected
        : '';
    final workspaceWide = activeWorld.isEmpty;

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

    final book = workspaceWide || activeWorld == rootBook ? null : activeWorld;
    final bodyDirectory = book == null ? '正文' : '正文/$book';
    final target = workspaceWide ? writingSharedNote : writingNotePath(book);
    final notePath = await resolveSafeFile(project, target).exists()
        ? target
        : null;

    // 大纲路径
    final outlineRel = workspaceWide
        ? null
        : await _resolveOutlineRelativePath(project, activeWorld);
    var outlineSections = const <WritingMarkdownSection>[];
    String outlineRaw = '';
    if (outlineRel != null) {
      outlineRaw = await _readUtf8Text(
        File(p.join(project.rootPath, outlineRel)),
      );
      outlineSections = parseMarkdownSections(_splitLines(outlineRaw), const {
        2,
      });
    }

    // 自由资料区树（无侵入自发现或持久化加载 + 实时字数/覆盖率水合）
    var rawFreeTree =
        savedTree ??
        await _discoverFreeTreeFromDisk(
          project,
          worlds: worlds.length == 1 && rootBook != null ? const [] : worlds,
          activeWorld: activeWorld,
        );
    if (rootBook != null &&
        worlds.length > 1 &&
        !collectBookKeys(rawFreeTree).contains(rootBook)) {
      rawFreeTree = [
        WritingFreeNode(
          id: 'book_$rootBook',
          kind: WritingFreeNodeKind.book,
          label: rootBook,
          bookKey: rootBook,
        ),
        ...rawFreeTree,
      ];
    }
    final hydratedFreeTree = await _hydrateFreeTree(
      project,
      rawFreeTree,
      rootBook,
    );
    // 复用侧栏统计。用户从侧栏移除了节点时，原文件仍可作为本书草稿。
    final noteChars = notePath == null
        ? 0
        : writingTreeNodes(hydratedFreeTree)
                  .firstWhereOrNull((node) => node.relativePath == notePath)
                  ?.wordCount ??
              measureChars(await readTextFile(project, notePath));
    final treeIndexPaths = collectIndexPaths(hydratedFreeTree);

    // 资料索引路径（优先匹配当前世界的 index 节点或传统 `资料/<world>.md`）
    final indexRel = workspaceWide
        ? null
        : await _resolveIndexRelativePath(
            project,
            activeWorld,
            freeIndexPaths: treeIndexPaths,
          );
    final allIndexPaths = collectIndexPaths(
      hydratedFreeTree,
      fallbackIndexPath: indexRel,
    );
    final (:indexSections, :indexCoverage, :indexedNums, :povByChapNum) =
        await _scanIndex(project, indexRel);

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
    final chapters = workspaceWide
        ? const <WritingChapterInfo>[]
        : await _scanChapters(
            project,
            bodyDirectory,
            indexedNums: indexedNums,
            povByChapNum: povByChapNum,
          );
    final parts = _groupChaptersByOutline(
      chapters,
      outlineRaw,
      outlineSections,
    );
    final totalWords = chapters.fold<int>(0, (s, c) => s + c.wordCount);

    return WritingWorkspaceSnapshot(
      project: project,
      rootBook: rootBook,
      bodyDirectory: bodyDirectory,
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
  }

  Future<
    ({
      List<WritingMarkdownSection> indexSections,
      String indexCoverage,
      Set<int> indexedNums,
      Map<int, String> povByChapNum,
    })
  >
  _scanIndex(WritingProjectEntry project, String? indexRel) async {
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

    return (
      indexSections: indexSections,
      indexCoverage: indexCoverage,
      indexedNums: indexedNums,
      povByChapNum: povByChapNum,
    );
  }

  static String normalizeRelativePath(String path) =>
      p.posix.normalize(path.trim().replaceAll('\\', '/'));

  /// 安全解析项目内相对路径（严禁 `..` 逃逸；`archivistOnly` 时正文严格只读，仅放行已标记索引文件与 `资料/`）。
  File resolveSafeFile(
    WritingProjectEntry project,
    String relativePath, {
    bool archivistOnly = false,
    Set<String> allowedIndexPaths = const {},
  }) {
    final cleaned = normalizeRelativePath(relativePath);
    if (cleaned.isEmpty || p.isAbsolute(cleaned)) {
      throw ArgumentError('必须传入项目内相对路径：$relativePath');
    }
    final rootAbs = p.normalize(p.absolute(project.rootPath));
    final targetAbs = p.normalize(p.join(rootAbs, cleaned));
    final relFromRoot = p
        .relative(targetAbs, from: rootAbs)
        .replaceAll('\\', '/');
    if (relFromRoot.isEmpty ||
        relFromRoot == '.' ||
        relFromRoot.startsWith('../') ||
        relFromRoot == '..' ||
        p.isAbsolute(relFromRoot)) {
      throw WritingPathDenied('安全拦截：路径越出写作项目根目录 ($relativePath)');
    }
    // 保护常见备份压缩包不被误改
    if (relFromRoot.toLowerCase().endsWith('.zip')) {
      throw WritingPathDenied('安全拦截：禁止写入或覆盖备份压缩包 ($relFromRoot)');
    }
    if (archivistOnly) {
      if (relFromRoot == '正文' || relFromRoot.startsWith('正文/')) {
        throw WritingPathDenied('权限硬红线：资料员正文严格只读，禁止写入正文目录（被拒路径：$relFromRoot）');
      }
      final normalizedAllowed = {
        for (final pth in allowedIndexPaths) normalizeRelativePath(pth),
      };
      if (!relFromRoot.startsWith('资料/') &&
          !normalizedAllowed.contains(relFromRoot)) {
        throw WritingPathDenied(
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
    final norm = normalizeRelativePath(relativePath);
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
    return _readUtf8Text(file);
  }

  /// 按 1-based 行号区间读取并格式化输出（保证模型拿到的行号 100% 准确）。
  Future<
    ({
      int totalLines,
      int startLine,
      int endLine,
      String formatted,
      String source,
    })
  >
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
      return (
        totalLines: 0,
        startLine: 1,
        endLine: 0,
        formatted: '（空文件）',
        source: text,
      );
    }
    final s = startLine.clamp(1, total);
    final e = (endLine ?? (s + 119)).clamp(s, total);
    final buf = StringBuffer()
      ..writeln(
        '=== ${relativePath.replaceAll('\\', '/')}:$s-$e（共 $total 行）===',
      );
    for (var i = s; i <= e; i++) {
      buf.writeln('$i: ${lines[i - 1]}');
    }
    return (
      totalLines: total,
      source: text,
      startLine: s,
      endLine: e,
      formatted: buf.toString().trimRight(),
    );
  }

  File _recoveryFile(String relativePath) => File(
    p.join(
      _dataRoot.path,
      'recovery',
      '${_uuid.v4()}-${p.basename(relativePath)}',
    ),
  );

  Future<String> saveRecoveryCopy(String relativePath, String content) async {
    final file = _recoveryFile(relativePath);
    await _writeUtf8Lf(file, content);
    return file.path;
  }

  /// 若调用方基于旧稿修订或撤销，先核对同一份 UTF-8 原稿。
  Future<({String relativePath, int chars, int lines, String? previousContent})>
  writeTextFile(
    WritingProjectEntry project,
    String relativePath,
    String content, {
    String? expectedContent,
    WritingVersionReason reason = WritingVersionReason.edit,
    bool createOnly = false,
    bool archivistOnly = false,
    Set<String> allowedIndexPaths = const {},
  }) => _writes.synchronized(() async {
    final file = resolveSafeFile(
      project,
      relativePath,
      archivistOnly: archivistOnly,
      allowedIndexPaths: allowedIndexPaths,
    );
    final exists = await file.exists();
    if (createOnly && exists) {
      throw WritingWriteConflict(currentL10n.writing_fileChanged);
    }
    final prev = exists ? _decodeForWrite(await file.readAsBytes()) : null;
    if (expectedContent != null && prev != _normalizeLf(expectedContent)) {
      throw WritingWriteConflict(currentL10n.writing_fileChanged);
    }
    final normalized = _normalizeLf(content);
    if (prev != null && normalized != prev && !archivistOnly) {
      final dir = _versions(project, relativePath);
      await _writeUtf8Lf(
        File(
          p.join(
            dir.path,
            '${DateTime.now().microsecondsSinceEpoch}_${reason.name}.md',
          ),
        ),
        prev,
      );
    }
    await _writeUtf8Lf(file, normalized);
    final path = normalizeRelativePath(relativePath);
    // 已自定义的侧栏不会再自动发现文件。主笔首次直接落笔时也登记到同一分组。
    if (prev == null &&
        reason == WritingVersionReason.writer &&
        isWritingNotePath(path)) {
      final saved = await loadSavedFreeTree(project.id);
      if (saved != null &&
          !writingTreeNodes(saved).any((n) => n.relativePath == path)) {
        final note = WritingFreeNode(
          id: 'file_$path',
          label: p.basename(path),
          kind: WritingFreeNodeKind.scratchpad,
          relativePath: path,
          wordLimit: project.noteLimit,
        );
        await _writeFreeTree(project.id, _insertDocument(saved, note, null));
      }
    }
    return (
      relativePath: path,
      chars: measureChars(normalized),
      lines: _splitLines(normalized).length,
      previousContent: prev,
    );
  });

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
    if (startLine < 1 || endLine < startLine || endLine > lines.length) {
      throw NaiAgentToolError(
        'invalid_args',
        'Cannot replace lines $startLine..$endLine in a ${lines.length}-line file. '
            'Read the file again. Use a whole-file write for an empty file.',
        {'line_count': lines.length},
      );
    }
    final repLines = replacement.isEmpty
        ? const <String>[]
        : _splitLines(_normalizeLf(replacement));
    final nextLines = [
      ...lines.sublist(0, startLine - 1),
      ...repLines,
      ...lines.sublist(endLine),
    ];
    final nextContent = '${nextLines.join('\n')}\n';
    return (oldContent: oldContent, newContent: nextContent);
  }

  /// 仅返回作品与资料概况，不附带文件正文。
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
        if (snap.notePath == null)
          '${snap.noteTarget}（未创建）'
        else
          '${snap.noteTarget}：${snap.noteCharCount}/${snap.noteLimit} 字${snap.noteOverLimit ? '（建议精简）' : ''}',
        if (snap.outlinePath != null) '大纲' else '无大纲',
        if (snap.indexPath != null)
          '索引(${snap.indexCoverageLabel.isEmpty ? '${snap.indexedChapterCount}章' : snap.indexCoverageLabel})'
        else
          '无索引',
        if (snap.compendiumFiles.any((f) => p.basenameWithoutExtension(f) == w))
          '已归档'
        else
          '未归档',
      ];
      buf.writeln(
        '- $w：${snap.chapters.length} 章 / ${snap.totalWords} 字 | 最新：$latest | ${flags.join(' / ')}',
      );
    }
    return buf.toString().trimRight();
  }

  /// 返回大纲和索引的小节行号，供按需查阅。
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
        buf.writeln(
          '$indent$prefix ${s.title}  [L${s.startLine}-L${s.endLine}]',
        );
      }
    } else {
      buf.writeln('【${snap.activeWorld}·资料索引】不存在');
    }
    return buf.toString().trimRight();
  }

  /// 等价于 `备稿.py search`：确定性全文/索引/大纲检索，返回精确路径与行号。
  Future<
    ({
      int hitCount,
      bool truncated,
      String formatted,
      List<WritingLocationRef> locations,
    })
  >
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
      if (rel == null || rel.isEmpty || snap.isOtherNote(rel)) return;
      if (seenFiles.add(rel)) files.add(rel);
    }

    if (snap.workspaceWide) {
      // Scope-wide search enumerates paths, never merges chapter numbering or reads another desk.
      for (final name in snap.worlds) {
        if (scope == 'outline' || scope == 'all') {
          addFile(await _resolveOutlineRelativePath(project, name));
        }
        if (scope == 'all') {
          final note = snap.noteFor(name);
          if (await resolveSafeFile(project, note).exists()) addFile(note);
        }
        if (scope == 'body' || scope == 'all') {
          final rel = name == snap.rootBook ? '正文' : '正文/$name';
          for (final file in await _listRelativeFiles(
            project.rootPath,
            rel,
            extensions: const {'.md'},
          )) {
            addFile(file);
          }
        }
      }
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
      for (final node in writingTreeNodes(snap.freeNodes)) {
        addFile(node.relativePath);
      }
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

  /// 等价于 `备稿.py check [--fix]`：校验连续编号、首行 `# `、UTF-8 无 BOM + LF，另返回草稿纸用量供软提醒。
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
      final String text;
      try {
        text = _decodeForWrite(bytes);
      } on WritingWriteConflict catch (e) {
        issues.add(WritingCheckIssue(relativePath: rel, message: e.message));
        continue;
      }
      final hasBom =
          bytes.length >= 3 &&
          bytes[0] == _utf8Bom[0] &&
          bytes[1] == _utf8Bom[1] &&
          bytes[2] == _utf8Bom[2];
      final hasCrlf = _containsCrlf(bytes);
      if (hasBom || hasCrlf) {
        if (fix) {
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
              message:
                  '编号断档或重复：期望 ${expected.toString().padLeft(2, '0')}，实际 ${ch.numberLabel}',
            ),
          );
          expected = ch.number!;
        }
        expected++;
      }
      final raw = await readTextFile(project, ch.relativePath);
      final firstNonEmpty = _splitLines(
        raw,
      ).firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
      if (!firstNonEmpty.trimLeft().startsWith('# ')) {
        issues.add(
          WritingCheckIssue(
            relativePath: ch.relativePath,
            message: '首行缺少规范 `# 章节标题`',
          ),
        );
      }
    }

    return WritingCheckReport(
      world: snap.activeWorld,
      chapterCount: snap.chapters.length,
      totalWords: snap.totalWords,
      noteChars: snap.noteCharCount,
      noteLimit: snap.noteLimit,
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

    final epubChapters =
        <
          ({
            String id,
            String fileName,
            String title,
            String partTitle,
            List<String> paragraphs,
          })
        >[];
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
        .map(
          (c) => '<li><a href="${c.fileName}">${_xmlEscape(c.title)}</a></li>',
        )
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
    final nowIso =
        '${DateTime.now().toUtc().toIso8601String().split('.').first}Z';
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
    String bodyDirectory, {
    required Set<int> indexedNums,
    required Map<int, String> povByChapNum,
  }) async {
    final dir = Directory(p.join(project.rootPath, bodyDirectory));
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
      final rel = '$bodyDirectory/$name';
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
        partSpecs.add((cleanTitle.isEmpty ? rawTitle : cleanTitle, minN, maxN));
      }
    }

    if (partSpecs.isEmpty) {
      return [WritingChapterPart(id: 'all', title: '全部章节', chapters: chapters)];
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

  static Future<String> _readUtf8Text(File file) async {
    final bytes = await file.readAsBytes();
    return _decodeUtf8Bytes(bytes);
  }

  // 预览兼容旧编码，但任何写回都必须保证原稿能无损解码。
  static String _decodeUtf8Bytes(List<int> bytes) =>
      _normalizeLf(utf8.decode(bytes, allowMalformed: true));

  static String _decodeForWrite(List<int> bytes) {
    try {
      return _normalizeLf(utf8.decode(bytes));
    } on FormatException {
      throw WritingWriteConflict(currentL10n.writing_invalidUtf8);
    }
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

  static Future<void> _writeUtf8Lf(File file, String content) =>
      _writeBytes(file, utf8.encode(_normalizeLf(content)));

  static Future<void> _writeBytes(File file, List<int> bytes) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.${_uuid.v4()}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(file.path);
  }

  static String _sanitizeFolderName(String name) => name
      .replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')
      .replaceAll(RegExp(r'\s+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');

  static String _sanitizeFileNamePreserveExt(String name) {
    final ext = p.extension(name);
    final stem = ext.isEmpty
        ? name
        : name.substring(0, name.length - ext.length);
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
            final idx = index == null
                ? kids.length
                : index.clamp(0, kids.length);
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
