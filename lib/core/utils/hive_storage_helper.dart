import 'dart:convert';
import 'dart:io';
import 'studio_sandbox.dart';

import 'package:hive_flutter/hive_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:nai_launcher/core/utils/app_support_directory.dart';

import '../constants/storage_keys.dart';
import 'app_logger.dart';
import 'file_sha256.dart';
import 'file_system_utils.dart';

/// Hive 存储路径管理助手
///
/// 管理 Hive 数据库的存储路径，提供以下功能：
/// - 获取当前 Hive 存储路径（应用数据目录下的 hive 子目录）
/// - 初始化 Hive 并设置正确的存储路径
/// - 支持自定义路径（通过 settings box 设置）
/// - 数据迁移：从旧路径（Documents 根目录）迁移到新路径
class HiveStorageHelper {
  HiveStorageHelper._();

  static final HiveStorageHelper instance = HiveStorageHelper._();

  /// 默认子目录名称
  static const String _defaultSubDir = 'hive';

  /// Settings box 中的自定义路径键名（仅作镜像同步，启动真值源为指针文件）
  static const String _customHivePathKey = 'hive_storage_path';

  /// 打开 Hive 前可读取的存储位置指针文件（位于应用数据根目录）
  static const String locationConfigFileName = 'hive_storage_location.json';

  /// 旧路径迁移完成标记文件（存放于现用 Hive 目录内）
  static const String migrationMarkerFileName = '.hive-legacy-migration.json';

  /// 跨进程迁移互斥锁文件（存放于现用 Hive 目录内）
  static const String _migrationLockFileName = '.hive-migration.lock';

  /// 未完成目录切换事务标记文件（仅在多文件发布窗口期间存在于目标目录）
  static const String switchInProgressFileName =
      '.hive-switch-in-progress.json';

  /// 同进程内按目标路径串行化迁移的队列
  final Map<String, Future<void>> _inFlightMigrations = {};

  /// 缓存的当前生效路径
  String? _cachedPath;

  /// 本次进程通过 init() 实际打开 Hive 的路径
  String? _activeHivePath;

  /// 启动指针配置中记录的自定义路径（null 表示默认路径）
  String? _configuredCustomPath;

  /// 是否已从磁盘加载或写入过启动指针配置
  bool _locationLoaded = false;

  /// 已解析的指针文件路径缓存
  String? _locationFilePath;

  /// 最近一次启动回退错误（用于诊断与测试校验）
  Object? _lastFallbackError;

  /// 最近一次启动解析自定义路径失败并回退时的错误
  Object? get lastFallbackError => _lastFallbackError;

  /// 是否已完成初始化
  bool _initialized = false;

  /// 获取当前 Hive 存储路径（数据库文件存放路径）
  ///
  /// 规则：
  /// - 无位置指针文件时使用默认路径，避免升级前遗留的 settingsBox 旧键误切空库；
  /// - `pending`（首次待生效切换）：目标若已有 Hive 数据则直接切入且绝不混拷源目录箱子；
  ///   目标为空时按全量校验暂存后一次性发布，任一失败清理本次半成品并回退至源目录/默认目录；
  /// - `active`（已生效自定义目录）：目录必须已存在且可写；若磁盘临时离线或目录消失，
  ///   绝不自动新建空库，也不永久覆盖位置指针，仅本次会话临时回退，待目录恢复后自动续用。
  /// 默认路径: {appSupportDir}/hive/ (Windows: executable/user-data/hive/)
  Future<String> getPath() async {
    if (_cachedPath != null) {
      return _cachedPath!;
    }

    _lastFallbackError = null;
    final appSupportDir = await getApplicationSupportDirectory();
    final defaultPath = p.join(appSupportDir.path, _defaultSubDir);
    final locationFile = File(
      p.join(appSupportDir.path, locationConfigFileName),
    );
    _locationFilePath = locationFile.path;

    final config = await _readLocationConfig(locationFile);
    if (config == null) {
      _configuredCustomPath = null;
      _locationLoaded = true;
      _cachedPath = defaultPath;
      return defaultPath;
    }

    final rawCustom = config.customPath;
    final normalizedCustom = rawCustom != null && rawCustom.isNotEmpty
        ? p.normalize(p.absolute(rawCustom))
        : null;
    final desiredIsDefault =
        normalizedCustom == null || _pathsEqual(normalizedCustom, defaultPath);
    final desiredPath = desiredIsDefault ? defaultPath : normalizedCustom;
    final sourcePath =
        config.sourcePath != null && config.sourcePath!.isNotEmpty
        ? p.normalize(p.absolute(config.sourcePath!))
        : null;

    if (!config.isPending) {
      return _resolveActiveLocation(
        desiredPath: desiredPath,
        desiredIsDefault: desiredIsDefault,
        defaultPath: defaultPath,
      );
    }

    return _resolvePendingSwitch(
      locationFile: locationFile,
      desiredPath: desiredPath,
      desiredIsDefault: desiredIsDefault,
      sourcePath: sourcePath,
      defaultPath: defaultPath,
    );
  }

  Future<String> _resolveActiveLocation({
    required String desiredPath,
    required bool desiredIsDefault,
    required String defaultPath,
  }) async {
    try {
      if (!desiredIsDefault &&
          await File(p.join(desiredPath, switchInProgressFileName)).exists()) {
        throw _InterruptedSwitchException(desiredPath);
      }
      await _probeWritableDirectory(
        desiredPath,
        createIfMissing: desiredIsDefault,
      );
      _configuredCustomPath = desiredIsDefault ? null : desiredPath;
      _locationLoaded = true;
      _cachedPath = desiredPath;
      return desiredPath;
    } catch (e, stackTrace) {
      _lastFallbackError = e;
      AppLogger.e(
        '已生效的自定义 Hive 目录暂不可用 ($desiredPath)，保留原指针并本次临时回退默认目录: $e',
        'HiveStorage',
        stackTrace,
      );
      // 绝不新建空库，也不永久擦除用户已生效的指针文件，避免离线盘恢复后永久失联。
      _configuredCustomPath = desiredIsDefault ? null : desiredPath;
      _locationLoaded = true;
      _cachedPath = defaultPath;
      return defaultPath;
    }
  }

