import 'dart:io';

import '../../../core/nai_agent/agent_tool.dart';
import '../../../data/services/writing_studio_service.dart';

const writingToolInstruction = '通过 CodeMode 调用工具。可一次组合检索、查阅与整理，只返回任务所需的结果。';

/// Pi 需要 content 与 details。校验发现问题也是一次成功的检查，
/// 只有请求本身被拒或执行失败才报告工具错误。
Future<Map<String, dynamic>> writingToolResult(
  Future<Map<String, dynamic>> task,
) async {
  try {
    final result = await task;
    if (result case {'ok': false, 'message': final String message}) {
      throw NaiAgentToolError(
        result['blocked_reason'] as String? ?? 'invalid_args',
        message,
      );
    }
    return naiAgentTextResult(result);
  } on WritingPathDenied catch (e) {
    throw NaiAgentToolError('path_denied', e.message);
  } on WritingWriteConflict catch (e) {
    throw NaiAgentToolError('file_conflict', e.message);
  } on ArgumentError {
    throw const NaiAgentToolError(
      'invalid_args',
      'Invalid writing tool arguments.',
    );
  } on PathNotFoundException {
    throw const NaiAgentToolError(
      'file_not_found',
      'File not found in this writing project.',
    );
  } on FileSystemException {
    throw const NaiAgentToolError(
      'file_error',
      'Could not access the requested writing file.',
    );
  }
}
