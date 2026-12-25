import { listenFetchTestServer } from './fixture-http.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, mkdir, writeFile, readFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { createServer } from 'node:http';
import { createStudioSession } from '../lib/session.mjs';
import { validateStudioMcp } from '../lib/mcp.mjs';
import { createNaiInteractionExtension } from '../lib/extensions/interaction.mjs';

async function fixture(code, options = {}) {
  await mkdir('.runs', { recursive: true });
  const root = resolve(await mkdtemp('.runs/mcp-'));
  const requests = [], calls = [];
  const server = createServer(async (req, res) => {
    const chunks = []; for await (const c of req) chunks.push(c);
    const body = JSON.parse(Buffer.concat(chunks)); requests.push(body);
    res.writeHead(200, { 'content-type': 'text/event-stream' });
    const sse = delta => res.write('data: ' + JSON.stringify({ id: 'test', object: 'chat.completion.chunk',
      choices: [{ index: 0, delta, finish_reason: null }] }) + '\n\n');
    sse({ role: 'assistant' });
    if (requests.length === 1) sse({ tool_calls: [{ index: 0, id: 'script', type: 'function',
      function: options.firstTool ?? { name: 'codemode', arguments: JSON.stringify({ code }) } }] });
    else sse({ content: 'Completed.' });
    res.write('data: ' + JSON.stringify({ id: 'test', object: 'chat.completion.chunk',
      choices: [{ index: 0, delta: {}, finish_reason: requests.length === 1 ? 'tool_calls' : 'stop' }] }) + '\n\n');
    res.end('data: [DONE]\n\n');
  });
  await listenFetchTestServer(server);
  const input = {
    cwd: join(root, 'workspace'), agentDir: join(root, 'agent'), systemPrompt: 'NAI Agent.',
    config: { providerId: 'synthetic', modelId: 'synthetic', tools: true,
      protocol: 'openaiChatCompletions', baseUrl: 'http://127.0.0.1:' + server.address().port, apiKey: 'model-secret' },
    extraToolNames: ['ask_user', 'snapshot'],
    executeTool: async (name, id, params, signal) => {
      if (name === '_nai_extension_ui' && params.kind === 'tool_approval')
        return { content: [{ type: 'text', text: JSON.stringify({ status: 'answered', value: params.options[0] }) }] };
      calls.push({ name, id, params });
      return options.execute ? options.execute(name, id, params, signal)
        : { content: [{ type: 'text', text: name }], details: { name, params } };
    }, ...options.session,
  };
  const created = await createStudioSession(input);
  return { ...created, requests, calls, root, input, closeRuntime: created.close,
    result: () => created.session.messages.find(m => m.role === 'toolResult'),
    async close() { await created.close(); server.closeAllConnections(); await new Promise(r => server.close(r)); },
  };
}

test('self management is discoverable with business MCP disabled and keeps seven default tools', async () => {
  const f = await fixture("text(await tools.agent_manage({resource:'settings'}));", {session:{mcp:{builtinEnabled:false}}});
  try {
    await f.session.prompt('Read Agent settings');
    assert.match(f.requests[0].messages[0].content, /mcp__nai_studio is unavailable/);
    assert.equal(f.calls[0].name,'agent_manage');
    assert.equal(f.calls[0].params.resource,'settings');
    assert.deepEqual(f.requests[0].tools.map(t => t.function.name).sort(),
      ['read','write','edit','bash','studio_context','ask_user','codemode'].sort());
    assert.ok(!f.result().isError);
  } finally { await f.close(); }
});

test('readonly blocks self-management changes through the same Pi permission hook', async () => {
  const f = await fixture("text(await tools.agent_manage({resource:'mcp',action:'add',name:'new',changes:{url:'https://never.invalid'}}));");
  try {
    f.setPermissionMode('readonly');
    await f.session.prompt('Read only test');
    assert.equal(f.calls.filter(c => c.name === 'agent_manage').length,0);
    assert.match(JSON.stringify(f.result()),/read.only|blocked|not allowed/i);
  } finally { await f.close(); }
});

