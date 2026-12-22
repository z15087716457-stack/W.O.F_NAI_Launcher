import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/nai_agent/agent_tool.dart';
import 'package:nai_launcher/data/datasources/remote/nai_text_generation_api_service.dart';
import 'package:nai_launcher/data/models/rp_project.dart';
import 'package:nai_launcher/data/models/text_studio/text_studio_models.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/presentation/providers/nai_agent/nai_text_agent_tools.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';

void main() {
  group('text storage and RP', () {
    late TextStudioStorageService store;
    late TextStudioController ctrl;
    late Directory base, root;
    setUp(() async {
      base = await Directory.systemTemp.createTemp('story-write-');
      store = TextStudioStorageService(rootDirProvider: () async => base);
      root = Directory(await store.resolveRootDirPath());
      ctrl = TextStudioController(
        storage: store,
        api: NaiTextGenerationApiService(
          dio: Dio(),
          readNaiAccessToken: () async => null,
        ),
        readExternalApiKey: (_) async => null,
        readAvailableModels: () => const [
          TextModelOption(
            modelId: 'offline',
            displayName: 'None',
            badge: '',
            subtitle: '',
            isOfficialNai: false,
          ),
        ],
        enableExternalWatch: false,
      );
      await ctrl.ensureLoaded();
      await store.flush();
      expect(ctrl.state.loaded, true);
    });
    tearDown(() async {
      await store.flush();
      ctrl.dispose();
      await store.flush();
      await base.delete(recursive: true);
    });
    RpSession session() {
      final doc = RpProject(title: 'audit')..player = 'Ada\nLibrarian';
      doc.openings.first.lines.first.text = 'First night';
      return buildRpSession(
        doc.resolveOpening(0),
        0,
        (work: 'rp_audit', edition: 1),
        'onlytest',
        null,
        'offline',
      );
    }

    for (final name in ['stories', 'lorebooks']) {
      test('transient missing $name file during reload', () async {
        final file = File('${root.path}/$name.json');
        expect(file.existsSync(), isTrue);
        int count() => name == 'stories'
            ? ctrl.state.stories.length
            : ctrl.state.lorebooks.length;
        final before = count();
        expect(before, greaterThan(0));
        final keep = await file.rename('${file.path}.aside');
        await ctrl.reloadFromDisk();
        final held = count();
        await ctrl.reloadFromDisk(force: true);
        expect(count(), before);
        final failed = store.unreadableFiles;
        await keep.rename(file.path);
        await ctrl.reloadFromDisk();
        expect(count(), before);
        expect(held, before);
        expect(failed, contains('$name.json'));
      });
    }
    test('a fork inherits the fixed role', () async {
      final s = session();
      await ctrl.installRpSession(s.story, s.lore);
      expect(ctrl.state.activePersona?.name, 'Ada');
      final tools = NaiTextAgentTools(
        readController: () => ctrl,
        readState: () => ctrl.state,
      );
      await tools.execute('story_blocks_manage', {
        'action': 'fork_story',
        'story_id': s.story.id,
        'block_id': s.story.blocks.first.id,
      }, NaiAgentCancellation());
      await store.flush();
      final fork = ctrl.state.activeStory!;
      expect(fork.id, isNot(s.story.id));
      final copies = ctrl.state.lorebooks.where((e) => e.storyId == fork.id);
      expect(copies.single.name, 'Ada');
      expect(fork.personaId, 'game@${fork.id}/player');
      expect(copies.single.id, fork.personaId);
      expect(ctrl.state.activePersona?.name, 'Ada');
      await ctrl.reloadFromDisk(force: true);
      expect(ctrl.state.activePersona?.name, 'Ada');
      expect(ctrl.state.resolvePersonaFor(s.story)?.name, 'Ada');
      expect(await ctrl.deleteStory(s.story.id), isTrue);
      expect(ctrl.state.activePersona?.name, 'Ada');
    });

    for (final external in [false, true]) {
      test(
        'save failure survives unrelated reload (external=$external)',
        () async {
          final story = ctrl.state.activeStory!;
          final lock = await Directory(
            '${root.path}/stories.json.tmp',
          ).create();
          ctrl.renameActiveStory('unsaved-title');
          await store.flush();
          expect(store.saveStatus.value.failed, contains('stories.json'));
          expect(ctrl.state.activeStory!.title, 'unsaved-title');
          if (external) {
            await File(
              '${root.path}/lorebooks.json',
            ).writeAsString(' ', mode: FileMode.append, flush: true);
          }
          final changed = await ctrl.reloadFromDisk();
          expect(changed, external);
          expect(ctrl.state.activeStory!.title, 'unsaved-title');
          await lock.rename('${root.path}/test-complete');
          ctrl.setStorySubtitle(story.id, 'followup');
          await store.flush();
          await store.retryFailedWrites();
          final disk = await store.loadAll(allowSeedStarterStories: false);
          final updated = disk.stories.singleWhere((s) => s.id == story.id);
          expect(updated.subtitle, 'followup');
          expect(updated.title, 'unsaved-title');
        },
      );
    }
    test(
      'same-file conflict keeps the local edit and external bytes',
      () async {
        final file = File('${root.path}/stories.json');
        final lock = await Directory('${file.path}.tmp').create();
        ctrl.renameActiveStory('not saved');
        await store.flush();
        final external = '${await file.readAsString()}  ';
        await file.writeAsString(external);
        await lock.delete();
        await ctrl.reloadFromDisk();
        ctrl.updateActiveStorySubtitle('second edit');
        await store.flush();
        await store.retryFailedWrites();
        expect(ctrl.state.activeStory!.title, 'not saved');
        expect(await file.readAsString(), external);
        expect(store.saveStatus.value.failed, contains('stories.json'));
      },
    );

    test(
      'failure during index replacement restores already installed lore',
      () async {
        final lore = File('${root.path}/lorebooks.json');
        final original = await lore.readAsBytes();
        final s = session();
        await expectLater(
          store.commitStoryChange(
            stories: [s.story, ...ctrl.state.stories],
            active: s.story.id,
            lore: [...ctrl.state.lorebooks, ...s.lore],
            isCurrent: () {
              // All files were staged. Prevent the last rename from succeeding.
              File('${root.path}/stories.json.tmp').deleteSync();
              return true;
            },
          ),
          throwsA(isA<FileSystemException>()),
        );
        await store.retryFailedWrites();
        expect(await lore.readAsBytes(), original);
        expect(await store.hasExternalJsonChanges(), isFalse);
        expect(
          (await store.loadAll()).stories.any((e) => e.id == s.story.id),
          isFalse,
        );
      },
    );

    test('opening does not overwrite an edit queued during staging', () async {
      final s = session();
      final id = ctrl.state.activeStoryId;
      final opening = ctrl.installRpSession(s.story, s.lore);
      ctrl.renameActiveStory('concurrent edit');
      await expectLater(opening, throwsStateError);
      await store.flush();
      final disk = await store.loadAll(allowSeedStarterStories: false);
      expect(ctrl.state.activeStoryId, id);
      expect(
        disk.stories.singleWhere((e) => e.id == id).title,
        'concurrent edit',
      );
      expect(disk.lorebooks.any((e) => e.storyId == s.story.id), isFalse);
    });

    test(
      'edits made while lore is missing survive recovery and retry',
      () async {
        final file = File('${root.path}/lorebooks.json');
        final aside = await file.rename('${file.path}.aside');
        await ctrl.reloadFromDisk();
        final added = ctrl.addLorebook(
          name: 'New entry',
          keys: ['new'],
          content: 'Not on disk yet',
          storyId: ctrl.state.activeStoryId,
        );
        await store.flush();
        expect(await file.exists(), isFalse);
        await aside.rename(file.path);
        await ctrl.reloadFromDisk();
        expect(ctrl.state.lorebooks.any((e) => e.id == added.id), isTrue);
        await store.retryFailedWrites();
        expect(store.saveStatus.value.failed, isEmpty);
        final disk = await store.loadAll(allowSeedStarterStories: false);
        expect(disk.lorebooks.any((e) => e.id == added.id), isTrue);
      },
    );

    test('valid empty world book can still be loaded', () async {
      expect(ctrl.state.lorebooks, isNotEmpty);
      await File('${root.path}/lorebooks.json').writeAsString('[]');
      await ctrl.reloadFromDisk();
      expect(ctrl.state.lorebooks, isEmpty);
      expect(store.unreadableFiles, isEmpty);
    });

    for (final name in ['stories', 'lorebooks']) {
      test(
        'failed $name write rolls back RP opening and allows retry',
        () async {
          final s = session();
          final previous = ctrl.state.activeStoryId;
          final lock = await Directory('${root.path}/$name.json.tmp').create();
          await expectLater(
            ctrl.installRpSession(s.story, s.lore),
            throwsA(isA<FileSystemException>()),
          );
          await lock.delete();
          await store.retryFailedWrites();
          final disk = await store.loadAll(allowSeedStarterStories: false);
          expect(ctrl.state.activeStoryId, previous);
          expect(ctrl.state.stories.any((e) => e.id == s.story.id), isFalse);
          expect(disk.stories.any((e) => e.id == s.story.id), isFalse);
          expect(disk.lorebooks.any((e) => e.storyId == s.story.id), isFalse);
          await ctrl.installRpSession(s.story, s.lore);
          expect(ctrl.state.activePersona?.name, 'Ada');
          expect(
            ctrl.state.stories.where((e) => e.id == s.story.id),
            hasLength(1),
          );
        },
      );

      test(
        'failed $name write preserves media and reports delete failure',
        () async {
          final s = session();
          await ctrl.installRpSession(s.story, s.lore);
          final dir = await store.resolveStoryWorkspaceDir(s.story.id);
          final file = await File(
            '${dir.path}/note.txt',
          ).writeAsString('my story');
          final lock = await Directory('${root.path}/$name.json.tmp').create();
          final tools = NaiTextAgentTools(
            readController: () => ctrl,
            readState: () => ctrl.state,
          );
          Future<Map<String, dynamic>> remove() => tools.execute(
            'story_blocks_manage',
            {'action': 'delete_story', 'story_id': s.story.id},
            NaiAgentCancellation(),
          );
          await expectLater(
            remove(),
            throwsA(
              isA<NaiAgentToolError>().having(
                (e) => e.code,
                'code',
                'delete_failed',
              ),
            ),
          );
          await lock.delete();
          await store.retryFailedWrites();
          final disk = await store.loadAll(allowSeedStarterStories: false);
          expect(disk.stories.any((e) => e.id == s.story.id), isTrue);
          expect(disk.lorebooks.any((e) => e.storyId == s.story.id), isTrue);
          expect(ctrl.state.activePersona?.name, 'Ada');
          expect(await file.readAsString(), 'my story');
          expect((await remove())['details']['ok'], true);
          expect(await file.exists(), isFalse);
          final after = await store.loadAll(allowSeedStarterStories: false);
          expect(after.stories.any((e) => e.id == s.story.id), isFalse);
          expect(after.lorebooks.any((e) => e.storyId == s.story.id), isFalse);
        },
      );
    }
  });
}
