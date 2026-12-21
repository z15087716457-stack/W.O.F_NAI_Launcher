part of 'text_studio_widgets.dart';

/// 第三方引擎右侧「面板」顶部单活微场景（`scene`）沙盒画布视窗：
/// - 多个 `scene` 卡共用唯一 1 个活跃 WebView2 宿主 + 紧凑标签切换；
/// - 弹出至方案 B 独立放大窗时自动收成轻量占位收回条，确保全局单活；
/// - 顶栏提供手绘 `SceneForgeIcon`「工匠」按钮，点击直接复用右侧文本 Agent 侧栏进入该卡一对一精修。
class _StorySceneDockedStage extends StatelessWidget {
  const _StorySceneDockedStage({
    super.key,
    required this.scenes,
    required this.activeScene,
    required this.generating,
    required this.poppedOut,
    required this.paused,
    required this.hiddenForModal,
    required this.viewportBuilder,
    required this.onSelectScene,
    this.onReorderScenes,
    required this.onTogglePopout,
    required this.onTogglePause,
    required this.onToggleCollapse,
    required this.onTogglePin,
    required this.onRollback,
    required this.onDelete,
    required this.onSetState,
    required this.onSendAction,
    required this.onFillInput,
  });

  final List<TextStoryBoardCard> scenes;
  final TextStoryBoardCard activeScene;
  final bool generating;
  final bool poppedOut;
  final bool paused;
  final bool hiddenForModal;
  final TextSceneViewportBuilder? viewportBuilder;
  final ValueChanged<String> onSelectScene;
  final ValueChanged<List<String>>? onReorderScenes;
  final ValueChanged<bool> onTogglePopout;
  final VoidCallback onTogglePause;
  final VoidCallback onToggleCollapse;
  final VoidCallback onTogglePin;
  final VoidCallback? onRollback;
  final VoidCallback onDelete;
  final void Function(Map<String, dynamic> patch) onSetState;
  final void Function(String text, TextComposerMode mode) onSendAction;
  final void Function(String text, TextComposerMode mode) onFillInput;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return Container(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
            decoration: BoxDecoration(
              color: c.raised,
              border: Border(bottom: BorderSide(color: c.border)),
            ),
            child: Row(
              spacing: 4,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 4,
                      children: [
                        for (final sc in scenes)
                          Builder(
                            builder: (_) {
                              final tabChip = MouseRegion(
                                cursor: SystemMouseCursors.click,
                                child: GestureDetector(
                                  onTap: () => onSelectScene(sc.id),
                                  child: Container(
                                    key: Key('text-studio-scene-tab-${sc.id}'),
                                    child: TextBoardCardTitleBadge(
                                      card: sc,
                                      active: sc.id == activeScene.id,
                                      isTab: scenes.length > 1,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ),
                              );
                              if (onReorderScenes == null) return tabChip;
                              return DragTarget<String>(
                                onWillAcceptWithDetails: (details) =>
                                    details.data != sc.id,
                                onAcceptWithDetails: (details) {
                                  final ids = scenes.map((s) => s.id).toList();
                                  final from = ids.indexOf(details.data);
                                  final to = ids.indexOf(sc.id);
                                  if (from < 0 || to < 0 || from == to) return;
                                  final moved = ids.removeAt(from);
                                  ids.insert(to, moved);
                                  onReorderScenes!(ids);
                                },
                                builder: (context, candidate, _) =>
                                    Draggable<String>(
                                      data: sc.id,
                                      feedback: Material(
                                        color: Colors.transparent,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: c.raised,
                                            borderRadius: BorderRadius.circular(
                                              5,
                                            ),
                                            border: Border.all(color: c.accent),
                                          ),
                                          child: Text(
                                            sc.title,
                                            style: UiText.sans(
                                              11,
                                              weight: FontWeight.w600,
                                              color: c.ink,
                                            ),
                                          ),
                                        ),
                                      ),
                                      childWhenDragging: Opacity(
                                        opacity: 0.4,
                                        child: tabChip,
                                      ),
                                      child: Container(
                                        decoration: candidate.isNotEmpty
                                            ? BoxDecoration(
                                                borderRadius:
                                                    BorderRadius.circular(5),
                                                border: Border.all(
                                                  color: c.accent,
                                                ),
                                              )
                                            : null,
                                        child: tabChip,
                                      ),
                                    ),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ),
                if (onRollback != null)
                  Tooltip(
                    message: l.textStudio_sceneRollbackTooltip,
                    child: InkWell(
                      key: Key('text-studio-scene-rollback-${activeScene.id}'),
                      onTap: onRollback,
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(
                          Icons.undo_rounded,
                          size: 13.5,
                          color: c.muted,
                        ),
                      ),
                    ),
                  ),
                Tooltip(
                  message: poppedOut
                      ? l.textStudio_sceneDockBack
                      : l.textStudio_scenePopout,
                  child: InkWell(
                    key: Key('text-studio-scene-popout-${activeScene.id}'),
                    onTap: () => onTogglePopout(!poppedOut),
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(
                        poppedOut
                            ? Icons.close_fullscreen_rounded
                            : Icons.open_in_full_rounded,
                        size: 13,
                        color: c.accent,
                      ),
                    ),
                  ),
                ),
                Tooltip(
                  message: paused
                      ? l.textStudio_sceneResume
                      : l.textStudio_scenePause,
                  child: InkWell(
                    key: Key('text-studio-scene-pause-${activeScene.id}'),
                    onTap: onTogglePause,
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(
                        paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                        size: 13.5,
                        color: c.muted,
                      ),
                    ),
                  ),
                ),
                Tooltip(
                  message: l.textStudio_boardPinContext,
                  child: InkWell(
                    onTap: onTogglePin,
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(
                        activeScene.pinToContext
                            ? Icons.link_rounded
                            : Icons.link_off_rounded,
                        size: 14,
                        color: activeScene.pinToContext ? c.ink : c.faint,
                      ),
                    ),
                  ),
                ),
                InkWell(
                  onTap: onToggleCollapse,
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      activeScene.collapsed
                          ? Icons.keyboard_arrow_right
                          : Icons.keyboard_arrow_down,
                      size: 14,
                      color: c.muted,
                    ),
                  ),
                ),
                InkWell(
                  key: Key('text-studio-board-delete-${activeScene.id}'),
                  onTap: onDelete,
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(Icons.close, size: 13, color: c.faint),
                  ),
                ),
              ],
            ),
          ),
          if (poppedOut)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l.textStudio_sceneRunningInPopout,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(11, color: c.muted),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    key: const Key('text-studio-scene-dock-back-banner'),
                    onTap: () => onTogglePopout(false),
                    borderRadius: BorderRadius.circular(5),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: c.accent.withValues(alpha: .16),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        l.textStudio_sceneDockBack,
                        style: UiText.sans(
                          11,
                          weight: FontWeight.w600,
                          color: c.accent,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (!activeScene.collapsed)
            SizedBox(
              height: 224,
              child: viewportBuilder != null
                  ? viewportBuilder!(
                      context,
                      card: activeScene,
                      generating: generating,
                      paused: paused,
                      hiddenForModal: hiddenForModal,
                      onSetState: onSetState,
                      onSendAction: onSendAction,
                      onFillInput: onFillInput,
                    )
                  : _SceneFallbackPreview(card: activeScene),
            ),
        ],
      ),
    );
  }
}

