import 'package:nai_launcher/core/krita/krita_bridge_models.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/krita/bridge_draft_guard.dart';
import 'package:nai_launcher/core/krita/krita_bridge_server.dart';
import 'package:nai_launcher/core/krita/bridge_session.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/presentation/providers/krita/bridge_draft_snapshot.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_notifier.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_service.dart';
import '../../../tool/studio_bridge.dart' as cli;

class Peer {
  Peer(this.socket, this.events);
  final WebSocket socket;
  final StreamIterator<dynamic> events;
  static int next = 0;
  Future<Map<String, dynamic>> rpc(
    String type, {
    Map<String, dynamic> payload = const {},
    String? id,
  }) async {
    final key = id ?? 'test-${++next}';
    socket.add(jsonEncode({'type': type, 'id': key, 'payload': payload}));
    while (await events.moveNext().timeout(const Duration(seconds: 3))) {
      final value =
          jsonDecode(events.current as String) as Map<String, dynamic>;
      if (value['id'] == key && value['type'] != 'progress') return value;
    }
    throw StateError('Peer closed');
  }

  Future<void> close() async {
    await socket.close();
    await events.cancel();
  }
}

class Fixture {
  late Directory dir;
  late KritaBridgeNotifier notifier;
  ImageParams params = const ImageParams(prompt: 'original', steps: 28);
  final peers = <Peer>[];
  final backups = <String>[];
  bool uiBusy = false, alive = true;
  Completer<void>? backupGate;
  final image = Uint8List.fromList(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aJZkAAAAASUVORK5CYII=',
    ),
  );
  BridgeDraftSnapshot draft() => BridgeDraftSnapshot(
    fields: {
      'prompt': params.prompt,
      'steps': params.steps,
      'seed': params.seed,
      'characters': const [],
    },
  );
  Future<void> start() async {
    dir = await Directory.systemTemp.createTemp('agent-bridge-offline-');
    notifier = KritaBridgeNotifier(
      serverFactory: () => KritaBridgeServer(
        discoveryDirectory: dir,
        secretGenerator: () => 'isolated-secret',
      ),
      serviceFactory: (server) => KritaBridgeService(
        readBaseParams: () => params,
        acknowledgeDraft: server.acknowledgeDraft,
        send: server.send,
        isUiGenerating: () => uiBusy,
        isAgentRequest: () => server.currentClient?.isAgent ?? false,
        isRequestAlive: () =>
            alive &&
            server.session.clients.any((c) => c.id == server.currentClient?.id),
        readDraft: draft,
        readBilling: (p) => {
          'estimated_anlas': p.steps,
          'balance_anlas': 100,
          'samples': 1,
        },
        backupDraft: (d) async {
          final path = await backupBridgeDraft(dir, d);
          backups.add(path);
          await backupGate?.future;
          return path;
        },
        writeParams: (p) {
          params = params.copyWith(
            prompt: p['prompt'] as String? ?? params.prompt,
            steps: p['steps'] as int? ?? params.steps,
            seed: p['seed'] as int? ?? params.seed,
          );
          return p.keys.toList();
        },
      ),
    );
    await notifier.enable(persist: false);
  }

  Future<Peer> connect(String name, {bool krita = false}) async {
    final socket = await WebSocket.connect(
      'ws://127.0.0.1:${notifier.state.port}/krita',
    );
    final peer = Peer(socket, StreamIterator<dynamic>(socket));
    peers.add(peer);
    socket.add(
      jsonEncode({
        'type': 'ping',
        'version': 1,
        'secret': 'isolated-secret',
        'client': {'kind': krita ? 'krita' : 'agent', 'name': name},
      }),
    );
    expect(await peer.events.moveNext(), isTrue);
    expect(jsonDecode(peer.events.current as String)['type'], 'pong');
    return peer;
  }

  Future<void> close() async {
    if (backupGate?.isCompleted == false) backupGate!.complete();
    for (final peer in peers) {
      await peer.close();
    }
    await notifier.close();
    await dir.delete(recursive: true);
  }
}

Future<void> _statusInIsolate((String, SendPort) args) async {
  final code = await cli.studioBridgeMain(
    ['status', '--discovery', args.$1],
    output: (_) {},
    errorOutput: (_) {},
  );
  args.$2.send(code);
}

