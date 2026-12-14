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
final _builtInWaves = rootBundle.loadStructuredData<Map<String, _Envelope>>(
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

extension _SoundClip on _CompactAudioItem {
  ShelfClip get clip => (
    name: name,
    track: track,
    asset: isBuiltin && !isReplaced,
    source: source,
  );
}

extension _SoundBoard on _CodexAudioLibraryViewState {
  Future<void> _use(_CompactAudioItem item) async {
    final l = context.l10n, shelf = widget.actions.shelf!;

    final source = item.clip;
    final choice = await _destination(
      context,
      shelf,
      '${item.name}   ·   ${gameTrackTitle(context, source.track)}',
      track: source.track,
    );
    if (!mounted || choice == null) return;
    String notice;
    try {
      final ok = await shelf.assignSound(choice.game, choice.scene, source);
      notice = ok
          ? '${l.gwSoundAttached} · ${choice.game.title} / ${choice.scene.name}'
          : l.gwConflict;
    } on Object {
      notice = l.gwSoundFailed;
    }
    if (mounted) _refresh(() => _notice = notice);
  }

  Widget _musicTile(_CompactAudioItem item, {required bool loop}) {
    final l = context.l10n, c = context.ui;
    final selected = item.tileKey == _selectedTileKey;
    final playing = item.isPlaying;
    final asset = item.clip;
    final peaks =
        (!asset.asset &&
            (selected || playing) &&
            widget.actions.onSoundPeaks != null)
        ? _samples.putIfAbsent(
            asset.source,
            () => widget.actions.onSoundPeaks!(asset.source),
          )
        : null;
    final trace = asset.asset ? _traces[asset.source.split('/').last] : null;
    final duration = playing
        ? widget.soundscape.previewDuration ?? trace?.duration
        : trace?.duration;
    const milk = Color(0xfff6f1e4);
    final play = Semantics(
      button: true,
      label: '${playing ? l.gwSoundStop : l.gwSoundPreview} · ${item.name}',
      child: UiPressable(
        key: ValueKey('sound-listen-${item.tileKey}'),
        onTap: () => _auditionItem(item),
        builder: (ctx, hover) => Container(
          height: loop ? 36 : 32,
          width: loop ? 36 : 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: loop
                ? (hover ? Colors.white : milk)
                : playing
                ? c.ink
                : hover
                ? c.hover
                : c.control,
          ),
          child: UiGlyph(
            playing ? UiGlyphs.stop : UiGlyphs.play,
            size: loop ? 16 : 13,
            color: loop
                ? const Color(0xff161514)
                : playing
                ? c.page
                : c.ink,
          ),
        ),
      ),
    );
    final wave = _SoundLine(
      key: ValueKey(item.tileKey),
      peaks: peaks,
      trace: trace?.levels,
      playing: playing,
      duration: duration,
      loop: loop,
    );
    final time = duration == null
        ? null
        : Text(
            loop
                ? '${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}'
                : '${(duration.inMilliseconds / 1000).toStringAsFixed(2)} s',
            style: UiText.mono(
              11,
              color: loop ? milk : c.muted,
              weight: FontWeight.w500,
            ),
          );
    final add = widget.actions.shelf == null
        ? null
        : UiBtn(
            key: ValueKey('sound-use-${item.tileKey}'),
            size: UiBtnSize.small,
            tone: loop ? UiBtnTone.media : UiBtnTone.ghost,
            onTap: () => _use(item),
            children: [
              Text(loop ? l.gwSoundUse : l.gwSoundUsed),
              if (!loop) const UiGlyph(UiGlyphs.chevronDown, size: 10),
            ],
          );
    final mark = Container(
      key: ValueKey('codex-audio-kind-dot-${item.tileKey}'),
      width: 5,
      height: 5,
      decoration: BoxDecoration(
        color: switch (item.track) {
          GameTrack.music => c.accent,
          GameTrack.atmosphere => c.ok,
          _ => c.goldInk,
        },
        shape: BoxShape.circle,
      ),
    );
    final radius = BorderRadius.circular(loop ? 12 : 7);
    return UiPressable(
      key: ValueKey('codex-audio-tile-${item.tileKey}'),
      onTap: () => _select(item),
      builder: (context, hover) {
        if (!loop) {
          return Container(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
            decoration: BoxDecoration(
              color: selected
                  ? c.control
                  : hover
                  ? c.hover
                  : null,
              borderRadius: radius,
            ),
            child: LayoutBuilder(
              builder: (ctx, box) {
                final small = box.maxWidth < 435;
                return Row(
                  spacing: small ? 8 : 14,
                  children: [
                    play,
                    SizedBox(
                      width: small ? 70 : 116,
                      child: Text(
                        item.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.sans(
                          12.5,
                          color: c.ink,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Expanded(child: wave),
                    if (time != null && box.maxWidth >= 298) time,
                    if (add != null) ...[
                      if (small)
                        UiIconBox(
                          glyph: UiGlyphs.plus,
                          tooltip: l.gwSoundUsed,
                          onTap: () => _use(item),
                        )
                      else
                        add,
                    ] else
                      mark,
                  ],
                );
              },
            ),
          );
        }
        return Container(
          height: 150,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: c.card, borderRadius: radius),
          foregroundDecoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: playing || selected
                  ? const Color(0xffd8b582)
                  : hover
                  ? c.strong
                  : c.border,
              width: playing ? 1.5 : 1,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _landscape(item),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xa3000000),
                      Color(0x4e000000),
                      Color(0xdf03070a),
                    ],
                    stops: [0, .4, 1],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(15),
                child: Column(
                  children: [
                    Row(
                      spacing: 10,
                      children: [
                        Expanded(
                          child: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: literaryType(18, milk),
                          ),
                        ),
                        if (add != null) add,
                      ],
                    ),
                    const Spacer(),
                    Row(
                      spacing: 8,
                      children: [
                        play,
                        Expanded(child: wave),
                        if (time != null) time,
                      ],
                    ),
                  ],
                ),
              ),
              Positioned(
                top: 49,
                left: 17,
                child: Row(
                  spacing: 6,
                  children: [
                    mark,
                    Text(
                      item.categoryLabel,
                      style: UiText.sans(10.5, color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _landscape(_CompactAudioItem item) {
    final image = switch (item.displayId) {
      'rain' || 'city_street' || 'train' => 'tower.png',
      'stream' || 'ocean' || 'underwater' => 'sea.png',
      'rain_light' || 'forest' => 'print2.jpg',
      'wind' || 'night_crickets' => 'print5.jpg',
      'fireplace' || 'tavern_murmur' => 'print8.jpg',
      'cave_drip' || 'heartbeat' => 'hall.png',
      'clock_room' || 'vinyl' => 'print7.jpg',
      _ =>
        'print${item.displayId.codeUnits.fold<int>(0, (a, b) => a + b) % 12}.jpg',
    };
    return Image.asset(
      'assets/works/$image',
      fit: BoxFit.cover,
      alignment: const Alignment(0, -.18),
      cacheWidth: 620,
      excludeFromSemantics: true,
    );
  }
}

class _SoundLine extends StatefulWidget {
  const _SoundLine({
    super.key,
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
        size: Size(double.infinity, widget.loop ? 36 : 27),
        painter: _PeakPainter(
          levels,
          progress,
          widget.loop ? Colors.white60 : c.muted.withValues(alpha: .50),
          widget.loop ? Colors.white : c.accent,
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