  Future<String> _resolvePendingSwitch({
    required File locationFile,
    required String desiredPath,
    required bool desiredIsDefault,
    required String? sourcePath,
    required String defaultPath,
  }) async {
    var createdTargetDir = false;
    try {
      if (await FileSystemEntity.type(desiredPath) ==
          FileSystemEntityType.file) {
        throw FileSystemException(
          'Target Hive storage path is an existing file',
          desiredPath,
        );
      }

      final targetExisted = await Directory(desiredPath).exists();
      if (!targetExisted) {
        if (sourcePath != null && !_pathsEqual(sourcePath, desiredPath)) {
          final sourceExists = await Directory(sourcePath).exists();
          if (!sourceExists && !_pathsEqual(sourcePath, defaultPath)) {
            throw _SourceUnavailableException(sourcePath);
          }
          if (sourceExists) {
            await _assertSourceBoxesClosed(sourcePath);
          }
        }
        await _probeWritableDirectory(desiredPath, createIfMissing: true);
        createdTargetDir = true;
      }

      // 复用既有迁移互斥（同进程串行 + 跨进程文件锁），防止并发切换或中断恢复竞态。
      return await _withDirectoryMigrationLock<String>(desiredPath, () async {
        // 持锁复核指针，处理等待锁期间其他实例已完成或回退切换的竞态。
        final latest = await _readLocationConfigReadOnly(locationFile);
        if (latest == null) {
          return _resolveActiveLocation(
            desiredPath: defaultPath,
            desiredIsDefault: true,
            defaultPath: defaultPath,
          );
        } else if (!latest.isPending) {
          final latestRaw = latest.customPath;
          final latestTarget = latestRaw != null && latestRaw.isNotEmpty
              ? p.normalize(p.absolute(latestRaw))
              : defaultPath;
          final latestIsDefault = _pathsEqual(latestTarget, defaultPath);
          return _resolveActiveLocation(
            desiredPath: latestTarget,
            desiredIsDefault: latestIsDefault,
            defaultPath: defaultPath,
          );
        }

        final latestTarget = latest.customPath ?? defaultPath;
        if (!_pathsEqual(latestTarget, desiredPath) ||
            !_pathsEqual(
              latest.sourcePath ?? defaultPath,
              sourcePath ?? defaultPath,
            )) {
          // A different pending choice replaced ours while waiting for the lock.
          // Keep this session on the source and leave the new pointer untouched.
          final source = latest.sourcePath ?? defaultPath;
          return _resolveActiveLocation(
            desiredPath: source,
            desiredIsDefault: _pathsEqual(source, defaultPath),
            defaultPath: defaultPath,
          );
        }

        final switchMarker = File(
          p.join(desiredPath, switchInProgressFileName),
        );
        if (await switchMarker.exists()) {
          // 检测到上次多文件发布中途异常退出：仅清理经 SHA-256 证实归属本次事务的半成品，
          // 绝不把半成品误判为独立既有库，也绝不删除无法证实归属的文件，失败关闭回退旧可用库。
          await _cleanupInterruptedSwitch(
            desiredPath,
            expectedSourcePath: sourcePath,
          );
          throw _InterruptedSwitchException(desiredPath);
        }

        final targetHasHiveData = await _directoryHasAnyHiveData(desiredPath);

        if (targetHasHiveData) {
          // 目标目录已含独立 Hive 库：仅校验可写并直接切入，绝不向不相干库混拷源目录 box。
          await _probeWritableDirectory(desiredPath, createIfMissing: false);
        } else {
          if (sourcePath != null && !_pathsEqual(sourcePath, desiredPath)) {
            final sourceExists = await Directory(sourcePath).exists();
            if (!sourceExists && !_pathsEqual(sourcePath, defaultPath)) {
              throw _SourceUnavailableException(sourcePath);
            }
            if (sourceExists) {
              await _assertSourceBoxesClosed(sourcePath);
            }
          }
          if (targetExisted) {
            await _probeWritableDirectory(desiredPath, createIfMissing: false);
          }
          if (sourcePath != null && !_pathsEqual(sourcePath, desiredPath)) {
            await _copyAllHiveDataAtomically(
              sourcePath: sourcePath,
              targetPath: desiredPath,
            );
          }
        }

        if (desiredIsDefault) {
          await _writeLocationConfig(locationFile, customPath: null);
        } else {
          await _writeLocationConfig(
            locationFile,
            customPath: desiredPath,
            isPending: false,
          );
        }

        _configuredCustomPath = desiredIsDefault ? null : desiredPath;
        _locationLoaded = true;
        _cachedPath = desiredPath;
        return desiredPath;
      });
    } on _SourceUnavailableException catch (e, stackTrace) {
      if (createdTargetDir) {
        await _removeTargetDirIfOnlyLockRemains(desiredPath);
      }
      _lastFallbackError = e;
      AppLogger.e(
        '切换 Hive 存储目录时源目录暂不可用 (${e.sourcePath})，保留原指针并本次临时回退默认目录',
        'HiveStorage',
        stackTrace,
      );
      // 源盘临时离线：不新建空库，也不永久覆盖指针文件。
      _configuredCustomPath = desiredIsDefault ? null : desiredPath;
      _locationLoaded = true;
      _cachedPath = defaultPath;
      return defaultPath;
    } catch (e, stackTrace) {
      if (createdTargetDir) {
        await _removeTargetDirIfOnlyLockRemains(desiredPath);
      }
      _lastFallbackError = e;
      AppLogger.e(
        '切换 Hive 存储目录失败 ($desiredPath)，回退至原可用目录: $e',
        'HiveStorage',
        stackTrace,
      );

      var fallbackPath = defaultPath;
      String? pointerCustomPath;
      if (sourcePath != null && !_pathsEqual(sourcePath, desiredPath)) {
        final sourceIsDefault = _pathsEqual(sourcePath, defaultPath);
        try {
          await _probeWritableDirectory(
            sourcePath,
            createIfMissing: sourceIsDefault,
          );
          fallbackPath = sourcePath;
          pointerCustomPath = sourceIsDefault ? null : sourcePath;
        } catch (_) {
          fallbackPath = defaultPath;
          // 非默认源目录当前离线时保留其 active 指针，本次临时回退默认目录，
          // 待离线盘恢复后冷启动可自动续用旧可用库。
          if (!sourceIsDefault && !await Directory(sourcePath).exists()) {
            pointerCustomPath = sourcePath;
          } else {
            pointerCustomPath = null;
          }
        }
      }

      try {
        await _writeLocationConfig(
          locationFile,
          customPath: pointerCustomPath,
          isPending: false,
        );
      } catch (writeError) {
        AppLogger.w('回写 Hive 存储回退配置失败: $writeError', 'HiveStorage');
      }
      _configuredCustomPath = pointerCustomPath;
      _locationLoaded = true;
      _cachedPath = fallbackPath;
      return fallbackPath;
    }
  }

  /// 获取自定义路径（与启动指针文件保持单一真值源）
  String? getCustomPath() {
    if (_locationLoaded) {
      return _configuredCustomPath;
    }
    final candidate = _locateConfigFileSync();
    if (candidate == null) {
      return null;
    }
    return _readCustomPathSync(candidate);
  }

