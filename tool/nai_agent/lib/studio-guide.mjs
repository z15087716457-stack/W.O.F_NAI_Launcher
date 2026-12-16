import { readFile } from 'node:fs/promises';

// Only the bundled manual is addressable. Projects and tool schemas stay live.
export const studioGuides = ['start', 'routes', 'tools', 'writing', 'game', 'image'].map(topic => {
  const name = topic === 'start' ? 'AGENTS.md' : topic + '.md';
  return { topic, name, uri: 'studio://guide/' + topic, mimeType: 'text/markdown' };
});

export function readStudioGuide(topic = 'start') {
  const page = studioGuides.find(item => item.topic === topic);
  if (!page) throw new Error('Unknown Studio guide. Choose ' + studioGuides.map(p => p.topic).join(', '));
  return readFile(new URL('../studio/' + page.name, import.meta.url), 'utf8');
}

// MCP clients commonly inject the complete tools/list into every model turn.
// The explicit CLI --list / --schema commands still use the full registry.
export function studioEntrypoints(registry) {
  return [
    ...registry.filter(t => t.name === 'studio_session' || t.name === 'studio_workbench'),
    {
      name: 'studio_guide',
      description: 'Read one Studio manual topic, or supply tool for its current input schema. Offline. Start with routes or tools.',
      inputSchema: { type: 'object', additionalProperties: false, properties: {
        topic: { type: 'string', enum: studioGuides.map(page => page.topic) },
        tool: { type: 'string', description: 'Exact business tool name from the tools map.' },
      } },
    },
    {
      name: 'studio_call',
      description: 'Call one Studio business tool by name with the arguments from studio_guide. The original tool name, project, permissions and approvals apply.',
      inputSchema: { type: 'object', additionalProperties: false, required: ['name'], properties: {
        name: { type: 'string', minLength: 1 },
        arguments: { type: 'object' },
      } },
    },
  ];
}
