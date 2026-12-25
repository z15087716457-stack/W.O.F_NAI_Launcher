import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../../../../core/utils/localization_extension.dart';
import '../../../providers/canvas_settings_provider.dart';
import '../../../providers/gallery_stacks_provider.dart';
import '../../../providers/local_gallery_provider.dart';
import '../../../ui/kit/ui_glyph.dart';
import '../../../utils/internal_drag_protocol.dart';
import '../gallery_nai_versions.dart';
import '../gallery_stack_controls.dart';
import 'gallery_stack_layout.dart';

String _count(BuildContext c, GalleryStack g) {
  final n = g.members.length;
  return c.l10n.localGallery_groupImageCount(n, '$n');
}

class _Glass extends StatelessWidget {
  const _Glass(this.glyph, this.label, this.onTap);
  final String glyph, label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 25,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        decoration: BoxDecoration(
          color: const Color(0xA51A1919),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            UiGlyph(glyph, size: 14, color: Colors.white),
            const SizedBox(width: 4),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.white,
                fontWeight: FontWeight.w600,
                height: 1,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class StackCoverTile extends ConsumerWidget {
  const StackCoverTile({
    super.key,
    required this.group,
    required this.expanded,
    required this.child,
  });
  final GalleryStack? group;
  final bool expanded;
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = group;
    if (g == null) return child;
    final color = Theme.of(context).colorScheme.onSurface;
    final reducedMotion =
        ref.watch(canvasReducedMotionNotifierProvider) ||
        MediaQuery.disableAnimationsOf(context);
    final duration = reducedMotion
        ? Duration.zero
        : const Duration(milliseconds: 160);
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final i in [2, 1])
          Positioned(
            left: i * 5.0,
            right: i * 5.0,
            top: 4.0 - i * 2,
            height: 12,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: expanded ? 0 : 1,
                duration: duration,
                curve: Curves.easeOutCubic,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: i == 1 ? 0.38 : .21),
                    borderRadius: BorderRadius.circular(7),
                  ),
                ),
              ),
            ),
          ),
        AnimatedPadding(
          padding: EdgeInsets.only(top: expanded ? 0 : 5),
          duration: duration,
          curve: Curves.easeOutCubic,
          child: child,
        ),
        AnimatedPositioned(
          top: expanded ? 7 : 12,
          right: 7,
          duration: duration,
          curve: Curves.easeOutCubic,
          child: Tooltip(
            message: expanded
                ? context.l10n.galleryStackCollapse
                : context.l10n.galleryStackExpand,
            child: _Glass(
              expanded ? UiGlyphs.chevronUp : galleryStackGlyph,
              '${g.members.length}',
              () => ref.read(galleryStacksProvider).toggle(g.id),
            ),
          ),
        ),
      ],
    );
  }
}

/// One continuous outline; the border and the space between controls are
/// transparent to pointer hit testing, including selection and native drag.
class StackOutline extends ConsumerStatefulWidget {
  const StackOutline({super.key, required this.group});
  final GalleryStack group;
  @override
  ConsumerState<StackOutline> createState() => _StackOutlineState();
}

class _StackOutlineState extends ConsumerState<StackOutline> {
  bool hover = false;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final g = widget.group;
    return MouseRegion(
      opaque: false,
      hitTestBehavior: HitTestBehavior.translucent,
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 120),
              decoration: BoxDecoration(
                border: Border.all(
                  color: dark
                      ? Colors.white.withValues(alpha: hover ? 0.69 : .44)
                      : Colors.black.withValues(alpha: hover ? 0.55 : .34),
                ),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          Positioned(
            left: 10,
            top: 10,
            child: StackActionsMenu(
              group: g,
              trigger: (open) =>
                  _Glass(galleryStackGlyph, _count(context, g), open),
            ),
          ),
          Positioned(
            right: 10,
            bottom: 10,
            child: _Glass(
              UiGlyphs.chevronUp,
              context.l10n.common_collapse,
              () => ref.read(galleryStacksProvider).toggle(g.id),
            ),
          ),
        ],
      ),
    );
  }
}

