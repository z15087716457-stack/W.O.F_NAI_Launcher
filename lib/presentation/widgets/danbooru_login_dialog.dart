import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/services/danbooru_auth_service.dart';
import '../../../core/utils/localization_extension.dart';
import '../ui/kit/ui_colors.dart';
import '../ui/kit/ui_studio_dialog.dart';
import '../ui/kit/ui_text.dart';
import 'common/app_toast.dart';

/// Danbooru 登录对话框
class DanbooruLoginDialog extends ConsumerStatefulWidget {
  const DanbooruLoginDialog({super.key});

  @override
  ConsumerState<DanbooruLoginDialog> createState() =>
      _DanbooruLoginDialogState();
}

class _DanbooruLoginDialogState extends ConsumerState<DanbooruLoginDialog> {
  final _usernameController = TextEditingController();
  final _apiKeyController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isLoading = false;
  bool _obscureApiKey = true;

  @override
  void dispose() {
    _usernameController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    final success = await ref
        .read(danbooruAuthProvider.notifier)
        .login(_usernameController.text.trim(), _apiKeyController.text.trim());

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (success) {
      Navigator.of(context).pop();
      AppToast.success(context, context.l10n.danbooru_loginSuccess);
    }
  }

  InputDecoration _fieldDecoration(
    UiColors c, {
    required String hint,
    required IconData prefixIcon,
    Widget? suffixIcon,
  }) => InputDecoration(
    isDense: true,
    filled: true,
    fillColor: c.control,
    hintText: hint,
    hintStyle: UiText.sans(13, color: c.faint),
    contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
    prefixIcon: Icon(prefixIcon, size: 16, color: c.muted),
    prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
    suffixIcon: suffixIcon,
    suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: c.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: c.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: c.strong),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: c.error),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: c.error),
    ),
    errorStyle: UiText.sans(11, color: c.error),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final authState = ref.watch(danbooruAuthProvider);

    return StudioDialogFrame(
      width: 420,
      title: context.l10n.danbooru_loginTitle,
      subtitle: context.l10n.danbooru_loginHint,
      icon: Icons.login_rounded,
      body: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StudioField(
              label: context.l10n.danbooru_username,
              trailing: '*',
              child: TextFormField(
                controller: _usernameController,
                textInputAction: TextInputAction.next,
                style: UiText.sans(13, color: c.ink),
                cursorColor: c.ink,
                decoration: _fieldDecoration(
                  c,
                  hint: context.l10n.danbooru_usernameHint,
                  prefixIcon: Icons.person_outline,
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return context.l10n.danbooru_usernameRequired;
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(height: 14),
            StudioField(
              label: 'API Key',
              trailing: '*',
              child: TextFormField(
                controller: _apiKeyController,
                obscureText: _obscureApiKey,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _login(),
                style: UiText.sans(13, color: c.ink),
                cursorColor: c.ink,
                decoration: _fieldDecoration(
                  c,
                  hint: context.l10n.danbooru_apiKeyHint,
                  prefixIcon: Icons.key_outlined,
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureApiKey
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 16,
                      color: c.muted,
                    ),
                    onPressed: () =>
                        setState(() => _obscureApiKey = !_obscureApiKey),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return context.l10n.danbooru_apiKeyRequired;
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: _openApiKeyPage,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.open_in_new_rounded, size: 13, color: c.muted),
                      const SizedBox(width: 5),
                      Text(
                        context.l10n.danbooru_howToGetApiKey,
                        style: UiText.sans(
                          12,
                          color: c.muted,
                        ).copyWith(decoration: TextDecoration.underline),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (authState.error != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: c.error.withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: c.error.withValues(alpha: .35)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline_rounded, color: c.error, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        authState.error!,
                        style: UiText.sans(12, color: c.error),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        StudioDialogBtn(
          label: context.l10n.common_cancel,
          onPressed: _isLoading ? null : () => Navigator.pop(context),
        ),
        StudioDialogBtn(
          key: const Key('danbooru-login-submit'),
          label: context.l10n.auth_login,
          tone: StudioDialogBtnTone.primary,
          loading: _isLoading,
          onPressed: _isLoading ? null : _login,
        ),
      ],
    );
  }

  Future<void> _openApiKeyPage() async {
    final uri = Uri.parse('https://danbooru.donmai.us/profile');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}
