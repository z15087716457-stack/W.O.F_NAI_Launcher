# 工具地图

先定位动作，只查所需工具的实时参数。命令行用 `--schema 工具名`，MCP 用 `studio_guide` 的 `tool`。需要完整清单时才用 `--list`。下列名称同样用于 MCP 的 `studio_call`。会话与工作区直接调用。

| 任务 | 工具 |
| --- | --- |
| 任务会话、实时项目、询问用户 | `studio_session` · `studio_workbench` · `ask_user` |
| 查写作状态、目录、检索、按行读 | `novel_status` · `novel_toc` · `novel_search` · `novel_read_lines` |
| 新建文件、改行、检查、导出 | `novel_write_file` · `novel_edit_lines` · `novel_check` · `novel_export` |
| 游戏设计、修改、撤销 | `game_read` · `game_edit` · `game_undo` |
| 游戏检查、试玩、美术需求 | `game_check` · `game_trial` · `game_art` |
| 生图技能、画布、读图、快照 | `studio_skills` · `studio_context` · `image_read` · `snapshot` |
| 草稿局部修改、提示词卡 | `prompt_update` · `prompt_set` |
| 检索、词条、关联词、百科 | `studio_search` · `tag_query` · `tag_related` · `wiki_query` |
| 草稿积木、原件、组织、参考图及库 | `block_query` · `block_manage` · `block_library` · `block_organize` · `reference_manage` · `reference_library` |
| 图库查询、管理、在线图库 | `gallery_query` · `gallery_manage` · `gallery_collections` · `gallery_files` · `online_gallery` |
| 生图设置 | `settings_read` · `settings_update` |
| 生成准备、取消、本地及云端图像处理 | `generation_prepare` · `generation_cancel` · `image_generate` · `image_local` · `image_cloud` |

生图相关工具只使用外部接口公开的动作。生成和付费操作交给用户在 Studio 内确认与发起。没有工具时说明边界，不绕过应用读写内部文件。
