import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';

typedef SceneArtist = ({
  String name,
  Future<({String text, int tokens})?> Function(String) compose,
  VoidCallback cancel,
});

/// Closing the sheet keeps the draft; only Adopt replaces the reader's
/// selection. Retrying a caption or an image never advances the game.
class StoryArtDialog extends StatefulWidget {
  const StoryArtDialog({
    super.key,
    required this.page,
    required this.onChange,
    required this.suggest,
    required this.onSuggest,
    required this.pick,
    required this.request,
    required this.projects,
    required this.promote,
    this.artist,
  });
  final StoryArtPage page;
  final ValueChanged<StoryArtPage> onChange;
  final bool suggest;
  final ValueChanged<bool> onSuggest;
  final Future<List<String>> Function() pick;
  final VoidCallback request;
  final Map<String, String> projects;
  final bool Function(String, String) promote;
  final SceneArtist? artist;
  @override
  State<StoryArtDialog> createState() => _StoryArtDialogState();
}

class _StoryArtDialogState extends State<StoryArtDialog> {
  late StoryArtPage page = widget.page;
  late final selected = [...page.adopted];
  late String? focused = selected.firstOrNull ?? page.candidates.firstOrNull;
  late bool suggestions = widget.suggest;
  late final input = TextEditingController(text: page.prompt);
  String? message;
  bool promoting = false, loading = false;
  Object? pending;
  @override
  void dispose() {
    if (pending != null) widget.artist?.cancel();
    input.dispose();
    super.dispose();
  }

  void keep(StoryArtPage value) {
    page = value.copyWith(suggested: false);
    widget.onChange(page);
  }

  Future<void> compose() async {
    final agent = widget.artist!;
    final mark = Object();
    final before = input.text;
    final range = input.selection;
    final text = range.isValid && !range.isCollapsed
        ? range.textInside(before)
        : before;
    if (text.trim().isEmpty) return;
    setState(() {
      pending = mark;
      message = null;
    });
    final reply = await agent.compose(text);
    if (!mounted || pending != mark) return;
    setState(() {
      pending = null;
      if (reply == null) {
        message = context.l10n.bridge_conflict;
        return;
      }
      input.text = reply.text;
      keep(page.copyWith(prompt: reply.text));
      message = '${reply.tokens} tok';
    });
  }

