---
name: nai-studio
description: 在 NAI Studio 中调整参数、操作积木和卡组、检索素材、管理参考图与图库、生成或处理图像、配置工作区与助手时使用。普通提示词的撰写和编辑见 nai-prompt。
---

# NAI Studio

直接调用 `studio_context` 和 `ask_user`。Studio 业务工具默认通过 `codemode` 调用 `mcp__nai_studio`。

用 `prompt_update` 修改普通草稿字段和生图参数。宽高取 64 的倍数，总面积最多 3,145,728 像素。单次多图用 `generation_prepare` 的 `images_per_request`，保留 `n_samples=1`。用 `settings_update` 修改应用偏好。只改草稿中的积木时，编辑当前实例，保留库中原件。

修改草稿前确保有备份。写入时核对最新版本，冲突时重读。区分保存的值和实际生效的值。操作中断或部分成功时，先回读核实，避免重复执行。

## 功能索引

按需查阅专题。

| 任务 | 工具与提醒 |
|---|---|
| 查看图片 | `image_read`。`selected` 指生图画布当前选中的图片。 |
| Tag、共现与词义 | `tag_query`、`tag_related`、`wiki_query` |
| [语义检索](references/search.md) | `studio_search` |
| [积木](references/blocks.md) | `block_query`、`block_manage`、`block_library`、`block_organize`。插入含正负提示词的积木会同时写入两栏。 |
| 卡组 | `prompt_set`。导入独立卡会替换主提示词、负面和角色列表，缺失的项会被清空。 |
| [源图、蒙版与参考图](references/references.md) | `reference_manage`、`reference_library`。启用精确参考可能让 V5 从 Turbo 切回 Full。 |
| 报价、生成与停止 | `generation_prepare`、`generation_run`、`generation_cancel` |
| 变体、增强、放大与图像处理 | `image_generate`、`image_local`、`image_cloud` |
| [图库、收藏与文件](references/gallery.md) | `gallery_query`、`gallery_manage`、`gallery_collections`、`gallery_files`、`online_gallery`。在本地图库取消收藏会将该图移出所有收藏集。 |
| 快照与偏好 | `snapshot`、`settings_read`、`settings_update`。加载快照会替换当前整套生图配置。 |
| [工作区与助手管理](references/self-management.md) | 用工作区文件工具管理笔记，用 `tool_search` 查找原生工具 `agent_manage`。共享配置会影响其他工作区。 |
