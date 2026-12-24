# W.O.F NAI Studio · 内置音频来源与处理记录

本版随包音频由 W.O.F 项目使用 OpenAI Sound 生成，再经选片、剪辑、分层混音和响度处理。以文字描述重新制作，未沿用旧声库的音频片段或网络下载铃声。本文记录制作来源，不声明生成内容具有排他性。旧版发行包的素材说明见各自版本。

## 使用范围

- 生图完成提示音为 `assets/sounds/notification.mp3`，与剧情中的消息提示音分开。用户选择的提示音仍优先。
- 基础声库位于 `assets/sounds/text_studio/`。20 条循环环境音、52 条瞬发音效共用原有 72 个 ID。脚步、敲门、翻页、掷骰各有第二个版本，播放时交替选用，试听默认使用主版本。自定义替换不参与轮换。
- 合计 77 个文件，全部为 48 kHz 双声道。环境声采用匹配接点与等功率交叉淡化，长音轨流式播放。暴雨、舱室、声纳、机械落锁与厄运反噬使用本批次多层声音混合。
- 下表为成品文件的实测值，不含运行时音量和滤镜。短于 1 秒的音效只在测量时补静音。改动 OGG 后执行 `python tool/sound_peaks.py` 重建波形与响度索引，并复核循环接点和本清单。

## 成品清单

