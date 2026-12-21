import test from 'node:test';
import assert from 'node:assert/strict';
import { hostFixture, finishReply } from './fixture-host.mjs';
import { gameDesignerTools } from '../lib/game-tools.mjs';
import { rpDesignerTools } from '../lib/rp-tools.mjs';

import {
  novelWriterTools,
  novelArchivistTools,
  novelArchivistReadOnlyTools,
} from '../lib/writing-tools.mjs';

test('writing-tools exposes exact isolated toolsets for writer, archivist, and readonly audit', () => {
  const writerNames = novelWriterTools(() => {}).map((t) => t.name);
  const archNames = novelArchivistTools(() => {}).map((t) => t.name);
  const roNames = novelArchivistReadOnlyTools(() => {}).map((t) => t.name);

  for (const name of ['novel_prep', 'novel_write_file', 'novel_index_write']) {
    assert.ok(![...writerNames, ...archNames, ...roNames].includes(name));
  }
  const check = factory => factory().find(t => t.name === 'novel_check').parameters.properties;
  assert.ok(check(novelWriterTools).fix);
  assert.equal(check(novelArchivistTools).fix, undefined);
  assert.equal(check(novelArchivistReadOnlyTools).fix, undefined);
  assert.equal(writerNames.length, 10);
  assert.ok(writerNames.includes('novel_archivist'));
  assert.ok(writerNames.includes('novel_audit_parallel'));
  assert.ok(writerNames.includes('novel_edit_lines'));
  assert.ok(writerNames.includes('novel_workspace_organize'));

  // Archivist physically has ZERO body/outline/note write tools
  assert.equal(archNames.length, 6);
  assert.ok(archNames.includes('novel_index_patch'));
  assert.ok(!archNames.includes('novel_edit_lines'));
  assert.ok(!archNames.includes('novel_archivist'));

  // Read-only parallel audit shard has ZERO write tools
  assert.equal(roNames.length, 5);
  assert.ok(!roNames.includes('novel_index_patch'));
});

for (const [agentProfile, tools] of [
  ['game_designer', gameDesignerTools],
  ['rp_designer', rpDesignerTools],
  ['novel_writer', novelWriterTools],
  ['novel_archivist', novelArchivistTools],
  ['novel_archivist_readonly', novelArchivistReadOnlyTools],
]) {
  test(`${agentProfile}: only the role's tools are declared and available to scripts`, async t => {
    let first = true;
    const fixture = await hostFixture({
      config: { agentProfile },
      respond(res) {
        if (!first) return finishReply(res);
        first = false;
        const code = 'text(ALL_TOOLS.map(t => t.name).sort().join(","))';
        const call = { index: 0, id: 'list', type: 'function',
          function: { name: 'codemode', arguments: JSON.stringify({ code }) } };
        const delta = { role: 'assistant', tool_calls: [call] };
        res.end('data: ' + JSON.stringify({ id: 'test', object: 'chat.completion.chunk', model: 'test',
          choices: [{ index: 0, delta, finish_reason: 'tool_calls' }] }) + '\n\ndata: [DONE]\n\n');
      },
    });
    t.after(() => fixture.close());
    await fixture.request('prompt', { text: 'List the available writing tools.' });
    assert.equal(fixture.requests.length, 2);
    assert.deepEqual(fixture.requests[0].tools.map(t => t.function.name).sort(),
      agentProfile === 'novel_archivist_readonly' ? ['codemode'] : ['bash', 'codemode', 'edit', 'read', 'write']);
    const output = fixture.requests[1].messages.find(m => m.role === 'tool').content;
    assert.equal(output.trim().split('\n').at(-1), [...tools().map(t => t.name), ...(agentProfile === 'novel_archivist_readonly' ? [] : ['bash','read','edit','write'])].sort().join(','));
  });
}

test('game_task has no tools and receives only the given question', async t => {
  const f = await hostFixture({config:{agentProfile:'game_task',maxRequestsPerRun:1},respond:res=>finishReply(res)})
  t.after(()=>f.close())
  const answer=await f.request('prompt',{text:'Read this single scene.'})
  assert.equal(f.requests.length,1)
  const {tools,messages}=f.requests[0]
  assert.deepEqual(tools??[],[])
  assert.deepEqual(messages.filter(m=>m.role==='user').map(m=>m.content),[[{type:'text',text:'Read this single scene.'}]])
  assert.equal(messages.length,2)
  assert.equal(answer.messages.at(-1).role,'assistant')
})

