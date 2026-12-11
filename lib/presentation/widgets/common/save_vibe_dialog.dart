import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nai_launcher/core/utils/localization_extension.dart';
import 'package:nai_launcher/data/models/vibe/vibe_library_entry.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/presentation/providers/vibe_library_provider.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_colors.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_studio_dialog.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_text.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_icons.dart';
import 'app_toast.dart';

/// 保存 Vibe 到库对话框
///
/// 用于将 Vibe 数据保存到 Vibe 库中
class SaveVibeDialog extends ConsumerStatefulWidget {
  /// 单个 Vibe
  final VibeReference vibe;

  /// 多个 Vibes（可选，用于保存组合）
  final List<VibeReference>? vibes;

  /// 默认名称
  final String? defaultName;

  const SaveVibeDialog({
    super.key,
    required this.vibe,
    this.vibes,
    this.defaultName,
  });

  /// 显示对话框
  static Future<bool> show(
    BuildContext context, {
    required VibeReference vibe,
    List<VibeReference>? vibes,
    String? defaultName,
  }) async {
    final result = await showStudioDialog<bool>(
      context: context,
      builder: (context) =>
          SaveVibeDialog(vibe: vibe, vibes: vibes, defaultName: defaultName),
    );
    return result ?? false;
  }

  @override
  ConsumerState<SaveVibeDialog> createState() => _SaveVibeDialogState();
}

