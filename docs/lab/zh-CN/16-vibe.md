[项目首页](../../../README.md)　/　[教程目录](../../guide/zh-CN/README.md)　/　[创意玩法实验室](README.md)

<p align="center"><strong>简体中文</strong> · <a href="../zh-TW/16-vibe.md">繁體中文</a> · <a href="../en/16-vibe.md">English</a> · <a href="../ja/16-vibe.md">日本語</a> · <a href="../ko/16-vibe.md">한국어</a></p>

# 16 · Vibe 配方，把夜市的灯借给早餐桌

拆开冷色反光与纸面颗粒，判断两张参考各带来了什么。

**操作入口**　[图生图、Vibe 与精准参考](../../guide/zh-CN/references.md) · [无限画布与历史记录](../../guide/zh-CN/canvas.md) · [生图参数与多角色构图](../../guide/zh-CN/generation.md)

## 从哪里开始

选 V4 或 V4.5，关闭精准参考。A 用一张蓝色霓虹夜市，B 用一张暖色粗纸插画。核对当前模型的编码状态、信息提取量和预计费用，先保留可复用的编码。

### 提示词素材

~~~text
breakfast table, white ceramic plate, boiled egg, stainless steel spoon, linen napkin, plain wall
~~~

## 动手做与对照

**1.** 固定种子，做一张无参考的早餐。开启 A，只看勺背有没有蓝色细纹、白墙是否长出招牌。记下当前强度，单独降低一档比较。

**2.** 停 A 开 B，放大餐巾和墙面。如果只见纸纹却连鸡蛋都像砂石，减弱 B。保留前两轮各自满意的强度，再同时启用。

**3.** 从组合中临时排除一张，检查高光和纸纹是否分开消失。记录模型、每张图的提取量、强度、启用状态与种子，给配方配一张小样。

<details>
<summary>Vibe 参考库</summary>

<a href="../../images/readme/zh/refs-vibe.webp"><img src="../../images/readme/zh/refs-vibe.webp" alt="Vibe 参考库" width="100%"></a>

<sub>截图使用 3.0 实际界面和演示数据，画师名、提示词、余额及对话仅供示意。</sub>

</details>

### 试写一页实验笔记

最小对照可以排成四格。左上空白，右上只开夜市，左下只开粗纸，右下两者都开。若右下才出现发紫的白盘，把它记成组合现象，下一轮只降低粗纸强度。

### 哪里容易跑偏

想改提取量时另开一轮，先看是否需要重新编码。V5 无 Vibe，改用风格参考要重新做基线。

### 再往前走一步

换成白雪中的邮筒。反光还在，摊位没跟过来，这套配方就值得收入冬季场景库。

**[这次留下什么](README.md#sheet)**　原件编号 / 处理顺序与强度 / 局部放大结果 / 实际使用尺寸下的检查

## 顺着这个思路继续

- [17 材质迁移，把水母盖成一座候车厅](17-material.md)
- [24 旧图风格复兴，只剩一张聊天缩略图](24-revival.md)

---

[← 上一篇](15-continuity.md) · [图像实验](README.md#g4) · [创意玩法实验室](README.md) · [下一篇 →](17-material.md)
