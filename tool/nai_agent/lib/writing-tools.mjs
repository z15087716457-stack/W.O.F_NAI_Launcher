import { Type } from 'typebox';

const E = values => Type.Unsafe({
  type: values.every(Number.isInteger) ? 'integer' : typeof values[0] === 'number' ? 'number' : 'string',
  enum: values,
});

const novelStatusTool = {
  name: 'novel_status',
  description: 'Inspect overview of worlds/books in this writing workspace, chapter counts, word counts, latest chapter, index/outline/archive flags, and note.md character budget.',
  parameters: Type.Object({
    world: Type.Optional(Type.String({ maxLength: 120 })),
  }, { additionalProperties: false }),
};

const novelTocTool = {
  name: 'novel_toc',
  description: 'List Markdown section headings and exact 1-based line ranges ([Lstart-Lend]) for the outline and fact index of a world/book.',
  parameters: Type.Object({
    world: Type.Optional(Type.String({ maxLength: 120 })),
  }, { additionalProperties: false }),
};

const novelPrepTool = {
  name: 'novel_prep',
  description: 'Surgical context preparation for drafting or continuing a chapter without bloating context: returns persona, note.md, previous chapter tail N lines, matching outline sections, and matching fact-index sections in one pass.',
  parameters: Type.Object({
    world: Type.Optional(Type.String({ maxLength: 120 })),
    outline_queries: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 80 }), { maxItems: 12 })),
    index_queries: Type.Optional(Type.Array(Type.String({ minLength: 1, maxLength: 80 }), { maxItems: 12 })),
    tail_lines: Type.Optional(Type.Integer({ minimum: 1, maximum: 300 })),
    chapter: Type.Optional(Type.String({ maxLength: 16 })),
    include_tail: Type.Optional(Type.Boolean()),
    include_persona: Type.Optional(Type.Boolean()),
    include_note: Type.Optional(Type.Boolean()),
  }, { additionalProperties: false }),
};

const novelReadLinesTool = {
  name: 'novel_read_lines',
  description: 'Read exact 1-based line range from any file inside the writing project (always prefixes exact line numbers so citations are 100% accurate).',
  parameters: Type.Object({
    path: Type.String({ minLength: 1, maxLength: 260 }),
    start_line: Type.Optional(Type.Integer({ minimum: 1 })),
    end_line: Type.Optional(Type.Integer({ minimum: 1 })),
  }, { additionalProperties: false }),
};

const novelSearchTool = {
  name: 'novel_search',
  description: 'Deterministic search across body chapters, fact index, outline, or all workspace files. Returns exact relative_path:line matches.',
  parameters: Type.Object({
    query: Type.String({ minLength: 1, maxLength: 200 }),
    world: Type.Optional(Type.String({ maxLength: 120 })),
    scope: Type.Optional(E(['body', 'index', 'outline', 'all'])),
    context_lines: Type.Optional(Type.Integer({ minimum: 0, maximum: 5 })),
    max_hits: Type.Optional(Type.Integer({ minimum: 1, maximum: 200 })),
    fixed_string: Type.Optional(Type.Boolean()),
  }, { additionalProperties: false }),
};

const novelCheckTool = {
  name: 'novel_check',
  description: 'Verify chapter numbering continuity, leading `# ` title headings, UTF-8 without BOM + LF line endings, and note.md word budget. Set fix=true to repair BOM/CRLF automatically.',
  parameters: Type.Object({
    world: Type.Optional(Type.String({ maxLength: 120 })),
    fix: Type.Optional(Type.Boolean()),
  }, { additionalProperties: false }),
};

const novelWriteFileTool = {
  name: 'novel_write_file',
  description: 'Create or overwrite a Markdown file inside the writing workspace (UTF-8 without BOM, LF). Respects user write permission: blocked in discuss (read-only) mode; in standard mode, new chapters/note.md/outlines write directly while major edits to existing body chapters stage a Diff for user approval; in yolo mode writes directly.',
  parameters: Type.Object({
    path: Type.String({ minLength: 1, maxLength: 260 }),
    content: Type.String({ maxLength: 200000 }),
    reason: Type.Optional(Type.String({ maxLength: 400 })),
  }, { additionalProperties: false }),
};

