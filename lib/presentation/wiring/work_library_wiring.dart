import 'dart:io' show FileSystemException;
import 'lazy_bytes_image.dart';
import 'dart:math' show Random;
import '../ui/work_library/rp_start.dart';
import 'rp_journal.dart';
import 'rp_playback.dart';
import '../../data/services/text_studio_soundscape_engine.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/localization_extension.dart';
import '../../data/models/text_studio/text_studio_models.dart';
import '../../data/models/work_library.dart';
import '../../data/models/game_project.dart';
import '../../data/models/writing_studio/writing_studio_models.dart';
import '../../data/services/work_library_service.dart';
import '../../data/services/text_studio_storage_service.dart';
import '../providers/text_studio/text_studio_provider.dart';
import '../providers/work_library_provider.dart';
import '../providers/writing_studio/writing_studio_provider.dart';
import '../ui/kit/ui_progress.dart';
import '../ui/text_studio/text_worldline_dialog.dart';
import '../ui/work_library/library_actions.dart';
import '../ui/work_library/work_library_view.dart';
import 'game_workshop_wiring.dart';
import 'library_image.dart';
import 'art_desk_wiring.dart';
import '../ui/game_workshop/art_desk.dart';
import 'game_program_viewport.dart';
import 'game_exchange_wiring.dart';
import 'story_exchange_wiring.dart';
import 'game_sounds_wiring.dart';
import 'orbit_style_wiring.dart';

class WorkLibraryWiring extends ConsumerStatefulWidget {
  const WorkLibraryWiring({
    super.key,
    required this.books,
    this.openGeneration,
  });
  final VoidCallback? openGeneration;
  final bool books;

  @override
  ConsumerState<WorkLibraryWiring> createState() => _WorkLibraryWiringState();
}

class _WorkLibraryWiringState extends ConsumerState<WorkLibraryWiring> {
  ({bool loaded, List<TextStory> stories, String? pending})? _indexed;

  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  void _go(TextStudioSubPage page) {
    ref.read(textStudioSubPageProvider.notifier).state = page;
  }

  Future<void> _openSource(LibraryWork work) async {
    final missing = context.l10n.wlUnavailable;
    final controller = ref.read(writingStudioControllerProvider.notifier);
    final writing = ref.read(writingStudioServiceProvider);
    await controller.ensureLoaded();
    if (!mounted) return;
    final entry = ref
        .read(writingStudioControllerProvider)
        .projects
        .where((p) => p.id == work.source.project)
        .firstOrNull;
    if (entry == null) return _message(missing);
    try {
      final snapshot = await writing.inspectWorkspace(entry);
      final name = snapshot.worldForSource(work.source);
      if (name == null) return _message(missing);
      final verified = await writing.inspectWorkspace(entry, world: name);
      if (!mounted) return;
      if (verified.source != work.source) return _message(missing);
      await controller.selectProject(entry.id);
      await controller.selectWorld(name);
      if (!mounted) return;
      if (ref.read(writingStudioControllerProvider).snapshot?.source !=
          work.source) {
        return _message(missing);
      }
      await controller.setEngineMode(WritingEngineMode.pi);
      if (mounted) _go(TextStudioSubPage.writing);
    } on FileSystemException {
      _message(missing);
    }
  }

  Future<void> _pickArt(String id, LibraryArt slot, bool reset) async {
    final library = ref.read(workLibraryProvider);
    if (reset) return library.setArt(id, slot, null);
    final error = context.l10n.wlInvalidImage;
    try {
      final bytes = await pickJacketImage(context, slot);
      if (!mounted || bytes == null) return;
      library.setArt(id, slot, bytes);
    } on Object catch (e) {
      _message('$error · $e');
    }
  }

