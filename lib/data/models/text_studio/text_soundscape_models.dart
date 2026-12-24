import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// 实时空间 / DSP 滤镜模式（映射至 SoLoud 独立滤镜总线，同时预留给未来 TTS 角色语音总线）。
enum TextAudioFilter {
  none,
  muffled,
  radio,
  echo;

  String get labelZh => switch (this) {
    TextAudioFilter.none => '原声',
    TextAudioFilter.muffled => '隔门闷响',
    TextAudioFilter.radio => '对讲机',
    TextAudioFilter.echo => '走廊回响',
  };

  static TextAudioFilter fromName(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'muffled':
      case 'muffle':
      case 'door':
      case 'wall':
      case 'underwater':
      case 'distant':
      case 'lowpass':
        return TextAudioFilter.muffled;
      case 'radio':
      case 'walkie':
      case 'intercom':
      case 'phone':
      case 'comms':
      case 'headset':
      case 'bandpass':
        return TextAudioFilter.radio;
      case 'echo':
      case 'reverb':
      case 'hall':
      case 'cave':
      case 'corridor':
      case 'cavern':
        return TextAudioFilter.echo;
      default:
        return TextAudioFilter.none;
    }
  }
}

/// 声库题材分类（用于右侧参数面板分类试听与提示词紧凑索引）。
enum TextSoundCategory {
  nature,
  indoor,
  urban,
  tension,
  room,
  props,
  horror,
  action,
  tech,
  check;

  String get labelZh => switch (this) {
    TextSoundCategory.nature => '自然天气',
    TextSoundCategory.indoor => '室内/奇幻',
    TextSoundCategory.urban => '都市/交通',
    TextSoundCategory.tension => '悬疑/科幻',
    TextSoundCategory.room => '门/脚步',
    TextSoundCategory.props => '搜证/道具',
    TextSoundCategory.horror => '恐怖/异象',
    TextSoundCategory.action => '战斗/荒野',
    TextSoundCategory.tech => '科幻/生活',
    TextSoundCategory.check => '检定/事件',
  };
}

/// 随包内置音效条目元数据（共 72 轨：20 持续声场 + 52 瞬发 SFX）。
@immutable
class TextSoundAssetSpec {
  const TextSoundAssetSpec({
    required this.id,
    required this.isAmbience,
    required this.category,
    required this.labelZh,
    required this.labelEn,
    required this.assetPath,
    this.alternatePath,
    this.aliases = const [],
  });

  final String id;
  final bool isAmbience;
  final TextSoundCategory category;
  final String labelZh;
  final String labelEn;
  final String assetPath;

  /// Alternate take during play. The sound board always previews the main take.
  final String? alternatePath;
  final List<String> aliases;
}

