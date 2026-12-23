part of 'text_studio_models.dart';

/// A bookmark is presentation state, never a worldline checkpoint. Its content
/// signature prevents an old offset from landing in a rewritten branch.
@immutable
class StagePlace {
  const StagePlace({
    this.enabled = true,
    this.block = '',
    this.branch = 0,
    this.signature = '',
    this.reply = '',
    this.offset = 0,
    this.revealed = 0,
    this.player = false,
    this.world = '',
  });
  final bool enabled, player;
  final String block, signature, world;

  // A player line can be resumed only with the very same committed answer.
  // Retrying the answer may reuse the input id, even on a different route.
  final String reply;
  final int branch, offset, revealed;

  StagePlace settings({bool? enabled, String? world}) => StagePlace(
    enabled: enabled ?? this.enabled,
    world: world ?? this.world,
    block: block,
    branch: branch,
    signature: signature,
    reply: reply,
    offset: offset,
    revealed: revealed,
    player: player,
  );

  bool matches(TextStoryBlock b) =>
      block == b.id && branch == b.branchIndex && signature == stamp(b);
  static String stamp(TextStoryBlock b) =>
      sha256.convert(utf8.encode(b.activeText)).toString();

  static String replyKey(TextStoryBlock b) =>
      '${TextWorldline.key(b)}:${stamp(b)}';

  /// Returns the bookmarked block, including an input immediately preceding
  /// the latest answer. Stale marks cannot select older turns or branches.
  int? resolve(TextStory story, int latest) {
    if (latest < 0) return null;
    final tail = story.blocks[latest];
    if (reply.isEmpty) return matches(tail) ? latest : null;
    if (player ||
        latest == 0 ||
        tail.source != TextBlockSource.ai ||
        reply != replyKey(tail)) {
      return null;
    }
    final input = story.blocks[latest - 1];
    return input.source.isUserMessage && !input.source.isOoc && matches(input)
        ? latest - 1
        : null;
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'block': block,
    'branch': branch,
    'signature': signature,
    if (reply.isNotEmpty) 'reply': reply,
    'offset': offset,
    'revealed': revealed,
    'player': player,
    if (world.isNotEmpty) 'world': world,
  };
  factory StagePlace.read(Map raw) {
    int count(String key) =>
        raw[key] is int && (raw[key] as int) >= 0 ? raw[key] as int : 0;
    String text(String key) => raw[key] is String ? raw[key] as String : '';
    return StagePlace(
      enabled: raw['enabled'] == true,
      block: text('block'),
      branch: count('branch'),
      signature: text('signature'),
      reply: text('reply'),
      offset: count('offset'),
      revealed: count('revealed'),
      player: raw['player'] == true,
      world: text('world'),
    );
  }
}

extension StagePreferences on TextReadingPrefs {
  StagePlace place(String id) =>
      stagePlaces[id] ?? const StagePlace(enabled: false);
  bool plays(TextStory? story) =>
      story != null &&
      story.isThirdPartyEngine &&
      story.mode == TextStoryMode.adventure &&
      place(story.id).enabled;

  TextReadingPrefs withPlace(String id, StagePlace value) =>
      copyWith(stagePlaces: Map.unmodifiable({...stagePlaces, id: value}));
  TextReadingPrefs newSession(TextStory story) {
    if (!stageForNew ||
        !story.isThirdPartyEngine ||
        story.mode != TextStoryMode.adventure) {
      return this;
    }
    return withPlace(story.id, const StagePlace());
  }
}

class StageLine {
  StageLine(this.name, this.start, this.ops, this.length);
  final String name;
  final int start, length;
  final List<TextStageInlineOp> ops;
  int get end => start + length;

  Duration autoDelay({required bool instant}) {
    final pauses = RegExp(r'[，、。！？…,.!?]').allMatches(text).length;
    final characters = text.characters.length;
    final ms = 900 + characters * (instant ? 99 : 43) + pauses * 135;
    return Duration(milliseconds: ms.clamp(1150, 9000));
  }

