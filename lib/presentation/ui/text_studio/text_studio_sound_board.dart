part of 'text_studio_codex_assets_views.dart';

typedef SoundImport = ({String name, String kind, String note});

Future<SoundImport?> showSoundImport(
  BuildContext context, {
  required String filename,
  required String initialKind,
}) {
  final l = context.l10n;
  var name = filename, note = '', kind = initialKind;
  return showStudioDialog<SoundImport>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) => StudioDialogFrame(
        glyph: soundWaveGlyph,
        title: l.gwSoundLoad,
        width: 452,
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 18,
            children: [
              StudioField(
                label: l.gwSoundTitle,
                child: StudioTextField(
                  key: const Key('sound-import-name'),
                  initialValue: filename,
                  autofocus: true,
                  onChanged: (value) => update(() => name = value.trim()),
                ),
              ),
              StudioField(
                label: l.gwSoundKind,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final entry in {
                      'bgm': l.gwAudioMusic,
                      'amb': l.gwAudioAmb,
                      'sfx': l.gwAudioFx,
                    }.entries)
                      UiFilterChip(
                        key: ValueKey('sound-kind-${entry.key}'),
                        label: entry.value,
                        selected: kind == entry.key,
                        onTap: () => update(() => kind = entry.key),
                      ),
                  ],
                ),
              ),
              StudioField(
                label: l.gwSoundNote,
                child: StudioTextField(
                  key: const Key('sound-import-note'),
                  hint: l.gwSoundHint,
                  minLines: 2,
                  maxLines: 4,
                  onChanged: (value) => note = value.trim(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          StudioDialogBtn(
            label: l.common_cancel,
            onPressed: () => Navigator.pop(ctx),
          ),
          StudioDialogBtn(
            key: const Key('sound-import-confirm'),
            label: l.common_import,
            tone: StudioDialogBtnTone.primary,
            onPressed: name.isEmpty
                ? null
                : () => Navigator.pop<SoundImport>(ctx, (
                    name: name,
                    kind: kind,
                    note: note,
                  )),
          ),
        ],
      ),
    ),
  );
}

typedef _Envelope = ({List<int> levels, Duration duration});

/// RMS envelopes for bundled ogg files. Large local recordings are only
/// sampled after selection, off the UI thread.
Future<Map<String, _Envelope>> get _builtInWaves =>
    rootBundle.loadStructuredData<Map<String, _Envelope>>(
      'assets/data/sound_peaks.json',
      (text) async {
        final data = jsonDecode(text) as Map<String, dynamic>;
        return data.map(
          (file, value) => MapEntry(file, (
            levels: List<int>.from(value['levels']),
            duration: Duration(milliseconds: value['ms']),
          )),
        );
      },
    );

class _SoundCatalog {
  const _SoundCatalog(
    this.context,
    this.pool,
    this.soundscape,
    this.scopeLabel,
    this.source,
  );
  final BuildContext context;
  final TextGeneralAssetPool pool;
  final TextSoundscapeLiveState soundscape;
  final String scopeLabel;
  final String Function(String) source;

  _CompactAudioItem custom(TextCustomAudioEntry entry, {required bool base}) {
    final id = entry.customRef;
    return _CompactAudioItem(
      tileKey: '${base ? 'base_custom' : 'custom'}:${entry.id}',
      displayId: id,
      name: entry.name,
      track: entry.isBgm
          ? GameTrack.music
          : entry.isSfx
          ? GameTrack.effect
          : GameTrack.atmosphere,
      categoryLabel: base ? context.l10n.gwAudioUser : scopeLabel,
      note: entry.note,
      gainDb: entry.gainDb,
      autoNormalize: entry.autoNormalize,
      tagSnippet: entry.isBgm
          ? '<bgm id="$id" vol="0.65" fade="1200"/>'
          : entry.isSfx
          ? '<sfx id="$id"/>'
          : '<amb id="$id" vol="0.6"/>',
      isBaseCustom: base,
      isPlaying: soundscape.previewingId == id,
      source: base ? entry.fileName : source(entry.fileName),
      customEntry: entry,
    );
  }

  List<_CompactAudioItem> baseItems() {
    final overrides = pool.builtinSoundOverrides;
    final items = [
      for (final e in pool.baseAudioEntries) custom(e, base: true),
    ];
    for (final spec in [...kTextBuiltinAmbSounds, ...kTextBuiltinSfxSounds]) {
      final ov = overrides[spec.id];
      if (ov?.hidden ?? false) continue;
      items.add(
        _CompactAudioItem(
          tileKey: 'builtin:${spec.id}',
          displayId: spec.id,
          name: studioSoundName(context, spec.id, builtinOverrides: overrides),
          track: spec.isAmbience ? GameTrack.atmosphere : GameTrack.effect,
          categoryLabel: soundGroupName(context, spec.category),
          note: ov?.customNote?.trim() ?? '',
          gainDb: ov?.gainDb ?? 0,
          autoNormalize: ov?.autoNormalize ?? true,
          tagSnippet: spec.isAmbience
              ? '<amb id="${spec.id}" vol="0.6"/>'
              : '<sfx id="${spec.id}"/>',
          isBaseCustom: false,
          isPlaying: soundscape.previewingId == spec.id,
          source: (ov?.hasReplacedFile ?? false)
              ? ov!.customFileName!
              : spec.assetPath,
          builtinSpec: spec,
          builtinOverride: ov,
        ),
      );
    }
    return items;
  }
}

