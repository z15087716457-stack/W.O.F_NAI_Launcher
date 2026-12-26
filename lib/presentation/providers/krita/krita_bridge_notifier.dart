import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

import '../../../core/constants/storage_keys.dart';
import '../../../core/krita/krita_bridge_server.dart';
import '../../../core/krita/bridge_session.dart';
import '../../../core/krita/bridge_agent_service.dart';
import '../../../core/krita/krita_bridge_models.dart';
import '../nai_agent/nai_agent_external_bridge.dart';
import '../../../core/utils/app_logger.dart';
import '../image_generation_provider.dart';
import 'krita_bridge_service.dart';
import 'bridge_draft_snapshot.dart';
import 'bridge_draft_writer.dart';

import '../character_prompt_provider.dart';
import '../generation/image_workflow_controller.dart';
import '../prompt_token_counter_provider.dart';

typedef KritaBridgeServerFactory = KritaBridgeServer Function();
final kritaBridgeServerFactoryProvider = Provider<KritaBridgeServerFactory>(
  (ref) =>
      () => KritaBridgeServer(),
);
typedef KritaBridgeEnabledPersister =
    FutureOr<void> Function(KritaBridgeState state);
typedef KritaBridgeServiceFactory =
    KritaBridgeMessageService Function(KritaBridgeServer server);

enum KritaBridgeStatus { disabled, starting, listening, connected, error }

class KritaBridgeState {
  const KritaBridgeState({
    this.agentEnabled = false,
    this.kritaEnabled = false,
    this.status = KritaBridgeStatus.disabled,
    this.port,
    this.secret,
    this.discoveryFilePath,
    this.connectedClientLabel,
    this.activeRequestId,
    this.errorMessage,
    this.session = const BridgeSession(),
  });

  final bool agentEnabled;
  final bool kritaEnabled;
  bool get enabled => agentEnabled || kritaEnabled;
  final KritaBridgeStatus status;
  final int? port;
  final String? secret;
  final String? discoveryFilePath;
  final String? connectedClientLabel;
  final String? activeRequestId;
  final String? errorMessage;
  final BridgeSession session;

  bool get isActive =>
      status == KritaBridgeStatus.listening ||
      status == KritaBridgeStatus.connected;

  bool get isBridgeGenerating => activeRequestId != null;

  KritaBridgeState copyWith({
    bool? agentEnabled,
    bool? kritaEnabled,
    KritaBridgeStatus? status,
    int? port,
    String? secret,
    String? discoveryFilePath,
    String? connectedClientLabel,
    String? activeRequestId,
    String? errorMessage,
    bool clearSession = false,
    bool clearConnectedClientLabel = false,
    bool clearActiveRequest = false,
    bool clearError = false,
    BridgeSession? session,
  }) {
    return KritaBridgeState(
      agentEnabled: agentEnabled ?? this.agentEnabled,
      kritaEnabled: kritaEnabled ?? this.kritaEnabled,
      status: status ?? this.status,
      port: clearSession ? null : (port ?? this.port),
      secret: clearSession ? null : (secret ?? this.secret),
      discoveryFilePath: clearSession
          ? null
          : (discoveryFilePath ?? this.discoveryFilePath),
      connectedClientLabel: clearSession || clearConnectedClientLabel
          ? null
          : (connectedClientLabel ?? this.connectedClientLabel),
      activeRequestId: clearSession || clearActiveRequest
          ? null
          : (activeRequestId ?? this.activeRequestId),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      session: clearSession ? const BridgeSession() : (session ?? this.session),
    );
  }
}

class KritaBridgeNotifier extends StateNotifier<KritaBridgeState> {
  KritaBridgeNotifier({
    KritaBridgeServerFactory? serverFactory,
    KritaBridgeEnabledPersister? persistEnabled,
    KritaBridgeServiceFactory? serviceFactory,
    this.agentServiceFactory,
  }) : _serverFactory = serverFactory ?? (() => KritaBridgeServer()),
       _persistEnabled = persistEnabled,
       _serviceFactory = serviceFactory,
       super(const KritaBridgeState());