class _SaveVibeDialogState extends ConsumerState<SaveVibeDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _tagController;
  String? _selectedCategoryId;
  final List<String> _tags = [];
  bool _isSaving = false;
  bool _saveAsBundle = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.defaultName ?? widget.vibe.displayName,
    );
    _tagController = TextEditingController();

    // 如果有多个 vibes，默认启用保存为组合
    if (widget.vibes != null && widget.vibes!.length > 1) {
      _saveAsBundle = true;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _tagController.dispose();
    super.dispose();
  }

  void _addTag() {
    final tag = _tagController.text.trim();
    if (tag.isEmpty) return;
    if (_tags.contains(tag)) {
      AppToast.warning(context, context.l10n.toast_tagAlreadyExists);
      return;
    }
    setState(() {
      _tags.add(tag);
      _tagController.clear();
    });
  }

  void _removeTag(String tag) {
    setState(() {
      _tags.remove(tag);
    });
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      AppToast.warning(context, l10n.toast_nameRequired);
      return;
    }

    setState(() => _isSaving = true);

    try {
      final notifier = ref.read(vibeLibraryNotifierProvider.notifier);
      final isBundle =
          widget.vibes != null && widget.vibes!.length > 1 && _saveAsBundle;

      if (isBundle) {
        // 保存为组合
        final result = await notifier.saveBundleEntry(
          widget.vibes!,
          name: name,
          categoryId: _selectedCategoryId,
          tags: _tags,
        );
        if (result == null) {
          throw Exception(l10n.toast_saveBundleFailed);
        }
      } else {
        // 保存单个条目
        final entry = VibeLibraryEntry.fromVibeReference(
          name: name,
          vibeData: widget.vibe,
          categoryId: _selectedCategoryId,
          tags: _tags,
          thumbnail: widget.vibe.thumbnail,
        );
        final result = await notifier.saveEntry(entry);
        if (result == null) {
          throw Exception(l10n.toast_saveEntryFailed);
        }
      }

      if (mounted) {
        AppToast.success(context, l10n.toast_savedToVibeLibrary);
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        AppToast.error(context, l10n.image_saveFailed(e.toString()));
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l10n = context.l10n;

    final categories = ref.watch(
      vibeLibraryNotifierProvider.select((s) => s.categories),
    );

    final hasMultipleVibes = widget.vibes != null && widget.vibes!.length > 1;

    return StudioDialogFrame(
      width: 440,
      title: l10n.vibe_saveToLibrary_title,
      icon: StudioIcons.vibeLibrary,
      onClose: _isSaving ? null : () => Navigator.of(context).pop(false),
      body: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            StudioField(
              label: l10n.vibe_saveToLibrary_nameLabel,
              child: StudioTextField(
                controller: _nameController,
                hint: l10n.vibe_saveToLibrary_nameHint,
                enabled: !_isSaving,
                autofocus: true,
              ),
            ),
            if (categories.isNotEmpty)
              StudioField(
                label: l10n.common_category,
                child: StudioSelect<String?>(
                  value: _selectedCategoryId,
                  enabled: !_isSaving,
                  options: [
                    StudioSelectOption<String?>(
                      value: null,
                      label: l10n.vibeLibrary_uncategorized,
                    ),
                    for (final category in categories)
                      StudioSelectOption<String?>(
                        value: category.id,
                        label: category.displayName,
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => _selectedCategoryId = value),
                ),
              ),
            if (hasMultipleVibes)
              CheckboxListTile(
                title: Text(
                  l10n.vibe_saveToLibrary_saveAsBundle,
                  style: UiText.sans(12.5, weight: FontWeight.w500, color: c.ink),
                ),
                subtitle: Text(
                  l10n.vibe_saveToLibrary_saveAsBundleDescription(
                    widget.vibes!.length,
                  ),
                  style: UiText.sans(11.5, color: c.muted),
                ),
                value: _saveAsBundle,
                onChanged: _isSaving
                    ? null
                    : (value) {
                        setState(() {
                          _saveAsBundle = value ?? false;
                        });
                      },
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
              ),
            StudioField(
              label: l10n.tagLibrary_tags,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: StudioTextField(
                          controller: _tagController,
                          hint: l10n.vibe_saveToLibrary_tagHint,
                          enabled: !_isSaving,
                          onSubmitted: (_) => _addTag(),
                        ),
                      ),
                      StudioDialogBtn(
                        icon: Icons.add_rounded,
                        label: l10n.tag_addTag,
                        onPressed: _isSaving ? null : _addTag,
                      ),
                    ],
                  ),
                  if (_tags.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _tags.map((tag) {
                        return Container(
                          padding: const EdgeInsets.fromLTRB(9, 4, 5, 4),
                          decoration: BoxDecoration(
                            color: c.control,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: c.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 4,
                            children: [
                              Text(tag, style: UiText.sans(11.5, color: c.ink)),
                              GestureDetector(
                                onTap: _isSaving ? null : () => _removeTag(tag),
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 13,
                                  color: c.muted,
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.dark ? const Color(0xFF121212) : c.raised,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: c.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.vibe_info,
                    style: UiText.sans(
                      11.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildInfoRow(
                    context,
                    label: l10n.vibe_name,
                    value: widget.vibe.displayName,
                  ),
                  _buildInfoRow(
                    context,
                    label: l10n.vibe_saveToLibrary_strength,
                    value:
                        '${(widget.vibe.strength * 100).toStringAsFixed(0)}%',
                  ),
                  _buildInfoRow(
                    context,
                    label: l10n.vibe_saveToLibrary_infoExtracted,
                    value:
                        '${(widget.vibe.infoExtracted * 100).toStringAsFixed(0)}%',
                  ),
                  _buildInfoRow(
                    context,
                    label: l10n.vibe_sourceType,
                    value: context.vibeSourceTypeLabel(widget.vibe.sourceType),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        StudioDialogBtn(
          label: l10n.common_cancel,
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
        ),
        StudioDialogBtn(
          label: l10n.common_save,
          tone: StudioDialogBtnTone.primary,
          loading: _isSaving,
          onPressed: _isSaving ? null : _save,
        ),
      ],
    );
  }

  Widget _buildInfoRow(
    BuildContext context, {
    required String label,
    required String value,
  }) {
    final c = context.ui;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(
            width: 68,
            child: Text(label, style: UiText.sans(11.5, color: c.muted)),
          ),
          Expanded(
            child: Text(
              value,
              style: UiText.sans(11.5, weight: FontWeight.w500, color: c.ink),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
