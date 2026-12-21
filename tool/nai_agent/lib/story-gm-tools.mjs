import { Type } from 'typebox';

const E = values => Type.Unsafe({
  type: values.every(Number.isInteger) ? 'integer' : typeof values[0] === 'number' ? 'number' : 'string',
  enum: values,
});

const kvEntrySchema = Type.Object({
  key: Type.String({ minLength: 1, maxLength: 60 }),
  value: Type.String({ maxLength: 400 }),
}, { additionalProperties: false });

const checklistItemSchema = Type.Object({
  text: Type.String({ minLength: 1, maxLength: 240 }),
  done: Type.Optional(Type.Boolean()),
}, { additionalProperties: false });

const meterItemSchema = Type.Object({
  label: Type.String({ minLength: 1, maxLength: 60 }),
  value: Type.Number(),
  max: Type.Number({ exclusiveMinimum: 0 }),
  unit: Type.Optional(Type.String({ maxLength: 24 })),
  tone: Type.Optional(E(['accent', 'ok', 'warn', 'err', 'muted'])),
  note: Type.Optional(Type.String({ maxLength: 120 })),
}, { additionalProperties: false });

const anyObjectSchema = Type.Record(Type.String(), Type.Any());

/// 供右侧常规文本 Agent 使用的完整 `story_board` 协同工具（支持卡片增删改、排序与微场景状态更新）。
export const storyBoardToolDefinition = {
  name: 'story_board',
  description: 'Read or edit native cards in a thirdParty story. Include summary for SVG. Use position or after_id for placement. reorder keeps unlisted cards last in relative order. Use patch_state for live scene data and delegate scene design to board_agent.',
  parameters: Type.Object({
    action: E(['list', 'get', 'set_card', 'patch_state', 'reorder', 'remove_card']),
    story_id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
    id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
    title: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
    kind: Type.Optional(E(['text', 'tags', 'kv', 'list', 'meters', 'svg'])),
    content: Type.Optional(Type.String({ maxLength: 4000 })),
    tags: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 60 }), { maxItems: 32 })),
    entries: Type.Optional(Type.Array(kvEntrySchema, { maxItems: 24 })),
    items: Type.Optional(Type.Array(checklistItemSchema, { maxItems: 32 })),
    meters: Type.Optional(Type.Array(meterItemSchema, { maxItems: 16 })),
    svg: Type.Optional(Type.String({ maxLength: 32768 })),
    summary: Type.Optional(Type.String({ maxLength: 600 })),
    state: Type.Optional(anyObjectSchema),
    position: Type.Optional(E(['top', 'bottom'])),
    after_id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
    card_ids: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 80 }), { minItems: 1, maxItems: 64 })),
    icon: Type.Optional(Type.String({ maxLength: 40 })),
    tone: Type.Optional(Type.String({ maxLength: 24 })),
    title_border: Type.Optional(Type.Boolean()),
    title_fill: Type.Optional(Type.Boolean()),
    pinned: Type.Optional(Type.Boolean()),
  }, { additionalProperties: false }),
};

/// 主代理（Story GM）与故事专属组件子代理（Board & Forge Subagent）的极简唯一沟通口：
/// 主代理不写任何卡片 schema、排序数组、SVG 或 HTML，直接把剧情变化与界面需求交给组件子代理并接收精炼回执。
export const boardAgentBridgeToolDefinition = {
  name: 'board_agent',
  description: 'Send facts, layout requests or visual ideas to the story’s board designer. Returns a brief reply, board_count and changed_ids when available.',
  parameters: Type.Object({
    message: Type.String({ minLength: 1, maxLength: 6000 }),
  }, { additionalProperties: false }),
};

export const lorebookManageToolDefinition = {
  name: 'lorebook_manage',
  description: 'Read story, attached pack and enabled shared lore. Upsert or delete only in the current story. Use free-form categories (empty for uncategorized), evocative icons such as parchment and precise triggers.',
  parameters: Type.Object({
    action: E(['list', 'get', 'upsert', 'delete']),
    id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
    query: Type.Optional(Type.String({ maxLength: 160 })),
    name: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
    keys: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 64 }), { maxItems: 24 })),
    content: Type.Optional(Type.String({ maxLength: 6000 })),
    enabled: Type.Optional(Type.Boolean()),
    category: Type.Optional(Type.String({ maxLength: 40 })),
    icon: Type.Optional(Type.Union([Type.String({ maxLength: 40 }), Type.Null()])),
    trigger_mode: Type.Optional(E(['keyword', 'constant', 'manual'])),
    secondary_keys: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 64 }), { maxItems: 24 })),
    selective_logic: Type.Optional(E(['andAny', 'notAll', 'notAny', 'andAll'])),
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
  }, { additionalProperties: false }),
};

