import test from 'node:test';
import assert from 'node:assert/strict';
import {
  boardAgentTools,
  storyBoardToolDefinition,
  storyGmTools,
  sceneForgeTools,
} from '../lib/story-gm-tools.mjs';
import { stripHistoricalThinking } from '../lib/thinking-context.mjs';
import { hostFixture, finishReply } from './fixture-host.mjs';

test('storyGmTools exposes clean narrative bridge (board_agent + lorebook_manage + schedule_event + roll_check + deck_manage + story_stage) while story_board keeps reorder schema', () => {
  const defs = storyGmTools(async () => ({ content: [] }));
  const names = defs.map(d => d.name);
  assert.deepEqual(names, ['board_agent', 'lorebook_manage', 'schedule_event', 'roll_check', 'deck_manage', 'story_stage']);
  const scheduleDef = defs.find(d => d.name === 'schedule_event');
  assert.deepEqual(scheduleDef.parameters.properties.action.enum, ['set', 'cancel', 'list']);
  assert.deepEqual(scheduleDef.parameters.properties.kind.enum, ['event', 'deadline']);
  assert.deepEqual(scheduleDef.parameters.properties.fx.enum, ['sweep', 'pulse', 'tremor', 'glitch', 'beacon', 'none']);
  assert.equal(scheduleDef.parameters.properties.icon.type, 'string');
  assert.ok(scheduleDef.parameters.properties.tag);
  assert.ok(scheduleDef.parameters.properties.tone);
  assert.ok(scheduleDef.parameters.properties.delay_seconds);
  assert.ok(scheduleDef.parameters.properties.sfx);
  assert.deepEqual(scheduleDef.parameters.properties.sfx_filter.enum, ['none', 'muffled', 'radio', 'echo']);
  assert.ok(scheduleDef.parameters.properties.sfx_pan);

  const rollDef = defs.find(d => d.name === 'roll_check');
  assert.deepEqual(rollDef.parameters.properties.mode.enum, ['interactive', 'auto']);
  assert.deepEqual(rollDef.parameters.properties.style.enum, ['plaque', 'horizon', 'crest', 'ticket', 'tumbler', 'wheel', 'lot']);
  assert.deepEqual(rollDef.parameters.properties.compare.enum, ['gte', 'gt', 'lte', 'lt', 'tiered', 'pool', 'raw']);
  assert.ok(rollDef.parameters.properties.expr);
  assert.ok(rollDef.parameters.properties.modifiers);
  assert.ok(rollDef.parameters.properties.dc);

  const deckDef = defs.find(d => d.name === 'deck_manage');
  assert.equal(deckDef.parameters.properties.brief.minLength, 1);
  assert.equal(deckDef.parameters.properties.quantity.minimum, 1);
  assert.equal(deckDef.parameters.properties.command.type, 'string');
  assert.deepEqual(deckDef.parameters.properties.action.enum, [
    'commands',
    'perform',
    'propose',
    'get',
    'configure',
    'upsert_tab',
    'replace_tab_items',
    'remove_tab',
    'upsert_item',
    'remove_item',
  ]);
  assert.deepEqual(deckDef.parameters.properties.size.enum, ['sm', 'md', 'lg', 'xl']);
  assert.ok(deckDef.parameters.properties.capacity);
  assert.ok(deckDef.parameters.properties.item);
  assert.ok(deckDef.parameters.properties.items);
  const stageDef = defs.find(d => d.name === 'story_stage');
  assert.deepEqual(stageDef.parameters.properties.bg_fx.enum, ['none', 'vignette', 'mist', 'embers', 'rain', 'snow', 'static']);
  assert.deepEqual(stageDef.parameters.properties.bg_intensity.enum, ['low', 'mid', 'high']);
  assert.deepEqual(stageDef.parameters.properties.pulse_fx.enum, ['flash', 'quake', 'heartbeat']);
  assert.deepEqual(stageDef.parameters.properties.composer_fx.enum, ['none', 'mist', 'embers', 'frost', 'pulse', 'sweep', 'glitch']);
  assert.ok(stageDef.parameters.properties.composer_tone);
  assert.ok(stageDef.parameters.properties.clear_composer_fx);
  assert.ok(stageDef.parameters.properties.choices);
  assert.deepEqual(stageDef.parameters.properties.choices.items.properties.shape.enum, ['clean', 'chamfer', 'seal', 'jagged']);
  assert.deepEqual(stageDef.parameters.properties.choices.items.properties.fx.enum, ['none', 'blood', 'ember', 'glint', 'tremor', 'glitch', 'pulse']);
  const panel = stageDef.parameters.properties.panel;
  assert.deepEqual(Object.keys(panel.properties).sort(), ['field', 'id', 'value']);
  assert.deepEqual([...panel.required].sort(), ['field', 'id', 'value']);
  assert.equal(panel.additionalProperties, false);
  assert.equal(panel.properties.value.anyOf.find(item => item.type === 'array').maxItems, 80);
  assert.ok(stageDef.parameters.properties.subtitle);
  assert.ok(stageDef.parameters.properties.clear_bg_fx);
  assert.ok(stageDef.parameters.properties.bg_image);
  assert.deepEqual(stageDef.parameters.properties.bg_transition.enum, ['fade', 'black']);
  assert.ok(stageDef.parameters.properties.bg_blur);
  assert.ok(stageDef.parameters.properties.clear_bg_image);
  assert.ok(stageDef.parameters.properties.amb_layers);
  assert.deepEqual(stageDef.parameters.properties.amb_layers.items.properties.filter.enum, ['none', 'muffled', 'radio', 'echo']);
  assert.ok(stageDef.parameters.properties.clear_amb);
  const actions = storyBoardToolDefinition.parameters.properties.action.enum;
  assert.deepEqual(actions, [
    'list',
    'get',
    'set_card',
    'patch_state',
    'reorder',
    'remove_card',
  ]);
  const kinds = storyBoardToolDefinition.parameters.properties.kind.enum;
  assert.deepEqual(kinds, ['text', 'tags', 'kv', 'list', 'meters', 'svg']);
  assert.ok(storyBoardToolDefinition.parameters.properties.card_ids);
  assert.ok(storyBoardToolDefinition.parameters.properties.position);
  assert.ok(storyBoardToolDefinition.parameters.properties.after_id);
});

