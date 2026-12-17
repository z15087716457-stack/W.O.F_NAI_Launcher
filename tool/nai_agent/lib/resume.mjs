import { retryDelayMs } from '@earendil-works/pi-ai/utils/retry';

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

// Pi 1.9 reports transport errors on the assistant message. Do not extend
// retries for an HTTP response, a partial stream, or a generic connection reset.
export function failedBeforeConnect(message) {
  if (message?.stopReason !== 'error' || message.content?.length !== 0) return false;
  const detail = message.errorMessage ?? '';
  if (!/^(?:Request timed out|Connection error|fetch failed)\b/i.test(detail)) return false;
  return /\bUND_ERR_CONNECT_TIMEOUT\b|before secure TLS connection was established\b|\bconnect (?:ETIMEDOUT|ECONNREFUSED)\b|\bgetaddrinfo EAI_AGAIN\b/i.test(detail);
}

// Pi still decides whether to retry, omits failed messages and counts attempts.
// Its sleep can only be aborted (ending the run). For connection failures only,
// move that one wait ahead of the request permit so "retry now" can release it.
export function bindConnectionRecovery(session, { connectionRetries, onWaitEnd } = {}) {
  const settings = session.settingsManager;
  const base = settings.getRetrySettings();
  if (!base.enabled || !base.maxRetries) return;
  const fallback = base.maxRetries === 1 ? 5 : base.maxRetries;
  const limit = Math.max(0, Math.min(5, Number.isInteger(connectionRetries) ? connectionRetries : fallback));
  let consecutive = true, overridden = false, sequence = 0, pending;
  function override(value) {
    if (overridden === value) return;
    overridden = value;
    settings.applyOverrides({ retry: value
      ? { maxRetries: limit, baseDelayMs: 0 }
      : { maxRetries: base.maxRetries, baseDelayMs: base.baseDelayMs } });
  }
  function release(id) {
    if (!pending || id !== pending.id) return false;
    const wait = pending;
    pending = undefined;
    clearTimeout(wait.timer);
    wait.resolve();
    onWaitEnd?.(id);
    return true;
  }
  session.subscribe(event => {
    if (event.type === 'message_end' && event.message.role === 'assistant') {
      if (event.message.stopReason === 'error') {
        consecutive = consecutive && failedBeforeConnect(event.message);
        override(consecutive);
        return;
      }
    } else if (event.type === 'auto_retry_start' && overridden) {
      override(false);
      const delayMs = retryDelayMs({ baseDelayMs: 1000, maxAgentDelayMs: 8000 }, event.attempt);
      const id = ++sequence;
      const { promise, resolve } = Promise.withResolvers();
      pending = { id, delayMs, promise, resolve, timer: setTimeout(release, delayMs, id) };
      return;
    } else if (event.type !== 'agent_settled' && event.type !== 'auto_retry_end') {
      return;
    }
    if (pending) release(pending.id);
    override(false);
    consecutive = true;
  });
  return {
    get wait() { return pending && { retryId: pending.id, delayMs: pending.delayMs }; },
    retryNow: release,
    async beforeRequest(signal) {
      if (!pending) return;
      const { id, promise } = pending;
      const cancel = () => release(id);
      signal?.addEventListener('abort', cancel, { once: true });
      if (signal?.aborted) cancel();
      try { await promise; } finally { signal?.removeEventListener('abort', cancel); }
      signal?.throwIfAborted();
    },
  };
}
