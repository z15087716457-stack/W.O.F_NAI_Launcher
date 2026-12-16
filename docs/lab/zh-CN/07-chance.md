[项目首页](../../../README.md)　/　[教程目录](../../guide/zh-CN/README.md)　/　[创意玩法实验室](README.md)

<p align="center"><strong>简体中文</strong> · <a href="../zh-TW/07-chance.md">繁體中文</a> · <a href="../en/07-chance.md">English</a> · <a href="../ja/07-chance.md">日本語</a> · <a href="../ko/07-chance.md">한국어</a></p>

# 07 · 给日常插画埋一个低概率事件

在普通街角偶尔出现第二个月亮。用可控的偶然性找下一张图的故事开头。

**操作入口**　[提示词积木](../../guide/zh-CN/blocks.md) · [无限画布与历史记录](../../guide/zh-CN/canvas.md) · [本地画廊与参数复用](../../guide/zh-CN/gallery.md)

## 从哪里开始

首行放基础提示词，后面三行作为一个随机事件块的三个候选。用完整词组保护逗号，每次抽一项。出现概率和词的强调权重分别调整。

### 提示词素材

~~~text
quiet street corner, closed bakery, evening sky, reflective windows
1::two moons, pale sky::
1::paper fish floating in the air::
1::a single glowing footprint, sidewalk::
~~~

## 动手做与对照

**1.** 先把事件块设成必定出现，单独试验某一项是否能被模型读懂。把月亮放进有大片天空的构图。先看文字预览，找到合适的项再考虑出图。

**2.** 调回 15% 作为练习值。这个概率管的是整块会不会被抽到。即使写进最终提示词，画面也可能没出现它。记录「词出现」与「图上可见」两列。

**3.** 抽到双月后锁住这次结果，把视角移到橱窗。尝试只在玻璃倒影里留下第二个月亮。接着换成店主开门的清晨，保留一处夜里留下的线索。

<details>
<summary>生图页块侧栏</summary>

<a href="../../images/readme/zh/blocks-dock.webp"><img src="../../images/readme/zh/blocks-dock.webp" alt="生图页块侧栏" width="100%"></a>

<sub>截图使用 3.0 实际界面和演示数据，画师名、提示词、余额及对话仅供示意。</sub>

</details>

### 试写一页实验笔记

假设每次独立重抽，15% 的事件块连续十次没出现的概率约为 0.85¹⁰ ≈ 19.7%。若三项等可能，指定的「双月」每次写入文字的机会只有 5%。同一请求里的多张图片共用一次抽取。

### 哪里容易跑偏

连续几次没抽到很正常。想看指定结果就临时固定那项。事件过多时，把互斥的三个故事放进同一池，别让三个独立块同时抢主角。

### 再往前走一步

做一对找不同插画。先保留普通版，再在同一底图上用局部重绘增加一个异象。把事件块存成「让观众多看三秒」。

**[这次留下什么](README.md#sheet)**　固定块 / 变化行或抽取结果 / 预想画面 / 实际第一眼看到的东西

## 顺着这个思路继续

- [06 抽出一个能住人的世界，给没有海的城市设计港口](06-world-draw.md)
- [26 让 Agent 做美术指导，策划十二个月的海上邮局](26-direction.md)

---

[← 上一篇](06-world-draw.md) · [提示词创作](README.md#g2) · [创意玩法实验室](README.md) · [下一篇 →](08-camera.md)
