[项目首页](../../../README.md)　/　[教程目录](../../guide/zh-CN/README.md)　/　[创意玩法实验室](README.md)

<p align="center"><strong>简体中文</strong> · <a href="../zh-TW/21-taste.md">繁體中文</a> · <a href="../en/21-taste.md">English</a> · <a href="../ja/21-taste.md">日本語</a> · <a href="../ko/21-taste.md">한국어</a></p>

# 21 · 个人审美档案，先遮住画师名

用三张公开样图练习读色，再从自己的收藏和落选图里找偏好。

**操作入口**　[本地画廊与参数复用](../../guide/zh-CN/gallery.md) · [本地语义检索与以图搜图](../../guide/zh-CN/rag.md) · [无限画布与历史记录](../../guide/zh-CN/canvas.md)

## 从哪里开始

先看下方三幅作品，每张只看三秒。记下第一眼落在哪里、人物占画面多少、哪一块最亮。给「最想挂墙上」和「最想借来画下一张」各投一票。

### 公开作品观察

<table>
  <tr>
    <td width="33%" valign="top"><a href="../../../assets/images/explore-example-c01.jpg"><img src="../../../assets/images/explore-example-c01.jpg" alt="薄荷绿色遗迹中的小小身影" width="100%"></a><br><sub>A · 薄荷绿色遗迹中的小小身影</sub></td>
    <td width="33%" valign="top"><a href="../../../assets/images/explore-example-c04.jpg"><img src="../../../assets/images/explore-example-c04.jpg" alt="深蓝水边的白裙" width="100%"></a><br><sub>B · 深蓝水边的白裙</sub></td>
    <td width="33%" valign="top"><a href="../../../assets/images/explore-example-c12.jpg"><img src="../../../assets/images/explore-example-c12.jpg" alt="粉色背景的近大远小" width="100%"></a><br><sub>C · 粉色背景的近大远小</sub></td>
  </tr>
</table>

三幅图来自仓库的画风探索样例。它们的题材和构图不同，适合练习观察。仅凭这些图无法判断某个标签或参考强度的效果。

<details>
<summary>看过再展开，复算两组像素占比</summary>

按 A、B、C 顺序，RGB 三个通道都至少为 200 的像素分别占 12.6%、1.3%、12.5%。同一像素最大与最小通道相差至少 96 的占 0.8%、22.1%、68.1%。这是两种粗略的计数方式，阈值由本练习设定。它们没有衡量美感，也无法代替人眼感受到的亮度。

在仓库根目录用装有 Pillow 的 Python 运行。每行依次输出图号、浅亮占比和通道差值较大的占比。

~~~python
from PIL import Image

for number in ('01', '04', '12'):
    with Image.open(f'assets/images/explore-example-c{number}.jpg') as src:
        rgb = src.convert('RGB')
        pixels = list(rgb.get_flattened_data() if hasattr(rgb, 'get_flattened_data') else rgb.getdata())
    light = sum(min(p) >= 200 for p in pixels)
    spread = sum(max(p) - min(p) >= 96 for p in pixels)
    print(number, round(100 * light / len(pixels), 1), round(100 * spread / len(pixels), 1))
~~~

</details>

## 动手做与对照

**1.** A 的斜坡把人衬得很小，B 的白裙被深蓝海面托出来，C 靠近镜头的腿切过大片粉色。试着用手遮住三个人物，再投一次。排名会不会变？

**2.** 展开测量说明。A 和 C 的浅亮像素占比接近，强色差区域却相差很大。把「我喜欢明亮」拆成「大片浅底」「深底亮点」「强烈撞色」，挑一句最接近的。

**3.** 从同一时期抽六张收藏，再取同题材六张未收藏。隐藏参数，逐对选一张并写原因。最后才查画师串，在两组里分别数同一种特征出现几次。

<details>
<summary>本地画廊与图片信息</summary>

<a href="../../images/readme/zh/gallery.webp"><img src="../../images/readme/zh/gallery.webp" alt="本地画廊与图片信息" width="100%"></a>

<sub>截图使用 3.0 实际界面和演示数据，画师名、提示词、余额及对话仅供示意。</sub>

</details>

### 试写一页实验笔记

如果第一票选 A，第二票选 C，先写「挂墙想看空间，画下一张想学动作」。试把 C 的低机位放进 A 的遗迹，观察巨物的压迫感会不会吃掉人物的冲劲。

### 哪里容易跑偏

未收藏有时只是忘了点星。把拿不准的样本移到待定，换一批题材复查，别把一场连抽当成长久口味。

### 再往前走一步

给下次创作写一条可推翻的预测，例如「即使没有人物，我仍会选暗蓝底上的小块白光」。留一张故意违反它的图。

**[这次留下什么](README.md#sheet)**　样本来源及筛选条件 / 入选理由 / 一个反例 / 新收藏集或下次题目

## 顺着这个思路继续

- [23 创作习惯分析，画得最多的真是最喜欢的吗？](23-habits.md)
- [27 让 Agent 做画风研究员，找出柔光从哪里来](27-researcher.md)

---

[← 上一篇](20-pixel.md) · [图库与审美](README.md#g5) · [创意玩法实验室](README.md) · [下一篇 →](22-salvage.md)
