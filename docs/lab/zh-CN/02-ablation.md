[项目首页](../../../README.md)　/　[教程目录](../../guide/zh-CN/README.md)　/　[创意玩法实验室](README.md)

<p align="center"><strong>简体中文</strong> · <a href="../zh-TW/02-ablation.md">繁體中文</a> · <a href="../en/02-ablation.md">English</a> · <a href="../ja/02-ablation.md">日本語</a> · <a href="../ko/02-ablation.md">한국어</a></p>

# 02 · 画师消融实验，拿掉谁，玻璃才失去透明感？

逐项移除标签、再放回来，区分单个画师的贡献和两位画师共同出现时的效果。

**操作入口**　[画风探索与选育](../../guide/zh-CN/style-explore.md) · [提示词积木](../../guide/zh-CN/blocks.md) · [无限画布与历史记录](../../guide/zh-CN/canvas.md)

## 从哪里开始

找一张喜欢的原图，复用参数后另存完整配方。选其中四个画师标签，按原顺序记作 A、B、C、D。下方是可替换的静物题。字母只用来记笔记。

### 提示词素材

~~~text
still life, glass bottle, striped cloth behind glass, single pear, plain wall, morning light
~~~

## 动手做与对照

**1.** 把四位画师分成四个临时块。让条纹从瓶子背后穿过去。锁种子，保留总图，先给「透明」定个可见标准，例如透过瓶身能否看见错位的条纹。

**2.** 从完整版本出发，先停用 A，恢复后再停用 B。预算有限就先做这两次。把图钉在画布上，同倍率只比较瓶身中央和边缘。

**3.** 若两次都丢了折射，补一版只留 C、D，再依次加回 A、B。用第二颗种子复查最明显的一对。保留原权重、括号和顺序，防止删标签时连带改了相邻词。

<details>
<summary>锁定抽取结果</summary>

<a href="../../images/readme/zh/blocks-locked.webp"><img src="../../images/readme/zh/blocks-locked.webp" alt="锁定抽取结果" width="100%"></a>

<sub>截图使用 3.0 实际界面和演示数据，画师名、提示词、余额及对话仅供示意。</sub>

</details>

### 试写一页实验笔记

若 ABCD 和 BCD 都有折射，ACD 和 CD 都没有，下一轮先单独比 B 与空白基准。现阶段只知道 B 在这几组里很关键，单用它会怎样还没测。

### 哪里容易跑偏

如果去掉 A 后连瓶子都不见了，这张只能记录为「构图改变」。换更简单的背景重测。两颗种子结果相反时，在卡片上注明条件，不给画师贴永久标签。

### 再往前走一步

把玻璃瓶换成浸水的瓷砖。若留下的只有亮白小点，你发现的也许是高光处理。把「折射」和「高光」分别存成两条待验证的笔记。

**[这次留下什么](README.md#sheet)**　实际画师串和权重 / 对照图编号 / 换题材后仍保留的特征

## 顺着这个思路继续

- [03 画师权重怎么调，线条变粗之前先变了什么？](03-weights.md)
- [04 一套画风过八关，换了题材还能认出来吗？](04-transfer.md)

---

[← 上一篇](01-breed.md) · [画风研究](README.md#g1) · [创意玩法实验室](README.md) · [下一篇 →](03-weights.md)