  final KritaBridgeServerFactory _serverFactory;
  final KritaBridgeEnabledPersister? _persistEnabled;
  final KritaBridgeServiceFactory? _serviceFactory;
  final BridgeAgentService Function(KritaBridgeServer)? agentServiceFactory;
  BridgeAgentService? _agentService;
  int _operation = 0;
  Future<void> _lifecycle = Future.value();
  bool _ownsOperation(int operation) => mounted && operation == _operation;

  KritaBridgeServer? _server;
  KritaBridgeMessageService? _service;
  StreamSubscription? _messagesSubscription;
  StreamSubscription<bool>? _connectionSubscription;
  StreamSubscription<BridgeSession>? _sessionSubscription;
  StreamSubscription<BridgeClient>? _disconnectSubscription;
  static const String _logTag = 'KritaBridge';

  KritaBridgeServer? get server => _server;

  Future<void> setEnabled(bool value) =>
      enable(krita: value, agent: state.agentEnabled);

  Future<void> setAgentEnabled(bool value) =>
      enable(krita: state.kritaEnabled, agent: value);

  Future<void> enable({
    bool persist = true,
    bool krita = true,
    bool agent = true,
  }) async {
    if (!krita && !agent) return disable(persist: persist);
    if (state.isActive || state.status == KritaBridgeStatus.starting) {
      if (krita == state.kritaEnabled && agent == state.agentEnabled) return;
      state = state.copyWith(kritaEnabled: krita, agentEnabled: agent);
      final server = _server;
      if (server != null) {
        server.allowKrita = krita;
        server.allowAgent = agent;
        if (!agent) await server.disconnectAgents();
        if (!krita) await server.disconnectKind(BridgeClientKind.krita);
      }
      if (persist && mounted) await _persistEnabled?.call(state);
      return;
    }

    final operation = ++_operation;
    state = state.copyWith(
      kritaEnabled: krita,
      agentEnabled: agent,
      status: KritaBridgeStatus.starting,
      clearSession: true,
      clearError: true,
    );

    final starting = _lifecycle.then((_) => _startServer(operation, persist));
    _lifecycle = starting;
    await starting;
  }

