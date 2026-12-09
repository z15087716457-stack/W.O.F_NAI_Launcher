import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/sillytavern_interop_service.dart';

Uint8List _buildSyntheticPngWithTextChunk({
  required String keyword,
  required String payloadText,
  bool useItxt = false,
}) {
  final out = BytesBuilder();
  // PNG signature
  out.add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);

  void writeChunk(String type, List<int> data) {
    final lenBytes = ByteData(4)..setUint32(0, data.length);
    out.add(lenBytes.buffer.asUint8List());
    out.add(ascii.encode(type));
    out.add(data);
    out.add(const [0, 0, 0, 0]); // CRC ignored by parser
  }

  // Minimal IHDR
  writeChunk('IHDR', List<int>.filled(13, 0));

  if (useItxt) {
    final data = <int>[
      ...latin1.encode(keyword),
      0, // null after keyword
      0, // compression flag = uncompressed
      0, // compression method
      0, // empty language tag
      0, // empty translated keyword
      ...utf8.encode(payloadText),
    ];
    writeChunk('iTXt', data);
  } else {
    final data = <int>[
      ...latin1.encode(keyword),
      0,
      ...latin1.encode(payloadText),
    ];
    writeChunk('tEXt', data);
  }

  writeChunk('IEND', const []);
  return out.toBytes();
}

