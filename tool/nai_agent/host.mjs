// Private JSONL stdin/stdout transport. Credentials never enter argv or Pi files.
import { createInterface } from 'node:readline';
import * as http from 'node:http';
import { createStudioSession } from './lib/session.mjs';
import { createGameTaskSession, createTranslationSession } from './lib/translation-session.mjs';
import { publicModel } from './lib/model.mjs';
import { NextSuggestion } from './lib/next-suggestion.mjs';
import { findResumePlan, continueSessionRun } from './lib/resume.mjs';
import { mcpRedactor } from './lib/mcp.mjs';
import { estimateTokens, SessionManager } from '@earendil-works/pi-coding-agent';

// Extension diagnostics cannot corrupt the private JSONL transport.
console.log = console.info = console.debug = (...values) => console.error(...values);

let session, workspaceId, redact = Object.assign(value => value, { json: text => text }), closing = false;
let initializing = false, suggestions;
let extensionsReady = Promise.resolve(), stopEpoch = 0;
let created, requestCount = 0, requestLimit = 32, permitSequence = 0;
let writer = false, pagedHistory = false, lastSnapshotTurn;
const pending = new Map();
let resumingRequest;
function requestEntry() {
  return created?.manager?.getBranch?.().findLast(entry => entry.type === 'message' && entry.message?.role === 'user');
}
const permits = new Map();
let queued = [], activePromptId;
function publishQueue(consumedQueueIds = []) {
  const previous = queued.map(item => item.queueId);
  const queue = queueState();
  consumedQueueIds.push(...previous.filter(id => !queue.some(item => item.queueId === id)));
  send({ type: 'queue', queue, consumedQueueIds });
}
let mcpStatus = '', readingMcpStatus = false;
let pendingUpdate, updateTimer;
const write = value => process.stdout.write(redact.json(JSON.stringify({
  protocol: 1, workspaceId, sessionId: session?.sessionId, costKnown: false, ...value,
})) + '\n');
function flushMessageUpdate() {
  if (!pendingUpdate) return;
  clearTimeout(updateTimer);
  updateTimer = undefined;
  const event = pendingUpdate;
  pendingUpdate = undefined;
  write({ type: 'event', event });
}
function send(value) {
  flushMessageUpdate();
  write(value);
}

const streamDeltas = new Set(['text_delta', 'thinking_delta', 'toolcall_delta']);
function publishSessionEvent(event) {
  if (event.type === 'auto_retry_start' && created?.connectionRecovery) {
    event = { ...event, ...created.connectionRecovery.wait };
  }
  if (event.type !== 'message_update') {
    send({ type: 'event', event });
    return;
  }
  // Pi embeds the full message twice. Send one snapshot and the delta metadata.
  const { partial, ...delta } = event.assistantMessageEvent;
  if (!streamDeltas.has(delta.type)) {
    send({ type: 'event', event: { ...event, assistantMessageEvent: delta } });
    return;
  }
  if (pendingUpdate) {
    const previous = pendingUpdate.assistantMessageEvent;
    if (pendingUpdate.message.timestamp === event.message.timestamp &&
        previous.type === delta.type && previous.contentIndex === delta.contentIndex) {
      delta.delta = previous.delta + delta.delta;
    } else {
      flushMessageUpdate();
    }
  }
  // Pi can mutate the content parts as the stream advances.
  const message = { ...event.message, content: event.message.content.map(part => ({ ...part })) };
  pendingUpdate = { ...event, message, assistantMessageEvent: delta };
  updateTimer ??= setTimeout(flushMessageUpdate, 32);
}
const fail = (id, code, message) => send({ type: 'error', id, code, message });

