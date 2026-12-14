import test from 'node:test';
import assert from 'node:assert/strict';
import { Value } from 'typebox/value';
import { textTools, textDomainTools } from '../lib/text-tools.mjs';
import { builtinTextSkillsDirectory, resolveStudioSkills } from '../lib/skills.mjs';
import { validateStudioMcp } from '../lib/mcp.mjs';
import { createNaiPermissions } from '../lib/extensions/permissions.mjs';

test('textTools exposes only Text Studio tools (including B5 lorebook_group_manage & board_agent) and never image tools', () => {
  const extra = [
    ...textDomainTools.map(t => t.name),
    'ask_user',
    'prompt_update',
    'gallery_query',
    'image_read',
  ];
  const defs = textTools(async () => ({ content: [] }), extra);
  const names = defs.map(d => d.name);

  assert.deepEqual(names, [
    'text_context',
    'persona_manage',
    'lorebook_manage',
    'lorebook_group_manage',
    'scenario_manage',
    'story_setup_update',
    'story_blocks_manage',
    'preset_manage',
    'board_agent',
    'story_board',
    'ask_user',
  ]);
  for (const forbidden of ['studio_context', 'prompt_update', 'image_read', 'gallery_query']) {
    assert.equal(names.includes(forbidden), false, `unexpected image tool ${forbidden}`);
  }
});

test('only story setup and block tools accept expected_version', () => {
  const versioned = textDomainTools.filter(t => t.parameters.properties.expected_version);
  assert.deepEqual(versioned.map(t => t.name), ['story_setup_update', 'story_blocks_manage']);
  const board = textDomainTools.find(t => t.name === 'board_agent').parameters;
  const args = { message: 'Update the map' };
  assert.equal(Value.Check(board, args), true);
  assert.equal(Value.Check(board, { ...args, expected_version: 'v1' }), false);
});

test('B5 text-tools schemas expose dual-engine params, shared lore groups, board_agent, and drop obsolete preset fields', () => {
  const byName = Object.fromEntries(textDomainTools.map(t => [t.name, t.parameters]));
  const enumValues = prop => prop?.enum ?? prop?.anyOf?.map(x => x.const) ?? [];

  // scenario_manage & story_blocks_manage expose engine/model_id/provider_id + B7 supported_engines/board_blueprint
  assert.ok(byName.scenario_manage.properties.engine);
  assert.ok(byName.scenario_manage.properties.supported_engines);
  assert.ok(byName.scenario_manage.properties.board_blueprint);
  assert.ok(byName.scenario_manage.properties.model_id);
  assert.ok(byName.scenario_manage.properties.provider_id);
  assert.ok(byName.story_blocks_manage.properties.engine);
  assert.ok(byName.story_blocks_manage.properties.model_id);
  assert.ok(byName.story_blocks_manage.properties.provider_id);
  const blockActions = enumValues(byName.story_blocks_manage.properties.action);
  assert.ok(blockActions.includes('delete_story'));
  const blockSources = enumValues(byName.story_blocks_manage.properties.source);
  assert.ok(blockSources.includes('oocUser'));
  assert.ok(blockSources.includes('oocAi'));

  // lorebook_manage exposes group_id, scope, ids & batch_move
  assert.ok(byName.lorebook_manage.properties.group_id);
  assert.ok(byName.lorebook_manage.properties.scope);
  assert.ok(byName.lorebook_manage.properties.ids);
  const loreActions = enumValues(byName.lorebook_manage.properties.action);
  assert.ok(loreActions.includes('batch_move'));

  // lorebook_group_manage exposes CRUD + attach_story / detach_story
  const groupActions = enumValues(byName.lorebook_group_manage.properties.action);
  for (const act of ['list', 'create', 'update', 'delete', 'attach_story', 'detach_story']) {
    assert.ok(groupActions.includes(act), `missing lorebook_group_manage action ${act}`);
  }

  // preset_manage removes obsolete NAI fields, raises max_tokens to 6144, completes reasoning_effort + B7 dual-engine fields
  assert.equal(byName.preset_manage.properties.repetition_penalty, undefined);
  assert.equal(byName.preset_manage.properties.builtin_prompt_mode, undefined);
  assert.equal(byName.preset_manage.properties.post_history_instruction, undefined);
  assert.equal(byName.preset_manage.properties.max_tokens.maximum, 6144);
  assert.ok(byName.preset_manage.properties.engine);
  assert.ok(byName.preset_manage.properties.keep_thinking_history);
  assert.ok(byName.preset_manage.properties.auto_compaction_enabled);
  assert.ok(byName.preset_manage.properties.auto_compaction_threshold);
  const efforts = enumValues(byName.preset_manage.properties.reasoning_effort);
  for (const level of ['none', 'minimal', 'low', 'medium', 'high', 'xhigh', 'max']) {
    assert.ok(efforts.includes(level), `missing reasoning_effort ${level}`);
  }

  // board_agent requires message and allows story_id
  assert.ok(byName.board_agent.properties.message);
  assert.ok(byName.board_agent.properties.story_id);
  const scene = byName.board_agent.properties.scene;
  assert.deepEqual(scene.required, ['id', 'action']);
  assert.deepEqual(enumValues(scene.properties.action), ['create', 'edit']);
  assert.equal(byName.story_board.properties.brief, undefined);

  // V2 Third-Party Engine Evolution schemas: persona_manage, E2 lorebook, fork_story, prompt_modules
  assert.ok(byName.persona_manage);
  const personaActions = enumValues(byName.persona_manage.properties.action);
  for (const act of ['list', 'get', 'create', 'update', 'delete', 'set_default', 'bind_story']) {
    assert.ok(personaActions.includes(act), `missing persona_manage action ${act}`);
  }
  assert.ok(byName.lorebook_manage.properties.trigger_mode);
  assert.ok(byName.lorebook_manage.properties.secondary_keys);
  assert.ok(byName.lorebook_manage.properties.selective_logic);
  assert.ok(byName.lorebook_manage.properties.sticky);
  assert.ok(byName.lorebook_manage.properties.cooldown);
  assert.ok(blockActions.includes('fork_story'));
  assert.ok(byName.preset_manage.properties.prompt_modules);
  assert.ok(byName.scenario_manage.properties.alternate_openings);

  // B10 Agent sync: workspace folder CRUD + assign_folder, direct story prompt_modules, 8-slot dual-pool suggestions, parchment icon key
  for (const act of ['list_folders', 'create_folder', 'update_folder', 'delete_folder', 'assign_folder']) {
    assert.ok(blockActions.includes(act), `missing story_blocks_manage action ${act}`);
  }
  assert.ok(byName.story_blocks_manage.properties.folder_id);
  assert.ok(byName.story_blocks_manage.properties.icon);
  assert.ok(byName.story_blocks_manage.properties.collapsed);
  assert.ok(byName.story_setup_update.properties.folder_id);
  assert.ok(byName.story_setup_update.properties.prompt_modules);
  assert.equal(byName.story_setup_update.properties.suggestions.maxItems, 8);
  assert.ok(byName.scenario_manage.properties.folder_id);
  assert.equal(byName.scenario_manage.properties.initial_suggestions.maxItems, 8);
  const loreTool = textDomainTools.find(t => t.name === 'lorebook_manage');
  assert.ok(loreTool.description.includes('parchment'));
  assert.equal(loreTool.description.includes('scroll'), false);
});

