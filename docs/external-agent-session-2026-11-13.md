# 外部 Agent 的 Skill、业务工具与原生会话

本批按 `.devin/mockups/external-agent-session/` 的批准样板接线，仍使用现有侧栏、工具步骤、确认卡、提示词组卡和产物页。收起提示后续改为画布底部两条工具条之间，已完成[补齐与流程优化](external-agent-canvas-notice-2026-11-13.md)。当时源码已实现、尚未安装；之后已随正式版交付，当前版本见接手说明。

## 使用方式

打开「设置 → 桥接与集成 → 外部 Agent 桥接」，保持 NAI Agent 的 Studio 业务工具组开启。Krita 可以单独关闭。外部宿主需要能在本机执行命令或启动 stdio MCP，自行提供模型和推理。复制说明不会启动服务、建立连接或携带密钥。

| 复制接管说明的入口 | 首次调用 | 项目范围 |
|---|---|---|
| 设置 → 桥接与集成 → 外部 Agent → 复制全局接管说明 | [启动器工作区](../tool/nai_agent/studio/AGENTS.md) 或 `--guide` | `--target studio` 使用独立的 W.O.F Studio 会话空间。一个任务可跨生图、写作与游戏工坊，不绑定当前生图项目。 |
| 生图页的桥接标识 | `studio_context` | `--workspace` 指定 Studio 工作区。修改前先读技能和草稿版本，实际生成由用户手动发起。 |
| 写作侧栏「打开目录」的下拉菜单 | `novel_status` | 对应写作工作区及可选的当前作品。先 `novel_read_lines`，再把同一文件的 `version` 交给 `novel_edit_lines`。`novel_write_file` 只能新建。改稿沿用当前写入与审稿规则。 |
| 游戏工坊 → 旧版工程 → 项目侧栏底部 | `game_read` | 只操作指定草案。`game_edit` 带上最新 `revision`，用 `game_check` 和 `game_trial` 验证。`game_art` 提交美术需求。没有发布、玩家存档修改、委派或盲玩模型调用。 |

当前外部游戏接口只提供 `game_*`，内置 RP 设计师的 [`rp_*` 工具](../tool/nai_agent/lib/rp-tools.mjs)未开放给外部接管。写作和游戏工坊保留说明中的完整 `--target`，它标识项目和作品范围，不能代替鉴权。切换任务时使用新的 `--session-file`。按说明中的原命令追加 `--list` 或 `--schema 工具名` 可以离线查看该项目支持的工具与参数。

### 用一个会话从小说做出游戏

1. 先读复制说明指向的 `studio/AGENTS.md`。手册从随包的只读目录加载。按需查看[路由地图](../tool/nai_agent/studio/routes.md)、[工具地图](../tool/nai_agent/studio/tools.md)或某一页业务说明。也可以在全局命令后追加 `--guide routes`、`--guide tools` 或 `--schema 工具名`，离线可用。
2. 在全局命令后加 `--client Agent --session-file task.json --call studio_workbench`。无参查询只返回导航。用 `--args args.json` 传入 UTF-8 对象，`{"section":"writing"}` 查询写作项目及当前书目，`games` 查询草案，`library` 查询成品。首次在线调用创建独立的 W.O.F Studio 工作区，历史在用户数据目录内保存。后续沿用同一任务的会话文件。
3. 要切到某部作品，调用 `studio_workbench`，传 `{"action":"open","page":"text.writing","project_id":"项目 ID","active_book":"作品名"}`。传空字符串选择整个工作区。每次 `novel_*` 调用都带上最新的 `project_id` 和 `active_book`。先用 `novel_status` 和 `novel_read_lines` 读取授权范围的内容。
4. 要新建游戏，传 `{"action":"create","kind":"game","name":"灯塔来信"}`。每次 `game_*` 调用都带上返回的 `project_id`。读取 `game_read` 的概览和 `guide`，按修订号编辑，再用 `game_check` 和 `game_trial` 验证。制作草案不抢占页面。用户希望查看时，再用 `open`、`text.workshop` 和项目 ID 打开。
5. 需要配图时，在同一会话里读取生图技能和草稿版本，按授权准备提示词或卡片。要打开画布，传 `{"action":"open","page":"image.generation"}`。生成由用户在 Studio 手动发起。

