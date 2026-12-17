import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import '../constants/api_constants.dart';
import '../utils/app_logger.dart';
import 'generation_tls_socket.dart';
import 'proxy_service.dart';

/// Recover only while HttpClient is asking for a new connection. Dio still
/// serializes and uploads the body once, even for multipart or streamed POSTs.
class GenerationHttpAdapter extends IOHttpClientAdapter {
  GenerationHttpAdapter(
    String? proxyAddress, {
    SecurityContext? context,
    this.firstAttemptLimit = const Duration(seconds: 6),
    this.retryDelay = const Duration(milliseconds: 400),
  }) : super(
         createHttpClient: () => HttpClient(context: context)
           ..idleTimeout = const Duration(seconds: 45)
           ..findProxy = ((uri) => uri.isScheme('https')
               ? 'DIRECT' // The factory owns CONNECT and TLS as one cancellable dial.
               : ProxyService.getProxyString(proxyAddress))
           ..connectionFactory = (uri, proxyHost, proxyPort) async {
             final connection = Zone.current[_key] as _Connection;
             return ConnectionTask.fromSocket(
               connection.open(
                 uri,
                 proxyAddress,
                 proxyHost,
                 proxyPort,
                 context,
               ),
               connection.cancel,
             );
           },
       );

  static final _key = Object();
  final Duration firstAttemptLimit;
  final Duration retryDelay;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final connection = _Connection(
      options.connectTimeout ?? ApiConstants.connectTimeout,
      firstAttemptLimit,
      retryDelay,
    );
    cancelFuture?.then((_) => connection.cancel());
    final body = requestStream?.map((chunk) {
      connection.uploadStarted = true;
      return chunk;
    });
    try {
      // A shared HttpClient may be opening several sockets concurrently.
      // Associate cancellation with this fetch only, never the whole pool.
      final response = await runZoned(
        () => super.fetch(options, body, cancelFuture),
        zoneValues: {_key: connection},
      );
      connection.report('http-${response.statusCode}');
      return response;
    } catch (error) {
      connection.report(
        connection.cancelled
            ? 'cancelled'
            : error is DioException
            ? error.type.name
            : error.runtimeType.toString(),
      );
      rethrow;
    } finally {
      connection.cancel();
    }
  }
}

class _Connection {
  _Connection(this.timeout, this.firstAttemptLimit, this.retryDelay);
  static int _sequence = 0;
  final int id = ++_sequence;
  final Duration timeout;
  final Duration firstAttemptLimit;
  final Duration retryDelay;
  final _watch = Stopwatch()..start();
  final _cancelled = Completer<void>();
  bool get cancelled => _cancelled.isCompleted;
  bool uploadStarted = false;
  _Dial? _active;
  int _attempts = 0;
  String _phase = 'pool';

  void cancel() {
    if (_cancelled.isCompleted) return;
    _cancelled.complete();
    _active?.abort();
  }

  void report(String result) {
    final text =
        'image #$id phase=$_phase dials=$_attempts upload=$uploadStarted '
        'elapsedMs=${_watch.elapsedMilliseconds} result=$result';
    if (_attempts > 1 || !result.startsWith('http-')) {
      AppLogger.w(text, 'NETWORK');
    } else {
      AppLogger.d(text, 'NETWORK');
    }
  }

  Future<Socket> open(
    Uri uri,
    String? proxy,
    String? proxyHost,
    int? proxyPort,
    SecurityContext? context,
  ) async {
    // Bound the entire sequence including backoff by Dio's connect budget.
    // HttpClient may request another socket for redirects. Never extend those.
    final budget = timeout > Duration.zero
        ? timeout
        : ApiConstants.connectTimeout;
    final allowRetry = _attempts == 0 && !uploadStarted;
    while (true) {
      if (_cancelled.isCompleted) throw const SocketException.closed();
      final remaining = budget - _watch.elapsed;
      if (remaining <= Duration.zero) {
        throw const SocketException('Connection timed out');
      }
      final first = allowRetry && _attempts == 0;
      final half = remaining ~/ 2;
      final limit = first
          ? (firstAttemptLimit < half ? firstAttemptLimit : half)
          : remaining;
      final dial = _active = _Dial();
      _attempts++;
      try {
        final socket = await Future.any<Socket>([
          dial.connect(uri, proxy, proxyHost, proxyPort, context),
          _cancelled.future.then<Socket>(
            (_) => throw const SocketException.closed(),
          ),
        ]).timeout(limit);
        if (_cancelled.isCompleted) {
          socket.destroy();
          throw const SocketException.closed();
        }
        _phase = 'connected';
        return socket;
      } catch (error) {
        _phase = dial.phase;
        dial.abort();
        if (_cancelled.isCompleted) throw const SocketException.closed();
        if (!first ||
            !_transient(error) ||
            _watch.elapsed + retryDelay >= budget) {
          if (error is TimeoutException) {
            throw const SocketException('Connection timed out');
          }
          // A repeated EOF can still be retried manually. Preserve the
          // distinct HandshakeException for validation failures.
          if (error is HandshakeException && _transient(error)) {
            throw const SocketException('TLS connection closed before upload');
          }
          rethrow;
        }
        report('reconnect-${error.runtimeType}');
      } finally {
        _active = null;
      }
      await Future.any<void>([
        Future<void>.delayed(retryDelay),
        _cancelled.future,
      ]);
    }
  }

