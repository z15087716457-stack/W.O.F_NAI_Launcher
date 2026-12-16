[项目首页](../../../README.md)　/　[教程目录](README.md)

<p align="center"><strong>简体中文</strong> · <a href="../zh-TW/nai-agent.md">繁體中文</a> · <a href="../en/nai-agent.md">English</a> · <a href="../ja/nai-agent.md">日本語</a> · <a href="../ko/nai-agent.md">한국어</a></p>

# NAI Agent 图像助手

NAI Agent 是生图页里的图像助手，3.0 内置 Pi 1.9.0。先让它只读分析一张图，再看它怎样把改动送回提示词框。

## 接入模型，选择权限

**1.** 在「设置 → 模型与接口」配置支持工具调用的模型。要它看图时还需视觉能力。模型服务与 NovelAI 生图账号分开配置、分开计费。

**2.** 在生图或画风探索页打开 NAI Agent 侧栏，底部选模型和「只读」。拖入一张图，或用 @ 引用。让它对照当前提示词，列出三处影响光线的词，先不写入。

<a href="../../../docs/images/readme/zh/gen-agent.webp"><img src="../../../docs/images/readme/zh/gen-agent.webp" alt="画布旁的图像助手" width="100%"></a>

## 先看改动，再提交

> 保留角色、画师和构图。把光线拆成清晨、正午、黄昏三组，做成提示词组卡，先不要生成。

**1.** 切换到「询问」后发送上面的要求。点开各项核对角色、负面词和光线，只导入其中一版试试。组卡导入不替你换模型和参考图，记得检查原有输入。

**2.** 对长提示词，可以请它先分成角色、环境和光线三个临时块。在差异卡里查看删改，特别留意原先的权重和角色归属。只想听建议时切回只读。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/agent-card-promptset.webp"><img src="../../../docs/images/readme/zh/agent-card-promptset.webp" alt="提示词组卡" width="100%"></a><br><sub>提示词组卡</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/agent-card-diff.webp"><img src="../../../docs/images/readme/zh/agent-card-diff.webp" alt="提示词差异卡" width="100%"></a><br><sub>提示词差异卡</sub></td>
  </tr>
</table>

「导入」只把提示词送回编辑器。直接点组卡某一幕的「生成」会发起这一幕的单张生成。试改某一幕可以点名要求只改该项，核对新版本的标记。想把分镜留给下次用，在卡片菜单里存为顺序积木。

## 确认用量与工具范围

「自动」可直接处理常规工作区修改，「完全权限」还可执行文件与命令操作。内置助手发起生图或云端图像操作时，逐次查看价格卡，核对动作、张数、余额和估算后再决定。显示零费用也需要确认。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/agent-card-gate.webp"><img src="../../../docs/images/readme/zh/agent-card-gate.webp" alt="操作确认" width="100%"></a><br><sub>操作确认</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/agent-card-images.webp"><img src="../../../docs/images/readme/zh/agent-card-images.webp" alt="本轮结果" width="100%"></a><br><sub>本轮结果</sub></td>
  </tr>
</table>

在聊天框用 / 查看命令和技能，长会话可用 `/compact` 压缩上下文。设置中的 MCP 扩展可用工具。需要外部 Agent 或 Krita 时，打开「桥接与集成」核对授权范围。外部桥接可准备图片草稿，实际生成在 Studio 内发起。

## 把助手用成审图搭档

> 对照这两张图，先说你能直接看到的差别，再列可能的原因。把主观偏好单独放。只提三个能分开验证的改法，先从不需要重新生成的办法开始。

例如先裁掉左边一截，再把背景换成中性灰确认观感，最后才去调整需要重绘的部分。想保留这种工作习惯，可以把审图顺序写成自己的 Skill，让助手每次按同一张清单核对。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/agent-card-ask.webp"><img src="../../../docs/images/readme/zh/agent-card-ask.webp" alt="助手主动询问" width="100%"></a><br><sub>助手主动询问</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/agent-card-settings.webp"><img src="../../../docs/images/readme/zh/agent-card-settings.webp" alt="设置变更预览" width="100%"></a><br><sub>设置变更预览</sub></td>
  </tr>
</table>

## 动手试一轮

把「请帮我改得好看些」改成「保留人物和蓝伞，只提两种能让车站更空旷的办法，列出需要删的词和可能失去的细节」。先只读拿建议，再选一条做差异卡。看到人物词被改，先要求缩小范围。

[创意玩法实验室](../../lab/zh-CN/README.md) · [26 美术指导](../../lab/zh-CN/26-direction.md) · [29 分镜设计师](../../lab/zh-CN/29-storyboard.md)

**接下来**　[提示词积木](blocks.md) · [本地语义检索与以图搜图](rag.md) · [费用、备份与常见问题](faq.md)

---

[项目首页](../../../README.md)　/　[教程目录](README.md)
