import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/game_project.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/ui_anchored_menu.dart';
import '../kit/ui_menu.dart';
import '../game_workshop/design_contract.dart';
import '../game_workshop/program_surface.dart';
import '../game_workshop/scene_player.dart';
import '../game_workshop/game_sounds.dart';
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';
part 'branch_commission.dart';

/// The workshop edits a draft. Starting here takes a player-only snapshot
/// under the current dialogue node, without publishing or changing the draft.
class BranchGameDialog extends StatefulWidget {
  const BranchGameDialog({
    super.key,
    required this.designer,
    required this.story,
    required this.drafts,
    required this.ready,
    required this.commit,
    required this.surface,
    required this.artwork,
    this.sounds,
  });
  final BranchDesigner designer;
  final TextStory story;
  final GameSounds? sounds;
  final List<GameProject> drafts;
  final Future<bool> Function(GameProject) ready;
  final TextStory? Function(TextStory, String, GameSession?, {bool director})
  commit;
  final ProgramSurface surface;
  final ImageProvider Function(String) artwork;
  @override
  State<BranchGameDialog> createState() => _BranchGameState();
}

class _BranchGameState extends State<BranchGameDialog> {
  late TextStory story = widget.story;
  late GameSession? current = story.timeline.game(story);
  late GameProject? selected = widget.drafts
      .where((d) => d.id == story.id)
      .firstOrNull;
  bool playing = false, busy = false, director = false;
  String? error;

  bool _record(String label, GameSession? run) {
    final next = widget.commit(
      story,
      label,
      run,
      director: director && run?.head == 0,
    );
    if (next == null) {
      setState(() {
        playing = false;
        error = context.l10n.rpGameElsewhere;
      });
      return false;
    }
    story = next;
    current = next.timeline.game(next);
    return true;
  }

  Future<void> _start() async {
    final draft = selected!;
    final l = context.l10n;
    setState(() {
      busy = true;
      error = null;
    });
    final ready = await widget.ready(draft);
    if (!mounted) return;
    busy = false;
    if (!ready) {
      setState(() => error = l.rpGameError);
      return;
    }
    final run = GameSession.preview(draft);
    if (_record('${l.rpGameStarted} · ${run.receipt}', run)) {
      setState(() {
        current = run;
        playing = true;
      });
    }
  }

  GameSession _step(GameSession before, GameSession next) {
    if (identical(before, next) || !_record(next.receipt, next)) return before;
    return next;
  }