test('only seven entry tools declared; official discovery and dependent MCP calls work in one sandbox', async () => {
  const f = await fixture(`
    text(await searchTools('patch draft', {namespace:'mcp__nai_studio'}));
    text(await describeTool('mcp__nai_studio__prompt_update'));
    const state = await tools.studio_context({scope:'draft'});
    const change = await tools.mcp__nai_studio__prompt_update({changes:{prompt:'new'},expected:{prompt:'v1'}});
    text(change.structuredContent);
    store('done', true);
  `);
  try {
    const events = [];
    f.session.subscribe(event => events.push(event));
    await f.session.prompt('perform test');
    assert.deepEqual(f.requests[0].tools.map(t => t.function.name).sort(),
      ['read','write','edit','bash','studio_context','ask_user','codemode'].sort());
    assert.ok(!JSON.stringify(f.requests[0].tools).includes('mcp__nai_studio__prompt_update'));
    assert.deepEqual(f.calls.map(c => c.name), ['studio_context', 'prompt_update']);
    assert.match(JSON.stringify(f.result()), /mcp__nai_studio__prompt_update/);
    assert.match(JSON.stringify(f.result()), /Script completed/);
    assert.ok(f.calls[1].id.includes('/'));
    assert.match(await readFile(f.session.sessionFile, 'utf8'), /codemode-store/);
    assert.equal(f.requests.length, 2);
    assert.equal(events.find(event => event.type === 'agent_settled').aborted, false);
    const end = events.find(event => event.type === 'tool_execution_end' && event.toolName === 'codemode');
    assert.ok(Number.isFinite(end.durationMs) && end.durationMs >= 0);
    assert.equal(f.result().durationMs, end.durationMs);
  } finally { await f.close(); }
});

test('model-only questions cannot be nested and MCP errors remain structured', async () => {
  const f = await fixture(`
    text(await searchTools('ask_user'));
    try { await tools.ask_user({questions:[]}); } catch(e) { text('blocked:' + e.message); }
    const result = await tools.mcp__nai_studio__prompt_update({changes:{},expected:{}});
    text({isError:result.isError, error:result.structuredContent.error});
  `, { execute: async () => { throw new Error('version conflict'); } });
  try {
    await f.session.prompt('perform test');
    assert.deepEqual(f.calls.map(c => c.name), ['prompt_update']);
    assert.match(JSON.stringify(f.result()), /blocked/);
    assert.match(JSON.stringify(f.result()), /version conflict/);
    assert.match(JSON.stringify(f.result()), /isError/);
  } finally { await f.close(); }
});

test('native history is discoverable on demand without changing the seven entry tools', async () => {
  const f=await fixture(`
    text(await searchTools('session_history'));
    text(await tools.session_history({action:'search',query:'Exact earlier wording'}));
  `);
  try {
    f.manager.appendMessage({role:'user',timestamp:1,content:'Exact earlier wording model-secret'});
    await f.session.prompt('perform history test');
    assert.deepEqual(f.requests[0].tools.map(tool=>tool.function.name).sort(),
      ['read','write','edit','bash','studio_context','ask_user','codemode'].sort());
    assert.match(JSON.stringify(f.result()),/Exact earlier wording/);
    assert.doesNotMatch(JSON.stringify(f.result()),/model-secret/);
    assert.equal(f.calls.length,0);
  } finally {await f.close();}
});

test('CodeMode retains native image artifacts in official Pi history without dumping nested results to the model', async () => {
  const f = await fixture('const result=await tools.mcp__nai_studio__snapshot({action:"list"}); text(result.isError);', {
    execute: async () => ({ content:[{type:'text',text:'native-large-result'}],
      details:{ok:true,artifacts:[{type:'image',path:'outputs/image.png'}]} }),
  });
  try {
    await f.session.prompt('perform test');
    assert.equal(f.result().details.artifacts[0].path,'outputs/image.png');
    assert.ok(!(f.result().content.map(block=>block.text??'').join('')).includes('native-large-result'));
    const entries=(await readFile(f.session.sessionFile,'utf8')).trim().split('\n').map(line=>JSON.parse(line));
    const message=entries.find(entry=>entry.message?.role==='toolResult').message;
    assert.equal(message.details.artifacts[0].path,'outputs/image.png');
  } finally {await f.close();}
});

test('CodeMode persists prompt diff projections without exposing them in model content', async () => {
  const native = { applied: ['prompt'], backup_path: 'draft-backups/before.json',
    draft: { fields: { prompt: 'new prompt' }, draft_version: 'v1' } };
  const f = await fixture('text(await tools.mcp__nai_studio__prompt_update({changes:{},expected:{}}));', {
    execute: async () => ({ content:[{type:'text',text:'public readback'}], structuredContent:{outcome:'ok'}, details:native }),
  });
  try {
    await f.session.prompt('perform test');
    assert.deepEqual(f.result().details.studio_results[0].draft, native.draft);
    assert.equal(f.result().details.studio_results[0].tool, 'mcp__nai_studio__prompt_update');
    assert.match(JSON.stringify(f.result().content), /public readback/);
    assert.doesNotMatch(JSON.stringify(f.requests[1].messages), /new prompt|draft-backups/);
    const entries=(await readFile(f.session.sessionFile,'utf8')).trim().split('\n').map(line=>JSON.parse(line));
    const message=entries.find(entry=>entry.message?.role==='toolResult').message;
    assert.equal(message.details.studio_results[0].backup_path, native.backup_path);
  } finally { await f.close(); }
});

