import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show PointerSignalEvent, PointerScrollEvent, GestureBinding;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/text_studio/text_narrative_stage_parser.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_text.dart';
import '../work_library/jacket.dart' show literaryType;
import 'stage_world.dart';
import 'text_studio_canvas_fx.dart';
import 'text_studio_contract.dart';
import 'text_studio_dice_ui.dart';
import 'text_studio_stage_ui.dart';
import 'text_studio_visual_stage.dart';
import 'text_studio_widgets.dart';

part 'stage_performance.dart';
part 'stage_reader_tools.dart';

const _ink = Color(0xfffff9eb), _gold = Color(0xffffdf9f);

class StagePlayer extends StatelessWidget {
  const StagePlayer({
    super.key,
    required this.data,
    required this.actions,
    required this.dockKey,
    required this.editing,
    required this.dock,
    required this.modal,
    required this.brief,
    this.progress,
    this.onReview,
    this.onCleanView,
    this.error,
  });
  final TextStudioViewData data;
  final TextStudioActions actions;
  final GlobalKey<TextStudioComposerDockState> dockKey;
  final ValueNotifier<bool> editing;
  final Widget dock, brief;
  final Widget? error, progress;
  final ValueChanged<bool>? onReview, onCleanView;
  final bool modal;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final font = _font(data.readingPrefs, box.maxWidth);
      final scaled = MediaQuery.textScalerOf(context).scale(font);
      final columns = math.max(
        6,
        (box.maxWidth * (box.maxWidth < 720 ? 0.78 : .72) / (scaled * 1.14))
            .floor(),
      );
      final persona = data.activePersona?.name.trim() ?? '';
      return _Performance(
        host: this,
        playerName: persona.isEmpty ? context.l10n.wsMe : persona,
        size: box.biggest,
        columns: columns,
        rows: box.maxHeight < 380
            ? 1
            : box.maxWidth < 550
            ? 3
            : 2,
        reduced:
            MediaQuery.disableAnimationsOf(context) ||
            !data.readingPrefs.enableStageFx,
      );
    },
  );
}

double _font(TextReadingPrefs prefs, double width) =>
    (prefs.fontSize *
            (width < 570
                ? 1.04
                : width < 850
                ? 1.15
                : 1.31))
        .clamp(13.0, 31.0);

class _Performance extends StatefulWidget {
  const _Performance({
    required this.host,
    required this.playerName,
    required this.size,
    required this.columns,
    required this.rows,
    required this.reduced,
  });
  final StagePlayer host;
  final String playerName;
  final Size size;
  final int columns, rows;
  final bool reduced;
  @override
  State<_Performance> createState() => _PerformanceState();
}