class _SceneFallbackPreview extends StatelessWidget {
  const _SceneFallbackPreview({required this.card});

  final TextStoryBoardCard card;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      color: c.bg,
      padding: const EdgeInsets.all(12),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          TextPixelIcon(
            iconKey: card.icon.isNotEmpty ? card.icon : 'layers',
            size: 20,
            color: card.tone.isNotEmpty
                ? resolveNarrativeToneColor(c, card.tone)
                : c.muted,
          ),
          Text(
            card.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiText.sans(12, weight: FontWeight.w600, color: c.ink),
          ),
          if (card.summary.trim().isNotEmpty)
            Text(
              card.summary.trim(),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: UiText.sans(11, color: c.muted, height: 1.45),
            ),
        ],
      ),
    );
  }
}

/// 卡片自定义标题徽章（#1）：统一支持 204 像素图标、任意主色、可选细框与柔和填充；
/// 未配置样式时保持纯中性简洁文字，彻底取消写死的蓝底蓝字胶囊。
class TextBoardCardTitleBadge extends StatelessWidget {
  const TextBoardCardTitleBadge({
    super.key,
    required this.card,
    this.active = true,
    this.isTab = false,
    this.fontSize = 12,
    this.fallbackTitle,
  });

  final TextStoryBoardCard card;
  final bool active;
  final bool isTab;
  final double fontSize;
  final String? fallbackTitle;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final hasTone = card.tone.trim().isNotEmpty;
    final resolvedTone = hasTone ? resolveStageColor(c, card.tone) : c.ink;
    final hasChrome = card.titleBorder || card.titleFill;
    final showNeutralTab = isTab && !hasChrome && active;
    final fg = active
        ? resolvedTone
        : (hasTone ? resolvedTone.withValues(alpha: .72) : c.muted);
    final label = card.title.isEmpty ? (fallbackTitle ?? '') : card.title;

