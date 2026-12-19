import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../data/models/game_project.dart';
import '../../data/models/text_studio/text_studio_models.dart';
import '../../data/services/work_library_service.dart';
import '../ui/game_workshop/design_contract.dart';

/// Media becomes part of the draft only when someone chooses a sample.
/// The examples use the same project format and assets as an original work.
List<WorkshopSample> workshopSamples(WorkLibraryService library) {
  Future<String> install(String file) async {
    final data = await rootBundle.load(
      file.startsWith('assets/') ? file : 'assets/works/$file',
    );
    return library.storeArtwork(Uint8List.sublistView(data));
  }

  WorkshopSample page(
    String name,
    String genre,
    int cover,
    String file, {
    List<String> illustrations = const [],
    String? backdrop,
  }) => (
    name: name,
    genre: genre,
    preview: 'assets/works/print$cover.jpg',
    open: () async {
      final game = GameProgram.fromSource(
        await rootBundle.loadString(
          'tool/game_workshop/examples/$file.wof.json',
        ),
      );
      game.jacket['cover'] = await install('print$cover.jpg');
      final settings = game.program!.settings;
      if (illustrations.isNotEmpty) {
        settings['illustrations'] = [
          for (final file in illustrations) 'art:${await install(file)}',
        ];
      }
      if (backdrop != null) {
        settings['backdrop'] = 'art:${await install(backdrop)}';
      }
      return game;
    },
  );

  return [
    (
      name: '樱落站台 · 末班电车',
      genre: 'Galgame · 节点引擎',
      preview: 'assets/works/sea.png',
      open: () async {
        final game = GameNodeSamples.sakuraPlatform(id: const Uuid().v4());
        game.jacket['cover'] = await install('sea.png');
        game.jacket['banner'] = await install('light.png');
        return game;
      },
    ),
    (
      name: '霜港防线 · 战术演推',
      genre: 'SLG 战棋 · 节点引擎',
      preview: 'assets/works/tower.png',
      open: () async {
        final game = GameNodeSamples.frostportTactics(id: const Uuid().v4());
        game.jacket['cover'] = await install('tower.png');
        return game;
      },
    ),
    (
      name: '十三楼值班簿 · 异常频道',
      genre: '悬疑 AVG · 节点引擎',
      preview: 'assets/works/hall.png',
      open: () async {
        final game = GameNodeSamples.floor13Logbook(id: const Uuid().v4());
        game.jacket['cover'] = await install('hall.png');
        return game;
      },
    ),
    (
      name: '月潮商路 · 骰子与商队',
      genre: 'TRPG 跑团 · 节点引擎',
      preview: 'assets/works/print3.jpg',
      open: () async {
        final game = GameNodeSamples.moontideCaravan(id: const Uuid().v4());
        game.jacket['cover'] = await install('print3.jpg');
        return game;
      },
    ),
    (
      name: '十三楼怪谈',
      genre: '规则怪谈',
      preview: 'assets/works/tower.png',
      open: () async {
        final game = GameProject.blank('十三楼怪谈')
          ..description = '你接替了一位突然离职的夜班管理员。他只留下一本值班簿，和十条绝对不能违反的规定。'
          ..startMinute = 12
          ..layout = PanelLayout.dock
          ..stats.add(
            GameStat(
              id: "band",
              name: "接听频道",
              initial: 1,
              floor: 1,
              ceiling: 16,
            ),
          )
          ..stats.add(
            GameStat(id: 'journal', name: '读过值班簿', initial: 0, hidden: true),
          )
          ..events.add(const GameEvent(15, '走廊的灯暗了。对讲机响了两声。'));
        final night = game.addScene('第一夜 · 值班室')
          ..body = '凌晨零点十二分。雨水沿着玻璃往下爬。桌上有一本摊开的值班簿，旁边的对讲机亮着绿灯。'
          ..art = await install('tower.png');
        game.jacket.addAll({
          'cover': await install('print0.jpg'),
          'banner': night.art!,
        });
        final wait = game.addScene('最后一分钟')
          ..body = '墙上那只钟慢了一拍。对讲机背面刻着两个歪斜的数字，07。电梯正从一楼上来。'
          ..art = await install('hall.png');
        final call = game.addScene('异常来电')
          ..body = '电流声里，一个熟悉的声音说，「麻烦你……开一下门。」'
          ..art = night.art
          ..portrait = await install('radio.png');
        game.addPanel('对讲机')
          ..art = call.portrait
          ..mark = PanelMark.device
          ..control = 'band'
          ..body = '将收音调到设备背面刻着的频道。'
          ..visibleIn.addAll([wait.id, call.id]);
        final light = game.addScene('白灯')
          ..body = '走廊尽头的指示灯亮了。你在门缝下捡到一把旧铜匙。雨停了。'
          ..art = night.art;
        final lift = game.addScene('空电梯')
          ..body = '门外没有人。电梯却已停在十三楼，镜面里少了你的倒影。'
          ..art = await install('lift.png');
        final world = game.world = GameWorld(
          categories: ['角色', '地点', '规则', '物品'],
        );
        void add(
          String id,
          String name,
          String type,
          String body,
          String? picture,
          List<String> keys,
        ) {
          world.put(
            TextLorebookEntry(
              id: id,
              name: name,
              category: type,
              content: body,
              keys: keys,
              illustration: picture,
              triggerMode: keys.isEmpty
                  ? LorebookTriggerMode.constant
                  : LorebookTriggerMode.keyword,
            ),
          );
        }

        add(
          'lin',
          '林夜',
          '角色',
          '新来的夜班管理员。总会在接班前把墙上的钟拨准。',
          await install('lin.png'),
          ['林夜', '管理员'],
        );
        add(
          'yan',
          '陈砚',
          '角色',
          '负责维修老式电梯，最后一个见到前任管理员的人。',
          await install('yan.png'),
          ['陈砚', '维修工'],
        );
        add('xiu', '阿绣', '角色', '十三楼的住户，记得所有邻居的名字。', await install('xiu.png'), [
          '阿绣',
          '住户',
        ]);
        add('hall', '十三楼走廊', '地点', '电梯里没有这层的按钮。', wait.art, ['走廊', '十三楼']);
        add('lift', '96 号电梯', '地点', '午夜后暂停使用，显示屏偶尔会自行亮起。', lift.art, [
          '电梯',
          '轿厢',
        ]);
        add(
          'radio',
          '旧对讲机',
          '物品',
          '调到 07 频道。响应亮灯时才能接通。',
          game.panels.first.art,
          ['对讲机', '频道'],
        );
        add('night', '夜班守则', '规则', '午夜后，听到敲门声时必须先核实暗号。', night.art, []);
        night.choices.addAll([
          SceneChoice(
            label: '翻看值班簿',
            target: wait.id,
            rule: const GameRule(
              minutes: 2,
              effects: [GameEffect('journal', set: 1)],
            ),
          ),
          SceneChoice(
            label: '直接等候',
            target: wait.id,
            rule: const GameRule(minutes: 2),
          ),
        ]);
        wait.choices.add(
          SceneChoice(
            label: '再等一分钟',
            target: call.id,
            rule: const GameRule(
              minutes: 1,
              effects: [GameEffect('band', minimum: 7, maximum: 7)],
            ),
          ),
        );
        call.choices.addAll([
          SceneChoice(
            label: '核实暗号',
            target: light.id,
            rule: const GameRule(effects: [GameEffect('journal', minimum: 1)]),
          ),
          SceneChoice(label: '打开门', target: lift.id),
        ]);
        return game;
      },
    ),
    page('候月台', '星象解谜', 4, 'lunar'),
    page(
      '月潮杂货铺',
      '开放经营',
      3,
      'quay',
      illustrations: const [
        'relic_lantern.png',
        'relic_ember.png',
        'relic_compass.png',
        'relic_key.png',
        'relic_letter.png',
        'relic_crystal.png',
      ],
      backdrop: 'assets/images/writing_ridge_2.png',
    ),
  ];
}
