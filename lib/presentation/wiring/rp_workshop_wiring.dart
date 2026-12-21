import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/utils/localization_extension.dart';
import '../../data/models/rp_project.dart';
import '../../data/models/text_studio/text_narrative_stage_parser.dart';
import '../../data/models/text_studio/text_studio_models.dart';
import '../../data/services/text_studio_soundscape_engine.dart';
import '../../data/services/text_studio_storage_service.dart';
import '../../data/services/work_library_service.dart';
import '../providers/text_studio/text_scene_forge_service.dart';
import '../providers/text_studio/text_story_pi_bridge.dart';
import '../providers/text_studio/text_studio_provider.dart';
import '../providers/work_library_provider.dart';
import '../ui/agent/agent_glyphs.dart';
import '../ui/agent/agent_mark.dart';
import '../ui/game_workshop/art_desk.dart';
import '../ui/game_workshop/rp_workshop.dart';
import '../ui/kit/ui_colors.dart';
import '../ui/kit/ui_glyph.dart';
import '../ui/kit/ui_lib_controls.dart';
import '../ui/kit/ui_text.dart';
import '../widgets/navigation/integrated_title_bar.dart';
import '../widgets/navigation/window_chrome_layout.dart';
import 'art_desk_wiring.dart';
import 'library_image.dart';
import 'lazy_bytes_image.dart';
import 'nai_agent/rp_designer_wiring.dart';
import 'nai_agent/text_agent_wiring.dart';
import 'text_studio_wiring.dart';

part 'rp_rehearsal.dart';

/// Explicit links to classic projects keep their editor. Ordinary navigation
/// opens the RP stage, even on an installation with existing games.
class RpWorkshopWiring extends ConsumerStatefulWidget {
  const RpWorkshopWiring({
    super.key,
    required this.openGeneration,
    required this.legacy,
  });
  final VoidCallback openGeneration;
  final Widget legacy;
  @override
  ConsumerState<RpWorkshopWiring> createState() => _RpWorkshopWiringState();
}

class _RpWorkshopWiringState extends ConsumerState<RpWorkshopWiring> {
  late final WorkLibraryService library = ref.read(workLibraryProvider);
  late final buffer = ref.read(rpWorkshopBufferProvider);
  late final storage = ref.read(textStudioStorageServiceProvider);
  late final sound = ref.read(textSoundscapeControllerProvider.notifier);
  late final requested = ref.read(gameProjectIdProvider);
  late bool classic = requested != null && !requested!.startsWith('rp:');
  late String? selected = classic ? null : requested?.substring(3);
  RpDocument? opened;
  int audioEpoch = 0;
  final audioId = 'preview_${rpId()}';
  bool hasAudio = false;

  void stop() {
    ++audioEpoch;
    if (!hasAudio) return;
    hasAudio = false;
    sound.bindPreviewFiles(audioId, null);
    unawaited(sound.stopPreview());
    unawaited(sound.stopBgm(fadeMs: 60));
    unawaited(sound.stopAllAmb(fadeMs: 60));
    if (mounted) sound.setSuspended(true);
  }

  @override
  void dispose() {
    scheduleMicrotask(stop);
    super.dispose();
  }

