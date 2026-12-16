import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/nai_agent/external_session.dart';
import '../../../data/models/game_project.dart';
import '../../../data/models/work_library.dart';
import '../../../data/services/work_library_service.dart';
import '../../wiring/nai_agent/game_designer_wiring.dart';
import '../studio_navigation.dart';
import '../work_library_provider.dart';
import '../writing_studio/writing_studio_provider.dart';
import 'external_project_tools.dart';

Never _invalid(String message) =>
    throw NaiAgentToolError('invalid_args', message);

String _required(Map<String, dynamic> args, String key) {
  final value = args[key];
  if (value is! String || value.trim().isEmpty) _invalid('Provide $key');
  return value;
}

/// Each operation names its destination, including during a permission prompt.
/// The session itself stays global across CLI reconnects.
ExternalProject workbenchTarget(String name, Map<String, dynamic> args) {
  final id = _required(args, 'project_id');
  args.remove('project_id');
  if (externalGameTools.contains(name)) {
    return (scope: 'game', id: id, world: '');
  }
  final book = args.remove('active_book');
  if (book is! String) {
    _invalid(
      'Pass active_book from studio_workbench, including an empty string for the whole workspace.',
    );
  }
  return (scope: 'writing', id: id, world: book);
}

Map<String, dynamic> _writingSelection(WritingStudioState state) => {
  'project_id': state.activeProject?.id,
  'active_book': state.activeWorld,
  'books': state.snapshot?.worlds ?? const <String>[],
  'busy': state.writerRunning || state.archivistBusy,
};

Map<String, dynamic> _gameInfo(GameProject draft) => {
  'project_id': draft.id,
  'name': draft.title,
  'revision': draft.revision,
  'playable': draft.playable,
};

Future<Map<String, dynamic>> externalWorkbench(
  Ref ref,
  Map<String, dynamic> args,
  NaiAgentCancellation token,
) async {
  late final writer = ref.read(writingStudioControllerProvider.notifier);
  Future<WritingStudioState> writingState() async {
    await writer.ensureLoaded();
    token.check();
    return ref.read(writingStudioControllerProvider);
  }

  final action = args['action'] ?? 'list';
  final navigation = ref.read(studioNavigationProvider);
  late final library = ref.read(workLibraryProvider);
  late final buffer = ref.read(workshopBufferProvider);
  if (action == 'list') {
    switch (args['section'] ?? 'home') {
      case 'home':
        return {
          'page': navigation.current,
          'pages': navigation.pages.keys.toList(),
          'sections': ['writing', 'games', 'library'],
        };
      case 'games':
        return {
          'games': [
            for (final draft in library.drafts())
              {
                ..._gameInfo(draft),
                if (buffer.active?.focus(draft.id) != null) 'active': true,
              },
          ],
        };
      case 'library':
        return {
          'library': [
            for (final type in WorkKind.values)
              for (final work in library.list(type))
                {
                  'kind': type.name,
                  'title': work.title,
                  'edition': work.edition,
                },
          ],
        };
      case 'writing':
        final state = await writingState();
        return {
          'writing': [
            for (final project in state.projects)
              {'project_id': project.id, 'name': project.name},
          ],
          'selection': _writingSelection(state),
        };
      default:
        _invalid('Choose home, writing, games or library.');
    }
  }
  final page = args['page'];
  final kind = args['kind'];
  final id = args['project_id'] == null ? null : _required(args, 'project_id');
  final book = args['active_book'];
  if (book != null && book is! String) _invalid('active_book must be a string');
  final name = action == 'create' ? _required(args, 'name').trim() : '';

  if (action == 'open') {
    if (page is! String || !navigation.pages.containsKey(page)) {
      _invalid('Choose a mounted page from studio_workbench list.');
    }
    if (book != null && (page != 'text.writing' || id == null)) {
      _invalid('Opening a book requires text.writing and project_id.');
    }
    if (id != null && page != 'text.writing' && page != 'text.workshop') {
      _invalid('This page does not accept a project.');
    }
    GameProject? draft;
    if (page == 'text.workshop' && id != null) {
      buffer.flush(id);
      draft = library.findDraft(id);
      if (draft == null) _invalid('Unknown or unreadable game draft.');
    }
    if ((page != 'text.workshop' || draft != null) &&
        buffer.active?.navigate(draft) == false) {
      throw const NaiAgentToolError(
        'busy',
        'Finish the current edit or trial before switching pages.',
      );
    }
    if (draft != null) {
      ref.read(gameProjectIdProvider.notifier).state = draft.id;
    }
    if (id == null || draft != null) {
      navigation.pages[page]!();
      return {'page': page, if (draft != null) ..._gameInfo(draft)};
    }
  } else if (action == 'create') {
    if (kind == 'game') {
      final draft = GameProject.blank(name);
      if (!library.saveDraft(draft)) {
        throw const NaiAgentToolError(
          'conflict',
          'Draft could not be created.',
        );
      }
      buffer.active?.replace(draft);
      return _gameInfo(draft);
    }
    if (kind != 'writing' && kind != 'book') {
      _invalid('Choose writing, book or game.');
    }
    if (kind == 'book' && id == null) {
      _invalid('Provide the active writing project_id.');
    }
    if (RegExp(r'[\\/]|^[. _]+$').hasMatch(name)) {
      _invalid('Use a title, not a path.');
    }
  } else {
    _invalid('Choose list, open or create.');
  }

  final state = await writingState();
  if (!state.loaded || state.writerRunning || state.archivistBusy) {
    throw const NaiAgentToolError(
      'busy',
      'Wait for the writing workspace to be ready.',
    );
  }
  if (action == 'create') {
    if (kind == 'writing') {
      await writer.createProject(name: name);
    } else {
      if (id != state.activeProjectId || state.snapshot?.missingRoot != false) {
        throw const NaiAgentToolError(
          'target_changed',
          'Open the writing workspace first.',
        );
      }
      if (await writer.createFreeBook(name) == null) {
        throw const NaiAgentToolError(
          'conflict',
          'Book could not be created. Re-read the current selection.',
        );
      }
    }
  } else {
    final project = state.projects.where((p) => p.id == id).firstOrNull;
    if (project == null) _invalid('Unknown writing project.');
    if (book is String && book.isNotEmpty) {
      final books = await ref
          .read(writingStudioServiceProvider)
          .listWorlds(project);
      token.check();
      if (!books.contains(book)) _invalid('Unknown book.');
    }
    await writer.selectProject(project.id);
    token.check();
    final selected = ref.read(writingStudioControllerProvider);
    if (selected.activeProjectId != id) {
      throw const NaiAgentToolError(
        'target_changed',
        'The active writing workspace changed.',
      );
    }
    if (book is String) await writer.selectWorld(book);
    token.check();
    navigation.pages[page]!();
  }
  return {
    if (action == 'open') 'page': page,
    ..._writingSelection(ref.read(writingStudioControllerProvider)),
  };
}