/// 20 轨循环声场。播放时按需解码，避免长录音常驻内存。
const List<TextSoundAssetSpec> kTextBuiltinAmbSounds = [
  // 自然天气 (8)
  TextSoundAssetSpec(
    id: 'rain',
    isAmbience: true,
    category: TextSoundCategory.nature,
    labelZh: '暴雨打窗',
    labelEn: 'Heavy rain',
    assetPath: 'assets/sounds/text_studio/amb_rain.ogg',
    aliases: ['heavy_rain', 'storm', 'rainstorm', 'downpour', 'rain_window'],
  ),
  TextSoundAssetSpec(
    id: 'rain_light',
    isAmbience: true,
    category: TextSoundCategory.nature,
    labelZh: '林间细雨',
    labelEn: 'Light rain',
    assetPath: 'assets/sounds/text_studio/amb_rain_light.ogg',
    aliases: ['drizzle', 'soft_rain', 'gentle_rain', 'cabin_rain'],
  ),
  TextSoundAssetSpec(
    id: 'wind',
    isAmbience: true,
    category: TextSoundCategory.nature,
    labelZh: '冷风呼啸',
    labelEn: 'Howling wind',
    assetPath: 'assets/sounds/text_studio/amb_wind.ogg',
    aliases: ['cold_wind', 'blizzard', 'gale', 'howling_wind', 'snow_wind'],
  ),
  TextSoundAssetSpec(
    id: 'fireplace',
    isAmbience: true,
    category: TextSoundCategory.nature,
    labelZh: '壁炉柴火',
    labelEn: 'Fireplace',
    assetPath: 'assets/sounds/text_studio/amb_fireplace.ogg',
    aliases: ['fire', 'campfire', 'hearth', 'bonfire', 'flames'],
  ),
  TextSoundAssetSpec(
    id: 'forest',
    isAmbience: true,
    category: TextSoundCategory.nature,
    labelZh: '森林鸟鸣',
    labelEn: 'Forest',
    assetPath: 'assets/sounds/text_studio/amb_forest.ogg',
    aliases: ['woods', 'birds', 'jungle', 'wilderness', 'trees'],
  ),
  TextSoundAssetSpec(
    id: 'stream',
    isAmbience: true,
    category: TextSoundCategory.nature,
    labelZh: '山涧溪流',
    labelEn: 'Forest stream',
    assetPath: 'assets/sounds/text_studio/amb_stream.ogg',
    aliases: ['river', 'creek', 'brook', 'waterfall', 'water_flow'],
  ),
  TextSoundAssetSpec(
    id: 'ocean',
    isAmbience: true,
    category: TextSoundCategory.nature,
    labelZh: '海浪拍岸',
    labelEn: 'Ocean waves',
    assetPath: 'assets/sounds/text_studio/amb_ocean.ogg',
    aliases: ['sea', 'waves', 'beach', 'shore', 'coast'],
  ),
  TextSoundAssetSpec(
    id: 'night_crickets',
    isAmbience: true,
    category: TextSoundCategory.nature,
    labelZh: '夏夜虫鸣',
    labelEn: 'Night crickets',
    assetPath: 'assets/sounds/text_studio/amb_night_crickets.ogg',
    aliases: ['crickets', 'night', 'summer_night', 'night_village', 'insects'],
  ),

  // 室内 / 奇幻 (4)
  TextSoundAssetSpec(
    id: 'tavern_murmur',
    isAmbience: true,
    category: TextSoundCategory.indoor,
    labelZh: '酒馆微噪',
    labelEn: 'Tavern & cafe murmur',
    assetPath: 'assets/sounds/text_studio/amb_tavern_murmur.ogg',
    aliases: [
      'tavern',
      'cafe',
      'coffee_shop',
      'bar',
      'inn',
      'crowd',
      'chatter',
    ],
  ),
  TextSoundAssetSpec(
    id: 'cave_drip',
    isAmbience: true,
    category: TextSoundCategory.indoor,
    labelZh: '洞窟滴水',
    labelEn: 'Cave water drips',
    assetPath: 'assets/sounds/text_studio/amb_cave_drip.ogg',
    aliases: ['cave', 'cavern', 'dungeon', 'sewer', 'dripping'],
  ),
  TextSoundAssetSpec(
    id: 'clock_room',
    isAmbience: true,
    category: TextSoundCategory.indoor,
    labelZh: '书房老钟',
    labelEn: 'Ticking clock room',
    assetPath: 'assets/sounds/text_studio/amb_clock_room.ogg',
    aliases: ['clock', 'clock_ticking', 'study', 'mansion_clock'],
  ),
  TextSoundAssetSpec(
    id: 'underwater',
    isAmbience: true,
    category: TextSoundCategory.indoor,
    labelZh: '深水闷响',
    labelEn: 'Underwater',
    assetPath: 'assets/sounds/text_studio/amb_underwater.ogg',
    aliases: ['submerged', 'deep_sea', 'diving'],
  ),

  // 都市 / 交通 (3)
  TextSoundAssetSpec(
    id: 'city_street',
    isAmbience: true,
    category: TextSoundCategory.urban,
    labelZh: '都市街景',
    labelEn: 'City street',
    assetPath: 'assets/sounds/text_studio/amb_city_street.ogg',
    aliases: ['city', 'street', 'traffic', 'urban', 'downtown'],
  ),
  TextSoundAssetSpec(
    id: 'train',
    isAmbience: true,
    category: TextSoundCategory.urban,
    labelZh: '列车铁轨',
    labelEn: 'Train carriage',
    assetPath: 'assets/sounds/text_studio/amb_train.ogg',
    aliases: ['subway', 'rail', 'carriage', 'metro'],
  ),
  TextSoundAssetSpec(
    id: 'vinyl',
    isAmbience: true,
    category: TextSoundCategory.urban,
    labelZh: '黑胶底噪',
    labelEn: 'Vinyl crackle',
    assetPath: 'assets/sounds/text_studio/amb_vinyl.ogg',
    aliases: ['record', 'gramophone', 'noir', 'retro_static'],
  ),

  // 悬疑 / 科幻 (5)
  TextSoundAssetSpec(
    id: 'heartbeat',
    isAmbience: true,
    category: TextSoundCategory.tension,
    labelZh: '压迫心跳',
    labelEn: 'Heavy heartbeat',
    assetPath: 'assets/sounds/text_studio/amb_heartbeat.ogg',
    aliases: ['pulse', 'heart', 'tension_heart'],
  ),
  TextSoundAssetSpec(
    id: 'hum',
    isAmbience: true,
    category: TextSoundCategory.tension,
    labelZh: '机房低鸣',
    labelEn: 'Machine / fluorescent hum',
    assetPath: 'assets/sounds/text_studio/amb_hum.ogg',
    aliases: [
      'fluorescent',
      'fluorescent_hum',
      'room_tone',
      'electric_hum',
      'server_room',
      'elevator_hum',
    ],
  ),
  TextSoundAssetSpec(
    id: 'ship_hum',
    isAmbience: true,
    category: TextSoundCategory.tension,
    labelZh: '舱室低频',
    labelEn: 'Spaceship / cabin hum',
    assetPath: 'assets/sounds/text_studio/amb_ship_hum.ogg',
    aliases: [
      'spaceship',
      'cabin',
      'engine_hum',
      'orbit',
      'reactor',
      'airplane',
    ],
  ),
  TextSoundAssetSpec(
    id: 'submarine_sonar',
    isAmbience: true,
    category: TextSoundCategory.tension,
    labelZh: '潜艇声纳',
    labelEn: 'Submarine sonar',
    assetPath: 'assets/sounds/text_studio/amb_submarine_sonar.ogg',
    aliases: ['sonar', 'submarine', 'radar_ping'],
  ),
  TextSoundAssetSpec(
    id: 'alarm_distant',
    isAmbience: true,
    category: TextSoundCategory.tension,
    labelZh: '远处警笛',
    labelEn: 'Distant siren / alarm',
    assetPath: 'assets/sounds/text_studio/amb_alarm_distant.ogg',
    aliases: ['siren', 'alarm', 'police_siren', 'emergency_alarm', 'red_alert'],
  ),
];

