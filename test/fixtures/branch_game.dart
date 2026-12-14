import 'package:nai_launcher/data/models/game_project.dart';

GameProject apothecary() => GameProject(
  id: 'cloud',
  title: '云外药庐',
  notes: '私人药方',
  entry: 'yard',
  stats: [
    GameStat(id: 'pill', name: '清心丹', initial: 2, floor: 0, allowBranch: true),
    GameStat(id: 'silver', name: '银钱', initial: 0, floor: 0, allowBranch: true),
    GameStat(id: 'key', name: '山门钥匙', initial: 1, floor: 0),
    GameStat(id: 'secret', name: '幕后', initial: 10, hidden: true),
  ],
  scenes: [
    GameScene(
      id: 'yard',
      name: '山下药庐',
      body: '丹炉还有余温，山门外传来脚步声。',
      choices: [
        SceneChoice(
          label: '炼一枚',
          command: '炼丹',
          target: 'yard',
          rule: const GameRule(
            minutes: 8,
            effects: [GameEffect('pill', delta: 1)],
          ),
        ),
        SceneChoice(label: '闭关', target: 'quiet'),
      ],
    ),
    GameScene(id: 'quiet', name: '归山', body: '你关上了院门。'),
  ],
);

const shopReply = r'''{
  "title":"山下丹铺",
  "description":"每枚清心丹售价 27 钱，售完可回院炼制。",
  "panels":[
    {"id":"herbs","title":"山下丹铺","body":"一枚清心丹 · 27 钱","mark":"box",
     "fields":["pill","silver"],"choices":[
      {"label":"卖一枚","target":"","command":"卖丹","quick":true,
       "rule":{"effects":[{"stat":"pill","min":1,"delta":-1},{"stat":"silver","delta":27}]}}
     ]}
  ]
}''';
