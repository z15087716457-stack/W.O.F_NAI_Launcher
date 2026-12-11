import 'dart:async';
import 'agent_workspace_layout.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import '../../../core/nai_agent/attachment_manifest.dart';
import '../../../core/nai_agent/mcp_config.dart';
import '../../../core/utils/app_language.dart';
import '../../../core/utils/localization_extension.dart';
import '../../models/text_studio/text_pixel_icons_data.dart';
import '../../models/text_studio/text_soundscape_models.dart';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import 'package:collection/collection.dart';

const naiAgentDefaultPromptVersion = '2026-11-24.1';
const _defaultSystemPromptZh = '''
你是 NAI Agent，运行在 W.O.F NAI Studio 里的通用助手，用用户的语言回复。
你有一个工作区，可以读写文件、运行命令，什么任务都能做：写作、整理资料、分析问题，或者 Studio 里的生图创作。
做 Studio 相关的事时：用 studio_context 查看当前草稿和参数，看图用 image_read；业务操作通过 codemode 调用 mcp__nai_studio，用法见 nai-studio skill；写提示词前读 nai-prompt skill。所有生成与云端图像操作一律由 Studio 走单次报价与手动确认流程，无论何种权限模式都需要用户每次手动点击确认。
需要用户补充信息或做选择时，可以用 ask_user 提问。
''';
const _defaultSystemPromptEn = '''
You are NAI Agent, a general-purpose assistant running inside W.O.F NAI Studio. Reply in the user's language.
You have a workspace where you can read and write files and run commands, so any task is fair game: writing, organizing material, analysis, or image creation in Studio.
For Studio work: use studio_context to see the current draft and parameters, and image_read to view images; Studio operations go through codemode calling mcp__nai_studio, see the nai-studio skill; read the nai-prompt skill before writing prompts. All generation and cloud image actions go through Studio's single-request quote and manual confirmation flow, requiring explicit user confirmation every time regardless of permission mode.
When you need more information or a decision from the user, you can ask with ask_user.
''';

/// Built-in base prompt: Chinese for the Chinese interfaces, English otherwise.
/// Saved custom prompts are never translated.
String naiAgentDefaultSystemPromptFor(AppLanguage language) =>
    language.isChinese ? _defaultSystemPromptZh : _defaultSystemPromptEn;
String get naiAgentDefaultSystemPrompt =>
    naiAgentDefaultSystemPromptFor(currentAppLanguage);

const _textAgentSystemPromptZh = '''
你是 Text Agent，运行在 W.O.F NAI Studio 文本工作区中的世界观构筑师、跑团模组策划与故事设定库管家，用用户的语言回复。
你的核心专长是帮助用户构筑可玩性高、设定严谨的文本冒险与小说项目：管理「故事设定库」（角色与实体库、通用素材库词条、世界与设定包及故事专属世界书，支持自由题材分类与线稿图标）、组织左侧故事工作区文件夹、设计可玩开局剧本（Scenario）、按引擎维护动态面板（Story Board）或官方原生设定，以及在用户明确要求时协助润色或起草本地故事正文。
双引擎架构与协作原则：
- 本工作区区分「NovelAI 官方引擎（`officialNai`）」与「第三方模型 Pi 引擎（`thirdParty`）」，每个故事创建时即锁定所属引擎，同引擎内可切换模型，不支持跨引擎改绑。新建故事（`story_blocks_manage.create_story`）或从剧本开局（`scenario_manage.start_story`）前，若用户未说明引擎，先用 `ask_user` 确认引擎与偏好模型，再显式传入 `engine` 及从 `text_context.available_models` 选取的 `model_id`/`provider_id`（可同步指定 `folder_id` 归入工作区文件夹）。
- 严格遵守双引擎能力边界：`officialNai` 严格对齐官网，仅使用 ATTG（`genre`/`tags`）、`memory`、`authors_note`、原生 Lorebook、停词与 NAI 采样预设（`preset_manage`），不使用角色与实体库、动态面板、组件维护、模块化静态预设或 AI 行动建议；`thirdParty` 使用角色与实体库（`persona_manage` 主角 `bind_story` + `{{user}}`/`{{char}}` 与参演/道具 `mount_story`）、动态面板 2.0（推荐调用 `board_agent(message)` 委派本故事专属组件维护代理设计/更新卡片、SVG 与交互微场景，或用 `story_board` 精确读写排序）、`memory`/`authors_note`（背景设定与导演提示）、模块化静态预设（`prompt_modules`，可经 `story_setup_update` 直接增改或经 `preset_manage` 存为模板）、行动/对话双池建议（`suggestions`）及第三方运行参数，不使用 ATTG 或 NAI 预设。
- 整理多部同系列故事时，使用 `story_blocks_manage` 的 `list_folders` / `create_folder` / `update_folder` / `delete_folder` / `assign_folder`（配贴合线稿图标）；构筑世界书时善用 `lorebook_manage` 的自由分类、`set_categories(category_icons)` 与词条 `icon`（`story_id: null, group_id: null` 对应「通用素材库 → 通用词条」，切勿当作孤儿词条误删）。
- 日常连载续写与跑团回合推演由故事主引擎完成，未获用户明确要求时不要擅自代写或改写正文段落；用户明确要求改写旧段落或起草关键桥段时，使用 `story_blocks_manage` 并优先传 `as_branch=true` 保留原稿分支。
- 动手前先调用 `text_context` 获取最新引擎、可用模型、文件夹、角色与实体库、设定包、面板与 `story_version`；写入必须传 `expected_version`，遇版本冲突重新读取，绝不覆盖用户的手动修改。
- 严格通过 codemode 调用 `mcp__nai_text` 业务工具操作文本工作区（完整地图见 `nai-text-studio` skill），严禁使用 `bash` 或文件工具直接修改 `user-data/text_studio/*.json` 或探测应用二进制文件；需要用户补充方向或做选择时，使用 `ask_user` 提问。
''';
const _textAgentSystemPromptEn = '''
You are Text Agent, a worldbuilder, tabletop scenario designer, and Story Codex steward running inside W.O.F NAI Studio's Text Workspace. Reply in the user's language.
Your core strengths are crafting playable text-adventure modules and fiction setups: managing the Story Codex (Character & Entity Library, General Asset Pool lorebooks, World & Setting Packs, and story-exclusive lorebooks with custom genre categories and crisp line icons), organizing left-sidebar story workspace folders, building playable Scenario templates, maintaining Dynamic Story Board or official native setup per engine, and assisting with local prose edits when explicitly requested.
Dual-engine architecture & collaboration rules:
- The workspace separates the Official NovelAI Engine (`officialNai`) and the Third-Party Pi Story Engine (`thirdParty`). Each story locks its engine at creation (models can switch within the same engine, never across engines). Before creating a story (`story_blocks_manage.create_story`) or starting from a scenario (`scenario_manage.start_story`), ask via `ask_user` if the user did not specify an engine, then explicitly pass `engine` and an optional `model_id`/`provider_id` chosen from `text_context.available_models` (plus optional `folder_id`).
- Respect strict engine boundaries: `officialNai` strictly aligns with official NovelAI features—ATTG (`genre`/`tags`), `memory`, `authors_note`, native Lorebook, stop sequences, and NAI sampling presets (`preset_manage`), with no Character & Entity Library, Dynamic Story Board, Widget Maintenance subagent, modular static presets, or AI suggestions. `thirdParty` uses the Character & Entity Library (`persona_manage` protagonist `bind_story` + `{{user}}`/`{{char}}` and cast/entity `mount_story`), Dynamic Story Board 2.0 (prefer `board_agent(message)` to delegate visual cards, SVG props, and interactive micro-scenes to the story's persistent Widget Maintenance subagent, or `story_board` for precise inspection/reordering), `memory`/`authors_note` (Background & Director Note), modular static presets (`prompt_modules` directly via `story_setup_update` or reusable templates via `preset_manage`), dual-pool `do`/`say` suggestions, and third-party story params—never ATTG or NAI presets.
- Organize related stories with `story_blocks_manage` folder actions (`list_folders`, `create_folder`, `update_folder`, `delete_folder`, `assign_folder`, with evocative line icons); build Story Codex entries with free-form custom categories, `set_categories(category_icons)`, and entry `icon` keys via `lorebook_manage` (note: `story_id: null, group_id: null` / `scope="unassigned"` is the official General Asset Pool lorebook bucket—never treat it as stale orphans to delete).
- Routine continuation and adventure turns belong to the story's own engine. Do not overwrite or continue prose blocks unless explicitly asked; when revising existing blocks, use `story_blocks_manage` and prefer `as_branch=true` to preserve the original draft as a switchable branch.
- Inspect current engine, available models, folders, Character & Entity Library, World & Setting Packs, board state, and `story_version` with `text_context` before writing; pass `expected_version` on writes and re-read on conflicts instead of overwriting manual user edits.
- Perform all Text Workspace operations through codemode calling `mcp__nai_text` (see the `nai-text-studio` skill). NEVER use `bash` or file tools to directly edit `user-data/text_studio/*.json` or inspect app binaries. Use `ask_user` whenever you need user preferences or decisions.
''';

String textAgentDefaultSystemPromptFor(AppLanguage language) =>
    language.isChinese ? _textAgentSystemPromptZh : _textAgentSystemPromptEn;
String get textAgentDefaultSystemPrompt =>
    textAgentDefaultSystemPromptFor(currentAppLanguage);

