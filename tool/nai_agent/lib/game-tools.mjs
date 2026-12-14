import { Type } from 'typebox';
import { codemodeTools } from './codemode-tools.mjs';

const text = Type.String({ minLength: 1 });
const revision = Type.Integer({ minimum: 1 });
const fields = properties => Type.Object(properties, { additionalProperties: false });

const gameTools = [
  {
    name: 'game_read',
    description: 'Read the bound draft. Default overview includes author preferences, current selection and revision. Read guide for rules and project API, design for raw JSON, changes for hand edits since your last change.',
    parameters: fields({
      section: Type.Optional(Type.Unsafe({ type:'string', enum:['overview','guide','design','changes'] })),
      path: Type.Optional(Type.String({description:'JSON pointer under design, e.g. /program/settings'})),
    }),
  },
  {
    name: 'game_edit',
    description: 'Apply atomic edits only to the current draft at the last read revision. Use JSON pointers. No publishing or changes to saves. Keep reason spoiler-free.',
    parameters: fields({
      revision, reason: text,
      ops: Type.Array(fields({
        path: text, value: Type.Optional(Type.Unknown()),
        find: Type.Optional(text), remove: Type.Optional(Type.Boolean()),
      }), { minItems: 1 }),
    }),
  },
  {
    name: 'game_check',
    description: 'Statically check entry, references, reachability, state and missing images.',
    parameters: fields({}),
  },
  {
    name: 'game_trial',
    description: 'Rehearse a disposable draft by default. start saves an independent trial. read lists trials or inspects one. continue only when handed over. pause yields control. replay forks a trial or zero-based issue on the new draft. batch runs locally. blind requires extra requests. Steps use button IDs or zero-based native choices. No public saves.',
    parameters: fields({
      mode:Type.Optional(Type.Unsafe({type:'string',enum:['dry','read','start','continue','pause','replay','batch','blind']})),
      trial:Type.Optional(text), issue:Type.Optional(Type.Integer({minimum:0})),
      goal:Type.Optional(text), pause:Type.Optional(Type.Boolean()),
      runs:Type.Optional(Type.Integer({minimum:1,maximum:1000})),
      limit:Type.Optional(Type.Integer({minimum:1,maximum:200})),
      strategy:Type.Optional(Type.Unsafe({type:'string',enum:['explore','random','first']})),
      steps: Type.Optional(Type.Array(fields({ id:text, quantity:Type.Optional(Type.Integer({minimum:1})), fields:Type.Optional(Type.Record(Type.String(),Type.Unknown())) }))),
      seed: Type.Optional(Type.Integer({minimum:0})),
    }),
  },
  {
    name: 'game_art',
    description: 'Send a spoiler-free brief for cover, banner, logo, style, resource or scene art (backdrop, portrait, expression require target scene ID). Reference only project hashes. No image generation or installation.',
    parameters: fields({revision, name:text, role:text, width:Type.Integer({minimum:1}),
      height:Type.Integer({minimum:1}), target:Type.Optional(text), note:Type.Optional(text),
      references:Type.Optional(Type.Array(text))}),
  },
  {
    name: 'game_delegate',
    description: 'Request advice on one JSON pointer per task within the approved budget. Returns proposals only.',
    parameters: fields({revision, tasks:Type.Array(fields({path:text, request:text}),{minItems:1})}),
  },
  {
    name: 'game_undo',
    description: 'Undo the last designer handoff. Overlapping manual changes block undo. Read current revision first.',
    parameters: fields({ revision }),
  },
];

export const gameDesignerTools = execute => codemodeTools(gameTools, execute);
