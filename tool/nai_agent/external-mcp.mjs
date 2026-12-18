#!/usr/bin/env node
import { createInterface } from 'node:readline';
import { readFile, writeFile } from 'node:fs/promises';
import { createHash, randomUUID } from 'node:crypto';
import { studioTools } from './lib/studio-tools.mjs';
import { domainTools, enabledStudioTool } from './lib/domain-tools.mjs';
import { gameDesignerTools } from './lib/game-tools.mjs';
import { novelWriterToolDefinitions } from './lib/writing-schemas.mjs';
import { readStudioGuide, studioGuides, studioEntrypoints } from './lib/studio-guide.mjs';
import { ExternalBridge } from './lib/external-bridge.mjs';

const argv = process.argv.slice(2);
const option = name => { const i = argv.indexOf(name); return i < 0 ? undefined : argv[i + 1]; };
const target = option('--target');
let project;
const globalStudio = target === 'studio';
if (globalStudio) {
  project = {scope:'studio', id:'studio', world:''};
} else if (argv.includes('--target')) {
  try {
    project = JSON.parse(Buffer.from(target, 'base64url').toString('utf8'));
    if (!['game','writing'].includes(project?.scope) || !project.id || typeof project.world !== 'string') throw new Error();
  } catch {
    process.stderr.write('Invalid project target. Copy the guide again.\n');
    process.exit(1);
  }
}
const imageAccess = !project || globalStudio;
const bridge = new ExternalBridge({ client: option('--client') ?? 'External Agent',
  discovery: option('--discovery'), workspace: option('--workspace'), project });

