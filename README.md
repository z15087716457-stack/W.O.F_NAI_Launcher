<p align="center"><img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="210"></p>

<p align="center"><strong>简体中文</strong> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.en-US.md">English</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a></p>

<h1 align="center">NovelAI 生图启动器</h1>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>下载 3.0</b></a>　·　<a href="docs/guide/zh-CN/README.md"><b>教程目录</b></a>　·　<a href="docs/guide/zh-CN/quick-start.md"><b>第一次生图</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>更新日志</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>反馈问题</b></a></p>

**W.O.F NAI Studio** 是一款适用于 Windows 和 macOS 的非官方 NovelAI 生图启动器。你可以从一个简单的想法开始画，也可以打开以前的作品，沿用喜欢的画风，给同一个角色换衣服、换场景，接着画下一张。

在线生图需要自己的 NovelAI 账号或兼容服务。暂时不登录，也可以先整理电脑里的图片、查标签、保存常用提示词。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/zh/hero-dark.webp">
  <img src="docs/images/readme/zh/hero.webp" alt="生图页和无限画布" width="100%">
</picture>

<p align="center"><sub>左侧设置模型、提示词和角色，中间对比出图，右侧查看生成历史。</sub></p>

<a id="ideas"></a>

## 用 Studio 可以画些什么？