| ID | 分类 | 名称 | 文件 | 时长（秒） | 综合响度（LUFS） | 真峰值（dBTP） |
|---|---|---|---|---:|---:|---:|
| `completion` | 系统 | 生图完成 | `notification.mp3` | 1.535 | -22.0 | -2.7 |
| `rain` | 自然 | 暴雨打窗 | `amb_rain.ogg` | 52.362 | -23.2 | -2.0 |
| `rain_light` | 自然 | 林间细雨 | `amb_rain_light.ogg` | 48.575 | -26.3 | -8.2 |
| `wind` | 自然 | 冷风呼啸 | `amb_wind.ogg` | 55.630 | -23.2 | -5.1 |
| `fireplace` | 自然 | 壁炉柴火 | `amb_fireplace.ogg` | 49.489 | -23.2 | -2.4 |
| `forest` | 自然 | 森林鸟鸣 | `amb_forest.ogg` | 60.242 | -23.4 | -2.8 |
| `stream` | 自然 | 山涧溪流 | `amb_stream.ogg` | 50.853 | -23.3 | -3.0 |
| `ocean` | 自然 | 海浪拍岸 | `amb_ocean.ogg` | 62.100 | -23.3 | -3.0 |
| `night_crickets` | 自然 | 夏夜虫鸣 | `amb_night_crickets.ogg` | 54.639 | -26.4 | -10.4 |
| `tavern_murmur` | 室内与水下 | 酒馆微噪 | `amb_tavern_murmur.ogg` | 53.554 | -23.2 | -10.9 |
| `cave_drip` | 室内与水下 | 洞窟滴水 | `amb_cave_drip.ogg` | 55.475 | -23.1 | -2.8 |
| `clock_room` | 室内与水下 | 书房老钟 | `amb_clock_room.ogg` | 50.025 | -27.1 | -1.5 |
| `underwater` | 室内与水下 | 深水闷响 | `amb_underwater.ogg` | 56.241 | -23.2 | -2.6 |
| `city_street` | 都市与交通 | 都市街景 | `amb_city_street.ogg` | 58.344 | -23.1 | -8.0 |
| `train` | 都市与交通 | 列车铁轨 | `amb_train.ogg` | 59.038 | -23.2 | -5.3 |
| `vinyl` | 都市与交通 | 黑胶底噪 | `amb_vinyl.ogg` | 48.425 | -27.5 | -2.3 |
| `heartbeat` | 紧张氛围 | 压迫心跳 | `amb_heartbeat.ogg` | 52.961 | -24.9 | -2.4 |
| `hum` | 紧张氛围 | 机房低鸣 | `amb_hum.ogg` | 51.400 | -26.1 | -13.9 |
| `ship_hum` | 紧张氛围 | 舱室低频 | `amb_ship_hum.ogg` | 53.891 | -26.0 | -12.0 |
| `submarine_sonar` | 紧张氛围 | 潜艇声纳 | `amb_submarine_sonar.ogg` | 53.725 | -23.0 | -2.8 |
| `alarm_distant` | 紧张氛围 | 远处警笛 | `amb_alarm_distant.ogg` | 53.656 | -26.1 | -10.8 |
| `knock` | 门与脚步 | 敲门声 | `sfx_knock.ogg` | 1.136 | -20.0 | -4.5 |
| `knock` | 门与脚步 | 敲门声 · B | `sfx_knock_b.ogg` | 1.194 | -21.1 | -2.5 |
| `door_creak` | 门与脚步 | 木门吱呀 | `sfx_door_creak.ogg` | 1.522 | -20.3 | -2.1 |
| `door_slam` | 门与脚步 | 重门猛关 | `sfx_door_slam.ogg` | 0.852 | -20.1 | -3.5 |
| `hatch_close` | 门与脚步 | 金属舱门 | `sfx_hatch_close.ogg` | 1.186 | -20.1 | -5.2 |
| `footsteps` | 门与脚步 | 走廊脚步 | `sfx_footsteps.ogg` | 2.621 | -22.3 | -2.4 |
| `footsteps` | 门与脚步 | 走廊脚步 · B | `sfx_footsteps_b.ogg` | 2.525 | -24.0 | -2.4 |
| `light_switch` | 门与脚步 | 电灯开关 | `sfx_light_switch.ogg` | 0.223 | -24.9 | -2.4 |
| `keys_jingle` | 门与脚步 | 钥匙轻响 | `sfx_keys_jingle.ogg` | 0.560 | -20.2 | -4.6 |
| `drawer_shut` | 门与脚步 | 抽屉猛合 | `sfx_drawer_shut.ogg` | 0.920 | -20.0 | -2.9 |
| `page_turn` | 物件 | 翻动书页 | `sfx_page_turn.ogg` | 1.565 | -21.0 | -2.4 |
| `page_turn` | 物件 | 翻动书页 · B | `sfx_page_turn_b.ogg` | 1.245 | -20.7 | -1.6 |
| `book_close` | 物件 | 合上厚书 | `sfx_book_close.ogg` | 0.394 | -23.5 | -2.2 |
| `paper_tear` | 物件 | 撕碎纸张 | `sfx_paper_tear.ogg` | 1.550 | -20.4 | -4.3 |
| `camera_shutter` | 物件 | 相机快门 | `sfx_camera_shutter.ogg` | 0.866 | -22.3 | -2.0 |
| `coin_clink` | 物件 | 银币弹落 | `sfx_coin_clink.ogg` | 1.193 | -20.6 | -2.5 |
| `cork_pop` | 物件 | 拔开酒塞 | `sfx_cork_pop.ogg` | 0.257 | -20.0 | -2.6 |
| `glass_tap` | 物件 | 玻璃碰杯 | `sfx_glass_tap.ogg` | 0.868 | -20.0 | -6.7 |
| `glass_break` | 悬疑 | 镜面碎裂 | `sfx_glass_break.ogg` | 1.660 | -20.3 | -3.4 |
| `ringing` | 悬疑 | 影视耳鸣 | `sfx_ringing.ogg` | 3.830 | -33.9 | -29.9 |
| `thunder` | 悬疑 | 远雷轰鸣 | `sfx_thunder.ogg` | 5.878 | -20.9 | -2.5 |
| `horror_stinger` | 悬疑 | 恐怖骤惊 | `sfx_horror_stinger.ogg` | 2.208 | -19.0 | -6.3 |
| `horror_strings` | 悬疑 | 诡异弦乐 | `sfx_horror_strings.ogg` | 3.068 | -20.0 | -10.5 |
| `chains_creepy` | 悬疑 | 铁链拖响 | `sfx_chains_creepy.ogg` | 1.751 | -19.6 | -7.5 |
| `metal_scratch` | 悬疑 | 金属刮擦 | `sfx_metal_scratch.ogg` | 2.066 | -20.2 | -10.9 |
| `water_drop` | 悬疑 | 寂静水滴 | `sfx_water_drop.ogg` | 0.396 | -22.0 | -2.4 |
| `crow` | 悬疑 | 乌鸦嘶鸣 | `sfx_crow.ogg` | 0.766 | -20.1 | -12.0 |
| `bell_chime` | 悬疑 | 清脆钟鸣 | `sfx_bell_chime.ogg` | 1.914 | -20.1 | -4.8 |
| `sword_draw` | 动作 | 拔剑出鞘 | `sfx_sword_draw.ogg` | 0.435 | -20.3 | -7.6 |
| `sword_clash` | 动作 | 刀剑交锋 | `sfx_sword_clash.ogg` | 0.644 | -20.2 | -8.6 |
| `punch_hit` | 动作 | 重拳闷击 | `sfx_punch_hit.ogg` | 0.412 | -20.0 | -2.4 |
| `gunshot` | 动作 | 单发枪响 | `sfx_gunshot.ogg` | 0.980 | -19.3 | -2.3 |
| `wolf_howl` | 动作 | 远方狼嚎 | `sfx_wolf_howl.ogg` | 3.986 | -20.0 | -13.3 |
| `airlock_hiss` | 科技 | 气闸泄压 | `sfx_airlock_hiss.ogg` | 0.882 | -20.4 | -9.8 |
| `power_down` | 科技 | 全舱断电 | `sfx_power_down.ogg` | 1.530 | -20.0 | -5.6 |
| `radio_static` | 科技 | 对讲杂音 | `sfx_radio_static.ogg` | 0.631 | -20.3 | -7.3 |
| `lever_pull` | 科技 | 机械拉杆 | `sfx_lever_pull.ogg` | 0.611 | -20.1 | -5.1 |
| `typing` | 科技 | 键盘敲击 | `sfx_typing.ogg` | 1.107 | -23.5 | -2.3 |
| `elevator_ding` | 科技 | 电梯叮声 | `sfx_elevator_ding.ogg` | 0.908 | -19.9 | -11.1 |
| `doorbell` | 科技 | 复古门铃 | `sfx_doorbell.ogg` | 2.096 | -20.1 | -8.8 |
| `phone_ring` | 科技 | 手机来电 | `sfx_phone_ring.ogg` | 2.589 | -19.9 | -11.8 |
| `phone_vibrate` | 科技 | 手机震动 | `sfx_phone_vibrate.ogg` | 1.472 | -20.0 | -6.8 |
| `notification` | 科技 | 消息提示 | `sfx_notification.ogg` | 0.351 | -24.9 | -11.7 |
| `cinematic_boom` | 科技 | 震撼重击 | `sfx_cinematic_boom.ogg` | 3.640 | -18.0 | -3.3 |
| `tick` | 检定 | 倒计时滴答 | `sfx_tick.ogg` | 0.203 | -26.2 | -2.4 |
| `dice` | 检定 | 普通掷骰 | `sfx_dice.ogg` | 0.744 | -20.8 | -2.4 |
| `dice` | 检定 | 普通掷骰 · B | `sfx_dice_b.ogg` | 0.678 | -22.2 | -1.9 |
| `card_shuffle` | 检定 | 洗牌抽签 | `sfx_card_shuffle.ogg` | 1.686 | -23.5 | -2.3 |
| `tumbler` | 检定 | 开锁拨齿 | `sfx_tumbler.ogg` | 0.699 | -20.0 | -2.5 |
| `wheel` | 检定 | 轮盘/老虎机 | `sfx_wheel.ogg` | 1.995 | -20.7 | -1.4 |
| `crit` | 检定 | 大成功 · 通用清鸣 | `sfx_crit.ogg` | 1.114 | -20.2 | -5.4 |
| `fumble` | 检定 | 大失败 · 通用钝击 | `sfx_fumble.ogg` | 1.298 | -20.0 | -2.6 |
| `crit_mech` | 检定 | 大成功 · 机械落锁 | `sfx_crit_mech.ogg` | 0.833 | -20.2 | -5.0 |
| `fumble_mech` | 检定 | 大失败 · 机件卡死 | `sfx_fumble_mech.ogg` | 1.170 | -20.0 | -3.5 |
| `crit_mystic` | 检定 | 大成功 · 灵印清磬 | `sfx_crit_mystic.ogg` | 2.392 | -19.9 | -2.2 |
| `fumble_mystic` | 检定 | 大失败 · 厄运反噬 | `sfx_fumble_mystic.ogg` | 2.495 | -20.5 | -2.2 |
