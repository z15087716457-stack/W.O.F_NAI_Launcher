import { Type } from 'typebox';
import { codemodeTools } from './codemode-tools.mjs';

const text = Type.String({ minLength: 1 });
const revision = Type.Integer({ minimum: 0 });
const fields = properties => Type.Object(properties, { additionalProperties: false });

const rpTools = [
  {
    name: 'rp_read',
    description: 'Read the bound RP Workshop draft. Default overview returns title, current focus, revision, actors, openings, lore, panels, deck and media inventory. Read guide for the complete RP schema & authoring guide, or design with an optional JSON pointer (e.g. /openings/0/lines, /panels, /lore) for raw JSON.',
    parameters: fields({
      section: Type.Optional(Type.Unsafe({ type: 'string', enum: ['overview', 'guide', 'design'] })),
      path: Type.Optional(Type.String({ description: 'JSON pointer under design, e.g. /openings/0/lines or /panels' })),
    }),
  },
  {
    name: 'rp_edit',
    description: 'Apply atomic JSON-pointer edits to the current RP draft at the last read revision. Can edit any part of the playable RP script: title, description, player, world, guidance, notes, atmosphere, openings & stage/audio cues, actors & profiles, lore, panels (including HTML/SVG micro-scenes), and action deck. No publishing or save changes.',
    parameters: fields({
      revision,
      reason: text,
      task: Type.Optional(Type.String({maxLength:100,description:'Use the same unique task id for all changes in one author request.'})),
      ops: Type.Array(fields({
        path: text,
        value: Type.Optional(Type.Unknown()),
        find: Type.Optional(text),
        remove: Type.Optional(Type.Boolean()),
      }), { minItems: 1 }),
    }),
  },
  {
    name: 'rp_check',
    description: 'Statically check the RP draft for empty title/openings, broken actor/backdrop/audio references, invalid HTML/SVG panels, and missing media files.',
    parameters: fields({}),
  },
  {
    name: 'rp_art',
    description: 'Send a brief to the RP Art Desk for cover, backdrop, portrait, expression, or resource art. Reference only existing project artwork hashes. No image generation or installation.',
    parameters: fields({
      revision,
      name: text,
      role: text,
      width: Type.Integer({ minimum: 1 }),
      height: Type.Integer({ minimum: 1 }),
      target: Type.Optional(text),
      note: Type.Optional(text),
      references: Type.Optional(Type.Array(text)),
    }),
  },
  {
    name: 'rp_undo',
    description: 'Undo the last RP designer edit at the current revision. Read current revision first.',
    parameters: fields({ revision }),
  },
];

export const rpDesignerTools = execute => codemodeTools(rpTools, execute);
