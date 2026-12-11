import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../kit/ui_colors.dart';
import '../kit/ui_text.dart';
import 'writing_studio_contract.dart';
import 'writing_studio_icons.dart';

/// 方案 C · 极简书签叠层模型编排器：
/// - 顶栏入口采用无边框纯图标+文字（主笔经典钢笔尖 + 型号 + `/` + 资料员馆藏三册书架 + 型号或「无资料员」）；
/// - 点开后呈上下两张书签卡：上方为主笔，下方为暖棕书脊资料员（含启用开关）；
/// - 下拉箭头直接紧贴各自模型名称右侧（点击即在卡片内顺滑展开按服务商分组的模型列表），
///   右侧仅保留干干净净的思考档位分段器。
class WritingOrchestratorButton extends StatefulWidget {
  const WritingOrchestratorButton({
    super.key,
    required this.data,
    required this.actions,
  });

  final WritingStudioViewData data;
  final WritingStudioActions actions;

  @override
  State<WritingOrchestratorButton> createState() =>
      _WritingOrchestratorButtonState();
}

class _WritingOrchestratorButtonState extends State<WritingOrchestratorButton> {
  final _triggerKey = GlobalKey();
  OverlayEntry? _overlay;
  bool _hover = false;

  bool get _open => _overlay != null;

