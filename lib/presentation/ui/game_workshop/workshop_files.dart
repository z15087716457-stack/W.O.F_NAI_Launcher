part of 'game_workshop_view.dart';

extension _ProjectTree on _GameWorkshopViewState {
  void _watchProject() {
    fileChanges?.cancel();
    reloadFiles?.cancel();
    expandedFolders.clear();
    filesOpen = true;
    fileRoot = null;
    pendingFile = null;
    if (project == null || blind) return;
    final root = widget.storage.files(project!);
    fileRoot = root;
    fileOrder = ProjectFileOrder(root);
    pageOrder = widget.storage.pageOrder(root);
    fileChanges = root
        .watch(recursive: true)
        .listen(
          (event) {
            if (!mounted || root != fileRoot) return;
            if (isProjectImage(event.path)) {
              final image = FileImage(File(event.path));
              image.evict();
              ResizeImage(image, height: 120).evict();
            }
            reloadFiles?.cancel();
            reloadFiles = Timer(const Duration(milliseconds: 160), () {
              if (mounted && root == fileRoot) _refresh(() => diskRevision++);
            });
          },
          onError: (Object e) {
            if (mounted) {
              showStudioNotice(context, context.l10n.gwPageFileError);
            }
          },
        );
  }

  void _fileAction(VoidCallback operation) {
    try {
      operation();
    } on FileSystemException {
      showStudioNotice(context, context.l10n.gwPageFileError);
    }
  }

