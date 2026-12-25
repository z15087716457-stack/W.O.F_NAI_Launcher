import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';

import '../../../core/cache/thumbnail_cache_service.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/services/thumbnail_service.dart';
import '../../providers/bulk_operation_provider.dart';
import '../../providers/gallery_stacks_provider.dart';
import '../../providers/local_gallery_focus_provider.dart';
import '../../providers/local_gallery_provider.dart';
import '../../providers/selection_mode_provider.dart';
import '../../ui/kit/ui_anchored_menu.dart';
import '../../ui/kit/ui_glyph.dart';
import '../../ui/kit/ui_menu.dart';
import '../common/app_toast.dart';

const galleryStackGlyph =
    'M12 3 22 8 12 13 2 8Z M2 12 12 17 22 12 M2 16 12 21 22 16';

final galleryVisibleStacksProvider = Provider<Map<String, GalleryStack>>((ref) {
  final (timeline, scope) = ref.watch(
    localGalleryNotifierProvider.select((s) => (s.timeline, s.browseScope)),
  );
  if (scope == GalleryBrowseScope.trash) return const {};
  return ref
      .watch(galleryStacksProvider.select((s) => s.book))
      .project(timeline.entries);
});

GalleryStack? stackFor(WidgetRef ref, String path) {
  final id = ref.read(galleryStacksProvider).book.idFor(path);
  return ref.read(galleryVisibleStacksProvider)[id];
}

Future<void> applyStackEdit(
  BuildContext context,
  WidgetRef ref,
  GalleryStackEdit command,
) async {
  final timeline = ref.read(localGalleryNotifierProvider).timeline;
  if (command.paths.any((path) => timeline.indexOfPath(path) < 0)) return;
  final scope = ProviderScope.containerOf(context, listen: false);
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  final l = context.l10n;
  try {
    await scope.read(bulkOperationNotifierProvider.notifier).editStack(command);
    if (overlay?.mounted != true) return;
    scope.read(localGallerySelectionNotifierProvider.notifier).exit();
    final focus =
        command.cover ??
        scope.read(galleryVisibleStacksProvider)[command.assign]?.cover.path;
    if (focus != null) {
      scope.read(localGalleryFocusNotifierProvider.notifier).focus(focus);
    }
    if (command.assign?.isNotEmpty == true && !command.owner.enabled) {
      await command.owner.enable(true);
    }
    AppToast.successOnOverlay(
      overlay,
      '${l.galleryStackChanged}  ·  Ctrl+Z',
      onUndo: () async {
        final history = scope.read(bulkOperationNotifierProvider.notifier);
        if (!history.canUndoEdit(command)) return;
        await history.undo();
        if (scope.read(bulkOperationNotifierProvider).error != null) {
          AppToast.errorOnOverlay(overlay, l.galleryStackFailed);
        }
      },
    );
  } catch (_) {
    AppToast.errorOnOverlay(overlay, l.galleryStackFailed);
  }
}

void selectGalleryStack(WidgetRef ref, GalleryStack g) {
  final notifier = ref.read(localGallerySelectionNotifierProvider.notifier);
  notifier.enter();
  notifier.replaceSelection(g.paths);
}

