---
name: W.O.F NAI Studio · Text Studio
version: 1.0
design_system: Geist (lib/presentation/ui/kit/ui_colors.dart)
status: Implemented (Phase 1 + Text Adventure unified)
---

# Text Studio · DESIGN.md

## 1. 产品定位与顶层隔离
- **双工作区切换**：在既有 48px `NavRail` 与 236px `NavPanel` 头像下方置入紧凑的「图像 / 文本」双态切换器（快捷键 `Ctrl+Shift+M`）。
- **惰性隔离**：默认进入图像工作区；首次切换至文本工作区时才挂载 `TextStudioWiring` 并异步加载本地故事库。切换工作区时图像分支由 `RetainedBranchViewport` 原位保活，避免重排与状态丢失；`NavViewData.workspace` 为可空契约开关，兼容既有主导航基准截图测试。

## 2. 色彩与表面层级（严格复用 `ui_colors.dart`）
- **深色**：页面 `#0E0E0E` < 顶栏/画布 `#111111` < 侧栏/卡片 `#141414`–`#161616` < 浮层 `#1C1C1C`，1px 细描边 `#262626`。
- **浅色**：页面 `#FAFAFA` < 画布/卡片 `#FFFFFF`，1px 细描边 `#E6E6E6`。
- **语义强调**：品牌蓝 `#005DFF` 仅用于主生成动作按钮；`ok` 绿用于文本冒险徽章与世界书命中高亮；`warn` 琥珀用于对话 `Say` 引用行与手动修订边线；`accent` 蓝用于 AI 续写来源边线与选中态。

## 3. 核心布局与交互不变量
- **三栏骨架**：左栏本地故事库（`262px`）+ 中栏沉浸画布（居中版心 `620 / 700 / 820px` 可调）+ 右栏设定与状态抽屉（`318px`，在 Windows 桌面无边框模式下顶部预留 `WindowChromeScope.heightOf(context)` 高度避让系统窗口按钮）。
- **双层底栏输入区**：上层全宽自增高输入框 + 下层统一 `28px` 齐平动作条（`Do / Say / Story / OOC` 或 `正文追加 / 方向引导` 分段控件、回退、重试、Token 上下文预算条、流式速度与主按钮），杜绝标签与文本框基线错位。
- **文本冒险专属体验**：`Tab` 瞬切四态、回车直接推进回合、`\n>` 自动停止序列防模型抢答、正文清爽引用行、历史任意段落悬停一键「回档至此」、右侧「冒险便签（位置 / 状态 / 随身物品）」自动拼入上下文。
- **图文联动**：悬停任意段落可「挂接本地图片」作为可折叠场景插图（点击支持大图查看），或一键「送去生图」将场景描写送入图像工作区草稿并切回生图页。

## 4. 存储与接口边界
- **纯本地存储**：原子写入 `<applicationSupportDirectory>/text_studio/`（`stories.json`、`lorebooks.json`、`prefs.json`），支持兼容导入导出 `.story` / `.scenario` / `.lorebook`，不触碰图库 `danbooru.db` 与官网云端加密存档。
- **新一代模型协议**：默认走 `https://text.novelai.net/oa/v1/chat/completions`（`xialong-v1`、`glm-4-6`），并自动复用 Studio 已配置的 OpenAI 兼容外部服务商；使用可中断 HTTP/1.1 适配器支持流式即时停止。
