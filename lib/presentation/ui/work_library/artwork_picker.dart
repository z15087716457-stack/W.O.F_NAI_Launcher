import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';

import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_inputs.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_progress.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';

typedef LibraryPhoto = ({String path, String name, ImageProvider preview});
typedef LibraryPhotos = ({List<LibraryPhoto> items, int total});

class ArtworkPicker extends StatefulWidget {
  const ArtworkPicker({
    super.key,
    required this.title,
    required this.aspectRatio,
    required this.contain,
    required this.load,
    required this.openFile,
  });

  final String title;
  final double aspectRatio;
  final bool contain;
  final Future<LibraryPhotos> Function(
    String search,
    bool favorites,
    int offset,
    int limit,
  )?
  load;
  final Future<String?> Function() openFile;

  @override
  State<ArtworkPicker> createState() => _ArtworkPickerState();
}

class _ArtworkPickerState extends State<ArtworkPicker> {
  static const _size = 30;
  int page = 0;
  String query = '';
  bool favorites = false;
  late Future<LibraryPhotos>? pictures = _load();

  Future<LibraryPhotos>? _load() =>
      widget.load?.call(query.trim(), favorites, page * _size, _size);

  void _search({String? text, bool? starred, int next = 0}) {
    setState(() {
      query = text ?? query;
      favorites = starred ?? favorites;
      page = next;
      pictures = _load();
    });
  }

  Future<void> _file() async {
    final path = await widget.openFile();
    if (mounted && path != null) Navigator.of(context).pop(path);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n, c = context.ui;

    return StudioDialogFrame(
      width: 844,
      maxHeight: 670,
      title: '${l.navShell_group_gallery}  /  ${widget.title}',
      headerTrailing: UiBtn(
        tone: UiBtnTone.normal,
        onTap: _file,
        children: [const UiGlyph(UiGlyphs.folder), Text(l.gwArtPick)],
      ),
      body: Column(
        spacing: 14,
        children: [
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: UiSearchField(
                  key: const Key('artwork-search'),
                  value: query,
                  hint: l.floating_searchGallery,
                  onChanged: (v) => _search(text: v),
                ),
              ),
              UiBtn(
                tone: favorites ? UiBtnTone.normal : UiBtnTone.ghost,
                onTap: () => _search(starred: !favorites),
                children: [
                  UiGlyph(
                    UiGlyphs.star,
                    filled: favorites,
                    color: favorites ? c.goldInk : c.muted,
                  ),
                  Text(l.wlFavorites),
                ],
              ),
            ],
          ),
          Expanded(
            child: FutureBuilder(
              future: pictures,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(
                    child: SizedBox(
                      width: 100,
                      child: UiProgressBar(height: 2),
                    ),
                  );
                }
                if (snapshot.hasError) {
                  return Center(
                    child: UiBtn(
                      onTap: () => _search(next: page),
                      children: [
                        Text(l.floating_loadFailed),
                        Text(l.common_retry),
                      ],
                    ),
                  );
                }
                final data = snapshot.requireData;
                final pages = (data.total / _size).ceil();
                return Column(
                  children: [
                    Expanded(
                      child: data.items.isEmpty
                          ? Center(
                              child: Text(
                                l.floating_empty,
                                style: UiText.sans(14, color: c.muted),
                              ),
                            )
                          : GridView.builder(
                              key: ObjectKey(pictures),
                              gridDelegate:
                                  SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: widget.aspectRatio < 1
                                        ? 150
                                        : 205,
                                    childAspectRatio: widget.aspectRatio,
                                    crossAxisSpacing: 10,
                                    mainAxisSpacing: 10,
                                  ),
                              itemCount: data.items.length,
                              itemBuilder: (_, i) => _photo(data.items[i]),
                            ),
                    ),
                    if (pages > 1 || page > 0) ...[
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 12,
                        children: [
                          UiIconButton(
                            glyph: UiGlyphs.chevronLeft,
                            tooltip: l.gwPrevPage,
                            onPressed: page > 0
                                ? () => _search(next: page - 1)
                                : null,
                          ),
                          Text(
                            '${page + 1} / $pages',
                            style: UiText.mono(12, color: c.muted),
                          ),
                          UiIconButton(
                            glyph: UiGlyphs.chevronRight,
                            tooltip: l.gwNextPage,
                            onPressed: page + 1 < pages
                                ? () => _search(next: page + 1)
                                : null,
                          ),
                        ],
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _photo(LibraryPhoto photo) {
    final c = context.ui;
    return Semantics(
      label: photo.name,
      button: true,
      child: UiPressable(
        key: ValueKey(photo.path),
        onTap: () => Navigator.of(context).pop(photo.path),
        builder: (context, hover) => ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: ColoredBox(
            color: c.control,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image(
                  image: photo.preview,
                  fit: widget.contain ? BoxFit.contain : BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      Center(child: UiGlyph(UiGlyphs.image, color: c.faint)),
                ),
                if (hover)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      width: double.infinity,
                      color: c.tipBg.withValues(alpha: .9),
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        photo.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(11, color: c.tipInk),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
