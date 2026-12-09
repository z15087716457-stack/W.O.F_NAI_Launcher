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

const lorebookCategorySchema = Type.String({ maxLength: 40 });
const lorebookTriggerModeSchema = E(['keyword', 'constant', 'manual']);
const lorebookSelectiveLogicSchema = E(['andAny', 'notAll', 'notAny', 'andAll']);

const promptModuleSchema = Type.Object({
  id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
  name: Type.String({ minLength: 1, maxLength: 120 }),
  content: Type.String({ maxLength: 8000 }),
  enabled: Type.Optional(Type.Boolean()),
  category: Type.Optional(Type.String({ maxLength: 40 })),
}, { additionalProperties: false });

const lorebookItemSchema = Type.Object({
  name: Type.String({ minLength: 1, maxLength: 80 }),
  keys: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 64 }), { maxItems: 24 })),
  content: Type.String({ minLength: 1, maxLength: 6000 }),
  enabled: Type.Optional(Type.Boolean()),
  story_id: Type.Optional(Type.Union([Type.String(), Type.Null()])),
  group_id: Type.Optional(Type.Union([Type.String(), Type.Null()])),
  category: Type.Optional(lorebookCategorySchema),
  icon: Type.Optional(Type.Union([Type.String({ maxLength: 40 }), Type.Null()])),
  trigger_mode: Type.Optional(lorebookTriggerModeSchema),
  secondary_keys: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 64 }), { maxItems: 24 })),
  selective_logic: Type.Optional(lorebookSelectiveLogicSchema),
  case_sensitive: Type.Optional(Type.Boolean()),
  match_whole_words: Type.Optional(Type.Boolean()),
  use_regex: Type.Optional(Type.Boolean()),
  priority: Type.Optional(Type.Integer({ minimum: -999, maximum: 9999 })),
  sticky: Type.Optional(Type.Integer({ minimum: 0, maximum: 99 })),
  cooldown: Type.Optional(Type.Integer({ minimum: 0, maximum: 99 })),
  delay: Type.Optional(Type.Integer({ minimum: 0, maximum: 999 })),
  exclude_recursion: Type.Optional(Type.Boolean()),
  prevent_recursion: Type.Optional(Type.Boolean()),
  delay_until_recursion: Type.Optional(Type.Boolean()),
  highlight_in_prose: Type.Optional(Type.Union([Type.Boolean(), Type.Null()])),
}, { additionalProperties: false });

