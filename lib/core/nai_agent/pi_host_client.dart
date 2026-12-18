import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'agent_tool.dart';
import 'studio_result.dart';
import 'node_runtime_environment.dart';
import 'model_request_gate.dart';
import 'vision_access.dart';

/// Owns one official Pi child. It transports events/tools; Pi owns the loop.
/// Node/script paths are explicit until runtime packaging in stage F.
class PiHostClient {
  PiHostClient._(
    this._process,
    this.workspaceId,
    this.executeTool,
    this._providerId,
    this._requestLimit,
    this._requestAccessToken,
    this.visionAccess,
  ) {
    _stdout = _process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_receive, onError: (_) => _lost());
    // Dependency diagnostics may include provider data. Never log raw stderr.
    _stderr = _process.stderr.listen((_) {});
    unawaited(_process.exitCode.then((_) => _lost()));
  }
  final Process _process;
  final String workspaceId;
  final NaiAgentToolExecutor executeTool;
  final String _providerId;
  final int _requestLimit;
  final Future<String> Function()? _requestAccessToken;
  final NaiAgentVisionAccess visionAccess;
  final _extensionEvents = <Map<String, dynamic>>[];
  late final StreamController<Map<String, dynamic>> _events =
      StreamController<Map<String, dynamic>>.broadcast(
        onListen: () => scheduleMicrotask(() {
          if (_closed) return;
          final buffered = [..._extensionEvents];
          _extensionEvents.clear();
          for (final event in buffered) {
            _events.add(event);
          }
        }),
      );
  final _requests = <String, Completer<Map<String, dynamic>>>{};
  final _tools = <String, NaiAgentCancellation>{};
  final _permits = <String, NaiAgentCancellation>{};
  final _releases = <String, void Function()>{};
  late final StreamSubscription<String> _stdout;
  late final StreamSubscription<List<int>> _stderr;
  int _sequence = 0;
  String? _sessionId;
  bool _closed = false;
  bool _closing = false;
  Map<String, dynamic> _initialState = {};
  String? get sessionId => _sessionId;
  Stream<Map<String, dynamic>> get events => _events.stream;
  Map<String, dynamic> get initialState => Map.of(_initialState);
  bool get isClosed => _closed;
  bool get hasPendingRequests => _requests.isNotEmpty;
  Future<void> get whenClosed => _process.exitCode.then((_) {});

  static Future<PiHostClient> start({
    required String nodeExecutable,
    required String hostScript,
    required String workspaceId,
    required Directory workspaceDirectory,
    required Directory agentDirectory,
    required String systemPrompt,
    required Map<String, dynamic> privateModelConfig,
    required NaiAgentToolExecutor executeTool,
    Future<String> Function()? requestAccessToken,
    NaiAgentVisionAccess visionAccess = const NaiAgentVisionAccess(),
    Directory? sessionDirectory,
    File? sessionFile,
    String? sessionName,
    String? sessionKind,
    bool pagedHistory = false,
    String? proxyAddress,
    String? seedSystemPrompt,
    List<Map<String, dynamic>> seedMessages = const [],
    List<String> extraToolNames = const [],
    List<String> extensionPaths = const [],
    Map<String, dynamic> mcp = const {},
    Map<String, dynamic> skills = const {},
    Map<String, dynamic> prompts = const {},
    Map<String, dynamic> packages = const {},
  }) async {
    final providerId = privateModelConfig['providerId'];
    if (providerId is! String || providerId.trim().isEmpty) {
      throw const FormatException('Pi provider identity missing');
    }
    final process = await Process.start(
      nodeExecutable,
      [hostScript],
      workingDirectory: File(hostScript).parent.path,
      environment: nodeRuntimeEnvironment(nodeExecutable),
      runInShell: false,
    );
    final client = PiHostClient._(
      process,
      workspaceId,
      executeTool,
      providerId,
      (privateModelConfig['maxConcurrentRequests'] as int? ?? 1).clamp(1, 20),
      requestAccessToken,
      visionAccess,
    );
    try {
      final ready = await client
          ._request({
            'type': 'init',
            'cwd': workspaceDirectory.absolute.path,
            'agentDir': agentDirectory.absolute.path,
            'systemPrompt': systemPrompt,
            'config': privateModelConfig,
            if (proxyAddress != null) 'proxyAddress': proxyAddress,
            if (sessionDirectory != null)
              'sessionDirectory': sessionDirectory.absolute.path,
            if (sessionFile != null) 'sessionFile': sessionFile.absolute.path,
            if (sessionName != null) 'sessionName': sessionName,
            if (sessionKind != null) 'sessionKind': sessionKind,
            if (pagedHistory) 'pagedHistory': true,
            if (seedSystemPrompt != null) 'seedSystemPrompt': seedSystemPrompt,
            'seedMessages': seedMessages,
            'extraToolNames': extraToolNames,
            'extensionPaths': extensionPaths,
            'mcp': mcp,
            'skills': skills,
            'prompts': prompts,
            'packages': packages,
          })
          .timeout(const Duration(seconds: 30));
      client._sessionId = ready['sessionId'] as String?;
      if (client._sessionId == null) {
        throw const FormatException('Pi session identity missing');
      }
      client._initialState = ready;
      return client;
    } catch (_) {
      await client.close();
      rethrow;
    }
  }

  Future<Map<String, dynamic>> prompt(
    String text, {
    bool steer = false,
    List<Map<String, dynamic>>? images,
    String? queueId,
  }) => _request({
    'type': 'prompt',
    'text': text,
    'behavior': steer ? 'steer' : 'followUp',
    if (images != null) 'images': images,
    if (queueId != null) 'queueId': queueId,
  });

  /// Resume the current failed/interrupted turn from its last healthy
  /// checkpoint (toolResult/user/compaction) instead of restarting the turn.
  Future<Map<String, dynamic>> resume() => _request({'type': 'resume'});

  Future<Map<String, dynamic>> cancelSuggestion() =>
      _request({'type': 'suggestion_cancel'});
  Future<Map<String, dynamic>> state() => _request({'type': 'state'});
  Future<Map<String, dynamic>> historyPage(String before) =>
      _request({'type': 'history_page', 'before': before});
  Future<Map<String, dynamic>> historyAround(String entryId) =>
      _request({'type': 'history_around', 'entryId': entryId});
  Future<Map<String, dynamic>> historyIndex() =>
      _request({'type': 'history_index'});
  Future<Map<String, dynamic>> setPermissionMode(String mode) =>
      _request({'type': 'permission_mode', 'mode': mode});
  Future<Map<String, dynamic>> mcpCommand(String action, {String? name}) =>
      _request({
        'type': 'mcp_command',
        'action': action,
        if (name != null) 'name': name,
      });
  Future<Map<String, dynamic>> updateSettings({
    String? cacheWarming,
    bool? nextSuggestion,
    bool? keepThinkingHistory,
    String? thinkingLevel,
    bool? autoCompactionEnabled,
  }) => _request({
    'type': 'settings',
    if (cacheWarming != null) 'cacheWarming': cacheWarming,
    if (nextSuggestion != null) 'nextSuggestion': nextSuggestion,
    if (keepThinkingHistory != null) 'keepThinkingHistory': keepThinkingHistory,
    if (thinkingLevel != null) 'thinkingLevel': thinkingLevel,
    if (autoCompactionEnabled != null)
      'autoCompactionEnabled': autoCompactionEnabled,
  });
  Future<Map<String, dynamic>> sessions() => _request({'type': 'session_list'});
  Future<Map<String, dynamic>> setSystemPrompt(String text) =>
      _request({'type': 'system_prompt', 'text': text});
  Future<Map<String, dynamic>> getSystemPrompt() =>
      _request({'type': 'system_prompt_get'});
  Future<Map<String, dynamic>> rename(String name) =>
      _request({'type': 'rename', 'name': name});
  Future<Map<String, dynamic>> compact([String? instructions]) => _request({
    'type': 'compact',
    if (instructions != null) 'instructions': instructions,
  });
  Future<Map<String, dynamic>> forkWriter(int keepTurns) =>
      _request({'type': 'fork_writer', 'keepTurns': keepTurns});
  Future<Map<String, dynamic>> branchTo(String? entryId) =>
      _request({'type': 'branch_to', 'entryId': entryId});
  Future<Map<String, dynamic>> updateCompaction({
    required String entryId,
    required String summary,
  }) => _request({
    'type': 'update_compaction',
    'entryId': entryId,
    'summary': summary,
  });
  Future<Map<String, dynamic>> navigate(String entryId) =>
      _request({'type': 'navigate', 'entryId': entryId});
  Future<Map<String, dynamic>> editQueue(
    String queueId, {
    String? text,
    bool remove = false,
    bool steer = false,
  }) => _request({
    'type': 'queue_edit',
    'queueId': queueId,
    if (text != null) 'text': text,
    'remove': remove,
    if (steer) 'behavior': 'steer',
  });

  /// Releases just this pending delay. Pi still owns the in-flight prompt.
  Future<void> retryNow(int retryId) async {
    await _request({'type': 'retry_now', 'retryId': retryId});
  }

  Future<void> abort() async {
    for (final token in _tools.values) {
      token.cancel();
    }
    for (final token in _permits.values) {
      token.cancel();
    }
    await _request({'type': 'abort'});
  }

  Future<Map<String, dynamic>> _request(Map<String, dynamic> message) {
    if (_closed) {
      return Future.error(
        const NaiAgentToolError('host_closed', 'Pi host closed'),
      );
    }
    final id = (++_sequence).toString();
    final completion = Completer<Map<String, dynamic>>();
    _requests[id] = completion;
    _send({...message, 'id': id});
    return completion.future;
  }

  void _send(Map<String, dynamic> message) {
    if (_closed) return;
    try {
      _process.stdin.writeln(
        jsonEncode({
          'protocol': 1,
          'workspaceId': workspaceId,
          'sessionId': _sessionId,
          ...message,
        }),
      );
    } catch (_) {
      _lost();
    }
  }

  static const int _backgroundDecodeBytes = 256 * 1024;
  Future<void>? _decodeQueue;

  void _receive(String line) {
    if (_closed) return;
    final pending = _decodeQueue;
    if (pending == null && line.length < _backgroundDecodeBytes) {
      Map<String, dynamic> message;
      try {
        message = _decodeHostJsonLine(line);
      } catch (_) {
        _lost();
        return;
      }
      _dispatchMessage(message);
      return;
    }
    Future<void> run() async {
      if (_closed) return;
      final Map<String, dynamic> message;
      try {
        message = line.length < _backgroundDecodeBytes
            ? _decodeHostJsonLine(line)
            : await _decodeHostJsonLineInBackground(line);
      } catch (_) {
        _lost();
        return;
      }
      if (_closed) return;
      _dispatchMessage(message);
    }

    final next = pending == null ? run() : pending.then((_) => run());
    _decodeQueue = next;
    unawaited(
      next.whenComplete(() {
        if (identical(_decodeQueue, next)) _decodeQueue = null;
      }),
    );
  }

  void _dispatchMessage(Map<String, dynamic> message) {
    if (_closed) return;
    if (message['protocol'] != 1 ||
        message['workspaceId'] != workspaceId ||
        (_sessionId != null && message['sessionId'] != _sessionId)) {
      _lost();
      return;
    }
    final type = message['type'];
    // A session_start handler can ask through the UI before ready resolves.
    if (_sessionId == null &&
        type == 'tool_request' &&
        message['sessionId'] is String) {
      _sessionId = message['sessionId'] as String;
    }
    if (type == 'ready' || type == 'response' || type == 'error') {
      final completion = _requests.remove(message['id']);
      if (completion != null) {
        if (type == 'error') {
          completion.completeError(
            NaiAgentToolError(
              message['code'] as String? ?? 'host_error',
              message['message'] as String? ?? 'Pi runtime failure',
            ),
          );
        } else {
          if (type == 'ready') _sessionId = message['sessionId'] as String?;
          completion.complete(message);
        }
      }
    } else if (type == 'tool_request') {
      final id = message['toolCallId'] as String;
      if (_tools.containsKey(id)) {
        _lost();
        return;
      }
      final token = NaiAgentCancellation(
        callId: message['operationKey'] as String? ?? id,
        requestId: message['requestKey'] as String?,
        requestTime: DateTime.tryParse(
          message['requestTime']?.toString() ?? '',
        ),
        resuming: message['resuming'] == true,
      );
      _tools[id] = token;
      unawaited(_execute(id, message, token));
    } else if (type == 'tool_cancel') {
      _tools[message['toolCallId']]?.cancel();
    } else if (type == 'request_permit') {
      final id = message['requestId'] as String;
      if (_permits.containsKey(id) || _releases.containsKey(id)) {
        _lost();
        return;
      }
      final token = NaiAgentCancellation();
      _permits[id] = token;
      message['waitingForSlot'] = true;
      unawaited(_acquirePermit(id, token));
    } else if (type == 'request_cancel') {
      _permits.remove(message['requestId'])?.cancel();
      message['waitingForSlot'] = _permits.isNotEmpty;
      _releases.remove(message['requestId'])?.call();
    } else if (type == 'request_release') {
      _releases.remove(message['requestId'])?.call();
    }
    if (!_events.hasListener &&
        {'extension_ui', 'extension_error'}.contains(type)) {
      if (_extensionEvents.length == 64) {
        _extensionEvents.removeAt(0);
      }
      _extensionEvents.add(message);
    } else {
      _events.add(message);
    }
  }

  Future<void> _acquirePermit(String id, NaiAgentCancellation token) async {
    var started = false;
    try {
      final release = await ModelRequestGates.shared
          .forProvider(_providerId)
          .acquire(
            limit: _requestLimit,
            cancellation: token.whenCancelled,
            isCancelled: () => token.isCancelled,
          );
      if (_closed || token.isCancelled) {
        release();
        return;
      }
      _releases[id] = release;
      String? accessToken;
      if (_requestAccessToken case final request?) {
        try {
          accessToken = await request();
        } catch (_) {
          _releases.remove(id)?.call();
          if (!_closed && !token.isCancelled) {
            _send({
              'type': 'permit_result',
              'requestId': id,
              'error': 'chatgpt',
            });
          }
          return;
        }
        if (_closed || token.isCancelled) {
          _releases.remove(id)?.call();
          return;
        }
      }
      _send({
        'type': 'permit_result',
        'requestId': id,
        if (accessToken != null) 'accessToken': accessToken,
      });
      started = true;
    } on ModelRequestCancelled {
      if (!_closed) {
        _send({'type': 'permit_result', 'requestId': id, 'error': true});
      }
    } finally {
      if (_permits.remove(id) != null && !_closed) {
        _events.add({
          'type': started ? 'request_started' : 'request_wait_ended',
          'requestId': id,
          'waitingForSlot': _permits.isNotEmpty,
        });
      }
    }
  }

  Future<void> _execute(
    String id,
    Map<String, dynamic> message,
    NaiAgentCancellation token,
  ) async {
    Map<String, dynamic> reply;
    try {
      final result = await executeTool(
        message['name'] as String,
        (message['params'] as Map).cast<String, dynamic>(),
        token,
      );
      token.check();
      reply = {'result': result};
    } on NaiAgentToolError catch (error) {
      reply = {'error': studioError(error)};
    } catch (_) {
      reply = {
        'error': studioError(
          const NaiAgentToolError(
            'studio_tool_failed',
            'Studio tool failed; no raw diagnostics were sent',
          ),
        ),
      };
    } finally {
      _tools.remove(id);
    }
    if (!_closed && !token.isCancelled) {
      _send({'type': 'tool_result', 'toolCallId': id, ...reply});
    }
  }

  void _lost() {
    if (_closed) return;
    _closed = true;
    for (final token in _tools.values) {
      token.cancel();
    }
    _tools.clear();
    for (final token in _permits.values) {
      token.cancel();
    }
    _permits.clear();
    for (final release in _releases.values) {
      release();
    }
    _releases.clear();
    for (final completion in _requests.values) {
      completion.completeError(
        const NaiAgentToolError('host_closed', 'Pi host closed'),
      );
    }
    _requests.clear();
    if (!_closing) {
      _events.add({
        'type': 'closed',
        'workspaceId': workspaceId,
        'sessionId': _sessionId,
      });
    }
    _process.kill(); // Only this client's owned child.
  }

  Future<void> close() async {
    if (_closing) return;
    _closing = true;
    for (final token in _tools.values) {
      token.cancel();
    }
    for (final token in _permits.values) {
      token.cancel();
    }
    if (!_closed && _sessionId != null) {
      try {
        await _request({
          'type': 'shutdown',
        }).timeout(const Duration(seconds: 5));
      } catch (_) {
        _process.kill();
      }
    } else {
      _process.kill();
    }
    try {
      await _process.exitCode.timeout(const Duration(seconds: 5));
    } catch (_) {
      _process.kill();
    }
    _lost();
    await _stdout.cancel();
    await _stderr.cancel();
    await _events.close();
  }
}

Map<String, dynamic> _decodeHostJsonLine(String line) =>
    (jsonDecode(line) as Map).cast<String, dynamic>();

Future<Map<String, dynamic>> _decodeHostJsonLineInBackground(String line) =>
    Isolate.run(() => _decodeHostJsonLine(line));
