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

<h1 align="center">NovelAI 生图启动器</h1>

<h3 align="center">画一张图，写一本书，做一场可以重来的冒险</h3>

<p align="center">
  <a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><img src="https://img.shields.io/github/v/release/z15087716457-stack/W.O.F_NAI_Launcher?label=%E4%B8%8B%E8%BD%BD&color=2f80ed" alt="下载"></a>
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20x64-0078D4?logo=windows11&logoColor=white" alt="Windows">
  <img src="https://img.shields.io/badge/macOS-13.5%2B%20Universal-000000?logo=apple&logoColor=white" alt="macOS">
  <img src="https://img.shields.io/badge/%E7%95%8C%E9%9D%A2-%E7%AE%80%E4%B8%AD%20%2F%20%E7%B9%81%E4%B8%AD%20%2F%20EN%20%2F%20%E6%97%A5%E6%9C%AC%E8%AA%9E%20%2F%20%ED%95%9C%EA%B5%AD%EC%96%B4-555" alt="五种界面语言">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT"></a>
</p>

<p align="center"><a href="#install"><b>下载 3.5</b></a>　·　<a href="#start"><b>生图三步上手</b></a>　·　<a href="#ideas"><b>能做什么</b></a>　·　<a href="#guide"><b>教程目录</b></a>　·　<a href="CHANGELOG.md#350---2027-01-01"><b>更新日志</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>反馈问题</b></a></p>

**W.O.F NAI Studio** 是 Windows 与 macOS 上的第三方 NovelAI 生图启动器。左边写提示词、选模型和参考图，中间在无限画布上对比新图，右边翻看历史记录。常用的角色和画风可以存成积木，下次直接取用。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/zh/hero-dark.webp">
  <img src="docs/images/readme/zh/hero.webp" alt="生图页和无限画布" width="100%">
</picture>