export const textDomainTools = [
  {
    name: 'persona_manage',
    description: 'Manage Player Personas (list, get, create, update, delete, set_default, bind_story). Personas define the player protagonist identity and {{user}} macro expansion cleanly in <turn_context> without invalidating static System Prompt KV cache.',
    parameters: Type.Object({
      action: E(['list', 'get', 'create', 'update', 'delete', 'set_default', 'bind_story']),
      id: Type.Optional(Type.String({ minLength: 1 })),
      story_id: Type.Optional(Type.String({ minLength: 1 })),
      persona_id: Type.Optional(Type.Union([Type.String(), Type.Null()])),
      name: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
      summary: Type.Optional(Type.String({ maxLength: 200 })),
      description: Type.Optional(Type.String({ maxLength: 6000 })),
      pov_hint: Type.Optional(Type.String({ maxLength: 200 })),
      is_default: Type.Optional(Type.Boolean()),
    }, { additionalProperties: false }),
  },
  {
    name: 'lorebook_manage',
    description: 'List, read, create, batch_create, update, toggle, delete, batch_move, set_categories, or analyze Story Codex (Lorebook) entries. Category is a free-form story/group custom label (empty string = uncategorized; create genre-specific categories freely, e.g. "PTQ特殊异常"). Optional icon / category_icons picks a crisp glyph from the shared icon library (e.g. person, groups, torii, city, castle, landscape, wave, clock, key, sword, scroll, compass, lantern, cat, anomaly, skull, dossier, shield, book, planet, chip). Supports trigger_mode (keyword/constant/manual), secondary_keys + selective_logic, regex/whole-word/case-sensitive, priority, sticky/cooldown/delay, recursion flags, and highlight_in_prose.',
    parameters: Type.Object({
      action: E(['list', 'read', 'create', 'batch_create', 'update', 'toggle', 'delete', 'batch_move', 'set_categories', 'analyze']),
      id: Type.Optional(Type.String({ minLength: 1 })),
      ids: Type.Optional(Type.Array(Type.String({ minLength: 1 }), { minItems: 1, maxItems: 64 })),
      categories: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 40 }), { maxItems: 32 })),
      category_icons: Type.Optional(Type.Record(Type.String({ minLength: 1, maxLength: 40 }), Type.String({ maxLength: 40 }))),
      scope: Type.Optional(E(['active_story', 'all', 'unassigned'])),
      query: Type.Optional(Type.String({ maxLength: 200 })),
      name: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
      keys: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 64 }), { maxItems: 24 })),
      content: Type.Optional(Type.String({ maxLength: 6000 })),
      enabled: Type.Optional(Type.Boolean()),
      story_id: Type.Optional(Type.Union([Type.String(), Type.Null()])),
      group_id: Type.Optional(Type.Union([Type.String(), Type.Null()])),
      category: Type.Optional(lorebookCategorySchema),
      icon: Type.Optional(Type.Union([Type.String({ maxLength: 40 }), Type.Null()])),
      trigger_mode: Type.Optional(lorebookTriggerModeSchema),
      secondary_keys: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 64 }), { maxItems: 24 })),
      selective_logic: Type.Optional(lorebookSelectiveLogicSchema),
      case_sensitive: Type.Optional(Type.Boolean()),
      match_whole_words: Type.Optional(Type.Boolean()),
      use_regex: Type.Optional(Type.Boolean()),
      priority: Type.Optional(Type.Integer({ minimum: -999, maximum: 9999 })),
      sticky: Type.Optional(Type.Integer({ minimum: 0, maximum: 99 })),
      cooldown: Type.Optional(Type.Integer({ minimum: 0, maximum: 99 })),
      delay: Type.Optional(Type.Integer({ minimum: 0, maximum: 999 })),
      exclude_recursion: Type.Optional(Type.Boolean()),
      prevent_recursion: Type.Optional(Type.Boolean()),
      delay_until_recursion: Type.Optional(Type.Boolean()),
      highlight_in_prose: Type.Optional(Type.Union([Type.Boolean(), Type.Null()])),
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
      alternate_openings: Type.Optional(Type.Array(Type.String({ maxLength: 16000 }), { maxItems: 12 })),
      character_name: Type.Optional(Type.String({ maxLength: 120 })),
      linked_lore_group_id: Type.Optional(Type.Union([Type.String(), Type.Null()])),
      opening_index: Type.Optional(Type.Integer({ minimum: 0, maximum: 32 })),
      persona_id: Type.Optional(Type.Union([Type.String(), Type.Null()])),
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
      persona_id: Type.Optional(Type.Union([Type.String(), Type.Null()])),
      lore_token_budget: Type.Optional(Type.Integer({ minimum: 0, maximum: 65536 })),
      lore_scan_depth: Type.Optional(Type.Integer({ minimum: 1, maximum: 30 })),
      lore_recursive_scanning: Type.Optional(Type.Boolean()),
    }, { additionalProperties: false }),
  },
  {
    name: 'story_blocks_manage',
    description: 'Create, switch, delete, or fork_story (parallel timeline branch cloning blocks, lorebooks, board, and Pi session leaf), read paginated blocks, append prose, edit blocks (prefer as_branch=true to keep original branch), add_branch, or rewind (syncs Pi session tree on thirdParty stories).',
    parameters: Type.Object({
      action: E(['create_story', 'select_story', 'delete_story', 'fork_story', 'read_blocks', 'append_block', 'edit_block', 'add_branch', 'rewind']),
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
      persona_id: Type.Optional(Type.Union([Type.String(), Type.Null()])),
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
      prompt_modules: Type.Optional(Type.Array(promptModuleSchema, { maxItems: 32 })),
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
