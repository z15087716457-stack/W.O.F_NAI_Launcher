# Lorebook 与故事设定库（Story Codex 3.1）编写指南

## 1. 三层作用域规划：故事专属 · 世界与设定包 · 通用素材库
- **故事专属词条（`story_id`）**：只服务于当前故事的临时 NPC、局部线索、本局独有事件。用 `lorebook_manage(create / batch_create, story_id=...)` 写入，避免污染其他故事。
- **世界与设定包（`group_id`）**：独立存在的世界观项目与轻量世界书（Codex 3.1 中「完整设定项目」含世界书/背景/音频/关联角色，「轻量世界书」专注纯词条，均可跨故事挂载与按故事细粒度删减）。流程：
  1. `lorebook_group_manage(action='create', name=..., description=...)` 创建设定包；
  2. `lorebook_manage(action='batch_create', group_id=..., entries=[...])` 批量写入词条；
  3. `lorebook_group_manage(action='attach_story', id=group_id, story_id=...)` 挂载到目标故事。
- **通用素材库 · 通用词条（`story_id: null, group_id: null` / `scope='unassigned'`）**：这是 Codex 3.1 正式的「通用词条」池（与通用背景、基础声库并列，按故事开关「启用通用素材库」按需引入）。**切勿将其当作旧版遗留孤儿词条清理或删除**；只有用户明确要求整理通用词条时才使用 `batch_move` 或 `set_categories(story_id: null, group_id: null, categories=[...])`。

## 2. 触发关键词（`keys`）铁律
- 每条词条设置 **2–6 个**精准关键词，兼顾全称、简称与常见称呼（例如：`["潮汐钟楼", "钟楼", "铜摆", "配重井"]`）。
- **严禁使用单字、高频通用词或纯代词**（如「人」「剑」「房间」「我们」），否则每回合无意义误触发、浪费上下文预算。
- 中英双语或外号角色可同时收录别名，避免换称呼就失灵。

## 3. 单条体积与信息密度
- 角色卡 / 地点卡：推荐 **90–180 tokens**；
- 道具卡 / 势力卡 / 世界法则：推荐 **60–130 tokens**；
- 超过 **320 tokens** 的长设定建议拆成主卡 + 子地点/关键事件卡；
- 少写空洞形容词，多写**可供剧情交互的硬细节**（外貌辨识点、性格弱点、隐秘动机、机械结构、气味声响、触发条件）。

## 4. 五类实用模板
- **角色**：姓名、年龄与核心外貌特征、说话习惯/口癖、真实动机与秘密、与主角关系。
- **地点**：空间格局、光影/气味/声音氛围、可交互机关或隐藏出口、潜在危险。
- **势力**：公开身份、暗中目标、标志信物、行事底线与敌对阵营。
- **道具**：外观材质、常规用途、隐藏特性或代价、触发异常反应的条件。
- **规则/禁忌**：生效边界、违背后果、世人对它的认知误区。

## 5. 角色与实体库、自由分类与进阶触发最佳实践
- **主角与常驻角色/实体请用 `persona_manage`（第三方引擎）**：主角自身档案（姓名、`{{user}}`、性格外貌）在「角色与实体库」建为 `kind="character"` 并 `bind_story`；常驻参演 NPC 或可上台的无线电/道具实体可建为 `character`/`entity` 并 `mount_story` 挂载进故事，不要用 `你`/`少女` 等高频代词做世界书关键词，避免正文满屏绿线高亮。
- **自由分类与三层图标体系**：
  - `category` 是**自由字符串**（设定包与故事默认预建 `角色 / 地点 / 道具 / 势力 / 规则`，通用词条默认 `["规则"]`，均可自由增删改，空串为未分类）；遇到特色题材应主动调用 `lorebook_manage(action='set_categories', categories=[...], category_icons={...})` 建立专属分类并统一配图标（如 `{"PTQ特殊异常": "anomaly", "海边地点": "torii", "记忆碎片": "hourglass"}`）；
  - 图标按「**词条专属 `icon` > 分类 `category_icons` > 默认语义映射 > `book`**」三层解析；常用叙事图标键包括 `person`、`groups`、`torii`、`city`、`castle`、`landscape`、`wave`、`clock`、`hourglass`、`key`、`sword`、`bow`、`parchment`、`compass`、`map`、`chest`、`lantern`、`cat`、`feather`、`anomaly`、`skull`、`dossier`、`magnifying_glass`、`lock`、`mask`、`bell`、`mail`、`shield`、`book`、`planet`、`rocket`、`chip`、`terminal`、`ship`、`store`、`coffee`；
  - 世界铁律、全局基调 → `category: "规则"`（或题材专属规则分类）+ `trigger_mode: "constant"`（不靠关键词也不画绿线）；
  - 常规角色/地点/道具 → 按中文/题材自由分类名 + `trigger_mode: "keyword"`；
  - 仅在特定情景激活的秘密词条 → 配 `secondary_keys` + `selective_logic`（`andAny`/`andAll`/`notAny`/`notAll`）或 `delay_until_recursion: true`；
  - 阶段性事件/伏笔 → 配 `sticky`（触发后维持 N 轮）、`cooldown`（冷却 N 轮）或 `delay`（开局前 N 段不触发）；
  - 防止递归雪崩 → 给总纲词条加 `prevent_recursion: true` 或给子词条加 `exclude_recursion: true`。
