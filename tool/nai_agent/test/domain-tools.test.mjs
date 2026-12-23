import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { domainTools, enabledStudioTool } from '../lib/domain-tools.mjs';
import { studioTools } from '../lib/session.mjs';
import { Value } from 'typebox/value';

test('Dart production catalog and Pi schemas expose exactly the same actual tools', async () => {
  const source = await readFile(new URL('../../../lib/core/nai_agent/tool_catalog.dart', import.meta.url), 'utf8');
  const dartNames = [...source.split('];')[0].matchAll(/'([a-z_]+)'/g)].map(match => match[1]);
  const actual = ['read', 'write', 'edit', 'bash',
    ...studioTools(() => {}, ['ask_user', ...domainTools.map(tool => tool.name)]).map(tool => tool.name)];
  assert.deepEqual(actual.toSorted(), dartNames.toSorted());
});

test('block previews use block_library with image sources and bounded native framing', () => {
  const schema = domainTools.find(tool => tool.name === 'block_library').parameters;
  for (const thumbnail of [{image_id:'selected'}, {path:'outputs/preview.png'}, null]) {
    assert.equal(Value.Check(schema, {action:'create', changes:{title:'preview', content:'',
      thumbnail, thumbnailOffsetX:-1, thumbnailOffsetY:1, thumbnailScale:3}}), true);
  }
  assert.equal(Value.Check(schema, {action:'update', id:'a', expected_version:'v', changes:{
    appendThumbnails:[{path:'outputs/one.png', offsetX:-1, offsetY:1, scale:3}, {image_id:'selected'}],
  }}), true);
  for (const changes of [{thumbnail:'/external.png'}, {thumbnail:{url:'https://example.com/a.png'}},
    {thumbnailOffsetX:1.1}, {thumbnailOffsetY:-1.1}, {thumbnailScale:.9}, {thumbnailScale:3.1},
    {appendThumbnails:[]}, {appendThumbnails:['outside.png']},
    {appendThumbnails:[{image_id:'selected', scale:3.1}]}, {appendThumbnails:[{path:'a.png', offsetY:-1.1}]}]) {
    assert.equal(Value.Check(schema, {action:'update', id:'a', expected_version:'v', changes}), false);
  }
});

test('studio_search schema exposes only supported sources and bounded inputs', () => {
  const tool = domainTools.find(tool => tool.name === 'studio_search');
  assert.ok(tool);
  const schema = tool.parameters;
  for (const source of ['gallery', 'blocks', 'wiki', 'tags']) {
    assert.equal(Value.Check(schema, { source, query: 'a semantic description', limit: 20 }), true);
  }
  assert.equal(Value.Check(schema, { source: 'gallery', image_id: 'selected', mode: 'visual' }), true);
  assert.equal(Value.Check(schema, { source: 'gallery', path: 'attachments/chat/a.png', date_start: '2026-10-01' }), true);
  assert.equal(Value.Check(schema, { source: 'tags', query: 'watercolor', limit: 12,
    tag_options: {top_k:60, popularity_weight:0, use_segmentation:false,
      target_layers:['name','meaning'], target_categories:['General']} }), true);
  for (const params of [
    { source: 'other', query: 'rain' },
    { source: 'tags', query: 'x'.repeat(501) },
    { source: 'tags', query: 'rain', limit: 0 },
    { source: 'tags', query: 'rain', limit: 51 },
    { source: 'tags', query: 'rain', limit: 1.5 },
    { source: 'gallery', query: 'rain', mode: 'unknown' },
    { source: 'gallery', query: 'rain', date_start: '2026/10/01' },
    ...[{top_k:81}, {top_k:0}, {top_k:1.5}, {popularity_weight:1.1},
      {use_segmentation:'yes'}, {target_layers:[]}, {target_layers:['bogus']},
      {target_categories:['bogus']}, {unknown:true}].map(tag_options => ({source:'tags',query:'rain',tag_options})),
  ]) assert.equal(Value.Check(schema, params), false, JSON.stringify(params));
  // Cross-field constraints (query/image, gallery-only options and real calendar
  // dates) are additionally enforced by the production Dart binding.
});

