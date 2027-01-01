import test from 'node:test';
import assert from 'node:assert/strict';
import { setTimeout as sleep } from 'node:timers/promises';
import { codePreview, previewEvent } from '../lib/codemode-preview.mjs';
import { hostFixture, finishReply } from './fixture-host.mjs';

test('CodeMode preview counts distinct methods while typing and estimates only straight-line calls', () => {
  const code = `// tools.ignore()
    const x = 'tools.nope()';
    text(/tools.wrong()/);
    await tools.read({}); await tools["read"]({});
    await tools.mcp__nai_studio__tag_query({query: 'rain'});`;
  assert.equal(codePreview(code + "await tools.edit({text:'unfinished", true).identified, 3);
  assert.deepEqual(codePreview(code, false).planned, ['read', 'read', 'mcp__nai_studio__tag_query']);
  for (const dynamic of ['for (const n of nums) tools.read(n)', 'if (x) tools.read({})',
    'x && tools.read({})', 'tools[name]()', 'const t=tools; t.read({})', '() => tools.read({})', 'tools.read(']) {
    assert.equal(codePreview(dynamic, false).planned, undefined, dynamic);
  }
  assert.deepEqual(codePreview('x'.repeat(70000), true), { writing: true });
  const message = { content: [{type:'toolCall',name:'codemode',arguments:{code}}] };
  const event = previewEvent({type:'message_update',message,assistantMessageEvent:{type:'toolcall_delta',contentIndex:0}});
  assert.equal(event.message.content[0].codePreview.identified, 2);
  assert.deepEqual(event.message.content[0].codePreview.tools, ['read', 'mcp__nai_studio__tag_query']);
  assert.equal(event.message.content[0].codePreview.planned, undefined);
  assert.ok(!('codePreview' in message.content[0]));
});

test('split stream to actual Pi nested calls, with UI metadata kept out of model and stored messages', async () => {
  let turn=0;
  const f=await hostFixture({config:{nextSuggestion:false},onTool:()=>({content:[{type:'text',text:'ok'}],details:{ok:true}}),
    respond:async res=>{
      if (++turn!==1) return finishReply(res);
      const send=(delta,finish_reason=null)=>res.write('data: '+JSON.stringify({id:'test',object:'chat.completion.chunk',model:'test',
        choices:[{index:0,delta,finish_reason}]})+'\n\n');
      send({role:'assistant'});
      const code='await tools.studio_context({scope:"draft"}); await tools.studio_context({scope:"draft"});';
      const json=JSON.stringify({code}), split=json.indexOf(';')+1;
      send({tool_calls:[{index:0,id:'demo',type:'function',function:{name:'codemode',arguments:json.slice(0,split)}}]});
      await sleep(150);
      send({tool_calls:[{index:0,function:{arguments:json.slice(split)}}]});
      send({},'tool_calls'); res.end('data: [DONE]\n\n');
    }});
  try {
    const result=await f.request('prompt',{text:'test display'});
    const events=f.events.map(e=>e.event).filter(Boolean);
    assert.ok(events.some(e=>e.message?.content?.[0]?.codePreview?.identified===1));
    assert.deepEqual(events.find(e=>e.type==='tool_execution_start'&&e.toolName==='codemode').codePreview.planned,
      ['studio_context','studio_context']);
    assert.ok(events.some(e=>e.partialResult?.details?.calls?.length===2));
    assert.equal(result.messages.find(m=>m.role==='toolResult').nestedCalls.calls.length,2);
    assert.doesNotMatch(JSON.stringify([f.requests,result.messages]), /codePreview/);
  } finally { await f.close(); }
});