test('CodeMode persists slim tag/wiki/search/settings/gallery projections with real call ids and undo arguments', async () => {
  const natives = {
    tag_query: { tags: Array.from({length:30}, (_,i) => ({tag:'tag_'+i, category:'general',
      post_count:i, zh:'翻译', definition:'释'.repeat(300), ignored:'private'})) },
    wiki_query: { pages:[{tag:'wiki',found:true,body:'🙂'.repeat(300),translated_body:'full private wiki'}] },
    studio_search: {items:Array.from({length:30}, (_,i) => ({name:'tag_'+i,category:'artist',post_count:i,translation:'翻译',body:'private'}))},
    settings_update: {ok:true, applied_fields:['font_scale'], before:{font_scale:1,ignored:'private'},
      values:{font_scale:1.1,ignored:'private'}, version:'v1', ignored:'private'},
    gallery_collections: {ok:true, action:'collection_add', image_ids:['gallery:1'], image_versions:{'gallery:1':'iv'},
      collection_id:'c',collection_name:'Collection',collection_version:'cv',
      before:{'gallery:1':{favorite:false,collection_ids:[],metadata:'private'}},
      backup:{path:'backups/image.png',file_missing:false,data:'data:image/png;base64,AAAA'}},
    image_read: {ok:true,artifacts:[{type:'image',path:'outputs/image.png'}],image_ids:['image:1']},
    prompt_update: {ok:true,applied:['prompt'],backup_path:'backups/draft.json',draft:{fields:{prompt:'new'},draft_version:'v'}},
  };
  const f = await fixture(`
    await tools.mcp__nai_studio__tag_query({query:'tag'});
    await tools.mcp__nai_studio__wiki_query({tags:['wiki']});
    await tools.mcp__nai_studio__studio_search({source:'tags',query:'tag'});
    await tools.mcp__nai_studio__settings_update({changes:{font_scale:1.1},expected_version:'v0'});
    await tools.mcp__nai_studio__gallery_collections({action:'collection_add',image_ids:['gallery:1'],collection_id:'c'});
    await tools.mcp__nai_studio__image_read({image_id:'image:1'});
    await tools.mcp__nai_studio__prompt_update({changes:{},expected:{}});
    text('done');
  `, {session:{extraToolNames:['tag_query','wiki_query','studio_search','settings_update','gallery_collections']},
    execute:async name => ({content:[{type:'text',text:'private native'}],details:natives[name]})});
  try {
    await f.session.prompt('perform test');
    const projections = f.result().details.studio_results;
    assert.equal(projections.length,7, JSON.stringify(f.result()));
    assert.ok(projections[0].tags, JSON.stringify(projections));
    for (const projection of projections) {
      assert.ok(f.result().details.calls.some(call => call.id === projection.tool_call_id && call.name === projection.tool));
    }
    assert.equal(projections[0].tags.length,24);
    assert.equal([...projections[0].tags[0].definition].length,200);
    assert.equal([...projections[1].pages[0].body].length,200);
    assert.equal(projections[2].items.length,24);
    assert.deepEqual(projections[3].before,{font_scale:1});
    assert.deepEqual(projections[3].values,{font_scale:1.1});
    assert.equal(projections[3].version,'v1');
    assert.deepEqual(projections[4].arguments,{action:'collection_add',image_ids:['gallery:1']});
    assert.deepEqual(projections[4].before,{'gallery:1':{favorite:false,collection_ids:[]}});
    assert.equal(projections[4].collection_id,'c');
    assert.ok(!JSON.stringify(projections).includes('private'));
    assert.ok(!JSON.stringify(projections).includes('base64'));
    assert.ok(!JSON.stringify(f.result().content).includes('private'));
    const entries=(await readFile(f.session.sessionFile,'utf8')).trim().split('\n').map(JSON.parse);
    assert.deepEqual(entries.find(entry=>entry.message?.role==='toolResult').message.details.studio_results, projections);
  } finally { await f.close(); }
});

