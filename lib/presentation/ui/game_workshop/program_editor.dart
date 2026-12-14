part of 'game_workshop_view.dart';

extension _ProgramEditor on _GameWorkshopViewState {
  Future<void> _importProgram() async {
    final draft = await widget.importFile();
    if (mounted && draft != null && _flush()) _insert(draft);
  }

  List<Widget> _programControls(GameProject p) {
    final l = context.l10n, c = context.ui;
    return [
      Text(l.gwPageHint, style: UiText.sans(13, color: c.muted)),
      const SizedBox(height: 16),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (p.program!.settings.isNotEmpty)
            UiBtn(
              tone: UiBtnTone.ghost,
              onTap: () => _fields(p),
              children: [const UiGlyph(UiGlyphs.list), Text(l.gwBasic)],
            ),
          if (undoSettings != null)
            UiBtn(
              tone: UiBtnTone.ghost,
              onTap: () => _settings(p, undoSettings!, undo: true),
              children: [const UiGlyph(UiGlyphs.undo), Text(l.gwPageUndo)],
            ),
          UiBtn(
            tone: UiBtnTone.ghost,
            onTap: () => _source(p),
            children: [const UiGlyph(UiGlyphs.code), Text(l.gwPageSource)],
          ),
          UiBtn(
            tone: UiBtnTone.ghost,
            onTap: () {
              if (_flush()) widget.exportFile(p);
            },
            children: [const UiGlyph(UiGlyphs.upload), Text(l.gwExportPage)],
          ),
        ],
      ),
    ];
  }

  Future<void> _fields(GameProject p) async {
    if (!_flush()) return;
    final next = await showStudioDialog<ProgramState>(
      context: context,
      builder: (_) => _ProjectFields(
        value: p.program!.settings,
        attach: widget.attach,
        artwork: widget.artwork,
      ),
      barrierDismissible: false,
    );
    if (mounted && next != null && project == p) {
      _settings(p, next, reload: true);
    }
  }

  Future<void> _source(GameProject p) async {
    if (!_flush()) return;
    final update = await showStudioDialog<GameProject>(
      context: context,
      builder: (_) => _ProgramSource(project: p),
      barrierDismissible: false,
    );
    if (!mounted || update == null || p != project) return;
    // Apply a validated replacement to the same draft, preserving notes and editions.
    _edit(() {
      p.title = update.title;
      p.description = update.description;
      p.program = update.program;
      undoSettings = null;
      fileRevision++;
    });
  }

  bool _settings(
    GameProject p,
    ProgramState next, {
    bool undo = false,
    bool reload = false,
  }) {
    if (!mounted || project != p || preview != null || !_flush()) {
      return false;
    }
    final program = p.program!, previous = program.settings;
    program.settings = next;
    final saved = widget.save(p);
    _refresh(() {
      conflict = !saved;
      if (saved) {
        undoSettings = undo ? null : previous;
        if (undo || reload) fileRevision++;
        feedback = context.l10n.gwSettingsSaved;
      } else {
        program.settings = previous;
      }
    });
    return saved;
  }

  Widget _authorPage(GameProject p) {
    final l = context.l10n, c = context.ui, program = p.program!;
    final editor = program.editors.firstWhere((e) => e.id == editorId);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: Row(
            spacing: 8,
            children: [
              UiIconButton(
                glyph: UiGlyphs.arrowLeft,
                tooltip: l.wlBack,
                onPressed: () => _show(null),
              ),
              Expanded(
                child: Text(
                  conflict
                      ? l.gwConflict
                      : editor.title.isEmpty
                      ? p.title
                      : editor.title,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(14, color: conflict ? c.error : c.muted),
                ),
              ),
              if (program.settings.isNotEmpty)
                UiIconButton(
                  glyph: UiGlyphs.list,
                  tooltip: l.gwBasic,
                  onPressed: () => _fields(p),
                ),
              if (undoSettings != null)
                UiIconButton(
                  glyph: UiGlyphs.undo,
                  tooltip: l.gwPageUndo,
                  onPressed: () => _settings(p, undoSettings!, undo: true),
                ),
            ],
          ),
        ),
        Expanded(
          child: KeyedSubtree(
            key: ValueKey((p.id, editorId, fileRevision)),
            child: widget.surface(
              script: editor.code,
              chooseArtwork: widget.attach,
              state: program.settings,
              settings: const {},
              commit: (change) =>
                  editorId == editor.id && _settings(p, change.state),
            ),
          ),
        ),
      ],
    );
  }
}

class _ProgramSource extends StatefulWidget {
  const _ProgramSource({required this.project});
  final GameProject project;
  @override
  State<_ProgramSource> createState() => _ProgramSourceState();
}

class _ProgramSourceState extends State<_ProgramSource> {
  late final text = TextEditingController(
    text: GameProgram.source(widget.project),
  );
  bool invalid = false;
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return StudioDialogFrame(
      width: 820,
      title: l.gwPageSource,
      subtitle: invalid ? l.gwPageFileError : l.gwPageHint,
      body: StudioTextField(
        error: invalid,
        mono: true,
        controller: text,
        minLines: 10,
        maxLines: 30,
        height: 430,
        hint: 'wof-game/1',
        onChanged: (_) {
          if (invalid) setState(() => invalid = false);
        },
      ),
      actions: [
        UiBtn(
          tone: UiBtnTone.ghost,
          onTap: () => Navigator.pop(context),
          children: [Text(l.common_cancel)],
        ),
        UiBtn(
          tone: UiBtnTone.solid,
          onTap: () {
            try {
              Navigator.pop(context, GameProgram.fromSource(text.text));
            } on FormatException {
              setState(() => invalid = true);
            }
          },
          children: [Text(l.common_save)],
        ),
      ],
    );
  }
}
