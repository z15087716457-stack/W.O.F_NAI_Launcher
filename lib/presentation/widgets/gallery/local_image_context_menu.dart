import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_icons.dart';

import '../../../core/utils/localization_extension.dart';
import '../common/image_action_menu.dart';

enum LocalImageContextAction {
  details,
  selectStack,
  pinStack,
  detachStack,
  splitStack,
  sendToTextToImage,
  sendToImg2Img,
  sendToStyleTransfer,
  sendToPreciseReference,
  saveToPreciseRefLibrary,
  sendToKrita,
  upscale,
  importMetadata,
  placeOnCanvas,
  copyImage,
  copyPrompt,
  copySeed,
  moveTo,
  copyTo,
  showInFolder,
  delete,
}

class LocalImageContextMenu {
  const LocalImageContextMenu._();

  static Future<LocalImageContextAction?> show(
    BuildContext context, {
    required Offset position,
    required bool hasImportableMetadata,
    required bool hasPrompt,
    required bool hasSeed,
    required bool isKritaConnected,
    bool canPlaceOnCanvas = true,
    bool hasStack = false,
    bool isCover = false,
    bool partial = false,
  }) {
    final l = context.l10n;
    ImageMenuAction<LocalImageContextAction> item(
      LocalImageContextAction value,
      String label,
      IconData icon, {
      bool enabled = true,
      bool destructive = false,
    }) => ImageMenuAction(
      value: value,
      label: label,
      icon: icon,
      enabled: enabled,
      destructive: destructive,
    );
    return ImageActionMenu.show<LocalImageContextAction>(
      context,
      position: position,
      quickActions: [
        item(
          LocalImageContextAction.copyImage,
          l.imageViewer_copyImage,
          StudioIcons.galleryCopy,
        ),
        item(
          LocalImageContextAction.copyPrompt,
          l.localGallery_copyPrompt,
          StudioIcons.galleryCopy,
          enabled: hasPrompt,
        ),
      ],
      actions: [
        if (hasStack)
          ImageMenuAction(
            label: l.galleryStackTitle,
            icon: Icons.layers_outlined,
            children: [
              item(
                LocalImageContextAction.selectStack,
                l.localGallery_selectGroup,
                Icons.select_all,
              ),
              if (!isCover)
                item(
                  LocalImageContextAction.pinStack,
                  l.galleryStackPin,
                  Icons.photo_outlined,
                ),
              item(
                LocalImageContextAction.detachStack,
                l.galleryStackDetach,
                Icons.remove_circle_outline,
              ),
              item(
                LocalImageContextAction.splitStack,
                partial ? l.galleryStackRemoveMatches : l.galleryStackSplit,
                Icons.layers_clear_outlined,
              ),
            ],
          ),
        item(
          LocalImageContextAction.details,
          l.imageMenu_details,
          Icons.info_outline,
        ),
        item(
          LocalImageContextAction.sendToImg2Img,
          l.drop_img2img,
          StudioIcons.imageToImage,
        ),
        if (hasImportableMetadata)
          item(
            LocalImageContextAction.importMetadata,
            l.localGallery_importImageMetadata,
            StudioIcons.galleryImport,
          ),
        item(
          LocalImageContextAction.placeOnCanvas,
          l.img2img_placeOnCanvas,
          Icons.crop_free,
          enabled: canPlaceOnCanvas,
        ),
        item(
          LocalImageContextAction.showInFolder,
          l.localGallery_showInFolder,
          StudioIcons.galleryReveal,
        ),
        const ImageMenuAction.divider(),
        ImageMenuAction(
          label: l.imageMenu_creation,
          icon: StudioIcons.referenceFocus,
          children: [
            item(
              LocalImageContextAction.sendToTextToImage,
              l.onlineGallery_sendToTextToImage,
              StudioIcons.gallerySpark,
              enabled: hasImportableMetadata,
            ),
            item(
              LocalImageContextAction.sendToStyleTransfer,
              l.drop_vibeTransfer,
              StudioIcons.styleTransfer,
            ),
            item(
              LocalImageContextAction.sendToPreciseReference,
              l.drop_characterReference,
              StudioIcons.referenceFocus,
            ),
            item(
              LocalImageContextAction.saveToPreciseRefLibrary,
              l.drop_saveToPreciseRefLibrary,
              StudioIcons.galleryBookmarkAdd,
            ),
            item(
              LocalImageContextAction.upscale,
              l.gallery_upscale,
              StudioIcons.galleryUpscale,
            ),
            item(
              LocalImageContextAction.sendToKrita,
              l.localGallery_sendToKrita,
              StudioIcons.galleryBrush,
              enabled: isKritaConnected,
            ),
          ],
        ),
        ImageMenuAction(
          label: l.imageMenu_fileActions,
          icon: Icons.folder_outlined,
          children: [
            item(
              LocalImageContextAction.moveTo,
              l.localGallery_moveTo,
              StudioIcons.galleryMove,
            ),
            item(
              LocalImageContextAction.copyTo,
              l.localGallery_copyTo,
              StudioIcons.galleryCopy,
            ),
          ],
        ),
        const ImageMenuAction.divider(),
        item(
          LocalImageContextAction.delete,
          l.common_delete,
          StudioIcons.galleryTrash,
          destructive: true,
        ),
      ],
    );
  }
}