/// 52 个瞬发 SFX 条目。部分高频音效共用一个 ID 与两份独立素材。
const List<TextSoundAssetSpec> kTextBuiltinSfxSounds = [
  // 门 / 脚步 / 空间 (8)
  TextSoundAssetSpec(
    id: 'knock',
    isAmbience: false,
    category: TextSoundCategory.room,
    labelZh: '敲门声',
    labelEn: 'Door knock',
    assetPath: 'assets/sounds/text_studio/sfx_knock.ogg',
    alternatePath: 'assets/sounds/text_studio/sfx_knock_b.ogg',
    aliases: ['door_knock', 'knocking', 'knock_door'],
  ),
  TextSoundAssetSpec(
    id: 'door_creak',
    isAmbience: false,
    category: TextSoundCategory.room,
    labelZh: '木门吱呀',
    labelEn: 'Door creak',
    assetPath: 'assets/sounds/text_studio/sfx_door_creak.ogg',
    aliases: ['creak', 'door_open', 'wood_creak'],
  ),
  TextSoundAssetSpec(
    id: 'door_slam',
    isAmbience: false,
    category: TextSoundCategory.room,
    labelZh: '重门猛关',
    labelEn: 'Door slam',
    assetPath: 'assets/sounds/text_studio/sfx_door_slam.ogg',
    aliases: ['door_close', 'slam', 'heavy_door'],
  ),
  TextSoundAssetSpec(
    id: 'hatch_close',
    isAmbience: false,
    category: TextSoundCategory.room,
    labelZh: '金属舱门',
    labelEn: 'Metal hatch close',
    assetPath: 'assets/sounds/text_studio/sfx_hatch_close.ogg',
    aliases: ['metal_door', 'airlock_close', 'vault_door', 'hatch'],
  ),
  TextSoundAssetSpec(
    id: 'footsteps',
    isAmbience: false,
    category: TextSoundCategory.room,
    labelZh: '走廊脚步',
    labelEn: 'Footsteps',
    assetPath: 'assets/sounds/text_studio/sfx_footsteps.ogg',
    alternatePath: 'assets/sounds/text_studio/sfx_footsteps_b.ogg',
    aliases: ['footstep', 'steps', 'walking', 'corridor_steps'],
  ),
  TextSoundAssetSpec(
    id: 'light_switch',
    isAmbience: false,
    category: TextSoundCategory.room,
    labelZh: '电灯开关',
    labelEn: 'Light switch',
    assetPath: 'assets/sounds/text_studio/sfx_light_switch.ogg',
    aliases: ['switch', 'click_switch', 'lamp_switch'],
  ),
  TextSoundAssetSpec(
    id: 'keys_jingle',
    isAmbience: false,
    category: TextSoundCategory.room,
    labelZh: '钥匙轻响',
    labelEn: 'Keys jingle',
    assetPath: 'assets/sounds/text_studio/sfx_keys_jingle.ogg',
    aliases: ['keys', 'keyring', 'jingle'],
  ),
  TextSoundAssetSpec(
    id: 'drawer_shut',
    isAmbience: false,
    category: TextSoundCategory.room,
    labelZh: '抽屉猛合',
    labelEn: 'Drawer shut',
    assetPath: 'assets/sounds/text_studio/sfx_drawer_shut.ogg',
    aliases: ['drawer', 'cabinet', 'desk_drawer'],
  ),

  // 搜证 / 道具 (7)
  TextSoundAssetSpec(
    id: 'page_turn',
    isAmbience: false,
    category: TextSoundCategory.props,
    labelZh: '翻动书页',
    labelEn: 'Page turn',
    assetPath: 'assets/sounds/text_studio/sfx_page_turn.ogg',
    alternatePath: 'assets/sounds/text_studio/sfx_page_turn_b.ogg',
    aliases: ['paper', 'book_flip', 'dossier', 'file_flip'],
  ),
  TextSoundAssetSpec(
    id: 'book_close',
    isAmbience: false,
    category: TextSoundCategory.props,
    labelZh: '合上厚书',
    labelEn: 'Book close',
    assetPath: 'assets/sounds/text_studio/sfx_book_close.ogg',
    aliases: ['close_book', 'tome_shut'],
  ),
  TextSoundAssetSpec(
    id: 'paper_tear',
    isAmbience: false,
    category: TextSoundCategory.props,
    labelZh: '撕碎纸张',
    labelEn: 'Paper tear',
    assetPath: 'assets/sounds/text_studio/sfx_paper_tear.ogg',
    aliases: ['rip_paper', 'tear'],
  ),
  TextSoundAssetSpec(
    id: 'camera_shutter',
    isAmbience: false,
    category: TextSoundCategory.props,
    labelZh: '相机快门',
    labelEn: 'Camera shutter',
    assetPath: 'assets/sounds/text_studio/sfx_camera_shutter.ogg',
    aliases: ['camera', 'shutter', 'photo', 'snapshot'],
  ),
  TextSoundAssetSpec(
    id: 'coin_clink',
    isAmbience: false,
    category: TextSoundCategory.props,
    labelZh: '银币弹落',
    labelEn: 'Coin clink',
    assetPath: 'assets/sounds/text_studio/sfx_coin_clink.ogg',
    aliases: ['coin', 'coins', 'gold_coin', 'money'],
  ),
  TextSoundAssetSpec(
    id: 'cork_pop',
    isAmbience: false,
    category: TextSoundCategory.props,
    labelZh: '拔开酒塞',
    labelEn: 'Cork pop',
    assetPath: 'assets/sounds/text_studio/sfx_cork_pop.ogg',
    aliases: ['wine_pop', 'bottle_open', 'potion_open'],
  ),
  TextSoundAssetSpec(
    id: 'glass_tap',
    isAmbience: false,
    category: TextSoundCategory.props,
    labelZh: '玻璃碰杯',
    labelEn: 'Glass clink',
    assetPath: 'assets/sounds/text_studio/sfx_glass_tap.ogg',
    aliases: ['toast', 'cup_clink', 'glass_clink'],
  ),

  // 恐怖 / 异象 (10)
  TextSoundAssetSpec(
    id: 'glass_break',
    isAmbience: false,
    category: TextSoundCategory.horror,
    labelZh: '镜面碎裂',
    labelEn: 'Glass shatter',
    assetPath: 'assets/sounds/text_studio/sfx_glass_break.ogg',
    aliases: ['shatter', 'mirror_break', 'window_break'],
  ),
  TextSoundAssetSpec(
    id: 'ringing',
    isAmbience: false,
    category: TextSoundCategory.horror,
    labelZh: '影视耳鸣',
    labelEn: 'Ear ringing',
    assetPath: 'assets/sounds/text_studio/sfx_ringing.ogg',
    aliases: ['tinnitus', 'ear_ringing', 'flashbang_ring'],
  ),
  TextSoundAssetSpec(
    id: 'thunder',
    isAmbience: false,
    category: TextSoundCategory.horror,
    labelZh: '远雷轰鸣',
    labelEn: 'Thunder clap',
    assetPath: 'assets/sounds/text_studio/sfx_thunder.ogg',
    aliases: ['lightning', 'thunderclap'],
  ),
  TextSoundAssetSpec(
    id: 'horror_stinger',
    isAmbience: false,
    category: TextSoundCategory.horror,
    labelZh: '恐怖骤惊',
    labelEn: 'Horror stinger',
    assetPath: 'assets/sounds/text_studio/sfx_horror_stinger.ogg',
    aliases: ['stinger', 'jumpscare', 'dread_hit', 'horror_hit'],
  ),
  TextSoundAssetSpec(
    id: 'horror_strings',
    isAmbience: false,
    category: TextSoundCategory.horror,
    labelZh: '诡异弦乐',
    labelEn: 'Creepy strings',
    assetPath: 'assets/sounds/text_studio/sfx_horror_strings.ogg',
    aliases: ['creepy_strings', 'violin_screech', 'eerie_strings'],
  ),
  TextSoundAssetSpec(
    id: 'chains_creepy',
    isAmbience: false,
    category: TextSoundCategory.horror,
    labelZh: '铁链拖响',
    labelEn: 'Rattling chains',
    assetPath: 'assets/sounds/text_studio/sfx_chains_creepy.ogg',
    aliases: ['chains', 'shackles', 'chain_rattle'],
  ),
  TextSoundAssetSpec(
    id: 'metal_scratch',
    isAmbience: false,
    category: TextSoundCategory.horror,
    labelZh: '金属刮擦',
    labelEn: 'Metal scratch',
    assetPath: 'assets/sounds/text_studio/sfx_metal_scratch.ogg',
    aliases: ['scratch', 'claws', 'scrape'],
  ),
  TextSoundAssetSpec(
    id: 'water_drop',
    isAmbience: false,
    category: TextSoundCategory.horror,
    labelZh: '寂静水滴',
    labelEn: 'Single water drop',
    assetPath: 'assets/sounds/text_studio/sfx_water_drop.ogg',
    aliases: ['drip', 'droplet'],
  ),
  TextSoundAssetSpec(
    id: 'crow',
    isAmbience: false,
    category: TextSoundCategory.horror,
    labelZh: '乌鸦嘶鸣',
    labelEn: 'Crow caw',
    assetPath: 'assets/sounds/text_studio/sfx_crow.ogg',
    aliases: ['crows', 'raven'],
  ),
  TextSoundAssetSpec(
    id: 'bell_chime',
    isAmbience: false,
    category: TextSoundCategory.horror,
    labelZh: '清脆钟鸣',
    labelEn: 'Clear bell chime',
    assetPath: 'assets/sounds/text_studio/sfx_bell_chime.ogg',
    aliases: ['bell', 'chime', 'ritual_bell', 'temple_bell', 'music_box'],
  ),

  // 战斗 / 荒野 (5)
  TextSoundAssetSpec(
    id: 'sword_draw',
    isAmbience: false,
    category: TextSoundCategory.action,
    labelZh: '拔剑出鞘',
    labelEn: 'Blade draw',
    assetPath: 'assets/sounds/text_studio/sfx_sword_draw.ogg',
    aliases: ['unsheathe', 'blade_draw', 'draw_knife', 'knife_draw'],
  ),
  TextSoundAssetSpec(
    id: 'sword_clash',
    isAmbience: false,
    category: TextSoundCategory.action,
    labelZh: '刀剑交锋',
    labelEn: 'Sword clash',
    assetPath: 'assets/sounds/text_studio/sfx_sword_clash.ogg',
    aliases: ['sword', 'blade_clash', 'parry', 'clang'],
  ),
  TextSoundAssetSpec(
    id: 'punch_hit',
    isAmbience: false,
    category: TextSoundCategory.action,
    labelZh: '重拳闷击',
    labelEn: 'Heavy punch',
    assetPath: 'assets/sounds/text_studio/sfx_punch_hit.ogg',
    aliases: ['punch', 'hit', 'impact', 'slap', 'thud'],
  ),
  TextSoundAssetSpec(
    id: 'gunshot',
    isAmbience: false,
    category: TextSoundCategory.action,
    labelZh: '单发枪响',
    labelEn: 'Gunshot',
    assetPath: 'assets/sounds/text_studio/sfx_gunshot.ogg',
    aliases: ['gun', 'pistol', 'shot', 'rifle'],
  ),
  TextSoundAssetSpec(
    id: 'wolf_howl',
    isAmbience: false,
    category: TextSoundCategory.action,
    labelZh: '远方狼嚎',
    labelEn: 'Wolf howl',
    assetPath: 'assets/sounds/text_studio/sfx_wolf_howl.ogg',
    aliases: ['wolf', 'howl'],
  ),

  // 科幻 / 生活 / 电影 (11)
  TextSoundAssetSpec(
    id: 'airlock_hiss',
    isAmbience: false,
    category: TextSoundCategory.tech,
    labelZh: '气闸泄压',
    labelEn: 'Airlock / steam hiss',
    assetPath: 'assets/sounds/text_studio/sfx_airlock_hiss.ogg',
    aliases: ['steam', 'hiss', 'depressurize', 'valve_hiss'],
  ),
  TextSoundAssetSpec(
    id: 'power_down',
    isAmbience: false,
    category: TextSoundCategory.tech,
    labelZh: '全舱断电',
    labelEn: 'Power down',
    assetPath: 'assets/sounds/text_studio/sfx_power_down.ogg',
    aliases: ['blackout', 'shutdown', 'power_off', 'power_cut'],
  ),
  TextSoundAssetSpec(
    id: 'radio_static',
    isAmbience: false,
    category: TextSoundCategory.tech,
    labelZh: '对讲杂音',
    labelEn: 'Radio static',
    assetPath: 'assets/sounds/text_studio/sfx_radio_static.ogg',
    aliases: ['static', 'walkie', 'squelch', 'comms_static', 'glitch'],
  ),
  TextSoundAssetSpec(
    id: 'lever_pull',
    isAmbience: false,
    category: TextSoundCategory.tech,
    labelZh: '机械拉杆',
    labelEn: 'Lever pull',
    assetPath: 'assets/sounds/text_studio/sfx_lever_pull.ogg',
    aliases: ['lever', 'mechanism', 'gate_lever', 'breaker'],
  ),
  TextSoundAssetSpec(
    id: 'typing',
    isAmbience: false,
    category: TextSoundCategory.tech,
    labelZh: '键盘敲击',
    labelEn: 'Mechanical typing',
    assetPath: 'assets/sounds/text_studio/sfx_typing.ogg',
    aliases: ['keyboard', 'terminal', 'typewriter'],
  ),
  TextSoundAssetSpec(
    id: 'elevator_ding',
    isAmbience: false,
    category: TextSoundCategory.tech,
    labelZh: '电梯叮声',
    labelEn: 'Elevator ding',
    assetPath: 'assets/sounds/text_studio/sfx_elevator_ding.ogg',
    aliases: ['elevator', 'lift_ding', 'ding'],
  ),
  TextSoundAssetSpec(
    id: 'doorbell',
    isAmbience: false,
    category: TextSoundCategory.tech,
    labelZh: '复古门铃',
    labelEn: 'Vintage doorbell',
    assetPath: 'assets/sounds/text_studio/sfx_doorbell.ogg',
    aliases: ['shop_bell', 'front_bell'],
  ),
  TextSoundAssetSpec(
    id: 'phone_ring',
    isAmbience: false,
    category: TextSoundCategory.tech,
    labelZh: '手机来电',
    labelEn: 'Phone ring',
    assetPath: 'assets/sounds/text_studio/sfx_phone_ring.ogg',
    aliases: ['phone', 'ringtone', 'call_incoming', 'telephone'],
  ),
  TextSoundAssetSpec(
    id: 'phone_vibrate',
    isAmbience: false,
    category: TextSoundCategory.tech,
    labelZh: '手机震动',
    labelEn: 'Phone vibrate',
    assetPath: 'assets/sounds/text_studio/sfx_phone_vibrate.ogg',
    aliases: ['vibrate', 'buzz', 'phone_buzz'],
  ),
  TextSoundAssetSpec(
    id: 'notification',
    isAmbience: false,
    category: TextSoundCategory.tech,
    labelZh: '消息提示',
    labelEn: 'Message notification',
    assetPath: 'assets/sounds/text_studio/sfx_notification.ogg',
    aliases: ['message', 'text_msg', 'ping', 'alert_chime'],
  ),
  TextSoundAssetSpec(
    id: 'cinematic_boom',
    isAmbience: false,
    category: TextSoundCategory.tech,
    labelZh: '震撼重击',
    labelEn: 'Cinematic boom',
    assetPath: 'assets/sounds/text_studio/sfx_cinematic_boom.ogg',
    aliases: ['boom', 'explosion', 'dramatic_boom', 'sub_drop'],
  ),

  // 倒计时 & 1+6 检定卡专用 (11)
  TextSoundAssetSpec(
    id: 'tick',
    isAmbience: false,
    category: TextSoundCategory.check,
    labelZh: '倒计时滴答',
    labelEn: 'Countdown tick',
    assetPath: 'assets/sounds/text_studio/sfx_tick.ogg',
    aliases: ['clock_tick', 'countdown_tick'],
  ),
  TextSoundAssetSpec(
    id: 'dice',
    isAmbience: false,
    category: TextSoundCategory.check,
    labelZh: '普通掷骰',
    labelEn: 'Dice roll',
    assetPath: 'assets/sounds/text_studio/sfx_dice.ogg',
    alternatePath: 'assets/sounds/text_studio/sfx_dice_b.ogg',
    aliases: ['dice_roll', 'roll'],
  ),
  TextSoundAssetSpec(
    id: 'card_shuffle',
    isAmbience: false,
    category: TextSoundCategory.check,
    labelZh: '洗牌抽签',
    labelEn: 'Card shuffle',
    assetPath: 'assets/sounds/text_studio/sfx_card_shuffle.ogg',
    aliases: ['cards', 'shuffle', 'draw_card', 'lot'],
  ),
  TextSoundAssetSpec(
    id: 'tumbler',
    isAmbience: false,
    category: TextSoundCategory.check,
    labelZh: '开锁拨齿',
    labelEn: 'Lock tumbler',
    assetPath: 'assets/sounds/text_studio/sfx_tumbler.ogg',
    aliases: ['lockpick', 'unlock', 'lock_click', 'safe_dial'],
  ),
  TextSoundAssetSpec(
    id: 'wheel',
    isAmbience: false,
    category: TextSoundCategory.check,
    labelZh: '轮盘/老虎机',
    labelEn: 'Spinning wheel / ratchet',
    assetPath: 'assets/sounds/text_studio/sfx_wheel.ogg',
    aliases: ['roulette', 'slot', 'ratchet', 'spin'],
  ),
  TextSoundAssetSpec(
    id: 'crit',
    isAmbience: false,
    category: TextSoundCategory.check,
    labelZh: '大成功 · 通用清鸣',
    labelEn: 'Critical success (neutral tone)',
    assetPath: 'assets/sounds/text_studio/sfx_crit.ogg',
    aliases: ['crit_success', 'victory', 'triumph'],
  ),
  TextSoundAssetSpec(
    id: 'fumble',
    isAmbience: false,
    category: TextSoundCategory.check,
    labelZh: '大失败 · 通用钝击',
    labelEn: 'Critical failure (neutral impact)',
    assetPath: 'assets/sounds/text_studio/sfx_fumble.ogg',
    aliases: ['crit_fail', 'fail', 'failure', 'defeat'],
  ),
  TextSoundAssetSpec(
    id: 'crit_mech',
    isAmbience: false,
    category: TextSoundCategory.check,
    labelZh: '大成功 · 机械落锁',
    labelEn: 'Critical success (mechanical lock)',
    assetPath: 'assets/sounds/text_studio/sfx_crit_mech.ogg',
    aliases: ['mech_success', 'unlock_success', 'hack_success'],
  ),
  TextSoundAssetSpec(
    id: 'fumble_mech',
    isAmbience: false,
    category: TextSoundCategory.check,
    labelZh: '大失败 · 机件卡死',
    labelEn: 'Critical failure (mechanical jam)',
    assetPath: 'assets/sounds/text_studio/sfx_fumble_mech.ogg',
    aliases: ['mech_fail', 'lock_jam', 'hack_fail'],
  ),
  TextSoundAssetSpec(
    id: 'crit_mystic',
    isAmbience: false,
    category: TextSoundCategory.check,
    labelZh: '大成功 · 灵印清磬',
    labelEn: 'Critical success (mystic chime)',
    assetPath: 'assets/sounds/text_studio/sfx_crit_mystic.ogg',
    aliases: ['crit_fantasy', 'mystic_success', 'seal_success'],
  ),
  TextSoundAssetSpec(
    id: 'fumble_mystic',
    isAmbience: false,
    category: TextSoundCategory.check,
    labelZh: '大失败 · 厄运反噬',
    labelEn: 'Critical failure (mystic backlash)',
    assetPath: 'assets/sounds/text_studio/sfx_fumble_mystic.ogg',
    aliases: ['fumble_fantasy', 'mystic_fail', 'seal_fail'],
  ),
];

