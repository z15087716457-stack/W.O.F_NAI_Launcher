# 外部 Agent 与本机桥接

在「设置 → 桥接与集成」分别启用「外部 Agent 桥接」和「Krita 桥接」。单独关闭一项只断开对应客户端。客户端名称是本机密钥认证后的自报名称。在设置的外部 Agent 一栏选择「复制全局接管说明」，同一任务可以跨工作区协作。只操作一处时，在生图页负面页签右侧的桥接标识、写作侧栏或游戏工坊的旧版工程中复制[对应说明](external-agent-session-2026-11-13.md#使用方式)。

双环标识在执行时蓝色微动，成功确认当前内容后保持绿色；提示词、角色、积木文档、相关生成设置或参考参数变化立即变灰，撤销仍需新一次成功确认。绿色表示内容已确认，命令完成后正常断连不会清除；失败 / 中断为橙色。减少动态效果时保留变色与状态文字，停止图标运动。

## Windows 客户端

安装包与便携包把 `studio-bridge.exe` 放在 Studio 可执行文件同级的 `tools/` 内。无需安装 Python；客户端需要能够执行本机命令的 Agent。复制说明本身不建立连接，每个命令结束自动断开。

PowerShell 示例（按实际安装路径替换）：

```powershell
$studioBridge = 'C:\Your Studio\tools\studio-bridge.exe'
& $studioBridge status --name Codex
& $studioBridge get --name Codex --out current.json
& $studioBridge set steps=28 --base current.json --name Codex
& $studioBridge set-json changes.json --base current.json --name Codex
```

`get` 的 `_draft.fields` 是可编辑原文，`_draft.documents` 是对应积木文档，`field_versions` 是冲突检查版本。顶层提示词是生效视图，可能含预设；不要重复写进原文。只写用户要求的字段。`characters` 是整个列表替换，必须保留无关角色及原 id、名称、启用状态和位置；未传此字段就不修改角色。参考图目前只读。

写入前验证整个修改、备份完整可编辑状态，再比较目标字段的最新版本。积木结构与当前质量词 / 负面预设选择变化也算冲突；模型变化同时检查采样器。备份失败、冲突或生成忙碌均不写入。备份位于发现文件同级 `draft-backups/`，回复包含 `backup_path`；`set` 命令还返回当前回读。恢复备份应先读取当前状态并逐字段确认，不直接盲覆。

## 业务工具入口

`studio-bridge.exe` 负责检查连接、读取草稿和按版本写入参数。提示词卡、积木、图库、参考、设置等业务工具在同一 `tools/` 下的 `nai-agent/external-mcp.mjs`，用包内 `nai-agent/node.exe` 运行，共享同一本机桥接鉴权；需开启 NAI Agent 的 Studio 业务工具组。`studio-bridge.exe --help` 提示该入口，`status` 在 Studio 支持 `agent_tools_v1` 时返回 `business_tools`（node、script、help 命令）。

```powershell
$node = 'C:\Your Studio\tools\nai-agent\node.exe'
$mcp = 'C:\Your Studio\tools\nai-agent\external-mcp.mjs'
& $node $mcp --help
& $node $mcp --list
& $node $mcp --schema prompt_set
& $node $mcp --client Codex --session-file task.json --summary "换装卡组" --call studio_skills --args args.json
```

`--args` 接受 JSON 文件路径或以 `{` 开头的内联 JSON；PowerShell 里内联 JSON 的引号容易被改写，优先用文件。命令行输出为 ASCII 转义 JSON。MCP 接入与会话记录见[外部会话](external-agent-session-2026-11-13.md)，Studio 指引下发见[指引下发](external-agent-guidance-2026-11-24.md)。

## 生成操作

从 2.8.0 起，外部 Agent 与 Krita 均不能直接生图。独立客户端提供连接检查和草稿读写，报价通过外部 Agent 的 `generation_prepare` 业务工具获取。用户在 Studio 核对当前草稿、单价和余额后，手动发起生成或局部重绘。独立客户端的旧报价、生成和取消命令会在连接前返回 `invalid_request`。桥接收到已停用的请求也会拒绝，不会修改草稿或取消界面中的任务。

## 连接与协议

- 仅监听 `127.0.0.1`，端口和会话密钥从 `%APPDATA%/nai-launcher/krita-bridge.json` 发现；重新启用或重新生成会话会更换密钥。不要输出发现文件正文。
- V1 ping 可带 `client: {kind: agent|krita, name: ...}`；旧 Krita ping 不受影响。新客户端先检查 pong 的 multi_client / guarded_set / raw_draft 能力，旧 Studio 不盲写。
- 同时最多 16 个连接；未认证连接 5 秒超时。修改任务占用写入槽，其他写入返回 busy，读取允许继续。不要无间隔重试。
- 回复、进度和结果按连接隔离，相同请求 id 在不同客户端不会串线。客户端失败或断开会释放自己的请求；未指定请求的发送图片只推给 Krita。
- 界面服务保留 8 条动作摘要，面板显示最近 5 条；不记录完整提示词、修改 JSON、图片或会话密钥。
- Python 兼容脚本和独立 Windows 客户端使用相同的草稿读写限制。

## 验证边界

本轮使用隔离临时目录、模拟余额和图像完成协议 / 写入 / 客户端测试，没有向真实账号调用翻译、认证或生成接口。生产控件使用实际字体验证五语言、深浅色、360 / 480px、125% DPI。真实账号生成仅在用户明确要求后另测。