// Reuse the host schemas without operations that spend credits or launch other models.
function externalTools(scope) {
  if (scope === 'studio') {
    const workbench = {
      name: 'studio_workbench',
      description: 'List available pages (default), or request one section for live project data. Create a game draft, writing workspace or book in the active writing project. Open a page using its listed name, with optional project_id for text.workshop or text.writing and active_book for writing. Use the returned IDs on subsequent tools. Only change the visible page when requested.',
      parameters: { type:'object', additionalProperties:false, properties:{
        action: {type:'string',enum:['list','open','create']},
        section: {type:'string',enum:['home','writing','games','library'],description:'For list: navigation, writing workspaces and active books, game drafts, or released titles.'},
        page: {type:'string',description:'Use a page ID from list. text.stories opens the game library, text.novels the bookshelf, text.lorebook the resource library.'},
        kind: {type:'string',enum:['game','writing','book']},
        name: {type:'string',minLength:1,description:'Required for create.'},
        project_id: {type:'string',minLength:1,description:'From list. Required for creating a book.'},
        active_book: {type:'string',description:'Exact book name. Empty selects the whole writing workspace.'},
      }},
    };
    const scoped = kind => externalTools(kind).map(t => {
      const p = t.parameters;
      const fields = {project_id:{type:'string',minLength:1,description:'Exact project ID returned by studio_workbench.'}};
      if (kind === 'writing') fields.active_book = {type:'string',description:'Current writing selection. Use empty string for the whole workspace.'};
      return {...t, parameters:{...p,properties:{...fields,...p.properties},required:[...Object.keys(fields),...(p.required ?? [])]}};
    });
    return [workbench,...externalTools('image'),...scoped('writing'),...scoped('game')];
  }
  if (scope === 'writing') {
    const defs = structuredClone(novelWriterToolDefinitions.filter(t =>
      !['novel_archivist','novel_audit_parallel','novel_workspace_organize'].includes(t.name)));
    const edit = defs.find(t => t.name === 'novel_edit_lines');
    edit.parameters.properties.version = { type:'string', description:'Version from novel_read_lines for the same file.' };
    edit.parameters.required.push('version');
    edit.description += ' Read the file first and pass its version.';
    return [...defs, {
      name: 'novel_write_file', description: 'Create a UTF-8 text file relative to the project. For existing files use novel_edit_lines.',
      parameters: { type:'object', additionalProperties:false, required:['path','content'], properties:{
        path:{type:'string',minLength:1}, content:{type:'string'}, reason:{type:'string'},
      } },
    }];
  }
  if (scope === 'game') {
    const defs = structuredClone(gameDesignerTools(() => {}).filter(t => t.name !== 'game_delegate')
      .map(({name,description,parameters}) => ({name,description,parameters})));
    const trial = defs.find(t => t.name === 'game_trial');
    const mode = trial.parameters.properties.mode;
    mode.enum = mode.enum.filter(m => m !== 'blind');
    trial.description = trial.description.replace(' blind requires extra requests.', '');
    return defs;
  }
  return studioTools(() => {}, [...domainTools.map(t => t.name), 'ask_user'])
    .filter(t => t.name !== 'generation_run').map(t => {
      const actions = t.parameters.properties.action?.enum;
      if (!actions?.includes('run')) return t;
      const parameters = structuredClone(t.parameters);
      parameters.properties.action.enum = actions.filter(a => a !== 'run');
      delete parameters.properties.quote_id;
      return { ...t, parameters, description: t.description
        .replace(/ Review price and balance before run[^.]+\./, ' Start generation manually in Studio.') };
    });
}
const definitions = externalTools(project?.scope);
const tools = [
  { name: 'studio_session', description: 'Start a logical Studio task (open), resume by session_id, inspect status, or end. Use summary for the user request, not hidden reasoning. The external host owns model inference. Start a new task after manually closing its panel if auto-reveal is wanted again.',
    inputSchema: { type: 'object', properties: { action: { type: 'string', enum: ['open','resume','status','end'] },
      session_id: { type: 'string' }, workspace_id: { type: 'string' }, summary: { type: 'string' } }, required: ['action'] } },
  ...(imageAccess ? [{ name: 'studio_skills', description: 'List enabled Studio skills with auto/manual mode, or read SKILL.md / a skill-relative reference. Use the returned keys for relevant auto skills and explicitly requested manual skills.',
    inputSchema: { type: 'object', properties: { key: { type: 'string' }, path: { type: 'string' } } } }] : []),
  ...definitions.map(t => ({ name: t.name, description: t.description, inputSchema: t.parameters })),
];
const active = new Map();
// JSON-RPC ids are unique within a host session. Scope them to this stdio
// connection so a transport retry keeps its identity while a fresh client
// starting over at id=1 cannot inherit another client's operation.
const rpcSession = randomUUID();
function externalCallId(id) {
  return createHash('sha256').update(JSON.stringify([rpcSession, id])).digest('hex');
}
const textResult = value => ({ content: [{ type: 'text', text: JSON.stringify(value) }] });
const mcpTools = globalStudio ? studioEntrypoints(tools) : tools;
const baseInstructions = project
  ? 'Use studio_session for one task at a time. ' + (project.scope === 'game'
    ? 'Read game_read overview and guide before editing. Preserve author changes, respect spoiler settings and check the game.'
    : 'Read novel_status first. Respect the active book and review mode. Use project-relative paths and report pending changes.')
  : 'Use studio_session to label each logical task. List/read relevant studio_skills. Generation must be started manually in Studio. Full conversation and inference remain in this external client.';
function formatGuidance(guidance) {
  if (!guidance?.instructions) return '';
  const skills = (guidance.skills ?? []).map(s => `- ${s.key} (${s.mode}): ${s.description ?? ''}`.trimEnd());
  return [guidance.instructions,
    ...(skills.length ? [`Enabled Studio skills (read with studio_skills key=<key>):\n${skills.join('\n')}`] : [])].join('\n\n');
}
// Studio may be closed while the host starts; initialization then stays offline.
async function initialInstructions() {
  if (globalStudio) return readStudioGuide();
  const pending = bridge.guidance();
  pending.catch(() => {});
  let timer;
  try {
    const guidance = await Promise.race([pending,
      new Promise(resolve => { timer = setTimeout(resolve, 3000); })]);
    const text = guidance?.enabled ? formatGuidance(guidance) : '';
    return text ? `${baseInstructions}\n\n${text}` : baseInstructions;
  } catch { return baseInstructions; }
  finally { clearTimeout(timer); }
}
async function call(name, args, id, signal) {
  if (name === 'studio_session') {
    if (args.action === 'end') return textResult(await bridge.end());
    if (args.action === 'status') return textResult(bridge.session ?? { connected: false });
    if (!['open', 'resume'].includes(args.action) || args.action === 'resume' && !args.session_id) throw new Error('Invalid session action / missing session_id');
    if (active.size > 1) throw new Error('A Studio tool is still running');
    if (bridge.session) await bridge.end();
    return textResult(await bridge.open(args));
  }
  if (imageAccess && name === 'studio_skills') return textResult(await bridge.operation(args.key ? 'skill_read' : 'skills', args));
  name = enabledStudioTool(name, args.action, key => definitions.some(t => t.name === key));
  if (!name) throw new Error('Unknown Studio tool');
  if (['image_generate','image_cloud'].includes(name) && args.action === 'run')
    throw new Error('Start generation manually in Studio.');
  return bridge.operation('call', { name, arguments: args }, id, signal);
}
function callMcp(name, args, id, signal) {
  if (!globalStudio || name === 'studio_session' || name === 'studio_workbench') {
    return call(name, args, id, signal);
  }
  if (name === 'studio_guide') {
    if (args.tool === undefined) return readStudioGuide(args.topic).then(text => ({ content: [{ type: 'text', text }] }));
    const tool = tools.find(t => t.name === args.tool);
    if (!tool) throw new Error('Unknown Studio tool. Read the tools map.');
    return textResult(tool);
  }
  if (name !== 'studio_call' || args.name === 'studio_session' || args.name === 'studio_workbench') {
    throw new Error('Use a Studio entrypoint from tools/list');
  }
  return call(args.name, args.arguments ?? {}, id, signal);
}