/// 内置声库索引与别名解析工具（纯函数，零平台依赖）。
class TextSoundscapeCatalog {
  TextSoundscapeCatalog._();

  static final Map<String, TextSoundAssetSpec> _ambById = {
    for (final s in kTextBuiltinAmbSounds) s.id: s,
  };
  static final Map<String, TextSoundAssetSpec> _sfxById = {
    for (final s in kTextBuiltinSfxSounds) s.id: s,
  };
  static final Map<String, String> _ambAliasMap = {
    for (final s in kTextBuiltinAmbSounds) ...{
      s.id: s.id,
      for (final a in s.aliases) a.toLowerCase(): s.id,
    },
  };
  static final Map<String, String> _sfxAliasMap = {
    for (final s in kTextBuiltinSfxSounds) ...{
      s.id: s.id,
      for (final a in s.aliases) a.toLowerCase(): s.id,
    },
  };

  static bool isCustomId(String raw) =>
      raw.trim().toLowerCase().startsWith('custom:');

  static String normalizeCustomId(String raw) {
    final trimmed = raw.trim();
    if (trimmed.toLowerCase().startsWith('custom:')) {
      final slug = trimmed.substring(7).trim();
      return slug.isEmpty ? '' : 'custom:$slug';
    }
    return '';
  }

