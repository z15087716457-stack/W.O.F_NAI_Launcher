<p align="center">
  <img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="300">
</p>

<p align="center">
  <strong>简体中文</strong> ·
  <a href="README.zh-TW.md">繁體中文</a> ·
  <a href="README.en-US.md">English</a> ·
  <a href="README.ja.md">日本語</a> ·
  <a href="README.ko.md">한국어</a>
</p>

<h3 align="center">把 NovelAI 生图变成一套可以积累、可以复用的创作工作台</h3>

<p align="center">
  <a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><img src="https://img.shields.io/github/v/release/z15087716457-stack/W.O.F_NAI_Launcher?label=%E4%B8%8B%E8%BD%BD&color=2f80ed" alt="下载"></a>
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20x64-0078D4?logo=windows11&logoColor=white" alt="Windows">
  <img src="https://img.shields.io/badge/macOS-13.5%2B%20Universal-000000?logo=apple&logoColor=white" alt="macOS">
  <img src="https://img.shields.io/badge/%E7%95%8C%E9%9D%A2-%E7%AE%80%E4%B8%AD%20%2F%20%E7%B9%81%E4%B8%AD%20%2F%20EN%20%2F%20%E6%97%A5%E6%9C%AC%E8%AA%9E%20%2F%20%ED%95%9C%EA%B5%AD%EC%96%B4-555" alt="五种界面语言">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT"></a>
</p>

<p align="center">
  <img src="docs/images/readme/zh/hero.webp" alt="W.O.F NAI Studio 生图页" width="100%">
</p>

W.O.F NAI Studio 是一款支持 Windows 与 macOS 的 NovelAI 第三方桌面客户端。它不只是把官网搬到桌面：常用提示词可存成**积木**反复复用，画师组合可交给**画风遗传**直接选育与收敛，想找画风还能在原生**法典图鉴**里检索和拼串；看不懂的标签有**轻量翻译、标签百科与本地语义检索**帮忙，19 景动态画布和折叠毛玻璃浮岛让浏览更沉浸，生成前的整理、改词与图库杂活还可以交给内置的 **NAI Agent**。

