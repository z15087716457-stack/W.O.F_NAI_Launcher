import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import '../../../core/cache/danbooru_image_cache_manager.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/app_support_directory.dart';
import '../../models/codex_atlas/codex_atlas_models.dart';
import '../../models/gallery/nai_image_metadata.dart';
import '../metadata/unified_metadata_parser.dart';

// 顶层 Isolate 解析与 trampoline 入口（所有 Isolate.run 必须从顶层函数发起，严禁在实例方法或嵌套闭包内直接调用，防止捕获 this 抛出 object is unsendable）。

Future<CodexBookData> _runParseBookJson(
  String codexId,
  String rawJson,
  bool opening,
) => Isolate.run(() => _parseBookJsonIsolate((codexId, rawJson, opening)));

Future<CodexArtistStyleIndex?> _runParseArtistStyles(String rawJson) =>
    Isolate.run(() => _parseArtistStylesIsolate(rawJson));

Future<CodexArtistStringsIndex> _runParseArtistStrings(String rawJson) =>
    Isolate.run(() => _parseArtistStringsIsolate(rawJson));

Future<Map<String, String>> _runParseTagZh(String rawJson) =>
    Isolate.run(() => _parseTagZhIsolate(rawJson));

Future<MetadataParseResult> _runParseImageMetadata(Uint8List bytes) =>
    Isolate.run(() => _parseImageMetadataIsolate(bytes));

CodexBookData _parseBookJsonIsolate((String codexId, String rawJson, bool opening) args) {
  final (codexId, rawJson, opening) = args;
  final decoded = jsonDecode(rawJson);
  if (decoded is! Map) {
    throw const FormatException('Codex JSON is not an object');
  }
  final map = Map<String, dynamic>.from(decoded);
  final rawTemplates = map['noteTemplates'];
  final templates = <String, Object>{};
  void registerTemplate(String key, Object? rawVal) {
    if (rawVal is String && rawVal.isNotEmpty) {
      templates[key] = rawVal;
    } else if (rawVal is List && rawVal.isNotEmpty) {
      templates[key] = [for (final part in rawVal) part?.toString() ?? ''];
    }
  }

  if (rawTemplates is List) {
    for (var i = 0; i < rawTemplates.length; i++) {
      registerTemplate('$i', rawTemplates[i]);
    }
  } else if (rawTemplates is Map) {
    for (final entry in rawTemplates.entries) {
      registerTemplate(entry.key.toString(), entry.value);
    }
  }

  final rawEntries = map['entries'];
  final entries = <CodexEntry>[];
  if (rawEntries is List) {
    for (var idx = 0; idx < rawEntries.length; idx++) {
      final raw = rawEntries[idx];
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      entries.add(_parseEntryMap(item, codexId, idx, templates));
    }
  }

  final rawTree = map['tree'];
  final tree = rawTree is List
      ? _parseTreeList(rawTree)
      : _buildTreeFromEntries(entries);
  return CodexBookData(
    codexId: codexId,
    entries: List.unmodifiable(entries),
    tree: List.unmodifiable(tree),
    isOpeningPreview: opening,
  );
}

CodexArtistStyleIndex? _parseArtistStylesIsolate(String rawJson) {
  final decoded = jsonDecode(rawJson);
  if (decoded is! Map) return null;
  final map = Map<String, dynamic>.from(decoded);
  final rawParents = map['parents'];
  final rawGroups = map['groups'];
  final rawArtists = map['artists'];
  if (rawParents is! List || rawGroups is! List || rawArtists is! List) {
    return null;
  }
  final prefix = map['idPrefix']?.toString() ?? 'artist_nai5_personal_';
  final parents = <CodexArtistStyleParent>[];
  for (var i = 0; i < rawParents.length; i++) {
    final raw = rawParents[i];
    if (raw is! Map) continue;
    parents.add(
      CodexArtistStyleParent(
        index: i,
        name: raw['name']?.toString() ?? '',
        desc: raw['desc']?.toString() ?? '',
        size: (raw['size'] as num?)?.toInt() ?? 0,
        groups: [
          for (final g in (raw['groups'] as List? ?? const []))
            if (g is num) g.toInt(),
        ],
      ),
    );
  }
  final groups = <CodexArtistStyleGroup>[];
  final famousSet = <int>{};
  final repSet = <int>{};
  for (var i = 0; i < rawGroups.length; i++) {
    final raw = rawGroups[i];
    if (raw is! Map) continue;
    final reps = [
      for (final r in (raw['reps'] as List? ?? const []))
        if (r is num) r.toInt(),
    ];
    final famous = [
      for (final f in (raw['famous'] as List? ?? const []))
        if (f is num) f.toInt(),
    ];
    repSet.addAll(reps);
    famousSet.addAll(famous);
    groups.add(
      CodexArtistStyleGroup(
        index: i,
        name: raw['name']?.toString() ?? '',
        desc: raw['desc']?.toString() ?? '',
        tags: [
          for (final t in (raw['tags'] as List? ?? const [])) t.toString(),
        ],
        parent: (raw['parent'] as num?)?.toInt() ?? 0,
        size: (raw['size'] as num?)?.toInt() ?? 0,
        reps: reps,
        famous: famous,
      ),
    );
  }
  final artists = <CodexArtistStyleRecord>[];
  for (var i = 0; i < rawArtists.length; i++) {
    final raw = rawArtists[i];
    if (raw is! Map) continue;
    final e = raw['e']?.toString() ?? '';
    if (e.isEmpty) continue;
    final c = raw['c']?.toString() ?? e;
    final others = [
      for (final x in (raw['x'] as List? ?? const [])) '$prefix${x.toString()}',
    ];
    final rawR = raw['r'];
    final rawS = raw['s']?.toString() ?? '';
    final hasRank = rawR is num && rawR.toInt() > 0 && rawS.isNotEmpty;
    artists.add(
      CodexArtistStyleRecord(
        index: i,
        entryId: '$prefix$e',
        canonicalEntryId: '$prefix$c',
        otherIds: others,
        post: (raw['p'] as num?)?.toInt() ?? 0,
        groupIndex: (raw['g'] as num?)?.toInt() ?? 0,
        isFamous: famousSet.contains(i),
        isRep: repSet.contains(i),
        rank: hasRank ? rawR.toInt() : null,
        rankSampleId: hasRank ? '$prefix$rawS' : '',
        seenAs: hasRank ? (raw['t']?.toString() ?? '') : '',
      ),
    );
  }
  return CodexArtistStyleIndex(
    codexId: map['codexId']?.toString() ?? CodexArtistStyleIndex.styleCodexId,
    nearRevision: map['nearRevision']?.toString() ?? '',
    nearShard: (map['nearShard'] as num?)?.toInt() ?? 512,
    rankModel: map['rankModel']?.toString() ?? 'Kaloscope 3.0',
    parents: List.unmodifiable(parents),
    groups: List.unmodifiable(groups),
    artists: List.unmodifiable(artists),
  );
}

