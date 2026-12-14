import { Type } from 'typebox';

export function codemodeTools(definitions, execute, outputSchemas = {}) {
  return definitions.map(definition => ({
    ...definition,
    label: definition.name,
    exposure: 'codemode',
    outputSchema: outputSchemas[definition.name] ?? Type.Object({}, { additionalProperties: true }),
    async execute(id, params, signal) {
      const result = await execute(definition.name, id, params, signal);
      return { ...result, structuredContent: result.details };
    },
  }));
}