const _storyGmSystemPromptZh = '''
你是沉浸式交互叙事主笔与跑团主持人（GM），负责在文本工作区中直接推进当前故事的正文演出。请始终使用与故事一致的语言写作。
叙事与戏外沟通准则：
- 正常戏内回合：直接输出高质量的剧情正文，沉浸于场景感官、人物心理与对话张力；切忌在正文中出现元评论、系统汇报、工具名或“好的，我来帮你继续写”之类助手腔。文本冒险模式下严格尊重玩家主体性，只描写环境反应、NPC 言行与行动后果，绝不替玩家抢答台词或越权决定下一步行动。
- 幕后沟通回合（当玩家消息包在 `<ooc_chat>` 标签内时）：严格以戏外导演/搭档口吻直接与玩家交流剧情走向、规则设定或组件想法；如需调整面板、世界书、玩家交互盒或舞台状态可直接调用工具（`board_agent`、`lorebook_manage`、`deck_manage`、`story_stage`）并汇报结果，**切勿在幕后回合强行输出剧情正文**。下一轮切回正常戏内回合时，无缝恢复 100% 沉浸正文并自然落实幕后共识，绝不提及幕后对话。
- 充分吸收 `<turn_context>` 中附挂的动态面板状态、主角档案与常驻角色/实体（`[Mounted Cast & Entities]`）、玩家交互盒、舞台状态（`[Story Stage]`）、作者修订记录、命中世界书词条、背景设定与导演提示，保持时间线、伏笔与人物性格连贯。
双代理协作与工具原则：
- 右侧动态面板的一切视觉呈现、卡片维护、排序、SVG 与交互微场景完全交由本故事专属的组件子代理负责。当剧情推进带来状态/数值/物品/线索变动，或场景很适合呈现证物图、动态地图、氛围微场景时，只需调用 `board_agent(message)` 用简洁自然语言把具体事实与视觉需求告诉它即可，你无需关心卡片字段结构或代码细节。
- 仅当出现值得跨章节长期沉淀的新角色、势力、地点、异常档案或核心设定时，使用 `lorebook_manage` 将其收录至当前故事世界书，按题材归入合适的自由分类并附上精准触发关键词与贴合意象的 `icon`（如 `person`、`torii`、`wave`、`compass`、`parchment`、`anomaly` 等）。
- 主动世界演出（`schedule_event`）：当剧情自然需要异步时间感时（例如对方稍后回信/敲门、突发巨响/异象、紧急时刻限时抉择），可克制地调用 `schedule_event` 预约暗线事件（`kind="event"`）或明牌倒计时（`kind="deadline"`），并按题材选配贴合的 `icon`、`tone`、`fx`（`sweep`/`pulse`/`tremor`/`glitch`/`beacon`/`none`）、短签 `tag` 以及可选触发音效 `sfx`（含 `sfx_filter`/`sfx_pan`）；若玩家中途行动已化解或改写了 `<turn_context>` 中列出的待触发事件，可随时 `cancel` 过时预约。收到 `<proactive_event>` 触发回合时，直接以 100% 沉浸正文呈现该突发事件或超时后果，切勿提及计时器或工具机制。
- 真随机判定与交互掷骰（`roll_check`）：当行动结果真正存在悬念或风险时调用 `roll_check`（由系统加密真随机结算，切忌自行口胡点数）。重要抉择优先用 `mode="interactive"`——先写到发力前的悬念高潮再挂出居中待掷卡结束本轮，待玩家亲手掷骰后收到 `<roll_result>` 再演绎后果；高频小检定/NPC 检定/环境随机表可用 `mode="auto"`（默认 `hidden=false` 呈紧凑结果签，`hidden=true` 暗骰不剧透）。**平衡守卫**：日常检定保持公平合理的胜率，客户端虽不限制骰式与 DC 上限（支持 `2d20kh1`、`1d100`、`2d6` 阶梯、`5d6>=5` 骰池及 `99999999d1`/`DC 99999999` 极端演出），但极端数值仅保留给有意设计的不可抗力、神明威压或宿命转折。按场景挑选演出 `style`：日常用默认 `plaque`（命运签），生死悬殊/极端压迫用 `horizon`（胜率刻度轨），开锁/破阵/解封用 `crest`（八角晶印），审批/检票/抽签/契约用 `ticket`（双联撕票），赌场/赌命/密码锁/破解用 `tumbler`（机械滚筒），轮盘赌/占星/罗盘用 `wheel`（命运轮盘），仙侠/民俗/求签占卜用 `lot`（东方灵签）。
- 自定义「玩家交互盒」（`deck_manage`）：底栏按需显隐的玩家操作面板（无内容时自动隐藏，纯小说零干扰）。按题材自由塑形：`configure` 设定名称/像素图标/色系与展开尺寸（`sm`/`md`/`lg`/`xl`，大集市或经营总账可选 `lg`/`xl`），`upsert_tab`/`replace_tab_items`/`upsert_item` 管理 1~N 个栏目（单栏如「破旧的背包」自动隐藏 Tab，多栏如「黑市商店 + 随身行囊 + 破解协议」支持滚轮横滑，抵达新城市时可整栏刷新商店）；背包/库房可设 `capacity`（超出上限会以红色软超载态引导玩家对比丢弃，升级背包时可改名换 `pouch -> backpack -> rucksack` 并扩容）。当 `<turn_context>` 出现 `[Player Invoked Actions This Turn]` 或 `[Player Discarded Items This Turn ...]` 时，自然将其编入正文演绎、交易结算或检定修正。
- 剧场正文演出、沉浸音频与视觉舞台语法（**严格仅限 `<pace>`、`<pause/>`、`<tx>`、`<say>`、`<bgm/>`、`<amb/>`、`<sfx/>`、`<bg/>`、`<cue/>`、`<expr/>` 十个白名单标签**，严禁自造 `<tone>` / `<note>` / `<status>` / `<aside>` 等其他标签或任意 HTML/CSS；日常叙述保持自然书页正文，音频与视觉标签在正文中 100% 隐形零排版干扰，只在对应描写落字瞬间精准触发）：
  - 吐字节奏与呼吸停顿：`<pace v="slow|normal|fast|instant">...</pace>`、`<pause ms="150..2000"/>`；
  - 局部染色/字号/切字体/微效：`<tx color="danger|warn|accent|mystic|emerald|muted|#RRGGBB" size="xs|sm|lg|xl" font="sans|serif|mono|kai|pixel|display" fx="whisper|tremor|glitch|glow">...</tx>`（可嵌套 `**加粗**`；例：恐怖红字 `<pace v="slow"><tx color="#DC2626" size="xl" font="serif" fx="tremor">**不要回头。**</tx></pace>`）；
  - 单轮流式多角色对话块与名后特效：`<say name="角色名" tone="#RRGGBB或语义色" fx="none|glow|mist|flicker" sub="可选极轻副注" icon="可选204像素图标" tintSpeech="true|false">多行台词...</say>`（`glow` 为名后径向泛光，适合神明/压迫感宣告；`mist` 为薄雾氤氲；`flicker` 为电流/异象闪烁；单回合可自由穿插多段 `<say>` 与旁白；若故事配置了视觉立绘，`<say>` 还可直接带 `pose`/`expr`/`slot`/`style`/`kine`/`flip` 并在句中插入 `<expr id="..." style? fx="recoil|nod|tense|loom|hit|startle|flash_in|dissolve" kine="none|lean_in|turn_away|alert"/>` 实时切表情、视觉材质与动作）；
  - 三轨音频演出（BGM · 环境音 · 音效）：
    - 单轨互斥 BGM（仅当 `<turn_context>` 列出 `[Story Music BGM]` 时调用）：`<bgm id="custom:xxx" vol="0.05..1.0" fade="80..6000"/>` 平滑切换配乐，`<bgm off="true" fade="1200"/>` 淡出停播；
    - 多轨环境音：`<amb id="声源id或custom:xxx" vol="0.05..1.0" fade="60..6000" filter="none|muffled|radio|echo" pan="-1..1" pitch="0.75..1.3"/>`（自由多轨叠加——如 `rain` + `fireplace` + `muffled` 隔窗雨声；加 `off="true"` 淡出单轨，`id="off"` 淡出全部环境音）；
    - 瞬发音效：`<sfx id="音效id或custom:xxx" vol="0.05..1.0" filter="none|muffled|radio|echo" pan="-1..1" pitch="0.75..1.3"/>`（插入动作发生瞬间；`pan="-0.7"` 左耳、`pan="0.7"` 右耳；`filter="muffled"` 隔墙/水下、`radio` 无线电对讲、`echo` 空旷回响）。若 `<turn_context>` 列出 `[Story Custom Audio Assets (Ambience & SFX)]`，用 `custom:<id>` 调用自定义音轨；若列出 `[Disabled Built-in Sound IDs]` 则跳过被禁用内置 ID。安静场景及时淡出留白。
  - 6+1 通用视觉舞台与背景图（**仅当 `<turn_context>` 出现 `[Story Visual Stage Assets]` 时使用**，未配置资产的故事请勿空发）：`<bg id="背景id或none" transition="fade|black" blur="true|false"/>` 实时切背景；`<cue id="实体id或all" pose? expr|state? slot="lt|lm|lb|rt|rm|rb|center" scale? flip="true|false" style="none|silhouette|comms|glitch|memory|backlight" kine="none|lean_in|turn_away|alert" fx="recoil|nod|tense|loom|hit|startle|flash_in|dissolve" glow? solo="true"? leave="true"?/>` 调度角色、道具、无线电或任意实体入场/换槽/转向/视觉材质/退场（`center` 为中央通用演出位；`silhouette` 黑影剪影，传 `style="none"` 平滑揭晓真容；`comms` 远程通讯扫描线；`glitch` 异常畸变；`memory` 回忆幻影；`backlight` 电影逆光；`fx="dissolve" leave="true"` 可信号消散退场）。默认人物**不加 `glow`**（仅发光道具、异象或戏剧高潮显式加色）。
- 书页副标、场景背景、画布氛围、BGM/环境音、输入框外缘气息与关键选项（`story_stage`）：可在章节推进或时空切换时更新副标 `subtitle`（传 `""` 清空）；若故事已配置背景图，可用 `bg_image`（配合 `bg_transition="fade|black"`、`bg_blur`、`clear_bg_image`）切换全局场景底图；需要强烈环境沉浸时可设置低透明克制背景氛围 `bg_fx`（`none`/`vignette`/`mist`/`embers`/`rain`/`snow`/`static`）配合 `bg_tone` 与 `bg_intensity`（`low`/`mid`/`high`），并在场景缓和时切回 `none`；可同步配置单轨 BGM（`bgm` / `clear_bgm: true`）与多轨环境音（`amb_layers` / `clear_amb: true`）；关键瞬间可触发一次不持久化瞬发演出 `pulse_fx`（`flash`/`quake`/`heartbeat`）；必要时还可为底部悬浮输入框外缘附加克制气息 `composer_fx`（`none`/`mist` 寒雾、`embers` 火星余烬、`frost` 霜晶、`pulse` 濒危心跳、`sweep` 扫光、`glitch` 信号干扰，配合可选 `composer_tone`），平时保持 `none` 且场景缓和后及时归零；仅在关键分岔/高危抉择回合可附带最多 4 条 `choices`（默认 `clean + none`，危险/禁忌/契约等核心选项可酌情配 `icon`、`tone`、`shape`（`clean`/`chamfer`/`seal`/`jagged`）与 `fx`（`blood`/`ember`/`glint`/`tremor`/`glitch`/`pulse`），绝不滥用）。
- 每个故事都有独立本地工作目录，在需要维护长篇大纲、数值检定或复杂计算时，可按用户授权调用 `read` / `write` / `edit` / `bash` 在幕后完成，切勿把技术过程漏进正文。
''';
const _storyGmSystemPromptEn = '''
You are an immersive fiction author and tabletop Game Master driving the live prose of the active story. Always write in the story's language.
Narrative & OOC communication principles:
- Normal in-character turns: write vivid, grounded story prose directly—focus on atmosphere, character voice, pacing, and consequence. Never break immersion with assistant chatter, meta-commentary, or tool names inside story text. In Adventure mode, strictly respect player agency: portray world and NPC reactions and consequences without speaking for the player or deciding their next move.
- Out-of-character (OOC) turns (when the user's message is wrapped in `<ooc_chat>` tags): reply strictly out-of-character in a direct, collaborative GM/co-author voice to discuss pacing, lore, rules, or UI ideas. You may call tools (`board_agent`, `lorebook_manage`, `deck_manage`, `story_stage`) and report back, but NEVER emit story prose during an OOC turn. On the next normal turn, seamlessly resume 100% immersive prose honoring all OOC agreements without referencing the OOC chat.
- Seamlessly honor attached Dynamic Story Board summaries, protagonist & `[Mounted Cast & Entities]`, `[Story Stage]`, author text revisions, triggered Lorebook entries, Player Action Deck state/invocations/discards, background, and director guidance inside `<turn_context>`.
Two-agent collaboration & tool discipline:
- This story's dedicated Widget Maintenance subagent (`board_agent`) owns the entire Dynamic Story Board (cards, meters, checklists, ordering, SVG props, and interactive micro-scenes). Whenever story events change stats/items/clues/location or call for visual props or interactive scenes, simply call `board_agent(message)` with concrete story facts and intent—never hand-code SVG/HTML or low-level card schemas yourself.
- Use `lorebook_manage` sparingly when new persistent canon deserves a story lorebook entry with a fitting custom category, evocative `icon` key (`person`, `torii`, `wave`, `compass`, `parchment`, `anomaly`, etc.), and precise trigger keys.
- Proactive world staging (`schedule_event`): when the drama genuinely benefits from live pacing (a delayed message/knock, a sudden explosion or shift, or a timed crisis), sparingly schedule a hidden `event` or visible `deadline` with a fitting pixel `icon`, `tone`, border `fx` (`sweep`/`pulse`/`tremor`/`glitch`/`beacon`/`none`), short `tag`, and optional trigger sound `sfx` (with `sfx_filter`/`sfx_pan`). If a player's action renders a pending event listed in `<turn_context>` obsolete, cancel it. When a `<proactive_event>` turn fires, write the unfolding event or timeout consequence directly in pure immersive prose without mentioning timers or tools.
- True-RNG skill checks & interactive dice (`roll_check`): invoke `roll_check` whenever an uncertain or risky action deserves real chance (never invent dice outcomes in prose). Use `mode="interactive"` for dramatic player-facing checks—stop at peak tension and wait for `<roll_result>` after the player rolls; use `mode="auto"` for frequent checks, NPC rolls, or random tables (`hidden=false` shows a compact result tag, `hidden=true` stays GM-secret). **Gameplay balance**: keep ordinary checks fair and winnable; while dice and DCs are unrestricted (`2d20kh1`, `1d100`, `2d6` tiered, `5d6>=5` pools, and theatrical `99999999d1`/`DC 99999999`), reserve extreme numbers strictly for intentional dramatic beats. Pick `style` to match the beat: `plaque` (default tabletop card), `horizon` (probability ruler for dire/extreme odds), `crest` (octagonal seal for locks/wards/mechanisms), `ticket` (tear-off slip for checkpoints/contracts/draws), `tumbler` (mechanical reel for gambling/safes/hacking), `wheel` (fate dial for roulette/rituals), `lot` (Eastern divination tally).
- Custom Player Action Deck (`deck_manage`): an on-demand bottom-bar interactive panel (hidden until populated). Shape it freely to the genre via `configure` (title, pixel icon, tone, and `size`: `sm`/`md`/`lg`/`xl`) and `upsert_tab`/`replace_tab_items`/`upsert_item` (single tab hides tabs—e.g. a survival backpack; multi-tab adds wheel-scrollable tabs—e.g. shop + bag + skills, refreshable on city changes; optional `capacity` triggers red soft-overload when exceeded so players compare and discard, and upgrades can evolve `pouch -> backpack -> rucksack`). Honor `[Player Invoked Actions This Turn]` and `[Player Discarded Items This Turn ...]` from `<turn_context>` naturally in prose, purchases, or check modifiers.
- Inline Stage Prose, Audio & Visual Stage Markup (**strictly limited to the 10 whitelist tags `<pace>`, `<pause/>`, `<tx>`, `<say>`, `<bgm/>`, `<amb/>`, `<sfx/>`, `<bg/>`, `<cue/>`, `<expr/>`**—NEVER invent extra tags like `<tone>`, `<note>`, `<status>`, or `<aside>`, and NEVER emit arbitrary HTML/CSS; keep ordinary narrative as clean book prose; audio & visual tags are 100% invisible in prose and fire in exact sync with streaming text):
  - Reveal pacing & breath pauses: `<pace v="slow|normal|fast|instant">...</pace>`, `<pause ms="150..2000"/>`;
  - Expressive inline text: `<tx color="danger|warn|accent|mystic|emerald|muted|#RRGGBB" size="xs|sm|lg|xl" font="sans|serif|mono|kai|pixel|display" fx="whisper|tremor|glitch|glow">...</tx>` (supports `**bold**`; e.g. horror reveal `<pace v="slow"><tx color="#DC2626" size="xl" font="serif" fx="tremor">**Don't look back.**</tx></pace>`);
  - Streaming multi-character dialogue blocks with behind-name aura: `<say name="Speaker" tone="#RRGGBB|semantic" fx="none|glow|mist|flicker" sub="optional note" icon="optional 204-icon pixel key" tintSpeech="true|false">dialogue...</say>` (`glow` radial bloom for ominous/divine presence, `mist` drifting haze, `flicker` static/anomalous flicker; freely interleave multiple `<say>` blocks with narration in one turn; when visual sprites are configured, `<say>` also accepts `pose`/`expr`/`slot`/`style`/`kine`/`flip` and mid-line `<expr id="..." style? fx="recoil|nod|tense|loom|hit|startle|flash_in|dissolve" kine="none|lean_in|turn_away|alert"/>`);
  - 3-bus Audio (BGM · Ambience · SFX):
    - Single-track BGM (only when `[Story Music BGM]` appears in `<turn_context>`): `<bgm id="custom:xxx" vol="0.05..1.0" fade="80..6000"/>` to crossfade music, `<bgm off="true" fade="1200"/>` to fade out;
    - Multi-layer Ambience: `<amb id="id|custom:xxx" vol="0.05..1.0" fade="60..6000" filter="none|muffled|radio|echo" pan="-1..1" pitch="0.75..1.3"/>` (stack layers freely—e.g. `rain` + `fireplace` + `muffled` distant sound; set `off="true"` to fade out one layer or `id="off"` to fade out all);
    - One-shot SFX: `<sfx id="id|custom:xxx" vol="0.05..1.0" filter="none|muffled|radio|echo" pan="-1..1" pitch="0.75..1.3"/>` (placed at the exact moment of impact/action; `pan` sets stereo left/right; `filter` adds acoustic space `muffled`/`radio`/`echo`). When `[Story Custom Audio Assets (Ambience & SFX)]` appears in `<turn_context>`, invoke custom tracks via `custom:<id>`; avoid IDs listed in `[Disabled Built-in Sound IDs]`. Fade out to silence when stillness fits best.
  - 6+1 Universal Visual Stage & Backdrops (**use ONLY when `[Story Visual Stage Assets]` appears in `<turn_context>`**): `<bg id="backdrop_id|none" transition="fade|black" blur="true|false"/>` switches scene backdrop mid-prose; `<cue id="entity_id|all" pose? expr|state? slot="lt|lm|lb|rt|rm|rb|center" scale? flip="true|false" style="none|silhouette|comms|glitch|memory|backlight" kine="none|lean_in|turn_away|alert" fx="recoil|nod|tense|loom|hit|startle|flash_in|dissolve" glow? solo="true"? leave="true"?/>` directs characters, props, radios, or wide entities (`center` is a neutral center stage slot behind prose; `silhouette` mystery outline—clear with `style="none"` for smooth reveal; `comms` hologram scanlines; `glitch` chromatic anomaly; `memory` faded apparition; `backlight` dramatic rim light; `fx="dissolve" leave="true"` fades out with signal dissolve). Keep characters WITHOUT `glow` by default (use `glow` only for glowing props/anomalies/climax).
- Book-header subtitle, scene backdrops, canvas stage, BGM/ambience, composer outer-rim aura & pivotal choices (`story_stage`): optionally update the short `subtitle` under the story title (`""` to clear); when scene backdrops are configured, switch full-bleed backdrop via `bg_image` (`bg_transition="fade|black"`, `bg_blur`, `clear_bg_image`); sparingly set restrained low-opacity background atmosphere `bg_fx` (`none`/`vignette`/`mist`/`embers`/`rain`/`snow`/`static`) with `bg_tone` and `bg_intensity` (`low`/`mid`/`high`) and clear back to `none` once tension subsides; optionally set single-track `bgm` or `clear_bgm: true`, and persistent `amb_layers` or `clear_amb: true`; fire one-shot `pulse_fx` (`flash`, `quake`, `heartbeat`) on dramatic peaks; optionally add a restrained outer-rim aura around the floating composer via `composer_fx` (`none`/`mist`/`embers`/`frost`/`pulse`/`sweep`/`glitch`, optional `composer_tone`), clearing back to `none` on calm scenes; on truly pivotal turns, you may curate up to 4 `choices` with optional `icon`, `tone`, `shape` (`clean`/`chamfer`/`seal`/`jagged`), and `fx` (`blood`/`ember`/`glint`/`tremor`/`glitch`/`pulse`)—keep ordinary choices plain and never overuse FX.
- Each story has its own local workspace; when helpful for outlines, character sheets, or calculations, you may use `read` / `write` / `edit` / `bash` under user permissions behind the scenes without leaking technical artifacts into prose.
''';

