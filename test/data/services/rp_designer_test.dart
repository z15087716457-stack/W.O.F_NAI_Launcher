import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/models/rp_project.dart';
import 'package:nai_launcher/data/services/rp_designer.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';

Map<String, dynamic> _decodeResult(Map<String, dynamic> raw) {
  final content = raw['content'] as List;
  final text = (content.first as Map)['text'] as String;
  return jsonDecode(text) as Map<String, dynamic>;
}

void main() {
  late Directory temp;
  late WorkLibraryService library;
  late RpWorkshopBuffer buffer;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('wof-rp-designer-test-');
    library = WorkLibraryService(temp);
    buffer = RpWorkshopBuffer();
  });

  tearDown(() async {
    library.close();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test(
    'rp_read, rp_edit, rp_check, rp_art and rp_undo manage full playable RP script from revision 0',
    () async {
      var liveDoc = RpProject(title: '未命名的故事');
      var liveRev = 0;
      var replacedCount = 0;

      buffer.active = (
        flush: (_) => true,
        focus: (id) => id == liveDoc.id ? 'lines/opening:0/beat:0' : null,
        current: (id) => id == liveDoc.id
            ? (project: RpProject.decode(liveDoc.encode()), revision: liveRev)
            : null,
        replace: (next, rev) {
          liveDoc = next;
          liveRev = rev;
          replacedCount++;
        },
      );

      final designer = RpDesigner(library, liveDoc.id, buffer);
      final cancel = NaiAgentCancellation();

      // 1. Read overview on brand-new unsaved draft (revision 0)
      final overview = _decodeResult(
        await designer.execute('rp_read', {}, cancel),
      );
      expect(overview['revision'], 0);
      expect(overview['focus'], 'lines/opening:0/beat:0');

      // 2. Read authoring guide
      final guide = _decodeResult(
        await designer.execute('rp_read', {'section': 'guide'}, cancel),
      );
      expect(guide['guide'], contains('/openings'));
      expect(guide['guide'], contains('SceneHtmlSanitizer'));

      // 3. Edit full playable RP script in one atomic batch
      final edited = _decodeResult(
        await designer.execute('rp_edit', {
          'revision': 0,
          'reason': 'Build playable harbour mystery RP skeleton',
          'ops': [
            {'path': '/title', 'value': '落雁渡夜航'},
            {'path': '/world', 'value': '江雾终年不散的古渡口。'},
            {'path': '/player', 'value': '手持明日船票的失忆旅人。'},
            {'path': '/guidance', 'value': '保持志怪悬疑节奏，勿提前剧透船夫身份。'},
            {'path': '/atmosphere', 'value': 'mist'},
            {
              'path': '/actors/-',
              'value': {'id': 'actor_laoya', 'name': '老鸦', 'kind': 'person'},
            },
            {
              'path': '/profiles/actor_laoya',
              'value': '守渡棚三十年的独眼老船夫，知道红票的来历。',
            },
            {
              'path': '/openings/0/lines',
              'value': [
                {'text': '江雾贴着湿冷的杉木栈桥浮了上来。'},
                {
                  'text': '醒了？把那张红票攥紧些。',
                  'cues': {'actor': 'actor_laoya', 'slot': 'right'},
                },
              ],
            },
            {
              'path': '/lore/-',
              'value': {
                'name': '落雁渡规矩',
                'category': '世界规则',
                'keys': ['红票', '渡口'],
                'content': '卯时正开船，无票或票皱者不得登舟。',
              },
            },
            {
              'path': '/panels/-',
              'value': {
                'title': '旅人状态',
                'kind': 'kv',
                'entries': {'体温': '偏凉', '船票': '单号三十七'},
                'pinToContext': true,
              },
            },
            {
              'path': '/deck',
              'value': {
                'title': '随身行囊',
                'tabs': [
                  {
                    'title': '物件',
                    'items': [
                      {
                        'name': '暗红船票',
                        'hint': '印着明日卯时三刻',
                        'verb': '检查',
                      },
                    ],
                  },
                ],
              },
            },
          ],
        }, cancel),
      );
      expect(edited['revision'], 1);
      expect(replacedCount, 1);
      expect(liveRev, 1);
      expect(liveDoc.title, '落雁渡夜航');
      expect(liveDoc.actors.single.name, '老鸦');
      expect(liveDoc.openings.single.lines.length, 2);
      expect(liveDoc.lore.single.name, '落雁渡规矩');
      expect(liveDoc.panels.single.title, '旅人状态');
      expect(liveDoc.deck.tabs.single.items.single.name, '暗红船票');

      // 4. Static check passes with readyToPublish == true
      final check = _decodeResult(
        await designer.execute('rp_check', {}, cancel),
      );
      expect(check['readyToPublish'], isTrue);
      expect(check['issues'], isEmpty);
      expect(check['brokenRefs'], isEmpty);

      // 5. Reject unsafe HTML micro-scene and nonexistent media
      await expectLater(
        () => designer.execute('rp_edit', {
          'revision': 1,
          'reason': 'Unsafe html',
          'ops': [
            {
              'path': '/panels/-',
              'value': {
                'title': '坏面板',
                'kind': 'scene',
                'html': '<script src="https://evil.example/x.js"></script>',
              },
            },
          ],
        }, cancel),
        throwsA(isA<NaiAgentToolError>()),
      );
      await expectLater(
        () => designer.execute('rp_edit', {
          'revision': 1,
          'reason': 'Missing cover file',
          'ops': [
            {
              'path': '/cover',
              'value':
                  '0000000000000000000000000000000000000000000000000000000000000000.png',
            },
          ],
        }, cancel),
        throwsA(isA<NaiAgentToolError>()),
      );

      // 6. Submit Art Desk brief under rp:<id>
      final art = _decodeResult(
        await designer.execute('rp_art', {
          'revision': 1,
          'role': 'cover',
          'name': '落雁渡夜雾封面',
          'note': '孤灯、木栈桥与江雾',
          'width': 832,
          'height': 1216,
        }, cancel),
      );
      expect(art['requested'], isA<Map>());
      expect(library.artBriefs('rp:${liveDoc.id}').length, 1);

      // 7. Conflict guard on stale revision
      await expectLater(
        () => designer.execute('rp_edit', {
          'revision': 0,
          'reason': 'Stale revision',
          'ops': [
            {'path': '/title', 'value': '过期写入'},
          ],
        }, cancel),
        throwsA(
          isA<NaiAgentToolError>().having((e) => e.code, 'code', 'conflict'),
        ),
      );

      // 8. Undo restores pre-edit snapshot and syncs live editor
      final undone = _decodeResult(
        await designer.execute('rp_undo', {'revision': 1}, cancel),
      );
      expect(undone['undone'], isTrue);
      expect(undone['revision'], 2);
      expect(liveDoc.title, '未命名的故事');
      expect(liveDoc.actors, isEmpty);
      expect(replacedCount, 2);
    },
  );
}