for (const [agentProfile, permissionMode, target] of [
  ['novel_writer', 'auto', 'novel_write_file'],
  ['novel_writer', 'readonly', 'novel_write_file'],
  ['novel_archivist', 'auto', 'novel_index_write'],
]) {
  test(agentProfile + ' native tools preserve domain writes, command confirmation and disk state: ' + permissionMode, async t => {
    const seen = [];
    const review = agentProfile === 'novel_writer' ? {reason:'Rework the ending'} : {};
    const calls = [
      ['read', {path:'chapter.md'}],
      ['edit', {path:'chapter.md', edits:[{oldText:'before',newText:'after'}], ...review}],
      ['write', {path:'draft.md', content:'draft', ...review}],
      ['bash', {command:'echo permission-test'}],
      ['codemode', {code:'text(await tools.write({path:"another.md", content:"note"}));'}],
      ['codemode', {code:'text(await tools.bash({command:"echo nested-permission-test"}));'}],
    ];
    let n = 0;
    const f = await hostFixture({
      config:{agentProfile,permissionMode},
      async setup(root, {mkdir,writeFile,join}) {
        await mkdir(join(root,'workspace'));
        await writeFile(join(root,'workspace','chapter.md'),'before');
      },
      onTool({name,params}) {
        seen.push({name,params});
        const details = name === '_nai_extension_ui' ? {status:'answered',value:'Deny'}
          : {status:'pending_diff_approval'};
        return {details,content:[{type:'text',text:JSON.stringify(details)}]};
      },
      respond(res) {
        if(n===calls.length) return finishReply(res);
        const [name,args] = calls[n++];
        const delta = {role:'assistant',tool_calls:[{index:0,id:'step'+n,type:'function',
          function:{name,arguments:JSON.stringify(args)}}]};
        res.end('data: '+JSON.stringify({id:'test',object:'chat.completion.chunk',model:'test',
          choices:[{index:0,delta,finish_reason:'tool_calls'}]})+'\n\ndata: [DONE]\n\n');
      },
    });
    t.after(()=>f.close());
    await f.request('prompt',{text:'Synthetic writing operations'});
    const results=f.requests.at(-1).messages.filter(m=>m.role==='tool').map(m=>m.content);
    assert.match(results[0],/before/);
    assert.equal(results.length, calls.length);
    if (permissionMode==='auto') {
      assert.deepEqual(seen.map(s=>s.name), [target, target, '_nai_extension_ui', target, '_nai_extension_ui']);
      assert.deepEqual(seen[0].params, {path:'chapter.md',content:'after',expected_content:'before', ...review});
      assert.deepEqual(seen[1].params, {path:'draft.md',content:'draft', ...review});
      assert.match(results[1],/pending_diff_approval/);
      assert.match(results[2],/pending_diff_approval/);
      assert.match(results[3],/not approve/);
      assert.match(results[5],/not approve/);
    } else {
      assert.deepEqual(seen,[]);
      for (const result of results.slice(1)) assert.match(result,/read-only/i);
    }
    const {readFile,readdir}=await import('node:fs/promises');
    assert.deepEqual(await readdir(f.root+'/workspace'), ['chapter.md']);
    assert.equal(await readFile(f.root+'/workspace/chapter.md','utf8'),'before');
  });
}

for (const [agentProfile, tool, input] of [
  ['story_gm', 'lorebook_manage', {action:'list'}],
  ['board_agent', 'board_list', {}],
  ['game_designer', 'game_read', {}],
  ['rp_designer', 'rp_read', {}],
]) {
  test(agentProfile + ' combines role tools with workspace operations and requests command approval inside CodeMode', async t => {
    const seen = [];
    const code = [
      'text(await tools.' + tool + '(' + JSON.stringify(input) + '));',
      'text(await tools.write({path:"draft.md",content:"original"}));',
      'text(await tools.edit({path:"draft.md",edits:[{oldText:"original",newText:"updated"}]}));',
      'text(await tools.read({path:"draft.md"}));',
      'text(await tools.bash({command:"echo approval-test"}));',
    ].join('\n');
    const fixture = await hostFixture({
      config: { agentProfile, permissionMode: 'auto' },
      onTool({name,params}) {
        seen.push({name,params});
        const details = name === '_nai_extension_ui' ? {status:'answered',value:'Deny'} : {ok:true};
        return {details,content:[{type:'text',text:JSON.stringify(details)}]};
      },
      respond(res) {
        if (fixture.requests.length > 1) return finishReply(res);
        const call = {index:0,id:'batch',type:'function',function:{name:'codemode', arguments:JSON.stringify({code})}};
        const delta = {role:'assistant',tool_calls:[call]};
        res.end('data: ' + JSON.stringify({id:'test',object:'chat.completion.chunk',model:'test',
          choices:[{index:0,delta,finish_reason:'tool_calls'}]}) + '\n\ndata: [DONE]\n\n');
      },
    });
    t.after(() => fixture.close());
    await fixture.request('prompt',{text:'Test a workspace batch.'});
    const output = fixture.requests[1].messages.find(m => m.role === 'tool').content;
    assert.deepEqual(seen.map(e => e.name), [tool, '_nai_extension_ui'], output);
    assert.equal(seen[1].params.kind, 'tool_approval');
    assert.match(output, /updated/);
    assert.match(output, /not approve/);
    const {readFile} = await import('node:fs/promises');
    assert.equal(await readFile(fixture.root + '/workspace/draft.md', 'utf8'), 'updated');
  });
}