test('gallery update/file/collection projections retain only native undo and card fields', () => {
  const handlers = new Map();
  createNaiInteractionExtension([]).factory({on:(name,handler)=>handlers.set(name,handler),registerTool:()=>{}});
  for(const action of ['update','delete','restore','move_file','copy_file','collection_add','collection_remove','export']) {
    const collection = action.startsWith('collection');
    const before = {favorite:true,tags:['old'],collection_ids:['old-collection'],metadata:'not needed'};
    const native = {ok:true,scope:'library',image_id:'gallery:1',image_ids:['gallery:1'],
      image_version:'iv',image_versions:{'gallery:1':'iv'},collection_id:'c',collection_name:'Collection',
      collection_version:'cv',source_path:'/library/old/image.png',file_path:'/library/new/image.png',
      before:collection?{'gallery:1':before}:before,backup:{path:'backups/image.png',file_missing:false},
      source_paths:{'gallery:1':'/library/old/image.png'}, file_paths:{'gallery:1':'/library/new/image.png'},
      unchanged_ids:['gallery:2'], unchanged:false,metadata:'not needed'};
    handlers.get('tool_result')({toolName:'mcp__nai_studio__gallery_manage',toolCallId:action,parentToolCallId:'code',
      input:{action,changes:{favorite:false,tags:['new']},target_folder:'/library/new',expected_image_version:'old',
        expected_image_versions:{'gallery:1':'old'}},
      structuredContent:{content:[],structuredContent:native}});
    const projection=handlers.get('tool_result')({toolName:'codemode',toolCallId:'code',details:{}}).details.studio_results[0];
    assert.equal(projection.image_version,'iv');
    assert.equal(projection.source_path,native.source_path);
    assert.deepEqual(projection.source_paths,native.source_paths);
    assert.deepEqual(projection.file_paths,native.file_paths);
    assert.deepEqual(projection.unchanged_ids,native.unchanged_ids);
    assert.equal(projection.collection_id,'c');
    assert.deepEqual(projection.image_versions,native.image_versions);
    assert.deepEqual(projection.backup,native.backup);
    assert.deepEqual(collection?projection.before['gallery:1']:projection.before,
      {favorite:true,tags:['old'],collection_ids:['old-collection']});
    assert.deepEqual(projection.arguments,{action,changes:{favorite:false,tags:['new']},target_folder:'/library/new'});
    assert.ok(!JSON.stringify(projection).includes('not needed'));
  }
});

test('real CodeMode preserves co-occurrence results for the sidebar, not the model', async () => {
  const f = await fixture(`
    await tools.mcp__nai_studio__tag_related({tags:['rain','coat']});
    text('done');
  `, {session:{extraToolNames:['tag_related']},execute:async () => ({
    content:[{type:'text',text:'private raw'}],
    details:{source:'local_cooccurrence',unknown:['coat'],items:[
      {tag:'umbrella',category:'general',post_count:12,translation:'雨伞',score:0.15,support:1,sources:['rain']},
    ]},
  })});
  try {
    await f.session.prompt('perform test');
    const saved = (await readFile(f.session.sessionFile,'utf8')).trim().split('\n').map(JSON.parse);
    const data = saved.find(entry=>entry.message?.role==='toolResult').message;
    const [hit] = data.details.studio_results;
    assert.equal(hit.tool_call_id,(data.nestedCalls?.calls ?? data.details.calls)[0].id);
    assert.equal(hit.items[0].tag,'umbrella');
    assert.equal(hit.items[0].score,0.15);
    assert.deepEqual(hit.items[0].sources,['rain']);
    assert.deepEqual(hit.unknown,['coat']);
    assert.doesNotMatch(JSON.stringify(data.content),/umbrella|private raw/);
  } finally { await f.close(); }
});

test('related and semantic previews retain ranking, coverage and counts without raw paths', () => {
  const events = new Map();
  createNaiInteractionExtension([]).factory({on:(k,f)=>events.set(k,f),registerTool(){}});
  const project = events.get('tool_result');
  const emit = (tool,id,native) => project({toolName:'mcp__nai_studio__'+tool,toolCallId:id,
    parentToolCallId:'parent', input:{source:native.source}, details:{studioNative:native}});
  emit('tag_related','related',{unknown:['unrecognized'],items:Array.from({length:40},(_,i)=>({
    tag:'tag'+i,post_count:i,score:0.3,support:2,sources:['rain','coat'],ignored:'private',
  }))});
  emit('tag_related','empty',{unknown:['seed'],items:[]});
  emit('studio_search','library',{source:'gallery',items:[{
    image_id:'gallery:1',file_path:'C:\\private\\file.png',prompt:'private',
  }]});
  emit('studio_search','blocks',{source:'blocks',partial:true,items:[{
    title:'sky',snippet:'晴'.repeat(250),body:'private',
  }]});
  emit('wiki_query','wiki',{pages:[{tag:'missing',found:false},{tag:'found',body:'water'}]});
  const projected = project({toolName:'codemode',toolCallId:'parent'}).details.studio_results;
  const [related,empty,library,blocks,wiki] = projected;
  assert.equal(related.result_count,40);
  assert.equal(related.items.length,24);
  assert.deepEqual(related.items[0],{tag:'tag0',post_count:0,score:0.3,support:2,sources:['rain','coat']});
  assert.deepEqual(empty.unknown,['seed']);
  assert.equal(empty.result_count,0);
  assert.equal(library.items[0].filename,'file.png');
  assert.equal(blocks.items[0].snippet.length,200);
  assert.equal(blocks.partial,true);
  assert.equal(wiki.result_count,1);
  assert.doesNotMatch(JSON.stringify(projected),/private/);
});