`create` 还支持 `kind: writing` 新建并选中托管的写作工作区，以及 `kind: book` 在当前工作区新建并选中作品，后者要提供对应的 `project_id`。只读模式允许清单查询，禁止新建与跳转。遇到 `target_changed` 或 `conflict` 先重新读取，遇到 `busy` 保留当前编辑，遇到拒绝就停止。原有单项会话继续按原范围执行，改用全局说明时另起任务。

### 连接方式

MCP 宿主使用 stdio 启动随应用提供的 Node 和 `external-mcp.mjs`。下例 `<应用目录>` 应替换为实际安装目录；Mac 使用应用包内相同工具目录下的 `node`，无需 `.exe`。

```json
{
  "mcpServers": {
    "nai-studio": {
      "command": "<应用目录>/tools/nai-agent/node.exe",
      "args": ["<应用目录>/tools/nai-agent/external-mcp.mjs", "--client", "Codex", "--target", "studio"]
    }
  }
}
```

开发态可用登记的 Node 24.18.0 启动源码 `tool/nai_agent/external-mcp.mjs`。全局命令保留 `--target studio`。单独生图时才使用 `--workspace <Studio工作区UUID>`，省略时采用当前生图工作区。`--discovery <FILE>` 仅用于指定本地发现文件或隔离测试。

MCP 每个逻辑任务先调 `studio_session(action=open, summary=用户请求)`，用 `action=resume` 和原 `session_id`、`workspace_id` 继续，用 `action=end` 结束连接并取消未完成操作，产物保留。命令行通过 `--session-file` 自动建立或续接会话。每个会话逐个调用，并发返回 `busy`，不会自动重放写操作。

全局 MCP 的 `tools/list` 只返回四个入口。`studio_session` 管理任务，`studio_workbench` 查询并操作项目，`studio_guide` 按 `topic` 读取手册或按 `tool` 读取当前参数定义，`studio_call` 使用 `name` 和 `arguments` 调用对应业务工具。比如 `{"name":"game_read","arguments":{"project_id":"草案 ID"}}`。Studio 仍按实际业务工具名确认、执行和记录。`resources/list` 只列随包手册，浏览手册不会连接 Studio。

涉及生图时，先调 `studio_skills` 查看已启用技能。全局 MCP 经 `studio_call` 调用它，开启指引时清单附带生图指引。再按 `key` 和可选的 `path` 读取技能及引用。单独生图的 MCP 保留原 Skill 资源，单项写作和游戏会话不附带生图指引或 Skill。

不使用 MCP 的外部 Agent 可使用同一入口的命令行模式：

```text
node external-mcp.mjs --client Codex --session-file task.json --summary "整理分镜卡" --call prompt_set --args card-arguments.json
```

`--args` 是工具参数 JSON 文件；`--session-file` 保存会话 ID，下一次同名客户端复用该会话。每次命令结束断开，记录与产物保留。文件不含发现密钥。独立客户端支持 `status/get/set/set-json`。旧报价、生成和取消命令已停用，估价通过业务工具 `generation_prepare` 查询。[桥接客户端](agent-bridge.md)

## 交互与权限

