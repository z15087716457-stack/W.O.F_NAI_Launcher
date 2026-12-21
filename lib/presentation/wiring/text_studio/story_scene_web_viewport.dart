import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../../data/models/text_studio/scene_html_sanitizer.dart';
import '../../../data/models/text_studio/text_studio_models.dart';
import '../../ui/kit/ui_colors.dart';
import '../../ui/kit/ui_text.dart';
import '../../ui/text_studio/scene_forge_icon.dart'
    show buildStudioThemeCssVars;
import '../../ui/text_studio/text_pixel_icon.dart';

/// 动态面板 2.0 `scene` 卡片的真实离线 WebView2 沙盒视口：
/// - 严格离线 CSP + 注入 Geist 深浅色 CSS 变量与 `window.storyHost` 双向桥接；
/// - 仅 `sceneState` / 主题 / 生成态 / 暂停态变化时走 `evaluateJavascript` 零刷新热推送；
/// - 仅在 `card.id` 或 `card.html` 变更时重载文档；
/// - Windows 模态弹窗打开时自动退让（`hiddenForModal`），防止原生 WebView2 HWND 遮挡弹窗。
class StorySceneWebViewport extends StatefulWidget {
  const StorySceneWebViewport({
    super.key,
    required this.card,
    required this.generating,
    required this.paused,
    required this.hiddenForModal,
    required this.onSetState,
    required this.onSendAction,
    required this.onFillInput,
  });

  final TextStoryBoardCard card;
  final bool generating;
  final bool paused;
  final bool hiddenForModal;
  final void Function(Map<String, dynamic> patch) onSetState;
  final void Function(String text, TextComposerMode mode) onSendAction;
  final void Function(String text, TextComposerMode mode) onFillInput;

  @override
  State<StorySceneWebViewport> createState() => _StorySceneWebViewportState();
}

class _StorySceneWebViewportState extends State<StorySceneWebViewport> {
  InAppWebViewController? _controller;
  bool _loaded = false;
  late String _loadedCardId = widget.card.id;
  late String _loadedHtml = widget.card.html;
  late String _lastStateJson = jsonEncode(widget.card.sceneState);
  bool? _lastDark;
  bool _lastGenerating = false;
  bool _lastPaused = false;

  String _buildDocument(BuildContext context) {
    final c = context.ui;
    return SceneHtmlSanitizer.buildSandboxedSceneDocument(
      html: widget.card.html,
      initialState: widget.card.sceneState,
      cssVars: buildStudioThemeCssVars(c),
      dark: c.dark,
      generating: widget.generating,
      paused: widget.paused,
    );
  }

  void _pushStateIfNeeded() {
    final ctrl = _controller;
    if (ctrl == null || !_loaded) return;
    final nextJson = jsonEncode(widget.card.sceneState);
    if (nextJson == _lastStateJson) return;
    _lastStateJson = nextJson;
    unawaited(
      ctrl
          .evaluateJavascript(
            source:
                'if(window.__storyHostPushState){window.__storyHostPushState($nextJson);}',
          )
          .catchError((Object _) => null),
    );
  }

  void _pushFlagsAndTheme(UiColors c) {
    final ctrl = _controller;
    if (ctrl == null || !_loaded) return;
    if (_lastDark != c.dark) {
      _lastDark = c.dark;
      final varsJson = jsonEncode(buildStudioThemeCssVars(c));
      unawaited(
        ctrl
            .evaluateJavascript(
              source:
                  'if(window.__storyHostPushTheme){window.__storyHostPushTheme(${c.dark},$varsJson);}',
            )
            .catchError((Object _) => null),
      );
    }
    if (_lastGenerating != widget.generating) {
      _lastGenerating = widget.generating;
      unawaited(
        ctrl
            .evaluateJavascript(
              source:
                  'if(window.__storyHostPushGenerating){window.__storyHostPushGenerating(${widget.generating});}',
            )
            .catchError((Object _) => null),
      );
    }
    if (_lastPaused != widget.paused) {
      _lastPaused = widget.paused;
      unawaited(
        ctrl
            .evaluateJavascript(
              source:
                  'if(window.__storyHostPushPaused){window.__storyHostPushPaused(${widget.paused});}',
            )
            .catchError((Object _) => null),
      );
    }
  }

