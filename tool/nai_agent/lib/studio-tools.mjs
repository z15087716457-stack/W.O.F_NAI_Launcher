import { Type } from 'typebox';
import { domainTools } from './domain-tools.mjs';

export function studioTools(execute, extraToolNames = []) {
  const tool = (name, description, parameters) => ({
    name, label: name, description, parameters,
    execute: (id, params, signal) => execute(name, id, params, signal),
  });
  return [
    tool('studio_context', 'Read Studio summary or scope=draft for editable originals, block documents, dependencies and field_versions. fields selects draft keys. Never copy effective preset text back. For a long result pass next_cursor as cursor with scope=continuation to read the same snapshot without repeating a write.',
      Type.Object({
        scope: Type.Optional(Type.Unsafe({type:'string', enum:['summary','draft','continuation']})),
        fields: Type.Optional(Type.Array(Type.String({minLength:1}), {minItems:1})),
        cursor: Type.Optional(Type.String({minLength:1})),
      })),
    tool('image_read', 'Read exactly one image_id (selected on canvas, gallery:<ID>, online:<source>:<work>:<page> or draft reference) or workspace-relative path. visual (default) gives pixels without prompt metadata. metadata skips pixels, both returns both. Legacy metadata_only is an alternative to mode.',
      Type.Object({
        image_id: Type.Optional(Type.String({minLength:1})), path: Type.Optional(Type.String({minLength:1})),
        mode: Type.Optional(Type.Unsafe({type:'string',enum:['visual','metadata','both']})),
        metadata_only: Type.Optional(Type.Boolean()),
      }, {oneOf:[{required:['image_id']},{required:['path']}], not:{required:['mode','metadata_only']}})),
    tool('prompt_update', 'Patch draft fields with expected field_versions from studio_context(scope=draft). Model changes need sampler too. Map clear_characters→characters, seed_lock→seed, quality_toggle→quality_preset. Use generation_prepare.images_per_request for counts, not n_samples. Backup and recheck before write. For block_overwrite_risk use block_manage. include=["draft"] adds full readback.',
      Type.Object({ changes: Type.Record(Type.String(), Type.Unknown()),
        expected: Type.Record(Type.String(), Type.String()),
        include: Type.Optional(Type.Array(Type.Literal('draft'), {minItems:1,maxItems:1})) })),
    ...domainTools.filter(definition => extraToolNames.includes(definition.name))
      .map(definition => tool(definition.name, definition.description, definition.parameters)),
    ...(extraToolNames.includes('ask_user') ? [
      tool('ask_user', 'Ask for missing input or preferences. Free text is always available. Wait for the answer without repeating the question or asking routine approval.',
        Type.Object({ questions: Type.Array(Type.Object({
          id: Type.String(), question: Type.String(),
          options: Type.Optional(Type.Array(Type.String(), { maxItems: 8 })),
        }), { minItems: 1, maxItems: 3 }) })),
    ] : []),
  ];
}
