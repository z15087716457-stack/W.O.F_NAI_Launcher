import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart' show ListEquality;
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../data/models/prompt_block/prompt_block.dart';
import '../../data/models/prompt_block/prompt_block_collection.dart';
import '../../data/models/prompt_block/prompt_block_folder.dart';
import '../../data/repositories/prompt_block_repository.dart';
import 'pill_roll_engine.dart';

/// 一个待导入的来源文件。
class PromptBlockExchangeFile {
  PromptBlockExchangeFile({required this.path, required this.content})
    : hash = PromptBlockExchange.contentHash(content);

  /// 来源文件绝对路径。
  final String path;

  /// 文件内容原文（已去除 UTF-8 BOM，其余原样保留）。
  final String content;

  /// 内容 SHA-256 十六进制摘要。
  final String hash;

  String get fileName => p.basename(path);

  String get title {
    final base = p.basenameWithoutExtension(path);
    return base.trim().isEmpty ? fileName : base.trim();
  }
}

/// 计划条目动作。
enum PromptBlockExchangeAction { create, skipUnchanged, update }

/// 交换计划中的单个条目。
class PromptBlockExchangeItem {
  PromptBlockExchangeItem({
    required this.file,
    required this.action,
    required this.folderChain,
    this.existingBlock,
    this.localModified = false,
  });

  final PromptBlockExchangeFile file;

  final PromptBlockExchangeAction action;

  /// 新建块的目标文件夹名链（从块库根开始逐级命名）。
  ///
  /// TXT 单文件导入传当前浏览目标；策展目录导入传镜像目录链。
  final List<String> folderChain;

  /// 已存在同来源块；skipUnchanged / update 时非空。
  final PromptBlock? existingBlock;

  /// 块当前正文与上次导入记录不一致（用户手动改过导入块）。
  final bool localModified;
}

/// 一次交换的完整计划。纯数据，不写块库。
class PromptBlockExchangePlan {
  PromptBlockExchangePlan({required this.items});

  final List<PromptBlockExchangeItem> items;

  int get createCount =>
      items.where((e) => e.action == PromptBlockExchangeAction.create).length;

  int get skipCount => items
      .where((e) => e.action == PromptBlockExchangeAction.skipUnchanged)
      .length;

  int get updateCount =>
      items.where((e) => e.action == PromptBlockExchangeAction.update).length;

  int get localModifiedCount => items.where((e) => e.localModified).length;
}

/// 块库与外部来源（TXT 文件 / 策展目录 / 库备份 JSON）的交换逻辑。
///
/// 纯领域层：只读来源、计算摘要、构建计划；不写块库。是否覆盖已变更块
/// 由调用方（经用户确认）在执行时显式决定，本层不做任何隐式覆盖。
class PromptBlockExchange {
  PromptBlockExchange._();

  static const String backupSchemaKey = 'schemaVersion';
  static const int backupSchemaVersion = 2;

  /// 内容 SHA-256 十六进制摘要。
  static String contentHash(String content) =>
      sha256.convert(utf8.encode(content)).toString();

  /// 来源匹配键。Windows 路径大小写不敏感，统一小写比较。
  static String normalizeSourcePath(String path) =>
      Platform.isWindows ? path.toLowerCase() : path;

  /// 读取一组 TXT 文件为待导入项。
  ///
  /// UTF-8 解码（容错替换无效字节），去除开头 BOM；其余内容原样保留。
  static Future<List<PromptBlockExchangeFile>> readTxtFiles(
    List<String> paths,
  ) async {
    final files = <PromptBlockExchangeFile>[];
    for (final path in paths) {
      final file = File(path);
      if (!await file.exists()) {
        throw FileSystemException('Source file not found', path);
      }
      files.add(
        PromptBlockExchangeFile(path: path, content: await _readText(file)),
      );
    }
    return files;
  }

