import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/model_catalog_entry.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/model_request_overrides.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/prompt_assistant_models.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_agent_model_provider.dart';

void main() {
  const provider = ProviderConfig(
    id: 'test',
    name: 'Synthetic',
    baseUrl: 'http://localhost:1',
    allowImageInput: true,
    requestHeaders: {'Authorization': 'provider-header', 'X-test': 'one'},
  );
  const model = ModelConfig(
    providerId: 'test',
    name: 'model',
    displayName: 'Model',
    supportsVision: true,
    supportsTools: true,
    temperature: 0.4,
    topP: 0.6,
    reasoningEffort: 'medium',
    maxOutputTokens: 8192,
    contextWindow: 100000,
    requestOverrides: ModelRequestOverrides(
      headers: {'authorization': 'model-header', 'x-test': 'two'},
      body: {'stream': false, 'custom_flag': 1},
    ),
  );

  test(
    'sidebar reconnects are separate from ordinary retries in automatic mode',
    () {
      for (final n in <int?>[null, 0, 1, 2, 3, 4, 5]) {
        final saved = ProviderConfig.fromJson(
          provider.copyWith(retryAttempts: n).toJson(),
        );
        final config = mapNaiAgentModel(
          saved,
          model,
          apiKey: 'synthetic',
        ).toPrivateJson();
        expect(config['retryAttempts'], n ?? 1);
        expect(config['connectionRetries'], n ?? 5);
      }
    },
  );

  test(
    'existing headers, parameters and limits map; public descriptions omit credentials',
    () {
      final connection = mapNaiAgentModel(
        provider,
        model,
        apiKey: 'synthetic-key',
      );
      final value = connection.toPrivateJson();
      expect(value['headers'], {
        'authorization': 'model-header',
        'x-test': 'two',
      });
      expect(value, isNot(contains('temperature')));
      expect(value, isNot(contains('allowsSampling')));
      expect(value['payloadParameters'], {'reasoning_effort': 'medium'});
      expect(value['contextWindow'], 100000);
      expect(value['maxTokens'], 8192);
      expect(value, isNot(contains('timeoutSeconds')));
      expect(connection.allowsImages, isTrue);
      expect(connection.toString(), isNot(contains('synthetic-key')));
      expect(connection.toString(), isNot(contains('model-header')));
      expect(connection.description['costKnown'], isFalse);
    },
  );
  test(
    'Responses, Anthropic and Gemini keep their existing reasoning formats',
    () {
      final plain = model.copyWith(
        clearTemperature: true,
        clearTopP: true,
        requestOverrides: ModelRequestOverrides.empty,
      );
      final responses = mapNaiAgentModel(
        provider.copyWith(protocol: ProviderProtocol.openaiResponses),
        plain,
      ).toPrivateJson();
      expect(responses['payloadParameters'], {
        'reasoning': {'effort': 'medium'},
      });
      final adaptive = plain.copyWith(
        reasoningProtocol: ModelReasoningProtocol.adaptive,
      );
      final anthropic = mapNaiAgentModel(
        provider.copyWith(protocol: ProviderProtocol.anthropicMessages),
        adaptive,
      ).toPrivateJson();
      expect(anthropic, isNot(contains('allowsSampling')));
      expect(anthropic['payloadParameters'], {
        'thinking': {'type': 'adaptive'},
        'output_config': {'effort': 'medium'},
      });
      final gemini = mapNaiAgentModel(
        provider.copyWith(protocol: ProviderProtocol.geminiGenerateContent),
        plain,
      ).toPrivateJson();
      expect(gemini['payloadParameters'], {
        'generationConfig': {
          'thinkingConfig': {'thinkingLevel': 'MEDIUM'},
        },
      });
    },
  );
  for (final protocol in ProviderProtocol.values) {
    test('Agent $protocol omits stored sampling but keeps custom body', () {
      final body = protocol == ProviderProtocol.geminiGenerateContent
          ? {
              'generationConfig': {'temperature': .25, 'topP': .75},
            }
          : {'temperature': .25, 'top_p': .75};
      final configured = model.copyWith(
        reasoningProtocol: ModelReasoningProtocol.adaptive,
        requestOverrides: ModelRequestOverrides(body: body),
      );
      final value = mapNaiAgentModel(
        provider.copyWith(protocol: protocol),
        configured,
      ).toPrivateJson();
      expect(value, isNot(contains('temperature')));
      expect(value, isNot(contains('allowsSampling')));
      expect(
        value['payloadParameters'].toString(),
        isNot(contains('temperature')),
      );
      expect(value['payloadParameters'].toString(), isNot(contains('top_p')));
      expect(value['payloadParameters'].toString(), isNot(contains('topP')));
      expect(value['body'], body);
    });
  }

  test(
    'Agent thinking override changes the request without changing the saved model',
    () {
      final selectable = model.copyWith(
        reasoningEfforts: const ['none', 'low', 'medium', 'high'],
      );
      final connection = mapNaiAgentModel(provider, selectable);
      final changed = connection.withReasoningEffort('high').toPrivateJson();
      expect(changed['thinkingLevel'], 'high');
      expect((changed['payloadParameters'] as Map)['reasoning_effort'], 'high');
      expect(selectable.reasoningEffort, 'medium');
      expect(
        () => connection.withReasoningEffort('xhigh'),
        throwsFormatException,
      );
    },
  );
  test(
    'Agent thinking wins over old request reasoning without mutating secure options',
    () {
      final configured = model.copyWith(
        reasoningEfforts: const ['none', 'medium', 'high'],
        requestOverrides: const ModelRequestOverrides(
          headers: {'X-test': 'two'},
          body: {
            'reasoning_effort': 'low',
            'reasoning': {'effort': 'low', 'summary': 'brief'},
            'custom_flag': 1,
          },
        ),
      );
      final changed = mapNaiAgentModel(
        provider,
        configured,
      ).withReasoningEffort('high').toPrivateJson();
      expect((changed['payloadParameters'] as Map)['reasoning_effort'], 'high');
      expect(changed['body'], {
        'reasoning': {'summary': 'brief'},
        'custom_flag': 1,
      });
      expect(configured.requestOverrides!.body['reasoning_effort'], 'low');
      expect(configured.reasoningEffort, 'medium');
    },
  );
  for (final flag in [true, false]) {
    test('model vision alone gates images with provider flag=$flag', () {
      final configured = provider.copyWith(allowImageInput: flag);
      expect(mapNaiAgentModel(configured, model).allowsImages, true);
      final unsupported = mapNaiAgentModel(
        configured,
        model.copyWith(supportsVision: false),
      );
      expect(unsupported.allowsImages, false);
      expect(unsupported.visionAccess.unavailableMessage, contains('模型 → 能力'));
      expect(
        unsupported.visionAccess.unavailableMessage,
        isNot(contains('请求 →')),
      );
    });
  }

  test(
    'unknown capabilities remain unknown, image access requires known support',
    () {
      const unknown = ModelConfig(
        providerId: 'test',
        name: 'unknown',
        displayName: 'unknown',
      );
      final connection = mapNaiAgentModel(provider, unknown);
      expect(connection.description['tools'], isNull);
      expect(connection.description['vision'], isNull);
      expect(connection.allowsImages, isFalse);
      expect(
        mapNaiAgentModel(
          provider.copyWith(allowImageInput: false),
          model,
        ).allowsImages,
        isTrue,
      );
      expect(
        () => mapNaiAgentModel(provider, model.copyWith(supportsTools: false)),
        throwsStateError,
      );
      expect(
        () => mapNaiAgentModel(provider.copyWith(enabled: false), model),
        throwsStateError,
      );
    },
  );

  test(
    'OpenCode Go maps to native Pi provider with per-model protocol and preserves max thinking',
    () {
      final go = ProviderPreset.openCodeGo.createConfig(id: 'opencode_go');
      const claude = ModelConfig(
        providerId: 'opencode_go',
        name: 'claude-haiku-5-5',
        displayName: 'Claude Haiku 5.5',
        supportsVision: true,
        supportsTools: true,
        reasoningEffort: 'max',
        reasoningEfforts: ['low', 'medium', 'high', 'xhigh', 'max'],
      );
      final mapped = mapNaiAgentModel(go, claude, apiKey: 'oc_sk_test');
      final json = mapped.toPrivateJson();
      expect(json['nativeProvider'], 'opencode-go');
      expect(json['protocol'], ProviderProtocol.anthropicMessages.name);
      expect(json['baseUrl'], 'https://opencode.ai/inference/go/anthropic/v1');
      expect(json['thinkingLevel'], 'max');
      expect(mapped.supportsReasoningEffort('max'), isTrue);

      final customRelay = go.copyWith(
        baseUrl: 'https://relay.example/custom/v1',
      );
      final relayJson = mapNaiAgentModel(
        customRelay,
        claude,
        apiKey: 'oc_sk_test',
      ).toPrivateJson();
      expect(relayJson.containsKey('nativeProvider'), isFalse);
      expect(relayJson['protocol'], ProviderProtocol.openaiChatCompletions.name);
      expect(relayJson['baseUrl'], 'https://relay.example/custom/v1');
    },
  );
}
