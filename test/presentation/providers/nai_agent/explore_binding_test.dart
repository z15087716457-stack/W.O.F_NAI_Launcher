import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/core/nai_agent/studio_tools.dart';
import 'package:nai_launcher/core/nai_agent/tool_catalog.dart';

void main() {
  test(
    'retired actions and image sources cannot access native state or quotes',
    () async {
      var calls = 0;
      Never touched() {
        calls++;
        throw StateError('retired callback');
      }

      final tools = NaiAgentStudioTools(
        workspaceDirectory: Directory.current,
        allowsImages: true,
        readDraft: touched,
        readSummary: (_) => touched(),
        isGenerating: touched,
        backupDraft: (_) => touched(),
        writeDraft: (_) => touched(),
        readImage: (_) => touched(),
        loadImageById: (_, _, {preview = false}) => touched(),
        domainTools: {'explore_manage': (_, _) => touched()},
      );
      for (final name in ['explore_manage', 'explore_task']) {
        expect(naiAgentToolNames, isNot(contains(name)));
        for (final action in [
          'list',
          'create',
          'read',
          'status',
          'prepare',
          'run',
          'pause',
          'cancel',
          'rename',
          'complete',
          'heart',
          'folder_create',
          'folder_rename',
          'folder_delete',
          'candidate_move',
        ]) {
          await expectLater(
            tools.execute(name, {'action': action}, NaiAgentCancellation()),
            throwsA(
              isA<NaiAgentToolError>().having(
                (e) => e.code,
                'code',
                'retired_tool',
              ),
            ),
          );
        }
      }
      final old = {'image_id': 'explore:old:1'};
      for (final read in [
        () => tools.execute('image_read', old, NaiAgentCancellation()),
        () => tools.loadImage(old, NaiAgentCancellation()),
      ]) {
        await expectLater(
          read(),
          throwsA(
            isA<NaiAgentToolError>().having(
              (e) => e.code,
              'code',
              'retired_image_source',
            ),
          ),
        );
      }
      expect(calls, 0);
    },
  );
}
