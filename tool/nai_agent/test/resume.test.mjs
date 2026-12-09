import test from 'node:test';
import assert from 'node:assert/strict';
import { findResumePlan } from '../lib/resume.mjs';
import { hostFixture, finishReply } from './fixture-host.mjs';

test('findResumePlan resolves exact checkpoint across mid-run errors, auto-retries, dangling tool calls, and completed turns', () => {
  // 1. Mid-run error after completed toolCall + toolResult -> resumes from toolResult
  const midRun = [
    { id: 'u1', type: 'message', message: { role: 'user', content: 'hi' } },
    { id: 'a1', type: 'message', message: { role: 'assistant', stopReason: 'toolUse', content: [{ type: 'toolCall', id: 'tc1', name: 'read' }] } },
    { id: 'r1', type: 'message', message: { role: 'toolResult', toolCallId: 'tc1', content: [] } },
    { id: 'a2', type: 'message', message: { role: 'assistant', stopReason: 'error', errorMessage: 'ECONNRESET', content: [] } },
  ];
  assert.deepEqual(findResumePlan(midRun), { canResume: true, targetEntryId: 'r1', needsBranch: true });

  // 2. Multiple failed auto-retry attempts + context_edit -> prunes all failed attempts back to r1
  const autoRetried = [
    ...midRun.slice(0, 3),
    { id: 'a2_1', type: 'message', message: { role: 'assistant', stopReason: 'error', content: [] } },
    { id: 'ce1', type: 'context_edit', targetId: 'a2_1', replacement: null },
    { id: 'a2_2', type: 'message', message: { role: 'assistant', stopReason: 'error', content: [] } },
  ];
  assert.deepEqual(findResumePlan(autoRetried), { canResume: true, targetEntryId: 'r1', needsBranch: true });

  // 3. Partial multi-tool crash (tc1 done, tc2 missing) -> never leaves dangling toolCall; rewinds to u1
  const danglingTool = [
    { id: 'u1', type: 'message', message: { role: 'user', content: 'hi' } },
    {
      id: 'a1',
      type: 'message',
      message: {
        role: 'assistant',
        stopReason: 'toolUse',
        content: [
          { type: 'toolCall', id: 'tc1', name: 'read' },
          { type: 'toolCall', id: 'tc2', name: 'read' },
        ],
      },
    },
    { id: 'r1', type: 'message', message: { role: 'toolResult', toolCallId: 'tc1', content: [] } },
  ];
  assert.deepEqual(findResumePlan(danglingTool), { canResume: true, targetEntryId: 'u1', needsBranch: true });

  // 4. First-call failure right after user message -> branches to u1
  const firstCallErr = [
    { id: 'u1', type: 'message', message: { role: 'user', content: 'hi' } },
    { id: 'a1', type: 'message', message: { role: 'assistant', stopReason: 'error', content: [] } },
  ];
  assert.deepEqual(findResumePlan(firstCallErr), { canResume: true, targetEntryId: 'u1', needsBranch: true });

  // 5. Compaction followed by error -> preserves compaction checkpoint
  const compactedErr = [
    { id: 'u1', type: 'message', message: { role: 'user', content: 'hi' } },
    { id: 'cmp1', type: 'compaction', summary: 'summary' },
    { id: 'a1', type: 'message', message: { role: 'assistant', stopReason: 'error', content: [] } },
  ];
  assert.deepEqual(findResumePlan(compactedErr), { canResume: true, targetEntryId: 'cmp1', needsBranch: true });

  // 6. Cleanly completed assistant reply -> refuses to rewind completed turn
  const completed = [
    { id: 'u1', type: 'message', message: { role: 'user', content: 'hi' } },
    { id: 'a1', type: 'message', message: { role: 'assistant', stopReason: 'stop', content: [{ type: 'text', text: 'done' }] } },
  ];
  assert.deepEqual(findResumePlan(completed), { canResume: false, reason: 'already_complete' });
});

