// Session-scoped Studio integration. Business operations stay in their own group.
const studioResultsMaxBytes = 64 * 1024;
const chipKeys = ['tags', 'pages', 'items'];
const chipTools = ['tag_query', 'tag_related', 'wiki_query', 'studio_search'];
const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const pick = (value, keys) => Object.fromEntries(keys
  .filter(key => value?.[key] !== undefined).map(key => [key, value[key]]));
const isBinary = value => /^data:[^,]*;base64,/i.test(value) ||
  (value.length >= 256 && /^[A-Za-z0-9+/]+={0,2}$/.test(value));
const short = value => typeof value === 'string' && !isBinary(value)
  ? [...value].slice(0, 200).join('') : undefined;
const rows = value => Array.isArray(value) ? value.filter(isObject).slice(0, 24) : [];

// Allowlisted projections still pass through binary redaction: never persist an
// image payload accidentally placed in a metadata string or nested draft field.
function withoutBinary(value) {
  if (typeof value === 'string') return isBinary(value) ? undefined : value;
  if (Array.isArray(value)) return value.map(withoutBinary).filter(item => item !== undefined);
  if (isObject(value)) return Object.fromEntries(Object.entries(value)
    .filter(([key]) => !['data', 'bytes', 'base64', 'image_base64', 'imageBytes', 'image', 'image_data',
      '__proto__', 'constructor', 'prototype'].includes(key))
    .map(([key, item]) => [key, withoutBinary(item)]).filter(([, item]) => item !== undefined));
  return value;
}

function studioProjection(event, native) {
  const tool = event.toolName.replace(/^mcp__nai_studio__/, '');
  const identity = { tool: event.toolName, tool_call_id: event.toolCallId };
  const gallery = ['gallery_manage', 'gallery_files', 'gallery_collections'].includes(tool);
  const partialTransfer = gallery && isObject(native.completed) &&
    typeof native.completed.count === 'number' && typeof native.failed_image_id === 'string';
  // A failed substep does not erase completed transfers, edits or artifacts.
  // Keep status facts bounded and separate from any undo snapshot.
  const partial = native.outcome === 'partial' || native.partial === true || partialTransfer ||
    (Array.isArray(native.applied_fields) && native.applied_fields.length > 0);
  const issue = native.ok === false || event.isError || ['blocked','failed','unknown','cancelled'].includes(native.outcome);
  const facts = {};
  for (const key of ['outcome','code','status','reason','index_status','job_status']) {
    const value = short(native[key]);
    if (value) facts[key] = value;
  }
  for (const key of ['partial','cancelled','draft_written','file_written','backup_created','history_registered']) {
    if (typeof native[key] === 'boolean') facts[key] = native[key];
  }
  if (issue && !partial && !native.artifacts?.length)
    return { ...identity, ok:false, ...facts };
  const statusOnly = issue || native.outcome === 'partial'
    ? { ...identity, ...facts, ...(issue ? {ok:false} : {}) } : undefined;
  let projection;
  if (tool === 'prompt_set') {
    if (event.input?.action === 'read' || !native.set_id || !native.count) return statusOnly;
    projection = pick(native, ['ok', 'set_id', 'revision', 'changed_items', 'count', 'title']);
  } else if (tool === 'tag_query') projection = { tags: rows(native.tags).map(row => ({
    ...pick(row, ['tag', 'category', 'post_count', 'zh', 'translation']), definition: short(row.definition),
  })) };
  else if (tool === 'wiki_query') projection = { pages: rows(native.pages).map(row => ({
    ...pick(row, ['tag', 'found']), body: short(row.body),
  })) };
  else if (tool === 'tag_related') projection = {
    items: rows(native.items).map(row => ({
      ...pick(row, ['tag', 'category', 'post_count', 'translation', 'score', 'support']),
      ...(Array.isArray(row.sources) ? {sources: row.sources.slice(0, 4).map(short).filter(Boolean)} : {}),
    })),
    ...(Array.isArray(native.unknown) ? {unknown: native.unknown.map(short).filter(Boolean)} : {}),
  };
  else if (tool === 'studio_search') {
    const source = native.source ?? event.input?.source;
    projection = {source: short(source), items: rows(native.items).map(row => {
      if (source === 'gallery') return {image_id: short(row.image_id),
        filename: short((row.file_path ?? row.path)?.split?.(/[\\/]/).at(-1))};
      if (source === 'wiki' || source === 'blocks') return {
        title: short(row.title), id: short(row.id), snippet: short(row.snippet),
      };
      return pick(row, ['name', 'category', 'post_count', 'translation', 'score']);
    })};
  }
  else if (tool === 'settings_update') {
    const fields = Array.isArray(native.applied_fields) ? native.applied_fields.filter(key => typeof key === 'string') : [];
    projection = { ...pick(native, ['ok', 'version']), applied_fields: fields,
      before: pick(native.before, fields), values: pick(native.values, fields) };
  } else if (gallery) {
    const action = event.input?.action ?? native.action;
    if (['read', 'collections', 'collection_members', 'folders', 'trash'].includes(action)) return statusOnly;
    projection = pick(native, ['ok', 'action', 'scope', 'unchanged', 'image_id', 'image_ids',
      'image_version', 'image_versions', 'collection_id', 'collection_name', 'collection_version',
      'source_path', 'source_paths', 'target_folder', 'file_path', 'file_paths', 'unchanged_ids', 'target', 'count']);
    if (Array.isArray(native.items)) projection.items = native.items.filter(isObject).slice(0, 50).map(row =>
      pick(row, ['source_image_id','target_image_id','image_id','file','index','outcome','code','changed']));
    if (partialTransfer) {
      projection.completed = pick(native.completed, ['action', 'scope', 'target_folder',
        'count', 'image_ids', 'source_image_ids', 'source_paths', 'file_paths', 'image_versions', 'unchanged_ids']);
      Object.assign(projection, pick(native, ['error', 'failed_image_id', 'remaining_image_ids']));
    }
    // Pi's calls[].args is only a truncated string preview, not safe undo input.
    projection.arguments = pick(event.input, ['action', 'changes', 'image_id', 'image_ids', 'target_folder']);
    const beforeFields = ['favorite', 'tags', 'collection_ids'];
    if (isObject(native.before)) projection.before =
      ['collection_add', 'collection_remove'].includes(event.input?.action ?? native.action)
        ? Object.fromEntries(Object.entries(native.before).map(([id, before]) => [id, pick(before, beforeFields)]))
        : pick(native.before, beforeFields);
    if (isObject(native.backup)) projection.backup = pick(native.backup, ['path', 'file_missing']);
    if (isObject(native.image_backups)) projection.image_backups = Object.fromEntries(
      Object.entries(native.image_backups)
        .map(([id, backup]) => [id, pick(backup, ['path', 'file_missing'])]));
  } else if (tool === 'prompt_update') projection = pick(native, ['ok', 'applied', 'backup_path', 'draft']);
  if (Array.isArray(native.artifacts)) projection = { ...projection,
    artifacts: native.artifacts.map(artifact => pick(artifact, ['type', 'path', 'image_id'])),
    ...pick(native, ['image_ids', 'estimated_anlas']) };
  if (partial || issue) {
    projection = { ...projection, ...pick(native, ['run_id','job_id','image_ids','imported_blocks','applied_count']) };
    if (Array.isArray(native.applied_fields))
      projection.applied_fields = native.applied_fields.filter(field => typeof field === 'string');
  }
  if (!projection) return statusOnly;
  // The visible rows are capped and can be evicted. Keep the native count
  // separate so an omitted preview never becomes a false "no results".
  if (chipTools.includes(tool)) {
    const key = chipKeys.find(key => Array.isArray(projection[key]));
    if (key && Array.isArray(native[key])) {
      projection.result_count = native[key].filter(row => isObject(row) && row.found !== false).length;
    }
  }
  const result = { ...identity, ...projection, ...facts, ...(issue ? {ok:false} : {}) };
  const sanitized = withoutBinary(result);
  // Removing part of an undo snapshot could restore the wrong state. A change
  // projection containing binary is omitted atomically instead of half-kept.
  if (!chipTools.includes(tool) && JSON.stringify(sanitized) !== JSON.stringify(result)) return statusOnly;
  return sanitized;
}