const novelEditLinesTool = {
  name: 'novel_edit_lines',
  description: 'Surgically replace a 1-based inclusive line range [start_line..end_line] in an existing workspace Markdown file. Respects user write permission (stages a Diff confirmation gate on existing body chapters in standard mode).',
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
  description: 'Export the active world/book chapters natively into both EPUB 3 (.epub) and mobile-friendly TXT (.txt) inside 导出/.',
  parameters: Type.Object({
    world: Type.Optional(Type.String({ maxLength: 120 })),
    cover_path: Type.Optional(Type.String({ maxLength: 260 })),
    subtitle: Type.Optional(Type.String({ maxLength: 160 })),
    description: Type.Optional(Type.String({ maxLength: 600 })),
  }, { additionalProperties: false }),
};

const novelArchivistBridgeTool = {
  name: 'novel_archivist',
  description: [
    'Communicate with the book\'s persistent Archivist subagent ("图书馆资料员") so the Writer stays focused on prose without polluting its context with old chapters.',
    'Use this to: (1) query cross-chapter facts/names/items/timelines (returns concise conclusion + exact `path:start-end` location list),',
    '(2) sync the fact index (`资料/<world>.md`) after finishing or editing a chapter,',
    '(3) run a consistency check on recent chapters, or (4) draft a world compendium (`资料/<world>_图鉴草稿.md`) for archiving.',
    'If the user disabled the independent Archivist (solo Writer mode), this tool reports that so you can use novel_search/novel_read_lines directly.',
  ].join(' '),
  parameters: Type.Object({
    message: Type.String({ minLength: 1, maxLength: 6000 }),
    world: Type.Optional(Type.String({ maxLength: 120 })),
  }, { additionalProperties: false }),
};

const novelAuditParallelTool = {
  name: 'novel_audit_parallel',
  description: 'Launch multiple concurrent read-only Archivist subagents to audit large multi-chapter ranges or distinct consistency dimensions (e.g. names/appearance, timeline, inventory/ammo, POV knowledge boundaries) in parallel without polluting Writer context. Each shard returns only suspected contradictions and exact `path:start-end` locations.',
  parameters: Type.Object({
    world: Type.Optional(Type.String({ maxLength: 120 })),
    tasks: Type.Array(Type.Object({
      title: Type.String({ minLength: 1, maxLength: 80 }),
      scope_label: Type.String({ minLength: 1, maxLength: 80 }),
      instruction: Type.String({ minLength: 1, maxLength: 2000 }),
    }, { additionalProperties: false }), { minItems: 1, maxItems: 6 }),
  }, { additionalProperties: false }),
};

const novelWorkspaceOrganizeTool = {
  name: 'novel_workspace_organize',
  description: [
    'Organize the Writing Studio free-area file tree (create foldable folders, docs, index files, scratchpads with optional word budget, or book/volume switchers; rename/move nodes; change semantic kind; or switch active book).',
    'Respects discuss (read-only) mode and never silently deletes existing disk files.',
  ].join(' '),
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

const novelIndexWriteTool = {
  name: 'novel_index_write',
  description: 'Write or create a fact-index Markdown file inside `资料/` or any file registered as an `index` node in the workspace tree. Physically blocked from writing body chapters (`正文/`) or non-index files.',
  parameters: Type.Object({
    path: Type.String({ minLength: 1, maxLength: 260 }),
    content: Type.String({ maxLength: 200000 }),
  }, { additionalProperties: false }),
};

const novelIndexPatchTool = {
  name: 'novel_index_patch',
  description: 'Replace a 1-based inclusive line range [start_line..end_line] strictly inside a registered `index` file or `资料/` Markdown file (UTF-8 without BOM, LF). Physically blocked from body chapters (`正文/`) and non-index files.',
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
  novelPrepTool,
  novelReadLinesTool,
  novelSearchTool,
  novelCheckTool,
  novelWriteFileTool,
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
  novelIndexWriteTool,
  novelIndexPatchTool,
];

export const novelArchivistReadOnlyToolDefinitions = [
  novelStatusTool,
  novelTocTool,
  novelReadLinesTool,
  novelSearchTool,
  novelCheckTool,
];

function wrapAll(defs, execute) {
  return defs.map(definition => ({
    name: definition.name,
    label: definition.name,
    description: definition.description,
    parameters: definition.parameters,
    execute: (id, params, signal) => execute(definition.name, id, params, signal),
  }));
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