async function dispatch(message) {
  const { id, method, params = {} } = message;
  if (method === 'notifications/cancelled') {
    const pending = active.get(params.requestId);
    if (pending) {
      pending.controller.abort();
      if (bridge.pending.has(pending.id)) await bridge.operation('cancel', { call_id: pending.id });
    }
    return;
  }
  if (id === undefined) return;
  const respond = result => process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id, result }) + '\n');
  try {
    switch (method) {
      case 'initialize':
        respond({ protocolVersion: '2025-11-25', capabilities: { tools: {}, resources: {} },
          serverInfo: { name: 'nai-studio', version: '1.0.0' },
          instructions: await initialInstructions() }); return;
      case 'ping': respond({}); return;
      case 'tools/list': respond({ tools: mcpTools }); return;
      case 'tools/call': {
        if (active.has(id)) {
          respond({ ...textResult({ outcome:'blocked', code:'busy', message:'This request is already running.' }), isError:true });
          return;
        }
        const callId = externalCallId(id), controller = new AbortController();
        active.set(id, { id: callId, controller });
        try { respond(await callMcp(params.name, params.arguments ?? {}, callId, controller.signal)); }
        catch (error) { respond({ ...textResult({ error: error.message }), isError: true }); }
        finally { active.delete(id); }
        return;
      }
      case 'resources/list': {
        if (globalStudio) {
          respond({ resources: studioGuides.map(({ uri, name, mimeType }) => ({ uri, name, mimeType })) });
          return;
        }
        if (!imageAccess) { respond({ resources: [] }); return; }
        const { skills } = await bridge.operation('skills');
        respond({ resources: skills.map(s => ({ uri: `nai-skill:///${encodeURIComponent(s.key)}`,
          name: s.name, description: s.description, mimeType: 'text/markdown' })) }); return;
      }
      case 'resources/read': {
        if (globalStudio) {
          const page = studioGuides.find(g => g.uri === params.uri);
          if (!page) throw new Error('Unknown Studio guide resource');
          respond({ contents: [{ uri: page.uri, mimeType: page.mimeType, text: await readStudioGuide(page.topic) }] });
          return;
        }
        if (!imageAccess) throw new Error('Image skills are unavailable in this project');
        const uri = new URL(params.uri);
        if (uri.protocol !== 'nai-skill:') throw new Error('Unsupported skill URI');
        const value = await bridge.operation('skill_read', { key: decodeURIComponent(uri.pathname.slice(1)),
          path: uri.searchParams.get('path') ?? undefined });
        respond({ contents: [{ uri: params.uri, mimeType: 'text/markdown', text: value.text }] }); return;
      }
      default: process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id,
        error: { code: -32601, message: 'Method not found' } }) + '\n');
    }
  } catch (error) {
    process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id, error: { code: -32603, message: error.message } }) + '\n');
  }
}

