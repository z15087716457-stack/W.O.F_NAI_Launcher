import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/utils/localization_extension.dart';
import '../../data/models/text_studio/text_studio_models.dart';
import '../../data/models/writing_studio/writing_studio_models.dart';
import '../../data/services/text_studio_storage_service.dart';
import '../providers/text_studio/text_studio_provider.dart';
import '../providers/writing_studio/writing_studio_provider.dart';
import '../ui/kit/ui_studio_dialog.dart';
import '../ui/text_studio/story_report.dart';

/// Tests substitute the native chooser only. Real file IO and story storage
/// remain the same from both the game library and the original archive.
typedef StoryFiles = ({
  Future<String?> Function() open,
  Future<String?> Function(String name) save,
});

final storyFilesProvider = Provider<StoryFiles>(
  (_) => (
    open: () async {
      final chosen = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['story', 'scenario', 'json', 'txt', 'md'],
      );
      return chosen?.files.single.path;
    },
    save: (name) => FilePicker.platform.saveFile(
      fileName: name,
      type: FileType.custom,
      allowedExtensions: const ['story', 'json'],
    ),
  ),
);

void openStoryWorkbench(
  WidgetRef ref,
  TextStoryEngine engine,
  TextStoryMode mode,
) {
  final writing =
      engine == TextStoryEngine.officialNai && mode == TextStoryMode.story;
  ref.read(textStudioSubPageProvider.notifier).state = writing
      ? TextStudioSubPage.writing
      : TextStudioSubPage.stories;
  if (writing) {
    unawaited(
      ref
          .read(writingStudioControllerProvider.notifier)
          .setEngineMode(WritingEngineMode.nai),
    );
  }
}

Future<void> importStoryFile(WidgetRef ref, {required bool adventure}) async {
  final context = ref.context, l = context.l10n;
  final controller = ref.read(textStudioControllerProvider.notifier);
  final report = StoryTransferReport();
  TextStory? story;
  void failure(String message) {
    if (context.mounted) showStudioNotice(context, message);
  }

  try {
    final path = await ref.read(storyFilesProvider).open();
    if (path == null || !context.mounted) return;
    final raw = await File(path).readAsString();
    if (!context.mounted) return;
    if (!ref.read(textStudioControllerProvider).loaded) {
      return failure(l.textStudio_storyReadFailed);
    }
    final ext = p.extension(path).toLowerCase();
    if (ext == '.txt' || ext == '.md') {
      if (raw.trim().isEmpty) return failure(l.rpInvalidStory);
      story = controller.createStory(
        mode: adventure ? TextStoryMode.adventure : TextStoryMode.story,
        engine: adventure
            ? TextStoryEngine.thirdParty
            : TextStoryEngine.officialNai,
        title: p.basenameWithoutExtension(path),
        opening: raw,
      );
    } else {
      story = await controller.importStoryBundleJson(raw, report: report);
    }
  } on FileSystemException {
    return failure(l.gwShareReadError);
  } on PlatformException {
    return failure(l.gwShareReadError);
  } on FormatException {
    return failure(l.rpInvalidStory);
  } on TypeError {
    // Old story and scenario fields are untyped JSON.
    return failure(l.rpInvalidStory);
  }
  if (!context.mounted) return;
  if (story == null) return failure(l.rpInvalidStory);
  openStoryWorkbench(ref, story.engine, story.mode);
  if (report.unavailable.isNotEmpty) {
    await showStoryReport(context, report.unavailable, exporting: false);
  }
}

Future<void> exportStoryFile(WidgetRef ref) async {
  final context = ref.context, l = context.l10n;
  final story = ref.read(textStudioControllerProvider).activeStory;
  if (story == null) return;
  final name = story.title.replaceAll(RegExp(r'[\/:*?"<>|]'), '_');
  final report = StoryTransferReport();
  final files = ref.read(storyFilesProvider);
  try {
    final json = await ref
        .read(textStudioControllerProvider.notifier)
        .exportActiveStoryBundleJson(report: report);
    if (json == null || !context.mounted) return;
    final path = await files.save('$name.story');
    if (path == null) return;
    await File(path).writeAsString(json, flush: true);
    if (!context.mounted) return;
    if (report.unavailable.isEmpty) {
      showStudioNotice(
        context,
        '${l.textStudio_exportStory} · ${p.basename(path)}',
      );
    } else {
      await showStoryReport(context, report.unavailable, exporting: true);
    }
  } on FileSystemException {
    if (context.mounted) showStudioNotice(context, l.gwShareWriteError);
  } on PlatformException {
    if (context.mounted) showStudioNotice(context, l.gwShareWriteError);
  }
}
