---
name: nai-text-studio
description: Manage stories, opening scenarios, lore, characters, boards, presets and local prose in W.O.F Text Studio via mcp__nai_text.
---

# 文字工作区

直接调用 `text_context` 查看目标故事、引擎、版本和可用模型，指定故事时传 `story_id`。需要确认引擎或偏好时直接调用 `ask_user`。二者均不在业务命名空间内。
下列业务工具默认通过 codemode 调用 `mcp__nai_text`，按需查阅具体参数。不要用命令或文件工具改写 `user-data/text_studio/*.json`，也不要探测应用二进制。

## 开局与引擎

创建故事或从剧本开局时按用户选择传 `engine`，从 `available_models` 取 `model_id` 和可用的 `provider_id`。创建后只可在同引擎内换模型，改用另一引擎需另开故事。预设也须匹配引擎。

- `officialNai` 支持 ATTG（`genre`、`tags`）、`memory`、`authors_note`、原生世界书、停词与采样预设。保持题材词和作者注记简短，聚焦视角、节奏和玩家自主权。不要添加角色库、面板、演出标签、模块或 AI 行动建议。
- `thirdParty` 支持背景设定、导演提示、角色与实体、面板、声画舞台、行动与对话建议（各最多 4 条）、幕后沟通、思考与自动压缩。模块化预设用 `prompt_modules`。ATTG 和官方采样预设仅供官方引擎。演出、检定和玩家交互盒由故事 GM 执行。

## 故事与正文

日常回合与续写交给故事引擎。只按明确要求起草或改写正文，修改已有段落优先 `as_branch=true` 保留原稿。仅在用户明确要求回档时执行 `rewind`。
`story_setup_update` 和 `story_blocks_manage` 的 `append_block`、`edit_block`、`add_branch`、`rewind` 必须传 `expected_version`，取自最新 `text_context` 的 `active_story.story_version`。`delete_story` 可选，其余操作不传。冲突后重读并合并用户修改。

## 业务工具

| 工具 | 适用范围 |
|---|---|
| `persona_manage` | 管理角色与实体。`bind_story` 绑定主角，`mount_story` 挂载参演角色或道具。 |
| `lorebook_manage` | 管理词条、触发、分类与图标。`story_id` 指定本局，`group_id` 指定设定包。两者为 null 的是通用词条，用 `scope="unassigned"` 查找，勿当作遗留数据删除。 |
| `lorebook_group_manage` | 管理完整设定项目或轻量世界书，用 `attach_story`、`detach_story` 跨故事挂载和卸载。 |
| `scenario_manage` | 维护剧本与备选开场。`start_story` 开局，第三方可用 `board_blueprint` 交给 GM 首轮建板。 |
| `story_setup_update` | 调整故事属性、模型、角色、记忆、世界书预算或引擎参数。 |
| `story_blocks_manage` | 管理故事、文件夹和正文。`create_story` 创建，`fork_story` 分叉，`assign_folder` 归档。 |
| `board_agent` | 委派第三方面板、排序、SVG 或交互场景。指定场景时另传 `scene`，含 `id` 和 `action`（`create` 或 `edit`）。`pinned` 控制是否纳入上下文。 |
| `story_board` | 精确读写和排序第三方原生卡片，`patch_state` 热更新已有场景状态。 |
| `preset_manage` | 管理或应用同引擎预设。 |

按需查阅 `references/lorebook-guide.md` 和 `references/scenario-blueprint.md`。
