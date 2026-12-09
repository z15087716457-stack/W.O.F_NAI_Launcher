# 可玩开局剧本（Scenario）与双引擎开局蓝图

## 1. 动手前先对齐双引擎与模型
1. 先调用 `text_context(scope='summary')` 查看 `available_models` 与现有故事设定库分组；
2. 若用户未说明引擎，用 `ask_user` 一次确认：
   - **故事引擎**：`officialNai`（NovelAI 官方引擎：Xialong v1 / GLM-4.6）或 `thirdParty`（第三方 Pi 故事引擎 + 动态面板 2.0）；
   - **题材、基调、主角定位与世界观是否建为可复用共享组**。
3. 记住引擎在开局时即锁定，调用 `scenario_manage(start_story)` 或 `story_blocks_manage(create_story)` 时必须显式传入 `engine` 及匹配的 `model_id` / `provider_id`。

## 2. 文本冒险开局黄金四要素
1. **即时感官现场**：开场白（120–240 字）直接把玩家丢进正在发生的具体瞬间，不要用大段百科旁白开篇。
2. **明确钩子与未解冲突**：结尾停在一个需要玩家立刻做出抉择的异象、声音或人物对峙上。
3. **开场白预埋关键词**：在开场白与设定摘要中自然嵌入 2–3 个核心世界书的触发关键词，确保首回合即命中核心设定。
4. **按引擎落地初始状态**：
   - **`officialNai` 引擎（严格对齐官网）**：填好 ATTG（`genre`/`tags`）、`memory`、`authors_note` 与原生世界书词条；官方引擎不使用玩家人设、动态面板、组件维护、模块化静态预设或 AI 快捷建议。
   - **`thirdParty` 引擎**：开局后立即调用 `board_agent(message)`，把初始地点/态势、角色计量条（如精力/警觉/倒计时）、随身物品与线索、以及一张贴合题材的氛围 SVG/微场景卡片交给本故事专属组件维护代理生成；同时把故事背景与核心导演意图写入 `memory` / `authors_note`，按需通过 `story_setup_update` 写入 `prompt_modules` 模块化静态预设与行动+对话双池 `suggestions`（例如 2–3 条 `do` + 2–3 条 `say` 纯台词，底栏会按模式严格分治显示）。

## 3. 一套完整模组的标准交付流程
1. **决定世界书与文件夹归属**：若用户打算反复开新局，用 `lorebook_group_manage(create)` 建共享组并按自由分类/图标写入 4–6 条核心世界书；若属同系列作品，可用 `story_blocks_manage(create_folder)` 建专属工作区文件夹（配贴合图标）并在开局时传 `folder_id`；
2. **保存可复用剧本模板**：用 `scenario_manage(create)` 写入完整自定义剧本（含开场白、`memory`、`authors_note`、官方用 `genre`/`tags`、第三方用 `board_blueprint` 与双池 `initial_suggestions`）；
3. **按确认引擎启动或交付**：
   - 若用户要求直接开局：调用 `scenario_manage(start_story, engine=..., model_id=..., provider_id=..., folder_id=...)` → 绑定专属词条或 `lorebook_group_manage(attach_story)` → 若为 `thirdParty` 则调用 `board_agent(message)` 构建首屏动态面板；
   - 若用户只想先存模组：简短汇报已建好的剧本与词条清单，询问是否立即以指定引擎开局。