  /// 解析持续声场 ID：支持 `custom:<id>`、精确内置 ID 与常见英文同义词；未知返回 `null`。
  static String? resolveAmbId(String? raw) {
    final s = (raw ?? '').trim();
    if (s.isEmpty) return null;
    if (s.toLowerCase() == 'off' || s.toLowerCase() == 'none') return 'off';
    if (isCustomId(s)) {
      final cid = normalizeCustomId(s);
      return cid.isEmpty ? null : cid;
    }
    final key = s.toLowerCase().replaceAll(RegExp(r'[\s\-]+'), '_');
    return _ambAliasMap[key];
  }

  /// 解析瞬发音效 ID：支持 `custom:<id>`、精确内置 ID 与常见英文同义词；未知返回 `null`。
  static String? resolveSfxId(String? raw) {
    final s = (raw ?? '').trim();
    if (s.isEmpty) return null;
    if (isCustomId(s)) {
      final cid = normalizeCustomId(s);
      return cid.isEmpty ? null : cid;
    }
    final key = s.toLowerCase().replaceAll(RegExp(r'[\s\-]+'), '_');
    return _sfxAliasMap[key];
  }

  /// 解析背景音乐 BGM ID：支持 `off`/`stop`/`none`、`custom:<id>` 或直接写自定义曲目 `<id>`。
  static String? resolveBgmId(String? raw) {
    final s = (raw ?? '').trim();
    if (s.isEmpty) return null;
    final lower = s.toLowerCase();
    if (lower == 'off' ||
        lower == 'none' ||
        lower == 'stop' ||
        lower == 'clear') {
      return 'off';
    }
    if (isCustomId(s)) {
      final cid = normalizeCustomId(s);
      return cid.isEmpty ? null : cid;
    }
    return s;
  }

