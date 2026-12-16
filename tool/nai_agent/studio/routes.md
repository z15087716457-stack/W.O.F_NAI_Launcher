# 路由地图

用 `studio_workbench` 获取实时状态。无参数时只返回当前导航位置 `page`、可打开的页面 `pages` 和可查询的分区。按任务选择一个分区，也可以直接查询它。

- `{"section":"writing"}` 返回写作工作区列表 `writing` 和当前作品范围 `selection`。
- `{"section":"games"}` 返回工坊草案 `games`，含项目 ID、修订号和可玩状态。
- `{"section":"library"}` 返回书架和游戏库中的成品目录。

| 用户意图 | 入口 | 下一页 |
| --- | --- | --- |
| 读稿、改稿、写新书 | `text.writing` | [写作](writing.md) |
| 制作游戏、标准 RP、设计面板、试跑分支 | `text.workshop` | [游戏工坊](game.md) |
| 提示词、画面参考、提示词卡 | `image.generation` | [生图](image.md) |
| 看书架、游戏库 | `text.novels`、`text.stories` | 打开相应页面 |
| 角色与实体、资源库、文字统计 | `text.characters`、`text.lorebook`、`text.statistics` | 打开相应页面 |
| 画风探索、本地图库、在线图库 | `image.styleExplore`、`image.localGallery`、`image.onlineGallery` | [工具地图](tools.md) |
| 积木、画风参考、精准参考、词条 | `image.promptBlocks`、`image.vibeLibrary`、`image.preciseRef`、`image.tagWiki` | [工具地图](tools.md) |
| 生图统计、设置 | `image.statistics`、`image.settings` | 打开相应页面 |

## 需要切换时

页面可达与允许写入是两件事。仅在任务需要时打开页面。工坊支持后台改指定草案，写作需要匹配当前工作区和作品。`studio_workbench` 示例参数如下。

- 打开游戏库 `{"action":"open","page":"text.stories"}`
- 打开某个游戏草案 `{"action":"open","page":"text.workshop","project_id":"查询得到的 ID"}`
- 切到整片写作工作区 `{"action":"open","page":"text.writing","project_id":"查询得到的 ID","active_book":""}`

`busy` 表示当前有编辑或运行任务，保留现场。`target_changed` 表示选择已变化，重查并确认授权范围。`conflict` 时重读最新内容与版本。只读或拒绝时停止相应操作。

## 跨区示例

把指定章节改编成游戏时，先读该章节，再在同一会话里新建游戏草案、检查并试跑分支。需要美术时按授权提需求，准备画面提示词。用户完成生成、选定图片后，再按明确的素材标识接回游戏。未要求切换界面时保持当前页面。
