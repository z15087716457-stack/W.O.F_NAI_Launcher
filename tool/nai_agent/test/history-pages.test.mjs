import test from 'node:test';
import assert from 'node:assert/strict';
import { hostFixture, finishReply } from './fixture-host.mjs';

test('reopen sends recent turns, pages the same branch and leaves Pi context intact', async t => {
  const date = '2026-11-30T00:00:00.000Z';
  const time = Date.parse(date);
  const rows = [{ type: 'session', version: 3, id: 'paged', timestamp: date }];
  let parentId = null;
  const append = (id, type, fields) => {
    rows.push({ type, id, parentId, timestamp: date, ...fields });
    parentId = id;
  };
  const usage = { input: 1, output: 1, cacheRead: 0, cacheWrite: 0, totalTokens: 2,
    cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0 } };
  for (let i = 0; i < 85; i++) {
    const content = i === 2
      ? [{ type: 'text', text: 'q2' }, { type: 'image', mimeType: 'image/png', data: 'A'.repeat(500000) }]
      : 'q' + i;
    append('u' + i, 'message', { message: { role: 'user', content, timestamp: time + i * 2 } });
    append('a' + i, 'message', { message: { role: 'assistant', content: [{ type: 'text', text: 'a' + i }],
      api: 'openai-completions', provider: 'test', model: 'test', usage, stopReason: 'stop', timestamp: time + i * 2 + 1 } });
    if (i === 3) {
      append('r3', 'message', { message: { role: 'toolResult', toolName: 'ask_user',
        toolCallId: 'fixture-question', timestamp: time + i * 2 + 1, isError: false,
        content: [], details: { status: 'answered', answers: [{ question: 'Old question', answer: 'Old answer' }] } } });
    }
    if ([4, 42, 58, 78].includes(i)) {
      append('c' + i, 'compaction', { summary: 'summary ' + i, firstKeptEntryId: 'u' + (i - 1), tokensBefore: 100 });
    }
  }
  const f = await hostFixture({ config: { nextSuggestion: false, contextWindow: 100000 },
    init: (root, join) => ({ pagedHistory: true, sessionFile: join(root, 'agent', 'sessions', 'paged.jsonl') }),
    respond: res => finishReply(res, 'new answer'),
    setup: async (root, { mkdir, writeFile, join }) => {
      await mkdir(join(root, 'agent', 'sessions'), { recursive: true });
      await mkdir(join(root, 'workspace'), { recursive: true });
      rows[0].cwd = join(root, 'workspace');
      await writeFile(join(root, 'agent', 'sessions', 'paged.jsonl'), rows.map(row => JSON.stringify(row)).join('\n') + '\n');
    },
  });
  try {
    const users = page => page.historyMessages.filter(m => m.role === 'user').length;
    assert.equal(users(f.ready), 43);
    assert.deepEqual(f.ready.historyMessages.filter(m => m.role === 'compactionSummary').map(m => m.entryId),
      ['c42', 'c58', 'c78']);
    assert.equal(f.ready.historyCursor, 'u42');
    assert.equal(f.ready.historyUserOffset, 42);
    assert.equal(f.ready.historyWindow.historyCursor, 'u42');
    assert.equal(f.ready.stats.userMessages, 85);
    const { historyIndex: index } = await f.request('history_index');
    assert.equal(index.filter(item => item.kind === 'user').length, 85);
    assert.deepEqual(index.filter(item => item.kind === 'compaction').map(item => item.entryId),
      ['c4', 'c42', 'c58', 'c78']);
    assert.match(JSON.stringify(index.find(item => item.entryId === 'u2')), /"images":true/);
    assert.deepEqual(index.find(item => item.entryId === 'r3').answers,
      [{ question: 'Old question', answer: 'Old answer' }]);
    assert.ok(JSON.stringify(index).length < 20000);
    const around = await f.request('history_around', { entryId: 'u2' });
    assert.equal(around.entries[0].id, 'u2');
    assert.equal(users(around), 12);
    assert.equal(around.historyCursor, 'u2');
    const compacted = await f.request('history_around', { entryId: 'c4' });
    assert.equal(compacted.entries[0].id, 'u4');
    assert.ok(compacted.historyMessages.some(item => item.entryId === 'c4'));
    const earlier = await f.request('history_page', { before: f.ready.historyCursor });
    assert.equal(users(earlier), 24);
    assert.equal(earlier.historyCursor, 'u18');
    const oldest = await f.request('history_page', { before: earlier.historyCursor });
    assert.equal(users(oldest), 18);
    assert.equal(oldest.historyCursor, null);
    const pages = [oldest, earlier, f.ready];
    assert.deepEqual(pages.flatMap(p => p.historyMessages.filter(m => m.role === 'compactionSummary').map(m => m.summary)),
      ['summary 4', 'summary 42', 'summary 58', 'summary 78']);
    assert.deepEqual(pages.flatMap(p => p.entries.map(e => e.id)), rows.filter(e => e.type === 'message').map(e => e.id));
    assert.equal(oldest.historyMessages.find(m => Array.isArray(m.content) && m.content[1]?.type === 'image').content[1].data.length, 500000);
    assert.equal(f.requests.length, 0);
    t.diagnostic(`first payload ${JSON.stringify(f.ready).length} bytes, oldest image page ${JSON.stringify(oldest).length} bytes`);

    const reply = await f.request('prompt', { text: 'new question' });
    assert.equal(reply.historyCursor, 'u42');
    assert.equal(reply.historyMessages.at(-1).content[0].text, 'new answer');
    assert.match(JSON.stringify(f.requests[0].messages), /summary 78/);
    assert.doesNotMatch(JSON.stringify(f.requests[0].messages), /summary 58|"q2"/);
    const branch = await f.request('navigate', { entryId: 'u15' });
    assert.equal(users(branch), 15);
    assert.equal(branch.historyCursor, null);
    await assert.rejects(f.request('history_page', { before: 'u42' }), /current branch/);
    await assert.rejects(f.request('history_around', { entryId: 'c42' }), /current branch/);
    const branchedIndex = await f.request('history_index');
    assert.equal(branchedIndex.historyIndex.filter(item => item.kind === 'user').length, 15);
  } finally { await f.close(); }
});
