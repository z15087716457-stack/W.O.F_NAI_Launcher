part of 'style_lab_page.dart';

extension _LibraryPanel on _LabState {
  List<String> get levels => [
    l.styleLabRare,
    l.styleLabLess,
    l.styleLabNormal,
    l.styleLabMore,
    l.styleLabOften,
  ];
  String count(bool artists, int n) =>
      artists ? l.styleLabArtistCount(n) : l.styleLabWordCount(n);

  Widget glass(Widget child) => ClipRRect(
    borderRadius: BorderRadius.circular(20),
    child: BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: c.labBox,
          border: Border.all(color: c.labRim),
          gradient: c.dark
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0x109bbdff), Colors.transparent],
                  stops: [0, .68],
                )
              : null,
          boxShadow: shadow(),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    ),
  );

  StyleImage? coverOf(
    StyleLibrary library,
    StyleCover mode,
    StyleImage? custom,
  ) {
    if (mode == StyleCover.custom) return custom;
    final path = library.firstPreview;
    if (mode != StyleCover.first ||
        path == null ||
        path.isEmpty ||
        !File(path).existsSync()) {
      return null;
    }
    return StyleImage.file('', path);
  }

  Widget coverFace(
    StyleLibrary library, {
    required StyleImage? visual,
    required double y,
    required bool tall,
    double? titleSize,
    EdgeInsetsGeometry? padding,
  }) => Stack(
    fit: StackFit.expand,
    children: [
      if (visual != null) ...[
        picture(visual, y: y, cache: 690),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [Color(0x660b1b32), Colors.transparent],
              stops: [0.01, 0.85],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, c.labShade],
              stops: const [0.16, 1.0],
            ),
          ),
        ),
      ],
      Container(
        padding:
            padding ?? EdgeInsets.fromLTRB(20, 0, 20, visual == null ? 16 : 19),
        alignment: visual == null ? Alignment.centerLeft : Alignment.bottomLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Row(
              spacing: 6,
              children: [
                glyph(
                  library.temporary ? UiGlyphs.clock : _Icons.books,
                  size: 13.5,
                  color: visual != null ? const Color(0xffe3f2ff) : c.labSub,
                ),
                Flexible(
                  child: txt(
                    library.temporary ? l.styleLabTemporary : l.styleLabLibrary,
                    12,
                    color: visual != null ? const Color(0xffe3f2ff) : c.labSub,
                  ),
                ),
              ],
            ),
            Row(
              spacing: 9,
              children: [
                Flexible(
                  child: txt(
                    library.name,
                    titleSize ?? (tall ? 22 : 20),
                    bold: true,
                    color: visual != null ? Colors.white : c.labText,
                  ),
                ),
                glyph(
                  UiGlyphs.chevronDown,
                  size: 15,
                  color: visual != null ? Colors.white : c.labText,
                ),
              ],
            ),
          ],
        ),
      ),
    ],
  );

  Widget library(double available) {
    final visual = coverOf(lib, lib.cover, lib.background);
    final tall = available > 630;
    final h = visual == null
        ? 86.0
        : math.min(
            (MediaQuery.sizeOf(context).height * .186).clamp(108.0, 184.0),
            math.max(86.0, available - 300),
          );
    return glass(
      Column(
        children: [
          if (available > 250)
            _LibraryHeader(
              height: h,
              visual: visual != null,
              enabled: !widget.busy,
              changeCover: coverEditor,
              close: narrow ? () => refresh(() => drawer = false) : null,
              child: _LabAnchoredMenu(
                matchTriggerWidth: true,
                minWidth: 272,
                title: l.styleLabSwitch,
                menuKey: const Key('style-libraries-menu'),
                items: [
                  for (final library in book.libraries)
                    _LabMenuItem(
                      label: library.name,
                      subtitle: library.temporary
                          ? l.styleLabTemporary
                          : l.styleLabStats(
                              library.blocks.length,
                              library.liked.length,
                            ),
                      checked: library == lib,
                      leading: SizedBox(
                        width: 44,
                        height: 36,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(7),
                          child: switch (coverOf(
                            library,
                            library.cover,
                            library.background,
                          )) {
                            final img? => picture(
                              img,
                              y: library.coverY,
                              cache: 690,
                            ),
                            null => Container(
                              color: c.labHover,
                              alignment: Alignment.center,
                              child: glyph(
                                _Icons.books,
                                size: 16,
                                color: c.labSub,
                              ),
                            ),
                          },
                        ),
                      ),
                      onTap: () => change(() {
                        book.active = library;
                        compare = null;
                        drawer = recipe = false;
                        if (scroll.hasClients) scroll.jumpTo(0);
                      }),
                    ),
                  _LabMenuItem(
                    label: l.styleLabNew,
                    glyph: UiGlyphs.plus,
                    divider: true,
                    onTap: () => newLibrary(),
                  ),
                  _LabMenuItem(
                    label: l.styleLabTry,
                    glyph: UiGlyphs.clock,
                    onTap: () => newLibrary(temp: true),
                  ),
                  _LabMenuItem(
                    label: l.common_rename,
                    glyph: UiGlyphs.pencil,
                    onTap: () => newLibrary(rename: true),
                  ),
                ],
                trigger: (open, _) => UiPressable(
                  key: const Key('style-libraries'),
                  onTap: widget.busy ? null : open,
                  builder: (context, over) =>
                      coverFace(lib, visual: visual, y: lib.coverY, tall: tall),
                ),
              ),
            ),
          if (visual == null) line(),
          Expanded(
            child: SingleChildScrollView(
              controller: scroll,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  blockSection(true, tall),
                  line(),
                  blockSection(false, tall),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: line(),
          ),
          UiPressable(
            key: const Key('style-settings'),
            onTap: widget.busy ? null : () => settings(),
            builder: (context, over) => Container(
              height: tall ? 76 : 68,
              color: over ? c.labHover : Colors.transparent,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                spacing: 16,
                children: [
                  glyph(
                    _Icons.tune,
                    size: 19,
                    color: over ? c.labTint : c.labSub,
                  ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        txt(
                          l.styleLabScene,
                          14,
                          bold: true,
                          color: over ? c.labTint : c.labInk,
                        ),
                        txt(book.scene.summary, 12, color: c.labSoft),
                      ],
                    ),
                  ),
                  glyph(
                    UiGlyphs.chevronRight,
                    size: 15,
                    color: over ? c.labTint : c.labSub,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget blockSection(bool artists, bool tall) {
    final blocks = lib.blocks.where((b) => b.artists == artists).toList();
    final n = lib.size(artists);
    final add = widget.busy ? null : () => addBlock(artists);
    final body = Padding(
      padding: EdgeInsets.only(
        top: tall ? 20 : 16,
        bottom: tall && blocks.isNotEmpty ? 22 : 16,
      ),
      child: Column(
        children: [
          Row(
            spacing: 8,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 142),
                child: txt(
                  artists ? l.styleLabArtistBlocks : l.styleLabWordBlocks,
                  tall ? 15 : 14,
                  bold: true,
                ),
              ),
              Expanded(
                child: txt(
                  n == 0
                      ? artists
                            ? l.styleLabPending
                            : l.styleLabOptional
                      : count(artists, n),
                  12,
                  color: c.labSoft,
                ),
              ),
              button(
                key: Key('style-add-$artists'),
                icon: UiGlyphs.plus,
                height: 30,
                on: add,
              ),
            ],
          ),
          SizedBox(height: tall ? 10 : 6),
          if (blocks.isEmpty)
            UiPressable(
              onTap: add,
              builder: (context, over) => CustomPaint(
                painter: _DashedRRectPainter(
                  color: over ? c.labTint : c.labEdge,
                  radius: 11,
                ),
                child: Container(
                  height: 50,
                  decoration: BoxDecoration(
                    color: over ? c.labPick : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 7,
                      children: [
                        glyph(
                          UiGlyphs.plus,
                          color: over ? c.labTint : c.labSub,
                        ),
                        Flexible(
                          child: txt(
                            artists ? l.styleLabDropArtist : l.styleLabDropWord,
                            13,
                            color: over ? c.labTint : c.labSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          for (final (i, b) in blocks.indexed) blockRow(b, i, tall),
        ],
      ),
    );
    if (widget.drop == null || widget.busy) return body;
    return widget.drop!(body, text: (text) => addBlock(artists, paste: text));
  }

  Widget blockRow(StyleBlock b, int index, bool tall) {
    final accent = b.artists
        ? (index.isEven ? c.evo : c.labTint)
        : (index.isEven ? c.amber : c.labAqua);
    return SizedBox(
      height: tall ? 62 : 54,
      child: Row(
        spacing: 6,
        children: [
          Expanded(
            child: UiPressable(
              key: Key('style-block-${b.id}'),
              onTap: () => details(b),
              builder: (ctx, over) => Row(
                spacing: 11,
                children: [
                  Container(
                    width: 37,
                    height: 37,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: over ? 0.22 : .13),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Center(
                      child: glyph(
                        b.artists
                            ? (index.isEven ? UiGlyphs.palette : _Icons.brush)
                            : (index.isEven ? _Icons.spark : _Icons.waves),
                        size: 19,
                        color: accent,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2.5,
                      children: [
                        txt(
                          b.title,
                          14,
                          bold: true,
                          color: over ? c.labTint : c.labInk,
                        ),
                        txt(
                          count(b.artists, b.names.length),
                          12,
                          color: c.labSoft,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          _LabAnchoredMenu(
            besideRight: true,
            panelKey: sidebarKey,
            width: 232,
            title: l.styleLabFreqTitle(b.title),
            subtitle: l.styleLabFreqHint,
            menuKey: Key('style-freq-menu-${b.id}'),
            items: [
              for (final (i, name) in levels.indexed)
                _LabMenuItem(
                  key: Key('style-freq-item-${b.id}-$i'),
                  label: name,
                  leading: _SignalBars(
                    level: i,
                    heights: const [6, 8, 10, 12, 14],
                  ),
                  trailing: i == 2 ? l.common_default : null,
                  checked: i == b.level,
                  onTap: () => change(() => b.level = i),
                ),
            ],
            trigger: (open, isOpen) => hint(
              '${b.title} · ${levels[b.level]}',
              Semantics(
                button: true,
                enabled: !widget.busy,
                label: '${b.title} · ${levels[b.level]}',
                child: Opacity(
                  opacity: widget.busy ? 0.44 : 1,
                  child: UiPressable(
                    key: Key('style-freq-${b.id}'),
                    onTap: widget.busy ? null : open,
                    builder: (context, over) => AnimatedContainer(
                      duration: const Duration(milliseconds: 125),
                      width: 38,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isOpen
                            ? c.labHover
                            : over
                            ? c.labLow
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: _SignalBars(level: b.level),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> newLibrary({bool temp = false, bool rename = false}) async {
    var name = rename
        ? lib.name
        : temp
        ? l.styleLabTemporary
        : '';
    var copy = temp;
    if (temp) {
      change(() {
        book.create(name, temporary: true, copy: true);
        drawer = recipe = false;
      });
      showStudioNotice(context, l.styleLabTempTip);
      return;
    }
    await modal<void>(
      (ctx, update) => popup(
        ctx,
        rename ? l.common_rename : l.styleLabNew,
        Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              field(
                name,
                (v) => update(() => name = v),
                focus: true,
                placeholder: l.rpStageLabel,
              ),
              if (!rename)
                toggle(
                  l.styleLabCopyBlocks,
                  copy,
                  (v) => update(() => copy = v),
                ),
            ],
          ),
        ),
        footer: button(
          on: name.trim().isEmpty
              ? null
              : () {
                  change(() {
                    if (rename) {
                      lib.name = name.trim();
                    } else {
                      book.create(name.trim(), copy: copy);
                      drawer = recipe = false;
                    }
                  });
                  Navigator.pop(ctx);
                },
          text: l.common_confirm,
          primary: true,
        ),
      ),
    );
  }

  Future<void> details(StyleBlock block) {
    final otherKeys = lib.blocks
        .where((o) => o != block && o.artists == block.artists)
        .expand((o) => o.names.map(StyleBlock.key))
        .toSet();
    final shared = block.names
        .where((name) => otherKeys.contains(StyleBlock.key(name)))
        .toList();
    final previewPath = block.preview;
    final hasPreview =
        previewPath != null &&
        previewPath.isNotEmpty &&
        File(previewPath).existsSync();
    return modal<void>(
      (ctx, update) => popup(
        ctx,
        block.title,
        SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 13,
            children: [
              if (hasPreview)
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    height: 142,
                    child: picture(
                      StyleImage.file('', previewPath),
                      y: -0.3,
                      cache: 690,
                    ),
                  ),
                ),
              Row(
                spacing: 8,
                children: [
                  Flexible(
                    child: txt(
                      '${count(block.artists, block.names.length)} · ${l.styleLabFreqLabel}',
                      13,
                      color: c.labSub,
                    ),
                  ),
                  _SignalBars(level: block.level),
                  txt(levels[block.level], 13, bold: true, color: c.labText),
                ],
              ),
              SelectionArea(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final name in block.names)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: c.labHover,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          name,
                          style: UiText.sans(12.5, color: c.labInk),
                        ),
                      ),
                  ],
                ),
              ),
              if (shared.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: c.labLow,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      txt(
                        l.styleLabOverlapHint(shared.length),
                        12,
                        color: c.labSub,
                        lines: 3,
                      ),
                      txt(shared.join('、'), 12, color: c.labInk, lines: 3),
                    ],
                  ),
                ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: c.labLow,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: txt(l.styleLabRemoveHint, 12, color: c.labSub, lines: 3),
              ),
            ],
          ),
        ),
        showCancel: false,
        leftFooter: button(
          key: const Key('style-block-remove'),
          on: widget.busy
              ? null
              : () {
                  change(() => lib.remove(block));
                  Navigator.pop(ctx);
                },
          text: l.styleLabRemoveFromLib,
          color: c.labHeart,
          height: 38,
        ),
        footer: button(
          on: () => Navigator.pop(ctx),
          text: l.styleLabDone,
          primary: true,
          height: 38,
        ),
      ),
    );
  }

  void addBlock(bool artists, {String? paste}) {
    if (widget.busy || !mounted || adding != null) return;
    refresh(() {
      folded = recipe = false;
      adding = (artists: artists, paste: paste);
    });
  }

  void closePicker() {
    refresh(() => adding = null);
    keys.requestFocus();
  }

  Future<void> coverEditor() async {
    var mode = lib.cover, custom = lib.background, y = lib.coverY;
    final firstBlock = lib.blocks.where((b) => b.id == lib.firstId).firstOrNull;
    await modal<void>((ctx, update) {
      void setPhoto(Uint8List data) {
        if (ctx.mounted) {
          update(() {
            custom = StyleImage.memory(data);
            mode = StyleCover.custom;
            y = 0;
          });
        }
      }

      final img = coverOf(lib, mode, custom);
      final needPick = mode == StyleCover.custom && custom == null;
      final preview = needPick
          ? UiPressable(
              key: const Key('style-cover-drop'),
              onTap: () async {
                final bytes = await widget.pick();
                if (bytes != null) setPhoto(bytes);
              },
              builder: (context, over) => CustomPaint(
                painter: _DashedRRectPainter(
                  color: over ? c.labTint : c.labEdge,
                  radius: 14,
                ),
                child: Container(
                  height: 146,
                  decoration: BoxDecoration(
                    color: over ? c.labPick : c.labLow,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 5,
                      children: [
                        glyph(UiGlyphs.upload, size: 25, color: c.labTint),
                        txt(l.styleLabCoverPickTitle, 13.5, bold: true),
                        txt('PNG · JPG · WebP', 12, color: c.labSoft),
                      ],
                    ),
                  ),
                ),
              ),
            )
          : ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Container(
                height: img == null ? 92 : 146,
                decoration: BoxDecoration(
                  color: c.labBox,
                  border: Border.all(color: c.labLine),
                  borderRadius: BorderRadius.circular(14),
                ),
                clipBehavior: Clip.antiAlias,
                child: coverFace(
                  lib,
                  visual: img,
                  y: y,
                  tall: false,
                  titleSize: 20,
                  padding: EdgeInsets.fromLTRB(18, 0, 18, img == null ? 0 : 16),
                ),
              ),
            );
      final note = switch (mode) {
        StyleCover.off => l.styleLabCoverNoneHint,
        StyleCover.custom => l.styleLabCoverCustomHint,
        StyleCover.first =>
          firstBlock != null && img != null
              ? l.styleLabCoverFirstNamed(firstBlock.title)
              : l.styleLabCoverHint,
      };
      return popup(
        ctx,
        l.styleLabCover,
        SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              segments(
                [l.styleLabFirst, l.characterCanvas_custom, l.styleLabHidden],
                mode.index,
                (v) => update(() => mode = StyleCover.values[v]),
                trackColor: c.labLow,
                activeFill: c.labPick,
                activeColor: c.labTint,
              ),
              widget.drop?.call(preview, image: setPhoto) ?? preview,
              if (mode == StyleCover.custom && img != null)
                Row(
                  spacing: 12,
                  children: [
                    txt(l.styleLabCrop, 12, color: c.labSub),
                    Expanded(
                      child: UiSlider(
                        value: (y + 1) / 2,
                        activeColor: c.labTint,
                        onChanged: (v) => update(() => y = 2 * v - 1),
                      ),
                    ),
                    SizedBox(
                      width: 38,
                      child: Text(
                        '${((y + 1) * 50).round()}%',
                        textAlign: TextAlign.right,
                        style: UiText.mono(11.5, color: c.labSoft),
                      ),
                    ),
                  ],
                ),
              if (mode == StyleCover.custom)
                Row(
                  spacing: 9,
                  children: [
                    Expanded(
                      child: button(
                        on: () async {
                          final bytes = await widget.pick();
                          if (bytes != null) setPhoto(bytes);
                        },
                        text: l.rpStageImportImage,
                        icon: UiGlyphs.upload,
                        filled: true,
                      ),
                    ),
                    if (current != null)
                      Expanded(
                        child: button(
                          on: () => update(() {
                            custom = current!.image;
                            y = 0;
                          }),
                          text: l.styleLabCurrent,
                          icon: UiGlyphs.image,
                          filled: true,
                        ),
                      ),
                  ],
                ),
              txt(note, 12, lines: 3, color: c.labSoft),
            ],
          ),
        ),
        width: 392,
        footer: button(
          on: mode == StyleCover.custom && custom == null
              ? null
              : () {
                  change(() {
                    lib
                      ..cover = mode
                      ..background = custom
                      ..coverY = y;
                  });
                  Navigator.pop(ctx);
                },
          text: l.common_save,
          primary: true,
          height: 38,
        ),
      );
    });
  }
}

class _LibraryHeader extends StatefulWidget {
  const _LibraryHeader({
    required this.child,
    required this.visual,
    required this.height,
    required this.changeCover,
    required this.enabled,
    this.close,
  });
  final Widget child;
  final double height;
  final bool visual, enabled;
  final VoidCallback changeCover;
  final VoidCallback? close;
  @override
  State<_LibraryHeader> createState() => _HeaderState();
}

class _HeaderState extends State<_LibraryHeader> with _Controls {
  bool hover = false, focused = false;
  @override
  Widget build(BuildContext context) {
    final show = hover || focused || widget.close != null;
    return MouseRegion(
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: SizedBox(
        height: widget.height,
        child: Stack(
          children: [
            Positioned.fill(child: widget.child),
            Positioned(
              top: 10,
              right: 11,
              child: Row(
                spacing: 6,
                children: [
                  FocusableActionDetector(
                    onShowFocusHighlight: (v) => setState(() => focused = v),
                    actions: {
                      ActivateIntent: CallbackAction<ActivateIntent>(
                        onInvoke: (_) {
                          if (widget.enabled) widget.changeCover();
                          return null;
                        },
                      ),
                    },
                    shortcuts: const {
                      SingleActivator(LogicalKeyboardKey.enter):
                          ActivateIntent(),
                    },
                    child: IgnorePointer(
                      ignoring: !show,
                      child: AnimatedOpacity(
                        opacity: show ? 1 : 0,
                        duration: const Duration(milliseconds: 150),
                        child: button(
                          key: const Key('style-cover'),
                          on: widget.enabled ? widget.changeCover : null,
                          icon: UiGlyphs.image,
                          tip: l.styleLabCover,
                          height: 33,
                          filled: true,
                        ),
                      ),
                    ),
                  ),
                  if (widget.close != null)
                    button(
                      on: widget.close,
                      icon: UiGlyphs.close,
                      filled: true,
                      height: 33,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