  Future<void> add() async {
    setState(() => loading = true);
    final images = await widget.pick();
    keep(page.offer(images));
    if (!mounted) return;
    setState(() {
      loading = false;
      if (images.isNotEmpty) focused = images.last;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n, c = context.ui, artist = widget.artist;
    final compact = MediaQuery.sizeOf(context).width < 620;
    final photo = focused;
    return StudioDialogFrame(
      title: l.rpPhoto,
      subtitle: page.title,
      width: 730,
      maxHeight: 824,
      glyph: UiGlyphs.image,
      bodyPadding: EdgeInsets.all(compact ? 12 : 20),
      body: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l.rpPhotoMoment,
                    style: UiText.sans(
                      13,
                      color: c.ink,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  l.rpPhotoSuggested,
                  style: UiText.sans(12, color: c.muted),
                ),
                const SizedBox(width: 7),
                Semantics(
                  toggled: suggestions,
                  label: l.rpPhotoSuggested,
                  child: UiPressable(
                    onTap: () {
                      setState(() => suggestions = !suggestions);
                      widget.onSuggest(suggestions);
                    },
                    builder: (_, _) => UiSwitch(value: suggestions),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: c.bg,
                borderRadius: BorderRadius.circular(9),
              ),
              padding: const EdgeInsets.all(12),
              child: TextField(
                key: const Key('plate-prompt'),
                controller: input,
                readOnly: pending != null,
                minLines: 2,
                maxLines: 5,
                style: UiText.sans(13, color: c.ink, height: 1.65),
                decoration: uiBareDecoration(hintText: l.rpPhotoIntro),
                onChanged: (s) => keep(page.copyWith(prompt: s)),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 5,
              runSpacing: 6,
              children: [
                if (artist != null)
                  UiBtn(
                    key: const Key('plate-prepare'),
                    tone: UiBtnTone.ghost,
                    tooltip: l.rpPhotoModel,
                    onTap: pending == null
                        ? compose
                        : () {
                            artist.cancel();
                            setState(() => pending = null);
                          },
                    children: [
                      UiGlyph(
                        pending == null ? UiGlyphs.spark : UiGlyphs.close,
                      ),
                      Text(pending == null ? l.rpPhotoAsk : l.common_cancel),
                    ],
                  ),
                UiIconButton(
                  tooltip: l.rpPhotoCopy,
                  glyph: UiGlyphs.copy,
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: input.text)),
                ),
                if (artist != null)
                  Text(artist.name, style: UiText.sans(11, color: c.muted)),
                if (pending != null)
                  Text(
                    l.rpPhotoWaiting,
                    style: UiText.sans(12, color: c.goldInk),
                  ),
                if (message != null)
                  Text(message!, style: UiText.sans(12, color: c.muted)),
              ],
            ),
            if (artist != null)
              Text(l.rpPhotoModel, style: UiText.sans(11.5, color: c.faint)),
            const SizedBox(height: 16),
            if (photo != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: ColoredBox(
                  color: c.bg,
                  child: SizedBox(
                    height: compact ? 170 : 218,
                    child: _image(photo, BoxFit.contain),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: 8,
                  children: [
                    for (final (i, path) in page.candidates.indexed)
                      Semantics(
                        button: true,
                        selected: selected.contains(path),
                        label: '${l.gwArtDrafts} ${i + 1}',
                        child: InkWell(
                          key: Key('plate-pick-$i'),
                          onTap: () => setState(() {
                            promoting = false;
                            focused = path;
                            if (!selected.remove(path)) selected.add(path);
                          }),
                          child: Container(
                            width: 86,
                            height: 66,
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: selected.contains(path)
                                    ? c.accent
                                    : photo == path
                                    ? c.strong
                                    : c.line,
                                width: 1.5,
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  _image(path, BoxFit.cover),
                                  if (selected.contains(path))
                                    Positioned(
                                      top: 2,
                                      right: 2,
                                      child: Container(
                                        width: 19,
                                        height: 19,
                                        decoration: BoxDecoration(
                                          color: c.accent,
                                          shape: BoxShape.circle,
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          '${selected.indexOf(path) + 1}',
                                          style: UiText.mono(
                                            11,
                                            color: c.onAccent,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(l.rpPhotoSelect, style: UiText.sans(11.5, color: c.muted)),
              const SizedBox(height: 10),
            ],
            Wrap(
              spacing: 6,
              runSpacing: 8,
              children: [
                UiBtn(
                  key: const Key('plate-file'),
                  onTap: loading ? null : add,
                  children: [
                    const UiGlyph(UiGlyphs.upload),
                    Text(l.rpPhotoAdd),
                  ],
                ),
                UiBtn(
                  key: const Key('plate-request'),
                  onTap: pending != null
                      ? null
                      : () {
                          Navigator.pop(context);
                          widget.request();
                        },
                  children: [
                    const UiGlyph(UiGlyphs.palette),
                    Text(l.rpPhotoRequest),
                  ],
                ),
                if (photo != null && widget.projects.isNotEmpty)
                  UiBtn(
                    key: const Key('plate-promote'),
                    onTap: () => setState(() => promoting = !promoting),
                    tone: UiBtnTone.ghost,
                    children: [
                      const UiGlyph(UiGlyphs.layers),
                      Text(l.rpPhotoProject),
                    ],
                  ),
                if (photo != null && !page.adopted.contains(photo))
                  UiIconButton(
                    tooltip: l.rpPhotoDiscard,
                    glyph: UiGlyphs.trash,
                    onPressed: () => setState(() {
                      selected.remove(photo);
                      keep(
                        page.copyWith(
                          candidates: [...page.candidates]..remove(photo),
                        ),
                      );
                      focused = page.candidates.firstOrNull;
                      promoting = false;
                    }),
                  ),
              ],
            ),
            if (promoting && photo != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final e in widget.projects.entries)
                      UiBtn(
                        onTap: () => setState(() {
                          message = widget.promote(e.key, photo)
                              ? l.gwBriefSaved
                              : l.bridge_conflict;
                          promoting = false;
                        }),
                        children: [Text(e.value)],
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        UiBtn(
          tone: UiBtnTone.ghost,
          onTap: () => Navigator.pop(context),
          children: [Text(l.rpPhotoSave)],
        ),
        if (page.candidates.isNotEmpty)
          UiBtn(
            key: const Key('plate-adopt'),
            tone: UiBtnTone.primary,
            onTap: selected.isEmpty
                ? null
                : () {
                    keep(
                      page.copyWith(adopted: [...selected], collapsed: false),
                    );
                    Navigator.pop(context);
                  },
            children: [
              Text(
                '${compact ? l.common_confirm : l.rpPhotoPick} · ${selected.length}',
              ),
            ],
          ),
      ],
    );
  }

  Widget _image(String path, BoxFit fit) => Image.file(
    File(path),
    fit: fit,
    errorBuilder: (ctx, _, _) =>
        Center(child: UiGlyph(UiGlyphs.image, color: ctx.ui.faint)),
  );
}
