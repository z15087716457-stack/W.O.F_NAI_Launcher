import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../utils/app_logger.dart';
import 'rag_process.dart';

class RagException implements Exception {
  const RagException(this.code);
  final String code;
  @override
  String toString() => 'RAG: $code';
}

class RagCancellation {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];
  bool get isCancelled => _cancelled;
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final action in List.of(_listeners)) {
      action();
    }
    _listeners.clear();
  }

  void Function() listen(void Function() action) {
    if (_cancelled) {
      action();
      return () {};
    }
    _listeners.add(action);
    return () => _listeners.remove(action);
  }
}

/// Owns a local JSON worker. No shell interpretation or remote model calls.
class RagClient {
  RagClient(
    this._process, {
    Duration shutdownTimeout = const Duration(seconds: 60),
  }) : _shutdownTimeout = shutdownTimeout {
    _stdout = _process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          _receive,
          onError: (Object _) => _lost('stdout_error'),
          onDone: () => _lost('stdout_closed'),
        );
    _stderr = _process.stderr.listen((bytes) {
      final text =
          _stderrTail + utf8.decode(bytes, allowMalformed: true).toLowerCase();
      for (final pattern in const {
        'cuda out of memory': 'cuda_out_of_memory',
        'paging file is too small': 'system_memory_limit',
        'memoryerror': 'system_memory_limit',
      }.entries) {
        if (text.contains(pattern.key)) _diagnostic = pattern.value;
      }
      _stderrTail = text.substring(text.length > 1024 ? text.length - 1024 : 0);
    });
    unawaited(
      _process.exitCode.then((code) {
        if (!_closing || _unexpectedLoss) {
          AppLogger.w(
            'Worker exited: code=$code, diagnostic=$_diagnostic',
            'RAG',
          );
        }
        _lost('process_exit');
      }),
    );
    unawaited(_process.stdin.done.catchError((Object _) => _lost()));
  }
  final Process _process;
  final Duration _shutdownTimeout;
  StreamSubscription<String>? _stdout;
  StreamSubscription<List<int>>? _stderr;
  final _ready = Completer<void>();
  final _pending = <int, Completer<Map<String, dynamic>>>{};
  final _progress = <int, void Function(Map<String, dynamic>)>{};
  final _searchStarts = <int, void Function()>{};
  bool _reportsSearchStart = false;
  final _events = StreamController<Map<String, dynamic>>.broadcast();
  int _next = 0;
  bool _closed = false;
  bool _closing = false;
  bool _unexpectedLoss = false;
  String _stderrTail = '', _diagnostic = 'none';
  Future<void>? _closeFuture;
  bool get isClosed => _closed;
  Stream<Map<String, dynamic>> get events => _events.stream;

  static Future<RagClient> start({
    required String python,
    required Directory directory,
    Future<String> Function(String)? loadAsset,
    Duration shutdownTimeout = const Duration(seconds: 60),
  }) async {
    final loader = loadAsset ?? rootBundle.loadString;
    final files = <String, String>{};
    for (final name in [
      'worker.py',
      'engine.py',
      'tag_search.py',
      'tag_corpus.py',
      'tag_query.py',
      'danbooru_tags.csv',
      'pool.py',
      'models.py',
      'documents.py',
      'gallery.py',
    ]) {
      files[name] = await loader('tool/rag/$name');
    }
    final digest = sha256.convert(utf8.encode(jsonEncode(files))).toString();
    final scripts = Directory(p.join(directory.path, 'workers', digest));
    await scripts.create(recursive: true);
    for (final entry in files.entries) {
      final file = File(p.join(scripts.path, entry.key));
      if (!await file.exists() || await file.readAsString() != entry.value) {
        await file.writeAsString(entry.value, flush: true);
      }
    }
    final process = await startRagProcess(
      directory: directory,
      executable: python,
      arguments: ['-u', p.join(scripts.path, 'worker.py')],
      environment: {
        'PYTHONUTF8': '1',
        'PYTHONIOENCODING': 'utf-8',
        'HF_HUB_OFFLINE': '1',
        'TRANSFORMERS_OFFLINE': '1',
        'HF_HUB_DISABLE_TELEMETRY': '1',
      },
    );
    final client = RagClient(process, shutdownTimeout: shutdownTimeout);
    try {
      await client._ready.future.timeout(const Duration(seconds: 30));
    } catch (_) {
      await client.close();
      rethrow;
    }
    return client;
  }

  void _receive(String line) {
    if (_closed && !_closing) return;
    try {
      final message = (jsonDecode(line) as Map).cast<String, dynamic>();
      if (_closing) {
        if (message['event'] == 'shutdown' && message['phase'] == 'failed') {
          AppLogger.w('Worker checkpoint shutdown failed', 'RAG');
        }
        return;
      }
      if (message['event'] == 'ready') {
        if (!_ready.isCompleted) {
          if (message['protocol'] != 1) {
            _ready.completeError(const RagException('incompatible_runtime'));
          } else {
            _reportsSearchStart = message['search_start'] == true;
            _ready.complete();
          }
        }
      } else if (message['event'] == 'fatal') {
        _lost('executor_failed');
      } else if (message['event'] == 'search_start') {
        _searchStarts.remove(message['request_id'])?.call();
      } else if (message.containsKey('event')) {
        if (message['event'] == 'initialization') {
          _progress[message['request_id']]?.call(message);
        }
        _events.add(message);
      } else {
        final pending = _pending.remove(message['id']);
        if (pending == null) return;
        if (message['error'] case final Map error) {
          pending.completeError(
            RagException(error['code'] as String? ?? 'worker_error'),
          );
        } else {
          pending.complete((message['result'] as Map).cast<String, dynamic>());
        }
      }
    } catch (_) {
      _lost('protocol_error');
    }
  }

  Future<Map<String, dynamic>> request(
    String op, [
    Map<String, dynamic> params = const {},
    RagCancellation? cancellation,
    Duration timeout = const Duration(seconds: 60),
  ]) => _request(op, params, cancellation, timeout);

  /// Restoring a large local ANN is different from a short command. Only
  /// progress for this request renews its idle budget; the hard limit remains.
  Future<Map<String, dynamic>> configure(
    Map<String, dynamic> params, {
    RagCancellation? cancellation,
    Duration timeout = const Duration(minutes: 15),
    Duration idleTimeout = const Duration(minutes: 2),
    void Function(Map<String, dynamic>)? onProgress,
  }) => _request(
    'configure',
    params,
    cancellation,
    timeout,
    idleTimeout: idleTimeout,
    onProgress: onProgress,
    timeoutCode: 'initialization_timeout',
  );

  Future<Map<String, dynamic>> _request(
    String op,
    Map<String, dynamic> params,
    RagCancellation? cancellation,
    Duration timeout, {
    Duration? idleTimeout,
    void Function(Map<String, dynamic>)? onProgress,
    String timeoutCode = 'timeout',
  }) async {
    if (_closed) throw const RagException('worker_closed');
    if (cancellation?.isCancelled ?? false) {
      throw const RagException('cancelled');
    }
    final id = ++_next;
    final completion = Completer<Map<String, dynamic>>();
    _pending[id] = completion;
    final elapsed = Stopwatch()..start();
    void expire(String limit, String code) {
      if (!_pending.containsKey(id)) return;
      AppLogger.w(
        'Request timed out: operation=$op, limit=$limit, elapsedMs=${elapsed.elapsedMilliseconds}',
        'RAG',
      );
      _send({'op': 'cancel', 'target': id});
      _pending.remove(id)?.completeError(RagException(code));
    }

    final queued =
        _reportsSearchStart &&
        const {
          'search',
          'text_search',
          'gallery_search',
          'rp_recall',
        }.contains(op);
    var deadline = queued
        ? Timer(
            const Duration(minutes: 3),
            () => expire('queue', 'resource_busy'),
          )
        : Timer(timeout, () => expire('deadline', timeoutCode));
    if (queued) {
      _searchStarts[id] = () {
        if (!_pending.containsKey(id)) return;
        AppLogger.d(
          'Search dispatched: operation=$op, queueMs=${elapsed.elapsedMilliseconds}',
          'RAG',
        );
        elapsed.reset();
        deadline.cancel();
        deadline = Timer(timeout, () => expire('execution', timeoutCode));
      };
    }
    Timer? idle;
    if (idleTimeout != null) {
      (String, int, int)? lastProgress;
      idle = Timer(idleTimeout, () => expire('idle', timeoutCode));
      _progress[id] = (event) {
        if (!_pending.containsKey(id)) return;
        final phase = event['phase'];
        final processed = event['processed'];
        final total = event['total'];
        if (phase is! String ||
            !const {
              'opening',
              'loading',
              'restoring',
              'saving',
              'sources',
            }.contains(phase) ||
            processed is! int ||
            total is! int ||
            processed < 0 ||
            total < processed) {
          return;
        }
        final progress = (phase, processed, total);
        if (progress == lastProgress) return;
        lastProgress = progress;
        idle?.cancel();
        idle = Timer(idleTimeout, () => expire('idle', timeoutCode));
        onProgress?.call(event);
      };
    }
    _send({'id': id, 'op': op, 'params': params});
    final unlisten = cancellation?.listen(() {
      _send({'op': 'cancel', 'target': id});
      _pending.remove(id)?.completeError(const RagException('cancelled'));
    });
    try {
      return await completion.future;
    } finally {
      deadline.cancel();
      idle?.cancel();
      elapsed.stop();
      _progress.remove(id);
      _searchStarts.remove(id);
      unlisten?.call();
    }
  }

  void _send(Map<String, dynamic> value) {
    if (!_closed) {
      try {
        _process.stdin.writeln(jsonEncode(value));
      } catch (_) {
        _lost();
      }
    }
  }

  void _lost([String reason = 'transport_closed']) {
    if (_closed) return;
    _unexpectedLoss = !_closing;
    if (_unexpectedLoss) {
      AppLogger.w(
        'Worker disconnected: reason=$reason, pending=${_pending.length}, diagnostic=$_diagnostic',
        'RAG',
      );
    }
    _closed = true;
    if (!_ready.isCompleted) {
      _ready.completeError(const RagException('runtime_missing'));
    }
    for (final pending in _pending.values) {
      pending.completeError(const RagException('worker_closed'));
    }
    _pending.clear();
    _events.add({'event': 'lost'});
    if (!_closing) unawaited(close());
  }

  Future<void> close() {
    if (_closeFuture case final pending?) return pending;
    _closing = true;
    return _closeFuture = _close();
  }

  Future<void> _close() async {
    final graceful = !_closed;
    if (graceful) {
      _send({'op': 'shutdown'});
    }
    _lost();
    try {
      await _process.stdin.close();
    } catch (_) {}
    try {
      // Keep both output pipes drained until the worker finishes its final
      // checkpoint. Cancelling subscriptions early can block/fail that writer.
      await _process.exitCode.timeout(
        graceful ? _shutdownTimeout : const Duration(seconds: 3),
      );
    } catch (_) {
      AppLogger.w(
        'Worker shutdown deadline reached; terminating owned Job',
        'RAG',
      );
      _process.kill();
      try {
        await _process.exitCode.timeout(const Duration(seconds: 3));
      } catch (_) {}
    } finally {
      await _stdout?.cancel();
      await _stderr?.cancel();
      await _events.close();
    }
  }
}