  Widget _player(
    GameSession active,
    VoidCallback onExit, {
    bool preview = false,
  }) {
    GameSession step(GameSession before, GameSession next) =>
        preview ? next : _step(before, next);
    final player = ScenePlayer(
      session: active,
      sounds: widget.sounds,
      branchLabel: preview ? context.l10n.rpBranchLive : context.l10n.rpGames,
      surface: widget.surface,
      artwork: widget.artwork,
      onExit: onExit,
      advance: (s, from, index, {quantity = 1, request}) => step(
        s,
        s.follow(
          from,
          index,
          (_, _, _) => s.visits.length,
          quantity: quantity,
          request: request,
        ),
      ),
      adjustPanel: (s, from, adjust) =>
          step(s, s.adjust(from, adjust, (_, _, _) => s.visits.length)),
      advanceProgram: (s, from, action) =>
          step(s, s.perform(from, action, (_, _, _) => s.visits.length)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(15),
      child: SizedBox(width: 1040, height: 760, child: player),
    );
  }

  late bool commissioning = story.timeline.brief(story) != null;

  @override
  Widget build(BuildContext context) {
    final c = context.ui, l = context.l10n;
    final active = current;
    final performance = story.timeline.performance(story);
    if (playing && active != null) {
      return _player(active, () => setState(() => playing = false));
    }
    final scope = BranchScope(active);
    if (commissioning && scope.available) {
      return _Commission(
        story: story,
        scope: scope,
        designer: widget.designer,
        back: () => setState(() => commissioning = false),
        preview: (sample) => showStudioDialog<void>(
          context: context,
          builder: (ctx) =>
              _player(sample, () => Navigator.pop(ctx), preview: true),
        ),
        apply: (result) {
          if (!_record('${l.rpGameStarted} · ${result.receipt}', result)) {
            return false;
          }
          setState(() {
            commissioning = false;
            playing = true;
          });
          return true;
        },
      );
    }
    return StudioDialogFrame(
      width: 522,
      title: l.rpGames,
      glyph: UiGlyphs.dice,
      subtitle: story.title,
      maxHeight: 600,
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            if (active != null) ...[
              Text(
                active.project.title,
                style: UiText.sans(17, color: c.ink, weight: FontWeight.w600),
              ),
              Text(
                story.timeline
                    .receipt(story)!
                    .replaceFirst('${active.project.title} · ', ''),
                style: UiText.sans(13, color: c.muted),
              ),
              if (performance.ending.isNotEmpty)
                Text(
                  '${l.gwEnding} · ${performance.ending}',
                  style: UiText.sans(13, color: c.goldInk),
                ),
              if (performance.requests > 0)
                Text(
                  '${l.gwCue} · ${performance.requests} / ${performance.tokens} tokens',
                  style: UiText.sans(12, color: c.muted),
                ),
            ] else ...[
              if (widget.drafts.isEmpty)
                Text(l.rpGameHint, style: UiText.sans(13, color: c.muted)),
              for (final project in widget.drafts)
                UiPressable(
                  key: ValueKey('branch-${project.id}'),
                  onTap: busy
                      ? null
                      : () => setState(() {
                          selected = project;
                          director = false;
                          error = null;
                        }),
                  builder: (context, hover) {
                    final chosen = selected == project;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        color: chosen
                            ? c.amber.withValues(alpha: .08)
                            : hover
                            ? c.hover
                            : c.page,
                        border: Border.all(
                          color: chosen
                              ? c.amber.withValues(alpha: .55)
                              : c.line,
                        ),
                      ),
                      child: Row(
                        spacing: 12,
                        children: [
                          UiGlyph(
                            project.id == story.id
                                ? UiGlyphs.branch
                                : UiGlyphs.dice,
                            size: 17,
                            color: chosen ? c.goldInk : c.muted,
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 3,
                              children: [
                                Text(
                                  project.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: UiText.sans(
                                    14,
                                    color: c.ink,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                if (project.description.isNotEmpty)
                                  Text(
                                    project.description,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: UiText.sans(12, color: c.muted),
                                  ),
                              ],
                            ),
                          ),
                          if (project.id == story.id)
                            Text(
                              l.rpGameOpening,
                              style: UiText.sans(11, color: c.goldInk),
                            ),
                          if (chosen) UiGlyph(UiGlyphs.check, color: c.goldInk),
                        ],
                      ),
                    );
                  },
                ),
              if (selected?.direction?.cues.isNotEmpty == true)
                UiPressable(
                  onTap: busy
                      ? null
                      : () => setState(() => director = !director),
                  builder: (_, hover) => Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: Text(
                          l.gwCuePermit,
                          style: UiText.sans(
                            12,
                            color: hover ? c.ink : c.muted,
                          ),
                        ),
                      ),
                      UiSwitch(value: director, activeColor: c.goldInk),
                    ],
                  ),
                ),
              if (widget.drafts.isNotEmpty)
                Text(l.rpGameScope, style: UiText.sans(12, color: c.muted)),
            ],
            if (scope.available)
              Align(
                alignment: Alignment.centerLeft,
                child: UiBtn(
                  key: const Key('branch-new'),
                  tone: UiBtnTone.ghost,
                  onTap: busy
                      ? null
                      : () => setState(() => commissioning = true),
                  children: [
                    const UiGlyph(UiGlyphs.spark),
                    Text(l.rpBranchNew),
                  ],
                ),
              ),
            if (error != null)
              Text(error!, style: UiText.sans(12, color: c.error)),
          ],
        ),
      ),
      actions: [
        UiBtn(
          key: const Key('branch-design'),
          tone: UiBtnTone.ghost,
          onTap: busy ? null : () => Navigator.pop(context, true),
          children: [const UiGlyph(UiGlyphs.wrench), Text(l.rpMakeGame)],
        ),
        if (active != null) ...[
          UiBtn(
            onTap: () {
              if (_record(
                '${l.rpGameStopped} · ${active.project.title}',
                null,
              )) {
                setState(() => playing = false);
              }
            },
            children: [Text(l.rpGameStop)],
          ),
          UiBtn(
            tone: UiBtnTone.solid,
            onTap: () => setState(() => playing = true),
            children: [const UiGlyph(UiGlyphs.play), Text(l.wlContinue)],
          ),
        ] else if (widget.drafts.isNotEmpty)
          UiBtn(
            key: const Key('branch-start'),
            tone: UiBtnTone.solid,
            onTap: busy || selected == null ? null : _start,
            children: [
              const UiGlyph(UiGlyphs.play),
              Text(busy ? '…' : l.rpGameAllow),
            ],
          ),
      ],
    );
  }
}