// Bound the *serialized UTF-8* addition, including its key. Drop read-only chip
// rows before guarded changes; never truncate an undo snapshot into a partial one.
function boundedStudioResults(results) {
  const size = () => Buffer.byteLength(JSON.stringify({ studio_results: results }), 'utf8');
  while (size() > studioResultsMaxBytes) {
    // Keep at least the first hit of each query as long as possible, even
    // when a single script checks dozens of tags and then asks for variants.
    let longest;
    let preview = -1;
    for (const [i, result] of results.entries()) {
      if (!chipTools.includes(result.tool.replace(/^mcp__nai_studio__/, ''))) continue;
      for (const key of chipKeys) {
        if (!Array.isArray(result[key])) continue;
        preview = i;
        if (result[key].length >= (longest?.length ?? 1)) longest = result[key];
      }
    }
    if (longest) longest.pop();
    else if (preview !== -1) results.splice(preview, 1);
    else results.pop();
  }
  return results;
}
export function createNaiInteractionExtension(definitions) {
  return {
    name: 'nai-interaction',
    factory(pi) {
      const artifacts = new Map();
      const studioResults = new Map();
      pi.on('agent_start', () => { artifacts.clear(); studioResults.clear(); });
      pi.on('tool_result', event => {
        if (event.toolName.startsWith('mcp__nai_studio__')) {
          const {studioNative, ...details} = event.details ?? {};
          const native = studioNative ?? event.structuredContent?.structuredContent;
          if (!native || typeof native !== 'object' || Array.isArray(native)) return;
          if (event.parentToolCallId && Array.isArray(native.artifacts)) {
            const previous = artifacts.get(event.parentToolCallId) ?? [];
            const images = native.artifacts.filter(isObject).map(image =>
              withoutBinary(pick(image, ['type', 'path', 'image_id','width','height'])));
            artifacts.set(event.parentToolCallId, [...previous, ...images]);
          }
          // CodeMode does not persist nested results. Keep slim UI projections
          // only in session details, never in content sent back to the model.
          if (event.parentToolCallId) {
            const projection = studioProjection(event, native);
            if (projection) {
              const previous = studioResults.get(event.parentToolCallId) ?? [];
              studioResults.set(event.parentToolCallId, boundedStudioResults([
                ...previous.filter(result => result.tool_call_id !== event.toolCallId), projection,
              ]));
            }
          }
          // Official Pi persists details, but not structuredContent. Retain the
          // original Studio result for restored cards and local image previews.
          return { details: { ...details, ...native } };
        }
        if (event.toolName === 'codemode') {
          const images = artifacts.get(event.toolCallId);
          artifacts.delete(event.toolCallId);
          const results = studioResults.get(event.toolCallId);
          studioResults.delete(event.toolCallId);
          if (images?.length || results?.length) return { details: { ...event.details,
            ...(images?.length ? { artifacts: images } : {}),
            ...(results?.length ? { studio_results: results } : {}),
          } };
        }
      });
      for (const definition of definitions) {
        pi.registerTool({ ...definition,
          ...(definition.name === 'ask_user'
            ? { exposure: 'model-only', executionMode: 'sequential' } : {}),
        });
      }
    },
  };
}