  void _startNew(Directory dir, {required bool folder}) {
    final l = context.l10n;
    final initial = folder ? l.gwShelfFolder : '${l.gwAddDoc}.md';
    _refresh(() {
      filesOpen = true;
      expandedFolders.add(dir.path);
      pendingFile = (
        parent: dir,
        folder: folder,
        suggestion: path.basename(uniqueProjectFile(dir, initial).path),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (newFileKey.currentContext case final ctx?) {
        Scrollable.ensureVisible(ctx);
      }
    });
  }

  void _finishNew(String value) {
    final entry = pendingFile;
    if (entry == null) return;
    _refresh(() => pendingFile = null);
    var name = value.trim();
    if (name.isEmpty) return;
    if (!entry.folder && !name.toLowerCase().endsWith('.md')) name += '.md';
    final target = path.join(entry.parent.path, name);
    if (!validProjectName(name) ||
        FileSystemEntity.typeSync(target, followLinks: false) !=
            FileSystemEntityType.notFound) {
      showStudioNotice(context, context.l10n.gwConflictName);
      return;
    }
    if (!entry.folder && !_saveFile()) return;
    _fileAction(() {
      if (entry.folder) {
        Directory(target).createSync();
      } else {
        final file = File(target)..createSync(exclusive: true);
        _show(null, doc: file);
      }
    });
  }

  Future<void> _importFiles(Directory dir) async {
    final root = fileRoot;
    final files = await widget.storage.pick();
    if (!mounted || fileRoot != root || files.isEmpty || !_saveFile()) return;
    _fileAction(() {
      File? first;
      for (final f in files) {
        final name = path.basename(f.path);
        if (!validProjectName(name)) continue;
        final target = uniqueProjectFile(dir, name);
        f.copySync(target.path);
        first ??= target;
      }
      filesOpen = true;
      expandedFolders.add(dir.path);
      if (first != null) _show(null, doc: first);
    });
  }

  void _moveFile(
    FileSystemEntity file,
    Directory parent,
    String name, {
    bool trash = false,
    String? anchor,
    bool after = false,
  }) {
    final target = path.join(parent.path, name);
    if (file.path == target && anchor == null) return;
    if (file.path != target &&
        (!validProjectName(name) ||
            FileSystemEntity.typeSync(target, followLinks: false) !=
                FileSystemEntityType.notFound)) {
      showStudioNotice(context, context.l10n.gwConflictName);
      return;
    }
    final open = document?.path;
    final movingOpen =
        file.path != target &&
        open != null &&
        (open == file.path || path.isWithin(file.path, open));
    if (movingOpen && !_saveFile()) return;
    _fileAction(() {
      fileOrder.place(
        file,
        parent,
        name,
        anchor: anchor,
        after: after,
        trash: trash,
      );
      if (file is Directory && file.path != target) {
        for (final key
            in expandedFolders
                .where((k) => k == file.path || path.isWithin(file.path, k))
                .toList()) {
          expandedFolders.remove(key);
          if (!trash) {
            expandedFolders.add(target + key.substring(file.path.length));
          }
        }
      }
      expandedFolders.add(parent.path);
      if (movingOpen) {
        if (trash) {
          _show(null);
        } else {
          document = File(target + open.substring(file.path.length));
          textFile.currentState?.loadedPath = document!.path;
        }
      }
      _refresh(() => diskRevision++);
    });
  }

  Widget _filesPane(GameProject p) {
    final root = fileRoot!, l = context.l10n, c = context.ui;
    List<UiMenuItem> create(Directory dir) => [
      UiMenuItem(
        label: l.gwAddMd,
        glyph: UiGlyphs.file,
        onTap: () => _startNew(dir, folder: false),
      ),
      UiMenuItem(
        label: l.gwShelfFolder,
        glyph: UiGlyphs.folder,
        onTap: () => _startNew(dir, folder: true),
      ),
    ];
    List<UiMenuItem> actions(Directory dir) => [
      UiMenuItem(
        glyph: UiGlyphs.download,
        label: l.gwFileImport,
        onTap: () => _importFiles(dir),
      ),
      UiMenuItem(
        glyph: UiGlyphs.folder,
        label: l.csOpenDir,
        onTap: () => widget.storage.reveal(dir),
      ),
    ];
    Widget drop(Directory dir, Widget child) => DragTarget<FileSystemEntity>(
      onWillAcceptWithDetails: (d) =>
          d.data.parent.path != dir.path &&
          d.data.path != dir.path &&
          !path.isWithin(d.data.path, dir.path),
      onAcceptWithDetails: (d) =>
          _moveFile(d.data, dir, path.basename(d.data.path)),
      builder: (_, active, _) => DecoratedBox(
        decoration: BoxDecoration(
          color: active.isNotEmpty ? c.hover : null,
          borderRadius: BorderRadius.circular(6),
        ),
        child: child,
      ),
    );
    Iterable<Widget> entries(Directory dir, int level) sync* {
      if (pendingFile case final entry? when entry.parent.path == dir.path) {
        yield Padding(
          key: newFileKey,
          padding: EdgeInsets.only(left: 8 + math.min(level, 6) * 13.0),
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  _finishNew(''),
            },
            child: UiTextInput(
              key: const Key('workshop-create-name'),
              value: entry.suggestion,
              selectAll: true,
              autofocus: true,
              height: 30,
              onSubmitted: _finishNew,
            ),
          ),
        );
      }
      for (final item in fileOrder.children(dir)) {
        final name = path.basename(item.path);
        final folder = item is Directory;
        final expanded = expandedFolders.contains(item.path);
        final icon = folder
            ? UiGlyphs.folder
            : isProjectImage(name)
            ? UiGlyphs.image
            : UiGlyphs.file;
        final row = _ManageRow(
          key: ValueKey(item.path),
          height: 30,
          indent: 8 + math.min(level, 6) * 13.0,
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              if (folder)
                UiGlyph(
                  expanded ? UiGlyphs.chevronDown : UiGlyphs.chevronRight,
                  size: 11,
                  color: c.muted,
                )
              else
                const SizedBox(width: 11),
              UiGlyph(icon, size: 14, color: c.muted),
            ],
          ),
          name: name,
          selected: item.path == document?.path,
          tap: () {
            if (folder) {
              _refresh(() {
                if (!expandedFolders.remove(item.path)) {
                  expandedFolders.add(item.path);
                }
              });
            } else {
              _show(null, doc: item as File);
            }
          },
          rename: (v) => _moveFile(item, dir, v),
          menu: [
            if (folder) ...[
              ...create(item),
              ...actions(item),
            ] else
              UiMenuItem(
                label: l.imageViewer_openFolder,
                glyph: UiGlyphs.folder,
                onTap: () => widget.storage.reveal(item),
              ),
            UiMenuItem(
              label: l.common_delete,
              glyph: UiGlyphs.trash,
              divider: true,
              danger: true,
              onTap: () async {
                if (!await _confirmDrop(
                      l.common_delete,
                      name,
                      l.gwFileRemoved,
                    ) ||
                    !mounted ||
                    fileRoot != root) {
                  return;
                }
                _fileAction(() {
                  final bin = Directory(path.join(root.path, '.trash'))
                    ..createSync();
                  _moveFile(
                    item,
                    bin,
                    path.basename(uniqueProjectFile(bin, name).path),
                    trash: true,
                  );
                });
              },
            ),
          ],
        );
        final draggable = Draggable<FileSystemEntity>(
          data: item,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                color: c.control,
              ),
              child: Text(name, style: UiText.sans(12, color: c.ink)),
            ),
          ),
          child: row,
        );
        yield _FileDropRow(
          key: ValueKey('file-row-${item.path}'),
          item: item,
          child: draggable,
          accept: (source, zone) {
            final inside = zone == _DropZone.inside;
            _moveFile(
              source,
              inside ? item as Directory : dir,
              path.basename(source.path),
              anchor: inside ? null : name,
              after: zone == _DropZone.after,
            );
          },
        );
        if (folder && expanded) yield* entries(item, level + 1);
      }
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9),
      child: Column(
        children: [
          drop(
            root,
            Row(
              children: [
                Expanded(
                  child: UiBtn(
                    expand: true,
                    tone: UiBtnTone.ghost,
                    onTap: () => _refresh(() => filesOpen = !filesOpen),
                    children: [
                      UiGlyph(
                        filesOpen
                            ? UiGlyphs.chevronDown
                            : UiGlyphs.chevronRight,
                        size: 12,
                      ),
                      Expanded(
                        child: Text(
                          l.gwProjectFiles,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                UiAnchoredMenu(
                  items: create(root),
                  trigger: (open) => UiIconBox(
                    key: const Key('workshop-new-md'),
                    glyph: UiGlyphs.plus,
                    tooltip: l.gwProjectFiles,
                    onTap: open,
                  ),
                ),
                UiAnchoredMenu(
                  trigger: (open) => UiIconBox(
                    glyph: UiGlyphs.more,
                    tooltip: l.localGallery_moreActions,
                    onTap: open,
                  ),
                  items: [
                    ...actions(root),
                    UiMenuItem(
                      label: l.gwMemory,
                      glyph: UiGlyphs.book,
                      divider: true,
                      onTap: () => _show(null, private: true),
                    ),
                    UiMenuItem(
                      label: l.common_refresh,
                      glyph: UiGlyphs.refresh,
                      onTap: () => _refresh(() => diskRevision++),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (filesOpen)
            Expanded(
              child: SingleChildScrollView(
                key: PageStorageKey('files-${p.id}'),
                primary: false,
                padding: const EdgeInsets.only(bottom: 9),
                child: Column(children: entries(root, 0).toList()),
              ),
            ),
        ],
      ),
    );
  }

  Widget _openFile(GameProject p, File file) {
    final l = context.l10n;
    if (isProjectText(file.path)) {
      return _WorkshopText(
        key: textFile,
        file: file,
        revision: diskRevision,
        onCopy: (copy) => _show(null, doc: copy),
        root: fileRoot!,
      );
    }
    if (file.existsSync() && isProjectImage(file.path)) {
      final files = fileOrder
          .children(file.parent)
          .whereType<File>()
          .where((f) => isProjectImage(f.path))
          .toList();
      return _WorkshopPhotos(
        key: ValueKey((file.parent.path, diskRevision)),
        files: files,
        current: file,
        onSelect: (f) => _refresh(() => document = f),
      );
    }
    return Center(
      child: UiBtn(
        onTap: () =>
            widget.storage.reveal(file.existsSync() ? file : fileRoot!),
        children: [
          const UiGlyph(UiGlyphs.folder),
          Text(l.imageViewer_openFolder),
        ],
      ),
    );
  }
}

enum _DropZone { before, inside, after }

class _FileDropRow extends StatefulWidget {
  const _FileDropRow({
    super.key,
    required this.item,
    required this.child,
    required this.accept,
  });
  final FileSystemEntity item;
  final Widget child;
  final void Function(FileSystemEntity, _DropZone) accept;
  @override
  State<_FileDropRow> createState() => _FileDropRowState();
}

class _FileDropRowState extends State<_FileDropRow> {
  _DropZone? zone;
  _DropZone position(Offset offset) {
    final box = context.findRenderObject()! as RenderBox;
    final fraction = box.globalToLocal(offset).dy / box.size.height;
    if (widget.item is Directory && fraction >= .25 && fraction <= .75) {
      return _DropZone.inside;
    }
    return fraction < .5 ? _DropZone.before : _DropZone.after;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return DragTarget<FileSystemEntity>(
      onWillAcceptWithDetails: (d) =>
          d.data.path != widget.item.path &&
          !path.isWithin(d.data.path, widget.item.path),
      onMove: (d) {
        final next = position(d.offset);
        if (next != zone) setState(() => zone = next);
      },
      onAcceptWithDetails: (d) => widget.accept(d.data, position(d.offset)),
      builder: (context, active, _) {
        final mark = active.isEmpty ? null : zone;
        return Stack(
          children: [
            widget.child,
            if (mark != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: mark == _DropZone.inside
                        ? BoxDecoration(
                            color: c.accent.withValues(alpha: .12),
                            border: Border.all(color: c.accent),
                            borderRadius: BorderRadius.circular(6),
                          )
                        : BoxDecoration(
                            border: Border(
                              top: mark == _DropZone.before
                                  ? BorderSide(color: c.accent, width: 2)
                                  : BorderSide.none,
                              bottom: mark == _DropZone.after
                                  ? BorderSide(color: c.accent, width: 2)
                                  : BorderSide.none,
                            ),
                          ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _WorkshopText extends StatefulWidget {
  const _WorkshopText({
    required super.key,
    required this.file,
    required this.revision,
    required this.onCopy,
    required this.root,
  });
  final File file;
  final Directory root;
  final int revision;
  final ValueChanged<File> onCopy;
  @override
  State<_WorkshopText> createState() => _WorkshopTextState();
}

class _WorkshopTextState extends State<_WorkshopText> {
  final editor = TextEditingController();
  Timer? pending;
  String? base;
  late String loadedPath;
  bool editing = false, clash = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  String? read() {
    try {
      return widget.file.readAsStringSync();
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  void load() {
    pending?.cancel();
    loadedPath = widget.file.path;
    base = read();
    editor.text = base ?? '';
    editing = base == '';
    clash = false;
  }

  @override
  void didUpdateWidget(_WorkshopText old) {
    super.didUpdateWidget(old);
    if (loadedPath != widget.file.path) {
      load();
    } else if (old.revision != widget.revision && read() != base) {
      if (editor.text != base && base != null) {
        clash = true;
      } else {
        load();
      }
    }
  }

  bool save() {
    pending?.cancel();
    if (base == null || editor.text == base) return true;
    if (read() == base) {
      try {
        widget.file.writeAsStringSync(editor.text, flush: true);
        base = editor.text;
        clash = false;
        return true;
      } on FileSystemException {
        clash = true;
      }
    }
    if (mounted) setState(() => clash = true);
    return false;
  }

  void copy() {
    final file = uniqueProjectFile(widget.root, path.basename(widget.file.path))
      ..writeAsStringSync(editor.text, flush: true);
    base = editor.text;
    widget.onCopy(file);
  }

  @override
  void dispose() {
    pending?.cancel();
    if (base != null && base != editor.text) {
      final original = widget.file;
      final dest = read() == base
          ? original
          : uniqueProjectFile(widget.root, path.basename(original.path));
      dest.writeAsStringSync(editor.text, flush: true);
    }
    editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n, c = context.ui;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 850),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 20, 32, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 5,
                children: [
                  if (clash || base == null) ...[
                    Text(
                      clash ? l.gwFileClash : l.gwPageFileError,
                      style: UiText.sans(12, color: c.error),
                    ),
                    if (clash)
                      UiBtn(onTap: copy, children: [Text(l.gwCopyFile)]),
                    UiBtn(
                      onTap: () => setState(load),
                      children: [Text(l.gwReloadFile)],
                    ),
                  ] else
                    UiBtn(
                      tone: UiBtnTone.ghost,
                      onTap: () {
                        if (save()) setState(() => editing = !editing);
                      },
                      children: [
                        UiGlyph(editing ? UiGlyphs.eye : UiGlyphs.pencil),
                        Text(editing ? l.blocks_preview : l.common_edit),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Expanded(
                child: editing
                    ? TextField(
                        key: const Key('workshop-file-editor'),
                        autofocus: true,
                        controller: editor,
                        style: UiText.sans(15, height: 1.9, color: c.ink),
                        cursorColor: c.accent,
                        expands: true,
                        minLines: null,
                        maxLines: null,
                        textAlignVertical: TextAlignVertical.top,
                        decoration: const InputDecoration.collapsed(
                          hintText: '',
                        ),
                        onChanged: (v) {
                          pending?.cancel();
                          pending = Timer(
                            const Duration(milliseconds: 450),
                            save,
                          );
                        },
                      )
                    : GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onDoubleTap: base == null
                            ? null
                            : () => setState(() => editing = true),
                        child: SingleChildScrollView(
                          child: TextStudioMarkdown(
                            data: editor.text,
                            fontSize: 16,
                            lineHeight: 1.95,
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkshopPhotos extends StatefulWidget {
  const _WorkshopPhotos({
    super.key,
    required this.files,
    required this.current,
    required this.onSelect,
    this.expanded = false,
  });
  final List<File> files;
  final File current;
  final ValueChanged<File> onSelect;
  final bool expanded;
  @override
  State<_WorkshopPhotos> createState() => _WorkshopPhotosState();
}

class _WorkshopPhotosState extends State<_WorkshopPhotos> {
  final transform = TransformationController();
  late int index = widget.files.indexWhere(
    (f) => f.path == widget.current.path,
  );
  late final items = [
    for (final f in widget.files)
      ViewerItem(
        key: f.path,
        width: 0,
        height: 0,
        thumb: ResizeImage(FileImage(f), height: 120),
      ),
  ];
  @override
  void initState() {
    super.initState();
    readSizes();
  }

  Future<void> readSizes() async {
    for (final (i, f) in widget.files.indexed) {
      final (int, int)? size;
      try {
        size = await NaiResolutionAdapter.readImageFileSize(f);
      } on FileSystemException {
        continue;
      }
      if (!mounted) return;
      if (size case final dimensions?) {
        setState(
          () => items[i] = ViewerItem(
            key: f.path,
            width: dimensions.$1,
            height: dimensions.$2,
            thumb: items[i].thumb,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    transform.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_WorkshopPhotos old) {
    super.didUpdateWidget(old);
    if (widget.current.path != old.current.path) {
      index = widget.files.indexWhere((f) => f.path == widget.current.path);
      transform.value = Matrix4.identity();
    }
  }

  void show(int i) {
    if (i < 0 || i >= widget.files.length) return;
    setState(() => index = i);
    transform.value = Matrix4.identity();
    widget.onSelect(widget.files[i]);
  }

  void expand() {
    if (widget.expanded) {
      Navigator.pop(context);
      return;
    }
    showGeneralDialog<void>(
      context: context,
      transitionDuration: const Duration(milliseconds: 130),
      pageBuilder: (_, _, _) => Material(
        color: context.ui.page,
        child: _WorkshopPhotos(
          files: widget.files,
          current: widget.files[index],
          expanded: true,
          onSelect: widget.onSelect,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    if (index < 0) return Center(child: Text(l.imageViewer_missingTitle));
    final file = widget.files[index];
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            show(index - 1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            show(index + 1),
        if (widget.expanded)
          const SingleActivator(LogicalKeyboardKey.escape): expand,
      },
      child: Focus(
        autofocus: true,
        child: ColoredBox(
          color: const Color(0xff0d0d0f),
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  widget.expanded ? 40 : 10,
                  16,
                  10,
                ),
                child: Row(
                  spacing: 12,
                  children: [
                    Expanded(
                      child: Text(
                        widget.expanded
                            ? path.basename(file.path)
                            : '${index + 1}   /   ${items.length}',
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(13, color: Colors.white70),
                      ),
                    ),
                    UiIconBox(
                      glyph: UiGlyphs.sizes,
                      tooltip: l.imageViewer_zoomFitShort,
                      color: Colors.white70,
                      onTap: () => transform.value = Matrix4.identity(),
                    ),
                    UiIconBox(
                      key: const Key('workshop-expand-image'),
                      glyph: widget.expanded ? UiGlyphs.close : UiGlyphs.expand,
                      color: Colors.white70,
                      tooltip: widget.expanded
                          ? l.common_close
                          : l.imageViewer_fullscreen,
                      onTap: expand,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    GestureDetector(
                      onDoubleTap: expand,
                      child: InteractiveViewer(
                        transformationController: transform,
                        maxScale: 12,
                        child: Image.file(
                          file,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => Center(
                            child: UiGlyph(UiGlyphs.image, color: c.muted),
                          ),
                        ),
                      ),
                    ),
                    if (index > 0)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: UiIconBox(
                          glyph: UiGlyphs.chevronLeft,
                          color: Colors.white,
                          tooltip: l.imageViewer_previous,
                          onTap: () => show(index - 1),
                        ),
                      ),
                    if (index < items.length - 1)
                      Align(
                        alignment: Alignment.centerRight,
                        child: UiIconBox(
                          glyph: UiGlyphs.chevronRight,
                          color: Colors.white,
                          tooltip: l.imageViewer_next,
                          onTap: () => show(index + 1),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              ViewerFilmstrip.photos(
                items: items,
                current: file.path,
                onSelect: (key) =>
                    show(items.indexWhere((item) => item.key == key)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
