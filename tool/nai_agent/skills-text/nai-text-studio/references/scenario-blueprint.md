# 可玩开局剧本（Scenario）与双引擎开局蓝图

## 1. 动手前先对齐双引擎与模型
1. 先调用 `text_context(scope='summary')` 查看 `available_models`、角色与实体库及现有世界与设定包；
2. 若用户未说明引擎，用 `ask_user` 一次确认：
   - **故事引擎**：`officialNai`（NovelAI 官方引擎：Xialong v1 / GLM-4.6）或 `thirdParty`（第三方 Pi 故事引擎 + 动态面板 2.0 + 声画舞台）；
   - **题材、基调、主角定位与世界观是否建为独立「世界与设定包」**。
3. 记住引擎在开局时即锁定，调用 `scenario_manage(start_story)` 或 `story_blocks_manage(create_story)` 时必须显式传入 `engine` 及匹配的 `model_id` / `provider_id`。

## 2. 文本冒险开局黄金四要素
1. **即时感官现场**：开场白（120–240 字）直接把玩家丢进正在发生的具体瞬间，不要用大段百科旁白开篇。**双引擎通用或官方 NAI 开场白严禁夹带 `<say>`/`<amb/>`/`<cue/>` 等第三方剧场 XML 标签**；仅在纯 `thirdParty` 剧本中按需使用。
2. **明确钩子与未解冲突**：结尾停在一个需要玩家立刻做出抉择的异象、声音或人物对峙上。
3. **开场白预埋关键词**：在开场白与设定摘要中自然嵌入 2–3 个核心世界书的触发关键词，确保首回合即命中核心设定。
4. **按引擎落地初始状态**：
   - **`officialNai` 引擎（严格对齐官网）**：填好 ATTG（`genre`/`tags`）、`memory`、`authors_note` 与原生世界书词条；官方引擎不使用角色库、动态面板、组件维护、模块化静态预设或 AI 快捷建议。
   - **`thirdParty` 引擎**：剧本的 `board_blueprint` 会在开局首回合由系统**一次性自动注入**给 GM 委派 `board_agent` 搭建动态面板并在首轮后自动清空（不会污染后续每轮 `authors_note`）；也可在开局后直接调用 `board_agent(message)` 预建首屏面板。同时用 `persona_manage` 绑定主角（`bind_story`）与常驻配角/道具实体（`mount_story`），把背景与导演意图写入 `memory` / `authors_note`，按需写入 `prompt_modules` 与双池 `suggestions`。

## 3. 一套完整模组的标准交付流程
1. **决定世界与设定包及文件夹归属**：若用户打算反复开新局，用 `lorebook_group_manage(create)` 建设定包并按自由分类/图标写入 4–6 条核心世界书；跨题材通用规则放入「通用素材库 → 通用词条」；同系列故事可用 `story_blocks_manage(create_folder)` 建专属工作区文件夹并在开局时传 `folder_id`；
2. **保存可复用剧本模板**：用 `scenario_manage(create)` 写入完整自定义剧本（含开场白、`memory`、`authors_note`、官方用 `genre`/`tags`、第三方用 `board_blueprint` 与双池 `initial_suggestions`）；
3. **按确认引擎启动或交付**：
   - 若用户要求直接开局：调用 `scenario_manage(start_story, engine=..., model_id=..., provider_id=..., folder_id=...)` → 绑定专属词条或 `lorebook_group_manage(attach_story)` → 若为 `thirdParty` 可选择立即调用 `board_agent(message)` 预建动态面板（或留给首轮 `board_blueprint` 自动建板）；
   - 若用户只想先存模组：简短汇报已建好的剧本与词条清单，询问是否立即以指定引擎开局。