  /// 递归扫描目录下全部 TXT 文件（扩展名大小写不敏感），按相对路径排序。
  ///
  /// 不做任何目录排除；预览界面负责把将导入的文件透明列给用户确认。
  static Future<List<PromptBlockExchangeFile>> scanTxtDirectory(
    String rootPath,
  ) async {
    final root = Directory(rootPath);
    if (!await root.exists()) {
      throw FileSystemException('Source directory not found', rootPath);
    }

    final files = <PromptBlockExchangeFile>[];
    final stack = <Directory>[root];
    while (stack.isNotEmpty) {
      final dir = stack.removeLast();
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is Directory) {
          stack.add(entity);
        } else if (entity is File &&
            entity.path.toLowerCase().endsWith('.txt')) {
          files.add(
            PromptBlockExchangeFile(
              path: entity.path,
              content: await _readText(entity),
            ),
          );
        }
      }
    }

    files.sort((a, b) => a.path.compareTo(b.path));
    return files;
  }

  /// 策展目录导入的镜像文件夹链：根目录名 + 文件相对目录段。
  static List<String> curationFolderChain(
    PromptBlockExchangeFile file,
    String rootPath,
  ) {
    final rootName = p.basename(p.normalize(rootPath));
    final segments = p.split(p.normalize(p.dirname(file.path)));
    final rootSegments = p.split(p.normalize(rootPath));
    final relative = segments.length > rootSegments.length
        ? segments.sublist(rootSegments.length)
        : const <String>[];
    return [if (rootName.trim().isNotEmpty) rootName.trim(), ...relative];
  }

  /// 按来源路径对照库中块，把待导入文件分类为新建 / 未变更 / 已变更。
  static PromptBlockExchangePlan buildPlan({
    required List<PromptBlockExchangeFile> files,
    required PromptBlockLibraryData library,
    required List<String> Function(PromptBlockExchangeFile file) folderChainOf,
  }) {
    final bySource = <String, PromptBlock>{};
    for (final block in library.blocks) {
      final source = block.sourcePath;
      if (source == null || source.isEmpty) continue;
      bySource.putIfAbsent(normalizeSourcePath(source), () => block);
    }

    final items = <PromptBlockExchangeItem>[];
    for (final file in files) {
      final existing = bySource[normalizeSourcePath(file.path)];
      if (existing == null) {
        items.add(
          PromptBlockExchangeItem(
            file: file,
            action: PromptBlockExchangeAction.create,
            folderChain: folderChainOf(file),
          ),
        );
        continue;
      }

      if (existing.sourceHash == file.hash) {
        items.add(
          PromptBlockExchangeItem(
            file: file,
            action: PromptBlockExchangeAction.skipUnchanged,
            folderChain: folderChainOf(file),
            existingBlock: existing,
          ),
        );
        continue;
      }

      final hasCustomAtomStructure =
          existing.atoms != null &&
          !const ListEquality<String>().equals(
            existing.atoms,
            PillRollEngine.splitTopLevelAtoms(existing.content),
          );
      final localModified =
          (existing.sourceHash != null &&
              contentHash(existing.content) != existing.sourceHash) ||
          hasCustomAtomStructure;
      items.add(
        PromptBlockExchangeItem(
          file: file,
          action: PromptBlockExchangeAction.update,
          folderChain: folderChainOf(file),
          existingBlock: existing,
          localModified: localModified,
        ),
      );
    }
    return PromptBlockExchangePlan(items: items);
  }

  /// 库备份 JSON 结构（v2 起包含收藏集目录、成员列表及次序）。
  static Map<String, dynamic> exportLibraryJson({
    required List<PromptBlock> blocks,
    required List<PromptBlockFolder> folders,
    List<PromptBlockCollection> collections = const [],
  }) {
    return {
      backupSchemaKey: backupSchemaVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'folders': folders.map((folder) => folder.toJson()).toList(),
      'blocks': blocks.map((block) => block.toJson()).toList(),
      'collections': collections
          .map((collection) => collection.toJson())
          .toList(),
    };
  }

  /// 解析并规划库备份导入：
  /// - 兼容 v1（无 collections）与 v2（含收藏集目录、成员和排序）格式；
  /// - 同 ID 实体跳过不覆盖；
  /// - 悬空父级 / 文件夹引用置空回根目录；
  /// - 拒绝循环文件夹/收藏集层级、非法非文件夹父级及损坏记录，避免半导入。
  static PromptBlockLibraryImportPlan planLibraryImport({
    required Map<String, dynamic> json,
    required PromptBlockLibraryData library,
  }) {
    final schemaVersion = json[backupSchemaKey];
    if (schemaVersion is! int ||
        schemaVersion < 1 ||
        schemaVersion > backupSchemaVersion ||
        json['folders'] is! List ||
        json['blocks'] is! List) {
      throw const FormatException('Not a prompt block library backup');
    }

    final rawCollections = json['collections'];
    if (rawCollections != null && rawCollections is! List) {
      throw const FormatException('Corrupt collections list in backup');
    }

    final existingFolders = library.folders.map((f) => f.id).toSet();
    final existingBlocks = library.blocks.map((b) => b.id).toSet();
    final existingCollections = library.collections.map((c) => c.id).toSet();

    final folders = <PromptBlockFolder>[];
    final incomingFolders = <String>{};
    var skippedFolders = 0;
    for (final raw in json['folders'] as List) {
      if (raw is! Map) {
        throw const FormatException('Corrupt folder record in backup');
      }
      PromptBlockFolder folder;
      try {
        folder = PromptBlockFolder.fromJson(Map<String, dynamic>.from(raw));
      } catch (_) {
        throw const FormatException('Corrupt folder record in backup');
      }
      if (folder.id.trim().isEmpty) {
        throw const FormatException('Corrupt folder record in backup');
      }
      if (!incomingFolders.add(folder.id)) {
        throw const FormatException('Duplicate folder id in backup');
      }
      if (existingFolders.contains(folder.id)) {
        skippedFolders++;
        continue;
      }
      folders.add(folder);
      existingFolders.add(folder.id);
    }

    final resolvedFolders = folders.map((folder) {
      final parent = folder.parentId;
      if (parent != null && !existingFolders.contains(parent)) {
        return folder.copyWith(parentId: null);
      }
      return folder;
    }).toList();

    _validateAcyclicHierarchy<PromptBlockFolder>(
      nodes: [...library.folders, ...resolvedFolders],
      idOf: (folder) => folder.id,
      parentIdOf: (folder) => folder.parentId,
      kind: 'folder',
    );

    final blocks = <PromptBlock>[];
    final incomingBlocks = <String>{};
    var skippedBlocks = 0;
    for (final raw in json['blocks'] as List) {
      if (raw is! Map) {
        throw const FormatException('Corrupt block record in backup');
      }
      PromptBlock block;
      try {
        block = PromptBlock.fromJson(Map<String, dynamic>.from(raw));
      } catch (_) {
        throw const FormatException('Corrupt block record in backup');
      }
      if (block.id.trim().isEmpty) {
        throw const FormatException('Corrupt block record in backup');
      }
      if (!incomingBlocks.add(block.id)) {
        throw const FormatException('Duplicate block id in backup');
      }
      if (existingBlocks.contains(block.id)) {
        skippedBlocks++;
        continue;
      }
      final folderId = block.folderId;
      if (folderId != null && !existingFolders.contains(folderId)) {
        block = block.copyWith(folderId: null);
      }
      blocks.add(block);
      existingBlocks.add(block.id);
    }

    final allVisibleBlockIds = <String>{
      for (final block in library.blocks)
        if (!block.isArchived) block.id,
      for (final block in blocks)
        if (!block.isArchived) block.id,
    };

    final collections = <PromptBlockCollection>[];
    final incomingCollections = <String>{};
    final incomingFolderCollections = <String>{};
    var skippedCollections = 0;
    if (rawCollections is List) {
      for (final raw in rawCollections) {
        if (raw is! Map) {
          throw const FormatException('Corrupt collection record in backup');
        }
        PromptBlockCollection collection;
        try {
          collection = PromptBlockCollection.fromJson(
            Map<String, dynamic>.from(raw),
          );
        } catch (_) {
          throw const FormatException('Corrupt collection record in backup');
        }
        if (collection.id.trim().isEmpty) {
          throw const FormatException('Corrupt collection record in backup');
        }
        if (!incomingCollections.add(collection.id)) {
          throw const FormatException('Duplicate collection id in backup');
        }
        if (collection.isFolder) incomingFolderCollections.add(collection.id);
        if (existingCollections.contains(collection.id)) {
          skippedCollections++;
          continue;
        }
        collections.add(collection);
        existingCollections.add(collection.id);
      }
    }

    final combinedCollectionsById = <String, PromptBlockCollection>{
      for (final node in library.collections) node.id: node,
      for (final node in collections) node.id: node,
    };

    final resolvedCollections = <PromptBlockCollection>[];
    for (final collection in collections) {
      var parentId = collection.parentId;
      if (parentId != null) {
        final parent = combinedCollectionsById[parentId];
        // If the destination already uses an incoming folder's ID for a
        // leaf, keep that leaf intact and recover the new children at root.
        if (parent == null ||
            (!parent.isFolder &&
                incomingFolderCollections.contains(parentId))) {
          parentId = null;
        } else if (!parent.isFolder) {
          throw FormatException('Collection parent is not a folder: $parentId');
        }
      }

      final List<String> sanitizedBlockIds;
      if (collection.isFolder) {
        sanitizedBlockIds = const [];
      } else {
        final seen = <String>{};
        sanitizedBlockIds = [
          for (final blockId in collection.blockIds)
            if (allVisibleBlockIds.contains(blockId) && seen.add(blockId))
              blockId,
        ];
      }

      resolvedCollections.add(
        collection.copyWith(parentId: parentId, blockIds: sanitizedBlockIds),
      );
    }

    _validateAcyclicHierarchy<PromptBlockCollection>(
      nodes: [...library.collections, ...resolvedCollections],
      idOf: (node) => node.id,
      parentIdOf: (node) => node.parentId,
      kind: 'collection',
    );

    return PromptBlockLibraryImportPlan(
      folders: resolvedFolders,
      blocks: blocks,
      collections: resolvedCollections,
      skippedFolders: skippedFolders,
      skippedBlocks: skippedBlocks,
      skippedCollections: skippedCollections,
    );
  }

  static void _validateAcyclicHierarchy<T>({
    required List<T> nodes,
    required String Function(T) idOf,
    required String? Function(T) parentIdOf,
    required String kind,
  }) {
    final byId = <String, T>{for (final node in nodes) idOf(node): node};
    final complete = <String>{};
    for (final node in nodes) {
      final visited = <String>{};
      String? currentId = idOf(node);
      while (currentId != null && !complete.contains(currentId)) {
        if (!visited.add(currentId)) {
          throw FormatException(
            'Corrupt $kind hierarchy in backup: cycle at $currentId',
          );
        }
        final current = byId[currentId];
        if (current == null) break;
        currentId = parentIdOf(current);
      }
      complete.addAll(visited);
    }
  }

  static Future<String> _readText(File file) async {
    var bytes = await file.readAsBytes();
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      bytes = bytes.sublist(3);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }
}

/// 库备份导入计划。
class PromptBlockLibraryImportPlan {
  PromptBlockLibraryImportPlan({
    required this.folders,
    required this.blocks,
    this.collections = const [],
    required this.skippedFolders,
    required this.skippedBlocks,
    this.skippedCollections = 0,
  });

  final List<PromptBlockFolder> folders;
  final List<PromptBlock> blocks;
  final List<PromptBlockCollection> collections;
  final int skippedFolders;
  final int skippedBlocks;
  final int skippedCollections;
}
