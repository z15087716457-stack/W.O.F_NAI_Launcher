# 游戏工坊项目文件

Windows 开发版在游戏工坊选择「导入项目文件」。已有项目时点项目选择器旁的向下箭头。首次导入总是建立另一份草稿，即使名称相同也不会覆盖原项目。导入、编辑文件、打开游戏库不会运行项目脚本。只运行自己信任的代码。

- [月潮杂货铺](examples/quay.wof.json)在制作端调价格和库存、上下架，在玩家端购买并检查行囊。
- [候月台](examples/lunar.wof.json)在制作端设定星位和次数，在玩家端转动星盘，用两种步幅对准目标。

## 给作者与设计师

从任一示例开始。项目页可以改名称、简介和源文件。制作界面按项目设计，成功的操作自动保存，可撤销上次设定。试玩使用临时副本。回到项目页，首次选择「推送至游戏库」，已有游戏选择「更新游戏库」。新开一局才会用新规则。世界线在宿主顶栏，退出后原来的局仍按原版本恢复。

用「导出项目文件」把手改的设定交回设计师。返回的文件可另行导入对照。要沿用原项目与历史，先导出原文件，再在原项目「编辑项目文件」里替换文本并保存。导出的文件可读，包含制作页代码、玩家页代码和公开设定，不包含私人笔记、存档和本地数据库标识。不要把密钥或私人资料写到可导出字段。

## wof-game/1

UTF-8 JSON。下面是一个只需要玩家页的计数器。

```json
{
  "format": "wof-game/1",
  "title": "潮声",
  "description": "听潮。",
  "initial": {"n": 0},
  "settings": {"step": 1},
  "player": [
    "if (!action) return '<h1>'+state.n+'</h1><button data-action=\"listen\">听潮</button>'",
    "return {label:'听潮',state:{n:state.n+settings.step}}"
  ]
}
```

| 字段 | 作用 |
|---|---|
| title、description | 名称必填，简介可用空字符串 |
| settings | 公开设定对象。制作页的一次成功操作替换它，发布后随版本固定 |
| initial | 新局初始状态对象。玩家每次提交新的完整状态，由宿主记入世界线 |
| player | 必填。同步 JavaScript 函数体，字符串或按行排列的字符串数组 |
| editors | 可选。每页含稳定 id、title、code，可选 hidden。按数组顺序排列，只进草稿和交接文件 |
| author | 兼容旧单页文件，读取后转为 main。与 editors 二选一 |

制作与游玩界面可用 view 保存临时界面状态，动作仅返回 {view} 表示筛选、翻页等本地切换。返回 {state, label, view?} 表示重新渲染后提交实际变化。切换页面或重新载入会清空 view。

制作页给按钮加 data-picture 和 data-action，由宿主选图，成功后动作取得 action.picture。把该引用写入 settings，制作页和玩家页都能用 img 的 src 显示。原图不进脚本状态。交接文件只含资源引用，跨设备请另行准备素材。

项目设计师按项目使用独立会话。game_read 获取概览和格式，game_edit 按当前 revision 原子修改，game_check 做静态检查，game_trial 在独立副本演练，game_undo 撤销上次无冲突交接。工具均从 CodeMode 调用。

每次调用都在一次性 Worker 中运行。脚本能读 state、settings、action、dark 和 escape(value)。制作页的 state 是当前公开设定，settings 为空对象。玩家页的 state 是当前节点的状态，settings 是版本设定。不要依赖上一次调用的变量或网页存储。需要可重放的随机数时，把种子写进 state 并在动作中推进。

- action 为 null 时返回 HTML 字符串。可内嵌样式、SVG 图形、文字、表格、按钮、表单和内嵌的 PNG、JPEG、WebP 或 GIF。主题变量见 [运行页](../../assets/data/workshop_host.html)。把用户文字插入 HTML 前先用 escape 转义。
- 按钮以 data-action 命名。action.id 是按钮标识，action.fields 收集最近 form 内的具名字段，没有 form 则收集本页字段。复选框返回布尔值，其他字段返回字符串。检查输入后再运算。
- 动作返回 {label, state} 或 {error}。label 是世界线上的简短记录。新状态必须为有限数值等 JSON 数据组成的对象。拒绝、脚本异常、超过 900 毫秒、下一页渲染失败或宿主拒绝保存时保留原状态。相同序列化状态不会添节点。
- 保持渲染无副作用。在规则中检查是否买得起、库存是否足够等，不能只靠界面禁用按钮。复杂的临时选择可先用一组表单字段表达，再一次提交。

这是离线、单制作入口与单玩家入口的首版。支持项目自绘和规则运算。页面只接收允许的标记，不执行行内脚本或网页事件，不提供远程资源、原生文件、Pi 或账号接口。这一版没有通用第三方分发、资源打包和不可信代码认证。

## 验证

从有效源码根目录用 Git Bash 运行。浏览器用本机 Chrome 与已有原型的 Playwright。Windows 测试在隔离目录使用开发版 Flutter 插件和 SQLite，结束时重新构建普通 Debug 目标。

```bash
export NODE_PATH=$(cygpath -w ../../mockups/game-workshop/node_modules)
node tool/game_workshop/program_test.cjs
bash tool/game_workshop/probe_program.sh
```

旧的 probe_windows.sh 是独立技术验证。项目文件的功能以以上两项及 Flutter 测试为准。

### Windows 世界线渲染

在有效源码根目录用 Git Bash 运行 `bash tool/game_workshop/probe_worldline.sh`。需要已配置的 Flutter Windows 构建环境，运行期间不要并行构建其他 Windows 目标或运行 Flutter 测试，避免原生插件 DLL 被占用。

脚本在独立目录启动隐藏的 Profile 窗口，用合成的一千轮对话和四处分叉验证展开、拖动、滚轮缩放与缩窗定位。只向该窗口注入事件。运行目录在 `.dart_tool/workshop-program/worldline.*`，查看 `result.log`、四张阶段截图和两份以微秒记录的帧计时 JSON。退出前重建普通 Profile 目标，结果见 `restore.log`。

### Windows 文字工作区整窗

运行 `bash tool/game_workshop/probe_worldline.sh text_window`。使用相同的隔离和重建流程，证据放在 `.dart_tool/workshop-program/text_window.*`。查看 `result.log`、18 张窗口截图和 `restore.log`。两项测试均不安装程序。

脚本挂载文字区导航、标题栏和实际页面，使用临时书稿、冒险与离线服务。在深色宽窗和浅色窄窗分别切换七个入口，校验右上角窗口按钮位置。在双侧栏同时展开时检查剧情节点、连线文字，还会在窄窗逐个悬停三个窗口按钮。指针事件由测试注入，不移动系统鼠标。截图只含应用客户区，缩放取本机实际值。
