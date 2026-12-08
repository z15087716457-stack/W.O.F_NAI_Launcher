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

export const storyGmToolDefinitions = [
  {
    name: 'story_board',
    description: 'Manage the active story\'s Dynamic Story Board cards (location, status, inventory, quests, relationships, clues, or novel outline/timeline). Only create cards that fit the story genre when meaningful state changes occur.',
    parameters: Type.Object({
      action: E(['list', 'set_card', 'remove_card']),
      id: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
      title: Type.Optional(Type.String({ minLength: 1, maxLength: 80 })),
      kind: Type.Optional(E(['text', 'tags', 'kv', 'list'])),
      content: Type.Optional(Type.String({ maxLength: 4000 })),
      tags: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 60 }), { maxItems: 32 })),
      entries: Type.Optional(Type.Array(kvEntrySchema, { maxItems: 24 })),
      items: Type.Optional(Type.Array(checklistItemSchema, { maxItems: 32 })),
      pinned: Type.Optional(Type.Boolean()),
    }, { additionalProperties: false }),
  },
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

export function storyGmTools(execute) {
  return storyGmToolDefinitions.map(definition => ({
    name: definition.name,
    label: definition.name,
    description: definition.description,
    parameters: definition.parameters,
    execute: (id, params, signal) => execute(definition.name, id, params, signal),
  }));
}
