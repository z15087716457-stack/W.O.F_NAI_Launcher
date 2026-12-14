import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';

final departure = DateTime.utc(2026, 12, 13);
TextStoryBlock seaBlock(int i, {bool player = false}) => TextStoryBlock(
  id: player ? 'p$i' : 'a$i',
  source: player ? TextBlockSource.doAction : TextBlockSource.ai,
  branches: [
    player
        ? '去往第 $i 座灯塔'
        : switch (i) {
            1 => '港口的最后一盏灯，在我们身后熄灭了。',
            50 =>
              '''船长把一封信压在海图上。

「明早动身，还有一个空铺位。你来吗？」

窗外，潮水正把小艇慢慢推回岸边。''',
            51 => '你把信收进衣袋，跟着他走上甲板。',
            380 => '潮过礁石。锈蚀的航标下露出一段旧铁轨。',
            650 => '你循着船笛声，摸到半截缆绳。',
            880 => '结冰的舷窗上，有人写下了一串坐标。',
            1000 =>
              '''雾散了。

港口的灯一盏盏亮起来。你站在甲板上，数到最后，发现比离开那天多了一盏。''',
            _ => '第 $i 夜。海上的灯光闪了三次。' * 12,
          },
  ],
  branchPiEntryIds: player ? const [] : ['leaf$i'],
  createdAt: departure.add(Duration(minutes: i)),
);
TextStory ashSea(int count) {
  var story = TextStory(
    id: 'ash',
    title: '灰烬之海',
    mode: TextStoryMode.adventure,
    engine: TextStoryEngine.thirdParty,
    createdAt: departure,
    updatedAt: departure,
  );
  for (var i = 1; i <= count; i++) {
    story = story.copyWith(
      blocks: [...story.blocks, seaBlock(i, player: true), seaBlock(i)],
      memory: i < 120 ? '尚未抵达' : '船长的秘密',
    );
    story = story.copyWith(timeline: story.timeline.capture(story, []));
  }
  return story;
}

TextStory ashSeaWithForks() {
  final full = ashSea(1000);
  final main = full.blocks.last;
  var story = full;
  for (final (at, label, reply) in [
    (50, '留在港口', '你把信还给船长。直到开船，那个铺位始终空着。'),
    (380, '沿铁轨往北', '潮水退去，海底的车站渐渐浮现。'),
    (650, '解开缆绳', '一艘没有名字的船，静静滑进了浓雾。'),
    (880, '调转船头', '极光在北方升起。'),
  ]) {
    final before = story.blocks[at * 2 - 1];
    final back = story.timeline
        .mark(before, label)
        .restore(story, before)!
        .story;
    final fork = back.copyWith(
      blocks: [
        ...back.blocks,
        seaBlock(1000 + at, player: true).copyWith(branches: [label]),
        seaBlock(1000 + at).copyWith(branches: [reply]),
      ],
    );
    story = fork.timeline.capture(fork, []).restore(fork, main)!.story;
  }
  return story;
}