  /// 设置自定义路径（写入启动前可读的原子指针文件；与 settingsBox 镜像保持失败一致）
  Future<void> setCustomPath(String? path) async {
    final appSupportDir = await getApplicationSupportDirectory();
    final defaultPath = p.join(appSupportDir.path, _defaultSubDir);
    final locationFile = File(
      p.join(appSupportDir.path, locationConfigFileName),
    );
    _locationFilePath = locationFile.path;

    final trimmed = path?.trim();
    String? effectiveCustom;
    if (trimmed != null && trimmed.isNotEmpty) {
      final normalized = p.normalize(p.absolute(trimmed));
      if (await FileSystemEntity.type(normalized) ==
          FileSystemEntityType.file) {
        throw FileSystemException(
          'Custom Hive storage path points to an existing file',
          normalized,
        );
      }
      if (!_pathsEqual(normalized, defaultPath)) {
        effectiveCustom = normalized;
      }
    }

    final currentActive = _resolveCurrentActivePathSync(defaultPath);
    final targetPath = effectiveCustom ?? defaultPath;
    final needsHandoff = !_pathsEqual(currentActive, targetPath);

    final previousPointerExisted = await locationFile.exists();
    final previousPointerBytes = previousPointerExisted
        ? await locationFile.readAsBytes()
        : null;

    await _writeLocationConfig(
      locationFile,
      customPath: effectiveCustom,
      isPending: needsHandoff,
      sourcePath: needsHandoff ? currentActive : null,
    );

    if (Hive.isBoxOpen(StorageKeys.settingsBox)) {
      final box = Hive.box(StorageKeys.settingsBox);
      try {
        if (effectiveCustom != null) {
          await box.put(_customHivePathKey, effectiveCustom);
        } else {
          await box.delete(_customHivePathKey);
        }
      } catch (_) {
        await _restoreLocationFileBytes(
          locationFile,
          existed: previousPointerExisted,
          bytes: previousPointerBytes,
        );
        rethrow;
      }
    }

    _configuredCustomPath = effectiveCustom;
    _locationLoaded = true;
    // 若 Hive 尚未初始化，清除路径缓存以让随后的启动读取新目标；
    // 若当前进程已打开 Hive，则保持 _cachedPath 指向现用目录，重启后再生效。
    if (!_initialized) {
      _cachedPath = null;
    }

    if (effectiveCustom != null) {
      AppLogger.i('Hive 存储路径已设置为: $effectiveCustom', 'HiveStorage');
    } else {
      AppLogger.i('Hive 存储路径已重置为默认', 'HiveStorage');
    }
  }

  /// 初始化 Hive
  ///
  /// 1. 确定存储路径
  /// 2. 确保目录存在
  /// 3. 初始化 Hive
  ///
  /// 注意：数据迁移由 [DataMigrationService] 在预热阶段统一执行
  Future<void> init() async {
    if (_initialized) {
      return;
    }

    try {
      // 获取存储路径
      final storagePath = await getPath();
      AppLogger.i('Hive 存储路径: $storagePath', 'HiveStorage');

      // 确保目录存在
      await FileSystemUtils.ensureDirectory(storagePath, logTag: 'HiveStorage');

      // 注意：数据迁移由 DataMigrationService 在预热阶段统一执行
      // 这里只初始化 Hive，不执行迁移

      // 初始化 Hive
      Hive.init(storagePath);

      _activeHivePath = storagePath;
      _initialized = true;
      AppLogger.i('Hive 初始化完成', 'HiveStorage');
    } catch (e, stackTrace) {
      AppLogger.e('Hive 初始化失败: $e', 'HiveStorage', stackTrace);
      if (studioSandboxRoot() != null) rethrow;
      // 降级：使用默认的 initFlutter
      await Hive.initFlutter();
      _initialized = true;
    }
  }

  bool _pathsEqual(String a, String b) {
    final normA = p.normalize(p.absolute(a));
    final normB = p.normalize(p.absolute(b));
    return Platform.isWindows
        ? normA.toLowerCase() == normB.toLowerCase()
        : normA == normB;
  }

  String _resolveCurrentActivePathSync(String defaultPath) {
    if (_activeHivePath != null) return _activeHivePath!;
    if (_cachedPath != null) return _cachedPath!;
    if (Hive.isBoxOpen(StorageKeys.settingsBox)) {
      final boxPath = Hive.box(StorageKeys.settingsBox).path;
      if (boxPath != null && boxPath.isNotEmpty) {
        return p.dirname(boxPath);
      }
    }
    return defaultPath;
  }

  File? _locateConfigFileSync() {
    if (_locationFilePath != null) {
      return File(_locationFilePath!);
    }
    final sandbox = studioSandboxRoot();
    if (sandbox != null) {
      return File(p.join(sandbox, 'user-data', locationConfigFileName));
    }
    if (Hive.isBoxOpen(StorageKeys.settingsBox)) {
      final boxPath = Hive.box(StorageKeys.settingsBox).path;
      if (boxPath != null && boxPath.isNotEmpty) {
        final hiveDir = p.dirname(boxPath);
        final candidate = File(
          p.join(p.dirname(hiveDir), locationConfigFileName),
        );
        if (candidate.existsSync()) {
          return candidate;
        }
      }
    }
    return null;
  }

