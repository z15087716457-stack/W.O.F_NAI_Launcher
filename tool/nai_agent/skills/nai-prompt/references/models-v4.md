# V4 / V4.5

以下写法适用于 V4 和 V4.5。更早的模型优先用英文 Tag，不套用下文的角色栏、数值权重或画面文字语法。

## 表达画面

以英文 Tag 为主。能用 Tag 准确表达的就用 Tag，表达不清的地方用自然的英文句子补充，不必硬凑。Tag 用小写，以逗号和空格分隔。

例如，牵手用 `holding hands` 就够了。如果两人的指尖将碰未碰，改用 `Their fingertips almost touch.`，省去 `holding hands`。

主提示词和所有角色栏的正向内容共用约 512 个 T5 token。篇幅紧张时，优先保留影响画面的关键区别，删去重复描述。

## 角色栏

需要分别控制人物时，在主提示词写总人数（如 `2girls`）、场景和共同特征。各角色栏用不带数量的 `girl`、`boy` 或 `other` 开头，分别描述外观和动作。

最多 6 个角色栏。手动定位按 5×5 网格粗略安排，让栏位顺序、坐标和画面描述彼此一致。

可用动作前缀区分双方。例如，主动拥抱的一方写 `source#hug`，被抱的一方写 `target#hug`。相互拥抱时双方都写 `mutual#hug`。这些标记不总是可靠，关系不清时可补一句英文。

## 权重与负面

`{fog}` 加强，`[fog]` 减弱。也可用数值控制程度，如 `1.2::fog::` 或 `0.7::fog::`。末尾的 `::` 结束权重范围。

正向写 `0.7::fog::` 仍在描述雾。想避开雾，可以在负面栏写 `fog`。负面栏中加强某个词，会加强对它的回避。只想让其中一人不戴眼镜，就把 `glasses` 写进该角色的负面栏。

V4.5 还可以在正向用负数权重针对性抑制某个概念，如 `-1::fog::`。V4 不支持负数权重。

## 特殊 Tag 与预设

这些词按需选用，不用整组添加。预设已有的词通常无需重复。

质量档有 `best quality`、`amazing quality`、`great quality`、`normal quality`、`bad quality`、`worst quality`。

美学档有 `top aesthetic`、`very aesthetic`、`aesthetic`、`displeasing`、`very displeasing`。V4.5 另支持 `masterpiece`。

`year XXXX` 引导对应年代的画风，如 `year 2010`。故事发生的年代可通过服饰、建筑等细节表现。

`location` 表示画面有具体场景，室内外不限。两款 V4.5 的标准质量预设都含这个词。

数据集标签放在主提示词最前。`fur dataset` 偏向兽人题材，Studio 开启 Furry 模式时会自动加入。V4.5 另支持 `background dataset`，适合摄影风格的无人场景、动物肖像和静物。

两代的 Curated 标准质量预设都含 `rating:general`。V4.5 Curated 还含 `-0.8::feet::`，需要突出脚部时留意。

V4 和 V4.5 均不支持 V5 的复杂度标签或真正的 Alpha 透明输出。

## 画面文字

仅支持英文。加入 `text, english text`，把要显示的文字放在主提示词末尾，如 `Text: OPEN`。以实际发送的文本为准，留意预设追加的后缀。V4 Full 和两款 V4.5 的标准质量预设都含 `no text`。调整预设须有用户授权。
