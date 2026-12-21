import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { createStudioSession } from '../lib/session.mjs';
import { bindConnectionRecovery, failedBeforeConnect } from '../lib/resume.mjs';
import { hostFixture } from './fixture-host.mjs';
import { listenFetchTestServer } from './fixture-http.mjs';

const tls = 'Client network socket disconnected before secure TLS connection was established';
const transient = 'Connection error.: ' + tls + ' (ECONNRESET)';
const assistant = (errorMessage, content = []) => ({ role: 'assistant', content, stopReason: 'error', errorMessage });

test('sidecar retry_now releases only the current wait and stop prevents another request', async t => {
  const server = createServer(socket => {
    socket.on('error', () => socket.destroy());
    socket.once('data', () => socket.end()); // Close during the TLS handshake.
  });
  await listenFetchTestServer(server);
  t.after(() => server.close());
  const host = await hostFixture({ config: {
    baseUrl: 'https://127.0.0.1:' + server.address().port,
    retryAttempts: 1, connectionRetries: 5, cacheWarming: 'off', nextSuggestion: false,
  } });
  t.after(() => host.close());
  const run = host.request('prompt', { text: 'Synthetic connection test' });
  const events = type => host.events.filter(item => item.event?.type === type).map(item => item.event);
  for (const attempt of [1, 2, 3]) {
    await host.wait(() => events('auto_retry_start').length === attempt);
    const { retryId, delayMs, maxAttempts } = events('auto_retry_start').at(-1);
    assert.equal(maxAttempts, 5);
    assert.equal(delayMs, 1000 * (2 ** (attempt - 1)));
    if (attempt === 3) break;
    assert.equal((await host.request('retry_now', { retryId })).released, true);
    assert.equal((await host.request('retry_now', { retryId })).released, false);
  }
  await host.request('abort');
  await run;
  assert.equal(host.events.filter(item => item.type === 'request_permit').length, 3);
  assert.equal(events('retry_wait_end').length, 3);
  assert.equal(events('agent_settled').at(-1).aborted, true);
});

test('authentication and quota errors do not consume network retries', async t => {
  let status = 401;
  const host = await hostFixture({
    config: { retryAttempts: 1, connectionRetries: 5, cacheWarming: 'off', nextSuggestion: false },
    respond(res) {
      res.writeHead(status, { 'content-type': 'application/json', 'x-should-retry': 'false' });
      res.end(JSON.stringify({ error: { message: status === 401 ? 'Unauthorized' : 'insufficient_quota' } }));
    },
  });
  t.after(() => host.close());
  await host.request('prompt', { text: 'auth test' });
  status = 429;
  await host.request('prompt', { text: 'quota test' });
  assert.equal(host.requests.length, 2);
  assert.equal(host.events.filter(item => item.event?.type === 'auto_retry_start').length, 0);
});

test('only an empty, pre-connect failure can extend sidebar retries', () => {
  assert.ok(failedBeforeConnect(assistant(transient)));
  assert.ok(failedBeforeConnect(assistant('Request timed out.: Connect Timeout Error (UND_ERR_CONNECT_TIMEOUT)')));
  for (const detail of ['Connection error.: read ECONNRESET', 'terminated: other side closed',
    '401 Unauthorized', '429 ' + transient, '503 ' + transient, 'Connection error.: certificate has expired',
    'STUDIO_EMPTY_RESPONSE', 'Request timed out.']) {
    assert.equal(failedBeforeConnect(assistant(detail)), false);
  }
  assert.equal(failedBeforeConnect(assistant(transient, [{ type: 'text', text: 'partial' }])), false);
  assert.equal(failedBeforeConnect({ ...assistant(transient), stopReason: 'aborted' }), false);
});

test('mixed failures, cancellation, explicit zero and higher settings retain the configured budget', () => {
  for (const base of [0, 1, 2, 3, 4, 5]) {
    let maxRetries = base, listener;
    bindConnectionRecovery({ settingsManager: {
      getRetrySettings: () => ({ enabled: base > 0, maxRetries }),
      applyOverrides: overrides => { maxRetries = overrides.retry.maxRetries; },
    }, subscribe: f => { listener = f; } });
    const fail = detail => listener?.({ type: 'message_end', message: assistant(detail) });
    fail('503 unavailable');
    fail(transient);
    assert.equal(maxRetries, base);
    listener?.({ type: 'agent_settled' });
    fail(transient);
    assert.equal(maxRetries, base === 1 ? 5 : base);
    fail('503 unavailable');
    assert.equal(maxRetries, base);
    listener?.({ type: 'auto_retry_end', success: false });
    fail(transient);
    listener?.({ type: 'agent_settled', aborted: true });
    assert.equal(maxRetries, base);
  }
});

