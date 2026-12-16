[项目首页](../../../README.md)　/　[教程目录](../../guide/zh-CN/README.md)　/　[创意玩法实验室](README.md)

<p align="center"><strong>简体中文</strong> · <a href="../zh-TW/20-pixel.md">繁體中文</a> · <a href="../en/20-pixel.md">English</a> · <a href="../ja/20-pixel.md">日本語</a> · <a href="../ko/20-pixel.md">한국어</a></p>

# 20 · 像素游戏资产，背包里一眼认出三把钥匙

把大图里的装饰减到 32 × 32 仍有用，验证像素对齐、轮廓和读图顺序。

**操作入口**　[局部重绘、导演工具与放大](../../guide/zh-CN/image-tools.md) · [无限画布与历史记录](../../guide/zh-CN/canvas.md) · [游戏库与游戏工坊](../../guide/zh-CN/games.md)

## 从哪里开始

假设游戏里有钟楼、温室和船坞三扇门。第一行固定，再从后三行各取一个钥匙柄。先做一把，从头走完流程再处理整套。

### 提示词素材

~~~text
pixel art, single brass key, centered, upright, limited palette, plain background
round clock face handle
leaf shaped handle
anchor shaped handle
~~~

## 动手做与对照

**1.** 在画布放大检查仿像素块是否忽大忽小。试本机像素对齐，保留前后副本，对照斜线台阶、单像素杂点与齿槽。

**2.** 在像素编辑器裁边，统一轴线和留白，按项目需要整理成 32 × 32。缩放用最近邻，再手修最细的钥匙齿。对齐工具不会替你决定哪些细节该删。

**3.** 三把都填成纯黑看剪影，再放回浅色与暗色背包格。快速报出各自对应的门。只有颜色在区分时，把叶柄拉长、锚爪向外张开。

<details>
<summary>放大选项</summary>

<a href="../../images/readme/zh/tools-upscale.webp"><img src="../../images/readme/zh/tools-upscale.webp" alt="放大选项" width="100%"></a>

<sub>截图使用 3.0 实际界面和演示数据，画师名、提示词、余额及对话仅供示意。</sub>

</details>

### 试写一页实验笔记

试给 32 格宽的图标左右各留 2 格，钥匙最宽处最多 28 格。若锚尖伸到边界，先收短两侧，别把整把钥匙缩小到和另外两把不一样。

### 哪里容易跑偏

细孔被填满就减少外圈纹饰，放大孔。最终在 1 倍与整数倍显示下复查，关闭预览平滑。

### 再往前走一步

把钥匙柄轮廓刻在门楣，玩家看图就能配对。额外保留一把缺角的版本作为误导线索。

**[这次留下什么](README.md#sheet)**　原件编号 / 处理顺序与强度 / 局部放大结果 / 实际使用尺寸下的检查

## 顺着这个思路继续

- [19 透明素材，玻璃灯笼该留下多少背景？](19-alpha.md)
- [32 视觉小说，一间候船室演出两个结局](32-visual-novel.md)

---

[← 上一篇](19-alpha.md) · [图像实验](README.md#g4) · [创意玩法实验室](README.md) · [下一篇 →](21-taste.md)
