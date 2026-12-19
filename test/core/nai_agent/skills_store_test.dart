import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/services/nai_agent/agent_workspace_store.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late AgentWorkspaceStore store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('agent-skills-');
    final builtin = Directory(p.join(root.path, 'runtime', 'skills'));
    await Directory(
      p.join(builtin.path, 'nai-studio', 'references'),
    ).create(recursive: true);
    await File(p.join(builtin.path, 'nai-studio', 'SKILL.md')).writeAsString(
      '---\nname: nai-studio\ndescription: Studio.\n---\nBUILTIN',
    );
    await File(
      p.join(builtin.path, 'nai-studio', 'references', 'a.md'),
    ).writeAsString('A');
    store = AgentWorkspaceStore(
      Directory(p.join(root.path, 'agent-data')),
      builtinSkillsDirectory: builtin,
    );
  });
  tearDown(() => root.delete(recursive: true));

  test(
    'settings keep only valid skill switches (built-ins included) and modes',
    () async {
      final settings = AgentSettings.fromJson({
        'disabledSkills': [
          'global/a',
          'builtin/nai-studio',
          'bad',
          'global/../x',
          3,
          'global/a',
        ],
        'skillModes': {
          'workspace/b': 'manual',
          'global/c': 'sometimes',
          'nope': 'auto',
        },
      });
      expect(settings.disabledSkills, ['global/a', 'builtin/nai-studio']);
      expect(settings.skillModes, {'workspace/b': 'manual'});
      expect(
        AgentSettings.fromJson(settings.toJson()).toJson(),
        settings.toJson(),
      );
      final changed = AgentSettings.fromJson({
        ...settings.toJson(),
        'skillModes': {},
      });
      expect(changed.extensionSignature, isNot(settings.extensionSignature));
    },
  );

  test(
    'configure, import, create, copy and remove act only on user folders',
    () async {
      final workspace = await store.createWorkspace('W');
      expect(await workspace.skills.exists(), isTrue);

      await store.configureSkill('global/mine', enabled: false);
      await store.configureSkill('global/mine', mode: 'manual');
      var settings = await store.readSettings();
      expect(settings.disabledSkills, ['global/mine']);
      expect(settings.skillModes, {'global/mine': 'manual'});
      await store.configureSkill('builtin/nai-studio', enabled: false);
      expect((await store.readSettings()).disabledSkills, [
        'global/mine',
        'builtin/nai-studio',
      ]);
      await store.configureSkill('builtin/nai-studio', enabled: true);
      await store.configureSkill('builtin/nai-studio', mode: 'manual');

      final source = Directory(p.join(root.path, 'outside', 'style-replica'));
      await Directory(p.join(source.path, 'refs')).create(recursive: true);
      await File(
        p.join(source.path, 'SKILL.md'),
      ).writeAsString('---\nname: style-replica\ndescription: S.\n---\n');
      await File(p.join(source.path, 'refs', 'x.md')).writeAsString('X');
      await Directory(p.join(source.path, '.git')).create();
      await File(p.join(source.path, '.git', 'HEAD')).writeAsString('ref');
      expect(
        await store.importSkill(
          source.path,
          source: 'workspace',
          workspaceId: workspace.id,
        ),
        'style-replica',
      );
      final copied = Directory(p.join(workspace.skills.path, 'style-replica'));
      expect(
        await File(p.join(copied.path, 'refs', 'x.md')).readAsString(),
        'X',
      );
      expect(await Directory(p.join(copied.path, '.git')).exists(), isFalse);
      await expectLater(
        store.importSkill(
          source.path,
          source: 'workspace',
          workspaceId: workspace.id,
        ),
        throwsA(isA<AgentSkillExists>()),
      );
      final noSkill = await Directory(
        p.join(root.path, 'outside', 'empty'),
      ).create();
      await expectLater(
        store.importSkill(noSkill.path, source: 'global'),
        throwsFormatException,
      );
      await expectLater(
        store.importSkill(source.path, source: 'builtin'),
        throwsFormatException,
      );

      expect(await store.createSkill('my-skill', source: 'global'), 'my-skill');
      expect(
        await File(
          p.join(store.globalSkillsDirectory.path, 'my-skill', 'SKILL.md'),
        ).readAsString(),
        contains('name: my-skill'),
      );
      await expectLater(
        store.createSkill('Bad_Name', source: 'global'),
        throwsFormatException,
      );

      expect(await store.copyBuiltinSkill('nai-studio'), 'nai-studio');
      expect(
        await File(
          p.join(
            store.globalSkillsDirectory.path,
            'nai-studio',
            'references',
            'a.md',
          ),
        ).readAsString(),
        'A',
      );
      await expectLater(
        store.copyBuiltinSkill('nai-studio'),
        throwsA(isA<AgentSkillExists>()),
      );

      await store.configureSkill(
        'workspace/style-replica',
        workspaceId: workspace.id,
        enabled: false,
      );
      settings = await store.removeSkill(
        'workspace/style-replica',
        workspaceId: workspace.id,
      );
      expect(await copied.exists(), isFalse);
      expect(
        settings.disabledSkills,
        isNot(contains('workspace/style-replica')),
      );
      final trash = Directory(
        p.join(store.root.path, 'skill-trash'),
      ).listSync();
      expect(trash.single.path, endsWith('workspace-style-replica'));
      await expectLater(
        store.removeSkill('builtin/nai-studio'),
        throwsFormatException,
      );
      expect(
        await File(
          p.join(store.builtinSkillsDirectory.path, 'nai-studio', 'SKILL.md'),
        ).exists(),
        isTrue,
      );
    },
  );

  test(
    'host config names all three sources; prompt no longer points at manuals',
    () async {
      final workspace = await store.createWorkspace('W');
      await store.configureSkill('global/x', enabled: false);
      final settings = await store.readSettings();
      final config = store.skillConfig(workspace, settings);
      expect(
        config['builtinDirectory'],
        store.builtinSkillsDirectory.absolute.path,
      );
      expect(
        config['globalDirectory'],
        p.join(store.root.absolute.path, 'skills'),
      );
      expect(config['workspaceDirectory'], workspace.skills.absolute.path);
      expect(config['disabled'], ['global/x']);
      final prompt = await store.effectiveSystemPrompt(workspace.id);
      expect(prompt, contains('nai-studio skill'));
      expect(prompt, isNot(contains('manuals')));
      expect(prompt, isNot(contains('Tool map')));
    },
  );

  test(
    'workspace switches and runtime signatures follow the owning copy',
    () async {
      final a = await store.createWorkspace('a');
      final b = await store.createWorkspace('b');
      const key = 'workspace/same';
      for (final ws in [a, b]) {
        await store.createSkill(
          'same',
          source: 'workspace',
          workspaceId: ws.id,
        );
      }
      final initial = await store.readSettings();
      await expectLater(
        store.configureSkill(key, mode: 'manual'),
        throwsFormatException,
      );
      await Future.wait([
        store.configureSkill(key, workspaceId: a.id, enabled: false),
        store.configureSkill(key, workspaceId: a.id, mode: 'manual'),
      ]);
      var saved = await store.readSettings();
      expect(
        saved.extensionSignatureFor(a.id),
        isNot(initial.extensionSignatureFor(a.id)),
      );
      expect(
        saved.extensionSignatureFor(b.id),
        initial.extensionSignatureFor(b.id),
      );
      expect(store.skillConfig(a, saved)['disabled'], [key]);
      expect(store.skillConfig(a, saved)['modes'], {key: 'manual'});
      expect(store.skillConfig(b, saved)['disabled'], isEmpty);
      expect(store.skillConfig(b, saved)['modes'], isEmpty);
      await store.configureSkill(
        key,
        workspaceId: b.id,
        enabled: false,
        mode: 'auto',
      );
      await store.configureSkill('global/same', enabled: false);
      await store.configureSkill('builtin/nai-prompt', mode: 'manual');
      saved = await store.removeSkill(key, workspaceId: a.id);
      expect(store.skillConfig(a, saved)['disabled'], ['global/same']);
      expect(store.skillConfig(a, saved)['modes'], {
        'builtin/nai-prompt': 'manual',
      });
      expect(store.skillConfig(b, saved)['disabled'], [key, 'global/same']);
      expect(store.skillConfig(b, saved)['modes'], {
        key: 'auto',
        'builtin/nai-prompt': 'manual',
      });
      expect(
        await File(p.join(b.skills.path, 'same', 'SKILL.md')).exists(),
        true,
      );
    },
  );

  test(
    'legacy switches survive archive and migration without disabling a future workspace',
    () async {
      final a = await store.createWorkspace('a');
      final b = await store.createWorkspace('b');
      final archived = await store.trashWorkspace(b.id);
      const key = 'workspace/same';
      const package = 'workspace/pkg_abcdef123456';
      await store.patchSettings({
        'disabledSkills': [key, package],
        'skillModes': {key: 'manual', package: 'manual'},
      });
      final before = await store.readSettings();
      expect(store.skillConfig(a, before)['disabled'], [key, package]);
      await store.configureSkill(
        key,
        workspaceId: a.id,
        enabled: true,
        mode: 'auto',
      );
      await store.restoreWorkspace(archived.id);
      final c = await store.createWorkspace('c');
      final after = await store.readSettings();
      expect(store.skillConfig(a, after)['disabled'], [package]);
      expect(store.skillConfig(b, after)['disabled'], [key, package]);
      expect(store.skillConfig(b, after)['modes'], {
        key: 'manual',
        package: 'manual',
      });
      expect(store.skillConfig(c, after)['modes'], {package: 'manual'});
      expect(after.disabledSkills, isNot(contains(key)));
    },
  );

  test(
    'starter skills seed once into global user skills and stay editable and removable',
    () async {
      final starter = Directory(p.join(root.path, 'runtime', 'starter-skills'));
      await Directory(
        p.join(starter.path, 'nai-harness'),
      ).create(recursive: true);
      await File(
        p.join(
          'tool',
          'nai_agent',
          'starter-skills',
          'nai-harness',
          'SKILL.md',
        ),
      ).copy(p.join(starter.path, 'nai-harness', 'SKILL.md'));

      final dataDir = Directory(p.join(root.path, 'starter-agent-data'));
      final first = AgentWorkspaceStore(
        dataDir,
        builtinSkillsDirectory: store.builtinSkillsDirectory,
        starterSkillsDirectory: starter,
      );
      await first.ensureStarterSkills();
      final installed = File(
        p.join(first.globalSkillsDirectory.path, 'nai-harness', 'SKILL.md'),
      );
      expect(await installed.exists(), isTrue);
      expect(await installed.readAsString(), contains('name: nai-harness'));

      // User edits persist across restarts.
      await installed.writeAsString(
        '---\nname: nai-harness\ndescription: Custom.\n---\nUSER EDIT\n',
      );
      final afterEdit = AgentWorkspaceStore(
        dataDir,
        builtinSkillsDirectory: store.builtinSkillsDirectory,
        starterSkillsDirectory: starter,
      );
      await afterEdit.ensureStarterSkills();
      expect(await installed.readAsString(), contains('USER EDIT'));

      // Removing moves it to skill-trash and never resurrects on restart.
      await afterEdit.removeSkill('global/nai-harness');
      expect(await installed.exists(), isFalse);
      final afterDelete = AgentWorkspaceStore(
        dataDir,
        builtinSkillsDirectory: store.builtinSkillsDirectory,
        starterSkillsDirectory: starter,
      );
      await afterDelete.ensureStarterSkills();
      expect(await installed.exists(), isFalse);

      // A newly added starter skill seeds without resurrecting the deleted one.
      await Directory(
        p.join(starter.path, 'second-starter'),
      ).create(recursive: true);
      await File(
        p.join(starter.path, 'second-starter', 'SKILL.md'),
      ).writeAsString(
        '---\nname: second-starter\ndescription: Second.\n---\nSECOND\n',
      );
      final afterUpgrade = AgentWorkspaceStore(
        dataDir,
        builtinSkillsDirectory: store.builtinSkillsDirectory,
        starterSkillsDirectory: starter,
      );
      await afterUpgrade.ensureStarterSkills();
      expect(await installed.exists(), isFalse);
      expect(
        await File(
          p.join(
            afterUpgrade.globalSkillsDirectory.path,
            'second-starter',
            'SKILL.md',
          ),
        ).readAsString(),
        contains('SECOND'),
      );

      // Restoring from trash brings back the user's edited copy cleanly.
      final trashed = (await afterUpgrade.listTrash()).singleWhere(
        (item) =>
            item.kind == AgentTrashKind.skill && item.title == 'nai-harness',
      );
      await afterUpgrade.restoreSkill(trashed.id);
      expect(await installed.readAsString(), contains('USER EDIT'));

      // Pre-existing global copy is never overwritten on first seed.
      final existingData = Directory(p.join(root.path, 'existing-agent-data'));
      final existingFile = File(
        p.join(existingData.path, 'skills', 'nai-harness', 'SKILL.md'),
      );
      await existingFile.parent.create(recursive: true);
      await existingFile.writeAsString(
        '---\nname: nai-harness\ndescription: Pre-existing.\n---\nMINE\n',
      );
      final existingStore = AgentWorkspaceStore(
        existingData,
        builtinSkillsDirectory: store.builtinSkillsDirectory,
        starterSkillsDirectory: starter,
      );
      await existingStore.ensureStarterSkills();
      expect(await existingFile.readAsString(), contains('MINE'));
      await existingStore.removeSkill('global/nai-harness');
      await AgentWorkspaceStore(
        existingData,
        builtinSkillsDirectory: store.builtinSkillsDirectory,
        starterSkillsDirectory: starter,
      ).ensureStarterSkills();
      expect(await existingFile.exists(), isFalse);

      // Text-like stores overriding builtinSkillsDirectory do not seed image starters.
      final textData = Directory(p.join(root.path, 'text-agent-data'));
      final textStore = AgentWorkspaceStore(
        textData,
        builtinSkillsDirectory: Directory(
          p.join(root.path, 'runtime', 'skills-text'),
        ),
      );
      expect(textStore.starterSkillsDirectory, isNull);
      await textStore.ensureStarterSkills();
      expect(await textStore.globalSkillsDirectory.exists(), isFalse);
    },
  );
}