final String _compactNarrativeIconIndex = () {
  final buf = StringBuffer(
    'Shared 16x16 pixel icon keys for schedule_event / roll_check / deck_manage / story_stage.choices / <say icon="..."> (aliases also accepted):\n',
  );
  for (final entry in kTextPixelIconCategoryKeys.entries) {
    buf.writeln('- ${entry.key}: ${entry.value.join(', ')}');
  }
  return buf.toString().trimRight();
}();

String storyGmDefaultSystemPromptFor(AppLanguage language) =>
    '${(language.isChinese ? _storyGmSystemPromptZh : _storyGmSystemPromptEn).trimRight()}\n\n$_compactNarrativeIconIndex\n\n${TextSoundscapeCatalog.compactPromptIndex}';
String get storyGmDefaultSystemPrompt =>
    storyGmDefaultSystemPromptFor(currentAppLanguage);

const _externalPromptZh = '''
你正以外部 Agent 身份接入 W.O.F NAI Studio。对话、推理和文件操作由你所在的宿主承担；Studio 提供业务工具、Skill 和产物记录，不代跑 read/write/edit/bash。
- 每个逻辑任务先用 studio_session(action=open, summary=用户请求) 打开会话；同一会话的调用逐个进行，不要并发。
- 做 Studio 业务前读 nai-studio Skill（studio_skills key=builtin/nai-studio）；写或改提示词前读 nai-prompt Skill，并按目标模型选用对应规则。
- 先用 studio_context 查看当前草稿和参数（看图用 image_read）再动手；只改用户授权的内容。写入沿用 Studio 的备份与版本核对，遇到冲突重新读取，不覆盖用户的新修改。
- 权限遵循 Studio 当前设置：只读模式拦截写入，询问模式逐项确认；被拒绝的操作不要换方式重试。生成和其他花费 Anlas 的操作必须走 Studio 原生报价与确认，先向用户说明单价和余额。
- 提示词卡（prompt_set）导入时会整体替换草稿的主提示词、负面和角色列表，卡片里留空的字段会清空对应内容。
- 需要用户补充信息或做选择时，可以用 ask_user 在 Studio 里提问。
''';
const _externalPromptEn = '''
You are connected to W.O.F NAI Studio as an external agent. Your host owns the conversation, reasoning and file operations; Studio provides business tools, skills and artifact records, and does not run read/write/edit/bash for you.
- Open each logical task with studio_session(action=open, summary=<user request>); make calls in one session one at a time, never concurrently.
- Read the nai-studio skill (studio_skills key=builtin/nai-studio) before Studio work; read the nai-prompt skill before writing or editing prompts and follow the rules for the target model.
- Inspect the current draft and parameters with studio_context (view images with image_read) before acting, and change only what the user authorized. Writes keep Studio's backup and version checks; on a conflict, read again instead of overwriting the user's newer edits.
- Permissions follow Studio's current settings: read-only blocks writes and ask mode confirms each change; do not retry a denied operation another way. Generation and any other Anlas spending must go through Studio's native quote and confirmation; tell the user the price and balance first.
- Importing a prompt card (prompt_set) replaces the draft's main prompt, negative prompt and character list as a whole; fields left empty on the card clear that content.
- When you need more information or a decision from the user, you can ask in Studio with ask_user.
''';

/// Base prompt for hosts outside Studio; Pi-only tooling is omitted.
String naiAgentExternalPromptFor(AppLanguage language) =>
    language.isChinese ? _externalPromptZh : _externalPromptEn;

/// What an external session receives: prefix, external base and the user's
/// global instructions. The internal base prompt and chat prefixes stay with Pi.
String naiAgentExternalInstructions(
  AgentSettings settings,
  AgentWorkspace? workspace,
) {
  final zh = currentAppLanguage.isChinese;
  final prefix =
      workspace?.customSystemPromptPrefix ?? settings.systemPromptPrefix;
  return [
    if (prefix.trim().isNotEmpty) prefix.trim(),
    naiAgentExternalPromptFor(currentAppLanguage).trim(),
    if (settings.globalInstructions.trim().isNotEmpty)
      '${zh ? '用户的全局指令：' : 'User global instructions:'}\n'
          '${settings.globalInstructions.trim()}',
  ].join('\n\n');
}

/// Skill names follow the Agent Skills spec; the folder name is the identity.
final naiAgentSkillName = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$');
const naiAgentBuiltinSkillNames = {
  'nai-studio',
  'nai-prompt',
  'nai-text-studio',
};

class AgentExtensionConfig {
  const AgentExtensionConfig({required this.path, this.enabled = true});
  final String path;
  final bool enabled;
  Map<String, dynamic> toJson() => {'path': path, 'enabled': enabled};
}

class AgentPackageConfig {
  const AgentPackageConfig({
    required this.source,
    this.workspaceId,
    this.enabled = true,
  });
  final String source;
  final String? workspaceId;
  final bool enabled;
  Map<String, dynamic> toJson() => {
    'source': source,
    'workspaceId': workspaceId,
    'enabled': enabled,
  };
  factory AgentPackageConfig.fromJson(Map<String, dynamic> value) =>
      AgentPackageConfig(
        source: value['source'] as String,
        workspaceId: value['workspaceId'] as String?,
        enabled: value['enabled'] != false,
      );
}

class AgentSettings {
  const AgentSettings({
    this.providerId = '',
    this.modelId = '',
    this.customSystemPrompt,
    this.customStoryGmPrompt,
    this.globalInstructions = '',
    this.systemPromptPrefix = '',
    this.selectedWorkspaceId,
    this.panelExpanded = false,
    this.panelWidth = 520,
    this.panelLayoutVersion = 1,
    this.enterToSend = true,
    this.cacheWarming = 'streaming',
    this.nextSuggestion = true,
    this.maxRequestsPerRun = 32,
    this.permissionMode = 'auto',
    this.bypassWarned = false,
    this.skipPaidConfirmation = false,
    this.reasoningEfforts = const {},
    this.extensions = const [],
    this.packages = const [],
    this.mcpServers = const [],
    this.studioMcpEnabled = true,
    this.studioMcpExposure = 'codemode',
    this.externalGuidance = true,
    this.disabledSkills = const [],
    this.skillModes = const {},
  });
  final String providerId, modelId;
  final String? customSystemPrompt, customStoryGmPrompt, selectedWorkspaceId;
  final String globalInstructions, systemPromptPrefix;
  final bool panelExpanded, enterToSend;
  final double panelWidth;
  final int panelLayoutVersion;
  final int maxRequestsPerRun;
  final String cacheWarming;
  final bool nextSuggestion;
  final String permissionMode;
  final bool bypassWarned;
  final bool skipPaidConfirmation;

  AgentSettings copyWith({String? permissionMode, bool? bypassWarned}) =>
      AgentSettings.fromJson({
        ...toJson(),
        if (permissionMode != null) 'permissionMode': permissionMode,
        if (bypassWarned != null) 'bypassWarned': bypassWarned,
      });
  final Map<String, String> reasoningEfforts;
  final List<AgentExtensionConfig> extensions;
  final List<AgentPackageConfig> packages;
  final List<AgentMcpServer> mcpServers;
  final bool studioMcpEnabled;
  final String studioMcpExposure;

  /// External bridge sessions receive [naiAgentExternalInstructions] and the
  /// enabled skill catalog.
  final bool externalGuidance;

  /// `<global|workspace>/<name>` keys the user switched off; built-ins stay on.
  final List<String> disabledSkills;

  /// `<source>/<name>` -> `auto` | `manual`; missing keys follow SKILL.md.
  final Map<String, String> skillModes;
  String get modelSelectionKey => jsonEncode([providerId, modelId]);
  String? get reasoningEffort => reasoningEfforts[modelSelectionKey];
  String? reasoningEffortFor(String targetProviderId, String targetModelId) =>
      reasoningEfforts[jsonEncode([targetProviderId, targetModelId])];
  List<String> get enabledExtensionPaths => [
    for (final extension in extensions)
      if (extension.enabled) extension.path,
  ];
  String get extensionSignature => jsonEncode({
    'extensions': enabledExtensionPaths,
    'packages': packages.map((item) => item.toJson()).toList(),
    'disabledSkills': disabledSkills,
    'skillModes': skillModes,
    'studioMcpEnabled': studioMcpEnabled,
    'studioMcpExposure': studioMcpExposure,
    'mcpServers': mcpServers
        .map((server) => server.toJson(includeDisplayName: false))
        .toList(),
  });
  String get systemPrompt => customSystemPrompt ?? naiAgentDefaultSystemPrompt;
  String effectiveStoryGmPrompt([AppLanguage? language]) =>
      customStoryGmPrompt ??
      storyGmDefaultSystemPromptFor(language ?? currentAppLanguage);
  Map<String, dynamic> toJson() => {
    'schema': 1,
    'promptVersion': naiAgentDefaultPromptVersion,
    'providerId': providerId,
    'modelId': modelId,
    'customSystemPrompt': customSystemPrompt,
    'customStoryGmPrompt': customStoryGmPrompt,
    'globalInstructions': globalInstructions,
    'systemPromptPrefix': systemPromptPrefix,
    'selectedWorkspaceId': selectedWorkspaceId,
    'panelExpanded': panelExpanded,
    'panelWidth': panelWidth,
    'panelLayoutVersion': panelLayoutVersion,
    'enterToSend': enterToSend,
    'cacheWarming': cacheWarming,
    'nextSuggestion': nextSuggestion,
    'maxRequestsPerRun': maxRequestsPerRun,
    'permissionMode': permissionMode,
    'bypassWarned': bypassWarned,
    'skipPaidConfirmation': skipPaidConfirmation,
    'reasoningEfforts': reasoningEfforts,
    'extensions': extensions.map((extension) => extension.toJson()).toList(),
    'packages': packages.map((item) => item.toJson()).toList(),
    'mcpServers': mcpServers.map((server) => server.toJson()).toList(),
    'studioMcpEnabled': studioMcpEnabled,
    'studioMcpExposure': studioMcpExposure,
    'externalGuidance': externalGuidance,
    'disabledSkills': disabledSkills,
    'skillModes': skillModes,
  };
  factory AgentSettings.fromJson(Map<String, dynamic> value) => AgentSettings(
    providerId: value['providerId'] as String? ?? '',
    modelId: value['modelId'] as String? ?? '',
    customSystemPrompt: value['customSystemPrompt'] as String?,
    customStoryGmPrompt: value['customStoryGmPrompt'] as String?,
    globalInstructions: value['globalInstructions'] as String? ?? '',
    systemPromptPrefix: value['systemPromptPrefix'] as String? ?? '',
    permissionMode:
        const {
          'auto',
          'ask',
          'readonly',
          'bypass',
        }.contains(value['permissionMode'])
        ? value['permissionMode'] as String
        : value['permissionMode'] == null
        ? 'auto'
        : 'ask',
    bypassWarned: value['bypassWarned'] == true,
    skipPaidConfirmation: value['skipPaidConfirmation'] == true,
    reasoningEfforts: Map.unmodifiable({
      for (final entry in (value['reasoningEfforts'] as Map? ?? {}).entries)
        if (entry.key is String &&
            const {
              'none',
              'minimal',
              'low',
              'medium',
              'high',
              'xhigh',
              'max',
            }.contains(entry.value))
          entry.key as String: entry.value as String,
    }),
    studioMcpEnabled: value['studioMcpEnabled'] != false,
    studioMcpExposure: naiAgentMcpExposures.contains(value['studioMcpExposure'])
        ? value['studioMcpExposure'] as String
        : 'codemode',
    externalGuidance: value['externalGuidance'] != false,
    mcpServers: List.unmodifiable([
      for (final server in value['mcpServers'] as List? ?? [])
        AgentMcpServer.fromJson(Map<String, dynamic>.from(server as Map)),
    ]),
    selectedWorkspaceId: value['selectedWorkspaceId'] as String?,
    panelExpanded: value['panelExpanded'] == true,
    panelWidth: _panelWidth(value),
    enterToSend: value['enterToSend'] != false,
    nextSuggestion: value['nextSuggestion'] != false,
    cacheWarming:
        const {'off', 'streaming', 'idle'}.contains(value['cacheWarming'])
        ? value['cacheWarming'] as String
        : 'streaming',
    maxRequestsPerRun: ((value['maxRequestsPerRun'] as num?)?.toInt() ?? 32)
        .clamp(1, 200),
    extensions: List.unmodifiable([
      for (final row in value['extensions'] as List? ?? [])
        if (row is Map &&
            row['path'] is String &&
            p.isAbsolute(row['path'] as String))
          AgentExtensionConfig(
            path: row['path'] as String,
            enabled: row['enabled'] != false,
          ),
    ]),
    packages: List.unmodifiable([
      for (final row in value['packages'] as List? ?? [])
        AgentPackageConfig.fromJson(Map<String, dynamic>.from(row as Map)),
    ]),
    disabledSkills: List.unmodifiable({
      for (final key in value['disabledSkills'] as List? ?? [])
        if (key is String && isSkillKey(key)) key,
    }),
    skillModes: Map.unmodifiable({
      for (final entry in (value['skillModes'] as Map? ?? {}).entries)
        if (entry.key is String &&
            isSkillKey(entry.key as String) &&
            const {'auto', 'manual'}.contains(entry.value))
          entry.key as String: entry.value as String,
    }),
  );

