import test from 'node:test';
import assert from 'node:assert/strict';
import { textTools, textDomainTools } from '../lib/text-tools.mjs';
import { builtinTextSkillsDirectory, resolveStudioSkills } from '../lib/skills.mjs';
import { validateStudioMcp } from '../lib/mcp.mjs';

test('textTools exposes only Text Studio tools and never image tools', () => {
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
    'lorebook_manage',
    'scenario_manage',
    'story_setup_update',
    'story_blocks_manage',
    'preset_manage',
    'story_board',
    'ask_user',
  ]);
  for (const forbidden of ['studio_context', 'prompt_update', 'image_read', 'gallery_query']) {
    assert.equal(names.includes(forbidden), false, `unexpected image tool ${forbidden}`);
  }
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