void main() {
  var idSeq = 0;
  String nextId() => 'id_${++idSeq}';

  setUp(() => idSeq = 0);

  group('SillyTavernInteropService Character Cards', () {
    test('parses CCv2 PNG (tEXt chara) with embedded character_book & greetings', () {
      final cardJson = {
        'spec': 'chara_card_v2',
        'data': {
          'name': '雨宫澄',
          'creator': '汐见作者',
          'description': '旧书店「凪」店主。',
          'personality': '温和、寡言。',
          'scenario': '七月末的海边小镇汐见町。',
          'first_mes': '你好，{{user}}。欢迎来到旧书店。',
          'alternate_greetings': ['雨停了，{{user}}，要不要进来喝杯麦茶？'],
          'tags': ['日常', '微怪谈'],
          'character_book': {
            'name': '汐见町设定集',
            'entries': [
              {
                'keys': ['钟楼', '17:47'],
                'secondary_keys': ['黄昏'],
                'comment': '停摆的钟楼',
                'content': '指针永远停在 17:47。',
                'constant': false,
                'selective': true,
                'priority': 150,
                'extensions': {
                  'selectiveLogic': 0,
                  'sticky': 2,
                  'cooldown': 1,
                },
              },
            ],
          },
        },
      };
      final b64 = base64Encode(utf8.encode(jsonEncode(cardJson)));
      final png = _buildSyntheticPngWithTextChunk(
        keyword: 'chara',
        payloadText: b64,
      );

      final res = SillyTavernInteropService.parseCharacterCardBytes(
        png,
        fileName: 'sumi.png',
        idGenerator: nextId,
      );
      expect(res.scenario.title, '雨宫澄');
      expect(res.scenario.characterName, '雨宫澄');
      expect(res.scenario.creator, '汐见作者');
      expect(res.scenario.sourceFormat, 'st_v2');
      expect(res.scenario.allOpenings.length, 2);
      expect(res.scenario.allOpenings[1], contains('麦茶'));
      expect(res.loreGroup, isNotNull);
      expect(res.scenario.linkedLoreGroupId, res.loreGroup!.id);
      expect(res.loreEntries.length, 1);
      expect(res.loreEntries.first.sticky, 2);
      expect(res.loreEntries.first.cooldown, 1);
      expect(res.loreEntries.first.priority, 150);
      expect(res.coverBytes, isNotNull);
    });

    test('prefers CCv3 iTXt chunk, detects legacy status bar hint, and skips DOM regex safely', () {
      final cardJson = {
        'spec': 'chara_card_v3',
        'data': {
          'name': '雾港侦探',
          'description': '附带 <status>HP/SAN</status> 数值系统。',
          'first_mes': '雾气笼罩港口。',
          'extensions': {
            'regex_scripts': [
              {
                'scriptName': '状态栏DOM注入',
                'findRegex': '/<status>(.*?)</status>/gs',
                'replaceString': '<div class="hud"><script>alert(1)</script></div>',
                'markdownOnly': true,
              },
              {
                'scriptName': '清理思考标签',
                'findRegex': '/<thought>[\\s\\S]*?</thought>/g',
                'replaceString': '',
                'markdownOnly': true,
              },
            ],
          },
        },
      };
      final b64 = base64Encode(utf8.encode(jsonEncode(cardJson)));
      final png = _buildSyntheticPngWithTextChunk(
        keyword: 'ccv3',
        payloadText: b64,
        useItxt: true,
      );

      final res = SillyTavernInteropService.parseCharacterCardBytes(
        png,
        fileName: 'detective.png',
        idGenerator: nextId,
      );
      expect(res.scenario.sourceFormat, 'st_v3');
      expect(res.scenario.hasLegacyStatusBar, isTrue);
      expect(res.scenario.boardBlueprint, contains('原生动态面板'));
      expect(res.regexRules.length, 1);
      expect(res.regexRules.first.name, '清理思考标签');
      expect(res.warnings, isNotEmpty);
    });

    test('parses .charx ZIP with cover image and rejects zip-slip paths', () {
      final archive = Archive();
      final cardBytes = utf8.encode(
        jsonEncode({
          'spec': 'chara_card_v3',
          'data': {
            'name': '星尘旅人',
            'description': '穿越群星的观察者。',
            'first_mes': '星门缓缓开启，{{user}}。',
          },
        }),
      );
      archive.addFile(ArchiveFile('card.json', cardBytes.length, cardBytes));
      final fakeCover = [0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4];
      archive.addFile(
        ArchiveFile('assets/icon/main.png', fakeCover.length, fakeCover),
      );
      final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive)!);

      final res = SillyTavernInteropService.parseCharacterCardBytes(
        zipBytes,
        fileName: 'traveler.charx',
        idGenerator: nextId,
      );
      expect(res.scenario.title, '星尘旅人');
      expect(res.scenario.sourceFormat, 'charx');
      expect(res.coverBytes, isNotNull);

      // Zip-slip rejection test
      final evil = Archive()
        ..addFile(ArchiveFile('../escape.txt', 3, [65, 66, 67]));
      final evilBytes = Uint8List.fromList(ZipEncoder().encode(evil)!);
      expect(
        () => SillyTavernInteropService.parseCharacterCardBytes(
          evilBytes,
          fileName: 'evil.charx',
          idGenerator: nextId,
        ),
        throwsFormatException,
      );
    });
  });

  group('SillyTavernInteropService World Info & Chat Completion Preset', () {
    test('World Info Map round-trip preserves advanced E2 fields', () {
      final source = [
        const TextLorebookEntry(
          id: 'l1',
          name: '钟楼异象',
          keys: ['钟楼', '17:47'],
          secondaryKeys: ['退潮'],
          selectiveLogic: LorebookSelectiveLogic.andAll,
          category: LorebookCategory.rule,
          triggerMode: LorebookTriggerMode.constant,
          content: '停摆的钟楼会在退潮时回响。',
          priority: 180,
          sticky: 3,
          cooldown: 2,
          delay: 1,
          useRegex: false,
          excludeRecursion: true,
          preventRecursion: true,
        ),
      ];
      final exported = SillyTavernInteropService.exportWorldInfoJson(
        source,
        name: '测试世界书',
      );
      final reimported = SillyTavernInteropService.parseWorldInfoJson(
        jsonEncode(exported),
        idGenerator: nextId,
        storyId: 's1',
      );
      expect(reimported.length, 1);
      final e = reimported.first;
      expect(e.name, '钟楼异象');
      expect(e.triggerMode, LorebookTriggerMode.constant);
      expect(e.category, LorebookCategory.rule);
      expect(e.selectiveLogic, LorebookSelectiveLogic.andAll);
      expect(e.priority, 180);
      expect(e.sticky, 3);
      expect(e.cooldown, 2);
      expect(e.delay, 1);
      expect(e.excludeRecursion, isTrue);
      expect(e.preventRecursion, isTrue);
      expect(e.storyId, 's1');
    });

    test('Chat Completion Preset skips markers and downgrades depth injections', () {
      final presetJson = jsonEncode({
        'name': '酒馆沉浸预设',
        'temperature': 0.9,
        'top_p': 0.95,
        'prompts': [
          {
            'identifier': 'chatHistory',
            'name': 'Chat History',
            'marker': true,
            'content': '',
          },
          {
            'identifier': 'main',
            'name': '主写作指令',
            'content': '以克制细腻的文学笔触推进剧情。',
            'enabled': true,
            'injection_position': 0,
          },
          {
            'identifier': 'depth_nudge',
            'name': '深度防抢答',
            'content': '不要替 {{user}} 做决定 {{getvar::mood}}',
            'enabled': true,
            'injection_position': 1,
            'injection_depth': 2,
          },
        ],
        'prompt_order': [
          {
            'character_id': 100001,
            'order': [
              {'identifier': 'main', 'enabled': true},
              {'identifier': 'chatHistory', 'enabled': true},
              {'identifier': 'depth_nudge', 'enabled': true},
            ],
          },
        ],
      });

      final res = SillyTavernInteropService.parseChatCompletionPresetJson(
        presetJson,
        fallbackName: 'Fallback',
        idGenerator: nextId,
      );
      expect(res.preset.name, '酒馆沉浸预设');
      expect(res.preset.engine, TextStoryEngine.thirdParty);
      expect(res.skippedMarkerCount, 1);
      expect(res.downgradedDepthCount, 1);
      expect(res.unsupportedMacros, contains('{{getvar::mood}}'));
      expect(res.preset.params.promptModules.length, 2);
      expect(res.preset.params.promptModules[0].enabled, isTrue);
      // Depth injection must be downgraded to disabled to protect KV prefix cache!
      expect(res.preset.params.promptModules[1].enabled, isFalse);
      expect(res.preset.params.promptModules[1].name, contains('Depth 2'));
    });
  });
}