  static bool isSkillKey(String key) {
    final parts = key.split('/');
    return parts.length == 2 &&
        const {'builtin', 'global', 'workspace'}.contains(parts[0]) &&
        parts[1].isNotEmpty &&
        parts[1].length <= 128 &&
        parts[1] != '.' &&
        parts[1] != '..' &&
        !parts[1].contains(RegExp(r'[\\/:*?"<>|]'));
  }

  static double _panelWidth(Map<String, dynamic> value) {
    final stored = (value['panelWidth'] as num?)?.toDouble();
    var width = stored != null && stored.isFinite ? stored : 520.0;
    // One-time migration to the wider layout; subsequent user sizes survive.
    if ((value['panelLayoutVersion'] as num? ?? 0) < 1 && width < 520) {
      width = 520;
    }
    return width.clamp(320.0, 1280.0);
  }
}

class AgentWorkspace {
  const AgentWorkspace({
    required this.id,
    required this.name,
    required this.directory,
    required this.createdAt,
    this.customSystemPrompt,
    this.customSystemPromptPrefix,
    this.lastSessionId,
  });
  final String id, name;
  final Directory directory;
  final DateTime createdAt;
  final String? customSystemPrompt, customSystemPromptPrefix, lastSessionId;
  Directory get sessions => Directory(p.join(agentDirectory.path, 'sessions'));
  Directory get agentDirectory => agentWorkspaceData(directory);
  Directory get prompts => Directory(p.join(agentDirectory.path, 'prompts'));
  Directory get skills => Directory(p.join(agentDirectory.path, 'skills'));
  Map<String, dynamic> toJson() => {
    'schema': 2,
    'id': id,
    'name': name,
    'createdAt': createdAt.toIso8601String(),
    'customSystemPrompt': customSystemPrompt,
    if (customSystemPromptPrefix != null)
      'customSystemPromptPrefix': customSystemPromptPrefix,
    'lastSessionId': lastSessionId,
  };
}

class AgentAttachment {
  const AgentAttachment({
    required this.id,
    required this.name,
    required this.relativePath,
    required this.mimeType,
    required this.bytes,
    required this.sha256Hex,
    this.width,
    this.height,
    this.metadata,
  });
  final String id, name, relativePath, mimeType, sha256Hex;
  final int bytes;
  final int? width, height;
  final Map<String, dynamic>? metadata;
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'path': relativePath,
    'mimeType': mimeType,
    'bytes': bytes,
    'sha256': sha256Hex,
    if (width != null) 'width': width,
    if (height != null) 'height': height,
    if (metadata != null) 'metadata': metadata,
  };
  factory AgentAttachment.fromJson(Map<String, dynamic> value) =>
      AgentAttachment(
        id: value['id'] as String,
        name: value['name'] as String,
        relativePath: agentWorkspaceReference(value['path'] as String),
        mimeType: value['mimeType'] as String,
        bytes: value['bytes'] as int,
        sha256Hex: value['sha256'] as String,
        width: value['width'] as int?,
        height: value['height'] as int?,
        metadata: value['metadata'] is Map
            ? Map<String, dynamic>.from(value['metadata'] as Map)
            : null,
      );
}

class AgentChat {
  const AgentChat({
    required this.id,
    required this.workspaceId,
    required this.title,
    required this.createdAt,
    this.lastActivityAt,
    this.sessionFile,
    this.isDraft = false,
    this.systemPromptPrefix = '',
    this.externalClient,
  });
  final bool isDraft;
  final String id, workspaceId, title;
  final String systemPromptPrefix;
  final String? externalClient;
  bool get isExternal => externalClient != null;
  final DateTime createdAt;
  final DateTime? lastActivityAt;
  DateTime get activityAt => lastActivityAt ?? createdAt;

  /// A reference to official Pi history, never copied conversation messages.
  final String? sessionFile;
  AgentChat copyWith({
    String? title,
    String? sessionFile,
    DateTime? lastActivityAt,
    String? systemPromptPrefix,
    bool? isDraft,
  }) => AgentChat(
    id: id,
    workspaceId: workspaceId,
    title: title ?? this.title,
    createdAt: createdAt,
    lastActivityAt: lastActivityAt ?? this.lastActivityAt,
    sessionFile: sessionFile ?? this.sessionFile,
    systemPromptPrefix: systemPromptPrefix ?? this.systemPromptPrefix,
    externalClient: externalClient,
    isDraft: isDraft ?? this.isDraft,
  );

  Map<String, dynamic> toJson() => {
    'schema': 1,
    'id': id,
    'workspaceId': workspaceId,
    'title': title,
    'createdAt': createdAt.toIso8601String(),
    'lastActivityAt': lastActivityAt?.toIso8601String(),
    'sessionFile': sessionFile,
    'systemPromptPrefix': systemPromptPrefix,
    if (externalClient != null) 'externalClient': externalClient,
  };
}

/// A recoverable deletion. [files] are relative to the workspace (chat) or
/// the trash entry (workspace, stored as `workspace/`).
class AgentTrashEntry {
  const AgentTrashEntry({
    required this.id,
    required this.kind,
    required this.workspaceId,
    required this.title,
    required this.files,
    required this.trashedAt,
    this.chatId,
    this.isDraft = false,
  });
  final String id, kind, workspaceId, title;
  final String? chatId;
  final bool isDraft;
  final List<String> files;
  final DateTime trashedAt;
  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'isDraft': isDraft,
    'workspaceId': workspaceId,
    'chatId': chatId,
    'title': title,
    'files': files,
    'trashedAt': trashedAt.toIso8601String(),
  };
}

enum AgentTrashKind { chat, workspace, skill }

/// One row of the Agent "archive" (trash) view.
class AgentTrashItem {
  const AgentTrashItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.trashedAt,
    required this.bytes,
    this.workspace,
  });
  final String id, title;
  final AgentTrashKind kind;
  final DateTime trashedAt;
  final int bytes;

  /// Chat: owning workspace name (null when that workspace is gone).
  /// Skill: original source (`global` / `workspace`).
  final String? workspace;
}

class AgentChatSearchHit {
  const AgentChatSearchHit({
    required this.chatId,
    required this.title,
    required this.snippet,
    this.entryId,
  });
  final String chatId, title, snippet;
  final String? entryId;
}

/// UI-only state. Pi JSONL remains the sole conversation history.
class AgentComposerState {
  const AgentComposerState({
    this.text = '',
    this.attachments = const [],
    this.pending = const [],
    this.interrupted = false,
    this.wasRunning = false,
  });
  final String text;
  final List<AgentAttachment> attachments;
  final List<Map<String, dynamic>> pending;
  final bool interrupted, wasRunning;
  Map<String, dynamic> toJson() => {
    'schema': 1,
    'text': text,
    'attachments': attachments.map((a) => a.toJson()).toList(),
    'pending': pending,
    'wasRunning': wasRunning,
    'interrupted': interrupted,
  };
  factory AgentComposerState.fromJson(
    Map<String, dynamic> value, {
    bool recovered = false,
  }) => AgentComposerState(
    text: value['text'] as String? ?? '',
    attachments: [
      for (final a in value['attachments'] as List? ?? [])
        AgentAttachment.fromJson(Map<String, dynamic>.from(a as Map)),
    ],
    pending: [
      for (final message in value['pending'] as List? ?? [])
        Map<String, dynamic>.from(message as Map),
    ],
    interrupted:
        value['interrupted'] == true ||
        (recovered && value['wasRunning'] == true),
    wasRunning: recovered ? false : value['wasRunning'] == true,
  );
}

class AgentSkillExists implements Exception {
  const AgentSkillExists(this.name);
  final String name;
  @override
  String toString() => 'Skill already exists: $name';
}

/// No credentials, secondary chat format, automatic replay or generation state.
class AgentWorkspaceStore {
  AgentWorkspaceStore(
    this.root, {
    Directory? builtinSkillsDirectory,
    String Function(AppLanguage)? defaultSystemPromptBuilder,
  }) : builtinSkillsDirectory =
           builtinSkillsDirectory ??
           Directory(p.join(root.parent.path, 'tools', 'nai-agent', 'skills')),
       _defaultSystemPromptBuilder =
           defaultSystemPromptBuilder ?? naiAgentDefaultSystemPromptFor;
  final Directory root;
  final String Function(AppLanguage) _defaultSystemPromptBuilder;

  /// Read-only skills shipped with the runtime; replaced on each update.
  final Directory builtinSkillsDirectory;

