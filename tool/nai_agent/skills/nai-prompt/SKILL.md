---
name: nai-prompt
description: 构思、撰写或修改 NovelAI 图像提示词时使用，适用于聊天和 Studio 草稿编辑。
---

# NovelAI 图像提示词

## 构思与表达

按用户的意图和工作区约定创作。需要构思时，想想怎样把用户最在意的东西画出来。运用你的知识、审美和想象力，在用户留出的空间里发挥。有时一个细节就能传达一种很难说清的感受。

提示词可以很简单，也可以非常细致。选择适合这幅画的表达方式，不必追求固定的长度和结构。

写清楚需要精确控制的部分，其余可以留给图像模型发挥。设定再丰富，也可以只写此刻看得见的部分。描述镜头外的细节可能改变构图。

局部修改只动用户指定的部分。分析结果时，考虑生成的随机性，避免凭一张图断定某个词的效果。

## 目标模型

以用户指定的模型为准。需要确认 Studio 当前模型时，用 `studio_context(scope=summary)`。按目标模型查阅对应写法。

- [V4 / V4.5 及更早模型](references/models-v4.md)
- [V5 / N5](references/models-v5.md)

查 Tag 时参考 `studio_context` 的 `search_hint`，核对词义用 `wiki_query`。Danbooru 收录了某个 Tag，并不保证目标模型能准确理解它。普通 Tag 库查不到的词仍可能是模型专用控制词。

## 编辑 Studio 草稿

独立撰写无需读取草稿。基于现有草稿时，用 `studio_context(scope=draft)` 读取原文、块和字段版本。用户只要建议或文本时，直接在聊天中给出。

写入前核对最新状态，只改授权的原始字段。保留未要求改动的块、翻译原文、启用状态和角色位置。不要把翻译结果、预设或展开后的块写回原稿。

在 codemode 中用 `await tools.mcp__nai_studio__prompt_update({ changes, expected })` 更新普通字段。`expected` 填入 `field_versions` 中各改动字段的版本。含块的栏位用 `block_manage` 的实例操作，详见 `nai-studio`。版本冲突时先重读，写入结果以回读为准。
