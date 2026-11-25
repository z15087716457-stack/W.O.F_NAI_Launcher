import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/prompt_assistant_models.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/model_catalog_repository.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/prompt_assistant_api_client.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/prompt_assistant_adapter.dart';

void main() {
  test(
    'expanded presets round-trip without changing saved connection choices',
    () {
      const menu = ProviderPresetDefaults.selectable;
      expect(menu.length, 41);
      expect(menu.first, ProviderPreset.openaiCompatibleChat);
      expect(menu.map((p) => p.defaultId).toSet().length, menu.length);
      for (final preset in ProviderPreset.values) {
        final saved = preset
            .createConfig(id: 'saved-${preset.name}')
            .copyWith(
              name: 'My service',
              baseUrl: 'https://relay.example/explicit/v1',
              protocol: ProviderProtocol.openaiResponses,
            );
        final restored = ProviderConfig.fromJson(saved.toJson());
        expect(restored.toJson(), saved.toJson());
      }
      for (final preset in menu.skip(1)) {
        expect(preset.isLocal, !preset.requiresApiKey);
        if (preset.index > ProviderPreset.openrouter.index) {
          expect(preset.defaultModelNames, isEmpty);
        }
      }
    },
  );

  test(
    'new presets discover only returned IDs through existing wire adapters',
    () async {
      final requests = <RequestOptions>[];
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              requests.add(request);
              handler.resolve(
                Response(
                  requestOptions: request,
                  data: {
                    'data': [
                      {'id': 'account-visible-id'},
                    ],
                  },
                ),
              );
            },
          ),
        );
      addTearDown(dio.close);
      final api = PromptAssistantApiClient(dio: dio);
      for (final preset in ProviderPresetDefaults.selectable.where(
        (p) => p.index > ProviderPreset.openrouter.index,
      )) {
        final provider = preset.createConfig();
        final models = await api.fetchModels(
          provider: provider,
          apiKey: 'offline-test-key',
        );
        expect(models, ['account-visible-id']);
        final request = requests.last;
        expect(request.uri.host, Uri.parse(provider.baseUrl).host);
        expect(request.uri.path, endsWith('/models'));
        expect(request.uri.path, isNot(contains('/v1/v1/')));
        if (provider.protocol == ProviderProtocol.anthropicMessages) {
          expect(request.headers['x-api-key'], 'offline-test-key');
        } else {
          expect(request.headers['Authorization'], 'Bearer offline-test-key');
        }
        expect(request.uri.path, contains(Uri.parse(provider.baseUrl).path));
      }
      expect(requests.length, 21);
    },
  );

  test(
    'OpenCode Go routes models across protocols, filters non-chat models, and respects custom relays',
    () async {
      final requests = <RequestOptions>[];
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              requests.add(request);
              if (request.method == 'GET') {
                handler.resolve(
                  Response(
                    requestOptions: request,
                    data: {
                      'data': [
                        {
                          'id': 'deepseek-v4-pro',
                          'type': 'chat',
                          'recommended_api': 'chat-completions',
                          'api': {
                            'chat-completions': {
                              'base_url':
                                  'https://opencode.ai/inference/go/openai/v1',
                            },
                          },
                        },
                        {
                          'id': 'claude-haiku-5-5',
                          'type': 'chat',
                          'recommended_api': 'messages',
                          'api': {
                            'messages': {
                              'base_url':
                                  'https://opencode.ai/inference/go/anthropic/v1',
                            },
                          },
                        },
                        {
                          'id': 'gpt-6-luna',
                          'type': 'chat',
                          'recommended_api': 'responses',
                          'api': {
                            'responses': {
                              'base_url':
                                  'https://opencode.ai/inference/go/openai/v1',
                            },
                          },
                        },
                        {
                          'id': 'gemini-4-argon',
                          'type': 'chat',
                          'recommended_api': 'interactions',
                          'api': {
                            'interactions': {
                              'base_url':
                                  'https://opencode.ai/inference/go/google/v1beta',
                            },
                          },
                        },
                        {
                          'id': 'jev-1.14',
                          'type': 'decision',
                          'recommended_api': 'systemone',
                        },
                        {
                          'id': 'text-embedding-3-small',
                          'type': 'embedding',
                          'recommended_api': 'embeddings',
                        },
                      ],
                    },
                  ),
                );
                return;
              }
              final path = request.uri.path;
              final data = path.endsWith('/messages')
                  ? {
                      'content': [
                        {'type': 'text', 'text': 'OK'},
                      ],
                    }
                  : path.endsWith('/responses')
                  ? {'output_text': 'OK'}
                  : path.contains(':generateContent')
                  ? {
                      'candidates': [
                        {
                          'content': {
                            'parts': [
                              {'text': 'OK'},
                            ],
                          },
                        },
                      ],
                    }
                  : {
                      'choices': [
                        {
                          'message': {'content': 'OK'},
                        },
                      ],
                    };
              handler.resolve(Response(requestOptions: request, data: data));
            },
          ),
        );
      addTearDown(dio.close);
      final api = PromptAssistantApiClient(dio: dio);
      final provider = ProviderPreset.openCodeGo.createConfig();
      final models = await api.fetchModels(
        provider: provider,
        apiKey: 'oc_sk_test',
      );
      expect(models, [
        'deepseek-v4-pro',
        'claude-haiku-5-5',
        'gpt-6-luna',
        'gemini-4-argon',
      ]);

      Future<RequestOptions> runModel(ProviderConfig p, String model) async {
        await api
            .complete(
              request: PromptAssistantRequest(
                sessionId: 'sess-$model',
                provider: p,
                model: model,
                systemPrompt: 'Reply OK',
                userParts: const [PromptAssistantTextPart('OK')],
                apiKey: 'oc_sk_test',
              ),
            )
            .drain<void>();
        return requests.last;
      }

      final chatReq = await runModel(provider, 'deepseek-v4-pro');
      expect(
        chatReq.uri.toString(),
        'https://opencode.ai/inference/go/openai/v1/chat/completions',
      );
      expect(chatReq.headers['x-opencode-session'], 'sess-deepseek-v4-pro');

      final anthropicReq = await runModel(provider, 'claude-haiku-5-5');
      expect(
        anthropicReq.uri.toString(),
        'https://opencode.ai/inference/go/anthropic/v1/messages',
      );
      expect(anthropicReq.headers['x-api-key'], 'oc_sk_test');
      expect(
        anthropicReq.headers['x-opencode-session'],
        'sess-claude-haiku-5-5',
      );

      final responsesReq = await runModel(provider, 'gpt-6-luna');
      expect(
        responsesReq.uri.toString(),
        'https://opencode.ai/inference/go/openai/v1/responses',
      );
      expect(responsesReq.headers['x-opencode-session'], 'sess-gpt-6-luna');

      final geminiReq = await runModel(provider, 'gemini-4-argon');
      expect(
        geminiReq.uri.toString(),
        'https://opencode.ai/inference/go/google/v1beta/models/gemini-4-argon:generateContent',
      );
      expect(geminiReq.headers['x-goog-api-key'], 'oc_sk_test');
      expect(geminiReq.headers['x-opencode-session'], 'sess-gemini-4-argon');

      // Custom relay URLs must not be rewritten to opencode.ai.
      final customRelay = provider.copyWith(
        baseUrl: 'https://relay.example/custom/v1',
      );
      final relayReq = await runModel(customRelay, 'claude-haiku-5-5');
      expect(
        relayReq.uri.toString(),
        'https://relay.example/custom/v1/chat/completions',
      );
      expect(relayReq.headers.containsKey('x-opencode-session'), isFalse);
    },
  );

  test(
    'regional and plan presets resolve facts from their own catalog platform',
    () {
      final catalog = ModelCatalogRepository.decode(
        File('assets/data/model_catalog.json').readAsStringSync(),
      );
      for (final preset in [
        ProviderPreset.minimaxChinaChat,
        ProviderPreset.minimaxChinaMessages,
        ProviderPreset.minimaxInternationalMessages,
        ProviderPreset.zhipuCodingPlan,
        ProviderPreset.zaiCodingPlan,
        ProviderPreset.qwenTokenPlanChina,
        ProviderPreset.kimiCoding,
        ProviderPreset.openCodeGo,
      ]) {
        final names = catalog.namesFor(preset);
        expect(names, isNotEmpty, reason: preset.name);
        final facts = catalog.lookup(preset, names.first)!;
        expect(facts.id, startsWith('${preset.catalogProviderKey}/'));
      }
    },
  );
}
