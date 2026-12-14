import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/nai_agent/external_session.dart';
import '../../../data/services/game_designer.dart';
import '../../../data/services/writing_studio_service.dart';
import '../../wiring/nai_agent/game_designer_wiring.dart';
import '../writing_studio/writing_studio_provider.dart';

/// External hosts supply their own model. Never launch a delegate or a blind player.
const externalWritingTools = {
  'novel_status',
  'novel_toc',
  'novel_search',
  'novel_read_lines',
  'novel_check',
  'novel_edit_lines',
  'novel_write_file',
  'novel_export',
};
final externalGameTools = GameDesigner.tools
    .where((name) => name != 'game_delegate')
    .toSet();

Future<Map<String, dynamic>> executeExternalProject(
  Ref ref,
  ExternalProject project,
  String name,
  Map<String, dynamic> args,
  NaiAgentCancellation token,
) async {
  if (project.scope == 'game') {
    if (name == 'game_trial' && args['mode'] == 'blind') {
      throw const NaiAgentToolError(
        'disabled',
        'Blind play needs a separate model request',
      );
    }
    return ref
        .read(gameDesignerToolsProvider(project.id))
        .execute(name, args, token);
  }

  final state = ref.read(writingStudioControllerProvider);
  final snap = state.snapshot;
  if (snap == null ||
      snap.project.id != project.id ||
      state.activeProject?.id != project.id ||
      snap.activeWorld != project.world) {
    throw const NaiAgentToolError(
      'target_changed',
      'Reopen the original workspace and book, or copy a new guide',
    );
  }
  final fileWrite = name == 'novel_write_file' || name == 'novel_edit_lines';
  if (name == 'novel_write_file' && args['content'] is! String ||
      name == 'novel_edit_lines' &&
          (args['replacement'] is! String ||
              args['start_line'] is! int ||
              args['end_line'] is! int)) {
    throw const NaiAgentToolError(
      'invalid_args',
      'Provide all required write fields',
    );
  }
  if (!snap.workspaceWide) {
    if (args['world'] != null && args['world'] != project.world) {
      throw const NaiAgentToolError(
        'wrong_book',
        'This task is bound to another book',
      );
    }
    if (fileWrite) {
      final path = WritingStudioService.normalizeRelativePath(
        args['path'] as String,
      );
      if (path.startsWith('正文/') &&
          p.posix.dirname(path) != snap.bodyDirectory) {
        throw const NaiAgentToolError(
          'wrong_book',
          'Choose a chapter in the bound book',
        );
      }
    }
  }
  final result = await ref
      .read(writingStudioControllerProvider.notifier)
      .executeWriterTool(
        project: state.activeProject!,
        world: project.world,
        toolName: name,
        external: true,
        params: args,
        cancellation: token,
        onArchivistReply: (_, _) {},
      );
  return {
    ...naiAgentTextResult(result),
    if (result['blocked_reason'] != null) 'isError': true,
  };
}