| 想做的事 | 例如 |
| --- | --- |
| **[把脑海里的画面画出来](#images)** | 画两个人在雨夜等车。一个穿红外套，另一个撑蓝伞，分别写他们的动作和站位。 |
| **[找到自己喜欢的画风](#styles)** | 同一张人物设定，看看画成轻快的漫画、柔和的水彩或浓重的厚涂分别是什么感觉。 |
| **[给角色画一整套图](#mixes)** | 把人物外貌保存下来，轮流换上日常服、礼服和雨衣，做一页换装图鉴。 |
| **[修细节、扩图、去背景](#editing)** | 修一只画坏的手，把竖图两侧补成桌面壁纸，或者去掉背景做透明立绘。 |
| **[翻出旧图接着画](#archive)** | 只记得「夜里亮着灯的便利店」也能按画面找图。原件还带生成信息，就能读回当时的设置。 |
| **[让助手帮忙想下一张](#assistant)** | 发给助手两张图，请它想想中间发生了什么，写出几个可以直接拿去画的方案。 |
| **[用插画讲故事](#stories)** | 给原创角色写小说，或把现成的背景和立绘放进游戏，让朋友自己选结局。 |

<a id="images"></a>

## 把脑海里的画面画出来

你可以直接写下想画的场景。想让雨后的路面映出灯光，输入「倒影」就能查相关的英文标签、释义和例图。整段提示词也能对照翻译，以后想把夜晚换成清晨，能很快找到该改的那几个词。

两个人同框时，可以把车站、天气写在一起，再给每个人单独写长相、衣服和动作。把穿红外套的人放在左边，撑蓝伞的人放在右边。想画两人重逢的一刻，就让其中一个回头。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/tag-expansion.webp"><img src="docs/images/readme/zh/tag-expansion.webp" alt="标签搜索、关联词和示例" width="100%"></a><br><sub>标签搜索、关联词和示例</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/translation.webp"><img src="docs/images/readme/zh/translation.webp" alt="提示词翻译" width="100%"></a><br><sub>提示词翻译</sub></td>
  </tr>
</table>

<details>
<summary>提示词翻译、标签用法和两个人物串色时的处理</summary>

### 把「空气很潮湿」换成画面里看得见的东西

输入「雨后，站台上的灯一直亮到脚边」，你想到的可能有三种画面。地面有水，看得到灯的倒影。空气中有雾，灯周围有一圈散开的光。镜头上有水珠，远处的车灯虚成一片。给这三种画面分别留一个版本，就有了第一组可以对照的提示词。

~~~text
rain, puddle, reflection, wet pavement
mist, backlighting, light rays
water droplets, out of focus, bokeh
~~~

在标签上按 Ctrl 单击（Mac 用 ⌘）查别名和解释，拖选一组词查常用搭配。打开小百科的示例和反例，确认它指的是镜头上的水滴，还是人物头发上的水滴。喜欢的词用 Shift 单击收进积木。忘了具体英文时，还能在建好本地索引后用中文找相近的标签。

**一个容易忽略的玩法**　把这三组词拿到晴天去试。删掉雨，单留倒影，有时能得到低潮的海滩或刚洒过水的街道。删掉夜晚，保留逆光和薄雾，站台又可能像清晨。这样存下来的积木，下一次画夏日泳池也用得上。

### 两个人物互相串色时，顺着提示词找原因

先停用右边角色，检查左边的人还会不会拿蓝伞。会的话，在主提示词和固定块里找伞的描述。单人没问题，恢复第二个人才混在一起，就把两人的位置锚点拉开，试着把颜色和物件写在同一个角色框里。物品也能用角色框定位，例如左侧摆一台亮着的自动售货机，右侧只留一个等车的人。

长提示词可以在英文下方逐项显示译文，改动几个词只补译那几处。遇到 V5 的长句或分区提示词，保留原文对照。想整体换一种说法时切到翻译块，先看反译出来的英文，再决定要不要采用。

</details>

[生图参数与多角色构图](docs/guide/zh-CN/generation.md) · [自动补全与标签百科](docs/guide/zh-CN/tags-wiki.md) · [提示词翻译](docs/guide/zh-CN/translation.md)

<a id="styles"></a>

## 找到自己喜欢的画风

看到喜欢的画风，可以先在「法典图鉴」里翻画师例图。喜欢这位画师的线条，又喜欢另一位的用色？把两个名字放进同一组提示词，就能试试他们的风格碰在一起会画出什么。

<table>
  <tr>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c01.jpg"><img src="assets/images/explore-example-c01.jpg" alt="薄荷绿色遗迹中的小小身影" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c04.jpg"><img src="assets/images/explore-example-c04.jpg" alt="深蓝水边的白裙" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c12.jpg"><img src="assets/images/explore-example-c12.jpg" alt="粉色背景与夸张的透视" width="100%"></a></td>
  </tr>
</table>

<sub>上面三幅是仓库自带的画风示例。点开可以看大图。</sub>

不熟悉画师名字也没关系。打开「画风探索」，从生成的几张图里挑出喜欢的，Studio 会用这些图里的画师组合继续搭配。碰到特别喜欢的一张，可以连同画师、提示词和参数一起保存。以后画新的角色，直接翻着预览图选画风。

<details>
<summary>怎么查画师、混合画风和保存喜欢的组合</summary>

**20 位画师，每次选 3 位，光是不计顺序的组合就有 1,140 种。** 还没算谁在前面，谁的权重高一点，要不要加年份、媒介和光影词。你大概也不会真想把一千多种全部抽完。Studio 提供了几种缩小范围的办法，让你可以顺着一张意外喜欢的图往下找。

### 从法典的一张例图，找到没想过会放在一起的画师

如果已经有明确的目标，比如「铅笔一样松的线条，配一块一块很干净的平涂」，先分别找线条和颜色。在线画廊里切换到法典图鉴，翻单画师法典、画风串合集、光影和构图相关书目，查看同一位画师在 V4.5 和 V5 下的样图。常用权重中位数能给出起点，V5 还原评价能帮你挑先试哪几位。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/online-codex.webp"><img src="docs/images/readme/zh/online-codex.webp" alt="法典图鉴与 Tag 中转站" width="100%"></a><br><sub>法典图鉴与 Tag 中转站</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/online.webp"><img src="docs/images/readme/zh/online.webp" alt="在线图库的来源和结果" width="100%"></a><br><sub>在线图库的来源和结果</sub></td>
  </tr>
</table>

再点开一个人，沿着相似画师找近邻，或者反查哪些现成的画师串常跟他搭配。前者适合找替代项，后者适合找互补项。把两组送进 Tag 中转站，分开排正面和负面词，去重、调顺序、微调权重。可以留几套方案切换，也能用 NAI、SD 或纯词格式复制出去。

### 让不同画师串交叉，你来决定留下什么

比如你最喜欢画师 A 画的头发，想看看搭配不同的背景和上色风格会怎样。可以让每一组都保留 A，其他画师交给 Studio 随机搭配。选中几张喜欢的图，就能用它们的画师组合继续往下画。

<a href="docs/images/readme/zh/explore-evolution.webp"><img src="docs/images/readme/zh/explore-evolution.webp" alt="候选图、进化线与画师权重" width="100%"></a>

- **发散**　用来找路。交叉、引入新画师和权重变化都更积极。先看缩略图的色块和轮廓，别急着因为一只手没画好就淘汰一整组画风。

- **均衡**　用来查清谁在起作用。查看入选作品里反复出现的画师，锁住 A，试着排除另一位。要是去掉后背景突然空了，你就找到了一条值得复查的线索。

- **收口**　用来定稿。保留现有画师组合，不再增删画师，专门微调权重。把最喜欢的两张并排放大，看眼睛里的高光、头发边缘、阴影交界处的处理。

**最有意思的经常是回头选。** 第四代人物画得很漂亮，第二代的天空却更有呼吸感。展开第二代，把那张天空和第四代的人物一起选回来。保留旧分支，另开一条试试。模型只接收你组合后的提示词，父本之间的优点能否同时出现，要看实际结果。

最后故意换种子、换人物，把夜景改成烈日下的街道。只在一张图里好看的，连同原图和种子收进收藏。换了题材还认得出那股味道的，才放进常用画风库。整个探索过程中都能继续改词、换权重，不需要为每一个猜想单独准备数据集或训练 LoRA。

</details>

[法典图鉴与在线画廊](docs/guide/zh-CN/codex.md) · [画风探索与选育](docs/guide/zh-CN/style-explore.md)

<a id="mixes"></a>

## 给角色画一整套图

总是画同一个角色，每次都要重新打一遍发色、眼睛、发饰和衣服，很容易漏掉一两样。Studio 可以把常用的几句话存成一个「积木」，以后点一下就能整段放回去。

比如给旅行中的角色画四张明信片。保留她的短发和红围巾，背景依次换成清晨的码头、午后的花市、傍晚的山路和夜里的小旅馆。换个玩法，让天气随机变化，没准原本平常的花市遇上一场雪，反而成了整组里最喜欢的一张。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/blocks-library.webp"><img src="docs/images/readme/zh/blocks-library.webp" alt="带预览的积木库" width="100%"></a><br><sub>带预览的积木库</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/blocks-dock.webp"><img src="docs/images/readme/zh/blocks-dock.webp" alt="生图页块侧栏" width="100%"></a><br><sub>生图页块侧栏</sub></td>
  </tr>
</table>

<details>
<summary>怎么轮换服装、随机搭配天气和保存常用画风</summary>

**给同一个角色试三套衣服。** 把外貌存成固定积木，另建一个顺序积木，依次放入雨衣、毛衣和制服。每次发起生成只换一套。想比较画风时，锁住服装，把画师换成随机积木。

### 一个角色、六套衣服、四种天气，可以画 24 张，也可以只试 6 次

想给原创角色做一页设定集，最容易失控的是每次换衣服，发型、光线和镜头也跟着变了。可以把提示词拆成下面几块，先决定这轮允许什么变化。

- **固定块**　脸型、发色、眼睛、随身的小挂件放在角色里。画幅、镜头、站姿和背景底色放在主提示词里。

- **顺序块**　把六套衣服各写成一项。一次请求向前走一套，同一批生成四张可以用来挑同一套衣服的不同表现。

- **随机块**　晴、雨、雪、雾每次抽一种。再单独做一个低概率的「风」，里面放飞起的围巾、掀起的衣角或飘过来的落叶。

**同一套积木，可以有两种画法。** 正式做设定表时锁住天气，每套衣服试一次。要做插画集就放开天气，让场景也参与抽取。抽到「浓雾里的白色礼服」时，如果你喜欢那种人物几乎消失在背景里的感觉，先把这两项锁住，只换镜头。下一张可以是露在雾外的鞋尖，也可以是从楼上望下去的一把伞。

想把 6 × 4 种搭配全部画齐，就依次锁住每种天气，每次把服装走完一轮。随机抽取会撞款。先点「按当前规则抽 4 次」看抽样文本，不消耗 Anlas，确认组合有意思了再生图。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/blocks-sequential.webp"><img src="docs/images/readme/zh/blocks-sequential.webp" alt="顺序与下一项" width="100%"></a><br><sub>顺序与下一项</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/blocks-rules.webp"><img src="docs/images/readme/zh/blocks-rules.webp" alt="随机权重分布与抽取预览" width="100%"></a><br><sub>随机权重分布与抽取预览</sub></td>
  </tr>
</table>

### 把自己偏爱的画风，做成一册能直接拿来画的样本

画风块能保存正面词、配套负面词、生成参数和多张预览。给每个组合各留一张白天、夜景、人物近景和多人远景，拖动排序，把最有辨识度的图放在封面。下次画夜景时，你可以先看各个组合怎样画黑色。哪一组能留住暗部细节，哪一组会把远处的灯压成纯色，一眼就能选。

插入积木后，想沿用尺寸、步数等设置时再选「应用附带参数」。只想借一句光影描述就插入纯文本。需要临时改写就先变成临时块，试完能和原块对比，喜欢再另存。

</details>

[提示词积木](docs/guide/zh-CN/blocks.md)

<a id="editing"></a>

## 修细节、扩图、去背景

喜欢一张图的表情，偏偏手指画错了？把需要改的地方涂出来，就可以只重画那一块。想把同一张竖图做成电脑壁纸，可以向两侧扩图，把没画完的窗户、街道和天空接出去。

手头有草稿或参考图也能用上。草稿可以帮你定构图，人物设定图可以帮你保持角色外貌。在 V5 里还能单独放一张衣服的参考图，看看喜欢的外套穿在自己角色身上是什么样子。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/refs-precise.webp"><img src="docs/images/readme/zh/refs-precise.webp" alt="精准参考的类型与强度" width="100%"></a><br><sub>精准参考的类型与强度</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/tools-inpaint.webp"><img src="docs/images/readme/zh/tools-inpaint.webp" alt="局部重绘编辑器" width="100%"></a><br><sub>局部重绘编辑器</sub></td>
  </tr>
</table>

<details>
<summary>参考图怎么选，怎样扩图、去背景和放大</summary>

### 给草图、角色设定和服装照片各分一项任务

比如你手里有一张随手画的俯视草图、一张满意的人物设定和一张外套的照片。把草图交给图生图控制大致布局，人物设定交给精准参考，外套单独用 V5 的服装参考。人物参考里的「同时参考服装」可以关掉，让原本那件衬衫少来干扰。先用一张小图确认视角和占比，再考虑加更多参考。

**另一种试法**　如果喜欢的是旧图里那层泛青的阴影，可以在 V4 / V4.5 选 Vibe，换一个题材，只借它的颜色和笔触。把一张雨夜城市的 Vibe 拿去画室内静物，有时会在玻璃杯边缘留下像招牌一样的冷色反光。要干净一些就降低强度或信息提取量。

V4.5 的 Vibe 与精准参考不能同时生效。V5 支持角色、风格、角色与风格、服装参考，可按图调强度，开启有效精准参考会影响 Turbo，局部重绘时精准参考会暂停。遇到「明明放进去了怎么没用」，先检查生效状态和当前模型。

### 从一张竖图，做出横屏壁纸、头像和透明立绘

- **横屏壁纸**　用编辑器把画布向一侧扩宽，只给新区域和接缝涂蒙版。让车站的屋檐、栏杆和电线沿旧图延伸，另一边留给桌面图标。接缝不自然时，在仿制图章里先把直线接上，再交给局部重绘补材质。

- **头像与表情差分**　保留原图，用导演工具试几种表情。只需要眉毛动一下时，把蒙版缩到眉眼。和原图来回切换，顺便看看刘海和瞳色有没有一起被改掉。

- **透明立绘与像素素材**　去背景后用棋盘格检查发梢。先做一张小图看看智能魔棒选到了什么，再用画笔处理细边。喜欢像素画可以试试本机像素对齐，尤其适合检查看似方正、放大后却大小不一的色块。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/tools-director.webp"><img src="docs/images/readme/zh/tools-director.webp" alt="导演工具" width="100%"></a><br><sub>导演工具</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/tools-upscale.webp"><img src="docs/images/readme/zh/tools-upscale.webp" alt="放大选项" width="100%"></a><br><sub>放大选项</sub></td>
  </tr>
</table>

放大之前挑一个小区域，看织物纹理、睫毛和文字边缘。内置 Real-ESRGAN 适合先试，兼容的 Windows 显卡还能用 RTX Video、SeedVR2。需要额外模型的方案先看磁盘和显存需求。要保留原笔触就拿原图并排检查，锐化得更明显也可能让铅笔线变成硬边。

</details>

[图生图、Vibe 与精准参考](docs/guide/zh-CN/references.md) · [局部重绘、导演工具与放大](docs/guide/zh-CN/image-tools.md) · [无限画布与历史记录](docs/guide/zh-CN/canvas.md)

<a id="archive"></a>

## 翻出旧图接着画

想找几个月前画过的一张图，可以按日期翻，也可以搜文件名、人物或当时用过的提示词。打开原图，点「复用参数」，就能把图片里保存的设置带回生图页。想沿用画风又不想画同一个人，只取出画师那几行就好。

连文件名都忘了？给本地图库建好索引后，可以用一句话描述记得的画面，也可以拿聊天里剩下的缩略图找相似图。找到几个版本后，把它们放到同一张画布上，放大看眼神，缩小看整张图的配色。

<a href="docs/images/readme/zh/gallery.webp"><img src="docs/images/readme/zh/gallery.webp" alt="本地画廊与参数复用" width="100%"></a>

<details>
<summary>按画面搜索、并排选图和多屏使用</summary>

### 一张找不到提示词的老图，也能帮你找回自己的偏好

假设你记得几个月前画过一张「人很小，傍晚，窗户特别亮」的图。你忘了日期，提示词里也从没写过「孤独」。先在本地画廊用「仅画面」搜这句话。要是手里只剩一张压缩过的聊天缩略图，把它拿去找相似图。找回原件后，在大图侧栏读回模型、画师串、角色词和种子。

**比找回这一张更有用的，是看看它旁边那十张。** 里面可能有夜间水族馆、下过雨的便利店、列车经过平交道。题材差得很远，却都有一小块暖色被大面积冷色包住。你可以把它们放进同一个收藏集，取名「远处有人」。下次画雪地时就知道该试什么了。

本地语义检索使用 EmbeddingGemma 2。标签、百科、积木、图库可以分开建索引。找画面选视觉检索，查当时写过什么选参数检索，两边都需要就选综合。图片缺少生成信息时，相似搜索可以提供线索，原始参数依然要从保留了信息的文件里读取。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/viewer.webp"><img src="docs/images/readme/zh/viewer.webp" alt="大图侧栏中的参数与复用按钮" width="100%"></a><br><sub>大图侧栏中的参数与复用按钮</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/settings-rag.webp"><img src="docs/images/readme/zh/settings-rag.webp" alt="语义检索与索引状态" width="100%"></a><br><sub>语义检索与索引状态</sub></td>
  </tr>
</table>

### 在无限画布上并排选片

调画风时，先钉住第一张。每批新图按时间铺开，按住 Ctrl 滚动滚轮缩小，看哪张在缩略图里依然能读出人物和轮廓。再回到 100% 查发丝、纹理和眼神。两张难选就送去双图对比，想检验一整组图的色调和节奏，直接用幻灯片连着看。

把左右栏拖到边缘，常用操作会缩进浮岛。可以把图库、积木、Vibe 或精准参考弹成独立的置顶小窗，一边看大图一边拖换参考。有第二块屏幕就把素材留在旁边，主屏只看画布。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/hero-collapsed.webp"><img src="docs/images/readme/zh/hero-collapsed.webp" alt="折叠侧栏后的画布" width="100%"></a><br><sub>折叠侧栏后的画布</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/channel-themes.webp"><img src="docs/images/readme/zh/channel-themes.webp" alt="视觉通道主题" width="100%"></a><br><sub>视觉通道主题</sub></td>
  </tr>
</table>

画布背景有 14 景实时场景和 5 景字符主题。试试把同一张暖色立绘分别放在「海上铁道」和「核冬荒原」前，感受周围明度对人物的影响。定稿时关掉动态背景，再用中性底色看一眼。视觉通道只改变你看画的环境，不会写进生成文件。

</details>

[本地画廊与参数复用](docs/guide/zh-CN/gallery.md) · [本地语义检索与以图搜图](docs/guide/zh-CN/rag.md) · [无限画布与历史记录](docs/guide/zh-CN/canvas.md)

<a id="assistant"></a>

## 让助手帮忙想下一张

在生图页打开 NAI Agent，接上支持工具调用的模型，就能请它查标签、整理提示词，或者想几个不同的构图。比如已经画好开头和结尾，却不知道中间该画什么，可以这样问。

> 女孩刚跑进车站，下一张她已经坐上了末班车。中间补一张没有人物的图，怎么让人看出她差一点就没赶上？先给我三个想法。

检票口的半张车票、快要合上的车门、长椅上一把还在滴水的伞，都可以接上这段故事。选中最后一个想法，还能顺势往下画。第二天早上，谁捡走了那把伞？

<a href="docs/images/readme/zh/gen-agent.webp"><img src="docs/images/readme/zh/gen-agent.webp" alt="画布旁的图像助手" width="100%"></a>

让助手看图需要支持图片的模型。你引用的内容会发给所选服务，费用单独计算。可以先看文字建议，选好后再导入提示词。

<details>
<summary>更多可以直接发给助手的请求</summary>

### 01　接手一段长到不敢改的提示词

> 把当前提示词按画师、角色、服装、动作、环境和光影拆成临时块。保留原文、分隔符和权重。单独列出可能互相打架的词，先别删。

只读时先看分析，准备写入时切到「询问」。展开差异卡，确认助手有没有动到你刻意保留的词。比如同时写了逆光和正脸补光，也许你本来就想要轮廓很亮、脸上仍有细节。保留这两句，单独关掉环境块看效果。

### 02　让助手拿你的图库当参考资料

> 从本地图库找五张接近当前图的夜景。给我看缩略图，把从原文件读到的词和你根据画面猜的词分两栏。再去我的积木库找最像的一块，先别改库。

已建好的本地索引可以让助手跨图库、积木、百科和标签搜索。把相似图归类之前先看命中列表，再决定是否整批加入收藏集。让它看图需要视觉模型，传给外部模型的图片和上下文按你选的服务处理。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/agent-card-tags.webp"><img src="docs/images/readme/zh/agent-card-tags.webp" alt="标签查询结果" width="100%"></a><br><sub>标签查询结果</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/agent-card-gallery.webp"><img src="docs/images/readme/zh/agent-card-gallery.webp" alt="图库批处理预览" width="100%"></a><br><sub>图库批处理预览</sub></td>
  </tr>
</table>

### 03　拿同一个构图，试一整套镜头语言

> 人物、动作、天气和画师都不变。给我平视、从积水倒影看人、隔着车窗看人、站台上方俯视四个版本。把每一版改动的地方标出来。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/agent-card-promptset.webp"><img src="docs/images/readme/zh/agent-card-promptset.webp" alt="提示词组卡" width="100%"></a><br><sub>提示词组卡</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/agent-card-diff.webp"><img src="docs/images/readme/zh/agent-card-diff.webp" alt="提示词差异卡" width="100%"></a><br><sub>提示词差异卡</sub></td>
  </tr>
</table>

组卡可以逐幕改提示词、角色位置和参数，满意的顺序还能存回积木。想先调整就点导入，直接点某幕的「生成」会发起那一张。助手自己发起云端图像操作时，即使估算为零也会请你确认价格卡。

</details>

[NAI Agent 图像助手](docs/guide/zh-CN/nai-agent.md)

<a id="stories"></a>

## 用插画讲故事

画好了人物和背景，就可以把它们放进游戏工坊，配上对白、选项和声音。想写成长篇，也可以在故事工坊里整理人物设定、分章写作，放到私人书架上阅读，或导出 TXT 和 EPUB。

《十三楼怪谈》的开头只有一个值班室。凌晨零点十二分，对讲机响了。桌上有一本没合上的值班簿。你先接听，还是先看上一班的人写了什么？

<a href="docs/images/studio/workshop-play.png"><img src="docs/images/studio/workshop-play.png" alt="十三楼怪谈试玩" width="100%"></a>

这个开场可以接着这样写。翻日志的人提前认出了来电者的声音，却错过了接听的时间。直接接听的人得到一把钥匙，却不知道门后是什么。两条路都通向同一条走廊。玩家看见同一盏灯，知道的事情却不一样。你甚至可以让两条路共用背景，只替换一句对白、一处音效或角色的表情。

<details>
<summary>从两张人物立绘开始做游戏，或把故事写成一本书</summary>

- **从插画开始**　到游戏工坊拉出场景和选项，设定拿到线索的条件和时间代价。美术页列出缺的图，直接从画布或图库交稿。拿已有立绘做局部表情差分，不必每条路都重画背景。

- **先玩再写**　从游戏库开标准 RP，导入角色卡、带上世界书，让 NovelAI 或 Pi 主持。在做决定前存个档，回到这里换个回答，看看人物关系会走到哪里。

- **写好再分享**　在试玩副本里走完两个结局，推送到本机游戏库。新规则用新局验证，旧存档留在原版本。预设剧情和规则可以离线游玩，分享时自己检查素材和公开字段。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="剧情分支" width="100%"></a><br><sub>剧情分支</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-art.png"><img src="docs/images/studio/workshop-art.png" alt="背景与立绘" width="100%"></a><br><sub>背景与立绘</sub></td>
  </tr>
</table>

### 把一组图写成一本可以翻阅的书

故事工坊可以直接打开本地 Markdown 目录。正篇、番外、角色设定和零散想法可以待在同一个工作区。选定一本书让主笔接着写，或者选中有疑问的那一句，先请资料员往前找。

> 第七章她说自己从没见过海。帮我翻一下前三章，有没有她亲眼见到海的描写？把原句和章节列出来，梦境和别人的转述单独放，先别改稿。

看过原句后再决定改哪一章。多章修订能逐章对照和采纳，保存书稿与更新书架分开。把第一版放上私人书架，边读边记书签，回到工坊把第七章改三次，书架上依然可以读第一版。满意再更新，或导出 TXT 和 EPUB。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="作品目录和原稿" width="100%"></a><br><sub>作品目录和原稿</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="私人书架" width="100%"></a><br><sub>私人书架</sub></td>
  </tr>
</table>

</details>

[故事工坊与私人书架](docs/guide/zh-CN/writing.md) · [游戏库与游戏工坊](docs/guide/zh-CN/games.md)

<a id="desktop"></a>

## 日常使用里容易错过的功能

- **图库整理**　时间尺从年月一路放大到具体时刻。长图和横图混在一起时用等高行，找整套立绘时切网格，浏览大量竖幅插画可以用瀑布流。用收藏集分组，原图仍可留在不同硬盘。

- **桌面设置**　浅色、深色主题，五种界面语言，80%–150% 界面缩放。按 F1 查看快捷键。Windows 可设开机驻留托盘。换设备前记得单独备份图库和工作区。

<details>
<summary>创作统计、在线画廊和外部工具</summary>

- **创作统计**　按创作日历回到某一天，看当时的作品、模型、常用画师与消耗趋势。想知道自己最近换了画风，还是只换了爱画的题材，把两个月的收藏并排看往往更直观。

- **外部工具**　用 Krita 修线，或让外部 Agent 通过 MCP、随附的 `studio-bridge` 和内置技能查素材、准备草稿。可以只接入手头的项目，也能从「桥接与集成」复制全局接管说明，跨工作区找书稿和游戏素材。生图由你在 Studio 内发起。

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/stats.webp"><img src="docs/images/readme/zh/stats.webp" alt="统计与用量趋势" width="100%"></a><br><sub>统计与用量趋势</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/zh/settings-agent.webp"><img src="docs/images/readme/zh/settings-agent.webp" alt="助手与工具设置" width="100%"></a><br><sub>助手与工具设置</sub></td>
  </tr>
</table>

**还有几个方便的入口。** 打开在线画廊，切换到 AI TAG、Danbooru、Safebooru 和 Gelbooru 查用例。想看阅读和游戏的实际界面，可以打开[阅读器](docs/images/studio/reading-toc.png)和[世界线视图](docs/images/studio/game-branches.png)。外部 Agent 的连接步骤见[接管说明](docs/external-agent-session-2026-11-13.md)。

</details>

### 哪些在本机完成，哪些会联网？

查内置标签和百科正文、整理图库、阅读、索引计算与本机放大都可以在本机完成。首次安装可选组件、查看在线图站、法典和例图需要联网。生图会把提示词和生效的图片交给你选的服务。翻译、图像分析和写作助手使用各自配置的模型，费用与 NovelAI 分开。

生成前留意尺寸、张数、步数、参考图编码和 V5 电池估算。可以开启 Anlas 高消耗警告。统计中的估算和第三方服务的实际扣费可能不同，最终以服务端账单为准。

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