async function acquireRequest(signal) {
  signal?.throwIfAborted();
  if (++requestCount > requestLimit) throw new Error('Run request limit reached; progress is saved. Continue explicitly.');
  const requestId = String(++permitSequence);
  const accessToken = await new Promise((resolve, reject) => {
    const abort = () => {
      permits.delete(requestId);
      send({ type: 'request_cancel', requestId });
      reject(new Error('Model request cancelled while waiting'));
    };
    permits.set(requestId, { resolve, reject, signal, abort });
    signal?.addEventListener('abort', abort, { once: true });
    send({ type: 'request_permit', requestId });
  });
  let released = false;
  return { accessToken, release: () => {
    if (!released) { released = true; send({ type: 'request_release', requestId }); }
  } };
}
function queueState() {
  // Pi owns the queues. This sidecar only retains attachment bytes and UI IDs.
  const consumed = {
    steer: queued.filter(item => item.behavior === 'steer').length - session.getSteeringMessages().length,
    followUp: queued.filter(item => item.behavior === 'followUp').length - session.getFollowUpMessages().length,
  };
  // Pi drains each behavior FIFO. Counts identify the consumed prefix even when
  // several entries have identical text or Pi decorates attachment content.
  queued = queued.filter(item => consumed[item.behavior]-- <= 0);
  return queued.map(({ images, ...item }) => ({ ...item, imageCount: images?.length ?? 0 }));
}
function usage() {
  const context = session.getContextUsage();
  return { cacheWarming: created.cacheWarming?.status ?? { mode: session.settingsManager.getCacheWarmingMode(), ...session.cacheWarmingStatus },
    stats: session.getSessionStats(), context: context ? { ...context, windowKnown: created.contextWindowKnown } : null };
}
function transcript() {
  return created.manager.getBranch().filter(entry => entry.type === 'message' || entry.type === 'compaction');
}
const defaultTurnPage = 24;
const maxDefaultTurns = 32;
const minDefaultTurns = 6;
const maxDefaultBytes = 8 * 1024 * 1024;
function turnPageStart(rows, end, limit = defaultTurnPage) {
  let users = 0, start = 0;
  for (let i = end - 1; i >= 0; i--) {
    if (rows[i].message?.role !== 'user') continue;
    if (users === limit) return start;
    start = i;
    users++;
  }
  return 0;
}
function turnStart(rows, index) {
  while (index > 0 && rows[index].message?.role !== 'user') index--;
  return index;
}
function entryByteWeight(entry) {
  if (entry.type === 'compaction') return (entry.summary?.length ?? 0) + 128;
  const msg = entry.message;
  if (!msg) return 0;
  const content = msg.content;
  let bytes = 256;
  if (typeof content === 'string') {
    bytes += content.length;
  } else if (Array.isArray(content)) {
    for (const part of content) {
      if (!part || typeof part !== 'object') continue;
      if (typeof part.data === 'string') bytes += part.data.length;
      else if (typeof part.text === 'string') bytes += part.text.length;
      else if (typeof part.thinking === 'string') bytes += part.thinking.length;
      else if (part.arguments != null) bytes += 512;
    }
  }
  if (msg.details && typeof msg.details === 'object') bytes += 1024;
  return bytes;
}
function byteBudgetStart(rows, floor) {
  let bytes = 0, users = 0, start = rows.length;
  for (let i = rows.length - 1; i >= floor; i--) {
    const weight = entryByteWeight(rows[i]);
    const isUser = rows[i].message?.role === 'user';
    if (users >= minDefaultTurns && bytes + weight > maxDefaultBytes) {
      return start < rows.length ? start : floor;
    }
    bytes += weight;
    if (isUser) {
      users++;
      start = i;
    }
  }
  return floor;
}
function recentHistoryStart(rows) {
  let compactions = 0;
  let compactionStart = null;
  for (let i = rows.length - 1; i >= 0; i--) {
    if (rows[i].type === 'compaction' && ++compactions === 3) {
      compactionStart = turnStart(rows, i);
      break;
    }
  }
  const turnCap = turnPageStart(rows, rows.length, maxDefaultTurns);
  const floor = compactionStart == null
    ? turnPageStart(rows, rows.length, defaultTurnPage)
    : Math.max(compactionStart, turnCap);
  return byteBudgetStart(rows, floor);
}
function historyPosition(rows, start) {
  return {
    historyOffset: start,
    historyUserOffset: rows.slice(0, start).filter(entry => entry.message?.role === 'user').length,
    historyCursor: start > 0 ? rows[start].id : null,
  };
}
function historyPage(rows, start, end = rows.length) {
  const page = rows.slice(start, end);
  return {
    ...historyPosition(rows, start),
    historyMessages: page.map(entry => entry.type === 'message' ? entry.message
      : { role: 'compactionSummary', entryId: entry.id, summary: entry.summary, tokensBefore: entry.tokensBefore, timestamp: Date.parse(entry.timestamp) }),
    entries: page.flatMap((entry, i) => entry.type === 'message'
      ? [{ id: entry.id, parentId: entry.parentId, role: entry.message.role, timestamp: entry.message.timestamp, historyIndex: start + i }] : []),
  };
}
// The sidebar's directory is independent of the loaded message window.
function historyText(content) {
  return typeof content === 'string' ? content
    : (content ?? []).filter(part => part.type === 'text').map(part => part.text).join('\n');
}