  String? _readCustomPathSync(File file) {
    if (!file.existsSync()) return null;
    try {
      final raw = utf8.decode(file.readAsBytesSync());
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic> || decoded['schema'] != 1) {
        return null;
      }
      final custom = decoded['customPath'];
      if (custom is String && custom.trim().isNotEmpty) {
        return p.normalize(p.absolute(custom.trim()));
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<_HiveLocationConfig?> _readLocationConfigReadOnly(File file) async {
    if (!await file.exists()) {
      return null;
    }
    try {
      final bytes = await file.readAsBytes();
      return _parseLocationConfigBytes(bytes);
    } catch (_) {
      return null;
    }
  }

  _HiveLocationConfig _parseLocationConfigBytes(List<int> bytes) {
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, dynamic> || decoded['schema'] != 1) {
      throw const FormatException('Invalid hive location config schema');
    }
    final rawCustom = decoded['customPath'];
    final rawSource = decoded['sourcePath'];
    final rawState = decoded['state'];
    if ((rawCustom != null && rawCustom is! String) ||
        (rawSource != null && rawSource is! String) ||
        (rawState != null && rawState is! String)) {
      throw const FormatException('Invalid hive location config fields');
    }
    final customPath = (rawCustom as String?)?.trim();
    final sourcePath = (rawSource as String?)?.trim();
    final state = (rawState as String?)?.trim();
    if (state != null && state != 'active' && state != 'pending') {
      throw const FormatException('Invalid hive location config state');
    }
    final normalizedSource = sourcePath == null || sourcePath.isEmpty
        ? null
        : sourcePath;
    final isPending =
        state == 'pending' || (state == null && normalizedSource != null);
    return _HiveLocationConfig(
      customPath: customPath == null || customPath.isEmpty ? null : customPath,
      sourcePath: normalizedSource,
      isPending: isPending,
    );
  }

  Future<_HiveLocationConfig?> _readLocationConfig(File file) async {
    if (!await file.exists()) {
      return null;
    }
    try {
      final bytes = await file.readAsBytes();
      return _parseLocationConfigBytes(bytes);
    } on FormatException catch (e) {
      _lastFallbackError = e;
      AppLogger.w('Hive 位置指针文件损坏，保留原件并回退默认目录: $e', 'HiveStorage');
      await _quarantineCorruptLocationFile(file);
      return null;
    }
  }

  Future<void> _restoreLocationFileBytes(
    File file, {
    required bool existed,
    required List<int>? bytes,
  }) async {
    try {
      if (!existed || bytes == null) {
        if (await file.exists()) {
          await file.delete();
        }
        return;
      }
      await file.parent.create(recursive: true);
      final temp = File(
        '${file.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.rollback.tmp',
      );
      try {
        await temp.writeAsBytes(bytes, flush: true);
        await temp.rename(file.path);
      } catch (_) {
        try {
          if (await temp.exists()) {
            await temp.delete();
          }
        } catch (_) {}
        rethrow;
      }
    } catch (rollbackError) {
      AppLogger.w('回滚 Hive 位置指针文件失败: $rollbackError', 'HiveStorage');
    }
  }

  Future<void> _quarantineCorruptLocationFile(File file) async {
    final stamp = DateTime.now().toUtc().microsecondsSinceEpoch;
    var backup = File('${file.path}.corrupt-$stamp.bak');
    var suffix = 1;
    while (await backup.exists()) {
      backup = File('${file.path}.corrupt-$stamp-$suffix.bak');
      suffix++;
    }
    try {
      await file.rename(backup.path);
    } on FileSystemException {
      try {
        final bytes = await file.readAsBytes();
        await backup.writeAsBytes(bytes, flush: true);
        await file.delete();
      } catch (_) {}
    }
  }

  Future<void> _writeLocationConfig(
    File file, {
    required String? customPath,
    bool isPending = false,
    String? sourcePath,
  }) async {
    if (customPath == null && !isPending) {
      if (await file.exists()) {
        await file.delete();
      }
      return;
    }
    await file.parent.create(recursive: true);
    final temp = File(
      '${file.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    final payload = jsonEncode({
      'schema': 1,
      'state': isPending ? 'pending' : 'active',
      'customPath': customPath,
      if (isPending && sourcePath != null) 'sourcePath': sourcePath,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    });
    try {
      await temp.writeAsString(payload, flush: true);
      await temp.rename(file.path);
    } catch (_) {
      try {
        if (await temp.exists()) {
          await temp.delete();
        }
      } catch (_) {}
      rethrow;
    }
  }

  Future<void> _probeWritableDirectory(
    String dirPath, {
    required bool createIfMissing,
  }) async {
    final type = await FileSystemEntity.type(dirPath);
    if (type == FileSystemEntityType.file) {
      throw FileSystemException(
        'Target Hive storage path is an existing file',
        dirPath,
      );
    }
    final dir = Directory(dirPath);
    if (!await dir.exists()) {
      if (!createIfMissing) {
        throw FileSystemException(
          'Configured active Hive storage directory is unavailable',
          dirPath,
        );
      }
      await dir.create(recursive: true);
    }
    final probe = File(
      p.join(
        dirPath,
        '.hive-write-probe-$pid-${DateTime.now().microsecondsSinceEpoch}.tmp',
      ),
    );
    try {
      await probe.writeAsString('ok', flush: true);
    } finally {
      try {
        if (await probe.exists()) {
          await probe.delete();
        }
      } catch (_) {}
    }
  }

