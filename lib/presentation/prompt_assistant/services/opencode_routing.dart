import '../models/prompt_assistant_models.dart';

/// Native Pi provider IDs backed by `@earendil-works/pi-ai/providers/opencode*`.
const openCodeZenNativeProviderId = 'opencode';
const openCodeGoNativeProviderId = 'opencode-go';
const openCodeSessionHeader = 'x-opencode-session';

typedef OpenCodeModelRoute = ({ProviderProtocol protocol, String baseUrl});

const _goOpenAiBaseUrl = 'https://opencode.ai/inference/go/openai/v1';
const _goAnthropicBaseUrl = 'https://opencode.ai/inference/go/anthropic/v1';
const _goGoogleBaseUrl = 'https://opencode.ai/inference/go/google/v1beta';

const _zenOpenAiBaseUrl = 'https://opencode.ai/inference/openai/v1';
const _zenAnthropicBaseUrl = 'https://opencode.ai/inference/anthropic/v1';
const _zenGoogleBaseUrl = 'https://opencode.ai/inference/google/v1beta';

// Live routes captured from OpenCode's `/models` responses (`recommended_api` +
// `api[recommended_api].base_url`), keyed by `(nativeProviderId, modelIdLower)`.
final Map<(String, String), OpenCodeModelRoute> _discoveredRoutes = {};

/// Exact non-chat-completions routes matching bundled `@earendil-works/pi-ai`
/// `1.5.2` (`opencode-go.json` and `opencode.json`), used offline or before
/// `/models` has been fetched.
const Map<String, ProviderProtocol> _goKnownProtocols = {
  // anthropic-messages
  'claude-haiku-5-5': ProviderProtocol.anthropicMessages,
  'minimax-m3': ProviderProtocol.anthropicMessages,
  'qwen3.7-plus': ProviderProtocol.anthropicMessages,
  'qwen3.8-flash': ProviderProtocol.anthropicMessages,
  'qwen3.8-max': ProviderProtocol.anthropicMessages,
  'qwen4-max': ProviderProtocol.anthropicMessages,
  // google-generative-ai
  'gemini-4-argon': ProviderProtocol.geminiGenerateContent,
  // openai-responses
  'gpt-5.6-luna': ProviderProtocol.openaiResponses,
  'gpt-6-luna': ProviderProtocol.openaiResponses,
  'grok-4.7': ProviderProtocol.openaiResponses,
  'muse-spark-1.2-contributor': ProviderProtocol.openaiResponses,
  'muse-spark-1.3-contributor': ProviderProtocol.openaiResponses,
};

const Map<String, ProviderProtocol> _zenKnownProtocols = {
  // anthropic-messages (non-claude models; claude-* also handled by prefix)
  'qwen3.5-plus': ProviderProtocol.anthropicMessages,
  'qwen3.6-plus': ProviderProtocol.anthropicMessages,
  'qwen3.8-flash': ProviderProtocol.anthropicMessages,
};

bool isOfficialOpenCodeUrl(String baseUrl) {
  final uri = Uri.tryParse(baseUrl.trim());
  if (uri == null || !uri.hasScheme) return false;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'https' && scheme != 'http') return false;
  return uri.host.toLowerCase() == 'opencode.ai';
}

/// Returns `'opencode-go'` or `'opencode'` when [provider] targets official
/// OpenCode endpoints; returns `null` for non-OpenCode or custom relay URLs so
/// explicit user endpoint overrides remain authoritative.
String? openCodeNativeProviderId(ProviderConfig provider) {
  if (!isOfficialOpenCodeUrl(provider.baseUrl)) return null;
  if (provider.preset == ProviderPreset.openCodeGo) {
    return openCodeGoNativeProviderId;
  }
  if (provider.preset == ProviderPreset.openCodeZen) {
    final path = Uri.tryParse(provider.baseUrl.trim())?.path.toLowerCase() ?? '';
    if (path.contains('/go/') || path.endsWith('/go')) {
      return openCodeGoNativeProviderId;
    }
    return openCodeZenNativeProviderId;
  }
  return null;
}

