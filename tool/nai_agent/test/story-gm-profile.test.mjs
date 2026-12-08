import test from 'node:test';
import assert from 'node:assert/strict';
import {
  storyBoardToolDefinition,
  storyGmTools,
  sceneForgeTools,
} from '../lib/story-gm-tools.mjs';
import { stripHistoricalThinking } from '../lib/thinking-context.mjs';
import { hostFixture, finishReply } from './fixture-host.mjs';

test('storyGmTools exposes only story_board and lorebook_manage, with 2.0 schema', () => {
  const defs = storyGmTools(async () => ({ content: [] }));
  const names = defs.map(d => d.name);
  assert.deepEqual(names, ['story_board', 'lorebook_manage']);
  const actions = storyBoardToolDefinition.parameters.properties.action.enum;
  assert.deepEqual(actions, [
    'list',
    'get',
    'set_card',
    'patch_state',
    'build_scene',
    'edit_scene',
    'remove_card',
  ]);
  const kinds = storyBoardToolDefinition.parameters.properties.kind.enum;
  assert.deepEqual(kinds, ['text', 'tags', 'kv', 'list', 'meters', 'svg', 'scene']);
});

test('sceneForgeTools exposes strictly forge_read_scene and forge_commit_scene', () => {
  const defs = sceneForgeTools(async () => ({ content: [] }));
  assert.deepEqual(defs.map(d => d.name), ['forge_read_scene', 'forge_commit_scene']);
});

test('stripHistoricalThinking strips only completed prior turns when false and preserves active turn & immutability', () => {
  const original = {
    messages: [
      { role: 'user', content: 'Turn 1' },
      {
        role: 'assistant',
        content: [
          { type: 'thinking', thinking: 'Secret plan 1', thinkingSignature: 'sig1' },
          { type: 'redacted_thinking', data: 'abc' },
          { type: 'text', text: 'Prose turn 1.' },
        ],
      },
      { role: 'user', content: 'Turn 2' },
      {
        role: 'assistant',
        content: [
          { type: 'thinking', thinking: 'Active turn thought', thinkingSignature: 'sig2' },
          { type: 'toolCall', id: 'tc1', name: 'story_board', arguments: { action: 'list' } },
        ],
      },
      { role: 'toolResult', toolCallId: 'tc1', toolName: 'story_board', content: [{ type: 'text', text: '[]' }] },
    ],
  };

  // keepThinkingHistory = true -> returns identical reference untouched
  const kept = stripHistoricalThinking(original, true);
  assert.equal(kept, original);

  // keepThinkingHistory = false -> strips thinking on turn 1 only, preserves turn 2 active tool chain
  const stripped = stripHistoricalThinking(original, false);
  assert.notEqual(stripped, original);
  assert.deepEqual(stripped.messages[1].content, [{ type: 'text', text: 'Prose turn 1.' }]);
  assert.equal(stripped.messages[3].content.length, 2);
  assert.equal(stripped.messages[3].content[0].type, 'thinking');
  // Original persisted message remains untouched
  assert.equal(original.messages[1].content.length, 3);
});