  @override
  void didUpdateWidget(covariant StorySceneWebViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.hiddenForModal) {
      _controller = null;
      _loaded = false;
      return;
    }
    final ctrl = _controller;
    if (ctrl == null) return;

    final htmlChanged =
        widget.card.id != _loadedCardId || widget.card.html != _loadedHtml;
    if (htmlChanged) {
      _loadedCardId = widget.card.id;
      _loadedHtml = widget.card.html;
      _lastStateJson = jsonEncode(widget.card.sceneState);
      _loaded = false;
      unawaited(
        ctrl
            .loadData(
              data: _buildDocument(context),
              mimeType: 'text/html',
              encoding: 'utf-8',
              baseUrl: WebUri('about:blank'),
            )
            .catchError((Object _) {}),
      );
      return;
    }

    _pushStateIfNeeded();
    _pushFlagsAndTheme(context.ui);
  }

  void _handleBridgeMessage(List<dynamic> args) {
    if (!mounted ||
        widget.hiddenForModal ||
        args.isEmpty ||
        args.first is! Map) {
      return;
    }
    final msg = Map<String, dynamic>.from(args.first as Map);
    final type = (msg['type'] as String? ?? '').trim();
    if ((widget.paused || widget.generating) &&
        const {'set_state', 'send_action', 'fill_input'}.contains(type)) {
      if (type == 'set_state') {
        _lastStateJson = '';
        _pushStateIfNeeded();
      }
      return;
    }
    switch (type) {
      case 'set_state':
        final patch = msg['patch'];
        if (patch is Map && patch.isNotEmpty) {
          final typed = Map<String, dynamic>.from(patch);
          _lastStateJson = jsonEncode({...widget.card.sceneState, ...typed});
          widget.onSetState(typed);
          // A rejected write must not leave a speculative local value visible.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _pushStateIfNeeded();
          });
          WidgetsBinding.instance.ensureVisualUpdate();
        }
      case 'send_action':
        final text = (msg['text'] as String? ?? '').trim();
        if (text.isEmpty) return;
        final modeStr = (msg['mode'] as String? ?? 'do').trim().toLowerCase();
        widget.onSendAction(
          text,
          modeStr == 'say'
              ? TextComposerMode.sayAction
              : TextComposerMode.doAction,
        );
      case 'fill_input':
        final text = (msg['text'] as String? ?? '').trim();
        if (text.isEmpty) return;
        final modeStr = (msg['mode'] as String? ?? 'do').trim().toLowerCase();
        widget.onFillInput(
          text,
          modeStr == 'say'
              ? TextComposerMode.sayAction
              : TextComposerMode.doAction,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    if (widget.hiddenForModal) {
      return Container(
        color: c.bg,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            if (widget.card.icon.trim().isNotEmpty)
              TextPixelIcon(
                iconKey: widget.card.icon.trim(),
                size: 18,
                color: c.faint,
              )
            else
              Icon(Icons.layers_outlined, size: 18, color: c.faint),
            Text(
              widget.card.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UiText.sans(11.5, weight: FontWeight.w600, color: c.muted),
            ),
          ],
        ),
      );
    }

    final initialDoc = _buildDocument(context);
    _loadedCardId = widget.card.id;
    _loadedHtml = widget.card.html;
    _lastDark ??= c.dark;
    _lastGenerating = widget.generating;
    _lastPaused = widget.paused;

    return InAppWebView(
      key: ValueKey('story-scene-webview-${widget.card.id}'),
      initialData: InAppWebViewInitialData(
        data: initialDoc,
        mimeType: 'text/html',
        encoding: 'utf-8',
        baseUrl: WebUri('about:blank'),
      ),
      initialSettings: InAppWebViewSettings(
        transparentBackground: true,
        javaScriptEnabled: true,
        disableContextMenu: true,
        supportZoom: false,
        allowFileAccess: false,
        allowContentAccess: false,
        allowUniversalAccessFromFileURLs: false,
        allowFileAccessFromFileURLs: false,
      ),
      onWebViewCreated: (controller) {
        _controller = controller;
        controller.addJavaScriptHandler(
          handlerName: 'storyHost',
          callback: _handleBridgeMessage,
        );
      },
      onLoadStop: (controller, _) {
        _loaded = true;
        _pushStateIfNeeded();
        if (mounted) _pushFlagsAndTheme(context.ui);
      },
      shouldOverrideUrlLoading: (_, _) async => NavigationActionPolicy.CANCEL,
    );
  }
}