test('Studio projections cap serialized UTF-8 to 64 KiB, evict chips first and never split undo snapshots', () => {
  const handlers = new Map();
  createNaiInteractionExtension([]).factory({on:(name,handler)=>handlers.set(name,handler), registerTool:()=>{}});
  const emit = (name,id,native,input={}) => handlers.get('tool_result')({toolName:'mcp__nai_studio__'+name,
    toolCallId:id,parentToolCallId:'code',input,structuredContent:{content:[],structuredContent:native}});
  emit('settings_update','settings',{ok:true,applied_fields:['font_family'],before:{font_family:'old'},
    values:{font_family:'new'},version:'v'});
  for(let i=0;i<10;i++) emit('tag_query','tag'+i,{tags:Array.from({length:24},()=>({tag:'中'.repeat(1000),
    category:'general',post_count:1,definition:'释'.repeat(300)}))});
  emit('tag_related','related',{items:[{tag:'rain',sources:['cloudy'],support:1}]});
  emit('wiki_query','failed',{ok:false,pages:[{tag:'never',body:'private'}]});
  const details=handlers.get('tool_result')({toolName:'codemode',toolCallId:'code',details:{calls:[]}}).details;
  assert.ok(Buffer.byteLength(JSON.stringify({studio_results:details.studio_results}),'utf8')<=64*1024);
  assert.equal(details.studio_results.find(result=>result.tool_call_id==='settings').version,'v');
  assert.deepEqual(details.studio_results.find(result=>result.tool_call_id==='failed'),
    {tool:'mcp__nai_studio__wiki_query',tool_call_id:'failed',ok:false});
  assert.ok(details.studio_results.flatMap(result=>result.tags??[]).length<240);
  assert.equal(details.studio_results.find(result=>result.tool_call_id==='related').items[0].tag,'rain');
  for(const row of details.studio_results.filter(r=>r.tags)) assert.equal(row.result_count,24);
  emit('settings_update','oversized',{ok:true,applied_fields:['font_family'],before:{font_family:'old'},
    values:{font_family:'中'.repeat(64000)},version:'v'});
  assert.equal(handlers.get('tool_result')({toolName:'codemode',toolCallId:'code',details:{}}),undefined);
  emit('wiki_query','binary-wiki',{pages:[{tag:'safe',body:'A'.repeat(1000)}]});
  const wiki=handlers.get('tool_result')({toolName:'codemode',toolCallId:'code',details:{}}).details;
  assert.equal(wiki.studio_results[0].pages[0].body,undefined);
  emit('gallery_manage','binary',{ok:true,image_id:'gallery:1',before:{tags:['A'.repeat(1000)]}},
    {action:'update',changes:{tags:['data:image/png;base64,AAAA']}});
  assert.equal(handlers.get('tool_result')({toolName:'codemode',toolCallId:'code',details:{}}),undefined);
  emit('gallery_manage','binary-batch',{ok:true,image_ids:['gallery:1'],
    source_paths:{'gallery:1':'data:image/png;base64,AAAA'},file_paths:{'gallery:1':'/safe/image.png'}},
    {action:'move_file',image_ids:['gallery:1']});
  assert.equal(handlers.get('tool_result')({toolName:'codemode',toolCallId:'code',details:{}}),undefined);
  emit('gallery_manage','oversized-batch',{ok:true,image_ids:['gallery:1'],
    source_paths:{'gallery:1':'/old/'+'中'.repeat(32000)},file_paths:{'gallery:1':'/new/image.png'}},
    {action:'move_file',image_ids:['gallery:1']});
  assert.equal(handlers.get('tool_result')({toolName:'codemode',toolCallId:'code',details:{}}),undefined);
  emit('gallery_manage','partial-batch',{ok:false,completed:{image_ids:['gallery:1'],source_paths:{'gallery:1':'private'}}},
    {action:'move_file',image_ids:['gallery:1','gallery:2']});
  assert.deepEqual(handlers.get('tool_result')({toolName:'codemode',toolCallId:'code',details:{}}).details.studio_results,
    [{tool:'mcp__nai_studio__gallery_manage',tool_call_id:'partial-batch',ok:false}]);
});