(Map<String, List<CodexArtistStringRef>>, Map<String, CodexArtistWeightStats>)
_parseArtistStringsVersion(Object? rawVersion) {
  if (rawVersion is! Map) return (const {}, const {});
  final info = Map<String, dynamic>.from(rawVersion);
  final books = [
    for (final b in (info['books'] as List? ?? const [])) b.toString(),
  ];
  final names = [
    for (final n in (info['artists'] as List? ?? const [])) n.toString(),
  ];
  final byKey = <String, List<CodexArtistStringRef>>{};
  final weightsByKey = <String, List<double>>{};
  for (final raw in (info['strings'] as List? ?? const [])) {
    if (raw is! List || raw.length < 3) continue;
    final members = raw[0];
    final bookIdx = raw[1];
    final entryId = raw[2]?.toString() ?? '';
    if (members is! List ||
        bookIdx is! num ||
        bookIdx.toInt() < 0 ||
        bookIdx.toInt() >= books.length ||
        entryId.isEmpty) {
      continue;
    }
    final codexId = books[bookIdx.toInt()];
    final image = raw.length > 3 && (raw[3]?.toString().isNotEmpty ?? false)
        ? raw[3].toString()
        : '$entryId.jpg';
    final rev = raw.length > 4 ? raw[4]?.toString() ?? '' : '';
    final assetCid = raw.length > 5 && (raw[5]?.toString().isNotEmpty ?? false)
        ? raw[5].toString()
        : codexId;
    for (final member in members) {
      int artistIdx;
      double weight = 1.0;
      if (member is List && member.isNotEmpty && member[0] is num) {
        artistIdx = (member[0] as num).toInt();
        if (member.length > 1 && member[1] is num) {
          weight = (member[1] as num).toDouble();
        }
      } else if (member is num) {
        artistIdx = member.toInt();
      } else {
        continue;
      }
      if (artistIdx < 0 || artistIdx >= names.length) continue;
      final key = CodexArtistStringsIndex.normalizeArtistLookupKey(
        'artist:${names[artistIdx]}',
      );
      if (key.isEmpty) continue;
      if (weight > 0 && weight.isFinite) {
        weightsByKey.putIfAbsent(key, () => []).add(weight);
      }
      final list = byKey.putIfAbsent(key, () => []);
      if (list.length < 60) {
        list.add(
          CodexArtistStringRef(
            codexId: codexId,
            entryId: entryId,
            weight: weight,
            memberCount: members.length,
            image: image,
            assetRev: rev,
            assetCodexId: assetCid,
          ),
        );
      }
    }
  }
  final stats = <String, CodexArtistWeightStats>{};
  for (final entry in weightsByKey.entries) {
    final w = entry.value..sort();
    if (w.isEmpty) continue;
    final mid = w.length ~/ 2;
    final median = w.length.isOdd ? w[mid] : (w[mid - 1] + w[mid]) / 2.0;
    stats[entry.key] = CodexArtistWeightStats(count: w.length, median: median);
  }
  return (byKey, stats);
}

CodexArtistStringsIndex _parseArtistStringsIsolate(String rawJson) {
  final decoded = jsonDecode(rawJson);
  if (decoded is! Map) return CodexArtistStringsIndex(byArtistKey: const {});
  final versions = decoded['versions'];
  if (versions is! Map) {
    return CodexArtistStringsIndex(byArtistKey: const {});
  }
  final (n5Refs, n5Stats) = _parseArtistStringsVersion(versions['n5']);
  final (n45Refs, n45Stats) = _parseArtistStringsVersion(versions['n45']);
  return CodexArtistStringsIndex(
    byArtistKey: n5Refs,
    byArtistKeyN45: n45Refs,
    statsByArtistKey: n5Stats,
    statsByArtistKeyN45: n45Stats,
  );
}