test('story_gm profile declares clean narrative toolset, skips NextSuggestion, supports hot settings, branch_to & lossless compaction', async () => {
  let turn = 0;
  const fixture = await hostFixture({
    config: {
      agentProfile: 'story_gm',
      keepThinkingHistory: false,
      autoCompactionEnabled: false,
      compactionKeepRecentTokens: 16,
      cacheWarming: 'off',
    },
    respond(res) {
      turn++;
      finishReply(
        res,
        `Story chapter #${turn}: Rain pours over the harbor lantern while footsteps echo across the wet cobblestones and ancient brass gears turn beneath the stone stairs.`,
      );
    },
  });

  try {
    const r1 = await fixture.request('prompt', { text: 'Open the heavy iron gate and inspect the wet stone courtyard.' });
    assert.equal(fixture.requests.length, 1);

    const declaredTools = (fixture.requests[0].tools ?? []).map(t => t.function?.name ?? t.name).sort();
    assert.deepEqual(declaredTools, ['bash', 'edit', 'lorebook_manage', 'read', 'story_board', 'write']);
    assert.equal(declaredTools.includes('codemode'), false);
    assert.equal(declaredTools.includes('agent_manage'), false);
    assert.equal(declaredTools.includes('studio_context'), false);

    // NextSuggestion must NOT trigger an extra LLM call in story_gm
    await new Promise(resolve => setTimeout(resolve, 150));
    assert.equal(fixture.requests.length, 1);

    // Hot-update keepThinkingHistory via settings command
    const settingsRes = await fixture.request('settings', {
      keepThinkingHistory: true,
      autoCompactionEnabled: false,
    });
    assert.equal(settingsRes.keepThinkingHistory, true);

    // Send turn 2 and turn 3 so compaction has earlier history to summarize
    const firstAssistant = r1.entries.findLast(e => e.role === 'assistant');
    assert.ok(firstAssistant?.id);

    await fixture.request('prompt', { text: 'Climb the spiral stair toward the bronze bell chamber.' });
    const r3 = await fixture.request('prompt', { text: 'Listen closely to the ticking mechanism behind the oak panel.' });
    assert.equal(r3.entries.filter(e => e.role === 'assistant').length, 3);
    const thirdAssistant = r3.entries.findLast(e => e.role === 'assistant');
    assert.ok(thirdAssistant?.id);

    // Compact session -> returns compaction checkpoint metadata
    const compacted = await fixture.request('compact', { instructions: 'Summarize earlier chapters concisely.' });
    assert.ok(compacted.compaction?.entryId);
    assert.equal(compacted.compaction.parentEntryId, thirdAssistant.id);
    assert.ok(compacted.compaction.summary.length > 0);

    // Edit compaction summary losslessly
    const edited = await fixture.request('update_compaction', {
      entryId: compacted.compaction.entryId,
      summary: 'Edited story chapter summary.',
    });
    assert.ok(edited.compactionEntryId);
    assert.notEqual(edited.compactionEntryId, compacted.compaction.entryId);
    assert.equal(
      edited.historyMessages.some(m => m.role === 'compactionSummary' && m.summary === 'Edited story chapter summary.'),
      true,
    );

    // Undo compaction via branch_to(parentEntryId)
    const undone = await fixture.request('branch_to', { entryId: edited.parentEntryId });
    assert.equal(undone.leafId, thirdAssistant.id);
    assert.equal(undone.historyMessages.some(m => m.role === 'compactionSummary'), false);

    // Rewind all the way back to turn 1 via branch_to
    const rewound = await fixture.request('branch_to', { entryId: firstAssistant.id });
    assert.equal(rewound.leafId, firstAssistant.id);
    assert.equal(rewound.entries.filter(e => e.role === 'assistant').length, 1);
  } finally {
    await fixture.close();
  }
});

test('scene_forge profile isolates strictly to forge_read_scene and forge_commit_scene with zero shell/fs/codemode tools', async () => {
  const fixture = await hostFixture({
    config: {
      agentProfile: 'scene_forge',
      cacheWarming: 'off',
    },
    respond(res) {
      finishReply(res, 'Scene committed cleanly.');
    },
  });

  try {
    await fixture.request('prompt', { text: 'Build a compact radar scene.' });
    assert.equal(fixture.requests.length, 1);
    const declaredTools = (fixture.requests[0].tools ?? [])
      .map(t => t.function?.name ?? t.name)
      .sort();
    assert.deepEqual(declaredTools, ['forge_commit_scene', 'forge_read_scene']);
    for (const forbidden of [
      'bash',
      'read',
      'write',
      'edit',
      'codemode',
      'story_board',
      'lorebook_manage',
      'studio_context',
    ]) {
      assert.equal(declaredTools.includes(forbidden), false, `unexpected tool ${forbidden}`);
    }
  } finally {
    await fixture.close();
  }
});
