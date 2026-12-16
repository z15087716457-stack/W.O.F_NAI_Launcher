[项目首页](../../../README.md)　/　[教程目录](README.md)

<p align="center"><strong>简体中文</strong> · <a href="../zh-TW/generation.md">繁體中文</a> · <a href="../en/generation.md">English</a> · <a href="../ja/generation.md">日本語</a> · <a href="../ko/generation.md">한국어</a></p>

# 生图参数与多角色构图

画一张双人站台图。目标是左边的人穿红外套，右边的人打蓝伞。先把两人放对，再微调衣服。

## 分开写共用场景和角色

**1.** **基础提示词**里放人数、地点、时间、镜头和画风。这里用横图，留出左右两人的空间。

~~~text
2girls, train station, rainy night, full body, wide shot
~~~

**2.** 加入两个角色，第一栏写左边的人，第二栏写右边的人。将「定位」从「AI 选择」切到「自定义」，在「角色位置」面板把两人分别拖到左右两侧。网格模式会吸附到格子中心。

~~~text
girl, short black hair, red coat, hands in pockets
girl, long brown hair, holding blue umbrella, white jacket
~~~

**3.** 负面提示词里写全图想减少的内容，例如 `text, watermark`。特定人物的限制放在对应角色栏。先生成一张，检查两个人是否串色、重叠或左右互换。

<p align="center"><sub>下图是助手的角色位置预览。手动摆放时，在生图页打开「角色位置」。</sub></p>

<a href="../../../docs/images/readme/zh/agent-card-position.webp"><img src="../../../docs/images/readme/zh/agent-card-position.webp" alt="助手显示的角色位置" width="440"></a>

## 每次只改一个参数

- **种子**　从满意的样图读回并锁住种子，保留模型、尺寸和采样器，只改一个词。固定种子便于对照，改提示词仍可能改变构图。

- **权重**　选中 `red coat`，用 Alt 加滚轮小幅调整。若两个人都变红，检查基础提示词里是否也写了红色，或改用角色参考。

- **尺寸、步数与张数**　先用模型默认步数、单张预览。换尺寸可能改变构图和可选张数。调整步数、打开参考图或增加张数后，重新看 V5 电池和 Anlas 估算。

## 人物位置也可以拿来摆道具

试试画一张桌面静物。主提示词里只写俯拍、木桌和窗边光线。第一个框选择「其他」，写 `open book`，拖向左下。第二个框写 `cup of coffee`，拖向右上。把两者的站位交换，检查光影有没有跟着改变。锚点是位置引导，想精确控制杯口和书角的距离，可以先画底图再图生图。

## 动手试一轮

试一次左右互换。先保存红衣和蓝伞的双人草稿，只交换位置点，人物框内容保持原样。核对颜色跟着人走还是留在了原来的半边。若两边都出现蓝伞，检查公共提示里有无持伞动作，再去查人物框。

[创意玩法实验室](../../lab/zh-CN/README.md) · [14 多人关系](../../lab/zh-CN/14-distance.md) · [15 跨场景一致性](../../lab/zh-CN/15-continuity.md)

**接下来**　[自动补全与标签百科](tags-wiki.md) · [图生图、Vibe 与精准参考](references.md) · [无限画布与历史记录](canvas.md)

---

[项目首页](../../../README.md)　/　[教程目录](README.md)
