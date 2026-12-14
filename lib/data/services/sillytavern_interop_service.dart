import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../models/game_world.dart';
import '../models/text_studio/text_studio_models.dart';

/// 酒馆角色卡导入结果（CCv2 / CCv3 PNG、`.charx` ZIP 或独立 JSON）。
class SillyTavernCardImportResult {
  const SillyTavernCardImportResult({
    required this.scenario,
    this.loreGroup,
    this.loreEntries = const [],
    this.regexRules = const [],
    this.coverBytes,
    this.coverExtension = 'png',
    this.warnings = const [],
  });

  final TextScenarioTemplate scenario;
  final TextLorebookGroup? loreGroup;
  final List<TextLorebookEntry> loreEntries;
  final List<TextRegexRule> regexRules;
  final Uint8List? coverBytes;
  final String coverExtension;
  final List<String> warnings;
}

/// 酒馆 Chat Completion Preset 导入结果（仅生成静态顶部模块，绝不插历史中间破坏前缀缓存）。
class SillyTavernPresetImportResult {
  const SillyTavernPresetImportResult({
    required this.preset,
    this.skippedMarkerCount = 0,
    this.downgradedDepthCount = 0,
    this.unsupportedMacros = const [],
  });

  final TextSamplingPreset preset;
  final int skippedMarkerCount;
  final int downgradedDepthCount;
  final List<String> unsupportedMacros;
}

/// 零新增依赖的 SillyTavern 生态互操作解析与导出服务。
class SillyTavernInteropService {
  static const int _maxArchiveFiles = 200;
  static const int _maxSingleFileBytes = 15 * 1024 * 1024;
  static const int _maxTotalUncompressedBytes = 50 * 1024 * 1024;
  static const int _maxPngBytes = 20 * 1024 * 1024;

  static final _statusBarHintRe = RegExp(
    r'(<status>|\[HP|\bMVU\b|好感度|状态栏|status\s*bar|json\s*patch)',
    caseSensitive: false,
  );
  static final _domHtmlRe = RegExp(
    r'<\s*(script|style|div|iframe|svg|table|span|link)\b',
    caseSensitive: false,
  );
  static final _unsupportedMacroRe = RegExp(
    r'\{\{\s*(getvar|setvar|addvar|trim|random|roll|pick|outlet|comment|//)[^}]*\}\}',
    caseSensitive: false,
  );