  @override
  void didUpdateWidget(covariant WritingOrchestratorButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_overlay != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _overlay?.markNeedsBuild();
      });
    }
  }

  @override
  void dispose() {
    _close(notify: false);
    super.dispose();
  }

  void _toggle() {
    if (_open) {
      _close();
    } else {
      _show();
    }
  }

  void _close({bool notify = true}) {
    _overlay?.remove();
    _overlay = null;
    if (notify && mounted) setState(() {});
  }

  Rect _measureTriggerRect() {
    final box = _triggerKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) {
      return const Rect.fromLTWH(240, 44, 240, 28);
    }
    final topLeft = box.localToGlobal(Offset.zero);
    return topLeft & box.size;
  }

  void _show() {
    final overlay = Overlay.of(context, rootOverlay: true);
    final anchorRect = _measureTriggerRect();
    _overlay = OverlayEntry(
      builder: (ctx) => _WritingOrchestratorOverlay(
        anchorRect: anchorRect,
        data: widget.data,
        actions: widget.actions,
        onClose: _close,
      ),
    );
    overlay.insert(_overlay!);
    setState(() {});
  }

  String _shortModelLabel(String providerId, String modelId) {
    if (modelId.isEmpty) return '未选模型';
    for (final m in widget.data.availableModels) {
      if (m.matches(providerId, modelId)) return m.label.trim();
    }
    return modelId.trim();
  }

  static String _effortZh(String effort) => switch (effort) {
    'off' || 'none' => '关',
    'minimal' => '极低',
    'low' => '低',
    'medium' => '中',
    'high' => '高',
    'xhigh' || 'max' => '极高',
    _ => effort,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final d = widget.data;
    final writerName = _shortModelLabel(
      d.resolvedWriterProviderId,
      d.resolvedWriterModelId,
    );
    final archName = _shortModelLabel(
      d.resolvedArchivistProviderId,
      d.resolvedArchivistModelId,
    );
    final archAccent = WritingArchivistPalette.accent(c);
    final archText = WritingArchivistPalette.text(c);

    return KeyedSubtree(
      key: _triggerKey,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          key: const Key('writing-orchestrator-trigger'),
          behavior: HitTestBehavior.opaque,
          onTap: _toggle,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: _open || _hover ? c.hover : Colors.transparent,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                WritingWriterIcon(
                  size: 13.5,
                  color: d.resolvedWriterModelId.isEmpty ? c.faint : c.muted,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    writerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      12,
                      weight: FontWeight.w500,
                      color: c.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  _effortZh(d.resolvedWriterEffort),
                  style: UiText.mono(10.5, color: c.faint),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    '/',
                    style: UiText.mono(
                      11,
                      color: c.strong.withValues(alpha: 0.7),
                    ),
                  ),
                ),
                if (d.archivistEnabled) ...[
                  WritingArchivistIcon(
                    size: 13.5,
                    color: archAccent,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      archName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.sans(
                        12,
                        weight: FontWeight.w500,
                        color: archText,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    key: const Key('writing-orchestrator-archivist-effort'),
                    _effortZh(d.resolvedArchivistEffort),
                    style: UiText.mono(10.5, color: archAccent.withValues(alpha: 0.78)),
                  ),
                ] else ...[
                  Text(
                    '无资料员',
                    style: UiText.sans(11.5, color: c.faint),
                  ),
                ],
                const SizedBox(width: 4),
                Icon(
                  _open
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 14,
                  color: c.faint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WritingOrchestratorOverlay extends StatefulWidget {
  const _WritingOrchestratorOverlay({
    required this.anchorRect,
    required this.data,
    required this.actions,
    required this.onClose,
  });

  final Rect anchorRect;
  final WritingStudioViewData data;
  final WritingStudioActions actions;
  final VoidCallback onClose;

  @override
  State<_WritingOrchestratorOverlay> createState() =>
      _WritingOrchestratorOverlayState();
}

class _WritingOrchestratorOverlayState
    extends State<_WritingOrchestratorOverlay> {
  /// `'writer'` | `'archivist'` | null
  String? _expandedRole;

  Map<String, List<WritingModelChoice>> _groupModels() {
    final map = <String, List<WritingModelChoice>>{};
    for (final m in widget.data.availableModels) {
      map.putIfAbsent(m.providerName, () => []).add(m);
    }
    return map;
  }

  WritingModelChoice? _findModel(String pid, String mid) {
    for (final m in widget.data.availableModels) {
      if (m.matches(pid, mid)) return m;
    }
    return null;
  }

  List<(String, String)> _effortOptionsFor(
    String pid,
    String mid, {
    required List<String> fallback,
  }) {
    final model = _findModel(pid, mid);
    final raw = model != null ? model.efforts : fallback;
    if (raw.isEmpty) return const [];
    final picked = raw.length <= 4 ? raw : raw.take(4).toList();
    return [
      for (final id in picked)
        (
          id,
          switch (id) {
            'none' || 'off' => '关',
            'minimal' => '极低',
            'low' => '低',
            'medium' => '中',
            'high' => '高',
            'xhigh' || 'max' => '极高',
            _ => id,
          },
        ),
    ];
  }

  String _normalizeSelectedEffort(String raw, List<(String, String)> opts) {
    if (opts.any((e) => e.$1 == raw)) return raw;
    if (raw == 'off' && opts.any((e) => e.$1 == 'none')) return 'none';
    if (raw == 'none' && opts.any((e) => e.$1 == 'off')) return 'off';
    return raw;
  }

  String _displayModel(String pid, String mid) {
    if (mid.isEmpty) return '未配置第三方模型';
    return _findModel(pid, mid)?.label ?? mid;
  }

  String _displayProvider(String pid, String mid) {
    return _findModel(pid, mid)?.providerName ?? (pid.isEmpty ? '' : pid);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final d = widget.data;
    final grouped = _groupModels();
    final archAccent = WritingArchivistPalette.accent(c);
    final archText = WritingArchivistPalette.text(c);

    final screen = MediaQuery.sizeOf(context);
    const popoverWidth = 384.0;
    final left = (widget.anchorRect.right - popoverWidth)
        .clamp(12.0, math.max(12.0, screen.width - popoverWidth - 12.0))
        .toDouble();
    final top = (widget.anchorRect.bottom + 6.0)
        .clamp(12.0, math.max(12.0, screen.height - 220.0))
        .toDouble();
    final maxHeight = math.max(240.0, math.min(560.0, screen.height - top - 16.0));

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: widget.onClose,
          ),
        ),
        Positioned(
          left: left,
          top: top,
          width: popoverWidth,
          child: Material(
            color: Colors.transparent,
            child: Container(
              key: const Key('writing-orchestrator-popover'),
              constraints: BoxConstraints(maxHeight: maxHeight),
              decoration: BoxDecoration(
                color: c.panel,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.border),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: c.dark ? 0.52 : 0.16),
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Header
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
                      child: Row(
                        children: [
                          Text(
                            '写作模型编排',
                            style: UiText.sans(
                              12.5,
                              weight: FontWeight.w600,
                              color: c.ink,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            d.archivistEnabled ? '双代理协同' : '单主笔直管',
                            style: UiText.mono(
                              10.5,
                              color: d.archivistEnabled ? archAccent : c.faint,
                            ),
                          ),
                          const Spacer(),
                          InkWell(
                            onTap: () {
                              widget.onClose();
                              widget.actions.onOpenModelSettings();
                            },
                            borderRadius: BorderRadius.circular(4),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 2,
                              ),
                              child: Text(
                                '模型设置 ↗',
                                style: UiText.sans(11, color: c.muted),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Bookmark Card 1: Main Writer
                    _BookmarkCard(
                      key: const Key('writing-orchestrator-writer-card'),
                      spineColor: c.ink.withValues(alpha: 0.72),
                      backgroundColor: c.card,
                      borderColor: _expandedRole == 'writer'
                          ? c.strong
                          : c.border,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // 第一行：角色名与定位（右侧彻底留空，不再孤挂箭头）
                                Row(
                                  children: [
                                    WritingWriterIcon(size: 14, color: c.ink),
                                    const SizedBox(width: 6),
                                    Text(
                                      '主笔',
                                      style: UiText.sans(
                                        12.5,
                                        weight: FontWeight.w600,
                                        color: c.ink,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '只负责创作与落笔',
                                      style: UiText.sans(11, color: c.faint),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                // 第二行：左侧「模型名 ▾」触发展开，右侧干净思考档位
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          _ModelNameDropdownTrigger(
                                            key: const Key(
                                              'writing-orchestrator-writer-model-trigger',
                                            ),
                                            label: _displayModel(
                                              d.resolvedWriterProviderId,
                                              d.resolvedWriterModelId,
                                            ),
                                            expanded:
                                                _expandedRole == 'writer',
                                            textColor: c.ink,
                                            chevronColor: c.muted,
                                            onTap: () => setState(() {
                                              _expandedRole =
                                                  _expandedRole == 'writer'
                                                  ? null
                                                  : 'writer';
                                            }),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${_displayProvider(d.resolvedWriterProviderId, d.resolvedWriterModelId)} · 始终保留历史思维链',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: UiText.sans(
                                              10.5,
                                              color: c.faint,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (_effortOptionsFor(
                                      d.resolvedWriterProviderId,
                                      d.resolvedWriterModelId,
                                      fallback: const [
                                        'low',
                                        'medium',
                                        'high',
                                      ],
                                    ) case final writerEfforts
                                        when writerEfforts.isNotEmpty) ...[
                                      const SizedBox(width: 8),
                                      _EffortSegment(
                                        options: writerEfforts,
                                        selected: _normalizeSelectedEffort(
                                          d.resolvedWriterEffort,
                                          writerEfforts,
                                        ),
                                        accent: c.ink,
                                        onSelect:
                                            widget.actions.onSetWriterEffort,
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (_expandedRole == 'writer')
                            _ModelPickerList(
                              key: const Key(
                                'writing-orchestrator-writer-picker',
                              ),
                              grouped: grouped,
                              selectedProviderId: d.resolvedWriterProviderId,
                              selectedModelId: d.resolvedWriterModelId,
                              accent: c.ink,
                              onPick: (m) {
                                widget.actions.onSetWriterModel(
                                  m.providerId,
                                  m.modelId,
                                );
                                setState(() => _expandedRole = null);
                              },
                            ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 8),

                    // Bookmark Card 2: Independent Archivist (Warm Book-Spine Brown)
                    _BookmarkCard(
                      key: const Key('writing-orchestrator-archivist-card'),
                      spineColor: d.archivistEnabled
                          ? archAccent
                          : c.strong.withValues(alpha: 0.45),
                      backgroundColor: d.archivistEnabled
                          ? WritingArchivistPalette.bannerBg(c)
                          : c.card.withValues(alpha: 0.7),
                      borderColor: d.archivistEnabled
                          ? (_expandedRole == 'archivist'
                                ? archAccent
                                : WritingArchivistPalette.border(c))
                          : c.border,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    WritingArchivistIcon(
                                      size: 14,
                                      color: d.archivistEnabled
                                          ? archAccent
                                          : c.faint,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '独立资料员',
                                      style: UiText.sans(
                                        12.5,
                                        weight: FontWeight.w600,
                                        color: d.archivistEnabled
                                            ? archText
                                            : c.muted,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '建索引 · 承接检索',
                                      style: UiText.sans(11, color: c.faint),
                                    ),
                                    const Spacer(),
                                    SizedBox(
                                      height: 22,
                                      child: Transform.scale(
                                        scale: 0.78,
                                        alignment: Alignment.centerRight,
                                        child: Switch(
                                          key: const Key(
                                            'writing-orchestrator-archivist-switch',
                                          ),
                                          value: d.archivistEnabled,
                                          activeThumbColor: c.dark
                                              ? const Color(0xFF191613)
                                              : Colors.white,
                                          activeTrackColor: archAccent,
                                          onChanged: (v) {
                                            widget.actions
                                                .onSetArchivistEnabled(v);
                                            if (!v &&
                                                _expandedRole == 'archivist') {
                                              setState(
                                                () => _expandedRole = null,
                                              );
                                            }
                                          },
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                if (!d.archivistEnabled)
                                  Text(
                                    '已切至单主笔直管：主笔直接查阅前文与维护资料索引，右侧常驻资料员侧栏已关闭。',
                                    style: UiText.sans(
                                      11.5,
                                      color: c.faint,
                                    ).copyWith(height: 1.5),
                                  )
                                else
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            _ModelNameDropdownTrigger(
                                              key: const Key(
                                                'writing-orchestrator-archivist-model-trigger',
                                              ),
                                              label: _displayModel(
                                                d.resolvedArchivistProviderId,
                                                d.resolvedArchivistModelId,
                                              ),
                                              expanded:
                                                  _expandedRole == 'archivist',
                                              textColor: archText,
                                              chevronColor: archAccent,
                                              onTap: () => setState(() {
                                                _expandedRole =
                                                    _expandedRole == 'archivist'
                                                    ? null
                                                    : 'archivist';
                                              }),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${_displayProvider(d.resolvedArchivistProviderId, d.resolvedArchivistModelId)} · 推荐便宜快模型',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: UiText.sans(
                                                10.5,
                                                color: c.faint,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (_effortOptionsFor(
                                        d.resolvedArchivistProviderId,
                                        d.resolvedArchivistModelId,
                                        fallback: const [
                                          'none',
                                          'low',
                                          'medium',
                                        ],
                                      ) case final archEfforts
                                          when archEfforts.isNotEmpty) ...[
                                        const SizedBox(width: 8),
                                        _EffortSegment(
                                          options: archEfforts,
                                          selected: _normalizeSelectedEffort(
                                            d.resolvedArchivistEffort,
                                            archEfforts,
                                          ),
                                          accent: archAccent,
                                          onSelect: widget
                                              .actions
                                              .onSetArchivistEffort,
                                        ),
                                      ],
                                    ],
                                  ),
                                if (d.archivistEnabled &&
                                    widget.actions.onSetAutoIndexEnabled !=
                                        null) ...[
                                  const SizedBox(height: 8),
                                  Divider(
                                    height: 1,
                                    color: WritingArchivistPalette.border(c)
                                        .withValues(alpha: 0.6),
                                  ),
                                  const SizedBox(height: 7),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '写完 / 修订后后台自动增量入库',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: UiText.sans(
                                            11,
                                            color: c.muted,
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                        height: 20,
                                        child: Transform.scale(
                                          scale: 0.72,
                                          alignment: Alignment.centerRight,
                                          child: Switch(
                                            key: const Key(
                                              'writing-orchestrator-auto-index-switch',
                                            ),
                                            value: d.autoIndexEnabled,
                                            activeThumbColor: c.dark
                                                ? const Color(0xFF191613)
                                                : Colors.white,
                                            activeTrackColor: archAccent,
                                            onChanged: widget
                                                .actions
                                                .onSetAutoIndexEnabled,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (d.archivistEnabled &&
                              _expandedRole == 'archivist')
                            _ModelPickerList(
                              key: const Key(
                                'writing-orchestrator-archivist-picker',
                              ),
                              grouped: grouped,
                              selectedProviderId: d.resolvedArchivistProviderId,
                              selectedModelId: d.resolvedArchivistModelId,
                              accent: archAccent,
                              onPick: (m) {
                                widget.actions.onSetArchivistModel(
                                  m.providerId,
                                  m.modelId,
                                );
                                setState(() => _expandedRole = null);
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 紧贴模型名称的点击展开触发器（悬停轻底色反馈，彻底替代角落/思考条旁的孤立箭头）。
class _ModelNameDropdownTrigger extends StatefulWidget {
  const _ModelNameDropdownTrigger({
    super.key,
    required this.label,
    required this.expanded,
    required this.textColor,
    required this.chevronColor,
    required this.onTap,
  });

  final String label;
  final bool expanded;
  final Color textColor;
  final Color chevronColor;
  final VoidCallback onTap;

  @override
  State<_ModelNameDropdownTrigger> createState() =>
      _ModelNameDropdownTriggerState();
}

class _ModelNameDropdownTriggerState extends State<_ModelNameDropdownTrigger> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Transform.translate(
          offset: const Offset(-5, 0),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(
              color: widget.expanded || _hover
                  ? c.hover.withValues(alpha: 0.85)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.sans(
                      13,
                      weight: FontWeight.w600,
                      color: widget.textColor,
                    ),
                  ),
                ),
                const SizedBox(width: 3),
                Icon(
                  widget.expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 15,
                  color: widget.chevronColor,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 无 `IntrinsicHeight` 的书签卡容器（使用 Stack + Positioned 左侧 3px 书脊，
/// 彻底避免内部展开可滚动模型列表时触发 RenderViewport intrinsic 异常）。
class _BookmarkCard extends StatelessWidget {
  const _BookmarkCard({
    super.key,
    required this.spineColor,
    required this.backgroundColor,
    required this.borderColor,
    required this.child,
  });

  final Color spineColor;
  final Color backgroundColor;
  final Color borderColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor),
        ),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 3),
              child: child,
            ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 3,
              child: IgnorePointer(
                child: ColoredBox(color: spineColor),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EffortSegment extends StatelessWidget {
  const _EffortSegment({
    required this.options,
    required this.selected,
    required this.accent,
    required this.onSelect,
  });

  final List<(String, String)> options;
  final String selected;
  final Color accent;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: c.dark ? const Color(0xFF101010) : c.control,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: c.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (id, label) in options)
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelect(id),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: selected == id
                        ? accent.withValues(alpha: 0.18)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    label,
                    style: UiText.sans(
                      10.5,
                      weight: selected == id
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: selected == id ? accent : c.faint,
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

class _ModelPickerList extends StatelessWidget {
  const _ModelPickerList({
    super.key,
    required this.grouped,
    required this.selectedProviderId,
    required this.selectedModelId,
    required this.accent,
    required this.onPick,
  });

  final Map<String, List<WritingModelChoice>> grouped;
  final String selectedProviderId;
  final String selectedModelId;
  final Color accent;
  final ValueChanged<WritingModelChoice> onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    if (grouped.isEmpty) {
      return Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: c.border)),
        ),
        child: Text(
          '暂无已启用的第三方模型，请先前往「模型设置」配置 API。',
          style: UiText.sans(11.5, color: c.faint),
        ),
      );
    }
    return Container(
      constraints: const BoxConstraints(maxHeight: 240),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final entry in grouped.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 3),
                child: Text(
                  entry.key,
                  style: UiText.mono(
                    10,
                    color: c.faint,
                    weight: FontWeight.w500,
                  ),
                ),
              ),
              for (final m in entry.value)
                _ModelPickerRow(
                  choice: m,
                  selected: m.matches(selectedProviderId, selectedModelId),
                  accent: accent,
                  onTap: () => onPick(m),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ModelPickerRow extends StatefulWidget {
  const _ModelPickerRow({
    required this.choice,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final WritingModelChoice choice;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  State<_ModelPickerRow> createState() => _ModelPickerRowState();
}

class _ModelPickerRowState extends State<_ModelPickerRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: widget.selected
                ? widget.accent.withValues(alpha: 0.14)
                : (_hover ? c.hover : Colors.transparent),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.choice.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.sans(
                    12,
                    weight: widget.selected ? FontWeight.w600 : FontWeight.w400,
                    color: widget.selected ? widget.accent : c.ink,
                  ),
                ),
              ),
              if (widget.choice.isFast)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(
                    '快',
                    style: UiText.mono(10, color: c.faint),
                  ),
                ),
              if (widget.selected)
                Icon(Icons.check_rounded, size: 14, color: widget.accent),
            ],
          ),
        ),
      ),
    );
  }
}