function historyCards(message) {
  const details = message.structuredContent ?? message.details?.structuredContent ?? message.details;
  if (!details || typeof details !== 'object') return [];
  const result = [];
  const projections = [{ ...details, tool: message.toolName },
    ...(Array.isArray(details.studio_results) ? details.studio_results : [])];
  for (const item of projections) {
    if (typeof item?.tool !== 'string') continue;
    const name = item.tool.replace(/^mcp__nai_studio__/, '');
    if (name === 'ask_user' && item.status === 'answered' && Array.isArray(item.answers)) {
      result.push({ kind: 'questions', answers: item.answers.map(({ question, answer }) => ({ question, answer })) });
    } else if (name === 'gallery_manage' && (item.ok === true || item.completed?.count > 0)) {
      result.push({ kind: 'gallery' });
    } else if (item.ok !== false && !message.isError) {
      if (name === 'prompt_set' && item.set_id && !Array.isArray(item.items) && Number.isInteger(item.count)) {
        result.push({ kind: 'promptSet', text: item.title });
      }
      if (name === 'prompt_update' && item.applied?.length && item.backup_path) {
        result.push({ kind: 'changes' });
      }
      if (name === 'settings_update' && item.applied_fields?.length) {
        result.push({ kind: 'settings' });
      }
    }
  }
  const images = Array.isArray(details.artifacts)
    ? details.artifacts.filter(artifact => artifact?.type === 'image').length : 0;
  if (images) result.push({ kind: 'images', images });
  return result;
}

function historyIndex(rows) {
  const index = [];
  let turn = rows.findIndex(entry => entry.message?.role === 'user');
  let number = 0;
  for (const [offset, entry] of rows.entries()) {
    const message = entry.message;
    if (message?.role === 'user') {
      turn = offset;
      number++;
    }
    const at = message?.timestamp ?? Date.parse(entry.timestamp);
    const meta = { entryId: entry.id, turn, at };
    if (message?.role === 'user') {
      index.push({ ...meta, kind: 'user', number, text: historyText(message.content),
        images: Array.isArray(message.content) && message.content.some(part => part.type === 'image') });
    } else if (entry.type === 'compaction') {
      index.push({ ...meta, kind: 'compaction', text: entry.summary, tokensBefore: entry.tokensBefore });
    } else if (message?.role === 'assistant' && Array.isArray(message.content)) {
      const images = message.content.filter(part => part.type === 'image').length;
      if (images) index.push({ ...meta, kind: 'images', images });
    } else if (message?.role === 'toolResult') {
      for (const card of historyCards(message)) index.push({ ...meta, ...card });
    }
  }
  return index;
}