    final inner = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        if (card.icon.trim().isNotEmpty)
          TextPixelIcon(
            iconKey: card.icon.trim(),
            size: fontSize + 1.5,
            color: fg,
          ),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiText.sans(
              fontSize,
              weight: active ? FontWeight.w600 : FontWeight.w500,
              color: fg,
            ),
          ),
        ),
      ],
    );

    if (!hasChrome && !showNeutralTab) {
      return Padding(
        padding: EdgeInsets.symmetric(
          horizontal: isTab ? 6 : 0,
          vertical: isTab ? 2.5 : 0,
        ),
        child: inner,
      );
    }

    final borderColor = hasChrome && card.titleBorder
        ? (hasTone ? resolvedTone : c.strong).withValues(
            alpha: active ? (c.dark ? .52 : .44) : .26,
          )
        : (showNeutralTab ? c.strong : Colors.transparent);
    final fillColor = hasChrome && card.titleFill
        ? (hasTone ? resolvedTone : c.ink).withValues(
            alpha: active ? (c.dark ? .15 : .10) : .05,
          )
        : (showNeutralTab ? c.control : Colors.transparent);

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 7, vertical: isTab ? 2.5 : 2),
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: borderColor),
      ),
      child: inner,
    );
  }
}

/// 第三方引擎右侧「面板」自定义卡片渲染组件（支持 text / tags / kv / list / meters / svg）。
Future<TextStoryBoardCard?> editRpCard(
  BuildContext context,
  TextStoryBoardCard? card,
) => showStudioDialog<TextStoryBoardCard>(
  context: context,
  builder: (_) => _BoardCardEditDialog(editing: card),
);

Widget rpCardTile({
  required TextStoryBoardCard card,
  required VoidCallback edit,
  required VoidCallback remove,
  required VoidCallback collapse,
  required VoidCallback pin,
  required ValueChanged<int> check,
}) => _StoryBoardCardTile(
  key: ValueKey(card.id),
  card: card,
  onEdit: edit,
  onDelete: remove,
  onToggleCollapse: collapse,
  onTogglePin: pin,
  onToggleListItem: check,
);

/// The same card tile used in play, inside a non-interactive capture surface.
Widget rpPanelFrame(TextStoryBoardCard card) {
  Never readOnly([Object? _]) => throw UnsupportedError('Read-only capture');
  return IgnorePointer(
    child: _StoryBoardCardTile(
      card: card,
      onToggleCollapse: readOnly,
      onTogglePin: readOnly,
      onEdit: readOnly,
      onDelete: readOnly,
      onToggleListItem: readOnly,
    ),
  );
}

class _StoryBoardCardTile extends StatelessWidget {
  const _StoryBoardCardTile({
    super.key,
    required this.card,
    this.dragIndex,
    required this.onToggleCollapse,
    required this.onTogglePin,
    required this.onEdit,
    required this.onDelete,
    required this.onToggleListItem,
    this.onZoomSvg,
  });

  final TextStoryBoardCard card;
  final int? dragIndex;
  final VoidCallback onToggleCollapse;
  final VoidCallback onTogglePin;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<int> onToggleListItem;
  final VoidCallback? onZoomSvg;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: card.pinToContext ? c.border : c.border.withValues(alpha: .65),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 7,
        children: [
          Row(
            children: [
              if (dragIndex != null)
                Tooltip(
                  message: l.textStudio_dragReorderTooltip,
                  child: ReorderableDragStartListener(
                    index: dragIndex!,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      child: Padding(
                        key: Key('text-studio-board-drag-${card.id}'),
                        padding: const EdgeInsets.only(right: 3),
                        child: Icon(
                          Icons.drag_indicator_rounded,
                          size: 13.5,
                          color: c.faint,
                        ),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onToggleCollapse,
                    child: Row(
                      children: [
                        Icon(
                          card.collapsed
                              ? Icons.keyboard_arrow_right
                              : Icons.keyboard_arrow_down,
                          size: 14,
                          color: c.muted,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: TextBoardCardTitleBadge(
                            card: card,
                            active: true,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Tooltip(
                message: l.textStudio_boardPinContext,
                child: InkWell(
                  key: Key('text-studio-board-pin-${card.id}'),
                  onTap: onTogglePin,
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      card.pinToContext
                          ? Icons.link_rounded
                          : Icons.link_off_rounded,
                      size: 14,
                      color: card.pinToContext ? c.ink : c.faint,
                    ),
                  ),
                ),
              ),
              InkWell(
                key: Key('text-studio-board-edit-${card.id}'),
                onTap: onEdit,
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(Icons.edit_outlined, size: 13, color: c.muted),
                ),
              ),
              InkWell(
                key: Key('text-studio-board-delete-${card.id}'),
                onTap: onDelete,
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(Icons.close, size: 13, color: c.faint),
                ),
              ),
            ],
          ),
          if (!card.collapsed) _buildBody(context, c),
        ],
      ),
    );
  }

