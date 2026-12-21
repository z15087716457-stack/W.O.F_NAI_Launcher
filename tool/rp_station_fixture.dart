import 'package:nai_launcher/data/models/rp_project.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';

/// Offline fixture. The caller must supply an empty, isolated workspace.
RpProject stationFixture() {
  final p = RpProject(title: '雨站末班车')
    ..world = '末班车将在午夜离开雨站。'
    ..guidance = '钥匙由车站登记。消耗已经由宿主结算。'
    ..player = '乘客';
  p.openings.first.lines.first.text = '雨水顺着站台的钟面流下。检票门只剩一把锁。';
  p.openings.first.lines.add(
    RpBeat(text: '你握紧了手中的铜钥匙。', cues: {'sfx': 'knock'}),
  );
  p.deck = const TextActionDeck(
    tabs: [
      TextActionTab(
        id: 'bag',
        title: '随身物品',
        items: [TextActionItem(id: 'key', name: '铜钥匙', verb: '开门')],
      ),
    ],
  );
  p.panels.add(
    TextStoryBoardCard(
      id: 'gate',
      title: '午夜检票口',
      kind: TextStoryBoardCardKind.scene,
      sceneState: const {'count': 1},
      stateSchema: const {'count': '钥匙数量'},
      summary: '车站验票口',
      updatedAt: DateTime.now(),
      html: '''<style>
    body{margin:0;background:#102536;color:#f3f0e8;font:15px "Microsoft YaHei",sans-serif}
    main{margin:16px;padding:19px;border:1px solid #547176;border-radius:13px;background:linear-gradient(115deg,#1a3947,#142d39)}
    header{color:#92d3bd;letter-spacing:3px;font-size:12px}
    h2{font-size:23px;letter-spacing:1px;margin:18px 0 6px} p{color:#c3d6da}
    button{border:none;border-radius:8px;padding:10px 16px;color:#0f2c32;background:#a1e1c9;font:inherit}
    button:disabled{opacity:.48} output{display:block;margin:12px 0;color:#ffe2a7;min-height:22px}
    </style><main><header>雨站 · 04 站台</header><h2>午夜检票口</h2><p id="read"></p>
    <button id="check">检查门锁</button><output id="status"></output></main>
    <script>
    const host=window.storyHost,button=document.getElementById("check");
    function locked(){button.disabled=host.isGenerating||host.isPaused;}
    host.onPause(locked);host.onGenerating(locked);
    host.onState(s=>{document.getElementById('read').textContent=s.count?'铜钥匙 × '+s.count:'已开门 · 钥匙已使用';});
    button.onclick=()=>{if(host.isGenerating||host.isPaused)return;
      const text=host.getState().count?'钥匙能插进锁孔。':'站台灯亮了。';
      document.getElementById("status").textContent=text;host.fillInput(text,'do');
    };
    </script>''',
    ),
  );
  p.rules.addAll({
    'clock': 'action',
    'start': 1430,
    'states': [
      {
        'id': 'keys',
        'name': '铜钥匙',
        'type': 'item',
        'value': 1,
        'max': 1,
        'owner': 'gm',
      },
    ],
    'links': {'deck/key': 'keys', 'gate/count': 'keys'},
    'actions': [
      {
        'id': 'unlock',
        'name': '打开检票门',
        'item': 'key',
        'minutes': 10,
        'when': [
          {'key': 'keys', 'op': '>=', 'value': 1},
        ],
        'add': {'keys': -1},
      },
    ],
    'events': [
      {'id': 'call', 'name': '站台广播', 'at': 1440, 'prompt': '末班车即将出发。'},
    ],
    'goals': [
      {
        'id': 'enter',
        'name': '通过检票口',
        'visibility': 'public',
        'when': [
          {'key': 'keys', 'value': 0},
          {'key': '@minutes', 'op': '>=', 'value': 1440},
        ],
      },
    ],
    'awards': [
      {
        'id': 'ticket',
        'name': '午夜车票',
        'when': [
          {'key': '@minutes', 'op': '>=', 'value': 1440},
        ],
      },
    ],
    'endings': [
      {
        'id': 'depart',
        'name': '赶上末班车',
        'when': [
          {'key': 'keys', 'value': 0},
          {'key': '@minutes', 'op': '>=', 'value': 1440},
        ],
        'after': 'end',
      },
    ],
  });
  return p;
}