/// Records live per-model protocol and endpoint mappings returned by OpenCode's
/// `/models` payload so newly added models route accurately without waiting for
/// a Pi SDK upgrade.
void rememberOpenCodeModelRoutes(ProviderConfig provider, dynamic raw) {
  final nativeId = openCodeNativeProviderId(provider);
  if (nativeId == null || raw is! Map) return;
  final data = raw['data'];
  if (data is! List) return;
  for (final item in data) {
    if (item is! Map) continue;
    final id = item['id'];
    final recommended = item['recommended_api'];
    if (id is! String || id.trim().isEmpty || recommended is! String) continue;
    final protocol = _protocolForRecommendedApi(recommended);
    if (protocol == null) continue;
    final apis = item['api'];
    String? baseUrl;
    if (apis is Map && apis[recommended] is Map) {
      final candidate = (apis[recommended] as Map)['base_url'];
      if (candidate is String && isOfficialOpenCodeUrl(candidate)) {
        baseUrl = candidate.trim().replaceAll(RegExp(r'/+$'), '');
      }
    }
    baseUrl ??= _defaultBaseUrlFor(nativeId, protocol);
    _discoveredRoutes[(nativeId, id.trim().toLowerCase())] = (
      protocol: protocol,
      baseUrl: baseUrl,
    );
  }
}

/// Resolves the effective protocol, endpoint URL and `x-opencode-session`
/// header for a single OpenCode Go / OpenCode Zen model request. Non-OpenCode
/// providers and custom relay URLs are returned unchanged.
({ProviderConfig provider, ProviderProtocol protocol}) resolveOpenCodeRoute(
  ProviderConfig provider,
  String modelId, {
  String? sessionId,
}) {
  final nativeId = openCodeNativeProviderId(provider);
  if (nativeId == null) {
    return (provider: provider, protocol: provider.protocol);
  }
  final route = _routeFor(nativeId, modelId);
  var headers = provider.requestHeaders;
  if (sessionId != null &&
      sessionId.trim().isNotEmpty &&
      !headers.keys.any(
        (key) => key.toLowerCase() == openCodeSessionHeader,
      )) {
    headers = {...headers, openCodeSessionHeader: sessionId.trim()};
  }
  return (
    provider: provider.copyWith(
      protocol: route.protocol,
      baseUrl: route.baseUrl,
      requestHeaders: headers,
    ),
    protocol: route.protocol,
  );
}

OpenCodeModelRoute _routeFor(String nativeId, String modelId) {
  final key = modelId.trim().toLowerCase();
  final discovered = _discoveredRoutes[(nativeId, key)];
  if (discovered != null) return discovered;
  final protocol = _fallbackProtocolFor(nativeId, key);
  return (protocol: protocol, baseUrl: _defaultBaseUrlFor(nativeId, protocol));
}

ProviderProtocol _fallbackProtocolFor(String nativeId, String lowerModelId) {
  if (nativeId == openCodeGoNativeProviderId) {
    final exact = _goKnownProtocols[lowerModelId];
    if (exact != null) return exact;
  } else {
    final exact = _zenKnownProtocols[lowerModelId];
    if (exact != null) return exact;
  }
  if (lowerModelId.startsWith('claude-')) {
    return ProviderProtocol.anthropicMessages;
  }
  if (lowerModelId.startsWith('gemini-')) {
    return ProviderProtocol.geminiGenerateContent;
  }
  if (lowerModelId.startsWith('gpt-') ||
      lowerModelId.startsWith('grok-') ||
      lowerModelId.startsWith('muse-')) {
    return ProviderProtocol.openaiResponses;
  }
  return ProviderProtocol.openaiChatCompletions;
}

String _defaultBaseUrlFor(String nativeId, ProviderProtocol protocol) {
  final isGo = nativeId == openCodeGoNativeProviderId;
  return switch (protocol) {
    ProviderProtocol.anthropicMessages =>
      isGo ? _goAnthropicBaseUrl : _zenAnthropicBaseUrl,
    ProviderProtocol.geminiGenerateContent =>
      isGo ? _goGoogleBaseUrl : _zenGoogleBaseUrl,
    ProviderProtocol.openaiResponses ||
    ProviderProtocol.openaiChatCompletions ||
    ProviderProtocol.ollamaChatCompletions =>
      isGo ? _goOpenAiBaseUrl : _zenOpenAiBaseUrl,
  };
}

ProviderProtocol? _protocolForRecommendedApi(String recommendedApi) {
  return switch (recommendedApi.trim().toLowerCase()) {
    'chat-completions' => ProviderProtocol.openaiChatCompletions,
    'responses' => ProviderProtocol.openaiResponses,
    'messages' => ProviderProtocol.anthropicMessages,
    'interactions' || 'generate-content' => ProviderProtocol.geminiGenerateContent,
    _ => null,
  };
}