  Future<void> _startServer(int operation, bool persist) async {
    if (!_ownsOperation(operation)) return;
    final server = _serverFactory();
    server.agentToolsEnabled = agentServiceFactory != null;
    server.allowKrita = state.kritaEnabled;
    server.allowAgent = state.agentEnabled;
    var registered = false;
    try {
      AppLogger.i('Enabling Krita bridge', _logTag);
      await server.start(preferredPort: 0);
      if (!_ownsOperation(operation)) return;
      server.allowKrita = state.kritaEnabled;
      server.allowAgent = state.agentEnabled;
      _server = server;
      registered = true;
      _service = _serviceFactory?.call(server);
      _agentService = agentServiceFactory?.call(server);
      _service?.setActiveRequestReporter((id) {
        if (_ownsOperation(operation)) _setActiveRequest(id);
      });
      _messagesSubscription = server.requests.listen((request) {
        final service = _service;
        if (!_ownsOperation(operation)) {
          return;
        }
        unawaited(
          server.inClientScope(request, () async {
            if (request.message is KritaAgentMessage) {
              final agent = _agentService;
              if (agent == null) {
                server.send({
                  'type': 'error',
                  'id': request.message.id,
                  'code': 'unsupported_message',
                  'message': 'External Agent tools are unavailable',
                });
              } else {
                await agent.handle(request);
              }
            } else {
              await service?.handle(request.message);
            }
          }),
        );
      });
      _sessionSubscription = server.sessionChanges.listen((session) {
        if (_ownsOperation(operation) && state.enabled) {
          state = state.copyWith(session: session);
        }
      });
      _disconnectSubscription = server.disconnections.listen((client) {
        if (_ownsOperation(operation)) _agentService?.disconnected(client);
        if (_ownsOperation(operation) &&
            server.ownsActiveOperation(client.id)) {
          _service?.handleClientDisconnected();
        }
      });
      _connectionSubscription = server.authenticationChanges.listen((
        connected,
      ) {
        if (!_ownsOperation(operation) || !state.enabled) {
          return;
        }
        AppLogger.i(
          connected ? 'Krita client connected' : 'Krita client disconnected',
          _logTag,
        );
        state = state.copyWith(
          status: connected
              ? KritaBridgeStatus.connected
              : KritaBridgeStatus.listening,
          connectedClientLabel: connected ? server.connectedClientLabel : null,
          clearConnectedClientLabel: !connected,
        );
      });
      state = state.copyWith(
        status: KritaBridgeStatus.listening,
        port: server.port,
        secret: server.secret,
        discoveryFilePath: server.discoveryFile.path,
      );
      if (persist) {
        await _persistEnabled?.call(state);
      }
      if (!_ownsOperation(operation)) return;
      AppLogger.i('Krita bridge enabled on port ${server.port}', _logTag);
    } catch (error) {
      if (identical(_server, server)) {
        _agentService?.close();
        _agentService = null;
        _server = null;
        _service = null;
        registered = false;
      }
      AppLogger.e('Failed to enable Krita bridge', error, null, _logTag);
      if (!_ownsOperation(operation)) return;
      state = KritaBridgeState(
        status: KritaBridgeStatus.error,
        errorMessage: error.toString(),
      );
    } finally {
      if (!registered) await server.dispose();
    }
  }

  Future<void> disable({bool persist = true}) async {
    final operation = ++_operation;
    _agentService?.close();
    _agentService = null;
    if (mounted && state.isBridgeGenerating) {
      _service?.handleClientDisconnected();
    }
    final subscriptions = [
      _messagesSubscription,
      _connectionSubscription,
      _sessionSubscription,
      _disconnectSubscription,
    ];
    final server = _server;
    _server = null;
    _service = null;
    _messagesSubscription = null;
    _connectionSubscription = null;
    _sessionSubscription = null;
    _disconnectSubscription = null;
    if (mounted) state = const KritaBridgeState();

    // A pending startup owns its local server and closes it when it completes.
    // Registered resources close in order before another server can start.
    if (server != null ||
        subscriptions.any((subscription) => subscription != null)) {
      final closing = _lifecycle.then((_) async {
        await Future.wait([
          for (final subscription in subscriptions)
            if (subscription != null) subscription.cancel(),
        ]);
        await server?.dispose();
      });
      _lifecycle = closing;
      await closing;
    }
    if (!_ownsOperation(operation)) return;
    if (persist) await _persistEnabled?.call(state);
    AppLogger.i('Krita bridge disabled', _logTag);
  }

  void _setActiveRequest(String? requestId) {
    if (!mounted || !state.enabled) {
      return;
    }
    state = state.copyWith(
      activeRequestId: requestId,
      clearActiveRequest: requestId == null,
    );
  }

  bool sendImageToKrita(Uint8List image, {required String name}) {
    final server = _server;
    if (server == null || !server.isClientAuthenticated) {
      AppLogger.w(
        'Cannot send image to Krita: no authenticated client',
        _logTag,
      );
      return false;
    }

    server.send({
      'type': 'push_image',
      'image': base64Encode(image),
      'name': name,
    });
    AppLogger.i('Sent image to Krita: $name (${image.length} bytes)', _logTag);
    return true;
  }

  Future<void> regenerateSession() async {
    if (!state.enabled) {
      return;
    }

    final previous = state;
    final closing = disable(persist: false);
    final operation = _operation;
    await closing;
    if (!_ownsOperation(operation)) return;
    await enable(
      persist: false,
      krita: previous.kritaEnabled,
      agent: previous.agentEnabled,
    );
    AppLogger.i('Krita bridge session regenerated', _logTag);
  }