class GalleryStackButton extends ConsumerWidget {
  const GalleryStackButton({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (enabled, hasOpen, remaining, total, paused) = ref.watch(
      galleryStacksProvider.select(
        (s) => (s.enabled, s.open.isNotEmpty, s.remaining, s.total, s.paused),
      ),
    );
    final s = ref.read(galleryStacksProvider);
    final l = context.l10n;
    return UiAnchoredMenu(
      key: const Key('gallery-stack-button'),
      monochrome: true,
      right: true,
      width: 262,
      items: [
        UiMenuItem(
          label: l.galleryStackExact,
          subtitle: l.galleryStackRule,
          wrapSubtitle: true,
          checked: enabled,
          onTap: () => s.enable(true),
        ),
        UiMenuItem(
          label: l.galleryStackFlat,
          checked: !enabled,
          onTap: () => s.enable(false),
        ),
        if (hasOpen)
          UiMenuItem(label: l.galleryStackCollapseAll, onTap: s.collapse),
        if (remaining > 0)
          UiMenuItem(
            label: paused ? l.galleryStackResume : l.galleryStackPause,
            subtitle: '${total - remaining} / $total',
            onTap: () => s.pause(!paused),
          ),
        UiMenuItem(
          label: l.galleryStackRebuild,
          divider: true,
          onTap: s.rebuild,
        ),
      ],
      trigger: (open) => Tooltip(
        message: enabled ? l.galleryStackExact : l.galleryStackFlat,
        child: InkWell(
          onTap: open,
          borderRadius: BorderRadius.circular(5),
          child: SizedBox.square(
            dimension: 30,
            child: Center(
              child: UiGlyph(
                enabled ? galleryStackGlyph : UiGlyphs.layers,
                size: 17,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class GalleryStackProgress extends ConsumerWidget {
  const GalleryStackProgress({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (remaining, total, paused, failed) = ref.watch(
      galleryStacksProvider.select(
        (s) => (s.remaining, s.total, s.paused, s.failed),
      ),
    );
    if (remaining == 0 && !failed) return const SizedBox.shrink();
    final s = ref.read(galleryStacksProvider);
    final l = context.l10n;
    final done = total - remaining;
    final theme = Theme.of(context);
    final action = failed
        ? l.common_retry
        : paused
        ? l.galleryStackResume
        : l.galleryStackPause;
    return Tooltip(
      message: action,
      child: InkWell(
        onTap: () => failed ? s.refresh() : s.pause(!paused),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      failed
                          ? l.galleryStackFailed
                          : paused
                          ? l.galleryStackResume
                          : l.galleryStackScanning,
                      style: theme.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (!failed)
                    Text('$done/$total', style: theme.textTheme.bodySmall),
                  const SizedBox(width: 6),
                  Icon(
                    failed
                        ? Icons.refresh
                        : paused
                        ? Icons.play_arrow_rounded
                        : Icons.pause_rounded,
                    size: 15,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (total > 0)
                Container(
                  height: 2,
                  color: theme.dividerColor,
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: done / total,
                    child: ColoredBox(
                      color: theme.colorScheme.primary,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class StackActionsMenu extends ConsumerWidget {
  const StackActionsMenu({
    super.key,
    required this.group,
    this.path,
    this.trigger,
  });
  final GalleryStack group;
  final String? path;
  final Widget Function(VoidCallback open)? trigger;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (enabled, opened) = ref.watch(
      galleryStacksProvider.select(
        (s) => (s.enabled, s.open.contains(group.id)),
      ),
    );
    final s = ref.read(galleryStacksProvider);
    final l = context.l10n;
    final current = path;
    return UiAnchoredMenu(
      width: 212,
      right: trigger == null,
      monochrome: true,
      items: [
        if (enabled)
          UiMenuItem(
            label: opened ? l.galleryStackCollapse : l.galleryStackExpand,
            glyph: opened ? UiGlyphs.chevronUp : galleryStackGlyph,
            onTap: () => s.toggle(group.id),
          ),
        UiMenuItem(
          label: l.localGallery_selectGroup,
          glyph: UiGlyphs.check,
          onTap: () => selectGalleryStack(ref, group),
        ),
        if (current != null && current != group.cover.path)
          UiMenuItem(
            label: l.galleryStackPin,
            onTap: () => applyStackEdit(context, ref, s.pin(group.id, current)),
          ),
        if (current != null)
          UiMenuItem(
            label: l.galleryStackDetach,
            onTap: () => applyStackEdit(context, ref, s.detach({current})),
          ),
        UiMenuItem(
          label: group.partial
              ? l.galleryStackRemoveMatches
              : l.galleryStackSplit,
          divider: true,
          onTap: () =>
              applyStackEdit(context, ref, s.detach(group.paths.toSet())),
        ),
      ],
      trigger:
          trigger ??
          (open) => InkWell(
            onTap: open,
            borderRadius: BorderRadius.circular(5),
            child: SizedBox.square(
              dimension: 28,
              child: Center(
                child: UiGlyph(
                  UiGlyphs.more,
                  size: 18,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
    );
  }
}

class StackInspector extends ConsumerStatefulWidget {
  const StackInspector({super.key, required this.path, this.onReveal});
  final String path;
  final ValueChanged<int>? onReveal;
  @override
  ConsumerState<StackInspector> createState() => _StackInspectorState();
}

class _StackInspectorState extends ConsumerState<StackInspector> {
  final _scroll = ScrollController();
  (String, String, int)? _shown;
  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final path = widget.path;
    final (book, enabled, open) = ref.watch(
      galleryStacksProvider.select((s) {
        final id = s.book.idFor(path);
        return (s.book, s.enabled, id != null && s.open.contains(id));
      }),
    );
    final s = ref.read(galleryStacksProvider);
    final group = ref.watch(galleryVisibleStacksProvider)[book.idFor(path)];
    if (group == null) return const SizedBox.shrink();
    final l = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final n = group.members.length;
    final active = group.paths.indexOf(path);
    final key = (group.id, path, active);
    if (_shown != key) {
      _shown = key;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients || _shown != key) return;
        final position = _scroll.position;
        final start = 60.0 * active;
        if (start < position.pixels ||
            start + 55 > position.pixels + position.viewportDimension) {
          _scroll.jumpTo(
            (start - position.viewportDimension / 2 + 30).clamp(
              0,
              position.maxScrollExtent,
            ),
          );
        }
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 6),
        Row(
          children: [
            UiGlyph(
              galleryStackGlyph,
              size: 15,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${l.galleryStackTitle} · ${l.localGallery_groupImageCount(n, '$n')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
            if (path != group.cover.path)
              Tooltip(
                message: l.galleryStackPin,
                child: InkWell(
                  onTap: () =>
                      applyStackEdit(context, ref, s.pin(group.id, path)),
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(Icons.photo_outlined, size: 16),
                  ),
                ),
              ),
            if (enabled)
              Tooltip(
                message: open ? l.galleryStackCollapse : l.galleryStackExpand,
                child: InkWell(
                  onTap: () => s.toggle(group.id),
                  child: Padding(
                    padding: const EdgeInsets.all(7),
                    child: UiGlyph(
                      open ? UiGlyphs.chevronUp : UiGlyphs.chevronDown,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            StackActionsMenu(group: group, path: path),
          ],
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 68,
          child: ListView.builder(
            controller: _scroll,
            primary: false,
            scrollDirection: Axis.horizontal,
            itemCount: n,
            itemExtent: 60,
            itemBuilder: (context, index) {
              final member = group.members[index];
              final item = member.path;
              final cover = item == group.cover.path;
              return Padding(
                padding: const EdgeInsets.only(right: 5, bottom: 6),
                child: GestureDetector(
                  onTap: () {
                    ref
                        .read(localGalleryFocusNotifierProvider.notifier)
                        .focus(item);
                    final notifier = ref.read(
                      localGalleryNotifierProvider.notifier,
                    );
                    unawaited(notifier.recordViewed(item));
                    if (enabled && !open) s.toggle(group.id);
                    final source = ref
                        .read(localGalleryNotifierProvider)
                        .timeline
                        .indexOfPath(item);
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) widget.onReveal?.call(source);
                    });
                  },
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _StackStripThumb(
                            key: ValueKey('strip:$item'),
                            path: item,
                            modifiedAt: member.modifiedAt,
                            placeholderColor: colors.surfaceContainerHighest,
                          ),
                          if (cover)
                            Positioned(
                              top: 3,
                              left: 3,
                              child: Tooltip(
                                message: l.galleryStackCover,
                                child: const Icon(
                                  Icons.star_rounded,
                                  color: Colors.white,
                                  size: 14,
                                  shadows: [
                                    Shadow(
                                      color: Colors.black87,
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          if (item == path)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: colors.primary,
                                  width: 2,
                                ),
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 详情面板堆叠横向条缩略图：走缩略图磁盘/内存缓存，避免点击图组瞬间并发解码多张原始大 PNG。
class _StackStripThumb extends StatefulWidget {
  const _StackStripThumb({
    super.key,
    required this.path,
    required this.modifiedAt,
    required this.placeholderColor,
  });

  final String path;
  final DateTime modifiedAt;
  final Color placeholderColor;

  @override
  State<_StackStripThumb> createState() => _StackStripThumbState();
}

class _StackStripThumbState extends State<_StackStripThumb> {
  String? _thumbPath;
  int _serial = 0;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(_StackStripThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.modifiedAt != widget.modifiedAt) {
      _thumbPath = null;
      _resolve();
    }
  }

  void _resolve() {
    final path = widget.path;
    final cache = ThumbnailCacheService.instance;
    final sync = cache.peekVerifiedThumbnailPath(
      path,
      size: ThumbnailSize.small,
      originalModifiedAt: widget.modifiedAt,
    );
    if (sync != null) {
      _thumbPath = sync;
      return;
    }
    final serial = ++_serial;
    unawaited(() async {
      try {
        await cache.init();
        final existing = await cache.getThumbnailPath(
          path,
          size: ThumbnailSize.small,
        );
        if (existing != null) {
          if (mounted && serial == _serial) {
            setState(() => _thumbPath = existing);
          }
          return;
        }
        final service = ThumbnailService.instance;
        await service.initialize();
        final generated = await service.getThumbnail(
          path,
          size: ThumbnailSize.small,
          priority: ThumbnailPriority.high,
        );
        if (mounted && serial == _serial) {
          setState(() => _thumbPath = generated ?? path);
        }
      } catch (_) {
        if (mounted && serial == _serial) {
          setState(() => _thumbPath = path);
        }
      }
    }());
  }

  @override
  Widget build(BuildContext context) {
    final filePath = _thumbPath;
    if (filePath == null) {
      return ColoredBox(color: widget.placeholderColor);
    }
    return Image.file(
      File(filePath),
      cacheWidth: 132,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => ColoredBox(color: widget.placeholderColor),
    );
  }
}
