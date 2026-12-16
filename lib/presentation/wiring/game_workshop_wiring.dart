import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import 'package:flutter/material.dart';
import 'game_examples.dart';
import 'world_shelf_wiring.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/localization_extension.dart';
import '../../core/utils/file_explorer_utils.dart';
import '../../data/models/game_project.dart';
import '../../data/services/game_designer.dart';
import '../../core/nai_agent/agent_tool.dart';
import '../../data/models/text_studio/text_studio_models.dart';
import '../providers/text_studio/text_studio_provider.dart';
import '../providers/tips_provider.dart';
import '../ui/kit/ui_studio_dialog.dart';
import '../ui/text_studio/branch_game_dialog.dart';
import '../../data/services/work_library_service.dart';
import '../providers/work_library_provider.dart';
import '../router/app_router.dart';
import '../widgets/bridge/bridge_takeover.dart';
import '../ui/game_workshop/design_contract.dart';
import '../ui/game_workshop/trial_desk.dart';
import 'nai_agent/game_designer_wiring.dart';
import '../providers/game_workshop/game_task_provider.dart';
import 'nai_agent/text_agent_wiring.dart';
import '../ui/game_workshop/game_workshop_view.dart';
import 'library_image.dart';
import 'art_desk_wiring.dart';
import 'game_program_viewport.dart';
import 'game_exchange_wiring.dart';
import 'game_sounds_wiring.dart';
import 'orbit_style_wiring.dart';

class GameWorkshopWiring extends ConsumerStatefulWidget {
  const GameWorkshopWiring({
    super.key,
    this.openGeneration,
    this.openBook,
    this.openTemplates,
    this.editingOpening = false,
  });
  final VoidCallback? openTemplates;
  final bool editingOpening;
  final ValueChanged<String>? openBook;
  final VoidCallback? openGeneration;
  @override
  ConsumerState<GameWorkshopWiring> createState() => _GameWorkshopWiringState();
}

class _GameWorkshopWiringState extends ConsumerState<GameWorkshopWiring> {
  final unreadable = <String>[];
  late final drafts = ref
      .read(workLibraryProvider)
      .drafts(onUnreadable: unreadable.add);
  Future<List<GameDocument>> _readReferences(WorkLibraryService library) async {
    const images = {'png', 'jpg', 'jpeg', 'webp'};
    final selection = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: ['md', 'txt', 'json', 'lorebook', ...images],
    );
    final result = <GameDocument>[];
    if (selection == null) return result;
    for (final file in selection.files) {
      if (file.path == null) continue;
      final bytes = await File(file.path!).readAsBytes();
      final image = images.contains(file.extension?.toLowerCase());
      result.add(
        GameDocument(
          const Uuid().v4(),
          file.name,
          text: image ? '' : utf8.decode(bytes, allowMalformed: true),
          art: image ? await library.storeArtwork(bytes) : null,
        ),
      );
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(workLibraryProvider);
    final buffer = ref.read(workshopBufferProvider);
    return GameWorkshopView(
      openTemplates: widget.openTemplates,
      editingOpening: widget.editingOpening,
      projects: drafts,
      storage: WorkshopStorage(
        files: library.projectFiles,
        pageOrder: library.pageOrder,
        setPageOrder: library.setPageOrder,
        recycle: library.recycleDraft,
        restore: library.restoreDraft,
        recycled: library.recycledDrafts,
        split: (library.preference('workshop.split') ?? 42) / 100,
        setSplit: (v) =>
            library.setPreference('workshop.split', (v * 100).round()),
        reveal: (file) => file is Directory
            ? FileExplorerUtils.openDirectory(file.path)
            : FileExplorerUtils.revealFile(file.path),
        pick: () async {
          final picked = await FilePicker.platform.pickFiles(
            allowMultiple: true,
          );
          return [
            for (final path
                in picked?.paths.whereType<String>() ?? const <String>[])
              File(path),
          ];
        },
      ),
      unreadable: unreadable,
      shelf: worldShelf(context, ref, openBook: widget.openBook),
      trials: TrialDesk(
        all: library.trials,
        load: library.trial,
        save: library.saveTrial,
        updates: library.trialChanges,
        reports: library.trialReports,
        capture: library.storeArtwork,
        inspect: (p) => ref.read(gameDesignerToolsProvider(p.id)).inspect(p),
        run: (p, params) {
          final stop = NaiAgentCancellation();
          final designer = ref.read(gameDesignerToolsProvider(p.id));
          return (result: designer.trial(p, params, stop), cancel: stop.cancel);
        },
        contact: (t, feedback) async {
          final l = context.l10n;
          final ctrl = ref.read(gameDesignerControllerProvider(t.game.id));
          await ctrl.ready;
          final current = ctrl.selected;
          if (!ctrl.initialized ||
              current == null ||
              current.composer.text.isNotEmpty) {
            return;
          }
          final note = feedback ? t.issues.last.note : t.goal;
          await ctrl.saveComposer(
            [
              feedback ? l.gwInspectContext : l.gwInspectControl,
              if (note.isNotEmpty) note,
            ].join('\n'),
          );
        },
      ),
      art: artDesk(
        context,
        library,
        applied: (p) => buffer.active?.replace(p),
        leave: widget.openGeneration == null
            ? null
            : (id) {
                ref.read(gameProjectIdProvider.notifier).state = id;
                ref.read(artFocusProvider.notifier).state = id;
                widget.openGeneration!();
              },
      ),
      storyLink: (id) {
        if (!ref
            .read(textStudioControllerProvider)
            .stories
            .any((s) => s.id == id)) {
          return null;
        }
        return () {
          final controller = ref.read(textStudioControllerProvider.notifier);
          if (ref.read(textStudioControllerProvider).activeStoryId != id) {
            controller.selectStory(id);
          }
          ref.read(textStudioSubPageProvider.notifier).state =
              TextStudioSubPage.stories;
        };
      },
      designer: WorkshopDesigner(
        attach: (binding) => buffer.active = binding,
        baseTokens: estimateTextTokens(GameDesigner.instruction),
        models: ref.read(designerLaunchProvider),
        team: (id) {
          final manager = ref.read(gameDesignerToolsProvider(id)).tasks!;
          return (meter: manager.meter, authorize: manager.authorize);
        },
        examples: workshopSamples(library),
        templates: library.panelTemplates,
        saveTemplate: library.saveTemplate,
        removeTemplate: library.removeTemplate,
        configure: () => context.go('${AppRoutes.settings}?section=models'),
        sidebar: (id, close, surface, blind) => TextAgentWiring(
          concealReplies: blind,
          surface: surface,
          key: ValueKey(id),
          designProject: id,
          onClose: close,
        ),
        create: (id, request) =>
            beginDesign(ref.read(gameDesignerControllerProvider(id)), request),
        references: () => _readReferences(library),
        latest: library.lastDesign,
        undo: library.undoDesign,
      ),
      surface: ref.watch(programSurfaceProvider),
      sounds: ref.watch(gameSoundsProvider),
      importFile: () => programFile(context),
      exportFile: (p) => programFile(context, p),
      copyTakeover: (p) => copyBridgeTakeover(
        context,
        ref,
        project: (scope: 'game', id: p.id, world: ''),
        contextText: p.title.isEmpty ? context.l10n.gwTitle : p.title,
      ),
      initial: ref.read(gameProjectIdProvider),
      select: (id) => ref.read(gameProjectIdProvider.notifier).state = id,
      orbit: orbitActions(context, () => ref.read(workLibraryProvider)),
      save: library.saveDraft,
      artwork: (id) => FileImage(library.artwork(id)),
      attach: () async {
        final l = context.l10n;
        try {
          final bytes = await pickLibraryImage(context);
          if (bytes == null || !mounted) return null;
          return await library.storeArtwork(bytes);
        } on Object catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l.gallery_readImageFailed(e.toString()))),
            );
          }
          return null;
        }
      },
      share: (p) => shareGame(context, ref, p),
      isGameListed: library.isGameListed,
      publish: (p) {
        try {
          final work = library.publishGame(p);
          ref.read(tipJournalProvider).published(game: true);
          return work;
        } on FileSystemException {
          return null;
        }
      },
    );
  }
}

