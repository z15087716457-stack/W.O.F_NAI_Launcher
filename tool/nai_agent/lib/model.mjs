import { randomUUID } from 'node:crypto';
import { createProvider, createModels, getSupportedThinkingLevels, lazyStream } from '@earendil-works/pi-ai';
import { openaiProvider } from '@earendil-works/pi-ai/providers/openai';
import { opencodeProvider } from '@earendil-works/pi-ai/providers/opencode';
import { opencodeGoProvider } from '@earendil-works/pi-ai/providers/opencode-go';
import { withOpenCodeSessionHeader } from '@earendil-works/pi-ai/providers/opencode-headers';
import { ModelRuntime } from '@earendil-works/pi-coding-agent';
import { createAssistantMessageEventStream } from '@earendil-works/pi-ai/utils/event-stream';

const nativeProviders = {
  opencode: opencodeProvider,
  'opencode-go': opencodeGoProvider,
};
const apiToProtocol = {
  'openai-completions': 'openaiChatCompletions',
  'openai-responses': 'openaiResponses',
  'anthropic-messages': 'anthropicMessages',
  'google-generative-ai': 'geminiGenerateContent',
};

const adapters = {
  openaiChatCompletions: ['openai-completions', async () =>
    (await import('@earendil-works/pi-ai/api/openai-completions.lazy')).openAICompletionsApi()],
  ollamaChatCompletions: ['openai-completions', async () =>
    (await import('@earendil-works/pi-ai/api/openai-completions.lazy')).openAICompletionsApi()],
  openaiResponses: ['openai-responses', async () =>
    (await import('@earendil-works/pi-ai/api/openai-responses.lazy')).openAIResponsesApi()],
  anthropicMessages: ['anthropic-messages', async () =>
    (await import('@earendil-works/pi-ai/api/anthropic-messages.lazy')).anthropicMessagesApi()],
  geminiGenerateContent: ['google-generative-ai', async () =>
    (await import('@earendil-works/pi-ai/api/google-generative-ai.lazy')).googleGenerativeAIApi()],
};
const protectedFields = new Set(['messages', 'input', 'system', 'tools', 'tool_choice',
  'contents', 'systemInstruction', 'toolConfig', 'instructions', 'previous_response_id']);

export function endpointRoot(baseUrl, protocol) {
  const url = new URL(baseUrl);
  if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password ||
      url.search || url.hash) throw new Error('Unsupported provider URL');
  let path = url.pathname.replace(/\/+$/, '');
  if (protocol === 'geminiGenerateContent') {
    if (!/\/v1(beta)?$/.test(path)) path += '/v1beta';
  } else {
    const suffix = protocol === 'openaiResponses' ? '/responses'
      : protocol === 'anthropicMessages' ? '/messages' : '/chat/completions';
    if (path.endsWith(suffix)) path = path.slice(0, -suffix.length);
    if (!path.endsWith('/v1')) path += '/v1';
    // Anthropic SDK itself adds /v1/messages.
    if (protocol === 'anthropicMessages') path = path.slice(0, -3);
  }
  return url.origin + path;
}

export function mergeObjects(base, patch) {
  const result = { ...base };
  for (const [key, value] of Object.entries(patch ?? {})) {
    if (['__proto__', 'constructor', 'prototype'].includes(key)) throw new Error('Invalid request field');
    result[key] = value && typeof value === 'object' && !Array.isArray(value) &&
      base[key] && typeof base[key] === 'object' && !Array.isArray(base[key])
      ? mergeObjects(base[key], value) : value;
  }
  return result;
}

export function requestPatch(config) {
  const body = { ...config.body };
  for (const key of Object.keys(body)) {
    if (protectedFields.has(key)) throw new Error('Agent protocol field cannot be overridden: ' + key);
  }
  if ('model' in body && body.model !== config.modelId) throw new Error('Model override does not match selection');
  delete body.model;
  // Existing Studio overrides are for non-streaming requests; Pi always streams.
  if ('stream' in body && body.stream !== false && body.stream !== true)
    throw new Error('Invalid stream override');
  delete body.stream;
  if (config.allowsSampling === false &&
      ('temperature' in body || 'top_p' in body ||
       body.generationConfig?.temperature !== undefined || body.generationConfig?.topP !== undefined)) {
    throw new Error('Sampling parameters are disabled for this model');
  }
  const patch = mergeObjects(config.payloadParameters ?? {}, body);
  if (config.protocol === 'geminiGenerateContent') {
    // Pi's Google adapter exposes the Google SDK payload (contents + config),
    // whereas Studio saves REST generationConfig/safetySettings fields.
    const allowed = new Set(['generationConfig', 'safetySettings', 'cachedContent']);
    for (const key of Object.keys(patch)) {
      if (!allowed.has(key)) throw new Error('Unsupported Gemini Agent override: ' + key);
    }
    for (const key of Object.keys(patch.generationConfig ?? {})) {
      if (protectedFields.has(key)) throw new Error('Agent protocol field cannot be overridden: ' + key);
    }
    return { config: { ...patch.generationConfig,
      ...('safetySettings' in patch ? { safetySettings: patch.safetySettings } : {}),
      ...('cachedContent' in patch ? { cachedContent: patch.cachedContent } : {}) } };
  }
  return patch;
}

