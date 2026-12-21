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
import { gameDesignerTools } from './game-tools.mjs';
import { rpDesignerTools } from './rp-tools.mjs';
import { textTools } from './text-tools.mjs';
import { storyGmTools, boardAgentTools, sceneForgeTools } from './story-gm-tools.mjs';
import { writingFileTools, novelWriterTools, novelArchivistTools, novelArchivistReadOnlyTools } from './writing-tools.mjs';
export { studioTools } from './studio-tools.mjs';
export { rpDesignerTools } from './rp-tools.mjs';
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
import { bindConnectionRecovery } from './resume.mjs';

// Pi caches loader overrides on reload; Studio prompt edits apply on the next turn.
class StudioResourceLoader extends DefaultResourceLoader {
  constructor(options, currentPrompt) {
    super(options);
    this.currentPrompt = currentPrompt;
  }
  getSystemPrompt() { return this.currentPrompt(); }
}

// Only the generated image prompt has this slot. User prompts and workspace
// rules remain literal, even when they quote an earlier built-in base.
function imageRoute(language, exposure, automatic) {
  const zh = language === 'zh';
  const hidden = exposure === 'hidden';
  const prompt = automatic.has('nai-prompt');
  const studio = automatic.has('nai-studio');
  if (zh) {
    const tools = hidden ? '。Studio 业务工具不可用，不要用文件或命令绕过。'
      : '，' + (exposure === 'direct' ? '直接调用' : exposure === 'deferred'
        ? '先用 tool_search 查找再调用' : '默认通过 codemode 调用') + ' mcp__nai_studio'
        + (studio ? '，详见 nai-studio skill' : '') + '。看图用 image_read' + (prompt ? '，' : '。');
    return '用 studio_context 查看草稿和参数' + tools + (prompt ? '写或改提示词前读 nai-prompt skill。' : '');
  }
  const tools = hidden ? 'Studio business tools are unavailable. Do not bypass them with files or commands.'
    : (exposure === 'direct' ? 'Call' : exposure === 'deferred' ? 'Use tool_search to discover'
      : 'By default use codemode with') + ' mcp__nai_studio'
      + (studio ? ' (see the nai-studio skill)' : '') + '. View images with image_read.';
  return 'Inspect drafts and parameters with studio_context. ' + tools
    + (prompt ? ' Read the nai-prompt skill before writing or editing prompts.' : '');
}

