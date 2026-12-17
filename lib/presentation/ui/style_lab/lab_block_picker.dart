part of 'style_lab_page.dart';

class _LabBlockPicker extends StatefulWidget {
  const _LabBlockPicker({
    required this.artists,
    required this.paste,
    required this.library,
    required this.blockPicker,
    required this.readBlock,
    required this.drop,
    required this.onClose,
    required this.onAdd,
  });

  final bool artists;
  final String? paste;
  final StyleLibrary library;
  final Widget Function(BlocksDockSelection selection) blockPicker;
  final LabBlock? Function(String id) readBlock;
  final LabDrop? drop;
  final VoidCallback onClose;
  final ValueChanged<List<StyleBlock>> onAdd;

  @override
  State<_LabBlockPicker> createState() => _LabBlockPickerState();
}

class _LabBlockPickerState extends State<_LabBlockPicker> with _Controls {
  late int tab = widget.paste == null ? 0 : 1;
  String name = '';
  late String text = widget.paste ?? '';
  int revision = 0;
  final selected = <String, StyleBlock>{};
  String get prefix => '${widget.artists}/';

  void toggleBlock(String id) {
    if (selected.containsKey(id)) {
      setState(() => selected.remove(id));
      return;
    }
    final block = widget.readBlock(id);
    if (block == null) return;
    final names = StyleBlock.parse(block.content, widget.artists);
    if (names.isEmpty) return;
    setState(() {
      selected[id] = StyleBlock(
        '$prefix$id',
        block.title,
        widget.artists,
        names,
        preview: block.preview,
      );
    });
  }

  void consume(String value) {
    if (!mounted) return;
    setState(() {
      tab = 1;
      text = value;
      revision++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final artists = widget.artists;
    final pasted = tab == 1;
    final names = pasted ? StyleBlock.parse(text, artists) : const <String>[];
    final added = {
      for (final block in widget.library.blocks)
        if (block.id.startsWith(prefix)) block.id.substring(prefix.length),
    };
    final choices = selected.values.toList();
    final enabled = pasted ? names.isNotEmpty : choices.isNotEmpty;
    final note = pasted
        ? (artists
              ? l.styleLabArtistCount(names.length)
              : l.styleLabWordCount(names.length))
        : l.blocks_selectedN(choices.length);
    void submit() {
      if (!pasted) {
        widget.onAdd(choices);
        return;
      }
      widget.onAdd([
        StyleBlock(
          const Uuid().v4(),
          name.trim().isEmpty ? names.first : name.trim(),
          artists,
          names,
        ),
      ]);
    }

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 10, 9),
          child: Row(
            spacing: 10,
            children: [
              glyph(
                artists ? UiGlyphs.palette : _Icons.tune,
                color: c.labTint,
                size: 19,
              ),
              Expanded(
                child: txt(
                  artists ? l.styleLabAddArtist : l.styleLabAddWord,
                  17,
                  bold: true,
                ),
              ),
              button(
                key: const Key('style-picker-close'),
                on: widget.onClose,
                icon: UiGlyphs.close,
                tip: l.wlClose,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: segments([l.styleLabBlockList, l.styleLabPaste], tab, (i) {
            FocusScope.of(context).unfocus();
            setState(() => tab = i);
          }),
        ),
        Expanded(
          child: IndexedStack(
            index: tab,
            sizing: StackFit.expand,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: widget.blockPicker((
                  selected: selected.keys.toSet(),
                  added: added,
                  onToggle: toggleBlock,
                )),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  spacing: 12,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    field(
                      name,
                      (value) => name = value,
                      placeholder: l.styleLabBlockName,
                      key: const Key('style-paste-name'),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (ctx, box) => field(
                          text,
                          (value) => setState(() => text = value),
                          height: box.maxHeight,
                          multi: true,
                          placeholder: l.styleLabPasteHint,
                          key: ValueKey('style-paste-$revision'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        line(),
        if (!pasted && selected.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 70),
              child: SingleChildScrollView(
                primary: false,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final entry in selected.entries)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 185),
                        child: button(
                          key: Key('style-unpick-${entry.key}'),
                          on: () => toggleBlock(entry.key),
                          icon: UiGlyphs.close,
                          height: 32,
                          radius: 9,
                          text: entry.value.title,
                          tip: entry.value.title,
                          selected: true,
                          font: 12,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 16, 15),
          child: Row(
            spacing: 8,
            children: [
              Expanded(child: txt(note, 12, color: c.labSub, lines: 2)),
              button(
                on: widget.onClose,
                text: l.common_cancel,
                height: 38,
                filled: true,
              ),
              button(
                key: const Key('style-picker-add'),
                on: enabled ? submit : null,
                text: l.common_add,
                primary: true,
                height: 38,
                width: 92,
              ),
            ],
          ),
        ),
      ],
    );
    return Material(
      key: const Key('style-block-picker'),
      type: MaterialType.transparency,
      child: Container(
        decoration: surface(
          color: c.labFloat,
          radius: 20,
          border: c.labEdge,
          shadowed: true,
        ),
        clipBehavior: Clip.antiAlias,
        child: widget.drop?.call(body, text: consume) ?? body,
      ),
    );
  }
}
