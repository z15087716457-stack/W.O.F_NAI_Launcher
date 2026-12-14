import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';

Future<void> showStoryReport(
  BuildContext context,
  Set<String> missing, {
  required bool exporting,
}) => showStudioDialog<void>(
  context: context,
  builder: (ctx) {
    final l = ctx.l10n, c = ctx.ui;
    return StudioDialogFrame(
      key: const Key('story-file-report'),
      width: 456,
      title: exporting
          ? l.rpOmittedAssets(missing.length)
          : l.rpMissingAssets(missing.length),
      subtitle: l.rpAssetLimit,
      body: SingleChildScrollView(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
          decoration: BoxDecoration(
            color: c.control,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: UiGlyph(UiGlyphs.alert, size: 15, color: c.goldInk),
              ),
              Expanded(
                child: SelectableText(
                  missing.join('\n'),
                  style: UiText.mono(12, color: c.ink, height: 1.8),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        UiBtn(
          tone: UiBtnTone.solid,
          onTap: () => Navigator.of(ctx).pop(),
          children: [Text(l.common_ok)],
        ),
      ],
    );
  },
);
