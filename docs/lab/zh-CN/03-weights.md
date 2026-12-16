[项目首页](../../../README.md)　/　[教程目录](../../guide/zh-CN/README.md)　/　[创意玩法实验室](README.md)

<p align="center"><strong>简体中文</strong> · <a href="../zh-TW/03-weights.md">繁體中文</a> · <a href="../en/03-weights.md">English</a> · <a href="../ja/03-weights.md">日本語</a> · <a href="../ko/03-weights.md">한국어</a></p>

# 03 · 画师权重怎么调，线条变粗之前先变了什么？

做一条三档对照带，找出保留铅笔颗粒又不让阴影糊成一片的可用区间。

**操作入口**　[提示词积木](../../guide/zh-CN/blocks.md) · [法典图鉴与在线画廊](../../guide/zh-CN/codex.md) · [生图参数与多角色构图](../../guide/zh-CN/generation.md)

## 从哪里开始

固定一位主画师，把待测的另一位单独放进可调权重的一项。下方三行分别使用，只在每行后面加相同的画师组合。若测试画师权重，先仅用第一行作共同底稿。

### 提示词素材

~~~text
pencil drawing, ceramic cup, handle, folded napkin, cast shadow
pencil drawing, wire basket, white cloth, cast shadow
pencil drawing, curly hair, white collar, side light
~~~

## 动手做与对照

**1.** 在中转站或提示词框中把第二位的权重调为 0.7、1.0、1.3 三档。每档只做一张，同种子、同尺寸。把数字写在各自的记录里，避免把系数当普通文字写入提示词。

**2.** 先看把手内侧的负空间，再看餐巾阴影的网纹。写下两件事各自从哪一档开始变。如果把手还很清楚但纸纹消失了，记录这个先后顺序。

**3.** 若 1.0 太淡、1.3 太重，只补一档 1.15。找到适合的区间后，把上限、最常见值和下限填进随机块，先看四次文字预览，确认抽到的权重在范围内。

<details>
<summary>随机权重分布与抽取预览</summary>

<a href="../../images/readme/zh/blocks-rules.webp"><img src="../../images/readme/zh/blocks-rules.webp" alt="随机权重分布与抽取预览" width="100%"></a>

<sub>截图使用 3.0 实际界面和演示数据，画师名、提示词、余额及对话仅供示意。</sub>

</details>

### 试写一页实验笔记

示例记录「0.7 杯把完整，影子平。1.0 影子有排线。1.3 杯把中间封死」。如果目标是漫画缩印，先拿 1.0 做小尺寸检查，原图上的排线可能在缩印时并成黑块。

### 哪里容易跑偏

三张差不多时，查最终提示词里该标签是否出现两次、块是否停用。若中间档反而最重，换种子重测。权重和视觉变化未必呈直线关系。

### 再往前走一步

把选中的中间档用到金属篮和卷发上。如果细线密集时更容易糊，另存一份适合复杂纹理的弱权重版本。

**[这次留下什么](README.md#sheet)**　实际画师串和权重 / 对照图编号 / 换题材后仍保留的特征

## 顺着这个思路继续

- [02 画师消融实验，拿掉谁，玻璃才失去透明感？](02-ablation.md)
- [05 反常识混搭，给工业废墟配一本儿童绘本的颜色](05-collisions.md)

---

[← 上一篇](02-ablation.md) · [画风研究](README.md#g1) · [创意玩法实验室](README.md) · [下一篇 →](04-transfer.md)
