import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/models/auth/saved_account.dart';
import '../../../data/providers/auth_provider.dart';
import '../../ui/kit/ui_studio_dialog.dart';

class AccountCredentialsDialog extends ConsumerStatefulWidget {
  const AccountCredentialsDialog({super.key, required this.account});
  final SavedAccount account;
  @override
  ConsumerState<AccountCredentialsDialog> createState() =>
      _AccountCredentialsDialogState();
}

class _AccountCredentialsDialogState
    extends ConsumerState<AccountCredentialsDialog> {
  final controller = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy || controller.text.trim().isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(authNotifierProvider.notifier)
          .replaceSavedAccountCredential(widget.account.id, controller.text);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = context.l10n.settings_credentialsWereNotUpdatedCheck,
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => StudioDialogFrame(
    width: 420,
    title: context.l10n.settings_updateCredentials2,
    subtitle: widget.account.displayName,
    icon: Icons.key_outlined,
    onClose: busy ? null : () => Navigator.pop(context),
    actions: [
      StudioDialogBtn(
        label: context.l10n.common_cancel,
        onPressed: busy ? null : () => Navigator.pop(context),
      ),
      StudioDialogBtn(
        label: busy
            ? context.l10n.settings_checking
            : context.l10n.common_save,
        tone: StudioDialogBtnTone.primary,
        loading: busy,
        onPressed: busy ? null : save,
      ),
    ],
    body: StudioField(
      label: 'Token',
      help: context.l10n.settings_enterNewSignInToken,
      error: error,
      child: StudioTextField(
        key: const Key('settings-account-credential'),
        controller: controller,
        enabled: !busy,
        obscureText: true,
        autofocus: true,
        error: error != null,
        onSubmitted: (_) => save(),
      ),
    ),
  );
}