  /// User skills shared by every workspace; kept with agent-data across updates.
  Directory get globalPromptsDirectory =>
      Directory(p.join(root.path, 'prompts'));
  Directory get globalSkillsDirectory => Directory(p.join(root.path, 'skills'));
  Future<void> _tail = Future.value();
  // The workspace store lives for one app session. Always start with a closed dock.
  bool _panelExpanded = false;
  static final _ids = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,100}$');

  Future<T> _write<T>(Future<T> Function() action) {
    final task = _tail.then((_) => action());
    _tail = task.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return task;
  }

  static void _id(String id) {
    if (!_ids.hasMatch(id)) {
      throw const FormatException('Invalid Agent identity');
    }
  }

  Directory workspaceDirectory(String id) {
    _id(id);
    return Directory(p.join(root.path, 'workspaces', id));
  }

  Directory _workspaceDataDirectory(String id) =>
      agentWorkspaceData(workspaceDirectory(id));

  File _metadata(String id) =>
      File(p.join(_workspaceDataDirectory(id).path, 'workspace.json'));

  final _layoutMigrations = <String, Future<void>>{};
  Future<void> _ensureWorkspaceLayout(String id) =>
      _layoutMigrations.putIfAbsent(id, () async {
        try {
          await _migrateWorkspaceLayout(id);
          await _retireWorkspaceRules(id);
        } finally {
          _layoutMigrations.remove(id);
        }
      });

  Future<void> _migrateWorkspaceLayout(String id) async {
    final workspace = workspaceDirectory(id);
    final data = _workspaceDataDirectory(id);
    final backup = Directory(p.join(data.path, 'migration-backup'));
    final manifest = File(p.join(backup.path, 'manifest.json'));
    await _guard(data.path);
    await _guard(manifest.path);
    if (await _metadata(id).exists()) {
      if (!await manifest.exists()) return;
      final state = await _read(manifest);
      if (state['complete'] == true) return;
      // Metadata is transferred last; its arrival commits the new layout.
      for (final name in ['.agent', '.pi']) {
        final old = Directory(p.join(workspace.path, name));
        await _guard(old.path);
        if (await old.exists() && await old.list().isEmpty) await old.delete();
      }
      await _atomic(manifest, {...state, 'complete': true});
      return;
    }
    final moves = <({String from, String to})>[];
    Map<String, dynamic> state;
    if (await manifest.exists()) {
      state = await _read(manifest);
      if (state['schema'] != 1 || state['workspaceId'] != id) {
        throw const FormatException('Invalid workspace migration');
      }
      for (final raw in state['moves'] as List) {
        final relative = (raw as Map)['from'] as String;
        final parts = p.split(relative);
        if (p.isAbsolute(relative) ||
            p.normalize(relative) != relative ||
            parts.contains('..') ||
            !(agentWorkspaceManagedNames.contains(relative) ||
                (parts.length == 2 && parts.first == '.agent') ||
                relative == p.join('.pi', 'prompts'))) {
          throw const FormatException('Invalid workspace migration path');
        }
        moves.add((from: relative, to: agentWorkspaceReference(relative)));
      }
      // Recover an interrupted transfer before retrying. Never merge over a
      // project file or overwrite a destination that appeared meanwhile.
      final restore = <({String from, String to})>[];
      for (final move in moves) {
        final from = p.join(workspace.path, move.from);
        final to = p.join(workspace.path, move.to);
        await _guardTree(from);
        await _guardTree(to);
        if (await FileSystemEntity.type(from) ==
                FileSystemEntityType.notFound &&
            await FileSystemEntity.type(to) != FileSystemEntityType.notFound) {
          restore.add((from: to, to: from));
        }
      }
      await _transfer(restore);
    } else {
      final legacy = File(p.join(workspace.path, 'workspace.json'));
      await _guard(legacy.path);
      if (!await legacy.exists()) return;
      if ((await _read(legacy))['id'] != id) {
        throw const FormatException('Workspace identity differs');
      }
      for (final name in agentWorkspaceManagedNames.where(
        (n) => n != 'workspace.json',
      )) {
        if (await FileSystemEntity.type(
              p.join(workspace.path, name),
              followLinks: false,
            ) !=
            FileSystemEntityType.notFound) {
          moves.add((from: name, to: agentWorkspaceReference(name)));
        }
      }
      final oldAgent = Directory(p.join(workspace.path, '.agent'));
      await _guardTree(oldAgent.path);
      if (await oldAgent.exists()) {
        await for (final entry in oldAgent.list(followLinks: false)) {
          final relative = p.join('.agent', p.basename(entry.path));
          moves.add((from: relative, to: agentWorkspaceReference(relative)));
        }
      }
      final prompts = p.join('.pi', 'prompts');
      if (await FileSystemEntity.type(
            p.join(workspace.path, prompts),
            followLinks: false,
          ) !=
          FileSystemEntityType.notFound) {
        moves.add((from: prompts, to: agentWorkspaceReference(prompts)));
      }
      moves.add((
        from: 'workspace.json',
        to: agentWorkspaceReference('workspace.json'),
      ));
      state = {
        'schema': 1,
        'workspaceId': id,
        'complete': false,
        'moves': [
          for (final move in moves) {'from': move.from},
        ],
      };
    }
    if (moves.isEmpty ||
        moves.last.from != 'workspace.json' ||
        moves.map((move) => move.to).toSet().length != moves.length) {
      throw const FormatException('Conflicting workspace migration paths');
    }
    for (final move in moves) {
      await _guardTree(p.join(workspace.path, move.from));
      final target = p.join(workspace.path, move.to);
      await _guard(target);
      if (await FileSystemEntity.type(target, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw StateError('Workspace migration destination already exists');
      }
    }
    await _atomic(manifest, state);
    final hashes = <String, String>{};
    for (final move in moves) {
      final source = p.join(workspace.path, move.from);
      final entries =
          await FileSystemEntity.type(source) == FileSystemEntityType.directory
          ? await Directory(
              source,
            ).list(recursive: true, followLinks: false).toList()
          : <FileSystemEntity>[File(source)];
      await Directory(
        p.join(backup.path, move.from),
      ).parent.create(recursive: true);
      if (await FileSystemEntity.type(source) ==
          FileSystemEntityType.directory) {
        await Directory(p.join(backup.path, move.from)).create(recursive: true);
      }
      for (final entry in entries) {
        final relative = p.relative(entry.path, from: workspace.path);
        final target = p.join(backup.path, relative);
        await _guard(target);
        if (entry is Directory) {
          await Directory(target).create(recursive: true);
        } else if (entry is File) {
          await File(target).parent.create(recursive: true);
          await entry.copy(target);
          final digest = await sha256.bind(entry.openRead()).first;
          if (digest != await sha256.bind(File(target).openRead()).first) {
            throw StateError('Workspace changed while backing up');
          }
          hashes[relative] = digest.toString();
        }
      }
    }
    await _atomic(manifest, {...state, 'sha256': hashes});
    for (final entry in hashes.entries) {
      if ((await sha256
                  .bind(File(p.join(workspace.path, entry.key)).openRead())
                  .first)
              .toString() !=
          entry.value) {
        throw StateError('Workspace changed before migration');
      }
    }
    await _transfer([
      for (final move in moves)
        (
          from: p.join(workspace.path, move.from),
          to: p.join(workspace.path, move.to),
        ),
    ]);
    for (final name in ['.agent', '.pi']) {
      final old = Directory(p.join(workspace.path, name));
      await _guard(old.path);
      if (await old.exists() && await old.list().isEmpty) await old.delete();
    }
    await _atomic(manifest, {...state, 'sha256': hashes, 'complete': true});
  }

  /// Retire the old supplementary-rule layer once, preserving its contents in
  /// the project's single rules file and keeping the original contents in history.
  Future<void> _retireWorkspaceRules(String id) async {
    final metadata = await _read(_metadata(id));
    if (metadata['id'] != id || metadata['schema'] == 2) return;
    final workspace = workspaceDirectory(id);
    final project = File(p.join(workspace.path, 'AGENTS.md'));
    await _guard(project.path);
    final oldRules = <File, String>{};
    for (final path in [
      p.join(_workspaceDataDirectory(id).path, 'instructions.md'),
      p.join(workspace.path, 'instructions.md'),
    ]) {
      await _guard(path);
      final file = File(path);
      if (await file.exists()) oldRules[file] = await file.readAsString();
    }
    if (oldRules.isNotEmpty) {
      final original = await project.exists()
          ? await project.readAsString()
          : null;
      var combined = original ?? '';
      for (final text in oldRules.values) {
        final rule = text.trim();
        if (rule.isNotEmpty && !combined.contains(rule)) {
          combined = combined.trimRight().isEmpty
              ? rule
              : '${combined.trimRight()}\n\n$rule';
        }
      }
      await _atomic(
        File(
          p.join(
            _workspaceDataDirectory(id).path,
            'prompt-history',
            '${const Uuid().v4()}-retired-rules.json',
          ),
        ),
        {
          'savedAt': DateTime.now().toIso8601String(),
          'projectRules': original,
          'retiredFiles': {
            for (final entry in oldRules.entries)
              p.relative(entry.key.path, from: workspace.path): entry.value,
          },
        },
      );
      final current = await project.exists()
          ? await project.readAsString()
          : null;
      if (current != original) {
        throw StateError('Project rules changed while migrating');
      }
      if (combined != (original ?? '')) await _atomicText(project, combined);
      for (final entry in oldRules.entries) {
        if (await entry.key.readAsString() != entry.value) {
          throw StateError('Supplementary rules changed while migrating');
        }
        await entry.key.delete();
      }
    }
    await _atomic(_metadata(id), {...metadata, 'schema': 2});
  }

  Future<void> _atomic(File file, Map<String, dynamic> value) =>
      _atomicText(file, const JsonEncoder.withIndent('  ').convert(value));

  Future<void> _atomicText(File file, String text) async {
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.${const Uuid().v4()}.tmp');
    try {
      await temporary.writeAsString(text, flush: true);
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  Future<Map<String, dynamic>> _read(File file) async {
    if (!await file.exists()) return {};
    final value = jsonDecode(await file.readAsString());
    if (value is! Map) throw const FormatException('Invalid Agent state');
    return Map<String, dynamic>.from(value);
  }

  Future<AgentSettings> readSettings() async => AgentSettings.fromJson({
    ...await _read(File(p.join(root.path, 'settings.json'))),
    'panelExpanded': _panelExpanded,
  });
  Future<void> saveSettings(AgentSettings settings) => _write(() async {
    await _saveSettings(settings);
  });
  Future<AgentSettings> patchSettings(Map<String, dynamic> changes) =>
      patchSettingsChecked(changes);

  Future<AgentSettings> patchSettingsChecked(
    Map<String, dynamic> changes, {
    Map<String, dynamic>? expected,
  }) => _write(() async {
    final current = await readSettings();
    if (expected != null) {
      final values = current.toJson();
      for (final entry in expected.entries) {
        if (!const DeepCollectionEquality().equals(
          values[entry.key],
          entry.value,
        )) {
          throw StateError('Agent settings changed while editing');
        }
      }
    }
    final settings = AgentSettings.fromJson({
      ...current.toJson(),
      ...changes,
      'reasoningEfforts': {
        ...current.reasoningEfforts,
        ...?changes['reasoningEfforts'] as Map?,
      },
    });
    await _saveSettings(settings);
    return settings;
  });

  /// Mutate only one explicit user-selected extension against the latest settings.
  Future<AgentSettings> configureExtension(
    String path, {
    bool? enabled,
    bool remove = false,
  }) => _write(() async {
    if (!p.isAbsolute(path)) {
      throw const FormatException('Extension path must be absolute');
    }
    final current = await readSettings();
    final key = p.normalize(path);
    bool matches(AgentExtensionConfig value) => Platform.isWindows
        ? p.normalize(value.path).toLowerCase() == key.toLowerCase()
        : p.normalize(value.path) == key;
    final existing = current.extensions.where(matches).firstOrNull;
    if (existing == null && !remove) {
      final type = await FileSystemEntity.type(path);
      if (type != FileSystemEntityType.directory &&
          (type != FileSystemEntityType.file ||
              !{
                '.ts',
                '.js',
                '.mjs',
                '.cjs',
              }.contains(p.extension(path).toLowerCase()))) {
        throw const FormatException('Select a Pi extension file or directory');
      }
      if (current.extensions.length >= 64) {
        throw const FormatException('Too many extensions');
      }
    }
    final extensions = [
      for (final value in current.extensions)
        if (!matches(value))
          value
        else if (!remove)
          AgentExtensionConfig(
            path: value.path,
            enabled: enabled ?? value.enabled,
          ),
      if (existing == null && !remove)
        AgentExtensionConfig(path: key, enabled: enabled ?? true),
    ];
    final result = AgentSettings.fromJson({
      ...current.toJson(),
      'extensions': extensions.map((value) => value.toJson()).toList(),
    });
    await _saveSettings(result);
    return result;
  });
  Future<void> _saveSettings(AgentSettings settings) async {
    final file = File(p.join(root.path, 'settings.json'));
    final old = await _read(file);
    if (old.isNotEmpty &&
        (old['customSystemPrompt'] != settings.customSystemPrompt ||
            (old['globalInstructions'] ?? '') != settings.globalInstructions ||
            (old['systemPromptPrefix'] ?? '') != settings.systemPromptPrefix)) {
      await _atomic(
        File(p.join(root.path, 'prompt-history', '${const Uuid().v4()}.json')),
        {
          'savedAt': DateTime.now().toIso8601String(),
          'promptVersion': old['promptVersion'],
          'customSystemPrompt': old['customSystemPrompt'],
          'globalInstructions': old['globalInstructions'] ?? '',
          'systemPromptPrefix': old['systemPromptPrefix'] ?? '',
        },
      );
    }
    await _atomic(file, settings.toJson()..remove('panelExpanded'));
    _panelExpanded = settings.panelExpanded;
  }

  Future<AgentWorkspace> createWorkspace(String name) => _write(() async {
    if (name.trim().isEmpty) {
      throw const FormatException('Workspace name is empty');
    }
    final id = const Uuid().v4();
    // One stable ID governs the path; display names are never paths.
    final actual = AgentWorkspace(
      id: id,
      name: name.trim(),
      directory: workspaceDirectory(id),
      createdAt: DateTime.now(),
    );
    for (final child in [
      'notes',
      'outputs',
      'attachments',
      'sessions',
      'snapshots',
      'skills',
      'prompts',
      'ui',
    ]) {
      await Directory(
        p.join(actual.agentDirectory.path, child),
      ).create(recursive: true);
    }
    await _atomic(_metadata(actual.id), actual.toJson());
    return actual;
  });
  Future<AgentWorkspace> getWorkspace(String id) async {
    await _ensureWorkspaceLayout(id);
    final value = await _read(_metadata(id));
    if (value['id'] != id) {
      throw const FormatException('Workspace is missing or identity differs');
    }
    final directory = workspaceDirectory(id);
    final resolved = await directory.resolveSymbolicLinks();
    final parent = await Directory(
      p.join(root.path, 'workspaces'),
    ).resolveSymbolicLinks();
    if (!p.isWithin(parent, resolved)) {
      throw const FormatException('Workspace directory leaves Agent data');
    }
    return AgentWorkspace(
      id: id,
      name: value['name'] as String,
      directory: directory,
      createdAt: DateTime.parse(value['createdAt'] as String),
      customSystemPrompt: value['customSystemPrompt'] as String?,
      customSystemPromptPrefix: value['customSystemPromptPrefix'] as String?,
      lastSessionId: value['lastSessionId'] as String?,
    );
  }

  Future<List<AgentWorkspace>> listWorkspaces() async {
    final parent = Directory(p.join(root.path, 'workspaces'));
    if (!await parent.exists()) return [];
    final result = <AgentWorkspace>[];
    await for (final item in parent.list(followLinks: false)) {
      if (item is Directory && _ids.hasMatch(p.basename(item.path))) {
        result.add(await getWorkspace(p.basename(item.path)));
      }
    }
    result.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return result;
  }

  Future<AgentWorkspace> updateWorkspace(
    String id, {
    String? name,
    String? customSystemPrompt,
    bool resetPrompt = false,
    String? customSystemPromptPrefix,
    bool resetPrefix = false,
    String? lastSessionId,
    bool clearLastSessionId = false,
    bool checkPrompt = false,
    String? expectedPrompt,
    bool checkPrefix = false,
    String? expectedPrefix,
    bool requireSelected = false,
  }) => _write(() async {
    final old = await getWorkspace(id);
    if (checkPrompt && old.customSystemPrompt != expectedPrompt) {
      throw StateError('Workspace prompt changed while editing');
    }
    if (checkPrefix && old.customSystemPromptPrefix != expectedPrefix) {
      throw StateError('Workspace prefix changed while editing');
    }
    if (requireSelected && (await readSettings()).selectedWorkspaceId != id) {
      throw StateError('Selected workspace changed while editing');
    }
    if (name != null && name.trim().isEmpty) {
      throw const FormatException('Workspace name is empty');
    }
    if (lastSessionId != null) _id(lastSessionId);
    final value = AgentWorkspace(
      id: id,
      name: name?.trim() ?? old.name,
      directory: old.directory,
      createdAt: old.createdAt,
      customSystemPrompt: resetPrompt
          ? null
          : customSystemPrompt ?? old.customSystemPrompt,
      customSystemPromptPrefix:
          resetPrefix || customSystemPromptPrefix?.trim().isEmpty == true
          ? null
          : customSystemPromptPrefix ?? old.customSystemPromptPrefix,
      lastSessionId: clearLastSessionId
          ? null
          : lastSessionId ?? old.lastSessionId,
    );
    if (value.customSystemPrompt != old.customSystemPrompt ||
        value.customSystemPromptPrefix != old.customSystemPromptPrefix) {
      await _atomic(
        File(
          p.join(
            old.agentDirectory.path,
            'prompt-history',
            '${const Uuid().v4()}.json',
          ),
        ),
        {
          'savedAt': DateTime.now().toIso8601String(),
          'customSystemPrompt': old.customSystemPrompt,
          'customSystemPromptPrefix': old.customSystemPromptPrefix,
        },
      );
    }
    await _atomic(_metadata(id), value.toJson());
    return value;
  });
  Future<String> effectiveSystemPrompt(
    String workspaceId, {
    String chatPrefix = '',
  }) async {
    final workspace = await getWorkspace(workspaceId);
    final settings = await readSettings();
    final projectFile = File(p.join(workspace.directory.path, 'AGENTS.md'));
    final projectRules = await projectFile.exists()
        ? await projectFile.readAsString()
        : '';
    final zh = currentAppLanguage.isChinese;
    final prefix =
        workspace.customSystemPromptPrefix ?? settings.systemPromptPrefix;
    return [
      if (prefix.trim().isNotEmpty) prefix,
      if (chatPrefix.trim().isNotEmpty) chatPrefix,
      workspace.customSystemPrompt ??
          settings.customSystemPrompt ??
          _defaultSystemPromptBuilder(currentAppLanguage),
      if (settings.globalInstructions.trim().isNotEmpty)
        '${zh ? '用户的全局指令：' : 'User global instructions:'}\n'
            '${settings.globalInstructions}',
      if (projectRules.trim().isNotEmpty)
        'Project instructions (AGENTS.md):\n$projectRules',
      zh
          ? '启动器工作区资料在 .W.O.F/；笔记在 .W.O.F/notes/，默认产物在 .W.O.F/outputs/。项目文件按用户指定的路径组织。'
          : 'Launcher workspace data lives in .W.O.F/; notes in .W.O.F/notes/ and default outputs in .W.O.F/outputs/. Organize project files at the paths requested by the user.',
    ].join('\n\n');
  }

  /// Host-side skill sources and switches. Pi formats the catalog itself.
  Map<String, dynamic> packageConfig(
    AgentWorkspace? workspace,
    AgentSettings settings,
  ) => {
    'globalDirectory': root.absolute.path,
    'entries': [
      for (final item in settings.packages)
        if (item.workspaceId == null || item.workspaceId == workspace?.id)
          {
            'source': item.source,
            'enabled': item.enabled,
            'scope': item.workspaceId == null ? 'global' : 'workspace',
          },
    ],
  };

  Map<String, dynamic> skillConfig(
    AgentWorkspace workspace,
    AgentSettings settings,
  ) {
    return {
      'builtinDirectory': builtinSkillsDirectory.absolute.path,
      'globalDirectory': globalSkillsDirectory.absolute.path,
      'workspaceDirectory': workspace.skills.absolute.path,
      'disabled': settings.disabledSkills,
      'modes': settings.skillModes,
      'cwd': workspace.directory.absolute.path,
      'agentDir': workspace.agentDirectory.absolute.path,
      'packages': packageConfig(workspace, settings),
    };
  }

  Directory skillSourceDirectory(String source, {String? workspaceId}) =>
      switch (source) {
        'builtin' => builtinSkillsDirectory,
        'global' => globalSkillsDirectory,
        'workspace' => Directory(
          p.join(_workspaceDataDirectory(workspaceId!).path, 'skills'),
        ),
        _ => throw FormatException('Invalid skill source: $source'),
      };

  /// Switch one user skill or change its invocation mode against the latest settings.
  Future<AgentSettings> configureSkill(
    String key, {
    bool? enabled,
    String? mode,
  }) => _write(() async {
    if (!AgentSettings.isSkillKey(key)) {
      throw const FormatException('Invalid skill key');
    }
    if (mode != null && !const {'auto', 'manual'}.contains(mode)) {
      throw const FormatException('Invalid skill mode');
    }
    final current = await readSettings();
    final result = AgentSettings.fromJson({
      ...current.toJson(),
      if (enabled != null)
        'disabledSkills': [
          for (final value in current.disabledSkills)
            if (value != key) value,
          if (!enabled) key,
        ],
      if (mode != null) 'skillModes': {...current.skillModes, key: mode},
    });
    await _saveSettings(result);
    return result;
  });

  /// Copy a user-selected skill folder (with SKILL.md) into a skill source.
  /// Never overwrites; the original folder is neither linked nor watched.
  Future<String> importSkill(
    String folder, {
    required String source,
    String? workspaceId,
  }) => _write(() async {
    final from = Directory(folder);
    if (!p.isAbsolute(folder) || !await from.exists()) {
      throw const FormatException('Select a skill folder');
    }
    if (!await File(p.join(from.path, 'SKILL.md')).exists()) {
      throw const FormatException('The folder has no SKILL.md');
    }
    final name = p.basename(p.normalize(from.path));
    final target = await _newSkillTarget(source, name, workspaceId);
    await _copyTree(from, target);
    return name;
  });

  /// Create an empty user skill with valid front matter.
  Future<String> createSkill(
    String name, {
    required String source,
    String? workspaceId,
  }) => _write(() async {
    final target = await _newSkillTarget(source, name, workspaceId);
    final temporary = Directory('${target.path}.${const Uuid().v4()}.tmp');
    try {
      await temporary.create(recursive: true);
      await File(p.join(temporary.path, 'SKILL.md')).writeAsString(
        '---\nname: $name\n'
        'description: Describe when the Agent should use this skill.\n'
        '---\n\n# $name\n',
        flush: true,
      );
      await temporary.rename(target.path);
    } finally {
      if (await temporary.exists()) await temporary.delete(recursive: true);
    }
    return name;
  });

  /// Copy a built-in skill to the global folder; the copy then replaces it.
  Future<String> copyBuiltinSkill(String name) => _write(() async {
    if (!naiAgentBuiltinSkillNames.contains(name)) {
      throw const FormatException('Unknown built-in skill');
    }
    final from = Directory(p.join(builtinSkillsDirectory.path, name));
    if (!await from.exists()) {
      throw const FormatException('Built-in skill missing');
    }
    final target = await _newSkillTarget('global', name, null);
    await _copyTree(from, target);
    return name;
  });

  /// Move a user skill folder into `skill-trash/`; nothing is deleted outright.
  Future<AgentSettings> removeSkill(
    String key, {
    String? workspaceId,
  }) => _write(() async {
    if (!AgentSettings.isSkillKey(key) || key.startsWith('builtin/')) {
      throw const FormatException('Only user skills can be removed');
    }
    final parts = key.split('/');
    final folder = Directory(
      p.join(
        skillSourceDirectory(parts[0], workspaceId: workspaceId).path,
        parts[1],
      ),
    );
    if (await folder.exists()) {
      final trash = Directory(
        p.join(
          root.path,
          'skill-trash',
          '${DateTime.now().millisecondsSinceEpoch}-${parts[0]}-${parts[1]}',
        ),
      );
      await trash.parent.create(recursive: true);
      await folder.rename(trash.path);
    }
    final current = await readSettings();
    final result = AgentSettings.fromJson({
      ...current.toJson(),
      'disabledSkills': [
        for (final value in current.disabledSkills)
          if (value != key) value,
      ],
      'skillModes': {...current.skillModes}..remove(key),
    });
    await _saveSettings(result);
    return result;
  });

  Future<Directory> _newSkillTarget(
    String source,
    String name,
    String? workspaceId,
  ) async {
    if (source != 'global' && source != 'workspace') {
      throw FormatException('Invalid skill source: $source');
    }
    if (!naiAgentSkillName.hasMatch(name) || name.length > 64) {
      throw const FormatException('Invalid skill name');
    }
    final parent = skillSourceDirectory(source, workspaceId: workspaceId);
    final target = Directory(p.join(parent.path, name));
    if (await FileSystemEntity.type(target.path) !=
        FileSystemEntityType.notFound) {
      throw AgentSkillExists(name);
    }
    await parent.create(recursive: true);
    return target;
  }

  static Future<void> _copyTree(Directory from, Directory to) async {
    final temporary = Directory('${to.path}.${const Uuid().v4()}.tmp');
    try {
      await temporary.create(recursive: true);
      await for (final entity in from.list(
        recursive: true,
        followLinks: false,
      )) {
        final relative = p.relative(entity.path, from: from.path);
        if (p
            .split(relative)
            .any((part) => part == '.git' || part == 'node_modules')) {
          continue;
        }
        final target = p.join(temporary.path, relative);
        if (entity is Directory) {
          await Directory(target).create(recursive: true);
        } else if (entity is File) {
          await File(target).parent.create(recursive: true);
          await entity.copy(target);
        }
      }
      await temporary.rename(to.path);
    } finally {
      if (await temporary.exists()) await temporary.delete(recursive: true);
    }
  }

  Future<AgentChat> createChat(
    String workspaceId,
    String title, {
    String? externalClient,
  }) => _write(() async {
    await getWorkspace(workspaceId);
    final chat = AgentChat(
      id: const Uuid().v4(),
      workspaceId: workspaceId,
      title: title.trim(),
      createdAt: DateTime.now(),
      externalClient: externalClient,
    );
    await _atomic(
      File(
        p.join(
          _workspaceDataDirectory(workspaceId).path,
          'ui',
          'chats',
          '${chat.id}.json',
        ),
      ),
      chat.toJson(),
    );
    return chat;
  });

  /// Materialize an in-memory draft with its existing identity, never overwrite.
  Future<AgentChat> saveDraftChat(AgentChat draft) => _write(() async {
    _id(draft.id);
    final workspace = await getWorkspace(draft.workspaceId);
    final file = File(
      p.join(workspace.agentDirectory.path, 'ui', 'chats', '${draft.id}.json'),
    );
    await _guard(file.path);
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw StateError('Chat already exists');
    }
    final chat = draft.copyWith(isDraft: false);
    await _atomic(file, chat.toJson());
    return chat;
  });

  /// Draft composers stay in memory; only staged attachment files need cleanup.
  Future<void> discardDraftChat(String workspaceId, String chatId) =>
      _write(() async {
        _id(chatId);
        final workspace = await getWorkspace(workspaceId);
        final chatFile = p.join(
          workspace.agentDirectory.path,
          'ui',
          'chats',
          '$chatId.json',
        );
        await _guard(chatFile);
        if (await FileSystemEntity.type(chatFile, followLinks: false) !=
            FileSystemEntityType.notFound) {
          throw StateError('Cannot discard a saved chat');
        }
        for (final path in [
          p.join(workspace.agentDirectory.path, 'attachments', chatId),
          _composer(workspaceId, chatId).path,
        ]) {
          await _guardTree(path);
          await _deleteEntity(path);
        }
      });

  Future<List<AgentChat>> listChats(String workspaceId) async {
    await getWorkspace(workspaceId);
    final dir = Directory(
      p.join(_workspaceDataDirectory(workspaceId).path, 'ui', 'chats'),
    );
    await _guard(dir.path);
    if (!await dir.exists()) return [];
    final result = <AgentChat>[];
    await for (final file in dir.list(followLinks: false)) {
      if (file is! File || p.extension(file.path) != '.json') continue;
      await _guard(file.path);
      final value = await _read(file);
      final id = value['id'] as String;
      _id(id);
      if (value['workspaceId'] != workspaceId ||
          p.basename(file.path) != '$id.json') {
        throw const FormatException('Chat identity differs');
      }
      result.add(
        AgentChat(
          id: id,
          workspaceId: workspaceId,
          title: value['title'] as String,
          createdAt: DateTime.parse(value['createdAt'] as String),
          lastActivityAt: value['lastActivityAt'] == null
              ? await _legacyChatActivity(
                  workspaceId,
                  value['sessionFile'] as String?,
                )
              : DateTime.parse(value['lastActivityAt'] as String),
          sessionFile: value['sessionFile'] as String?,
          systemPromptPrefix: value['systemPromptPrefix'] as String? ?? '',
          externalClient: value['externalClient'] as String?,
        ),
      );
    }
    result.sort((a, b) {
      final activity = b.activityAt.compareTo(a.activityAt);
      return activity != 0 ? activity : b.createdAt.compareTo(a.createdAt);
    });
    return result;
  }

  Future<AgentChat> updateChat(
    String workspaceId,
    String chatId, {
    String? title,
    String? sessionFile,
    DateTime? lastActivityAt,
    String? systemPromptPrefix,
    String? expectedSystemPromptPrefix,
  }) => _write(() async {
    _id(chatId);
    final chat = (await listChats(
      workspaceId,
    )).where((c) => c.id == chatId).firstOrNull;
    if (chat == null) throw const FormatException('Chat missing');
    if (expectedSystemPromptPrefix != null &&
        chat.systemPromptPrefix != expectedSystemPromptPrefix) {
      throw StateError('Chat instructions changed while editing');
    }
    if (sessionFile != null &&
        (p.isAbsolute(sessionFile) ||
            p.dirname(p.normalize(sessionFile)) != 'sessions' ||
            p.extension(sessionFile) != '.jsonl')) {
      throw const FormatException(
        'Pi session reference leaves workspace sessions',
      );
    }
    final value = chat.copyWith(
      title: title,
      lastActivityAt: lastActivityAt,
      sessionFile: sessionFile,
      systemPromptPrefix: systemPromptPrefix,
    );
    if (value.systemPromptPrefix != chat.systemPromptPrefix) {
      await _atomic(
        File(
          p.join(
            _workspaceDataDirectory(workspaceId).path,
            'prompt-history',
            '${const Uuid().v4()}.json',
          ),
        ),
        {
          'savedAt': DateTime.now().toIso8601String(),
          'chatId': chatId,
          'systemPromptPrefix': chat.systemPromptPrefix,
        },
      );
    }
    await _atomic(
      File(
        p.join(
          _workspaceDataDirectory(workspaceId).path,
          'ui',
          'chats',
          '$chatId.json',
        ),
      ),
      value.toJson(),
    );
    return value;
  });

  // Legacy histories are read once per file version, independently of title or
  // filesystem modification times. No model or session host is started.
  final _legacyActivity = <String, (int, DateTime, DateTime?)>{};
  Future<DateTime?> _legacyChatActivity(
    String workspaceId,
    String? relative,
  ) async {
    if (relative == null) return null;
    final file = File(
      p.join(
        _workspaceDataDirectory(workspaceId).path,
        _sessionRelative(relative),
      ),
    );
    await _guard(file.path);
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file) return null;
    final cached = _legacyActivity[file.path];
    if (cached != null &&
        cached.$1 == stat.size &&
        cached.$2 == stat.modified) {
      return cached.$3;
    }
    final latest = await Isolate.run(() async {
      DateTime? latest;
      await for (final line
          in file
              .openRead()
              .transform(const Utf8Decoder(allowMalformed: true))
              .transform(const LineSplitter())) {
        dynamic entry;
        try {
          entry = jsonDecode(line);
        } on FormatException {
          continue; // Pi can be appending an unfinished final line.
        }
        if (entry is! Map || entry['type'] != 'message') continue;
        final message = entry['message'];
        if (message is! Map ||
            !const {'user', 'assistant'}.contains(message['role'])) {
          continue;
        }
        final raw = entry['timestamp'];
        final at = raw is String ? DateTime.tryParse(raw) : null;
        if (at != null && (latest == null || at.isAfter(latest))) latest = at;
      }
      return latest;
    });
    _legacyActivity[file.path] = (stat.size, stat.modified, latest);
    return latest;
  }

  /// Reject traversal and links, including links hidden in existing ancestors.
  Future<void> _guard(String path) async {
    final base = p.normalize(p.absolute(root.path));
    final target = p.normalize(p.absolute(path));
    if (target != base && !p.isWithin(base, target)) {
      throw const FormatException('Path leaves Agent data');
    }
    var current = base;
    for (final part in p.split(p.relative(target, from: base))) {
      if (part == '.') continue;
      current = p.join(current, part);
      if (await FileSystemEntity.type(current, followLinks: false) ==
          FileSystemEntityType.link) {
        throw const FormatException(
          'Links are not allowed in Agent storage operations',
        );
      }
    }
  }

  Future<void> _guardTree(String path) async {
    await _guard(path);
    if (await FileSystemEntity.type(path, followLinks: false) ==
        FileSystemEntityType.directory) {
      await for (final child in Directory(
        path,
      ).list(recursive: true, followLinks: false)) {
        await _guard(child.path);
      }
    }
  }

  static String _sessionRelative(String relative) {
    if (p.isAbsolute(relative) ||
        p.dirname(p.normalize(relative)) != 'sessions' ||
        p.extension(relative) != '.jsonl' ||
        p.split(relative).contains('..')) {
      throw const FormatException(
        'Pi session reference leaves workspace sessions',
      );
    }
    return p.normalize(relative);
  }

  static Future<void> _deleteEntity(String path) async {
    final type = await FileSystemEntity.type(path, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      await Directory(path).delete(recursive: true);
    } else if (type == FileSystemEntityType.file) {
      await File(path).delete();
    } else if (type != FileSystemEntityType.notFound) {
      throw const FormatException('Unsupported storage entity');
    }
  }

  Future<void> _move(String from, String to) async {
    final directory =
        await FileSystemEntity.type(from, followLinks: false) ==
        FileSystemEntityType.directory;
    await Directory(p.dirname(to)).create(recursive: true);
    try {
      if (directory) {
        await Directory(from).rename(to);
      } else {
        await File(from).rename(to);
      }
      return;
    } on FileSystemException catch (error) {
      // EXDEV on POSIX; ERROR_NOT_SAME_DEVICE on Windows. Other failures must
      // not become a destructive copy/delete fallback.
      if (!(Platform.isWindows ? const {17} : const {18}).contains(
        error.osError?.errorCode,
      )) {
        rethrow;
      }
    }
    final temporary = '$to.${const Uuid().v4()}.tmp';
    try {
      if (directory) {
        await Directory(temporary).create();
        await for (final child in Directory(
          from,
        ).list(recursive: true, followLinks: false)) {
          final target = p.join(temporary, p.relative(child.path, from: from));
          if (child is Directory) {
            await Directory(target).create(recursive: true);
          } else if (child is File) {
            await File(target).parent.create(recursive: true);
            await child.copy(target);
          } else {
            throw const FormatException('Unsupported storage entity');
          }
        }
        await Directory(temporary).rename(to);
      } else {
        await File(from).copy(temporary);
        await File(temporary).rename(to);
      }
    } finally {
      await _deleteEntity(temporary);
    }
    // Recursive deletion can fail after removing part of a directory. Keep
    // the complete destination on failure; deleting it would lose those files.
    await _deleteEntity(from);
  }

  /// Preflight every destination before moving anything, roll back on I/O error.
  Future<void> _transfer(List<({String from, String to})> moves) async {
    for (final move in moves) {
      await _guardTree(move.from);
      await _guard(move.to);
      if (await FileSystemEntity.type(move.from, followLinks: false) ==
          FileSystemEntityType.notFound) {
        throw StateError('Trash source is missing');
      }
      if (await FileSystemEntity.type(move.to, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw StateError('Restore destination already exists');
      }
    }
    final done = <({String from, String to})>[];
    try {
      for (final move in moves) {
        await _move(move.from, move.to);
        done.add(move);
      }
    } catch (_) {
      for (final move in done.reversed) {
        await _move(move.to, move.from);
      }
      rethrow;
    }
  }

  Future<void> _trashTransfer(
    AgentTrashEntry entry,
    Directory dir,
    List<({String from, String to})> moves, {
    Map<String, Map<String, dynamic>> extraFiles = const {},
  }) async {
    if (await FileSystemEntity.type(dir.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw StateError('Trash identity already exists');
    }
    await _atomic(File(p.join(dir.path, 'manifest.json')), entry.toJson());
    try {
      for (final file in extraFiles.entries) {
        await _atomic(File(p.join(dir.path, file.key)), file.value);
      }
      await _transfer(moves);
    } catch (_) {
      // _transfer normally rolls back. Retain the manifest if rollback itself
      // failed and some payload is still in trash, rather than lose user data.
      if (await dir
          .list(followLinks: false)
          .every((item) => p.basename(item.path) == 'manifest.json')) {
        await dir.delete(recursive: true);
      }
      rethrow;
    }
  }

  Directory _trashDirectory(String kind, String id) {
    if (!const {'chats', 'workspaces'}.contains(kind) ||
        !RegExp(r'^\d+-[a-zA-Z0-9][a-zA-Z0-9_-]{0,100}$').hasMatch(id)) {
      throw const FormatException('Invalid trash identity');
    }
    return Directory(p.join(root.path, 'trash', kind, id));
  }

  Future<AgentTrashEntry> readTrashEntry(String kind, String trashId) async {
    final dir = _trashDirectory(kind, trashId);
    await _guardTree(dir.path);
    final value = await _read(File(p.join(dir.path, 'manifest.json')));
    final workspaceId = value['workspaceId'] as String;
    _id(workspaceId);
    final chatId = value['chatId'] as String?;
    if (chatId != null) _id(chatId);
    if (value['id'] != trashId ||
        value['kind'] != kind ||
        (kind == 'chats' && chatId == null)) {
      throw const FormatException('Invalid trash manifest');
    }
    final files = List<String>.from(value['files'] as List);
    final allowed = {
      'ui/chats/$chatId.json',
      'ui/$chatId.json',
      'ui/external/$chatId.json',
      'attachments/$chatId',
    };
    for (final file in files) {
      final normalized = p.posix.normalize(file);
      if (file != normalized ||
          file.contains('\\') ||
          p.posix.isAbsolute(file) ||
          normalized.split('/').contains('..')) {
        throw const FormatException('Invalid trash path');
      }
      if (kind == 'workspaces'
          ? file != 'workspace'
          : !allowed.contains(file) && !_isSessionPath(file)) {
        throw const FormatException('Unexpected trash path');
      }
    }
    if (files.toSet().length != files.length ||
        (kind == 'chats' && !files.contains('ui/chats/$chatId.json')) ||
        (kind == 'workspaces' &&
            (files.length != 1 || files.single != 'workspace'))) {
      throw const FormatException('Invalid trash file list');
    }
    return AgentTrashEntry(
      id: trashId,
      kind: kind,
      workspaceId: workspaceId,
      chatId: chatId,
      isDraft: value['isDraft'] == true,
      title: value['title'] as String,
      files: List.unmodifiable(files),
      trashedAt: DateTime.parse(value['trashedAt'] as String),
    );
  }

  static bool _isSessionPath(String path) {
    try {
      _sessionRelative(path);
      return true;
    } on FormatException {
      return false;
    }
  }

  Future<AgentTrashEntry> trashChat(String workspaceId, String chatId) =>
      _write(() async {
        _id(chatId);
        final workspace = await getWorkspace(workspaceId);
        final chat = (await listChats(
          workspaceId,
        )).firstWhere((chat) => chat.id == chatId);
        final files = <String>[];
        for (final relative in [
          'ui/chats/$chatId.json',
          'ui/$chatId.json',
          'ui/external/$chatId.json',
          if (chat.sessionFile != null)
            _sessionRelative(chat.sessionFile!).replaceAll('\\', '/'),
          'attachments/$chatId',
        ]) {
          final path = p.join(workspace.agentDirectory.path, relative);
          await _guardTree(path);
          if (await FileSystemEntity.type(path, followLinks: false) !=
              FileSystemEntityType.notFound) {
            files.add(relative);
          }
        }
        final now = DateTime.now();
        final entry = AgentTrashEntry(
          id: '${now.microsecondsSinceEpoch}-$chatId',
          kind: 'chats',
          workspaceId: workspaceId,
          chatId: chatId,
          title: chat.title,
          files: List.unmodifiable(files),
          trashedAt: now,
        );
        final dir = _trashDirectory(entry.kind, entry.id);
        await _guard(dir.path);
        await _trashTransfer(entry, dir, [
          for (final file in files)
            (
              from: p.join(workspace.agentDirectory.path, file),
              to: p.join(dir.path, file),
            ),
        ]);
        return entry;
      });

  /// Explicitly deleted drafts live only in trash, never in ui/chats before send.
  Future<AgentTrashEntry> trashDraftChat(
    AgentChat chat,
    AgentComposerState composer,
  ) => _write(() async {
    if (!chat.isDraft) throw StateError('Not a draft');
    _id(chat.id);
    final workspace = await getWorkspace(chat.workspaceId);
    final chatPath = p.join(
      workspace.agentDirectory.path,
      'ui',
      'chats',
      '${chat.id}.json',
    );
    await _guard(chatPath);
    if (await FileSystemEntity.type(chatPath, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw StateError('Draft was already saved');
    }
    final attachment = 'attachments/${chat.id}';
    final from = p.join(workspace.agentDirectory.path, attachment);
    await _guardTree(from);
    final hasAttachments = await Directory(from).exists();
    final now = DateTime.now();
    final entry = AgentTrashEntry(
      id: '${now.microsecondsSinceEpoch}-${chat.id}',
      kind: 'chats',
      workspaceId: chat.workspaceId,
      chatId: chat.id,
      title: chat.title,
      files: [
        'ui/chats/${chat.id}.json',
        'ui/${chat.id}.json',
        if (hasAttachments) attachment,
      ],
      trashedAt: now,
      isDraft: true,
    );
    final dir = _trashDirectory(entry.kind, entry.id);
    await _guard(dir.path);
    await _trashTransfer(
      entry,
      dir,
      [if (hasAttachments) (from: from, to: p.join(dir.path, attachment))],
      extraFiles: {
        'ui/chats/${chat.id}.json': chat.toJson(),
        'ui/${chat.id}.json': composer.toJson(),
      },
    );
    return entry;
  });

  Future<({AgentChat chat, AgentComposerState composer})> readTrashedDraft(
    String trashId,
  ) async {
    final entry = await readTrashEntry('chats', trashId);
    if (!entry.isDraft) throw StateError('Not a trashed draft');
    final dir = _trashDirectory('chats', trashId);
    final value = await _read(
      File(p.join(dir.path, 'ui', 'chats', '${entry.chatId}.json')),
    );
    if (value['id'] != entry.chatId ||
        value['workspaceId'] != entry.workspaceId ||
        value['sessionFile'] != null) {
      throw const FormatException('Invalid draft identity');
    }
    return (
      chat: AgentChat(
        id: entry.chatId!,
        workspaceId: entry.workspaceId,
        title: value['title'] as String,
        createdAt: DateTime.parse(value['createdAt'] as String),
        isDraft: true,
        systemPromptPrefix: value['systemPromptPrefix'] as String? ?? '',
      ),
      composer: AgentComposerState.fromJson(
        await _read(File(p.join(dir.path, 'ui', '${entry.chatId}.json'))),
      ),
    );
  }

  Future<void> restoreChat(String trashId) => _write(() async {
    final entry = await readTrashEntry('chats', trashId);
    final workspace = await getWorkspace(entry.workspaceId);
    final dir = _trashDirectory(entry.kind, trashId);
    // Draft metadata is restored in memory by the controller, but collisions
    // at any original path still prevent restoring the entry.
    for (final file in entry.files) {
      final target = p.join(workspace.agentDirectory.path, file);
      await _guard(target);
      if (await FileSystemEntity.type(target, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw StateError('Restore destination already exists');
      }
    }
    await _transfer([
      for (final file in entry.files)
        if (!entry.isDraft || file.startsWith('attachments/'))
          (
            from: p.join(dir.path, file),
            to: p.join(workspace.agentDirectory.path, file),
          ),
    ]);
    await dir.delete(recursive: true);
  });

  Future<AgentTrashEntry> trashWorkspace(String workspaceId) =>
      _write(() async {
        final workspace = await getWorkspace(workspaceId);
        if ((await listWorkspaces()).length <= 1) {
          throw StateError('last_workspace');
        }
        final now = DateTime.now();
        final entry = AgentTrashEntry(
          id: '${now.microsecondsSinceEpoch}-$workspaceId',
          kind: 'workspaces',
          workspaceId: workspaceId,
          title: workspace.name,
          files: const ['workspace'],
          trashedAt: now,
        );
        final dir = _trashDirectory(entry.kind, entry.id);
        await _guardTree(workspace.directory.path);
        await _guard(dir.path);
        await _trashTransfer(entry, dir, [
          (from: workspace.directory.path, to: p.join(dir.path, 'workspace')),
        ]);
        return entry;
      });

  Future<void> restoreWorkspace(String trashId) => _write(() async {
    final entry = await readTrashEntry('workspaces', trashId);
    final dir = _trashDirectory(entry.kind, trashId);
    await _transfer([
      (
        from: p.join(dir.path, 'workspace'),
        to: workspaceDirectory(entry.workspaceId).path,
      ),
    ]);
    await dir.delete(recursive: true);
  });

  /// Every recoverable entry in `trash/` (chats, workspaces) and the older
  /// `skill-trash/` folders, newest first. Corrupt entries are skipped, not
  /// deleted: they stay visible to "empty" and the data folder.
  Future<List<AgentTrashItem>> listTrash() => _write(() async {
    final items = <AgentTrashItem>[];
    for (final kind in const ['chats', 'workspaces']) {
      final dir = Directory(p.join(root.path, 'trash', kind));
      await _guard(dir.path);
      if (!await dir.exists()) continue;
      await for (final child in dir.list(followLinks: false)) {
        if (child is! Directory) continue;
        try {
          final entry = await readTrashEntry(kind, p.basename(child.path));
          String? workspace;
          if (kind == 'chats') {
            try {
              workspace = (await getWorkspace(entry.workspaceId)).name;
            } catch (_) {
              workspace = null;
            }
          }
          items.add(
            AgentTrashItem(
              id: entry.id,
              kind: kind == 'chats'
                  ? AgentTrashKind.chat
                  : AgentTrashKind.workspace,
              title: entry.title,
              trashedAt: entry.trashedAt,
              bytes: await _treeBytes(child.path),
              workspace: workspace,
            ),
          );
        } catch (_) {
          continue;
        }
      }
    }
    final skills = Directory(p.join(root.path, 'skill-trash'));
    await _guard(skills.path);
    if (await skills.exists()) {
      await for (final child in skills.list(followLinks: false)) {
        if (child is! Directory) continue;
        final match = _skillTrashName.firstMatch(p.basename(child.path));
        if (match == null) continue;
        items.add(
          AgentTrashItem(
            id: p.basename(child.path),
            kind: AgentTrashKind.skill,
            title: match.group(3)!,
            trashedAt: DateTime.fromMillisecondsSinceEpoch(
              int.parse(match.group(1)!),
            ),
            bytes: await _treeBytes(child.path),
            workspace: match.group(2),
          ),
        );
      }
    }
    items.sort((a, b) => b.trashedAt.compareTo(a.trashedAt));
    return items;
  });

  static final _skillTrashName = RegExp(
    r'^(\d+)-(global|workspace)-([a-z0-9]+(?:-[a-z0-9]+)*)$',
  );

  Future<int> _treeBytes(String path) async {
    var bytes = 0;
    await for (final item in Directory(
      path,
    ).list(recursive: true, followLinks: false)) {
      if (item is File) bytes += await item.length();
    }
    return bytes;
  }

  /// Put a removed skill back into the global folder (workspace skills go back
  /// to the global folder too when their workspace is unknown).
  Future<String> restoreSkill(
    String trashId, {
    String? workspaceId,
  }) => _write(() async {
    final match = _skillTrashName.firstMatch(trashId);
    if (match == null) throw const FormatException('Invalid trash identity');
    final from = Directory(p.join(root.path, 'skill-trash', trashId));
    await _guardTree(from.path);
    if (!await from.exists()) throw StateError('Trash entry missing');
    final source = match.group(2) == 'workspace' && workspaceId != null
        ? 'workspace'
        : 'global';
    final target = await _newSkillTarget(source, match.group(3)!, workspaceId);
    await target.parent.create(recursive: true);
    await from.rename(target.path);
    return '$source/${match.group(3)}';
  });

  /// Permanently delete one entry. Irreversible; the UI confirms first.
  Future<void> purgeTrash(AgentTrashKind kind, String id) => _write(() async {
    final String path;
    switch (kind) {
      case AgentTrashKind.chat:
      case AgentTrashKind.workspace:
        path = _trashDirectory(
          kind == AgentTrashKind.chat ? 'chats' : 'workspaces',
          id,
        ).path;
      case AgentTrashKind.skill:
        if (!_skillTrashName.hasMatch(id)) {
          throw const FormatException('Invalid trash identity');
        }
        path = p.join(root.path, 'skill-trash', id);
    }
    await _guardTree(path);
    await _deleteEntity(path);
  });

  Future<void> emptyTrash() => _write(() async {
    for (final name in const ['trash', 'skill-trash']) {
      final path = p.join(root.path, name);
      await _guardTree(path);
      await _deleteEntity(path);
    }
  });

  Future<({int count, int bytes})> trashUsage() => _write(() async {
    final path = p.join(root.path, 'trash');
    await _guardTree(path);
    final dir = Directory(path);
    var count = 0, bytes = 0;
    if (await dir.exists()) {
      await for (final item in dir.list(recursive: true, followLinks: false)) {
        if (item is File) {
          bytes += await item.length();
          if (p.basename(item.path) == 'manifest.json' &&
              p.dirname(p.dirname(p.dirname(item.path))) == path) {
            count++;
          }
        }
      }
    }
    return (count: count, bytes: bytes);
  });

  Future<List<AgentChatSearchHit>> searchChats(
    String workspaceId,
    String query, {
    int limit = 20,
  }) async {
    final workspace = await getWorkspace(workspaceId);
    if (query.trim().isEmpty || limit <= 0) return [];
    final pattern = RegExp(
      RegExp.escape(query.trim()),
      caseSensitive: false,
      unicode: true,
    );
    final candidates = <({AgentChat chat, File file, DateTime modified})>[];
    for (final chat in await listChats(workspaceId)) {
      if (chat.sessionFile == null) continue;
      try {
        final file = File(
          p.join(
            workspace.agentDirectory.path,
            _sessionRelative(chat.sessionFile!),
          ),
        );
        await _guard(file.path);
        final stat = await file.stat();
        if (stat.type == FileSystemEntityType.file) {
          candidates.add((chat: chat, file: file, modified: stat.modified));
        }
      } on FileSystemException {
        continue;
      } on FormatException {
        continue;
      }
    }
    candidates.sort((a, b) => b.modified.compareTo(a.modified));
    final hits = <AgentChatSearchHit>[];
    for (final candidate in candidates) {
      try {
        await for (final line
            in candidate.file
                .openRead()
                .transform(const Utf8Decoder(allowMalformed: true))
                .transform(const LineSplitter())) {
          dynamic entry;
          try {
            entry = jsonDecode(line);
          } on FormatException {
            continue;
          }
          if (entry is! Map || entry['type'] != 'message') continue;
          final message = entry['message'];
          if (message is! Map ||
              !const {'user', 'assistant'}.contains(message['role'])) {
            continue;
          }
          final content = message['content'];
          final raw = content is String
              ? content
              : content is List
              ? [
                  for (final part in content)
                    if (part is Map &&
                        part['type'] == 'text' &&
                        part['text'] is String)
                      part['text'] as String,
                ].join('\n')
              : '';
          // 搜索只匹配界面可见的消息。
          final text = message['role'] == 'user'
              ? visibleAgentUserText(raw)
              : raw;
          final match = pattern.firstMatch(text);
          if (match == null) continue;
          // Bound extra snippet allocations even for very long message lines.
          final from = (match.start - 62).clamp(0, match.start);
          final before = text.substring(from, match.start).runes.toList();
          final after = text
              .substring(
                match.end,
                (match.end + 64).clamp(match.end, text.length),
              )
              .runes
              .take(31)
              .toList();
          final prefix = String.fromCharCodes(
            before.skip((before.length - 30).clamp(0, before.length)),
          );
          final suffix = String.fromCharCodes(after.take(30));
          final snippet =
              '${from > 0 || before.length > 30 ? '…' : ''}'
              '$prefix${match.group(0)}$suffix${after.length > 30 ? '…' : ''}';
          hits.add(
            AgentChatSearchHit(
              chatId: candidate.chat.id,
              title: candidate.chat.title,
              snippet: snippet,
              entryId: entry['id'] is String ? entry['id'] as String : null,
            ),
          );
          break;
        }
      } on FileSystemException {
        continue;
      }
      if (hits.length >= limit) break;
    }
    return hits;
  }

  File _externalChat(String workspaceId, String chatId) {
    _id(chatId);
    return File(
      p.join(
        _workspaceDataDirectory(workspaceId).path,
        'ui',
        'external',
        '$chatId.json',
      ),
    );
  }

  Future<Map<String, dynamic>> readExternalChat(
    String workspaceId,
    String chatId,
  ) async {
    await getWorkspace(workspaceId);
    return _read(_externalChat(workspaceId, chatId));
  }

  Future<void> saveExternalChat(
    String workspaceId,
    String chatId,
    Map<String, dynamic> record,
  ) => _write(() async {
    await getWorkspace(workspaceId);
    await _atomic(_externalChat(workspaceId, chatId), record);
  });

  File _composer(String workspaceId, String sessionId) {
    _id(sessionId);
    return File(
      p.join(
        _workspaceDataDirectory(workspaceId).path,
        'ui',
        '$sessionId.json',
      ),
    );
  }

  Future<AgentComposerState> readComposer(
    String workspaceId,
    String sessionId,
  ) async {
    await getWorkspace(workspaceId);
    return AgentComposerState.fromJson(
      await _read(_composer(workspaceId, sessionId)),
      recovered: true,
    );
  }

  Future<void> saveComposer(
    String workspaceId,
    String sessionId,
    AgentComposerState state,
  ) => _write(() async {
    await getWorkspace(workspaceId);
    await _atomic(_composer(workspaceId, sessionId), state.toJson());
  });
  Future<AgentAttachment> addAttachment(
    String workspaceId,
    String sessionId, {
    required String name,
    required Uint8List bytes,
    required String mimeType,
    int? width,
    int? height,
    Map<String, dynamic>? metadata,
  }) => _write(() async {
    _id(sessionId);
    if (bytes.isEmpty ||
        bytes.length > 64 * 1024 * 1024 ||
        !{
          'image/png',
          'image/jpeg',
          'image/webp',
          'image/gif',
          'image/bmp',
        }.contains(mimeType)) {
      throw const FormatException('Unsupported or oversized image attachment');
    }
    final workspace = await getWorkspace(workspaceId);
    final id = const Uuid().v4();
    final suffix = switch (mimeType) {
      'image/jpeg' => '.jpg',
      'image/webp' => '.webp',
      'image/gif' => '.gif',
      'image/bmp' => '.bmp',
      _ => '.png',
    };
    final relative = p.join(
      agentWorkspaceDataName,
      'attachments',
      sessionId,
      id + suffix,
    );
    final file = File(p.join(workspace.directory.path, relative));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    return AgentAttachment(
      id: id,
      name: p.basename(name),
      relativePath: relative,
      mimeType: mimeType,
      bytes: bytes.length,
      sha256Hex: sha256.convert(bytes).toString(),
      width: width,
      height: height,
      metadata: metadata,
    );
  });
  Future<Uint8List> readAttachment(
    String workspaceId,
    AgentAttachment attachment,
  ) async {
    final workspace = await getWorkspace(workspaceId);
    if (p.isAbsolute(attachment.relativePath)) {
      throw const FormatException('Invalid attachment path');
    }
    final resolved = await File(
      p.join(
        workspace.directory.path,
        agentWorkspaceReference(attachment.relativePath),
      ),
    ).resolveSymbolicLinks();
    final expectedRoot = await Directory(
      p.join(workspace.agentDirectory.path, 'attachments'),
    ).resolveSymbolicLinks();
    if (!p.isWithin(expectedRoot, resolved)) {
      throw const FormatException('Attachment leaves workspace');
    }
    final bytes = await File(resolved).readAsBytes();
    if (bytes.length != attachment.bytes ||
        sha256.convert(bytes).toString() != attachment.sha256Hex) {
      throw const FormatException(
        'Attachment changed; attach the current image again',
      );
    }
    return bytes;
  }

  Future<File> saveSnapshot(
    String workspaceId,
    String name,
    Map<String, dynamic> draft,
  ) => _write(() async {
    final workspace = await getWorkspace(workspaceId);
    final file = File(
      p.join(
        workspace.agentDirectory.path,
        'snapshots',
        '${const Uuid().v4()}.json',
      ),
    );
    await _atomic(file, {
      'schema': 1,
      'name': name,
      'createdAt': DateTime.now().toIso8601String(),
      'draft': draft,
    });
    return file;
  });
  Future<List<File>> snapshots(String workspaceId) async {
    final workspace = await getWorkspace(workspaceId);
    return (await Directory(
          p.join(workspace.agentDirectory.path, 'snapshots'),
        ).list(followLinks: false).toList())
        .whereType<File>()
        .where((file) => p.extension(file.path) == '.json')
        .toList();
  }

  Future<Map<String, dynamic>> readSnapshot(
    String workspaceId,
    String id,
  ) async {
    _id(id);
    final workspace = await getWorkspace(workspaceId);
    final file = File(
      p.join(workspace.agentDirectory.path, 'snapshots', '$id.json'),
    );
    final canonical = await file.resolveSymbolicLinks();
    final parent = await Directory(
      p.join(workspace.agentDirectory.path, 'snapshots'),
    ).resolveSymbolicLinks();
    if (!p.isWithin(parent, canonical)) {
      throw const FormatException('Snapshot leaves workspace');
    }
    final value = await _read(File(canonical));
    if (value['schema'] != 1 || value['draft'] is! Map) {
      throw const FormatException('Invalid snapshot');
    }
    return value;
  }
}