class StackBar extends ConsumerWidget {
  const StackBar({super.key, required this.group});
  final GalleryStack group;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n, theme = Theme.of(context);
    final colors = theme.colorScheme;
    final cover = group.cover;
    final model = GalleryNaiVersions.labelForModel(
      ref
          .read(localGalleryNotifierProvider.notifier)
          .cachedRecord(cover.path)
          ?.metadata
          ?.effectiveModel,
    );
    final detail = [
      if (group.partial) l.galleryStackPartial,
      if (model != null) model,
      if (cover.hasDimensions) '${cover.width} × ${cover.height}',
    ].join('   ');
    return ColoredBox(
      color: colors.surface,
      child: Row(
        children: [
          UiGlyph(galleryStackGlyph, color: colors.onSurface, size: 16),
          const SizedBox(width: 7),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    '${l.galleryStackTitle} · ${_count(context, group)}',
                    style: theme.textTheme.labelLarge,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: Text(
                    detail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          InkWell(
            onTap: () => ref.read(galleryStacksProvider).toggle(group.id),
            borderRadius: BorderRadius.circular(5),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              child: Row(
                children: [
                  UiGlyph(
                    UiGlyphs.chevronUp,
                    color: colors.onSurfaceVariant,
                    size: 14,
                  ),
                  const SizedBox(width: 4),
                  Text(l.common_collapse, style: theme.textTheme.labelMedium),
                  const SizedBox(width: 7),
                  Text(
                    'Esc',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ),
          StackActionsMenu(group: group),
        ],
      ),
    );
  }
}

class StackFooter extends ConsumerWidget {
  const StackFooter({super.key, required this.group});
  final GalleryStack group;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Row(
    children: [
      const Expanded(child: Divider()),
      InkWell(
        onTap: () => ref.read(galleryStacksProvider).toggle(group.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
          child: Row(
            children: [
              UiGlyph(
                UiGlyphs.chevronUp,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                size: 14,
              ),
              const SizedBox(width: 5),
              Text(
                context.l10n.galleryStackCollapse,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ],
          ),
        ),
      ),
      const Expanded(child: Divider()),
    ],
  );
}

class StackStickyHeaders extends StatelessWidget {
  const StackStickyHeaders({
    super.key,
    required this.display,
    required this.scroll,
    this.pendingOffset,
  });
  final GalleryStackLayout display;
  final ScrollController scroll;
  final double? Function()? pendingOffset;
  @override
  Widget build(BuildContext context) => Positioned.fill(
    child: AnimatedBuilder(
      animation: scroll,
      builder: (context, _) {
        final y = display.layout.headerHeight;
        final offset =
            pendingOffset?.call() ?? (scroll.hasClients ? scroll.offset : 0.0);
        final current = display.frames.values
            .where(
              (f) =>
                  !f.inline &&
                  f.bounds.height >= stackHeaderHeight &&
                  f.bounds.top < offset + y &&
                  f.bounds.bottom >= offset + y + stackHeaderHeight,
            )
            .firstOrNull;
        if (current == null) return const SizedBox.shrink();
        return Stack(
          children: [
            Positioned(
              left: current.bounds.left,
              top: y,
              width: current.bounds.width,
              height: stackHeaderHeight,
              child: StackBar(
                key: ValueKey('sticky-bar:${current.group.id}'),
                group: current.group,
              ),
            ),
          ],
        );
      },
    ),
  );
}

class StackDropPlan {
  StackDropPlan(this.paths, this.cover, this.destination);
  final Set<String> paths;
  final String cover;
  final String? destination;

  static StackDropPlan? resolve({
    required Object? data,
    required String target,
    required GalleryStack? group,
    required GalleryTimeline timeline,
  }) {
    final source = galleryInternalDragPathFromLocalData(data);
    final paths = galleryInternalDragPathsFromLocalData(data)?.toSet();
    if (source == null ||
        paths == null ||
        source == target ||
        paths.any((p) => timeline.indexOfPath(p) < 0)) {
      return null;
    }
    // A selected target forms exactly the selection. An unselected stack
    // accepts new members and keeps its own cover.
    if (paths.contains(target)) {
      if (paths.length < 2 ||
          group != null && group.paths.toSet().containsAll(paths)) {
        return null;
      }
      return StackDropPlan(paths, target, null);
    }
    if (group != null) {
      final members = group.paths.toSet();
      if (members.containsAll(paths)) return null;
      return StackDropPlan({...members, ...paths}, group.cover.path, group.id);
    }
    return StackDropPlan({...paths, target}, target, null);
  }
}

class GalleryStackDropRegion extends ConsumerStatefulWidget {
  const GalleryStackDropRegion({
    super.key,
    required this.display,
    required this.scroll,
    required this.enabled,
    required this.child,
  });
  final GalleryStackLayout display;
  final ScrollController scroll;
  final bool enabled;
  final Widget child;
  @override
  ConsumerState<GalleryStackDropRegion> createState() =>
      _GalleryStackDropRegionState();
}

class _GalleryStackDropRegionState
    extends ConsumerState<GalleryStackDropRegion> {
  Timer? _timer;
  Offset? _point;
  Object? _data;
  (Rect, bool, int)? _target;
  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _clear() {
    _timer?.cancel();
    _timer = null;
    _point = null;
    _data = null;
    if (mounted && _target != null) setState(() => _target = null);
  }

  StackDropPlan? _hit(Offset point, Object? data) {
    if (!mounted || !widget.enabled || !widget.scroll.hasClients) return null;
    final display = widget.display;
    final offset = widget.scroll.offset;
    final index = display.layout.indexAt(point.translate(0, offset));
    StackDropPlan? plan;
    (Rect, bool, int)? next;
    if (index != null && point.dy >= display.layout.headerHeight) {
      final path = display.entries[index].path;
      final group = stackFor(ref, path);
      plan = StackDropPlan.resolve(
        data: data,
        target: path,
        group: group,
        timeline: ref.read(localGalleryNotifierProvider).timeline,
      );
      if (plan != null) {
        final rect =
            display.inline[index]?.bounds ?? display.layout.tiles[index];
        next = (
          rect.translate(0, -offset),
          plan.destination != null,
          plan.paths.length,
        );
      }
    }
    if (next != _target) setState(() => _target = next);
    return plan;
  }

  void _pan(Timer timer) {
    final p = _point;
    if (!mounted || !widget.scroll.hasClients || p == null) {
      timer.cancel();
      return;
    }
    final position = widget.scroll.position;
    final delta = p.dy < 45
        ? -12
        : p.dy > position.viewportDimension - 45
        ? 12
        : 0;
    if (delta == 0) return;
    final y = (position.pixels + delta).clamp(0.0, position.maxScrollExtent);
    if (y == position.pixels) return;
    widget.scroll.jumpTo(y);
    _hit(p, _data);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n, theme = Theme.of(context);
    final target = _target;
    return DropRegion(
      formats: const [],
      hitTestBehavior: HitTestBehavior.opaque,
      onDropOver: (event) {
        final data = event.session.items.firstOrNull?.localData;
        if (!widget.enabled || !isGalleryInternalDragLocalData(data)) {
          return DropOperation.none;
        }
        if (_hit(event.position.local, data) == null) {
          _clear();
          return DropOperation.none;
        }
        _point = event.position.local;
        _data = data;
        _timer ??= Timer.periodic(const Duration(milliseconds: 24), _pan);
        return DropOperation.copy;
      },
      onDropLeave: (_) => _clear(),
      onDropEnded: (_) => _clear(),
      onPerformDrop: (event) async {
        final plan = _hit(
          event.position.local,
          event.session.items.firstOrNull?.localData,
        );
        _clear();
        if (plan == null) return;
        await applyStackEdit(
          context,
          ref,
          ref
              .read(galleryStacksProvider)
              .merge(plan.paths, plan.cover, destination: plan.destination),
        );
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (target != null)
            Positioned.fromRect(
              rect: target.$1,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: theme.colorScheme.primary,
                      width: 2.5,
                    ),
                    color: theme.colorScheme.primary.withValues(alpha: .2),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Container(
                        margin: const EdgeInsets.all(6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${target.$2 ? l.galleryStackAdd : l.galleryStackMerge} · ${target.$3}',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