test('direct and hidden exposures follow Pi loadouts, and disabled servers never start', async () => {
  const f = await fixture('text(await searchTools("snapshot"));', { session: { mcp: {
    builtinExposure: 'direct', mcpServers: { disabled: { command: 'does-not-exist', enabled: false } },
  } } });
  try {
    await f.session.prompt('perform test');
    assert.ok(f.requests[0].tools.some(t => t.function.name === 'mcp__nai_studio__snapshot'));
    assert.ok(!f.session.getAllTools().some(t => t.name.startsWith('mcp__disabled')));
    assert.match(f.requests[0].messages[0].content, /mcp__nai_studio tools directly/);
  } finally { await f.close(); }
  const hidden = await fixture('text(await searchTools("snapshot"));',
    { session: { mcp: { builtinExposure: 'hidden' } } });
  try {
    await hidden.session.prompt('perform test');
    assert.match(hidden.requests[0].messages[0].content, /mcp__nai_studio is unavailable/);
    assert.ok(!hidden.session.getCallableToolNames().some(t => t.startsWith('mcp__nai_studio')));
  } finally { await hidden.close(); }
});

test('invalid and legacy SSE configurations fail before starting any server', () => {
  for (const mcpServers of [
    { 'nai-studio': { command:'node' } },
    { 'a-b': {command:'node'}, 'a_b': {command:'node'} },
    { a: {type:'sse', url:'http://localhost'} },
    { a: {url:'http://localhost', auth:{provider:'studio'}} },
    { a: {command:'node', exposure:'invalid'} },
    { a: {command:'node', toolExposure:{'*':'invalid'}} },
    { a: {url:'http://localhost', oauth:{clientRegistration:'cimd',callbackUrl:'http://localhost/not-callback'}} },
  ]) assert.throws(() => validateStudioMcp({mcpServers}));
  const legacy = validateStudioMcp({mcpServers:{a:{command:'node',exposure:'codemode-deferred'}}});
  assert.equal(legacy.entries[0].config.exposure,'codemode');
});

test('Stop propagates through CodeMode and MCP to the original Studio cancellation token', async () => {
  let entered, cancelled;
  const started = new Promise(resolve => { entered = resolve; });
  const stopped = new Promise(resolve => { cancelled = resolve; });
  const f = await fixture('text(await tools.mcp__nai_studio__snapshot({action:"list"}));', {
    execute: async (_, __, ___, signal) => {
      entered();
      return new Promise((resolve, reject) => {
        const stop = () => { cancelled(); reject(new Error('cancelled')); };
        if (signal.aborted) stop(); else signal.addEventListener('abort', stop, {once:true});
      });
    },
  });
  try {
    const events = [];
    f.session.subscribe(event => events.push(event));
    const run = f.session.prompt('perform test');
    await started;
    await f.session.abort();
    await Promise.race([stopped, new Promise((_,reject) => {
      const timer=setTimeout(()=>reject(new Error('Studio cancellation was not delivered')),2000); timer.unref();
    })]);
    await run;
    assert.equal(f.requests.length, 1);
    assert.equal(f.session.isStreaming, false);
    assert.equal(events.find(event => event.type === 'agent_settled').aborted, true);
  } finally { await f.close(); }
});

test('Pi 1.1 separates CodeMode text items and console output in the next model request', async () => {
  const f = await fixture('text("first"); text({step:2}); console.log("console-line"); text("third");');
  try {
    await f.session.prompt('perform test');
    const output = f.result().content.map(block => block.text ?? '').join('\n');
    assert.match(output, /==> text 1\/3 <==/);
    assert.match(output, /==> text 2\/3 <==/);
    assert.match(output, /==> text 3\/3 <==/);
    assert.match(output, /<console_output>/);
    assert.match(output, /console-line/);
    assert.match(JSON.stringify(f.requests[1]), /==> text 2\/3 <==/);
    const description = f.requests[0].tools.find(tool => tool.function.name === 'codemode').function.description;
    assert.match(description, /async/i);
  } finally { await f.close(); }
});

