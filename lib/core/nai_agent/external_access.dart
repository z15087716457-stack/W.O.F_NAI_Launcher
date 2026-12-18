import 'dart:io';
import 'package:path/path.dart' as p;
import 'agent_tool.dart';
import 'tool_catalog.dart';

enum ExternalToolAccess { read, edit, confirmation, danger }

/// Same business-tool policy as the internal Pi permissions extension.
ExternalToolAccess externalToolAccess(
  String requested,
  Map<String, dynamic> args,
) {
  final name = canonicalStudioTool(requested, args['action']);
  if (name == 'studio_workbench') {
    return (args['action'] ?? 'list') == 'list'
        ? ExternalToolAccess.read
        : ExternalToolAccess.edit;
  }
  if (name == 'game_undo') return ExternalToolAccess.danger;
  if (name == 'game_trial' &&
          const {null, 'dry', 'read'}.contains(args['mode']) ||
      name == 'novel_check' && args['fix'] != true) {
    return ExternalToolAccess.read;
  }
  const reads = {
    'novel_status',
    'novel_toc',
    'novel_read_lines',
    'novel_search',
    'game_read',
    'game_check',
    'studio_context',
    'studio_search',
    'image_read',
    'wiki_query',
    'tag_query',
    'tag_related',
    'block_query',
    'settings_read',
    'generation_prepare',
    'gallery_query',
    'generation_cancel',
    'ask_user',
  };
  const actions = {
    'prompt_set': {'read'},
    'snapshot': {'list', 'read'},
    'reference_manage': {'list'},
    'reference_library': {'query', 'read', 'categories'},
    'online_gallery': {'current', 'search', 'detail'},
    'gallery_manage': {'read', 'trash'},
    'image_tool': {'status', 'cancel'},
    'image_generate': {'prepare', 'status', 'cancel'},
    'gallery_collections': {'collections', 'collection_members'},
    'gallery_files': {'folders'},
    'image_local': {'list', 'status', 'cancel'},
    'image_cloud': {'prepare', 'status', 'cancel'},
  };
  final action =
      args['action'] ??
      const {'reference_manage': 'list', 'reference_library': 'query'}[name];
  if (reads.contains(name) || (actions[name]?.contains(action) ?? false)) {
    return ExternalToolAccess.read;
  }
  if (name == 'generation_run' ||
      const {'image_generate', 'image_tool', 'image_cloud'}.contains(name) &&
          action == 'run') {
    return ExternalToolAccess.confirmation;
  }
  if (action is String &&
      RegExp(
        r'(?:^|_)(?:delete|delete_empty|move|move_file|remove)(?:$|_)',
      ).hasMatch(action)) {
    return ExternalToolAccess.danger;
  }
  return ExternalToolAccess.edit;
}

/// Skill references may be read, but the skill endpoint is not a file tool.
Future<String> readExternalSkill(String directory, String relative) async {
  if (p.isAbsolute(relative) || relative.isEmpty) {
    throw const NaiAgentToolError('invalid_path', 'Use a skill-relative path');
  }
  final root = await Directory(directory).resolveSymbolicLinks();
  final target = await File(p.join(root, relative)).resolveSymbolicLinks();
  if (!p.isWithin(root, target)) {
    throw const NaiAgentToolError(
      'invalid_path',
      'Path leaves the enabled skill',
    );
  }
  return File(target).readAsString();
}
