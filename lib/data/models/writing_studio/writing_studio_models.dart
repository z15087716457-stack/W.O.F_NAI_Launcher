import 'dart:convert';
import 'package:flutter/foundation.dart';

/// 写作工坊项目形态：单书独立项目 vs 系列多世界合集（如《苍羽澪的旅行》）。
enum WritingProjectKind {
  singleBook,
  series;

  static WritingProjectKind fromName(String? raw) => switch (raw) {
    'series' => WritingProjectKind.series,
    _ => WritingProjectKind.singleBook,
  };
}

/// 主笔落盘审批权限（三档控制，与模型对话意图解耦）：
/// - [discuss]：只讨论（只读），物理拦截所有写文件操作，防止模型抢跑动笔；
/// - [standard]：常规写入（默认），写新章、草稿纸、大纲直接落盘，大改已有旧章先生成 Diff 等待确认；
/// - [yolo]：全自动直写，新章与旧章均直接落盘并保留单步撤回快照。
enum WritingWritePermission {
  discuss,
  standard,
  yolo;

  static WritingWritePermission fromName(String? raw) => switch (raw) {
    'discuss' => WritingWritePermission.discuss,
    'yolo' => WritingWritePermission.yolo,
    _ => WritingWritePermission.standard,
  };
}

/// 写作工坊引擎分栏：Pi 长篇双代理写作框架 vs NovelAI 官方小说续写。
enum WritingEngineMode {
  pi,
  nai;

  static WritingEngineMode fromName(String? raw) => switch (raw) {
    'nai' => WritingEngineMode.nai,
    _ => WritingEngineMode.pi,
  };
}

/// 写作工坊中栏主视图态（2.0 精简为「主笔写作 | 稿纸正文」，按需打开逐章审稿）。
enum WritingStageMode { writer, document, diff }

/// 自由资料区节点类型：折叠分组 + 4 种核心组件原语。
enum WritingFreeNodeKind {
  folder,
  doc,
  indexDoc,
  scratchpad,
  book;

  String get wireName => this == WritingFreeNodeKind.indexDoc ? 'index' : name;

  static WritingFreeNodeKind fromName(String? raw) => switch (raw) {
    'folder' => WritingFreeNodeKind.folder,
    'index' || 'indexDoc' => WritingFreeNodeKind.indexDoc,
    'scratchpad' => WritingFreeNodeKind.scratchpad,
    'book' => WritingFreeNodeKind.book,
    _ => WritingFreeNodeKind.doc,
  };
}

/// 自由资料区树节点（支持文件夹嵌套、行内拖拽排序、组件语义标记与持久化）。
@immutable
class WritingFreeNode {
  const WritingFreeNode({
    required this.id,
    required this.kind,
    required this.label,
    this.relativePath,
    this.bookKey,
    this.expanded = true,
    this.wordLimit,
    this.wordCount = 0,
    this.badgeText = '',
    this.children = const [],
  });

  final String id;
  final WritingFreeNodeKind kind;
  final String label;
  final String? relativePath;
  final String? bookKey;
  final bool expanded;
  final int? wordLimit;
  final int wordCount;
  final String badgeText;
  final List<WritingFreeNode> children;

  bool get isFolder => kind == WritingFreeNodeKind.folder;
  bool get isBook => kind == WritingFreeNodeKind.book;
  bool get isIndex => kind == WritingFreeNodeKind.indexDoc;
  bool get isScratchpad => kind == WritingFreeNodeKind.scratchpad;

  WritingFreeNode copyWith({
    String? id,
    WritingFreeNodeKind? kind,
    String? label,
    String? relativePath,
    bool clearRelativePath = false,
    String? bookKey,
    bool clearBookKey = false,
    bool? expanded,
    int? wordLimit,
    bool clearWordLimit = false,
    int? wordCount,
    String? badgeText,
    List<WritingFreeNode>? children,
  }) => WritingFreeNode(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    label: label ?? this.label,
    relativePath: clearRelativePath
        ? null
        : (relativePath ?? this.relativePath),
    bookKey: clearBookKey ? null : (bookKey ?? this.bookKey),
    expanded: expanded ?? this.expanded,
    wordLimit: clearWordLimit ? null : (wordLimit ?? this.wordLimit),
    wordCount: wordCount ?? this.wordCount,
    badgeText: badgeText ?? this.badgeText,
    children: children ?? this.children,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.wireName,
    'label': label,
    if (relativePath != null && relativePath!.isNotEmpty)
      'relativePath': relativePath,
    if (bookKey != null && bookKey!.isNotEmpty) 'bookKey': bookKey,
    if (kind == WritingFreeNodeKind.folder) 'expanded': expanded,
    if (wordLimit != null) 'wordLimit': wordLimit,
    if (children.isNotEmpty) 'children': [for (final c in children) c.toJson()],
  };

