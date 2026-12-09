/**
 * Breakpoint-exact resume helpers for Pi AgentSession runs.
 *
 * When a multi-step agent run fails mid-flight (network drop, 429/502, quota,
 * abort, or host crash), Pi has already persisted every completed user,
 * assistant(toolUse), toolResult, and compaction entry on the active branch.
 * Resuming trims ONLY the trailing errored/aborted/incomplete attempt while
 * preserving all completed thinking, tool calls, tool results, and KV prefix.
 */

export function findResumePlan(branch) {
  if (!Array.isArray(branch) || branch.length === 0) {
    return { canResume: false, reason: 'empty_branch' };
  }

  let lastUserIdx = -1;
  for (let i = branch.length - 1; i >= 0; i--) {
    if (branch[i]?.type === 'message' && branch[i].message?.role === 'user') {
      lastUserIdx = i;
      break;
    }
  }
  if (lastUserIdx < 0) {
    return { canResume: false, reason: 'no_user_turn' };
  }

  let lastSafeIdx = lastUserIdx;
  let needsBranch = false;
  let pendingToolIds = null;

  for (let i = lastUserIdx + 1; i < branch.length; i++) {
    const entry = branch[i];
    if (!entry) continue;

    if (entry.type === 'compaction') {
      lastSafeIdx = i;
      pendingToolIds = null;
      needsBranch = false;
      continue;
    }

    if (entry.type !== 'message') {
      continue;
    }

    const msg = entry.message;
    if (!msg) continue;

    if (msg.role === 'assistant') {
      if (msg.stopReason === 'error' || msg.stopReason === 'aborted') {
        needsBranch = true;
        pendingToolIds = null;
        continue;
      }
      const toolIds = Array.isArray(msg.content)
        ? msg.content
            .filter(part => part?.type === 'toolCall' && typeof part.id === 'string' && part.id.length > 0)
            .map(part => part.id)
        : [];
      if (toolIds.length > 0) {
        // An assistant turn declaring tool calls is only a valid checkpoint
        // once every declared toolCall has a matching persisted toolResult.
        pendingToolIds = new Set(toolIds);
        needsBranch = true;
      } else {
        lastSafeIdx = i;
        pendingToolIds = null;
        needsBranch = false;
      }
      continue;
    }

    if (msg.role === 'toolResult') {
      if (pendingToolIds && pendingToolIds.has(msg.toolCallId)) {
        pendingToolIds.delete(msg.toolCallId);
        if (pendingToolIds.size === 0) {
          lastSafeIdx = i;
          pendingToolIds = null;
          needsBranch = false;
        }
      } else {
        needsBranch = true;
      }
      continue;
    }

    if (msg.role === 'system') {
      continue;
    }

    if (!pendingToolIds) {
      lastSafeIdx = i;
      needsBranch = false;
    }
  }

  const safeEntry = branch[lastSafeIdx];
  if (safeEntry.type === 'message' && safeEntry.message?.role === 'assistant') {
    return { canResume: false, reason: 'already_complete' };
  }

  const hasTrailingUnhealthy =
    needsBranch ||
    branch.slice(lastSafeIdx + 1).some(e => e?.type === 'message' || e?.type === 'context_edit');

  return {
    canResume: true,
    targetEntryId: safeEntry.id,
    needsBranch: hasTrailingUnhealthy,
  };
}

/**
 * Continue an idle Pi AgentSession from its current finalized leaf (which MUST
 * be a user/toolResult/compaction continuation point, never an assistant reply)
 * while honoring the exact same run lifecycle, post-run retry/compaction loop,
 * abort semantics, and settlement events as AgentSession._startRun().
 */
export async function continueSessionRun(session) {
  session._isAgentRunActive = true;
  session._agentRunAbortRequested = false;
  session._flushPendingBashMessages();
  session._flushPendingCustomMessages();
  session._failedResponse = undefined;
  session._recordSelection();
  session._pendingToolNames.clear();
  if (typeof session._applyToolLoadout === 'function' && typeof session.getActiveToolNames === 'function') {
    session._applyToolLoadout(session.getActiveToolNames());
  }
  try {
    await session.agent.continue();
    while (!session._agentRunAbortRequested) {
      if (await session._handlePostAgentRun()) {
        if (session._agentRunAbortRequested) break;
        await session.agent.continue();
        continue;
      }
      if (session._agentRunAbortRequested || !(await session._runBeforeSettleBoundary())) {
        break;
      }
      if (session._agentRunAbortRequested) break;
      await session.agent.continue();
    }
  } finally {
    if (session._agentRunAbortRequested) session._finishCancelledRetry();
    session._failedResponse = undefined;
    session._runSystemPromptOptions = undefined;
    session._flushPendingBashMessages();
    session._flushPendingCustomMessages();
    await session._emitAgentSettled();
  }
}