Future<bool> gameReady(WorkLibraryService library, GameProject project) async {
  try {
    library.checkGameArt(project);
    if (project.program case final script?) {
      final result = await rehearseGameProgram(
        script,
        const [],
        NaiAgentCancellation(),
      );
      return result['played'] == true;
    }
    return true;
  } on Exception {
    return false;
  }
}

Future<void> openBranchGame(
  BuildContext context,
  WidgetRef ref,
  TextStory story,
) async {
  final library = ref.read(workLibraryProvider);
  final studio = ref.read(textStudioControllerProvider);
  final controller = ref.read(textStudioControllerProvider.notifier);
  final projects = library.drafts();
  // An RP draft belongs to its conversation. Regular projects can supply a
  // reusable game without copying another conversation's private design.
  final others = {
    for (final other in studio.stories)
      if (other.id != story.id) other.id,
  };
  final design = await showStudioDialog<bool>(
    context: context,
    builder: (_) => BranchGameDialog(
      story: story,
      designer: (
        models: ref.read(designerLaunchProvider),
        decline: controller.declineGame,
        start: (scope, brief, model) {
          final stop = NaiAgentCancellation();
          return (
            cancel: stop.cancel,
            result: commissionBranch(
              scope: scope,
              brief: brief,
              model: model,
              run: ref.read(gameTaskRunnerProvider(story.id)),
              rehearse: ref.read(gameRehearsalProvider),
              stop: stop,
            ),
          );
        },
      ),
      drafts: projects
          .where((d) => d.playable && !others.contains(d.id))
          .toList(),
      commit: controller.playOnBranch,
      surface: ref.read(programSurfaceProvider),
      sounds: ref.read(gameSoundsProvider),
      artwork: (id) => FileImage(library.artwork(id)),
      ready: (project) => gameReady(library, project),
    ),
  );
  if (design != true || !context.mounted) return;
  if (!library.ensureStoryDraft(story)) {
    showStudioNotice(context, context.l10n.gwUnreadableProjects);
    return;
  }
  ref.read(gameProjectIdProvider.notifier).state = story.id;
  ref.read(textStudioSubPageProvider.notifier).state =
      TextStudioSubPage.workshop;
}