Map<String, String> _parseTagZhIsolate(String rawJson) {
  final decoded = jsonDecode(rawJson);
  if (decoded is! Map) return const {};
  final out = <String, String>{};

  void ingestMap(Map source) {
    for (final e in source.entries) {
      final key = e.key
          .toString()
          .replaceAll('_', ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim()
          .toLowerCase();
      if (key.isEmpty) continue;
      final val = e.value;
      if (val is String && val.trim().isNotEmpty) {
        out[key] = val.trim();
      } else if (val is Map) {
        final zh =
            (val['zh'] ?? val['t'] ?? val['cn'])?.toString().trim() ?? '';
        if (zh.isNotEmpty) out[key] = zh;
      } else if (val is List && val.isNotEmpty) {
        final zh = val.first?.toString().trim() ?? '';
        if (zh.isNotEmpty) out[key] = zh;
      }
    }
  }

  // 网站 schema: 1 分层结构：a（AI/短语补全） -> d（社区词库） -> m（人工精校覆盖）
  final hasTieredSchema =
      decoded['m'] is Map || decoded['d'] is Map || decoded['a'] is Map;
  if (hasTieredSchema) {
    if (decoded['a'] is Map) ingestMap(decoded['a'] as Map);
    if (decoded['d'] is Map) ingestMap(decoded['d'] as Map);
    if (decoded['m'] is Map) ingestMap(decoded['m'] as Map);
    return out;
  }

  final entries = decoded['entries'] is Map
      ? decoded['entries'] as Map
      : decoded['tags'] is Map
      ? decoded['tags'] as Map
      : decoded;
  ingestMap(entries);
  return out;
}

MetadataParseResult _parseImageMetadataIsolate(Uint8List bytes) =>
    UnifiedMetadataParser.parseFromBytesGradual(bytes);

String _resolveNoteTemplate(Object? rawNote, Map<String, Object> templates) {
  if (rawNote is num) {
    final tpl = templates[rawNote.toInt().toString()];
    if (tpl is String) return tpl;
    if (tpl is List<String>) return tpl.join();
    return '';
  }
  if (rawNote is List && rawNote.isNotEmpty) {
    final first = rawNote.first;
    final key = first is num
        ? first.toInt().toString()
        : first?.toString().trim() ?? '';
    final tpl = templates[key];
    if (tpl is String) return tpl;
    if (tpl is List<String>) {
      final buf = StringBuffer();
      for (var i = 0; i < tpl.length; i++) {
        buf.write(tpl[i]);
        if (i + 1 < rawNote.length) {
          buf.write(rawNote[i + 1]?.toString() ?? '');
        }
      }
      return buf.toString();
    }
    return '';
  }
  if (rawNote is String) {
    final trimmed = rawNote.trim();
    final tpl = templates[trimmed];
    if (tpl is String) return tpl;
    if (tpl is List<String>) return tpl.join();
    return RegExp(r'^\d+$').hasMatch(trimmed) ? '' : trimmed;
  }
  return '';
}

CodexEntry _parseEntryMap(
  Map<String, dynamic> item,
  String codexId,
  int fallbackIndex,
  Map<String, Object> templates,
) {
  final id = item['id']?.toString().trim().isNotEmpty == true
      ? item['id'].toString().trim()
      : '${codexId}_$fallbackIndex';
  final note = _resolveNoteTemplate(item['note'], templates);
  final path = [
    for (final seg in (item['path'] as List? ?? const []))
      if (seg != null && seg.toString().trim().isNotEmpty) seg.toString().trim(),
  ];
  final updateBatches = <String>[
    for (final b in (item['updateBatches'] as List? ?? const []))
      if (b != null && b.toString().trim().isNotEmpty) b.toString().trim(),
  ];
  final characters = _parseCharacterPrompts(item['characterPrompts']);
  final rawImages = item['images'];
  final images = <CodexImageItem>[];
  final seen = <String>{};
  if (rawImages is List) {
    for (final rawImg in rawImages) {
      if (rawImg is String && rawImg.isNotEmpty) {
        if (seen.add(rawImg)) {
          images.add(CodexImageItem(path: rawImg));
        }
      } else if (rawImg is Map) {
        final im = Map<String, dynamic>.from(rawImg);
        final pathStr =
            (im['path'] ?? im['image'] ?? im['url'] ?? im['src'])?.toString() ??
            '';
        if (pathStr.isEmpty || !seen.add(pathStr)) continue;
        final origStr = im['original']?.toString() ?? '';
        final hasOrig = im.containsKey('_hasOriginal')
            ? im['_hasOriginal'] == true
            : origStr.isNotEmpty;
        images.add(
          CodexImageItem(
            path: pathStr,
            original: origStr.isNotEmpty ? origStr : pathStr,
            hasOriginal: hasOrig,
            width: (im['width'] as num?)?.toInt() ??
                (im['w'] as num?)?.toInt() ??
                0,
            height: (im['height'] as num?)?.toInt() ??
                (im['h'] as num?)?.toInt() ??
                0,
            rawTag: (im['rawTag'] ?? im['rawTags'])?.toString() ?? '',
            negative: im['negative']?.toString(),
            characterPrompts: im['characterPrompts'] is List
                ? _parseCharacterPrompts(im['characterPrompts'])
                : null,
          ),
        );
      }
    }
  }
  final topImage = item['image']?.toString() ?? (images.isNotEmpty ? images.first.path : '');
  final topOrig = item['original']?.toString() ?? (images.isNotEmpty ? images.first.original : '');
  if (topImage.isNotEmpty && !seen.contains(topImage)) {
    images.insert(
      0,
      CodexImageItem(
        path: topImage,
        original: topOrig.isNotEmpty ? topOrig : topImage,
        hasOriginal: topOrig.isNotEmpty,
        width: (item['imageWidth'] as num?)?.toInt() ?? 0,
        height: (item['imageHeight'] as num?)?.toInt() ?? 0,
      ),
    );
  }
  return CodexEntry(
    id: id,
    codexId: codexId,
    title: item['title']?.toString() ?? id,
    tags: item['tags']?.toString() ?? '',
    negative: item['negative']?.toString() ?? '',
    note: note,
    path: List.unmodifiable(path),
    rating: (item['rating'] ?? item['level'])?.toString() ?? '',
    isNew: item['isNew'] == true,
    updateBatches: List.unmodifiable(updateBatches),
    image: topImage,
    original: topOrig,
    imageWidth: (item['imageWidth'] as num?)?.toInt() ?? 0,
    imageHeight: (item['imageHeight'] as num?)?.toInt() ?? 0,
    assetRev: item['assetRev']?.toString() ?? '',
    assetCodexId: item['assetCodexId']?.toString() ?? '',
    credit: item['credit']?.toString() ?? '',
    images: List.unmodifiable(images),
    characterPrompts: List.unmodifiable(characters),
  );
}

List<CodexCharacterPrompt> _parseCharacterPrompts(Object? raw) {
  if (raw is! List) return const [];
  final out = <CodexCharacterPrompt>[];
  for (var i = 0; i < raw.length; i++) {
    final item = raw[i];
    if (item is String && item.trim().isNotEmpty) {
      out.add(CodexCharacterPrompt(label: 'char${i + 1}', prompt: item.trim()));
    } else if (item is Map) {
      final prompt =
          (item['prompt'] ?? item['positive'] ?? item['char_caption'])
              ?.toString()
              .trim() ??
          '';
      final negative =
          (item['negative'] ?? item['uc'])?.toString().trim() ?? '';
      if (prompt.isEmpty && negative.isEmpty) continue;
      final label = item['label']?.toString().trim();
      out.add(
        CodexCharacterPrompt(
          label: label != null && label.isNotEmpty ? label : 'char${i + 1}',
          prompt: prompt,
          negative: negative,
        ),
      );
    }
  }
  return out;
}

List<CodexTreeNode> _parseTreeList(List<dynamic> rawList) {
  final out = <CodexTreeNode>[];
  for (final raw in rawList) {
    if (raw is! Map) continue;
    final name = raw['name']?.toString().trim() ?? '';
    if (name.isEmpty) continue;
    out.add(
      CodexTreeNode(
        name: name,
        count: (raw['count'] as num?)?.toInt() ?? 0,
        children: raw['children'] is List
            ? _parseTreeList(raw['children'] as List)
            : const [],
      ),
    );
  }
  return out;
}

class _TreeBuilder {
  _TreeBuilder(this.name);
  final String name;
  int count = 0;
  final Map<String, _TreeBuilder> children = {};

  CodexTreeNode build() => CodexTreeNode(
    name: name,
    count: count,
    children: [for (final child in children.values) child.build()],
  );
}

List<CodexTreeNode> _buildTreeFromEntries(List<CodexEntry> entries) {
  final roots = <String, _TreeBuilder>{};
  for (final entry in entries) {
    var map = roots;
    for (final seg in entry.path) {
      final node = map.putIfAbsent(seg, () => _TreeBuilder(seg));
      node.count++;
      map = node.children;
    }
  }
  return [for (final node in roots.values) node.build()];
}

/// 法典图鉴（novelai.quicktagcloud.com）数据仓库：
/// - 遵循原站 `data-source.json` -> `v2/current.json`（CAS）/ `current.json`（v1）协议；
/// - 内置「R2 公网直连 -> 同源 `/data/` Pages Proxy」自动重试与回退；
/// - 按不可变 release 号本地落盘强缓存，离线或切回时零流量秒开；
/// - 大 JSON（如 19MB V5 画师词典）均经顶层 Isolate 解析，不阻塞主线程。
class CodexAtlasRepository {
  CodexAtlasRepository({
    required Dio dio,
    Future<Directory> Function()? cacheDirectoryProvider,
  }) : _dio = dio,
       _cacheDirectoryProvider = cacheDirectoryProvider;

  static const String siteBaseUrl = 'https://novelai.quicktagcloud.com';
  static const String defaultR2DataBase = 'https://assets.quicktagcloud.com/data';
  static const String defaultProxyDataBase = '$siteBaseUrl/data';
  static const String defaultMediaBase = 'https://assets.quicktagcloud.com';
  static const Map<String, String> _requestHeaders = {
    'Accept': 'application/json',
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
  };

  final Dio _dio;
  final Future<Directory> Function()? _cacheDirectoryProvider;

  CodexBootstrapData? _bootstrap;
  final Map<String, CodexBookData> _bookMemory = {};
  final Map<String, Future<CodexBookData>> _bookInFlight = {};
  CodexArtistStyleIndex? _artistStyles;
  Future<CodexArtistStyleIndex?>? _artistStylesLoad;
  CodexArtistStringsIndex? _artistStrings;
  Future<CodexArtistStringsIndex>? _artistStringsLoad;
  final Map<String, List<List<int>>> _nearShards = {};
  final Map<String, Map<String, String>> _tagZhCache = {};

  CodexBootstrapData? get cachedBootstrap => _bootstrap;
  CodexArtistStyleIndex? get cachedArtistStyles => _artistStyles;
  CodexArtistStringsIndex? get cachedArtistStrings => _artistStrings;
  CodexBookData? cachedBook(String codexId) => _bookMemory[codexId];

  Future<Directory> _rootCacheDir() async {
    if (_cacheDirectoryProvider != null) {
      final dir = await _cacheDirectoryProvider();
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    }
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'codex_atlas_cache'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<Directory> _releaseDir(String release) async {
    final root = await _rootCacheDir();
    final safe = release.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final dir = Directory(p.join(root.path, 'releases', safe));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// 启动引导：检测最新 release；命中本地缓存则直接读盘，离线回退上次成功 release。
  Future<CodexBootstrapData> bootstrap({
    bool forceRefresh = false,
    CancelToken? cancelToken,
  }) async {
    if (!forceRefresh && _bootstrap != null) return _bootstrap!;
    try {
      final release = await _resolveRelease(cancelToken: cancelToken);
      final results = await Future.wait([
        _loadLogicalText(release, 'codexes.json', cancelToken: cancelToken),
        _loadLogicalText(
          release,
          'media.json',
          optional: true,
          cancelToken: cancelToken,
        ),
        _loadLogicalText(
          release,
          'about.json',
          optional: true,
          cancelToken: cancelToken,
        ),
      ]);
      final codexes = _parseCodexesList(results[0] ?? '[]');
      final media = _parseMediaConfig(results[1]);
      final about = _parseAboutInfo(results[2]);
      registerCodexAtlasImageHost(media.baseUrl);
      for (final book in codexes) {
        if (book.assetBaseUrl.isNotEmpty) {
          registerCodexAtlasImageHost(book.assetBaseUrl);
        }
      }
      final data = CodexBootstrapData(
        release: release,
        codexes: List.unmodifiable(codexes),
        media: media,
        about: about,
      );
      final previousRelease = _bootstrap?.release.release;
      if (previousRelease != null && previousRelease != release.release) {
        _bookMemory.clear();
        _bookInFlight.clear();
        _artistStyles = null;
        _artistStrings = null;
        _nearShards.clear();
        _tagZhCache.clear();
      }
      _bootstrap = data;
      await _persistLastReleaseMeta(release);
      await _pruneOldReleaseDirs(release.release);
      return data;
    } catch (error, stack) {
      AppLogger.w(
        'CodexAtlas live bootstrap failed, trying local disk fallback: $error',
        'CodexAtlas',
      );
      final offline = await _loadLastCachedBootstrap();
      if (offline != null) {
        _bootstrap = offline;
        return offline;
      }
      AppLogger.e('CodexAtlas bootstrap failed with no cache', error, stack, 'CodexAtlas');
      rethrow;
    }
  }

  Future<CodexReleaseInfo> _resolveRelease({CancelToken? cancelToken}) async {
    var r2Base = defaultR2DataBase;
    var useV2 = true;
    var pointerPath = 'v2/current.json';
    try {
      final cfgResp = await _getWithRetry(
        '$siteBaseUrl/data-source.json',
        cancelToken: cancelToken,
        noCache: true,
      );
      final cfg = _decodeJsonMap(cfgResp.data);
      if (cfg != null) {
        final base = cfg['baseUrl']?.toString().trim() ?? '';
        if (base.startsWith('https://')) {
          r2Base = base.replaceAll(RegExp(r'/+$'), '');
        }
        if (cfg.containsKey('v2Pointer')) {
          useV2 = true;
          pointerPath = cfg['v2Pointer']?.toString().trim() ?? 'v2/current.json';
        } else {
          useV2 = false;
          pointerPath = cfg['pointer']?.toString().trim() ?? 'current.json';
        }
      }
    } catch (_) {
      // data-source.json 不可达时沿用默认 R2 / proxy 配置继续尝试。
    }

    // 1. 先尝试 v2 指针（R2 直连 -> Pages Proxy 回退），失败再降级 v1 current.json
    final candidates = <(String base, String ptr, bool v2, bool proxy)>[
      if (useV2) (r2Base, pointerPath, true, false),
      if (useV2) (defaultProxyDataBase, pointerPath, true, true),
      (r2Base, 'current.json', false, false),
      (defaultProxyDataBase, 'current.json', false, true),
    ];

    Object? lastError;
    for (final (base, ptr, v2, proxy) in candidates) {
      try {
        final resp = await _getWithRetry(
          '$base/$ptr',
          cancelToken: cancelToken,
          noCache: true,
        );
        final map = _decodeJsonMap(resp.data);
        final release = map?['release']?.toString().trim() ?? '';
        if (release.isEmpty) continue;
        final publishedAt = map?['publishedAt']?.toString() ?? '';
        if (v2 && release.startsWith('r2-')) {
          final files = await _loadV2Manifest(
            base,
            release,
            viaProxy: proxy,
            cancelToken: cancelToken,
          );
          return CodexReleaseInfo(
            release: release,
            publishedAt: publishedAt,
            dataBaseUrl: base,
            viaProxy: proxy,
            fromDiskCache: false,
            v2: true,
            v2Files: files,
          );
        }
        return CodexReleaseInfo(
          release: release,
          publishedAt: publishedAt,
          dataBaseUrl: base,
          viaProxy: proxy,
          fromDiskCache: false,
          v2: false,
        );
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? StateError('Unable to resolve CodexAtlas release pointer');
  }

  Future<Map<String, CodexV2FileMeta>> _loadV2Manifest(
    String dataBase,
    String release, {
    required bool viaProxy,
    CancelToken? cancelToken,
  }) async {
    final dir = await _releaseDir(release);
    final file = File(p.join(dir.path, 'manifest.json'));
    String rawText;
    if (await file.exists()) {
      rawText = await file.readAsString();
    } else {
      final path = 'v2/releases/$release/manifest.json';
      final resp = await _getFromBases(
        [
          '$dataBase/$path',
          if (!viaProxy) '$defaultProxyDataBase/$path',
        ],
        cancelToken: cancelToken,
      );
      rawText = _responseToText(resp.data);
      await file.writeAsString(rawText, flush: true);
    }
    final decoded = jsonDecode(rawText);
    if (decoded is! Map || decoded['files'] is! Map) {
      throw const FormatException('Invalid v2 manifest');
    }
    final files = <String, CodexV2FileMeta>{};
    for (final entry in (decoded['files'] as Map).entries) {
      final meta = entry.value;
      if (meta is! Map) continue;
      final hash = meta['sha256']?.toString() ?? '';
      final size = (meta['size'] as num?)?.toInt() ?? 0;
      if (hash.length == 64 && size > 0) {
        files[entry.key.toString()] = CodexV2FileMeta(sha256: hash, size: size);
      }
    }
    return files;
  }

  Future<String?> _loadLogicalText(
    CodexReleaseInfo release,
    String logicalPath, {
    bool optional = false,
    CancelToken? cancelToken,
  }) async {
    final normalized = logicalPath.replaceFirst(RegExp(r'^/+'), '');
    final dir = await _releaseDir(release.release);
    final cacheFile = File(p.join(dir.path, normalized));
    if (await cacheFile.exists()) {
      return cacheFile.readAsString();
    }

    try {
      String text;
      if (release.v2) {
        final meta = release.v2Files[normalized];
        if (meta == null) {
          if (optional) return null;
          throw StateError('Logical file $normalized missing in v2 manifest');
        }
        final objPath =
            'objects/sha256/${meta.sha256.substring(0, 2)}/${meta.sha256}.json';
        final urls = [
          '${release.dataBaseUrl}/$objPath',
          '$defaultProxyDataBase/v2/releases/${release.release}/$normalized',
        ];
        final resp = await _getFromBases(
          urls,
          responseType: ResponseType.bytes,
          cancelToken: cancelToken,
        );
        final bytes = _responseToBytes(resp.data);
        if (bytes.length != meta.size ||
            sha256.convert(bytes).toString() != meta.sha256) {
          throw StateError('CAS SHA-256 verification failed for $normalized');
        }
        text = utf8.decode(bytes);
      } else {
        final relPath = 'releases/${release.release}/$normalized';
        final urls = [
          '${release.dataBaseUrl}/$relPath',
          if (!release.viaProxy) '$defaultProxyDataBase/$relPath',
        ];
        final resp = await _getFromBases(urls, cancelToken: cancelToken);
        text = _responseToText(resp.data);
      }
      await cacheFile.parent.create(recursive: true);
      await cacheFile.writeAsString(text, flush: true);
      return text;
    } catch (e) {
      if (optional) return null;
      rethrow;
    }
  }

  /// 检查指定逻辑文件是否已在本地 release 缓存里。
  Future<bool> hasCachedBook(String codexId) async {
    if (_bookMemory.containsKey(codexId) && !_bookMemory[codexId]!.isOpeningPreview) {
      return true;
    }
    final release = _bootstrap?.release;
    if (release == null) return false;
    final dir = await _releaseDir(release.release);
    return File(p.join(dir.path, '$codexId.json')).exists();
  }

  /// 加载轻量化开场预览（用于首次拉取大书时 <0.3s 立即展示内容）。
  Future<CodexBookData?> loadOpeningPreview(
    CodexBookMeta meta, {
    CancelToken? cancelToken,
  }) async {
    final existing = _bookMemory[meta.id];
    if (existing != null) return existing;
    final boot = await bootstrap(cancelToken: cancelToken);
    if (meta.isExternal) return null;
    final raw = await _loadLogicalText(
      boot.release,
      'opening/${meta.id}.json',
      optional: true,
      cancelToken: cancelToken,
    );
    if (raw == null || raw.isEmpty) return null;
    final parsed = await _runParseBookJson(meta.id, raw, true);
    if (!_bookMemory.containsKey(meta.id)) {
      _bookMemory[meta.id] = parsed;
    }
    return _bookMemory[meta.id];
  }

  /// 加载完整法典 JSON（优先内存 -> 本地 release 磁盘缓存 -> R2/Proxy 下载并缓存）。
  Future<CodexBookData> loadBook(
    CodexBookMeta meta, {
    CancelToken? cancelToken,
  }) async {
    final existing = _bookMemory[meta.id];
    if (existing != null && !existing.isOpeningPreview) return existing;
    final inFlight = _bookInFlight[meta.id];
    if (inFlight != null) return inFlight;

    final future = _loadBookInternal(meta, cancelToken: cancelToken);
    _bookInFlight[meta.id] = future;
    try {
      final result = await future;
      _bookMemory[meta.id] = result;
      return result;
    } finally {
      if (_bookInFlight[meta.id] == future) {
        _bookInFlight.remove(meta.id);
      }
    }
  }

  Future<CodexBookData> _loadBookInternal(
    CodexBookMeta meta, {
    CancelToken? cancelToken,
  }) async {
    final boot = await bootstrap(cancelToken: cancelToken);
    String? raw;
    if (meta.isExternal) {
      try {
        final resp = await _getWithRetry(meta.dataUrl, cancelToken: cancelToken);
        raw = _responseToText(resp.data);
      } catch (_) {
        if (meta.fallbackDataUrl.isNotEmpty) {
          final fallbackName = meta.fallbackDataUrl.replaceFirst(
            RegExp(r'^/?data/'),
            '',
          );
          raw = await _loadLogicalText(
            boot.release,
            fallbackName,
            optional: true,
            cancelToken: cancelToken,
          );
        }
      }
    } else {
      raw = await _loadLogicalText(
        boot.release,
        '${meta.id}.json',
        cancelToken: cancelToken,
      );
    }
    if (raw == null || raw.isEmpty) {
      throw StateError('Unable to load codex ${meta.id}');
    }
    return _runParseBookJson(meta.id, raw, false);
  }

  /// 加载 V5 单画师画风重排索引（`artist_styles.json`）。
  Future<CodexArtistStyleIndex?> loadArtistStyles({
    CancelToken? cancelToken,
  }) async {
    if (_artistStyles != null) return _artistStyles;
    if (_artistStylesLoad != null) return _artistStylesLoad;
    final future = _loadArtistStylesInternal(cancelToken: cancelToken);
    _artistStylesLoad = future;
    try {
      return await future;
    } finally {
      if (_artistStylesLoad == future) _artistStylesLoad = null;
    }
  }

  Future<CodexArtistStyleIndex?> _loadArtistStylesInternal({
    CancelToken? cancelToken,
  }) async {
    final boot = await bootstrap(cancelToken: cancelToken);
    final raw = await _loadLogicalText(
      boot.release,
      'artist_styles.json',
      optional: true,
      cancelToken: cancelToken,
    );
    if (raw == null || raw.isEmpty) return null;
    final index = await _runParseArtistStyles(raw);
    _artistStyles = index;
    return index;
  }

  /// 按需加载某画师的 Kaloscope 3.0 相近画风画师分片（53KB）。
  Future<List<CodexNearArtist>> loadNearArtists(
    int artistIndex, {
    required Map<String, CodexEntry> v5EntryMap,
    CancelToken? cancelToken,
  }) async {
    final styles = await loadArtistStyles(cancelToken: cancelToken);
    if (styles == null ||
        styles.nearRevision.isEmpty ||
        artistIndex < 0 ||
        artistIndex >= styles.artists.length) {
      return const [];
    }
    final shardIdx = artistIndex ~/ styles.nearShard;
    final shardKey = '${styles.nearRevision}/$shardIdx';
    var shard = _nearShards[shardKey];
    if (shard == null) {
      final boot = await bootstrap(cancelToken: cancelToken);
      final raw = await _loadLogicalText(
        boot.release,
        'artist_styles_near/${styles.nearRevision}/$shardIdx.json',
        optional: true,
        cancelToken: cancelToken,
      );
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      shard = [
        for (final row in decoded)
          if (row is List)
            [
              for (final item in row)
                if (item is num)
                  item.toInt()
                else if (item is List && item.isNotEmpty && item.first is num)
                  (item.first as num).toInt(),
            ]
          else
            const <int>[],
      ];
      _nearShards[shardKey] = shard;
    }
    final offset = artistIndex - shardIdx * styles.nearShard;
    if (offset < 0 || offset >= shard.length) return const [];
    final out = <CodexNearArtist>[];
    for (final nearIdx in shard[offset]) {
      if (out.length >= 20) break;
      if (nearIdx < 0 || nearIdx >= styles.artists.length) continue;
      final nearArtist = styles.artists[nearIdx];
      final entry =
          v5EntryMap[nearArtist.canonicalEntryId] ??
          v5EntryMap[nearArtist.entryId];
      if (entry == null || !entry.hasImage) continue;
      final group = styles.groupForArtist(nearArtist);
      out.add(
        CodexNearArtist(
          artistIndex: nearIdx,
          entryId: entry.id,
          title: entry.title,
          tags: entry.tags,
          groupName: group?.name ?? '',
          post: nearArtist.post,
          image: entry.image,
          assetRev: entry.assetRev,
        ),
      );
    }
    return out;
  }

  /// 加载画风串反查表（`artist_strings.json`）。
  Future<CodexArtistStringsIndex> loadArtistStrings({
    CancelToken? cancelToken,
  }) async {
    if (_artistStrings != null) return _artistStrings!;
    if (_artistStringsLoad != null) return _artistStringsLoad!;
    final future = _loadArtistStringsInternal(cancelToken: cancelToken);
    _artistStringsLoad = future;
    try {
      return await future;
    } finally {
      if (_artistStringsLoad == future) _artistStringsLoad = null;
    }
  }

  Future<CodexArtistStringsIndex> _loadArtistStringsInternal({
    CancelToken? cancelToken,
  }) async {
    final boot = await bootstrap(cancelToken: cancelToken);
    final raw = await _loadLogicalText(
      boot.release,
      'artist_strings.json',
      optional: true,
      cancelToken: cancelToken,
    );
    if (raw == null || raw.isEmpty) {
      return CodexArtistStringsIndex(byArtistKey: const {});
    }
    final idx = await _runParseArtistStrings(raw);
    _artistStrings = idx;
    return idx;
  }

  /// 加载 Tag 中文对照词库（`tag_zh/core.json` + 对应法典增量词表）。
  Future<Map<String, String>> loadTagZh(
    String codexId, {
    CancelToken? cancelToken,
  }) async {
    final boot = await bootstrap(cancelToken: cancelToken);
    if (!_tagZhCache.containsKey('core')) {
      final coreRaw = await _loadLogicalText(
        boot.release,
        'tag_zh/core.json',
        optional: true,
        cancelToken: cancelToken,
      );
      _tagZhCache['core'] = coreRaw != null && coreRaw.isNotEmpty
          ? await _runParseTagZh(coreRaw)
          : const {};
    }
    if (!_tagZhCache.containsKey(codexId)) {
      final bookRaw = await _loadLogicalText(
        boot.release,
        'tag_zh/$codexId.json',
        optional: true,
        cancelToken: cancelToken,
      );
      _tagZhCache[codexId] = bookRaw != null && bookRaw.isNotEmpty
          ? await _runParseTagZh(bookRaw)
          : const {};
    }
    return {...?_tagZhCache['core'], ...?_tagZhCache[codexId]};
  }

  /// 下载 PNG 原图并经现有 `UnifiedMetadataParser` 解析 NAI 生成参数。
  Future<NaiImageMetadata?> parseOriginalMetadata(
    CodexEntry entry, {
    int mediaIndex = 0,
    CodexBookMeta? book,
    CancelToken? cancelToken,
  }) async {
    final list = entry.normalizedImages;
    if (list.isEmpty) return null;
    final media = list[mediaIndex.clamp(0, list.length - 1)];
    if (!media.hasOriginal || media.original.isEmpty) return null;
    final url = imageUrl(
      entry.effectiveAssetCodexId,
      media.original,
      original: true,
      assetRev: entry.assetRev,
      book: book,
    );
    if (url.isEmpty) return null;
    final resp = await _getWithRetry(
      url,
      responseType: ResponseType.bytes,
      cancelToken: cancelToken,
    );
    final bytes = _responseToBytes(resp.data);
    final result = await _runParseImageMetadata(bytes);
    return result.success ? result.metadata : null;
  }

  /// 构建缩略图或原图完整 URL（严格对齐原站 `assets/app/media.js`）。
  String imageUrl(
    String codexId,
    String file, {
    bool original = false,
    String assetRev = '',
    CodexBookMeta? book,
  }) {
    if (file.isEmpty) return '';
    if (file.startsWith('http://') || file.startsWith('https://')) {
      return _withRev(file, assetRev);
    }
    final encodedFile = file.split('/').map(Uri.encodeComponent).join('/');
    if (book != null && book.assetPathMode == 'relative') {
      final base = book.assetBaseUrl.replaceAll(RegExp(r'/+$'), '');
      final joined = base.isEmpty ? encodedFile : '$base/$encodedFile';
      return _withRev(joined, assetRev);
    }
    final media = _bootstrap?.media ?? const CodexMediaConfig();
    final base = media.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final prefix = original ? media.originalPrefix : media.imagePrefix;
    final encodedCodex = Uri.encodeComponent(codexId);
    final full = '$base/$prefix/$encodedCodex/$encodedFile';
    return _withRev(full, assetRev);
  }

  String _withRev(String url, String rev) {
    if (rev.isEmpty) return url;
    final sep = url.contains('?') ? '&' : '?';
    return '$url${sep}v=${Uri.encodeQueryComponent(rev)}';
  }

  // ============ 网络重试与缓存管理 ============

  Future<Response<dynamic>> _getFromBases(
    List<String> urls, {
    ResponseType responseType = ResponseType.plain,
    CancelToken? cancelToken,
  }) async {
    Object? lastError;
    for (final url in urls) {
      try {
        return await _getWithRetry(
          url,
          responseType: responseType,
          cancelToken: cancelToken,
        );
      } catch (e) {
        if (e is DioException && e.type == DioExceptionType.cancel) rethrow;
        lastError = e;
      }
    }
    throw lastError ?? StateError('All endpoints failed');
  }

  Future<Response<dynamic>> _getWithRetry(
    String url, {
    ResponseType responseType = ResponseType.plain,
    bool noCache = false,
    CancelToken? cancelToken,
  }) async {
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        return await _dio.get<dynamic>(
          url,
          options: Options(
            responseType: responseType,
            headers: {
              ..._requestHeaders,
              if (noCache) 'Cache-Control': 'no-cache',
            },
          ),
          cancelToken: cancelToken,
        );
      } on DioException catch (e) {
        if (e.type == DioExceptionType.cancel) rethrow;
        lastError = e;
        if (attempt < 2) {
          await Future<void>.delayed(Duration(milliseconds: 280 * (attempt + 1)));
        }
      }
    }
    throw lastError ?? StateError('Request failed: $url');
  }

  Future<void> _persistLastReleaseMeta(CodexReleaseInfo release) async {
    try {
      final root = await _rootCacheDir();
      final metaFile = File(p.join(root.path, 'last_release.json'));
      await metaFile.writeAsString(
        jsonEncode({
          'release': release.release,
          'publishedAt': release.publishedAt,
          'dataBaseUrl': release.dataBaseUrl,
          'viaProxy': release.viaProxy,
          'v2': release.v2,
        }),
        flush: true,
      );
    } catch (_) {}
  }

  Future<CodexBootstrapData?> _loadLastCachedBootstrap() async {
    try {
      final root = await _rootCacheDir();
      final metaFile = File(p.join(root.path, 'last_release.json'));
      if (!await metaFile.exists()) return null;
      final meta = _decodeJsonMap(await metaFile.readAsString());
      final releaseId = meta?['release']?.toString() ?? '';
      if (releaseId.isEmpty) return null;
      final dir = await _releaseDir(releaseId);
      final codexFile = File(p.join(dir.path, 'codexes.json'));
      if (!await codexFile.exists()) return null;
      final codexes = _parseCodexesList(await codexFile.readAsString());
      final mediaFile = File(p.join(dir.path, 'media.json'));
      final aboutFile = File(p.join(dir.path, 'about.json'));
      final media = _parseMediaConfig(
        await mediaFile.exists() ? await mediaFile.readAsString() : null,
      );
      final about = _parseAboutInfo(
        await aboutFile.exists() ? await aboutFile.readAsString() : null,
      );
      registerCodexAtlasImageHost(media.baseUrl);
      final release = CodexReleaseInfo(
        release: releaseId,
        publishedAt: meta?['publishedAt']?.toString() ?? '',
        dataBaseUrl: meta?['dataBaseUrl']?.toString() ?? defaultR2DataBase,
        viaProxy: meta?['viaProxy'] == true,
        fromDiskCache: true,
        v2: meta?['v2'] == true,
      );
      return CodexBootstrapData(
        release: release,
        codexes: List.unmodifiable(codexes),
        media: media,
        about: about,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _pruneOldReleaseDirs(String keepRelease) async {
    try {
      final root = await _rootCacheDir();
      final releasesRoot = Directory(p.join(root.path, 'releases'));
      if (!await releasesRoot.exists()) return;
      final keepSafe = keepRelease.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      await for (final entity in releasesRoot.list()) {
        if (entity is Directory && p.basename(entity.path) != keepSafe) {
          await entity.delete(recursive: true);
        }
      }
    } catch (_) {}
  }

  List<CodexBookMeta> _parseCodexesList(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final out = <CodexBookMeta>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final id = map['id']?.toString().trim() ?? '';
      if (id.isEmpty) continue;
      out.add(
        CodexBookMeta(
          id: id,
          type: CodexVolumeType.fromKey(map['type']?.toString()),
          title: (map['selectorTitle'] ?? map['title'])?.toString() ?? id,
          version: map['version']?.toString() ?? '',
          author: map['author']?.toString() ?? '',
          entryCount: (map['entryCount'] as num?)?.toInt() ?? 0,
          imagedCount: (map['imagedCount'] as num?)?.toInt() ?? 0,
          hasOriginal: map['hasOriginal'] == true,
          originalSections: [
            for (final s in (map['originalSections'] as List? ?? const []))
              s.toString(),
          ],
          nsfw: map['nsfw'] == true,
          exampleModel: map['exampleModel']?.toString() ?? '',
          source: map['source']?.toString() ?? '',
          dataUrl: map['dataUrl']?.toString() ?? '',
          fallbackDataUrl: map['fallbackDataUrl']?.toString() ?? '',
          assetBaseUrl: map['assetBaseUrl']?.toString() ?? '',
          assetPathMode: map['assetPathMode']?.toString() ?? 'codex',
          cover: map['cover']?.toString() ?? '',
          coverRev: map['coverRev']?.toString() ?? '',
          updateFilters: [
            for (final u in (map['updateFilters'] as List? ?? const []))
              if (u is Map)
                CodexUpdateFilter(
                  id: u['id']?.toString() ?? '',
                  label: u['label']?.toString() ?? u['id']?.toString() ?? '',
                  latest: u['latest'] == true,
                ),
          ],
          tree: map['tree'] is List
              ? _parseTreeList(map['tree'] as List)
              : const [],
          aliases: [
            for (final a in (map['aliases'] as List? ?? const [])) a.toString(),
          ],
        ),
      );
    }
    return out;
  }

  CodexMediaConfig _parseMediaConfig(String? raw) {
    final map = _decodeJsonMap(raw);
    if (map == null) return const CodexMediaConfig();
    return CodexMediaConfig(
      baseUrl: map['baseUrl']?.toString().trim().isNotEmpty == true
          ? map['baseUrl'].toString().trim()
          : defaultMediaBase,
      imagePrefix: map['imagePrefix']?.toString().trim().isNotEmpty == true
          ? map['imagePrefix'].toString().trim()
          : 'images',
      originalPrefix:
          map['originalPrefix']?.toString().trim().isNotEmpty == true
          ? map['originalPrefix'].toString().trim()
          : 'originals',
    );
  }

  CodexAboutInfo _parseAboutInfo(String? raw) {
    final map = _decodeJsonMap(raw);
    if (map == null) return const CodexAboutInfo();
    return CodexAboutInfo(
      intro: map['intro']?.toString() ?? '',
      links: [
        for (final rawLink in (map['links'] as List? ?? const []))
          if (rawLink is Map)
            CodexAboutLink(
              label: rawLink['label']?.toString() ?? '',
              url: rawLink['url']?.toString() ?? '',
              desc: rawLink['desc']?.toString() ?? '',
            ),
      ],
      credits: [
        for (final c in (map['credits'] as List? ?? const [])) c.toString(),
      ],
      tips: [
        for (final t in (map['tips'] as List? ?? const [])) t.toString(),
      ],
    );
  }

  Map<String, dynamic>? _decodeJsonMap(Object? data) {
    if (data == null) return null;
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return null;
  }

  String _responseToText(Object? data) {
    if (data is String) return data;
    if (data is Uint8List) return utf8.decode(data);
    if (data is List<int>) return utf8.decode(data);
    return jsonEncode(data);
  }

  Uint8List _responseToBytes(Object? data) {
    if (data is Uint8List) return data;
    if (data is List<int>) return Uint8List.fromList(data);
    if (data is String) return Uint8List.fromList(utf8.encode(data));
    return Uint8List(0);
  }
}