void main() {
  test('文档变化、模型采样器联动与非法角色保护', () {
    final old = BridgeDraftSnapshot(
      fields: {
        'prompt': 'same',
        'model': 'old',
        'sampler': 'a',
        'characters': [],
      },
      documents: {
        'prompt': {'text': 'block-a'},
      },
    );
    final edited = BridgeDraftSnapshot(
      fields: old.fields,
      documents: {
        'prompt': {'text': 'block-b'},
      },
    );
    expect(edited.matches({'prompt': 'new'}, old.fieldVersions), isFalse);
    final sampler = BridgeDraftSnapshot(
      fields: {...old.fields, 'sampler': 'b'},
      documents: old.documents,
    );
    expect(sampler.matches({'model': 'new'}, old.fieldVersions), isFalse);
    for (final characters in [
      [
        {'id': 'same', 'prompt': 'a'},
        {'id': 'same', 'prompt': 'b'},
      ],
      [
        {'prompt': 'a', 'x': double.nan, 'y': 0.5},
      ],
      [
        {'prompt': 'a', 'x': 1.1, 'y': 0.5},
      ],
      [
        {'prompt': 'a', 'name_is_custom': 'yes'},
      ],
    ]) {
      expect(
        () => validateBridgePatch({'characters': characters}),
        throwsFormatException,
      );
    }
    final overlaid = applyKritaParamsOverlay(const ImageParams(), {
      'characters': [
        {'prompt': 'enabled'},
        {'prompt': 'disabled', 'enabled': false},
      ],
    });
    expect(overlaid.characters.map((c) => c.prompt), ['enabled']);
  });
  late Fixture f;
  setUp(() async {
    f = Fixture();
    await f.start();
  });
  tearDown(() async => f.close());

  test(
    'a completed CLI status releases its isolate without a close timeout',
    () async {
      final result = ReceivePort();
      final exited = ReceivePort();
      final isolate = await Isolate.spawn(_statusInIsolate, (
        f.notifier.state.discoveryFilePath!,
        result.sendPort,
      ), onExit: exited.sendPort);
      addTearDown(() {
        isolate.kill();
        result.close();
        exited.close();
      });
      expect(await result.first, 0);
      await exited.first.timeout(const Duration(seconds: 3));
    },
  );

  test('Agent读写确认精确快照；正常断连保留完成，错误不确认', () async {
    final peer = await f.connect('Codex');
    final read = await peer.rpc('get_params');
    await Future<void>.delayed(Duration.zero);
    expect(
      f.notifier.state.session.latestAgentOutcome!.confirmedDraftVersion,
      f.draft().acknowledgementVersion,
    );
    await peer.rpc(
      'set_params',
      payload: {'steps': 29, '_expected': read['_draft']['field_versions']},
    );
    await Future<void>.delayed(Duration.zero);
    expect(f.params.steps, 29);
    expect(
      f.notifier.state.session.latestAgentOutcome!.confirmedDraftVersion,
      f.draft().acknowledgementVersion,
    );
    await peer.rpc(
      'set_params',
      payload: {'steps': 30, '_expected': read['_draft']['field_versions']},
    );
    await Future<void>.delayed(Duration.zero);
    final failed = f.notifier.state.session.latestAgentOutcome!;
    expect(failed.status, BridgeActivityStatus.failed);
    expect(failed.confirmedDraftVersion, isNull);
    await peer.close();
    await Future<void>.delayed(Duration.zero);
    expect(f.notifier.state.session.latestAgentOutcome, same(failed));
  });

  test(
    'Krita and multiple Agents coexist; equal IDs get private replies',
    () async {
      final k = await f.connect('Krita', krita: true);
      final a = await f.connect('Codex');
      final b = await f.connect('Other Agent');
      final results = await Future.wait([
        k.rpc('get_params', id: 'same'),
        a.rpc('get_params', id: 'same'),
        b.rpc('get_params', id: 'same'),
      ]);
      expect(results.every((r) => r['type'] == 'params'), isTrue);
      expect(results[0].containsKey('_draft'), isFalse);
      expect(results[1]['_draft'], isA<Map>());
      expect(f.notifier.state.session.clients, hasLength(3));
      expect(f.notifier.state.connectedClientLabel, 'Krita');
      await a.close();
      expect((await k.rpc('get_params'))['type'], 'params');
      expect(f.notifier.state.isBridgeGenerating, isFalse);
    },
  );
  test('image pushes never go to an Agent-only connection', () async {
    await f.connect('Codex');
    expect(f.notifier.sendImageToKrita(f.image, name: 'sample.png'), isFalse);
    expect(f.notifier.state.status, KritaBridgeStatus.listening);
  });
  test('guarded write creates a backup and touches only its patch', () async {
    final a = await f.connect('Codex');
    final before = await a.rpc('get_params');
    final result = await a.rpc(
      'set_params',
      payload: {
        'prompt': 'changed',
        '_expected': before['_draft']['field_versions'],
      },
    );
    expect(result['type'], 'params_set');
    expect(f.params.prompt, 'changed');
    expect(f.params.steps, 28);
    expect(f.backups, hasLength(1));
    final backup = jsonDecode(await File(f.backups.single).readAsString());
    expect(backup['fields']['prompt'], 'original');
    expect(result['backup_path'], f.backups.single);
  });
  test(
    'stale target is rejected, unrelated user edits are preserved',
    () async {
      final a = await f.connect('Codex');
      final before = await a.rpc('get_params');
      f.params = f.params.copyWith(steps: 40);
      final ok = await a.rpc(
        'set_params',
        payload: {
          'prompt': 'changed',
          '_expected': before['_draft']['field_versions'],
        },
      );
      expect(ok['type'], 'params_set');
      expect(f.params.steps, 40);
      final rejected = await a.rpc(
        'set_params',
        payload: {'steps': 32, '_expected': before['_draft']['field_versions']},
      );
      expect(rejected['code'], 'conflict');
      expect(f.params.steps, 40);
    },
  );
  test('edit during backup aborts the entire patch', () async {
    final a = await f.connect('Codex');
    final before = await a.rpc('get_params');
    f.backupGate = Completer<void>();
    final writing = a.rpc(
      'set_params',
      payload: {
        'prompt': 'old agent edit',
        'steps': 32,
        '_expected': before['_draft']['field_versions'],
      },
    );
    while (f.backups.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    f.params = f.params.copyWith(prompt: 'user typed now');
    f.backupGate!.complete();
    expect((await writing)['code'], 'conflict');
    expect(f.params.prompt, 'user typed now');
    expect(f.params.steps, 28);
  });
  test('disconnected Agent cannot finish a pending write', () async {
    final a = await f.connect('Codex');
    final before = await a.rpc('get_params');
    f.backupGate = Completer<void>();
    a.socket.add(
      jsonEncode({
        'type': 'set_params',
        'id': 'pending',
        'payload': {
          'prompt': 'late',
          '_expected': before['_draft']['field_versions'],
        },
      }),
    );
    while (f.backups.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await a.close();
    f.alive = false;
    f.backupGate!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(f.params.prompt, 'original');
  });
  test('invalid later field cannot partially update a prompt', () async {
    final a = await f.connect('Codex');
    final before = await a.rpc('get_params');
    final r = await a.rpc(
      'set_params',
      payload: {
        'prompt': 'partial',
        'quality_preset': 'invalid',
        '_expected': before['_draft']['field_versions'],
      },
    );
    expect(r['code'], 'invalid_request');
    expect(f.params.prompt, 'original');
    expect(f.backups, isEmpty);
  });
  test('write requires a base snapshot and respects UI generation', () async {
    final a = await f.connect('Codex');
    expect(
      (await a.rpc('set_params', payload: {'steps': 32}))['code'],
      'invalid_request',
    );
    f.uiBusy = true;
    expect(
      (await a.rpc(
        'set_params',
        payload: {'steps': 32, '_expected': f.draft().fieldVersions},
      ))['code'],
      'busy',
    );
    expect(f.params.steps, 28);
  });
  for (final operation in ['quote', 'generate', 'cancel']) {
    test(
      'retired $operation refuses even an authorized legacy request',
      () async {
        final peer = await f.connect('Codex');
        final before = f.draft().acknowledgementVersion;
        final reply = await peer.rpc(
          operation,
          payload: {'_authorized': true, '_quote_id': 'retired', 'steps': 32},
        );
        expect(reply['type'], 'error');
        expect(reply['code'], 'invalid_request');
        expect(f.draft().acknowledgementVersion, before);
        expect(f.backups, isEmpty);
        expect(f.notifier.state.isBridgeGenerating, isFalse);
        final outcome = f.notifier.state.session.latestAgentOutcome!;
        expect(outcome.status, BridgeActivityStatus.failed);
        expect(outcome.confirmedDraftVersion, isNull);
        expect((await peer.rpc('get_params'))['steps'], 28);
      },
    );
  }

  for (final command in [
    'gen',
    'ui-gen',
    'quote',
    'cancel',
    'img2img',
    'inpaint',
  ]) {
    test('CLI rejects $command before discovering or connecting', () async {
      final errors = <String>[];
      final code = await cli.studioBridgeMain([
        command,
        '--authorized',
        '--quote',
        'old.json',
        '--discovery',
        'missing.json',
      ], errorOutput: errors.add);
      expect(code, 2);
      expect(jsonDecode(errors.single)['code'], 'invalid_request');
      expect(errors.single, contains('manually in Studio'));
      expect(f.notifier.state.session.clients, isEmpty);
      expect(f.backups, isEmpty);
    });
  }

  test(
    'activity records never include prompts, patches, images or secrets',
    () async {
      final a = await f.connect('Codex');
      await a.rpc('get_params');
      final activity = f.notifier.state.session.activities.single;
      expect(activity.operation, 'get_params');
      expect(activity.status, BridgeActivityStatus.completed);
      expect(activity.client.name, 'Codex');
      expect(activity.toString(), isNot(contains('original')));
    },
  );
  test(
    'source CLI gets, protects writes, reads back and closes without Python',
    () async {
      final out = <String>[], errors = <String>[];
      final base = '${f.dir.path}/current.json';
      Future<int> run(List<String> args) => cli.studioBridgeMain(
        [
          ...args,
          '--name',
          'Codex',
          '--discovery',
          f.notifier.state.discoveryFilePath!,
        ],
        output: out.add,
        errorOutput: errors.add,
      );
      expect(await run(['get', '--out', base]), 0);
      expect(await run(['set', 'steps=32', '--base', base]), 0);
      expect(f.params.steps, 32);
      expect(jsonDecode(out.last)['readback']['steps'], 32);
      f.params = f.params.copyWith(steps: 40);
      expect(await run(['set', 'steps=31', '--base', base]), 2);
      expect(errors.last, contains('conflict'));
      expect(f.params.steps, 40);
      expect(out.join(), isNot(contains('isolated-secret')));
      expect(await run(['gen']), 2);
      expect(f.notifier.state.isBridgeGenerating, isFalse);
    },
  );
  if (Platform.environment['BRIDGE_CLIENT_EXE'] != null) {
    test('compiled Windows client performs an offline round trip', () async {
      f.params = f.params.copyWith(prompt: '中文提示词 · 模块复用');
      final executable = Platform.environment['BRIDGE_CLIENT_EXE']!;
      final base = '${f.dir.path}/exe-current.json';
      final result = await Process.run(
        executable,
        [
          'get',
          '--out',
          base,
          '--name',
          'Exe Agent',
          '--discovery',
          f.notifier.state.discoveryFilePath!,
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect(
        jsonDecode(result.stdout as String)['_draft']['fields']['prompt'],
        '中文提示词 · 模块复用',
      );
      final written = await Process.run(executable, [
        'set',
        'steps=32',
        '--base',
        base,
        '--name',
        'Exe Agent',
        '--discovery',
        f.notifier.state.discoveryFilePath!,
      ]);
      expect(written.exitCode, 0, reason: written.stderr.toString());
      expect(f.params.steps, 32);
      expect((await Process.run(executable, ['gen'])).exitCode, isNot(0));
      expect(f.notifier.state.isBridgeGenerating, isFalse);
    });
  }
}
