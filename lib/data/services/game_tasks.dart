import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/nai_agent/agent_tool.dart';
import '../models/game_project.dart';

typedef GameTaskResult = ({String text, int tokens});
typedef GameTaskRunner =
    Future<GameTaskResult> Function(
      GameTaskModel model,
      String system,
      String question,
      NaiAgentCancellation stop,
    );

/// A grant never follows a project file to a new owner. The parent can only
/// spend it on the selected model. A child cannot schedule more requests.
class GameTasks {
  GameTasks(this.run);
  final GameTaskRunner run;
  final meter = ValueNotifier<GameMeter>((
    grant: null,
    remaining: 0,
    active: 0,
    sent: 0,
    failed: 0,
    tokens: 0,
  ));
  NaiAgentCancellation? _batch;

  void authorize(GameGrant? grant) {
    if (grant != null && _batch != null) return;
    if (grant != null &&
        (grant.parallel < 1 || grant.parallel > grant.requests)) {
      throw ArgumentError('Invalid allowance');
    }
    if (grant == null) _batch?.cancel();
    final m = meter.value;
    meter.value = (
      grant: grant,
      remaining: grant?.requests ?? 0,
      active: m.active,
      sent: m.sent,
      failed: m.failed,
      tokens: m.tokens,
    );
  }

  void _count({int start = 0, int end = 0, int tokens = 0, int failed = 0}) {
    final m = meter.value;
    meter.value = (
      grant: m.grant,
      remaining: m.remaining - start,
      active: m.active + start - end,
      sent: m.sent + start,
      failed: m.failed + failed,
      tokens: m.tokens + tokens,
    );
  }

  Future<List<String>> request(
    String system,
    List<ProgramState> assignments,
    NaiAgentCancellation parent,
  ) async {
    parent.check();
    final m = meter.value, grant = m.grant;
    if (grant == null ||
        assignments.length > m.remaining ||
        assignments.isEmpty) {
      throw const NaiAgentToolError(
        'budget',
        'No additional requests approved. Complete the task yourself.',
      );
    }
    if (_batch != null) {
      throw const NaiAgentToolError(
        'busy',
        'Wait for the previous assignments.',
      );
    }
    final stop = _batch = NaiAgentCancellation();
    parent.whenCancelled.then((_) => stop.cancel());
    Future<String> invoke(ProgramState assignment) async {
      stop.check();
      _count(start: 1);
      GameTaskResult? result;
      try {
        result = await run(grant.model, system, jsonEncode(assignment), stop);
        stop.check();
        return result.text;
      } finally {
        _count(
          end: 1,
          tokens: result?.tokens ?? 0,
          failed: result == null ? 1 : 0,
        );
      }
    }

    try {
      final answers = <String>[];
      for (
        var offset = 0;
        offset < assignments.length;
        offset += grant.parallel
      ) {
        final group = assignments.skip(offset).take(grant.parallel);
        answers.addAll(await Future.wait(group.map(invoke)));
      }
      return answers;
    } finally {
      _batch = null;
    }
  }
}