  Future<void> play(RpProject project, String raw, RpBeat? beat) async {
    final current = ++audioEpoch;
    try {
      hasAudio = true;
      sound.bindPreviewFiles(audioId, {
        for (final track in project.audio)
          track.fileName: library.rpMedia(track.fileName).path,
      });
      if (!mounted || current != audioEpoch) return;
      sound.setSuspended(false);
      if (beat != null) sound.beginTurnAudioGuard('$audioId-$current');
      await sound.syncStoryContext(
        storyId: audioId,
        customEntries: project.audio,
      );
      if (!mounted || current != audioEpoch) return;
      final parsed = TextNarrativeStageParser.parse(raw);
      final audio = parsed.blocks
          .expand((b) => b.ops)
          .whereType<TextStageAudioOp>();
      if (beat == null) {
        final op = audio.firstOrNull;
        final id = switch (op) {
          TextStageBgmOp() => op.id,
          TextStageAmbOp() => op.id,
          TextStageSfxOp() => op.id,
          _ => '',
        };
        final custom = project.audio
            .where((v) => v.customRef == id)
            .firstOrNull;
        if (custom != null) {
          await sound.auditionCustomEntry(custom, storyId: audioId);
        } else if (id.isNotEmpty) {
          await sound.auditionBuiltinSound(id);
        }
        return;
      }
      await sound.applyAmbSnapshot(
        TextNarrativeStageParser.extractFinalAmbSnapshot(raw),
        fadeMs: 240,
      );
      if (!mounted || current != audioEpoch) return;
      await sound.applyBgmSnapshot(
        TextNarrativeStageParser.extractFinalBgm(raw),
        fadeMs: 240,
      );
      if (!mounted || current != audioEpoch) return;
      final last = TextNarrativeStageParser.parse(beat.markup(project.actors));
      for (final action
          in last.blocks.expand((b) => b.ops).whereType<TextStageSfxOp>()) {
        if (!mounted || current != audioEpoch) return;
        await sound.playSfx(
          action.id,
          vol: action.vol,
          filter: action.filter,
          pitch: action.pitch,
          pan: action.pan,
        );
      }
    } on Object catch (e) {
      if (mounted && current == audioEpoch) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${context.l10n.gwSoundFailed} · $e')),
        );
      }
    }
  }

  Future<String> copyAsset(
    Directory root,
    String filename, {
    bool audio = false,
  }) {
    if (p.basename(filename) != filename ||
        filename.contains(RegExp(r'[\\/:]')) ||
        filename == '.' ||
        filename == '..') {
      throw FormatException('Media name', filename);
    }
    return library.keepRpMedia(
      File(p.join(root.path, filename)),
      image: !audio,
    );
  }

  Future<void> addActor(
    RpProject doc,
    TextStageEntity actor,
    Directory root, {
    String profile = '',
  }) async {
    final files = <String, String>{};
    for (final name in actor.referencedFileNames) {
      final persona = TextPersona.parseAssetRef(name);
      files[name] = await copyAsset(
        persona == null
            ? root
            : await storage.resolvePersonaAssetsDir(persona.personaId),
        persona?.fileName ?? name,
      );
    }
    final local = actor.copyWith(
      id: doc.actors.any((a) => a.id == actor.id) ? rpId() : actor.id,
      poses: [
        for (final pose in actor.poses)
          pose.copyWith(
            bodyFileName: files[pose.bodyFileName] ?? '',
            headOverrides: {
              for (final item in pose.headOverrides.entries)
                item.key: files[item.value]!,
            },
          ),
      ],
      variants: [
        for (final v in actor.variants) v.copyWith(fileName: files[v.fileName]),
      ],
    );
    doc.actors.add(local);
    doc.profiles[local.id] = profile;
  }

  List<RpSource> sources(TextStudioState state) {
    final out = <RpSource>[];
    void add(String group, String name, Future<void> Function(RpProject) use) =>
        out.add((group: group, name: name, apply: use));
    for (final actor in state.personas) {
      add('player', actor.name, (d) async {
        d.player = [
          actor.name,
          actor.description,
          actor.povHint,
        ].where((s) => s.isNotEmpty).join('\n');
      });
      add('actors', actor.name, (d) async {
        await addActor(
          d,
          actor.toEffectiveStageEntity() ??
              TextStageEntity(id: actor.id, name: actor.name),
          await storage.resolvePersonaAssetsDir(actor.id),
          profile: actor.toContextBlock(),
        );
      });
    }
    void assets(
      String? groupId,
      String prefix,
      Iterable<TextStageBackdropAsset> backs,
      Iterable<TextCustomAudioEntry> tracks,
    ) {
      for (final bg in backs) {
        add('bg', '$prefix${bg.name}', (d) async {
          final dir = groupId == null
              ? await storage.resolveGeneralStageAssetsDir()
              : await storage.resolveWorldStageAssetsDir(groupId);
          final file =
              TextWorldAssetRef.parseWorldRef(bg.fileName)?.fileName ??
              TextWorldAssetRef.parseGeneralRef(bg.fileName) ??
              bg.fileName;
          d.backgrounds.add(
            bg.copyWith(id: rpId(), fileName: await copyAsset(dir, file)),
          );
        });
      }
      for (final track in tracks) {
        add('audio', '$prefix${track.name}', (d) async {
          final dir = groupId == null
              ? await storage.resolveGeneralAudioDir()
              : await storage.resolveWorldAudioDir(groupId);
          final file =
              TextWorldAssetRef.parseWorldRef(track.fileName)?.fileName ??
              TextWorldAssetRef.parseGeneralRef(track.fileName) ??
              track.fileName;
          d.audio.add(
            TextCustomAudioEntry.fromJson({
              ...track.toJson(),
              'id': rpId(),
              'fileName': await copyAsset(dir, file, audio: true),
            }),
          );
        });
      }
    }

    for (final group in state.lorebookGroups) {
      add('world', group.name, (d) async {
        for (final e in state.lorebooks.where(
          (e) => e.groupId == group.id && e.storyId == null,
        )) {
          if (!d.lore.any((v) => v.id == e.id)) {
            d.lore.add(e.copyWith(clearGroupId: true, clearStoryId: true));
          }
        }
        if (group.description.isNotEmpty &&
            !d.world.contains(group.description)) {
          d.world = [
            d.world,
            group.description,
          ].where((s) => s.isNotEmpty).join('\n');
        }
      });
      assets(
        group.id,
        '${group.name} · ',
        group.stageBackdrops,
        group.customAudioEntries,
      );
    }
    assets(
      null,
      '',
      state.generalAssets.stageBackdrops,
      state.generalAssets.customAudioEntries,
    );
    for (final story in state.stories.where(
      (s) => s.mode == TextStoryMode.adventure,
    )) {
      if (story.memory.isNotEmpty) {
        add('story', '${story.title} · ${context.l10n.stageRpWorld}', (
          d,
        ) async {
          d.world = [
            d.world,
            story.memory,
          ].where((s) => s.isNotEmpty).join('\n');
        });
      }
      for (final bg in story.stageBackdrops) {
        add('story', '${story.title} · ${bg.name}', (d) async {
          d.backgrounds.add(
            bg.copyWith(
              id: rpId(),
              fileName: await copyAsset(
                await storage.resolveStoryStageAssetsDir(story.id),
                bg.fileName,
              ),
            ),
          );
        });
      }
      for (final actor in story.stageEntities) {
        add(
          'story',
          '${story.title} · ${actor.name}',
          (d) async => addActor(
            d,
            actor,
            await storage.resolveStoryStageAssetsDir(story.id),
          ),
        );
      }
      for (final card in story.boardCards) {
        add('panel', '${story.title} · ${card.title}', (d) async {
          d.panels.add(
            card.copyWith(
              id: rpId(),
              previousHtml: '',
              clearForgeSessionFile: true,
              rpFields: card.editableRpFields,
            ),
          );
        });
      }
    }
    return out;
  }

  Future<RpProject> template(TextScenarioTemplate s) async {
    final doc = RpProject(title: s.title)
      ..description = s.description
      ..world = s.memory
      ..guidance = s.authorsNote
      ..deck = s.initialActionDeck ?? const TextActionDeck()
      ..openings.clear()
      ..openings.addAll(
        s.allOpenings.map((x) => RpOpening(lines: [RpBeat(text: x)])),
      );
    final dir = await storage.resolveScenarioStageAssetsDir(s.id);
    for (final actor in s.stageEntities) {
      await addActor(doc, actor, dir);
    }
    for (final bg in s.stageBackdrops) {
      doc.backgrounds.add(
        bg.copyWith(fileName: await copyAsset(dir, bg.fileName)),
      );
    }
    if (s.linkedLoreGroupId != null && mounted) {
      for (final item
          in ref
              .read(textStudioControllerProvider)
              .lorebooks
              .where((e) => e.groupId == s.linkedLoreGroupId)) {
        doc.lore.add(item.copyWith(clearGroupId: true, clearStoryId: true));
      }
    }
    return doc;
  }

  Future<String?> art(RpProject project) async {
    final id = 'rp:${project.id}';
    String? applied;
    final nav = Navigator.of(context, rootNavigator: true);
    await openArtDesk(
      context,
      artDesk(
        context,
        library,
        leave: (_) {
          ref.read(artFocusProvider.notifier).state = id;
          widget.openGeneration();
        },
        adopt: (job) {
          if (job.project != id || job.delivered == null) return false;
          applied = '${job.delivered}.png';
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (nav.mounted) nav.pop();
          });
          return true;
        },
      ),
      id,
    );
    return applied;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(textStudioControllerProvider);
    final l = context.l10n;
    if (classic) {
      return Column(
        children: [
          WindowHeader(
            dragBackground: true,
            child: Align(
              alignment: Alignment.centerLeft,
              child: UiBtn(
                key: const Key('stage-back'),
                onTap: () {
                  ref.read(gameProjectIdProvider.notifier).state = null;
                  setState(() => classic = false);
                },
                tone: UiBtnTone.ghost,
                children: [
                  const UiGlyph(UiGlyphs.arrowLeft),
                  Text(l.stageRpBack),
                ],
              ),
            ),
          ),
          Expanded(child: widget.legacy),
        ],
      );
    }
    try {
      selected ??= library.rpDrafts().firstOrNull?.id;
      opened ??=
          (selected == null ? null : library.rpDraft(selected!)) ??
          (project: RpProject(title: l.stageRpName), revision: 0);
    } on Object catch (e) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${l.gwUnreadableProjects} · $e'),
            UiBtn(
              onTap: () => setState(() {
                selected = null;
                opened = (
                  project: RpProject(title: l.stageRpName),
                  revision: 0,
                );
              }),
              children: [Text(l.stageRpNew)],
            ),
          ],
        ),
      );
    }
    return RpWorkshop(
      initial: opened!,
      list: library.rpDrafts,
      read: library.rpDraft,
      save: library.saveRpDraft,
      published: (id) => library.rpListing(id)?.listed == true,
      publish: (doc, v) async => (await library.publishRp(doc, v)).edition,
      workId: (id) {
        if (selected != id && mounted) {
          setState(() => selected = id);
        } else {
          selected = id;
        }
      },
      attachDesigner: (binding) => buffer.active = binding,
      designerButton: (id, expanded, onPressed) => _RpDesignerToggle(
        docId: id,
        expanded: expanded,
        onPressed: onPressed,
      ),
      designerSidebar: (id, close) => TextAgentWiring(
        key: ValueKey('rp-designer-$id'),
        rpProject: id,
        onClose: close,
      ),
      legacy: () {
        ref.read(gameProjectIdProvider.notifier).state = null;
        setState(() {
          opened = null;
          classic = true;
        });
      },
      library: () => ref.read(textStudioSubPageProvider.notifier).state =
          TextStudioSubPage.games,
      sources: sources(state),
      templates: state.customScenarios
          .where((s) => s.mode == TextStoryMode.adventure)
          .toList(),
      fromTemplate: template,
      prefs: state.readingPrefs,
      image: (name) => LazyBytesImage.file(library.rpMedia(name)),
      pickImage: (label) async {
        final path = await pickArtworkPath(context, label, contain: true);
        if (path == null) return null;
        final bytes = await compute(
          gameArtworkPixels,
          await File(path).readAsBytes(),
        );
        return '${await library.storeArtwork(bytes)}.png';
      },
      art: art,
      pickAudio: () async {
        final file = (await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['ogg', 'wav', 'mp3', 'flac', 'm4a'],
        ))?.files.singleOrNull?.path;
        if (file == null) return null;
        return TextCustomAudioEntry(
          id: rpId(),
          name: p.basenameWithoutExtension(file),
          fileName: await library.keepRpMedia(File(file), image: false),
          createdAt: DateTime.now(),
        );
      },
      stop: stop,
      sound: play,
      trial: (doc, opening) => _rehearse(doc, opening),
    );
  }
}

/// Watches the RP designer badge lazily: stays zero-cost until the user opens
/// the sidebar for [docId] (or a session already exists), then keeps the 小水滴
/// badge reactive even after the sidebar is collapsed during a background turn.
class _RpDesignerToggle extends ConsumerWidget {
  const _RpDesignerToggle({
    required this.docId,
    required this.expanded,
    required this.onPressed,
  });

  final String docId;
  final bool expanded;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final badge = expanded || ref.exists(rpDesignerControllerProvider(docId))
        ? ref.watch(rpDesignerToggleBadgeProvider(docId))
        : AgentToggleBadge.none;
    return AgentToggleButton(
      key: const Key('stage-designer-toggle'),
      expanded: expanded,
      badge: badge,
      tooltip: context.l10n.gwDesign,
      onPressed: onPressed,
    );
  }
}