const usage = `W.O.F NAI Studio external tools (image studio, writing, game workshop)
  node external-mcp.mjs --client NAME                start an MCP stdio server (default mode)
  node external-mcp.mjs --target studio --guide [TOPIC]   read the Studio workspace manual (offline)
  node external-mcp.mjs --list                       list tool names and descriptions (offline)
  node external-mcp.mjs --schema TOOL                print one tool's input schema (offline)
  node external-mcp.mjs --client NAME --session-file FILE [--summary TEXT] --call TOOL [--args FILE|JSON]
Options: --target studio (all workbenches, start with --guide), --target TOKEN (from writing or Game Workshop), --workspace ID, --discovery FILE. --args takes a JSON file path or inline JSON starting with "{" (on Windows PowerShell, prefer a JSON file).
For writing start with --call novel_status. For games start with --call game_read. For images start with --call studio_skills and read relevant auto skills by their returned keys. Read manual skills only when requested.
CLI output is ASCII-escaped JSON. Start generation manually in Studio.
`;
// ASCII-only JSON survives shells that decode stdout with a legacy code page.
const writeJson = value => process.stdout.write(JSON.stringify(value).replace(/[\u007f-\uffff]/g,
  c => '\\u' + c.charCodeAt(0).toString(16).padStart(4, '0')) + '\n');
const readArgs = async value => !value ? {} :
  JSON.parse(value.trimStart().startsWith('{') ? value : await readFile(value, 'utf8'));

if (argv.includes('--help') || argv.includes('-h')) {
  process.stdout.write(usage);
} else if (globalStudio && argv.includes('--guide')) {
  try { writeJson({ text: await readStudioGuide(option('--guide')) }); }
  catch (error) { process.stderr.write(error.message + '\n'); process.exitCode = 1; }
} else if (argv.includes('--list')) {
  writeJson(tools.map(t => ({ name: t.name, description: t.description })));
} else if (argv.includes('--schema')) {
  const tool = tools.find(t => t.name === option('--schema'));
  if (tool) writeJson(tool);
  else { process.stderr.write('Unknown tool; use --list\n'); process.exitCode = 1; }
} else if (option('--call')) {
  try {
    const toolName = option('--call');
    const sessionFile = option('--session-file');
    if (!sessionFile) throw new Error('--session-file is required for CLI calls');
    const args = await readArgs(option('--args'));
    if (args === null || typeof args !== 'object' || Array.isArray(args)) {
      throw new Error('--args must be a JSON object');
    }
    const targetTool = enabledStudioTool(toolName, args.action, key => tools.some(t => t.name === key));
    if (!targetTool) throw new Error('Unknown Studio tool');
    if (['image_generate','image_cloud'].includes(targetTool) && args.action === 'run')
      throw new Error('Start generation manually in Studio.');
    let session;
    try { session = JSON.parse(await readFile(sessionFile, 'utf8')); }
    catch (error) { if (error.code !== 'ENOENT') throw error; }
    if (session && session.target !== target) throw new Error('Use a separate --session-file for each task and scope');
    const started = toolName === 'studio_session' && ['open', 'resume'].includes(args.action)
      ? await call(toolName, { summary: option('--summary'), ...args }) : null;
    const opened = bridge.session ?? await bridge.open({ session_id: session?.session_id, workspace_id: session?.workspace_id,
      summary: option('--summary') });
    await writeFile(sessionFile, JSON.stringify({ session_id: opened.session_id,
      workspace_id: opened.workspace_id, client: opened.client, target }, null, 2) + '\n');
    const result = started ?? await call(toolName, args, randomUUID());
    // A new logical session is where the host first learns Studio's rules.
    if (!session && opened.guidance) result.studio_guidance = { ...opened.guidance, text: formatGuidance(opened.guidance) };
    writeJson(result);
  } catch (error) { process.stderr.write(error.message + '\n'); process.exitCode = 1; }
  finally { bridge.close(); }
} else {
  const input = createInterface({ input: process.stdin, crlfDelay: Infinity });
  input.on('line', line => {
    let message;
    try { message = JSON.parse(line); }
    catch { process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id: null,
      error: { code: -32700, message: 'Parse error' } }) + '\n'); return; }
    if (message === null || typeof message !== 'object' || Array.isArray(message) ||
        message.jsonrpc !== '2.0' || typeof message.method !== 'string') {
      process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id: message?.id ?? null,
        error: { code: -32600, message: 'Invalid Request' } }) + '\n'); return;
    }
    void dispatch(message).catch(error => process.stderr.write(error.message + '\n'));
  });
  input.on('close', () => bridge.close());
}
