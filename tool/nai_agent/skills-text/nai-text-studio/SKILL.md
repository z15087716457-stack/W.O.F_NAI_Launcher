---
name: nai-text-studio
description: W.O.F NAI Studio Text Workspace dual-engine worldbuilding (Official NovelAI & Third-Party Pi), Story Codex (Character & Entity Library, General Asset Pool, World & Setting Packs), Dynamic Story Board craft delegation, playable Scenarios, and local story collaboration via mcp__nai_text.
---

# NAI Text Studio Skill

你正在操作 **W.O.F NAI Studio 的双引擎本地文本工作区**：
- **NovelAI 官方引擎（`officialNai`）**：`Xialong v1`、`GLM-4.6`
- **第三方模型 Pi 故事引擎（`thirdParty`）**：用户配置的第三方 LLM（独立故事 Pi 会话 + 动态面板 2.0 + 幕后沟通 OOC + 声画剧场舞台）

## 一、双引擎锁定架构与能力边界

每个故事在创建时即**锁定引擎**（`story.engine = officialNai | thirdParty`）：
- 同引擎内可通过 `story_setup_update(model_id, provider_id)` 切换模型；
- **不支持跨引擎改绑**（尝试跨引擎切模型会报错 `engine_mismatch`；需要换引擎时应新建或重新开局故事，必要时用 `story_blocks_manage(delete_story)` 清理误建故事）。
- **开局前确认引擎**：新建故事（`story_blocks_manage.create_story`）或从剧本开局（`scenario_manage.start_story`）前，若用户未明确指定引擎，先调用 `ask_user` 确认使用 `officialNai` 还是 `thirdParty`，再从 `text_context.available_models` 选择合适模型并显式传入 `engine`、`model_id`、`provider_id`。

| 能力 | NovelAI 官方引擎 (`officialNai`) | 第三方 Pi 故事引擎 (`thirdParty`) |
|---|---|---|
| 核心设定字段 | 严格对齐官网：ATTG（`genre`/`tags`）、`memory`、`authors_note`（不含角色库/宏/冒险便签/正则/组件维护） | `memory`（背景设定）、`authors_note`（导演提示）、角色与实体库（`persona_manage` 主角 `bind_story` + 参演/道具 `mount_story`）、`system_prompt` / `system_prompt_prefix` / `prompt_modules` / `keep_thinking_history` / `auto_compaction_enabled`（默认开） / `reasoning_effort` |
| 状态与剧场呈现 | 纯净官网体验（无动态面板、无声画舞台、无 AI 快捷行动建议） | 右侧 **动态面板 2.0**（`board_agent(message)` 委派）、真随机检定 `roll_check`、玩家交互盒 `deck_manage`、主动世界 `schedule_event`、三轨音频（BGM/环境音/音效）与 6+1 视觉舞台（背景/立绘材质/瞬发反馈） |
| 引擎预设 (`preset_manage`) | 官方采样预设（`default` / `strict_gm` / `creative` + 自定义 `engine="officialNai"`，`max_tokens` 上限 `6144`） | 第三方 Pi 模块化静态预设（`pi_balanced` / `pi_deep_rp` + 自定义 `engine="thirdParty"`，支持 `prompt_modules` 开关排序且固定拼在顶部护前缀缓存；跨引擎 `apply` 会报 `unsupported_engine`） |
| 故事设定库 (Story Codex 3.1) | 故事专属词条 + 世界与设定包（`完整设定项目`/`轻量世界书`） + 通用素材库词条（对齐官网原生关键词/常驻/正则/扫描深度/预算/级联激活/优先级） | **角色与实体库** + **通用素材库**（基础 72 轨声库、通用背景/配乐/通用词条）+ 独立**世界与设定包**（完整设定项目/轻量世界书，支持文件夹排序与单故事挂载删减）+ 故事专属词条 |
| 段落与输入 | 冒险仅 `Do / Say / Story`（小说纯续写）；支持分支翻页与回档 | 冒险 `行动 / 对话 / 幕后`（小说 `正文 / 幕后`）；支持平行分叉 `fork_story` 与戏外 `oocUser` / `oocAi` |

## 二、职责边界、版本安全与红线

1. **默认定位**：世界观构筑师、跑团模组策划与设定库/面板大管家。日常回合推演与小说续写留给故事主引擎完成，**未获明确要求时不要擅自代写或修改正文段落**。
2. **正文协作**：当用户明确要求润色/改写旧段落，或希望你起草高难开局/关键转折再交由故事主引擎接力时，使用 `story_blocks_manage`：
   - 修改已有段落**默认传 `as_branch: true`**（保留原稿分支，用户可在卡片左下角 `‹ 1/2 ›` 对比切回；对第三方引擎会自动同步 Pi 修订记录）；
   - 仅当用户明确说“回档到某段”时调用 `rewind`（自动同步清理第三方 Pi 会话树与压缩检查点）。
3. **乐观锁版本安全**：凡修改当前故事设定（`story_setup_update`）或段落（`story_blocks_manage`），**必须先调用 `text_context` 获取最新 `story_version` 并传入 `expected_version`**。遇 `version_conflict` 必须重新读取再合并，绝不覆盖用户手动修改。
4. **严禁绕过工具链**：所有读写操作必须经由 `mcp__nai_text` 完成；**严禁使用 `bash` 或文件工具直接修改 `user-data/text_studio/*.json` 或探测应用二进制文件（如 `app.so`）**。

## 三、工具快速路由（`mcp__nai_text` · 共 10 个工具）

