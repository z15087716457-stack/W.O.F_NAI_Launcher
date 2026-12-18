import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/core/nai_agent/studio_operations.dart';
import 'package:nai_launcher/core/nai_agent/studio_result.dart';
import 'package:nai_launcher/core/nai_agent/studio_tools.dart';

void main() {
  test(
    'legacy routes cannot bypass the current tool list or fall back to an unrelated binding',
    () async {
      var calls = 0;
      final studio = NaiAgentStudioTools(
        workspaceDirectory: Directory.current,
        readDraft: () => throw StateError('unexpected read'),
        readSummary: (_) => {},
        isGenerating: () => false,
        backupDraft: (_) async => 'backup',
        writeDraft: (_) => [],
        readImage: (_) => null,
        allowsImages: false,
        domainTools: {
          'gallery_files': (p, t) async {
            calls++;
            return naiAgentTextResult({'count': 1});
          },
        },
      );
      const args = {'action': 'copy_file'};
      await expectLater(
        studio.execute(
          'gallery_manage',
          args,
          NaiAgentCancellation(),
          enabledDomainTools: ['gallery_manage'],
        ),
        throwsA(isA<NaiAgentToolError>()),
      );
      expect(calls, 0);
      await studio.execute(
        'gallery_manage',
        args,
        NaiAgentCancellation(),
        enabledDomainTools: ['gallery_files'],
      );
      expect(calls, 1);
    },
  );
  late Directory root;
  late StudioOperations operations;
  late DateTime now;
  var writes = 0;
  String? account;
  StudioOperations restart({String chat = 'test'}) => StudioOperations(
    root,
    'workspace',
    chat,
    account: () => account,
    clock: () => now,
  );
  NaiAgentCancellation token(
    String id, {
    String request = 'turn',
    bool resume = false,
  }) => NaiAgentCancellation(callId: id, requestId: request, resuming: resume);
  const copy = {
    'action': 'copy_file',
    'target_folder': 'sensitive-path',
    'image_id': 'gallery:100',
    'prompt': 'sensitive-prompt',
  };
  Future<Map<String, dynamic>> write() async {
    writes++;
    final file = File.fromUri(root.uri.resolve('copy$writes'));
    await file.writeAsString('payload');
    return naiAgentTextResult({
      'image_id': 'copy$writes',
      'path': file.path,
      'draft': {'prompt': 'sensitive-prompt'},
    });
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('studio-protocol-');
    account = 'account-A';
    now = DateTime.now();
    writes = 0;
    operations = restart();
  });
  tearDown(() => root.delete(recursive: true));
  Matcher code(String code) =>
      throwsA(isA<NaiAgentToolError>().having((e) => e.code, 'code', code));

  test(
    'concurrent replay is single-flight, new intents and two copies in one turn stay distinct',
    () async {
      final pair = await Future.wait([
        for (var i = 0; i < 2; i++)
          restart().execute('gallery_files', copy, token('op1'), write),
      ]);
      expect(pair.last['details']['recovered'], true);
      expect(pair.last['details']['image_id'], 'copy1');
      final restored = await restart().execute(
        'gallery_files',
        copy,
        token('replanned', resume: true),
        write,
      );
      expect(restored['details']['executed_again'], false);
      expect(writes, 1);
      final saved = await operations.directory
          .list()
          .where((file) => file is File)
          .cast<File>()
          .single;
      final bytes = await saved.readAsString();
      for (final private in [
        'sensitive-path',
        'sensitive-prompt',
        root.path,
        'account-A',
        'payload',
      ]) {
        expect(bytes, isNot(contains(private)));
      }
      await expectLater(
        operations.execute(
          'gallery_files',
          {...copy, 'target_folder': 'different'},
          token('op1'),
          write,
        ),
        code('operation_conflict'),
      );
      await operations.execute('gallery_files', copy, token('op2'), write);
      await operations.execute(
        'gallery_files',
        copy,
        token('op1', request: 'next'),
        write,
      );
      expect(writes, 3);
      await expectLater(
        restart().execute(
          'gallery_files',
          copy,
          token('replan', resume: true),
          write,
        ),
        code('result_unknown'),
      );
      expect(writes, 3);
    },
  );

  test(
    'after crash or unacknowledged partial progress, never replay on resume or under another account',
    () async {
      final current = token('cloud');
      const params = {'action': 'run', 'quote_id': 'q'};
      await expectLater(
        operations.execute('image_cloud', params, current, () async {
          final registered = await operations.directory
              .list()
              .where((f) => f is File)
              .cast<File>()
              .single;
          expect(
            jsonDecode(await registered.readAsString())['outcome'],
            'unknown',
          );
          await write();
          await current.recordProgress!({
            'file_written': true,
            'job_id': 'job-1',
            'path': root.path,
          });
          throw StateError('lost after write');
        }),
        throwsA(
          isA<NaiAgentToolError>().having(
            (e) => e.details['outcome'],
            'outcome',
            'partial',
          ),
        ),
      );
      final prior = (await restart().execute(
        'image_cloud',
        params,
        token('retry', resume: true),
        write,
      ))['details'];
      expect(prior['outcome'], 'partial');
      expect(prior['job_id'], 'job-1');
      expect(
        (await restart().related(
          token('check', resume: true),
        )).single['job_id'],
        'job-1',
      );
      expect(await restart().related(token('check')), isEmpty);
      expect(
        await restart().related(
          token('check', resume: true, request: 'different'),
        ),
        isEmpty,
      );
      expect(prior, isNot(contains('path')));
      account = 'account-B';
      expect(await restart().related(token('check', resume: true)), isEmpty);
      await expectLater(
        restart().execute('image_cloud', params, token('cloud'), write),
        code('operation_conflict'),
      );
      await expectLater(
        restart(
          chat: 'other',
        ).execute('image_cloud', params, token('cloud', resume: true), write),
        code('result_unknown'),
      );
      expect(writes, 1);
    },
  );

  test(
    '7 day cleanup does not refresh on reads and never deletes artifacts',
    () async {
      await operations.execute('gallery_files', copy, token('one'), write);
      now = now.add(const Duration(days: 6));
      await restart().execute('gallery_files', copy, token('one'), write);
      now = now.add(const Duration(days: 1, hours: 1));
      await StudioOperations.clean(root, now: now);
      expect(await operations.directory.list().isEmpty, true);
      final lateDelivery = NaiAgentCancellation(
        requestId: 'turn',
        callId: 'one',
        requestTime: now.subtract(const Duration(days: 8)),
      );
      await expectLater(
        restart().execute('gallery_files', copy, lateDelivery, write),
        code('result_unknown'),
      );
      await expectLater(
        restart().execute(
          'gallery_files',
          copy,
          token('one', resume: true),
          write,
        ),
        code('result_unknown'),
      );
      expect(writes, 1);
      expect(
        await File.fromUri(root.uri.resolve('copy1')).readAsString(),
        'payload',
      );
    },
  );
  test(
    'registration failure blocks creation and leaves unrelated reads available',
    () async {
      await File.fromUri(
        root.uri.resolve('ui'),
      ).writeAsString('not a directory');
      await expectLater(
        operations.execute('gallery_files', copy, token('one'), write),
        code('registration_failed'),
      );
      expect(writes, 0);
      final query = await operations.execute(
        'gallery_query',
        {},
        token('two'),
        () async => naiAgentTextResult({'items': []}),
      );
      expect(query['details']['items'], isEmpty);
    },
  );
  test(
    'recovery payloads and model content never leak native undo snapshots',
    () {
      final native = {
        'ok': false,
        'applied_fields': ['tags'],
        'before': {
          'tags': ['private'],
        },
        'backup': 'private',
        'completed': {
          'count': 1,
          'backups': ['private'],
        },
      };
      final response = studioReply(
        'gallery_manage',
        {},
        naiAgentTextResult(native),
        StudioResultPages(),
      );
      expect(response['structuredContent']['outcome'], 'partial');
      expect(response['details']['before'], native['before']);
      expect(jsonEncode(response['content']), isNot(contains('private')));
      expect(
        jsonDecode(response['content'].single['text']),
        response['structuredContent'],
      );
      expect(studioOutcome({'status': 'failed'}, statusQuery: true), 'ok');
      expect(studioOutcome({'status': 'interrupted'}), 'unknown');
      expect(studioOutcome({'status': 'cancelled'}), 'cancelled');
      expect(studioOutcome({'status': 'disabled'}), 'blocked');
      expect(studioOutcome({'status': 'failed'}), 'failed');
      expect(studioOutcome({'library_usage_recorded': false}), 'partial');
      expect(
        studioError(
          const NaiAgentToolError('draft_conflict', 'missing', {
            'missing_fields': ['sampler'],
            'private': 'hidden',
          }),
        ),
        {
          'code': 'missing_expected_version',
          'outcome': 'blocked',
          'message': 'missing',
          'missing_fields': ['sampler'],
        },
      );
      expect(
        studioError(const NaiAgentToolError('draft_conflict', 'stale'))['code'],
        'version_conflict',
      );
    },
  );
  test(
    'mixed Unicode content resumes without mutations or splitting code points; cursor belongs to original session',
    () async {
      final value = 'a雪😀' * 18000;
      NaiAgentStudioTools studio() => NaiAgentStudioTools(
        workspaceDirectory: root,
        readDraft: () => throw StateError('unexpected draft read'),
        readSummary: (_) => {},
        isGenerating: () => false,
        backupDraft: (_) async => 'backup',
        writeDraft: (_) => [],
        readImage: (_) => null,
        allowsImages: false,
        domainTools: {
          'prompt_set': (p, t) async {
            writes++;
            return naiAgentTextResult({
              'set_id': 'test',
              'revision': 1,
              'body': value,
            });
          },
        },
      );
      final first = studio();
      var result = (await first.execute('prompt_set', {
        'action': 'create',
      }, token('a')))['structuredContent'];
      final version = result['result_version'];
      expect(result['complete'], false);
      final wrong = {'scope': 'continuation', 'cursor': result['next_cursor']};
      await expectLater(
        studio().execute('studio_context', wrong, token('b')),
        code('invalid_cursor'),
      );
      final body = StringBuffer();
      while (true) {
        expect(result['result_version'], version);
        expect(
          utf8.encode(jsonEncode(result)).length,
          lessThanOrEqualTo(24000),
        );
        for (final part in result['parts']) {
          if (part['text'] == null) continue;
          expect(part['offset_utf16'], body.length);
          expect(part['path'], ['body']);
          expect(utf8.decode(utf8.encode(part['text'])), part['text']);
          body.write(part['text']);
        }
        if (result['complete'] == true) break;
        result = (await first.execute('studio_context', {
          'scope': 'continuation',
          'cursor': result['next_cursor'],
        }, token('read')))['structuredContent'];
      }
      expect(body.toString() == value, true);
      expect(writes, 1);
    },
  );
}