  factory WritingFreeNode.fromJson(Map<String, dynamic> json) {
    final rawChildren = json['children'];
    return WritingFreeNode(
      id: (json['id'] as String?) ?? '',
      kind: WritingFreeNodeKind.fromName(json['kind'] as String?),
      label: (json['label'] as String?) ?? '未命名',
      relativePath: json['relativePath'] as String?,
      bookKey: json['bookKey'] as String?,
      expanded: json['expanded'] != false,
      wordLimit: (json['wordLimit'] as num?)?.toInt(),
      children: [
        if (rawChildren is List)
          for (final item in rawChildren)
            if (item is Map)
              WritingFreeNode.fromJson(Map<String, dynamic>.from(item)),
      ],
    );
  }
}

/// 章节写入状态。索引覆盖和编码异常单独从磁盘快照读取。
enum WritingChapterActivity { none, writing, completed, error }

/// 阅读态划选引用片段（可挂载到主笔输入框上方作为可移除引用胶囊，或直发资料员核查）。
@immutable
class WritingQuoteRef {
  const WritingQuoteRef({
    required this.id,
    required this.relativePath,
    required this.startLine,
    required this.endLine,
    required this.snippet,
  });

  final String id;
  final String relativePath;
  final int startLine;
  final int endLine;
  final String snippet;

  Map<String, dynamic> toJson() => {
    'id': id,
    'path': relativePath,
    'from': startLine,
    'to': endLine,
    'snippet': snippet,
  };
  factory WritingQuoteRef.fromJson(Map<String, dynamic> raw) => WritingQuoteRef(
    id: raw['id'],
    relativePath: raw['path'],
    startLine: raw['from'],
    endLine: raw['to'],
    snippet: raw['snippet'],
  );

  String get displayRef => startLine <= 0
      ? relativePath
      : startLine == endLine
      ? '$relativePath:$startLine'
      : '$relativePath:$startLine-$endLine';
}

const defaultWritingNoteLimit = 15000;

const writingSharedNote = '共享札记.md';

/// 直铺正文的作品保留原路径。子目录作品与正文使用同一个稳定的作品键。
String writingNotePath(String? book) =>
    book == null ? 'note.md' : '草稿纸/$book.md';

String writerSessionName(String world) =>
    world.isEmpty ? '主笔（整个工作区）' : '主笔 · $world';

bool isWritingNotePath(String path) =>
    path.toLowerCase() == 'note.md' ||
    (path.startsWith('草稿纸/') && path.toLowerCase().endsWith('.md'));

Iterable<WritingFreeNode> writingTreeNodes(List<WritingFreeNode> nodes) sync* {
  for (final node in nodes) {
    yield node;
    if (node.children.isNotEmpty) yield* writingTreeNodes(node.children);
  }
}

