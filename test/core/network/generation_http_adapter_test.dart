import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/network/generation_http_adapter.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_enhancement_api_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_generation_api_service.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';

void main() {
  final loopback = InternetAddress.loopbackIPv4;
  const limit = Duration(seconds: 4);

  Dio client({
    String? proxy,
    SecurityContext? context,
    Duration first = const Duration(milliseconds: 350),
    Duration delay = const Duration(milliseconds: 20),
  }) {
    final dio = Dio(BaseOptions(connectTimeout: limit, receiveTimeout: limit))
      ..httpClientAdapter = GenerationHttpAdapter(
        proxy,
        context: context,
        firstAttemptLimit: first,
        retryDelay: delay,
      );
    addTearDown(() => dio.close(force: true));
    return dio;
  }

  Future<ServerSocket> listen(void Function(Socket) callback) async {
    final server = await ServerSocket.bind(loopback, 0);
    final sockets = <Socket>[];
    server.listen((socket) {
      sockets.add(socket);
      callback(socket);
    });
    addTearDown(() async {
      for (final socket in sockets) {
        socket.destroy();
      }
      await server.close();
    });
    return server;
  }

  test('two TLS EOFs consume the entire service retry budget', () async {
    var attempts = 0;
    final server = await listen((socket) {
      attempts++;
      socket.listen((_) => socket.destroy());
    });
    final dio = client();
    final url = 'https://127.0.0.1:${server.port}';
    final endpoints = NaiApiEndpointService()
      ..setCurrent(NaiApiEndpointConfig(mainBaseUrl: url, imageBaseUrl: url));
    final service = NAIImageGenerationApiService(
      dio,
      NAIImageEnhancementApiService(dio, endpoints),
      endpoints,
    );
    final result = await service
        .generateImageStream(const ImageParams(prompt: 'local fixture'))
        .last
        .timeout(limit);
    expect(result.failure?.canRetry, isTrue);
    expect(attempts, 2);
  });

  test('cancelling in the backoff window prevents a second dial', () async {
    var attempts = 0;
    final disconnected = Completer<void>();
    final server = await listen((socket) {
      attempts++;
      socket.listen((_) {
        socket.destroy();
        if (!disconnected.isCompleted) disconnected.complete();
      });
    });
    final token = CancelToken();
    final pending = client(delay: const Duration(milliseconds: 300)).post(
      'https://127.0.0.1:${server.port}',
      data: 'never',
      cancelToken: token,
    );
    final stopped = expectLater(
      pending,
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'kind',
          DioExceptionType.cancel,
        ),
      ),
    );
    await disconnected.future.timeout(limit);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    token.cancel();
    await stopped;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(attempts, 1);
  });

  test(
    'cancelling while TLS stalls closes the wire and leaves a parallel request alone',
    () async {
      final hello = Completer<void>(), closed = Completer<void>();
      var connections = 0;
      final blocked = await listen((socket) {
        connections++;
        socket.listen(
          (data) {
            if (!hello.isCompleted) hello.complete();
          },
          onDone: () {
            if (!closed.isCompleted) closed.complete();
          },
        );
      });
      final server = await HttpServer.bind(loopback, 0);
      addTearDown(() => server.close(force: true));
      final dio = client(first: limit);
      final cancel = CancelToken();
      final result = expectLater(
        dio.post(
          'https://127.0.0.1:${blocked.port}',
          data: 'blocked',
          cancelToken: cancel,
        ),
        throwsA(
          isA<DioException>().having(
            (e) => e.type,
            'kind',
            DioExceptionType.cancel,
          ),
        ),
      );
      await hello.future.timeout(limit);
      final parallel = dio.post<String>(
        'http://127.0.0.1:${server.port}',
        data: 'parallel',
      );
      final request = await server.first.timeout(limit);
      await request.drain<void>();
      cancel.cancel();
      await result;
      await closed.future.timeout(const Duration(seconds: 1));
      request.response.write('ok');
      await request.response.close();
      expect((await parallel).data, 'ok');
      expect(connections, 1);
    },
  );

  test(
    'never resubmits after a server accepts the body then disconnects',
    () async {
      var submissions = 0;
      final server = await HttpServer.bind(loopback, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        await request.drain<void>();
        submissions++;
        (await request.response.detachSocket(writeHeaders: false)).destroy();
      });
      await expectLater(
        client().post('http://127.0.0.1:${server.port}', data: 'once'),
        throwsA(isA<DioException>()),
      );
      expect(submissions, 1);
    },
  );

  test(
    'proxy rejection is terminal and never exposes the POST or authorization header',
    () async {
      final requests = <String>[];
      final proxy = await listen((socket) {
        socket.listen((data) {
          requests.add(ascii.decode(data));
          socket.write('HTTP/1.1 407 Proxy Authentication Required\r\n\r\n');
        });
      });
      await expectLater(
        client(proxy: '127.0.0.1:${proxy.port}').post(
          'https://assets.invalid/image',
          options: Options(headers: {'Authorization': 'Bearer dummy'}),
          data: 'sensitive',
        ),
        throwsA(
          isA<DioException>().having(
            (e) => e.error,
            'proxy',
            isA<HttpException>(),
          ),
        ),
      );
      expect(
        requests.single,
        'CONNECT assets.invalid:443 HTTP/1.1\r\nHost: assets.invalid:443\r\n\r\n',
      );
    },
  );

  group('local HTTPS', () {
    late SecurityContext serverContext, clientContext;

    setUpAll(() async {
      // Ephemeral loopback identity. No production trust settings or key files.
      final dir = await Directory.systemTemp.createTemp('studio-test-tls-');
      try {
        final result = await Process.run('openssl', [
          'req',
          '-x509',
          '-newkey',
          'rsa:2048',
          '-nodes',
          '-days',
          '1',
          '-keyout',
          'key.pem',
          '-out',
          'cert.pem',
          '-subj',
          '/CN=localhost',
          '-addext',
          'subjectAltName=IP:127.0.0.1,DNS:localhost',
        ], workingDirectory: dir.path);
        if (result.exitCode != 0) {
          throw StateError('Fixture certificate failed: ${result.stderr}');
        }
        final cert = File('${dir.path}/cert.pem').readAsBytesSync();
        serverContext = SecurityContext()
          ..useCertificateChainBytes(cert)
          ..usePrivateKey('${dir.path}/key.pem');
        clientContext = SecurityContext()..setTrustedCertificatesBytes(cert);
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('a failed certificate is terminal', () async {
      var connections = 0;
      final server = await listen((socket) async {
        connections++;
        try {
          (await SecureSocket.secureServer(socket, serverContext)).destroy();
        } on HandshakeException {
          socket.destroy();
        }
      });
      await expectLater(
        client(
          first: limit,
        ).post('https://127.0.0.1:${server.port}', data: 'never'),
        throwsA(
          isA<DioException>().having(
            (e) => e.error,
            'certificate',
            isA<HandshakeException>(),
          ),
        ),
      );
      expect(connections, 1);
    });

    test('HTTPS cancellation after upload closes the live request', () async {
      final received = Completer<void>(), closed = Completer<void>();
      var attempts = 0;
      final server = await listen((socket) async {
        attempts++;
        final tls = await SecureSocket.secureServer(socket, serverContext);
        tls.listen((_) {
          if (!received.isCompleted) received.complete();
        }, onDone: () => closed.complete());
      });
      final token = CancelToken();
      final dio = client(context: clientContext);
      final result = expectLater(
        dio.post(
          'https://127.0.0.1:${server.port}',
          data: 'once',
          cancelToken: token,
        ),
        throwsA(
          isA<DioException>().having(
            (e) => e.type,
            'kind',
            DioExceptionType.cancel,
          ),
        ),
      );
      await received.future.timeout(limit);
      token.cancel();
      await result;
      await closed.future.timeout(limit);
      expect(attempts, 1);
    });

    test('a partial HTTPS response fails without submitting again', () async {
      var attempts = 0;
      final server = await listen((socket) async {
        attempts++;
        final tls = await SecureSocket.secureServer(socket, serverContext);
        var sent = false;
        tls.listen((_) async {
          if (sent) return;
          sent = true;
          tls.write('HTTP/1.1 200 OK\r\nContent-Length: 256\r\n\r\npartial');
          await tls.flush();
          await tls.close();
        });
      });
      final dio = client(context: clientContext);
      final res = await dio.post<ResponseBody>(
        'https://127.0.0.1:${server.port}',
        data: 'once',
        options: Options(responseType: ResponseType.stream),
      );
      await expectLater(
        res.data!.stream.drain<void>().timeout(limit),
        throwsA(isNot(isA<TimeoutException>())),
      );
      expect(attempts, 1);
    });

    for (final mode in ['stall', 'eof', 'proxy']) {
      test(
        '$mode recovers with one streamed multipart upload and reuses TLS',
        () async {
          final server = await HttpServer.bindSecure(
            loopback,
            0,
            serverContext,
          );
          addTearDown(() => server.close(force: true));
          var connections = 0;
          final firstClosed = Completer<void>();
          final relay = await listen((socket) async {
            connections++;
            if (connections == 1) {
              socket.listen(
                (_) {
                  if (mode == 'eof') socket.close();
                },
                onError: (Object _) {},
                onDone: () => firstClosed.complete(),
              );
              return;
            }
            final target = await Socket.connect(loopback, server.port);
            addTearDown(target.destroy);
            var proxy = mode == 'proxy';
            socket.listen((data) {
              if (proxy) {
                expect(
                  ascii.decode(data),
                  startsWith('CONNECT 127.0.0.1:443 '),
                );
                socket.write('HTTP/1.1 200 OK\r\n\r\n');
                proxy = false;
              } else {
                target.add(data);
              }
            }, onDone: target.destroy);
            target.listen(socket.add, onDone: socket.destroy);
          });
          final bodies = <List<int>>[];
          final payload = Uint8List.fromList(
            List.generate(512 * 1024, (i) => i % 251),
          );
          server.listen((request) async {
            bodies.add(
              await request.fold(
                <int>[],
                (bytes, chunk) => bytes..addAll(chunk),
              ),
            );
            request.response.add(payload);
            await request.response.close();
          });
          final address = '127.0.0.1:${relay.port}';
          final dio = client(
            proxy: mode == 'proxy' ? address : null,
            context: clientContext,
          );
          final url = mode == 'proxy'
              ? 'https://127.0.0.1/'
              : 'https://$address/';
          final data = FormData.fromMap({
            'image': MultipartFile.fromBytes(payload, filename: 'fixture.png'),
          });
          final expected = await data.clone().readAsBytes();
          final response = await dio.post<ResponseBody>(
            url,
            data: data,
            options: Options(responseType: ResponseType.stream),
          );
          final bytes = await response.data!.stream.fold(
            <int>[],
            (all, chunk) => all..addAll(chunk),
          );
          expect(bytes, orderedEquals(payload));
          expect(bodies.single, orderedEquals(expected));
          await firstClosed.future.timeout(limit);
          final second = await dio.post<List<int>>(
            url,
            data: 'next',
            options: Options(responseType: ResponseType.bytes),
          );
          expect(second.data, orderedEquals(payload));
          expect(bodies.length, 2);
          expect(connections, 2);
        },
      );
    }
  });
}
