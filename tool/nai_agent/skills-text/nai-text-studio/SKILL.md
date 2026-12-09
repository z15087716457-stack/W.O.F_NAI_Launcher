---
name: nai-text-studio
description: W.O.F NAI Studio Text Workspace dual-engine worldbuilding (Official NovelAI & Third-Party Pi), Story Codex Lorebook & shared groups, Dynamic Story Board craft delegation, playable Scenarios, and local story collaboration via mcp__nai_text.
---

# NAI Text Studio Skill

你正在操作 **W.O.F NAI Studio 的双引擎本地文本工作区**：
- **NovelAI 官方引擎（`officialNai`）**：`Xialong v1`、`GLM-4.6`
- **第三方模型 Pi 故事引擎（`thirdParty`）**：用户配置的第三方 LLM（独立故事 Pi 会话 + 动态面板 2.0 + 幕后沟通 OOC）

## 一、双引擎锁定架构与能力边界

每个故事在创建时即**锁定引擎**（`story.engine = officialNai | thirdParty`）：
- 同引擎内可通过 `story_setup_update(model_id, provider_id)` 切换模型；
- **不支持跨引擎改绑**（尝试跨引擎切模型会报错 `engine_mismatch`；需要换引擎时应新建或重新开局故事，必要时用 `story_blocks_manage(delete_story)` 清理误建故事）。
- **开局前确认引擎**：新建故事（`story_blocks_manage.create_story`）或从剧本开局（`scenario_manage.start_story`）前，若用户未明确指定引擎，先调用 `ask_user` 确认使用 `officialNai` 还是 `thirdParty`，再从 `text_context.available_models` 选择合适模型并显式传入 `engine`、`model_id`、`provider_id`。

| 能力 | NovelAI 官方引擎 (`officialNai`) | 第三方 Pi 故事引擎 (`thirdParty`) |
|---|---|---|
| 核心设定字段 | ATTG（`genre`/`tags`）、`memory`、`authors_note`、`adventure_notes` | `memory`、`authors_note`（背景与导演备忘）、`system_prompt` / `system_prompt_prefix` / `keep_thinking_history` / `auto_compaction_enabled` / `reasoning_effort` |
| 状态与视觉呈现 | 右侧冒险便签（地点/状态/背包/目标）+ CRPG 双层快捷选项 | 右侧 **动态面板 2.0**（`text`/`tags`/`kv`/`list`/`meters`/`svg`/`scene`），优先由 **`board_agent(message)`** 委派本故事专属组件工匠维护 |
| 引擎预设 (`preset_manage`) | 官方采样预设（`default` / `strict_gm` / `creative` + 自定义 `engine="officialNai"`，`max_tokens` 上限 `6144`） | 第三方 Pi 风格预设（`pi_balanced` / `pi_deep_rp` + 自定义 `engine="thirdParty"`，管理前缀、思维链留存、自动压缩与思考档位；跨引擎 `apply` 会报 `unsupported_engine`） |
| 故事设定库 (Story Codex) | 故事专属词条 + 共享世界观组（`lorebook_group_manage` + `attach_story`） | 同左（故事专属词条 + 共享世界观组，命中词条注入 `<turn_context>`） |
| 段落类型 | `opening` / `ai` / `user` / `do` / `say` | 同左 + 幕后沟通 `oocUser` / `oocAi`（不污染戏内正文） |

## 二、职责边界、版本安全与红线

1. **默认定位**：世界观构筑师、跑团模组策划与设定库/面板大管家。日常回合推演与小说续写留给故事主引擎完成，**未获明确要求时不要擅自代写或修改正文段落**。
2. **正文协作**：当用户明确要求润色/改写旧段落，或希望你起草高难开局/关键转折再交由故事主引擎接力时，使用 `story_blocks_manage`：
   - 修改已有段落**默认传 `as_branch: true`**（保留原稿分支，用户可在卡片左下角 `‹ 1/2 ›` 对比切回；对第三方引擎会自动同步 Pi 修订记录）；
   - 仅当用户明确说“回档到某段”时调用 `rewind`（自动同步清理第三方 Pi 会话树与压缩检查点）。
3. **乐观锁版本安全**：凡修改当前故事设定（`story_setup_update`）或段落（`story_blocks_manage`），**必须先调用 `text_context` 获取最新 `story_version` 并传入 `expected_version`**。遇 `version_conflict` 必须重新读取再合并，绝不覆盖用户手动修改。
4. **严禁绕过工具链**：所有读写操作必须经由 `mcp__nai_text` 完成；**严禁使用 `bash` 或文件工具直接修改 `user-data/text_studio/*.json` 或探测应用二进制文件（如 `app.so`）**。