export const scheduleEventToolDefinition = {
  name: 'schedule_event',
  description: [
    'Schedule in the active story. set needs a prompt. event is hidden, deadline shows a countdown (use a spoiler-free label). Player input cancels deadlines and, by default, events.',
    'Style with icon, tone, border fx, short tag and optional trigger sfx with filter and pan.',
  ].join(' '),
  parameters: Type.Object({
    action: E(['set', 'cancel', 'list']),
    id: Type.Optional(Type.String({ minLength: 1, maxLength: 64 })),
    delay_seconds: Type.Optional(Type.Integer({ minimum: 10, maximum: 600 })),
    kind: Type.Optional(E(['event', 'deadline'])),
    label: Type.Optional(Type.String({ maxLength: 80 })),
    tag: Type.Optional(Type.String({ maxLength: 12 })),
    icon: Type.Optional(Type.String({ maxLength: 40 })),
    tone: Type.Optional(Type.String({ maxLength: 24 })),
    fx: Type.Optional(E(['sweep', 'pulse', 'tremor', 'glitch', 'beacon', 'none'])),
    sfx: Type.Optional(Type.String({ maxLength: 64 })),
    sfx_filter: Type.Optional(E(['none', 'muffled', 'radio', 'echo'])),
    sfx_pan: Type.Optional(Type.Number({ minimum: -1, maximum: 1 })),
    cancel_on_user_input: Type.Optional(Type.Boolean()),
    prompt: Type.Optional(Type.String({ maxLength: 1000 })),
  }, { additionalProperties: false }),
};

const diceModifierSchema = Type.Object({
  label: Type.String({ minLength: 1, maxLength: 48 }),
  value: Type.Integer(),
}, { additionalProperties: false });

export const rollCheckToolDefinition = {
  name: 'roll_check',
  description: [
    'Roll real dice. interactive waits for the player. auto resolves now, hidden=true keeps the result secret. Support NdM, 2d20kh1, 2d20kl1, 2d6+1 and 5d6>=5. Reserve extreme odds for deliberate drama.',
    'Styles include plaque (default), horizon (odds), crest (seal), ticket (tear-off), tumbler (reels), wheel (dial) and lot (divination).',
  ].join(' '),
  parameters: Type.Object({
    mode: E(['interactive', 'auto']),
    style: Type.Optional(E(['plaque', 'horizon', 'crest', 'ticket', 'tumbler', 'wheel', 'lot'])),
    expr: Type.String({ minLength: 1, maxLength: 64 }),
    modifiers: Type.Optional(Type.Array(diceModifierSchema, { maxItems: 12 })),
    compare: Type.Optional(E(['gte', 'gt', 'lte', 'lt', 'tiered', 'pool', 'raw'])),
    dc: Type.Optional(Type.Integer()),
    partial_dc: Type.Optional(Type.Integer()),
    coc_tiers: Type.Optional(Type.Boolean()),
    crit_success: Type.Optional(Type.Integer()),
    crit_fail: Type.Optional(Type.Integer()),
    label: Type.String({ minLength: 1, maxLength: 96 }),
    icon: Type.Optional(Type.String({ maxLength: 40 })),
    tone: Type.Optional(Type.String({ maxLength: 24 })),
    hidden: Type.Optional(Type.Boolean()),
  }, { additionalProperties: false }),
};

const deckItemSchema = Type.Object({
  id: Type.String({ minLength: 1, maxLength: 64 }),
  name: Type.String({ minLength: 1, maxLength: 64 }),
  hint: Type.Optional(Type.String({ maxLength: 160 })),
  icon: Type.Optional(Type.String({ maxLength: 40 })),
  tone: Type.Optional(Type.String({ maxLength: 24 })),
  meta: Type.Optional(Type.String({ maxLength: 24 })),
  verb: Type.Optional(Type.String({ maxLength: 20 })),
  enabled: Type.Optional(Type.Boolean()),
  discardable: Type.Optional(Type.Boolean()),
}, { additionalProperties: false });

