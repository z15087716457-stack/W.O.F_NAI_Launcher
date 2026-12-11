import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_studio_dialog.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_text.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';

import '../../../core/utils/localization_extension.dart';

/// 确认对话框类型
enum ThemedConfirmDialogType {
  /// 普通确认（使用主题色）
  normal,

  /// 危险操作确认（红色警示）
  danger,

  /// 警告确认（橙色警示）
  warning,

  /// 信息提示（仅确认按钮）
  info,
}

/// 通用确认对话框
///
/// 用于删除确认、清空确认等简单的二选一场景。
/// 支持四种类型：普通、危险、警告、信息提示。
///
/// 使用示例:
/// ```dart
/// final confirmed = await ThemedConfirmDialog.show(
///   context: context,
///   title: '删除确认',
///   content: '确定要删除吗？',
///   confirmText: '删除',
///   type: ThemedConfirmDialogType.danger,
/// );
/// if (confirmed) { ... }
/// ```
class ThemedConfirmDialog extends StatelessWidget {
  /// 对话框标题
  final String title;

  /// 对话框内容
  final String content;

  /// 确认按钮文字
  final String confirmText;

  /// 取消按钮文字（info 类型时不显示）
  final String? cancelText;

  /// 对话框类型
  final ThemedConfirmDialogType type;

  /// 自定义图标（可选）
  final IconData? icon;

  const ThemedConfirmDialog({
    super.key,
    required this.title,
    required this.content,
    required this.confirmText,
    this.cancelText,
    this.type = ThemedConfirmDialogType.normal,
    this.icon,
  });

  /// 显示确认对话框
  ///
  /// 返回 `true` 表示用户点击了确认，`false` 表示取消
  static Future<bool> show({
    required BuildContext context,
    required String title,
    required String content,
    String? confirmText,
    String? cancelText,
    ThemedConfirmDialogType type = ThemedConfirmDialogType.normal,
    IconData? icon,
  }) async {
    final l10n = context.l10n;
    final result = await showStudioDialog<bool>(
      context: context,
      builder: (ctx) => ThemedConfirmDialog(
        title: title,
        content: content,
        confirmText: confirmText ?? l10n.common_confirm,
        cancelText: cancelText ?? l10n.common_cancel,
        type: type,
        icon: icon,
      ),
    );
    return result ?? false;
  }

  /// 显示删除确认对话框
  static Future<bool> showDelete({
    required BuildContext context,
    required String itemName,
    String? title,
    String? content,
    String? confirmText,
    String? cancelText,
  }) {
    final l10n = context.l10n;
    return show(
      context: context,
      title: title ?? l10n.common_confirmDelete,
      content: content ?? l10n.common_deleteItemConfirm(itemName),
      confirmText: confirmText ?? l10n.common_delete,
      cancelText: cancelText ?? l10n.common_cancel,
      type: ThemedConfirmDialogType.danger,
      icon: Icons.delete_outline,
    );
  }

  /// 显示清空确认对话框
  static Future<bool> showClearAll({
    required BuildContext context,
    required int count,
    required String itemType,
    String? title,
    String? content,
    String? confirmText,
    String? cancelText,
  }) {
    final l10n = context.l10n;
    return show(
      context: context,
      title: title ?? l10n.common_confirmClear,
      content: content ?? l10n.common_clearAllItemsConfirm(count, itemType),
      confirmText: confirmText ?? l10n.common_clear,
      cancelText: cancelText ?? l10n.common_cancel,
      type: ThemedConfirmDialogType.danger,
      icon: Icons.delete_sweep_outlined,
    );
  }

  /// 显示信息提示对话框（仅确认按钮）
  static Future<bool> showInfo({
    required BuildContext context,
    required String title,
    required String content,
    String? confirmText,
    IconData? icon,
  }) async {
    final l10n = context.l10n;
    final result = await showStudioDialog<bool>(
      context: context,
      builder: (ctx) => ThemedConfirmDialog(
        title: title,
        content: content,
        confirmText: confirmText ?? l10n.common_gotIt,
        cancelText: null,
        type: ThemedConfirmDialogType.info,
        icon: icon ?? Icons.info_outline,
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final isDanger = type == ThemedConfirmDialogType.danger;
    final isWarning = type == ThemedConfirmDialogType.warning;
    final confirmTone = isDanger
        ? StudioDialogBtnTone.danger
        : StudioDialogBtnTone.primary;

    return StudioDialogFrame(
      width: 408,
      title: title,
      icon: icon,
      danger: isDanger,
      warning: isWarning,
      showHeaderDivider: false,
      onClose: () => Navigator.of(context).pop(false),
      body: Text(
        content,
        style: UiText.sans(13, color: c.muted, height: 1.55),
      ),
      actions: [
        if (cancelText != null && type != ThemedConfirmDialogType.info)
          StudioDialogBtn(
            label: cancelText!,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        StudioDialogBtn(
          label: confirmText,
          tone: confirmTone,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}
