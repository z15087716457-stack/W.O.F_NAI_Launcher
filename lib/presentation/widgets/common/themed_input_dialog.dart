import 'package:nai_launcher/core/utils/localization_extension.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_studio_dialog.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';

/// 通用输入对话框
///
/// 用于需要用户输入单行文本的场景，如重命名、输入名称等。
///
/// 使用示例:
/// ```dart
/// final name = await ThemedInputDialog.show(
///   context: context,
///   title: '输入名称',
///   hintText: '请输入预设名称',
///   validator: (v) => v.isEmpty ? '名称不能为空' : null,
/// );
/// if (name != null) { ... }
/// ```
class ThemedInputDialog extends StatefulWidget {
  /// 对话框标题
  final String title;

  /// 输入框标签
  final String? labelText;

  /// 输入框提示文字
  final String? hintText;

  /// 初始值
  final String? initialValue;

  /// 输入验证器，返回错误信息或 null
  final String? Function(String)? validator;

  /// 确认按钮文字
  final String? confirmText;

  /// 取消按钮文字
  final String? cancelText;

  /// 是否多行输入
  final bool multiline;

  /// 多行输入时的最大行数
  final int maxLines;

  const ThemedInputDialog({
    super.key,
    required this.title,
    this.labelText,
    this.hintText,
    this.initialValue,
    this.validator,
    this.confirmText,
    this.cancelText,
    this.multiline = false,
    this.maxLines = 5,
  });

  /// 显示输入对话框
  ///
  /// 返回用户输入的文本，取消时返回 null
  static Future<String?> show({
    required BuildContext context,
    required String title,
    String? labelText,
    String? hintText,
    String? initialValue,
    String? Function(String)? validator,
    String? confirmText,
    String? cancelText,
    bool multiline = false,
    int maxLines = 5,
  }) {
    return showStudioDialog<String>(
      context: context,
      builder: (ctx) => ThemedInputDialog(
        title: title,
        labelText: labelText,
        hintText: hintText,
        initialValue: initialValue,
        validator: validator,
        confirmText: confirmText,
        cancelText: cancelText,
        multiline: multiline,
        maxLines: maxLines,
      ),
    );
  }

  @override
  State<ThemedInputDialog> createState() => _ThemedInputDialogState();
}

class _ThemedInputDialogState extends State<ThemedInputDialog> {
  late TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
    // 初始验证
    if (widget.initialValue != null && widget.validator != null) {
      _errorText = widget.validator!(widget.initialValue!);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _validate(String value) {
    setState(() {
      if (widget.validator != null) {
        _errorText = widget.validator!(value);
      }
      // 即使没有 validator，也需要触发 setState 以更新 _canSubmit 状态
    });
  }

  bool get _canSubmit {
    final text = _controller.text.trim();
    if (text.isEmpty) return false;
    if (widget.validator != null && widget.validator!(text) != null) {
      return false;
    }
    return true;
  }

  void _submit() {
    if (_canSubmit) {
      Navigator.of(context).pop(_controller.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final confirmText = widget.confirmText ?? l10n.common_confirm;
    final cancelText = widget.cancelText ?? l10n.common_cancel;
    final input = StudioTextField(
      controller: _controller,
      autofocus: true,
      hint: widget.hintText,
      minLines: widget.multiline ? 3 : 1,
      maxLines: widget.multiline ? widget.maxLines : 1,
      error: _errorText != null,
      onChanged: _validate,
      onSubmitted: widget.multiline ? null : (_) => _submit(),
    );

    return StudioDialogFrame(
      width: widget.multiline ? 460 : 396,
      title: widget.title,
      showHeaderDivider: false,
      body: widget.labelText != null && widget.labelText!.isNotEmpty
          ? StudioField(
              label: widget.labelText!,
              error: _errorText,
              child: input,
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                input,
                if (_errorText != null && _errorText!.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    _errorText!,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
      actions: [
        StudioDialogBtn(
          label: cancelText,
          onPressed: () => Navigator.of(context).pop(),
        ),
        StudioDialogBtn(
          label: confirmText,
          tone: StudioDialogBtnTone.primary,
          onPressed: _canSubmit ? _submit : null,
        ),
      ],
    );
  }
}