test('boardAgentTools (and sceneForgeTools alias) exposes strictly the 7 board & scene craft tools', () => {
  const expected = [
    'board_list',
    'board_get_card',
    'board_set_card',
    'board_patch_state',
    'board_commit_scene',
    'board_reorder',
    'board_remove_card',
  ];
  assert.deepEqual(boardAgentTools(async () => ({ content: [] })).map(d => d.name), expected);
  assert.deepEqual(sceneForgeTools(async () => ({ content: [] })).map(d => d.name), expected);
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
    assert.deepEqual(declaredTools, ['bash', 'board_agent', 'codemode', 'deck_manage', 'edit', 'lorebook_manage', 'read', 'roll_check', 'schedule_event', 'story_stage', 'write']);
    assert.equal(declaredTools.includes('story_board'), false);
    assert.equal(declaredTools.includes('agent_manage'), false);
    assert.equal(declaredTools.includes('studio_context'), false);
    assert.doesNotMatch(fixture.requests[0].messages[0].content, /Tool map:/);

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
    await assert.rejects(fixture.request('branch_to', { entryId: 'missing' }), /not found/i);
    const alternate = await fixture.request('prompt', { text: 'Wait for the blue ferry at the pier.' });
    const visible = JSON.stringify(fixture.requests.at(-1).messages);
    assert.match(visible, /blue ferry/);
    assert.doesNotMatch(visible, /oak panel|spiral stair|Edited story chapter summary/);
    const back = await fixture.request('branch_to', { entryId: thirdAssistant.id });
    assert.match(JSON.stringify(back.historyMessages), /oak panel/);
    assert.doesNotMatch(JSON.stringify(back.historyMessages), /blue ferry/);
    const other = await fixture.request('branch_to', { entryId: alternate.entries.findLast(e => e.role === 'assistant').id });
    assert.match(JSON.stringify(other.historyMessages), /blue ferry/);
  } finally {
    await fixture.close();
  }
});

test('board_agent (and legacy scene_forge alias) adds only the 7 board tools to the creative base', async () => {
  const expectedTools = [
    'bash',
    'board_commit_scene',
    'board_get_card',
    'board_list',
    'board_patch_state',
    'board_remove_card',
    'board_reorder',
    'board_set_card',
    'codemode', 'edit', 'read', 'write',
  ];
  for (const profile of ['board_agent', 'scene_forge']) {
    const fixture = await hostFixture({
      config: {
        agentProfile: profile,
        cacheWarming: 'off',
      },
      respond(res) {
        finishReply(res, 'Board updated cleanly.');
      },
    });

    try {
      await fixture.request('prompt', { text: 'Update status card and reorder top.' });
      assert.equal(fixture.requests.length, 1);
      const declaredTools = (fixture.requests[0].tools ?? [])
        .map(t => t.function?.name ?? t.name)
        .sort();
      assert.deepEqual(declaredTools, expectedTools);
      assert.doesNotMatch(fixture.requests[0].messages[0].content, /Tool map:/);
      for (const forbidden of [
        'story_board',
        'board_agent',
        'lorebook_manage',
        'schedule_event',
        'roll_check',
        'deck_manage',
        'story_stage',
        'studio_context',
      ]) {
        assert.equal(declaredTools.includes(forbidden), false, `unexpected tool ${forbidden} in ${profile}`);
      }
    } finally {
      await fixture.close();
    }
  }
});

test('inline stage and RP memory use the same number of GM HTTP requests as prose alone', async () => {
  const replies = ['Rain.', '<bg id="hall"/>Rain.<rp-update>{"memory":[{"kind":"fact","text":"Rain"}]}</rp-update>'];
  const fixture = await hostFixture({
    config: {agentProfile: 'story_gm', nextSuggestion: false, cacheWarming: 'off'},
    respond: response => finishReply(response, replies.shift()),
  });
  try {
    await fixture.request('prompt', {text:'Look outside.'});
    assert.equal(fixture.requests.length,1);
    const second = await fixture.request('prompt', {text:'Remember the rain.'});
    assert.equal(second.entries.at(-1).role,'assistant');
    assert.match(JSON.stringify(second.messages.at(-1)), /<rp-update>/);
    await new Promise(resolve=>setTimeout(resolve,160));
    assert.equal(fixture.requests.length,2);
  } finally {
    await fixture.close();
  }
});
