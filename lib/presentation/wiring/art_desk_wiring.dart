import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../../core/utils/localization_extension.dart';
import '../../data/models/game_project.dart';
import '../../data/services/work_library_service.dart';
import '../providers/work_library_provider.dart';
import '../providers/text_studio/text_studio_provider.dart';
import '../ui/game_workshop/art_desk.dart';
import '../ui/gen/gen_page.dart';
import '../ui/kit/ui_colors.dart';
import '../utils/dropped_file_reader.dart';
import '../utils/internal_drag_protocol.dart';
import '../widgets/common/app_toast.dart';
import 'generation_history_actions.dart';

/// Keep alpha and the exact untrimmed registration canvas. Re-encode exported
/// pixels so generation prompts and source metadata do not travel with a game.
Uint8List gameArtworkPixels(Uint8List raw) {
  final frame = img.decodeImage(raw);
  if (frame == null) throw const FormatException('Image');
  final oriented = img.bakeOrientation(frame);
  final clean = img.Image.fromBytes(
    width: oriented.width,
    height: oriented.height,
    numChannels: 4,
    bytes: oriented.getBytes(order: img.ChannelOrder.rgba).buffer,
    order: img.ChannelOrder.rgba,
  );
  return img.encodePng(clean, singleFrame: true);
}

Future<Uint8List?> _file() async {
  final result = await FilePicker.platform.pickFiles(type: FileType.image);
  final file = result?.files.single;
  if (file == null) return null;
  return file.bytes ?? await File(file.path!).readAsBytes();
}

ArtDesk artDesk(
  BuildContext context,
  WorkLibraryService library, {
  ValueChanged<GameProject>? applied,
  bool Function(GameArtBrief)? adopt,
  ValueChanged<String>? leave,
  Uint8List Function()? current,
  bool onCanvas = false,
}) {
  Future<void> offer(
    GameArtBrief job,
    Future<Uint8List?> Function() load,
  ) async {
    final error = context.l10n.onlineGallery_imageUnavailable;
    try {
      final bytes = await load();
      if (bytes == null) return;
      final data = await compute(gameArtworkPixels, bytes);
      final image = await library.storeArtwork(data);
      library.reviseArt(job.id, (latest) => latest.offer(image));
    } on Exception {
      if (context.mounted) AppToast.error(context, error);
    }
  }

  return ArtDesk(
    events: library.artChanges,
    read: library.artBriefs,
    image: (id) => FileImage(library.artwork(id)),
    project: library.artSubject,
    create: library.requestArt,
    close: library.closeBrief,
    change: library.reviseArt,
    deliver: library.deliverArt,
    leave: leave,
    current: current != null,
    pick: (job, fromCanvas) =>
        offer(job, fromCanvas ? () async => current?.call() : _file),
    install: adopt != null
        ? (job, _) => adopt(job)
        : applied == null
        ? null
        : (job, revision) {
            final p = library.installArt(job, revision);
            if (p == null) return false;
            applied(p);
            return true;
          },
    drop: onCanvas || applied != null || adopt != null
        ? (job, expand, child) => _ArtDrop(
            expand: expand,
            monochrome: onCanvas,
            accept: job == null ? null : (load) => offer(job, load),
            child: child,
          )
        : null,
  );
}

final artFocusProvider = StateProvider<String?>((ref) => null);

class CanvasArtWiring extends ConsumerStatefulWidget {
  const CanvasArtWiring({super.key});
  @override
  ConsumerState<CanvasArtWiring> createState() => _CanvasArtWiringState();
}

class _CanvasArtWiringState extends ConsumerState<CanvasArtWiring> {
  (String?, String?, WorkLibraryService)? previous;
  late Widget tray;
  @override
  Widget build(BuildContext context) {
    final id = GenScope.of(context, GenAspect.canvas).data.canvas.info?.tileId;
    final library = ref.watch(workLibraryProvider),
        active = ref.watch(artFocusProvider);
    final next = (id, active, library);
    if (previous != next) {
      previous = next;
      tray = ArtTray(
        active: active,
        desk: artDesk(
          context,
          library,
          onCanvas: true,
          current: id == null
              ? null
              : () =>
                    ref.read(generationHistoryActionsProvider).image(id).bytes,
          leave: (project) {
            if (project.startsWith('story:')) {
              final story = project.substring(6);
              final state = ref.read(textStudioControllerProvider);
              if (state.stories.any((s) => s.id == story) &&
                  state.activeStory?.id != story) {
                ref
                    .read(textStudioControllerProvider.notifier)
                    .selectStory(story);
              }
              ref.read(textStudioSubPageProvider.notifier).state =
                  TextStudioSubPage.stories;
            } else if (project.startsWith('shelf:')) {
              ref.read(textStudioSubPageProvider.notifier).state =
                  TextStudioSubPage.novels;
            } else {
              ref.read(gameProjectIdProvider.notifier).state = project;
              ref.read(textStudioSubPageProvider.notifier).state =
                  TextStudioSubPage.workshop;
            }
            ref.read(studioWorkspaceModeProvider.notifier).state =
                StudioWorkspaceMode.text;
          },
        ),
      );
    }
    return tray;
  }
}

class _ArtDrop extends StatefulWidget {
  const _ArtDrop({
    required this.expand,
    required this.accept,
    required this.child,
    this.monochrome = false,
  });
  final VoidCallback expand;
  final Future<void> Function(Future<Uint8List?> Function())? accept;
  final Widget child;
  final bool monochrome;
  @override
  State<_ArtDrop> createState() => _ArtDropState();
}

class _ArtDropState extends State<_ArtDrop> {
  bool over = false;
  void hover(bool next) {
    if (over != next) setState(() => over = next);
  }

  @override
  Widget build(BuildContext context) => DropRegion(
    formats: Formats.standardFormats,
    hitTestBehavior: HitTestBehavior.opaque,
    onDropOver: (event) {
      if (!event.session.allowedOperations.contains(DropOperation.copy)) {
        return DropOperation.none;
      }
      widget.expand();
      if (widget.accept == null) return DropOperation.none;
      hover(true);
      return DropOperation.copy;
    },
    onDropLeave: (_) => hover(false),
    onPerformDrop: (event) async {
      hover(false);
      final accept = widget.accept;
      if (accept == null) return;
      // Internal selections use one native drag item. Its file export
      // represents only the leading thumbnail, even with multiple selections.
      final files = <String>{};
      final candidates = <Future<Uint8List?> Function()>[];
      for (final item in event.session.items) {
        final paths = galleryInternalDragPathsFromLocalData(item.localData);
        if (paths != null) {
          for (final file in paths) {
            if (files.add(file)) candidates.add(File(file).readAsBytes);
          }
        } else if (item.dataReader case final reader?) {
          final read = DroppedFileReader.capture(reader, logTag: 'ArtBrief');
          candidates.add(() async => (await read)?.bytes);
        }
      }
      // Capture every native stream before returning. Decode in the given
      // order so file size cannot change the selected candidate.
      unawaited(Future.forEach(candidates, accept));
    },
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: over && widget.monochrome
            ? context.ui.ink.withValues(alpha: context.ui.dark ? .07 : .05)
            : null,
        border: over
            ? Border.all(
                width: widget.monochrome ? 1.5 : 2,
                color: widget.monochrome ? context.ui.ink : context.ui.accent,
              )
            : null,
      ),
      child: widget.child,
    ),
  );
}
