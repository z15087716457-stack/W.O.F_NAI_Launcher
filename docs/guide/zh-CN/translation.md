[项目首页](../../../README.md)　/　[教程目录](README.md)

<p align="center"><strong>简体中文</strong> · <a href="../zh-TW/translation.md">繁體中文</a> · <a href="../en/translation.md">English</a> · <a href="../ja/translation.md">日本語</a> · <a href="../ko/translation.md">한국어</a></p>

# 提示词翻译

提示词翻译让你在英文原文旁核对意思，生成和复制仍然使用原文。只想查单个标签时，也可以直接用离线百科。

## 配置翻译服务

**1.** 在「设置 → 模型与接口」添加服务商，填写地址和凭证，选一个能处理文本的模型。也可连接已运行的本机 Ollama。

**2.** 打开「功能分配」，给「提示词翻译」指定模型。标签翻译和百科翻译有单独的选择项。远程模型会接收待译文本，费用由服务商结算。

<a href="../../../docs/images/readme/zh/settings-models.webp"><img src="../../../docs/images/readme/zh/settings-models.webp" alt="模型与功能分配" width="100%"></a>

## 两种模式各试一次

- **轻量翻译**　在提示词工具栏选轻量模式，输入 `rain, warm light, wet pavement` 并点翻译。把 `warm` 改成 `cold`，看到待更新标记后选「翻译新增 / 改动内容」。其他词的译文会保留。

- **翻译块**　在翻译按钮旁的菜单切换。点译文打开双向编辑窗，把「阴雨天的站台」转回英文，检查模型是否误改人名、数字和权重，满意再应用。中键可在原文和译文间切换。

<a href="../../../docs/images/readme/zh/translation.webp"><img src="../../../docs/images/readme/zh/translation.webp" alt="提示词翻译" width="100%"></a>

自动补译默认关闭。开启后会优先查缓存，停笔后补译改动部分。若某个画师名被当成普通词，核对标签类别、别名和命中术语。若整段没有返回，先看功能分配和服务商错误。

## 看懂一段带权重的旧提示词

用 `1.2::warm light, window light::` 试一下。显示译文后对照原文，检查数值、双冒号和词组边界。只改第二个词，再用补译。碰到画师名和普通词同名，先到百科看标签类别，保留确认过的原拼写。

## 动手试一轮

拿「她看着玻璃里的人」试译。你想要玻璃另一侧的陌生人，还是她自己的倒影？分别写成两句，核对译文保留了人物数量、视线方向和玻璃两侧的关系。先把这个区别写清，再考虑给关键词加权。

[创意玩法实验室](../../lab/zh-CN/README.md) · [06 世界观抽签](../../lab/zh-CN/06-world-draw.md) · [08 镜头语言](../../lab/zh-CN/08-camera.md)

**接下来**　[自动补全与标签百科](tags-wiki.md) · [提示词积木](blocks.md) · [NAI Agent 图像助手](nai-agent.md)

---

[项目首页](../../../README.md)　/　[教程目录](README.md)