  Future<bool> _directoryHasAnyHiveData(String dirPath) async {
    final dir = Directory(dirPath);
    if (!await dir.exists()) {
      return false;
    }
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      final ext = p.extension(name).toLowerCase();
      if ((ext == '.hive' || ext == '.hivec') &&
          p.basenameWithoutExtension(name).isNotEmpty &&
          _hasExistingData(entity)) {
        return true;
      }
    }
    return false;
  }

  Future<void> _assertSourceBoxesClosed(String sourcePath) async {
    final sourceDir = Directory(sourcePath);
    if (!await sourceDir.exists()) return;
    await for (final entity in sourceDir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      final ext = p.extension(name).toLowerCase();
      if ((ext == '.hive' || ext == '.hivec') &&
          p.basenameWithoutExtension(name).isNotEmpty) {
        final stat = entity.statSync();
        if (stat.type == FileSystemEntityType.file && stat.size > 0) {
          final boxName = p.basenameWithoutExtension(name);
          if (Hive.isBoxOpen(boxName)) {
            throw StateError(
              'Cannot switch Hive directory while box "$boxName" is still open',
            );
          }
        }
      }
    }
  }

  /// 切换到空目标目录的全量原子数据交接：
  /// - 仅在目标目录无任何已有 Hive 数据时调用；
  /// - 任一源 box 仍处于打开态时拒绝半拷并抛出异常；
  /// - 所有源 `.hive` / `.hivec` 与迁移标记先全部复制到暂存目录并完成 SHA-256 校验，
  ///   发布前写入带文件哈希清单的切换中标记，全部发布完成后移除标记；
  /// - 任一步骤失败则清理本次已发布文件，若无法确认彻底清理则保留切换中标记阻止误判为既有库；
  /// - 源目录原文件始终保留，绝不移动或删除。
  Future<void> _copyAllHiveDataAtomically({
    required String sourcePath,
    required String targetPath,
  }) async {
    final sourceDir = Directory(sourcePath);
    if (!await sourceDir.exists()) {
      return;
    }

    final filesToCopy = <File>[];
    await for (final entity in sourceDir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      final ext = p.extension(name).toLowerCase();
      if ((ext == '.hive' || ext == '.hivec') &&
          p.basenameWithoutExtension(name).isNotEmpty) {
        final stat = entity.statSync();
        if (stat.type == FileSystemEntityType.file && stat.size > 0) {
          filesToCopy.add(entity);
        }
      }
    }

    for (final sourceFile in filesToCopy) {
      final boxName = p.basenameWithoutExtension(p.basename(sourceFile.path));
      if (Hive.isBoxOpen(boxName)) {
        throw StateError(
          'Cannot switch Hive directory while box "$boxName" is still open',
        );
      }
    }

    final sourceMarker = File(p.join(sourcePath, migrationMarkerFileName));
    final includeMarker = await sourceMarker.exists();
    if (filesToCopy.isEmpty && !includeMarker) {
      return;
    }

    final switchMarkerFile = File(p.join(targetPath, switchInProgressFileName));
    final staging = await Directory(targetPath).createTemp('.hive-switch-');
    final stagedPairs = <(File staged, String destination)>[];
    final manifestFiles = <String, String>{};
    final publishedFiles = <File>[];
    var markerWritten = false;
    try {
      for (final sourceFile in filesToCopy) {
        final fileName = p.basename(sourceFile.path);
        final expectedHash = await fileSha256(sourceFile);
        final staged = await sourceFile.copy(p.join(staging.path, fileName));
        if (await fileSha256(staged) != expectedHash) {
          throw FileSystemException(
            'Hive directory switch copy verification failed',
            sourceFile.path,
          );
        }
        manifestFiles[fileName] = expectedHash;
        stagedPairs.add((staged, p.join(targetPath, fileName)));
      }
      if (includeMarker) {
        final expectedHash = await fileSha256(sourceMarker);
        final staged = await sourceMarker.copy(
          p.join(staging.path, migrationMarkerFileName),
        );
        if (await fileSha256(staged) != expectedHash) {
          throw FileSystemException(
            'Hive migration marker copy verification failed',
            sourceMarker.path,
          );
        }
        manifestFiles[migrationMarkerFileName] = expectedHash;
        stagedPairs.add((staged, p.join(targetPath, migrationMarkerFileName)));
      }

      // 发布前最后复核目标目录仍无已有 Hive 数据且无未完成切换标记，避免并发混拷。
      if (await _directoryHasAnyHiveData(targetPath) ||
          await switchMarkerFile.exists()) {
        throw FileSystemException(
          'Target Hive directory became non-empty during switch',
          targetPath,
        );
      }

      // 首次发布前原子写入事务中标记（记录 SHA-256 清单与暂存目录名），
      // 确保发布窗口内任意强杀/崩溃后重启绝不会把半成品误判为独立既有库。
      await _writeSwitchInProgressMarker(
        switchMarkerFile,
        sourcePath: sourcePath,
        stagingDirName: p.basename(staging.path),
        files: manifestFiles,
      );
      markerWritten = true;

      for (final (staged, destination) in stagedPairs) {
        final published = await staged.rename(destination);
        publishedFiles.add(published);
      }

      // 全部目标文件发布完毕后移除事务中标记。
      if (await switchMarkerFile.exists()) {
        await switchMarkerFile.delete();
      }
      markerWritten = false;
    } catch (_) {
      var allPublishedRemoved = true;
      for (final file in publishedFiles) {
        try {
          if (await file.exists()) {
            await file.delete();
          }
        } catch (_) {
          allPublishedRemoved = false;
        }
      }
      try {
        if (await staging.exists()) {
          await staging.delete(recursive: true);
        }
      } catch (_) {}
      // 仅当本次已发布文件全部确认移除时才删除事务中标记；
      // 若任一半成品文件残留，保留标记以确保下次重启同样失败关闭而非误判为既有库。
      if (markerWritten && allPublishedRemoved) {
        try {
          if (await switchMarkerFile.exists()) {
            await switchMarkerFile.delete();
          }
        } catch (_) {}
      }
      rethrow;
    } finally {
      try {
        if (await staging.exists()) {
          await staging.delete(recursive: true);
        }
      } catch (_) {}
    }
  }

  Future<void> _writeSwitchInProgressMarker(
    File markerFile, {
    required String sourcePath,
    required String stagingDirName,
    required Map<String, String> files,
  }) async {
    final temp = File(
      '${markerFile.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    final payload = jsonEncode({
      'schema': 1,
      'sourcePath': p.normalize(p.absolute(sourcePath)),
      'stagingDir': stagingDirName,
      'files': files,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    });
    try {
      await temp.writeAsString(payload, flush: true);
      await temp.rename(markerFile.path);
    } catch (_) {
      try {
        if (await temp.exists()) {
          await temp.delete();
        }
      } catch (_) {}
      rethrow;
    }
  }

  /// 清理未完成目录切换事务的半成品：
  /// - 仅删除在有效事务标记清单中登记、且磁盘 SHA-256 与清单完全吻合的普通文件；
  /// - 绝不删除标记损坏、来源失配、未登记或哈希不符的任何文件，也绝不触碰无关用户文件；
  /// - 仅当全部已登记文件核实清理且目标目录不再残留任何 `.hive`/`.hivec` 数据时才移除标记，
  ///   否则保留标记继续阻止该目录被误判为独立既有库。
  Future<void> _cleanupInterruptedSwitch(
    String targetPath, {
    required String? expectedSourcePath,
  }) async {
    final markerFile = File(p.join(targetPath, switchInProgressFileName));
    if (!await markerFile.exists()) {
      return;
    }

    Map<String, dynamic>? decoded;
    try {
      final raw = await markerFile.readAsString();
      final parsed = jsonDecode(raw);
      if (parsed is Map<String, dynamic>) {
        decoded = parsed;
      }
    } catch (e) {
      AppLogger.w('未完成 Hive 切换标记无法解析，保守保留目录内全部文件: $e', 'HiveStorage');
      return;
    }

    if (decoded == null || decoded['schema'] != 1) {
      AppLogger.w('未完成 Hive 切换标记格式无效，保守保留目录内全部文件', 'HiveStorage');
      return;
    }

    final recordedSource = decoded['sourcePath'];
    if (expectedSourcePath == null ||
        recordedSource is! String ||
        recordedSource.trim().isEmpty ||
        !_pathsEqual(expectedSourcePath, recordedSource) ||
        _pathsEqual(expectedSourcePath, targetPath) ||
        !await Directory(expectedSourcePath).exists() ||
        await FileSystemEntity.identical(expectedSourcePath, targetPath)) {
      AppLogger.w('未完成 Hive 切换标记来源路径失配，保守保留目录内全部文件', 'HiveStorage');
      return;
    }

    final rawFiles = decoded['files'];
    if (rawFiles is! Map || rawFiles.isEmpty) {
      AppLogger.w('未完成 Hive 切换标记缺少文件哈希清单，保守保留目录内全部文件', 'HiveStorage');
      return;
    }

    final manifest = <String, String>{};
    for (final entry in rawFiles.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key is! String ||
          value is! String ||
          key.isEmpty ||
          key.contains(':') ||
          !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(value) ||
          (key != migrationMarkerFileName &&
              !const {
                '.hive',
                '.hivec',
              }.contains(p.extension(key).toLowerCase())) ||
          p.basename(key) != key) {
        AppLogger.w('未完成 Hive 切换标记包含非法文件项，保守保留目录内全部文件', 'HiveStorage');
        return;
      }
      manifest[key] = value;
    }

    // A surviving copy might be the last readable copy of a box. Do not
    // remove it unless both its bytes and the current source match the manifest.
    Future<bool> discardDuplicate(
      String dir,
      String name,
      String digest,
    ) async {
      final path = p.join(dir, name);
      final type = await FileSystemEntity.type(path, followLinks: false);
      if (type == FileSystemEntityType.notFound) return true;
      if (type != FileSystemEntityType.file) return false;
      final source = File(p.join(expectedSourcePath, name));
      final copy = File(path);
      try {
        if (await FileSystemEntity.type(source.path, followLinks: false) !=
                FileSystemEntityType.file ||
            await FileSystemEntity.identical(source.path, path) ||
            await fileSha256(source) != digest ||
            await fileSha256(copy) != digest) {
          return false;
        }
        await copy.delete();
        return true;
      } on FileSystemException catch (error) {
        AppLogger.w('保留无法核对的切换副本 $name，$error', 'HiveStorage');
        return false;
      }
    }

    var allProvenCleaned = true;
    for (final entry in manifest.entries) {
      if (!await discardDuplicate(targetPath, entry.key, entry.value)) {
        allProvenCleaned = false;
      }
    }

    final staging = decoded['stagingDir'];
    if (staging is String &&
        staging.startsWith('.hive-switch-') &&
        !staging.contains(':') &&
        p.basename(staging) == staging) {
      final path = p.join(targetPath, staging);
      if (await FileSystemEntity.type(path, followLinks: false) ==
          FileSystemEntityType.directory) {
        for (final entry in manifest.entries) {
          await discardDuplicate(path, entry.key, entry.value);
        }
        // Never recursively delete a directory from a persisted marker.
        final dir = Directory(path);
        if (await dir.list(followLinks: false).isEmpty) await dir.delete();
      }
    }
    if (allProvenCleaned && !await _directoryHasAnyHiveData(targetPath)) {
      try {
        if (await markerFile.exists()) {
          await markerFile.delete();
        }
      } catch (e) {
        AppLogger.w('移除已清理的切换中标记失败: $e', 'HiveStorage');
      }
    }
  }

  Future<void> _removeTargetDirIfOnlyLockRemains(String dirPath) async {
    try {
      final dir = Directory(dirPath);
      if (!await dir.exists()) return;
      final entries = await dir.list(followLinks: false).toList();
      if (entries.length == 1 &&
          entries.single is File &&
          p.basename(entries.single.path) == _migrationLockFileName) {
        await entries.single.delete();
      }
      if (await dir.list(followLinks: false).isEmpty) {
        await dir.delete();
      }
    } catch (_) {}
  }

  /// 从旧位置迁移数据
  ///
  /// 旧位置 1：Documents 根目录下的 .hive 文件（最早的版本）
  /// 旧位置 2：Documents/NAI_Launcher/hive/（中间版本）
  /// 旧位置 3：%APPDATA%/NAI_Launcher/hive/（beta2.1版本）
  /// 新位置：启动器目录/user-data/hive/（当前版本）
  ///
  /// 安全不变量：
  /// - 现用目录中已存在的非空 `.hive` / `.hivec` 文件绝不被旧源覆盖，
  ///   无论旧源更大、更新、同时间或更旧。
  /// - 仅在首次未完成迁移、目标缺失或为 0 字节空占位文件、且对应 box 未打开时，
  ///   才复制经 SHA-256 校验的旧源。
  /// - 迁移完成后写入原子标记文件，重复启动幂等，不会复活已清空或删除的库。
  /// - 旧源始终保留为迁移备份；复制成功与失败均不清理旧位置。
  ///
  /// 由 [DataMigrationService] 在预热阶段及启动阶段调用
  Future<void> migrateFromOldLocation(String newPath) async {
    if (studioSandboxRoot() != null) return;
    final normalizedNewPath = p.normalize(p.absolute(newPath));
    if (await _shouldSkipLegacyMigrationForCustomPath(normalizedNewPath)) {
      AppLogger.d('非默认自定义 Hive 目录跳过历史旧路径迁移，避免混入无关旧库: $newPath', 'HiveStorage');
      return;
    }
    final lockKey = _normalizeKey(normalizedNewPath);
    await _runSerialized<void>(
      lockKey,
      () => _migrateFromOldLocationSerialized(newPath, normalizedNewPath),
    );
  }

  /// 非默认自定义 Hive 目录（已初始化/已加载位置指针或指针文件明确指向自定义路径）
  /// 绝不执行历史旧路径迁移，避免向独立自定义库混入无关旧 box；
  /// 默认目录及无指针隔离直调场景保持兼容。
  Future<bool> _shouldSkipLegacyMigrationForCustomPath(
    String normalizedNewPath,
  ) async {
    final appSupportDir = await getApplicationSupportDirectory();
    final defaultPath = p.join(appSupportDir.path, _defaultSubDir);
    if (_pathsEqual(normalizedNewPath, defaultPath)) {
      return false;
    }
    if (_initialized || _locationLoaded) {
      return true;
    }
    final locationFile = File(
      p.join(appSupportDir.path, locationConfigFileName),
    );
    final configuredCustom = _readCustomPathSync(locationFile);
    if (configuredCustom != null &&
        _pathsEqual(normalizedNewPath, configuredCustom)) {
      return true;
    }
    return false;
  }

  Future<T> _runSerialized<T>(String key, Future<T> Function() action) {
    final previous = _inFlightMigrations[key] ?? Future<void>.value();
    final current = previous.catchError((Object _) {}).then((_) => action());
    final tracked = current.then<void>((_) {}, onError: (Object _) {});
    _inFlightMigrations[key] = tracked;
    return current.whenComplete(() {
      if (identical(_inFlightMigrations[key], tracked)) {
        _inFlightMigrations.remove(key);
      }
    });
  }

  Future<T> _withFileMigrationLock<T>(
    String dirPath,
    Future<T> Function() action,
  ) async {
    final lockFile = File(p.join(dirPath, _migrationLockFileName));
    final lockRaf = await lockFile.open(mode: FileMode.append);
    try {
      await lockRaf.lock(FileLock.blockingExclusive);
      return await action();
    } finally {
      try {
        await lockRaf.unlock();
      } catch (_) {
        // 关闭句柄同样会释放文件锁
      }
      await lockRaf.close();
    }
  }

  Future<T> _withDirectoryMigrationLock<T>(
    String dirPath,
    Future<T> Function() action,
  ) {
    final lockKey = _normalizeKey(p.normalize(p.absolute(dirPath)));
    return _runSerialized<T>(
      lockKey,
      () => _withFileMigrationLock<T>(dirPath, action),
    );
  }

  Future<void> _migrateFromOldLocationSerialized(
    String newPath,
    String normalizedNewPath,
  ) async {
    try {
      // 快速幂等检查：已完成迁移则跳过旧目录扫描
      final existingMarker = await _readMigrationMarker(newPath);
      if (existingMarker?.completed == true) {
        AppLogger.d('Hive 旧路径迁移已完成，跳过重复扫描: $newPath', 'HiveStorage');
        return;
      }

      final filesToMigrate = await _discoverLegacyFiles(normalizedNewPath);
      if (filesToMigrate.isEmpty) {
        AppLogger.d('没有发现需要迁移的旧 Hive 文件', 'HiveStorage');
        return;
      }

      AppLogger.i('发现 ${filesToMigrate.length} 个旧 Hive 文件候选', 'HiveStorage');

      // 确保新目录存在
      final dirReady = await FileSystemUtils.ensureDirectory(
        newPath,
        logTag: 'HiveStorage',
      );
      if (!dirReady) {
        return;
      }

      // 跨进程互斥锁，避免多实例并发启动竞态
      await _withFileMigrationLock<void>(
        newPath,
        () => _migrateLocked(newPath, filesToMigrate),
      );

      // 旧源保留为迁移备份；复制成功与失败均不清理旧位置。
    } catch (e, stackTrace) {
      AppLogger.e('迁移过程出错: $e', 'HiveStorage', stackTrace);
    }
  }

  Future<Map<String, File>> _discoverLegacyFiles(
    String normalizedNewPath,
  ) async {
    final appDir = await getApplicationDocumentsDirectory();
    final appSupportDir = await getLegacyApplicationSupportDirectory();

    // 检查所有可能的旧位置
    // getApplicationSupportDirectory() 返回 %APPDATA%/com.example/nai_launcher/
    // 需要两次 p.dirname 才能到达 %APPDATA% 目录
    final appDataDir = p.dirname(p.dirname(appSupportDir.path));
    final oldLocations = [
      // 位置 1: Documents 根目录（最早版本）
      appDir.path,
      // 位置 2: Documents/NAI_Launcher/hive/（中间版本）
      p.join(appDir.path, 'NAI_Launcher', _defaultSubDir),
      // 位置 3: %APPDATA%/NAI_Launcher/hive/（beta2.1版本）
      p.join(appDataDir, 'NAI_Launcher', _defaultSubDir),
    ];

    final primaryFiles = <String, File>{}; // 按规范化 .hive 文件名去重，保留最新非空旧源
    final compactedFiles = <String, File>{}; // 仅在所有旧位置均无非空 .hive 时兜底

    for (final oldLocation in oldLocations) {
      final normalizedOld = p.normalize(p.absolute(oldLocation));
      if (p.equals(normalizedOld, normalizedNewPath)) {
        continue; // 跳过新位置本身
      }

      final oldFiles = await _findOldHiveFiles(oldLocation);
      for (final oldFile in oldFiles) {
        final newStat = oldFile.statSync();
        if (newStat.type != FileSystemEntityType.file || newStat.size <= 0) {
          continue; // 跳过空文件，避免空旧源遮蔽其他旧位置的有效数据
        }

        final fileName = p.basename(oldFile.path);
        final key = _normalizeKey(fileName);
        final targetMap = p.extension(fileName).toLowerCase() == '.hivec'
            ? compactedFiles
            : primaryFiles;
        final existingFile = targetMap[key];
        if (existingFile != null) {
          final existingStat = existingFile.statSync();
          final isNewer = newStat.modified.isAfter(existingStat.modified);
          final isSameTimeLarger =
              newStat.modified.isAtSameMomentAs(existingStat.modified) &&
              newStat.size > existingStat.size;
          if (isNewer || isSameTimeLarger) {
            targetMap[key] = oldFile;
            AppLogger.d('发现更新的旧源: $fileName ($oldLocation)', 'HiveStorage');
          }
        } else {
          targetMap[key] = oldFile;
        }
      }
    }

    final primaryBoxKeys = <String>{
      for (final file in primaryFiles.values)
        _normalizeKey(p.basenameWithoutExtension(p.basename(file.path))),
    };
    final filesToMigrate = <String, File>{...primaryFiles};
    for (final entry in compactedFiles.entries) {
      final boxKey = _normalizeKey(
        p.basenameWithoutExtension(p.basename(entry.value.path)),
      );
      if (!primaryBoxKeys.contains(boxKey)) {
        filesToMigrate[entry.key] = entry.value;
      }
    }

    return filesToMigrate;
  }

  Future<void> _migrateLocked(
    String newPath,
    Map<String, File> filesToMigrate,
  ) async {
    // 持锁后再次读取标记，处理等待锁期间其他实例已完成迁移的竞态
    final marker = await _readMigrationMarker(newPath);
    if (marker?.completed == true) {
      AppLogger.d('持锁复核：Hive 旧路径迁移已完成，跳过: $newPath', 'HiveStorage');
      return;
    }

    final handledFiles = <String, Map<String, dynamic>>{
      if (marker != null) ...marker.files,
    };

    var migratedCount = 0;
    var hadFailure = false;
    var deferredOpenBox = false;

    for (final entry in filesToMigrate.entries) {
      final normalizedKey = entry.key;
      final oldFile = entry.value;
      final fileName = p.basename(oldFile.path);
      final isCompactedSource = p.extension(fileName).toLowerCase() == '.hivec';
      final boxName = p.basenameWithoutExtension(fileName);
      final primaryFileName = '$boxName.hive';
      final primaryKey = _normalizeKey(primaryFileName);
      final newFile = File(p.join(newPath, primaryFileName));
      final compactedFile = File(p.join(newPath, '$boxName.hivec'));

      if (handledFiles.containsKey(normalizedKey) ||
          (isCompactedSource && handledFiles.containsKey(primaryKey))) {
        AppLogger.d('旧 Hive 文件已处理，跳过: $fileName', 'HiveStorage');
        continue;
      }

      // 现用库只要非空（含任意已写入或已删除帧），绝不让旧源自动覆盖。
      // Hive 新建未写入的纯占位文件恒为 0 字节。
      if (_hasExistingData(newFile)) {
        AppLogger.i(
          '新位置已存在非空现用 Hive 文件 ($fileName)，保留现用数据并跳过迁移',
          'HiveStorage',
        );
        handledFiles[normalizedKey] = _handledEntry(
          status: 'kept_existing',
          fileName: fileName,
        );
        continue;
      }

      if (_hasExistingData(compactedFile)) {
        AppLogger.i(
          '新位置已存在非空压缩恢复文件 ($boxName.hivec)，保留现用数据并跳过迁移',
          'HiveStorage',
        );
        handledFiles[normalizedKey] = _handledEntry(
          status: 'kept_existing_compacted',
          fileName: fileName,
        );
        continue;
      }

      if (Hive.isBoxOpen(boxName)) {
        AppLogger.w('Hive box "$boxName" 当前处于打开状态，暂缓迁移以避免并发损坏', 'HiveStorage');
        deferredOpenBox = true;
        continue;
      }

      final oldStat = oldFile.statSync();
      if (oldStat.type != FileSystemEntityType.file || oldStat.size <= 0) {
        continue;
      }

      final staging = await Directory(newPath).createTemp('.hive-migration-');
      try {
        final sourceHash = await fileSha256(oldFile);
        final staged = await oldFile.copy(p.join(staging.path, fileName));
        if (await fileSha256(staged) != sourceHash) {
          throw FileSystemException(
            'Hive migration copy verification failed',
            oldFile.path,
          );
        }

        // 发布前复核：防止复制期间外部写入现用库或打开 box 造成竞态覆盖
        if (_hasExistingData(newFile) || _hasExistingData(compactedFile)) {
          AppLogger.w('迁移发布前检测到现用 Hive 数据，保留现用文件: $fileName', 'HiveStorage');
          handledFiles[normalizedKey] = _handledEntry(
            status: 'kept_existing',
            fileName: fileName,
          );
          continue;
        }
        if (Hive.isBoxOpen(boxName)) {
          AppLogger.w('迁移发布前检测到 Hive box "$boxName" 已打开，暂缓覆盖', 'HiveStorage');
          deferredOpenBox = true;
          continue;
        }

        // If the target already contains a 0-byte primary placeholder, restore
        // a legacy-only .hivec into the .hive path so Hive will not discard the
        // compacted recovery file when opening the box.
        final primaryExists =
            newFile.statSync().type != FileSystemEntityType.notFound;
        final destinationFile = isCompactedSource && primaryExists
            ? newFile
            : File(p.join(newPath, fileName));
        final destinationName = p.basename(destinationFile.path);
        await staged.rename(destinationFile.path);
        migratedCount++;
        handledFiles[normalizedKey] = _handledEntry(
          status: 'migrated',
          fileName: destinationName,
        );
        if (isCompactedSource && destinationName != fileName) {
          handledFiles[primaryKey] = _handledEntry(
            status: 'migrated',
            fileName: destinationName,
          );
        }
        AppLogger.i('已迁移: $fileName -> $destinationName', 'HiveStorage');
      } catch (e) {
        hadFailure = true;
        AppLogger.e('迁移失败 $fileName: $e', 'HiveStorage');
      } finally {
        if (await staging.exists()) {
          await staging.delete(recursive: true);
        }
      }
    }

    if (migratedCount > 0) {
      AppLogger.i('Hive 数据迁移完成: $migratedCount 个文件', 'HiveStorage');
    }

    final allCompleted = !hadFailure && !deferredOpenBox;
    if (allCompleted || handledFiles.isNotEmpty) {
      await _writeMigrationMarker(
        newPath,
        completed: allCompleted,
        files: handledFiles,
      );
    }
  }

  bool _hasExistingData(File file) {
    final stat = file.statSync();
    if (stat.type == FileSystemEntityType.notFound) {
      return false;
    }
    if (stat.type != FileSystemEntityType.file) {
      return true;
    }
    return stat.size > 0;
  }

  Map<String, dynamic> _handledEntry({
    required String status,
    required String fileName,
  }) => {
    'status': status,
    'fileName': fileName,
    'updatedAt': DateTime.now().toUtc().toIso8601String(),
  };

  Future<_HiveMigrationMarker?> _readMigrationMarker(String newPath) async {
    final markerFile = File(p.join(newPath, migrationMarkerFileName));
    if (!await markerFile.exists()) {
      return null;
    }
    try {
      final raw = await markerFile.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic> || decoded['schema'] != 1) {
        return null;
      }
      final completed = decoded['completed'] == true;
      final rawFiles = decoded['files'];
      final files = <String, Map<String, dynamic>>{};
      if (rawFiles is Map) {
        for (final entry in rawFiles.entries) {
          final key = entry.key;
          final value = entry.value;
          if (key is String && value is Map) {
            files[_normalizeKey(key)] = Map<String, dynamic>.from(value);
          }
        }
      }
      return _HiveMigrationMarker(completed: completed, files: files);
    } catch (e) {
      AppLogger.w('读取 Hive 迁移标记失败，将按保守模式继续: $e', 'HiveStorage');
      return null;
    }
  }

  Future<void> _writeMigrationMarker(
    String newPath, {
    required bool completed,
    required Map<String, Map<String, dynamic>> files,
  }) async {
    final markerPath = p.join(newPath, migrationMarkerFileName);
    final tempPath = p.join(
      newPath,
      '.hive-legacy-migration-${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    final tempFile = File(tempPath);
    final payload = jsonEncode({
      'schema': 1,
      'completed': completed,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
      'files': files,
    });
    try {
      await tempFile.writeAsString(payload, flush: true);
      await tempFile.rename(markerPath);
    } catch (e) {
      AppLogger.w('写入 Hive 迁移标记失败: $e', 'HiveStorage');
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {
        // 清理临时文件失败不影响已完成的迁移结果
      }
    }
  }

  String _normalizeKey(String value) =>
      Platform.isWindows ? value.toLowerCase() : value;

  bool _isHiveFileName(String fileName) {
    final ext = p.extension(fileName).toLowerCase();
    return (ext == '.hive' || ext == '.hivec') &&
        p.basenameWithoutExtension(fileName).isNotEmpty;
  }

  /// 查找旧位置的 Hive 文件
  ///
  /// 返回指定目录下的所有 .hive / .hivec 文件
  Future<List<File>> _findOldHiveFiles(String appDirPath) async {
    final files = <File>[];

    try {
      final dir = Directory(appDirPath);
      if (!await dir.exists()) {
        return files;
      }

      await for (final entity in dir.list()) {
        if (entity is File && _isHiveFileName(p.basename(entity.path))) {
          files.add(entity);
        }
      }
    } catch (e) {
      AppLogger.e('查找旧 Hive 文件失败: $e', 'HiveStorage');
    }

    return files;
  }

  /// 获取用于显示的存储路径
  String getDisplayPath() {
    final customPath = getCustomPath();
    if (customPath != null && customPath.isNotEmpty) {
      return customPath;
    }
    return '默认 (./user-data/hive/)';
  }

  /// 检查是否使用了自定义路径
  bool get hasCustomPath {
    final customPath = getCustomPath();
    return customPath != null && customPath.isNotEmpty;
  }

  /// 重置为默认路径（运行期维持当前已打开目录，重启后生效）
  Future<void> resetToDefault() => setCustomPath(null);

  /// 清除缓存（重启或隔离测试前重置内存态）
  void clearCache() {
    _cachedPath = null;
    _activeHivePath = null;
    _configuredCustomPath = null;
    _locationLoaded = false;
    _locationFilePath = null;
    _lastFallbackError = null;
    _initialized = false;
  }
}

class _SourceUnavailableException implements Exception {
  const _SourceUnavailableException(this.sourcePath);

  final String sourcePath;

  @override
  String toString() =>
      'Source Hive storage directory is unavailable: $sourcePath';
}

class _InterruptedSwitchException implements Exception {
  const _InterruptedSwitchException(this.targetPath);

  final String targetPath;

  @override
  String toString() =>
      'Interrupted Hive directory switch detected in: $targetPath';
}

class _HiveLocationConfig {
  const _HiveLocationConfig({
    this.customPath,
    this.sourcePath,
    this.isPending = false,
  });

  final String? customPath;
  final String? sourcePath;
  final bool isPending;
}

class _HiveMigrationMarker {
  const _HiveMigrationMarker({required this.completed, required this.files});

  final bool completed;
  final Map<String, Map<String, dynamic>> files;
}