  static TextSoundAssetSpec? findAmb(String id) => _ambById[id];
  static TextSoundAssetSpec? findSfx(String id) => _sfxById[id];

  static String labelFor(
    String id, {
    List<TextCustomAudioEntry> customEntries = const [],
    Map<String, TextBaseSoundOverride> builtinOverrides = const {},
  }) {
    final slug = isCustomId(id) ? id.substring(7) : id;
    for (final entry in customEntries) {
      if (entry.id == slug || entry.customRef == id || entry.id == id) {
        return entry.name;
      }
    }
    if (isCustomId(id)) return slug;
    final customLabel = builtinOverrides[id]?.customLabelZh?.trim();
    if (customLabel != null && customLabel.isNotEmpty) return customLabel;
    return _ambById[id]?.labelZh ?? _sfxById[id]?.labelZh ?? id;
  }

  /// 供 GM 系统提示词附挂的极紧凑声库 ID 速查索引（按题材分组，极低 Token 占用）。
  static final String compactPromptIndex = () {
    final buf = StringBuffer();
    buf.writeln(
      'Built-in Ambience IDs (<amb id="..." vol="0.05..1.0" fade="60..6000" filter="none|muffled|radio|echo" pan="-1..1" pitch="0.75..1.3"/> or story_stage.amb_layers):',
    );
    for (final cat in const [
      TextSoundCategory.nature,
      TextSoundCategory.indoor,
      TextSoundCategory.urban,
      TextSoundCategory.tension,
    ]) {
      final ids = kTextBuiltinAmbSounds
          .where((e) => e.category == cat)
          .map((e) => e.id)
          .join(', ');
      buf.writeln('- ${cat.name}: $ids');
    }
    buf.writeln(
      'Built-in One-Shot SFX IDs (<sfx id="..." vol="0.05..1.0" filter="none|muffled|radio|echo" pan="-1..1" pitch="0.75..1.3"/> or schedule_event.sfx):',
    );
    for (final cat in const [
      TextSoundCategory.room,
      TextSoundCategory.props,
      TextSoundCategory.horror,
      TextSoundCategory.action,
      TextSoundCategory.tech,
      TextSoundCategory.check,
    ]) {
      final ids = kTextBuiltinSfxSounds
          .where((e) => e.category == cat)
          .map((e) => e.id)
          .join(', ');
      buf.writeln('- ${cat.name}: $ids');
    }
    return buf.toString().trimRight();
  }();
}

/// 一条活跃或快照化的持续声场轨参数。
@immutable
class TextSoundAmbLayer {
  const TextSoundAmbLayer({
    required this.id,
    this.vol = 0.60,
    this.fadeMs = 900,
    this.filter = TextAudioFilter.none,
    this.pan = 0.0,
    this.pitch = 1.0,
  });

  final String id;
  final double vol;
  final int fadeMs;
  final TextAudioFilter filter;
  final double pan;
  final double pitch;

  TextSoundAmbLayer copyWith({
    String? id,
    double? vol,
    int? fadeMs,
    TextAudioFilter? filter,
    double? pan,
    double? pitch,
  }) => TextSoundAmbLayer(
    id: id ?? this.id,
    vol: (vol ?? this.vol).clamp(0.0, 1.0).toDouble(),
    fadeMs: (fadeMs ?? this.fadeMs).clamp(60, 6000),
    filter: filter ?? this.filter,
    pan: (pan ?? this.pan).clamp(-1.0, 1.0).toDouble(),
    pitch: (pitch ?? this.pitch).clamp(0.75, 1.30).toDouble(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'vol': double.parse(vol.toStringAsFixed(2)),
    if (fadeMs != 900) 'fadeMs': fadeMs,
    if (filter != TextAudioFilter.none) 'filter': filter.name,
    if (pan.abs() > 0.01) 'pan': double.parse(pan.toStringAsFixed(2)),
    if ((pitch - 1.0).abs() > 0.01)
      'pitch': double.parse(pitch.toStringAsFixed(2)),
  };

  static TextSoundAmbLayer? tryFromJson(Map<String, dynamic> json) {
    final resolved = TextSoundscapeCatalog.resolveAmbId(
      (json['id'] ?? '').toString(),
    );
    if (resolved == null || resolved == 'off') return null;
    final rawVol = (json['vol'] as num?)?.toDouble() ?? 0.60;
    final rawFade = ((json['fadeMs'] ?? json['fade']) as num?)?.toInt() ?? 900;
    final rawPan = (json['pan'] as num?)?.toDouble() ?? 0.0;
    final rawPitch = (json['pitch'] as num?)?.toDouble() ?? 1.0;
    return TextSoundAmbLayer(
      id: resolved,
      vol: rawVol.clamp(0.05, 1.0).toDouble(),
      fadeMs: rawFade.clamp(60, 6000),
      filter: TextAudioFilter.fromName(json['filter']?.toString()),
      pan: rawPan.clamp(-1.0, 1.0).toDouble(),
      pitch: rawPitch.clamp(0.75, 1.30).toDouble(),
    );
  }

  String toCompactSummary() {
    final parts = <String>[
      id,
      'vol=${vol.toStringAsFixed(2)}',
      if (filter != TextAudioFilter.none) 'filter=${filter.name}',
      if (pan.abs() > 0.05) 'pan=${pan.toStringAsFixed(2)}',
    ];
    return parts.join(',');
  }

  @override
  bool operator ==(Object other) =>
      other is TextSoundAmbLayer &&
      other.id == id &&
      (other.vol * 100).round() == (vol * 100).round() &&
      other.fadeMs == fadeMs &&
      other.filter == filter &&
      (other.pan * 100).round() == (pan * 100).round() &&
      (other.pitch * 100).round() == (pitch * 100).round();

  @override
  int get hashCode => Object.hash(
    id,
    (vol * 100).round(),
    fadeMs,
    filter,
    (pan * 100).round(),
    (pitch * 100).round(),
  );
}

/// 零拷贝资产作用域引用工具（支持世界与设定包 `world:<groupId>/<file>` 与全局通用素材库 `general/<file>`）。
class TextWorldAssetRef {
  const TextWorldAssetRef._();