test('permissions classify B5 text tools cleanly under readonly and auto modes', async () => {
  const perms = createNaiPermissions({ cwd: process.cwd(), mode: 'readonly' });
  let handler;
  perms.extension.factory({
    on(event, fn) {
      if (event === 'tool_call') handler = fn;
    },
  });
  const ctx = { hasUI: false };

  // Read-only actions allowed in readonly mode
  assert.equal(await handler({ toolName: 'mcp__nai_text__persona_manage', input: { action: 'list' } }, ctx), undefined);
  assert.equal(await handler({ toolName: 'mcp__nai_text__lorebook_group_manage', input: { action: 'list' } }, ctx), undefined);
  assert.equal(await handler({ toolName: 'mcp__nai_text__story_board', input: { action: 'get', id: 'c1' } }, ctx), undefined);
  assert.equal(await handler({ toolName: 'mcp__nai_text__story_blocks_manage', input: { action: 'list_folders' } }, ctx), undefined);

  // Edits blocked in readonly mode
  const blockPersonaCreate = await handler({ toolName: 'mcp__nai_text__persona_manage', input: { action: 'create', name: 'Mio' } }, ctx);
  assert.equal(blockPersonaCreate?.block, true);
  const blockBoardAgent = await handler({ toolName: 'mcp__nai_text__board_agent', input: { message: 'update map' } }, ctx);
  assert.equal(blockBoardAgent?.block, true);
  const blockGroupCreate = await handler({ toolName: 'mcp__nai_text__lorebook_group_manage', input: { action: 'create', name: 'G' } }, ctx);
  assert.equal(blockGroupCreate?.block, true);
  const blockFolderCreate = await handler({ toolName: 'mcp__nai_text__story_blocks_manage', input: { action: 'create_folder', name: '苍羽澪' } }, ctx);
  assert.equal(blockFolderCreate?.block, true);

  // Auto mode allows routine edits (board_agent / attach_story / create_folder / assign_folder) but still requires approval for destructive delete_story / delete_folder
  perms.setMode('auto');
  assert.equal(await handler({ toolName: 'mcp__nai_text__board_agent', input: { message: 'update map' } }, ctx), undefined);
  assert.equal(await handler({ toolName: 'mcp__nai_text__lorebook_group_manage', input: { action: 'attach_story', id: 'g1' } }, ctx), undefined);
  assert.equal(await handler({ toolName: 'mcp__nai_text__story_blocks_manage', input: { action: 'create_folder', name: '苍羽澪' } }, ctx), undefined);
  assert.equal(await handler({ toolName: 'mcp__nai_text__story_blocks_manage', input: { action: 'assign_folder', story_id: 's1', folder_id: 'f1' } }, ctx), undefined);
  const blockDeleteStory = await handler({ toolName: 'mcp__nai_text__story_blocks_manage', input: { action: 'delete_story', story_id: 's1' } }, ctx);
  assert.equal(blockDeleteStory?.block, true);
  const blockDeleteFolder = await handler({ toolName: 'mcp__nai_text__story_blocks_manage', input: { action: 'delete_folder', folder_id: 'f1' } }, ctx);
  assert.equal(blockDeleteFolder?.block, true);
});

test('builtinTextSkillsDirectory resolves nai-text-studio without image skills', () => {
  const { active, report } = resolveStudioSkills({
    builtinDirectory: builtinTextSkillsDirectory,
  });
  const names = report.map(s => s.name);
  assert.deepEqual(names, ['nai-text-studio']);
  assert.equal(report[0].state, 'active');
  assert.equal(active.length, 1);
  assert.equal(active[0].name, 'nai-text-studio');
});

test('validateStudioMcp reserves both nai_studio and nai_text server names', () => {
  assert.throws(
    () => validateStudioMcp({ mcpServers: { nai_text: { url: 'http://127.0.0.1:9999/mcp' } } }),
    /Duplicate or reserved MCP server name/,
  );
  assert.throws(
    () => validateStudioMcp({ mcpServers: { 'nai-text': { url: 'http://127.0.0.1:9999/mcp' } } }),
    /Duplicate or reserved MCP server name/,
  );
});