  Color _meterToneColor(UiColors c, String tone) =>
      switch (tone.toLowerCase()) {
        'ok' || 'green' || 'emerald' => c.ok,
        'warn' || 'amber' || 'yellow' => c.warn,
        'err' || 'error' || 'red' || 'danger' => c.error,
        'muted' || 'gray' => c.muted,
        _ => c.accent,
      };

  Widget _buildBody(BuildContext context, UiColors c) {
    switch (card.kind) {
      case TextStoryBoardCardKind.text:
        if (card.text.trim().isEmpty) {
          return Text('—', style: UiText.sans(11.5, color: c.faint));
        }
        return TextStudioMarkdown(
          data: card.text,
          fontSize: 11.5,
          lineHeight: 1.55,
          textColor: c.muted,
        );
      case TextStoryBoardCardKind.tags:
        if (card.items.isEmpty) {
          return Text('—', style: UiText.sans(11.5, color: c.faint));
        }
        return Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            for (final tag in card.items)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 7,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: c.control,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: c.border),
                ),
                child: Text(tag, style: UiText.sans(11, color: c.ink)),
              ),
          ],
        );
      case TextStoryBoardCardKind.kv:
        if (card.entries.isEmpty) {
          return Text('—', style: UiText.sans(11.5, color: c.faint));
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            for (final entry in card.entries.entries)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 84,
                    child: Text(
                      entry.key,
                      style: UiText.sans(11, color: c.faint),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      entry.value,
                      style: UiText.mono(11, color: c.ink, height: 1.4),
                    ),
                  ),
                ],
              ),
          ],
        );
      case TextStoryBoardCardKind.list:
        if (card.items.isEmpty) {
          return Text('—', style: UiText.sans(11.5, color: c.faint));
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            for (var i = 0; i < card.items.length; i++)
              Builder(
                builder: (_) {
                  final done = i < card.checked.length && card.checked[i];
                  return MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onToggleListItem(i),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 6,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 1.5),
                            child: Icon(
                              done
                                  ? Icons.check_box_rounded
                                  : Icons.check_box_outline_blank_rounded,
                              size: 14,
                              color: done ? c.ok : c.muted,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              card.items[i],
                              style:
                                  UiText.sans(
                                    11.5,
                                    color: done ? c.faint : c.ink,
                                    height: 1.4,
                                  ).copyWith(
                                    decoration: done
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
          ],
        );
      case TextStoryBoardCardKind.meters:
        if (card.meters.isEmpty) {
          return Text('—', style: UiText.sans(11.5, color: c.faint));
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            for (final m in card.meters)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          m.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.sans(11, color: c.muted),
                        ),
                      ),
                      Text(
                        m.formattedReadout,
                        style: UiText.mono(
                          11,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                    ],
                  ),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: Container(
                      height: 6,
                      color: c.control,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          heightFactor: 1,
                          widthFactor: m.ratio.clamp(0.03, 1.0),
                          child: ColoredBox(color: _meterToneColor(c, m.tone)),
                        ),
                      ),
                    ),
                  ),
                  if (m.note.isNotEmpty)
                    Text(m.note, style: UiText.sans(10.5, color: c.faint)),
                ],
              ),
          ],
        );
      case TextStoryBoardCardKind.svg:
        final sanitized = SceneHtmlSanitizer.sanitizeBoardSvg(
          card.svg,
          themeVars: buildStudioThemeCssVars(c),
        );
        if (sanitized == null) {
          return Text(
            card.summary.isNotEmpty ? card.summary : '—',
            style: UiText.sans(11.5, color: c.faint),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            MouseRegion(
              cursor: onZoomSvg != null
                  ? SystemMouseCursors.click
                  : MouseCursor.defer,
              child: GestureDetector(
                onTap: onZoomSvg,
                child: Container(
                  key: Key('text-studio-board-svg-${card.id}'),
                  constraints: const BoxConstraints(maxHeight: 160),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: c.bg,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: c.border),
                  ),
                  child: Center(
                    child: SvgPicture.string(sanitized, fit: BoxFit.contain),
                  ),
                ),
              ),
            ),
            if (card.summary.trim().isNotEmpty)
              Text(
                card.summary.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: UiText.sans(10.5, color: c.faint, height: 1.4),
              ),
          ],
        );
      case TextStoryBoardCardKind.scene:
        return _SceneFallbackPreview(card: card);
    }
  }
}

