import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/utils/localization_extension.dart';
import '../../data/services/gelbooru_auth_service.dart';
import '../providers/online_gallery_provider.dart';
import '../ui/kit/ui_colors.dart';
import '../ui/kit/ui_studio_dialog.dart';
import '../ui/kit/ui_text.dart';
import 'common/app_toast.dart';

class GelbooruCredentialsDialog extends ConsumerStatefulWidget {
  const GelbooruCredentialsDialog({super.key});

  @override
  ConsumerState<GelbooruCredentialsDialog> createState() =>
      _GelbooruCredentialsDialogState();
}

class _GelbooruCredentialsDialogState
    extends ConsumerState<GelbooruCredentialsDialog> {
  static final Uri _accountSettingsUri = Uri.parse(
    'https://gelbooru.com/index.php?page=account&s=options',
  );

  final _formKey = GlobalKey<FormState>();
  final _userIdController = TextEditingController();
  final _apiKeyController = TextEditingController();
  bool _isLoading = true;
  bool _obscureApiKey = true;

  @override
  void initState() {
    super.initState();
    Future<void>(() async {
      final notifier = ref.read(gelbooruAuthProvider.notifier);
      await notifier.ensureInitialized();
      if (!mounted) return;
      final credentials = ref.read(gelbooruAuthProvider).credentials;
      if (credentials != null) {
        _userIdController.text = credentials.userId.toString();
        _apiKeyController.text = credentials.apiKey;
      }
      setState(() => _isLoading = false);
    });
  }

  @override
  void dispose() {
    _userIdController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);
    final success = await ref
        .read(gelbooruAuthProvider.notifier)
        .configure(_userIdController.text, _apiKeyController.text);
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (!success) return;

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final savedMessage = context.l10n.gelbooru_saved;
    final galleryNotifier = ref.read(onlineGalleryNotifierProvider.notifier);
    galleryNotifier.invalidateGelbooruFavorites();
    Navigator.of(context).pop();
    AppToast.successOnOverlay(overlay, savedMessage);
    await galleryNotifier.refresh();
  }

  Future<void> _removeCredentials() async {
    setState(() => _isLoading = true);
    await ref.read(gelbooruAuthProvider.notifier).logout();
    if (!mounted) return;
    final galleryNotifier = ref.read(onlineGalleryNotifierProvider.notifier);
    galleryNotifier.invalidateGelbooruFavorites();
    Navigator.of(context).pop();
    await galleryNotifier.refresh();
  }

  String _errorText(GelbooruAuthError error) {
    switch (error) {
      case GelbooruAuthError.invalidInput:
        return context.l10n.gelbooru_invalidInput;
      case GelbooruAuthError.invalidCredentials:
        return context.l10n.gelbooru_invalidCredentials;
      case GelbooruAuthError.rateLimited:
        return context.l10n.gelbooru_rateLimited;
      case GelbooruAuthError.timeout:
        return context.l10n.gelbooru_timeout;
      case GelbooruAuthError.server:
        return context.l10n.gelbooru_serverError;
      case GelbooruAuthError.network:
        return context.l10n.gelbooru_networkError;
      case GelbooruAuthError.malformedResponse:
        return context.l10n.gelbooru_malformedResponse;
      case GelbooruAuthError.storage:
        return context.l10n.gelbooru_storageError;
      case GelbooruAuthError.unknown:
        return context.l10n.gelbooru_unknownError;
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
    final authState = ref.watch(gelbooruAuthProvider);

    return StudioDialogFrame(
      width: 440,
      title: context.l10n.gelbooru_configureTitle,
      subtitle: context.l10n.gelbooru_configureHint,
      icon: Icons.key_rounded,
      body: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioField(
                label: context.l10n.gelbooru_userId,
                trailing: '*',
                child: TextFormField(
                  key: const Key('gelbooru-user-id-field'),
                  controller: _userIdController,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  enabled: !_isLoading,
                  style: UiText.sans(13, color: c.ink),
                  cursorColor: c.ink,
                  decoration: _fieldDecoration(
                    c,
                    hint: context.l10n.gelbooru_userIdHint,
                    prefixIcon: Icons.person_outline,
                  ),
                  validator: (value) {
                    final userId = int.tryParse(value?.trim() ?? '');
                    if (userId == null || userId <= 0) {
                      return context.l10n.gelbooru_userIdRequired;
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
                  key: const Key('gelbooru-api-key-field'),
                  controller: _apiKeyController,
                  obscureText: _obscureApiKey,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _save(),
                  enabled: !_isLoading,
                  style: UiText.sans(13, color: c.ink),
                  cursorColor: c.ink,
                  decoration: _fieldDecoration(
                    c,
                    hint: context.l10n.gelbooru_apiKeyHint,
                    prefixIcon: Icons.key_outlined,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscureApiKey
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 16,
                        color: c.muted,
                      ),
                      onPressed: _isLoading
                          ? null
                          : () => setState(
                              () => _obscureApiKey = !_obscureApiKey,
                            ),
                    ),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return context.l10n.gelbooru_apiKeyRequired;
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
                  onTap: _isLoading
                      ? null
                      : () => launchUrl(
                          _accountSettingsUri,
                          mode: LaunchMode.externalApplication,
                        ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.open_in_new_rounded,
                          size: 13,
                          color: c.muted,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          context.l10n.gelbooru_openAccountSettings,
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
                  width: double.infinity,
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: c.error.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: c.error.withValues(alpha: .35)),
                  ),
                  child: Text(
                    _errorText(authState.error!),
                    style: UiText.sans(12, color: c.error),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (authState.isConfigured)
          StudioDialogBtn(
            label: context.l10n.gelbooru_removeCredentials,
            tone: StudioDialogBtnTone.danger,
            onPressed: _isLoading ? null : _removeCredentials,
          ),
        StudioDialogBtn(
          label: context.l10n.common_cancel,
          onPressed: _isLoading ? null : () => Navigator.of(context).pop(),
        ),
        StudioDialogBtn(
          label: context.l10n.gelbooru_save,
          tone: StudioDialogBtnTone.primary,
          loading: _isLoading,
          onPressed: _isLoading ? null : _save,
        ),
      ],
    );
  }
}