export const deckManageToolDefinition = {
  name: 'deck_manage',
  description: [
    'Configure player controls, tabs and items. Set size or custom dimensions, capacity for soft overload, meta for price/count and verb for the action.',
    'Only on explicit request, propose a new mechanic via a spoiler-free brief in the player’s language for review. Never assume approval or installation.',
    'In a running game use commands then perform the requested command with optional quantity. It commits with the completed reply. Honor blocked results. Never simulate purchases by editing the deck.',
  ].join(' '),
  parameters: Type.Object({
    action: E(['commands', 'perform', 'propose', 'get', 'configure', 'upsert_tab', 'replace_tab_items', 'remove_tab', 'upsert_item', 'remove_item']),
    title: Type.Optional(Type.String({ maxLength: 48 })),
    icon: Type.Optional(Type.String({ maxLength: 40 })),
    tone: Type.Optional(Type.String({ maxLength: 24 })),
    size: Type.Optional(E(['sm', 'md', 'lg', 'xl'])),
    width: Type.Optional(Type.Union([Type.Number({ minimum: 300, maximum: 640 }), Type.Null()])),
    max_height: Type.Optional(Type.Union([Type.Number({ minimum: 220, maximum: 520 }), Type.Null()])),
    columns: Type.Optional(Type.Union([E([1, 2]), Type.Null()])),
    brief: Type.Optional(Type.String({ minLength: 1 })),
    command: Type.Optional(Type.String({ minLength: 1 })),
    quantity: Type.Optional(Type.Integer({ minimum: 1 })),
    tab_id: Type.Optional(Type.String({ minLength: 1, maxLength: 64 })),
    tab_title: Type.Optional(Type.String({ minLength: 1, maxLength: 48 })),
    tab_icon: Type.Optional(Type.String({ maxLength: 40 })),
    tab_tone: Type.Optional(Type.String({ maxLength: 24 })),
    capacity: Type.Optional(Type.Union([Type.Integer({ minimum: 1, maximum: 999 }), Type.Null()])),
    item: Type.Optional(deckItemSchema),
    items: Type.Optional(Type.Array(deckItemSchema, { maxItems: 64 })),
    item_id: Type.Optional(Type.String({ minLength: 1, maxLength: 64 })),
  }, { additionalProperties: false }),
};

const stageChoiceSchema = Type.Object({
  mode: Type.Optional(E(['do', 'say'])),
  label: Type.String({ minLength: 1, maxLength: 36 }),
  text: Type.String({ minLength: 1, maxLength: 200 }),
  icon: Type.Optional(Type.String({ maxLength: 40 })),
  tone: Type.Optional(Type.String({ maxLength: 24 })),
  shape: Type.Optional(E(['clean', 'chamfer', 'seal', 'jagged'])),
  fx: Type.Optional(E(['none', 'blood', 'ember', 'glint', 'tremor', 'glitch', 'pulse'])),
  hint: Type.Optional(Type.String({ maxLength: 96 })),
}, { additionalProperties: false });

const stageAmbLayerSchema = Type.Object({
  id: Type.String({ minLength: 1, maxLength: 64 }),
  vol: Type.Optional(Type.Number({ minimum: 0.05, maximum: 1.0 })),
  fade: Type.Optional(Type.Integer({ minimum: 60, maximum: 6000 })),
  filter: Type.Optional(E(['none', 'muffled', 'radio', 'echo'])),
  pan: Type.Optional(Type.Number({ minimum: -1, maximum: 1 })),
  pitch: Type.Optional(Type.Number({ minimum: 0.75, maximum: 1.3 })),
}, { additionalProperties: false });

const stageBgmSchema = Type.Union([
  Type.String({ minLength: 1, maxLength: 80 }),
  Type.Object({
    id: Type.String({ minLength: 1, maxLength: 80 }),
    vol: Type.Optional(Type.Number({ minimum: 0.05, maximum: 1.0 })),
    fade: Type.Optional(Type.Integer({ minimum: 80, maximum: 6000 })),
    fadeMs: Type.Optional(Type.Integer({ minimum: 80, maximum: 6000 })),
    loop: Type.Optional(Type.Boolean()),
  }, { additionalProperties: false }),
]);

