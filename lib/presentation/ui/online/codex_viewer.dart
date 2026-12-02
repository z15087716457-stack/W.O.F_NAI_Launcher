import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_lib_controls.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_text.dart';
import 'codex_contract.dart';
import 'codex_inspector.dart';
import 'online_contract.dart';

/// 法典图鉴全屏大图查看器宿主：深色舞台 + 左右切换词条/多图 + PNG 原图切换 + 右侧检查器复用。
class CodexViewerHost extends StatefulWidget {
  const CodexViewerHost({
    super.key,
    required this.open,
    required this.codex,
    required this.sendContext,
    required this.actions,
    required this.onClose,
    required this.onRequestSend,
    required this.onChooseSend,
    required this.child,
  });

  final bool open;
  final CodexViewData codex;
  final OnlineSendContext sendContext;
  final CodexActions actions;
  final VoidCallback onClose;
  final void Function(String entryKey, UiPopoverAnchor anchor) onRequestSend;
  final void Function(String entryKey, UiPopoverAnchor anchor) onChooseSend;
  final Widget child;

  @override
  State<CodexViewerHost> createState() => _CodexViewerHostState();
}

class _CodexViewerHostState extends State<CodexViewerHost> {
  final _portal = OverlayPortalController();
  bool _showInspector = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _portal.show();
    });
  }

  @override
  void didUpdateWidget(covariant CodexViewerHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.open && widget.open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _portal.show();
      });
    }
  }

  void _stepEntry(int delta) {
    final items = widget.codex.items;
    final cur = widget.codex.selectedKey;
    if (items.isEmpty || cur == null) return;
    final idx = items.indexWhere((e) => e.key == cur);
    if (idx < 0) return;
    final nextIdx = idx + delta;
    if (nextIdx >= 0 && nextIdx < items.length) {
      widget.actions.onSelectEntry(items[nextIdx].key);
    }
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) {
        final detail = widget.codex.detail;
        if (!widget.open || detail == null) return const SizedBox.shrink();
        final media = detail.currentMedia;
        final provider =
            detail.showOriginal && media?.original != null
                ? media!.original
                : media?.display ?? media?.thumb;
        final items = widget.codex.items;
        final idx = items.indexWhere((e) => e.key == detail.card.key);
        final canPrev = idx > 0;
        final canNext = idx >= 0 && idx < items.length - 1;
        final l10n = context.l10n;

        return Positioned.fill(
          child: Focus(
            autofocus: true,
            onKeyEvent: (_, e) {
              if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
                return KeyEventResult.ignored;
              }
              if (e.logicalKey == LogicalKeyboardKey.escape) {
                widget.onClose();
                return KeyEventResult.handled;
              }
              if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
                if (detail.activeMediaIndex > 0) {
                  widget.actions.onSelectMedia(detail.activeMediaIndex - 1);
                } else {
                  _stepEntry(-1);
                }
                return KeyEventResult.handled;
              }
              if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
                if (detail.activeMediaIndex + 1 < detail.media.length) {
                  widget.actions.onSelectMedia(detail.activeMediaIndex + 1);
                } else {
                  _stepEntry(1);
                }
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Material(
              color: const Color(0xEC0C0C0E),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: InteractiveViewer(
                            minScale: 0.5,
                            maxScale: 4.0,
                            child: Center(
                              child: provider != null
                                  ? Image(
                                      image: provider,
                                      fit: BoxFit.contain,
                                      gaplessPlayback: true,
                                    )
                                  : const UiGlyph(
                                      UiGlyphs.image,
                                      size: 40,
                                      color: Colors.white38,
                                    ),
                            ),
                          ),
                        ),
                        // 顶部控制条
                        Positioned(
                          top: 14,
                          left: 16,
                          right: 16,
                          child: Row(
                            spacing: 8,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black54,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  detail.card.title,
                                  style: UiText.sans(
                                    13,
                                    weight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              if (detail.currentHasOriginal)
                                UiBtn(
                                  size: UiBtnSize.small,
                                  tone: detail.showOriginal
                                      ? UiBtnTone.primary
                                      : UiBtnTone.normal,
                                  onTap: () => widget.actions
                                      .onShowOriginalChanged(!detail.showOriginal),
                                  children: [
                                    const UiGlyph(UiGlyphs.eye, size: 12),
                                    Text(
                                      detail.showOriginal
                                          ? l10n.codex_showingOriginal
                                          : l10n.codex_showOriginal,
                                    ),
                                  ],
                                ),
                              const Spacer(),
                              UiIconBox(
                                glyph: UiGlyphs.panel,
                                color: Colors.white,
                                tone: _showInspector
                                    ? UiIconBoxTone.on
                                    : UiIconBoxTone.plain,
                                onTap: () => setState(
                                  () => _showInspector = !_showInspector,
                                ),
                              ),
                              UiIconBox(
                                glyph: UiGlyphs.close,
                                color: Colors.white,
                                onTap: widget.onClose,
                              ),
                            ],
                          ),
                        ),
                        if (canPrev)
                          Positioned(
                            left: 16,
                            top: 0,
                            bottom: 0,
                            child: Center(
                              child: UiPressable(
                                onTap: () => _stepEntry(-1),
                                builder: (context, hover) => Container(
                                  width: 40,
                                  height: 40,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: hover
                                        ? Colors.white24
                                        : Colors.black54,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const UiGlyph(
                                    UiGlyphs.chevronLeft,
                                    size: 18,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (canNext)
                          Positioned(
                            right: 16,
                            top: 0,
                            bottom: 0,
                            child: Center(
                              child: UiPressable(
                                onTap: () => _stepEntry(1),
                                builder: (context, hover) => Container(
                                  width: 40,
                                  height: 40,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: hover
                                        ? Colors.white24
                                        : Colors.black54,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const UiGlyph(
                                    UiGlyphs.chevronRight,
                                    size: 18,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_showInspector)
                    CodexInspector(
                      codex: widget.codex,
                      sendContext: widget.sendContext,
                      actions: widget.actions,
                      onOpenViewer: () {},
                      onRequestSend: widget.onRequestSend,
                      onChooseSend: widget.onChooseSend,
                      viewer: true,
                    ),
                ],
              ),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}
