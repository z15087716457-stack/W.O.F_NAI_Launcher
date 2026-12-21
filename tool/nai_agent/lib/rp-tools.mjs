import { Type } from 'typebox';
import { codemodeTools } from './codemode-tools.mjs';

const text = Type.String({ minLength: 1 });
const revision = Type.Integer({ minimum: 0 });
const fields = properties => Type.Object(properties, { additionalProperties: false });

const rpTools = [
  {
    name: 'rp_read',
    description: 'Read the bound RP Workshop draft. Default overview returns title, current focus, revision, actors, openings, lore, panels, deck and media inventory. Start with quickstart. Use simulate with state and steps (kind action/item with id, scene with id and patch, turn with reply, newGame with opening and opt-in inherit, or reset). No saves or model calls. Read guide by chapter, examples, assets, preview with role/input/state/opening, render with beat/size/image or panel and steps (selector click, value sets a control), or guide for the RP schema & authoring guide, or design with an optional JSON pointer (e.g. /openings/0/lines, /panels, /lore) for raw JSON.',
    parameters: fields({
      progress:Type.Optional(Type.Array(text)),
      respectLocks:Type.Optional(Type.Boolean()),
      strictFields:Type.Optional(Type.Boolean()),
      inspect:Type.Optional(Type.Unsafe({type:'string',enum:['memory','gm','all']})),
      surface:Type.Optional(Type.Unsafe({type:'string',enum:['stage','player','deck','openings','goals','ending','collection']})),
      simulate:Type.Optional(Type.Array(Type.Record(Type.String(),Type.Unknown()))),
      section: Type.Optional(Type.Unsafe({ type: 'string', enum: ['overview', 'guide', 'design','assets','examples','preview','render','simulate','quickstart'] })),
      chapter:Type.Optional(text),
      input:Type.Optional(Type.String({maxLength:12000})),
      state:Type.Optional(Type.Record(Type.String(),Type.Unknown())),
      role:Type.Optional(text),
      opening:Type.Optional(revision),
      beat:Type.Optional(revision),
      width:Type.Optional(Type.Integer({minimum:320,maximum:1920})),
      height:Type.Optional(Type.Integer({minimum:320,maximum:1080})),
      image:Type.Optional(Type.Boolean({description:'Vision models only. Forward the returned image block via image(result.image). Use text(result.imageResult) for status and avoid printing the image bytes.'})),
      panel:Type.Optional(text),
      steps: Type.Optional(Type.Array(Type.Union([
        fields({selector:text,value:Type.Optional(Type.String({maxLength:300})),phase:Type.Optional(Type.Unsafe({type:'string',enum:['ready','generating','paused']}))}),
        fields({kind:Type.Unsafe({type:'string',enum:['action','item','turn','scene','reset','newGame']}),opening:Type.Optional(revision),inherit:Type.Optional(Type.Boolean()),bypass:Type.Optional(Type.Boolean()),id:Type.Optional(text),reply:Type.Optional(Type.Record(Type.String(),Type.Unknown())),patch:Type.Optional(Type.Record(Type.String(),Type.Unknown())),version:Type.Optional(revision),paused:Type.Optional(Type.Boolean()),generating:Type.Optional(Type.Boolean())}),
      ]))),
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
    description: 'Return blocking errors, nonblocking warnings and suggestions for state flow, conditions, host APIs, empty title/openings, broken actor/backdrop/audio references, invalid HTML/SVG panels, and missing media files.',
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
    description: 'Undo the last RP designer edit at the current revision. Optionally provide task to undo the uninterrupted edits of that task only. Read current revision first.',
    parameters: fields({ revision, task: Type.Optional(text) }),
  },
];

// Pi passes only structuredContent into CodeMode when a tool has an output schema.
// Keep the host metadata small. Expose pixels only to the requesting render call.
export const rpDesignerTools = execute => codemodeTools(rpTools, execute).map(tool => {
  if (tool.name !== 'rp_read') return tool;
  return { ...tool, async execute(id, params, signal) {
    const result = await tool.execute(id, params, signal);
    if (params.section !== 'render' || params.image !== true) return result;
    const image = result.content?.find(block => block.type === 'image' && block.data);
    return image ? { ...result, structuredContent: { ...result.structuredContent, image } } : result;
  } };
});
