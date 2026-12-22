import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/utils/app_logger.dart';
import '../models/text_studio/text_studio_models.dart';
import '../models/writing_studio/writing_studio_models.dart';
import 'sillytavern_interop_service.dart';
import 'writing_studio_service.dart' show writingPromptWithFiles;
part 'text_story_archive.dart';

/// 本地文本工作区快照。
class TextStudioSnapshot {
  const TextStudioSnapshot({
    required this.stories,
    required this.lorebooks,
    required this.readingPrefs,
    this.folders = const [],
    this.codexFolders = const [],
    this.lorebookGroups = const [],
    this.generalAssets = TextGeneralAssetPool.empty,
    this.personas = const [],
    this.regexRules = const [],
    this.directorMacros = TextDirectorMacro.defaults,
    this.customPresets = const [],
    this.customScenarios = const [],
    this.lastActiveStoryId,
    this.failedStores = const {},
  });

  final List<TextStory> stories;
  final List<TextStoryFolder> folders;
  final List<TextCodexFolder> codexFolders;
  final List<TextLorebookEntry> lorebooks;
  final List<TextLorebookGroup> lorebookGroups;
  final TextGeneralAssetPool generalAssets;
  final List<TextPersona> personas;
  final List<TextRegexRule> regexRules;
  final List<TextDirectorMacro> directorMacros;
  final TextReadingPrefs readingPrefs;
  final List<TextSamplingPreset> customPresets;
  final List<TextScenarioTemplate> customScenarios;
  final String? lastActiveStoryId;

  /// 本次读取因文件缺失（热重载期）或 JSON 损坏/半写入而跳过覆盖的存储槽名称。
  final Set<String> failedStores;
}

/// 文本工作区本地存储服务。
///
/// 独立存于 `<applicationSupportDirectory>/text_studio/`，采用临时文件原子写入，
/// 不触碰图库 `danbooru.db` 或官网云端数据。
class TextStudioStorageService {
  TextStudioStorageService({Future<Directory> Function()? rootDirProvider})
    : _rootDirProvider = rootDirProvider;

  static const Set<String> watchedJsonFiles = {
    'stories.json',
    'story_folders.json',
    'codex_folders.json',
    'lorebooks.json',
    'lorebook_groups.json',
    'general_assets.json',
    'personas.json',
    'regex_rules.json',
    'director_macros.json',
    'prefs.json',
    'presets.json',
    'scenarios.json',
  };

  final Future<Directory> Function()? _rootDirProvider;
  Future<void> _writeQueue = Future.value();
  final _writeRevisions = <String, int>{};
  final _beforeReadFailure = <String, String>{};
  final Map<String, String> _knownJsonHashes = {};
  Set<String> _unreadable = {};
  final _failedWrites = <String, ({Object Function() encode, String base})>{};
  int _pending = 0;
  final saveStatus = ValueNotifier((saving: false, failed: ''));

  String get unreadableFiles => _unreadable.join(', ');

  void _publishStatus() {
    saveStatus.value = (
      saving: _pending > 0,
      failed: {..._unreadable, ..._failedWrites.keys}.join(', '),
    );
  }

  /// 等待队列中的异步持久化写盘完成。
  Future<void> flush() => _writeQueue;

  Future<String> _hashFileIfPresent(File file) async {
    try {
      if (!await file.exists()) return '';
      final bytes = await file.readAsBytes();
      return sha256.convert(bytes).toString();
    } catch (_) {
      return '';
    }
  }

  /// 检查 `text_studio/` 下的任一核心 JSON 档案是否在磁盘上被外部进程（如外部 Agent 或同步工具）改动。
  /// 与 Studio 自身最近一次读写记录的 SHA-256 哈希比对，彻底避免自身落盘触发自回环重载。
  Future<bool> hasExternalJsonChanges() async {
    await flush();
    final dir = await _resolveDir();
    for (final name in watchedJsonFiles) {
      final currentHash = await _hashFileIfPresent(
        File(p.join(dir.path, name)),
      );
      final known = _knownJsonHashes[name] ?? '';
      if (currentHash != known) {
        return true;
      }
    }
    return false;
  }

  /// 递归监听 `text_studio/` 根目录文件变更（用于外部 Agent 编辑 JSON 或替换 PNG/音频时即时热更新）。
  Future<Stream<FileSystemEvent>> watchRootDirectory() async {
    final dir = await _resolveDir();
    return dir.watch(recursive: true);
  }

  static String sanitizeId(String rawId) =>
      rawId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');

  /// 解析文本工坊根目录绝对路径（供 UI 同步解析本地舞台素材图片）。
  Future<String> resolveRootDirPath() async => (await _resolveDir()).path;

