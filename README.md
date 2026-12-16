<p align="center"><img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="210"></p>

<p align="center"><strong>简体中文</strong> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.en-US.md">English</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a></p>

<h1 align="center">NovelAI 生图启动器</h1>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>下载 3.0</b></a>　·　<a href="docs/guide/zh-CN/README.md"><b>教程目录</b></a>　·　<a href="docs/guide/zh-CN/quick-start.md"><b>第一次生图</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>更新日志</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>反馈问题</b></a></p>

**W.O.F NAI Studio** 是 Windows 和 macOS 上的非官方 NovelAI 生图客户端。写提示词、调画师权重、用参考图控制角色、局部重绘和整理原图，都可以在同一个窗口完成。

**使用前**　在线生图需要自己的 NovelAI 账号或兼容服务。游客可以先逛图库、查标签、整理积木。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/zh/hero-dark.webp">
  <img src="docs/images/readme/zh/hero.webp" alt="生图页和无限画布" width="100%">
</picture>

<p align="center"><sub>左侧设置模型、提示词和角色，中间对比出图，右侧查看生成历史。</sub></p>

## 生图功能一览

| 功能 | 可以做什么 |
| --- | --- |
| **[文生图与多角色](docs/guide/zh-CN/generation.md)** | 选择 V5 或 V4.5，分开写背景和每个角色的外貌、动作与位置。生成前查看预计消耗。 |
| **[提示词与积木](docs/guide/zh-CN/blocks.md)** | 自动补全、查词、翻译和调权重。把角色、衣服、场景分开保存，固定、顺序或随机组合。 |
| **[画师串与画风探索](docs/guide/zh-CN/style-explore.md)** | 看画师样图，组合多位画师的标签。选喜欢的成图，锁定或排除某位画师，继续试下一轮。 |
| **[参考图与后期](docs/guide/zh-CN/references.md)** | 用图生图保留大致构图，用 V4 / V4.5 的 Vibe 借鉴色调，用精准参考指定人物或服装。画完还能局部重绘、提线、去背景和放大。 |
| **[画布与本地图库](docs/guide/zh-CN/gallery.md)** | 并排比较多批结果，按日期、提示词或相似图找回原图。图片带有生成信息时，一键读回参数。 |
| **[NAI Agent](docs/guide/zh-CN/nai-agent.md)** | 让助手查标签、拆解长提示词、设计多组分镜。可逐项查看修改内容和云端操作的费用。 |

## 文生图、多角色与提示词翻译

**画一张两个人在雨夜等车的图。** 主提示词只写车站、雨夜、人数和镜头。给左边的人单独写红外套，给右边的人写蓝伞，在位置面板拖出两人的站位。遇到不确定的英文标签，可以直接看释义、常用搭配和例图，也可以给整段提示词加上对照译文。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/tag-expansion.webp"><img src="docs/images/readme/zh/tag-expansion.webp" alt="标签搜索、关联词和示例" width="100%"></a><br><sub>标签搜索、关联词和示例</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/translation.webp"><img src="docs/images/readme/zh/translation.webp" alt="提示词翻译" width="100%"></a><br><sub>提示词翻译</sub></td>
  </tr>
</table>

[生图参数与多角色构图](docs/guide/zh-CN/generation.md) · [自动补全与标签百科](docs/guide/zh-CN/tags-wiki.md) · [提示词翻译](docs/guide/zh-CN/translation.md)

## 提示词积木与画风探索

**给同一个角色试三套衣服。** 把外貌存成固定积木，另建一个顺序积木，依次放入雨衣、毛衣和制服。每次发起生成只换一套。想比较画风时，锁住服装，把画师换成随机积木。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/blocks-library.webp"><img src="docs/images/readme/zh/blocks-library.webp" alt="带预览的积木库" width="100%"></a><br><sub>带预览的积木库</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/online-codex.webp"><img src="docs/images/readme/zh/online-codex.webp" alt="法典图鉴与 Tag 中转站" width="100%"></a><br><sub>法典图鉴与 Tag 中转站</sub></td>
  </tr>
</table>

**把喜欢的画师组合存下来。** 在法典图鉴里挑样图，把画师标签送到 Tag 中转站调权重。进入画风探索，固定种子后比较不同组合，选几张满意的图继续选育。最后把画师串、负面词和参数一起存成画风积木。

<a href="docs/images/readme/zh/explore-evolution.webp"><img src="docs/images/readme/zh/explore-evolution.webp" alt="候选图、进化线与画师权重" width="100%"></a>

[提示词积木](docs/guide/zh-CN/blocks.md) · [法典图鉴与在线画廊](docs/guide/zh-CN/codex.md) · [画风探索与选育](docs/guide/zh-CN/style-explore.md)

## 参考图、局部重绘与放大

