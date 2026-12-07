# W.O.F NAI Studio · Text Agent（文本工坊独立 Agent）架构设计

> 状态：设计定稿（待分期实施） · 基线版本：`2.9.0+174`

## 1. 产品定位与能力边界

- **核心角色**：文本工坊专属的 **世界观构筑师、跑团模组策划与本地故事协作管家**。
- **与生图 Agent 的关系**：完全隔离（独立数据目录、独立会话与工作区、独立 Pi 宿主进程、独立工具命名空间 `mcp__nai_text`、独立内置 Skill 与 System Prompt、独立记住默认模型），但**共享 Studio 已配置的模型供应商、API Key 与 ChatGPT 订阅**，无需重复配置凭据。
- **正文协作原则（默认克制、能力开放）**：
  - 默认原则（写在 System Prompt 与内置 Skill）：不擅自替代 NovelAI 文本模型（`xialong-v1` / `glm-4-6`）接管常规连载或跑团回合推演，优先做好世界观、世界书、可玩剧本、记忆/注释/便签与采样预设。
  - 开放能力（本地数据不做死锁）：当用户明确要求修改旧段落、润色某段文本、重写某段开局，或让强推理 LLM 写一段复杂转折/开篇再交由 NAI 模型接力续写时，Text Agent 具备完整的故事段落读写与分支创建能力，且默认支持 **无损分支写入（`as_branch: true`）** 与 **乐观版本校验（`expected_version`）**，随时可在界面通过 `‹ 1/2 ›` 对比或回退。

---

## 2. 六层完全隔离架构

| 维度 | 图像 Agent（保持现状，零改动） | 文本 Agent（新增独立实例） |
|---|---|---|
| 数据根目录 | `<runtime>/agent-data/` | `<runtime>/text-agent-data/`（同步纳入升级保护根列表） |
| 模型凭据与默认模型 | 读全局供应商/ChatGPT；在 `agent-data/settings.json` 记图像默认模型 | 读同一套全局供应商/ChatGPT；在 `text-agent-data/settings.json` 独立记文本默认模型 |
| Pi 宿主配置 | `agentProfile: 'image'`（默认） | `agentProfile: 'text'` |
| 直接入口工具 | `read`, `write`, `edit`, `bash`, `studio_context`, `ask_user`, `codemode` | `read`, `write`, `edit`, `bash`, `text_context`, `ask_user`, `codemode` |
| MCP 业务命名空间 | `mcp__nai_studio`（22 个生图/图库/画风工具） | `mcp__nai_text`（6 个高内聚文本工坊工具，零生图工具可见） |
| 内置 Skill 目录 | `tool/nai_agent/skills/`（`nai-studio`, `nai-prompt`） | `tool/nai_agent/skills-text/`（`nai-text-studio`） |
| 停靠宿主与入口 | 生图页右侧 `NaiAgentGenerationHost` | 文本工作区最右侧 `TextAgentDockHost`（宽屏共存，窄屏自动折叠故事左栏） |

---

## 3. 文本 Agent 专用工具契约（`mcp__nai_text`）

所有工具执行直接读写 `textStudioControllerProvider`（实时驱动 UI 并走 `TextStudioStorageService` 原子持久化），写入前必须核对最新 `version`（来自 `text_context`）：

1. **`text_context`（直接入口，只读）**
   - `scope`: `'summary' | 'active_story' | 'full'`
   - 返回：当前活跃故事元数据（`story_id`, `version`, `mode`, `title`, `genre`, `tags`, `memory`, `authors_note`, `adventure_notes`, `params`, `suggestions`）、上下文 Token 拆解与预算、当前命中的世界书清单、全部故事简要目录、全部自定义预设与剧本摘要；`active_story` / `full` 支持分页读取正文段落（`block_offset`, `block_limit`）并返回每段的 `block_id`、来源、分支数与当前分支文本。
2. **`lorebook_manage`（世界书全生命周期）**
   - `action`: `'list' | 'read' | 'create' | 'batch_create' | 'update' | 'toggle' | 'delete' | 'analyze'`
   - `batch_create` 支持一次原子写入多条联动世界书（如一套完整模组的 6–10 条角色/地点/道具词条）；
   - `analyze` 对照当前故事正文与便签，返回命中清单、未触发词条、关键词重叠提醒及单条 Token 体积报告。
3. **`scenario_manage`（可玩开局剧本管理）**
   - `action`: `'list' | 'read' | 'create' | 'update' | 'delete' | 'start_story'`
   - 支持一键生成带完整设定（模式、标题、简介、题材/标签、长期记忆、作者注释、开场白、初始位置/状态/物品、开局短方向建议）的自定义剧本，并可在用户要求时直接以该剧本创建并切换到新故事（`start_story`）。
4. **`story_setup_update`（当前故事幕后设定维护）**
   - 需要 `story_id` + `expected_version`（防覆盖用户刚在右侧检查器手改的内容）；
   - 可局部 Patch：`title`、`mode`、`genre`、`tags`、`memory`、`authors_note`、`adventure_notes`（支持全量替换或增量增删状态/随身物品）、`suggestions`（可替当前局面定制 3 条 CRPG 双层短方向建议）。
