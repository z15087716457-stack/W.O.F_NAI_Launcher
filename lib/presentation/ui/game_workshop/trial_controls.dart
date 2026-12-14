part of 'scene_player.dart';

extension _TrialControls on _ScenePlayerState {
  GameTrial get trial => widget.trial!;
  TrialDesk get desk => widget.trials!;

  void _syncTrial(bool enteringScene) {
    desk.save(trial);
    _update(() {
      if (trial.run.visit(trial.run.head).scene != run.visit(cursor).scene) {
        expandedPanel = null;
      }
      run = trial.run;
      cursor = run.head;
      entering = enteringScene;
    });
  }

  void _step(ProgramState step, bool enteringScene) {
    if (frozen || trial.native(step) != null) return;
    _syncTrial(enteringScene);
  }

  bool _pageStep(
    ProgramState action,
    ProgramState view,
    ProgramChange? result,
  ) {
    if (!mounted || frozen || history || !trial.page(action, view, result)) {
      return false;
    }
    _syncTrial(false);
    return true;
  }

  void _owner(TrialOwner who) {
    _update(() {
      selecting = false;
      region = null;
      trial.owner = who;
      if (who == TrialOwner.author) submittedFeedback = false;
      entering = false;
    });
    desk.save(trial);
  }

  Future<void> _handoff() async {
    final l = context.l10n;
    var goal = trial.goal;
    final confirmed = await showStudioDialog<bool>(
      context: context,
      builder: (ctx) => StudioDialogFrame(
        title: l.gwHandoff,
        subtitle: l.gwTryHandoffHint,
        glyph: UiGlyphs.spark,
        body: UiTextInput(
          key: const Key('trial-goal'),
          value: goal,
          autofocus: true,
          hint: l.gwTryGoal,
          onChanged: (v) => goal = v,
          onSubmitted: (v) => Navigator.pop(ctx, true),
          submitOnBlur: false,
        ),
        actions: [
          UiBtn(
            tone: UiBtnTone.ghost,
            onTap: () => Navigator.pop(ctx),
            children: [Text(l.common_cancel)],
          ),
          UiBtn(
            tone: UiBtnTone.solid,
            onTap: () => Navigator.pop(ctx, true),
            children: [Text(l.gwHandoff), const UiGlyph(UiGlyphs.arrowRight)],
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    trial.goal = goal.trim();
    _owner(TrialOwner.designer);
    widget.onContact!(false);
  }

  void _mark() => _update(() {
    region = null;
    selecting = true;
  });

  /// Resolve a tap against the actual painted control. For a WebView the
  /// player frame supplies normalized button boxes, never page code.
  ({String id, Rect rect})? _at(Offset point) {
    final frame = _capture.currentContext!.findRenderObject()! as RenderBox;
    final area = _viewport.currentContext!.findRenderObject()! as RenderBox;
    final pane = area.localToGlobal(Offset.zero, ancestor: frame) & area.size;
    final screen = Offset.zero & frame.size;
    if (!pane.contains(point)) return null;
    if (run.project.program != null) {
      for (final item in targets.reversed) {
        final b = item.rect;
        final box = Rect.fromLTRB(
          pane.left + b.left * pane.width,
          pane.top + b.top * pane.height,
          pane.left + b.right * pane.width,
          pane.top + b.bottom * pane.height,
        ).intersect(pane);
        if (box.contains(point)) return (id: 'button:${item.id}', rect: box);
      }
      return null;
    }
    ({String id, Rect rect})? found;
    void scan(Element element) {
      if (found != null) return;
      final key = element.widget.key;
      if (key is ValueKey<String> &&
          (key.value.startsWith('game-choice-') ||
              key.value.startsWith('dial-') ||
              key.value.startsWith('raise-') ||
              key.value.startsWith('lower-'))) {
        final box = element.findRenderObject()! as RenderBox;
        final rect =
            (box.localToGlobal(Offset.zero, ancestor: frame) & box.size)
                .intersect(screen);
        if (rect.contains(point)) found = (id: key.value, rect: rect);
      }
      element.visitChildren(scan);
    }

    _viewport.currentContext!.visitChildElements(scan);
    return found;
  }

  Future<void> _describe(Rect bounds, {String target = ''}) async {
    final c = context.ui, l = context.l10n;
    final shown =
        _capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final size = shown.size;
    final rect = bounds.intersect(Offset.zero & size);
    _update(() => region = rect);
    final picture = shown.toImageSync(
      pixelRatio: math.min(1, 1600 / size.width),
    );
    var note = '';
    final index = target.startsWith('game-choice-')
        ? int.tryParse(target.substring(12))
        : null;
    final title = index == null
        ? trial.scene.name
        : run.options(cursor)[index].label;
    final submitted = await showStudioDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, refresh) => StudioDialogFrame(
          title: l.gwPreviewFlag,
          closeTooltip: l.common_close,
          width: 455,
          glyph: UiGlyphs.select,
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: UiText.sans(
                          14,
                          color: c.ink,
                          weight: FontWeight.w600,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (trial.game.usesTime)
                      Text(
                        gameClock(trial.current.frame.minute),
                        style: UiText.mono(12, color: c.goldInk),
                      ),
                  ],
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: AspectRatio(
                    aspectRatio: (size.width / size.height).clamp(1.8, 3.0),
                    child: ColoredBox(
                      color: c.bg,
                      child: FittedBox(
                        child: SizedBox.fromSize(
                          size: size,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RawImage(image: picture, fit: BoxFit.fill),
                              CustomPaint(painter: _TrialMark(rect)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: c.border),
                    borderRadius: BorderRadius.circular(9),
                    color: c.bg,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: TextField(
                      key: const Key('trial-note'),
                      autofocus: true,
                      decoration: uiBareDecoration(hintText: l.gwFeedbackHint),
                      minLines: 3,
                      maxLines: 6,
                      onChanged: (v) => refresh(() => note = v),
                      style: UiText.sans(13, color: c.ink, height: 1.6),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            UiBtn(
              tone: UiBtnTone.ghost,
              onTap: () => Navigator.pop(ctx),
              children: [Text(l.common_cancel)],
            ),
            UiBtn(
              tone: UiBtnTone.solid,
              key: const Key('trial-post'),
              onTap: note.trim().isEmpty
                  ? null
                  : () => Navigator.pop(ctx, true),
              children: [
                Text(l.gwTrialSend),
                const UiGlyph(UiGlyphs.arrowRight),
              ],
            ),
          ],
        ),
      ),
    );
    if (!mounted || submitted != true) {
      picture.dispose();
      if (mounted) _update(() => region = null);
      return;
    }
    final png = await picture.toByteData(format: ImageByteFormat.png);
    picture.dispose();
    if (!mounted) return;
    final hash = png == null
        ? null
        : await desk.capture(png.buffer.asUint8List());
    if (!mounted) return;
    trial.issues.add(
      TrialIssue(
        trial.cursor,
        note.trim(),
        target: target,
        image: hash,
        width: size.width.round(),
        height: size.height.round(),
        bounds: [
          rect.left / size.width,
          rect.top / size.height,
          rect.right / size.width,
          rect.bottom / size.height,
        ],
      ),
    );
    submittedFeedback = true;
    _owner(TrialOwner.paused);
    widget.onContact!(true);
  }

  Widget _frame(Widget child) {
    final l = context.l10n, c = context.ui;
    final observing = trial.owner == TrialOwner.designer;
    void back() {
      if (selecting) {
        _update(() {
          selecting = false;
          region = null;
        });
      } else if (observing) {
        _owner(TrialOwner.paused);
      } else {
        _owner(TrialOwner.author);
      }
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          ignoring: frozen,
          child: ExcludeFocus(
            excluding: frozen,
            child: TickerMode(
              enabled: !frozen,
              child: RepaintBoundary(key: _capture, child: child),
            ),
          ),
        ),
        if (frozen)
          CallbackShortcuts(
            bindings: {const SingleActivator(LogicalKeyboardKey.escape): back},
            child: Focus(
              autofocus: true,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (selecting) ...[
                    MouseRegion(
                      cursor: SystemMouseCursors.precise,
                      onHover: (e) {
                        if (start == null) {
                          final r = _at(e.localPosition)?.rect;
                          if (r != region) _update(() => region = r);
                        }
                      },
                      child: GestureDetector(
                        key: const Key('trial-target'),
                        behavior: HitTestBehavior.opaque,
                        onPanDown: (e) => start = e.localPosition,
                        onPanUpdate: (e) {
                          if (start != null) {
                            _update(
                              () => region = Rect.fromPoints(
                                start!,
                                e.localPosition,
                              ),
                            );
                          }
                        },
                        onPanCancel: () => start = null,
                        onPanEnd: (_) {
                          start = null;
                          if (region != null && region!.shortestSide >= 5) {
                            _describe(region!);
                          }
                        },
                        onTapUp: (e) {
                          start = null;
                          final item = _at(e.localPosition);
                          _describe(
                            item?.rect ??
                                Rect.fromCenter(
                                  center: e.localPosition,
                                  width: 68,
                                  height: 52,
                                ),
                            target: item?.id ?? '',
                          );
                        },
                        child: region == null
                            ? const SizedBox.expand()
                            : CustomPaint(
                                painter: _TrialMark(region!),
                                child: const SizedBox.expand(),
                              ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.topCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: UiBtn(
                          tone: UiBtnTone.solid,
                          onTap: back,
                          tooltip: l.common_cancel,
                          children: [
                            const UiGlyph(UiGlyphs.close),
                            Flexible(
                              child: Text(
                                l.gwPreviewPoint,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ] else if (observing) ...[
                    Align(
                      alignment: Alignment.topCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: UiBtn(
                          tone: UiBtnTone.solid,
                          onTap: back,
                          tooltip: l.gwTryPause,
                          children: [
                            const UiGlyph(UiGlyphs.eye),
                            Flexible(
                              child: Text(
                                trial.cursor == 0
                                    ? l.gwPendingGoal
                                    : l.gwObserve,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const UiGlyph(UiGlyphs.pause),
                          ],
                        ),
                      ),
                    ),
                  ] else ...[
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: back,
                      child: const ColoredBox(color: Color(0x92000000)),
                    ),
                    Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: Container(
                          width: 356,
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: c.raised,
                            border: Border.all(color: c.border),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                spacing: 8,
                                children: [
                                  Expanded(
                                    child: Text(
                                      submittedFeedback
                                          ? l.gwTrialIssueSaved
                                          : l.gwTrialHold,
                                      style: literaryType(19, c.ink),
                                    ),
                                  ),
                                  if (trial.game.usesTime)
                                    Text(
                                      gameClock(trial.current.frame.minute),
                                      style: UiText.mono(13, color: c.goldInk),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                submittedFeedback
                                    ? l.gwPendingFeedback
                                    : trial.sceneOnly
                                    ? l.gwInspectScene
                                    : trial.goal.isEmpty
                                    ? l.gwPreviewFrozen
                                    : trial.goal,
                                style: UiText.sans(
                                  12,
                                  height: 1.6,
                                  color: c.muted,
                                ),
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 19),
                              UiBtn(
                                tone: UiBtnTone.solid,
                                expand: true,
                                onTap: back,
                                children: [
                                  const UiGlyph(UiGlyphs.play),
                                  Text(l.gwTakeOver),
                                ],
                              ),
                              const SizedBox(height: 6),
                              for (final action in [
                                (UiGlyphs.spark, l.gwHandoff, _handoff),
                                (UiGlyphs.select, l.gwPreviewFlag, _mark),
                                (
                                  UiGlyphs.arrowLeft,
                                  l.gwReturnDesk,
                                  widget.onExit,
                                ),
                              ])
                                UiBtn(
                                  tone: UiBtnTone.ghost,
                                  expand: true,
                                  onTap: action.$3,
                                  children: [
                                    UiGlyph(action.$1),
                                    Text(action.$2),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _TrialMark extends CustomPainter {
  const _TrialMark(this.box);
  final Rect box;
  @override
  void paint(Canvas canvas, Size size) {
    final mark = RRect.fromRectAndRadius(box, const Radius.circular(8));
    final overlay = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(mark);
    canvas.drawPath(overlay, Paint()..color = const Color(0x64000000));
    canvas.drawRRect(mark, Paint()..color = const Color(0x18ffd18a));
    canvas.drawRRect(
      mark,
      Paint()
        ..color = _goldInk
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_TrialMark oldDelegate) => oldDelegate.box != box;
}
