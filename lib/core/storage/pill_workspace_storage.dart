import 'dart:convert';

import 'package:flutter/foundation.dart' show protected;
import 'package:hive/hive.dart';

import '../../data/models/prompt_block/pill_document.dart';
import '../constants/storage_keys.dart';
import '../utils/app_logger.dart';

/// 药丸工作区的 Hive 持久化层（P0 原型）。
///
/// 独占 `prompt_workspace_state_v1` Box、按 key 前缀隔离；
/// Box 未打开时读写都安全跳过，测试环境无需准备 Hive。
class PillWorkspaceStorage {
  static const String boxName = StorageKeys.promptWorkspaceStateBox;
  static const int schemaVersion = 1;

  static const String _pillPrefix = 'pillworkspace:';

  final Map<String, ({String raw, PillDocument? document})> _decodeCache = {};
  final Map<String, int> _scopeGenerations = {};
  final Map<String, Future<void>> _writeQueues = {};

  /// Monotonic per-scope write generation incremented on every persist/delete.
  int scopeGeneration(String scope) => _scopeGenerations[scope] ?? 0;

  @protected
  bool get isStorageOpen => Hive.isBoxOpen(boxName);

  @protected
  Future<void> writeRaw(String key, String encoded) async {
    if (!Hive.isBoxOpen(boxName)) return;
    await Hive.box<String>(boxName).put(key, encoded);
  }

  @protected
  Future<void> deleteRaw(String key) async {
    if (!Hive.isBoxOpen(boxName)) return;
    await Hive.box<String>(boxName).delete(key);
  }

  /// 同步读取指定 scope 的药丸文档；未打开/损坏时返回 null。
  PillDocument? tryLoadSync(String scope) {
    if (!Hive.isBoxOpen(boxName)) return null;
    final box = Hive.box<String>(boxName);
    final raw = box.get(_key(scope));
    if (raw is! String || raw.isEmpty) {
      _decodeCache.remove(scope);
      return null;
    }

    final cached = _decodeCache[scope];
    if (cached != null && cached.raw == raw) {
      return cached.document;
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        _decodeCache[scope] = (raw: raw, document: null);
        return null;
      }
      final document = PillDocument.fromJson(
        Map<String, dynamic>.from(decoded),
      );
      _decodeCache[scope] = (raw: raw, document: document);
      return document;
    } catch (error) {
      AppLogger.w(
        'Skipping corrupt pill workspace record "$scope": $error',
        'PillWorkspaceStorage',
      );
      _decodeCache[scope] = (raw: raw, document: null);
      return null;
    }
  }

  /// 持久化指定 scope 的文档；Box 未打开时静默跳过。
  ///
  /// 同一 scope 的写入与删除按序串行，旧代次的待写或延迟写不会覆盖新内容。
  /// 若传入 [expectedGeneration] 且已过期，说明期间已有更新写入或删除，直接跳过。
  Future<void> persist(
    String scope,
    PillDocument document, {
    int? expectedGeneration,
  }) {
    final currentGeneration = _scopeGenerations[scope] ?? 0;
    if (expectedGeneration != null && expectedGeneration != currentGeneration) {
      return Future<void>.value();
    }
    final generation = currentGeneration + 1;
    _scopeGenerations[scope] = generation;
    if (!isStorageOpen) return Future<void>.value();
    final encoded = jsonEncode({
      'schemaVersion': schemaVersion,
      ...document.toJson(),
      'updatedAt': DateTime.now().toIso8601String(),
    });
    return _enqueueWrite(scope, () async {
      if (_scopeGenerations[scope] != generation) return;
      if (!isStorageOpen) return;
      _decodeCache[scope] = (raw: encoded, document: document);
      try {
        await writeRaw(_key(scope), encoded);
      } catch (_) {
        if (_scopeGenerations[scope] == generation) {
          _decodeCache.remove(scope);
        }
        rethrow;
      }
    });
  }

  /// 删除指定 scope 的存档（如角色被删除时清理其正/负 lane）。
  Future<void> deleteScope(String scope) {
    final generation = (_scopeGenerations[scope] ?? 0) + 1;
    _scopeGenerations[scope] = generation;
    _decodeCache.remove(scope);
    if (!isStorageOpen) return Future<void>.value();
    return _enqueueWrite(scope, () async {
      if (_scopeGenerations[scope] != generation) return;
      if (!isStorageOpen) return;
      await deleteRaw(_key(scope));
    });
  }

  /// 等待指定 scope（或全部 scope）在途写入/删除落盘完成。
  Future<void> flush({String? scope}) async {
    if (scope != null) {
      while (true) {
        final pending = _writeQueues[scope];
        if (pending == null) return;
        await pending;
      }
    }
    while (_writeQueues.isNotEmpty) {
      await Future.wait(List.of(_writeQueues.values));
    }
  }

  Future<void> _enqueueWrite(String scope, Future<void> Function() task) {
    final previous = _writeQueues[scope];
    Future<void> run() async {
      try {
        await task();
      } catch (error) {
        AppLogger.w(
          'Pill workspace write failed for "$scope": $error',
          'PillWorkspaceStorage',
        );
      }
    }

    final next = previous == null ? run() : previous.then((_) => run());
    _writeQueues[scope] = next;
    next.whenComplete(() {
      if (identical(_writeQueues[scope], next)) {
        _writeQueues.remove(scope);
      }
    });
    return next;
  }

  static String _key(String scope) => '$_pillPrefix$scope';
}