/// 第三方引擎「立即压缩会话」按钮。
class _CompactNowButton extends StatefulWidget {
  const _CompactNowButton({
    super.key,
    required this.compacting,
    required this.enabled,
    required this.onTap,
  });

  final bool compacting;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_CompactNowButton> createState() => _CompactNowButtonState();
}

class _CompactNowButtonState extends State<_CompactNowButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final l = context.l10n;
    return MouseRegion(
      cursor: widget.enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.enabled ? widget.onTap : null,
        child: Container(
          height: 30,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: widget.enabled && _hover ? c.hover : c.control,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: widget.enabled && _hover ? c.strong : c.border,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 6,
            children: [
              if (widget.compacting)
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.6,
                    color: c.accent,
                  ),
                )
              else
                Icon(
                  Icons.compress_rounded,
                  size: 13.5,
                  color: widget.enabled ? c.ink : c.faint,
                ),
              Text(
                widget.compacting
                    ? l.textStudio_compacting
                    : l.textStudio_compactNow,
                style: UiText.sans(
                  11.5,
                  weight: FontWeight.w500,
                  color: widget.enabled ? c.ink : c.faint,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BoardCardEditDialog extends StatefulWidget {
  const _BoardCardEditDialog({this.editing});

  final TextStoryBoardCard? editing;

  @override
  State<_BoardCardEditDialog> createState() => _BoardCardEditDialogState();
}

class _BoardCardEditDialogState extends State<_BoardCardEditDialog> {
  static const _quickIcons = [
    '',
    'scroll',
    'heart',
    'tower',
    'key',
    'eye',
    'skull',
    'lantern',
    'sword',
    'shield',
    'compass',
    'pouch',
    'book',
    'bolt',
    'flame',
    'radio',
  ];
  static const _quickTones = [
    '',
    '#D4B475',
    '#E5484D',
    '#3B82F6',
    '#3DD68C',
    '#9E8CFC',
    '#F59E0B',
  ];

  late TextStoryBoardCardKind _kind =
      widget.editing?.kind ?? TextStoryBoardCardKind.text;
  late bool _pinned = widget.editing?.pinToContext ?? true;
  late String _icon = widget.editing?.icon ?? '';
  late String _tone = widget.editing?.tone ?? '';
  late bool _titleBorder = widget.editing?.titleBorder ?? false;
  late bool _titleFill = widget.editing?.titleFill ?? false;
  late final TextEditingController _titleCtrl = TextEditingController(
    text: widget.editing?.title ?? '',
  );
  late final TextEditingController _bodyCtrl = TextEditingController(
    text: widget.editing == null
        ? ''
        : switch (widget.editing!.kind) {
            TextStoryBoardCardKind.text => widget.editing!.text,
            TextStoryBoardCardKind.tags => widget.editing!.items.join(', '),
            TextStoryBoardCardKind.kv =>
              widget.editing!.entries.entries
                  .map((e) => '${e.key}: ${e.value}')
                  .join('\n'),
            TextStoryBoardCardKind.list => widget.editing!.items.join('\n'),
            TextStoryBoardCardKind.meters =>
              widget.editing!.meters
                  .map(
                    (m) =>
                        '${m.label}: ${m.value}/${m.max}${m.unit.isNotEmpty ? " ${m.unit}" : ""}${m.tone != "accent" ? " | ${m.tone}" : ""}',
                  )
                  .join('\n'),
            TextStoryBoardCardKind.svg => widget.editing!.svg,
            TextStoryBoardCardKind.scene => widget.editing!.summary,
          },
  );

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      Navigator.pop(context);
      return;
    }
    final editing = widget.editing;
    final rawBody = _bodyCtrl.text;
    final id =
        editing?.id ??
        'card_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

    var text = '';
    var items = const <String>[];
    var entries = const <String, String>{};
    var checked = const <bool>[];
    var meters = const <TextStoryBoardMeter>[];
    var svg = '';
    var summary = editing?.summary ?? '';

    switch (_kind) {
      case TextStoryBoardCardKind.text:
        text = rawBody.trim();
      case TextStoryBoardCardKind.tags:
        items = List.unmodifiable(
          rawBody
              .split(RegExp(r'[,，\r\n]+'))
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty),
        );
      case TextStoryBoardCardKind.kv:
        final map = <String, String>{};
        for (final line in rawBody.split(RegExp(r'\r?\n'))) {
          final trimmed = line.trim();
          if (trimmed.isEmpty) continue;
          final sep = trimmed.indexOf(':');
          final cnSep = trimmed.indexOf('：');
          final idx = (sep >= 0 && (cnSep < 0 || sep < cnSep)) ? sep : cnSep;
          if (idx > 0) {
            map[trimmed.substring(0, idx).trim()] = trimmed
                .substring(idx + 1)
                .trim();
          } else {
            map[trimmed] = '';
          }
        }
        entries = Map.unmodifiable(map);
      case TextStoryBoardCardKind.list:
        final lines = rawBody
            .split(RegExp(r'\r?\n'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        items = List.unmodifiable(lines);
        final prevChecked = editing?.kind == TextStoryBoardCardKind.list
            ? editing!.checked
            : const <bool>[];
        checked = List.unmodifiable([
          for (var i = 0; i < lines.length; i++)
            i < prevChecked.length ? prevChecked[i] : false,
        ]);
      case TextStoryBoardCardKind.meters:
        final parsed = <TextStoryBoardMeter>[];
        for (final line in rawBody.split(RegExp(r'\r?\n'))) {
          final trimmed = line.trim();
          if (trimmed.isEmpty) continue;
          final parts = trimmed.split('|');
          final tone = parts.length > 1 ? parts[1].trim() : 'accent';
          final main = parts[0].trim();
          final colon = main.indexOf(':');
          final cnColon = main.indexOf('：');
          final idx = (colon >= 0 && (cnColon < 0 || colon < cnColon))
              ? colon
              : cnColon;
          if (idx <= 0) continue;
          final label = main.substring(0, idx).trim();
          final rhs = main.substring(idx + 1).trim();
          final match = RegExp(
            r'^(-?\d+(?:\.\d+)?)\s*/\s*(\d+(?:\.\d+)?)(?:\s+(.+))?$',
          ).firstMatch(rhs);
          if (match == null) continue;
          final val = double.tryParse(match.group(1)!) ?? 0;
          final max = double.tryParse(match.group(2)!) ?? 100;
          final unit = (match.group(3) ?? '').trim();
          if (label.isNotEmpty && max > 0) {
            parsed.add(
              TextStoryBoardMeter(
                label: label,
                value: val,
                max: max,
                unit: unit,
                tone: tone.isEmpty ? 'accent' : tone,
              ),
            );
          }
        }
        meters = List.unmodifiable(parsed);
      case TextStoryBoardCardKind.svg:
        svg = SceneHtmlSanitizer.sanitizeBoardSvg(rawBody) ?? rawBody.trim();
        if (summary.isEmpty) summary = title;
      case TextStoryBoardCardKind.scene:
        summary = rawBody.trim();
    }

    Navigator.pop(
      context,
      TextStoryBoardCard(
        id: id,
        title: title,
        kind: _kind,
        text: text,
        items: items,
        entries: entries,
        checked: checked,
        meters: meters,
        svg: svg,
        html: editing?.html ?? '',
        previousHtml: editing?.previousHtml ?? '',
        summary: summary,
        sceneState: editing?.sceneState ?? const {},
        stateSchema: editing?.stateSchema ?? const {},
        rpFields: editing?.rpFields ?? const [],
        actionsEmitted: editing?.actionsEmitted ?? const [],
        forgeSessionFile: editing?.forgeSessionFile,
        icon: _icon,
        tone: _tone,
        titleBorder: _titleBorder,
        titleFill: _titleFill,
        collapsed: editing?.collapsed ?? false,
        pinToContext: _pinned,
        updatedAt: DateTime.now(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.ui;
    const editableKinds = [
      TextStoryBoardCardKind.text,
      TextStoryBoardCardKind.tags,
      TextStoryBoardCardKind.kv,
      TextStoryBoardCardKind.list,
      TextStoryBoardCardKind.meters,
      TextStoryBoardCardKind.svg,
    ];
    final hint = switch (_kind) {
      TextStoryBoardCardKind.text => 'Freeform notes, current scene summary...',
      TextStoryBoardCardKind.tags => 'Comma or newline separated tags',
      TextStoryBoardCardKind.kv => 'Key: Value (one per line)',
      TextStoryBoardCardKind.list => 'One checklist item per line',
      TextStoryBoardCardKind.meters => 'SAN: 82/100 | accent (one per line)',
      TextStoryBoardCardKind.svg => '<svg viewBox="0 0 240 120">...</svg>',
      TextStoryBoardCardKind.scene => 'Scene summary',
    };
    return StudioDialogFrame(
      width: 468,
      title: widget.editing == null
          ? l.textStudio_boardAddCard
          : widget.editing!.title,
      body: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            _LabeledDialogField(
              label: l.textStudio_loreName,
              controller: _titleCtrl,
              autofocus: true,
            ),
            if (editableKinds.contains(_kind))
              UiSegmented<TextStoryBoardCardKind>(
                values: editableKinds,
                selected: _kind,
                height: 28,
                itemPadding: 7,
                bordered: true,
                labelOf: (k) => switch (k) {
                  TextStoryBoardCardKind.text => 'Text',
                  TextStoryBoardCardKind.tags => 'Tags',
                  TextStoryBoardCardKind.kv => 'KV',
                  TextStoryBoardCardKind.list => 'List',
                  TextStoryBoardCardKind.meters => 'Meters',
                  TextStoryBoardCardKind.svg => 'SVG',
                  TextStoryBoardCardKind.scene => 'Scene',
                },
                onChanged: (k) => setState(() => _kind = k),
              ),
            StudioTextField(
              controller: _bodyCtrl,
              hint: hint,
              minLines: 4,
              maxLines: 7,
            ),
            // #1 可选像素图标、颜色、边框与填充自定义
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: c.panel,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final key in _quickIcons)
                        InkWell(
                          onTap: () => setState(() => _icon = key),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _icon == key
                                  ? c.accent.withValues(alpha: .16)
                                  : c.control,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: _icon == key ? c.accent : c.border,
                              ),
                            ),
                            child: key.isEmpty
                                ? Icon(
                                    Icons.block_rounded,
                                    size: 12,
                                    color: c.faint,
                                  )
                                : TextPixelIcon(
                                    iconKey: key,
                                    size: 13,
                                    color: _tone.isNotEmpty
                                        ? resolveNarrativeToneColor(c, _tone)
                                        : c.ink,
                                  ),
                          ),
                        ),
                    ],
                  ),
                  Row(
                    spacing: 6,
                    children: [
                      for (final hex in _quickTones)
                        InkWell(
                          onTap: () => setState(() => _tone = hex),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            width: 20,
                            height: 20,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: hex.isEmpty
                                  ? c.control
                                  : resolveNarrativeToneColor(c, hex),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: _tone == hex ? c.ink : c.border,
                                width: _tone == hex ? 1.8 : 1,
                              ),
                            ),
                            child: hex.isEmpty
                                ? Icon(
                                    Icons.format_color_reset_rounded,
                                    size: 11,
                                    color: c.muted,
                                  )
                                : null,
                          ),
                        ),
                      const Spacer(),
                      InkWell(
                        onTap: () =>
                            setState(() => _titleBorder = !_titleBorder),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _titleBorder
                                ? c.accent.withValues(alpha: .16)
                                : c.control,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: _titleBorder ? c.accent : c.border,
                            ),
                          ),
                          child: Text(
                            'B',
                            style: UiText.mono(
                              10.5,
                              weight: FontWeight.w600,
                              color: _titleBorder ? c.ink : c.muted,
                            ),
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () => setState(() => _titleFill = !_titleFill),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _titleFill
                                ? c.accent.withValues(alpha: .16)
                                : c.control,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: _titleFill ? c.accent : c.border,
                            ),
                          ),
                          child: Text(
                            'F',
                            style: UiText.mono(
                              10.5,
                              weight: FontWeight.w600,
                              color: _titleFill ? c.ink : c.muted,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _pinned = !_pinned),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l.textStudio_boardPinContext,
                        style: UiText.sans(11.5, color: c.muted),
                      ),
                    ),
                    UiSwitch(value: _pinned),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        StudioDialogBtn(
          label: l.common_cancel,
          onPressed: () => Navigator.pop(context),
        ),
        StudioDialogBtn(
          label: l.common_confirm,
          tone: StudioDialogBtnTone.primary,
          onPressed: _submit,
        ),
      ],
    );
  }
}

