import { Type } from 'typebox';
import { storyBoardToolDefinition } from './story-gm-tools.mjs';

const E = values => Type.Unsafe({
  type: values.every(Number.isInteger) ? 'integer' : typeof values[0] === 'number' ? 'number' : 'string',
  enum: values,
});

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
}, { additionalProperties: false });

export const textDomainTools = [
  {
    name: 'lorebook_manage',
    description: 'List, read, create, batch_create, update, toggle, delete or analyze Text Studio Lorebook entries. Use batch_create to populate a full module lorebook in one call, and analyze to audit keyword hits and token budgets against the active story.',
    parameters: Type.Object({
      action: E(['list', 'read', 'create', 'batch_create', 'update', 'toggle', 'delete', 'analyze']),
      id: Type.Optional(Type.String({ minLength: 1 })),
      query: Type.Optional(Type.String({ maxLength: 200 })),
      name: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
      keys: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 64 }), { maxItems: 24 })),
      content: Type.Optional(Type.String({ maxLength: 6000 })),
      enabled: Type.Optional(Type.Boolean()),
      story_id: Type.Optional(Type.Union([Type.String(), Type.Null()])),
      entries: Type.Optional(Type.Array(lorebookItemSchema, { minItems: 1, maxItems: 20 })),
    }, { additionalProperties: false }),
  },
  {
    name: 'scenario_manage',
    description: 'List, read, create, update, delete or start_story from Text Studio playable Scenario templates. Built-in templates are read-only; custom scenarios support full CRUD and optional initial CRPG quick suggestions.',
    parameters: Type.Object({
      action: E(['list', 'read', 'create', 'update', 'delete', 'start_story']),
      id: Type.Optional(Type.String({ minLength: 1 })),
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
    description: 'Patch active or specified story setup metadata (title, mode, genre, tags, memory, authors_note, adventure_notes, suggestions). Requires expected_version from a fresh text_context call to prevent overwriting recent user edits.',
    parameters: Type.Object({
      story_id: Type.Optional(Type.String({ minLength: 1 })),
      expected_version: Type.String({ minLength: 1 }),
      title: Type.Optional(Type.String({ minLength: 1, maxLength: 120 })),
      mode: Type.Optional(E(['adventure', 'story'])),
      genre: Type.Optional(Type.String({ maxLength: 200 })),
      tags: Type.Optional(Type.String({ maxLength: 300 })),
      memory: Type.Optional(Type.String({ maxLength: 8000 })),
      authors_note: Type.Optional(Type.String({ maxLength: 4000 })),
      adventure_notes: Type.Optional(adventureNotesSchema),
      suggestions: Type.Optional(Type.Array(suggestionSchema, { maxItems: 6 })),
    }, { additionalProperties: false }),
  },
  {
    name: 'story_blocks_manage',
    description: 'Create or switch stories, read paginated story blocks, append a new prose block (e.g. a drafted scene for NAI models to continue from), edit an existing block (prefer as_branch=true to preserve original text as a switchable branch), add_branch, or rewind when explicitly requested by the user.',
    parameters: Type.Object({
      action: E(['create_story', 'select_story', 'read_blocks', 'append_block', 'edit_block', 'add_branch', 'rewind']),
      story_id: Type.Optional(Type.String({ minLength: 1 })),
      expected_version: Type.Optional(Type.String({ minLength: 1 })),
      block_id: Type.Optional(Type.String({ minLength: 1 })),
      source: Type.Optional(E(['prompt', 'ai', 'user', 'edited', 'doAction', 'sayAction'])),
      text: Type.Optional(Type.String({ maxLength: 24000 })),
      as_branch: Type.Optional(Type.Boolean()),
      offset: Type.Optional(Type.Integer({ minimum: 0 })),
      limit: Type.Optional(Type.Integer({ minimum: 1, maximum: 50 })),
      mode: Type.Optional(E(['adventure', 'story'])),
      title: Type.Optional(Type.String({ minLength: 1, maxLength: 120 })),
      opening: Type.Optional(Type.String({ maxLength: 16000 })),
    }, { additionalProperties: false }),
  },
  {
    name: 'preset_manage',
    description: 'List, create, update, delete or apply Text Studio sampling presets (including third-party model reasoning effort, sampling toggle, and custom system prompt prefix/post-history settings).',
    parameters: Type.Object({
      action: E(['list', 'create', 'update', 'delete', 'apply']),
      id: Type.Optional(Type.String({ minLength: 1 })),
      name: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
      description: Type.Optional(Type.String({ maxLength: 400 })),
      temperature: Type.Optional(Type.Number({ minimum: 0, maximum: 2 })),
      top_p: Type.Optional(Type.Number({ minimum: 0.05, maximum: 1 })),
      repetition_penalty: Type.Optional(Type.Number({ minimum: 1, maximum: 1.5 })),
      max_tokens: Type.Optional(Type.Integer({ minimum: 64, maximum: 4096 })),
      stop_sequences: Type.Optional(Type.Array(Type.String({ maxLength: 64 }), { maxItems: 12 })),
      system_prompt: Type.Optional(Type.String({ maxLength: 6000 })),
      system_prompt_prefix: Type.Optional(Type.String({ maxLength: 6000 })),
      builtin_prompt_mode: Type.Optional(E(['keep', 'replace'])),
      post_history_instruction: Type.Optional(Type.String({ maxLength: 4000 })),
      reasoning_effort: Type.Optional(E(['auto', 'off', 'minimal', 'low', 'medium', 'high'])),
      send_third_party_sampling: Type.Optional(Type.Boolean()),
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
      'Read current Text Studio state: active story metadata, story_version, Adventure Notes, Memory, Author\'s Note, context token breakdown, triggered Lorebook entries, recent/paginated story blocks, and counts of stories/lorebooks/presets/scenarios. Call before any write.',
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
        'Ask one to three concise questions when inputs/preferences are missing. Options are optional and free text is always available. Wait for this tool result; do not repeat questions as queued chat or ask routine implementation approval.',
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