  static const String worldPrefix = 'world:';
  static const String generalPrefix = 'general/';

  static bool isWorldRef(String raw) => raw.startsWith(worldPrefix);
  static bool isGeneralRef(String raw) => raw.startsWith(generalPrefix);
  static bool isScopedRef(String raw) => isWorldRef(raw) || isGeneralRef(raw);

  static String makeWorldRef(String groupId, String fileName) {
    if (fileName.isEmpty || isScopedRef(fileName)) return fileName;
    return '$worldPrefix$groupId/$fileName';
  }

  static String worldRef(String groupId, String fileName) =>
      makeWorldRef(groupId, fileName);

  static String makeGeneralRef(String fileName) {
    if (fileName.isEmpty || isScopedRef(fileName)) return fileName;
    return '$generalPrefix$fileName';
  }

  static String generalRef(String fileName) => makeGeneralRef(fileName);

  static ({String groupId, String fileName})? parseWorldRef(String raw) {
    if (!isWorldRef(raw)) return null;
    final rest = raw.substring(worldPrefix.length);
    final slash = rest.indexOf('/');
    if (slash <= 0 || slash >= rest.length - 1) return null;
    final groupId = rest.substring(0, slash).trim();
    final fileName = rest.substring(slash + 1).trim();
    if (groupId.isEmpty ||
        fileName.isEmpty ||
        groupId.contains('..') ||
        fileName.contains('..') ||
        fileName.contains('/') ||
        fileName.contains('\\')) {
      return null;
    }
    return (groupId: groupId, fileName: fileName);
  }

  static String? parseGeneralRef(String raw) {
    if (!isGeneralRef(raw)) return null;
    final fileName = raw.substring(generalPrefix.length).trim();
    if (fileName.isEmpty ||
        fileName.contains('..') ||
        fileName.contains('/') ||
        fileName.contains('\\')) {
      return null;
    }
    return fileName;
  }
}

/// 单轨互斥背景音乐（BGM）活跃或快照态：切歌自动交叉淡入淡出，绝不叠歌、不打断环境声场。
@immutable
class TextSoundBgmState {
  const TextSoundBgmState({
    required this.id,
    this.vol = 0.65,
    this.fadeMs = 1200,
    this.loop = true,
  });

  final String id;
  final double vol;
  final int fadeMs;
  final bool loop;

  TextSoundBgmState copyWith({
    String? id,
    double? vol,
    int? fadeMs,
    bool? loop,
  }) => TextSoundBgmState(
    id: id ?? this.id,
    vol: (vol ?? this.vol).clamp(0.05, 1.0).toDouble(),
    fadeMs: (fadeMs ?? this.fadeMs).clamp(80, 6000),
    loop: loop ?? this.loop,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'vol': double.parse(vol.toStringAsFixed(2)),
    if (fadeMs != 1200) 'fadeMs': fadeMs,
    if (!loop) 'loop': false,
  };

  static TextSoundBgmState? tryFromJson(Map<String, dynamic> json) {
    final resolved = TextSoundscapeCatalog.resolveBgmId(
      (json['id'] ?? '').toString(),
    );
    if (resolved == null || resolved == 'off') return null;
    final rawVol = (json['vol'] as num?)?.toDouble() ?? 0.65;
    final rawFade = ((json['fadeMs'] ?? json['fade']) as num?)?.toInt() ?? 1200;
    return TextSoundBgmState(
      id: resolved,
      vol: rawVol.clamp(0.05, 1.0).toDouble(),
      fadeMs: rawFade.clamp(80, 6000),
      loop: json['loop'] != false,
    );
  }

  String toCompactSummary() => '$id,vol=${vol.toStringAsFixed(2)}';

  @override
  bool operator ==(Object other) =>
      other is TextSoundBgmState &&
      other.id == id &&
      (other.vol * 100).round() == (vol * 100).round() &&
      other.fadeMs == fadeMs &&
      other.loop == loop;

  @override
  int get hashCode => Object.hash(id, (vol * 100).round(), fadeMs, loop);
}

/// 内置基础声库（72 轨）的全局用户覆写记录：支持替换本地音频文件、自定义名称/标注、单轨无损增益微调与移除隐藏（随时可还原内置默认）。
@immutable
class TextBaseSoundOverride {
  const TextBaseSoundOverride({
    required this.id,
    this.customLabelZh,
    this.customNote,
    this.customFileName,
    this.gainDb = 0.0,
    this.autoNormalize = true,
    this.hidden = false,
  });

  final String id;
  final String? customLabelZh;
  final String? customNote;

  /// 用户替换的本地音频文件引用（通常为 `general:<fileName>`）。
  final String? customFileName;

  /// 单轨实时增益微调（dB，范围 -12.0 ~ +6.0，默认 0.0）。
  final double gainDb;

  /// 是否在播放/试听前自动对齐基准响度（默认开启，先归一化再叠加单轨增益微调）。
  final bool autoNormalize;

  /// 是否已从基础声库暴露池移除（内置条目随时可还原）。
  final bool hidden;

  double get gainMultiplier =>
      math.pow(10.0, gainDb.clamp(-12.0, 6.0) / 20.0).toDouble();

  bool get hasReplacedFile =>
      customFileName != null && customFileName!.trim().isNotEmpty;

  bool get hasAnyCustomization =>
      hidden ||
      !autoNormalize ||
      hasReplacedFile ||
      (customLabelZh != null && customLabelZh!.trim().isNotEmpty) ||
      (customNote != null && customNote!.trim().isNotEmpty) ||
      gainDb.abs() >= 0.05;

  TextBaseSoundOverride copyWith({
    String? customLabelZh,
    bool clearCustomLabelZh = false,
    String? customNote,
    bool clearCustomNote = false,
    String? customFileName,
    bool clearCustomFileName = false,
    double? gainDb,
    bool? autoNormalize,
    bool? hidden,
  }) => TextBaseSoundOverride(
    id: id,
    customLabelZh: clearCustomLabelZh
        ? null
        : (customLabelZh ?? this.customLabelZh),
    customNote: clearCustomNote ? null : (customNote ?? this.customNote),
    customFileName: clearCustomFileName
        ? null
        : (customFileName ?? this.customFileName),
    gainDb: (gainDb ?? this.gainDb).clamp(-12.0, 6.0).toDouble(),
    autoNormalize: autoNormalize ?? this.autoNormalize,
    hidden: hidden ?? this.hidden,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    if (customLabelZh != null && customLabelZh!.trim().isNotEmpty)
      'customLabelZh': customLabelZh!.trim(),
    if (customNote != null && customNote!.trim().isNotEmpty)
      'customNote': customNote!.trim(),
    if (customFileName != null && customFileName!.trim().isNotEmpty)
      'customFileName': customFileName!.trim(),
    if (gainDb.abs() >= 0.05) 'gainDb': double.parse(gainDb.toStringAsFixed(1)),
    if (!autoNormalize) 'autoNormalize': false,
    if (hidden) 'hidden': true,
  };

