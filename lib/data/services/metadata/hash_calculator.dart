import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../core/utils/app_logger.dart';
import '../../../core/utils/gallery_path_utils.dart';

/// 文件哈希计算器
///
/// 提供文件 SHA256 哈希计算，支持：
/// - 异步文件读取
/// - 并发控制
/// - 去重（相同路径同时只有一个计算任务）
/// - 路径到哈希的映射缓存（Windows 按规范路径键大小写不敏感，非 Windows 保持大小写敏感）
/// - 代际守卫，防止并发失效/清空后在途旧计算回写覆盖新版本
class FileHashCalculator {
  static final FileHashCalculator _instance = FileHashCalculator._internal();
  factory FileHashCalculator() => _instance;
  FileHashCalculator._internal();

  final _pathToHashMap = <String, String>{};
  final _hashToPathsMap = <String, Map<String, String>>{};
  final _pendingHashFutures = <String, Future<String>>{};
  final _pathGenerations = <String, int>{};
  int _clearGeneration = 0;
  final _semaphore = _Semaphore(3);

  int _hashComputeCount = 0;
  int _hashCacheHitCount = 0;

  String _pathKey(String filePath) => galleryFilePathKey(filePath);

  /// 获取当前路径的版本代际快照，供异步读取完成后安全回写校验。
  ({int clear, int path}) versionTokenFor(String filePath) {
    final key = _pathKey(filePath);
    return (clear: _clearGeneration, path: _pathGenerations[key] ?? 0);
  }

  void _storeMapping(String key, String displayPath, String hash) {
    final previousHash = _pathToHashMap[key];
    if (previousHash != null && previousHash != hash) {
      final previousPaths = _hashToPathsMap[previousHash];
      previousPaths?.remove(key);
      if (previousPaths != null && previousPaths.isEmpty) {
        _hashToPathsMap.remove(previousHash);
      }
    }
    _pathToHashMap[key] = hash;
    _hashToPathsMap.putIfAbsent(hash, () => {})[key] = displayPath;
  }

  void _removeKeyMapping(String key) {
    final previousHash = _pathToHashMap.remove(key);
    if (previousHash != null) {
      final previousPaths = _hashToPathsMap[previousHash];
      previousPaths?.remove(key);
      if (previousPaths != null && previousPaths.isEmpty) {
        _hashToPathsMap.remove(previousHash);
      }
    }
  }

  /// 计算文件哈希（带缓存和并发控制）
  Future<String> calculate(String filePath) async {
    final key = _pathKey(filePath);

    // 检查路径映射缓存
    final cachedHash = _pathToHashMap[key];
    if (cachedHash != null) {
      _hashCacheHitCount++;
      return cachedHash;
    }

    // 检查是否有正在进行的计算
    final pendingFuture = _pendingHashFutures[key];
    if (pendingFuture != null) {
      return pendingFuture;
    }

    // 创建新的计算任务
    final startClearGen = _clearGeneration;
    final startPathGen = _pathGenerations[key] ?? 0;
    late final Future<String> future;
    future = _calculateWithSemaphore(
      filePath,
      key,
      startClearGen,
      startPathGen,
    );
    _pendingHashFutures[key] = future;

    try {
      return await future;
    } finally {
      if (identical(_pendingHashFutures[key], future)) {
        _pendingHashFutures.remove(key);
      }
    }
  }

  /// 从字节数据计算哈希（同步）
  String calculateFromBytes(Uint8List bytes) {
    return sha256.convert(bytes).toString();
  }

  /// 注册路径到哈希的映射
  ///
  /// 用于在已知哈希的情况下建立映射关系
  void registerPathHash(String filePath, String hash) {
    _storeMapping(_pathKey(filePath), filePath, hash);
  }

  /// 登记由 isolate worker 完成计算的哈希，语义等同一次真实计算
  ///
  /// 与 [calculate] 的 miss 路径保持一致：建立双向映射并计入计算次数。
  void registerComputedHash(String filePath, String hash) {
    _storeMapping(_pathKey(filePath), filePath, hash);
    _hashComputeCount++;
  }