/// 已登记的写作项目元数据（持久化于启动器数据目录，不污染外部挂载的 Git 工作区）。
@immutable
class WritingProjectEntry {
  const WritingProjectEntry({
    required this.id,
    required this.name,
    required this.rootPath,
    required this.kind,
    this.isExternalMount = false,
    this.activeWorld,
    this.writerProviderId = '',
    this.writerModelId = '',
    this.writerReasoningEffort = 'high',
    this.archivistEnabled = true,
    this.archivistProviderId = '',
    this.archivistModelId = '',
    this.archivistReasoningEffort = 'low',
    this.styleInstruction = '',
    this.lastOpenedDocPath,
    this.writePermission = WritingWritePermission.standard,
    this.noteLimit = defaultWritingNoteLimit,
    this.writerSessionFiles = const {},
    this.archivistSessionFiles = const {},
    this.auditSessions = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String rootPath;
  final WritingProjectKind kind;
  final bool isExternalMount;

  /// 系列项目当前选中的世界名；单书项目为空或默认书名。
  /// null preserves legacy automatic selection. Empty means the whole workspace.
  final String? activeWorld;

  /// 主笔独立模型槽位（写作工坊主笔始终默认保留历史思维链，无关闭开关）。
  final String writerProviderId;
  final String writerModelId;
  final String writerReasoningEffort;

  /// 独立常驻资料员开关：false 时由主笔直管（不派生子代理，右侧资料员侧栏收起）。
  final bool archivistEnabled;
  final String archivistProviderId;
  final String archivistModelId;
  final String archivistReasoningEffort;

  /// 兼容旧项目，原样保留已填写的内容，不再注入主笔提示词。
  final String styleInstruction;

  /// 上次打开的稿纸/资料文档相对路径（关闭重启后恢复）。
  final String? lastOpenedDocPath;

  /// 主笔落盘审批权限。
  final WritingWritePermission writePermission;

  String bookTitle(String world) => world.isEmpty
      ? '工作区「$name」'
      : world == name
      ? '《$name》'
      : '《$name》中的《$world》';

  bool get agentReadOnly => writePermission == WritingWritePermission.discuss;

  /// 草稿纸字数提醒，超过后仍可写入和读取全文。
  final int noteLimit;

  /// 按世界（或单书 `__default__`）记录的主笔当前活跃 Pi 会话 `.jsonl` 路径。
  final Map<String, String> writerSessionFiles;

  /// 按世界（或单书 `__default__`）记录的常驻资料员持久化 Pi 会话 `.jsonl` 路径。
  final Map<String, String> archivistSessionFiles;

  /// 并发只读体检产生的子会话元数据列表。
  final List<WritingAuditSessionMeta> auditSessions;

  final DateTime createdAt;
  final DateTime updatedAt;

  String worldBucketKey(String? world) {
    final trimmed = world?.trim() ?? '';
    return world == ''
        ? ':workspace'
        : trimmed.isEmpty
        ? '__default__'
        : trimmed;
  }

  String? writerSessionFor(String? world) =>
      writerSessionFiles[worldBucketKey(world)];

  String? archivistSessionFor(String? world) =>
      archivistSessionFiles[worldBucketKey(world)];

  WritingProjectEntry copyWith({
    String? id,
    String? name,
    String? rootPath,
    WritingProjectKind? kind,
    bool? isExternalMount,
    String? activeWorld,
    bool clearActiveWorld = false,
    String? writerProviderId,
    String? writerModelId,
    String? writerReasoningEffort,
    bool? archivistEnabled,
    String? archivistProviderId,
    String? archivistModelId,
    String? archivistReasoningEffort,
    String? styleInstruction,
    String? lastOpenedDocPath,
    bool clearLastOpenedDocPath = false,
    WritingWritePermission? writePermission,
    int? noteLimit,
    Map<String, String>? writerSessionFiles,
    Map<String, String>? archivistSessionFiles,
    List<WritingAuditSessionMeta>? auditSessions,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => WritingProjectEntry(
    id: id ?? this.id,
    name: name ?? this.name,
    rootPath: rootPath ?? this.rootPath,
    kind: kind ?? this.kind,
    isExternalMount: isExternalMount ?? this.isExternalMount,
    activeWorld: clearActiveWorld ? null : (activeWorld ?? this.activeWorld),
    writerProviderId: writerProviderId ?? this.writerProviderId,
    writerModelId: writerModelId ?? this.writerModelId,
    writerReasoningEffort: writerReasoningEffort ?? this.writerReasoningEffort,
    archivistEnabled: archivistEnabled ?? this.archivistEnabled,
    archivistProviderId: archivistProviderId ?? this.archivistProviderId,
    archivistModelId: archivistModelId ?? this.archivistModelId,
    archivistReasoningEffort:
        archivistReasoningEffort ?? this.archivistReasoningEffort,
    styleInstruction: styleInstruction ?? this.styleInstruction,
    lastOpenedDocPath: clearLastOpenedDocPath
        ? null
        : (lastOpenedDocPath ?? this.lastOpenedDocPath),
    writePermission: writePermission ?? this.writePermission,
    noteLimit: noteLimit ?? this.noteLimit,
    writerSessionFiles: writerSessionFiles ?? this.writerSessionFiles,
    archivistSessionFiles: archivistSessionFiles ?? this.archivistSessionFiles,
    auditSessions: auditSessions ?? this.auditSessions,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'rootPath': rootPath,
    'kind': kind.name,
    'isExternalMount': isExternalMount,
    'activeWorld': activeWorld,
    'writerProviderId': writerProviderId,
    'writerModelId': writerModelId,
    'writerReasoningEffort': writerReasoningEffort,
    'archivistEnabled': archivistEnabled,
    'archivistProviderId': archivistProviderId,
    'archivistModelId': archivistModelId,
    'archivistReasoningEffort': archivistReasoningEffort,
    if (styleInstruction.isNotEmpty) 'styleInstruction': styleInstruction,
    'lastOpenedDocPath': lastOpenedDocPath,
    'writePermission': writePermission.name,
    'noteLimit': noteLimit,
    'writerSessionFiles': writerSessionFiles,
    'archivistSessionFiles': archivistSessionFiles,
    'auditSessions': [for (final s in auditSessions) s.toJson()],
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory WritingProjectEntry.fromJson(Map<String, dynamic> json) {
    Map<String, String> strMap(Object? raw) {
      if (raw is! Map) return const {};
      return {
        for (final e in raw.entries)
          if (e.key is String &&
              e.value is String &&
              (e.value as String).isNotEmpty)
            e.key as String: e.value as String,
      };
    }

    final rawAudits = json['auditSessions'];
    final audits = <WritingAuditSessionMeta>[
      if (rawAudits is List)
        for (final item in rawAudits)
          if (item is Map)
            WritingAuditSessionMeta.fromJson(Map<String, dynamic>.from(item)),
    ];

    return WritingProjectEntry(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '未命名作品',
      rootPath: (json['rootPath'] as String?) ?? '',
      kind: WritingProjectKind.fromName(json['kind'] as String?),
      isExternalMount: json['isExternalMount'] == true,
      activeWorld: json['activeWorld'] as String?,
      writerProviderId: (json['writerProviderId'] as String?) ?? '',
      writerModelId: (json['writerModelId'] as String?) ?? '',
      writerReasoningEffort:
          (json['writerReasoningEffort'] as String?) ?? 'high',
      archivistEnabled: json['archivistEnabled'] != false,
      archivistProviderId: (json['archivistProviderId'] as String?) ?? '',
      archivistModelId: (json['archivistModelId'] as String?) ?? '',
      archivistReasoningEffort:
          (json['archivistReasoningEffort'] as String?) ?? 'low',
      styleInstruction: (json['styleInstruction'] as String?) ?? '',
      lastOpenedDocPath: json['lastOpenedDocPath'] as String?,
      writePermission: WritingWritePermission.fromName(
        json['writePermission'] as String?,
      ),
      noteLimit: switch ((json['noteLimit'] as num?)?.toInt()) {
        null || 5000 => defaultWritingNoteLimit,
        final limit => limit,
      },
      writerSessionFiles: strMap(json['writerSessionFiles']),
      archivistSessionFiles: strMap(json['archivistSessionFiles']),
      auditSessions: audits,
      createdAt:
          DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse((json['updatedAt'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}

/// 并发只读体检分片子会话元数据。
@immutable
class WritingAuditSessionMeta {
  const WritingAuditSessionMeta({
    required this.id,
    required this.world,
    required this.title,
    required this.scopeLabel,
    required this.sessionFile,
    required this.summary,
    this.findingCount = 0,
    this.locations = const [],
    this.running = false,
    required this.createdAt,
  });

  final String id;
  final String world;
  final String title;
  final String scopeLabel;
  final String sessionFile;
  final String summary;
  final int findingCount;
  final List<WritingLocationRef> locations;
  final bool running;
  final DateTime createdAt;

  WritingAuditSessionMeta copyWith({
    String? title,
    String? scopeLabel,
    String? sessionFile,
    String? summary,
    int? findingCount,
    List<WritingLocationRef>? locations,
    bool? running,
  }) => WritingAuditSessionMeta(
    id: id,
    world: world,
    title: title ?? this.title,
    scopeLabel: scopeLabel ?? this.scopeLabel,
    sessionFile: sessionFile ?? this.sessionFile,
    summary: summary ?? this.summary,
    findingCount: findingCount ?? this.findingCount,
    locations: locations ?? this.locations,
    running: running ?? this.running,
    createdAt: createdAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'world': world,
    'title': title,
    'scopeLabel': scopeLabel,
    'sessionFile': sessionFile,
    'summary': summary,
    'findingCount': findingCount,
    'locations': [for (final l in locations) l.toJson()],
    'createdAt': createdAt.toIso8601String(),
  };

  factory WritingAuditSessionMeta.fromJson(Map<String, dynamic> json) {
    final rawLocs = json['locations'];
    return WritingAuditSessionMeta(
      id: (json['id'] as String?) ?? '',
      world: (json['world'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      scopeLabel: (json['scopeLabel'] as String?) ?? '',
      sessionFile: (json['sessionFile'] as String?) ?? '',
      summary: (json['summary'] as String?) ?? '',
      findingCount: (json['findingCount'] as num?)?.toInt() ?? 0,
      locations: [
        if (rawLocs is List)
          for (final l in rawLocs)
            if (l is Map)
              WritingLocationRef.fromJson(Map<String, dynamic>.from(l)),
      ],
      createdAt:
          DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}

/// 精确正文/档案行号定位引用（如 `正文/忘忧夜市/02_忆石.md:279-281`）。
@immutable
class WritingLocationRef {
  const WritingLocationRef({
    required this.relativePath,
    required this.startLine,
    required this.endLine,
    this.description = '',
  });

  final String relativePath;
  final int startLine;
  final int endLine;
  final String description;

  String get displayRef => startLine == endLine
      ? '$relativePath:$startLine'
      : '$relativePath:$startLine-$endLine';

  Map<String, dynamic> toReadArgs() => {
    'path': relativePath,
    'start_line': startLine,
    'end_line': endLine,
  };

  Map<String, dynamic> toJson() => {
    'relativePath': relativePath,
    'startLine': startLine,
    'endLine': endLine,
    'description': description,
  };

  factory WritingLocationRef.fromJson(Map<String, dynamic> json) =>
      WritingLocationRef(
        relativePath: (json['relativePath'] as String?) ?? '',
        startLine: (json['startLine'] as num?)?.toInt() ?? 1,
        endLine: (json['endLine'] as num?)?.toInt() ?? 1,
        description: (json['description'] as String?) ?? '',
      );
}

/// Markdown 标题节区间（1-based 闭区间）。
@immutable
class WritingMarkdownSection {
  const WritingMarkdownSection({
    required this.level,
    required this.title,
    required this.startLine,
    required this.endLine,
  });

  final int level;
  final String title;
  final int startLine;
  final int endLine;
}

/// 单章文件摘要元数据。
@immutable
class WritingChapterInfo {
  const WritingChapterInfo({
    required this.relativePath,
    required this.fileName,
    required this.number,
    required this.displayTitle,
    required this.wordCount,
    this.povLabel = '',
    this.indexed = false,
    this.hasBom = false,
    this.hasCrlf = false,
  });

  final String relativePath;
  final String fileName;
  final int? number;
  final String displayTitle;
  final int wordCount;
  final String povLabel;
  final bool indexed;
  final bool hasBom;
  final bool hasCrlf;

  String get numberLabel =>
      number == null ? '—' : number!.toString().padLeft(2, '0');
}

/// 按大纲 `## ` 分部聚合后的章节分组。
@immutable
class WritingChapterPart {
  const WritingChapterPart({
    required this.id,
    required this.title,
    required this.chapters,
  });

  final String id;
  final String title;
  final List<WritingChapterInfo> chapters;

  int get totalWords => chapters.fold(0, (sum, c) => sum + c.wordCount);
}

/// 项目内某一部/世界的完整快照（由磁盘真实扫描生成）。
@immutable
class WritingWorkspaceSnapshot {
  const WritingWorkspaceSnapshot({
    required this.project,
    required this.worlds,
    required this.activeWorld,
    this.personaPath,
    this.personaCharCount = 0,
    this.notePath,
    this.noteCharCount = 0,
    this.outlinePath,
    this.outlineSections = const [],
    this.indexPath,
    this.indexCoverageLabel = '',
    this.indexSections = const [],
    this.compendiumFiles = const [],
    this.ideaFiles = const [],
    this.referenceImages = const [],
    this.chapters = const [],
    this.parts = const [],
    this.totalWords = 0,
    this.missingRoot = false,
    this.freeNodes = const [],
    this.indexRelativePaths = const {},
    this.rootBook,
    this.bodyDirectory = '正文',
  });

  final WritingProjectEntry project;
  final List<String> worlds;
  final String activeWorld;
  final String? personaPath;
  final int personaCharCount;

  /// 现有文件路径。新建前只把目标路径告知主笔，扫描项目不落盘。
  final String? notePath;
  final int noteCharCount;
  String get noteTarget =>
      notePath ??
      (workspaceWide
          ? writingSharedNote
          : writingNotePath(bodyDirectory == '正文' ? null : activeWorld));

  bool isOtherNote(String path) {
    if (workspaceWide || !isWritingNotePath(path)) return false;
    final lower = path.toLowerCase();
    if (lower == noteTarget.toLowerCase()) return false;
    return lower == 'note.md' ||
        worlds.any((book) => writingNotePath(book).toLowerCase() == lower);
  }

  int get noteLimit {
    for (final node in writingTreeNodes(freeNodes)) {
      if (node.relativePath == notePath && node.isScratchpad) {
        return node.wordLimit ?? project.noteLimit;
      }
    }
    return project.noteLimit;
  }

  final String? outlinePath;
  final List<WritingMarkdownSection> outlineSections;
  final String? indexPath;
  final String indexCoverageLabel;
  final List<WritingMarkdownSection> indexSections;
  final List<String> compendiumFiles;
  final List<String> ideaFiles;
  final List<String> referenceImages;
  final List<WritingChapterInfo> chapters;
  final List<WritingChapterPart> parts;
  final int totalWords;
  final bool missingRoot;
  final List<WritingFreeNode> freeNodes;
  final Set<String> indexRelativePaths;
  final String bodyDirectory;
  final String? rootBook;
  bool get workspaceWide => activeWorld.isEmpty;
  String noteFor(String book) =>
      writingNotePath(book == rootBook ? null : book);
  String get indexTarget =>
      indexPath ??
      (workspaceWide
          ? ''
          : bodyDirectory == '正文'
          ? '资料/索引.md'
          : '资料/$activeWorld.md');

  WritingWorkspaceSnapshot withFreeNodes(List<WritingFreeNode> nodes) =>
      WritingWorkspaceSnapshot(
        project: project,
        worlds: worlds,
        activeWorld: activeWorld,
        personaPath: personaPath,
        personaCharCount: personaCharCount,
        notePath: notePath,
        noteCharCount: noteCharCount,
        outlinePath: outlinePath,
        outlineSections: outlineSections,
        indexPath: indexPath,
        indexCoverageLabel: indexCoverageLabel,
        indexSections: indexSections,
        compendiumFiles: compendiumFiles,
        ideaFiles: ideaFiles,
        referenceImages: referenceImages,
        chapters: chapters,
        parts: parts,
        totalWords: totalWords,
        missingRoot: missingRoot,
        freeNodes: nodes,
        indexRelativePaths: indexRelativePaths,
        rootBook: rootBook,
        bodyDirectory: bodyDirectory,
      );

  /// 构建首轮静默注入给主笔/资料员的紧凑 `<workspace_tree>` 文件树地图（约 120–250 tok）。
  String get workspaceTreeMapText {
    final buf = StringBuffer()
      ..writeln(
        '<workspace_tree project="${project.name}" active_book="$activeWorld">',
      );
    buf.writeln('[自由资料区]');
    if (freeNodes.isEmpty) {
      buf.writeln('- （空白书桌，可按需用 novel_workspace_organize 创建分组、文档、索引、草稿纸或作品）');
    } else {
      void writeTree(List<WritingFreeNode> nodes, String indent) {
        for (final n in nodes) {
          if (n.relativePath != null && isOtherNote(n.relativePath!)) continue;
          final tag = switch (n.kind) {
            WritingFreeNodeKind.folder => 'folder',
            WritingFreeNodeKind.doc => 'doc',
            WritingFreeNodeKind.indexDoc => 'index',
            WritingFreeNodeKind.scratchpad => 'scratchpad',
            WritingFreeNodeKind.book =>
              (n.bookKey ?? n.label) == activeWorld ? 'book:active' : 'book',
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

      writeTree(freeNodes, '');
    }
    if (workspaceWide) {
      buf.writeln('[整个工作区，未选作品。按作品名传 world，写入目标不明确时先询问。]');
      for (final name in worlds) {
        final dir = name == rootBook ? '正文' : '正文/$name';
        buf.writeln('- $name → $dir/ · 草稿纸目标 ${noteFor(name)}');
      }
      buf.write('</workspace_tree>');
      return buf.toString();
    }
    buf.writeln('[正文区 · $activeWorld (${chapters.length}章 · $totalWords字)]');
    if (chapters.isEmpty) {
      buf.writeln('- （暂无正文章节）');
    } else if (chapters.length <= 14) {
      for (final ch in chapters) {
        buf.writeln('- ${ch.relativePath} (${ch.wordCount}字)');
      }
    } else {
      for (final ch in chapters.take(2)) {
        buf.writeln('- ${ch.relativePath} (${ch.wordCount}字)');
      }
      buf.writeln('- ...（中间省略 ${chapters.length - 10} 章）...');
      for (final ch in chapters.skip(chapters.length - 8)) {
        buf.writeln('- ${ch.relativePath} (${ch.wordCount}字)');
      }
    }
    buf.write('</workspace_tree>');
    return buf.toString();
  }

  bool get noteOverLimit => noteCharCount > noteLimit;

  int get indexedChapterCount => chapters.where((c) => c.indexed).length;

  int get nextChapterNumber {
    var maxNum = 0;
    for (final c in chapters) {
      if (c.number != null && c.number! > maxNum) maxNum = c.number!;
    }
    return maxNum + 1;
  }
}

/// 延时保存绑定到编辑开始时的文档，切换项目或卷册不会改变目标。
typedef WritingDocumentTarget = ({
  String expectedContent,
  WritingProjectEntry project,
  String world,
  String relativePath,
});

/// 逐行 Diff 单元（用于大改已有旧章确认门禁）。
enum WritingDiffLineKind { context, removed, added }

@immutable
class WritingDiffLine {
  const WritingDiffLine({
    required this.lineNumber,
    required this.kind,
    required this.text,
  });

  final int lineNumber;
  final WritingDiffLineKind kind;
  final String text;
}

/// 待作者审阅的大改旧章提案（`standard` 权限下主笔修改已有旧章时生成）。
@immutable
class WritingPendingDiff {
  const WritingPendingDiff({
    required this.id,
    required this.relativePath,
    required this.reason,
    required this.oldContent,
    required this.newContent,
    required this.diffLines,
    required this.createdAt,
  });

  final String id;
  final String relativePath;
  final String reason;
  final String oldContent;
  final String newContent;
  final List<WritingDiffLine> diffLines;
  final DateTime createdAt;

  int get addedCount =>
      diffLines.where((l) => l.kind == WritingDiffLineKind.added).length;

  int get removedCount =>
      diffLines.where((l) => l.kind == WritingDiffLineKind.removed).length;
}

/// 确定性校验结果。
@immutable
class WritingCheckIssue {
  const WritingCheckIssue({
    required this.relativePath,
    required this.message,
    this.fixable = false,
  });

  final String relativePath;
  final String message;
  final bool fixable;
}

@immutable
class WritingCheckReport {
  const WritingCheckReport({
    required this.world,
    required this.chapterCount,
    required this.totalWords,
    required this.noteChars,
    required this.noteLimit,
    required this.issues,
    this.fixedCount = 0,
  });

  final String world;
  final int chapterCount;
  final int totalWords;
  final int noteChars;
  final int noteLimit;
  final List<WritingCheckIssue> issues;
  final int fixedCount;

  bool get ok => issues.isEmpty;
  bool get noteOverLimit => noteChars > noteLimit;
}

/// 导出成书结果。
@immutable
class WritingExportResult {
  const WritingExportResult({
    required this.world,
    required this.chapterCount,
    required this.totalWords,
    required this.txtPath,
    required this.epubPath,
  });

  final String world;
  final int chapterCount;
  final int totalWords;
  final String txtPath;
  final String epubPath;
}

/// 只保存展示名和待发送内容，文件路径不进入 Pi 消息或工作台草稿。
@immutable
class WritingAttachment {
  const WritingAttachment.document(this.name, String content)
    : text = content,
      bytes = null,
      mimeType = null;
  const WritingAttachment.image(this.name, Uint8List data, String type)
    : text = null,
      bytes = data,
      mimeType = type;

  final String name;
  final String? text;
  final Uint8List? bytes;
  final String? mimeType;
}

/// 主笔中栏一条协作回合记录（保留思维链与资料员回执的结构化展示模型）。
@immutable
class WritingChatTurn {
  const WritingChatTurn({
    required this.id,
    required this.userText,
    this.attachments = const [],
    this.workspaceTree,
    this.answeredAt,
    required this.createdAt,
    this.thinking = '',
    this.assistantText = '',
    this.toolSteps = const [],
    this.archivistCalls = const [],
    this.streaming = false,
    this.error,
  });

  final String id;
  final String userText;
  final List<WritingAttachment> attachments;
  final String? workspaceTree;
  final DateTime createdAt;
  final DateTime? answeredAt;
  final String thinking;
  final String assistantText;
  final List<WritingToolStep> toolSteps;
  final List<WritingArchivistCallRecord> archivistCalls;
  final bool streaming;
  final String? error;

  WritingChatTurn copyWith({
    DateTime? answeredAt,
    String? workspaceTree,
    String? thinking,
    String? assistantText,
    List<WritingToolStep>? toolSteps,
    List<WritingArchivistCallRecord>? archivistCalls,
    bool? streaming,
    String? error,
    bool clearError = false,
  }) => WritingChatTurn(
    id: id,
    userText: userText,
    attachments: attachments,
    workspaceTree: workspaceTree ?? this.workspaceTree,
    answeredAt: answeredAt ?? this.answeredAt,
    createdAt: createdAt,
    thinking: thinking ?? this.thinking,
    assistantText: assistantText ?? this.assistantText,
    toolSteps: toolSteps ?? this.toolSteps,
    archivistCalls: archivistCalls ?? this.archivistCalls,
    streaming: streaming ?? this.streaming,
    error: clearError ? null : (error ?? this.error),
  );
}

@immutable
class WritingToolStep {
  const WritingToolStep({
    required this.toolName,
    this.location,
    this.detail = '',
    this.arguments = '',
    this.output = '',
    this.thoughtEnd,
    this.done = false,
    this.error,
  });

  final String toolName;
  final WritingLocationRef? location;
  final String detail;
  final String arguments, output;

  /// Offset in the turn's existing reasoning text immediately before the call.
  final int? thoughtEnd;
  final bool done;

  static String _preview(String text) =>
      text.length > 2500 ? '${text.substring(0, 2500)}…' : text;
  final String? error;

  static String errorText(Object? content) => switch (content) {
    [{'text': final String message}, ...] => message,
    final String message => message,
    _ => '',
  };

  /// 有嵌套步骤时不重复计数。纯脚本及脚本自身的错误仍需展示。
  static bool showScript(Map? details, bool failed) {
    final calls = details?['calls'] as List? ?? const [];
    return calls.isEmpty ||
        (failed && !calls.any((call) => call['status'] == 'error'));
  }

  factory WritingToolStep.start(String tool, Map args, {int? thoughtEnd}) {
    final path = args['path'] as String?;
    final start = args['start_line'] as int? ?? 1;
    final location = path != null && tool == 'novel_read_lines'
        ? WritingLocationRef(
            relativePath: path,
            startLine: start,
            endLine: args['end_line'] ?? start,
          )
        : null;
    return WritingToolStep(
      toolName: tool,
      thoughtEnd: thoughtEnd,
      arguments: args.isEmpty
          ? ''
          : _preview(const JsonEncoder.withIndent('  ').convert(args)),
      location: location,
      detail:
          location?.displayRef ??
          path ??
          args['query'] ??
          args['action'] ??
          args['world'] ??
          args['command'] ??
          '',
    );
  }

  WritingToolStep finish({String? error, String output = ''}) =>
      WritingToolStep(
        arguments: arguments,
        thoughtEnd: thoughtEnd,
        output: _preview(output),
        toolName: toolName,
        location: location,
        detail: detail,
        done: true,
        error: error,
      );
}

@immutable
class WritingArchivistCallRecord {
  const WritingArchivistCallRecord({
    required this.reply,
    this.locations = const [],
  });

  final String reply;
  final List<WritingLocationRef> locations;
}

// 两种会话都保留发送时的原文。旧会话可能还包含已移除的交接简报。
final _treePrefix = RegExp(
  r'^(?:\[工作区文件树已更新\]\s*)?(<workspace_tree project="[\s\S]*?</workspace_tree>)(?:\r?\n){0,2}',
);
final _legacyBrief = RegExp(
  r'^<archivist_handoff_brief>[\s\S]*?</archivist_handoff_brief>\s*',
);

({String text, String? tree}) splitWritingPrompt(String prompt) {
  final match = _treePrefix.firstMatch(prompt);
  final text = prompt.substring(match?.end ?? 0);
  return (text: text.replaceFirst(_legacyBrief, ''), tree: match?.group(1));
}

/// The in-progress editor state is separate from Pi transcripts and manuscripts.
class WritingDesk {
  WritingDesk({
    this.document,
    this.reading = false,
    this.autoCompact = true,
    Map<String, double>? pageOffsets,
    Map<String, WritingDraft>? drafts,
  }) : pageOffsets = pageOffsets ?? {},
       drafts = drafts ?? {};

  String? document;
  bool reading;
  bool autoCompact;
  final Map<String, double> pageOffsets;
  final Map<String, WritingDraft> drafts;
  WritingDraft draft(String? session) =>
      drafts.putIfAbsent(session ?? '', WritingDraft.new);

  Map<String, dynamic> toJson() => {
    'document': document,
    'reading': reading,
    'autoCompact': autoCompact,
    'pages': pageOffsets,
    'drafts': drafts,
  };

  factory WritingDesk.fromJson(Map<String, dynamic> raw) => WritingDesk(
    document: raw['document'],
    reading: raw['reading'] == true,
    autoCompact: raw['autoCompact'] != false,
    pageOffsets: Map<String, double>.from(raw['pages']),
    drafts: (raw['drafts'] as Map<String, dynamic>).map(
      (k, v) => MapEntry(k, WritingDraft.fromJson(v)),
    ),
  );
}

/// Pi 当前投影的分类估算，和实际用量分开保存。旧会话可能只有总量。
class WritingComposition {
  const WritingComposition({
    required this.dialog,
    required this.sources,
    required this.system,
    this.tokens,
  });
  final int dialog, sources, system;
  final int? tokens;
  int get used => tokens ?? total;
  int get total => dialog + sources + system;
  Map<String, dynamic> toJson() => {
    'dialog': dialog,
    'sources': sources,
    'system': system,
    'tokens': tokens,
  };
  factory WritingComposition.fromJson(Map<String, dynamic> raw) =>
      WritingComposition(
        dialog: raw['dialog'],
        sources: raw['sources'],
        system: raw['system'],
        tokens: raw['tokens'],
      );
}

class WritingDraft {
  WritingDraft({
    this.input = '',
    this.offset = 0,
    this.quotes = const [],
    this.composition,
    Set<int>? marks,
  }) : marks = marks ?? {};
  String input;
  double offset;
  List<WritingQuoteRef> quotes;
  // 附件只在会话草稿内暂存，不往设置文件写入正文和图片。
  List<WritingAttachment> attachments = [];
  final Set<int> marks;
  WritingComposition? composition;
  Map<String, dynamic> toJson() => {
    'input': input,
    'offset': offset,
    'quotes': quotes,
    'marks': marks.toList(),
    if (composition != null) 'composition': composition,
  };
  factory WritingDraft.fromJson(Map<String, dynamic> raw) => WritingDraft(
    input: raw['input'],
    offset: (raw['offset'] as num).toDouble(),
    quotes: [for (final q in raw['quotes']) WritingQuoteRef.fromJson(q)],
    marks: Set<int>.from(raw['marks']),
    composition: raw['composition'] == null
        ? null
        : WritingComposition.fromJson(raw['composition']),
  );
}

enum WritingVersionReason { edit, accept, restore, undo, writer, unknown }

typedef WritingVersion = ({
  DateTime time,
  String text,
  WritingVersionReason reason,
});
typedef WritingHistory = ({
  String file,
  DateTime updated,
  bool branch,
  List<WritingChatTurn> turns,
});