  /// 自动判别 PNG (CCv2/CCv3) / `.charx` (ZIP) / 角色卡 JSON 并映射为 Studio 剧本与世界书。
  static SillyTavernCardImportResult parseCharacterCardBytes(
    Uint8List bytes, {
    required String fileName,
    required String Function() idGenerator,
  }) {
    if (bytes.isEmpty) {
      throw const FormatException('Empty card file');
    }
    if (_isPng(bytes)) {
      if (bytes.length > _maxPngBytes) {
        throw const FormatException('PNG card exceeds 20 MB safety limit');
      }
      final extracted = _extractPngCardJson(bytes);
      final decoded = jsonDecode(extracted.jsonText);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid JSON inside PNG card chunk');
      }
      return _mapCardJson(
        decoded,
        sourceFormat: extracted.isV3 ? 'st_v3' : 'st_v2',
        coverBytes: bytes,
        coverExtension: 'png',
        idGenerator: idGenerator,
      );
    }
    if (_isZip(bytes) || fileName.toLowerCase().endsWith('.charx')) {
      return _parseCharxZip(bytes, idGenerator: idGenerator);
    }
    final text = utf8.decode(bytes, allowMalformed: false);
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Unsupported JSON card root structure');
    }
    final spec = (decoded['spec'] as String?) ?? '';
    final fmt = spec == 'chara_card_v3' ? 'st_v3' : 'st_v2';
    return _mapCardJson(decoded, sourceFormat: fmt, idGenerator: idGenerator);
  }

  static bool _isPng(Uint8List b) =>
      b.length >= 8 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47 &&
      b[4] == 0x0D &&
      b[5] == 0x0A &&
      b[6] == 0x1A &&
      b[7] == 0x0A;

  static bool _isZip(Uint8List b) =>
      b.length >= 4 &&
      b[0] == 0x50 &&
      b[1] == 0x4B &&
      b[2] == 0x03 &&
      b[3] == 0x04;

  static ({String jsonText, bool isV3}) _extractPngCardJson(Uint8List bytes) {
    final bd = ByteData.sublistView(bytes);
    var offset = 8;
    String? ccv3Payload;
    String? charaPayload;

    while (offset + 12 <= bytes.length) {
      final length = bd.getUint32(offset, Endian.big);
      final type = String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));
      final dataStart = offset + 8;
      final dataEnd = dataStart + length;
      if (dataEnd + 4 > bytes.length) break;
      final data = bytes.sublist(dataStart, dataEnd);

      if (type == 'tEXt') {
        final nul = data.indexOf(0);
        if (nul > 0 && nul < data.length - 1) {
          final kw = latin1.decode(data.sublist(0, nul)).toLowerCase();
          if (kw == 'ccv3' || kw == 'chara') {
            final text = latin1.decode(data.sublist(nul + 1));
            if (kw == 'ccv3') {
              ccv3Payload = text;
            } else {
              charaPayload = text;
            }
          }
        }
      } else if (type == 'iTXt') {
        final nul = data.indexOf(0);
        if (nul > 0 && nul + 3 < data.length) {
          final kw = latin1.decode(data.sublist(0, nul)).toLowerCase();
          if (kw == 'ccv3' || kw == 'chara') {
            final compFlag = data[nul + 1];
            // skip compressionMethod (1 byte), languageTag\0, translatedKeyword\0
            final cursor = nul + 3;
            final langEnd = data.indexOf(0, cursor);
            if (langEnd >= 0) {
              final transEnd = data.indexOf(0, langEnd + 1);
              if (transEnd >= 0 && transEnd + 1 < data.length) {
                var rawPayload = data.sublist(transEnd + 1);
                if (compFlag == 1) {
                  rawPayload = Uint8List.fromList(
                    const ZLibDecoder().decodeBytes(rawPayload),
                  );
                }
                final text = utf8.decode(rawPayload, allowMalformed: true);
                if (kw == 'ccv3') {
                  ccv3Payload = text;
                } else {
                  charaPayload = text;
                }
              }
            }
          }
        }
      } else if (type == 'IEND') {
        break;
      }
      offset = dataEnd + 4;
    }

    String decodeB64Json(String raw) {
      final trimmed = raw.trim();
      if (trimmed.startsWith('{')) return trimmed;
      final normalized = base64.normalize(
        trimmed.replaceAll(RegExp(r'\s+'), ''),
      );
      return utf8.decode(base64.decode(normalized));
    }

    if (ccv3Payload != null) {
      try {
        return (jsonText: decodeB64Json(ccv3Payload), isV3: true);
      } catch (_) {
        // fallback to chara chunk
      }
    }
    if (charaPayload != null) {
      return (jsonText: decodeB64Json(charaPayload), isV3: false);
    }
    throw const FormatException(
      'PNG does not contain SillyTavern ccv3 or chara metadata chunk',
    );
  }

  static bool _isUnsafeZipPath(String rawName) {
    final normalized = rawName.replaceAll('\\', '/');
    if (normalized.startsWith('/') ||
        RegExp(r'^[a-zA-Z]:').hasMatch(normalized)) {
      return true;
    }
    final parts = normalized.split('/');
    return parts.any((seg) => seg == '..');
  }

  static SillyTavernCardImportResult _parseCharxZip(
    Uint8List bytes, {
    required String Function() idGenerator,
  }) {
    final archive = ZipDecoder().decodeBytes(bytes, verify: false);
    if (archive.length > _maxArchiveFiles) {
      throw const FormatException(
        'CharX archive exceeds 200 files safety limit',
      );
    }
    var totalUncompressed = 0;
    ArchiveFile? cardFile;
    final assetFiles = <String, ArchiveFile>{};

    for (final file in archive) {
      if (_isUnsafeZipPath(file.name)) {
        throw FormatException('Unsafe path inside CharX archive: ${file.name}');
      }
      if (!file.isFile) continue;
      if (file.size > _maxSingleFileBytes) {
        throw FormatException('CharX entry exceeds 15 MB limit: ${file.name}');
      }
      totalUncompressed += file.size;
      if (totalUncompressed > _maxTotalUncompressedBytes) {
        throw const FormatException('CharX archive exceeds 50 MB total limit');
      }
      final lower = file.name.replaceAll('\\', '/').toLowerCase();
      if (lower == 'card.json') {
        cardFile = file;
      } else {
        assetFiles[lower] = file;
      }
    }
    if (cardFile == null) {
      throw const FormatException('CharX archive missing card.json');
    }
    final cardContent = cardFile.content;
    final cardBytes = cardContent is Uint8List
        ? cardContent
        : Uint8List.fromList(cardContent as List<int>);
    final decoded = jsonDecode(utf8.decode(cardBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid card.json inside CharX archive');
    }

    // Extract main cover image from data.assets if available
    Uint8List? coverBytes;
    var coverExt = 'png';
    final data = decoded['data'] is Map<String, dynamic>
        ? decoded['data'] as Map<String, dynamic>
        : decoded;
    final assets = data['assets'];
    String? preferredAssetPath;
    if (assets is List) {
      for (final item in assets.whereType<Map<String, dynamic>>()) {
        final type = (item['type'] as String?)?.toLowerCase() ?? '';
        final name = (item['name'] as String?)?.toLowerCase() ?? '';
        final uri = (item['uri'] as String?) ?? '';
        if (uri.toLowerCase().startsWith('embeded://')) {
          final rel = uri.substring('embeded://'.length).toLowerCase();
          if (type == 'icon' && name == 'main') {
            preferredAssetPath = rel;
            break;
          }
          preferredAssetPath ??= rel;
        }
      }
    }
    ArchiveFile? coverEntry;
    if (preferredAssetPath != null &&
        assetFiles.containsKey(preferredAssetPath)) {
      coverEntry = assetFiles[preferredAssetPath];
    } else {
      for (final kv in assetFiles.entries) {
        if (kv.key.endsWith('.png') ||
            kv.key.endsWith('.jpg') ||
            kv.key.endsWith('.jpeg') ||
            kv.key.endsWith('.webp')) {
          coverEntry = kv.value;
          break;
        }
      }
    }
    if (coverEntry != null) {
      final raw = coverEntry.content;
      coverBytes = raw is Uint8List
          ? raw
          : Uint8List.fromList(raw as List<int>);
      final ext = p
          .extension(coverEntry.name)
          .replaceFirst('.', '')
          .toLowerCase();
      if (ext.isNotEmpty) coverExt = ext;
    }

    final skippedAssets = assetFiles.length - (coverEntry != null ? 1 : 0);
    final extraWarnings = skippedAssets > 0
        ? <String>['CharX 压缩包内其余 $skippedAssets 项非封面内嵌资产未自动提取，可在设定库中按需手动导入']
        : const <String>[];

    return _mapCardJson(
      decoded,
      sourceFormat: 'charx',
      coverBytes: coverBytes,
      coverExtension: coverExt,
      extraWarnings: extraWarnings,
      idGenerator: idGenerator,
    );
  }

  static SillyTavernCardImportResult _mapCardJson(
    Map<String, dynamic> root, {
    required String sourceFormat,
    Uint8List? coverBytes,
    String coverExtension = 'png',
    List<String> extraWarnings = const [],
    required String Function() idGenerator,
  }) {
    final data = root['data'] is Map<String, dynamic>
        ? root['data'] as Map<String, dynamic>
        : root;
    final name = ((data['name'] as String?) ?? '').trim();
    final safeTitle = name.isEmpty ? 'Imported Character Card' : name;
    final creator = ((data['creator'] as String?) ?? '').trim();
    final creatorNotes = _pickCreatorNotes(data);
    final rawTags = data['tags'];
    final tagsStr = rawTags is List
        ? rawTags
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .join(', ')
        : (rawTags?.toString().trim() ?? '');

    final description = ((data['description'] as String?) ?? '').trim();
    final personality = ((data['personality'] as String?) ?? '').trim();
    final scenario = ((data['scenario'] as String?) ?? '').trim();
    final mesExample = ((data['mes_example'] as String?) ?? '').trim();

    final memParts = <String>[];
    if (description.isNotEmpty || personality.isNotEmpty) {
      final charSec = [
        if (description.isNotEmpty) description,
        if (personality.isNotEmpty) '性格特征：$personality',
      ].join('\n\n');
      memParts.add('【角色设定 · $safeTitle】\n$charSec');
    }
    if (scenario.isNotEmpty) {
      memParts.add('【初始场景】\n$scenario');
    }
    if (mesExample.isNotEmpty) {
      memParts.add('【对话风格参考】\n$mesExample');
    }

    final sysPrompt = ((data['system_prompt'] as String?) ?? '').trim();
    final postHist = ((data['post_history_instructions'] as String?) ?? '')
        .trim();
    final directorParts = <String>[
      if (sysPrompt.isNotEmpty) sysPrompt,
      if (postHist.isNotEmpty) postHist,
    ];

    final opening = ((data['first_mes'] as String?) ?? '').trim();
    final altGreetings = ((data['alternate_greetings'] as List?) ?? const [])
        .map((e) => e.toString().trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);

    final warnings = <String>[...extraWarnings];

    // Embedded character_book
    TextLorebookGroup? loreGroup;
    final loreEntries = <TextLorebookEntry>[];
    final charBook = data['character_book'];
    if (charBook is Map<String, dynamic>) {
      final rawEntries = charBook['entries'];
      final parsed = _parseLoreEntriesRaw(
        rawEntries,
        idGenerator: idGenerator,
        groupId: null,
      );
      if (parsed.isNotEmpty) {
        final gid = 'grp_${idGenerator()}';
        final bookName = ((charBook['name'] as String?) ?? '').trim();
        loreGroup = TextLorebookGroup(
          id: gid,
          name: bookName.isNotEmpty ? bookName : '《$safeTitle》世界书',
          description: '导入自 $sourceFormat',
          kind: TextCodexPackKind.lorebook,
          createdAt: DateTime.now(),
        );
        for (final entry in parsed) {
          loreEntries.add(entry.copyWith(groupId: gid, clearStoryId: true));
        }
      }
    }

    // Embedded extensions.regex_scripts (skip DOM/HTML scripts safely!)
    final regexRules = <TextRegexRule>[];
    var skippedDomScripts = 0;
    final extensions = data['extensions'];
    if (extensions is Map<String, dynamic>) {
      final rawScripts = extensions['regex_scripts'];
      if (rawScripts is List) {
        for (final item in rawScripts.whereType<Map<String, dynamic>>()) {
          final findRegex = ((item['findRegex'] as String?) ?? '').trim();
          final replaceStr = (item['replaceString'] as String?) ?? '';
          if (findRegex.isEmpty) continue;
          if (_domHtmlRe.hasMatch(replaceStr)) {
            skippedDomScripts++;
            continue;
          }
          final scriptName = ((item['scriptName'] as String?) ?? '').trim();
          final stripped = _stripSlashRegex(findRegex);
          regexRules.add(
            TextRegexRule(
              id: 'rx_${idGenerator()}',
              name: scriptName.isEmpty ? '酒馆正则规则' : scriptName,
              pattern: stripped.pattern,
              replacement: replaceStr,
              caseInsensitive: stripped.caseInsensitive,
              stage: TextRegexStage.displayOnly,
              enabled: item['disabled'] != true,
            ),
          );
        }
      }
    }
    if (skippedDomScripts > 0) {
      warnings.add(
        '已自动跳过 $skippedDomScripts 条含 HTML/DOM 魔改的酒馆正则脚本（动态面板请使用原生组件维护）',
      );
    }

    final combinedForDetect = [
      description,
      sysPrompt,
      postHist,
      for (final e in loreEntries) e.content,
    ].join('\n');
    final hasStatusBar = _statusBarHintRe.hasMatch(combinedForDetect);

    final summaryDesc = creatorNotes.isNotEmpty
        ? _clip(creatorNotes, 140)
        : (scenario.isNotEmpty
              ? _clip(scenario, 140)
              : _clip(description, 140));

    final scenarioId = 'scn_${idGenerator()}';
    final template = TextScenarioTemplate(
      id: scenarioId,
      mode: TextStoryMode.adventure,
      title: safeTitle,
      description: summaryDesc,
      folder: '酒馆导入',
      genre: '',
      tags: tagsStr,
      memory: memParts.join('\n\n'),
      authorsNote: directorParts.join('\n\n'),
      opening: opening,
      alternateOpenings: altGreetings,
      characterName: safeTitle,
      creator: creator,
      creatorNotes: creatorNotes,
      sourceFormat: sourceFormat,
      linkedLoreGroupId: loreGroup?.id,
      hasLegacyStatusBar: hasStatusBar,
      supportedEngines: const [
        TextStoryEngine.thirdParty,
        TextStoryEngine.officialNai,
      ],
      boardBlueprint: hasStatusBar ? '原卡含文本状态栏规则：开局后可委派组件维护转译为原生动态面板' : '',
      isCustom: true,
    );

    return SillyTavernCardImportResult(
      scenario: template,
      loreGroup: loreGroup,
      loreEntries: List.unmodifiable(loreEntries),
      regexRules: List.unmodifiable(regexRules),
      coverBytes: coverBytes,
      coverExtension: coverExtension,
      warnings: List.unmodifiable(warnings),
    );
  }

  static String _pickCreatorNotes(Map<String, dynamic> data) {
    final multi = data['creator_notes_multilingual'];
    if (multi is Map) {
      for (final k in const ['zh', 'zh-CN', 'zh-Hans', 'en']) {
        final v = multi[k];
        if (v is String && v.trim().isNotEmpty) return v.trim();
      }
    }
    return ((data['creator_notes'] as String?) ?? '').trim();
  }

  static ({String pattern, bool caseInsensitive}) _stripSlashRegex(String raw) {
    final m = RegExp(r'^/(.+)/([a-zA-Z]*)$').firstMatch(raw);
    if (m != null) {
      return (pattern: m.group(1)!, caseInsensitive: m.group(2)!.contains('i'));
    }
    return (pattern: raw, caseInsensitive: true);
  }

  static String _clip(String s, int maxLen) {
    final compact = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (compact.length <= maxLen) return compact;
    return '${compact.substring(0, maxLen)}…';
  }

  /// 兼容解析 SillyTavern World Info `.json`（`entries` Map 或 List）与 W.O.F / NAI `.lorebook`。
  static ({String name, GameWorld world}) readBook(
    String raw, {
    required String Function() idGenerator,
  }) {
    final data = jsonDecode(raw);
    final meta = data is Map<String, dynamic>
        ? data
        : const <String, dynamic>{};
    final entries = _parseLoreEntriesRaw(
      data is List ? data : meta['entries'] ?? meta['lorebook'],
      idGenerator: idGenerator,
    );
    return (
      name: (meta['name'] as String? ?? '').trim(),
      world: GameWorld(
        entries: entries,
        categories: LorebookCategories.normalizeList(
          (meta['categories'] as List? ?? const []).whereType<String>(),
        ),
        icons: LorebookCategories.normalizeIconMap(
          Map<String, String>.from(meta['categoryIcons'] ?? {}),
        ),
        actorCategory: meta['actorCategory'] ?? '角色',
      ),
    );
  }

  static List<TextLorebookEntry> parseWorldInfoJson(
    String rawJson, {
    required String Function() idGenerator,
    String? storyId,
    String? groupId,
  }) {
    final decoded = jsonDecode(rawJson);
    dynamic rawEntries;
    if (decoded is List) {
      rawEntries = decoded;
    } else if (decoded is Map<String, dynamic>) {
      rawEntries = decoded['entries'] ?? decoded['lorebook'];
    }
    return _parseLoreEntriesRaw(
      rawEntries,
      idGenerator: idGenerator,
      storyId: storyId,
      groupId: groupId,
    );
  }

  static List<TextLorebookEntry> _parseLoreEntriesRaw(
    dynamic rawEntries, {
    required String Function() idGenerator,
    String? storyId,
    String? groupId,
  }) {
    final items = <Map<String, dynamic>>[];
    if (rawEntries is List) {
      items.addAll(rawEntries.whereType<Map<String, dynamic>>());
    } else if (rawEntries is Map) {
      for (final v in rawEntries.values) {
        if (v is Map<String, dynamic>) items.add(v);
      }
    }
    if (items.isEmpty) return const [];

    final out = <TextLorebookEntry>[];
    for (final raw in items) {
      final ext = raw['extensions'] is Map<String, dynamic>
          ? raw['extensions'] as Map<String, dynamic>
          : const <String, dynamic>{};
      // Merge SillyTavern/CCv3 extensions cleanly into flat map for TextLorebookEntry.fromJson
      final merged = <String, dynamic>{
        ...raw,
        // The receiving library assigns IDs and owns local artwork.
        'id': '', 'illustration': null,
        if (!raw.containsKey('caseSensitive') &&
            !raw.containsKey('case_sensitive') &&
            (ext.containsKey('case_sensitive') ||
                ext.containsKey('caseSensitive')))
          'caseSensitive': ext['case_sensitive'] ?? ext['caseSensitive'],
        if (!raw.containsKey('selectiveLogic') &&
            ext.containsKey('selectiveLogic'))
          'selectiveLogic': ext['selectiveLogic'],
        if (!raw.containsKey('matchWholeWords') &&
            !raw.containsKey('match_whole_words') &&
            ext.containsKey('match_whole_words'))
          'matchWholeWords': ext['match_whole_words'],
        if (!raw.containsKey('sticky') && ext.containsKey('sticky'))
          'sticky': ext['sticky'],
        if (!raw.containsKey('cooldown') && ext.containsKey('cooldown'))
          'cooldown': ext['cooldown'],
        if (!raw.containsKey('delay') && ext.containsKey('delay'))
          'delay': ext['delay'],
        if (!raw.containsKey('excludeRecursion') &&
            !raw.containsKey('exclude_recursion') &&
            ext.containsKey('exclude_recursion'))
          'excludeRecursion': ext['exclude_recursion'],
        if (!raw.containsKey('preventRecursion') &&
            !raw.containsKey('prevent_recursion') &&
            ext.containsKey('prevent_recursion'))
          'preventRecursion': ext['prevent_recursion'],
        if (!raw.containsKey('delayUntilRecursion') &&
            !raw.containsKey('delay_until_recursion') &&
            ext.containsKey('delay_until_recursion'))
          'delayUntilRecursion': ext['delay_until_recursion'],
      };
      if (raw['selective'] == false) {
        merged['secondaryKeys'] = const <String>[];
        merged['secondary_keys'] = const <String>[];
        merged['keysecondary'] = const <String>[];
      }
      var entry = TextLorebookEntry.fromJson(merged);
      if (entry.name.trim().isEmpty &&
          entry.content.trim().isEmpty &&
          entry.keys.isEmpty) {
        continue;
      }
      final fallbackName = entry.name.trim().isNotEmpty
          ? entry.name.trim()
          : (entry.keys.isNotEmpty ? entry.keys.first : 'Untitled');
      entry = entry.copyWith(
        id: idGenerator(),
        name: fallbackName,
        storyId: storyId,
        clearStoryId: storyId == null,
        groupId: groupId,
        clearGroupId: groupId == null,
      );
      out.add(entry);
    }
    return List.unmodifiable(out);
  }

  /// 导出为标准 SillyTavern World Info `.json`（`entries` Map 格式，保留完整进阶触发参数）。
  static Map<String, dynamic> exportWorldInfoJson(
    List<TextLorebookEntry> entries, {
    String name = 'W.O.F Lorebook',
  }) {
    final entriesMap = <String, dynamic>{};
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      entriesMap['$i'] = {
        'uid': i,
        'key': e.keys,
        'keysecondary': e.secondaryKeys,
        'comment': e.name,
        'content': e.content,
        'constant': e.triggerMode == LorebookTriggerMode.constant,
        'selective': e.secondaryKeys.isNotEmpty,
        'selectiveLogic': e.selectiveLogic.sillyTavernCode,
        'order': e.priority,
        'position': 0,
        'disable': !e.enabled || e.triggerMode == LorebookTriggerMode.manual,
        'caseSensitive': e.caseSensitive,
        'matchWholeWords': e.matchWholeWords,
        'useRegex': e.useRegex,
        'sticky': e.sticky,
        'cooldown': e.cooldown,
        'delay': e.delay,
        'excludeRecursion': e.excludeRecursion,
        'preventRecursion': e.preventRecursion,
        'delayUntilRecursion': e.delayUntilRecursion,
        if (e.category.isNotEmpty) 'category': e.category,
        if (e.iconName != null && e.iconName!.isNotEmpty) 'icon': e.iconName,
        if (e.highlightInProse != null) 'highlightInProse': e.highlightInProse,
      };
    }
    return {'name': name, 'entries': entriesMap, 'recursiveScanning': true};
  }

  /// 解析 SillyTavern Chat Completion Preset `.json` → 第三方模块化 Pi 静态预设。
  /// 跳过 marker 占位符；历史深度插针降级为禁用态静态模块，绝不插历史中间炸 KV 缓存。
  static SillyTavernPresetImportResult parseChatCompletionPresetJson(
    String rawJson, {
    required String fallbackName,
    required String Function() idGenerator,
  }) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid preset JSON root');
    }
    final rawPrompts = decoded['prompts'];
    if (rawPrompts is! List) {
      throw const FormatException('Preset JSON missing prompts array');
    }

    final promptById = <String, Map<String, dynamic>>{};
    final orderedRaw = <Map<String, dynamic>>[];
    for (final item in rawPrompts.whereType<Map<String, dynamic>>()) {
      final id = (item['identifier'] as String?) ?? '';
      if (id.isNotEmpty) promptById[id] = item;
      orderedRaw.add(item);
    }

    // Resolve prompt_order (prefer character_id == 100001)
    List<({String id, bool? enabled})>? orderSpec;
    final rawOrder = decoded['prompt_order'];
    if (rawOrder is List && rawOrder.isNotEmpty) {
      Map<String, dynamic>? chosen;
      for (final entry in rawOrder.whereType<Map<String, dynamic>>()) {
        if (entry['character_id'] == 100001) {
          chosen = entry;
          break;
        }
      }
      chosen ??= rawOrder.whereType<Map<String, dynamic>>().lastOrNull;
      final list = chosen?['order'];
      if (list is List) {
        orderSpec = list
            .whereType<Map<String, dynamic>>()
            .map(
              (o) => (
                id: (o['identifier'] as String?) ?? '',
                enabled: o['enabled'] is bool ? o['enabled'] as bool : null,
              ),
            )
            .where((o) => o.id.isNotEmpty)
            .toList(growable: false);
      }
    }

    final sequence = <({Map<String, dynamic> prompt, bool? enabledOverride})>[];
    if (orderSpec != null && orderSpec.isNotEmpty) {
      final seen = <String>{};
      for (final o in orderSpec) {
        final pObj = promptById[o.id];
        if (pObj != null && seen.add(o.id)) {
          sequence.add((prompt: pObj, enabledOverride: o.enabled));
        }
      }
    } else {
      for (final pObj in orderedRaw) {
        sequence.add((prompt: pObj, enabledOverride: null));
      }
    }

    var skippedMarkers = 0;
    var downgradedDepth = 0;
    final unsupportedMacros = <String>{};
    final modules = <TextPromptModule>[];

    for (final item in sequence) {
      final pObj = item.prompt;
      if (pObj['marker'] == true) {
        skippedMarkers++;
        continue;
      }
      final content = ((pObj['content'] as String?) ?? '').trim();
      if (content.isEmpty) continue;
      for (final m in _unsupportedMacroRe.allMatches(content)) {
        unsupportedMacros.add(m.group(0)!);
      }
      final rawName = ((pObj['name'] as String?) ?? '').trim();
      final id = ((pObj['identifier'] as String?) ?? '').trim();
      final isDepthInject = (pObj['injection_position'] as num?)?.toInt() == 1;
      final depth = (pObj['injection_depth'] as num?)?.toInt() ?? 0;
      var enabled = item.enabledOverride ?? (pObj['enabled'] != false);
      var finalName = rawName.isNotEmpty
          ? rawName
          : (id.isNotEmpty ? id : '模块');
      if (isDepthInject) {
        downgradedDepth++;
        enabled = false;
        finalName = '[原深度插针 Depth $depth] $finalName';
      }
      modules.add(
        TextPromptModule(
          id: id.isNotEmpty ? id : 'm_${idGenerator()}',
          name: finalName,
          content: content,
          enabled: enabled,
          category: isDepthInject ? 'pacing' : 'style',
        ),
      );
    }

    final presetId = 'preset_${idGenerator()}';
    final temp = (decoded['temperature'] as num?)?.toDouble() ?? 0.85;
    final topP = (decoded['top_p'] as num?)?.toDouble() ?? 0.92;
    final params = TextGenerationParams.piBalanced.copyWith(
      presetId: presetId,
      temperature: temp.clamp(0.0, 2.0),
      topP: topP.clamp(0.0, 1.0),
      promptModules: List.unmodifiable(modules),
    );
    final presetName = ((decoded['name'] as String?) ?? '').trim();
    final descParts = <String>[
      '酒馆预设导入（${modules.length} 模块）',
      if (skippedMarkers > 0) '跳过 $skippedMarkers 占位壳',
      if (downgradedDepth > 0) '$downgradedDepth 条深度插针已降级护缓存',
    ];

    return SillyTavernPresetImportResult(
      preset: TextSamplingPreset(
        id: presetId,
        name: presetName.isNotEmpty ? presetName : fallbackName,
        description: descParts.join(' · '),
        engine: TextStoryEngine.thirdParty,
        params: params,
      ),
      skippedMarkerCount: skippedMarkers,
      downgradedDepthCount: downgradedDepth,
      unsupportedMacros: List.unmodifiable(unsupportedMacros),
    );
  }
}