  String visibleText(int shown) =>
      String.fromCharCodes(text.runes.take(shown.clamp(0, length)));
  String get text => ops.whereType<TextStageTextOp>().map((e) => e.text).join();
  late final document = TextStageDocument(
    blocks: [TextStageProseBlock(rawText: text, ops: ops)],
    totalVisibleRunes: length,
    hasStageMarkup: true,
    hasAudioMarkup: ops.any((e) => e is TextStageAudioOp),
    hasVisualMarkup: ops.any((e) => e is TextStageVisualOp),
    hasUnclosedTail: false,
  );
}

/// Split the parsed score, not the markup. A cue between two speeches belongs
/// to the following speech, even when both share the same visible offset.
class StageScore {
  StageScore(
    this.source, {
    bool streaming = false,
    int columns = 52,
    int rows = 2,
    String playerName = '',
  }) {
    // Player text is literal. A pasted <cue/> or <bgm/> must never act as a
    // direction, on the live stage or when opening the history.
    final personal = source.source.isUserMessage;
    final text = source.activeText;
    final say = source.source == TextBlockSource.sayAction;
    final raw =
        say &&
            text.trim().isNotEmpty &&
            !RegExp(r'^[「『“"]|[」』”"]$').hasMatch(text.trim())
        ? '「$text」'
        : text;
    final blocks = personal
        ? <TextStageBlock>[
            TextStageProseBlock(
              rawText: raw,
              ops: [TextStageTextOp(text: raw)],
            ),
          ]
        : TextNarrativeStageParser.parse(raw, streaming: streaming).blocks;
    var offset = 0, length = 0, units = 0;
    var speaker = '';
    var ops = <TextStageInlineOp>[];
    void finish() {
      if (length == 0) return;
      lines.add(StageLine(speaker, offset, ops, length));
      offset += length;
      length = units = 0;
      ops = [];
    }

    final stop = RegExp(r'[。！？!?…]');
    final closing = RegExp(r'[」』”’）】。？！!?…]');
    for (final block in blocks) {
      finish();
      speaker = personal
          ? playerName
          : block is TextStageSayBlock
          ? block.name
          : '';
      bool pending = false;
      var quoteDepth = 0;
      var terminal = false;
      var afterQuote = false;
      for (final op in block.ops) {
        if (op is! TextStageTextOp) {
          if (pending) {
            finish();
            pending = false;
          }
          ops.add(op);
          continue;
        }
        var buffer = StringBuffer();
        void flush() {
          if (buffer.isEmpty) return;
          ops.add(
            TextStageTextOp(
              text: buffer.toString(),
              style: op.style,
              pace: op.pace,
              visualOpIndex: op.visualOpIndex,
            ),
          );
          buffer = StringBuffer();
        }

        for (final char in op.text.characters) {
          final newline = char.contains('\n') || char.contains('\r');
          final cost =
              ((char.runes.first < 256 ? 1 : 2) * (op.style.size?.scale ?? 1))
                  .ceil();
          final opens = '「『“‘'.contains(char);
          if (newline ||
              ((pending ||
                      (afterQuote && opens) ||
                      units + cost > columns * 2 * rows) &&
                  !closing.hasMatch(char))) {
            flush();
            finish();
            pending = false;
          }
          if (newline) {
            quoteDepth = 0;
            terminal = afterQuote = false;
            continue;
          }
          if (length == 0 && char.trim().isEmpty) continue;
          buffer.write(char);
          units += cost;
          length += char.runes.length;
          // A closing quote alone can be part of a name or an inscription.
          // Keep terminal punctuation through nested closers and style runs.
          if (opens) quoteDepth++;
          if (quoteDepth > 0 && '」』”’'.contains(char)) quoteDepth--;
          afterQuote = quoteDepth == 0 && '」』”’'.contains(char);
          terminal = stop.hasMatch(char) || terminal && closing.hasMatch(char);
          pending = quoteDepth == 0 && terminal;
        }
        flush();
      }
      finish();
    }
    if (!streaming && ops.isNotEmpty && lines.isNotEmpty) {
      lines.last.ops.addAll(ops);
    }
    if (streaming && !personal && lines.isNotEmpty) {
      final tail = blocks.last;
      if (tail is! TextStageSayBlock || !tail.isClosed) lines.removeLast();
    }
  }

