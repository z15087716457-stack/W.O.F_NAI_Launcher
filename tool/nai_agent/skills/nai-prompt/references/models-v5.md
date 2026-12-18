# V5 / N5

适用于 V5 Curated、Full 和 Full Turbo。

## 表达画面

按画面需要，自行选择 Tag、自然语言或两者混用。几个词就能说准的，不必扩写。一句话就能写清的，也不必拆成一串 Tag。混写时，让两者各自提供有用的信息。

例如，雨中一把红伞，写 `rain, red umbrella` 就够了。若满街都是伞，只有街尽头那把是红的，可以直接写 `The street is packed with umbrellas. Only the one at the far end is red.` 想画成夜晚的水彩，再加 `night, watercolor (medium)` 即可。

英文 Tag 通常用小写，以逗号和空格分隔。V5 能理解英语、日语等多种语言的描述。遵循用户指定的语言和写法。

## 角色栏

需要分别控制人物时，在主提示词写总人数（如 `2girls`）、场景和共同特征。各角色栏用不带数量的 `girl`、`boy` 或 `other` 开头，分别描述外观和动作。

V5 支持自由定位。让栏位顺序、位置和画面描述彼此一致。两人共撑一把伞时，主提示词可以写清谁握着伞、伞偏向谁。

也可用动作前缀区分双方。主动拥抱的一方写 `source#hug`，被抱的一方写 `target#hug`。相互拥抱时双方都写 `mutual#hug`。这些标记不总是可靠，关系不清时可用一句话说明。

## 权重与负面

`{fog}` 加强，`[fog]` 减弱。也可用数值控制程度，如 `1.2::fog::` 或 `0.7::fog::`。末尾的 `::` 结束权重范围。

正向写 `0.7::fog::` 仍在描述雾。想避开雾，可以在负面栏写 `fog`，也可以在正向用负数权重抑制它，如 `-1::fog::`。

负面栏中加强某个词，会加强对它的回避。只想让其中一人不戴眼镜，就把 `glasses` 写进该角色的负面栏。

Full Turbo（Medium Effort）使用固定负面预设，主栏和角色栏的自定义负面均不生效。可在正向用负数权重抑制个别概念。保留原有负面草稿，不要整栏转成负数权重。

## 特殊 Tag 与预设

按需选用，预设已有的词通常无需重复。

复杂度有 `low complexity`、`medium complexity`、`high complexity`、`ultra complexity`。根据画面的繁简和风格选用，无需按提示词长短选档。复杂度越高，画质未必越好。

质量档有 `best quality`、`amazing quality`、`great quality`、`normal quality`、`bad quality`、`worst quality`。

美学档有 `masterpiece`、`top aesthetic`、`very aesthetic`、`aesthetic`、`displeasing`、`very displeasing`。

`year XXXX` 引导对应年代的画风，如 `year 2010`。`meta:novel era` 让画风稍偏复古，`meta:golden era` 稍偏现代。

`location` 表示画面有具体场景，室内外不限。`depthness` 增加明暗层次。`attractive male` 用于突出男性角色的魅力。

视觉小说风格可用 `visual novel art`，也有 `visual novel bg`、`visual novel cg`、`visual novel chibi`、`visual novel sprite` 等细分写法。

数据集标签放在主提示词最前。`fur dataset` 偏向兽人题材，Studio 开启 Furry 模式时会自动加入。`background dataset` 适合摄影风格的无人场景、动物肖像和静物。

`transparent background` 用于透明背景，Studio 开启透明背景时会自动加入。`alpha transparency` 用于局部半透明效果，`has alpha` 泛指使用 Alpha 通道。

## 画面文字

V5 支持中文、日文、英文等多种文字。可用自然语言说明文字的位置和样式。英文可搭配 `text, english text`。在主提示词中用 `Text:` 引出原文，如 `Text: 雨停书店`。多段文字共用一个 `Text:`，段间空一行。

让 `Text:` 和原文位于实际发送文本的末尾。Standard 和 Light 质量预设都含 `no text`，可能干扰短文字。透明背景开关也可能追加 Tag。调整预设或开关须有用户授权。
