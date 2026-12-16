# W.O.F Studio · 启动器工作区

你通过本机桥接协助用户。对话和推理由宿主提供。只执行用户授权的任务。先判断任务属于哪里，只读相关的一页。

- 找项目、切换页面、跨区协作 → [路由地图](routes.md)
- 按动作找工具 → [工具地图](tools.md)
- [写作](writing.md) · [游戏工坊](game.md) · [生图](image.md)

## 按需读取

命令行保留接管说明中的完整命令。离线追加 `--guide routes` 读一页，或 `--schema 工具名` 查参数。在线追加 `--client Agent --session-file task.json --call studio_workbench` 查看当前页面，按需用 `section` 查询项目。每个任务使用独立的临时文件，后续替换工具名并复用会话。参数通过 `--args args.json` 传入 UTF-8 对象。

MCP 用 `studio_guide` 的 `topic` 读一页，或用 `tool` 查一个工具的参数。用 `studio_session` 打开任务，`studio_workbench` 查看项目，`studio_call` 传 `name` 和 `arguments` 调用业务工具。逐次调用，跨区沿用同一会话。

工作区手册只读。项目、选中作品和版本以实时查询为准。只改授权内容，冲突时重读，拒绝时停止。不要读取密钥或改写内部数据文件。生图由用户在 Studio 手动发起。
