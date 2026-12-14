import 'package:flutter/widgets.dart';

/// 虚拟列表的行高不固定。先按进度靠近目标，再用实际渲染的条目定位。
Future<void> revealWritingItem({
  required ScrollController scroll,
  required Map<int, GlobalKey> keys,
  required int index,
  required int count,
  required bool Function() active,
}) async {
  if (index < 0 || index >= count || !scroll.hasClients) return;
  if (keys[index]?.currentContext == null) {
    scroll.jumpTo(scroll.position.maxScrollExtent * index / count);
    await WidgetsBinding.instance.endOfFrame;
  }
  while (active() && scroll.hasClients) {
    final target = keys[index]?.currentContext;
    if (target != null && target.mounted) {
      await Scrollable.ensureVisible(
        target,
        alignment: .1,
        duration: const Duration(milliseconds: 140),
      );
      return;
    }
    final p = scroll.position;
    final before = keys.entries.any(
      (e) => e.key > index && e.value.currentContext != null,
    );
    final next = (p.pixels + (before ? -1 : 1) * p.viewportDimension * .85)
        .clamp(0.0, p.maxScrollExtent);
    if (p.pixels == next) return;
    scroll.jumpTo(next);
    await WidgetsBinding.instance.endOfFrame;
  }
}
