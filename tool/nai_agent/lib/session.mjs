import { mkdir, realpath } from 'node:fs/promises';
import { resolve, join, relative, isAbsolute } from 'node:path';
import { createAgentSession, createReadTool, DefaultResourceLoader, SessionManager, SettingsManager,
  createCodemodeExtension, createToolSearchExtension }
  from '@earendil-works/pi-coding-agent';
import { getCurrentSystemMessage } from '@earendil-works/pi-ai';
import { createStudioModelRuntime } from './model.mjs';
import { createImageContext } from './image-context.mjs';
import { stripHistoricalThinking } from './thinking-context.mjs';
import { studioTools } from './studio-tools.mjs';
import { textTools } from './text-tools.mjs';
import { storyGmTools, boardAgentTools, sceneForgeTools } from './story-gm-tools.mjs';
import { novelWriterTools, novelArchivistTools, novelArchivistReadOnlyTools } from './writing-tools.mjs';
export { studioTools } from './studio-tools.mjs';
export { textTools } from './text-tools.mjs';
export { storyGmTools, boardAgentTools, sceneForgeTools } from './story-gm-tools.mjs';
export { novelWriterTools, novelArchivistTools, novelArchivistReadOnlyTools } from './writing-tools.mjs';
import { createNaiInteractionExtension } from './extensions/interaction.mjs';
import { createSessionHistoryExtension } from './extensions/session-history.mjs';
import { StudioCacheWarming } from './extensions/cache-warming.mjs';
import { createNaiPermissions } from './extensions/permissions.mjs';
import { createStudioExtensionUi } from './extensions/ui.mjs';
import { createStudioMcp, mcpRedactor, validateStudioMcp } from './mcp.mjs';
import { builtinSkillsDirectory, builtinTextSkillsDirectory, resolveStudioSkills } from './skills.mjs';
import { resolveStudioPromptTemplates } from './prompt-templates.mjs';
import { resolveWorkspaceReadPath } from './workspace-paths.mjs';
import { resolveStudioPackages } from './packages.mjs';
import { createAgentManagementExtension } from './extensions/agent-management.mjs';

// Pi caches loader overrides on reload; Studio prompt edits apply on the next turn.
class StudioResourceLoader extends DefaultResourceLoader {
  constructor(options, currentPrompt) {
    super(options);
    this.currentPrompt = currentPrompt;
  }
  getSystemPrompt() { return this.currentPrompt(); }
}