test('host resume continues mid-run from last completed toolResult without replaying user prompt or losing earlier steps', async () => {
  let callIndex = 0;
  const fixture = await hostFixture({
    init: () => ({ pagedHistory: true }),
    config: {
      cacheWarming: 'off',
      nextSuggestion: false,
      retryAttempts: 0,
    },
    async setup(root, { mkdir, writeFile, join }) {
      await mkdir(join(root, 'workspace'), { recursive: true });
      await writeFile(join(root, 'workspace', 'clue.txt'), 'secret-checkpoint-42', 'utf8');
    },
    respond(res) {
      callIndex++;
      if (callIndex === 1) {
        // Step 1: Model invokes Pi native `read` tool on clue.txt
        res.end(
          'data: ' + JSON.stringify({
            id: 'c1',
            object: 'chat.completion.chunk',
            model: 'test',
            choices: [{
              index: 0,
              delta: {
                role: 'assistant',
                tool_calls: [{
                  index: 0,
                  id: 'call_read_1',
                  type: 'function',
                  function: { name: 'read', arguments: JSON.stringify({ path: 'clue.txt' }) },
                }],
              },
              finish_reason: 'tool_calls',
            }],
          }) + '\n\ndata: [DONE]\n\n',
        );
        return;
      }
      if (callIndex === 2) {
        // Step 2: Network/upstream failure right AFTER tool execution completed!
        res.statusCode = 502;
        res.setHeader('Content-Type', 'application/json');
        res.end(JSON.stringify({ error: { message: 'Simulated TLS reset (ECONNRESET)' } }));
        return;
      }
      // Step 3 (after resume): finish cleanly
      finishReply(res, 'Resumed cleanly with secret-checkpoint-42!');
    },
  });

  try {
    const failedRun = await fixture.request('prompt', { text: 'Read clue.txt and summarize it.' });
    assert.equal(callIndex, 2);
    assert.equal(failedRun.lastAssistantError?.stopReason, 'error');

    // Now click Retry -> sends `resume`, NOT `navigate` + re-prompt!
    const resumed = await fixture.request('resume');
    assert.equal(resumed.resumed, true);
    assert.equal(resumed.lastAssistantError, null);
    assert.equal(callIndex, 3);
    assert.ok(fixture.events.some(e => e.type === 'resume_started'), 'expected resume_started event');

    // Inspect exact messages sent to LLM on the resumed request #3:
    const resumedReqMessages = fixture.requests[2].messages;
    const userMsgs = resumedReqMessages.filter(m => m.role === 'user');
    const toolMsgs = resumedReqMessages.filter(m => m.role === 'tool');
    assert.equal(userMsgs.length, 1, 'user message must NOT be duplicated');
    assert.equal(toolMsgs.length, 1, 'completed toolResult from step 1 MUST be preserved');
    assert.match(JSON.stringify(toolMsgs[0].content), /secret-checkpoint-42/);

    // Final branch history has clean [user, assistant(toolCall), toolResult, assistant(final)] with zero error turns
    const roles = resumed.historyMessages
      .filter(m => m.role !== 'system')
      .map(m => m.role);
    assert.deepEqual(roles, ['user', 'assistant', 'toolResult', 'assistant']);
    assert.equal(
      resumed.historyMessages.some(m => m.role === 'assistant' && m.stopReason === 'error'),
      false,
    );

    // Calling resume once the turn has already completed cleanly must be a safe no-op
    const noop = await fixture.request('resume');
    assert.equal(noop.resumed, false);
    assert.equal(noop.reason, 'already_complete');
    assert.equal(callIndex, 3);
  } finally {
    await fixture.close();
  }
});

