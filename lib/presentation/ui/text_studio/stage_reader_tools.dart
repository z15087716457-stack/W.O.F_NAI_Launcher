part of 'stage_player.dart';

/// Keep the common controls anchored. The less frequent tools appear to
/// their left without moving the button under the pointer.
class _StageControls extends StatefulWidget {
  const _StageControls({
    required this.primary,
    required this.secondary,
    required this.reduced,
  });
  final List<Widget> primary, secondary;
  final bool reduced;
  @override
  State<_StageControls> createState() => _StageControlsState();
}

class _StageControlsState extends State<_StageControls> {
  bool hover = false;
  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    final reveal =
        hover ||
        MediaQuery.accessibleNavigationOf(context) ||
        platform == TargetPlatform.android ||
        platform == TargetPlatform.iOS;
    return MouseRegion(
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.secondary.isNotEmpty)
            IgnorePointer(
              ignoring: !reveal,
              child: ExcludeFocus(
                excluding: !reveal,
                child: AnimatedOpacity(
                  duration: widget.reduced
                      ? Duration.zero
                      : const Duration(milliseconds: 150),
                  opacity: reveal ? 1 : 0,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: widget.secondary,
                  ),
                ),
              ),
            ),
          ...widget.primary,
        ],
      ),
    );
  }
}

/// A read-only snapshot. Parse earlier blocks only when scrolled into view.
/// The last visible line is clipped at the actual reveal cursor even if the
/// whole reply was committed before opening the log.
class _StageHistory extends StatelessWidget {
  const _StageHistory({
    required this.story,
    required this.block,
    required this.current,
    required this.page,
    required this.shown,
    required this.playerName,
    required this.close,
  });
  final TextStory story;
  final int block, page, shown;
  final StageScore? current;
  final String playerName;
  final VoidCallback close;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final indices = <int>[
      for (var i = block; i >= 0; i--)
        if (!story.blocks[i].source.isOoc &&
            (story.blocks[i].activeText.trim().isNotEmpty ||
                story.blocks[i].invokedActions.isNotEmpty ||
                story.blocks[i].discardedActions.isNotEmpty) &&
            (i != block ||
                (current?.lines.isNotEmpty == true && (page > 0 || shown > 0))))
          i,
    ];
    return GestureDetector(
      key: const Key('stage-log'),
      behavior: HitTestBehavior.opaque,
      onSecondaryTap: close,
      onTap: close,
      child: ColoredBox(
        color: const Color(0xc70b1424),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l.stageHistory.split(' · ').first,
                          style: literaryType(
                            19,
                            _gold,
                          ).copyWith(letterSpacing: 1.6),
                        ),
                      ),
                      _Tool(
                        l.common_close,
                        UiGlyphs.close,
                        close,
                        key: const Key('stage-log-close'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  const _Filigree(),
                  Expanded(
                    child: indices.isEmpty
                        ? Center(
                            child: Text(
                              l.stageEmptyLog,
                              style: literaryType(16, _ink),
                            ),
                          )
                        : ListView.builder(
                            key: const Key('stage-log-list'),
                            primary: false,
                            reverse: true,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 18,
                            ),
                            itemCount: indices.length,
                            itemBuilder: (context, index) {
                              final i = indices[index];
                              final b = story.blocks[i];
                              final score = i == block
                                  ? current!
                                  : StageScore(
                                      b,
                                      columns: 100000,
                                      rows: 1,
                                      playerName: playerName,
                                    );
                              final entries = <(String, String)>[];
                              for (final (j, line) in score.lines.indexed) {
                                if (i == block && j > page) break;
                                final text = i == block && j == page
                                    ? line.visibleText(shown)
                                    : line.text;
                                if (text.isEmpty) continue;
                                entries.add((line.name, text));
                              }
                              if (b.source.isUserMessage) {
                                for (final item in b.invokedActions) {
                                  entries.add((
                                    playerName,
                                    [
                                      item.verb,
                                      item.name,
                                    ].where((v) => v.isNotEmpty).join(' '),
                                  ));
                                }
                                for (final item in b.discardedActions) {
                                  entries.add((
                                    playerName,
                                    '− ${item.item.name}',
                                  ));
                                }
                              }
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (final (j, row) in entries.indexed) ...[
                                    if (j == 0 || entries[j - 1].$1 != row.$1)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          top: 18,
                                          bottom: 5,
                                        ),
                                        child: Text(
                                          row.$1.isEmpty
                                              ? l.stageRpNarrator
                                              : row.$1,
                                          style: literaryType(
                                            14,
                                            b.source.isUserMessage
                                                ? const Color(0xffacd7eb)
                                                : _gold,
                                          ).copyWith(letterSpacing: 1.2),
                                        ),
                                      ),
                                    SelectableText(
                                      row.$2,
                                      style: literaryType(
                                        17,
                                        _ink,
                                      ).copyWith(height: 1.65),
                                    ),
                                  ],
                                ],
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Overlay a decoded still above the cast. Until decoding succeeds, the
/// current stage stays visible. A corrupt or missing picture never blacks out
/// the reader. Letterbox odd aspect ratios with the same image, not a crop.
class _StageStill extends StatefulWidget {
  const _StageStill({
    required this.source,
    required this.reduce,
    required this.live,
  });
  final ImageProvider? source;
  final bool reduce;
  final Widget live;
  @override
  State<_StageStill> createState() => _StageStillState();
}

class _StageStillState extends State<_StageStill> {
  bool covered = false;

  @override
  void didUpdateWidget(_StageStill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) covered = false;
  }

  void _decoded(ImageProvider image) {
    if (covered || widget.source != image) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !covered && widget.source == image) {
        setState(() => covered = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final image = widget.source;
    final reduce = widget.reduce;
    // Keep the live scene mounted, but freeze its tickers only after a
    // successful decode. The dialogue, transitions and input remain active.
    return Stack(
      fit: StackFit.expand,
      children: [
        TickerMode(enabled: !covered, child: widget.live),
        IgnorePointer(
          child: AnimatedSwitcher(
            duration: reduce
                ? Duration.zero
                : const Duration(milliseconds: 420),
            layoutBuilder: (current, previous) =>
                Stack(fit: StackFit.expand, children: [...previous, ?current]),
            child: image == null
                ? null
                : Image(
                    key: ValueKey(image),
                    image: image,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    frameBuilder: (context, child, frame, sync) {
                      if (frame != null) _decoded(image);
                      return AnimatedOpacity(
                        duration: sync || reduce
                            ? Duration.zero
                            : const Duration(milliseconds: 320),
                        opacity: frame == null ? 0 : 1,
                        child: frame == null
                            ? null
                            : ColoredBox(
                                key: const Key('stage-cg-image'),
                                color: const Color(0xff0b1320),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Image(
                                      image: image,
                                      fit: BoxFit.cover,
                                      opacity: const AlwaysStoppedAnimation(
                                        .22,
                                      ),
                                      errorBuilder: (_, _, _) =>
                                          const SizedBox.shrink(),
                                    ),
                                    child,
                                  ],
                                ),
                              ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}