> 这是非官方项目，与 NovelAI 无关。请使用你自己的 NovelAI 账号，并遵守 [NovelAI 服务条款](https://novelai.net/terms)。

<a id="install"></a>

## 下载

在 [Releases](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest) 选择适合自己电脑的安装包。

| 文件 | 适合谁 |
| --- | --- |
| `WOF_NAI_Studio_Windows_3.5.0_Setup.exe` | **大多数 Windows 用户选这个。** 装到当前用户目录，不需要管理员权限，带开始菜单和桌面快捷方式。 |
| `WOF_NAI_Studio_Windows_3.5.0_Portable.zip` | 想放在指定文件夹、U 盘或多台电脑之间随身携带，解压后运行 `nai_launcher.exe`。 |
| `WOF_NAI_Studio_macOS_3.5.0_Portable.zip` | macOS 13.5 及以上的 Apple 芯片和 Intel Mac 通用包。 |

两种 Windows 版本都支持应用内更新。Mac 版解压后移入「应用程序」，更新时退出并用 Finder 替换。升级前请备份应用数据、自定义图库与外部书稿，详见[备份与迁移](docs/guide/zh-CN/faq.md)。

> **首次运行**　Windows 安装包暂未正式签名，Mac 版暂未经 Apple 公证。发布页附有 SHA-256 校验文件。如遇系统提示，请先核对下载来源和校验值。

<a id="new"></a>

## 3.5 新增了什么

**侧栏助手**　让助手先查标签，再修改提示词。工作时可以看到最近几步，完成后点击回复上方的用时，就能回看它查过的词、参考图和中间回复。上翻阅读时，新消息不会把你拉回底部。

**提示词与角色**　分行看清删了哪些词、加了哪些词，也可以直接复制修改后的全文。只想比较最近一次单项修改？撤销后，只要草稿没有再变，就能重做。角色位置也能切换到原位对照。

**四个新视角**　在《海平面以下》从海堤切到旧城天台，抬头看六百八十米高处的海。在《温床》看花冠舒展，再等几秒，脚下的脂海也会随之起伏。现在有 13 景支持双视角。

> **升级前请先保存想保留的探索图。** 首次升级和此后每次启动都会清理上次未点喜欢的画风探索图。已喜欢的图片、偏好学习记录和另存到画廊的作品会保留。

<a id="stories"></a>

<table>
  <tr>
    <td width="50%"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="故事工坊" width="100%"></a></td>
    <td width="50%"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="私人书架" width="100%"></a></td>
  </tr>
  <tr>
    <td valign="top"><b><a href="docs/guide/zh-CN/writing.md">故事工坊</a></b><br>打开本地 Markdown 书稿，整理大纲和设定。主笔能接着写，资料员能翻前文查证。多章改稿可以逐章对比，想采用哪几章由你定。</td>
    <td valign="top"><b><a href="docs/guide/zh-CN/writing.md">私人书架</a></b><br>只把选中的书放上书架，继续改稿也能读上一版。阅读器记住进度和书签，支持六种纸张。书稿可导出 TXT 或 EPUB。</td>
  </tr>
  <tr>
    <td width="50%"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="游戏工坊" width="100%"></a></td>
    <td width="50%"><a href="docs/images/studio/game-play.png"><img src="docs/images/studio/game-play.png" alt="游戏库" width="100%"></a></td>
  </tr>
  <tr>
    <td valign="top"><b><a href="docs/guide/zh-CN/games.md">游戏工坊</a></b><br>在剧情图上连接场景、选项和结局，给选择加条件和后果。缺一张背景或立绘，可以发出美术委托，从生图画布或图库挑图交稿。</td>
    <td valign="top"><b><a href="docs/guide/zh-CN/games.md">游戏库</a></b><br>导入角色卡或自己写开场，让 NovelAI 或 Pi 主持。立绘、表情、音乐和音效能随剧情变。回到旧存档换个选择，原来的结局也能留下。</td>
  </tr>
</table>

<sub>界面截图使用演示数据，余额、提示词与对话仅供示意。部分功能配图沿用早期版本。</sub>

**试玩和分享**　试玩用的是副本，试着把商店买空也不会影响正式存档。预先写好的分支可以离线玩。游戏包交给玩家，项目文件留着继续制作。Windows 版可导入和导出 [wof-game/1 项目](tool/game_workshop/README.md)，请只打开来源可信的项目。

[写作与阅读](docs/guide/zh-CN/writing.md) · [游戏制作与试玩](docs/guide/zh-CN/games.md) · [完整更新日志](CHANGELOG.md#350---2027-01-01)

<a id="start"></a>

## 生图三步上手

1. **登录**　使用自己的 NovelAI 账号、API Token 或兼容服务。也可以先以游客身份逛图库、查标签。
2. **生成**　在左侧选模型、写提示词，核对预计消耗，点「生成」或按 `Ctrl+Enter`。新图会按批次铺在中间的无限画布上。
3. **接着画**　常用的画师组合、人物设定可以存成积木。下次在画廊打开带生成信息的原图，点「复用参数」，就能从这一张继续改。

更详细的步骤见 [快速上手](docs/guide/zh-CN/quick-start.md)。

<a id="ideas"></a>

## 能做什么

[积木](#mixes) · [画风探索](#styles) · [查画师](#codex) · [图像助手](#assistant) · [图库](#archive) · [修图](#editing)

<a id="images"></a>

### 文生图与多角色构图

**写提示词**　边写边查[标签和例图](docs/guide/zh-CN/tags-wiki.md)，整段提示词也能[逐词对照翻译](docs/guide/zh-CN/translation.md)。想画两个人在雨夜等车，可以[分开设置两人的外貌、动作和位置](docs/guide/zh-CN/generation.md)，让左边的人撑伞，右边的人跑来躲雨。

**费用估算**　尺寸、张数或步数变了，预计消耗也会更新。V5 电池电量快用完时会提醒你，切换到 Anlas 前可以先确认。实际扣费以服务端为准。

### 无限画布、折叠侧栏和 27 种动态背景

<img src="docs/images/readme/zh/channel-themes.webp" alt="27 景画布背景主题全景" width="100%">

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/hero-collapsed.webp" alt="左右栏折叠与毛玻璃浮岛"></td>
    <td width="50%"><img src="docs/images/readme/zh/channel.webp" alt="画布显示设置弹层"></td>
  </tr>
  <tr>
    <td>
      <b>折叠侧栏</b><br>把左右栏拖到屏幕边缘，给画布腾出空间。左边的小工具栏能换模型、锁种子和生成，右边能看最近 4 张图。
    </td>
    <td>
      <b>27 种动态背景</b><br>有 22 种实时渲染的场景和 5 种字符画。可以每次打开都随机换一景，也能单独调侧栏的透明度。
    </td>
  </tr>
</table>

**并排挑图**　在[无限画布](docs/guide/zh-CN/canvas.md)上钉住最喜欢的一张，新图出来就放在旁边比。缩小看整套图的配色，放大看眼神和发丝。

生成结果按批次铺在可无限平移缩放的画布上（滚轮平移、`Ctrl+滚轮` 缩放、WASD 导航、按住空格对比局部重绘前原图）。→ [画布教程](docs/guide/zh-CN/canvas.md)

<a id="mixes"></a>

### 提示词积木，写一次，反复用

<img src="docs/images/readme/zh/blocks-library.webp" alt="积木库" width="100%">

画师、服装、角色设定和常用词都能单独保存。3.0 可以插入一整块，保留原来的搭配和抽取方式，也可以只插入普通文字，随手改几个词。

- **固定**　同一个角色的发型、瞳色、小发夹，每次都带上。
- **顺序**　衣服一套套轮换。比如一次生成四张，四张都穿同一套，下一批再换装。
- **随机**　按数量和出现概率抽场景、天气或小道具。喜欢这次的街景，就锁住它，只让天气继续变。

**整套画风也能存。** 一个积木可以带上负面词、生图参数和多张预览。长提示词还能拆成临时块，单独修改、对比，喜欢再另存。

**换个玩法**

- **给一个人挑衣服，也给一件衣服挑人。** 同一个女孩穿上棒球服、晚礼服和宽大的雨衣，就是一页换装图鉴。反过来，让你笔下的角色都穿上同款围裙，照片排在一起，就像咖啡店墙上的员工照。
- **旅行照里藏个小彩蛋。** 行程排好了，早上逛花市，下午去海边，晚上坐电车。天气随机，橘猫偶尔才入镜。说不定最让你想画下一张的，是那只跟着她上了末班车的猫。
- **没灵感时，抽个故事开头。** 职业、地点和动作各抽一个。「骑士」「深夜便利店」「挑关东煮」，光是想象他戴着铁手套夹萝卜，就有画面了。

→ [提示词积木](docs/guide/zh-CN/blocks.md)

<a id="styles"></a>

### 画风探索

找到喜欢的画风后，用同一套画师组合画一整个系列。也可以固定同一个角色，看看他在不同画风里是什么样。

- 选一个偏好库，加入画师积木，按需补充画风词。在「画面设置」里固定场景。不同偏好库可以共用同一个场景。
- 从「自动」开始。想多看几种搭配，切到「探索」。想沿着喜欢的方向细调，切到「收敛」。
- 确认预计消耗后，按 Enter 生成一张。喜欢就按 L，不合意就点「不喜欢」。拿不准可以跳过，跳过不计为负面反馈。
- 按住空格对照上次喜欢的图，按 R 查看配方，按 S 保存到本地图库。

**换个玩法**

- **同一个场景，能画出几种味道？** 都是女孩坐在海边，淡淡的水彩像旅行手账，鲜亮的色块配上粗线条像夏日汽水广告，换成浓郁的蓝紫色厚涂，又像一张专辑封面。

<table>
  <tr>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c01.jpg"><img src="assets/images/explore-example-c01.jpg" alt="薄荷绿色遗迹中的小小身影" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c04.jpg"><img src="assets/images/explore-example-c04.jpg" alt="深蓝水边的白裙" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c12.jpg"><img src="assets/images/explore-example-c12.jpg" alt="粉色背景与夸张的透视" width="100%"></a></td>
  </tr>
</table>

<p align="center"><sub>Studio 内置画风示例</sub></p>

→ [画风探索与选育](docs/guide/zh-CN/style-explore.md)

<a id="codex"></a>

### 法典图鉴与 Tag 中转站

<img src="docs/images/readme/zh/online-codex.webp" alt="在线画廊 · 法典图鉴" width="100%">

在线画廊里的**法典图鉴**收录了社区整理的单画师例图、画风组合、光影和构图参考。喜欢一位画师的线条，又喜欢另一位的配色？两位可以放在一起试，也能调节各自的比重。

- **单画师检视器**　点开画师就能对比不同模型的例图，查看常用权重、V5 还原度评估，找到相似画师和包含这位画师的组合。
- **Tag 中转站**　把喜欢的画师和标签放在一起，调权重、换顺序、去掉重复项。可以切换 NAI 和 SD 格式，替换或追加到提示词，也能直接存成积木。

→ [法典图鉴与在线画廊](docs/guide/zh-CN/codex.md)

### 轻量翻译、标签扩展与标签百科

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/translation.webp" alt="提示词双语翻译"></td>
    <td width="50%"><img src="docs/images/readme/zh/tag-expansion.webp" alt="标签扩展"></td>
  </tr>
  <tr>
    <td>
      <b>提示词翻译</b><br>轻量翻译默认开启，在 Tag 下方显示本地精确匹配的译名。点击翻译图标可隐藏或显示。翻译块保留模型翻译和双向编辑。 → <a href="docs/guide/zh-CN/translation.md">教程</a>
    </td>
    <td>
      <b>自动补全与关联标签</b><br>边打字边看释义和拼写建议。<code>Ctrl+单击</code> 查词，<code>Ctrl+拖选</code> 看经常一起出现的标签。Mac 上用 <code>⌘</code>。 → <a href="docs/guide/zh-CN/tags-wiki.md">教程</a>
    </td>
  </tr>
</table>

<img src="docs/images/readme/zh/wiki.webp" alt="标签百科" width="100%">

**标签百科**　不确定两个相近的词差在哪儿？内置的 Danbooru Wiki 可以离线查释义和常见搭配。还可以按需加载例图，把合适的词直接加入积木。

### 本地语义检索（RAG）与以图搜图

<img src="docs/images/readme/zh/settings-rag.webp" alt="语义检索设置" width="100%">

可选的 EmbeddingGemma 2 在本机建立索引。标签、百科、积木和图库可以分开选。比如想画「雨后的街道」，可以用这句话找英文标签、常用积木和以前画过的图。建好对应索引后，助手也能跨库搜索。

**找回以前的画**　还记得那张「夜里亮着灯的便利店」吗？忘了文件名也没关系，凭这句话或聊天里的一张缩略图就能[找相似图](docs/guide/zh-CN/rag.md)。原图还留着生成信息的话，点[复用参数](docs/guide/zh-CN/gallery.md)就能接着画。

<a id="assistant"></a>

### NAI Agent 图像助手

<table>
  <tr>
    <td width="50%"><img src="docs/images/studio/agent-zh-tools.png" alt="查询标签时的侧栏" width="100%"></td>
    <td width="50%"><img src="docs/images/studio/agent-zh-reply.png" alt="点击用时可回看过程" width="100%"></td>
  </tr>
</table>

<sub>3.5 侧栏实绘，使用同一段示例对话。左图正在查询标签，右图显示最终建议。</sub>

在生图页和画风探索页都能打开 **NAI Agent**。内置 Pi 1.12.0，连接自己配置的模型后，可以请它改写提示词、查标签、拆分积木、整理图库或准备参考图。

- **查阅过程**　CodeMode 会区分脚本中预计的调用与实际执行结果。点击用时展开整轮记录，再点击工具行即可检查详情。
- **核对改动**　差异卡标出改了哪些词，位置卡展示角色站位，批量整理图库前可以先看涉及哪些图。
- **权限与费用**　支持只读、询问、自动和完全权限。助手发起生图或云端图像处理时，每次都要你确认价格卡，估算为零也一样。
- **提示词组卡**　试装、表情或分镜可以一次列出多个方案。每一幕都能单独改提示词、角色位置和参数。「导入」带回提示词，点某一幕的「生成」会发起该图的单张生成。
- **长对话与扩展**　长对话可以跳回以前的消息。还支持 Skill、MCP 服务器和 CodeMode。

**让助手想下一幕**　你画了女孩跑进车站，又画了她坐上末班车。中间缺一张，怎么让人看出她有多赶？可以请 [NAI Agent](docs/guide/zh-CN/nai-agent.md) 想几种画面，写成提示词。也许只要画一把被她忘在长椅上、还在滴水的伞。

**写小说，做游戏**　谁捡到了那把伞？在[故事工坊](docs/guide/zh-CN/writing.md)里接着写，放到私人书架上读。也可以把车站背景和人物立绘放进[游戏工坊](docs/guide/zh-CN/games.md)，配上对白和声音，让玩家决定把伞交到失物招领处，还是带着伞去找失主。

<sub>AI 助手需另接模型服务，费用按所选服务计算。</sub>

→ [NAI Agent 教程](docs/guide/zh-CN/nai-agent.md)

<a id="archive"></a>

### 本地画廊与在线画廊

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/gallery.webp" alt="本地画廊"></td>
    <td width="50%"><img src="docs/images/readme/zh/online.webp" alt="在线画廊"></td>
  </tr>
</table>

- **本地画廊**　按日期、文件名、人物或提示词找图，支持网格、瀑布流和等高的火车流。可以用嵌套收藏集分组，双图对比、播放幻灯片，或从删除池找回误删的图。浏览目录和新图保存位置分开管理。
- **时间尺与参数复用**　右侧时间尺能从年月放大到某个时刻，悬停预览，点击跳转。打开原图可以读回模型、提示词和种子。缺少生成信息时，「复用参数」旁会显示原因。
- **在线画廊**　除原生**法典图鉴**外，还支持 **AI TAG、Danbooru、Safebooru、Gelbooru**，提供多图逐页参数读取、排行榜、收藏作者、黑名单与一键发送到生图页。

→ [画廊教程](docs/guide/zh-CN/gallery.md)

<a id="editing"></a>

### 参考图、导演工具、局部重绘与放大

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/zh/tools-inpaint.webp" alt="局部重绘"></td>
    <td width="50%"><img src="docs/images/readme/zh/tools-upscale.webp" alt="放大"></td>
  </tr>
</table>

**参考图与修图**　用[参考图](docs/guide/zh-CN/references.md)帮角色保持原来的长相，想修一只手就只重画那一小块。一张竖图也可以[向两侧扩成电脑壁纸](docs/guide/zh-CN/image-tools.md)，或去掉背景做透明立绘。

- **图生图与参考图**　草稿能帮你定构图。V4 和 V4.5 可用 Vibe 借鉴颜色和笔触，V4.5 和 V5 支持精准参考。V5 还能单独参考服装，给角色换外套时可以分别指定人物和衣服。
- **导演工具**　背景移除、杂线清理、线稿提取、草图化、上色、表情修复及本机像素对齐。
- **局部重绘**　画笔、智能魔棒、选区、仿制图章与图层齐全的全屏编辑器，画完直接“应用并生成”。
- **放大**　NovelAI 提供云端 2× 放大。也能用本机 Real-ESRGAN，或在兼容的 Windows 设备上选 RTX Video、SeedVR2。本机处理不消耗 Anlas。

同时挂上两种参考时，精准参考优先。V5 局部重绘时会暂停精准参考。

→ [图生图、Vibe 与精准参考](docs/guide/zh-CN/references.md) · [图像工具教程](docs/guide/zh-CN/image-tools.md)

<a id="desktop"></a>

### 还有这些

- **模型选择**　支持 V1 至 V4.5 以及 V5。可以分开写背景和每个角色的提示词，为角色指定位置。支持透明背景的模型还能直接画立绘。
- **生图草稿备份**　默认保留最近七天内最新的 50 份。可以在存储维护里查看占用和清理备份。
- **独立资源小窗**　本地画廊、积木、Vibe 与精准参考可独立打开、置顶、一键唤回与自动避让主窗弹窗，拖回创作区即可使用。
- **创作统计**　从日历翻回某天的图，查看常用画师、模型和 Anlas 消耗。写作和互动冒险各有自己的统计，能看每日趋势、导出 CSV，还能把一年的创作记录做成藏书票。
- **外部助手与 Krita**　在「设置 → 桥接与集成」可以复制接管说明，交给外部助手。它可以只帮你处理一个项目，也可以跨工作区查资料、准备生图草稿。最后由你在 Studio 里点生成。Krita 联动可以单独开启。
- **桌面体验细节**　80%–150% 统一界面缩放、Windows 开机自启与旧版安装目录一键迁移、`F1` 可自定义快捷键、五种界面语言与浅色 / 深色主题。

## 隐私与网络

- **在本机处理**　浏览和整理本地图库、建立语义索引和本机放大都在你的电脑上完成。首次使用部分工具时需要下载模型或运行环境。
- **发给服务商的内容**　在线生图会把提示词、生成参数和生效的参考图发给所选服务。使用远程翻译或助手时，相关文字、对话或引用的图片会发给你配置的模型服务，费用由该服务另计。
- **其他联网功能**　在线画廊、法典图鉴、检查更新和下载可选组件都需要联网。
- 自动翻译默认关闭。可选的 Danbooru 在线关联标签仅发送相关标签，不发送完整提示词。

更多说明见 [常见问题](docs/guide/zh-CN/faq.md)。

<a id="guide"></a>

## 教程目录

**[打开全部 16 篇教程](docs/guide/zh-CN/README.md)**

| 教程 | 内容 |
| --- | --- |
| [安装与首次生图](docs/guide/zh-CN/quick-start.md) | 选安装包、登录、选择模型、核对预计消耗，保存原图再改一版 |
| [生图参数与多角色构图](docs/guide/zh-CN/generation.md) | 分开写场景和人物，调整位置、尺寸、步数、种子与负面词 |
| [无限画布与历史记录](docs/guide/zh-CN/canvas.md) | 并排看不同批次，固定样片，收起侧栏，对比重绘前后 |
| [自动补全与标签百科](docs/guide/zh-CN/tags-wiki.md) | 从一个词查别名、常用搭配和例图，整理成词组 |
| [提示词翻译](docs/guide/zh-CN/translation.md) | 本地 Tag 译名与翻译块 |
| [提示词积木](docs/guide/zh-CN/blocks.md) | 固定角色、按顺序换装、随机抽取背景，保存整套画风 |
| [法典图鉴与在线画廊](docs/guide/zh-CN/codex.md) | 看画师样图，在 Tag 中转站拼串、调权重、送回生图页 |
| [画风探索](docs/guide/zh-CN/style-explore.md) | 用偏好库比较画风、调整方向和保存图片 |
| [图生图、Vibe 与精准参考](docs/guide/zh-CN/references.md) | 按需求选底图、画风、角色或服装参考，检查哪些输入会生效 |
| [局部重绘、导演工具与放大](docs/guide/zh-CN/image-tools.md) | 画蒙版、扩图、提取线稿，选择本机或云端放大 |
| [本地画廊与参数复用](docs/guide/zh-CN/gallery.md) | 添加图片目录，按日期和提示词找图，读回生成信息 |
| [本地语义检索与以图搜图](docs/guide/zh-CN/rag.md) | 配置运行环境，按需建索引，用描述或样图查旧作 |
| [NAI Agent 图像助手](docs/guide/zh-CN/nai-agent.md) | 配置模型和权限，审查提示词改动，用组卡比较多套方案 |
| [故事工坊与私人书架](docs/guide/zh-CN/writing.md) | 打开 Markdown 书稿、对照修订、上架阅读或导出 |
| [游戏库与游戏工坊](docs/guide/zh-CN/games.md) | 玩一局角色扮演，给自己的插画做一段可回溯的分支剧情 |
| [费用、备份与常见问题](docs/guide/zh-CN/faq.md) | 升级旧版、迁移目录、核对用量、排查登录和安装问题 |

<details>
<summary><b>从源码构建</b></summary>

Windows 需要 Windows 10/11 x64、Flutter 3.47.7（见 `tool/flutter-sdk.json`）、Visual Studio 2022 的“使用 C++ 的桌面开发”、Git LFS 和 NuGet CLI。macOS 通用包构建说明见 [DEVELOPMENT.md](DEVELOPMENT.md#macos-通用包)。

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
- 本项目以 [MIT License](LICENSE) 开源。随附的数据、字体和组件遵循各自许可，详见 [第三方声明](THIRD_PARTY_NOTICES.md)。