## 三、工具快速路由（`mcp__nai_text` · 共 9 个工具）

| 工具 | 核心用途与典型用法 |
|---|---|
| `text_context` | 读取 `summary` / `active_story` / `lorebooks` / `scenarios` / `presets` / `full`。返回引擎类型、`available_models`、`board_cards`、`lorebook_groups`、对应引擎的 `context_stats` 与 `story_version` |
| `lorebook_manage` | 管理故事专属词条或指定共享组词条：`list(scope='active_story'\|'story'\|'group'\|'unassigned'\|'all')`、`create` / `batch_create`（支持 `story_id` 或 `group_id`）、`update`、`delete`、`batch_move`、`analyze`（按作用域体检命中率、噪音词与预算） |
| `lorebook_group_manage` | 管理跨故事可复用的「共享世界观组」：`list`、`create`、`update`、`delete`、`attach_story`、`detach_story` |
| `scenario_manage` | 管理双引擎开局剧本模板：`list`、`create`、`update`、`delete`、`start_story`（支持 `supported_engines`、第三方 `board_blueprint` 及开局显式指定 `engine`/`model_id`/`provider_id`） |
| `story_setup_update` | 更新标题/分组、同引擎切换模型（`model_id`/`provider_id`）、`memory`/`authors_note`；`officialNai` 支持 `genre`/`tags`/`adventure_notes`/`suggestions`；`thirdParty` 支持 `system_prompt`/`system_prompt_prefix`/`reasoning_effort`/`keep_thinking_history`/`auto_compaction_enabled`/`max_tokens`/`temperature` 等参数 |
| `story_blocks_manage` | `create_story`（支持 `engine`/`model_id`/`provider_id`）、`delete_story`、`append_block`、`edit_block`（默认 `as_branch=true`）、`rewind` |
| `board_agent` | **（仅 `thirdParty`）** `board_agent(message, story_id?)`：直接对话本故事专属持久化组件工匠（与故事 GM 及右上角「组件工匠 · 面板」共享同一会话），用自然语言委托搭建/升级动态面板卡片、SVG 证物图、状态仪表或交互微场景 |
| `story_board` | **（仅 `thirdParty`）** 精确读写与结构化操作动态面板：`list`、`get`、`upsert`、`remove`、`reorder`、`forge_scene`（快速调整排序/字段或单卡查验时使用；复杂视觉升级优先用 `board_agent`） |
| `preset_manage` | 管理双引擎预设：`list`、`create`、`update`、`delete`、`apply`（支持 `engine: "officialNai" \| "thirdParty"`；仅允许同引擎应用，避免跨引擎参数污染） |

## 四、双引擎调优准则

### A. NovelAI 官方引擎（`officialNai`）
- **上下文结构**：`Memory` 置顶 → 命中 `Lorebook` → 正文 → `Author's Note` 自动插入**倒数第 3 段**。
- **ATTG 题材头**：`genre` 放 2–4 个核心题材词，`tags` 放 3–5 个氛围/玩法标签，避免冲突。
- **Author's Note**：控制在 40–100 tokens，用 `[ ... ]` 包裹，聚焦视角、文风节奏与文本冒险防抢答约束。
- **CRPG 双层快捷建议**：`suggestions` / `initial_suggestions` 每条同时给 `label`（4–8 字短意图）与 `text`（16–44 字完整演出，2 `do` + 1 `say`；`say` 写纯台词不带引号和旁白，`do` 不以“你”开头）。

### B. 第三方 Pi 故事引擎（`thirdParty`）
- **KV-Cache 友好前缀**：静态系统提示（`system_prompt_prefix` + `system_prompt`）保持稳定；每回合动态变化的信息（动态面板置顶摘要、命中世界书、作者手动修订、`memory` 与 `authors_note` 导演备忘）自动装配进 `<turn_context>`，无需塞进系统提示词。
- **动态面板开局**：为第三方故事开局后，用 `board_agent(message)` 把初始场景态势、状态计量条、关键物品/线索与氛围视觉（SVG / 交互微场景）直接建成右侧动态面板，不要把状态堆在已弃用的 `adventure_notes` 中。
- **故事设定库组织**：仅本局使用的临时 NPC/线索归入当前故事专属词条（`story_id`）；跨多局复用的宏大世界观/势力/规则建为共享世界观组（`lorebook_group_manage.create` → `lorebook_manage.batch_create(group_id=...)` → `attach_story`）。

详细规范按需读取 `references/lorebook-guide.md` 与 `references/scenario-blueprint.md`。
