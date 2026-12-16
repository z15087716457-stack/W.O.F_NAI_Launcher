<p align="center">
  <img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="240">
</p>

<p align="center"><strong>简体中文</strong> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.en-US.md">English</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a></p>

<h3 align="center">把喜欢的画风留下来，给故事里的每个选择画一幕</h3>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>下载 3.0</b></a>　·　<a href="docs/guide/zh-CN/quick-start.md"><b>快速上手</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>更新日志</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>反馈问题</b></a></p>

<p align="center">
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20x64-2366a8?style=flat-square" alt="Windows x64">
  <img src="https://img.shields.io/badge/macOS-13.5%2B%20Universal-333333?style=flat-square" alt="macOS Universal">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-397464?style=flat-square" alt="MIT"></a>
</p>

**W.O.F NAI Studio** 是一款面向 Windows 与 macOS 的非官方 NovelAI 桌面客户端。你可以用它调画师串、管理本地图片、整理 Markdown 书稿，也可以把自己画的场景交给游戏工坊，做成一段能存档、能回头重选的冒险。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/zh/hero-dark.webp">
  <img src="docs/images/readme/zh/hero.webp" alt="在无限画布上并排比较角色设定、构图与光线" width="100%">
</picture>

## 第一次打开，从哪儿开始？

| 你手里有 | 先去这里 | 试着做一件事 |
| --- | --- | --- |
| 一张舍不得删的图 | 本地画廊 | 打开带生成信息的原图，点「复用参数」，只改天气再画一张。 |
| 几位喜欢的画师 | 画风探索 | 固定人物和构图，用同一个种子比较两组画师串。 |
| 一份写到一半的手稿 | 故事工坊 | 打开目录，选中最拿不准的一段，让主笔提一版修改。 |
| 一句开场白 | 游戏库 → 标准 RP | 先走完一次选择，再回到岔路试试另一个回答。 |

