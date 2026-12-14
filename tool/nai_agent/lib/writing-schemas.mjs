import { Type } from 'typebox';

const E = values => Type.Unsafe({
  type: values.every(Number.isInteger) ? 'integer' : typeof values[0] === 'number' ? 'number' : 'string',
  enum: values,
});

// Match Dart's WritingLocationRef.toReadArgs so a script can pass a hit straight to novel_read_lines.
const locations = Type.Array(Type.Object({
  path: Type.String(), start_line: Type.Integer(), end_line: Type.Integer(),
}));
const resultSchema = properties => Type.Object(properties, { additionalProperties: true });
export const outputSchemas = {
  novel_search: resultSchema({ text: Type.String(), locations, truncated: Type.Boolean() }),
  novel_read_lines: resultSchema({ path: Type.String(), text: Type.String() }),
  novel_archivist: resultSchema({ reply: Type.String(), locations }),
  novel_audit_parallel: resultSchema({ shards: Type.Array(resultSchema({ summary: Type.String(), locations })) }),
};

const world = Type.Optional(Type.String({ minLength: 1, maxLength: 120,
  description: 'Exact book name from novel_status or workspace_tree. Use world, never book or a numeric position.' }));

const novelStatusTool = {
  name: 'novel_status',
  description: 'Workspace overview, current book, chapter counts and index coverage.',
  parameters: Type.Object({
    world,
  }, { additionalProperties: false }),
};

const novelTocTool = {
  name: 'novel_toc',
  description: 'Outline and index headings with 1-based line ranges.',
  parameters: Type.Object({
    world,
  }, { additionalProperties: false }),
};

const novelReadLinesTool = {
  name: 'novel_read_lines',
  description: 'Read a file by inclusive 1-based lines. Accepts a locations entry directly. Returns numbered text.',
  parameters: Type.Object({
    path: Type.String({ minLength: 1, maxLength: 260 }),
    start_line: Type.Optional(Type.Integer({ minimum: 1 })),
    end_line: Type.Optional(Type.Integer({ minimum: 1 })),
  }, { additionalProperties: false }),
};

const novelSearchTool = {
  name: 'novel_search',
  description: 'Search text or regex. Returns text, locations and truncated.',
  parameters: Type.Object({
    query: Type.String({ minLength: 1, maxLength: 200 }),
    world,
    scope: Type.Optional(E(['body', 'index', 'outline', 'all'])),
    context_lines: Type.Optional(Type.Integer({ minimum: 0, maximum: 5 })),
    max_hits: Type.Optional(Type.Integer({ minimum: 1, maximum: 200 })),
    fixed_string: Type.Optional(Type.Boolean()),
  }, { additionalProperties: false }),
};

const novelCheckTool = {
  name: 'novel_check',
  description: 'Check chapter numbering, headings and encoding. note_over_limit is advisory.',
  parameters: Type.Object({ world }, { additionalProperties: false }),
};

const writerCheckTool = {
  ...novelCheckTool,
  parameters: Type.Object({
    world,
    fix: Type.Optional(Type.Boolean({ description: 'Repair encoding only when writing is enabled.' })),
  }, { additionalProperties: false }),
};

const novelEditLinesTool = {
  name: 'novel_edit_lines',
  description: 'Replace a 1-based inclusive line range. Existing chapters may require approval.',
  parameters: Type.Object({
    path: Type.String({ minLength: 1, maxLength: 260 }),
    start_line: Type.Integer({ minimum: 1 }),
    end_line: Type.Integer({ minimum: 1 }),
    replacement: Type.String({ maxLength: 120000 }),
    reason: Type.Optional(Type.String({ maxLength: 400 })),
  }, { additionalProperties: false }),
};

const novelExportTool = {
  name: 'novel_export',
  description: 'Export the book to TXT and EPUB in 导出/.',
  parameters: Type.Object({
    world,
    cover_path: Type.Optional(Type.String({ maxLength: 260 })),
    subtitle: Type.Optional(Type.String({ maxLength: 160 })),
    description: Type.Optional(Type.String({ maxLength: 600 })),
  }, { additionalProperties: false }),
};

const novelArchivistBridgeTool = {
  name: 'novel_archivist',
  description: 'If enabled, ask the archivist to verify facts or, with write access, update an index. Pass returned locations to novel_read_lines.',
  parameters: Type.Object({
    message: Type.String({ minLength: 1, maxLength: 6000 }),
    world,
  }, { additionalProperties: false }),
};

const novelAuditParallelTool = {
  name: 'novel_audit_parallel',
  description: 'Run read-only consistency checks. Returns shards with summaries and locations.',
  parameters: Type.Object({
    world,
    tasks: Type.Array(Type.Object({
      title: Type.String({ minLength: 1, maxLength: 80 }),
      scope_label: Type.String({ minLength: 1, maxLength: 80 }),
      instruction: Type.String({ minLength: 1, maxLength: 2000 }),
    }, { additionalProperties: false }), { minItems: 1, maxItems: 6 }),
  }, { additionalProperties: false }),
};

const novelWorkspaceOrganizeTool = {
  name: 'novel_workspace_organize',
  description: 'Organize files, folders and books. Only switch_book is available in discussion mode. choose_target asks where to save notes when no book is selected.',
  parameters: Type.Object({
    action: E([
      'create_folder',
      'create_doc',
      'create_index',
      'create_scratchpad',
      'create_book',
      'rename',
      'move',
      'set_kind',
      'switch_book',
      'choose_target',
    ]),
    name: Type.Optional(Type.String({ minLength: 1, maxLength: 120 })),
    path: Type.Optional(Type.String({ minLength: 1, maxLength: 260 })),
    parent_folder: Type.Optional(Type.String({ maxLength: 120 })),
    node_id: Type.Optional(Type.String({ maxLength: 120 })),
    kind: Type.Optional(E(['folder', 'doc', 'index', 'scratchpad', 'book'])),
    word_limit: Type.Optional(Type.Integer({ minimum: 100, maximum: 500000 })),
    content: Type.Optional(Type.String({ maxLength: 200000 })),
    book_key: Type.Optional(Type.String({ maxLength: 120 })),
  }, { additionalProperties: false }),
};

const novelIndexPatchTool = {
  name: 'novel_index_patch',
  description: 'Replace a 1-based inclusive range in an allowed index file.',
  parameters: Type.Object({
    path: Type.String({ minLength: 1, maxLength: 260 }),
    start_line: Type.Integer({ minimum: 1 }),
    end_line: Type.Integer({ minimum: 1 }),
    replacement: Type.String({ maxLength: 120000 }),
  }, { additionalProperties: false }),
};

export const novelWriterToolDefinitions = [
  novelStatusTool,
  novelTocTool,
  novelReadLinesTool,
  novelSearchTool,
  writerCheckTool,
  novelEditLinesTool,
  novelWorkspaceOrganizeTool,
  novelExportTool,
  novelArchivistBridgeTool,
  novelAuditParallelTool,
];

export const novelArchivistToolDefinitions = [
  novelStatusTool,
  novelTocTool,
  novelReadLinesTool,
  novelSearchTool,
  novelCheckTool,
  novelIndexPatchTool,
];

export const novelArchivistReadOnlyToolDefinitions = [
  novelStatusTool,
  novelTocTool,
  novelReadLinesTool,
  novelSearchTool,
  novelCheckTool,
];