/// B10-4：「模块化静态预设」延伸胶囊托盘。
/// 顶部展示标题、实时启用统计与「编辑」入口；下方直接以胶囊呈现当前启用的模块，
/// 悬停预览正文与 token，点击直达该模块编辑，右侧 × 可就地停用。
class _PromptModulesInlineTray extends StatelessWidget {
  const _PromptModulesInlineTray({
    required this.modules,
    required this.onOpenEditor,
    required this.onDisableModule,
  });

  final List<TextPromptModule> modules;
  final ValueChanged<String?> onOpenEditor;
  final ValueChanged<String> onDisableModule;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final enabled = modules.where((m) => m.enabled).toList();
    final enabledTokens = enabled.fold<int>(
      0,
      (sum, m) => sum + estimateTextTokens(m.content),
    );
    final summaryText = enabled.isNotEmpty
        ? '${enabled.length}/${modules.length} · ${enabledTokens}t'
        : (modules.isNotEmpty ? '0/${modules.length}' : '未启用');

    return Container(
      key: const Key('text-studio-modules-tray'),
      decoration: BoxDecoration(
        color: c.control.withValues(alpha: c.dark ? .72 : .65),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: const Key('text-studio-configure-modules-btn'),
            onTap: () => onOpenEditor(null),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
              child: Row(
                spacing: 6,
                children: [
                  Icon(
                    Icons.view_module_outlined,
                    size: 13.5,
                    color: enabled.isNotEmpty ? c.accent : c.muted,
                  ),
                  Text(
                    '模块化静态预设',
                    style: UiText.sans(
                      11.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: Text(
                      summaryText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.mono(
                        10,
                        color: enabled.isNotEmpty ? c.ok : c.faint,
                      ),
                    ),
                  ),
                  Text(
                    '编辑',
                    style: UiText.sans(
                      11,
                      weight: FontWeight.w600,
                      color: c.accent,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(height: 1, color: c.border.withValues(alpha: .72)),
          Container(
            color: c.card,
            padding: const EdgeInsets.fromLTRB(8, 7, 8, 8),
            child: enabled.isEmpty
                ? InkWell(
                    onTap: () => onOpenEditor(null),
                    borderRadius: BorderRadius.circular(5),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 2,
                      ),
                      child: Text(
                        modules.isEmpty
                            ? '暂未启用预设模块 · 点击编辑添加或载入模板'
                            : '已有 ${modules.length} 个模块但均未启用',
                        style: UiText.sans(10.5, color: c.faint),
                      ),
                    ),
                  )
                : Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: [
                      for (final m in enabled)
                        _PromptModuleCapsulePill(
                          module: m,
                          onTap: () => onOpenEditor(m.id),
                          onDisable: () => onDisableModule(m.id),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _PromptModuleCapsulePill extends StatefulWidget {
  const _PromptModuleCapsulePill({
    required this.module,
    required this.onTap,
    required this.onDisable,
  });

  final TextPromptModule module;
  final VoidCallback onTap;
  final VoidCallback onDisable;

  @override
  State<_PromptModuleCapsulePill> createState() =>
      _PromptModuleCapsulePillState();
}

class _PromptModuleCapsulePillState extends State<_PromptModuleCapsulePill> {
  var _hover = false;
  var _closeHover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final m = widget.module;
    final title = m.name.trim().isEmpty ? '未命名模块' : m.name.trim();
    final body = m.content.trim();
    final tokens = estimateTextTokens(body);
    final preview = body.isEmpty
        ? '（空白模块）'
        : (body.length > 140 ? '${body.substring(0, 140)}…' : body);

    return Tooltip(
      waitDuration: const Duration(milliseconds: 260),
      message: '$title · $tokens tok\n$preview',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Container(
          key: Key('text-studio-module-pill-${m.id}'),
          height: 23,
          padding: const EdgeInsets.fromLTRB(8, 0, 4, 0),
          decoration: BoxDecoration(
            color: _hover ? c.hover : c.raised,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: _hover ? c.strong : c.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 168),
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      10.5,
                      weight: FontWeight.w500,
                      color: c.ink,
                    ),
                  ),
                ),
              ),
              Tooltip(
                message: '停用此模块',
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onEnter: (_) => setState(() => _closeHover = true),
                  onExit: (_) => setState(() => _closeHover = false),
                  child: GestureDetector(
                    key: Key('text-studio-module-pill-disable-${m.id}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onDisable,
                    child: Container(
                      width: 15,
                      height: 15,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _closeHover ? c.control : Colors.transparent,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.close_rounded,
                        size: 11,
                        color: _closeHover ? c.ink : c.faint,
                      ),
                    ),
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
