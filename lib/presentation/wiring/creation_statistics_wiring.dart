import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/localization_extension.dart';
import '../../data/models/creation_statistics.dart';
import '../../data/models/text_studio/text_studio_models.dart';
import '../../data/services/writing_studio_service.dart';
import '../providers/writing_studio/writing_studio_provider.dart';
import '../ui/creation_statistics/creation_view.dart';
import '../../data/services/work_library_service.dart';
import '../providers/work_library_provider.dart';
import '../providers/tips_provider.dart';
import '../ui/kit/ui_colors.dart';
import '../ui/kit/ui_progress.dart';
import '../ui/kit/ui_studio_dialog.dart';

class CreationStatisticsWiring extends ConsumerStatefulWidget {
  const CreationStatisticsWiring({super.key, required this.stories});
  final List<TextStory> stories;
  @override
  ConsumerState<CreationStatisticsWiring> createState() =>
      _CreationStatisticsWiringState();
}

class _CreationStatisticsWiringState
    extends ConsumerState<CreationStatisticsWiring> {
  late Future<CreationStatistics> scan = _scan();
  Future<CreationStatistics> _scan() async {
    final journal = ref.read(tipJournalProvider);
    final games = ref.read(workLibraryProvider).gameTurns();
    final stories = widget.stories;
    final writing = await ref
        .read(writingStudioServiceProvider)
        .loadCreationStatistics();
    journal.manuscript(writing.books.fold(0, (sum, book) => sum + book.words));
    return writing.withStories(stories, gameTurns: games);
  }

  @override
  void didUpdateWidget(covariant CreationStatisticsWiring oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stories != widget.stories) scan = _scan();
  }

  void _refresh() => setState(() => scan = _scan());
  Future<void> _export(String filename, List<int> bytes) async {
    final l = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final path = await FilePicker.platform.saveFile(
        fileName: filename,
        type: FileType.custom,
        allowedExtensions: [filename.split('.').last],
      );
      if (path == null) return;
      await File(path).writeAsBytes(bytes, flush: true);
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text('${l.csSaved} · $path')));
      }
    } on Exception catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('${l.common_error} · $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Material(
    color: context.ui.page,
    child: FutureBuilder<CreationStatistics>(
      future: scan,
      builder: (context, s) {
        if (s.hasError) {
          return Center(
            child: StudioDialogBtn(
              label: '${context.l10n.common_retry} · ${s.error}',
              onPressed: _refresh,
            ),
          );
        }
        if (!s.hasData) {
          return const Center(
            child: SizedBox(width: 150, child: UiProgressBar()),
          );
        }
        final journal = ref.read(tipJournalProvider);
        return CreationView(
          wordMilestone: journal.words,
          publishedGame: journal.publishedGame,
          data: s.requireData,
          today: DateTime.now(),
          onRefresh: _refresh,
          onExport: _export,
          busy: s.connectionState == ConnectionState.waiting,
        );
      },
    ),
  );
}