test('deferred MCP tools loaded by official search remain active after resuming the same Pi session', async () => {
  const f = await fixture('', {
    firstTool: {name:'tool_search', arguments:JSON.stringify({query:'snapshot',limit:1})},
    session: {mcp:{builtinExposure:'deferred'}},
  });
  let resumed;
  try {
    f.session.setActiveToolsByName([...f.session.getActiveToolNames(),'tool_search']);
    await f.session.prompt('perform test');
    assert.match(f.requests[0].messages[0].content, /mcp__nai_studio tools with tool_search/);
    assert.ok(f.requests[1].tools.some(tool => tool.function.name === 'mcp__nai_studio__snapshot'));
    const sessionFile = f.session.sessionFile;
    await f.closeRuntime();
    resumed = await createStudioSession({...f.input, sessionFile});
    // Pi reconnects MCP lazily. The native status command waits for discovery,
    // just like host mcp_command; restoring must never make a model request.
    await resumed.session.prompt('/mcp');
    assert.equal(f.requests.length, 2);
    assert.ok(resumed.session.getActiveToolNames().includes('mcp__nai_studio__snapshot'));
    await resumed.session.prompt('continue');
    assert.ok(f.requests[2].tools.some(tool => tool.function.name === 'mcp__nai_studio__snapshot'));
    await resumed.close();
    for (const mcp of [{builtinEnabled:false},{builtinExposure:'hidden'}]) {
      const restricted = await createStudioSession({...f.input, sessionFile, mcp});
      try {
        await restricted.session.prompt('/mcp');
        assert.ok(!restricted.session.getActiveToolNames().some(name => name.startsWith('mcp__nai_studio__')));
        assert.ok(!restricted.session.getCallableToolNames().some(name => name.startsWith('mcp__nai_studio__')));
      } finally { await restricted.close(); }
    }
  } finally {
    await resumed?.close();
    await f.close();
  }
});

test('shutdown cancels an official MCP OAuth login stalled during local metadata discovery', async () => {
  let metadataEntered;
  const entered = new Promise(resolve => { metadataEntered = resolve; });
  const server = createServer((req,res) => {
    if (req.url === '/metadata') { metadataEntered(); return; }
    if (req.url.startsWith('/.well-known/oauth-protected-resource')) {
      res.writeHead(200, {'content-type':'application/json'});
      res.end(JSON.stringify({resource:base+'/mcp',authorization_servers:[base]}));
      return;
    }
    res.writeHead(401, {'www-authenticate':'Bearer resource_metadata="'+base+'/.well-known/oauth-protected-resource"'});
    res.end();
  });
  await listenFetchTestServer(server);
  const base = 'http://127.0.0.1:'+server.address().port;
  const f = await fixture('', {session:{mcp:{mcpServers:{oauth:{url:base+'/mcp',
    oauth:{clientId:'synthetic-client',authServerMetadataUrl:base+'/metadata'}}}}}});
  try {
    const login = f.session.prompt('/mcp login oauth');
    await Promise.race([entered, new Promise((_,reject) => {
      const timer=setTimeout(()=>reject(new Error('Local OAuth metadata was not requested')),3000);timer.unref();
    })]);
    await f.closeRuntime();
    await login;
    assert.equal(f.requests.length,0);
  } finally {
    await f.close();
    server.closeAllConnections();
    await new Promise(resolve => server.close(resolve));
  }
});

test('official stdio MCP transport, redaction and close reach a real synthetic child', async () => {
  await mkdir('.runs', {recursive:true});
  const root=resolve(await mkdtemp('.runs/mcp-child-')), path=join(root,'server.mjs');
  await writeFile(path, `import {createInterface} from 'node:readline';
    createInterface({input:process.stdin}).on('line', line=>{
      const m=JSON.parse(line); if(m.id===undefined)return;
      const result=m.method==='initialize'?{protocolVersion:m.params.protocolVersion,capabilities:{tools:{}},serverInfo:{name:'fixture',version:'1'}}
        :m.method==='tools/list'?{tools:[{name:'echo',description:'echo',inputSchema:{type:'object',properties:{value:{type:'string'}}}}]}
        :{content:[{type:'text',text:process.env.MCP_TOKEN}],structuredContent:{value:m.params?.arguments?.value}};
      process.stdout.write(JSON.stringify({jsonrpc:'2.0',id:m.id,result})+'\\n');
    });`);
  const f = await fixture(`const result=await tools.mcp__echo__echo({value:'hello'}); text(result);`, {
    session:{mcp:{mcpServers:{echo:{command:process.execPath,args:[path],env:{MCP_TOKEN:'server-secret'}}}}},
  });
  try {
    await f.session.prompt('perform test');
    assert.match(JSON.stringify(f.result()), /hello/);
    assert.match(JSON.stringify(f.result()), /redacted/);
    assert.ok(!(await readFile(f.session.sessionFile, 'utf8')).includes('server-secret'));
  } finally { await f.close(); }
});

