import { Type } from 'typebox';
import { storyBoardToolDefinition } from './story-gm-tools.mjs';

const E = values => Type.Unsafe({
  type: values.every(Number.isInteger) ? 'integer' : typeof values[0] === 'number' ? 'number' : 'string',
  enum: values,
});

const engineSchema = E(['officialNai', 'thirdParty']);

const reasoningEffortSchema = E([
  'auto',
  'off',
  'none',
  'minimal',
  'low',
  'medium',
  'on',
  'high',
  'xhigh',
  'max',
]);

const suggestionSchema = Type.Object({
  mode: E(['do', 'say']),
  label: Type.String({ minLength: 1, maxLength: 24 }),
  text: Type.String({ minLength: 1, maxLength: 240 }),
}, { additionalProperties: false });

const adventureNotesSchema = Type.Object({
  location: Type.Optional(Type.String({ maxLength: 200 })),
  statuses: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 40 }), { maxItems: 24 })),
  items: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 60 }), { maxItems: 48 })),
  add_statuses: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 40 }), { maxItems: 16 })),
  remove_statuses: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 40 }), { maxItems: 16 })),
  add_items: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 60 }), { maxItems: 24 })),
  remove_items: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 60 }), { maxItems: 24 })),
}, { additionalProperties: false });

const lorebookItemSchema = Type.Object({
  name: Type.String({ minLength: 1, maxLength: 80 }),
  keys: Type.Array(Type.String({ minLength: 1, maxLength: 64 }), { minItems: 1, maxItems: 24 }),
  content: Type.String({ minLength: 1, maxLength: 6000 }),
  enabled: Type.Optional(Type.Boolean()),
  story_id: Type.Optional(Type.Union([Type.String(), Type.Null()])),
  group_id: Type.Optional(Type.Union([Type.String(), Type.Null()])),
}, { additionalProperties: false });

