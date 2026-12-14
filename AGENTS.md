# W.O.F_NAI_Launcher · 开发约定

NovelAI Flutter 桌面客户端。业务按 `lib/core/`、`lib/data/`、`lib/presentation/` 分层；修改优先复用现有 service、provider 和 widget。

## 按任务查阅

- `04_工具/开发计划/` 中的计划与逆向整理是参考线索，可能含模型误判；用户明确需求决定目标，关键结论结合源码和可复现证据独立核验，不因标注“真值/已核验”就直接采信，发现错误应纠正。
- 开发运行、热重载、代码生成：查 [DEVELOPMENT.md](DEVELOPMENT.md)「构建、测试与开发命令」。
- 准备发布、更新 README 或提交 PR：查 [DEVELOPMENT.md](DEVELOPMENT.md) 对应节。
- 桥接/参数、模型/计费、登录、图库、画布或更新实现：定向查 [OPERATIONAL_NOTES.md](OPERATIONAL_NOTES.md) 对应章节；普通文案或格式修正不需要通读。
- 依赖、资源和 lint 以 `pubspec.yaml`、`analysis_options.yaml` 为准；国际化源文件在 `lib/l10n/`。`app_zh_TW.arb` 与 `zh_tw_labels.dart` 由 `tool/l10n` 生成，不手改，重新生成方法见 [DEVELOPMENT.md](DEVELOPMENT.md)「资源与国际化」。

## 修改与验证

- 依赖变化后 `flutter pub get`；修改 Riverpod、Freezed、JSON、Hive 或路由的生成输入后运行 `dart run tool/generate.dart`。该入口读取 `.devin/codegen.json`，发现所有声明 `.g.dart`／`.freezed.dart` 的业务输入，排除不需要生成的锁定界面；缺 part 的生成注解会报错，不以静默跳过代替生成。
- SDK 切换导致 build_runner 缓存失效时，清理旧输出可能越过 `--build-filter`；生成入口自动备份并恢复已有未提交生成文件。生成前后仍须核对内容哈希，不用重生成覆盖原改动。当前保留原生成工具和运行依赖，旧 analyzer 对新版 SDK 的提示不代表所有新语法已受支持；不得为此改 UI 或擅自升级依赖。
- 界面文案统一写进 `lib/l10n/` 的 ARB，各语言同步补齐，改后运行 `flutter gen-l10n`；有 BuildContext 用 `context.l10n`，模型、服务等无 context 的代码用 `currentL10n`。不要在代码里内联 `zh/en/ja` 三元或只写中文；英日等布局回归用真实字体（`test/helpers/studio_capture_fonts.dart`）。
- 代码按 Dart formatter 与现有分层风格编写。逻辑修复验证受影响路径，需要稳定回归覆盖时补对应测试。
- **界面组件与验收**　新增或修改界面时，先查当前页面同类控件和 [UI 组件库](lib/presentation/ui/kit/)。禁止直接套用旧版组件或让 Flutter / Material 默认外观出现在成品里。缺少合适控件时按当前设计补齐。交付前打开实际入口，用 Flutter 实绘对照已确认的原型或同页控件，检查弹层、菜单和交互状态。
- 测试放在 `test/` 对应功能目录，使用 `flutter_test` / `mocktail`。按影响选择测试和分析范围；仅文档修改不运行 Flutter 全量测试或构建。
- 已有开发会话时，代码修改完成必要验证后运行 `scripts/trigger_hot_reload.ps1`；需要重置状态用 `-Restart`，不要再启动第二个 attach。
- 用户指定自行核验界面时，只构建并交付产物，不自动热重载、重启或操控应用。
- 修改用户提示词、草稿、角色框或桥接状态须先备份并核对最新值。实际生图需用户明确授权，执行前报告单价和余额。
- 生图数量口径（2.8.0 起已移除循环连发）：`batchCount` 锁定为 `1`，每次点击只发起单次请求；单次请求张数按总像素数动态封顶（≤640×640 最多 6 张、≤1536×1536 最多 4 张、更大限 1 张），单图直通分支仍须显式 `copyWith(nSamples: 1)` 防止历史残留。外部 MCP 与 Krita 桥接停用直接生图入口。
- 生图接线核心回归：登记 SDK 下运行 `flutter test --no-pub test/presentation/wiring/generation_backend_test.dart test/presentation/wiring/generation_settings_test.dart test/presentation/wiring/generation_view_mapping_test.dart test/presentation/wiring/generation_editor_wiring_test.dart test/presentation/wiring/generation_comfyui_import_test.dart test/presentation/providers/krita/bridge_draft_version_test.dart`；扩展验证包含 `test/presentation/ui`、`test/presentation/widgets/prompt` 和 `test/presentation/providers/krita`，均使用隔离数据与生成替身，不调用真实生成接口。

## 仓库边界

- 本工作区只运行此目录的自研启动器，源码保持 ASCII 路径。`临时存图/` 不移动、不改名、不合并。
- 不直接 merge 或 cherry-pick 上游提交；先观察差异，再实现所需功能。应用内更新源为 `z15087716457-stack/W.O.F_NAI_Launcher`，保留原项目归属说明。
- 不提交 API token、账号数据、本地日志、构建产物或个人工作流文件；认证调试只记录类型、长度或脱敏前缀。
- 涉及 README 时同步修改 `README.md` 与 `README.en-US.md`，保留互相切换链接；仓库约定以中文版为准。
- 发布前检查 LFS 数据库、版本、CHANGELOG、release notes 和 Windows release build，具体要求见 [DEVELOPMENT.md](DEVELOPMENT.md)。