const messageKey = message => JSON.stringify([message.role, message.timestamp, message.toolCallId]);
function state(advanceHistory = false) {
  if (pagedHistory) {
    const rows = transcript();
    const recent = recentHistoryStart(rows);
    const overlap = rows.findIndex(entry => entry.id === lastSnapshotTurn);
    // Keep a common turn if a single run appended more than one page.
    const start = overlap < 0 ? recent : Math.min(recent, overlap);
    if (advanceHistory) lastSnapshotTurn = rows.findLast(entry => entry.message?.role === 'user')?.id;
    const lastAssistant = session.messages.findLast(message => message.role === 'assistant');
    // Pi keeps its own compacted context. Only send messages absent from the
    // persisted transcript (such as an in-flight reply or an injected message).
    const saved = new Set(rows.flatMap(entry => entry.message ? [messageKey(entry.message)] : []));
    return { ...historyPage(rows, start),
      historyWindow: historyPosition(rows, recent),
      historyVersion: rows.at(-1)?.id ?? '',
      messages: session.messages.filter(message => !saved.has(messageKey(message)) && message.role !== 'compactionSummary'),
      lastAssistantError: lastAssistant?.stopReason === 'error'
        ? { stopReason: 'error', errorMessage: lastAssistant.errorMessage } : null,
      ...sessionState() };
  }
  const branch = created.manager.getBranch();
  return { messages: session.messages,
    historyMessages: branch.flatMap(entry => entry.type === 'message'
      ? [entry.message] : entry.type === 'compaction'
        ? [{role:'compactionSummary', summary:entry.summary, tokensBefore:entry.tokensBefore, timestamp:Date.parse(entry.timestamp)}] : []),
    entries: branch.filter(entry => entry.type === 'message')
      .map(entry => ({ id: entry.id, parentId: entry.parentId, role: entry.message.role, timestamp: entry.message.timestamp })),
    userMessages: session.getUserMessagesForForking(), ...sessionState() };
}
// Only the writer needs a breakdown. Use the live projection after compaction,
// never the full transcript. Return counts, not another copy of the prompt.
function writingParts() {
  let dialog = 0, sources = 0, system;
  for (const message of session.agent.state.messages) {
    const tokens = estimateTokens(message);
    switch (message.role) {
      case 'system': system = tokens; break;
      case 'toolResult': case 'custom': case 'bashExecution': sources += tokens; break;
      case 'user': {
        const text = typeof message.content === 'string' ? message.content :
          message.content.filter(block => block.type === 'text').map(block => block.text).join('\n');
        const body = text.replace(/^(?:\[工作区文件树已更新\]\s*)?<workspace_tree project="[\s\S]*?<\/workspace_tree>\s*/, '')
          .replace(/^(?:@[^\n]+\n|> \[引用 [^\n]+\]\n(?:> [^\n]*\n)+\n)*/, '');
        const refs = Math.min(tokens, estimateTokens({ role: 'user', content: text.slice(0, text.length - body.length) }));
        sources += refs;
        dialog += tokens - refs;
        break;
      }
      default: dialog += tokens;
    }
  }
  return { dialog, sources, system: system ?? estimateTokens({ role: 'system', content: session.systemPrompt }) };
}

function sessionState() {
  return { sessionFile: session.sessionFile, queue: queueState(),
    ...(writer ? { writingParts: writingParts() } : {}),
    streaming: session.isStreaming, permissionMode: created.getPermissionMode(), ...usage(),
    extensions: created.extensions, skills: created.skills, commands: created.commands ?? [], mcpStatus };
}
function requireIdle() {
  if (session.isStreaming || !session.isIdle) throw new Error('Wait for the current run or stop it first');
}

async function executeTool(name, toolCallId, params, signal, operationKey) {
  signal?.throwIfAborted();
  return new Promise((resolve, reject) => {
    const abort = () => {
      pending.delete(toolCallId);
      send({ type: 'tool_cancel', toolCallId });
      reject(new Error('Studio tool cancelled'));
    };
    pending.set(toolCallId, { resolve, reject, signal, abort });
    signal?.addEventListener('abort', abort, { once: true });
    const request = requestEntry();
    const requestKey = request?.id;
    send({ type: 'tool_request', toolCallId, name, params, requestKey, operationKey,
      requestTime: request?.timestamp,
      resuming: !!requestKey && requestKey === resumingRequest });
  });
}

async function handle(message) {
  const { id, type } = message;
  if (message.protocol !== 1) throw new Error('Unsupported protocol');
  if (closing) return;
  if (type === 'init') {
    if (session || initializing || !message.workspaceId) throw new Error('Invalid initialization');
    initializing = true;
    workspaceId = message.workspaceId;
    if (message.proxyAddress != null) {
      const proxy = message.proxyAddress ? 'http://' + message.proxyAddress : '';
      http.setGlobalProxyFromEnv(proxy
        ? { HTTP_PROXY: proxy, HTTPS_PROXY: proxy, NO_PROXY: 'localhost,127.0.0.1,[::1]' }
        : {});
    }
    writer = message.config?.agentProfile === 'novel_writer';
    pagedHistory = message.pagedHistory === true && message.sessionKind !== 'translation';
    redact = mcpRedactor(message.config, message.mcp);
    requestLimit = Math.max(1, Math.min(200, message.config.maxRequestsPerRun ?? 32));
    const create = message.config.agentProfile === 'game_task' ? createGameTaskSession
      : message.sessionKind === 'translation' ? createTranslationSession : createStudioSession;
    created = await create({ ...message, executeTool, acquireRequest, deferBinding: true,
      onSession: value => { session = value; },
      onRetryWaitEnd: retryId => publishSessionEvent({ type: 'retry_wait_end', retryId }),
      onCacheWarmingChange: () => queueMicrotask(() => {
        if (!closing) send({ type: 'usage', ...usage() });
      }),
      onExtensionUi: event => {
        if (readingMcpStatus && event.method === 'notify' &&
            (event.level ?? 'info') === 'info') {
          mcpStatus = redact({ text: event.message }).text;
          return;
        }
        send({ type: 'extension_ui', ...event });
      },
      onExtensionError: error => send({ type: 'extension_error', path: error.extensionPath, message: error.error }),
    });
    session = created.session;
    initializing = false;
    redact = created.redact;
    const skipSuggestionsProfiles = new Set([
      'story_gm',
      'board_agent',
      'scene_forge',
      'novel_writer',
      'game_designer',
      'rp_designer',
      'game_task',
      'novel_archivist',
      'novel_archivist_readonly',
    ]);
    if (message.sessionKind !== 'translation' && !skipSuggestionsProfiles.has(message.config?.agentProfile)) {
      suggestions = new NextSuggestion({ session, send,
        enabled: message.config.nextSuggestion !== false,
        onUsage: () => { if (!closing) send({ type: 'usage', ...usage() }); },
      });
    }
    session.subscribe(event => {
      publishSessionEvent(event);
      if (event.type === 'agent_settled' && !event.aborted) {
        const epoch = suggestions?.epoch;
        queueMicrotask(() => { if (!closing && epoch === suggestions?.epoch) void suggestions?.generate(); });
      }
      if (event.type === 'message_start' && event.message.role === 'user') {
        const consumed = activePromptId ? [activePromptId] : [];
        activePromptId = undefined;
        publishQueue(consumed);
      }
      if (['message_end', 'compaction_end', 'agent_settled'].includes(event.type)
          || (event.type === 'entry_appended' && event.entry.type === 'usage'))
        queueMicrotask(() => {
          if (!closing) send({ type: 'usage', ...usage() });
        });
    });
    send({ type: 'ready', id, model: publicModel(message.config), ...state(true) });
    extensionsReady = created.bind();
    void extensionsReady.catch(error => send({ type: 'extension_error', message: error.message }));
    return;
  }
  if (!session || message.workspaceId !== workspaceId || message.sessionId !== session.sessionId)
    throw new Error('Session identity mismatch');
  if (type === 'permit_result') {
    const permit = permits.get(message.requestId);
    if (!permit) { if (!message.error) send({ type: 'request_release', requestId: message.requestId }); return; }
    permits.delete(message.requestId);
    permit.signal?.removeEventListener('abort', permit.abort);
    if (message.error) permit.reject(new Error(message.error === 'chatgpt'
      ? 'Reconnect ChatGPT in Settings > Models & APIs.'
      : 'Model request permit cancelled'));
    else permit.resolve(message.accessToken);
    return;
  }
  if (type === 'tool_result') {
    const call = pending.get(message.toolCallId);
    if (!call) return; // Late cancelled replies cannot affect another tool call.
    pending.delete(message.toolCallId);
    call.signal?.removeEventListener('abort', call.abort);
    if (message.error) call.reject(Object.assign(new Error(message.error.code + ': ' + message.error.message),
      {code: message.error.code, studioError: message.error}));
    else if (!Array.isArray(message.result?.content)) call.reject(new Error('Invalid Studio result'));
    else call.resolve(message.result);
    return;
  }
  switch (type) {
    case 'suggestion_cancel':
      suggestions?.invalidate(true); send({ type: 'response', id, forTurn: suggestions?.epoch }); break;
    case 'settings':
      if (message.nextSuggestion !== undefined) {
        if (typeof message.nextSuggestion !== 'boolean') throw new Error('Invalid suggestion setting');
        suggestions?.setEnabled(message.nextSuggestion);
      }
      if (message.cacheWarming !== undefined) {
        if (!['off', 'streaming', 'idle'].includes(message.cacheWarming)) throw new Error('Invalid cache warming mode');
        session.setCacheWarmingMode(message.cacheWarming);
      }
      if (message.keepThinkingHistory !== undefined) {
        if (typeof message.keepThinkingHistory !== 'boolean') throw new Error('Invalid keepThinkingHistory setting');
        created.setKeepThinkingHistory?.(message.keepThinkingHistory);
      }
      if (message.thinkingLevel !== undefined) {
        if (typeof message.thinkingLevel !== 'string') throw new Error('Invalid thinkingLevel');
        session.setThinkingLevel(message.thinkingLevel);
      }
      if (message.autoCompactionEnabled !== undefined) {
        if (typeof message.autoCompactionEnabled !== 'boolean') throw new Error('Invalid autoCompactionEnabled setting');
        session.setAutoCompactionEnabled(message.autoCompactionEnabled);
      }
      send({ type: 'response', id, keepThinkingHistory: created.getKeepThinkingHistory?.(), thinkingLevel: session.thinkingLevel, ...usage() });
      break;
    case 'permission_mode':
      if (!['auto', 'ask', 'readonly', 'bypass'].includes(message.mode)) throw new Error('Invalid permission mode');
      created.setPermissionMode(message.mode);
      send({ type: 'response', id, permissionMode: created.getPermissionMode() });
      break;
    case 'mcp_command': {
      requireIdle();
      await extensionsReady;
      const action = message.action ?? 'status';
      if (!['status', 'reconnect', 'login', 'logout'].includes(action)) throw new Error('Invalid MCP action');
      if (action !== 'status' && !/^[A-Za-z0-9_-]+$/.test(message.name ?? '')) throw new Error('Invalid MCP name');
      // Action feedback remains a notice; only the following status read is private.
      if (action !== 'status') await session.prompt('/mcp ' + action + ' ' + message.name);
      readingMcpStatus = true;
      try {
        await session.prompt('/mcp');
      } finally { readingMcpStatus = false; }
      send({ type: 'response', id, ...state() });
      break;
    }
    case 'system_prompt_get':
      send({ type: 'response', id, text: session.systemPrompt }); break;
    case 'prompt': {
      suggestions?.invalidate();
      const epoch = stopEpoch;
      await extensionsReady;
      if (epoch !== stopEpoch || closing) throw new Error('Stopped while preparing extensions');
      if (!session.isStreaming) { requestCount = 0; activePromptId = message.queueId ?? id; }
      else {
        queueState();
        queued.push({ queueId: message.queueId ?? id, text: message.text, images: message.images,
          behavior: message.behavior === 'steer' ? 'steer' : 'followUp' });
      }
      await session.prompt(message.text, {
        images: message.images,
        streamingBehavior: message.behavior === 'steer' ? 'steer' : 'followUp',
        expandPromptTemplates: true,
      });
      send({ type: 'response', id, ...state(true) });
      break;
    }
    case 'resume': {
      suggestions?.invalidate();
      const epoch = stopEpoch;
      await extensionsReady;
      if (epoch !== stopEpoch || closing) throw new Error('Stopped while preparing extensions');
      requireIdle();
      const plan = findResumePlan(created.manager.getBranch());
      if (!plan.canResume) {
        send({ type: 'response', id, resumed: false, reason: plan.reason, ...state() });
        break;
      }
      await session._validateModelAndAuth();
      if (plan.needsBranch) {
        created.manager.branch(plan.targetEntryId);
        session.refreshContext();
        lastSnapshotTurn = undefined;
      }
      const projectedTail = session.agent.state.messages.at(-1);
      if (!projectedTail || projectedTail.role === 'assistant') {
        send({ type: 'response', id, resumed: false, reason: 'cannot_continue_from_leaf', ...state(true) });
        break;
      }
      if (session.model) {
        const recordedModel = created.manager.getBranch().findLast(entry => entry.type === 'model_change');
        if (!recordedModel || recordedModel.provider !== session.model.provider || recordedModel.modelId !== session.model.id) {
          created.manager.appendModelChange(session.model.provider, session.model.id);
        }
      }
      requestCount = 0;
      activePromptId = undefined;
      send({ type: 'resume_started', ...state(true) });
      resumingRequest = requestEntry()?.id;
      try { await continueSessionRun(session); }
      finally { resumingRequest = undefined; }
      send({ type: 'response', id, resumed: true, ...state(true) });
      break;
    }
    case 'commands': send({ type: 'response', id, commands: created.commands ?? [] }); break;
    case 'state': send({ type: 'response', id, ...state() }); break;
    case 'history_page': {
      const rows = transcript();
      const end = rows.findIndex(entry => entry.id === message.before);
      if (end <= 0) throw new Error('History page is no longer on the current branch');
      send({ type: 'response', id, ...historyPage(rows, turnPageStart(rows, end), end) });
      break;
    }
    case 'history_around': {
      const rows = transcript();
      const target = rows.findIndex(entry => entry.id === message.entryId);
      if (target < 0) throw new Error('History entry is no longer on the current branch');
      const start = turnStart(rows, target);
      let end = target + 1, following = 0;
      for (; end < rows.length; end++) {
        if (rows[end].message?.role === 'user' && ++following === 12) break;
      }
      send({ type: 'response', id, ...historyPage(rows, start, end) });
      break;
    }
    case 'history_index': {
      const rows = transcript();
      send({ type: 'response', id, historyVersion: rows.at(-1)?.id ?? '',
        historyIndex: historyIndex(rows) });
      break;
    }
    case 'session_list': {
      const sessions = await SessionManager.list(created.manager.getCwd(), created.sessionDirectory);
      send({ type: 'response', id, sessions: sessions.map(({ allMessagesText, ...item }) => item) });
      break;
    }
    case 'system_prompt':
      created.setSystemPrompt(message.text); send({ type: 'response', id }); break;
    case 'rename':
      session.setSessionName(message.name); send({ type: 'response', id }); break;
    case 'queue_edit': {
      queueState();
      const index = queued.findIndex(item => item.queueId === message.queueId);
      if (index < 0) throw new Error('Queued message already consumed');
      session.clearQueue();
      if (message.remove) queued.splice(index, 1);
      else queued[index] = { ...queued[index],
        text: message.text ?? queued[index].text,
        behavior: message.behavior === 'steer' ? 'steer' : queued[index].behavior };
      for (const item of queued) {
        if (item.behavior === 'steer') await session.steer(item.text, item.images);
        else await session.followUp(item.text, item.images);
      }
      publishQueue();
      send({ type: 'response', id, queue: queueState() }); break;
    }
    case 'navigate': {
      suggestions?.invalidate();
      await extensionsReady;
      requireIdle();
      const entry = created.manager.getEntry(message.entryId);
      if (entry?.type !== 'message' || entry.message.role !== 'user'
        || !created.manager.getBranch().some(item => item.id === entry.id)) throw new Error('Select a user message on the current branch to edit');
      const editorImages = Array.isArray(entry.message.content)
        ? entry.message.content.filter(part => part.type === 'image') : [];
      const navigation = await session.navigateTree(message.entryId, { summarize: false });
      // Pi treats navigating to the existing leaf as a no-op. A failed prompt
      // can leave a user entry as the leaf: editing it must still fork at parent.
      if (!navigation.cancelled && created.manager.getLeafId() === entry.id) {
        if (entry.parentId === null) created.manager.resetLeaf();
        else created.manager.branch(entry.parentId);
        session.refreshContext();
        navigation.editorText = typeof entry.message.content === 'string' ? entry.message.content
          : entry.message.content.filter(part => part.type === 'text').map(part => part.text).join('');
      }
      if (!navigation.cancelled) lastSnapshotTurn = undefined;
      send({ type: 'response', id, ...navigation, editorImages, ...state(true) });
      break; }
    case 'fork_writer': {
      await extensionsReady;
      requireIdle();
      // Fork on a second manager so this connection keeps its original session id.
      const manager = SessionManager.open(created.manager.getSessionFile(), created.sessionDirectory);
      const branch = manager.getBranch();
      const users = branch.filter(e => e.type === 'message' && e.message.role === 'user');
      const n = message.keepTurns;
      if (!Number.isInteger(n) || n < 1 || n > users.length) throw new Error('Invalid fork point');
      const leaf = n === users.length ? branch.at(-1).id : users[n].parentId;
      const name = manager.getSessionName();
      const sessionFile = manager.createBranchedSession(leaf);
      if (name && manager.getSessionName() !== name) manager.appendSessionInfo(name);
      send({ type: 'response', id, sessionFile });
      break;
    }
    case 'branch_to': {
      suggestions?.invalidate();
      await extensionsReady;
      requireIdle();
      const targetId = message.entryId ?? null;
      if (targetId === null) {
        created.manager.resetLeaf();
      } else {
        if (typeof targetId !== 'string' || !created.manager.getEntry(targetId)) {
          throw new Error('Target session entry not found');
        }
        created.manager.branch(targetId);
      }
      session.refreshContext();
      lastSnapshotTurn = undefined;
      send({ type: 'response', id, leafId: created.manager.getLeafId(), ...state(true) });
      break;
    }
    case 'update_compaction': {
      suggestions?.invalidate();
      await extensionsReady;
      requireIdle();
      const targetId = message.entryId;
      const summary = typeof message.summary === 'string' ? message.summary.trim() : '';
      if (!targetId || !summary) throw new Error('Compaction entryId and non-empty summary are required');
      const existing = created.manager.getEntry(targetId);
      if (existing?.type !== 'compaction') throw new Error('Target entry is not a compaction checkpoint');
      if (existing.parentId === null) created.manager.resetLeaf();
      else created.manager.branch(existing.parentId);
      const nextEntryId = created.manager.appendCompaction(
        summary,
        existing.firstKeptEntryId ?? null,
        existing.tokensBefore ?? 0,
        existing.details,
        false,
      );
      session.refreshContext();
      lastSnapshotTurn = undefined;
      send({ type: 'response', id, compactionEntryId: nextEntryId, parentEntryId: existing.parentId ?? null, ...state(true) });
      break;
    }
    case 'compact': {
      suggestions?.invalidate();
      requireIdle(); requestCount = 0;
      const parentBeforeCompact = created.manager.getLeafId();
      const result = await session.compact(message.instructions);
      const leafAfterCompact = created.manager.getLeafId();
      send({
        type: 'response',
        id,
        compaction: {
          entryId: leafAfterCompact,
          parentEntryId: parentBeforeCompact,
          summary: result?.summary ?? '',
          firstKeptEntryId: result?.firstKeptEntryId ?? null,
          tokensBefore: result?.tokensBefore ?? 0,
        },
        ...state(),
      });
      break;
    }
    case 'retry_now':
      send({ type: 'response', id, released: created.connectionRecovery?.retryNow(message.retryId) ?? false });
      break;
    case 'abort':
      suggestions?.invalidate();
      stopEpoch++;
      session.clearQueue(); queued = [];
      created.cancelExtensionUi();
      await session.abort(); send({ type: 'response', id, ...state() }); break;
    case 'shutdown':
      suggestions?.invalidate();
      stopEpoch++;
      closing = true;
      session.clearQueue(); queued = [];
      await created.close();
      send({ type: 'response', id });
      process.exitCode = 0;
      input.close();
      process.stdin.destroy();
      break;
    default: throw new Error('Unsupported command');
  }
}
const input = createInterface({ input: process.stdin, crlfDelay: Infinity });
input.on('line', line => {
  let message;
  try { message = JSON.parse(line); }
  catch { fail(null, 'invalid_json', 'Invalid JSONL message'); return; }
  // Tool answers and abort must run while the official prompt promise is active.
  void handle(message).catch(error =>
    fail(message.id, 'host_error', error instanceof Error ? error.message : 'Runtime failure'));
});
input.on('close', () => {
  if (!closing && session) {
    closing = true;
    suggestions?.invalidate();
    void (created ? created.close() : session.abort().finally(() => session.dispose()))
      .finally(() => { process.exitCode = 0; });
  }
});