test('Pi reconnects from a single tool result, respects the five delays and releases permits', async t => {
  const root = await mkdtemp(join(tmpdir(), 'studio-network-'));
  t.after(() => rm(root, { recursive: true, maxRetries: 5 }));
  const roles = [], retries = [];
  let tools = 0, permits = 0, released = 0;
  const chunk = (delta, finish_reason = null) => 'data: ' + JSON.stringify({
    id: 'fixture', object: 'chat.completion.chunk', model: 'test', choices: [{ index: 0, delta, finish_reason }],
  }) + '\n\n';
  t.mock.method(globalThis, 'fetch', async (_, init) => {
    roles.push(JSON.parse(init.body).messages.at(-1).role);
    if (roles.length >= 2 && roles.length <= 6) {
      const cause = roles.length === 2 ? Object.assign(new Error(tls), { code: 'ECONNRESET' })
        : Object.assign(new Error('Connect Timeout Error'), { code: 'UND_ERR_CONNECT_TIMEOUT' });
      throw new TypeError('fetch failed', { cause });
    }
    const first = roles.length === 1;
    const delta = first ? { tool_calls: [{ index: 0, id: 'one', type: 'function',
      function: { name: 'studio_context', arguments: '{}' } }] } : { content: 'ok' };
    return new Response(chunk({ role: 'assistant' }) + chunk(delta) +
      chunk({}, first ? 'tool_calls' : 'stop') + 'data: [DONE]\n\n', { headers: { 'content-type': 'text/event-stream' } });
  });
  const created = await createStudioSession({
    cwd: join(root, 'workspace'), agentDir: join(root, 'agent'), systemPrompt: 'Synthetic connection test.',
    config: { providerId: 'opencode_go', nativeProvider: 'opencode-go', modelId: 'deepseek-v4.1-flash',
      protocol: 'openaiChatCompletions', baseUrl: 'https://example.invalid/v1', apiKey: 'synthetic',
      vision: true, tools: true, nextSuggestion: false, cacheWarming: 'off', retryAttempts: 1 },
    acquireRequest: async () => { permits++; return { release: () => { released++; } }; },
    executeTool: async () => { tools++; return { content: [{ type: 'text', text: '{}' }] }; },
  });
  try {
    const { session } = created;
    session.subscribe(e => {
      if (e.type !== 'auto_retry_start') return;
      const { retryId, delayMs } = created.connectionRecovery.wait;
      retries.push([e.attempt, e.maxAttempts, delayMs]);
      assert.equal(created.connectionRecovery.retryNow(retryId - 1), false);
      if (e.attempt === 1) return; // Let the first timer expire on its own.
      assert.equal(created.connectionRecovery.retryNow(retryId), true);
      assert.equal(created.connectionRecovery.retryNow(retryId), false);
    });
    await session.prompt('Test.');
    assert.equal(session.messages.at(-1).stopReason, 'stop');
    assert.deepEqual(roles, ['user', ...Array(6).fill('tool')]);
    assert.deepEqual(retries, [1000, 2000, 4000, 8000, 8000].map((ms, i) => [i + 1, 5, ms]));
    assert.equal(tools, 1);
    assert.equal(permits, 7);
    assert.equal(released, permits);
    assert.equal(session.settingsManager.getRetrySettings().maxRetries, 1);
    assert.equal(session.settingsManager.getRetrySettings().baseDelayMs, 2000);
  } finally { await created.close(); }
});

for (const [scenario, settings, expected] of [
  ['exhausted', { agentProfile: 'text' }, 6],
  ['game_designer exhausted', { agentProfile: 'game_designer' }, 6],
  ['rp_designer exhausted', { agentProfile: 'rp_designer' }, 6],
  ['novel_writer exhausted', { agentProfile: 'novel_writer' }, 6],
  ['novel_archivist exhausted', { agentProfile: 'novel_archivist' }, 6],
  ['novel_archivist_readonly exhausted', { agentProfile: 'novel_archivist_readonly' }, 6],
  ['board_agent exhausted', { agentProfile: 'board_agent' }, 6],
  ['story_gm exhausted', { agentProfile: 'story_gm' }, 6],
  ['off', { retryAttempts: 0 }, 1],
  ['manual one', { connectionRetries: 1 }, 2],
  ['manual four', { retryAttempts: 4 }, 5],
  ['aborted', {}, 1],
]) {
  test('connection recovery: ' + scenario, async t => {
    const root = await mkdtemp(join(tmpdir(), 'studio-retry-'));
    t.after(() => rm(root, { recursive: true, maxRetries: 5 }));
    let calls = 0, permits = 0, cancelled;
    const finished = [];
    t.mock.method(globalThis, 'fetch', async () => {
      calls++;
      throw new TypeError('fetch failed', { cause: Object.assign(new Error(tls), { code: 'ECONNRESET' }) });
    });
    const created = await createStudioSession({
      cwd: join(root, 'workspace'), agentDir: join(root, 'agent'), systemPrompt: 'Synthetic connection test.',
      config: { providerId: 'test', modelId: 'test', protocol: 'openaiChatCompletions',
        baseUrl: 'https://example.invalid/v1', apiKey: 'synthetic', tools: true, nextSuggestion: false,
        cacheWarming: 'off', retryAttempts: 1, ...settings },
      acquireRequest: async () => { permits++; return {}; },
      onRetryWaitEnd: id => finished.push(id),
    });
    const { session, connectionRecovery } = created;
    try {
      session.subscribe(event => {
        if (event.type !== 'auto_retry_start') return;
        const id = connectionRecovery.wait.retryId;
        if (scenario === 'aborted') {
          setTimeout(() => { cancelled = session.abort(); }, 60);
        } else {
          setTimeout(() => connectionRecovery.retryNow(id), 10);
        }
      });
      await session.prompt('Test');
      await cancelled;
      assert.equal(calls, expected);
      assert.equal(permits, calls);
      assert.equal(connectionRecovery?.wait, undefined);
      assert.equal(finished.length, scenario === 'aborted' ? 1 : expected - 1);
      assert.equal(session.retryAttempt, 0);
      assert.equal(session.settingsManager.getRetrySettings().maxRetries, settings.retryAttempts ?? 1);
      assert.equal(session.settingsManager.getRetrySettings().baseDelayMs, 2000);
    } finally { await created.close(); }
  });
}