  Future<Directory> _resolveDir() async {
    final base = _rootDirProvider != null
        ? await _rootDirProvider()
        : await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'text_studio'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _file(String name) async {
    final dir = await _resolveDir();
    return File(p.join(dir.path, name));
  }

  /// 不解码、不覆盖，保留修复前的原始字节。
  Future<Directory> backupUnreadableFiles() async {
    final files = _unreadable;
    final root = await _resolveDir();
    final backup = await root.createTemp('recovery-');
    for (final name in files) {
      final file = File(p.join(root.path, name));
      if (await file.exists()) await file.copy(p.join(backup.path, name));
    }
    return backup;
  }

  /// 每个分库只重试最后一次失败的快照。外部文件已变时保留两边的内容。
  Future<void> retryFailedWrites() async {
    await flush();
    for (final entry in _failedWrites.entries.toList()) {
      final name = entry.key;
      if (_unreadable.contains(name)) continue;
      final hash = await _hashFileIfPresent(await _file(name));
      if (hash != entry.value.base || _failedWrites[name] != entry.value) {
        continue;
      }
      await _enqueueWrite(name, entry.value.encode);
    }
    await flush();
  }

  Future<void> _queueWrite(Future<void> Function() write) {
    _pending++;
    _publishStatus();
    final next = _writeQueue.then((_) => write());
    _writeQueue = next
        .then<void>(
          (_) {},
          onError: (Object error, StackTrace stack) {
            AppLogger.e('TextStudio storage write error', error, stack);
          },
        )
        .whenComplete(() {
          _pending--;
          _publishStatus();
        });
    return next;
  }

  Future<void> _enqueueWrite(String name, Object Function() encode) {
    _writeRevisions[name] = (_writeRevisions[name] ?? 0) + 1;
    return _queueWrite(() async {
      final dirty = _failedWrites[name];
      if (_unreadable.contains(name)) {
        final base = dirty?.base ?? _beforeReadFailure[name];
        if (base != null) {
          _failedWrites[name] = (encode: encode, base: base);
        }
        throw FileSystemException('Cannot overwrite an unreadable store', name);
      }
      final base = dirty?.base ?? _knownJsonHashes[name] ?? '';
      try {
        if (dirty != null &&
            await _hashFileIfPresent(await _file(name)) != base) {
          throw FileSystemException('File changed since failed save', name);
        }
        await _writeJsonAtomic(name, encode());
        _failedWrites.remove(name);
      } catch (_) {
        _failedWrites[name] = (encode: encode, base: base);
        rethrow;
      }
    });
  }

  Future<void> _writeJsonAtomic(String fileName, Object data) async {
    final target = await _file(fileName);
    final tmp = File('${target.path}.tmp');
    final encoded = const JsonEncoder.withIndent('  ').convert(data);
    final bytes = utf8.encode(encoded);
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(target.path);
    _knownJsonHashes[fileName] = sha256.convert(bytes).toString();
  }

  Future<Directory> resolveStoryWorkspaceDir(String storyId) async {
    final base = await _resolveDir();
    final safeId = storyId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final dir = Directory(p.join(base.path, 'stories', safeId, 'workspace'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  // The transcript retains a content ID only. The same player action can be
  // retried after a restart without asking the user to pick the files again.
  Future<File> _inputFile(String storyId, String id) async {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(id)) {
      throw const FormatException('Invalid input file ID');
    }
    final base = (await resolveStorySessionsDir(storyId)).parent;
    return File(p.join(base.path, 'inputs', '$id.json'));
  }

  Future<void> copyTurnFiles(
    String source,
    String target,
    List<TextStoryBlock> blocks,
  ) async {
    final ids = blocks
        .map((block) => block.attachmentId)
        .whereType<String>()
        .toSet();
    for (final id in ids) {
      final file = await _inputFile(source, id);
      if (!await file.exists()) continue;
      final copy = await _inputFile(target, id);
      await copy.parent.create(recursive: true);
      await file.copy(copy.path);
    }
  }

  Future<String> saveTurnFiles(
    String storyId,
    List<WritingAttachment> files,
  ) async {
    final prompt = writingPromptWithFiles('', files);
    final bytes = utf8.encode(
      jsonEncode({'text': prompt.text, 'images': prompt.images}),
    );
    final id = sha256.convert(bytes).toString();
    final target = await _inputFile(storyId, id);
    await target.parent.create(recursive: true);
    await target.writeAsBytes(bytes, flush: true);
    return id;
  }

  Future<({String text, List<Map<String, dynamic>>? images})> turnPrompt(
    TextStory story,
    String message,
  ) async {
    final user = story.blocks.lastOrNull;
    final id = user != null && user.source.isUserMessage
        ? user.attachmentId
        : null;
    if (id == null) return (text: message, images: null);
    final file = await _inputFile(story.id, id);
    final saved = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    return (
      text: (saved['text'] as String) + message,
      images: (saved['images'] as List?)?.cast<Map<String, dynamic>>(),
    );
  }

  Future<Directory> resolveStorySessionsDir(String storyId) async {
    final base = await _resolveDir();
    final safeId = storyId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final dir = Directory(p.join(base.path, 'stories', safeId, 'sessions'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 每个故事专属的本地自定义音频目录（`.mp3 / .ogg / .wav`，供 `custom:*` 声场/音效调用）。
  Future<Directory> resolveStoryAudioDir(String storyId) async {
    final base = await _resolveDir();
    final safeId = storyId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final dir = Directory(p.join(base.path, 'stories', safeId, 'audio'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 将用户选择的本地音频文件复制到指定故事的专属音频目录，返回落盘文件名。
  Future<String> copyStoryCustomAudioFile(
    String storyId,
    String sourceFilePath, {
    required String slugId,
  }) async {
    final src = File(sourceFilePath);
    if (!await src.exists()) {
      throw FileSystemException('Audio file not found', sourceFilePath);
    }
    final dir = await resolveStoryAudioDir(storyId);
    final ext = p.extension(sourceFilePath).toLowerCase();
    final safeExt =
        const {'.mp3', '.ogg', '.wav', '.flac', '.m4a'}.contains(ext)
        ? ext
        : '.ogg';
    final fileName = '$slugId$safeExt';
    final target = File(p.join(dir.path, fileName));
    await src.copy(target.path);
    return fileName;
  }

  Future<void> deleteStoryCustomAudioFile(
    String storyId,
    String fileName,
  ) async {
    if (fileName.trim().isEmpty) return;
    final dir = await resolveStoryAudioDir(storyId);
    final target = File(p.join(dir.path, p.basename(fileName)));
    if (await target.exists()) {
      try {
        await target.delete();
      } catch (_) {}
    }
  }

  /// 每个故事专属的视觉舞台素材目录（`stories/<safeId>/stage_assets/`）。
  Future<Directory> resolveStoryStageAssetsDir(String storyId) async {
    final base = await _resolveDir();
    final safeId = sanitizeId(storyId);
    final dir = Directory(p.join(base.path, 'stories', safeId, 'stage_assets'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 剧本模板专属的视觉舞台素材目录（`scenarios/<safeId>/stage_assets/`），与原故事解耦。
  Future<Directory> resolveScenarioStageAssetsDir(String scenarioId) async {
    final base = await _resolveDir();
    final safeId = sanitizeId(scenarioId);
    final dir = Directory(
      p.join(base.path, 'scenarios', safeId, 'stage_assets'),
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 导入舞台 PNG/WebP/JPG 资产至故事专属目录：
  /// - 非分层单图立绘/道具自动裁切外围透明死边（分层立绘与背景严格保留原始画布坐标系，绝不裁偏）；
  /// - 超大尺寸等比压缩至安全上限（立绘 `<= 2048px`，背景 `<= 2560px`），避免爆显存。
  Future<String> importStoryStageImage(
    String storyId,
    String sourceFilePath, {
    required String slugId,
    required bool trimTransparent,
    int maxEdgePx = 2048,
    bool isBackdrop = false,
  }) async {
    final src = File(sourceFilePath);
    if (!await src.exists()) {
      throw FileSystemException('Stage image not found', sourceFilePath);
    }
    final rawBytes = await src.readAsBytes();
    final processed = await Isolate.run(
      () => _processStageImageBytes(
        rawBytes,
        trimTransparent: trimTransparent,
        maxEdgePx: maxEdgePx,
        isBackdrop: isBackdrop,
      ),
    );
    final dir = await resolveStoryStageAssetsDir(storyId);
    final safeSlug = sanitizeId(slugId);
    final fileName = '$safeSlug${processed.ext}';
    final target = File(p.join(dir.path, fileName));
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(processed.bytes, flush: true);
    if (await target.exists()) {
      try {
        await target.delete();
      } catch (_) {}
    }
    await tmp.rename(target.path);
    return fileName;
  }

  Future<void> deleteStoryStageAssetFile(
    String storyId,
    String fileName,
  ) async {
    if (fileName.trim().isEmpty) return;
    final dir = await resolveStoryStageAssetsDir(storyId);
    final target = File(p.join(dir.path, p.basename(fileName)));
    if (await target.exists()) {
      try {
        await target.delete();
      } catch (_) {}
    }
  }

  /// 全局角色与实体库专属本地资产目录（`personas/<safeId>/`，跨故事零拷贝共享头像与立绘差分）。
  Future<Directory> resolvePersonaAssetsDir(String personaId) async {
    final base = await _resolveDir();
    final safeId = sanitizeId(personaId);
    final dir = Directory(p.join(base.path, 'personas', safeId));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 导入自定义 PNG/WebP/JPG 头像至全局角色目录（保留透明通道，限边 `<= 512px`，不裁死边以保留构图留白）。
  Future<String> importPersonaAvatar(
    String personaId,
    String sourceFilePath, {
    required String slugId,
  }) async {
    return importPersonaStageImage(
      personaId,
      sourceFilePath,
      slugId: slugId,
      trimTransparent: false,
      maxEdgePx: 512,
    );
  }

  /// 导入全局角色/实体的演出立绘差分或头身分离图层至 `personas/<safeId>/`。
  Future<String> importPersonaStageImage(
    String personaId,
    String sourceFilePath, {
    required String slugId,
    required bool trimTransparent,
    int maxEdgePx = 2048,
  }) async {
    final src = File(sourceFilePath);
    if (!await src.exists()) {
      throw FileSystemException('Character image not found', sourceFilePath);
    }
    final rawBytes = await src.readAsBytes();
    final processed = await Isolate.run(
      () => _processStageImageBytes(
        rawBytes,
        trimTransparent: trimTransparent,
        maxEdgePx: maxEdgePx,
        isBackdrop: false,
      ),
    );
    final dir = await resolvePersonaAssetsDir(personaId);
    final safeSlug = sanitizeId(slugId);
    final fileName = '$safeSlug${processed.ext}';
    final target = File(p.join(dir.path, fileName));
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(processed.bytes, flush: true);
    if (await target.exists()) {
      try {
        await target.delete();
      } catch (_) {}
    }
    await tmp.rename(target.path);
    return fileName;
  }

  Future<void> deletePersonaAssetFile(String personaId, String fileName) async {
    if (fileName.trim().isEmpty) return;
    final dir = await resolvePersonaAssetsDir(personaId);
    final target = File(p.join(dir.path, p.basename(fileName)));
    if (await target.exists()) {
      try {
        await target.delete();
      } on FileSystemException {
        // The source may already have been removed outside the launcher.
      }
    }
  }

  Future<void> deletePersonaAssetsDir(String personaId) async {
    final base = await _resolveDir();
    final dir = Directory(p.join(base.path, 'personas', sanitizeId(personaId)));
    if (await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// 共享世界观组专属视觉背景目录（`worlds/<safeGroupId>/stage_assets/`）。
  Future<Directory> resolveWorldStageAssetsDir(String groupId) async {
    final base = await _resolveDir();
    final dir = Directory(
      p.join(base.path, 'worlds', sanitizeId(groupId), 'stage_assets'),
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 共享世界观组专属音频目录（`worlds/<safeGroupId>/audio/`）。
  Future<Directory> resolveWorldAudioDir(String groupId) async {
    final base = await _resolveDir();
    final dir = Directory(
      p.join(base.path, 'worlds', sanitizeId(groupId), 'audio'),
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 全局「通用素材库」场景背景目录（`general/stage_assets/`）。
  Future<Directory> resolveGeneralStageAssetsDir() async {
    final base = await _resolveDir();
    final dir = Directory(p.join(base.path, 'general', 'stage_assets'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 全局「通用素材库」音乐音频目录（`general/audio/`）。
  Future<Directory> resolveGeneralAudioDir() async {
    final base = await _resolveDir();
    final dir = Directory(p.join(base.path, 'general', 'audio'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<String> _importBackdropToDir(
    Directory dir,
    String sourceFilePath, {
    required String slugId,
    int maxEdgePx = 2560,
  }) async {
    final src = File(sourceFilePath);
    if (!await src.exists()) {
      throw FileSystemException('Backdrop image not found', sourceFilePath);
    }
    final rawBytes = await src.readAsBytes();
    final processed = await Isolate.run(
      () => _processStageImageBytes(
        rawBytes,
        trimTransparent: false,
        maxEdgePx: maxEdgePx,
        isBackdrop: true,
      ),
    );
    final safeSlug = sanitizeId(slugId);
    final fileName = '$safeSlug${processed.ext}';
    final target = File(p.join(dir.path, fileName));
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(processed.bytes, flush: true);
    if (await target.exists()) {
      try {
        await target.delete();
      } catch (_) {}
    }
    await tmp.rename(target.path);
    return fileName;
  }

  Future<String> _copyAudioToDir(
    Directory dir,
    String sourceFilePath, {
    required String slugId,
  }) async {
    final src = File(sourceFilePath);
    if (!await src.exists()) {
      throw FileSystemException('Audio file not found', sourceFilePath);
    }
    final ext = p.extension(sourceFilePath).toLowerCase();
    final safeExt =
        const {'.mp3', '.ogg', '.wav', '.flac', '.m4a'}.contains(ext)
        ? ext
        : '.ogg';
    final fileName = '${sanitizeId(slugId)}$safeExt';
    final target = File(p.join(dir.path, fileName));
    await src.copy(target.path);
    return fileName;
  }

  Future<String> importWorldBackdrop(
    String groupId,
    String sourceFilePath, {
    required String slugId,
  }) async {
    final dir = await resolveWorldStageAssetsDir(groupId);
    return _importBackdropToDir(dir, sourceFilePath, slugId: slugId);
  }

  Future<void> deleteWorldBackdropFile(String groupId, String fileName) async {
    if (fileName.trim().isEmpty) return;
    final dir = await resolveWorldStageAssetsDir(groupId);
    final target = File(p.join(dir.path, p.basename(fileName)));
    if (await target.exists()) {
      try {
        await target.delete();
      } catch (_) {}
    }
  }

  Future<String> copyWorldCustomAudioFile(
    String groupId,
    String sourceFilePath, {
    required String slugId,
  }) async {
    final dir = await resolveWorldAudioDir(groupId);
    return _copyAudioToDir(dir, sourceFilePath, slugId: slugId);
  }

  Future<void> deleteWorldCustomAudioFile(
    String groupId,
    String fileName,
  ) async {
    if (fileName.trim().isEmpty) return;
    final dir = await resolveWorldAudioDir(groupId);
    final target = File(p.join(dir.path, p.basename(fileName)));
    if (await target.exists()) {
      try {
        await target.delete();
      } catch (_) {}
    }
  }

  Future<void> deleteWorldGroupAssetsDir(String groupId) async {
    final base = await _resolveDir();
    final dir = Directory(p.join(base.path, 'worlds', sanitizeId(groupId)));
    if (await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<String> importGeneralBackdrop(
    String sourceFilePath, {
    required String slugId,
  }) async {
    final dir = await resolveGeneralStageAssetsDir();
    return _importBackdropToDir(dir, sourceFilePath, slugId: slugId);
  }

  Future<void> deleteGeneralBackdropFile(String fileName) async {
    if (fileName.trim().isEmpty) return;
    final dir = await resolveGeneralStageAssetsDir();
    final target = File(p.join(dir.path, p.basename(fileName)));
    if (await target.exists()) {
      try {
        await target.delete();
      } catch (_) {}
    }
  }

  Future<String> copyGeneralCustomAudioFile(
    String sourceFilePath, {
    required String slugId,
  }) async {
    final dir = await resolveGeneralAudioDir();
    return _copyAudioToDir(dir, sourceFilePath, slugId: slugId);
  }

  Future<void> deleteGeneralCustomAudioFile(String fileName) async {
    if (fileName.trim().isEmpty) return;
    final dir = await resolveGeneralAudioDir();
    final target = File(p.join(dir.path, p.basename(fileName)));
    if (await target.exists()) {
      try {
        await target.delete();
      } catch (_) {}
    }
  }

  /// 为平行分叉故事克隆全部视觉舞台素材与自定义音频，绝不共享或破坏原故事文件。
  Future<void> cloneStoryMediaForFork({
    required String sourceStoryId,
    required String targetStoryId,
  }) async {
    final base = await _resolveDir();
    final srcSafe = sanitizeId(sourceStoryId);
    final dstSafe = sanitizeId(targetStoryId);
    await _copyDirFiles(
      Directory(p.join(base.path, 'stories', srcSafe, 'stage_assets')),
      Directory(p.join(base.path, 'stories', dstSafe, 'stage_assets')),
    );
    await _copyDirFiles(
      Directory(p.join(base.path, 'stories', srcSafe, 'audio')),
      Directory(p.join(base.path, 'stories', dstSafe, 'audio')),
    );
  }

  Future<void> copyStoryStageAssetsToScenario({
    required String storyId,
    required String scenarioId,
  }) async {
    final base = await _resolveDir();
    final srcDir = Directory(
      p.join(base.path, 'stories', sanitizeId(storyId), 'stage_assets'),
    );
    if (!await srcDir.exists()) return;
    final dstDir = await resolveScenarioStageAssetsDir(scenarioId);
    await _copyDirFiles(srcDir, dstDir);
  }

  Future<void> copyScenarioStageAssetsToStory({
    required String scenarioId,
    required String storyId,
  }) async {
    final base = await _resolveDir();
    final srcDir = Directory(
      p.join(base.path, 'scenarios', sanitizeId(scenarioId), 'stage_assets'),
    );
    if (!await srcDir.exists()) return;
    final dstDir = await resolveStoryStageAssetsDir(storyId);
    await _copyDirFiles(srcDir, dstDir);
  }

  /// 删除自定义剧本时清理其专属舞台资产目录。
  Future<void> deleteScenarioStageAssetsDir(String scenarioId) async {
    final base = await _resolveDir();
    final dir = Directory(
      p.join(base.path, 'scenarios', sanitizeId(scenarioId)),
    );
    if (await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// 删除故事时级联清理其专属本地目录（`stage_assets` / `audio` / `sessions` / `workspace`）。
  Future<void> deleteStoryLocalDir(String storyId) async {
    final base = await _resolveDir();
    final dir = Directory(p.join(base.path, 'stories', sanitizeId(storyId)));
    if (await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (e, s) {
        AppLogger.w(
          'Failed to delete story local dir: $storyId',
          'TEXT_STUDIO',
        );
        AppLogger.d('$e\n$s');
      }
    }
  }

  Future<void> _copyDirFiles(Directory src, Directory dst) async {
    if (!await src.exists()) return;
    if (!await dst.exists()) {
      await dst.create(recursive: true);
    }
    await for (final entity in src.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (name.endsWith('.tmp')) continue;
      await entity.copy(p.join(dst.path, name));
    }
  }

  Future<TextStudioSnapshot> loadAll({
    bool allowSeedStarterStories = true,
  }) async {
    await flush();
    final dir = await _resolveDir();
    final failedStores = <String>{};
    final failedFiles = <String>{};
    final missing = <String>{};
    final revisions = Map.of(_writeRevisions);
    final hashes = <String, String>{};
    final slots = <String, String>{};

    Future<T> load<T>(
      String name,
      T fallback,
      T Function(dynamic) decode, {
      String? store,
    }) async {
      final fileName = '$name.json';
      slots[fileName] = store ?? name;
      final file = File(p.join(dir.path, fileName));
      try {
        if (!await file.exists()) {
          hashes[fileName] = '';
          missing.add(name);
          // A previously loaded store may be between two external renames.
          final expected =
              name == 'stories' ||
              (_knownJsonHashes[fileName] ?? '').isNotEmpty ||
              _unreadable.contains(fileName);
          if (allowSeedStarterStories || !expected) return fallback;
        } else {
          // 记录实际读到的字节，包括损坏的版本。恢复为上次好稿也能触发重载。
          final bytes = await file.readAsBytes();
          hashes[fileName] = sha256.convert(bytes).toString();
          return decode(jsonDecode(utf8.decode(bytes)));
        }
      } catch (e, stack) {
        AppLogger.e('Failed to parse text_studio/$name.json', e, stack);
      }
      failedFiles.add(fileName);
      failedStores.add(store ?? name);
      return fallback;
    }

    // 列表逐条解析。遇到非对象时整库保留，不能悄悄丢掉该项再覆盖原件。
    List<T> entries<T>(dynamic raw, T Function(Map<String, dynamic>) parse) =>
        (raw as List).cast<Map<String, dynamic>>().map(parse).toList();

    String? lastActiveId;
    var stories = await load<List<TextStory>>('stories', [], (raw) {
      final object = raw as Map<String, dynamic>;
      lastActiveId = object['lastActiveStoryId'] as String?;
      return entries(object['stories'], (item) {
        final story = TextStory.fromJson(item);
        final local = item['worldline'];
        return local == null
            ? story
            : story.copyWith(
                timeline: TextWorldline.fromJson(local as Map<String, dynamic>),
              );
      });
    });
    final folders = await load<List<TextStoryFolder>>(
      'story_folders',
      [],
      (raw) => entries(
        raw,
        TextStoryFolder.fromJson,
      ).where((f) => f.id.isNotEmpty && f.name.trim().isNotEmpty).toList(),
      store: 'folders',
    );
    folders.sort(
      (a, b) => a.order == b.order
          ? a.createdAt.compareTo(b.createdAt)
          : a.order.compareTo(b.order),
    );
    final codexFolders = await load<List<TextCodexFolder>>(
      'codex_folders',
      [],
      (raw) => entries(
        raw,
        TextCodexFolder.fromJson,
      ).where((f) => f.id.isNotEmpty && f.name.trim().isNotEmpty).toList(),
    );
    codexFolders.sort(
      (a, b) => a.order == b.order
          ? a.createdAt.compareTo(b.createdAt)
          : a.order.compareTo(b.order),
    );
    var lorebooks = await load<List<TextLorebookEntry>>(
      'lorebooks',
      [],
      (raw) => entries(raw, TextLorebookEntry.fromJson),
    );
    final lorebookGroups = await load<List<TextLorebookGroup>>(
      'lorebook_groups',
      [],
      (raw) => entries(
        raw,
        TextLorebookGroup.fromJson,
      ).where((g) => g.id.isNotEmpty && g.name.trim().isNotEmpty).toList(),
    );
    lorebookGroups.sort(
      (a, b) => a.order == b.order
          ? a.createdAt.compareTo(b.createdAt)
          : a.order.compareTo(b.order),
    );
    final generalAssets = await load(
      'general_assets',
      TextGeneralAssetPool.empty,
      (raw) => TextGeneralAssetPool.fromJson(raw as Map<String, dynamic>),
    );
    final readingPrefs = await load(
      'prefs',
      const TextReadingPrefs(),
      (raw) => TextReadingPrefs.fromJson(raw as Map<String, dynamic>),
    );
    final customPresets = await load<List<TextSamplingPreset>>(
      'presets',
      [],
      (raw) => entries(
        raw,
        TextSamplingPreset.fromJson,
      ).where((e) => e.id.isNotEmpty && e.name.trim().isNotEmpty).toList(),
    );
    var customScenarios = await load<List<TextScenarioTemplate>>(
      'scenarios',
      [],
      (raw) => entries(
        raw,
        TextScenarioTemplate.fromJson,
      ).where((e) => e.id.isNotEmpty && e.title.trim().isNotEmpty).toList(),
    );
    final personas = await load<List<TextPersona>>(
      'personas',
      [],
      (raw) => entries(
        raw is Map<String, dynamic> ? raw['personas'] : raw,
        TextPersona.fromJson,
      ).where((e) => e.id.isNotEmpty && e.name.trim().isNotEmpty).toList(),
    );
    final regexRules = await load<List<TextRegexRule>>(
      'regex_rules',
      [],
      (raw) => entries(
        raw,
        TextRegexRule.fromJson,
      ).where((e) => e.id.isNotEmpty && e.pattern.isNotEmpty).toList(),
    );
    final directorMacros = await load<List<TextDirectorMacro>>(
      'director_macros',
      List.of(TextDirectorMacro.defaults),
      (raw) => entries(
        raw,
        TextDirectorMacro.fromJson,
      ).where((e) => e.id.isNotEmpty && e.label.trim().isNotEmpty).toList(),
      store: 'macros',
    );

    // Never replace an unsaved edit with an older, readable disk snapshot.
    for (final entry in slots.entries) {
      final name = entry.key;
      if (_writeRevisions[name] != revisions[name]) {
        failedStores.add(entry.value);
        failedFiles.remove(name);
        if (_unreadable.contains(name)) failedFiles.add(name);
        continue;
      }
      // A user can still edit the last good snapshot during a failed reload.
      // Allow those writes to retry only against the exact original bytes.
      if (!failedFiles.contains(name)) {
        _beforeReadFailure.remove(name);
      } else if (!allowSeedStarterStories && !_unreadable.contains(name)) {
        _beforeReadFailure[name] = _knownJsonHashes[name] ?? '';
      }
      if (hashes.containsKey(name)) _knownJsonHashes[name] = hashes[name]!;
      if (_failedWrites.containsKey(name)) failedStores.add(entry.value);
    }
    _unreadable = failedFiles;
    _publishStatus();
    if (allowSeedStarterStories && missing.contains('scenarios')) {
      customScenarios = List.of(builtInScenarios);
      await saveCustomScenarios(customScenarios);
    }

    // 首次进入文本工作区时提供一组可直接开玩的本地示例故事与世界书（热重载期禁止回种）
    if (allowSeedStarterStories && missing.contains('stories')) {
      stories = buildDefaultStarterStories();
      lastActiveId = stories.first.id;
      await saveStories(stories, lastActiveStoryId: lastActiveId);
      if (missing.contains('lorebooks')) {
        lorebooks = buildDefaultStarterLorebooks();
        await saveLorebooks(lorebooks);
      }
    }

    // 兼容旧版初始存档：若内置《雾港钟楼》示例世界书词条落盘时未绑定 storyId，自动归位防止跨故事串台
    const clocktowerStarterLoreIds = {
      'lore_clocktower',
      'lore_linwu',
      'lore_silver_key',
      'lore_port_guild',
    };
    var migratedLore = false;
    lorebooks = [
      for (final entry in lorebooks)
        if (clocktowerStarterLoreIds.contains(entry.id) &&
            entry.isUnassigned) ...[
          () {
            migratedLore = true;
            return entry.copyWith(storyId: 'starter_adv_clocktower');
          }(),
        ] else
          entry,
    ];
    if (migratedLore && !failedStores.contains('lorebooks')) {
      await saveLorebooks(lorebooks);
    }

    return TextStudioSnapshot(
      stories: List.unmodifiable(stories),
      folders: List.unmodifiable(folders),
      codexFolders: List.unmodifiable(codexFolders),
      lorebooks: List.unmodifiable(lorebooks),
      lorebookGroups: List.unmodifiable(lorebookGroups),
      generalAssets: generalAssets,
      personas: List.unmodifiable(personas),
      regexRules: List.unmodifiable(regexRules),
      directorMacros: List.unmodifiable(directorMacros),
      readingPrefs: readingPrefs,
      customPresets: List.unmodifiable(customPresets),
      customScenarios: List.unmodifiable(customScenarios),
      lastActiveStoryId: lastActiveId,
      failedStores: Set.unmodifiable(failedStores),
    );
  }

  // A first reply or the first turn off a historical point is provisional.
  // Capture the committed view at enqueue time, before an async writer can
  // see a later turn. Unrelated stories and shared lore are still writable.
  WorldRestore? pendingWorldTurn;

  Future<void> saveStories(
    List<TextStory> stories, {
    String? lastActiveStoryId,
  }) {
    final previous = pendingWorldTurn?.story;
    final committed = previous == null
        ? stories
        : [for (final s in stories) s.id == previous.id ? previous : s];
    return _enqueueWrite(
      'stories.json',
      () => _storiesJson(committed, lastActiveStoryId),
    );
  }

  Map<String, dynamic> _storiesJson(List<TextStory> stories, String? active) =>
      {
        'version': 2,
        'lastActiveStoryId': active,
        'stories': [
          for (final s in stories)
            {
              ...s.toJson(),
              if (!s.timeline.isEmpty) 'worldline': s.timeline.toJson(),
            },
        ],
      };

  /// A failed open/delete must never be retried as independent file writes.
  /// Stage every store first. Publish the index last, then allow media cleanup.
  Future<void> commitStoryChange({
    required List<TextStory> stories,
    required String? active,
    required bool Function() isCurrent,
    List<TextLorebookEntry>? lore,
    List<TextRegexRule>? rules,
  }) => _queueWrite(() async {
    final data = {
      if (lore != null) 'lorebooks.json': lore.map((e) => e.toJson()).toList(),
      if (rules != null)
        'regex_rules.json': rules.map((e) => e.toJson()).toList(),
      'stories.json': _storiesJson(stories, active),
    };
    final files = <String, File>{};
    final previous = <String, Uint8List?>{};
    final hashes = <String, String>{};
    final installed = <String>[];
    try {
      for (final entry in data.entries) {
        final name = entry.key;
        if (_unreadable.contains(name) || _failedWrites.containsKey(name)) {
          throw FileSystemException('Resolve pending saves first', name);
        }
        final file = await _file(name);
        final bytes = utf8.encode(
          const JsonEncoder.withIndent('  ').convert(entry.value),
        );
        final stage = File('${file.path}.tmp');
        await stage.writeAsBytes(bytes, flush: true);
        files[name] = file;
        hashes[name] = sha256.convert(bytes).toString();
      }
      for (final entry in files.entries) {
        final file = entry.value;
        final old = await file.exists() ? await file.readAsBytes() : null;
        final hash = old == null ? '' : sha256.convert(old).toString();
        if ((_knownJsonHashes[entry.key] ?? '') != hash) {
          throw FileSystemException('File changed on disk', file.path);
        }
        if (entry.key != 'stories.json') previous[entry.key] = old;
      }
      if (pendingWorldTurn != null || !isCurrent()) {
        throw StateError('Story changed while preparing the save');
      }
      // No await between the state check and these same-directory renames.
      for (final entry in files.entries) {
        final path = entry.value.path;
        File('$path.tmp').renameSync(path);
        installed.add(entry.key);
      }
      _knownJsonHashes.addAll(hashes);
      for (final name in files.keys) {
        _writeRevisions[name] = (_writeRevisions[name] ?? 0) + 1;
      }
    } catch (_) {
      for (final name in installed.reversed) {
        final file = files[name]!;
        final old = previous[name];
        try {
          if (old == null) {
            file.deleteSync();
          } else {
            File('${file.path}.tmp')
              ..writeAsBytesSync(old, flush: true)
              ..renameSync(file.path);
          }
        } on FileSystemException catch (error, stack) {
          _unreadable.add(name);
          AppLogger.e('Failed to restore $name', error, stack);
        }
      }
      rethrow;
    } finally {
      for (final entry in files.entries) {
        if (installed.contains(entry.key)) continue;
        final tmp = File('${entry.value.path}.tmp');
        try {
          if (tmp.existsSync()) tmp.deleteSync();
        } on FileSystemException catch (error, stack) {
          AppLogger.w('Cannot clean up staged store: $error', 'TEXT_STUDIO');
          AppLogger.d('$stack');
        }
      }
    }
  });

  Future<void> saveFolders(List<TextStoryFolder> folders) => _enqueueWrite(
    'story_folders.json',
    () => folders.map((f) => f.toJson()).toList(),
  );

  Future<void> saveCodexFolders(List<TextCodexFolder> folders) => _enqueueWrite(
    'codex_folders.json',
    () => folders.map((f) => f.toJson()).toList(),
  );

  /// 估算本地音频文件的响度归一化建议增益（dB，范围 -12.0 ~ +6.0）：
  /// - 对 PCM WAV（8/16/24-bit）直接测算真实 RMS 响度对齐至目标（AMB -18 dBFS / 其他 -15 dBFS）；
  /// - 对压缩格式（OGG/MP3/FLAC）优先探测文件头或平滑回退 0.0 dB，零外部依赖、无损原文件。
  Future<double> estimateNormalizeGainDb(
    String filePath, {
    required bool isAmb,
  }) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return 0.0;
      final ext = p.extension(filePath).toLowerCase();
      if (ext != '.wav') return 0.0;
      final bytes = await file.readAsBytes();
      if (bytes.length < 44) return 0.0;
      final bd = ByteData.sublistView(bytes);
      // Verify 'RIFF' + 'WAVE'
      if (bytes[0] != 0x52 ||
          bytes[1] != 0x49 ||
          bytes[2] != 0x46 ||
          bytes[3] != 0x46 ||
          bytes[8] != 0x57 ||
          bytes[9] != 0x41 ||
          bytes[10] != 0x56 ||
          bytes[11] != 0x45) {
        return 0.0;
      }
      int offset = 12;
      int bitsPerSample = 16;
      int audioFormat = 1;
      int dataOffset = -1;
      int dataSize = 0;
      while (offset + 8 <= bytes.length) {
        final chunkId = String.fromCharCodes(bytes.sublist(offset, offset + 4));
        final chunkSize = bd.getUint32(offset + 4, Endian.little);
        final payload = offset + 8;
        if (chunkId == 'fmt ' && payload + 16 <= bytes.length) {
          audioFormat = bd.getUint16(payload, Endian.little);
          bitsPerSample = bd.getUint16(payload + 14, Endian.little);
        } else if (chunkId == 'data') {
          dataOffset = payload;
          dataSize = math.min(chunkSize, bytes.length - payload);
          break;
        }
        offset = payload + chunkSize + (chunkSize.isOdd ? 1 : 0);
      }
      if (dataOffset < 0 || dataSize <= 0 || audioFormat != 1) return 0.0;
      final bytesPerSample = bitsPerSample ~/ 8;
      if (bytesPerSample != 2 && bytesPerSample != 3 && bytesPerSample != 1) {
        return 0.0;
      }
      final totalSamples = dataSize ~/ bytesPerSample;
      if (totalSamples <= 0) return 0.0;
      final step = math.max(1, totalSamples ~/ 16000);
      double sumSq = 0.0;
      int count = 0;
      for (int i = 0; i < totalSamples; i += step) {
        final pos = dataOffset + i * bytesPerSample;
        if (pos + bytesPerSample > bytes.length) break;
        double sample;
        if (bytesPerSample == 2) {
          sample = bd.getInt16(pos, Endian.little) / 32768.0;
        } else if (bytesPerSample == 1) {
          sample = (bytes[pos] - 128) / 128.0;
        } else {
          int v = bytes[pos] | (bytes[pos + 1] << 8) | (bytes[pos + 2] << 16);
          if ((v & 0x800000) != 0) v |= 0xFF000000;
          sample = v.toSigned(32) / 8388608.0;
        }
        sumSq += sample * sample;
        count++;
      }
      if (count == 0) return 0.0;
      final rms = math.sqrt(sumSq / count);
      if (rms < 1e-5) return 0.0;
      final rmsDb = 20.0 * (math.log(rms) / math.ln10);
      final targetDb = isAmb ? -18.0 : -15.0;
      final delta = (targetDb - rmsDb).clamp(-12.0, 6.0);
      return (delta * 2.0).round() / 2.0;
    } catch (_) {
      return 0.0;
    }
  }

  Future<void> saveLorebooks(List<TextLorebookEntry> entries) {
    final pending = pendingWorldTurn;
    final saved = pending == null ? entries : pending.withLocalLore(entries);
    return _enqueueWrite(
      'lorebooks.json',
      () => saved.map((e) => e.toJson()).toList(),
    );
  }

  Future<void> saveLorebookGroups(List<TextLorebookGroup> groups) =>
      _enqueueWrite(
        'lorebook_groups.json',
        () => groups.map((e) => e.toJson()).toList(),
      );

  Future<void> saveGeneralAssets(TextGeneralAssetPool pool) =>
      _enqueueWrite('general_assets.json', () => pool.toJson());

  Future<void> saveReadingPrefs(TextReadingPrefs prefs) =>
      _enqueueWrite('prefs.json', () => prefs.toJson());

  Future<void> saveCustomPresets(List<TextSamplingPreset> presets) =>
      _enqueueWrite(
        'presets.json',
        () => presets.map((e) => e.toJson()).toList(),
      );

  Future<void> saveCustomScenarios(List<TextScenarioTemplate> scenarios) =>
      _enqueueWrite(
        'scenarios.json',
        () => scenarios.map((e) => e.toJson()).toList(),
      );

  Future<void> savePersonas(List<TextPersona> personas) => _enqueueWrite(
    'personas.json',
    () => personas.map((e) => e.toJson()).toList(),
  );

  Future<void> saveRegexRules(List<TextRegexRule> rules) => _enqueueWrite(
    'regex_rules.json',
    () => rules.map((e) => e.toJson()).toList(),
  );

  Future<void> saveDirectorMacros(List<TextDirectorMacro> macros) =>
      _enqueueWrite(
        'director_macros.json',
        () => macros.map((e) => e.toJson()).toList(),
      );

  Future<Directory> _resolveCoversDir() async {
    final base = await _resolveDir();
    final dir = Directory(p.join(base.path, 'covers'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<String> saveCoverBytes(String fileName, Uint8List bytes) async {
    final dir = await _resolveCoversDir();
    final safeName = p
        .basename(fileName)
        .replaceAll(RegExp(r'[^a-zA-Z0-9._\-]'), '_');
    final file = File(p.join(dir.path, safeName));
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  Future<void> deleteCoverFile(String? coverPath) async {
    if (coverPath == null || coverPath.trim().isEmpty) return;
    try {
      final file = File(coverPath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  /// 为平行分叉故事安全复制 Pi `.jsonl` 会话文件（绝不触碰原故事会话文件）。
  Future<({String? piSessionFile, String? boardAgentSessionFile})>
  cloneStorySessionsForFork({
    required String targetStoryId,
    String? sourcePiSessionFile,
    String? sourceBoardSessionFile,
  }) async {
    final targetDir = await resolveStorySessionsDir(targetStoryId);
    Future<String?> copyOne(String? srcPath, String prefix) async {
      if (srcPath == null || srcPath.trim().isEmpty) return null;
      final src = File(srcPath);
      if (!await src.exists()) return null;
      final ext = p.extension(src.path).isNotEmpty
          ? p.extension(src.path)
          : '.jsonl';
      final dst = File(
        p.join(
          targetDir.path,
          '${prefix}_${DateTime.now().millisecondsSinceEpoch}$ext',
        ),
      );
      await src.copy(dst.path);
      return dst.path;
    }

    final piCopy = await copyOne(sourcePiSessionFile, 'fork_story');
    final boardCopy = await copyOne(sourceBoardSessionFile, 'fork_board');
    return (piSessionFile: piCopy, boardAgentSessionFile: boardCopy);
  }

  /// 导出世界书为 SillyTavern World Info 兼容 JSON。
  String exportWorldInfoJson(
    List<TextLorebookEntry> entries, {
    String name = 'W.O.F Lorebook',
  }) => const JsonEncoder.withIndent(
    '  ',
  ).convert(SillyTavernInteropService.exportWorldInfoJson(entries, name: name));

  /// 导出单篇故事为 JSON 文本（兼容 `.story`）。
  String exportStoryJson(TextStory story) =>
      const JsonEncoder.withIndent('  ').convert(story.portableCopy().toJson());

  Future<String> exportStoryBundleJson(
    TextStory story, {
    List<TextPersona> personas = const [],
    StoryTransferReport? report,
  }) async {
    final media = report ?? StoryTransferReport();
    final map = story.portableCopy().toJson();
    final root = (await _resolveDir()).path;
    final local = p.join(root, 'stories', sanitizeId(story.id));
    final stage = await media._pack(
      Directory(p.join(local, 'stage_assets')),
      _stageFiles(story),
    );
    final audio = await media._pack(
      Directory(p.join(local, 'audio')),
      _audioFiles(story),
    );
    if (stage.isNotEmpty) map['embeddedStageAssets'] = stage;
    if (audio.isNotEmpty) map['embeddedAudioAssets'] = audio;
    final ids = _castIds(story);
    final cast = personas.where((e) => ids.contains(e.id)).toList();
    media.unavailable.addAll(ids.difference(cast.map((e) => e.id).toSet()));
    if (cast.isNotEmpty) {
      map['embeddedPersonas'] = cast.map((e) => e.toJson()).toList();
      final portraits = <String, String>{};
      for (final persona in cast) {
        final dir = Directory(p.join(root, 'personas', sanitizeId(persona.id)));
        portraits.addAll(
          await media._pack(
            dir,
            _personaFiles(persona),
            prefix: '${persona.id}/',
          ),
        );
      }
      if (portraits.isNotEmpty) map['embeddedPersonaAssets'] = portraits;
    }
    return const JsonEncoder.withIndent('  ').convert(map);
  }

  Future<int> restoreEmbeddedStageAssets(
    String storyId,
    Map<String, dynamic> rawJson, {
    StoryTransferReport? report,
    TextStory? story,
  }) => (report ?? StoryTransferReport())._restore(
    rawJson['embeddedStageAssets'],
    () => resolveStoryStageAssetsDir(storyId),
    names: story == null ? null : _stageFiles(story),
  );

  Future<int> restoreEmbeddedAudioAssets(
    String storyId,
    Map<String, dynamic> rawJson, {
    StoryTransferReport? report,
    TextStory? story,
  }) => (report ?? StoryTransferReport())._restore(
    rawJson['embeddedAudioAssets'],
    () => resolveStoryAudioDir(storyId),
    names: story == null ? null : _audioFiles(story),
  );

  /// Existing character profiles and artwork belong to the receiving library.
  Future<List<TextPersona>> restoreEmbeddedPersonas(
    Map<String, dynamic> rawJson, {
    required Set<String> existingPersonaIds,
    StoryTransferReport? report,
    TextStory? story,
  }) async {
    final media = report ?? StoryTransferReport();
    final raw = rawJson['embeddedPersonas'];
    final added = <TextPersona>[];
    final known = {...existingPersonaIds};
    if (raw is List) {
      for (final item in raw.whereType<Map<String, dynamic>>()) {
        final persona = TextPersona.fromJson(item);
        if (persona.id.isNotEmpty && known.add(persona.id)) {
          added.add(persona.copyWith(isDefault: false));
        }
      }
    }
    if (story != null) {
      media.unavailable.addAll(_castIds(story).difference(known));
    }
    for (final persona in added) {
      await media._restore(
        rawJson['embeddedPersonaAssets'],
        () => resolvePersonaAssetsDir(persona.id),
        names: _personaFiles(persona),
        prefix: '${persona.id}/',
      );
    }
    return List.unmodifiable(added);
  }

  /// 导出单个角色/实体及全部头像、立绘差分 PNG 为便携角色包（`.charpack` / `.json`）。
  Future<String> exportPersonaBundleJson(TextPersona persona) async {
    final base = await _resolveDir();
    final dir = Directory(
      p.join(base.path, 'personas', sanitizeId(persona.id)),
    );
    final embedded = <String, String>{};
    var totalBytes = 0;
    const maxTotalBytes = 32 * 1024 * 1024;
    const maxFileBytes = 12 * 1024 * 1024;
    if (await dir.exists()) {
      for (final fileName in persona.referencedAssetFileNames) {
        final clean = p.basename(fileName);
        final file = File(p.join(dir.path, clean));
        if (!await file.exists()) continue;
        final bytes = await file.readAsBytes();
        if (bytes.length > maxFileBytes ||
            totalBytes + bytes.length > maxTotalBytes) {
          continue;
        }
        totalBytes += bytes.length;
        embedded[clean] = base64Encode(bytes);
      }
    }
    return const JsonEncoder.withIndent('  ').convert({
      'charpackVersion': 1,
      'character': persona.toJson(),
      if (embedded.isNotEmpty) 'assets': embedded,
    });
  }

  /// 导入便携角色包（`.charpack` / `.json`），分配全新 ID 并安全还原头像与立绘 PNG。
  Future<TextPersona?> importPersonaBundleJson(
    String rawJson, {
    required String newId,
  }) async {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) return null;
    final rawChar = decoded['character'];
    final charMap = rawChar is Map<String, dynamic>
        ? rawChar
        : (decoded.containsKey('name') ? decoded : null);
    if (charMap == null) return null;
    final now = DateTime.now();
    final parsed = TextPersona.fromJson(
      charMap,
    ).copyWith(id: newId, isDefault: false, createdAt: now, updatedAt: now);
    if (parsed.name.trim().isEmpty) return null;
    final rawAssets = decoded['assets'];
    if (rawAssets is Map && rawAssets.isNotEmpty) {
      final dir = await resolvePersonaAssetsDir(newId);
      const maxFileBytes = 12 * 1024 * 1024;
      for (final entry in rawAssets.entries) {
        final rawName = entry.key.toString().trim();
        final baseName = p.basename(rawName);
        if (baseName.isEmpty ||
            baseName != rawName ||
            baseName.contains('..') ||
            !RegExp(r'^[a-zA-Z0-9._\-]+$').hasMatch(baseName)) {
          continue;
        }
        final b64 = entry.value?.toString();
        if (b64 == null || b64.isEmpty) continue;
        try {
          final bytes = base64Decode(b64);
          if (bytes.isEmpty || bytes.length > maxFileBytes) continue;
          await File(
            p.join(dir.path, baseName),
          ).writeAsBytes(bytes, flush: true);
        } catch (_) {}
      }
    }
    return parsed;
  }

  /// 导出世界书词条为 JSON 文本（兼容 `.lorebook`）。
  String exportLorebookJson(List<TextLorebookEntry> entries) =>
      const JsonEncoder.withIndent('  ').convert({
        'lorebookVersion': 6,
        'entries': entries.map((e) => e.toJson()).toList(),
      });

  /// 内置开局示例故事（首次打开本地库为空时初始化；严格对齐 NAI 官方引擎能力，不含第三方专属建议/状态栏）。
  static List<TextStory> buildDefaultStarterStories() {
    final now = DateTime.now();
    return [
      TextStory(
        id: 'starter_adv_clocktower',
        mode: TextStoryMode.adventure,
        title: '雾港钟楼 · 守夜人夜巡',
        folder: '奇幻悬疑',
        modelId: TextModels.xialongV1,
        genre: '奇幻, 悬疑, 海洋哥特',
        tags: '文本冒险, 钟楼, 探索',
        memory:
            '白礁港常年被海雾笼罩。玩家林雾是旧潮汐钟楼最后一任守夜人，负责每夜校准铜摆频率以压制海底遗迹的次声波共振。今夜满潮提前了十七分钟，下层配重井出现陌生入侵者痕迹。',
        authorsNote:
            '[ 第二人称沉浸式文本冒险；文风克制冷静、重环境声响与悬疑张力；严禁替玩家决定下一步行动，每段结尾留出决策空间。 ]',
        blocks: [
          TextStoryBlock(
            id: 'starter_adv_b1',
            source: TextBlockSource.prompt,
            branches: const [
              '雾笛第三次响起时，潮汐钟楼顶层的铜摆突然慢了半拍。今晚的满潮比历书整整提前了十七分钟，你提着煤油灯沿螺旋石阶巡视到三层转角，却发现通往配重井的铁栅门正虚掩着一条缝，门缝里渗出一股不属于海水的松木焦味。',
            ],
            createdAt: now.subtract(const Duration(minutes: 4)),
          ),
        ],
        createdAt: now.subtract(const Duration(minutes: 4)),
        updatedAt: now.subtract(const Duration(minutes: 1)),
      ),
      TextStory(
        id: 'starter_story_lighthouse',
        mode: TextStoryMode.story,
        title: '雨夜便利店的第七位常客',
        folder: '轻小说',
        modelId: TextModels.xialongV1,
        genre: '都市奇幻, 轻小说',
        tags: '雨夜, 便利店, 日常悬疑',
        memory: '位于老城区坂道尽头的 24 小时便利店，每逢梅雨季凌晨两点都会迎来一位带着旧电车硬币的少女。',
        authorsNote: '[ 细腻克制的都市轻小说文风，注重光影、雨声与对话节奏。 ]',
        blocks: [
          TextStoryBlock(
            id: 'starter_story_b1',
            source: TextBlockSource.prompt,
            branches: const [
              '凌晨两点零七分，自动门在空无一人的街道前自行滑开。梅雨季的冷空气裹着柏油路的气味漫进店里，她收起那把透明雨伞，把一枚三十年前停用的旧电车硬币轻轻放在收银台上。',
            ],
            createdAt: now.subtract(const Duration(hours: 2)),
          ),
        ],
        createdAt: now.subtract(const Duration(hours: 2)),
        updatedAt: now.subtract(const Duration(hours: 2)),
      ),
    ];
  }

  static List<TextLorebookEntry> buildDefaultStarterLorebooks() => const [
    TextLorebookEntry(
      id: 'lore_clocktower',
      name: '潮汐钟楼',
      category: '地点',
      iconName: 'clock',
      keys: ['潮汐钟楼', '钟楼', '铜摆', '配重井'],
      content: '矗立在白礁港防波堤尽头的百年石塔，内部装有巨大的海潮共鸣铜摆。每逢大潮，守夜人必须校准齿轮以抵消海底遗迹传来的次声波共振。',
      storyId: 'starter_adv_clocktower',
    ),
    TextLorebookEntry(
      id: 'lore_linwu',
      name: '林雾',
      category: '角色',
      iconName: 'person',
      keys: ['林雾', '守夜人'],
      content: '二十六岁，黑发微乱，常穿深灰防水帆布大衣。性格冷静寡言，对机械声响极其敏感，右耳后有一道早年修钟时留下的细疤。',
      storyId: 'starter_adv_clocktower',
    ),
    TextLorebookEntry(
      id: 'lore_silver_key',
      name: '银钥徽章',
      category: '道具',
      iconName: 'key',
      keys: ['银钥', '徽章'],
      content: '旧港务协会颁给守夜人的信物，背面刻有潮汐刻度与微型音叉结构，靠近海底异常共振源时会微微发烫并轻鸣。',
      storyId: 'starter_adv_clocktower',
    ),
    TextLorebookEntry(
      id: 'lore_port_guild',
      name: '旧港务协会',
      category: '势力',
      iconName: 'shield',
      keys: ['港务协会', '匿名补给箱'],
      content: '十年前在一次风暴后名存实亡的官方机构，如今只剩下定期寄送给钟楼的匿名补给箱与手抄潮汐历书。',
      storyId: 'starter_adv_clocktower',
    ),
  ];

  /// 默认示例开局剧本（仅在首次初始化 `scenarios.json` 或用户点击「恢复默认示例」时写入，均可自由编辑或删除）。
  static const List<TextScenarioTemplate> builtInScenarios = [
    TextScenarioTemplate(
      id: 'tpl_cyber_clinic',
      mode: TextStoryMode.adventure,
      title: '霓虹雨夜 · 义体诊所调查',
      description: '赛博朋克侦探开局，预设随身左轮、加密存储芯片与冷峻雨夜调查氛围。',
      folder: '赛博朋克',
      genre: '赛博朋克, 侦探悬疑',
      tags: '文本冒险, 霓虹雨夜, 义体',
      memory: '新港市下城区终年酸雨。你是独立调查员，受匿名委托追查三名失踪义体工程师的去向，线索指向地下二层的老旧义体诊所。',
      authorsNote: '[ 第二人称硬派赛博侦探文本冒险；重机械细节、霓虹光影与悬疑节奏；严禁替玩家决定行动。 ]',
      opening:
          '酸雨敲打着头顶锈蚀的排风管道，霓虹招牌在积水里碎成一片蓝红。你推开地下二层义体诊所虚掩的防爆门，柜台后空无一人，只有一台老式终端仍在不断打印着同一串失踪者编号。',
      adventureNotes: TextAdventureNotes(
        location: '下城区 · 地下二层义体诊所',
        statuses: ['冷雨浸透', '警觉'],
        items: ['旧式左轮', '加密存储芯片', '录音笔'],
      ),
      initialSuggestions: [
        TextAdventureSuggestion(
          mode: TextComposerMode.doAction,
          label: '查看终端清单',
          text: '俯身凑近老式终端，把正在不断吐出的热敏纸扯下来，仔细核对失踪者编号与最近一次手术时间戳',
        ),
        TextAdventureSuggestion(
          mode: TextComposerMode.sayAction,
          label: '表明来意试探',
          text: '诊所里有人吗？我不是公司派来的，只是来查三名失踪工程师的去向。',
        ),
        TextAdventureSuggestion(
          mode: TextComposerMode.doAction,
          label: '持枪绕查手术室',
          text: '右手按住腰间旧式左轮，放轻脚步绕过前台柜台，贴着墙沿查看通往里间手术室的门缝',
        ),
      ],
      isCustom: true,
    ),
    TextScenarioTemplate(
      id: 'tpl_snow_fortress',
      mode: TextStoryMode.adventure,
      title: '边境雪原 · 失落圣遗物',
      description: '古典奇幻石堡探索，围绕暴风雪封山、旧教团封印与高张力地下城抉择展开。',
      folder: '奇幻冒险',
      genre: '古典奇幻, 地下城探索',
      tags: '文本冒险, 雪原, 石堡',
      memory: '北境暴风雪封锁了古道。你作为受雇护卫躲入废弃边境石堡避寒，但这座石堡的地窖下埋藏着被教会封存百年的圣遗物。',
      authorsNote: '[ 第二人称剑与魔法文本冒险；重寒冷氛围、火光阴影与危机感；每回合把选择权留给玩家。 ]',
      opening: '暴风雪在午夜前彻底封死了山口。你蹲在废弃石堡的壁炉旁烤干手套，忽然听见地窖暗门下方传来缓慢而沉重的铁链拖曳声。',
      adventureNotes: TextAdventureNotes(
        location: '北境废弃石堡 · 一层壁炉大厅',
        statuses: ['寒冷', '火把充足'],
        items: ['长剑', '火折子', '残缺羊皮地图'],
      ),
      initialSuggestions: [
        TextAdventureSuggestion(
          mode: TextComposerMode.doAction,
          label: '举火拔剑监听',
          text: '用火折子引燃松脂火把，右手按剑缓步靠近地窖暗门，侧耳分辨铁链拖曳声传来的方向与距离',
        ),
        TextAdventureSuggestion(
          mode: TextComposerMode.sayAction,
          label: '厉声喝止',
          text: '地窖下面是什么人？趁我还没掀开暗门之前，立刻停手报上名来！',
        ),
        TextAdventureSuggestion(
          mode: TextComposerMode.doAction,
          label: '核对羊皮地图',
          text: '先退回壁炉火光旁摊开残缺羊皮地图，对照石堡地窖的通道标记，确认下方结构与紧急退路',
        ),
      ],
      isCustom: true,
    ),
    TextScenarioTemplate(
      id: 'tpl_blank_story',
      mode: TextStoryMode.story,
      title: '自由长篇 · 空白画布',
      description: '纯净小说续写模式，自由设定题材、记忆与世界书。',
      folder: '随笔草稿',
      genre: '',
      tags: '',
      memory: '',
      authorsNote: '',
      opening: '',
      isCustom: true,
    ),
  ];
}

final textStudioStorageServiceProvider = Provider<TextStudioStorageService>(
  (ref) => TextStudioStorageService(),
);

({Uint8List bytes, String ext}) _processStageImageBytes(
  Uint8List rawBytes, {
  required bool trimTransparent,
  required int maxEdgePx,
  required bool isBackdrop,
}) {
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) {
    throw const FormatException('无法解析图片格式，请选择有效的 PNG / WebP / JPG 图片。');
  }
  var working = decoded;
  if (trimTransparent && working.hasAlpha) {
    var minX = working.width;
    var minY = working.height;
    var maxX = -1;
    var maxY = -1;
    for (var y = 0; y < working.height; y++) {
      for (var x = 0; x < working.width; x++) {
        final pixel = working.getPixel(x, y);
        if (pixel.aNormalized > (8.0 / 255.0)) {
          if (x < minX) minX = x;
          if (y < minY) minY = y;
          if (x > maxX) maxX = x;
          if (y > maxY) maxY = y;
        }
      }
    }
    if (maxX >= minX && maxY >= minY) {
      // 留 2px 抗锯齿缓冲边，防止边缘半透明描边被切硬
      const pad = 2;
      final cropX = (minX - pad).clamp(0, working.width - 1);
      final cropY = (minY - pad).clamp(0, working.height - 1);
      final cropRight = (maxX + pad).clamp(cropX, working.width - 1);
      final cropBottom = (maxY + pad).clamp(cropY, working.height - 1);
      final cropW = cropRight - cropX + 1;
      final cropH = cropBottom - cropY + 1;
      if (cropW < working.width || cropH < working.height) {
        working = img.copyCrop(
          working,
          x: cropX,
          y: cropY,
          width: cropW,
          height: cropH,
        );
      }
    }
  }

  final maxEdge = maxEdgePx.clamp(256, 4096);
  if (working.width > maxEdge || working.height > maxEdge) {
    if (working.width >= working.height) {
      working = img.copyResize(
        working,
        width: maxEdge,
        interpolation: img.Interpolation.cubic,
      );
    } else {
      working = img.copyResize(
        working,
        height: maxEdge,
        interpolation: img.Interpolation.cubic,
      );
    }
  }

  if (isBackdrop && !working.hasAlpha) {
    return (
      bytes: Uint8List.fromList(img.encodeJpg(working, quality: 92)),
      ext: '.jpg',
    );
  }
  return (
    bytes: Uint8List.fromList(img.encodePng(working, level: 4)),
    ext: '.png',
  );
}