  final TextStoryBlock source;
  final lines = <StageLine>[];
  late final String signature = StagePlace.stamp(source);
  int locate(int offset) {
    final at = lines.indexWhere((l) => l.end > offset);
    return at < 0 ? lines.length - 1 : at;
  }

  static int latest(
    TextStory story, {
    int? before,
    bool includePlayer = false,
  }) {
    for (int i = (before ?? story.blocks.length) - 1; i >= 0; i--) {
      final block = story.blocks[i];
      if (!block.source.isOoc &&
          (includePlayer || !block.source.isUserMessage) &&
          block.activeText.trim().isNotEmpty) {
        return i;
      }
    }
    return -1;
  }

  Iterable<TextStageInlineOp> through(int line, int runes) sync* {
    for (var i = 0; i <= line && i < lines.length; i++) {
      var n = 0;
      for (final op in lines[i].ops) {
        if (i == line && n > runes) break;
        if (op is TextStageTextOp) {
          n += op.runeLength;
        } else {
          yield op;
        }
      }
    }
  }
}

class StageFrame {
  StageFrame(this.visual, List<TextSoundAmbLayer> layers, this.bgm)
    : amb = [...layers];
  TextStageVisualSnapshot visual;
  final List<TextSoundAmbLayer> amb;
  TextSoundBgmState? bgm;
  factory StageFrame.before(
    TextStory story,
    int index,
    List<TextStageEntity> entities,
    List<TextStageBackdropAsset> backdrops, {
    String? initialBg,
  }) {
    final frame = StageFrame(
      TextStageVisualSnapshot(bgId: initialBg ?? ''),
      const [],
      null,
    );
    int first = index;
    while (first > 0) {
      final prev = story.blocks[--first];
      if (prev.stageVisualSnapshotAfter != null &&
          prev.soundscapeSnapshotAfter != null &&
          (prev.bgmSnapshotAfter != null || prev.bgmCleared)) {
        break;
      }
    }
    for (var i = first; i < index; i++) {
      final b = story.blocks[i];
      if (b.source.isOoc || b.source.isUserMessage) continue;
      if (b.stageVisualSnapshotAfter == null ||
          b.soundscapeSnapshotAfter == null ||
          b.bgmSnapshotAfter == null && !b.bgmCleared) {
        for (final block in TextNarrativeStageParser.parse(
          b.activeText,
        ).blocks) {
          for (final op in block.ops) {
            frame.apply(op, entities, backdrops);
          }
        }
      }
      frame.visual = b.stageVisualSnapshotAfter ?? frame.visual;
      if (b.soundscapeSnapshotAfter != null) {
        frame.amb
          ..clear()
          ..addAll(b.soundscapeSnapshotAfter!);
      }
      if (b.bgmCleared || b.bgmSnapshotAfter != null) {
        frame.bgm = b.bgmSnapshotAfter;
      }
    }
    frame.visual = frame.visual.withoutTransientFx().pruneMissingAssets(
      entities: entities,
      backdrops: backdrops,
    );
    return frame;
  }

  void apply(
    TextStageInlineOp op,
    List<TextStageEntity> entities,
    List<TextStageBackdropAsset> backdrops, {
    int seq = 0,
  }) {
    if (op is TextStageVisualOp) {
      final next = TextNarrativeStageParser.applyVisualOp(
        visual,
        op,
        entities: entities,
        backdrops: backdrops,
        fxSeq: seq,
      );
      visual = seq == 0 ? next.withoutTransientFx() : next;
    } else if (op is TextStageBgmOp) {
      bgm = op.isStop
          ? null
          : TextSoundBgmState(id: op.id, vol: op.vol, fadeMs: op.fadeMs);
    } else if (op is TextStageAmbOp) {
      if (op.isStopAll) {
        amb.clear();
        return;
      }
      final at = amb.indexWhere((l) => l.id == op.id);
      if (op.off) {
        if (at >= 0) amb.removeAt(at);
        return;
      }
      final layer = TextSoundAmbLayer(
        id: op.id,
        vol: op.vol,
        fadeMs: op.fadeMs,
        filter: op.filter,
        pan: op.pan,
        pitch: op.pitch,
      );
      if (at >= 0) {
        amb[at] = layer;
      } else {
        if (amb.length >= 6) amb.removeAt(0);
        amb.add(layer);
      }
    }
  }
}