test('gallery batch schema exposes bounded IDs and per-image versions with batching guidance', async () => {
  const tool = domainTools.find(tool => tool.name === 'gallery_files');
  const schema = tool.parameters;
  assert.equal(schema.properties.image_ids.maxItems, 50);
  assert.equal(schema.properties.folder_ids.maxItems, 50);
  const image_ids = Array.from({length:50}, (_,i) => 'gallery:'+(i+1));
  assert.equal(Value.Check(schema, {action:'move_file', image_ids,
    expected_image_versions:Object.fromEntries(image_ids.map(id=>[id,'version'])), target_folder:'/library/target'}), true);
  assert.equal(Value.Check(schema, {action:'folder_delete_empty', folder_ids:['a','b'], expected_folder_version:'v'}), true);
  for (const image_ids of [[], Array.from({length:51}, (_,i)=>'gallery:'+i)]) {
    assert.equal(Value.Check(schema, {action:'move_file',image_ids}), false);
  }
  assert.equal(Value.Check(schema, {action:'move_file',expected_image_versions:{'gallery:1':42}}), false);
  assert.equal(Value.Check(schema, {action:'folder_delete_empty',folder_ids:[]}), false);
  assert.equal(Value.Check(schema, {action:'folder_delete_empty',folder_ids:Array(51).fill('a')}), false);
  assert.ok(tool.description.length <= 600);
  assert.match(tool.description, /One Studio confirmation per call/);
  assert.equal(domainTools.find(t => t.name==='gallery_collections').parameters.properties.image_ids.maxItems,20);
  const guide = await readFile(new URL('../skills/nai-studio/references/gallery.md',import.meta.url),'utf8');
  assert.match(guide, /移动或复制按目标目录分组/);
  assert.match(guide, /`scope=library`.*下次启动/);
  // Exact-form/unique-ID/per-ID completeness validation belongs to Dart.
});

test('block schema accepts presets and occurrence-local content, rejects invalid values', async () => {
  const tool = domainTools.find(tool=>tool.name==='block_manage');
  const library = domainTools.find(tool=>tool.name==='block_library');
  for (const action of ['create','update']) {
    assert.equal(Value.Check(library.parameters, {action,changes:{title:'preset',content:'text',generationSettings:{qualityPreset:'light',ucPreset:7,qualityCustomBlockId:'q',ucCustomBlockId:'u'}}}), true);
    for (const generationSettings of [{qualityPreset:'invalid'},{ucPreset:4},{ucPreset:1.5},{qualityCustomBlockId:5}]) {
      assert.equal(Value.Check(library.parameters,{action,changes:{generationSettings}}),false);
    }
  }
  const guide = await readFile(new URL('../skills/nai-studio/references/blocks.md',import.meta.url),'utf8');
  assert.match(guide, /instance_update.*临时内容.*保留库中原件/);
  assert.equal(Value.Check(tool.parameters,{action:'instance_update',marker:'x',occurrence:1,instance:{content:'new',negative_content:'UC'}}),true);
  assert.equal(Value.Check(tool.parameters,{action:'instance_update',instance:{content:42}}),false);
  assert.equal(Value.Check(tool.parameters,{action:'instance_update',occurrence:-1,instance:{content:'new'}}),false);
  const reading = {source:'brown cloak',zh:'棕色斗篷'};
  assert.equal(Value.Check(tool.parameters,{action:'instance_create',kind:'temporary',instance:{title:'服装',content:'brown cloak',translations:[reading]}}),true);
  assert.equal(Value.Check(tool.parameters,{action:'instance_update',instance:{translations:[],negative_translations:[reading]}}),true);
  for (const translations of ['reading',Array(65).fill(reading),[{...reading,language_code:'invalid'}]]) {
    assert.equal(Value.Check(tool.parameters,{action:'instance_update',instance:{translations}}),false);
  }
});

