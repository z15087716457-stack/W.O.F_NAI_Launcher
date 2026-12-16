[项目首页](../../../README.md)　/　[教程目录](README.md)

<p align="center"><strong>简体中文</strong> · <a href="../zh-TW/image-tools.md">繁體中文</a> · <a href="../en/image-tools.md">English</a> · <a href="../ja/image-tools.md">日本語</a> · <a href="../ko/image-tools.md">한국어</a></p>

# 局部重绘、导演工具与放大

想修一处袖口，先把原图留好，用蒙版重画。要提线稿或去背景，直接选导演工具。等构图和细节都定下来，再做放大。

## 局部重绘与扩图

**1.** 从原图打开局部重绘编辑器。放大袖口，用画笔涂出要重画的区域，稍带一点相邻布料。用橡皮擦掉误选的手指和背景。大块轮廓可先用套索或魔棒。

**2.** 提示词补上 `yellow raincoat, folded cuff`。核对底图、蒙版、强度和预估消耗，再应用并生成。按住空格查看 OLD，检查接缝、阴影和手指边缘。

**3.** 需要横向扩图时，先在画布尺寸工具里加宽，给新增区域和一小段接缝画蒙版。描述延伸出去的背景。接缝明显就回到原图调整蒙版，避免反复重绘整张图。

<a href="../../../docs/images/readme/zh/tools-inpaint.webp"><img src="../../../docs/images/readme/zh/tools-inpaint.webp" alt="局部重绘编辑器" width="100%"></a>

## 导演工具与本地处理

做线稿可先清杂线，再提线和上色。做透明素材可去背景，在棋盘格上检查发梢。还有草图化和表情修复。云端工具提交前查看费用。像素画可用本机像素对齐整理网格。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/tools-director.webp"><img src="../../../docs/images/readme/zh/tools-director.webp" alt="导演工具" width="100%"></a><br><sub>导演工具</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/tools-upscale.webp"><img src="../../../docs/images/readme/zh/tools-upscale.webp" alt="放大选项" width="100%"></a><br><sub>放大选项</sub></td>
  </tr>
</table>

## 选择放大方式

- **NovelAI**　云端 2×，先核对原图像素限制和费用。超过尺寸限制可换本机方案。

- **Real-ESRGAN**　先试内置动漫模型和 2×。需要保留透明背景时检查输出边缘。本机放大不消耗 Anlas，速度取决于设备。

- **Windows 高级放大**　在「设置 → 本地放大」看显卡支持情况。兼容的 NVIDIA 设备可按需配置 RTX Video 或 SeedVR2。后者需要额外模型与显存，先查剩余磁盘空间，试一张再批量处理。

## 做一组对话用表情，避免每张脸都变样

从同一张中性表情的原图各做一份惊讶、迟疑和安心。不要把刚改好的「惊讶」再当下一张底图，反复处理容易让眉眼逐次偏移。把三张按对白顺序铺在画布上，缩到游戏里的显示大小。如果区别看不出来，优先调眉形和嘴角，再考虑加眼泪或红晕。

## 动手试一轮

修手里一只透明杯时先做两个蒙版草案。一个只盖错误杯沿，另一个沿相邻背景多留一圈。用 OLD 核对手指和反光线有没有被选进去，再决定提交哪一版。导出后同时看深浅两色底，找透明边缘残留。

[创意玩法实验室](../../lab/zh-CN/README.md) · [18 草稿精修](../../lab/zh-CN/18-sketch.md) · [19 透明素材](../../lab/zh-CN/19-alpha.md)

**接下来**　[图生图、Vibe 与精准参考](references.md) · [无限画布与历史记录](canvas.md) · [费用、备份与常见问题](faq.md)

---

[项目首页](../../../README.md)　/　[教程目录](README.md)