test('host resume works across host restart and model switch on persisted sessionFile', async () => {
  const { spawn } = await import('node:child_process');
  const { createInterface } = await import('node:readline');
  const { fileURLToPath } = await import('node:url');
  const { createServer } = await import('node:http');
  const { listenFetchTestServer } = await import('./fixture-http.mjs');

  let stage = 0;
  const fixture = await hostFixture({
    init: () => ({ pagedHistory: true }),
    config: {
      modelId: 'model-a',
      cacheWarming: 'off',
      nextSuggestion: false,
      retryAttempts: 0,
    },
    async setup(root, { mkdir, writeFile, join }) {
      await mkdir(join(root, 'workspace'), { recursive: true });
      await writeFile(join(root, 'workspace', 'clue.txt'), 'persisted-step-99', 'utf8');
    },
    respond(res) {
      stage++;
      if (stage === 1) {
        res.end(
          'data: ' + JSON.stringify({
            id: 'c1',
            object: 'chat.completion.chunk',
            model: 'model-a',
            choices: [{
              index: 0,
              delta: {
                role: 'assistant',
                tool_calls: [{
                  index: 0,
                  id: 'call_read_persist',
                  type: 'function',
                  function: { name: 'read', arguments: JSON.stringify({ path: 'clue.txt' }) },
                }],
              },
              finish_reason: 'tool_calls',
            }],
          }) + '\n\ndata: [DONE]\n\n',
        );
        return;
      }
      // Fail on model-a after tool execution
      res.statusCode = 402;
      res.setHeader('Content-Type', 'application/json');
      res.end(JSON.stringify({ error: { message: 'Insufficient balance on model-a' } }));
    },
  });

  // Start a second mock server for model-b after restarting host on the exact same sessionFile
  const modelBRequests = [];
  const serverB = createServer(async (req, res) => {
    let body = '';
    for await (const part of req) body += part;
    modelBRequests.push(JSON.parse(body));
    res.setHeader('Content-Type', 'text/event-stream');
    finishReply(res, 'Finished on model-b using persisted-step-99!');
  });
  await listenFetchTestServer(serverB);

  let childB;
  try {
    const failed = await fixture.request('prompt', { text: 'Read clue.txt then reply.' });
    assert.equal(failed.lastAssistantError?.stopReason, 'error');
    const sessionFile = failed.sessionFile;
    assert.ok(sessionFile);

    // Shut down host #1 (model-a), keep root directory intact until close()
    await fixture.request('shutdown');

    // Boot fresh host #2 pointed at model-b and the saved sessionFile
    childB = spawn(process.execPath, [fileURLToPath(new URL('../host.mjs', import.meta.url))], {
      stdio: ['pipe', 'pipe', 'pipe'],
    });
    const linesB = createInterface({ input: childB.stdout });
    const pendingB = new Map();
    let sessionIdB, seqB = 0;
    const sendB = fields => childB.stdin.write(JSON.stringify({ protocol: 1, workspaceId: 'fixture', sessionId: sessionIdB, ...fields }) + '\n');
    linesB.on('line', line => {
      const ev = JSON.parse(line);
      if (ev.type === 'ready') sessionIdB = ev.sessionId;
      if (ev.type === 'request_permit') sendB({ type: 'permit_result', requestId: ev.requestId });
      if (['ready', 'response', 'error'].includes(ev.type) && pendingB.has(ev.id)) {
        const p = pendingB.get(ev.id);
        pendingB.delete(ev.id);
        ev.type === 'error' ? p.reject(new Error(ev.message)) : p.resolve(ev);
      }
    });
    const reqB = (type, fields = {}) => new Promise((resolve, reject) => {
      const id = String(++seqB);
      pendingB.set(id, { resolve, reject });
      sendB({ id, type, ...fields });
    });

    const { join } = await import('node:path');
    await reqB('init', {
      cwd: join(fixture.root, 'workspace'),
      agentDir: join(fixture.root, 'agent'),
      sessionFile,
      pagedHistory: true,
      systemPrompt: 'Synthetic Studio test; do not call real services.',
      config: {
        providerId: 'test',
        modelId: 'model-b',
        protocol: 'openaiChatCompletions',
        tools: true,
        baseUrl: 'http://127.0.0.1:' + serverB.address().port,
        cacheWarming: 'off',
        nextSuggestion: false,
        retryAttempts: 0,
      },
    });

    const resumedB = await reqB('resume');
    assert.equal(resumedB.resumed, true);
    assert.equal(resumedB.lastAssistantError, null);
    assert.equal(modelBRequests.length, 1);
    assert.equal(modelBRequests[0].model, 'model-b');
    const toolMsgs = modelBRequests[0].messages.filter(m => m.role === 'tool');
    assert.equal(toolMsgs.length, 1);
    assert.match(JSON.stringify(toolMsgs[0].content), /persisted-step-99/);

    await reqB('shutdown');
    linesB.close();
  } finally {
    childB?.kill();
    serverB.closeAllConnections();
    await new Promise(resolve => serverB.close(resolve));
    await fixture.close();
  }
});
