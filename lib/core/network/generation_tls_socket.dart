import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Adapts an established [RawSecureSocket] to HttpClient.connectionFactory.
///
/// SecureSocket.secure detaches the original Socket before its handshake
/// finishes. Keeping the RawSocket during that interval lets cancellation
/// close the actual TCP connection. After handoff, HttpClient owns it, including
/// pooling, HTTP framing, redirects and request.abort().
final class GenerationTlsSocket extends Stream<Uint8List>
    implements SecureSocket {
  GenerationTlsSocket(this._tls) {
    _input = StreamController<Uint8List>(
      sync: true,
      onListen: _resume,
      onResume: _resume,
      onPause: () => _tls.readEventsEnabled = false,
      onCancel: destroy,
    );
    _output = _SocketWriter(_tls);
    _sink = IOSink(_output);
    _tls
      ..readEventsEnabled = false
      ..writeEventsEnabled = false
      ..listen(_event, onError: _fail, onDone: destroy);
  }

  final RawSecureSocket _tls;
  late final StreamController<Uint8List> _input;
  late final _SocketWriter _output;
  late final IOSink _sink;
  bool _destroyed = false;

  void _resume() {
    if (!_destroyed) _tls.readEventsEnabled = true;
  }

  void _event(RawSocketEvent event) {
    if (_destroyed) return;
    if (event == RawSocketEvent.write) {
      _output.wake();
    } else if (event == RawSocketEvent.read) {
      try {
        final data = _tls.read();
        if (data != null) _input.add(data);
      } catch (error, stack) {
        _fail(error, stack);
      }
    } else if (event == RawSocketEvent.readClosed ||
        event == RawSocketEvent.closed) {
      destroy();
    }
  }

  void _fail(Object error, StackTrace stack) {
    if (!_destroyed) _input.addError(error, stack);
    destroy();
  }

  @override
  void destroy() {
    if (_destroyed) return;
    _destroyed = true;
    _output.stop();
    unawaited(_tls.close());
    unawaited(_input.close());
  }

  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _input.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  X509Certificate? get peerCertificate => _tls.peerCertificate;
  @override
  String? get selectedProtocol => _tls.selectedProtocol;
  @override
  InternetAddress get address => _tls.address;
  @override
  InternetAddress get remoteAddress => _tls.remoteAddress;
  @override
  int get port => _tls.port;
  @override
  int get remotePort => _tls.remotePort;
  @override
  bool setOption(SocketOption option, bool enabled) =>
      _tls.setOption(option, enabled);
  @override
  Uint8List getRawOption(RawSocketOption option) => _tls.getRawOption(option);
  @override
  void setRawOption(RawSocketOption option) => _tls.setRawOption(option);
  @override
  Encoding get encoding => _sink.encoding;
  @override
  set encoding(Encoding value) => _sink.encoding = value;
  @override
  void add(List<int> data) => _sink.add(data);
  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _sink.addError(error, stackTrace);
  @override
  Future<void> addStream(Stream<List<int>> stream) async =>
      _sink.addStream(stream);
  @override
  void write(Object? object) => _sink.write(object);
  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      _sink.writeAll(objects, separator);
  @override
  void writeCharCode(int charCode) => _sink.writeCharCode(charCode);
  @override
  void writeln([Object? object = '']) => _sink.writeln(object);
  @override
  Future<void> flush() async => _sink.flush();
  @override
  Future<void> close() async => _sink.close();
  @override
  Future<void> get done async => _sink.done;
  @override
  void renegotiate({
    bool useSessionCache = true,
    bool requestClientCertificate = false,
    bool requireClientCertificate = false,
  }) {} // No-op in dart:io.
}

/// Keep only the current chunk while TLS applies backpressure to large uploads.
final class _SocketWriter implements StreamConsumer<List<int>> {
  _SocketWriter(this.socket);
  final RawSecureSocket socket;
  Completer<void>? _writable;
  bool _stopped = false;

  void wake() {
    _writable?.complete();
    _writable = null;
  }

  void stop() {
    _stopped = true;
    wake();
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final chunk in stream) {
      var offset = 0;
      while (offset < chunk.length) {
        if (_stopped) throw const SocketException.closed();
        offset += socket.write(chunk, offset);
        if (offset == chunk.length) break;
        final pending = _writable = Completer<void>();
        socket.writeEventsEnabled = true;
        await pending.future;
      }
    }
  }

  @override
  Future<void> close() async {
    if (!_stopped) socket.shutdown(SocketDirection.send);
  }
}
