# 旧版画风探索预览

这里保留历史界面、截图和测试。正式应用使用 StyleLab。两者共用的文案继续通过 `context.l10n` 或 `currentL10n` 读取，预览专用文案通过 [legacy_l10n.dart](legacy_l10n.dart) 的 `.legacy` 访问。

[l10n/](l10n/) 保存迁出时的五语言 ARB 快照和生成代码。繁体快照取自当时的自动生成结果。正常构建只处理正式应用的语言包，无需更新快照。生产引用检查仅扫描 `lib/`，不把预览或测试当成生产代码。

如需从快照重建预览代码，在源码根目录使用[登记的 Flutter SDK](../../../DEVELOPMENT.md#构建测试与开发命令) 执行以下命令。单独的工作目录可避开根目录的 `l10n.yaml`。

```bash
mkdir -p .dart_tool/explore-l10n
cp pubspec.yaml .dart_tool/explore-l10n/
(
  cd .dart_tool/explore-l10n &&
  flutter gen-l10n --arb-dir=../../tool/ui_shell/legacy_explore/l10n \
    --template-arb-file=explore_en.arb \
    --output-localization-file=explore_localizations.dart \
    --output-class=ExploreLocalizations
)
dart format tool/ui_shell/legacy_explore/l10n/*.dart
flutter test --no-pub test/presentation/ui/explore test/presentation/wiring/style_explore_*_test.dart
```