export const textDomainTools = [
  {
    name: 'lorebook_manage',
    description: 'List, read, create, batch_create, update, toggle, delete, batch_move, or analyze Story Codex (Lorebook) entries. Entries belong either to one story (story_id), a shared worldbook group (group_id), or unassigned. Use batch_create to populate a module in one call, and analyze to audit keyword hits and token budgets scoped to the target story.',
    parameters: Type.Object({
      action: E(['list', 'read', 'create', 'batch_create', 'update', 'toggle', 'delete', 'batch_move', 'analyze']),
      id: Type.Optional(Type.String({ minLength: 1 })),
      ids: Type.Optional(Type.Array(Type.String({ minLength: 1 }), { minItems: 1, maxItems: 64 })),
      scope: Type.Optional(E(['active_story', 'all', 'unassigned'])),
      query: Type.Optional(Type.String({ maxLength: 200 })),
      name: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
      keys: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 64 }), { maxItems: 24 })),
      content: Type.Optional(Type.String({ maxLength: 6000 })),
      enabled: Type.Optional(Type.Boolean()),
      story_id: Type.Optional(Type.Union([Type.String(), Type.Null()])),
      group_id: Type.Optional(Type.Union([Type.String(), Type.Null()])),
      entries: Type.Optional(Type.Array(lorebookItemSchema, { minItems: 1, maxItems: 20 })),
    }, { additionalProperties: false }),
  },
  {
    name: 'lorebook_group_manage',
    description: 'Manage shared Story Codex worldbook groups (list, create, update, delete) and attach_story / detach_story so multiple stories can share one reusable setting pack cleanly.',
    parameters: Type.Object({
      action: E(['list', 'create', 'update', 'delete', 'attach_story', 'detach_story']),
      id: Type.Optional(Type.String({ minLength: 1 })),
      name: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
      description: Type.Optional(Type.String({ maxLength: 400 })),
      story_id: Type.Optional(Type.String({ minLength: 1 })),
    }, { additionalProperties: false }),
  },
  {
    name: 'scenario_manage',
    description: 'List, read, create, update, delete, or start_story from playable Scenario templates (supports supported_engines and optional thirdParty board_blueprint). When calling start_story, ALWAYS pass engine ("officialNai" or "thirdParty") matching the user\'s choice (engine is locked at story creation) and optionally model_id/provider_id from text_context.available_models.',
    parameters: Type.Object({
      action: E(['list', 'read', 'create', 'update', 'delete', 'start_story']),
      id: Type.Optional(Type.String({ minLength: 1 })),
      engine: Type.Optional(engineSchema),
      supported_engines: Type.Optional(Type.Array(engineSchema, { minItems: 1, maxItems: 2 })),
      board_blueprint: Type.Optional(Type.String({ maxLength: 4000 })),
      model_id: Type.Optional(Type.String({ minLength: 1, maxLength: 160 })),
      provider_id: Type.Optional(Type.String({ minLength: 1, maxLength: 120 })),
      mode: Type.Optional(E(['adventure', 'story'])),
      title: Type.Optional(Type.String({ minLength: 1, maxLength: 120 })),
      description: Type.Optional(Type.String({ maxLength: 600 })),
      folder: Type.Optional(Type.String({ maxLength: 60 })),
      genre: Type.Optional(Type.String({ maxLength: 200 })),
      tags: Type.Optional(Type.String({ maxLength: 300 })),
      memory: Type.Optional(Type.String({ maxLength: 8000 })),
      authors_note: Type.Optional(Type.String({ maxLength: 4000 })),
      opening: Type.Optional(Type.String({ maxLength: 16000 })),
      adventure_notes: Type.Optional(adventureNotesSchema),
      initial_suggestions: Type.Optional(Type.Array(suggestionSchema, { maxItems: 6 })),
    }, { additionalProperties: false }),
  },
  {
    name: 'story_setup_update',
    description: 'Patch a story\'s metadata, same-engine model selection, or engine-specific parameters. Requires expected_version from a fresh text_context call. Engine is locked at birth (cannot switch officialNai <-> thirdParty); for thirdParty stories, configure memory, authors_note, system_prompt, system_prompt_prefix, reasoning_effort, keep_thinking_history, auto_compaction_enabled, and use board_agent/story_board instead of legacy NAI adventure_notes/ATTG.',
    parameters: Type.Object({
      story_id: Type.Optional(Type.String({ minLength: 1 })),
      expected_version: Type.String({ minLength: 1 }),
      title: Type.Optional(Type.String({ minLength: 1, maxLength: 120 })),
      folder: Type.Optional(Type.String({ maxLength: 60 })),
      mode: Type.Optional(E(['adventure', 'story'])),
      model_id: Type.Optional(Type.String({ minLength: 1, maxLength: 160 })),
      provider_id: Type.Optional(Type.String({ minLength: 1, maxLength: 120 })),
      genre: Type.Optional(Type.String({ maxLength: 200 })),
      tags: Type.Optional(Type.String({ maxLength: 300 })),
      memory: Type.Optional(Type.String({ maxLength: 8000 })),
      authors_note: Type.Optional(Type.String({ maxLength: 4000 })),
      adventure_notes: Type.Optional(adventureNotesSchema),
      suggestions: Type.Optional(Type.Array(suggestionSchema, { maxItems: 6 })),
      system_prompt: Type.Optional(Type.String({ maxLength: 6000 })),
      system_prompt_prefix: Type.Optional(Type.String({ maxLength: 6000 })),
      reasoning_effort: Type.Optional(reasoningEffortSchema),
      keep_thinking_history: Type.Optional(Type.Boolean()),
      auto_compaction_enabled: Type.Optional(Type.Boolean()),
      send_third_party_sampling: Type.Optional(Type.Boolean()),
      temperature: Type.Optional(Type.Number({ minimum: 0, maximum: 2 })),
      top_p: Type.Optional(Type.Number({ minimum: 0.05, maximum: 1 })),
      max_tokens: Type.Optional(Type.Integer({ minimum: 64, maximum: 6144 })),
      stop_sequences: Type.Optional(Type.Array(Type.String({ maxLength: 64 }), { maxItems: 12 })),
    }, { additionalProperties: false }),
  },
  {
    name: 'story_blocks_manage',
    description: 'Create, switch, or delete local stories, read paginated blocks, append prose, edit blocks (prefer as_branch=true to keep original branch), add_branch, or rewind (syncs Pi session tree on thirdParty stories). When creating a story, explicitly pass engine ("officialNai" or "thirdParty") and optionally model_id/provider_id.',
    parameters: Type.Object({
      action: E(['create_story', 'select_story', 'delete_story', 'read_blocks', 'append_block', 'edit_block', 'add_branch', 'rewind']),
      story_id: Type.Optional(Type.String({ minLength: 1 })),
      expected_version: Type.Optional(Type.String({ minLength: 1 })),
      block_id: Type.Optional(Type.String({ minLength: 1 })),
      source: Type.Optional(E(['prompt', 'ai', 'user', 'edited', 'doAction', 'sayAction', 'oocUser', 'oocAi'])),
      text: Type.Optional(Type.String({ maxLength: 24000 })),
      as_branch: Type.Optional(Type.Boolean()),
      offset: Type.Optional(Type.Integer({ minimum: 0 })),
      limit: Type.Optional(Type.Integer({ minimum: 1, maximum: 50 })),
      engine: Type.Optional(engineSchema),
      model_id: Type.Optional(Type.String({ minLength: 1, maxLength: 160 })),
      provider_id: Type.Optional(Type.String({ minLength: 1, maxLength: 120 })),
      mode: Type.Optional(E(['adventure', 'story'])),
      title: Type.Optional(Type.String({ minLength: 1, maxLength: 120 })),
      folder: Type.Optional(Type.String({ maxLength: 60 })),
      genre: Type.Optional(Type.String({ maxLength: 200 })),
      tags: Type.Optional(Type.String({ maxLength: 300 })),
      memory: Type.Optional(Type.String({ maxLength: 8000 })),
      authors_note: Type.Optional(Type.String({ maxLength: 4000 })),
      opening: Type.Optional(Type.String({ maxLength: 16000 })),
    }, { additionalProperties: false }),
  },
  {
    name: 'preset_manage',
    description: 'List, create, update, delete, or apply dual-engine presets: Official NovelAI sampling presets (engine="officialNai": default, strict_gm, creative, custom) and Third-Party Pi style presets (engine="thirdParty": pi_balanced, pi_deep_rp, custom with system_prompt_prefix, keep_thinking_history, auto_compaction_enabled/threshold, reasoning_effort). Applying a preset requires matching the active story engine.',
    parameters: Type.Object({
      action: E(['list', 'create', 'update', 'delete', 'apply']),
      id: Type.Optional(Type.String({ minLength: 1 })),
      engine: Type.Optional(engineSchema),
      name: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
      description: Type.Optional(Type.String({ maxLength: 400 })),
      temperature: Type.Optional(Type.Number({ minimum: 0, maximum: 2 })),
      top_p: Type.Optional(Type.Number({ minimum: 0.05, maximum: 1 })),
      max_tokens: Type.Optional(Type.Integer({ minimum: 64, maximum: 6144 })),
      stop_sequences: Type.Optional(Type.Array(Type.String({ maxLength: 64 }), { maxItems: 12 })),
      system_prompt: Type.Optional(Type.String({ maxLength: 6000 })),
      system_prompt_prefix: Type.Optional(Type.String({ maxLength: 6000 })),
      reasoning_effort: Type.Optional(reasoningEffortSchema),
      keep_thinking_history: Type.Optional(Type.Boolean()),
      auto_compaction_enabled: Type.Optional(Type.Boolean()),
      auto_compaction_threshold: Type.Optional(Type.Number({ minimum: 0.5, maximum: 0.95 })),
      send_third_party_sampling: Type.Optional(Type.Boolean()),
    }, { additionalProperties: false }),
  },
  {
    name: 'board_agent',
    description: 'Delegate Dynamic Story Board design, card updates, SVG props, interactive HTML/Canvas micro-scenes, and layout sorting to the target thirdParty story\'s persistent Board & Scene Craft subagent (shares the exact same per-story craft session as the Story GM and Forge sidebar). Preferred for rich visual components or multi-card board redesigns.',
    parameters: Type.Object({
      story_id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
      message: Type.String({ minLength: 1, maxLength: 6000 }),
    }, { additionalProperties: false }),
  },
  storyBoardToolDefinition,
];

