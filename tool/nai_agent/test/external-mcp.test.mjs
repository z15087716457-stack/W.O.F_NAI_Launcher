import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { createInterface } from 'node:readline';
import { once } from 'node:events';
import { studioTools } from '../lib/studio-tools.mjs';
import { domainTools } from '../lib/domain-tools.mjs';

async function fixture(run, options = []) {
  const child = spawn(process.execPath, ['external-mcp.mjs', ...options, '--discovery', '.runs/missing-external-discovery.json'], { stdio: ['pipe','pipe','pipe'] });
  const pending = [], queued = [];
  let stderr = '';
  child.stderr.setEncoding('utf8').on('data', value => { stderr += value; });
  const lines = createInterface({ input: child.stdout });
  lines.on('line', line => { const value = JSON.parse(line); if (pending.length) pending.shift()(value); else queued.push(value); });
  const next = () => queued.length ? Promise.resolve(queued.shift()) : new Promise(resolve => pending.push(resolve));
  const send = value => { child.stdin.write(JSON.stringify(value) + '\n'); return next(); };
  try { await run(send, child, next); }
  finally {
    child.stdin.end();
    const [code] = await once(child, 'exit');
    assert.equal(code, 0); assert.equal(stderr, ''); lines.close();
  }
}
test('stdio initialization and listing are offline and only advertise supported operations', async () => fixture(async send => {
  const init = await send({ jsonrpc:'2.0', id:1, method:'initialize', params:{ protocolVersion:'2025-11-25' } });
  assert.equal(init.result.protocolVersion, '2025-11-25');
  assert.deepEqual(init.result.capabilities, { tools:{}, resources:{} });
  assert.match(init.result.instructions, /^Use studio_session/);
  assert.doesNotMatch(init.result.instructions, /Enabled Studio skills/);
  const list = await send({ jsonrpc:'2.0', id:2, method:'tools/list' });
  const native = studioTools(() => {}, [...domainTools.map(t => t.name), 'ask_user']);
  const business = list.result.tools.filter(t => !['studio_session', 'studio_skills'].includes(t.name));
  const restricted = ['image_generate','image_cloud'];
  for (const t of business) {
    const internal = native.find(tool => tool.name === t.name);
    if (restricted.includes(t.name)) {
      assert.ok(!t.inputSchema.properties.action.enum.includes('run'));
      assert.ok(!t.inputSchema.properties.quote_id);
      assert.match(t.description, /manually in Studio/);
    } else {
      assert.deepEqual(t.inputSchema, JSON.parse(JSON.stringify(internal.parameters)));
    }
  }
  assert.ok(!business.some(t => t.name === 'generation_run'));
  assert.equal(business.length, 28);
  assert.ok(!business.some(t=>['image_tool','explore_manage'].includes(t.name)));
  for (const name of [...restricted,'image_tool']) {
    const blocked = await send({ jsonrpc:'2.0', id:3, method:'tools/call', params:{name, arguments:{action:'run', quote_id:'untrusted'}} });
    assert.equal(blocked.result.isError,true);
    assert.match(blocked.result.content[0].text,/manually in Studio/);
  }
  assert.ok(business.some(tool => tool.name === 'online_gallery'));
  assert.ok(!business.some(t => ['read','write','edit','bash','agent_manage'].includes(t.name)));
}));
test('Studio home exposes a small offline map and loads individual schemas on demand', async () => fixture(async send => {
  let id = 0;
  const rpc = (method, params = {}) => send({jsonrpc:'2.0',id:++id,method,params});
  const guide = args => rpc('tools/call', {name:'studio_guide',arguments:args});
  const init = await rpc('initialize');
  assert.match(init.result.instructions, /studio_guide/);
  assert.doesNotMatch(init.result.instructions, /game_edit|novel_edit_lines/);
  assert.deepEqual((await rpc('tools/list')).result.tools.map(t => t.name),
    ['studio_session','studio_workbench','studio_guide','studio_call']);
  const pages = (await rpc('resources/list')).result.resources;
  assert.equal(pages.length, 6);
  for (const page of pages) {
    const response = await rpc('resources/read', {uri:page.uri});
    assert.ok(response.result.contents[0].text.length > 0);
  }
  assert.match((await guide({topic:'routes'})).result.content[0].text, /text.workshop/);
  assert.deepEqual(JSON.parse((await guide({tool:'game_edit'})).result.content[0].text).inputSchema.required,
    ['project_id', 'revision', 'reason', 'ops']);
  for (const args of [{topic:'../package.json'}, {tool:'generation_run'}, {tool:'game_delegate'}]) {
    assert.equal((await guide(args)).result.isError, true);
  }
  assert.ok((await rpc('resources/read',{uri:'file:///private'})).error);
  const denied = await rpc('tools/call', {name:'studio_call', arguments:{name:'generation_run'}});
  assert.equal(denied.result.isError,true);
  assert.match(denied.result.content[0].text,/Unknown Studio tool/);
}, ['--target','studio']));
test('CLI help, list and schema run offline without entering MCP mode', async () => {
  const run = args => new Promise(resolve => {
    const child = spawn(process.execPath, ['external-mcp.mjs', ...args]);
    let out = '', err = '';
    child.stdout.setEncoding('utf8').on('data', value => { out += value; });
    child.stderr.setEncoding('utf8').on('data', value => { err += value; });
    child.on('exit', code => resolve({ code, out, err }));
    child.stdin.end();
  });
  const help = await run(['--help']);
  assert.equal(help.code, 0); assert.match(help.out, /--call TOOL/); assert.match(help.out, /--call studio_skills.*returned keys/); assert.doesNotMatch(help.out, /builtin\//);
  const list = await run(['--list']);
  assert.equal(list.code, 0);
  const names = JSON.parse(list.out).map(t => t.name);
  assert.equal(names.length, 30); assert.ok(names.includes('prompt_set') && names.includes('studio_session'));
  const target = scope => Buffer.from(JSON.stringify({scope, id:'demo', world:'中文'})).toString('base64url');
  for (const [scope, first, size] of [['writing','novel_status',9], ['game','game_read',7]]) {
    const response = await run(['--target', target(scope), '--list']);
    assert.equal(response.code, 0, response.err);
    const tools = JSON.parse(response.out).map(t => t.name);
    assert.equal(tools.length, size);
    assert.ok(tools.includes(first));
    for (const name of ['studio_skills','game_delegate','novel_archivist','studio_context']) assert.ok(!tools.includes(name));
  }
  assert.ok(!names.includes('studio_workbench'));
  const global = JSON.parse((await run(['--target','studio','--list'])).out).map(t=>t.name);
  assert.equal(global.length, 45);
  const home = JSON.parse((await run(['--target','studio','--guide'])).out).text;
  assert.match(home,/routes[.]md/);
  const map = JSON.parse((await run(['--target','studio','--guide','tools'])).out).text;
  for (const name of global) assert.ok(map.includes('`' + name + '`'), name);
  assert.equal((await run(['--target','studio','--guide','../package.json'])).code,1);
  assert.equal(new Set(global).size, global.length);
  for (const name of [...names,'studio_workbench','game_read','game_edit','novel_write_file']) assert.ok(global.includes(name));
  for (const name of ['game_delegate','generation_run','agent_manage','novel_archivist','read','write','bash']) assert.ok(!global.includes(name));
  const studioSchema = async name => JSON.parse((await run(['--target','studio','--schema',name])).out).inputSchema;
  assert.deepEqual((await studioSchema('studio_workbench')).properties.action.enum, ['list','open','create']);
  assert.ok((await studioSchema('game_edit')).required.includes('project_id'));
  assert.ok(!(await studioSchema('game_trial')).properties.mode.enum.includes('blind'));
  const edit = await studioSchema('novel_edit_lines');
  for (const field of ['project_id','active_book','version']) assert.ok(edit.required.includes(field));
  const patch = JSON.parse((await run(['--target',target('writing'),'--schema','novel_edit_lines'])).out);
  assert.ok(patch.inputSchema.required.includes('version'));
  const trial = JSON.parse((await run(['--target',target('game'),'--schema','game_trial'])).out);
  assert.ok(!trial.inputSchema.properties.mode.enum.includes('blind'));
  assert.notEqual((await run(['--target', 'bad', '--list'])).code, 0);
  const schema = JSON.parse((await run(['--schema', 'prompt_set'])).out);
  assert.equal(schema.name, 'prompt_set'); assert.equal(schema.inputSchema.type, 'object');
  assert.match(schema.description, /empty fields clear/);
  const missing = await run(['--schema', 'nope']);
  assert.equal(missing.code, 1); assert.match(missing.err, /--list/);
  const badTool = await run(['--session-file', 'nonexistent-session.json', '--call', 'nope']);
  assert.equal(badTool.code, 1); assert.match(badTool.err, /Unknown Studio tool/);
  const badArgs = await run(['--session-file', 'nonexistent-session.json', '--call', 'studio_skills', '--args', '{broken']);
  assert.equal(badArgs.code, 1); assert.ok(badArgs.err.trim().length > 0);
});
test('missing Studio connection is a visible tool error; unknown methods use JSON-RPC errors', async () => fixture(async send => {
  const value = await send({ jsonrpc:'2.0', id:3, method:'tools/call', params:{ name:'studio_context', arguments:{} } });
  assert.equal(value.result.isError,true); assert.match(value.result.content[0].text,/ENOENT/);
  const unknown = await send({ jsonrpc:'2.0', id:4, method:'not-a-method' });
  assert.equal(unknown.error.code,-32601);
}));
test('malformed input returns protocol errors and notifications do not corrupt stdout', async () => fixture(async (send, child, next) => {
  const invalid = await send(null); assert.equal(invalid.error.code,-32600);
  child.stdin.write('{broken\n'); assert.equal((await next()).error.code,-32700);
  child.stdin.write(JSON.stringify({jsonrpc:'2.0',method:'notifications/initialized'})+'\n');
  const pong = await send({jsonrpc:'2.0',id:5,method:'ping'}); assert.deepEqual(pong.result,{});
}));
test('session status and end work before a bridge connection exists', async () => fixture(async send => {
  for (const action of ['status','end']) {
    const response = await send({jsonrpc:'2.0',id:action,method:'tools/call',params:{name:'studio_session',arguments:{action}}});
    assert.deepEqual(JSON.parse(response.result.content[0].text),{connected:false});
  }
}));