export const storyStageToolDefinition = {
  name: 'story_stage',
  description: [
    'Set subtitle (empty clears), backdrop, atmosphere (bg_fx), music, ambience or composer rim. Use latest available assets. bgm accepts custom:<id>, a track object or off. clear_amb can precede replacement layers.',
    'pulse_fx plays once. Clear persistent effects when calm. Reserve choices with optional icon, shape, fx and hint for pivotal decisions. Submit picture or ending alone.',
  ].join(' '),
  parameters: Type.Object({
    recall: Type.Optional(Type.String({minLength:2,maxLength:120,description:'Search previous story dialogue and memories on this branch. Submit alone.'})),
    state: Type.Optional(Type.String({minLength:1,maxLength:120,description:'Read a shared state id. Submit alone.'})),
    panel: Type.Optional(Type.Object({
      id: Type.String({ minLength: 1, maxLength: 120 }),
      field: Type.String({ minLength: 1, maxLength: 120 }),
      value: Type.Union([Type.Number(), Type.Boolean(), Type.String({ maxLength: 1200 }), Type.Array(Type.String({maxLength: 240}), { maxItems: 80 })]),
    }, { additionalProperties: false, description: 'Only when Prepared panels lists the field, set one absolute value. Submit alone.' })),
    picture: Type.Optional(Type.String({ minLength:1, description:'Optionally suggest one memorable visible composition to the player. Submit alone, without spoilers or information from later scenes. This never generates images.' })),
    ending: Type.Optional(Type.String({ minLength:1, description:'Only on a directed branch. Submit an earned ending alone, using the current story rules.' })),
    subtitle: Type.Optional(Type.String({ maxLength: 160 })),
    bg_fx: Type.Optional(E(['none', 'vignette', 'mist', 'embers', 'rain', 'snow', 'static'])),
    bg_tone: Type.Optional(Type.String({ maxLength: 24 })),
    bg_intensity: Type.Optional(E(['low', 'mid', 'high'])),
    pulse_fx: Type.Optional(E(['flash', 'quake', 'heartbeat'])),
    clear_bg_fx: Type.Optional(Type.Boolean()),
    bg_image: Type.Optional(Type.String({ maxLength: 80 })),
    bg_transition: Type.Optional(E(['fade', 'black'])),
    bg_blur: Type.Optional(Type.Boolean()),
    clear_bg_image: Type.Optional(Type.Boolean()),
    composer_fx: Type.Optional(E(['none', 'mist', 'embers', 'frost', 'pulse', 'sweep', 'glitch'])),
    composer_tone: Type.Optional(Type.String({ maxLength: 24 })),
    clear_composer_fx: Type.Optional(Type.Boolean()),
    bgm: Type.Optional(stageBgmSchema),
    clear_bgm: Type.Optional(Type.Boolean()),
    amb_layers: Type.Optional(Type.Array(stageAmbLayerSchema, { maxItems: 6 })),
    clear_amb: Type.Optional(Type.Boolean()),
    choices: Type.Optional(Type.Array(stageChoiceSchema, { maxItems: 4 })),
  }, { additionalProperties: false }),
};

export const storyGmToolDefinitions = [
  boardAgentBridgeToolDefinition,
  lorebookManageToolDefinition,
  scheduleEventToolDefinition,
  rollCheckToolDefinition,
  deckManageToolDefinition,
  storyStageToolDefinition,
];