[下载安装](#install) · [画风与图库](#images) · [写作与阅读](#books) · [游戏与世界线](#games) · [助手与外部工具](#agents) · [教程与构建](#guide)

<a id="images"></a>

## 换掉人物，还能找回昨天那束光吗？

一张图画得满意以后，最难记住的往往是最后那几步。哪位画师的权重调低了？那片金色是提示词带来的，还是参考图起了作用？Studio 可以把原图、参数和你当时用的提示词一起留给下次创作。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/blocks-library.webp"><img src="docs/images/readme/zh/blocks-library.webp" alt="积木库里的画风配方和预览" width="100%"></a><br><sub>积木库里的画风配方和预览</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/explore-evolution.webp"><img src="docs/images/readme/zh/explore-evolution.webp" alt="画风探索中的候选、父本和画师权重" width="100%"></a><br><sub>画风探索中的候选、父本和画师权重</sub></td>
  </tr>
</table>

1. **把提示词拆开用。** 角色、光影、服装各存一块。常用词固定，服装按顺序轮换，画师从池里抽。抽到喜欢的组合就锁住，继续试其他部分。积木也能带负面词、参数和多张预览图。
2. **一次只换一件事。** 在法典图鉴里找画师，送到 Tag 中转站调顺序和权重。挑几张喜欢的候选做父本，锁定关键画师，排除不想要的方向。旧代的作品也能拉回来一起选育。
3. **在画布上比较。** 平移、缩放、收起两侧工具栏。用 Vibe、精准参考、局部重绘或放大继续修图。生成前看一眼预计消耗和 V5 电池，实际用量以服务端为准。
4. **过几个月也能找回来。** 滚动画廊右侧的时间尺定位到某一天，或建立本地语义索引，用描述和相似图片搜索。原图保留生成信息时，可以直接复用参数。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/online-codex.webp"><img src="docs/images/readme/zh/online-codex.webp" alt="法典图鉴与 Tag 中转站" width="100%"></a><br><sub>法典图鉴与 Tag 中转站</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/viewer.webp"><img src="docs/images/readme/zh/viewer.webp" alt="查看原图、提示词和复用入口" width="100%"></a><br><sub>查看原图、提示词和复用入口</sub></td>
  </tr>
</table>

<a id="books"></a>

## 把第七章改三次，书架上的读者仍能看第一版

故事工坊可以直接打开本地 Markdown 目录。大纲、设定和几本书可以放在一起。选定一本书后，主笔跟着这本书写，资料员可以回到原文里找证据。

> 「第七章里她说自己从没见过海。帮我翻一下前三章，列出可能矛盾的原句。先别改稿。」

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="故事工坊里的工作区与作品目录" width="100%"></a><br><sub>故事工坊里的工作区与作品目录</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="独立上架的作品和封面" width="100%"></a><br><sub>独立上架的作品和封面</sub></td>
  </tr>
</table>

选中原文，边讨论边看稿。多章修订可以逐章对照、采纳或退回。保存前会核对磁盘上的文件。等你决定把哪一版交给读者，再更新私人书架，或导出 TXT 和 EPUB。书架记住每本书的进度和书签。[看看阅读器](docs/images/studio/reading-toc.png)

<a id="games"></a>

## 凌晨零点十二分，值班室的对讲机亮了

《十三楼怪谈》的第一幕里，雨水顺着窗玻璃往下爬。桌上摊着一本值班簿。你要先翻两页，还是等对讲机那头的人开口？

<a href="docs/images/studio/workshop-play.png"><img src="docs/images/studio/workshop-play.png" alt="十三楼怪谈的试玩画面，翻看值班簿或直接等候" width="100%"></a>

**想现在就玩**，从游戏库选择标准 RP。自由开局、导入角色卡，或者写几句不同的开场白。选好 NovelAI 或 Pi 主持人，带上人物和世界书。遇到想再走一次的岔路，给存档加个备注，从那里分出另一条世界线。

**想自己写这两条路**，在游戏工坊把场景连起来，设置条件、时间和后果。列出需要的背景与立绘，从画布或图库选图交稿，再给走廊添上雨声。试玩用的是副本，改完再推送到本机游戏库。旧档留在原版本，新开局才用新规则。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="剧情图里的分支和结局" width="100%"></a><br><sub>剧情图里的分支和结局</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-art.png"><img src="docs/images/studio/workshop-art.png" alt="对照场景需求挑选背景和立绘" width="100%"></a><br><sub>对照场景需求挑选背景和立绘</sub></td>
  </tr>
</table>

预设分支和本地规则可以离线玩。导出游戏包时，创作笔记、设计师对话和个人存档留在本机。Windows 还能导入带交互代码的[项目文件](tool/game_workshop/README.md)，请只运行来源可信的项目。[看一次分支回溯](docs/images/studio/game-branches.png) · [再看一个游玩示例](docs/images/studio/game-play.png)

<a id="agents"></a>

## 让助手接手哪一步，由你决定

- **图像助手**可以查标签、整理积木、拆解提示词。先看它准备修改哪些内容，再按当前权限确认操作。
- **主笔、资料员和游戏设计师**各有工作区。可以请它们查原稿、提修订，或搭一个能试玩的场景。内置运行时为 Pi 1.9.0。
- **外部 Agent** 可在「设置 → 桥接与集成」复制[全局接管说明](docs/external-agent-session-2026-11-13.md)，在同一会话里跨工作区协作。也可以只接管当前项目。Krita 可单独开关。外部桥接可准备生图草稿，最终由你在 Studio 里发起生成。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/gen-agent.webp"><img src="docs/images/readme/zh/gen-agent.webp" alt="图像助手与画布并排工作" width="100%"></a><br><sub>图像助手与画布并排工作</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/tools-inpaint.webp"><img src="docs/images/readme/zh/tools-inpaint.webp" alt="在局部重绘工具中指定修改区域" width="100%"></a><br><sub>在局部重绘工具中指定修改区域</sub></td>
  </tr>
</table>

<a id="install"></a>

## 下载与升级

前往 [GitHub Releases](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest) 选择安装包。界面支持简体中文、繁體中文、English、日本語和한국어。

| 系统 | 文件名末尾 | 怎么用 |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | 推荐。安装到当前用户目录，创建快捷方式。 |
| Windows 10 / 11 x64 | `_Portable.zip` | 解压到独立目录，打开 `nai_launcher.exe`。 |
| macOS 13.5+，Apple 芯片和 Intel | `_macOS_3.0.0_Portable.zip` | 解压后将应用移入「应用程序」。更新时退出并用 Finder 替换。 |

**升级前**，从托盘完全退出应用，备份外部书稿、图库和程序旁已有的 `user-data/`、`agent-data/`、`text-agent-data/`、`writing-studio-data/`。Windows 安装版与 2.2.4 起的便携版支持应用内更新。更早的便携版需手动解压覆盖并保留数据。旧预览版的作品库会在迁移前备份索引，降级前请读[迁移说明](CHANGELOG.md#300---2026-12-16)。

macOS 数据位于 Application Support。应用尚未经过 Apple 公证。首次打开若被拦截，请核对下载来源与发布页的 SHA-256，再到「系统设置 → 隐私与安全性」查看打开选项。Windows 也可能显示未识别发布者提示。

**账号与费用**　Studio 与 NovelAI 无隶属关系。本地整理和阅读可先用游客模式。在线生成需要自己的账号或兼容服务，可能产生费用。提示词、附件或书稿片段会随请求发送给你选择的服务商。使用前请了解 [NovelAI 服务条款](https://novelai.net/terms)及相应服务商的数据政策。

<a id="guide"></a>

## 教程与构建

[快速上手](docs/guide/zh-CN/quick-start.md) · [积木](docs/guide/zh-CN/blocks.md) · [画风探索](docs/guide/zh-CN/style-explore.md) · [翻译](docs/guide/zh-CN/translation.md) · [标签百科](docs/guide/zh-CN/tags-wiki.md) · [本地语义检索](docs/guide/zh-CN/rag.md) · [NAI Agent](docs/guide/zh-CN/nai-agent.md) · [画布](docs/guide/zh-CN/canvas.md) · [画廊](docs/guide/zh-CN/gallery.md) · [图像工具](docs/guide/zh-CN/image-tools.md) · [常见问题](docs/guide/zh-CN/faq.md)

从源码构建请先安装 Git LFS，使用 Flutter 3.47.7。Windows 需要 Visual Studio 2022 C++ 桌面开发工具和 NuGet。双平台构建与打包步骤见 [开发指南](DEVELOPMENT.md)。

<sub>截图由 3.0 的 Flutter 界面使用隔离演示数据实绘。示例画师名、提示词、额度和助手记录仅供演示。</sub>

## 致谢与许可

本项目从 [Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher)（MIT）独立发展。感谢 [Miint-Sunny](https://github.com/Miint-Sunny) 贡献 macOS 支持、画廊与生图改进及测试。请向[本仓库](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues)反馈本分支的问题。

画风选育借鉴了 [PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)（GPL-3.0）的算法思路，以 Dart 独立实现。感谢 QuickTagCloud 社区的法典整理者。助手基于 [Pi](https://github.com/earendil-works/pi)（MIT）。本项目采用 [MIT 许可](LICENSE)，随附数据、字体和组件另见[第三方声明](THIRD_PARTY_NOTICES.md)。