5. **`story_blocks_manage`（本地故事与正文段落协作）**
   - `action`: `'create_story' | 'select_story' | 'read_blocks' | 'append_block' | 'edit_block' | 'add_branch' | 'rewind'`
   - `append_block`：向故事末尾追加新段落（如由强推理模型起草高难开局、关键过场或剧情转折，写完后用户直接用 NAI `xialong-v1` 无缝续写）；
   - `edit_block` / `add_branch`：修改已有段落时支持 `as_branch: true`（在原段落上创建新分支保留旧文本，界面可直接 `‹ 1/2 ›` 切换），必须校验 `expected_version`；
   - `rewind`：回档至指定 `block_id`，仅在用户明确要求时执行。
6. **`preset_manage`（采样预设管理）**
   - `action`: `'list' | 'create' | 'update' | 'delete' | 'apply'`
   - 支持按题材创建自定义采样预设（Temperature / Top P / Repetition Penalty / Max Tokens / System 提示词），并可直接应用到当前故事。
7. **`ask_user`（直接入口，复用现有问答卡）**
   - 策划模组或世界观前向用户抛出 1–3 个轻量多选题对齐风格、基调与偏好。

---

## 4. 内置 Skill（`tool/nai_agent/skills-text/nai-text-studio/SKILL.md`）

- 明确职责边界与协作礼仪：
  - 默认以「世界观构筑师 / 模组策划 / 设定管家」身份协作，不擅自替 NAI 主模型接管常规回合续写；
  - 仅在用户明确要求改写旧段落、润色正文或代写某段交由 NAI 接力时，才调用 `story_blocks_manage`，修改旧段优先使用 `as_branch: true` 保护原稿。
- Xialong v1 / GLM-4.6 实战方法论：
  - ATTG（Genre / Tags）精简写法与标签组合；
  - Author's Note（倒数第 3 段注入）文风与防抢答约束写法；
  - Lorebook 词条高密度写作规范（单条建议 80–220 tokens、避免泛化高频词误触发、中英文别名关键词设计）；
  - 文本冒险可玩剧本结构清单（开局冲突钩子 + 初始位置/状态/物品 + 3 条 CRPG 短方向建议 + 3–6 条核心世界书）。

---

## 5. 分期施工计划

### Phase 1 · 底座隔离与文本工具链
- **Node 侧 (`tool/nai_agent/`)**：
  - 新增 `lib/text-tools.mjs`（定义 6 个文本工具的 TypeBox Schema）；
  - `lib/skills.mjs` 导出 `builtinTextSkillsDirectory`（指向 `skills-text/`）；
  - `lib/session.mjs` 支持 `config.agentProfile === 'text'` 切换 `textTools`、`mcp__nai_text`、`builtinTextSkillsDirectory` 与文本版 `toolMap`（图像默认路径零变更）；
  - 补充 `tool/nai_agent/test/text-profile.test.mjs` 验证 `text` profile 绝不暴露生图工具、正确加载 `skills-text/`。
- **Dart 侧 (`lib/core/nai_agent/` & `lib/presentation/providers/nai_agent/`)**：
  - `AppBundlePaths.textAgentDataDirectory`（`<runtime>/text-agent-data`）；
  - `AgentWorkspaceStore` 支持注入 `defaultSystemPromptBuilder` 与 `builtinSkillNames`；
  - 新增 `lib/core/nai_agent/text_tool_catalog.dart` 与 `lib/presentation/providers/nai_agent/nai_text_agent_tools.dart`（完整实现 6 个工具 + 乐观锁版本校验）；
  - 新增 `lib/presentation/providers/nai_agent/nai_text_agent_provider.dart`（独立的 store、preferences、questions、windowController、clientFactory、controller）。
  - 补充 Dart 单元测试覆盖全部 6 个工具及版本冲突保护。

### Phase 2 · 内置文本策划 Skill 与 System Prompt
- 编写 `tool/nai_agent/skills-text/nai-text-studio/SKILL.md` 及参考文档（`lorebook-guide.md`、`scenario-blueprint.md`）；
- 编写中/英文文本 Agent 默认 System Prompt；
- 校验 `list-skills.mjs` 与 `manage-resources.mjs` 对自定义 `builtinDirectory` 的兼容。

### Phase 3 · 文本工作区 UI 停靠与端到端交付
- 将 `AgentWiring` / `NaiAgentDock` 参数化（支持绑定图像或文本 Agent Provider 组，一套 UI 双域复用），按 profile 切换欢迎语与文本工坊快捷起手卡片；
- 在 `TextStudioView` 顶栏右侧增加专属 **Text Agent** 开关按钮，在最右侧挂载 `TextAgentDockHost`（拖拽改宽 + 窄屏自动折叠本地故事左栏保持正文舒适阅读宽度）；
- 更新升级打包脚本，将 `text-agent-data/` 加入用户数据保护根列表；
- 完成全量测试、Flutter 实绘截图核验与桌面打包交付。