export async function createStudioSession({ config, cwd, agentDir, systemPrompt, executeTool,
  sessionDirectory, sessionFile, sessionName, acquireRequest, onRetryWaitEnd, extraToolNames = [],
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
  const { builtinEnabled, builtinExposure } = validateStudioMcp(mcp);
  const redact = mcpRedactor(config, mcp);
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
  const isDesigner = config.agentProfile === 'game_designer';
  const isRpDesigner = config.agentProfile === 'rp_designer';
  const permissions = createNaiPermissions({ cwd: root, writing: isNovelProfile,
    mode: config.permissionMode ?? 'auto', labels: config.permissionLabels, redact });
  const localCodemode = isNovelProfile || isDesigner || isRpDesigner;
  const usesLocalTools = isStoryGmProfile || isBoardAgentProfile || localCodemode;
  // Creative profiles share one Pi toolset. Domain tools are added by the
  // interaction or MCP extension with their original exposure.
  const baseTools = isNovelArchivistReadOnlyProfile
    ? ['codemode'] : ['read', 'write', 'edit', 'bash', 'codemode'];
  // Writing Studio main writer ALWAYS retains historical thinking chain (non-toggleable).
  let keepThinkingHistory = isStoryGmProfile ? config.keepThinkingHistory === true : true;
  const imageTransform = createImageContext();
  const transformContext = isStoryGmProfile
    ? async context => stripHistoricalThinking(await imageTransform(context), keepThinkingHistory)
    : imageTransform;
  let connectionRecovery;
  const { runtime, model } = await createStudioModelRuntime(config, {
    acquireRequest, transformContext,
    beforeRequest: signal => connectionRecovery?.beforeRequest(signal),
  });
  let prompt = systemPrompt;
  const definitions = isRpDesigner ? rpDesignerTools(executeTool)
    : isDesigner ? gameDesignerTools(executeTool) : isNovelWriterProfile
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
  const defaultBuiltinSkillsDir = (isTextProfile || usesLocalTools)
    ? builtinTextSkillsDirectory
    : builtinSkillsDirectory;
  const resolvedBuiltinSkillsDir = skills.builtinDirectory ?? defaultBuiltinSkillsDir;
  const interactionTools = usesLocalTools
    ? definitions
    : definitions.filter(tool => [contextToolName, 'ask_user'].includes(tool.name));
  const businessTools = usesLocalTools
    ? []
    : definitions.filter(tool => !interactionTools.includes(tool));
  const hasExternalMcp = !isBoardAgentProfile && !localCodemode && Object.keys(mcp.mcpServers ?? {}).length > 0;
  const packageSet = await resolveStudioPackages({ ...packages, cwd: root, agentDir: data });
  const skillSet = resolveStudioSkills({ builtinDirectory: resolvedBuiltinSkillsDir,
    globalDirectory: skills.globalDirectory, workspaceDirectory: skills.workspaceDirectory,
    disabled: skills.disabled, modes: skills.modes, packageSkills: packageSet.packageSkills });
  const automatic = new Set(skillSet.active.filter(s => !s.disableModelInvocation).map(s => s.name));
  if (!Array.isArray(extensionPaths) || extensionPaths.length > 64
    || extensionPaths.some(path => typeof path !== 'string' || !isAbsolute(path)))
    throw new Error('Extensions must be explicitly selected local absolute paths');
  const settingsManager = SettingsManager.inMemory({
    retry: { enabled: (config.retryAttempts ?? 0) > 0, maxRetries: config.retryAttempts ?? 0 },
    images: { autoResize: false },
    cacheWarming: config.cacheWarming ?? 'streaming',
    ...(usesLocalTools ? {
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
  const extensionFactories = [
    cacheWarming.extension,
    createNaiInteractionExtension(interactionTools),
    { name: 'nai-codemode', factory: createCodemodeExtension({ mode: 'on', models: false }) },
  ];
  if (isStoryGmProfile && hasExternalMcp) {
    extensionFactories.push(
      { name: 'nai-tool-search', factory: createToolSearchExtension() },
      { name: 'nai-mcp', factory: createStudioMcp({
        mcp: { ...mcp, builtinEnabled: false }, definitions: [],
        execute: executeTool, agentDir: data, redact, restoredMcpTools,
        serverName: 'nai_text', serverDescription: '', instructions: '',
      }) },
    );
  } else if (!usesLocalTools) {
    extensionFactories.push(
      createSessionHistoryExtension(redact),
      createAgentManagementExtension(executeTool),
      { name: 'nai-tool-search', factory: createToolSearchExtension() },
      { name: 'nai-mcp', factory: createStudioMcp({ mcp, definitions: businessTools,
        execute: executeTool, agentDir: data, redact, restoredMcpTools,
        serverName: mcpServerName,
        serverDescription: isTextProfile
          ? 'NAI Text Studio: Story Codex (Character & Entity Library, General Asset Pool, World & Setting Packs), playable Scenarios, Dynamic Story Board, Memory, Author\'s Note, presets, workspace folders, and local story blocks.'
          : 'NAI Studio: prompts, blocks, wiki, images, history, references, generation and preferences.',
        instructions: isTextProfile
          ? 'Use text_context directly. Check each action schema for version requirements. See nai-text-studio.'
          : 'Check current versions and require Studio confirmation.' }) },
    );
  }
  extensionFactories.push(permissions.extension);
  // Pi supplies the tool schemas. Only describe routing that the prompt cannot know.
  const currentPrompt = () => {
    if (usesLocalTools) return prompt;
    const namespace = `mcp__${mcpServerName}`;
    if (!isTextProfile && /<!--wof-studio-route:(zh|en)-->/.test(prompt)) {
      return prompt.replace(/<!--wof-studio-route:(zh|en)-->/, (_, language) =>
        imageRoute(language, builtinEnabled ? builtinExposure : 'hidden', automatic));
    }
    let route;
    if (!builtinEnabled || builtinExposure === 'hidden') {
      route = `${namespace} is unavailable. Do not bypass it with files or commands.`;
    } else if (builtinExposure === 'direct') {
      route = `Call ${namespace} tools directly.`;
    } else if (builtinExposure === 'deferred') {
      route = `Discover ${namespace} tools with tool_search before calling them.`;
    } else if (!prompt.includes(namespace)) {
      route = `Use ${contextToolName} directly and codemode for ${namespace}.`;
    }
    return route ? prompt + '\n\n' + route : prompt;
  };
  const resourceLoader = new StudioResourceLoader({
    cwd: root, agentDir: data, settingsManager,
    noExtensions: true, noSkills: true, noPromptTemplates: true, noThemes: true, noContextFiles: true,
    additionalExtensionPaths: [...new Set([...extensionPaths, ...packageSet.extensions.map(p => p.path)])],
    promptsOverride: () => ({ prompts: templateSet.prompts, diagnostics: templateSet.diagnostics }),
    // Studio resolves sources, overrides and switches; Pi formats the catalog and expands /skill:.
    skillsOverride: () => ({ skills: (isBoardAgentProfile || localCodemode) ? [] : (isStoryGmProfile ? skillSet.active.filter(s => s.name !== 'nai-text-studio') : skillSet.active), diagnostics: [] }),
    extensionFactories,
    agentsFilesOverride: () => ({ agentsFiles: [] }),
    systemPromptOverride: currentPrompt,
    appendSystemPromptOverride: () => [],
    extensionsOverride: validateExtensions,
  }, currentPrompt);
  await resourceLoader.reload();
  const extensions = resourceLoader.getExtensions();
  settingsManager.applyOverrides({ defaultTools: [...new Set([...baseTools,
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
    customTools: isNovelArchivistReadOnlyProfile ? []
      : isNovelProfile ? writingFileTools(root, executeTool, isNovelArchivistProfile)
        : [{ ...read, execute: async (id, args, ...rest) =>
          read.execute(id, { ...args, path: await resolveWorkspaceReadPath(root, args.path) }, ...rest) }],
  });
  connectionRecovery = bindConnectionRecovery(session, {
    connectionRetries: config.connectionRetries,
    onWaitEnd: onRetryWaitEnd,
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
  return { session, manager, redact, model, cacheWarming, connectionRecovery, sessionDirectory: sessions,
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