/// 故事专属组件子代理（`agentProfile: 'board_agent'`）的独立工具集：全权管理面板卡片、排序、SVG 与离线沙盒微场景。
export const boardAgentToolDefinitions = [
  {
    name: 'board_list',
    description: 'List cards in display order with state, schema, summaries and recent story excerpt.',
    parameters: Type.Object({}, { additionalProperties: false }),
  },
  {
    name: 'board_get_card',
    description: 'Read a full card including its SVG or scene HTML before refining it.',
    parameters: Type.Object({
      id: Type.String({ minLength: 1, maxLength: 80 }),
    }, { additionalProperties: false }),
  },
  {
    name: 'board_set_card',
    description: 'Create or update a native card in place. Supply summary for SVG. Use position or after_id to place it. pinned controls inclusion in context.',
    parameters: Type.Object({
      id: Type.String({ minLength: 1, maxLength: 80 }),
      title: Type.String({ minLength: 1, maxLength: 80 }),
      kind: E(['text', 'tags', 'kv', 'list', 'meters', 'svg']),
      content: Type.Optional(Type.String({ maxLength: 4000 })),
      tags: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 60 }), { maxItems: 32 })),
      entries: Type.Optional(Type.Array(kvEntrySchema, { maxItems: 24 })),
      items: Type.Optional(Type.Array(checklistItemSchema, { maxItems: 32 })),
      meters: Type.Optional(Type.Array(meterItemSchema, { maxItems: 16 })),
      svg: Type.Optional(Type.String({ maxLength: 32768 })),
      summary: Type.Optional(Type.String({ maxLength: 600 })),
      position: Type.Optional(E(['top', 'bottom'])),
      after_id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
      icon: Type.Optional(Type.String({ maxLength: 40 })),
      tone: Type.Optional(Type.String({ maxLength: 24 })),
      title_border: Type.Optional(Type.Boolean()),
      title_fill: Type.Optional(Type.Boolean()),
      pinned: Type.Optional(Type.Boolean()),
    }, { additionalProperties: false }),
  },
  {
    name: 'board_patch_state',
    description: 'Patch live scene JSON without reloading HTML.',
    parameters: Type.Object({
      id: Type.String({ minLength: 1, maxLength: 80 }),
      state: anyObjectSchema,
      summary: Type.Optional(Type.String({ maxLength: 600 })),
    }, { additionalProperties: false }),
  },
  {
    name: 'board_commit_scene',
    description: 'Validate and save one self-contained offline HTML/CSS/SVG/Canvas/JS scene with window.storyHost. Checks CSP and syntax and saves a rollback snapshot.',
    parameters: Type.Object({
      id: Type.String({ minLength: 1, maxLength: 80 }),
      title: Type.String({ minLength: 1, maxLength: 80 }),
      summary: Type.String({ minLength: 1, maxLength: 600 }),
      html: Type.String({ minLength: 1, maxLength: 98304 }),
      state: Type.Optional(anyObjectSchema),
      state_schema: Type.Optional(Type.Record(Type.String(), Type.String())),
      actions_emitted: Type.Optional(Type.Array(Type.String({ maxLength: 200 }), { maxItems: 24 })),
      position: Type.Optional(E(['top', 'bottom'])),
      after_id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
      icon: Type.Optional(Type.String({ maxLength: 40 })),
      tone: Type.Optional(Type.String({ maxLength: 24 })),
      title_border: Type.Optional(Type.Boolean()),
      title_fill: Type.Optional(Type.Boolean()),
      pinned: Type.Optional(Type.Boolean()),
    }, { additionalProperties: false }),
  },
  {
    name: 'board_reorder',
    description: 'Order cards top to bottom by ID. Unlisted cards follow in their original order.',
    parameters: Type.Object({
      card_ids: Type.Array(Type.String({ minLength: 1, maxLength: 80 }), { minItems: 1, maxItems: 64 }),
    }, { additionalProperties: false }),
  },
  {
    name: 'board_remove_card',
    description: 'Remove a card by ID.',
    parameters: Type.Object({
      id: Type.String({ minLength: 1, maxLength: 80 }),
    }, { additionalProperties: false }),
  },
];

/// 兼容旧名导出（`scene_forge` 现统一映射到故事专属 `board_agent` 工具集）。
export const sceneForgeToolDefinitions = boardAgentToolDefinitions;

export function storyGmTools(execute) {
  return storyGmToolDefinitions.map(definition => ({
    name: definition.name,
    label: definition.name,
    description: definition.description,
    parameters: definition.parameters,
    execute: (id, params, signal) => execute(definition.name, id, params, signal),
  }));
}

export function boardAgentTools(execute) {
  return boardAgentToolDefinitions.map(definition => ({
    name: definition.name,
    label: definition.name,
    description: definition.description,
    parameters: definition.parameters,
    execute: (id, params, signal) => execute(definition.name, id, params, signal),
  }));
}

export const sceneForgeTools = boardAgentTools;
