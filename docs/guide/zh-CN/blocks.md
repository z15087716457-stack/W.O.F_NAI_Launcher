[项目首页](../../../README.md)　/　[教程目录](README.md)

<p align="center"><strong>简体中文</strong> · <a href="../zh-TW/blocks.md">繁體中文</a> · <a href="../en/blocks.md">English</a> · <a href="../ja/blocks.md">日本語</a> · <a href="../ko/blocks.md">한국어</a></p>

# 提示词积木

积木是一组能反复插入提示词的内容。试着做一个「雨夜通勤」系列，人物不变、衣服轮换、背景随机。

## 拆成三个积木

**1.** 选中 `short hair, green eyes`，右键「存为块」，命名为「通勤者」。也能到「提示词块」新建。插入后点块卡，模式选「固定」，每次带入全部词。

**2.** 新建「衣服」，逐行粘贴下面三项。逗号通常会拆开词项，用 `1::…::` 把整套衣服作为一个选项。插入角色栏，选择「顺序」。

~~~text
1::yellow raincoat, rain boots::
1::white sweater, long skirt::
1::school uniform, blue ribbon::
~~~

**3.** 把 `train station`、`bus stop`、`crosswalk` 分成三项存为「背景」，放在基础提示词里。选「随机」，数量设 1，出现概率设 100%。生成前检查三块当前的抽取结果。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/blocks-sequential.webp"><img src="../../../docs/images/readme/zh/blocks-sequential.webp" alt="顺序与下一项" width="100%"></a><br><sub>顺序与下一项</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/blocks-random.webp"><img src="../../../docs/images/readme/zh/blocks-random.webp" alt="随机抽取设置" width="100%"></a><br><sub>随机抽取设置</sub></td>
  </tr>
</table>

## 控制下一次抽取

- 顺序块按**请求**推进。一次生成四张会共用一套衣服。用左右箭头回到上一套，锁住满意的项，重抽背景。要让背景偶尔出现，降低出现概率。

- 随机块可以另设权重范围。抽到哪一项由抽取设置决定，抽到后强调多少由权重控制。第一次比较时先固定权重，分开测试两个变量。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/blocks-locked.webp"><img src="../../../docs/images/readme/zh/blocks-locked.webp" alt="锁定抽取结果" width="100%"></a><br><sub>锁定抽取结果</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/blocks-dock.webp"><img src="../../../docs/images/readme/zh/blocks-dock.webp" alt="生图页块侧栏" width="100%"></a><br><sub>生图页块侧栏</sub></td>
  </tr>
</table>

## 保留原块，另存一份画风

只用一次可以直接插入纯文本。想在草稿里试改，使用临时块，随时对比或还原原块。定稿后另存为新块，带上画师串、配套负面词和参数。把几张成图拖进编辑器，调整封面和预览顺序。

<a href="../../../docs/images/readme/zh/blocks-library.webp"><img src="../../../docs/images/readme/zh/blocks-library.webp" alt="带预览的积木库" width="100%"></a>

## 随机权重怎么设才有惊喜又不常失控？

给两个画师各设一个试验范围，比如最小 0.6、最常见 0.9、最大 1.3。先选「集中」看四次预览，再选「发散」看差异。希望偶尔出现很强的线条，就增加偏高一侧的离散。几位画师碰巧同时抽到高权重时，试试软平衡，让总量别偏得太远。数值只是练习用的起点。

<a href="../../../docs/images/readme/zh/blocks-rules.webp"><img src="../../../docs/images/readme/zh/blocks-rules.webp" alt="随机权重分布与抽取预览" width="100%"></a>

先锁住抽到的画师，再单独重抽背景。反过来也试一次。把最喜欢的两版各存一份，写清哪些是刻意锁定、哪些靠随机，隔一周还能接着调。

## 动手试一轮

把白天、深夜放在时间块，把点亮的路灯和熄灭的招牌捆成一个候选。先读几轮预览，记录冲突组合。若某两项必须同时出现，保存成一个完整词组。把偶然抽中的好组合连同实际展开文字一起记下来。

[创意玩法实验室](../../lab/zh-CN/README.md) · [06 世界观抽签](../../lab/zh-CN/06-world-draw.md) · [07 低概率事件](../../lab/zh-CN/07-chance.md)

**接下来**　[画风探索与选育](style-explore.md) · [提示词翻译](translation.md) · [NAI Agent 图像助手](nai-agent.md)

---

[项目首页](../../../README.md)　/　[教程目录](README.md)