  Future<void> disconnectAgents() async => _server?.disconnectAgents();
  void cancelActiveRequest() => _service?.handleClientDisconnected();

  Future<void> close() async {
    await disable(persist: false);
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }
}

final kritaBridgeNotifierProvider =
    StateNotifierProvider<KritaBridgeNotifier, KritaBridgeState>((ref) {
      final box = Hive.box(StorageKeys.settingsBox);
      final notifier = KritaBridgeNotifier(
        agentServiceFactory: (server) => NaiAgentExternalBridge(ref, server),
        serverFactory: ref.read(kritaBridgeServerFactoryProvider),
        persistEnabled: (state) => box.putAll({
          StorageKeys.kritaBridgeEnabled: state.kritaEnabled,
          StorageKeys.agentBridgeEnabled: state.agentEnabled,
        }),
        serviceFactory: (server) => KritaBridgeService(
          isAgentRequest: () => server.currentClient?.isAgent ?? false,
          isRequestAlive: () => server.session.clients.any(
            (c) => c.id == server.currentClient?.id,
          ),
          readDraft: () => readBridgeDraft(ref),
          acknowledgeDraft: server.acknowledgeDraft,
          backupDraft: (draft) =>
              backupBridgeDraft(server.discoveryFile.parent, draft),
          readBilling: (params) => readBridgeBilling(ref, params),
          readBaseParams: () {
            final params = ref.read(generationRequestParamsProvider);
            final config = ref.read(characterPromptNotifierProvider);
            return params.copyWith(useCoords: !config.globalAiChoice);
          },
          // AI 接管扩展：set_params → GenerationParamsNotifier setters。
          // seed_lock 是协议兼容派生值：有值即固定，无独立锁标志
          readSeedLock: () =>
              ref.read(generationParamsNotifierProvider).seed != -1,
          // AI 接管扩展：get_params 回读 UI 角色框系统（界面可见的那套）
          readCharacters: () {
            final config = ref.read(characterPromptNotifierProvider);
            return [
              for (final c in config.characters)
                {
                  'id': c.id,
                  'name': c.name,
                  'name_is_custom': c.nameIsCustom,
                  'prompt': c.prompt,
                  'uc': c.negativePrompt,
                  'enabled': c.enabled,
                  if (c.customPosition != null) ...{
                    'x': c.customPosition!.column,
                    'y': c.customPosition!.row,
                  },
                },
            ];
          },
          // AI 接管扩展：token 用量回读（与 UI 的 373/512 计数器同源）
          readTokens: () async {
            final positive = await ref.read(
              promptTokenUsageProvider(PromptTokenCountTarget.positive).future,
            );
            final negative = await ref.read(
              promptTokenUsageProvider(PromptTokenCountTarget.negative).future,
            );
            return {
              'prompt_tokens': positive?.usedTokens,
              'prompt_token_limit': positive?.limit,
              'uc_tokens': negative?.usedTokens,
            };
          },
          writeParams: ref.read(bridgeDraftWriterProvider),
          send: server.send,
          isUiGenerating: () =>
              ref.read(imageGenerationNotifierProvider).isGenerating ||
              (ref.exists(styleGenerationProvider) &&
                  ref.read(styleGenerationProvider).isGenerating),
        ),
      );
      final enabled =
          box.get(StorageKeys.kritaBridgeEnabled, defaultValue: false) as bool;
      // The old shared switch enabled both clients. Preserve it until first change.
      final agent =
          box.get(StorageKeys.agentBridgeEnabled, defaultValue: enabled)
              as bool;
      if (enabled || agent) {
        unawaited(
          notifier.enable(persist: false, krita: enabled, agent: agent),
        );
      }
      ref.onDispose(() {
        unawaited(notifier.close());
      });
      return notifier;
    });