  static bool _transient(Object error) {
    if (error is TimeoutException) return true;
    if (error is HandshakeException) {
      return error.message == 'Connection terminated during handshake';
    }
    if (error is! SocketException) return false;
    // TCP reset, aborted, timeout, temporary DNS failure on Windows/macOS/Linux.
    return const {
          10054,
          10053,
          10060,
          11002,
          54,
          53,
          60,
          104,
          103,
          110,
        }.contains(error.osError?.errorCode) ||
        error.message.toLowerCase().contains('timed out');
  }
}

class _Dial {
  String phase = 'tcp';
  bool _aborted = false;
  void Function()? _stop;

  void abort() {
    if (_aborted) return;
    _aborted = true;
    _stop?.call();
  }

  void _own(void Function() stop) {
    _stop = stop;
    if (_aborted) {
      stop();
      throw const SocketException.closed();
    }
  }

  // Even a cancelled startConnect task must have its socket future observed.
  Future<T> _waitForTcp<T>(ConnectionTask<T> task) {
    _stop = task.cancel;
    if (_aborted) task.cancel();
    return task.socket;
  }

  Future<Socket> connect(
    Uri uri,
    String? proxyAddress,
    String? proxyHost,
    int? proxyPort,
    SecurityContext? context,
  ) async {
    if (!uri.isScheme('https')) {
      final task = await Socket.startConnect(
        proxyHost ?? uri.host,
        proxyPort ?? uri.port,
      );
      final socket = await _waitForTcp(task);
      _own(socket.destroy);
      return socket;
    }
    Uri? proxy;
    if (proxyAddress != null && proxyAddress.isNotEmpty) {
      proxy = Uri.tryParse('http://$proxyAddress');
      if (proxy == null ||
          proxy.host.isEmpty ||
          proxy.port < 1 ||
          proxy.port > 65535 ||
          proxy.path.isNotEmpty ||
          proxy.hasQuery ||
          proxy.hasFragment) {
        throw const HttpException('Invalid HTTP proxy');
      }
    }
    final task = await RawSocket.startConnect(
      proxy?.host ?? uri.host,
      proxy?.port ?? uri.port,
    );
    final raw = await _waitForTcp(task);
    _own(() => unawaited(raw.close()));
    raw.setOption(SocketOption.tcpNoDelay, true);
    StreamSubscription<RawSocketEvent>? subscription;
    if (proxy != null) {
      phase = 'proxy';
      subscription = await _tunnel(raw, uri, proxy);
    }
    phase = 'tls';
    final secure = await RawSecureSocket.secure(
      raw,
      host: uri.host,
      context: context,
      subscription: subscription,
    );
    final socket = GenerationTlsSocket(secure);
    _own(socket.destroy);
    return socket;
  }

  // Establish only a tunnel. No application headers or body reach the proxy.
  // Preserve the subscription when handing the same socket to the TLS engine.
  Future<StreamSubscription<RawSocketEvent>> _tunnel(
    RawSocket raw,
    Uri target,
    Uri proxy,
  ) async {
    final host = target.host.contains(':') ? '[${target.host}]' : target.host;
    final authority = '$host:${target.port}';
    final auth = proxy.userInfo.isEmpty
        ? ''
        : 'Proxy-Authorization: Basic ${base64Encode(utf8.encode(Uri.decodeComponent(proxy.userInfo)))}\r\n';
    final bytes = ascii.encode(
      'CONNECT $authority HTTP/1.1\r\nHost: $authority\r\n$auth\r\n',
    );
    final ready = Completer<void>();
    final response = <int>[];
    var offset = 0;
    void fail(Object error) {
      if (!ready.isCompleted) ready.completeError(error);
    }

    final subscription = raw.listen(
      (event) {
        if (ready.isCompleted) return;
        try {
          if (event == RawSocketEvent.write) {
            offset += raw.write(bytes, offset);
            raw.writeEventsEnabled = offset < bytes.length;
          } else if (event == RawSocketEvent.read) {
            response.addAll(raw.read() ?? const []);
            if (response.length > 16384) {
              throw const HttpException('Proxy headers too large');
            }
            final headers = latin1.decode(response);
            if (!headers.contains('\r\n\r\n')) return;
            final status = RegExp(
              r'^HTTP/1\.[01] (\d{3})\b',
            ).firstMatch(headers)?[1];
            if (status != '200') {
              throw HttpException('Proxy CONNECT failed ($status)');
            }
            ready.complete();
          } else {
            fail(const HttpException('Proxy closed during CONNECT'));
          }
        } catch (error) {
          fail(error);
        }
      },
      onError: fail,
      onDone: () => fail(const HttpException('Proxy closed during CONNECT')),
    );
    await ready.future;
    return subscription;
  }
}