class _SoundGrid extends StatefulWidget {
  const _SoundGrid({
    required this.items,
    required this.live,
    required this.selected,
    required this.listen,
    required this.peaks,
    this.inspect,
    this.choose,
    this.preferred,
  });
  final List<_CompactAudioItem> items;
  final TextSoundscapeLiveState live;
  final String? selected;
  final ValueChanged<_CompactAudioItem> listen;
  final ValueChanged<_CompactAudioItem>? inspect, choose;
  final Future<List<int>> Function(String)? peaks;
  final GameTrack? preferred;
  @override
  State<_SoundGrid> createState() => _SoundGridState();
}

class _SoundGridState extends State<_SoundGrid> {
  Map<String, _Envelope> _traces = const {};
  final _samples = <String, Future<List<int>>>{};

  @override
  void initState() {
    super.initState();
    _builtInWaves.then((traces) {
      if (mounted) setState(() => _traces = traces);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    final grouped = <GameTrack, List<_CompactAudioItem>>{};
    for (final item in widget.items) {
      (grouped[item.track] ??= []).add(item);
    }
    final labels = {
      GameTrack.music: l.gwSoundLoop,
      GameTrack.atmosphere: l.gwSoundAmbient,
      GameTrack.effect: l.gwSoundShort,
    };
    final order = {?widget.preferred, ...labels.keys};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 20,
      children: [
        for (final track in order)
          if (grouped[track] case final items?)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Text(
                      labels[track]!,
                      style: UiText.sans(
                        14,
                        color: c.ink,
                        weight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${items.length}',
                      style: UiText.mono(11, color: c.muted),
                    ),
                  ],
                ),
                LayoutBuilder(
                  builder: (ctx, box) {
                    const gap = 8.0;
                    final minWidth =
                        widget.choose != null || track == GameTrack.music
                        ? 280
                        : 224;
                    final cols = ((box.maxWidth + gap) ~/ (minWidth + gap))
                        .clamp(1, 4);
                    final width = (box.maxWidth - (cols - 1) * gap) / cols;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final item in items)
                          SizedBox(
                            key: ValueKey(item.tileKey),
                            width: width,
                            child: _pill(item),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
      ],
    );
  }

  Widget _pill(_CompactAudioItem item) {
    final selected = widget.selected == item.tileKey;
    final trace = item.bundled ? _traces[item.source.split('/').last] : null;
    if (!item.bundled && (selected || item.isPlaying) && widget.peaks != null) {
      _samples.putIfAbsent(item.source, () => widget.peaks!(item.source));
    }
    final duration =
        (item.isPlaying ? widget.live.previewDuration : null) ??
        trace?.duration;
    return _SoundPill(
      item: item,
      selected: selected,
      duration: duration,
      listen: () => widget.listen(item),
      inspect: widget.inspect == null ? null : () => widget.inspect!(item),
      choose: widget.choose == null ? null : () => widget.choose!(item),
      waveform: _SoundLine(
        peaks: _samples[item.source],
        trace: trace?.levels,
        duration: duration,
        loop: item.track != GameTrack.effect,
        playing: item.isPlaying,
      ),
    );
  }
}

class _SoundPill extends StatelessWidget {
  const _SoundPill({
    required this.item,
    required this.waveform,
    required this.selected,
    required this.duration,
    required this.listen,
    required this.inspect,
    required this.choose,
  });
  final _CompactAudioItem item;
  final Widget waveform;
  final bool selected;
  final Duration? duration;
  final VoidCallback listen;
  final VoidCallback? inspect, choose;

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    final playing = item.isPlaying, loop = item.track != GameTrack.effect;
    final d = duration;
    final time = d == null
        ? '—'
        : loop || d.inMinutes > 0
        ? '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}'
        : '${(d.inMilliseconds / 1000).toStringAsFixed(2)} s';
    final id = item.tileKey;
    final action = choose ?? inspect;
    return Semantics(
      button: true,
      label: '${playing ? l.gwSoundStop : l.gwSoundPreview} · ${item.name}',
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.space): listen,
          const SingleActivator(LogicalKeyboardKey.enter): choose ?? listen,
          if (action != null) ...{
            const SingleActivator(LogicalKeyboardKey.contextMenu): action,
            const SingleActivator(LogicalKeyboardKey.f10, shift: true): action,
          },
        },
        child: Focus(
          child: UiPressable(
            key: ValueKey(
              choose == null ? 'codex-audio-tile-$id' : 'sound-preview-$id',
            ),
            onTap: listen,
            onSecondaryTap: inspect,
            builder: (ctx, hover) {
              final focus = Focus.of(ctx).hasFocus;
              return Container(
                height: 40,
                padding: const EdgeInsets.fromLTRB(6, 0, 9, 0),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: focus
                        ? c.accent
                        : selected || playing
                        ? c.accent.withValues(alpha: .58)
                        : hover
                        ? c.border
                        : c.line,
                  ),
                  color: playing || selected
                      ? Color.alphaBlend(
                          c.accent.withValues(alpha: .08),
                          c.card,
                        )
                      : hover
                      ? c.control
                      : c.card,
                ),
                child: Row(
                  spacing: 7,
                  children: [
                    Container(
                      key: ValueKey('sound-listen-$id'),
                      height: 26,
                      width: 26,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: playing || hover ? c.ink : c.control,
                      ),
                      alignment: Alignment.center,
                      child: UiGlyph(
                        playing ? UiGlyphs.stop : UiGlyphs.play,
                        size: 13,
                        color: playing || hover ? c.page : c.ink,
                      ),
                    ),
                    if (loop)
                      UiGlyph(
                        'M17 2l4 4-4 4M21 6H8a5 5 0 0 0-5 5M7 22l-4-4 4-4M3 18h13a5 5 0 0 0 5-5',
                        color: c.muted,
                        size: 12,
                      ),
                    Expanded(
                      flex: 5,
                      child: Tooltip(
                        message: item.name,
                        child: Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(
                            12.5,
                            color: c.ink,
                            weight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                    Expanded(flex: 5, child: waveform),
                    SizedBox(
                      width: loop ? 34 : 43,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: inspect != null && (hover || focus)
                            ? UiIconBox(
                                key: ValueKey('sound-details-$id'),
                                glyph: UiGlyphs.more,
                                size: 26,
                                tooltip: l.common_edit,
                                onTap: inspect,
                              )
                            : Text(
                                time,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: UiText.mono(
                                  10.5,
                                  color: playing ? c.accent : c.muted,
                                ),
                              ),
                      ),
                    ),
                    if (choose != null)
                      UiIconBox(
                        key: ValueKey('sound-select-$id'),
                        size: 25,
                        glyph: selected ? UiGlyphs.check : UiGlyphs.plus,
                        color: selected ? c.accent : c.muted,
                        tooltip: l.gwSoundUse,
                        onTap: choose,
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// A null source requests a file from the computer. Closing the dialog returns null.
typedef SceneSoundChoice = ({String name, String? source, bool asset});

class SceneSoundPicker extends StatefulWidget {
  const SceneSoundPicker({
    super.key,
    required this.pool,
    required this.live,
    required this.track,
    required this.current,
    required this.builtin,
    required this.custom,
    required this.stop,
    required this.peaks,
  });
  final TextGeneralAssetPool pool;
  final TextSoundscapeLiveState live;
  final GameTrack track;
  final String? current;
  final ValueChanged<String> builtin;
  final ValueChanged<TextCustomAudioEntry> custom;
  final VoidCallback stop;
  final Future<List<int>> Function(String) peaks;
  @override
  State<SceneSoundPicker> createState() => _SceneSoundPickerState();
}

class _SceneSoundPickerState extends State<SceneSoundPicker> {
  bool local = false;
  String query = '';
  _CompactAudioItem? selection;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n, c = context.ui;
    final catalog = _SoundCatalog(
      context,
      widget.pool,
      widget.live,
      l.gwAssets,
      TextWorldAssetRef.generalRef,
    );
    final items = local
        ? [
            for (final e in widget.pool.customAudioEntries)
              catalog.custom(e, base: false),
          ]
        : catalog.baseItems();
    final q = query.trim().toLowerCase();
    final filtered = items.where((item) => item.matches(q)).toList();
    final chosen = selection;
    return StudioDialogFrame(
      title: gameTrackTitle(context, widget.track),
      subtitle: widget.current == null
          ? l.gwAddTrack
          : '${l.gwReplaceTrack} · ${widget.current}',
      glyph: soundWaveGlyph,
      width: 676,
      maxHeight: 620,
      footerLeading: Text(
        chosen?.name ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: UiText.sans(12.5, color: c.ink, weight: FontWeight.w500),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 5,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 5,
                runSpacing: 5,
                children: [
                  for (final tab in [false, true])
                    UiFilterChip(
                      key: Key(tab ? 'sound-pick-custom' : 'sound-pick-base'),
                      label: tab ? l.gwSoundCustom : l.gwSoundBase,
                      selected: local == tab,
                      onTap: () {
                        if (local == tab) return;
                        widget.stop();
                        setState(() {
                          local = tab;
                          selection = null;
                          query = '';
                        });
                      },
                    ),
                ],
              ),
              UiBtn(
                key: const Key('sound-pick-file'),
                tone: UiBtnTone.ghost,
                onTap: () => Navigator.pop<SceneSoundChoice>(context, (
                  name: '',
                  source: null,
                  asset: false,
                )),
                children: [
                  const UiGlyph(UiGlyphs.upload, size: 14),
                  Text(l.gwAudioPick),
                ],
              ),
            ],
          ),
          UiSearchField(
            key: const Key('sound-pick-search'),
            value: query,
            hint: l.gwSoundLookup,
            onChanged: (value) => setState(() => query = value),
          ),
          Expanded(
            child: SingleChildScrollView(
              key: ValueKey((local, q)),
              child: filtered.isEmpty
                  ? _EmptyAssetHint(
                      text: items.isEmpty ? l.gwSoundEmpty : l.gwAssetNoMatch,
                    )
                  : _SoundGrid(
                      items: filtered,
                      preferred: widget.track,
                      live: widget.live,
                      selected: chosen?.tileKey,
                      listen: (item) => item.audition(
                        stop: widget.stop,
                        builtin: widget.builtin,
                        custom: widget.custom,
                      ),
                      peaks: widget.peaks,
                      choose: (item) => setState(() => selection = item),
                    ),
            ),
          ),
        ],
      ),
      actions: [
        StudioDialogBtn(
          label: l.common_cancel,
          onPressed: () => Navigator.pop(context),
        ),
        StudioDialogBtn(
          key: const Key('sound-pick-apply'),
          label: l.common_apply,
          tone: StudioDialogBtnTone.primary,
          onPressed: chosen == null
              ? null
              : () => Navigator.pop<SceneSoundChoice>(context, (
                  name: chosen.name,
                  source: chosen.source,
                  asset: chosen.bundled,
                )),
        ),
      ],
    );
  }
}

class _SoundLine extends StatefulWidget {
  const _SoundLine({
    required this.peaks,
    required this.trace,
    required this.duration,
    required this.loop,
    required this.playing,
  });
  final Future<List<int>>? peaks;
  final List<int>? trace;
  final Duration? duration;
  final bool loop, playing;
  @override
  State<_SoundLine> createState() => _SoundLineState();
}

class _SoundLineState extends State<_SoundLine>
    with SingleTickerProviderStateMixin {
  late final AnimationController progress = AnimationController(vsync: this);
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_SoundLine old) {
    super.didUpdateWidget(old);
    if (widget.playing != old.playing || widget.duration != old.duration) {
      _sync();
    }
  }

  void _sync() {
    final d = widget.duration;
    if (!widget.playing ||
        d == null ||
        d.inMilliseconds < 1 ||
        MediaQuery.disableAnimationsOf(context)) {
      progress.reset();
      return;
    }
    progress.duration = d;
    if (widget.loop) {
      progress.repeat();
    } else {
      progress.forward(from: 0);
    }
  }

  @override
  void dispose() {
    progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    Widget bars(List<int>? levels) => RepaintBoundary(
      child: CustomPaint(
        size: const Size(double.infinity, 22),
        painter: _PeakPainter(
          levels,
          progress,
          c.muted.withValues(alpha: .56),
          c.accent,
        ),
      ),
    );
    if (widget.peaks == null) return bars(widget.trace);
    return FutureBuilder<List<int>>(
      future: widget.peaks,
      builder: (ctx, result) => bars(result.data),
    );
  }
}

class _PeakPainter extends CustomPainter {
  _PeakPainter(this.values, this.progress, this.base, this.lit)
    : super(repaint: progress);
  final List<int>? values;
  final Animation<double> progress;
  final Color base, lit;
  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2, levels = values;
    final pen = Paint()
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    if (levels == null || levels.isEmpty) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), pen..color = base);
      return;
    }
    final n = (size.width / 4).floor().clamp(1, levels.length);
    for (int i = 0; i < n; i++) {
      final start = i * levels.length ~/ n, end = (i + 1) * levels.length ~/ n;
      var total = 0;
      for (int j = start; j < end; j++) {
        total += levels[j];
      }
      final h = (total / (end - start) * .01 * (y - 2)).clamp(.45, y);
      final x = size.width * (i + .5) / n;
      canvas.drawLine(
        Offset(x, y - h),
        Offset(x, y + h),
        pen..color = i / n < progress.value ? lit : base,
      );
    }
  }

  @override
  bool shouldRepaint(_PeakPainter old) =>
      old.values != values || old.base != base || old.lit != lit;
}