export async function createStudioSession({ config, cwd, agentDir, systemPrompt, executeTool,
  sessionDirectory, sessionFile, sessionName, acquireRequest, extraToolNames = [],
  extensionPaths = [], mcp = {}, skills = {}, prompts = {}, packages = {}, onSession, onExtensionUi, onExtensionError, onCacheWarmingChange, deferBinding = false }) {
  if (!systemPrompt?.trim()) throw new Error('NAI system prompt is required');
  const data = resolve(agentDir), sessions = resolve(sessionDirectory ?? join(data, 'sessions'));
  await Promise.all([resolve(cwd), data, sessions].map(path => mkdir(path, { recursive: true })));
  const root = await realpath(resolve(cwd));
  const sessionRoot = await realpath(sessions);
  let manager;
  if (sessionFile) {
    const path = await realpath(resolve(sessionFile));
    const inside = relative(sessionRoot, path);
    if (!inside || inside.startsWith('..') || isAbsolute(inside) || !inside.endsWith('.jsonl'))
      throw new Error('Session file leaves workspace sessions');
    manager = SessionManager.open(path, sessions);
    if (await realpath(manager.getCwd()) !== root) throw new Error('Session belongs to another workspace');
  } else manager = SessionManager.create(root, sessions);
  const restoredMcpTools = (getCurrentSystemMessage(manager.buildSessionContext().messages)?.toolsAdded ?? [])
    .map(tool => tool.name).filter(name => name.startsWith('mcp__'));
  validateStudioMcp(mcp);
  const redact = mcpRedactor(config, mcp);
  const permissions = createNaiPermissions({ cwd: root, mode: config.permissionMode ?? 'auto', labels: config.permissionLabels, redact });
  const isTextProfile = config.agentProfile === 'text';
  const isStoryGmProfile = config.agentProfile === 'story_gm';
  const isBoardAgentProfile =
    config.agentProfile === 'board_agent' || config.agentProfile === 'scene_forge';
  const isNovelWriterProfile = config.agentProfile === 'novel_writer';
  const isNovelArchivistProfile = config.agentProfile === 'novel_archivist';
  const isNovelArchivistReadOnlyProfile =
    config.agentProfile === 'novel_archivist_readonly';
  const isNovelProfile =
    isNovelWriterProfile || isNovelArchivistProfile || isNovelArchivistReadOnlyProfile;
  const isDirectToolProfile = isStoryGmProfile || isBoardAgentProfile || isNovelProfile;
  // Writing Studio main writer ALWAYS retains historical thinking chain (non-toggleable).
  let keepThinkingHistory = isStoryGmProfile ? config.keepThinkingHistory === true : true;
  const imageTransform = createImageContext();
  const transformContext = isStoryGmProfile
    ? async context => stripHistoricalThinking(await imageTransform(context), keepThinkingHistory)
    : imageTransform;
  const { runtime, model } = await createStudioModelRuntime(config, {
    acquireRequest, transformContext,
  });
  let prompt = systemPrompt;
  const definitions = isNovelWriterProfile
    ? novelWriterTools(executeTool)
    : isNovelArchivistProfile
      ? novelArchivistTools(executeTool)
      : isNovelArchivistReadOnlyProfile
        ? novelArchivistReadOnlyTools(executeTool)
        : isBoardAgentProfile
          ? boardAgentTools(executeTool)
          : isStoryGmProfile
            ? storyGmTools(executeTool)
            : isTextProfile
              ? textTools(executeTool, extraToolNames)
              : studioTools(executeTool, extraToolNames);
  const contextToolName = isTextProfile ? 'text_context' : 'studio_context';
  const mcpServerName = isTextProfile ? 'nai_text' : 'nai_studio';
  const defaultBuiltinSkillsDir = (isTextProfile || isStoryGmProfile || isBoardAgentProfile || isNovelProfile)
    ? builtinTextSkillsDirectory
    : builtinSkillsDirectory;
  const resolvedBuiltinSkillsDir = skills.builtinDirectory ?? defaultBuiltinSkillsDir;
  const interactionTools = isDirectToolProfile
    ? definitions
    : definitions.filter(tool => [contextToolName, 'ask_user'].includes(tool.name));
  const businessTools = isDirectToolProfile
    ? []
    : definitions.filter(tool => !interactionTools.includes(tool));
  const hasExternalMcp = !isBoardAgentProfile && !isNovelProfile && Object.keys(mcp.mcpServers ?? {}).length > 0;
  const names = (isBoardAgentProfile || isNovelProfile)
    ? interactionTools.map(tool => tool.name)
    : isStoryGmProfile
      ? ['read', 'write', 'edit', 'bash', ...interactionTools.map(tool => tool.name)]
      : ['read', 'write', 'edit', 'bash', 'codemode', ...interactionTools.map(tool => tool.name)];
  // Detailed tool usage lives in the built-in skill; only the entry points stay here.
  const toolMap = isNovelWriterProfile
    ? ['Tool map (Writing Studio — Main Writer):',
      '- Workspace free-area organization: novel_workspace_organize (create folders, docs, index files, scratchpads, or book/volume switchers; rename/move/retype nodes; switch active book).',
      '- Surgical prep & inspection: novel_status, novel_toc, novel_prep (loads persona/notes/target outline & index slices + previous chapter tail), novel_read_lines, novel_search, novel_check.',
      '- Drafting & revision (UTF-8 no-BOM LF, permission-enforced): novel_write_file, novel_edit_lines.',
      '- Persistent Archivist library subagent: novel_archivist(message) for cross-chapter fact queries (returns concise conclusion + `path:start-end`), index sync after writing/editing, consistency checks, or compendium drafting.',
      '- Large-scale parallel read-only audit: novel_audit_parallel(tasks) to fan out concurrent read-only Archivist shards.',
      '- Native book export: novel_export (generates EPUB 3 + TXT into `导出/`).',
    ].join('\n')
    : isNovelArchivistProfile
      ? ['Tool map (Writing Studio — Persistent Archivist, body READ-ONLY):',
        '- Read & search: novel_status, novel_toc, novel_read_lines, novel_search, novel_check.',
        '- Index-only writes (hard-locked to registered `index` files or `资料/`; body `正文/` strictly read-only): novel_index_write, novel_index_patch.',
      ].join('\n')
      : isNovelArchivistReadOnlyProfile
        ? ['Tool map (Writing Studio — Read-Only Parallel Audit Archivist):',
          '- Strictly read-only inspection: novel_status, novel_toc, novel_read_lines, novel_search, novel_check.',
        ].join('\n')
        : isBoardAgentProfile
    ? ['Tool map:',
      '- Inspect board & story excerpt: board_list, board_get_card.',
      '- Manage native cards (text/tags/kv/list/meters/svg): board_set_card, board_reorder, board_remove_card.',
      '- Interactive offline scenes: board_commit_scene (auto-checks CSP/syntax & saves rollback snapshot), board_patch_state (instant live state update).',
    ].join('\n')
    : isStoryGmProfile
      ? ['Tool map:',
        '- Dynamic Story Board & Visual Craft subagent: board_agent(message) — send plot/state changes, sorting requests, or SVG/interactive scene ideas in plain language; the subagent owns all panel cards and replies with a concise summary.',
        '- Story-exclusive Lorebook: lorebook_manage (list / get / upsert / delete) for persistent world canon in this story.',
        '- Proactive world events & timed choices: schedule_event (set / cancel / list) — schedule hidden delayed events or visible countdown deadlines with genre-fitting icon, color tone, tag, border fx, and optional trigger sfx.',
        '- True-RNG skill checks & interactive dice: roll_check (mode="interactive"|"auto", style="plaque"|"horizon"|"crest"|"ticket"|"tumbler"|"wheel"|"lot") — unrestricted cryptographic dice checks with fair normal odds.',
        '- Custom Player Action Deck: deck_manage (configure / upsert_tab / replace_tab_items / remove_tab / upsert_item / remove_item / get) — custom bottom-bar backpack, shop/ledger, terminal, or concept palette with optional capacity soft-overload.',
        '- Story stage, visual backdrops, BGM/ambience, composer aura & pivotal choices: story_stage (subtitle?, bg_fx?, bg_tone?, bg_intensity?, bg_image?, bg_transition?, bg_blur?, clear_bg_image?, bgm?, clear_bgm?, pulse_fx?, clear_bg_fx?, amb_layers?, clear_amb?, composer_fx?, composer_tone?, clear_composer_fx?, choices?) — update header subtitle, scene backdrop image, subtle reading-canvas atmosphere, single-track BGM music, persistent ambient layers, one-shot cues, restrained composer outer-rim aura, or up to 4 curated narrative choices.',
        '- Story workspace files & utilities: read, write, edit, bash (under user permissions).',
      ].join('\n')
    : isTextProfile
      ? ['Tool map:',
        '- Current Text Studio state: text_context (returns story_version, folders, Character & Entity Library, World & Setting Packs, General Asset Pool, Dynamic Story Board, Stage/Audio summary, Lorebook hits, and blocks).',
        '- Text Studio operations: codemode with namespace mcp__nai_text. Read the nai-text-studio skill first.',
        '- Workspace files: read, write, edit, bash.',
        ...(extraToolNames.includes('ask_user') ? ['- Missing input/preferences: ask_user (direct tool, not from codemode).'] : []),
      ].join('\n')
      : ['Tool map:',
        '- Current Studio state: studio_context (scope=draft returns raw fields and field_versions).',
        '- Studio operations: codemode with namespace mcp__nai_studio. Read the nai-studio skill first.',
        '- Workspace files: read, write, edit, bash.',
        ...(extraToolNames.includes('ask_user') ? ['- Missing input/preferences: ask_user (direct tool, not from codemode).'] : []),
      ].join('\n');
  const packageSet = await resolveStudioPackages({ ...packages, cwd: root, agentDir: data });
  const skillSet = resolveStudioSkills({ builtinDirectory: resolvedBuiltinSkillsDir,
    globalDirectory: skills.globalDirectory, workspaceDirectory: skills.workspaceDirectory,
    disabled: skills.disabled, modes: skills.modes, packageSkills: packageSet.packageSkills });
  if (!Array.isArray(extensionPaths) || extensionPaths.length > 64
    || extensionPaths.some(path => typeof path !== 'string' || !isAbsolute(path)))
    throw new Error('Extensions must be explicitly selected local absolute paths');
  const settingsManager = SettingsManager.inMemory({
    retry: { enabled: (config.retryAttempts ?? 0) > 0, maxRetries: config.retryAttempts ?? 0 },
    images: { autoResize: false },
    cacheWarming: config.cacheWarming ?? 'streaming',
    ...((isStoryGmProfile || isBoardAgentProfile || isNovelProfile) ? {
      compaction: {
        enabled: config.autoCompactionEnabled === true,
        keepRecentTokens: Number.isInteger(config.compactionKeepRecentTokens) && config.compactionKeepRecentTokens > 0
          ? config.compactionKeepRecentTokens : 4096,
      },
    } : {}),
  });
  const cacheWarming = new StudioCacheWarming({ model, settingsManager, onChange: onCacheWarmingChange });
  const reserved = new Set([...definitions.map(tool => tool.name), '_nai_extension_ui', 'codemode', 'tool_search', 'session_history', 'agent_manage',
    'read', 'write', 'edit', 'bash', 'powershell', 'grep', 'find', 'ls']);
  function validateExtensions(extensions) {
    if (extensions.errors.length) throw new Error(extensions.errors.map(error => error.path + ': ' + error.error).join('\n'));
    for (const extension of extensions.extensions) {
      if (extension.path.startsWith('<inline:')) continue;
      for (const name of extension.tools.keys())
        if (reserved.has(name)) throw new Error('Extension cannot replace Studio tool: ' + name);
    }
    return extensions;
  }
  const templateSet = await resolveStudioPromptTemplates({ cwd: root, agentDir: data, ...prompts,
    packagePrompts: packageSet.prompts });
  const extensionFactories = (isBoardAgentProfile || isNovelProfile)
    ? [
      cacheWarming.extension,
      createNaiInteractionExtension(interactionTools),
    ]
    : isStoryGmProfile
      ? [
        cacheWarming.extension,
        createNaiInteractionExtension(interactionTools),
        ...(hasExternalMcp ? [
          { name: 'nai-tool-search', factory: createToolSearchExtension() },
          { name: 'nai-mcp', factory: createStudioMcp({
            mcp: { ...mcp, builtinEnabled: false },
            definitions: [],
            execute: executeTool,
            agentDir: data,
            redact,
            restoredMcpTools,
            serverName: 'nai_text',
            serverDescription: '',
            instructions: '',
          }) },
        ] : []),
        permissions.extension,
      ]
    : [
      cacheWarming.extension,
      createNaiInteractionExtension(interactionTools),
      createSessionHistoryExtension(redact),
      createAgentManagementExtension(executeTool, resolvedBuiltinSkillsDir),
      { name: 'nai-codemode', factory: createCodemodeExtension({ mode: 'on', models: false }) },
      { name: 'nai-tool-search', factory: createToolSearchExtension() },
      { name: 'nai-mcp', factory: createStudioMcp({ mcp, definitions: businessTools,
        execute: executeTool, agentDir: data, redact, restoredMcpTools,
        serverName: mcpServerName,
        serverDescription: isTextProfile
          ? 'NAI Text Studio: Story Codex (Character & Entity Library, General Asset Pool, World & Setting Packs), playable Scenarios, Dynamic Story Board, Memory, Author\'s Note, presets, workspace folders, and local story blocks.'
          : 'NAI Studio: prompts, blocks, wiki, images, history, references, generation and preferences.',
        instructions: isTextProfile
          ? 'NAI Text Studio operations. Discover schemas on demand; read text_context and pass expected_version before writes. Usage guide: the nai-text-studio skill.'
          : 'NAI Studio operations. Discover schemas on demand; observe real user confirmation and current versions. Usage guide: the nai-studio skill.' }) },
      permissions.extension,
    ];
  const resourceLoader = new StudioResourceLoader({
    cwd: root, agentDir: data, settingsManager,
    noExtensions: true, noSkills: true, noPromptTemplates: true, noThemes: true, noContextFiles: true,
    additionalExtensionPaths: [...new Set([...extensionPaths, ...packageSet.extensions.map(p => p.path)])],
    promptsOverride: () => ({ prompts: templateSet.prompts, diagnostics: templateSet.diagnostics }),
    // Studio resolves sources, overrides and switches; Pi formats the catalog and expands /skill:.
    skillsOverride: () => ({ skills: (isBoardAgentProfile || isNovelProfile) ? [] : (isStoryGmProfile ? skillSet.active.filter(s => s.name !== 'nai-text-studio') : skillSet.active), diagnostics: [] }),
    extensionFactories,
    agentsFilesOverride: () => ({ agentsFiles: [] }),
    systemPromptOverride: () => prompt + '\n\n' + toolMap,
    appendSystemPromptOverride: () => [],
    extensionsOverride: validateExtensions,
  }, () => prompt + '\n\n' + toolMap);
  await resourceLoader.reload();
  const extensions = resourceLoader.getExtensions();
  settingsManager.applyOverrides({ defaultTools: [...new Set([...names,
    ...extensions.extensions.flatMap(extension => [...extension.tools.values()]
      .filter(tool => tool.definition.defaultActive !== false &&
        ['direct', 'model-only'].includes(tool.definition.exposure ?? 'direct'))
      .map(tool => tool.definition.name))])] });
  const read = createReadTool(root);
  const { session } = await createAgentSession({
    cwd: root, agentDir: data, model, modelRuntime: runtime, thinkingLevel: config.thinkingLevel ?? 'off',
    // Use official Pi tools and session persistence, not a second agent loop.
    sessionManager: manager,
    resourceLoader, settingsManager,
    customTools: (isBoardAgentProfile || isNovelProfile) ? [] : [{...read, execute: async (id,args,...rest) =>
      read.execute(id,{...args,path:await resolveWorkspaceReadPath(root,args.path)},...rest)}],
  });
  cacheWarming.attach(session);
  const ui = createStudioExtensionUi(executeTool, onExtensionUi);
  let closed = false, binding;
  const bind = () => binding ??= session.bindExtensions({
    uiContext: ui.context, mode: 'rpc', onError: onExtensionError,
  });
  async function close() {
    if (closed) return;
    closed = true;
    ui.cancel(true);
    try {
      await session.abort();
      await binding?.catch(() => {});
      await session.extensionRunner.emit({ type: 'session_shutdown', reason: 'quit' });
    } finally { session.dispose(); }
  }
  onSession?.(session);
  if (!deferBinding) {
    try { await bind(); } catch (error) { await close(); throw error; }
  }
  if (sessionName && manager.getSessionName() !== sessionName) session.setSessionName(sessionName);
  return { session, manager, redact, model, cacheWarming, sessionDirectory: sessions,
    close, bind, cancelExtensionUi: () => ui.cancel(),
    setPermissionMode: permissions.setMode, getPermissionMode: permissions.getMode,
    setKeepThinkingHistory(value) { keepThinkingHistory = value === true; },
    getKeepThinkingHistory: () => keepThinkingHistory,
    contextWindowKnown: Number.isFinite(config.contextWindow) && config.contextWindow > 0,
    extensions: extensions.extensions.map(extension => ({ path: extension.path })),
    skills: skillSet.report,
    commands: templateSet.commands,
    setSystemPrompt(text) {
      if (!text?.trim()) throw new Error('NAI system prompt is required');
      prompt = text;
      session.setActiveToolsByName(session.getActiveToolNames());
    },
  };
}