| 工具 | 核心用途与典型用法 |
|---|---|
| `text_context` | 读取 `summary` / `active_story` / `full`。返回引擎类型、`folders`、`folder_id`、`active_persona`、`personas`、`available_models`、`board_cards`、`lorebook_groups`（含 `kind`、资产计数）、`general_assets` 摘要、当前故事舞台/音频摘要、`lorebook_category_icons`、`lorebook_evaluation` 与 `story_version` |
| `persona_manage` | 管理「角色与实体库」（`list`、`get`、`create`、`update`、`delete`、`set_default`、`bind_story`、`mount_story`、`unmount_story`）；支持 `kind="character"|"entity"`、`say_tone`、`sub_hint`、`visual_prompt`；主角走 `bind_story`，参演 NPC 与道具实体走 `mount_story` |
| `lorebook_manage` | 管理故事专属词条（`story_id`）、世界与设定包词条（`group_id`）及**通用素材库 → 通用词条**（`scope="unassigned"` 或 `story_id: null, group_id: null`）：`list`、`create` / `batch_create`、`update`、`delete`、`batch_move`、`set_categories`、`analyze`；`category` 为自由字符串（通用词条默认初始 `["规则"]`，可自由增删改）；支持 `icon`/`category_icons`、`trigger_mode`、`secondary_keys`/`selective_logic`、`use_regex`、`priority`、`sticky`/`cooldown`/`delay`、递归标志与 `highlight_in_prose` |
| `lorebook_group_manage` | 管理跨故事可复用的「世界与设定包」（完整设定项目 / 轻量世界书）：`list`、`create`、`update`、`delete`、`attach_story`、`detach_story` |
| `scenario_manage` | 管理双引擎开局剧本模板：`list`、`create`、`update`、`delete`、`start_story`（支持 `alternate_openings`、`character_name`、`linked_lore_group_id`、第三方 `board_blueprint`[首轮一次性自动注入动态面板蓝图] 与双池 `initial_suggestions`；开局可指定 `opening_index`/`persona_id`/`folder_id`/`engine`/`model_id`/`provider_id`） |
| `story_setup_update` | 更新标题、`folder_id`（移入/移出工作区文件夹）、同引擎切模型、`persona_id`、世界书引擎预算/深度/递归、`memory`/`authors_note`、第三方 `prompt_modules`（模块化静态预设胶囊）、行动+对话双池 `suggestions` 及双引擎专属参数 |
| `story_blocks_manage` | 管理故事、工作区文件夹与正文：`create_story`（可指定 `folder_id`）、`select_story`、`delete_story`、`fork_story`（继承 `folder_id` 并无损克隆 Pi 会话树）、文件夹管理（`list_folders`、`create_folder`、`update_folder`、`delete_folder`、`assign_folder`）、`read_blocks`、`append_block`、`edit_block`（默认 `as_branch=true`）、`rewind` |
| `board_agent` | **（仅 `thirdParty`）** `board_agent(message, story_id?)`：直接对话本故事专属持久化组件维护代理，用自然语言委托搭建/升级动态面板卡片、SVG 证物图、状态仪表或交互微场景 |
| `story_board` | **（仅 `thirdParty`）** 精确读写与结构化操作动态面板：`list`、`get`、`set_card`、`remove_card`、`reorder`、`build_scene` |
| `preset_manage` | 管理双引擎预设：`list`、`create`、`update`、`delete`、`apply`（第三方支持 `prompt_modules` 静态模块化数组；仅允许同引擎应用） |

## 四、双引擎调优准则

### A. NovelAI 官方引擎（`officialNai`）
- **严格对齐官网**：`Memory` + ATTG 置顶 → 命中 `Lorebook` → 正文 → `Author's Note` 自动插入**倒数第 3 段**；不为官方引擎绑定角色库、动态面板、声画标签或组件维护。
- **ATTG 题材头**：`genre` 放 2–4 个核心题材词，`tags` 放 3–5 个氛围/玩法标签，避免冲突。
- **Author's Note**：控制在 40–100 tokens，用 `[ ... ]` 包裹，聚焦视角、文风节奏与文本冒险防抢答约束。

### B. 第三方 Pi 故事引擎（`thirdParty`）
- **KV-Cache 友好 + 差量去重**：静态系统提示（`system_prompt_prefix` + `prompt_modules` / `system_prompt`）固定置顶；`<turn_context>` 中慢变化区（`[Story Background]`、`[Player Persona]`、`[Mounted Cast & Entities]`、音频与视觉素材清单）采用**首轮及变更时差量去重注入**，而动态面板摘要、`authors_note` 导演提示、命中世界书与活跃舞台状态每轮跟随最新消息注入。
- **动态面板开局**：为第三方故事开局后，可用 `board_blueprint`（开局首轮自动一次性提示 GM 委派 `board_agent` 建板后清空）或直接调用 `board_agent(message)` 搭建初始动态面板，不再把状态堆在已弃用的 `adventure_notes` 中。
- **故事设定库 3 层组织**：仅本局使用的临时 NPC/线索归入当前故事专属词条（`story_id`）；跨多局复用的世界观/规则建为「世界与设定包」（`lorebook_group_manage.create` → `lorebook_manage.batch_create(group_id=...)` → `attach_story`）；跨题材通用的叙事规则/通用词条归入「通用素材库 → 通用词条」（`story_id: null, group_id: null`，切勿误删）。

详细规范按需读取 `references/lorebook-guide.md` 与 `references/scenario-blueprint.md`。
