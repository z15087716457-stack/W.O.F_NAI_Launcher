[项目首页](../../../README.md)　/　[教程目录](README.md)

<p align="center"><strong>简体中文</strong> · <a href="../zh-TW/translation.md">繁體中文</a> · <a href="../en/translation.md">English</a> · <a href="../ja/translation.md">日本語</a> · <a href="../ko/translation.md">한국어</a></p>

# 提示词翻译

提示词翻译让你在英文原文旁核对意思，生成和复制仍然使用原文。只想查单个标签时，也可以直接用离线百科。

## 轻量翻译

轻量翻译默认开启，在 Tag 下方显示本地精确匹配的译名。点击翻译图标可隐藏或显示。翻译块保留模型翻译和双向编辑。

输入 `1girl, 1.2::blue eyes::, long hair`，每个命中的标签下面会出现短译。把 `blue eyes` 改成 `blue_eyes`，译名不变。空格、下划线和大小写按同一个标签处理。未命中的短语只显示原文，不请求模型。

## 配置翻译块

**1.** 在「设置 → 模型与接口」添加服务商，填写地址和凭证，选一个能处理文本的模型。也可连接已运行的本机 Ollama。

**2.** 打开「功能分配」，给「提示词翻译」指定模型。标签翻译和百科翻译有单独的选择项。远程模型会接收待译文本，费用由服务商结算。

<a href="../../../docs/images/readme/zh/settings-models.webp"><img src="../../../docs/images/readme/zh/settings-models.webp" alt="模型与功能分配" width="100%"></a>

## 使用翻译块

- **翻译块**　在翻译按钮旁的菜单切换。点译文打开双向编辑窗，把「阴雨天的站台」转回英文，检查模型是否误改人名、数字和权重，满意再应用。中键可在原文和译文间切换。

<a href="../../../docs/images/readme/zh/translation.webp"><img src="../../../docs/images/readme/zh/translation.webp" alt="提示词翻译" width="100%"></a>

配图为旧界面。词库未收录的内容或需要按语境理解的句子，可以切换到翻译块。

**接下来**　[自动补全与标签百科](tags-wiki.md) · [提示词积木](blocks.md) · [NAI Agent 图像助手](nai-agent.md)

---

[项目首页](../../../README.md)　/　[教程目录](README.md)