  factory TextBaseSoundOverride.fromJson(Map<String, dynamic> json) {
    final label = (json['customLabelZh'] as String?)?.trim();
    final note = (json['customNote'] as String?)?.trim();
    final file = (json['customFileName'] as String?)?.trim();
    return TextBaseSoundOverride(
      id: (json['id'] as String? ?? '').trim(),
      customLabelZh: (label != null && label.isNotEmpty) ? label : null,
      customNote: (note != null && note.isNotEmpty) ? note : null,
      customFileName: (file != null && file.isNotEmpty) ? file : null,
      gainDb: ((json['gainDb'] as num?)?.toDouble() ?? 0.0)
          .clamp(-12.0, 6.0)
          .toDouble(),
      autoNormalize: json['autoNormalize'] != false,
      hidden: json['hidden'] == true,
    );
  }
}

/// 本地导入的自定义音频（`.mp3 / .ogg / .wav / .flac`，支持故事专属、共享世界观组与全局通用素材库）。
@immutable
class TextCustomAudioEntry {
  const TextCustomAudioEntry({
    required this.id,
    required this.name,
    required this.fileName,
    this.note = '',
    this.kindHint = 'auto',
    this.gainDb = 0.0,
    this.autoNormalize = true,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String fileName;
  final String note;

  /// `'bgm'` | `'amb'` | `'sfx'` | `'auto'`
  final String kindHint;

  /// 单轨实时无损增益微调（dB，范围 -12.0 ~ +6.0，默认 0.0）。
  final double gainDb;

  /// 是否在播放/试听前自动对齐基准响度（默认开启，先归一化再叠加单轨增益微调）。
  final bool autoNormalize;
  final DateTime createdAt;

  bool get isBgm => kindHint == 'bgm';
  bool get isSfx => kindHint == 'sfx';
  bool get isAmb => kindHint == 'amb' || kindHint == 'auto';

  double get gainMultiplier =>
      math.pow(10.0, gainDb.clamp(-12.0, 6.0) / 20.0).toDouble();

  String get customRef => 'custom:$id';

  TextCustomAudioEntry copyWith({
    String? name,
    String? fileName,
    String? note,
    String? kindHint,
    double? gainDb,
    bool? autoNormalize,
  }) => TextCustomAudioEntry(
    id: id,
    name: name ?? this.name,
    fileName: fileName ?? this.fileName,
    note: note ?? this.note,
    kindHint: kindHint ?? this.kindHint,
    gainDb: (gainDb ?? this.gainDb).clamp(-12.0, 6.0).toDouble(),
    autoNormalize: autoNormalize ?? this.autoNormalize,
    createdAt: createdAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'fileName': fileName,
    if (note.trim().isNotEmpty) 'note': note.trim(),
    if (kindHint != 'auto') 'kindHint': kindHint,
    if (gainDb.abs() >= 0.05) 'gainDb': double.parse(gainDb.toStringAsFixed(1)),
    if (!autoNormalize) 'autoNormalize': false,
    'createdAt': createdAt.toIso8601String(),
  };

  factory TextCustomAudioEntry.fromJson(Map<String, dynamic> json) =>
      TextCustomAudioEntry(
        id: (json['id'] as String? ?? '').trim(),
        name: (json['name'] as String? ?? '').trim(),
        fileName: (json['fileName'] as String? ?? '').trim(),
        note: (json['note'] as String? ?? '').trim(),
        kindHint: (json['kindHint'] as String? ?? 'auto').trim(),
        gainDb: ((json['gainDb'] as num?)?.toDouble() ?? 0.0)
            .clamp(-12.0, 6.0)
            .toDouble(),
        autoNormalize: json['autoNormalize'] != false,
        createdAt:
            DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
            DateTime.now(),
      );
}

/// 传递给纯 UI 参数面板的实时三轨声场混音态快照（零引擎/零插件依赖）。
@immutable
class TextSoundscapeLiveState {
  const TextSoundscapeLiveState({
    this.muted = false,
    this.bgmVolume = 0.65,
    this.ambVolume = 0.45,
    this.sfxVolume = 0.75,
    this.voiceVolume = 0.85,
    this.voiceDucking = false,
    this.suspended = false,
    this.activeBgm,
    this.activeLayers = const [],
    this.previewingId,
    this.previewDuration,
  });

  final bool muted;
  final double bgmVolume;
  final double ambVolume;
  final double sfxVolume;

  /// 预留给未来 TTS 语音总线的默认音量。
  final double voiceVolume;

  /// 预留给未来 TTS 的自动闪避状态（激活时 BGM 与持续声场自动压低）。
  final bool voiceDucking;

  /// 窗口最小化或切离故事主会话时的暂停挂起状态。
  final bool suspended;

  /// 当前正在播放的单轨背景音乐 BGM（为空表示静默）。
  final TextSoundBgmState? activeBgm;

  final List<TextSoundAmbLayer> activeLayers;

  /// 设定集音频库独立试听通道当前正在试听的音轨 ID（不干扰故事声场快照）。
  final String? previewingId;
  final Duration? previewDuration;

  TextSoundscapeLiveState copyWith({
    bool? muted,
    double? bgmVolume,
    double? ambVolume,
    double? sfxVolume,
    double? voiceVolume,
    bool? voiceDucking,
    bool? suspended,
    TextSoundBgmState? activeBgm,
    bool clearActiveBgm = false,
    List<TextSoundAmbLayer>? activeLayers,
    String? previewingId,
    Duration? previewDuration,
    bool clearPreviewingId = false,
  }) => TextSoundscapeLiveState(
    muted: muted ?? this.muted,
    bgmVolume: bgmVolume ?? this.bgmVolume,
    ambVolume: ambVolume ?? this.ambVolume,
    sfxVolume: sfxVolume ?? this.sfxVolume,
    voiceVolume: voiceVolume ?? this.voiceVolume,
    voiceDucking: voiceDucking ?? this.voiceDucking,
    suspended: suspended ?? this.suspended,
    activeBgm: clearActiveBgm ? null : (activeBgm ?? this.activeBgm),
    activeLayers: activeLayers ?? this.activeLayers,
    previewDuration: clearPreviewingId
        ? null
        : (previewDuration ?? this.previewDuration),
    previewingId: clearPreviewingId
        ? null
        : (previewingId ?? this.previewingId),
  );
}
