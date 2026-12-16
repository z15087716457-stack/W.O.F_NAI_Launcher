# 游戏工坊

用 `studio_workbench` 传 `{"section":"games"}` 查草案。没有项目且用户要做新游戏时，直接传 `{"action":"create","kind":"game","name":"灯塔来信"}`。返回 `project_id`，在本次制作的每个 `game_*` 调用中沿用。无需用户提前建空白项目。

1. 用 `game_read` 读概览和协作偏好。遵守不剧透设置，按需读取 `section: guide`、`changes` 或 `design` 下某个 `path` 的内容。
   概览的 `projectFiles` 是工坊文件树对应的本地目录。仅在获得授权时用宿主文件工具读写其中的资料。`documents` 保留导入时的原件，编辑后的内容以项目文件为准。不要访问会话、隐藏目录和内部配置。
2. 根据玩法选择所需内容。标准 RP 可从世界设定起步。固定分支使用场景和选择，自定义玩法可设计程序、制作端编辑页、玩家界面和侧栏。具体结构以当前游戏的 `guide` 为准。
3. `game_edit` 传最新 `revision`、简短 `reason` 和有序 `ops`。合并作者已做的修改。`game_art` 用于发出带尺寸、用途和备注的美术需求。写后更新修订号。
4. `game_check` 检查可玩性。用 `game_trial` 的 `dry` 模式和不同 `steps` 试跑关键路线。分别报告实际到达的节点和未验证部分。不会自动发布、修改玩家存档或调用其他模型。

希望用户看到草案时，才用 `studio_workbench` 传 `{"action":"open","page":"text.workshop","project_id":"本次草案 ID"}`。配图另读[生图](image.md)。