  bool _entering = false;
  Future<void> _host(LibraryWork work, String? saved, bool director) async {
    if (_entering) return;
    final current = ref.read(textStudioControllerProvider);
    if (current.generating || current.compacting) {
      return _message(context.l10n.wlWorldlineBusy);
    }
    final library = ref.read(workLibraryProvider);
    final controller = ref.read(textStudioControllerProvider.notifier);
    if (work.stageRp && saved == null) {
      final options = controller.availableModels.where((m) => !m.isOfficialNai);
      if (options.isEmpty) {
        return _message(context.l10n.textStudio_noThirdPartyModelsHint);
      }
      final model =
          options
              .where(
                (m) =>
                    m.providerId == current.activeStory?.providerId &&
                    m.modelId == current.activeStory?.modelId,
              )
              .firstOrNull ??
          options.first;
      _entering = true;
      try {
        final doc = library.rpEdition(work);
        final awards = library.rpAwards(work.id);
        final available = [
          for (final i in Iterable<int>.generate(doc.openings.length))
            if (doc.unlocked(i, awards)) i,
        ];
        if (available.isEmpty) {
          _message(context.l10n.rpwLocked);
          return;
        }
        final i = switch (doc.rules['startMode']) {
          'pick'
              when available.length > 1 ||
                  doc.openings.indexed.any(
                    (pair) =>
                        !available.contains(pair.$1) &&
                        pair.$2.options['locked'] != 'hidden',
                  ) =>
            await pickRpOpening(
              context,
              doc,
              available,
              (f) => LazyBytesImage.file(library.rpMedia(f)),
            ),
          'random' => available[Random().nextInt(available.length)],
          _ =>
            available.contains(doc.defaultOpening)
                ? doc.defaultOpening
                : available.first,
        };
        if (!mounted || i == null) return;
        final initial = doc.resolveOpening(i);
        final options = initial.openings[i].options;
        if (['name', 'free', 'roles'].contains(options['identity'])) {
          final identity = await pickRpIdentity(
            context,
            initial,
            options,
            current.personas,
          );
          if (!mounted || identity == null) return;
          final fields = rpMap(doc.openings[i].options['overrides']);
          doc.openings[i].options['overrides'] = {
            ...fields,
            'player': identity,
          };
        }
        final carry = rpStrings(options['carry']);
        if (doc.rules['inherit'] == true && carry.isNotEmpty) {
          final sources = current.stories
              .where(
                (s) =>
                    s.timeline.origin?.work == work.id && s.rp.data.isNotEmpty,
              )
              .toList();
          if (sources.isNotEmpty) {
            final source = await pickRpSource(context, sources);
            if (!mounted || source == null) return;
            if (source.isNotEmpty) {
              final from = sources.firstWhere((s) => s.id == source);
              doc.inheritFrom(i, from, work: work.id);
            }
          }
        }
        if (!mounted || library.rpListing(doc.id)?.edition != work.edition) {
          return;
        }
        final session = await library.prepareRp(
          doc,
          opening: i,
          storage: ref.read(textStudioStorageServiceProvider),
          origin: (work: work.id, edition: work.edition),
          model: model,
        );
        if (!mounted) return;
        await controller.installRpSession(session.story, session.lore);
        library.rememberRp(
          work.id,
          'opening',
          doc.openings[i].id,
          session.story.id,
          TextWorldline.key(session.story.blocks.first),
        );
        if (!mounted) return;
      } on Object catch (e) {
        if (mounted) _message('${context.l10n.rpGameError} · $e');
        return;
      } finally {
        _entering = false;
      }
    } else if (saved == null) {
      final game = library.publishedGame(work);
      final ready = await gameReady(library, game);
      if (!mounted) return;
      if (!ready) {
        _message(context.l10n.rpGameError);
        return;
      }
      final opening = game.scene(game.entry)?.body ?? game.description;
      final story = controller.createStory(
        mode: TextStoryMode.adventure,
        engine: TextStoryEngine.thirdParty,
        title: work.title,
        openingPlayer: game.world?.protagonist?.name,
        opening: opening.trim().isEmpty ? work.title : opening,
        origin: (work: work.id, edition: work.edition),
      );
      final session = GameSession.preview(game);
      controller.playOnBranch(
        story,
        '${context.l10n.rpGameStarted} · ${session.receipt}',
        session,
        director: director,
      );
    } else if (ref.read(textStudioControllerProvider).activeStoryId != saved) {
      controller.selectStory(saved);
    }
    library.touch(work.id);
    library.setPreference('host.${work.id}', 1);
    final showRecap =
        work.stageRp &&
        saved != null &&
        current.stories.any(
          (s) =>
              s.id == saved &&
              DateTime.now().difference(s.updatedAt).inDays >= 3,
        ) &&
        library.preference('recap.${work.id}') != 0;
    if (showRecap && mounted) {
      await openRpJournal(context, controller);
      if (!mounted) return;
    }
    _go(TextStudioSubPage.stories);
  }

  Future<void> _inspectStory(
    LibraryWork work,
    TextStory story,
    bool album,
  ) async {
    final state = ref.read(textStudioControllerProvider);
    if (state.generating || state.compacting) {
      return _message(context.l10n.wlWorldlineBusy);
    }
    final controller = ref.read(textStudioControllerProvider.notifier);
    final enter = await showStoryWorldline(
      context,
      story,
      (
        viewing: controller.viewWorldline,
        mark: controller.markWorldline,
        resume: controller.continueWorldline,
      ),
      orbit: orbitActions(context, () => ref.read(workLibraryProvider)),
      fromLibrary: true,
      startAlbum: album,
    );
    if (!mounted || !enter) return;
    if (work.edition == 0) {
      _adventure(work);
    } else {
      await _host(work, story.id, false);
    }
  }