class _PerformanceState extends State<_Performance>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  StagePlayer get host => widget.host;
  TextStudioViewData get data => host.data;
  TextStudioActions get actions => host.actions;
  TextStory get story => data.activeStory!;
  TextReadingPrefs get prefs => data.readingPrefs;
  StagePlace get place => prefs.place(story.id);
  TextStudioComposerDockState? get dock => host.dockKey.currentState;
  bool get reduced => widget.reduced;
  final focus = FocusNode(debugLabel: 'visual novel');
  late final AnimationController handoff = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    reverseDuration: const Duration(milliseconds: 320),
  );
  Timer? tick;
  bool auto = false, clean = false;
  bool foreground = true;
  Widget? history;
  bool get paused =>
      host.modal || !ticking || !foreground || clean || history != null;
  bool get echo => score?.source.source.isUserMessage == true && !inPast;
  bool get instant =>
      reduced || prefs.textRevealSpeed == TextRevealSpeed.instant;
  int picture = 0;
  List<TextStoryBlock>? _artSource;
  StoryAlbum? _album;
  List<TextStoryBlock>? _pictures;
  List<String> get pictures {
    if (!prefs.showIllustrations ||
        block < 0 ||
        block >= story.blocks.length ||
        prefs.visualStageMode == TextStageVisualDisplayMode.off) {
      return const [];
    }
    if (story.timeline.album.pages.isEmpty) {
      _artSource = null;
      _pictures = null;
      _album = null;
      final picture = story.blocks[block].originalArt;
      return picture == null || picture.collapsed ? const [] : picture.paths;
    }
    if (!identical(_artSource, story.blocks) ||
        !identical(_album, story.timeline.album)) {
      _artSource = story.blocks;
      _album = story.timeline.album;
      _pictures = story.illustratedBlocks;
    }
    final illustration = _pictures![block].illustration;
    if (illustration == null || illustration.collapsed) return const [];
    return illustration.paths.where((s) => s.trim().isNotEmpty).toList();
  }

  void cyclePicture() {
    final count = pictures.length;
    if (count == 0) return;
    setState(() => picture = (picture + 1) % (count + 1));
    _resetClock();
  }

  void _resetClock() {
    tick?.cancel();
    tick = null;
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    _resetClock();
  }

  void toggleAuto() {
    if (!reading || inPast || paused) return;
    setState(() => auto = !auto);
    if (!typing) _resetClock();
    focus.requestFocus();
  }

  void toggleClean() {
    if (host.modal || history != null) return;
    dock?.leaveEditor();
    focus.requestFocus();
    setState(() => clean = !clean);
    host.onCleanView?.call(clean);
    _resetClock();
  }

  void toggleHistory() {
    if (host.modal || clean) return;
    dock?.leaveEditor();
    focus.requestFocus();
    setState(() {
      history = history == null
          ? _StageHistory(
              story: story,
              block: block,
              current: score,
              page: page,
              shown: shown,
              playerName: widget.playerName,
              close: toggleHistory,
            )
          : null;
    });
    _resetClock();
  }

  void wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        event.scrollDelta.dy >= 0 ||
        clean ||
        history != null ||
        host.modal ||
        host.editing.value) {
      return;
    }
    // Nested scrollables (draft, long choices, card lists) get first refusal.
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (mounted && history == null) toggleHistory();
    });
  }

  final pauses = <int>{};
  final sounds = <int>{};
  final visuals = <int>{};
  StageScore? score;
  StageLine? get line => score?.lines.elementAtOrNull(page);
  late StageFrame frame;
  StageFrame? baseline;
  int baseFor = -1;
  final Object _owner = Object();
  bool _holding = false;
  void _publishReading(bool value) {
    if (_holding == value) return;
    _holding = value;
    actions.onStageReading?.call(story.id, _owner, value);
  }

  int block = -1, page = 0, shown = 0, effectSequence = 0;
  int generation = 0;
  bool player = false, waiting = false, stream = false;
  // Empty means a skip was requested before the answer block was allocated.
  // Bind it as soon as the host supplies a target.
  String? skipTarget;
  bool jumped = false;
  bool get reading => !player && line != null;
  bool get typing => reading && shown < line!.length;
  bool get inPast => returnPoint != null;
  ({int block, int offset, int shown, bool player, int picture})? returnPoint;
  TextAdventureSuggestion? picked;
  String? dispatched;
  bool get handoffReady => reduced || handoff.value >= .53;
  bool ticking = true;
  StagePlace? lastSaved;
  List<TextStageEntity> get entities => data.activeStageEntities;
  List<TextStageBackdropAsset> get sets => data.activeStageBackdrops;
  bool get ooc => data.composerMode == TextComposerMode.ooc;
  bool get locked =>
      data.generating ||
      data.compacting ||
      story.rp.closed ||
      data.generationError != null;
  bool get canRespond => player && !locked && !inPast;
  bool get pending => story.pendingRollCheck != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    handoff.addListener(_handoffChanged);
    final opening = story.blocks.singleOrNull;
    if (opening != null && story.stageRp) {
      actions.takeOpeningReplay?.call(opening.id);
    }
    // The first host chunk can arrive before the blank composer has
    // been replaced with a stage. Include its preceding accepted input.
    var input = StageScore.latest(story, includePlayer: true);
    if (data.generating &&
        input == 1 &&
        story.blocks[input].source == TextBlockSource.ai &&
        story.blocks[input - 1].source.isUserMessage &&
        !story.blocks[input - 1].source.isOoc &&
        story.blocks[input - 1].activeText.trim().isNotEmpty &&
        !place.matches(story.blocks[input])) {
      input--;
    }
    if (data.generating &&
        input >= 0 &&
        story.blocks[input].source.isUserMessage) {
      _showInput(input);
    } else {
      _loadLatest();
    }
  }

  void _showInput(int index) {
    block = index;
    stream = false;
    picture = 0;
    waiting = false;
    baseline = null;
    score = _parse(index);
    if (score!.lines.isEmpty) {
      _loadLatest();
      return;
    }
    _enter(0);
  }

  void _handoffChanged() {
    if (player && _holding && handoffReady && !inPast) _publishReading(false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ticking = TickerMode.valuesOf(context).enabled;
    if (ticking) {
      _schedule();
    } else {
      tick?.cancel();
      tick = null;
    }
  }

  @override
  void didUpdateWidget(_Performance old) {
    super.didUpdateWidget(old);
    final last = StageScore.latest(story);
    final tail = last < 0 ? null : story.blocks[last];
    final oldData = old.host.data;
    if (oldData.generating && !data.generating) dispatched = null;
    if (oldData.composerMode != data.composerMode ||
        oldData.activeStory?.suggestions != story.suggestions) {
      picked = null;
    }
    final newStream = _streaming(last);
    final layout = old.columns != widget.columns || old.rows != widget.rows;
    final newBlock =
        !inPast &&
        (last != block ||
            tail?.id != score?.source.id ||
            tail?.branchIndex != score?.source.branchIndex);
    final changed = !inPast && tail?.activeText != score?.source.activeText;
    final refresh =
        oldData.mediaRevision != data.mediaRevision ||
        oldData.activeStory?.stageEntities != story.stageEntities ||
        oldData.activeStory?.stageBackdrops != story.stageBackdrops;
    if (refresh) baseline = null;
    final previous = oldData.activeStory;
    if (old.host.modal != host.modal) _resetClock();
    if (skipTarget != null) {
      _followSkip(last);
      return;
    }
    // Echo the accepted player block, not a draft or the text on a button.
    // A fast stream can append the player and the first answer in one frame.
    if (previous != null &&
        !inPast &&
        data.generationError == null &&
        story.blocks.length > previous.blocks.length &&
        (previous.blocks.isEmpty ||
            story.blocks[previous.blocks.length - 1].id ==
                previous.blocks.last.id)) {
      for (var i = previous.blocks.length; i < story.blocks.length; i++) {
        final b = story.blocks[i];
        if (!b.source.isOoc &&
            b.source.isUserMessage &&
            b.activeText.trim().isNotEmpty) {
          _showInput(i);
          return;
        }
      }
    }
    if (echo) {
      final current = story.blocks.elementAtOrNull(block);
      if (current?.id != score!.source.id ||
          current?.activeText != score!.source.activeText ||
          data.generationError != null ||
          !data.generating && last < block) {
        _loadLatest();
      } else if (waiting && last > block) {
        _loadLatest(afterInput: true);
      } else if (layout) {
        final target = line!.start + shown;
        final hold = waiting;
        score = _parse(block);
        final at = score!.locate(math.max(0, target - 1));
        _enter(at, restore: target - score!.lines[at].start);
        waiting = hold;
      } else if (oldData.generating && !data.generating) {
        // This is the first moment the input and its answer are durable.
        _save();
      }
      return;
    }
    if (inPast && (previous?.blocks != story.blocks || data.generating)) {
      returnPoint = null;
      _loadLatest();
      return;
    }
    if (inPast && layout && line != null) {
      final start = line!.start;
      score = _parse(block);
      final at = score!.locate(start);
      _enter(at, restore: score!.lines[at].length);
    }
    if (newBlock ||
        changed && !stream ||
        oldData.generationError != data.generationError) {
      returnPoint = null;
      baseline = null;
      _loadLatest();
      return;
    }
    if (!inPast &&
        !stream &&
        !oldData.generating &&
        !data.generating &&
        oldData.visualStageLive != data.visualStageLive &&
        !data.visualStageRewinding) {
      // Manual cues from the inspector must also be visible during a line.
      frame.visual = data.visualStageLive;
    }
    if (player &&
        !inPast &&
        !changed &&
        !stream &&
        tail != null &&
        line != null &&
        (refresh ||
            previous?.blocks.elementAtOrNull(last)?.stageVisualSnapshotAfter !=
                tail.stageVisualSnapshotAfter)) {
      _restoreFrame();
    }
    if (player &&
        !inPast &&
        layout &&
        !changed &&
        !stream &&
        !newStream &&
        line != null) {
      score = _parse(block);
      page = score!.lines.length - 1;
      shown = line!.length;
      return;
    }
    if ((changed || stream != newStream || layout || refresh) && !inPast) {
      final start = line?.start ?? 0;
      final oldShown = shown;
      final wasWaiting = waiting, hadLine = line != null, atEnd = player;
      final extended =
          stream &&
          tail != null &&
          tail.activeText.startsWith(score?.source.activeText ?? '');
      final consumed = score?.lines.length ?? 0;
      stream = newStream;
      if (extended && !layout && !refresh) {
        score = _parse(block);
        if (wasWaiting || !hadLine) {
          if (score!.lines.length > consumed) {
            _enter(consumed);
          } else if (!stream) {
            _giveControl();
          }
        } else if (!stream) {
          _save();
        }
      } else {
        final current = line;
        final updated = _parse(last);
        // A host can trim a streamed reply or append the ending on commit.
        // Preserve an unchanged visible line, without emitting it twice.
        final sameLine =
            current != null &&
            updated != null &&
            updated.lines.isNotEmpty &&
            updated.lines[updated.locate(start)].text == current.text;
        _loadLatest(
          keep: changed && !sameLine
              ? null
              : (offset: start, shown: oldShown, player: atEnd),
        );
      }
    } else if (oldData.generating != data.generating ||
        oldData.composerMode != data.composerMode) {
      if (!data.generating && player) _save();
    }
    if (!old.reduced && reduced && typing) _reveal(line!.length, quiet: true);
    if (old.reduced != reduced ||
        oldData.readingPrefs.textRevealSpeed != prefs.textRevealSpeed) {
      _resetClock();
    }
  }

  bool _streaming(int i) =>
      data.generating &&
      i >= 0 &&
      i == story.blocks.length - 1 &&
      story.blocks[i].source == TextBlockSource.ai;
  StageScore? _parse(int i) => i < 0
      ? null
      : StageScore(
          story.blocks[i],
          playerName: widget.playerName,
          columns: widget.columns,
          rows: widget.rows,
          streaming: stream,
        );
  void _loadLatest({
    ({int offset, int shown, bool player})? keep,
    bool afterInput = false,
  }) {
    tick?.cancel();
    tick = null;
    generation++;
    waiting = false;
    picked = null;
    skipTarget = null;
    jumped = false;
    final latest = StageScore.latest(story);
    final savedAt = place.resolve(story, latest);
    final next = afterInput || data.generating || data.generationError != null
        ? latest
        : savedAt ?? latest;
    if (next != block ||
        next >= 0 &&
            (story.blocks[next].branchIndex != score?.source.branchIndex ||
                story.blocks[next].id != score?.source.id)) {
      picture = 0;
    }
    block = next;
    if (host.onReview != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !inPast) host.onReview?.call(false);
      });
    }
    stream = _streaming(block);
    score = _parse(block);
    final saved = score != null && savedAt == block;
    final resume =
        keep ??
        (saved
            ? (
                offset: place.offset,
                shown: place.revealed,
                player: place.player,
              )
            : null);
    if (stream && score!.lines.isEmpty) {
      // Hold the preceding frame while the host is still writing the first
      // line. The provider's live image can predate several stage turns.
      frame = StageFrame.before(
        story,
        block,
        entities,
        sets,
        initialBg: story.resolveEffectiveDefaultBackdropId(
          lorebookGroups: data.lorebookGroups,
          generalAssets: data.generalAssets,
        ),
      );
      page = shown = 0;
      player = false;
      _publishReading(true);
      return;
    }
    if (data.generationError != null ||
        score == null ||
        score!.lines.isEmpty ||
        resume?.player == true) {
      player = true;
      auto = false;
      handoff.value = 1;
      frame = StageFrame(
        data.visualStageLive,
        story.stageState.ambLayers,
        story.stageState.activeBgm,
      );
      page = 0;
      shown = 0;
      if (score != null && !stream && data.generationError == null) {
        _restoreEnd();
      }
      _publishReading(false);
      if (!stream) _save();
      return;
    }
    final i = score!.locate(
      resume == null ? 0 : resume.offset + math.max(0, resume.shown - 1),
    );
    _enter(
      i,
      restore: resume == null
          ? null
          : resume.shown + resume.offset - score!.lines[i].start,
    );
  }

  void _queue(VoidCallback fn) {
    final epoch = generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && epoch == generation) fn();
    });
  }

  void _save() {
    if (inPast ||
        data.generating ||
        data.generationError != null ||
        score == null ||
        actions.onStageBookmark == null) {
      return;
    }
    String reply = '';
    if (echo) {
      final latest = StageScore.latest(story);
      if (latest != block + 1 ||
          story.blocks[latest].source != TextBlockSource.ai) {
        return;
      }
      reply = StagePlace.replyKey(story.blocks[latest]);
    }
    final cursor = StagePlace(
      block: score!.source.id,
      reply: reply,
      branch: score!.source.branchIndex,
      signature: score!.signature,
      offset: line?.start ?? 0,
      revealed: shown,
      player: player,
      world: place.world,
    );
    if (lastSaved?.block == cursor.block &&
        lastSaved?.signature == cursor.signature &&
        lastSaved?.reply == cursor.reply &&
        lastSaved?.branch == cursor.branch &&
        lastSaved?.offset == cursor.offset &&
        lastSaved?.revealed == cursor.revealed &&
        lastSaved?.player == cursor.player) {
      return;
    }
    _queue(() {
      lastSaved = cursor;
      actions.onStageBookmark?.call(story.id, cursor);
    });
  }

  void _restoreFrame({bool fresh = false}) {
    if (baseFor != block) baseline = null;
    baseFor = block;
    final base = baseline ??= StageFrame.before(
      story,
      block,
      entities,
      sets,
      initialBg: story.resolveEffectiveDefaultBackdropId(
        lorebookGroups: data.lorebookGroups,
        generalAssets: data.generalAssets,
      ),
    );
    frame = StageFrame(base.visual, base.amb, base.bgm);
    final active = fresh && !reduced
        ? line!.ops.whereType<TextStageVisualOp>().map((e) => e.opIndex).toSet()
        : const <int>{};
    for (final op in score!.through(page, shown)) {
      frame.apply(
        op,
        entities,
        sets,
        seq: op is TextStageVisualOp && active.contains(op.opIndex)
            ? ++effectSequence
            : 0,
      );
    }
    final committed = story.blocks[block];
    if (!player &&
        committed.source == TextBlockSource.prompt &&
        committed.stageVisualSnapshotAfter != null &&
        !score!.lines.any((l) => l.document.hasVisualMarkup)) {
      // A plain opening can have an inspector-authored setup independent
      // of the script. Preserve it when resizing or reopening that line.
      frame.visual = committed.stageVisualSnapshotAfter!.pruneMissingAssets(
        entities: entities,
        backdrops: sets,
      );
    }
    if (player && !stream) {
      frame = StageFrame(
        committed.stageVisualSnapshotAfter
                ?.withoutTransientFx()
                .pruneMissingAssets(entities: entities, backdrops: sets) ??
            frame.visual,
        committed.soundscapeSnapshotAfter ?? frame.amb,
        committed.bgmCleared ? null : committed.bgmSnapshotAfter ?? frame.bgm,
      );
    }
    _syncMix();
  }

  void _restoreEnd() {
    if (score == null) return;
    if (score!.lines.isNotEmpty) {
      page = score!.lines.length - 1;
      shown = line!.length;
      _restoreFrame();
    } else {
      // A silent block may still change the backdrop or music. Fold the
      // entire block without firing transient cues or inventing a page.
      page = shown = 0;
      frame = StageFrame.before(
        story,
        block + 1,
        entities,
        sets,
        initialBg: story.resolveEffectiveDefaultBackdropId(
          lorebookGroups: data.lorebookGroups,
          generalAssets: data.generalAssets,
        ),
      );
      _syncMix();
    }
  }

  void _syncMix() {
    _queue(
      () => actions.onStageMix?.call(
        story.id,
        List.unmodifiable(frame.amb),
        frame.bgm,
      ),
    );
  }

  void _enter(int i, {int? restore}) {
    tick?.cancel();
    tick = null;
    generation++;
    page = i;
    jumped = false;
    skipTarget = null;
    player = false;
    waiting = false;
    picked = null;
    handoff.value = 0;
    pauses.clear();
    sounds.clear();
    visuals.clear();
    final content = line!;
    shown = (restore ?? 0).clamp(0, content.length);
    _publishReading(!inPast || returnPoint?.player == false);
    if (inPast) _queue(() => host.onReview?.call(true));
    _restoreFrame(fresh: restore == null);
    // On a fresh line allow entry cues once. Restored frames already include
    // persistent effects. A historical frame never emits an old one-shot.
    if (restore != null) {
      _absorb(shown);
    } else {
      for (final op in TextNarrativeStageParser.collectDueAudioOps(
        content.document,
        revealedRunes: 0,
        consumedAudioOps: sounds,
      )) {
        sounds.add(op.opIndex);
        if (op is TextStageSfxOp) _emit(op);
      }
      for (final op in TextNarrativeStageParser.collectDueVisualOps(
        content.document,
        revealedRunes: 0,
        consumedVisualOps: visuals,
      )) {
        visuals.add(op.opIndex);
      }
    }
    if (instant || content.length == 0 || score!.source.source.isUserMessage) {
      _reveal(content.length, quiet: restore != null);
    } else {
      _save();
    }
    _schedule();
  }

  void _absorb(int offset) {
    final doc = line!.document;
    sounds.addAll(
      TextNarrativeStageParser.collectDueAudioOps(
        doc,
        revealedRunes: offset,
        consumedAudioOps: sounds,
      ).map((o) => o.opIndex),
    );
    visuals.addAll(
      TextNarrativeStageParser.collectDueVisualOps(
        doc,
        revealedRunes: offset,
        consumedVisualOps: visuals,
      ).map((o) => o.opIndex),
    );
  }

  void _emit(TextStageAudioOp op) {
    if (inPast) return;
    final id = score!.source.id;
    _queue(() => actions.onStageAudioCue?.call(id, op, isReplay: false));
  }

  void _reveal(int to, {bool quiet = false}) {
    final doc = line!.document;
    shown = to;
    for (final op in TextNarrativeStageParser.collectDueAudioOps(
      doc,
      revealedRunes: shown,
      consumedAudioOps: sounds,
    )) {
      sounds.add(op.opIndex);
      frame.apply(op, entities, sets);
      if (!quiet || op is! TextStageSfxOp) _emit(op);
    }
    for (final op in TextNarrativeStageParser.collectDueVisualOps(
      doc,
      revealedRunes: shown,
      consumedVisualOps: visuals,
    )) {
      visuals.add(op.opIndex);
      frame.apply(op, entities, sets, seq: quiet ? 0 : ++effectSequence);
    }
    if (!typing || shown % 24 == 0) _save();
  }

  void _schedule() {
    if (!reading || waiting || tick != null || paused) return;
    if (!typing) {
      if (!auto || inPast) return;
      tick = Timer(line!.autoDelay(instant: instant || echo), () {
        tick = null;
        if (mounted && auto && !paused && !inPast && !typing) advance();
      });
      return;
    }
    final next = TextNarrativeStageParser.nextRevealStep(
      line!.document,
      revealedRunes: shown,
      consumedPauses: pauses,
      speed: prefs.textRevealSpeed,
    );
    if (next == null) return;
    tick = Timer(Duration(milliseconds: next.delayMs), () {
      tick = null;
      if (!mounted || !typing || paused) return;
      final pause = next.consumedPauseIndex;
      if (pause != null) pauses.add(pause);
      setState(() => _reveal(next.nextVisibleRunes));
      _schedule();
    });
  }

  void _giveControl({bool skipped = false}) {
    jumped = skipped;
    skipTarget = null;
    auto = false;
    tick?.cancel();
    tick = null;
    generation++;
    waiting = false;
    player = true;
    if (reduced) _publishReading(false);
    frame = StageFrame(
      data.visualStageLive,
      story.stageState.ambLayers,
      story.stageState.activeBgm,
    );
    _restoreEnd();
    if (reduced) {
      handoff.value = 1;
    } else {
      handoff.forward(from: 0);
    }
    _save();
  }

  // Skip only the current turn. Keep the existing frame while waiting for
  // the result, then reconstruct its persistent state without _enter().
  void _followSkip(int latest) {
    final target = echo ? block + 1 : block;
    final anchor = story.blocks.elementAtOrNull(block);
    final answer = story.blocks.elementAtOrNull(target);
    if (data.generationError != null ||
        anchor == null ||
        TextWorldline.key(anchor) != TextWorldline.key(score!.source) ||
        echo && anchor.activeText != score!.source.activeText ||
        latest > target ||
        answer != null &&
            (answer.source != TextBlockSource.ai ||
                skipTarget != '' && skipTarget != TextWorldline.key(answer))) {
      _loadLatest();
      return;
    }
    if (data.generating) {
      if (answer != null) skipTarget = TextWorldline.key(answer);
      return;
    }
    if (answer == null || target != latest) {
      _loadLatest();
      return;
    }
    if (target != block) picture = 0;
    block = target;
    stream = false;
    baseline = null;
    score = _parse(block);
    _giveControl(skipped: true);
  }

  void advance({bool skip = false}) {
    if (!reading || (waiting && !skip) || skipTarget != null || paused) return;
    setState(() {
      if (skip) auto = false;
      if (inPast) {
        _return();
        return;
      }
      if (skip) {
        if (echo || stream) {
          tick?.cancel();
          tick = null;
          generation++;
          waiting = true;
          skipTarget = '';
          _followSkip(StageScore.latest(story));
        } else {
          _giveControl(skipped: true);
        }
        return;
      }
      if (typing) {
        tick?.cancel();
        tick = null;
        _reveal(line!.length, quiet: true);
        _schedule();
        return;
      }
      if (page + 1 < score!.lines.length) {
        _enter(page + 1);
        return;
      }
      if (echo) {
        if (StageScore.latest(story) > block || !data.generating) {
          _loadLatest(afterInput: true);
        } else {
          tick?.cancel();
          tick = null;
          waiting = true;
        }
        return;
      }
      if (stream) {
        waiting = true;
        return;
      }
      _giveControl();
    });
  }

  // Looking for an earlier page must not move the live cursor. Cache the
  // search for the current block so typewriter ticks do not reparse history.
  (List<TextStoryBlock>, int, int, int, String)? _searched;
  ({int block, StageScore score, int page})? _previous;
  ({int block, StageScore score, int page})? get _backTarget {
    if (data.generating || score == null || block < 0) return null;
    final to = player ? score!.lines.length - 1 : page - 1;
    if (to >= 0) return (block: block, score: score!, page: to);
    final scope = (
      story.blocks,
      block,
      widget.columns,
      widget.rows,
      widget.playerName,
    );
    if (_searched == scope) return _previous;
    _searched = scope;
    _previous = null;
    var before = block;
    while (before > 0) {
      final i = StageScore.latest(story, before: before, includePlayer: true);
      if (i < 0) break;
      final candidate = _parse(i)!;
      if (candidate.lines.isNotEmpty) {
        _previous = (
          block: i,
          score: candidate,
          page: candidate.lines.length - 1,
        );
        break;
      }
      before = i;
    }
    return _previous;
  }

  bool get canBack => _backTarget != null;
  void back() {
    final target = _backTarget;
    if (target == null || paused) return;
    setState(() {
      auto = false;
      returnPoint ??= (
        picture: picture,
        block: block,
        offset: line?.start ?? 0,
        shown: shown,
        player: player,
      );
      if (block != target.block) picture = 0;
      block = target.block;
      score = target.score;
      _enter(target.page, restore: target.score.lines[target.page].length);
    });
  }

  void _return() {
    final target = returnPoint!;
    returnPoint = null;
    block = target.block;
    picture = target.picture;
    score = _parse(block);
    if (target.player) {
      _giveControl();
      _queue(() => host.onReview?.call(false));
      return;
    }
    final at = score!.locate(target.offset);
    _enter(at, restore: target.shown + target.offset - score!.lines[at].start);
    _queue(() => host.onReview?.call(false));
  }

  void clearSelection() => setState(() => picked = null);
  void _pick(TextAdventureSuggestion s) {
    if (!canRespond ||
        pending ||
        ooc ||
        !handoffReady ||
        dispatched != null ||
        picked != null ||
        host.editing.value) {
      return;
    }
    final input = dock;
    if (input == null) return;
    if (input.needsReview) {
      setState(() => picked = s);
      return;
    }
    if (!input.claimSubmit()) return;
    input.leaveEditor();
    setState(() => dispatched = s.text);
    // Release the latch on preflight rejection.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !data.generating && dispatched != null) {
        setState(() => dispatched = null);
      }
    });
    if (actions.onSendSceneAction != null) {
      actions.onSendSceneAction!(s.text, s.mode);
    } else {
      actions.onSetComposerMode(s.mode);
      actions.onSubmitGenerate(s.text);
    }
  }

  KeyEventResult _keys(FocusNode node, KeyEvent event) {
    if (host.modal ||
        host.editing.value ||
        event is! KeyDownEvent ||
        dock?.editing == true ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isAltPressed ||
        HardwareKeyboard.instance.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (clean || history != null) {
      if (key == LogicalKeyboardKey.escape ||
          clean && key == LogicalKeyboardKey.keyH ||
          history != null && key == LogicalKeyboardKey.keyL) {
        if (clean) {
          toggleClean();
        } else {
          toggleHistory();
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.keyH) {
      toggleClean();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyL) {
      toggleHistory();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyA && reading && !inPast) {
      toggleAuto();
      return KeyEventResult.handled;
    }
    if (reading &&
        [
          LogicalKeyboardKey.space,
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.arrowRight,
        ].contains(key)) {
      advance();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft && canBack) {
      back();
      return KeyEventResult.handled;
    }
    final n = [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
      LogicalKeyboardKey.digit8,
      LogicalKeyboardKey.digit9,
    ].indexOf(key);
    if (n >= 0 && canRespond && n < options.length) {
      _pick(options[n]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  List<TextAdventureSuggestion> get options => ooc || pending
      ? const []
      : story
            .visibleChoices(prefs.showSuggestions)
            .where(
              (s) =>
                  s.text.trim().isNotEmpty &&
                  (s.mode == TextComposerMode.sayAction ||
                      s.mode == TextComposerMode.doAction),
            )
            .toList();

  @override
  void dispose() {
    generation++;
    tick?.cancel();
    _publishReading(false);
    WidgetsBinding.instance.removeObserver(this);
    focus.dispose();
    handoff.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _screen(context);
}