test('RP v2.2 exposes quickstart, action simulation and locked WebView phases in CodeMode', async t => {
  const seen = [];
  const inputs = [
    {section:'quickstart'},
    {section:'simulate',state:{keys:1},steps:[{kind:'item',id:'key'},{kind:'turn',reply:{ending:'depart'}}]},
    {section:'render',panel:'gate',steps:['paused','generating','ready'].map(phase=>({selector:'#check',phase}))},
  ];
  const fixture = await hostFixture({
    config:{agentProfile:'rp_designer',permissionMode:'auto'},
    onTool({name,params}) {
      seen.push({name,params});
      return {details:{ok:true},content:[{type:'text',text:'ok'}]};
    },
    respond(res){
      if (fixture.requests.length > 1) return finishReply(res);
      const code = inputs.map(p=>'text(await tools.rp_read('+JSON.stringify(p)+'));').join('\n');
      const call={index:0,id:'simulation',type:'function',function:{name:'codemode',arguments:JSON.stringify({code})}};
      const delta={role:'assistant',tool_calls:[call]};
      res.end('data: '+JSON.stringify({id:'test',object:'chat.completion.chunk',model:'test',choices:[{index:0,delta,finish_reason:'tool_calls'}]})+'\n\ndata: [DONE]\n\n');
    },
  });
  t.after(()=>fixture.close());
  await fixture.request('prompt',{text:'Test the RP guide, rule simulator and scene preview.'});
  assert.deepEqual(seen,inputs.map(params=>({name:'rp_read',params})));
});

test('RP render forwards a PNG through image() in vision CodeMode; no operation count limit', async t=>{
  const png='iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aPqMAAAAASUVORK5CYII=';
  const seen=[];
  const inputs=[
    {section:'simulate',inspect:'all',progress:['ending:full'],respectLocks:true,strictFields:true,steps:[...Array.from({length:61},()=>({kind:'turn'})),{kind:'newGame',opening:1,inherit:true}]},
    {section:'render',surface:'player',image:true,simulate:[{kind:'turn'}]},
  ];
  const fixture=await hostFixture({
    config:{agentProfile:'rp_designer',permissionMode:'auto',vision:true,maxRequestsPerRun:1},
    onTool({name,params}) {
      seen.push(params);
      return {details:{ok:true}, content:params.image?[{type:'image',mimeType:'image/png',data:png}]:[{type:'text',text:'ready'}]};
    },
    respond(res) {
      if(fixture.requests.length>1)return finishReply(res);
      const code='const cases='+JSON.stringify(inputs)+'; text(await tools.rp_read(cases[0]));const snap=await tools.rp_read(cases[1]); image(snap.image);';
      const call={index:0,id:'picture',type:'function',function:{name:'codemode',arguments:JSON.stringify({code})}};
      const delta={role:'assistant',tool_calls:[call]};
      res.end('data: '+JSON.stringify({id:'test',object:'chat.completion.chunk',model:'test',choices:[{index:0,delta,finish_reason:'tool_calls'}]})+'\n\ndata: [DONE]\n\n');
    }
  });
  t.after(()=>fixture.close());
  await fixture.request('prompt',{text:'Inspect the render'});
  assert.deepEqual(seen,inputs);
  assert.equal(fixture.requests.length,2);
  assert.ok(JSON.stringify(fixture.requests[1].messages).includes(png),'Missing PNG in vision request');
});