**保留角色，换一件外套。** 在 V5 里把设定图设为角色参考，再单独放一张服装参考图。只想修袖口时，可以在成图上画一小块蒙版，重绘后按住空格对照原图。定稿后再选本机或云端放大。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/refs-precise.webp"><img src="docs/images/readme/zh/refs-precise.webp" alt="精准参考的类型与强度" width="100%"></a><br><sub>精准参考的类型与强度</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/tools-inpaint.webp"><img src="docs/images/readme/zh/tools-inpaint.webp" alt="局部重绘编辑器" width="100%"></a><br><sub>局部重绘编辑器</sub></td>
  </tr>
</table>

[图生图、Vibe 与精准参考](docs/guide/zh-CN/references.md) · [局部重绘、导演工具与放大](docs/guide/zh-CN/image-tools.md) · [无限画布与历史记录](docs/guide/zh-CN/canvas.md)

## 本地图库、参数复用与 AI 助手

**从一张旧图继续画。** 用时间尺跳到某天，或建立本地索引后按画面找相似图。打开带生成信息的原图，点「复用参数」。再让助手列出三种光线写法，逐条核对后挑一版试画。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/gallery.webp"><img src="docs/images/readme/zh/gallery.webp" alt="本地画廊与参数复用" width="100%"></a><br><sub>本地画廊与参数复用</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/gen-agent.webp"><img src="docs/images/readme/zh/gen-agent.webp" alt="画布旁的图像助手" width="100%"></a><br><sub>画布旁的图像助手</sub></td>
  </tr>
</table>

[本地画廊与参数复用](docs/guide/zh-CN/gallery.md) · [本地语义检索与以图搜图](docs/guide/zh-CN/rag.md) · [NAI Agent 图像助手](docs/guide/zh-CN/nai-agent.md)

## 扩展功能

3.0 新增故事工坊、私人书架、游戏库与游戏工坊。可以编辑 Markdown 手稿、导出 EPUB，或把自己的立绘和背景放进可存档的分支故事。

[故事工坊与私人书架](docs/guide/zh-CN/writing.md) · [游戏库与游戏工坊](docs/guide/zh-CN/games.md)

<a id="guide"></a>

## 教程目录

**[查看全部教程和学习顺序](docs/guide/zh-CN/README.md)**

| 功能 | 教程 |
| --- | --- |
| **从安装到第一张图** | [安装与首次生图](docs/guide/zh-CN/quick-start.md) · [生图参数与多角色构图](docs/guide/zh-CN/generation.md) · [无限画布与历史记录](docs/guide/zh-CN/canvas.md) |
| **写提示词，探索画风** | [自动补全与标签百科](docs/guide/zh-CN/tags-wiki.md) · [提示词翻译](docs/guide/zh-CN/translation.md) · [提示词积木](docs/guide/zh-CN/blocks.md) · [法典图鉴与在线画廊](docs/guide/zh-CN/codex.md) · [画风探索与选育](docs/guide/zh-CN/style-explore.md) |
| **控图、修图与管理作品** | [图生图、Vibe 与精准参考](docs/guide/zh-CN/references.md) · [局部重绘、导演工具与放大](docs/guide/zh-CN/image-tools.md) · [本地画廊与参数复用](docs/guide/zh-CN/gallery.md) · [本地语义检索与以图搜图](docs/guide/zh-CN/rag.md) |
| **助手与扩展功能** | [NAI Agent 图像助手](docs/guide/zh-CN/nai-agent.md) · [故事工坊与私人书架](docs/guide/zh-CN/writing.md) · [游戏库与游戏工坊](docs/guide/zh-CN/games.md) |
| **更新与排障** | [费用、备份与常见问题](docs/guide/zh-CN/faq.md) |

<a id="install"></a>

## 下载与升级

**[正式版下载](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)**　·　[费用、备份与常见问题](docs/guide/zh-CN/faq.md)

| 系统 | 文件名末尾 | 怎么用 |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | 推荐。安装到当前用户目录，创建快捷方式。 |
| Windows 10 / 11 x64 | `_Portable.zip` | 解压到独立目录，打开 `nai_launcher.exe`。 |
| macOS 13.5+，Apple 芯片和 Intel | `_macOS_3.0.0_Portable.zip` | 解压后将应用移入「应用程序」。更新时退出并用 Finder 替换。 |

<sub>截图使用 3.0 实际界面和演示数据，画师名、提示词、余额及对话仅供示意。</sub>

从源码构建请先安装 Git LFS，使用 Flutter 3.47.7。Windows 需要 Visual Studio 2022 C++ 桌面开发工具和 NuGet。双平台构建与打包步骤见 [开发指南](DEVELOPMENT.md)。

## 致谢与许可

本项目从 [Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher)（MIT）独立发展。感谢 [Miint-Sunny](https://github.com/Miint-Sunny) 贡献 macOS 支持、画廊与生图改进及测试。请向[本仓库](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues)反馈本分支的问题。

画风选育借鉴了 [PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)（GPL-3.0）的算法思路，以 Dart 独立实现。感谢 QuickTagCloud 社区的法典整理者。助手基于 [Pi](https://github.com/earendil-works/pi)（MIT）。本项目采用 [MIT 许可](LICENSE)，随附数据、字体和组件另见[第三方声明](THIRD_PARTY_NOTICES.md)。
