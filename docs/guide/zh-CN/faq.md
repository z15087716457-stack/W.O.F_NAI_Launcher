[项目首页](../../../README.md)　/　[教程目录](README.md)

<p align="center"><strong>简体中文</strong> · <a href="../zh-TW/faq.md">繁體中文</a> · <a href="../en/faq.md">English</a> · <a href="../ja/faq.md">日本語</a> · <a href="../ko/faq.md">한국어</a></p>

# 费用、备份与常见问题

## 升级前要备份哪些东西？

**1.** 先保存当前工作，从托盘完全退出。Windows 复制程序旁实际存在的下列目录到另一个位置。macOS 备份用户 Library 下 Application Support 中的应用数据目录。

~~~text
user-data/
agent-data/
text-agent-data/
writing-studio-data/
~~~

**2.** 另存自定义图库、外部 Markdown 书稿、工作区和媒体。升级前抽查一张原图和一章正文，确认副本能打开。先保留备份，尤其是准备使用旧卸载器时。

**3.** 旧作品库首次打开会先备份索引再迁移到 v12。旧版可能读不了新索引。需要回退时同时保留对应版本的数据库、媒体和原稿。

## 怎么选包和更新？

**[正式版下载](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)**

| 系统 | 文件名末尾 | 怎么用 |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | 推荐。安装到当前用户目录，创建快捷方式。 |
| Windows 10 / 11 x64 | `_Portable.zip` | 解压到独立目录，打开 `nai_launcher.exe`。 |
| macOS 13.5+，Apple 芯片和 Intel | `_macOS_3.0.0_Portable.zip` | 解压后将应用移入「应用程序」。更新时退出并用 Finder 替换。 |

Windows 安装版和 2.2.4 起的便携版支持应用内更新。更早的便携版要手动更新并保留数据目录。迁移 Windows 旧安装目录时，从「设置 → 备份与重置」打开迁移预览，核对图库路径。macOS 退出后用 Finder 替换应用。

Windows 可能提示发布者未知，macOS 包尚未经过 Apple 公证。请核对仓库、版本、文件名和发布页对应的 SHA-256。校验不一致就停止安装。

## 为什么费用或可选张数变了？

先检查模型、分辨率、步数、张数和参考图编码。单张尺寸变化会影响批次上限。用 V5 时留意电池和切换 Anlas 的确认。兼容服务按自己的规则结算。翻译和助手使用的模型可能另外计费。本机放大和本地检索不扣 Anlas。

<a href="../../../docs/images/readme/zh/stats.webp"><img src="../../../docs/images/readme/zh/stats.webp" alt="统计与用量趋势" width="100%"></a>

## 登录失败或请求没返回怎么办？

先确认当前账号、端点和网络，区分生图服务与助手模型。超时后先查历史记录和服务端用量，再决定是否重试。生成请求会上传提示词和生效的图片，在线搜索会发送查询，远程助手会接收相关上下文。

仍有问题可到 [GitHub Issues](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues) 提供 Studio 版本、系统、安装方式、复现步骤和脱敏后的错误信息。请遮住 Token、密钥、私人路径和未公开的原图或书稿。

## 如何把一次异常说清楚？

例如「Windows 便携版 3.0，在生图页导入带参数的 PNG，选择读取提示词并取消勾选种子，返回后种子发生变化」。再补充这是每次都出现，还是只发生在某个模型。这个句式只是报告示例。能提供不含私密信息的最小样张，就不必上传整个工作区。

## 动手试一轮

做一次不覆盖原件的备份抽查。在单独位置打开一张备份 PNG 和一份书稿，确认原始尺寸、可读正文、引用的外部图片都在。记录程序版本和备份日期。遇到账单争议另保留请求时间和服务端记录，对外分享前遮掉账号与密钥。

[创意玩法实验室](../../lab/zh-CN/README.md) · [23 创作习惯](../../lab/zh-CN/23-habits.md) · [28 素材管理员](../../lab/zh-CN/28-curator.md)

**接下来**　[安装与首次生图](quick-start.md) · [本地画廊与参数复用](gallery.md) · [NAI Agent 图像助手](nai-agent.md)

---

[项目首页](../../../README.md)　/　[教程目录](README.md)
