import 'package:flutter/material.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/models/game_project.dart';
import '../kit/ui_studio_dialog.dart';

Future<void> openSceneIllustration(
  BuildContext context,
  GameScene page,
  ImageProvider Function(String) image,
) => showStudioDialog<void>(
  context: context,
  builder: (ctx) => StudioDialogFrame(
    title: page.name,
    closeTooltip: ctx.l10n.common_close,
    width: 1260,
    maxHeight: 900,
    body: InteractiveViewer(
      maxScale: 5,
      child: StagePicture(
        backdrop: page.art,
        portrait: page.portrait,
        expression: page.expression,
        image: image,
      ),
    ),
  ),
);

/// A character and its expression share exactly one uncropped canvas.
/// All three layers are scoped to the scene whose edition is being played.
class StagePicture extends StatelessWidget {
  const StagePicture({
    super.key,
    required this.image,
    this.backdrop,
    this.portrait,
    this.expression,
    this.cover = false,
  });
  final String? backdrop, portrait, expression;
  final bool cover;
  final ImageProvider Function(String) image;
  @override
  Widget build(BuildContext context) {
    Widget layer(String id, {bool fill = false}) => Image(
      image: image(id),
      fit: fill ? BoxFit.cover : BoxFit.contain,
      errorBuilder: (context, _, _) =>
          Center(child: Text(context.l10n.onlineGallery_imageUnavailable)),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (backdrop case final id?) layer(id, fill: cover),
        if (portrait != null || expression != null)
          FractionallySizedBox(
            widthFactor: backdrop == null ? 1 : .56,
            alignment: backdrop == null
                ? Alignment.center
                : Alignment.centerRight,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (portrait case final id?) layer(id),
                if (expression case final id?) layer(id),
              ],
            ),
          ),
      ],
    );
  }
}