  void _adventure([LibraryWork? work]) {
    final state = ref.read(textStudioControllerProvider);
    if (!state.loaded) return;
    final controller = ref.read(textStudioControllerProvider.notifier);
    if (work == null) {
      controller.startStandardRp(context.l10n.wlNewAdventure);
    } else {
      if (!state.stories.any((s) => s.id == work.source.project)) return;
      if (state.activeStoryId != work.source.project) {
        controller.selectStory(work.source.project);
      }
      ref.read(workLibraryProvider).touch(work.id);
    }
    _go(TextStudioSubPage.stories);
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(workLibraryProvider);
    final books = widget.books;
    final state = books
        ? null
        : ref.watch(
            textStudioControllerProvider.select(
              (s) => (
                loaded: s.loaded,
                stories: s.stories,
                pending: s.generating ? s.activeStoryId : null,
              ),
            ),
          );
    if (state != null && !state.loaded) {
      return Semantics(
        label: context.l10n.wlGames,
        child: const Center(
          child: SizedBox(width: 92, child: UiProgressBar(height: 2)),
        ),
      );
    }
    final stories = {
      for (final s in state?.stories ?? const <TextStory>[]) s.id: s,
    };
    return WorkLibraryView(
      key: ValueKey(books),
      sourceRevision: state,
      books: books,
      actions: LibraryActions(
        load: () {
          if (books) return library.list(WorkKind.book, includeHidden: true);
          if (_indexed != state) {
            library.indexAdventures(
              stories.values.where((s) => s.id != state?.pending),
            );
            _indexed = state;
          }
          return library
              .list(WorkKind.adventure, includeHidden: true)
              .where(
                (w) => w.edition > 0 || stories.containsKey(w.source.project),
              )
              .toList();
        },
        artwork: (id) => FileImage(library.artwork(id)),
        jacket: library.jacket,
        banner: library.banner,
        changeArt: _pickArt,
        commission: !books
            ? null
            : (id) => openArtDesk(
                context,
                artDesk(
                  context,
                  library,
                  applied: (_) {},
                  leave: widget.openGeneration == null
                      ? null
                      : (key) {
                          ref.read(artFocusProvider.notifier).state = key;
                          widget.openGeneration!();
                        },
                ),
                'shelf:$id',
              ),
        overlay: library.setOverlay,
        favorite: library.setFavorite,
        listed: library.setListed,
        group: library.setGroup,
        imprint: library.setImprint,
        getOption: library.preference,
        setOption: library.setPreference,
        openBook: library.openBook,
        chapterText: library.chapterText,
        remember: library.remember,
        bookmark: library.bookmark,
        start: library.startGame,
        resume: library.resumeGame,
        visit: library.visitGame,
        story: (id) => stories[id],
        inspectStory: _inspectStory,
        plays: library.plays,
        orbit: orbitActions(context, () => ref.read(workLibraryProvider)),
        advance: library.advance,
        adjustPanel: library.adjustPanel,
        advanceProgram: library.advanceProgram,
        surface: ref.watch(programSurfaceProvider),
        sounds: ref.watch(gameSoundsProvider),
        annotate: library.annotate,
        onCollection: (w) async {
          final audio = RpPlayback(
            context,
            library,
            ref.read(textSoundscapeControllerProvider.notifier),
          );
          try {
            await showRpCollection(
              context,
              library.rpEdition(w),
              library.rpAwards(w.id),
              (f) => LazyBytesImage.file(library.rpMedia(f)),
              ref.read(textStudioControllerProvider).readingPrefs,
              audio.play,
              audio.stop,
            );
          } finally {
            audio.stop();
          }
        },
        onSource: (w) {
          if (books) {
            _openSource(w);
            return;
          }
          if (w.edition == 0 &&
              !library.ensureStoryDraft(stories[w.source.project]!)) {
            return _message(context.l10n.gwUnreadableProjects);
          }
          ref.read(gameProjectIdProvider.notifier).state = w.stageRp
              ? 'rp:${w.source.project}'
              : w.source.project;
          _go(TextStudioSubPage.workshop);
        },
        hosted: (work) {
          final game = work.stageRp ? null : library.publishedGame(work);
          final sessions =
              stories.values
                  .where((s) => s.timeline.origin?.work == work.id)
                  .toList()
                ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
          final ctrl = ref.read(textStudioControllerProvider.notifier);
          final selected = ref.read(textStudioControllerProvider).activeStory;
          final visits =
              [
                for (final (i, s) in sessions.indexed)
                  (
                    id: s.id,
                    edition: s.timeline.origin!.edition,
                    number: i + 1,
                  ),
              ]..sort((a, b) {
                if (a.id == selected?.id) return b.id == a.id ? 0 : -1;
                if (b.id == selected?.id) return 1;
                return stories[b.id]!.updatedAt.compareTo(
                  stories[a.id]!.updatedAt,
                );
              });
          final available = ctrl.availableModels.where((m) => !m.isOfficialNai);
          final model =
              available.isNotEmpty &&
                  selected != null &&
                  selected.isThirdPartyEngine
              ? ctrl.resolveModelOption(selected)
              : available.firstOrNull;
          return (
            description: game?.description ?? work.imprint.synopsis,
            requiresHost: game?.requiresHost ?? true,
            enabled: game == null || game.direction != null || game.hasWorld,
            director: game?.direction?.cues.isNotEmpty == true,
            model: model?.displayName,
            sessions: visits,
          );
        },
        openHost: _host,
        onPlay: _adventure,
        importGame: () => importLibraryGame(context, ref),
        importStory: () => importStoryFile(ref, adventure: true),
        onArchives: () => _go(TextStudioSubPage.stories),
        onCreate: books
            ? () => _go(TextStudioSubPage.writing)
            : () => _adventure(),
      ),
    );
  }
}