export function publicModel(config) {
  return {
    providerId: config.providerId, modelId: config.modelId, protocol: config.protocol,
    vision: config.vision ?? null, tools: config.tools ?? null,
    contextWindow: config.contextWindow ?? null, maxTokens: config.maxTokens ?? null,
    costKnown: false,
  };
}

export function redactor(config) {
  const secrets = [config.apiKey, ...(config.extraSecrets ?? []), ...Object.entries(config.headers ?? {})
    .filter(([key]) => /authorization|api.?key|token|cookie|secret/i.test(key))
    .map(([, value]) => value)].filter(value => typeof value === 'string' && value.length);
  const escaped = secrets.map(secret => JSON.stringify(secret).slice(1, -1));
  const json = text => {
    if (!escaped.length) return text;
    let out = text;
    for (const needle of escaped) {
      if (out.includes(needle)) out = out.split(needle).join('[redacted]');
    }
    return out;
  };
  const redact = value => JSON.parse(json(JSON.stringify(value)));
  redact.json = json;
  return redact;
}

// Keep authorization and model capabilities on the shipped Pi provider.
export async function studioChatGpt(request, emit, signal) {
  const provider = openaiProvider();
  const oauth = provider.auth.oauth;
  switch (request.action) {
    case 'login':
      return oauth.login({
        signal,
        notify: event => { if (event.type === 'auth_url') emit({ url: event.url }); },
        // Studio completes the login through Pi's local browser callback.
        prompt: ({ signal }) => new Promise((_, reject) => {
          if (signal.aborted) reject(signal.reason);
          else signal.addEventListener('abort', () => reject(signal.reason), { once: true });
        }),
      }, { getDeviceId: () => request.deviceId, agentName: 'W.O.F NAI Studio' });
    case 'refresh':
      return oauth.refresh(request.credential, signal);
    case 'models': {
      const response = await fetch(provider.baseUrl + '/models', {
        headers: { Authorization: 'Bearer ' + request.accessToken }, redirect: 'error', signal,
      });
      if (!response.ok) throw new Error('ChatGPT model catalog unavailable');
      const { models } = await response.json();
      const native = new Map(provider.getModels().map(model => [model.id, model]));
      return {
        models: models.flatMap(({ slug, display_name, visibility }) => {
          const model = native.get(slug);
          return visibility !== 'list' || !model ? [] : [{
            id: slug, name: display_name || model.name,
            vision: model.input.includes('image'),
            contextWindow: model.contextWindow, maxTokens: model.maxTokens,
            efforts: model.reasoning ? getSupportedThinkingLevels(model) : [],
          }];
        }),
      };
    }
    default:
      throw new Error('Unsupported ChatGPT action');
  }
}

