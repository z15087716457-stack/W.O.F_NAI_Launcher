import 'dart:typed_data';

import '../game_workshop/program_surface.dart';
import 'game_transfer.dart' show GameDelivery;
import '../game_workshop/game_sounds.dart';

import 'package:flutter/painting.dart';

import '../../../data/models/orbit_style.dart';
import '../../../data/models/text_studio/text_studio_models.dart'
    show TextStory;
import '../../../data/models/work_library.dart';
import '../../../data/models/game_project.dart';

typedef HostedGame = ({
  String description,
  bool requiresHost,
  bool enabled,
  bool director,
  String? model,
  List<LibrarySave> sessions,
});

/// Only operations available to the reader. No direct access to manuscript files.
class LibraryActions {
  const LibraryActions({
    required this.load,
    required this.jacket,
    required this.banner,
    required this.overlay,
    required this.artwork,
    required this.changeArt,
    this.commission,
    this.sounds,
    required this.favorite,
    required this.listed,
    required this.group,
    required this.imprint,
    required this.getOption,
    required this.setOption,
    required this.openBook,
    required this.plays,
    required this.start,
    required this.resume,
    required this.story,
    required this.inspectStory,
    required this.visit,
    this.orbit,
    required this.advance,
    required this.adjustPanel,
    required this.advanceProgram,
    required this.surface,
    required this.annotate,
    required this.chapterText,
    required this.remember,
    required this.bookmark,
    this.onCollection,
    required this.onSource,
    required this.onPlay,
    required this.hosted,
    required this.openHost,
    required this.onArchives,
    required this.importGame,
    required this.importStory,
    required this.onCreate,
  });

  final HostedGame Function(LibraryWork) hosted;
  final Future<GameDelivery?> Function() importGame;
  final VoidCallback importStory;
  final Future<void> Function(LibraryWork, String?, bool) openHost;
  final OrbitActions? orbit;
  final ProgramSurface surface;
  final GameSession Function(GameSession, int, ProgramChange) advanceProgram;
  final List<LibraryWork> Function() load;
  final GameSounds? sounds;
  final JacketArt Function(String) jacket;
  final Future<void> Function(String)? commission;
  final Uint8List? Function(String) banner;
  final ImageProvider Function(String) artwork;
  final Future<void> Function(String id, LibraryArt slot, bool reset) changeArt;
  final void Function(String id, bool value) favorite, listed, overlay;
  final void Function(String id, String name) group;
  final void Function(String, WorkImprint) imprint;
  final int? Function(String name) getOption;
  final void Function(String name, int value) setOption;
  final List<LibrarySave> Function(String work) plays;
  final GameSession Function(LibraryWork work) start;
  final GameSession Function(String id) resume;
  final TextStory? Function(String id) story;
  final void Function(LibraryWork work, TextStory story, bool album)
  inspectStory;
  final void Function(GameSession session) visit;
  final AdvanceChoice advance;
  final GameSession Function(GameSession, int, PanelValue) adjustPanel;
  final GameSession Function(String run, int visit, String text, {bool route})
  annotate;
  final ReadingEdition Function(LibraryWork) openBook;
  final String Function(LibraryWork, String) chapterText;
  final void Function(LibraryWork, ReadingPlace) remember;
  final void Function(LibraryWork, String, double?) bookmark;
  final void Function(LibraryWork)? onCollection;
  final void Function(LibraryWork) onSource, onPlay;
  final void Function() onArchives, onCreate;
}
