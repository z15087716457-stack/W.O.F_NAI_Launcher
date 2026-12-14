import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/work_library.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_text.dart';
import '../kit/ui_inputs.dart';
import 'jacket.dart';

/// Changes belong to this library entry, never to the manuscript or save.
class JacketDesigner extends StatefulWidget {
  const JacketDesigner({
    super.key,
    required this.jacket,
    required this.banner,
    required this.work,
    required this.apply,
    required this.done,
    required this.pick,
    required this.toggle,
    this.commission,
  });

  final LibraryWork work;
  final ValueChanged<WorkImprint> apply;
  final VoidCallback done;
  final JacketArt jacket;
  final Uint8List? banner;
  final void Function(LibraryArt, bool reset) pick;
  final VoidCallback toggle;
  final VoidCallback? commission;

  @override
  State<JacketDesigner> createState() => _JacketDesignerState();
}

class _JacketDesignerState extends State<JacketDesigner> {
  void update({
    int? print,
    String? author,
    String? subtitle,
    String? synopsis,
  }) {
    final old = widget.work.imprint;
    widget.apply((
      print: print ?? old.print,
      author: author ?? old.author,
      subtitle: subtitle ?? old.subtitle,
      synopsis: synopsis ?? old.synopsis,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n, c = context.ui;

    Widget slot(LibraryArt art, String name, Uint8List? bytes) {
      final ratio = switch (art) {
        LibraryArt.cover => 2 / 3,
        LibraryArt.banner => 16 / 9,
        LibraryArt.logo => 2.0,
      };
      return Expanded(
        child: Column(
          children: [
            UiPressable(
              key: ValueKey('pick-${art.name}'),
              onTap: () => widget.pick(art, false),
              builder: (context, hover) => Container(
                height: 80,
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: hover ? c.hover : c.page,
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: AspectRatio(
                  aspectRatio: ratio,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: bytes != null
                        ? Image.memory(
                            bytes,
                            fit: art == LibraryArt.logo
                                ? BoxFit.contain
                                : BoxFit.cover,
                          )
                        : ColoredBox(
                            color: c.control,
                            child: Center(
                              child: UiGlyph(
                                UiGlyphs.plus,
                                size: 14,
                                color: hover ? c.ink : c.faint,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    name,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(12, color: c.muted),
                  ),
                ),
                if (bytes != null)
                  UiIconButton(
                    glyph: UiGlyphs.close,
                    tooltip: art == LibraryArt.cover
                        ? l.wlResetCover
                        : l.ag_editRemoveImage,
                    onPressed: () => widget.pick(art, true),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l.wlDesign,
                style: UiText.sans(14, color: c.ink, weight: FontWeight.w600),
              ),
            ),
            UiBtn(
              tone: UiBtnTone.ghost,
              onTap: widget.done,
              children: [const UiGlyph(UiGlyphs.check), Text(l.wlReady)],
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          spacing: 8,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            slot(LibraryArt.cover, l.wlCovers, widget.jacket.cover),
            slot(LibraryArt.banner, l.wlBanner, widget.banner),
            slot(LibraryArt.logo, l.wlLogo, widget.jacket.logo),
          ],
        ),
        const SizedBox(height: 10),
        if (widget.commission != null)
          UiBtn(
            tone: UiBtnTone.ghost,
            onTap: widget.commission,
            children: [const UiGlyph(UiGlyphs.palette), Text(l.gwArt)],
          ),
        UiPressable(
          onTap: widget.toggle,
          builder: (context, hover) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l.wlOverlay,
                    style: UiText.sans(13, color: hover ? c.ink : c.muted),
                  ),
                ),
                UiSwitch(value: widget.jacket.overlay, activeColor: c.goldInk),
              ],
            ),
          ),
        ),
        if (widget.jacket.cover == null) ...[
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(l.wlPreset, style: UiText.sans(12, color: c.muted)),
          ),
          const SizedBox(height: 8),
          for (int j = 0; j < 2; j++)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(
                spacing: 5,
                children: [
                  for (int i = j * 6; i < (j + 1) * 6; i++)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: jacketPrint(widget.work) == i,
                        label: '${l.wlPreset} ${i + 1}',
                        child: UiPressable(
                          key: ValueKey('print-$i'),
                          onTap: () => update(print: i),
                          builder: (_, over) => Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                width: 1.5,
                                color: jacketPrint(widget.work) == i
                                    ? c.accent
                                    : over
                                    ? c.muted
                                    : Colors.transparent,
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: AspectRatio(
                                aspectRatio: 2 / 3,
                                child: printImage(i, width: 112),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
        const SizedBox(height: 12),
        for (final input in [
          (l.wlBy, widget.work.imprint.author, (String v) => update(author: v)),
          (
            l.wlSubtitle,
            widget.work.imprint.subtitle,
            (String v) => update(subtitle: v),
          ),
          if (widget.work.kind == WorkKind.book)
            (
              l.wlAbout,
              widget.work.imprint.synopsis,
              (String v) => update(synopsis: v),
            ),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 78,
                  child: Text(input.$1, style: UiText.sans(12, color: c.muted)),
                ),
                Expanded(
                  child: UiTextInput(value: input.$2, onChanged: input.$3),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
