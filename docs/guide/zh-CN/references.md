[项目首页](../../../README.md)　/　[教程目录](README.md)

<p align="center"><strong>简体中文</strong> · <a href="../zh-TW/references.md">繁體中文</a> · <a href="../en/references.md">English</a> · <a href="../ja/references.md">日本語</a> · <a href="../ko/references.md">한국어</a></p>

# 图生图、Vibe 与精准参考

把图片拖进生图窗口，先决定希望下一张保留什么。只想取回提示词和参数时，选择读取生成信息。

## 按目标选入口

- **图生图**　沿用草稿或照片的大致构图。载入底图，提示词描述想得到的画面，先小幅调整重绘强度。强度提高后，更容易偏离原有轮廓。

**模型支持**　V4 可用 Vibe。V4.5 可在 Vibe 和精准参考之间选择。V5 使用精准参考，支持单独参考服装。Vibe 当前不支持 V5。

- **Vibe 风格迁移**　需要接近样图的颜色和笔触时，从 Vibe 库选图，查看当前模型的编码状态，调整信息提取量和强度。首次编码可能产生费用，保留可复用的编码。

- **精准参考**　V4.5 可选角色、风格或两者。V5 还能单独指定服装，或让角色参考同时带上衣服。确认每张图右边的类型和启用状态。

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/refs-vibe.webp"><img src="../../../docs/images/readme/zh/refs-vibe.webp" alt="Vibe 参考库" width="100%"></a><br><sub>Vibe 参考库</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/zh/refs-precise.webp"><img src="../../../docs/images/readme/zh/refs-precise.webp" alt="精准参考的类型与强度" width="100%"></a><br><sub>精准参考的类型与强度</sub></td>
  </tr>
</table>

## 实例　让角色换一件雨衣

**1.** 选择 V5。第一张设为角色参考，关掉「同时参考服装」。第二张用雨衣的参考图，类型选「服装」。

**2.** 提示词写人物动作和环境，去掉与新衣服冲突的描述。先出一张看脸和衣领。若衣服没跟上，只调服装参考强度再比。

## 参考图没生效时

同时挂载两类参考时，精准参考优先于 Vibe。V5 局部重绘会暂停精准参考，有效精准参考也可能让 Turbo 切到 Full。检查模式、暂停标记、实际生效的参考和重新计算的消耗。

## 给角色做一张参考诊断表

固定相同的模型、角色描述和种子，分别试无参考、只挂角色、只挂衣服、两者都挂。每张表格里单独记脸、发型、衣领、袖口四项。单挂时都好、一起挂就跑偏，先看角色图是否也在参考服装，再调整其中一项的强度。试验中人物变得太像参考图的姿势，可以换一张背景更干净、动作更中性的参考。

**接下来**　[局部重绘、导演工具与放大](image-tools.md) · [生图参数与多角色构图](generation.md) · [本地画廊与参数复用](gallery.md)

---

[项目首页](../../../README.md)　/　[教程目录](README.md)
