import { Type } from 'typebox';

// One deferred host adapter. File content and package semantics stay native.
export function createAgentManagementExtension(execute) {
  return { name: 'nai-agent-management', factory(pi) {
    pi.registerTool({ name: 'agent_manage', label: 'Agent settings', exposure: 'deferred',
      description: 'Manage Pi resources. read lists actions, editable fields, scope and activation. Use file tools for content, then refresh. Settings, MCP and registered extensions are shared. For external MCP updates, omit unchanged fields. Explicit null deletes a field. headers, env and oauth merge by key, with null deleting that key only. Built-in nai_studio accepts enabled and exposure only.',
      parameters: Type.Object({
        resource: Type.Unsafe({ type: 'string', enum: ['skills','extensions','packages','mcp','settings','instructions','templates'] }),
        action: Type.Optional(Type.String({ description: 'Defaults to read. See the resource inventory for actions.' })),
        scope: Type.Optional(Type.Unsafe({ type: 'string', enum: ['workspace','global'] })),
        id: Type.Optional(Type.String()),
        name: Type.Optional(Type.String()),
        source: Type.Optional(Type.String()),
        expected_version: Type.Optional(Type.String({ description: 'Required for settings or instructions updates. Use version from read at the same scope.' })),
        changes: Type.Optional(Type.Record(Type.String(), Type.Unknown())),
      }),
      execute: (id, params, signal) => execute('agent_manage', id, params, signal),
    });
  } };
}
