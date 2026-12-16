# 写作

用 `studio_workbench` 传 `{"section":"writing"}`，查工作区与当前作品 `selection`。已选中目标时直接读稿。需要切换作品时，`open` 指定 `page: text.writing`、`project_id` 和 `active_book`。在另一工作区找书时，先只传工作区 ID 打开，再从返回的 `books` 选择。空字符串表示整个工作区。

## 从零开始

按授权把以下对象交给 `studio_workbench`。每次创建会选中新内容，后续以返回的标识为准。

- 新建托管工作区 `{"action":"create","kind":"writing","name":"灯塔"}`
- 在当前工作区建书 `{"action":"create","kind":"book","project_id":"上一步的 ID","name":"夜航"}`

## 读写

每个 `novel_*` 调用都带当前 `project_id` 和 `active_book`。先读 `novel_status`，用 `novel_toc` 或 `novel_search` 定位文件。只按需读取正文。`novel_read_lines` 返回的 `version` 仅用于同一文件的 `novel_edit_lines`。

`novel_write_file` 只新建文件，路径相对工作区。尊重当前写入与审稿模式，待审改动要说明尚未落盘。检查和导出先查对应参数。用户切换工作区后，重新读取选择，避免把上一部作品的修改带到新书。
