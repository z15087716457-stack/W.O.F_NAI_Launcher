import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_studio_dialog.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_text.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:nai_launcher/core/utils/localization_extension.dart';

/// 网络故障排除对话框
///
/// 提供常见的网络问题解决方案提示
class NetworkTroubleshootingDialog extends StatelessWidget {
  const NetworkTroubleshootingDialog({super.key});

  /// 显示对话框
  static Future<void> show(BuildContext context) {
    return showStudioDialog(
      context: context,
      builder: (context) => const NetworkTroubleshootingDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return StudioDialogFrame(
      width: 468,
      title: l10n.api_error_network,
      icon: Icons.wifi_find_rounded,
      body: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            _buildTipItem(
              context,
              icon: Icons.check_circle_outline,
              title: l10n.auth_troubleshoot_checkConnection_title,
              description: l10n.auth_troubleshoot_checkConnection_desc,
            ),
            _buildTipItem(
              context,
              icon: Icons.refresh,
              title: l10n.auth_troubleshoot_retry_title,
              description: l10n.auth_troubleshoot_retry_desc,
            ),
            _buildTipItem(
              context,
              icon: Icons.vpn_lock,
              title: l10n.auth_troubleshoot_proxy_title,
              description: l10n.auth_troubleshoot_proxy_desc,
            ),
            _buildTipItem(
              context,
              icon: Icons.security,
              title: l10n.auth_troubleshoot_firewall_title,
              description: l10n.auth_troubleshoot_firewall_desc,
            ),
            _buildTipItem(
              context,
              icon: Icons.cloud_off,
              title: l10n.auth_troubleshoot_serverStatus_title,
              description: l10n.auth_troubleshoot_serverStatus_desc,
            ),
          ],
        ),
      ),
      actions: [
        StudioDialogBtn(
          label: l10n.common_close,
          tone: StudioDialogBtnTone.primary,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  /// 构建提示项
  Widget _buildTipItem(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String description,
  }) {
    final c = context.ui;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.control,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: c.border),
          ),
          child: Icon(icon, size: 15, color: c.ink),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: UiText.sans(12.5, weight: FontWeight.w600, color: c.ink),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                style: UiText.sans(12, color: c.muted, height: 1.45),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
