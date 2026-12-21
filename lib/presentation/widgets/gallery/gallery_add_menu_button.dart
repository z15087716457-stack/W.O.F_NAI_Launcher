import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../ui/kit/ui_context_menu.dart';
import '../common/studio_icons.dart';

enum _GalleryAddAction { createCategory, importFolder }

/// Compact add menu anchored to the Local Gallery sidebar title button.
class GalleryAddMenuButton extends StatefulWidget {
  const GalleryAddMenuButton({
    super.key,
    required this.onCreateCategory,
    required this.onImportFolder,
  });

  final VoidCallback onCreateCategory;
  final VoidCallback onImportFolder;

  @override
  State<GalleryAddMenuButton> createState() => _GalleryAddMenuButtonState();
}

class _GalleryAddMenuButtonState extends State<GalleryAddMenuButton> {
  final GlobalKey _buttonKey = GlobalKey();

  Future<void> _showMenu() async {
    final anchorContext = _buttonKey.currentContext;
    if (anchorContext == null) return;
    final l10n = context.l10n;
    final action = await showStudioContextMenu<_GalleryAddAction>(
      context: context,
      position: studioAnchorFromContext(
        anchorContext,
        offset: const Offset(0, 4),
      ),
      width: 184,
      items: [
        StudioContextMenuItem(
          value: _GalleryAddAction.createCategory,
          icon: StudioIcons.galleryFolderPlus,
          label: l10n.localGallery_createCategoryTitle,
        ),
        StudioContextMenuItem(
          value: _GalleryAddAction.importFolder,
          icon: StudioIcons.galleryFolderImport,
          label: l10n.localGallery_importFolder,
        ),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case _GalleryAddAction.createCategory:
        widget.onCreateCategory();
      case _GalleryAddAction.importFolder:
        widget.onImportFolder();
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: _buttonKey,
      onPressed: _showMenu,
      tooltip: context.l10n.localGallery_newOrImport,
      icon: const Icon(StudioIcons.galleryPlus, size: 18),
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        padding: EdgeInsets.zero,
        fixedSize: const Size(30, 30),
        minimumSize: const Size(30, 30),
      ),
    );
  }
}
