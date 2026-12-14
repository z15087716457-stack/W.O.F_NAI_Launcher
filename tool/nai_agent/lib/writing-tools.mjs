import { readFile } from 'node:fs/promises';
import { relative, isAbsolute, sep } from 'node:path';
import { createReadTool, createWriteTool, createEditTool } from '@earendil-works/pi-coding-agent';
import { canonical } from './extensions/permissions.mjs';
import { Type } from 'typebox';
import { codemodeTools } from './codemode-tools.mjs';

import {
  novelWriterToolDefinitions, novelArchivistToolDefinitions,
  novelArchivistReadOnlyToolDefinitions, outputSchemas,
} from './writing-schemas.mjs';
export {
  novelWriterToolDefinitions, novelArchivistToolDefinitions, novelArchivistReadOnlyToolDefinitions,
} from './writing-schemas.mjs';

function wrapAll(defs, execute) {
  return codemodeTools(defs, execute, outputSchemas);
}

export function novelWriterTools(execute) {
  return wrapAll(novelWriterToolDefinitions, execute);
}

export function novelArchivistTools(execute) {
  return wrapAll(novelArchivistToolDefinitions, execute);
}

export function novelArchivistReadOnlyTools(execute) {
  return wrapAll(novelArchivistReadOnlyToolDefinitions, execute);
}

// Retain Pi's native schema, edit matching and file mutation queue. Only the
// Studio service commits bytes so versions, conflicts and review stay intact.
export function writingFileTools(root, execute, archivist) {
  const writeTool = archivist ? 'novel_index_write' : 'novel_write_file';
  async function projectPath(file) {
    const path = relative(root, await canonical(file));
    if (isAbsolute(path) || path.split(sep)[0] === '..') throw new Error('File outside writing workspace');
    return path.split(sep).join('/');
  }
  function mutation(create) {
    const tool = create(root);
    if (!archivist) {
      tool.parameters = Type.Object({
        ...tool.parameters.properties,
        reason: Type.Optional(Type.String({ maxLength: 400, description: 'Reason for the change, shown in manuscript review.' })),
      }, { additionalProperties: false });
    }
    return {
      ...tool,
      async execute(id, args, signal, ...rest) {
        let original, receipt;
        const tool = create(root, { operations: {
          mkdir: async () => {}, // Created by Studio only after permission checks.
          access: projectPath,
          async readFile(file) {
            const bytes = await readFile(file);
            original = bytes.toString('utf8').replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n');
            return bytes;
          },
          async writeFile(file, content) {
            const path = await projectPath(file);
            const params = { path, content, expected_content: original };
            if (!archivist && args.reason) params.reason = args.reason;
            receipt = await execute(writeTool, id, params, signal);
          },
        } });
        await tool.execute(id, args, signal, ...rest);
        return receipt;
      },
    };
  }
  return [createReadTool(root, { operations: { access: projectPath, readFile } }),
    mutation(createWriteTool), mutation(createEditTool)];
}
