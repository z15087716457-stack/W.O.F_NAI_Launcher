part of 'game_project.dart';

typedef ProgramState = Map<String, dynamic>;
typedef ProgramChange = ({String label, ProgramState state});

/// A project owns both scripts. Only settings, initial state and the player
/// cross the edition boundary. A designer file never contains local ids.
class GameProgram {
  GameProgram._(
    this.editors,
    this.player,
    this.settings,
    this.initial, [
    this.initialView = const {},
  ]);
  final ProgramState initialView;
  GameProgram resume(ProgramState state, ProgramState view) =>
      GameProgram._(const [], player, settings, state, view);

  final List<GameEditor> editors;
  final String player;
  String get author => editors.firstOrNull?.code ?? '';
  ProgramState settings;
  final ProgramState initial;

  static final _reference = RegExp(r'^art:([a-f0-9]{64})$');

  /// References travel with the project. Pixels stay outside model inputs,
  /// action records and snapshots.
  static Iterable<String> pictures(Object? value) sync* {
    if (value is String) {
      final match = _reference.firstMatch(value);
      if (match != null) yield match[1]!;
    } else if (value is Map) {
      yield* pictures(value.values);
    } else if (value is Iterable) {
      for (final entry in value) {
        yield* pictures(entry);
      }
    }
  }

  static String _script(dynamic value) {
    if (value is List && value.every((s) => s is String)) {
      value = value.join('\n');
    }
    if (value is String && value.trim().isNotEmpty) return value;
    throw const FormatException('Missing page script');
  }

  factory GameProgram._read(dynamic data, {required bool draft}) {
    if (data case {
      'settings': final ProgramState settings,
      'initial': final ProgramState initial,
      'player': final player,
    }) {
      final editors = <GameEditor>[];
      if (draft) {
        if (data['author'] != null) {
          editors.add(GameEditor('main', '', _script(data['author'])));
        }
        if (data['editors'] case final pages?) {
          if (pages is! List || editors.isNotEmpty) {
            throw const FormatException('Use either author or editors');
          }
          for (final page in pages) {
            if (page
                case {
                  'id': final String id,
                  'title': final String title,
                  'code': final code,
                }
                when id.trim().isNotEmpty &&
                    !editors.any((e) => e.id == id) &&
                    (page['icon'] == null || page['icon'] is String) &&
                    (page['badge'] == null || page['badge'] is String) &&
                    (page['hidden'] == null || page['hidden'] is bool)) {
              editors.add(
                GameEditor(
                  id,
                  title,
                  _script(code),
                  icon: page['icon'] ?? 'file',
                  badge: page['badge'] ?? '',
                  hidden: page['hidden'] ?? false,
                ),
              );
            } else {
              throw const FormatException('Invalid or duplicate editor');
            }
          }
        }
      }
      return GameProgram._(editors, _script(player), settings, initial);
    }
    throw const FormatException('Invalid pages');
  }

  static GameProject fromSource(String source) {
    final data = jsonDecode(source);
    if (data case {
      'format': 'wof-game/1',
      'title': final String title,
      'description': final String description,
    } when title.trim().isNotEmpty) {
      return GameProject.blank(title.trim())
        ..description = description
        ..direction = data['direction'] == null
            ? null
            : GameDirection.fromJson(data['direction'])
        ..program = GameProgram._read(data, draft: true);
    }
    throw const FormatException('Invalid game file');
  }

  ProgramState _encode(bool draft) => {
    'settings': settings,
    'initial': initial,
    if (draft && editors.isNotEmpty)
      'editors': [for (final editor in editors) editor.toJson()],
    'player': player.split('\n'),
  };

  static String source(GameProject project) =>
      const JsonEncoder.withIndent('  ').convert({
        'format': 'wof-game/1',
        'title': project.title,
        'description': project.description,
        if (project.direction != null) 'direction': project.direction,
        ...project.program!._encode(true),
      });
}
