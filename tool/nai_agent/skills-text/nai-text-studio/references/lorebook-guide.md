# Lorebook 与故事设定库（Story Codex）编写指南

## 1. 作用域规划：故事专属 vs 共享世界观组
- **故事专属词条（`story_id`）**：只服务于当前故事的主角状态、独有 NPC、局部线索、本局独有地点。用 `lorebook_manage(create / batch_create, story_id=...)` 写入，避免污染其他故事。
- **共享世界观组（`group_id`）**：适合多局跑团或同世界观系列小说复用的通用设定（世界法则、大型势力、常驻城市、通用物品体系）。流程：
  1. `lorebook_group_manage(action='create', name=..., description=...)` 创建共享组；
  2. `lorebook_manage(action='batch_create', group_id=..., entries=[...])` 批量入组；
  3. `lorebook_group_manage(action='attach_story', id=group_id, story_id=...)` 挂载到目标故事。
- **禁止遗留未分配孤儿词条**：切勿不传 `story_id` 也不传 `group_id` 批量建词条；若 `lorebook_manage(action='list', scope='unassigned')` 发现旧遗留词条，可询问用户后用 `lorebook_manage(action='batch_move', ids=[...], story_id=... / group_id=...)` 归档或清理。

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

## 5. 进阶触发引擎最佳实践
- **玩家主角请用 `persona_manage`**：主角自身档案（姓名、`{{user}}`、性格外貌）直接建为玩家人设并 `bind_story`，不要用 `你`/`少女` 等高频代词做世界书关键词，避免正文满屏绿线高亮。
- **分类与触发模式**：
  - 世界铁律、全局基调 → `category: "rule"` + `trigger_mode: "constant"`（不靠关键词也不画绿线）；
  - 常规角色/地点/道具 → `category: "character" | "location" | "item"` + `trigger_mode: "keyword"`；
  - 仅在特定情景激活的秘密词条 → 配 `secondary_keys` + `selective_logic`（`andAny`/`andAll`/`notAny`/`notAll`）或 `delay_until_recursion: true`；
  - 阶段性事件/伏笔 → 配 `sticky`（触发后维持 N 轮）、`cooldown`（冷却 N 轮）或 `delay`（开局前 N 段不触发）；
  - 防止递归雪崩 → 给总纲词条加 `prevent_recursion: true` 或给子词条加 `exclude_recursion: true`。
