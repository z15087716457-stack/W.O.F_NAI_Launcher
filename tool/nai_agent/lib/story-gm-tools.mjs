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

/// 供右侧常规文本 Agent 使用的完整 `story_board` 协同工具（支持卡片增删改、排序与委托组件维护代理绘制微场景）。
export const storyBoardToolDefinition = {
  name: 'story_board',
  description: [
    'Manage the active story\'s Dynamic Story Board cards (starts blank; zero fixed templates).',
    '- Lightweight native cards (`set_card`): text, tags, kv, list, meters (progress bars), or compact svg (include `summary`). Optional `position` ("top"|"bottom") or `after_id` controls placement.',
    '- Reorder cards (`reorder`): pass ordered `card_ids` array (unlisted cards follow in existing order).',
    '- Rich interactive HTML/Canvas micro-scenes: delegate via `build_scene` or `edit_scene`, or hot-update live state via `patch_state`.',
  ].join(' '),
  parameters: Type.Object({
    action: E(['list', 'get', 'set_card', 'patch_state', 'build_scene', 'edit_scene', 'reorder', 'remove_card']),
    story_id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
    id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
    title: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
    kind: Type.Optional(E(['text', 'tags', 'kv', 'list', 'meters', 'svg', 'scene'])),
    content: Type.Optional(Type.String({ maxLength: 4000 })),
    tags: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 60 }), { maxItems: 32 })),
    entries: Type.Optional(Type.Array(kvEntrySchema, { maxItems: 24 })),
    items: Type.Optional(Type.Array(checklistItemSchema, { maxItems: 32 })),
    meters: Type.Optional(Type.Array(meterItemSchema, { maxItems: 16 })),
    svg: Type.Optional(Type.String({ maxLength: 32768 })),
    summary: Type.Optional(Type.String({ maxLength: 600 })),
    state: Type.Optional(anyObjectSchema),
    initial_state: Type.Optional(anyObjectSchema),
    brief: Type.Optional(Type.String({ maxLength: 4000 })),
    instruction: Type.Optional(Type.String({ maxLength: 4000 })),
    position: Type.Optional(E(['top', 'bottom'])),
    after_id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
    card_ids: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 80 }), { minItems: 1, maxItems: 64 })),
    pinned: Type.Optional(Type.Boolean()),
  }, { additionalProperties: false }),
};

/// 主代理（Story GM）与故事专属组件子代理（Board & Forge Subagent）的极简唯一沟通口：
/// 主代理不写任何卡片 schema、排序数组、SVG 或 HTML，直接把剧情变化与界面需求交给组件子代理并接收精炼回执。
export const boardAgentBridgeToolDefinition = {
  name: 'board_agent',
  description: [
    'Communicate with this story\'s dedicated Board & Scene Craft subagent that owns the entire Dynamic Story Board (status/kv, meters, checklists, tags, notes, SVG props, interactive micro-scenes, and card ordering).',
    'Pass concrete story updates, stat/inventory/location changes, layout priorities, or visual component requests in clear natural language.',
    'The subagent persists its own memory for this story, executes all board updates/drawing/sorting, and returns a concise summary plus current board state.',
  ].join(' '),
  parameters: Type.Object({
    message: Type.String({ minLength: 1, maxLength: 6000 }),
  }, { additionalProperties: false }),
};

export const lorebookManageToolDefinition = {
  name: 'lorebook_manage',
  description: 'Manage Lorebook entries scoped exclusively to the current story (list, get, upsert, delete). Supports free-form custom category names fitting the story genre (empty string = uncategorized), optional evocative icon key (e.g. person, torii, city, castle, wave, clock, key, sword, parchment, compass, lantern, cat, anomaly, skull, dossier, shield, book, planet, chip), trigger_mode (keyword/constant/manual), secondary_keys/selective_logic, regex, priority, sticky/cooldown/delay, and recursion flags. Use sparingly when introducing persistent canon worth recalling in future chapters.',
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

export const storyGmToolDefinitions = [
  boardAgentBridgeToolDefinition,
  lorebookManageToolDefinition,
];

/// 故事专属组件子代理（`agentProfile: 'board_agent'`）的独立工具集：全权管理面板卡片、排序、SVG 与离线沙盒微场景。
export const boardAgentToolDefinitions = [
  {
    name: 'board_list',
    description: 'List all Dynamic Story Board cards in their exact current display order (with id, title, kind, summary, state, state_schema, and recent story excerpt).',
    parameters: Type.Object({}, { additionalProperties: false }),
  },
  {
    name: 'board_get_card',
    description: 'Read a single board card\'s full details including raw SVG or HTML scene source before refining it.',
    parameters: Type.Object({
      id: Type.String({ minLength: 1, maxLength: 80 }),
    }, { additionalProperties: false }),
  },
  {
    name: 'board_set_card',
    description: 'Create or update a native Dynamic Story Board card (text, tags, kv, list, meters, or sanitized svg with summary). Existing cards update in place unless position/after_id is explicitly provided.',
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
      pinned: Type.Optional(Type.Boolean()),
    }, { additionalProperties: false }),
  },
  {
    name: 'board_patch_state',
    description: 'Hot-patch an existing interactive `scene` card\'s live JSON state without reloading HTML.',
    parameters: Type.Object({
      id: Type.String({ minLength: 1, maxLength: 80 }),
      state: anyObjectSchema,
      summary: Type.Optional(Type.String({ maxLength: 600 })),
    }, { additionalProperties: false }),
  },
  {
    name: 'board_commit_scene',
    description: 'Validate and publish a self-contained offline HTML/CSS/SVG/Canvas/JS interactive `scene` card (auto-checks CSP/syntax, saves rollback snapshot, supports dual docked/popout layout & window.storyHost).',
    parameters: Type.Object({
      id: Type.String({ minLength: 1, maxLength: 80 }),
      title: Type.String({ minLength: 1, maxLength: 80 }),
      summary: Type.String({ minLength: 1, maxLength: 600 }),
      html: Type.String({ minLength: 1, maxLength: 98304 }),
      state: Type.Optional(anyObjectSchema),
      state_schema: Type.Optional(Type.Record(Type.String(), Type.String())),
      actions_emitted: Type.Optional(Type.Array(Type.String({ maxLength: 200 }), { maxItems: 24 })),
      position: Type.Optional(E(['top', 'bottom'])),
      pinned: Type.Optional(Type.Boolean()),
    }, { additionalProperties: false }),
  },
  {
    name: 'board_reorder',
    description: 'Reorder Dynamic Story Board cards by passing their IDs in desired top-to-bottom display order (any unlisted cards remain at the end in existing order). Respect manual user ordering unless layout is cluttered or requested.',
    parameters: Type.Object({
      card_ids: Type.Array(Type.String({ minLength: 1, maxLength: 80 }), { minItems: 1, maxItems: 64 }),
    }, { additionalProperties: false }),
  },
  {
    name: 'board_remove_card',
    description: 'Remove an obsolete card from the Dynamic Story Board by ID.',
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