export function textTools(execute, extraToolNames = []) {
  const tool = (name, description, parameters) => ({
    name,
    label: name,
    description,
    parameters,
    execute: (id, params, signal) => execute(name, id, params, signal),
  });
  return [
    tool(
      'text_context',
      'Read current Text Studio state: active story metadata (including locked engine officialNai/thirdParty, model_id, provider_id, story_version, board_cards summary or NAI ATTG/adventure_notes, attached_lore_group_ids), engine-accurate context token breakdown, available_models list, stories list, shared lorebook_groups, and paginated story blocks. Always call before writing.',
      Type.Object({
        scope: Type.Optional(E(['summary', 'active_story', 'full'])),
        story_id: Type.Optional(Type.String({ minLength: 1 })),
        block_offset: Type.Optional(Type.Integer({ minimum: 0 })),
        block_limit: Type.Optional(Type.Integer({ minimum: 1, maximum: 50 })),
      }, { additionalProperties: false }),
    ),
    ...textDomainTools
      .filter(definition => extraToolNames.includes(definition.name))
      .map(definition => tool(definition.name, definition.description, definition.parameters)),
    ...(extraToolNames.includes('ask_user') ? [
      tool(
        'ask_user',
        'Ask one to three concise questions when inputs/preferences are missing (e.g. officialNai vs thirdParty engine, genre, tone). Options are optional and free text is always available. Wait for this tool result; do not repeat questions as queued chat or ask routine implementation approval.',
        Type.Object({
          questions: Type.Array(Type.Object({
            id: Type.String(),
            question: Type.String(),
            options: Type.Optional(Type.Array(Type.String(), { maxItems: 8 })),
          }), { minItems: 1, maxItems: 3 }),
        }),
      ),
    ] : []),
  ];
}