  /// 仅当路径自开始读取后未被失效或清空时才登记计算结果。
  bool registerComputedHashIfCurrent(
    String filePath,
    String hash, {
    required int clearGeneration,
    required int pathGeneration,
  }) {
    final key = _pathKey(filePath);
    if (_clearGeneration != clearGeneration ||
        (_pathGenerations[key] ?? 0) != pathGeneration) {
      return false;
    }
    _storeMapping(key, filePath, hash);
    _hashComputeCount++;
    return true;
  }

  /// 查询路径哈希并计入缓存命中统计（不含任何文件 IO）
  String? lookupCachedHash(String filePath) {
    final hash = _pathToHashMap[_pathKey(filePath)];
    if (hash != null) {
      _hashCacheHitCount++;
    }
    return hash;
  }

  /// 通知路径变更（文件重命名）
  void notifyPathChanged(String oldPath, String newPath) {
    final oldKey = _pathKey(oldPath);
    final newKey = _pathKey(newPath);
    _pathGenerations[oldKey] = (_pathGenerations[oldKey] ?? 0) + 1;
    _pendingHashFutures.remove(oldKey);

    final hash = _pathToHashMap[oldKey];
    if (hash == null) return;

    if (oldKey == newKey) {
      _hashToPathsMap.putIfAbsent(hash, () => {})[oldKey] = newPath;
      AppLogger.d(
        'Hash mapping display path updated: $oldPath -> $newPath',
        'FileHashCalculator',
      );
      return;
    }

    _removeKeyMapping(oldKey);
    _pathGenerations[newKey] = (_pathGenerations[newKey] ?? 0) + 1;
    _pendingHashFutures.remove(newKey);
    _storeMapping(newKey, newPath, hash);

    AppLogger.d(
      'Hash mapping updated: $oldPath -> $newPath',
      'FileHashCalculator',
    );
  }

  /// 获取哈希对应的所有路径
  List<String> getPathsForHash(String hash) {
    return _hashToPathsMap[hash]?.values.toList() ?? [];
  }

  /// 获取路径对应的哈希
  String? getHashForPath(String path) => _pathToHashMap[_pathKey(path)];

  /// 失效指定路径的哈希映射并推进代际，阻断在途旧计算回写。
  void invalidatePath(String path) {
    final key = _pathKey(path);
    _pathGenerations[key] = (_pathGenerations[key] ?? 0) + 1;
    _pendingHashFutures.remove(key);
    _removeKeyMapping(key);
  }

  /// 清除所有缓存并推进全局代际，阻断在途旧计算回写。
  void clearCache() {
    _clearGeneration++;
    _pathGenerations.clear();
    _pathToHashMap.clear();
    _hashToPathsMap.clear();
    _pendingHashFutures.clear();
  }

  // ==================== 统计信息 ====================

  int get hashComputeCount => _hashComputeCount;
  int get hashCacheHitCount => _hashCacheHitCount;

  Map<String, dynamic> getStatistics() => {
    'hashComputeCount': _hashComputeCount,
    'hashCacheHitCount': _hashCacheHitCount,
    'pendingCalculations': _pendingHashFutures.length,
    'pathMappings': _pathToHashMap.length,
  };

  void resetStatistics() {
    _hashComputeCount = 0;
    _hashCacheHitCount = 0;
  }

  // ==================== 私有方法 ====================

  Future<String> _calculateWithSemaphore(
    String filePath,
    String key,
    int startClearGen,
    int startPathGen,
  ) async {
    await _semaphore.acquire();
    try {
      final file = File(filePath);
      final bytes = await file.readAsBytes();
      final hash = sha256.convert(bytes).toString();

      // 仅在未被 invalidatePath / clearCache 取代时更新缓存。
      if (_clearGeneration == startClearGen &&
          (_pathGenerations[key] ?? 0) == startPathGen) {
        _storeMapping(key, filePath, hash);
      }

      _hashComputeCount++;
      return hash;
    } finally {
      _semaphore.release();
    }
  }
}

/// 信号量（并发控制）
class _Semaphore {
  final int maxCount;
  int _currentCount = 0;
  final _waitQueue = <Completer<void>>[];

  _Semaphore(this.maxCount);

  Future<void> acquire() async {
    if (_currentCount < maxCount) {
      _currentCount++;
      return;
    }
    final completer = Completer<void>();
    _waitQueue.add(completer);
    await completer.future;
  }

  void release() {
    if (_waitQueue.isNotEmpty) {
      _waitQueue.removeAt(0).complete();
    } else {
      _currentCount--;
    }
  }
}
