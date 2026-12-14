import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/nai_agent/agent_tool.dart';
import '../../core/utils/localization_extension.dart';
import '../../data/models/game_project.dart';
import '../../data/models/text_studio/text_studio_models.dart';
import '../../data/services/work_library_service.dart';
import '../providers/game_workshop/game_task_provider.dart';
import '../providers/text_studio/text_studio_provider.dart';
import '../providers/work_library_provider.dart';
import '../ui/kit/ui_studio_dialog.dart';
import '../ui/text_studio/story_art_dialog.dart';
import '../widgets/common/app_toast.dart';
import 'art_desk_wiring.dart';
import 'nai_agent/game_designer_wiring.dart';

/// Capture the prose version and the branch before opening any picker.
/// A generated image is just another candidate until the reader adopts it.
Future<void> openStoryArt(
  BuildContext context,
  WidgetRef ref,
  String blockId,
  VoidCallback openGeneration,
) async {
  final state = ref.read(textStudioControllerProvider);
  final story = state.activeStory;
  final index = story?.blocks.indexWhere((e) => e.id == blockId) ?? -1;
  if (story == null || index < 0 || state.generating) return;
  final block = story.blocks[index], l = context.l10n;
  final point = story.artPoint(block);
  final project = 'story:${story.id}';
  final target = '${point.branch}/${point.scene}';
  final controller = ref.read(textStudioControllerProvider.notifier);
  final library = ref.read(workLibraryProvider);
  final targets = {
    for (final step in story.blocks)
      '${TextWorldline.key(step)}/${point.scene}',
  };
  final art = library
      .artBriefs(project)
      .where((b) => targets.contains(b.target))
      .toList();
  var page = story.timeline.album.at(story, block);
  final description = story.cameraBrief(block);
  page = page
      .copyWith(
        title: page.title.isEmpty
            ? '${story.title} · ${index + 1}'
            : page.title,
        prompt: page.prompt.isEmpty ? description : page.prompt,
      )
      .offer([
        for (final b in art)
          for (final file in b.deliveries) library.artwork(file).path,
      ]);
  final model = controller.resolveModelOption(story);
  final provider = model.providerId;
  final run = ref.read(gameTaskRunnerProvider(story.id));
  NaiAgentCancellation? busy;
  final SceneArtist? artist = provider == null || model.isOfficialNai
      ? null
      : (
          name: model.displayName,
          compose: (String text) async {
            final stop = busy = NaiAgentCancellation();
            try {
              return await run(
                (
                  provider: provider,
                  id: model.modelId,
                  effort: story.params.reasoningEffort,
                ),
                'Compose a single still illustration from the visible moment supplied. Match the user language. Describe the framing, lighting, expressions, clothing and setting. No later events. Only the short visual brief, no other text.',
                text,
                stop,
              );
            } on Exception {
              return null;
            } finally {
              if (busy == stop) busy = null;
            }
          },
          cancel: () => busy?.cancel(),
        );
  void save() {
    controller.saveArt(point, page);
  }

  controller.viewWorldline(true);
  final projects = library.drafts();
  final buffer = ref.read(workshopBufferProvider);
  bool request = false, closed = false;
  await showStudioDialog<void>(
    context: context,
    builder: (_) => StoryArtDialog(
      page: page,
      artist: artist,
      suggest: story.timeline.album.suggestions,
      onSuggest: (v) => controller.suggestArt(story.id, v),
      onChange: (next) {
        page = next;
        if (closed) save();
      },
      projects: {for (final p in projects) p.id: p.title},
      promote: (id, path) {
        final file = File(path);
        if (!file.existsSync()) return false;
        buffer.flush(id);
        final draft = library.draft(id);
        final asset = path.split(Platform.pathSeparator).last.split('.').first;
        if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(asset) ||
            library.artwork(asset).path != path) {
          return false;
        }
        if (draft.documents.any((d) => d.art == asset)) return true;
        draft.documents.add(
          GameDocument(const Uuid().v4(), page.title, art: asset),
        );
        if (!library.applyDesign(draft, l.rpPhotoProject)) return false;
        buffer.active?.replace(draft);
        return true;
      },
      request: () {
        request = true;
      },
      pick: () async {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.image,
          allowMultiple: true,
        );
        final paths = <String>[];
        for (final item in result?.files ?? const <PlatformFile>[]) {
          try {
            final raw = item.bytes ?? await File(item.path!).readAsBytes();
            final data = await compute(gameArtworkPixels, raw);
            paths.add(library.artwork(await library.storeArtwork(data)).path);
          } on Exception {
            if (context.mounted) {
              AppToast.error(context, l.onlineGallery_imageUnavailable);
            }
          }
        }
        return paths;
      },
    ),
  );
  closed = true;
  controller.viewWorldline(false);
  save();
  for (final job in art) {
    if (job.delivered != null && !job.ready) library.closeBrief(job);
  }
  if (!request || !context.mounted) return;
  final draft = art
      .where((e) => e.delivered == null && e.note == page.prompt)
      .firstOrNull;
  if (draft == null) {
    library.requestArt(
      GameArtBrief(
        project: project,
        target: target,
        name: page.title,
        note: page.prompt,
        role: ArtRole.resource,
        width: 1216,
        height: 832,
      ),
    );
  }
  ref.read(artFocusProvider.notifier).state = project;
  openGeneration();
}