> 这是非官方项目，与 NovelAI 无关。请使用你自己的 NovelAI 账号，并遵守 [NovelAI 服务条款](https://novelai.net/terms)。

## 下载

到 [Releases](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest) 下载适合当前系统的最新版本：

| 文件 | 适合谁 |
| --- | --- |
| `WOF_NAI_Studio_Windows_<版本>_Setup.exe` | **大多数 Windows 用户选这个。** 装到当前用户目录，不需要管理员权限，带开始菜单和桌面快捷方式。 |
| `WOF_NAI_Studio_Windows_<版本>_Portable.zip` | 想放在指定文件夹、U 盘或多台电脑之间随身携带，解压后运行 `nai_launcher.exe`。 |
| `WOF_NAI_Studio_macOS_<版本>_Portable.zip` | macOS 13.5 及以上的 Apple 芯片和 Intel Mac 通用包。 |

Windows 两个版本均支持应用内更新，设置、图库数据库和 Agent 数据存放在程序旁的 `user-data/` 与 `agent-data/`。macOS 数据保存在用户的 Application Support 目录，更新下载并校验后通过 Finder 替换应用。

> **未签名提示**：Windows 安装包与 macOS 通用包暂未做正式代码签名 / Apple 公证。Windows 首次运行若弹出“已保护你的电脑”，点“更多信息 → 仍要运行”即可；macOS 首次打开请右键应用选“打开”，或在“系统设置 → 隐私与安全性”中允许运行。每个版本均附 SHA-256 校验文件。
>
> **从 2.2.3 及更早 Windows 便携版首次升级**：请完全退出应用，解压新版覆盖原程序目录，保留 `user-data/` 与 `agent-data/`；2.2.4 及之后可直接使用应用内更新。

## 2.8 近期重点更新

- **合规与交互升级（2.8.0）**：移除循环连发与请求节奏，按像素数动态限制单次张数；Agent 的生图与云端图像操作在任何权限与 0 费用下均须逐次在价格卡上确认；外部 MCP 与 Krita 桥接专注于读写草稿与填参，由用户在 Studio 内发起生成。主生图页新增**左右栏拖拽折叠与毛玻璃浮岛**；内置 Agent 升级至 **Pi 1.8.0**，并全面优化英 / 日 / 韩界面下的补全释义与百科显示。
- **画风遗传直接选育重构（2.7.0）**：移除旧两两评分，改为直接勾选喜欢的子代与留用父本；新增**基因面板（普通 / 锁定 / 排除）**、**发散 / 均衡 / 收口**三档策略、追加文本父本与跨代补抽。
- **在线画廊原生「法典图鉴」（2.6.7）**：接入 15 本法典，提供单画师检视器（画风简介、权重中位数、V5 还原度评估、画风串反查与最多 20 位相似画师）以及 **Tag 中转站**组合拼串并一键送入生图页。
- **19 景动态画布背景（2.5.0 / 2.6.5）**：新增 **14 个 GPU 实时背景世界**（奥尼尔殖民地、水淹废都、海上铁道等）与 **5 套 ASCII / 符号动态主题**，支持每次启动随机切换、鼠标视差、侧栏通透与点击互动。
- **V5 精准参考与体验打磨（2.4–2.6）**：完整适配 V5 专属「服装」参考与「同时参考服装」（最多 16 张、0–5.0 强度）；新增原位**轻量翻译**与可选自动补译、EmbeddingGemma 2 一键下载安装、统一界面缩放（80%–150%）、积木多图预览拖序、独立资源小窗唤回及 Windows 开机自启 / 旧版目录迁移。

完整变更与升级说明见 [CHANGELOG.md](CHANGELOG.md#280---2026-12-06) 与 [Releases](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)。

## 三步上手

1. **登录**：用 NovelAI API Token（推荐）或账号密码登录，也支持第三方兼容接口；或先以游客身份进入体验全部本地功能。
2. **生成**：在左侧写提示词并按 `Ctrl+Enter`，结果会按批次铺在中间的无限画布上；把左右分界线拖向边缘即可折叠为毛玻璃浮岛，腾出整屏赏图。
3. **积累**：把常用画师串、质量词存成积木，或从法典图鉴直接拼串；满意的作品自动归入本地画廊，随时一键复用参数。

更详细的步骤见 [快速上手](docs/guide/zh-CN/quick-start.md)。

## 能做什么

### 无限画布、折叠浮岛与 19 景视觉通道

<img src="docs/images/readme/zh/channel-themes.webp" alt="19 景画布背景主题全景" width="100%">

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/hero-collapsed.webp" alt="左右栏折叠与毛玻璃浮岛"></td>
    <td width="50%"><img src="docs/images/readme/zh/channel.webp" alt="画布显示设置弹层"></td>
  </tr>
  <tr>
    <td>
      <b>折叠毛玻璃浮岛</b>：将左右栏拖过折叠阈值即可收起，两侧自动浮出毛玻璃工具岛——左岛快速切换模型、锁种子与生成，右岛速览计数与最近 4 张作品。
    </td>
    <td>
      <b>19 景动态背景</b>：包含 14 个 GPU 实时着色器世界与 5 套字符艺术动态主题，支持每次启动随机切换、侧栏通透度调节与时间刻度，生成期间背景保持顺滑流动。
    </td>
  </tr>
</table>

生成结果按批次铺在可无限平移缩放的画布上（滚轮平移、`Ctrl+滚轮` 缩放、WASD 导航、按住空格对比局部重绘前原图）。→ [画布教程](docs/guide/zh-CN/canvas.md)

### 积木：写一次，反复用

<img src="docs/images/readme/zh/blocks-library.webp" alt="积木库" width="100%">

把画师池、质量词、负面词、服装清单存成“积木”，点一下或拖进提示词即可使用。一个积木可同时附带**负面词、生图参数与多张可裁切/拖序的预览图**，把喜欢的画风整套存成“画风块”，插入后一键套用参数；把图片直接拖进积木库即可新建或追加预览。每个积木支持三种模式：

- **固定**：每次原样放入，适合质量词与负面词；
- **顺序**：每次生成往后推进一项，适合逐套试衣或把故事写成多幕推进；
- **随机**：每次按数量、出场概率与权重分布从池中抽样，抽中满意结果后**锁定**即可固定它、继续重抽其余积木。

还支持**临时块**（Agent 或手动把长提示词拆成片段单独改写、对比或另存为正式块）与块库语义搜索。→ [积木教程](docs/guide/zh-CN/blocks.md)

### 画风遗传：直接选育与基因控制

<img src="docs/images/readme/zh/explore-evolution.webp" alt="画风探索与直接选育" width="100%">

想知道哪几位画师混在一起最好看？在画风探索里放入随机画师池，逐张抽取候选并挑出喜欢的作品开启进化线：

- **直接选育**：勾选喜欢的子代，也可保留本代父本或手动追加自定义文本父本，一键建出下一代，核对基因后再开始生图；
- **基因面板与三档策略**：直观查看每位画师的出现频次，将关键画师设为**锁定**或**排除**，并在**发散 / 均衡 / 收口**三档间控制交叉、变异与注入节奏；
- **跨代回溯**：展开历史代即可单独调锁排或补抽子代，也可把历史代的优秀作品与当前代一起混育；满意的画风串一键存为积木。

→ [画风遗传教程](docs/guide/zh-CN/style-explore.md)

### 原生法典图鉴：查画师、看还原、直接拼串

<img src="docs/images/readme/zh/online-codex.webp" alt="在线画廊 · 法典图鉴" width="100%">

在线画廊内置原生**法典图鉴**来源，接入 15 本社区维护的法典（单画师法典、画风串合集、光影构图卷等）：

- **单画师检视器**：查看画风简介、作品数、常用权重中位数、**V5 还原度评估**、多模型例图对照、画风串反查与最多 20 位相似画师；
- **Tag 中转站**：多选喜欢的画师或标签送入底部中转站，实时调权重、排顺序、去重并切换 NAI / SD 格式，一键**覆盖或追加**到生图页，或直接存成积木。

→ [画廊与法典教程](docs/guide/zh-CN/gallery.md)

### 轻量翻译、标签扩展与标签百科

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/translation.webp" alt="提示词双语翻译"></td>
    <td width="50%"><img src="docs/images/readme/zh/tag-expansion.webp" alt="标签扩展"></td>
  </tr>
  <tr>
    <td>
      <b>轻量翻译与翻译块</b>：默认在原文下方逐项显示轻量译文（支持 V5 XML 分区、混合散文与可选自动补译），英文原文随时直接编辑；也保留翻译块中键切原文模式。生成永远使用原文，并自动附上本地标签与 Wiki 命中术语表防止翻错。→ <a href="docs/guide/zh-CN/translation.md">教程</a>
    </td>
    <td>
      <b>智能补全与标签扩展</b>：输入自动补全带简短释义侧栏与本地拼写纠错；<code>Ctrl+单击</code>（Mac 为 <code>⌘</code>）搜索本地标签库，<code>Ctrl+拖选</code>查共现关联标签，弹窗内嵌带章节配图的标签小百科。→ <a href="docs/guide/zh-CN/tags-wiki.md">教程</a>
    </td>
  </tr>
</table>

<img src="docs/images/readme/zh/wiki.webp" alt="标签百科" width="100%">

**标签百科**随软件附带本地 Danbooru Wiki，离线就能查标签释义、共现搭配与分组目录，支持按需加载示例配图并一键加入积木；英 / 日 / 韩界面下自动使用对应语言释义或英文原版摘要。

### 本地语义检索（RAG）：用意思找东西

<img src="docs/images/readme/zh/settings-rag.webp" alt="语义检索设置" width="100%">

可选组件，支持 **EmbeddingGemma 2 一键下载安装**（带进度、校验与断点续传）。开启后，标签推荐、标签百科、积木库与本地画廊全部支持按“意思”搜索——输入“下雨的街道”即可找到相关英文标签、积木与历史作品，还能以图找相似图；**建完向量后，NAI Agent 与外部 Agent 也会同步解锁 `studio_search` 跨库语义检索工具**，可直接按画面找旧图复用参数或按意境挖冷门标签。所有向量计算与索引全部在本机完成，不上传任何内容。→ [语义检索教程](docs/guide/zh-CN/rag.md)

### NAI Agent：把杂活交给 AI 助手

<table>
  <tr>
    <td width="62%"><img src="docs/images/readme/zh/gen-agent.webp" alt="生图页里的 NAI Agent"></td>
    <td width="38%"><img src="docs/images/readme/zh/agent-approval.webp" alt="Agent 操作确认"></td>
  </tr>
</table>

内置基于 **Pi 1.8.0** 的 AI 助手，可在生图页或画风探索页右侧展开。使用你自己在“模型与接口”里配置的大模型服务，通过对话改写提示词、拆临时块、查标签/百科/在线画廊、批量整理积木与图库、配置参考图或准备生成：

- **可追溯、可撤销**：每次改动都以差异卡、参数卡、定位板或图库批处理卡呈现，支持单张或整批撤销；
- **严格确认边界**：权限分只读、询问、自动、完全四档；**Agent 发起的生图和云端图像操作在任何权限（含 0 费用）下都须由你在价格卡上逐次确认**；
- **提示词组卡**：一次生成多幕故事、多套试衣或分镜方案，支持逐幕独立编辑提示词、角色定位与生成参数，点击卡片上的“生成”直接确认单张出图；
- **扩展与长会话**：支持 Skill、MCP 服务器、CodeMode，以及长会话按需分段加载与历史直达定位。

→ [NAI Agent 教程](docs/guide/zh-CN/nai-agent.md)

### 本地画廊与在线画廊

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/gallery.webp" alt="本地画廊"></td>
    <td width="50%"><img src="docs/images/readme/zh/online.webp" alt="在线画廊"></td>
  </tr>
</table>

- **本地画廊**：浏览来源与保存目录分离管理，自动识别随目录搬迁的旧图并接续收藏与分类；支持火车流 / 网格 / 瀑布流、日期时间轴、整段提示词与语义检索、嵌套收藏集、幻灯片与双图对比、删除池恢复与一键复用参数。
- **在线画廊**：除原生**法典图鉴**外，还支持 **AI TAG、Danbooru、Safebooru、Gelbooru**，提供多图逐页参数读取、排行榜、收藏作者、黑名单与一键发送到生图页。

→ [画廊教程](docs/guide/zh-CN/gallery.md)

### 参考图、导演工具、局部重绘与放大

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/tools-inpaint.webp" alt="局部重绘"></td>
    <td width="50%"><img src="docs/images/readme/zh/tools-upscale.webp" alt="放大"></td>
  </tr>
</table>

- **风格迁移与 V5 精准参考**：参考图库统一管理 Vibe 与精准参考；完整适配 V5 精准参考的**服装**类型、「同时参考服装」开关、0–5.0 强度与最多 16 张生效参考，V4.5 与 V5 独立缓存请求图；
- **导演工具**：背景移除、杂线清理、线稿提取、草图化、上色、表情修复及本机像素对齐；
- **局部重绘**：画笔、智能魔棒、选区、仿制图章与图层齐全的全屏编辑器，画完直接“应用并生成”；
- **云端与本机放大**：NovelAI 云端 2× 放大（准确提示 300 万像素上限），或在本机用 **Real-ESRGAN、NVIDIA RTX Video、SeedVR2** 免费放大，不消耗 Anlas。

→ [图像工具教程](docs/guide/zh-CN/image-tools.md)

### 还有这些

- **NovelAI 全模型**：V1 到 V4.5、V5（Full / Curated）、多角色框与定位、透明背景、实时 Anlas 估算与高消耗提醒，兼容第三方 API 端点识别；
- **独立资源小窗**：本地画廊、积木、Vibe 与精准参考可独立打开、置顶、一键唤回与自动避让主窗弹窗，拖回创作区即可使用；
- **创作统计**：创作日历、模型产量、画师统计与 Anlas 消耗，点击图表直达当天作品；
- **本机桥接与外部 Agent**：随附 `studio-bridge`、外部 MCP 与 Krita 联动，用于读写草稿、填参与使用内置业务工具和 Skill；生成操作由用户在 Studio 内发起；
- **桌面体验细节**：80%–150% 统一界面缩放、Windows 开机自启与旧版安装目录一键迁移、`F1` 可自定义快捷键、五种界面语言与浅色 / 深色主题。

## 隐私与网络

- 账号 Token、密码与各家大模型 API 密钥保存在系统安全存储中，仅在本机使用。
- 仅以下情况会联网：调用 NovelAI（或你配置的第三方）接口；使用你自行配置的翻译或 Agent 模型服务；浏览在线画廊与法典图鉴；检查更新；以及你主动点击下载的可选组件（语义检索模型与环境、本机放大模型、智能魔棒模型）。
- 语义检索、本机放大与图库整理全部在本机完成。
- 自动翻译默认关闭；可选的 Danbooru 在线关联标签仅发送相关标签，不发送完整提示词。

更多说明见 [常见问题](docs/guide/zh-CN/faq.md)。

## 教程目录

| 教程 | 内容 |
| --- | --- |
| [快速上手](docs/guide/zh-CN/quick-start.md) | 安装、登录、第一次生成、折叠浮岛与数据位置 |
| [积木](docs/guide/zh-CN/blocks.md) | 临时块、固定 / 顺序 / 随机、锁定、画风块、多图预览 |
| [画风遗传](docs/guide/zh-CN/style-explore.md) | 候选抽取、直接选育、基因锁定/排除、跨代补抽、存为积木 |
| [提示词翻译](docs/guide/zh-CN/translation.md) | 轻量翻译、自动补译、翻译块、命中术语表 |
| [标签扩展与标签百科](docs/guide/zh-CN/tags-wiki.md) | 自动补全、Ctrl 标签扩展、小百科配图、离线百科 |
| [本地语义检索](docs/guide/zh-CN/rag.md) | EmbeddingGemma 2 一键安装、建库、以图搜图 |
| [NAI Agent](docs/guide/zh-CN/nai-agent.md) | 模型配置、权限与生图确认卡、提示词组卡、技能与 MCP |
| [无限画布与视觉通道](docs/guide/zh-CN/canvas.md) | 无限画布、折叠毛玻璃浮岛、14 景实时世界与 5 景字符艺术 |
| [画廊与法典图鉴](docs/guide/zh-CN/gallery.md) | 本地画廊整理、原生法典图鉴与 Tag 中转站、在线图站 |
| [图像工具](docs/guide/zh-CN/image-tools.md) | Vibe 与 V5 精准参考、导演工具、局部重绘、云端/本机放大 |
| [常见问题](docs/guide/zh-CN/faq.md) | 未签名运行提示、数据备份与迁移、Anlas 计费、隐私 |

<details>
<summary><b>从源码构建</b></summary>

Windows 需要 Windows 10/11 x64、Flutter 3.47.7（见 `tool/flutter-sdk.json`）、Visual Studio 2022 的“使用 C++ 的桌面开发”、Git LFS 和 NuGet CLI；macOS 通用包构建说明见 [DEVELOPMENT.md](DEVELOPMENT.md#macos-通用包)。

```bash
git clone https://github.com/z15087716457-stack/W.O.F_NAI_Launcher.git
cd W.O.F_NAI_Launcher
git lfs install && git lfs pull
flutter pub get
dart run tool/generate.dart
flutter gen-l10n
flutter build windows --release --no-tree-shake-icons
```

打包 Windows 安装版与便携版使用 `scripts/package_windows_release.ps1`，macOS 通用包使用 `scripts/build_macos.sh --release` 与 `scripts/package_macos_release.sh`。开发约定见 [DEVELOPMENT.md](DEVELOPMENT.md)，版本记录见 [CHANGELOG.md](CHANGELOG.md)。

</details>

## 致谢与许可

- 本项目分支自 [Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher)（MIT），感谢原作者的开源工作。本分支与上游作者无关，问题请提到本仓库的 Issues。
- 感谢项目贡献者 [Miint-Sunny](https://github.com/Miint-Sunny) 提交 macOS 支持、图库与生图改进等 PR 并提供测试验证。
- 画风遗传的算法思路参考 [monineko/PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)（GPL-3.0），本项目为独立的 Dart 实现，未复制其源码。
- 原生法典图鉴接入社区维护的 QuickTagCloud 法典数据，感谢各位法典整理者。
- NAI Agent 基于 [Pi](https://github.com/earendil-works/pi)（MIT）。
- 本项目以 [MIT License](LICENSE) 开源；随附的数据、字体和组件遵循各自许可，详见 [第三方声明](THIRD_PARTY_NOTICES.md)。

README 中的界面截图使用隔离演示数据由生产界面组件实绘（含内置静态背景预览拼图），示例提示词与画师名均为虚构。
