import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/rag/rag_platform.dart';
import 'package:nai_launcher/core/rag/rag_runtime.dart';
import 'package:nai_launcher/core/rag/rag_runtime_probe.dart';

class _LoopbackHttpOverrides extends HttpOverrides {}

class _ExitedProcess implements Process {
  _ExitedProcess(this.code);

  final int code;

  @override
  Future<int> get exitCode async => code;
  @override
  Stream<List<int>> get stdout => const Stream.empty();
  @override
  Stream<List<int>> get stderr => const Stream.empty();
  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MissingRuntime extends RagRuntimeProbe {
  @override
  Future<RagRuntimeInfo> inspect(Directory root, String preferred) async =>
      const RagRuntimeInfo(python: '', ready: false);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final cuda in [false, true]) {
    test(
      'PyTorch fallback pins the same Windows wheels and uses the proxy ($cuda)',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'rag-runtime-route-',
        );
        addTearDown(() => root.delete(recursive: true));
        final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => proxy.close(force: true));
        final archive = ZipEncoder().encode(
          Archive()..addFile(ArchiveFile('uv.exe', 1, [0])),
        )!;
        var archiveRequests = 0;
        proxy.listen((request) async {
          archiveRequests++;
          expect(request.uri.host, 'uv-fixture.invalid');
          request.response.add(archive);
          await request.response.close();
        });
        final commands = <List<String>>[];
        final environments = <Map<String, String>>[];
        final phases = <String>[];
        final installer = RagRuntimeInstaller(
          root,
          platform: RagPlatform.windows,
          proxyAddress: '127.0.0.1:${proxy.port}',
          probe: _MissingRuntime(),
          uv: RagUvRelease(
            url: 'http://uv-fixture.invalid/uv.zip',
            sha256: sha256.convert(archive).toString(),
            entry: 'uv.exe',
            file: 'uv.exe',
          ),
          start: (_, arguments, {environment}) async {
            commands.add(arguments);
            environments.add(environment!);
            final official = arguments.any(
              (arg) => arg.contains('download.pytorch.org'),
            );
            return _ExitedProcess(official ? 1 : 0);
          },
        );
        addTearDown(installer.dispose);
        await HttpOverrides.runWithHttpOverrides(
          () => installer.install(cuda: cuda, onPhase: phases.add),
          _LoopbackHttpOverrides(),
        );
        final variant = cuda ? 'cu128' : 'cpu';
        expect(archiveRequests, 1);
        expect(phases, [
          'existing',
          'download',
          'create',
          cuda ? 'cuda' : 'packages',
          'mirror',
          'packages',
          'check',
        ]);
        expect(commands[1], contains('torch==2.10.0+$variant'));
        expect(commands[1], contains('torchvision==0.25.0+$variant'));
        final fallback = commands[2].where(
          (arg) => arg.startsWith(
            'https://mirrors.nju.edu.cn/pytorch/whl/$variant/',
          ),
        );
        expect(fallback, hasLength(2));
        expect(
          fallback,
          everyElement(
            matches(RegExp(r'cp312-cp312-win_amd64\.whl#sha256=[0-9a-f]{64}$')),
          ),
        );
        expect(commands[2], contains('https://pypi.org/simple'));
        expect(commands[3], contains('-r'));
        for (final env in environments.take(4)) {
          expect(env['HTTPS_PROXY'], 'http://127.0.0.1:${proxy.port}');
          expect(env['UV_HTTP_TIMEOUT'], '90');
          expect(env['UV_HTTP_RETRIES'], '2');
          expect(env['UV_CACHE_DIR'], startsWith(root.path));
        }
        expect(environments.last.containsKey('HTTPS_PROXY'), isFalse);
      },
    );
  }
}
