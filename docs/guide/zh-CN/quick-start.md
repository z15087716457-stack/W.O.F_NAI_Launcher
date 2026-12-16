[项目首页](../../../README.md)　/　[教程目录](README.md)

<p align="center"><strong>简体中文</strong> · <a href="../zh-TW/quick-start.md">繁體中文</a> · <a href="../en/quick-start.md">English</a> · <a href="../ja/quick-start.md">日本語</a> · <a href="../ko/quick-start.md">한국어</a></p>

# 安装与首次生图

这次只做两张图。第一张确认账号和保存路径可用，第二张从原图读回参数，只改天气。

## 1　下载与安装

**[正式版下载](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)**

| 系统 | 文件名末尾 | 怎么用 |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | 推荐。安装到当前用户目录，创建快捷方式。 |
| Windows 10 / 11 x64 | `_Portable.zip` | 解压到独立目录，打开 `nai_launcher.exe`。 |
| macOS 13.5+，Apple 芯片和 Intel | `_macOS_3.0.0_Portable.zip` | 解压后将应用移入「应用程序」。更新时退出并用 Finder 替换。 |

已经有旧版本？先按[备份说明](faq.md)保存数据。首次启动若出现系统警告，先核对下载来源和校验值。

## 2　连接生图服务

- **NovelAI**　用账号登录，或在 NovelAI 账户设置里创建 Persistent Token，粘贴到登录页。请勿把 Token 发到聊天或反馈截图里。

- **兼容服务**　填写服务方给出的地址和凭证。Studio 显示的官网估算可能与服务方的账单不同。

- **游客**　跳过登录，先试[标签百科](tags-wiki.md)或[本地画廊](gallery.md)。在线生图前再接入账号。

## 3　画一张雨夜车站

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../../docs/images/readme/zh/hero-dark.webp">
  <img src="../../../docs/images/readme/zh/hero.webp" alt="生图页和无限画布" width="100%">
</picture>

**1.** 打开「生图」，左上选可用的 V5 或 V4.5 模型。先用预设尺寸，张数选 1。把下面这行放进基础提示词，暂时留空角色框。

~~~text
train station, night, rain, empty platform, streetlight, reflection, wide shot
~~~

**2.** 看生成按钮附近的预计用量和可用额度。确认后点「生成」。中间画布出现结果后，从右侧历史记录打开大图。

**3.** 在设置的「存储与图库」确认保存位置，在本地画廊找到原图。点「复用参数」，把 `rain` 换成 `snow`，确认本次费用后再生成。保留原文件，截图通常无法读回参数。

## 不想先花额度，也能熟悉这三个入口

用游客模式添加一个已有图片的小文件夹，在画廊试日期筛选和双图对比。再到标签百科搜 `train station`，把站台、反光、长椅存进积木。回生图页插入它，试着在固定和随机之间切换。到这里都不必点「生成」。

## 动手试一轮

留一张可以找回来的首图。用一件黄色外套和空车站做题，生成前记下模型、尺寸和单张估算。完成后在本地画廊按今天的日期找到原件，打开右侧核对种子，再回到生图页。下次即使忘了自己写过什么，也有一条回去的路。

[创意玩法实验室](../../lab/zh-CN/README.md) · [08 镜头语言](../../lab/zh-CN/08-camera.md) · [10 色彩实验](../../lab/zh-CN/10-palette.md)

**接下来**　[生图参数与多角色构图](generation.md) · [本地画廊与参数复用](gallery.md) · [费用、备份与常见问题](faq.md)

---

[项目首页](../../../README.md)　/　[教程目录](README.md)
