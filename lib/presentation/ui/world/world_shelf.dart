import 'package:flutter/widgets.dart';

import '../../../data/models/game_project.dart';
import '../../../data/models/text_studio/text_studio_models.dart';

typedef ShelfClip = ({String source, bool asset, String name, GameTrack track});

/// Both the project and shared editor use the same shelf. Selection and
/// revision checks use the latest data, not a copy held by the page.
class WorldShelf {
  const WorldShelf({
    required this.groups,
    required this.rows,
    required this.people,
    required this.recent,
    required this.record,
    required this.portrait,
    required this.loadPortrait,
    required this.image,
    required this.attach,
    required this.open,
    required this.importFile,
    required this.exportFile,
    required this.create,
    required this.projects,
    required this.assignSound,
    required this.assignBackdrop,
    required this.link,
    required this.loose,
    required this.reassign,
    required this.savePersona,
  });
  final List<TextLorebookGroup> Function() groups;
  final List<TextLorebookEntry> Function(String id) rows;
  final List<TextPersona> Function() people;
  final TextStory? Function() recent;
  final TextLorebookGroup Function(
    String name,
    GameWorld book, {
    String? original,
  })
  record;
  final ImageProvider? Function(TextPersona) portrait;
  final Future<String?> Function(TextPersona) loadPortrait;
  final ImageProvider Function(String id) image;
  final Future<String?> Function() attach;
  final void Function({String? book, bool cast}) open;
  final Future<GameWorld?> Function() importFile;
  final Future<bool> Function(String name, GameWorld book) exportFile;
  final void Function(TextLorebookGroup group) create;
  final List<GameProject> Function() projects;
  final Future<bool> Function(
    GameProject project,
    GameScene scene,
    ShelfClip clip,
  )
  assignSound;
  final Future<bool> Function(GameProject, GameScene, String) assignBackdrop;
  final bool Function(String project, TextLorebookGroup group) link;
  final ValueChanged<GameWorld> loose;
  final void Function(Iterable<String> ids, String? destination) reassign;
  final String Function(TextLorebookEntry entry) savePersona;

  GameWorld read(TextLorebookGroup group) => GameWorld(
    categories: group.lorebookCategories,
    icons: group.lorebookCategoryIcons,
    entries: rows(group.id).map((e) => e.copyWith(clearGroupId: true)),
  );

  void append(TextLorebookGroup group, Iterable<TextLorebookEntry> entries) {
    final current = read(group);
    for (final item in entries) {
      current.localCopy(item.copyWith(clearGroupId: true));
    }
    record(group.name, current, original: group.id);
  }
}
