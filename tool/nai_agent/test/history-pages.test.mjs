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
  for (let i = 0; i < 55; i++) {
    const content = i === 2
      ? [{ type: 'text', text: 'q2' }, { type: 'image', mimeType: 'image/png', data: 'A'.repeat(500000) }]
      : 'q' + i;
    append('u' + i, 'message', { message: { role: 'user', content, timestamp: time + i * 2 } });
    append('a' + i, 'message', { message: { role: 'assistant', content: [{ type: 'text', text: 'a' + i }],
      api: 'openai-completions', provider: 'test', model: 'test', usage, stopReason: 'stop', timestamp: time + i * 2 + 1 } });
    if ([4, 17, 28, 48].includes(i)) {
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
    assert.equal(users(f.ready), 24);
    assert.equal(f.ready.historyCursor, 'u31');
    assert.equal(f.ready.historyUserOffset, 31);
    assert.equal(f.ready.stats.userMessages, 55);
    const earlier = await f.request('history_page', { before: f.ready.historyCursor });
    assert.equal(users(earlier), 24);
    assert.equal(earlier.historyCursor, 'u7');
    const oldest = await f.request('history_page', { before: earlier.historyCursor });
    assert.equal(users(oldest), 7);
    assert.equal(oldest.historyCursor, null);
    const pages = [oldest, earlier, f.ready];
    assert.deepEqual(pages.flatMap(p => p.historyMessages.filter(m => m.role === 'compactionSummary').map(m => m.summary)),
      ['summary 4', 'summary 17', 'summary 28', 'summary 48']);
    assert.deepEqual(pages.flatMap(p => p.entries.map(e => e.id)), rows.filter(e => e.type === 'message').map(e => e.id));
    assert.equal(oldest.historyMessages.find(m => Array.isArray(m.content) && m.content[1]?.type === 'image').content[1].data.length, 500000);
    assert.equal(f.requests.length, 0);
    t.diagnostic(`first payload ${JSON.stringify(f.ready).length} bytes, oldest image page ${JSON.stringify(oldest).length} bytes`);

    const reply = await f.request('prompt', { text: 'new question' });
    assert.equal(reply.historyCursor, 'u32');
    assert.equal(reply.historyMessages.at(-1).content[0].text, 'new answer');
    assert.match(JSON.stringify(f.requests[0].messages), /summary 48/);
    assert.doesNotMatch(JSON.stringify(f.requests[0].messages), /summary 28|"q2"/);
    const branch = await f.request('navigate', { entryId: 'u15' });
    assert.equal(users(branch), 15);
    assert.equal(branch.historyCursor, null);
    await assert.rejects(f.request('history_page', { before: 'u31' }), /current branch/);
  } finally { await f.close(); }
});