export async function createStudioModelRuntime(config, { acquireRequest, transformContext, beforeRequest } = {}) {
  const spec = adapters[config.protocol];
  if (!spec || !config.modelId?.trim() || !config.providerId?.trim())
    throw new Error('Missing model or unsupported protocol');
  if (config.tools === false) throw new Error('Selected model does not support tools');
  const subscription = config.chatGptSubscription === true ? openaiProvider() : null;
  const nativeFactory = !subscription && typeof config.nativeProvider === 'string'
    ? nativeProviders[config.nativeProvider] ?? null : null;
  const nativeProvider = nativeFactory?.() ?? null;
  const nativeModel = (subscription ?? nativeProvider)
    ?.getModels().find(model => model.id === config.modelId) ?? null;
  if (subscription && !nativeModel) throw new Error('Unavailable ChatGPT model');
  const effectiveProtocol = nativeModel ? (apiToProtocol[nativeModel.api] ?? config.protocol) : config.protocol;
  // Shipped Pi native models (e.g. OpenCode Go/Zen) already declare exact per-model
  // compat and thinkingLevelMap; let Pi drive thinking natively while still applying
  // any explicit user body overrides.
  const patch = subscription ? {} : requestPatch(nativeModel
    ? { ...config, protocol: effectiveProtocol, payloadParameters: {} }
    : config);
  const id = subscription?.id ?? nativeProvider?.id ?? 'studio/' + config.providerId;
  const cost = { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 };
  const promptCache = { short: Number.isInteger(config.promptCacheSeconds) && config.promptCacheSeconds > 0
    ? config.promptCacheSeconds : 300 };
  const fallbackSessionId = nativeProvider ? randomUUID() : undefined;
  const model = nativeModel ? (subscription ? {
    ...nativeModel, cost, promptCache: nativeModel.promptCache ?? promptCache,
    // Subscription requests declare Studio tools as additional_tools, without tool_search.
    compat: { ...nativeModel.compat, supportsMidConvoSystemMessages: true,
      supportsAdditionalTools: true, supportsToolSearch: false },
  } : {
    ...nativeModel,
    name: config.displayName ?? nativeModel.name,
    provider: id,
    input: config.vision === true ? ['text', 'image']
      : config.vision === false ? ['text'] : nativeModel.input,
    contextWindow: config.contextWindow ?? nativeModel.contextWindow,
    maxTokens: config.maxTokens ?? nativeModel.maxTokens,
    cost,
    promptCache: nativeModel.promptCache ?? promptCache,
    headers: { ...nativeModel.headers, ...(config.headers ?? {}) },
  }) : {
    id: config.modelId, name: config.displayName ?? config.modelId, provider: id,
    api: spec[0], baseUrl: endpointRoot(config.baseUrl, config.protocol),
    input: config.vision === true ? ['text', 'image'] : ['text'],
    reasoning: config.reasoning === true,
    // Explicit, visible fallbacks when the saved model/catalog has no limits.
    contextWindow: config.contextWindow ?? 32768, maxTokens: config.maxTokens ?? 4096,
    // CPA/custom-provider billing is not established by the upstream model catalog.
    cost,
    promptCache,
    headers: config.headers ?? {},
  };
  const activeApi = model.api;
  const wrap = method => (current, context, options = {}) => lazyStream(current, async () => {
    const allowsVision = config.vision === true || (config.vision == null && current.input?.includes('image'));
    if (!allowsVision && context.messages.some(message =>
      Array.isArray(message.content) && message.content.some(part => part.type === 'image'))) {
      throw new Error('Image input is not enabled for this model');
    }
    const adapter = subscription ?? (nativeModel ? nativeProvider
      : nativeProvider ? withOpenCodeSessionHeader(await spec[1]()) : await spec[1]());
    const { studioSuggestion = false, ...providerOptions } = options;
    options = providerOptions;
    options.signal?.throwIfAborted();
    const foreground = !studioSuggestion && !(options.maxTokens === 1 && options.maxRetries === 0);
    if (foreground) await beforeRequest?.(options.signal);
    const requestContext = transformContext ? await transformContext(context) : context;
    options.signal?.throwIfAborted();
    // The host shares Studio's provider gate. Waiting for a slot is cancellable
    // and does not start a provider request.
    const { release, accessToken } = await acquireRequest?.(options.signal) ?? {};
    const sanitize = redactor(subscription ? { apiKey: accessToken } : config);
    try {
      if (subscription && !accessToken) throw new Error('Reconnect ChatGPT in Settings > Models & APIs.');
      const stream = adapter[method](current, requestContext, {
        ...options,
        ...(fallbackSessionId ? { sessionId: options.sessionId ?? fallbackSessionId } : {}),
        apiKey: subscription ? accessToken : config.apiKey || 'studio-header-auth',
        maxTokens: Math.min(options.maxTokens ?? model.maxTokens, model.maxTokens),
        ...(config.allowsSampling === false ? { temperature: undefined }
          : config.temperature == null ? {} : { temperature: config.temperature }),
        ...(subscription ? {
          headers: undefined,
          fetch: (url, init) => fetch(url, { ...init, redirect: 'error' }),
        } : { headers: { ...options.headers, ...config.headers } }),
        onPayload: async payload => {
          const previous = await options.onPayload?.(payload, current) ?? payload;
          const result = mergeObjects(previous, patch);
          if (activeApi.startsWith('openai') || activeApi === 'anthropic-messages') result.stream = true;
          // Explicit compaction budgets must survive saved general output overrides.
          if (options.maxTokens != null) {
            for (const key of ['max_tokens', 'max_completion_tokens', 'max_output_tokens']) {
              if (typeof result[key] === 'number') result[key] = Math.min(result[key], options.maxTokens);
            }
            if (typeof result.config?.maxOutputTokens === 'number')
              result.config.maxOutputTokens = Math.min(result.config.maxOutputTokens, options.maxTokens);
          }
          if (studioSuggestion) {
            // Keep the cached tool declarations in the prefix, but forbid calling them.
            if (activeApi === 'google-generative-ai') {
              result.config ??= {};
              result.config.toolConfig = { functionCallingConfig: { mode: 'NONE' } };
              if (result.config.thinkingConfig) result.config.thinkingConfig = 'thinkingLevel' in result.config.thinkingConfig
                ? { thinkingLevel: 'MINIMAL' } : { thinkingBudget: 0 };
            } else {
              result.tool_choice = activeApi === 'anthropic-messages' ? { type: 'none' } : 'none';
              if (activeApi === 'anthropic-messages' || 'thinking' in result) result.thinking = { type: 'disabled' };
              if (result.output_config?.effort) result.output_config = { ...result.output_config, effort: 'low' };
              if ('reasoning_effort' in result) result.reasoning_effort = 'low';
              if (result.reasoning?.effort) result.reasoning = { ...result.reasoning, effort: 'low' };
              if ('enable_thinking' in result) result.enable_thinking = false;
            }
          }
          return result;
        },
      });
      // Provider error bodies can echo credentials. Sanitize terminal errors
      // before Pi persists them, not just after they reach the UI transport.
      const output = createAssistantMessageEventStream();
      let partial;
      const failure = (message, errorMessage, reason = 'error') => {
        const error = { role: 'assistant', content: [], api: current.api, provider: current.provider,
          model: current.id, timestamp: Date.now(),
          usage: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, totalTokens: 0,
            cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0 } },
          ...message, stopReason: reason, errorMessage };
        return sanitize({ type: 'error', reason, error });
      };
      void (async () => {
        let terminal = false;
        try {
          for await (const event of stream) {
            partial = event.partial ?? event.message ?? event.error ?? partial;
            if (event.type === 'done' || event.type === 'error') {
              terminal = true;
              // Pi's one-token, no-retry cache warming and optional suggestions
              // deliberately permit an empty answer; interactive requests do not.
              if (event.type === 'done' && foreground
                && !event.message.content.some(part => part.type === 'toolCall' || part.type === 'text' && part.text.trim())) {
                output.push(failure(event.message, 'STUDIO_EMPTY_RESPONSE: The model returned no text or tool calls.'));
              } else output.push(event.type === 'error' ? sanitize(event) : event);
            } else output.push(event);
          }
          if (!terminal) output.push(options.signal?.aborted
            ? failure(partial, 'Request aborted', 'aborted')
            : failure(partial, 'STUDIO_EMPTY_RESPONSE: The provider stream ended without a result.'));
          output.end();
        } finally { release?.(); }
      })().catch(error => {
        if (options.signal?.aborted) {
          output.push(failure(partial, 'Request aborted', 'aborted'));
        } else output.push(failure(partial, String(error)));
        output.end();
      });
      return output;
    } catch (error) {
      release?.();
      throw error;
    }
  });
  const native = createProvider({
    id, models: [model],
    auth: { apiKey: { name: 'Studio', resolve: async () => ({
      // Pi requires an auth record even for a header-auth/local endpoint.
      // The adapter's explicit Studio headers still take precedence.
      auth: { apiKey: config.apiKey || 'studio-header-auth' },
    }) } },
    api: { stream: wrap('stream'), streamSimple: wrap('streamSimple') },
  });
  const credentials = {
    read: async providerId => providerId === id && config.apiKey
      ? { type: 'api_key', key: config.apiKey } : undefined,
    list: async () => [], modify: async () => { throw new Error('Studio owns credentials'); },
    delete: async () => { throw new Error('Studio owns credentials'); },
  };
  const runtime = await ModelRuntime.create({ credentials, modelsPath: null,
    refreshOnCreate: false, allowModelNetwork: false });
  // Deliberate production isolation: Studio is the sole configuration/credential
  // owner. Do not discover Pi's user files, environment keys or network catalogs.
  runtime.models = createModels({ credentials: runtime.credentials,
    authContext: { env: async () => undefined, fileExists: async () => false } });
  runtime.registerNativeProvider(native);
  await runtime.refresh({ providers: [id], allowNetwork: false });
  return { runtime, model, redact: redactor(config) };
}