test('official Streamable HTTP uses private headers and exposes a server only on demand', async () => {
  const received = [];
  const server = createServer(async (req,res) => {
    if(req.method!=='POST'){ res.writeHead(405); res.end(); return; }
    const chunks=[]; for await(const c of req)chunks.push(c);
    const m=JSON.parse(Buffer.concat(chunks)); received.push({m,auth:req.headers.authorization});
    if(m.id===undefined){res.writeHead(202);res.end();return;}
    const result=m.method==='initialize'?{protocolVersion:m.params.protocolVersion,capabilities:{tools:{}},serverInfo:{name:'http',version:'1'}}
      :m.method==='tools/list'?{tools:[{name:'echo',description:'echo',inputSchema:{type:'object',properties:{}}}]}
      :{content:[{type:'text',text:'http-secret'}],structuredContent:{ok:true}};
    res.writeHead(200,{'content-type':'application/json'});res.end(JSON.stringify({jsonrpc:'2.0',id:m.id,result}));
  });
  await listenFetchTestServer(server);
  const f=await fixture(`text(await tools.mcp__http__echo({}));`,{session:{mcp:{mcpServers:{http:{
    url:'http://127.0.0.1:'+server.address().port+'/mcp',headers:{Authorization:'Bearer http-secret'},
  }}}}});
  try {
    await f.session.prompt('perform test');
    assert.ok(received.some(({m,auth})=>m.method==='tools/call'&&auth==='Bearer http-secret'));
    assert.match(JSON.stringify(f.result()), /redacted/);
    assert.ok(!JSON.stringify(f.requests[0]).includes('http-secret'));
    assert.ok(!(await readFile(f.session.sessionFile,'utf8')).includes('http-secret'));
  } finally {await f.close();server.closeAllConnections();await new Promise(r=>server.close(r));}
});

test('CodeMode preserves structured Studio errors and their recovery context', async () => {
  const failure = {outcome:'blocked', code:'draft_conflict', message:'Read current fields again'};
  const f = await fixture('text(await tools.mcp__nai_studio__prompt_update({changes:{},expected:{}}));', {
    execute: async () => { throw Object.assign(new Error('transport details'), {studioError:failure}); },
  });
  try {
    await f.session.prompt('perform test');
    const content = JSON.stringify(f.result().content);
    assert.match(content,/draft_conflict/);
    assert.match(content,/Read current fields again/);
    assert.doesNotMatch(content,/transport details/);
  } finally { await f.close(); }
});

test('partial edits, per-file status and cancellations preserve facts without adding private fields', () => {
  const handlers = new Map();
  createNaiInteractionExtension([]).factory({on:(name,handler)=>handlers.set(name,handler), registerTool:()=>{}});
  const emit = (name,native,input={}) => handlers.get('tool_result')({toolName:'mcp__nai_studio__'+name,
    toolCallId:name,parentToolCallId:'code',isError:true,input,structuredContent:{structuredContent:{ok:false,...native}}});
  emit('settings_update',{outcome:'partial',code:'failed_readback',applied_fields:['scale'],
    before:{scale:1,unrelated:'private'},values:{scale:2},version:'v'});
  emit('gallery_files',{outcome:'partial',items:[{source_image_id:'gallery:1',target_image_id:'gallery:2',
    file:'saved',index:'pending',metadata:'private'}]}, {action:'copy_file'});
  emit('generation_run',{outcome:'partial',cancelled:true,artifacts:[{path:'outputs/1.png',data:'private'}]});
  emit('studio_search',{outcome:'blocked',code:'search_disabled',reason:'disabled',items:[{tag:'private'}]});
  emit('snapshot',{outcome:'partial',code:'version_conflict',imported_blocks:['archived'],draft_written:false});
  const details=handlers.get('tool_result')({toolName:'codemode',toolCallId:'code',details:{}}).details;
  assert.doesNotMatch(JSON.stringify(details),/private/);
  const receipt=details.studio_results;
  assert.deepEqual(receipt[0].applied_fields,['scale']);
  assert.deepEqual(receipt[0].before,{scale:1});
  assert.deepEqual(receipt[1].items,[{source_image_id:'gallery:1',target_image_id:'gallery:2',file:'saved',index:'pending'}]);
  assert.equal(receipt[2].cancelled,true);
  assert.equal(receipt[2].artifacts[0].path,'outputs/1.png');
  assert.equal(receipt[3].outcome,'blocked');
  assert.equal(receipt[3].code,'search_disabled');
  assert.equal(receipt[3].reason,'disabled');
  assert.deepEqual(receipt[4].imported_blocks,['archived']);
  assert.equal(receipt[4].draft_written,false);
  assert.doesNotMatch(JSON.stringify(receipt),/private/);
});
