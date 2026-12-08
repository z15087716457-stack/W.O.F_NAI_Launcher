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

export const storyBoardToolDefinition = {
  name: 'story_board',
  description: [
    'Manage the active story\'s Dynamic Story Board cards (starts blank; zero fixed templates).',
    '- Lightweight native cards (`set_card`): text, tags, kv, list, meters (progress bars), or compact svg (include `summary`).',
    '- Rich interactive HTML/Canvas micro-scenes (maps, compasses, ambient scenes, custom UIs): delegate to the isolated Scene Forge subagent via `build_scene` or `edit_scene` (keeps raw HTML out of main story history; returns a compact stateSchema contract).',
    '- Fast state updates (`patch_state`): hot-patch an existing `scene` card\'s live JSON `state` in ~20 tokens with zero reload.',
  ].join(' '),
  parameters: Type.Object({
    action: E(['list', 'get', 'set_card', 'patch_state', 'build_scene', 'edit_scene', 'remove_card']),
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
    pinned: Type.Optional(Type.Boolean()),
  }, { additionalProperties: false }),
};

export const storyGmToolDefinitions = [
  storyBoardToolDefinition,
  {
    name: 'lorebook_manage',
    description: 'Manage Lorebook entries scoped exclusively to the current story (list, get, upsert, delete). Use sparingly when introducing persistent canon (characters, factions, locations, rules) worth recalling in future chapters.',
    parameters: Type.Object({
      action: E(['list', 'get', 'upsert', 'delete']),
      id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
      query: Type.Optional(Type.String({ maxLength: 160 })),
      name: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
      keys: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 64 }), { maxItems: 24 })),
      content: Type.Optional(Type.String({ maxLength: 6000 })),
      enabled: Type.Optional(Type.Boolean()),
    }, { additionalProperties: false }),
  },
];

export const sceneForgeToolDefinitions = [
  {
    name: 'forge_read_scene',
    description: 'Read the target scene card\'s current HTML source, live state JSON, summary, state_schema, and active story context before refining it.',
    parameters: Type.Object({}, { additionalProperties: false }),
  },
  {
    name: 'forge_commit_scene',
    description: 'Validate and publish the self-contained offline HTML/CSS/SVG/Canvas/JS scene card to the story board. Saves a rollback snapshot automatically and returns validation errors if any CSP/syntax rules fail.',
    parameters: Type.Object({
      title: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
      summary: Type.String({ minLength: 1, maxLength: 600 }),
      html: Type.String({ minLength: 1, maxLength: 98304 }),
      state: Type.Optional(anyObjectSchema),
      state_schema: Type.Optional(Type.Record(Type.String(), Type.String())),
      actions_emitted: Type.Optional(Type.Array(Type.String({ maxLength: 200 }), { maxItems: 24 })),
    }, { additionalProperties: false }),
  },
];

export function storyGmTools(execute) {
  return storyGmToolDefinitions.map(definition => ({
    name: definition.name,
    label: definition.name,
    description: definition.description,
    parameters: definition.parameters,
    execute: (id, params, signal) => execute(definition.name, id, params, signal),
  }));
}

export function sceneForgeTools(execute) {
  return sceneForgeToolDefinitions.map(definition => ({
    name: definition.name,
    label: definition.name,
    description: definition.description,
    parameters: definition.parameters,
    execute: (id, params, signal) => execute(definition.name, id, params, signal),
  }));
}
