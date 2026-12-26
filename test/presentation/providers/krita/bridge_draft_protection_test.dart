import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/krita/bridge_draft_guard.dart';
import 'package:nai_launcher/core/krita/krita_bridge_models.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_service.dart';

void main() {
  for (final agent in [false, true]) {
    group('guarded set_params agent=$agent', () {
      late BridgeDraftSnapshot draft;
      late KritaBridgeService service;
      final backups = <BridgeDraftSnapshot>[];
      final writes = <Map<String, dynamic>>[];
      final replies = <Map<String, dynamic>>[];
      void Function()? duringBackup;

      setUp(() {
        writes.clear();
        replies.clear();
        backups.clear();
        duringBackup = null;
        draft = BridgeDraftSnapshot(
          fields: {
            'prompt': 'block',
            'negative_prompt': 'avoid',
            'characters': [
              {'id': 'a', 'prompt': 'words', 'uc': 'negative'},
            ],
            'steps': 28,
            'width': 1024,
            'height': 1024,
          },
          documents: {
            'prompt': {
              'instances': {
                'x': {'blockId': 'original'},
              },
            },
            'negative_prompt': {
              'sections': [
                {'id': 'first'},
              ],
            },
            'characters': {
              'lanes': {
                'a': {
                  'negative': {
                    'instances': {
                      'x': {'blockId': 'role'},
                    },
                  },
                },
              },
            },
          },
        );
        service = KritaBridgeService(
          readBaseParams: () => const ImageParams(),
          send: replies.add,
          isUiGenerating: () => false,
          isAgentRequest: () => agent,
          readDraft: () => draft,
          backupDraft: (value) async {
            backups.add(value);
            duringBackup?.call();
            return 'fixture.json';
          },
          writeParams: (patch) {
            writes.add(patch);
            return patch.keys.toList();
          },
        );
      });

      Future<Map<String, dynamic>> patch(Map<String, dynamic> values) async {
        await service.handle(
          KritaSetParamsMessage(
            id: 'test',
            payload: {if (agent) '_expected': draft.fieldVersions, ...values},
          ),
        );
        return replies.last;
      }

      test(
        'block, section and role conflicts reject the complete patch',
        () async {
          for (final change in <Map<String, dynamic>>[
            {'prompt': 'overwritten'},
            {'negative_prompt': 'overwritten'},
            {'characters': []},
            {'clear_characters': true},
            {
              'characters': [
                {'id': 'a', 'prompt': 'words'},
              ],
            },
            {
              'characters': [
                {'prompt': 'words', 'uc': 'negative'},
              ],
            },
          ]) {
            expect((await patch({'steps': 32, ...change}))['code'], 'conflict');
          }
          expect(backups, isEmpty);
          expect(writes, isEmpty);
        },
      );
      test('validate the request limits before any write or backup', () async {
        for (final change in <Map<String, dynamic>>[
          {'steps': 999},
          {'width': 4096, 'height': 4096},
          {'width': 1025},
          {'n_samples': 2},
          {'cfg_scale': 20},
        ]) {
          expect(
            (await patch({'prompt': 'block', ...change}))['code'],
            'invalid_request',
          );
        }
        expect(backups, isEmpty);
        expect(writes, isEmpty);
      });
      test(
        'other lanes remain editable; no backup path disclosed to Krita',
        () async {
          final change = {
            'characters': [
              {'id': 'a', 'prompt': 'edited', 'uc': 'negative'},
            ],
          };
          final result = await patch(change);
          expect(result['type'], 'params_set');
          expect(result.containsKey('backup_path'), agent);
          expect(writes.single, change);
          expect(backups.single, same(draft));
        },
      );
      test(
        'check newly invalid size dependencies again after backup',
        () async {
          duringBackup = () {
            draft = BridgeDraftSnapshot(
              fields: {...draft.fields, 'height': 4096},
              documents: draft.documents,
            );
          };
          expect((await patch({'width': 1024}))['code'], 'invalid_request');
          expect(backups, hasLength(1));
          expect(writes, isEmpty);
        },
      );
      test('do not overwrite edits made during backup', () async {
        duringBackup = () {
          draft = BridgeDraftSnapshot(
            fields: {...draft.fields, 'steps': 30},
            documents: draft.documents,
          );
        };
        expect((await patch({'steps': 32}))['code'], 'conflict');
        expect(backups, hasLength(1));
        expect(writes, isEmpty);
      });
    });
  }
}