test('inline block schema stays one flat object with enums; per-action rules live in Dart', async () => {
  const tool = domainTools.find(tool=>tool.name==='block_manage');
  assert.equal(tool.parameters.type, 'object');
  assert.ok(!('anyOf' in tool.parameters) && !('allOf' in tool.parameters));
  assert.ok(tool.parameters.properties.action.enum.includes('instance_convert'));
  const segment = {kind:'temporary',anchor:{text:'中文😀',mode:'replace'},instance:{title:'one-off',color:'#80112233',icon:'star'}};
  assert.equal(Value.Check(tool.parameters,{action:'instance_convert',segments:[segment]}),true);
  assert.equal(Value.Check(tool.parameters,{action:'instance_create',kind:'translation',instance:{enabled:false},translation:{source:'rain',zh:'雨',language_code:'ja'}}),true);
  assert.equal(Value.Check(tool.parameters,{action:'instance_create',kind:'translation',translation:{source:'rain',zh:'雨',marks:[]}}),false);
  for (const segments of [[],Array(65).fill(segment),[{...segment,anchor:{text:'',mode:'replace'}}]]) {
    assert.equal(Value.Check(tool.parameters,{action:'instance_convert',segments}),false);
  }
  for (const instance of [{title:'x'.repeat(41)},{color:'blue'},{icon:7}]) {
    assert.equal(Value.Check(tool.parameters,{action:'instance_create',kind:'temporary',instance}),false);
  }
  assert.equal(Value.Check(tool.parameters,{action:'instance_create',translation:{language_code:'xx'}}),false);
  assert.equal(Value.Check(tool.parameters,{action:'instance_create',anchor:{text:'x',mode:'unknown'}}),false);
  assert.equal(Value.Check(tool.parameters,{action:'merge'}),false);
  for (const phrase of [/expected_library_version/, /text_replace/]) assert.match(tool.description,phrase);
  assert.ok(tool.description.length <= 600);
  const promptDescription = studioTools(()=>{}).find(t=>t.name==='prompt_update').description;
  assert.match(promptDescription,/block_overwrite_risk/);
  assert.match(promptDescription,/field_version/);
  assert.match(promptDescription,/generation_prepare\.images_per_request/);
  assert.ok(promptDescription.length <= 400);
  const skill = await readFile(new URL('../skills/nai-studio/references/blocks.md',import.meta.url),'utf8');
  for (const phrase of [/`source` 参与生成/, /`occurrence=1`/, /匹配范围不能跨过积木/, /拆分与合并/]) assert.match(skill,phrase);
  assert.equal(tool.parameters.properties.segments.maxItems,64);
  assert.equal(tool.parameters.properties.segments.minItems,1);
  const icons = await readFile(new URL('../../../lib/presentation/widgets/prompt/blocks/prompt_block_icons.dart',import.meta.url),'utf8');
  const keys = [...icons.split('};')[0].matchAll(/'(\w+)': Icons\./g)].map(([,key])=>key);
  assert.deepEqual(tool.parameters.properties.instance.properties.icon.enum,keys);
});