- 顶栏、会话列表和请求行明确标注外部及客户端名称；底部显示已连接／已结束，提供停止和断开。客户端名称是通过本机密钥鉴权后的自报标签，不是厂商身份认证。
- 只读查询不抢焦点。首次写入、创建卡片或需要确认时可展开侧栏；当前内部会话正在运行、输入文字或附图时保留它，显示外部提示及「查看」。点击查看会保存未发送草稿。
- 同一逻辑会话手动收起后，不反复自动展开（外部生成提示词卡例外，见[指引下发](external-agent-guidance-2026-11-24.md)）；画布底部提示显示约五秒，可点击「查看」，按钮角标及打开侧栏后的查看入口继续提示未读活动。新逻辑任务重新获得一次自动揭示机会。
- 全局命令行用 `--target studio --list` 枚举当前清单。核对时共 45 项，包括会话、技能、工作台三个入口，图像与提问 28 项、写作 8 项及旧版游戏工程 6 项。全局 MCP 通过四个入口按需查询并调用同一套业务工具。
- 外部入口不代跑宿主的 `read/write/edit/bash`、自管理工具或第三方 MCP；外部 Agent 使用自身文件工具。工作区 Skill 引用可以通过上述资源读取。
- 只读拦截写入，需要确认时使用原生确认卡，拒绝即停止。待确认期间权限变化会使该调用失效。生图可以查询报价与余额，外部入口不能直接发起生成。
- 工具直接调用既有业务 binding，沿用草稿备份、字段版本、库版本、实际生成忙碌检查、取消及原有产物操作；没有启动第二个内置推理循环。冷初始化暂缓 MCP 宿主；打开内部会话仍主动加载，普通控制器的自动连接默认行为保留。

## 数据与实现

会话元数据增加可空 `externalClient`，旧会话文件格式兼容。外部操作记录保存于对应工作区 `.W.O.F/ui/external/<chatId>.json`，不写入官方 Pi JSONL。运行时只将真实请求摘要、工具调用和结果投影给现有 UI mapper，不伪造外部完整对话／思考。未完成操作恢复为 interrupted，不重放；会话回收与撤销覆盖新增记录。

沿用 `ws://127.0.0.1:<port>/krita`、现有发现文件和每次启动的密钥鉴权；新增 `agent_request` / `agent_result` 及 `agent_tools_v1` 能力。通用工具调用不占用经典桥接的生成标记，避免自己的生成忙碌检查阻塞自己。结果仍只返回请求所属连接；断开取消该外部连接的待处理工具。

MCP 适配器 stdout 只输出换行 JSON-RPC，stderr 用于错误；连接建立有超时，工具等待原生确认时不额外加入固定超时，不自动重试业务写入。协议依据 [MCP stdio 传输](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports) 和 [MCP resources](https://modelcontextprotocol.io/specification/2025-11-25/server/resources)。

## 全局接管验证

`test/presentation/providers/nai_agent/external_bridge_test.dart` 使用临时库与真实 Node 子进程，覆盖 CLI 单会话从章节到双结局游戏再返回生图、stdio MCP 跨区读写、单项范围、权限拒绝和版本冲突。`nav_wiring_test.dart` 与 `work_library_wiring_test.dart` 验证导航、工坊切换与未提交输入保护。

## 原会话功能验证

完整 **1533 项 Flutter** 和 **154 项 Node** 回归通过；Windows 跳过 1 项 Finder 启动环境测试。最终全仓 `dart analyze` 为 0 问题；末轮外部桥接 16 项（含 Provider 销毁后的连接释放）、角标 87 项及外部 UI 13 项定向复查通过，计数不重复累加。繁体资源生成的 4 项检查通过；现有五语言键值未被改写。

结果与截图保存于 `.dart_tool/external-agent-20261113/`：真实 MCP 子进程连接隔离桥接，调用真实提示词组存储并经原生 mapper 形成卡片；覆盖权限／拒绝／变更、停止与 MCP 取消、断线、Skill 引用、恢复及删除撤销。既有业务工具的备份、付费确认和产物按钮由相关原生回归继续覆盖。

五语言、明暗主题、320／360／460／520px 均做布局检查，保存 10 张原生实绘；截图使用现有卡片测试数据，不是实际生图。没有启动桌面 Studio、请求真实模型或 NAI、生图、安装、打包或提交 Git。完整测试计数和最终分析结果见本次验证记录及接手入口。

打包沿用 tracked-source 流程。除 Flutter 代码外，Windows 与 Mac 均需同步 `external-mcp.mjs` 和配套 `lib/`，包括 `external-bridge.mjs`、`studio-tools.mjs`、`writing-schemas.mjs`、`game-tools.mjs` 和 `codemode-tools.mjs`。没有新增 npm 依赖。
