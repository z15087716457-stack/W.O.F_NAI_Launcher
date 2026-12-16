[项目首页](../../../README.md)　/　[教程目录](../../guide/zh-CN/README.md)　/　[创意玩法实验室](README.md)

<p align="center"><strong>简体中文</strong> · <a href="../zh-TW/19-alpha.md">繁體中文</a> · <a href="../en/19-alpha.md">English</a> · <a href="../ja/19-alpha.md">日本語</a> · <a href="../ko/19-alpha.md">한국어</a></p>

# 19 · 透明素材，玻璃灯笼该留下多少背景？

用黑、白、彩色三块底板排查白边、破洞和被抠掉的细绳。

**操作入口**　[局部重绘、导演工具与放大](../../guide/zh-CN/image-tools.md) · [游戏库与游戏工坊](../../guide/zh-CN/games.md) · [无限画布与历史记录](../../guide/zh-CN/canvas.md)

## 从哪里开始

选一个轮廓干净、提手有镂空的灯笼。保留未去背景的原图，先在纸上分清完全透明的提手内侧、半透明的灯壁和不透明的金属框。

### 提示词素材

~~~text
single glass lantern, thin red cord, brass frame, isolated, plain background, no shadow
~~~

## 动手做与对照

**1.** 试一次去背景，在棋盘格上沿外轮廓走一圈。放大到提手根部和绳结，先找消失的连接点，再看有无残留底色。

**2.** 保存透明 PNG，在 Krita 等编辑器下面各铺黑、白和高饱和蓝色。黑底找亮边，白底找暗边，蓝底看玻璃是否像贴了一块灰纸。

**3.** 从原图补回断绳。框和高光单独保留，玻璃内侧用图层蒙版逐步透出底色。在游戏里按实际尺寸看一次白天和夜晚。

<details>
<summary>导演工具</summary>

<a href="../../images/readme/zh/tools-director.webp"><img src="../../images/readme/zh/tools-director.webp" alt="导演工具" width="100%"></a>

<sub>截图使用 3.0 实际界面和演示数据，画师名、提示词、余额及对话仅供示意。</sub>

</details>

### 试写一页实验笔记

黑底有一圈白，白底却完全正常，先查抠图边缘残留的浅色。两种底上都缺一截绳，回原图确认那段绳是否本来就和背景同色。

### 哪里容易跑偏

透明通道无法还原后方景物的真实折射。背景变化很大时，为两种光线分别留一份玻璃层。

### 再往前走一步

做亮、灭、碎裂三版，固定挂钩像素坐标。切换状态时灯不跳，就能兼作解谜提示。

**[这次留下什么](README.md#sheet)**　原件编号 / 处理顺序与强度 / 局部放大结果 / 实际使用尺寸下的检查

## 顺着这个思路继续

- [13 表情差分，把一句「我知道」演三遍](13-expressions.md)
- [20 像素游戏资产，背包里一眼认出三把钥匙](20-pixel.md)

---

[← 上一篇](18-sketch.md) · [图像实验](README.md#g4) · [创意玩法实验室](README.md) · [下一篇 →](20-pixel.md)