test('every domain tool description stays compact and schemas avoid anyOf enums', () => {
  for (const tool of domainTools) {
    assert.ok(tool.description.length <= 600, tool.name);
    const json = JSON.stringify(tool.parameters);
    assert.ok(!/"anyOf":\[\{"type":"string","const"/.test(json), tool.name);
  }
});

test('reference schemas expose V5 outfit and boolean outfit preference', () => {
  const draft = domainTools.find(tool => tool.name === 'reference_manage');
  const library = domainTools.find(tool => tool.name === 'reference_library');
  assert.match(draft.description, /strength 0–5/);
  assert.match(draft.description, /V5 suspends PR in inpaint/);
  assert.equal(Value.Check(draft.parameters, { action: 'add_precise', type: 'outfit', strength: 5 }), true);
  assert.equal(Value.Check(draft.parameters, { action: 'update_precise', type: 'character', prefer_same_outfit: false }), true);
  assert.equal(Value.Check(draft.parameters, { action: 'update_precise', preferSameOutfit: 'yes' }), false);
  assert.equal(Value.Check(library.parameters, { kind: 'precise', action: 'import', type: 'outfit' }), true);
  assert.equal(Value.Check(library.parameters, { kind: 'precise', action: 'update', changes: { type: 'characterAndStyle', preferSameOutfit: true } }), true);
  assert.equal(Value.Check(library.parameters, { kind: 'precise', action: 'update', changes: { prefer_same_outfit: 0 } }), false);
});

test('only registered domain tools enter the Pi tool list', async () => {
  const calls = [];
  const tools = studioTools(async (...args) => { calls.push(args); return { content: [{ type: 'text', text: 'saved' }] }; },
    ['snapshot', 'not_implemented']);
  assert.deepEqual(tools.map(tool => tool.name), ['studio_context', 'image_read', 'prompt_update', 'snapshot']);
  const signal = new AbortController().signal;
  await tools.at(-1).execute('call-1', { action: 'save', name: 'config' }, signal);
  assert.deepEqual(calls[0], ['snapshot', 'call-1', { action: 'save', name: 'config' }, signal]);
});

test('production split tools have the exact Dart action sets and discovery excludes retired names', async () => {
  const source = await readFile(new URL('../../../lib/core/nai_agent/tool_catalog.dart', import.meta.url), 'utf8');
  const split = source.split('studioSplitActions')[1].split('};')[0];
  const sets = [...split.matchAll(/'(\w+)'\s*:\s*\{([^}]*)\}/g)];
  assert.equal(sets.length,8);
  for (const [,name,items] of sets) {
    const actions = [...items.matchAll(/'(\w+)'/g)].map(([,action])=>action);
    const actual = domainTools.find(t=>t.name===name).parameters.properties.action.enum;
    assert.deepEqual(actual.toSorted(),actions.toSorted(),name);
  }
  assert.equal(domainTools.length+2,27);
  assert.ok(!domainTools.some(t=>['image_tool','explore_manage'].includes(t.name)));
});

test('source and action constraints fail at discovery boundaries', () => {
  const schema = Object.fromEntries(studioTools(()=>{},domainTools.map(t=>t.name)).map(t=>[t.name,t.parameters]));
  const valid = (name,args)=>Value.Check(schema[name],args);
  for(const args of [{}, {image_id:'selected',path:'x.png'}, {path:'',mode:'both'},
    {image_id:'selected',mode:'both',metadata_only:true}, {path:'x.png',mode:'other'}])
    assert.ok(!valid('image_read',args));
  for(const args of [{image_id:'selected'}, {path:'x.png',metadata_only:true}, {path:'x.png',mode:'metadata'},
    {path:'x.png',mode:'visual'}, {image_id:'selected',mode:'both'}]) assert.ok(valid('image_read',args));
  assert.ok(!valid('gallery_manage',{action:'delete',image_id:'selected'}));
  assert.ok(valid('gallery_manage',{action:'delete',scope:'history',image_id:'selected'}));
  assert.ok(valid('generation_prepare',{requests:1,images_per_request:6}));
  assert.ok(!valid('generation_prepare',{requests:2}));
  assert.ok(!valid('generation_prepare',{images_per_request:7}));
  assert.ok(!valid('image_local',{action:'run'}));
  assert.ok(!valid('image_cloud',{action:'pixel_snap'}));
  assert.ok(valid('studio_context',{scope:'continuation',cursor:'snapshot-2'}));
  assert.ok(valid('studio_context',{scope:'draft',fields:['model']}));
  assert.ok(valid('block_manage',{action:'section_add',scope:'main',sections:[{title:'Style',offset:0}],expected_draft_version:'x'}));
  assert.ok(!valid('block_manage',{action:'section_add',sections:[{offset:0}]}));
  assert.ok(valid('block_manage',{action:'section_update',section_id:'first',enabled:false,position:1}));
  assert.ok(valid('block_manage',{action:'section_remove',section_id:'first'}));
  assert.ok(valid('block_manage',{action:'text_replace',scope:'main',anchor:{text:'blue',mode:'replace'},text:'',expected_draft_version:'x'}));
  for(const name of ['block_query','gallery_files','gallery_collections','reference_manage','reference_library'])
    assert.equal(schema[name].properties.for_action.type,'string');
});

test('old names route only unambiguous actions to enabled split tools', () => {
  const enabled = name => domainTools.some(t=>t.name===name);
  for(const [name,action,target] of [
    ['block_manage','update','block_library'], ['block_manage','folder_create','block_organize'],
    ['gallery_manage','collection_members','gallery_collections'], ['gallery_manage','move_file','gallery_files'],
    ['image_tool','upscale','image_local'], ['image_tool','run','image_cloud'],
  ]) {
    assert.equal(enabledStudioTool(name,action,enabled),target);
    assert.equal(enabledStudioTool(name,action,n=>n!==target && enabled(n)),undefined);
  }
  for(const action of ['status','cancel']) {
    assert.equal(enabledStudioTool('image_tool',action,enabled),'image_tool');
    assert.equal(enabledStudioTool('image_tool',action,n=>n==='image_local'),undefined);
  }
  assert.equal(enabledStudioTool('image_tool','unknown',enabled),undefined);
  assert.equal(enabledStudioTool('explore_manage','list',enabled),undefined);
});
