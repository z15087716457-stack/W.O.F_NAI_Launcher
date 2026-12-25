import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/constants/model_spec.dart';
import '../../../core/enums/precise_ref_type.dart';
import '../../../core/enums/quality_tag_preset.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../core/utils/nai_resolution_adapter.dart';
import '../../../data/models/image/image_params.dart';
import '../../../data/models/style_explore/style_book.dart';
import '../../../data/models/vibe/vibe_reference.dart';
import '../../../l10n/app_localizations.dart';
import '../../widgets/navigation/window_chrome_layout.dart';
import '../blocks/blocks_contract.dart' show BlocksDockSelection;
import '../kit/ui_colors.dart';
import '../kit/ui_controls.dart';
import '../kit/ui_glyph.dart';
import '../kit/ui_popover.dart';
import '../kit/ui_slider.dart';
import '../kit/ui_studio_dialog.dart';
import '../kit/ui_text.dart';

part 'lab_controls.dart';
part 'lab_library.dart';
part 'lab_block_picker.dart';
part 'lab_history.dart';
part 'lab_scene.dart';
part 'lab_references.dart';

typedef LabBlock = ({String id, String title, String content, String? preview});
typedef LabDrop =
    Widget Function(
      Widget child, {
      ValueChanged<String>? text,
      ValueChanged<Uint8List>? image,
    });

class StyleLabPage extends StatefulWidget {
  const StyleLabPage({
    super.key,
    required this.book,
    required this.quota,
    required this.changed,
    required this.generate,
    required this.cancel,
    required this.pick,
    required this.blockPicker,
    required this.readBlock,
    this.save,
    this.savedIds = const {},
    this.busy = false,
    this.blocked = false,
    this.progress = 0,
    this.drop,
    this.error,
    this.retrySave,
  });
  final StyleBook book;
  final Widget Function({required bool openRight}) quota;
  final Widget Function(BlocksDockSelection selection) blockPicker;
  final LabBlock? Function(String id) readBlock;
  final VoidCallback changed, generate, cancel;
  final Future<Uint8List?> Function() pick;
  final Future<bool> Function(StyleFrame frame)? save;
  final Set<String> savedIds;
  final LabDrop? drop;
  final bool busy, blocked;
  final double progress;
  final String? error;
  final VoidCallback? retrySave;
  @override
  State<StyleLabPage> createState() => _LabState();
}

class _LabState extends State<StyleLabPage>
    with _Controls, SingleTickerProviderStateMixin {
  StyleBook get book => widget.book;
  StyleLibrary get lib => book.active;
  // The latest result published to the controls. During comparison the
  // picture can differ, but votes must always refer to the visible result.
  StyleFrame? current;
  bool folded = false, recipe = false, drawer = false;
  bool narrow = false, phone = false;
  ({bool artists, String? paste})? adding;
  StyleFrame? compare;
  late StyleLibrary _frameLibrary;
  StyleFrame? _latestKnown, _selected;
  StyleFrame? _displayed, _requested;
  List<StyleFrame> _published = const [];
  bool _stageAnimateNext = false;

  @override
  void initState() {
    super.initState();
    _resetFrame();
  }

  void _resetFrame() {
    _frameLibrary = lib;
    _latestKnown = lib.current;
    _selected = null;
    compare = null;
    _displayed = _requested = current = lib.current;
    _published = lib.history.reversed.toList();
    _stageAnimateNext = false;
    _hideFeedPill();
  }

  void _hideFeedPill() {
    _feedPillTimer?.cancel();
    _feedPillTimer = null;
    _feedPillVisible = false;
    _feedPillHover = false;
  }

  void _scheduleFeedPillHide([
    Duration delay = const Duration(milliseconds: 1800),
  ]) {
    _feedPillTimer?.cancel();
    if (_feedPillHover) return;
    _feedPillTimer = Timer(delay, () {
      _feedPillTimer = null;
      if (mounted && !_feedPillHover && _feedPillVisible) {
        setState(() => _feedPillVisible = false);
      }
    });
  }

  void _flashFeedPill() {
    if (_published.length <= 1 || _currentFeedIndex <= 0) {
      _hideFeedPill();
      return;
    }
    _feedPillVisible = true;
    _scheduleFeedPillHide();
  }

  @override
  void didUpdateWidget(StyleLabPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncFrame();
  }

  // Keep the previous pair on screen until the next picture and its
  // atmosphere can paint in the same frame. Never carry it across libraries.
  void _syncFrame() {
    if (_frameLibrary != lib) {
      _resetFrame();
      return;
    }
    if (lib.current != _latestKnown) {
      _latestKnown = lib.current;
      _selected = null;
    }
    if (_selected != null &&
        !lib.history.contains(_selected) &&
        (!lib.favoritesOnly || !lib.retained.containsValue(_selected))) {
      _selected = null;
    }
    final target = compare ?? _selected ?? lib.current;
    if (target == null) {
      _resetFrame();
      recipe = false;
      return;
    }
    if (target == _requested) {
      if (compare == null &&
          target == _displayed &&
          _published.length != lib.history.length) {
        _published = lib.history.reversed.toList();
      }
      return;
    }
    _requested = target;
    if (target != _displayed) unawaited(_prepareFrame(target));
  }

  Future<void> _prepareFrame(StyleFrame target) async {
    // Failed previews still go through Image.errorBuilder instead of
    // indefinitely displaying a different result.
    Future<void> warm(ImageProvider image) =>
        precacheImage(image, context, onError: (_, _) {});
    await Future.wait([
      warm(_image(target.image)),
      warm(_backdrop(target.image)),
      if (compare == null && target != current && !phone)
        for (final f
            in (lib.favoritesOnly ? lib.liked : lib.history.reversed).take(6))
          warm(ResizeImage(_image(f.image), width: _railWidth)),
    ]);
    if (!mounted || target != _requested) return;
    setState(() {
      _displayed = target;
      if (compare == null) {
        current = target;
        _published = lib.history.reversed.toList();
        _stageAnimateNext = false;
        if (_currentFeedIndex == 0) _hideFeedPill();
      }
    });
  }

  int get _currentFeedIndex {
    if (_published.isEmpty) return 0;
    final idx = current == null ? -1 : _published.indexOf(current!);
    return idx >= 0 ? idx : 0;
  }

  void _warmNeighbors(int index) {
    if (!mounted) return;
    Future<void> warm(StyleFrame frame) => Future.wait([
      precacheImage(_image(frame.image), context, onError: (_, _) {}),
      precacheImage(_backdrop(frame.image), context, onError: (_, _) {}),
    ]);
    for (final offset in const [-1, 1]) {
      final neighbor = index + offset;
      if (neighbor >= 0 && neighbor < _published.length) {
        unawaited(warm(_published[neighbor]));
      }
    }
  }

  bool _selectFeedIndex(int index, {bool animate = true}) {
    if (!mounted || _published.isEmpty || compare != null) return false;
    final clamped = index.clamp(0, _published.length - 1);
    final target = _published[clamped];
    if (target == current && _displayed == target) {
      if (clamped > 0) {
        setState(_flashFeedPill);
      }
      return false;
    }
    setState(() {
      _selected = clamped == 0 ? null : target;
      current = target;
      _displayed = target;
      _requested = target;
      _stageAnimateNext = animate;
      if (clamped > 0) {
        _flashFeedPill();
      } else {
        _hideFeedPill();
      }
    });
    _warmNeighbors(clamped);
    return true;
  }

  bool _selectFrame(StyleFrame frame) {
    final idx = _published.indexOf(frame);
    if (idx >= 0) return _selectFeedIndex(idx, animate: true);
    if (!lib.favoritesOnly ||
        !lib.retained.containsValue(frame) ||
        compare != null) {
      return false;
    }
    setState(() {
      _selected = frame;
      _hideFeedPill();
      _syncFrame();
    });
    return true;
  }

  bool _stepFeed(int delta) {
    if (_published.length <= 1 ||
        compare != null ||
        !_published.contains(current)) {
      return false;
    }
    return _selectFeedIndex(_currentFeedIndex + delta, animate: true);
  }

  void _onStagePageChanged(int index) {
    if (!mounted ||
        index < 0 ||
        index >= _published.length ||
        compare != null) {
      return;
    }
    final target = _published[index];
    if (target == current && _displayed == target) return;
    setState(() {
      _selected = index == 0 ? null : target;
      current = target;
      _displayed = target;
      _requested = target;
      _stageAnimateNext = false;
      if (index > 0) {
        _flashFeedPill();
      } else {
        _hideFeedPill();
      }
    });
    _warmNeighbors(index);
  }

  bool get _comparing => compare != null || _displayed != current;
  StyleFrame? get previous =>
      current == null ? null : lib.liked.where((f) => f != current).firstOrNull;
  bool get ready => lib.ready && !widget.blocked && !widget.busy && !_comparing;
  final keys = FocusNode();
  final scroll = ScrollController();
  final sidebarKey = GlobalKey();
  final _localSaved = <String>{};
  bool _saving = false;
  bool _freshLike = false;
  Timer? _freshTimer;
  bool _feedPillVisible = false;
  bool _feedPillHover = false;
  Timer? _feedPillTimer;
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );

  bool isSaved(StyleFrame frame) =>
      widget.savedIds.contains(frame.image.id) ||
      _localSaved.contains(frame.image.id);

  @override
  void dispose() {
    _freshTimer?.cancel();
    _feedPillTimer?.cancel();
    _pulse.dispose();
    keys.dispose();
    scroll.dispose();
    super.dispose();
  }

  void change(VoidCallback action) {
    if (widget.busy || !mounted) return;
    setState(() {
      action();
      _syncFrame();
    });
    widget.changed();
  }

  void rate(StyleFrame frame, StyleVote vote) {
    if (_comparing || widget.busy) return;
    change(() => lib.rate(frame, vote));
    if (frame.signal.vote == StyleVote.like && frame == current) {
      if (!(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
        _pulse.forward(from: 0);
      }
      _freshTimer?.cancel();
      setState(() => _freshLike = true);
      _freshTimer = Timer(const Duration(milliseconds: 1450), () {
        if (mounted) setState(() => _freshLike = false);
      });
    } else if (frame.signal.vote == StyleVote.down) {
      showStudioNotice(context, l.styleLabDownNote);
    }
  }

  Future<bool> saveFrame(StyleFrame frame) async {
    final handler = widget.save;
    if (handler == null || _saving) return false;
    setState(() => _saving = true);
    try {
      final ok = await handler(frame);
      if (ok && mounted) {
        setState(() => _localSaved.add(frame.image.id));
      }
      return ok;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void toggleRecipe() {
    if (current == null) return;
    setState(() {
      if (narrow) {
        drawer = !drawer || !recipe;
        recipe = drawer;
      } else {
        recipe = !recipe;
        folded = false;
      }
    });
  }

  void peek(StyleFrame? frame) {
    if (!mounted || compare == frame) return;
    setState(() {
      compare = frame;
      _syncFrame();
    });
  }

  KeyEventResult onKey(FocusNode node, KeyEvent event) {
    if (ModalRoute.of(context)?.isCurrent != true ||
        !TickerMode.valuesOf(context).enabled) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (adding != null) {
      if (event is KeyDownEvent && key == LogicalKeyboardKey.escape) {
        closePicker();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.space) {
      if (event is KeyUpEvent) {
        peek(null);
      } else if (event is KeyDownEvent && !drawer) {
        peek(previous);
      }
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isAltPressed) {
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (drawer) {
        setState(() => drawer = recipe = false);
      } else if (recipe) {
        toggleRecipe();
      } else {
        return KeyEventResult.ignored;
      }
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (ready && !drawer) widget.generate();
    } else if (key == LogicalKeyboardKey.keyL) {
      if (current != null) rate(current!, StyleVote.like);
    } else if (key == LogicalKeyboardKey.keyS) {
      final target = _displayed;
      if (target != null && widget.save != null) unawaited(saveFrame(target));
    } else if (key == LogicalKeyboardKey.keyR) {
      toggleRecipe();
    } else if (key == LogicalKeyboardKey.keyZ && _displayed != null) {
      zoom(_displayed!);
    } else if (key == LogicalKeyboardKey.arrowDown && !drawer) {
      if (!_stepFeed(1)) return KeyEventResult.ignored;
    } else if (key == LogicalKeyboardKey.arrowUp && !drawer) {
      if (!_stepFeed(-1)) return KeyEventResult.ignored;
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Material(
    color: c.labBg,
    child: Focus(
      focusNode: keys,
      autofocus: true,
      onKeyEvent: onKey,
      onFocusChange: (v) {
        if (!v && mounted && compare != null) peek(null);
      },
      child: Listener(
        onPointerDown: (_) {
          if (adding == null && !keys.hasFocus) keys.requestFocus();
        },
        child: LayoutBuilder(
          builder: (context, constraints) => canvas(constraints.biggest),
        ),
      ),
    ),
  );

  Widget canvas(Size size) {
    final w = size.width, h = size.height;
    final reserved = WindowChromeScope.activeOf(context)
        ? WindowChromeScope.reservedWidthOf(context)
        : 0.0;
    narrow = w <= 960;
    phone = w <= 740;
    final headerWidth = w - reserved;
    final stacked = headerWidth < (narrow ? 855 : 1080);
    final quotaAtEnd = headerWidth < 570;
    final recipeLabel = !narrow && headerWidth > 1310;
    final compact = h <= 800;
    final inset = phone ? 14.0 : (w * .0185).clamp(18.0, 36.0);
    final panel = (w * .212).clamp(280.0, 326.0);
    final top = stacked
        ? 102.0
        : compact
        ? 68.0
        : 82.0;
    final foot = phone
        ? 82.0
        : compact
        ? 84.0
        : 104.0;
    final actionHeight = phone
        ? 46.0
        : compact
        ? 48.0
        : 52.0;
    final actionBottom = (foot - actionHeight) / 2;
    final side = folded || narrow ? 0.0 : inset + panel;
    final height = math.max(0.0, h - top - foot);
    final main = _displayed;
    final showDrawer = narrow && drawer;
    final floatingTop = reserved > 0
        ? WindowChromeScope.heightOf(context) + 6
        : 12.0;
    final panelTop = showDrawer ? floatingTop : top;
    final panelBottom = showDrawer ? 12.0 : actionBottom;
    // The desktop library stays within the canvas. The picker can use the action row too.
    final pickerHeight = math.max(0.0, h - panelTop - panelBottom);
    final panelHeight = showDrawer ? pickerHeight : math.min(height, 820.0);
    final picker = adding;
    final docked =
        picker != null &&
        !phone &&
        (side > 0 || showDrawer) &&
        pickerHeight >= 440;
    final pickerLeft = docked ? (showDrawer ? 338.0 : side) + 12 : 12.0;
    final besideCanvas = docked && !showDrawer;
    final pickerWidth = math.min(
      (w * .25).clamp(384.0, 416.0),
      w - pickerLeft - (besideCanvas ? 284 : 12),
    );
    final canvasLeft = besideCanvas ? pickerLeft + pickerWidth : side;
    final rail = phone || (besideCanvas && w - canvasLeft < 500) ? 0.0 : 128.0;
    final center = (w + canvasLeft - rail) / 2;
    final actionWidth = math.min(490.0, w - canvasLeft - rail - 8);
    final body = KeyedSubtree(
      key: sidebarKey,
      child: recipe && current != null
          ? inspector(current!)
          : library(panelHeight),
    );
    final title = txt(l.nav_styleExplore, phone ? 16 : 18, bold: true);
    final quota = Padding(
      padding: EdgeInsets.only(
        left: quotaAtEnd ? 6 : 0,
        right: quotaAtEnd ? 0 : 8,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: headerWidth < 460 ? 139 : 176),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: widget.quota(openRight: !narrow),
        ),
      ),
    );
    final saved = main != null && isSaved(main);
    final tools = Row(
      spacing: 4,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!quotaAtEnd) quota,
        button(
          key: ValueKey(recipeLabel),
          on: current == null ? null : toggleRecipe,
          icon: _Icons.layers,
          text: recipeLabel ? l.styleLabRecipe : null,
          tip: recipe ? 'R' : '${l.styleLabRecipe}  R',
          selected: recipe,
        ),
        if (!narrow) divider(),
        button(
          key: const Key('style-save'),
          icon: saved ? UiGlyphs.check : UiGlyphs.download,
          tip: saved ? '${l.styleLabSaved}  S' : '${l.gen_saveImage}  S',
          color: saved ? c.labOk : null,
          bg: saved ? c.labOkBg : null,
          on: main == null || widget.save == null || _saving
              ? null
              : () => unawaited(saveFrame(main)),
        ),
        button(
          icon: _Icons.zoom,
          tip: '${l.styleLabZoom}  Z',
          on: main == null ? null : () => zoom(main),
        ),
        if (!narrow) divider(),
        if (!phone) button(icon: UiGlyphs.help, tip: l.styleLabHelp, on: help),
      ],
    );
    final modes = segments(
      [l.styleLabAuto, l.styleLabExplore, l.styleLabFocus],
      lib.mode.index,
      (i) => change(() => lib.mode = StyleMode.values[i]),
      icons: const [_Icons.spark, _Icons.compass, _Icons.focus],
      tips: [l.styleLabAutoTip, l.styleLabExploreTip, l.styleLabFocusTip],
      height: phone ? 38 : 43,
    );
    final modeWidth = math.min(phone ? 240.0 : 278.0, w - (phone ? 84 : 20));
    final maxModeX =
        w -
        reserved -
        inset -
        modeWidth -
        (recipeLabel
            ? 468.0
            : narrow
            ? 361.0
            : 401.0);
    final mx = stacked
        ? (w - modeWidth - (phone ? 28 : 0)) / 2
        : math.min((narrow ? 150.0 : panel) + inset + 20, maxModeX);
    final btnFold = button(
      on: () => setState(() {
        recipe = false;
        if (narrow) {
          drawer = true;
        } else {
          folded = !folded;
        }
      }),
      icon: _Icons.sidebar,
      tip: l.styleLabFold,
    );
    final stage = Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned.fill(
          child: RepaintBoundary(child: _Atmosphere(image: main?.image)),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: reserved,
          height: stacked ? 52 : top,
          child: WindowHeaderDragSurface(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              child: Row(
                children: [
                  if (narrow) btnFold,
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: SizedBox(
                        width: narrow ? 180 : panel,
                        child: Row(
                          children: [
                            if (headerWidth >= 438)
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: UiPressable(
                                    onTap: help,
                                    builder: (_, _) => title,
                                  ),
                                ),
                              )
                            else
                              const Spacer(),
                            if (!narrow) btnFold,
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (headerWidth > 360) tools,
                  if (quotaAtEnd) quota,
                ],
              ),
            ),
          ),
        ),
        Positioned(
          key: const Key('style-modes'),
          top: stacked ? 54 : (top - 43) / 2,
          left: mx.toDouble(),
          width: modeWidth,
          child: modes,
        ),
        if (phone)
          Positioned(
            top: 55,
            right: 8,
            child: button(
              icon: UiGlyphs.clock,
              text: '${lib.history.length}',
              on: () => history(),
              tip: l.generation_history,
            ),
          ),
        if (side > 0)
          Positioned(
            key: const Key('style-sidebar'),
            top: panelTop,
            left: inset,
            width: panel,
            height: panelHeight,
            child: body,
          ),
        if (rail > 0)
          Positioned(
            top: top,
            right: 0,
            width: rail,
            height: height,
            child: film(height),
          ),
        if (main == null)
          Positioned(
            top: top,
            bottom: foot,
            left: canvasLeft + inset,
            right: rail + inset,
            child: lib.ready
                ? Center(child: _labLogo())
                : _firstBlockPrompt(height),
          )
        else if (main == compare || !_published.contains(main))
          Positioned(
            top: top,
            bottom: foot,
            left: canvasLeft + inset,
            right: rail + inset,
            child: _stagePicture(main),
          )
        else
          Positioned(
            top: top - math.min(16.0, top),
            bottom: foot - math.min(16.0, foot),
            left: canvasLeft + inset,
            right: rail + inset,
            child: _StyleStageFeed(
              key: ValueKey(_frameLibrary.id),
              frames: _published,
              currentIndex: _currentFeedIndex,
              animateNext: _stageAnimateNext,
              topPadding: math.min(16.0, top),
              bottomPadding: math.min(16.0, foot),
              canNavigate: !drawer && adding == null && compare == null,
              onStep: _stepFeed,
              onPageChanged: _onStagePageChanged,
              itemBuilder: _stagePicture,
            ),
          ),
        if (widget.busy)
          Positioned(
            top: top + 14,
            left: canvasLeft,
            right: rail,
            child: Center(child: _workingPill()),
          ),
        if (compare != null)
          Positioned(
            top: top + 14,
            left: canvasLeft,
            right: rail,
            child: Center(child: _comparePill(compare!)),
          ),
        if (!widget.busy &&
            compare == null &&
            _published.length > 1 &&
            _currentFeedIndex > 0 &&
            current != null)
          Positioned(
            top: top + 14,
            left: canvasLeft,
            right: rail,
            child: Center(child: _feedPill(current!)),
          ),
        if (!besideCanvas || actionWidth >= 328)
          Positioned(
            bottom: actionBottom,
            left: center - actionWidth / 2,
            width: actionWidth,
            child: actions(actionWidth, actionHeight),
          ),
        if (widget.error case final message?)
          Positioned(
            bottom: foot + 6,
            left: canvasLeft + 8,
            right: rail + 8,
            child: Center(
              child: button(
                on: widget.retrySave,
                text: message,
                icon: UiGlyphs.retry,
                filled: true,
              ),
            ),
          ),
        if (showDrawer) ...[
          Positioned.fill(
            child: GestureDetector(
              onTap: () => setState(() => drawer = recipe = false),
              child: ColoredBox(color: Colors.black.withValues(alpha: .5)),
            ),
          ),
          Positioned(
            left: 12,
            top: panelTop,
            bottom: panelBottom,
            width: math.min(326, w - 42),
            child: body,
          ),
        ],
      ],
    );
    return Stack(
      children: [
        Positioned.fill(
          child: ExcludeFocus(excluding: picker != null, child: stage),
        ),
        if (picker != null) ...[
          Positioned.fill(
            child: ModalBarrier(
              color: docked || showDrawer ? null : Colors.black38,
              dismissible: true,
              onDismiss: closePicker,
            ),
          ),
          Positioned(
            left: docked ? pickerLeft : (w - pickerWidth) / 2,
            top: docked ? panelTop : floatingTop,
            bottom: docked ? null : 12,
            height: docked ? pickerHeight : null,
            width: pickerWidth,
            child: FocusScope(
              autofocus: true,
              child: _LabBlockPicker(
                artists: picker.artists,
                paste: picker.paste,
                library: lib,
                blockPicker: widget.blockPicker,
                readBlock: widget.readBlock,
                drop: widget.drop,
                onClose: closePicker,
                onAdd: (blocks) {
                  change(() {
                    for (final block in blocks) {
                      lib.add(block);
                    }
                    drawer = false;
                    adding = null;
                  });
                  keys.requestFocus();
                },
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _stagePicture(StyleFrame frame) => _StageFramePicture(
    frame: frame,
    boxShadow: shadow(heavy: true),
    onTap: () => zoom(frame),
    imageWidget: picture(frame.image, fit: BoxFit.contain),
  );

  Widget _feedPill(StyleFrame frame) {
    final index = lib.history.indexOf(frame) + 1;
    final total = lib.history.length;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return IgnorePointer(
      ignoring: !_feedPillVisible,
      child: AnimatedOpacity(
        key: const Key('style-feed-pill-opacity'),
        opacity: _feedPillVisible ? 1 : 0,
        duration: reduce ? Duration.zero : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: MouseRegion(
          onEnter: (_) {
            _feedPillHover = true;
            _feedPillTimer?.cancel();
            if (!_feedPillVisible && mounted) {
              setState(() => _feedPillVisible = true);
            }
          },
          onExit: (_) {
            _feedPillHover = false;
            if (_feedPillVisible) {
              _scheduleFeedPillHide(const Duration(milliseconds: 900));
            }
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                key: const Key('style-feed-pill'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xeb101725),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0x28e2eeff)),
                  boxShadow: shadow(),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 9,
                  children: [
                    Text(
                      '$index / $total',
                      style: UiText.mono(
                        12,
                        weight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                    Container(width: 1, height: 13, color: Colors.white24),
                    UiPressable(
                      key: const Key('style-feed-latest'),
                      onTap: () => _selectFeedIndex(0, animate: true),
                      builder: (_, over) => Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 4,
                        children: [
                          glyph(
                            UiGlyphs.arrowUp,
                            size: 13,
                            color: over
                                ? Colors.white
                                : const Color(0xff9acaff),
                            strokeWidth: 2,
                          ),
                          txt(
                            '#$total',
                            12,
                            bold: true,
                            color: over
                                ? Colors.white
                                : const Color(0xff9acaff),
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
      ),
    );
  }

  Widget _workingPill() {
    final pct = (widget.progress * 100).round();
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          key: const Key('style-working-pill'),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: const Color(0xeb101725),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0x28e2eeff)),
            boxShadow: shadow(),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: disableAnim
                    ? glyph(UiGlyphs.clock, size: 14, color: Colors.white)
                    : const CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                        backgroundColor: Colors.white24,
                      ),
              ),
              txt(
                pct > 0
                    ? '${l.styleLabPreparing} · $pct%'
                    : l.styleLabPreparing,
                13,
                color: Colors.white,
              ),
              Container(width: 1, height: 14, color: Colors.white24),
              UiPressable(
                onTap: widget.cancel,
                builder: (_, over) => txt(
                  l.common_cancel,
                  12,
                  bold: true,
                  color: over ? Colors.white : const Color(0xff9acaff),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _comparePill(StyleFrame target) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
      child: Container(
        key: const Key('style-compare-pill'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: const Color(0xeb101725),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0x28e2eeff)),
          boxShadow: shadow(),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            glyph(
              target.liked ? _Icons.heart : UiGlyphs.clock,
              size: 14,
              color: target.liked ? const Color(0xffff7891) : Colors.white,
              filled: target.liked,
            ),
            txt(l.styleLabCompareBadge, 13, color: Colors.white),
          ],
        ),
      ),
    ),
  );

  Widget _labLogo() => Opacity(
    opacity: c.dark ? 0.85 : .9,
    child: SvgPicture.asset(
      'assets/images/wof_nai_lab.svg',
      width: 230,
      colorFilter: c.dark
          ? const ColorFilter.matrix([
              -1,
              0,
              0,
              0,
              255,
              0,
              -1,
              0,
              0,
              255,
              0,
              0,
              -1,
              0,
              255,
              0,
              0,
              0,
              1,
              0,
            ])
          : null,
    ),
  );

  Widget _firstBlockPrompt(double height) => Center(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (height > 225) ...[_labLogo(), const SizedBox(height: 24)],
          txt(l.styleLabFirstBlock, 20, bold: true),
          const SizedBox(height: 14),
          button(
            key: const Key('style-start'),
            text: l.styleLabAddArtist,
            primary: true,
            icon: UiGlyphs.plus,
            on: () => addBlock(true),
            height: 38,
          ),
        ],
      ),
    ),
  );

  Widget actions(double width, double h) {
    final current = this.current;
    final small = width < 440;
    final liked = current?.liked ?? false;
    final down = current?.signal.vote == StyleVote.down;
    final canVote = current != null && !widget.busy && !_comparing;
    final saved = current != null && isSaved(current);
    final last = previous;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: small ? 5 : 10,
      children: [
        _LabAnchoredMenu(
          above: true,
          width: 264,
          menuKey: const Key('style-more-menu'),
          items: [
            _LabMenuItem(
              label: down ? l.styleLabUndoDown : l.styleLabDown,
              glyph: down ? UiGlyphs.undo : UiGlyphs.ban,
              checked: down,
              enabled: canVote,
              hintNote: l.styleLabDownHint,
              onTap: () => rate(current!, StyleVote.down),
            ),
            if (current != null && widget.save != null)
              _LabMenuItem(
                label: saved ? l.styleLabSaved : l.gen_saveImage,
                glyph: saved ? UiGlyphs.check : UiGlyphs.download,
                divider: true,
                enabled: !_saving,
                onTap: () => unawaited(saveFrame(current)),
              ),
            _LabMenuItem(
              label: l.styleLabScene,
              glyph: _Icons.tune,
              divider: current == null || widget.save == null,
              onTap: () => settings(),
              enabled: !widget.busy,
            ),
            _LabMenuItem(
              label: l.styleLabHelp,
              glyph: UiGlyphs.help,
              onTap: help,
            ),
          ],
          trigger: (open, isOpen) => button(
            key: const Key('style-more'),
            icon: down ? UiGlyphs.ban : UiGlyphs.more,
            on: open,
            width: 42,
            height: 42,
            radius: 13,
            color: down ? c.labHeart : c.labSub,
            bg: down
                ? c.labRose
                : isOpen
                ? c.labOver2
                : null,
          ),
        ),
        Flexible(
          flex: 4,
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (context, child) {
              final t = _pulse.value;
              final scale = t == 0 ? 1.0 : 1.0 + math.sin(t * math.pi) * 0.06;
              return Transform.scale(scale: scale, child: child);
            },
            child: button(
              key: const Key('style-like'),
              on: canVote ? () => rate(current, StyleVote.like) : null,
              heart: liked,
              icon: _Icons.heart,
              text: liked ? l.styleLabLiked : l.styleLabLike,
              hot: small ? null : 'L',
              height: h,
              width: small ? 108 : 142,
              filled: true,
              radius: 16,
              font: 15,
            ),
          ),
        ),
        Flexible(
          flex: 6,
          child: button(
            key: const Key('style-generate'),
            on: widget.busy
                ? widget.cancel
                : ready
                ? widget.generate
                : null,
            text: widget.busy
                ? '${l.common_cancel}  ${(widget.progress * 100).round()}%'
                : current == null
                ? l.styleLabDraw
                : l.styleLabNext,
            hot: small || widget.busy ? null : '↵',
            height: h,
            width: small ? 155 : 210,
            primary: true,
            radius: 16,
            font: 15,
          ),
        ),
        Listener(
          onPointerDown: (_) => peek(last),
          onPointerUp: (_) => peek(null),
          onPointerCancel: (_) => peek(null),
          child: button(
            key: const Key('style-compare'),
            icon: _Icons.compare,
            on: last == null ? null : () {},
            selected: compare != null,
            width: 42,
            height: 42,
            radius: 13,
            tip: l.styleLabCompare,
          ),
        ),
      ],
    );
  }
}

/// Vertical wheel-snapping stage feed (short-video style).
///
/// A translucent [Listener] sits above [PageView] in a [Stack] so it always
/// claims [PointerSignalResolver] ahead of [PageView]'s inner [Scrollable],
/// even while a page animation is active (when [Scrollable] wraps its viewport
/// in [IgnorePointer]). Each wheel notch becomes a single smooth page snap.
class _StyleStageFeed extends StatefulWidget {
  const _StyleStageFeed({
    super.key,
    required this.frames,
    required this.currentIndex,
    required this.animateNext,
    required this.topPadding,
    required this.bottomPadding,
    required this.canNavigate,
    required this.onStep,
    required this.onPageChanged,
    required this.itemBuilder,
  });

  final List<StyleFrame> frames;
  final int currentIndex;
  final bool animateNext;
  final double topPadding;
  final double bottomPadding;
  final bool canNavigate;
  final ValueChanged<int> onStep;
  final ValueChanged<int> onPageChanged;
  final Widget Function(StyleFrame frame) itemBuilder;

  @override
  State<_StyleStageFeed> createState() => _StyleStageFeedState();
}

class _StyleStageFeedState extends State<_StyleStageFeed> {
  static const _wheelThreshold = 24.0;
  static const _wheelCooldown = Duration(milliseconds: 210);
  static const _wheelResetWindow = Duration(milliseconds: 220);

  late final PageController _ctrl = PageController(
    initialPage: widget.currentIndex,
  );
  int? _animatingTarget;
  bool _inMotion = false;
  double _wheelAccum = 0;
  bool _wheelLocked = false;
  Timer? _wheelResetTimer;
  Timer? _wheelCooldownTimer;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_syncMotion);
  }

  @override
  void didUpdateWidget(covariant _StyleStageFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = widget.currentIndex
        .clamp(0, math.max(0, widget.frames.length - 1))
        .toInt();
    if (!_ctrl.hasClients) return;
    final currentPage = _ctrl.page?.round() ?? _ctrl.initialPage;
    if (currentPage == target && _animatingTarget == null) return;
    if (widget.animateNext &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      if (_animatingTarget != target) {
        _animateTo(target);
      }
    } else if (currentPage != target || _animatingTarget != null) {
      _animatingTarget = null;
      _ctrl.jumpToPage(target);
    }
  }

  @override
  void dispose() {
    _wheelResetTimer?.cancel();
    _wheelCooldownTimer?.cancel();
    _ctrl.removeListener(_syncMotion);
    _ctrl.dispose();
    super.dispose();
  }

  void _syncMotion() {
    if (!mounted || !_ctrl.hasClients || !_ctrl.position.hasContentDimensions) {
      return;
    }
    final page = _ctrl.page ?? 0.0;
    final moving = (page - page.round()).abs() > 0.002;
    if (moving != _inMotion) {
      setState(() => _inMotion = moving);
    }
  }

  void _animateTo(int target) {
    _animatingTarget = target;
    unawaited(
      _ctrl
          .animateToPage(
            target,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
            if (mounted && _animatingTarget == target) {
              _animatingTarget = null;
            }
          }),
    );
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (!widget.canNavigate || widget.frames.length <= 1) return;
    final dy = event.scrollDelta.dy;
    if (dy.abs() < 0.5) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (resolved) {
      if (!mounted || !widget.canNavigate || widget.frames.length <= 1) return;
      final scroll = resolved as PointerScrollEvent;
      final delta = scroll.scrollDelta.dy;
      _wheelResetTimer?.cancel();
      _wheelResetTimer = Timer(_wheelResetWindow, () => _wheelAccum = 0);
      if (_wheelAccum != 0 && (_wheelAccum > 0) != (delta > 0)) {
        _wheelAccum = 0;
      }
      if (_wheelLocked) return;
      _wheelAccum += delta;
      if (_wheelAccum.abs() < _wheelThreshold) return;
      final step = _wheelAccum > 0 ? 1 : -1;
      _wheelAccum = 0;
      _wheelLocked = true;
      _wheelCooldownTimer?.cancel();
      _wheelCooldownTimer = Timer(_wheelCooldown, () => _wheelLocked = false);
      widget.onStep(step);
    });
  }

  @override
  Widget build(BuildContext context) {
    final pageView = ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: PageView.builder(
        key: const Key('style-stage-feed'),
        controller: _ctrl,
        scrollDirection: Axis.vertical,
        physics: widget.canNavigate && widget.frames.length > 1
            ? const PageScrollPhysics()
            : const NeverScrollableScrollPhysics(),
        itemCount: widget.frames.length,
        onPageChanged: (index) {
          if (_animatingTarget != null) return;
          if (index != widget.currentIndex) {
            widget.onPageChanged(index);
          }
        },
        itemBuilder: (_, index) {
          final frame = widget.frames[index];
          return Padding(
            padding: EdgeInsets.only(
              top: widget.topPadding,
              bottom: widget.bottomPadding,
            ),
            child: widget.itemBuilder(frame),
          );
        },
      ),
    );
    final edge = _inMotion ? 1.0 : 0.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        _VerticalEdgeFade(
          topFade: edge,
          bottomFade: edge,
          fadeExtent: 28.0,
          maxStop: 0.12,
          child: pageView,
        ),
        Positioned.fill(
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerSignal: _handlePointerSignal,
          ),
        ),
      ],
    );
  }
}

/// Sizes the rounded frame and shadow to the image's actual decoded aspect
/// ratio (falling back to `frame.scene.params` until decoded), so landscape,
/// portrait, and img2img outputs never leave empty shadow letterboxes.
class _StageFramePicture extends StatefulWidget {
  const _StageFramePicture({
    required this.frame,
    required this.boxShadow,
    required this.onTap,
    required this.imageWidget,
  });

  final StyleFrame frame;
  final List<BoxShadow> boxShadow;
  final VoidCallback onTap;
  final Widget imageWidget;

  @override
  State<_StageFramePicture> createState() => _StageFramePictureState();
}

class _StageFramePictureState extends State<_StageFramePicture> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  double? _decodedRatio;
  bool _resolving = false;

  double get _fallbackRatio {
    final p = widget.frame.scene.params;
    return p.height > 0 ? p.width / p.height : 1.0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream == null) _resolveImage();
  }

  @override
  void didUpdateWidget(covariant _StageFramePicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.frame.image, widget.frame.image)) {
      _decodedRatio = null;
      _resolveImage();
    }
  }

  void _resolveImage() {
    _unlisten();
    final provider = _image(widget.frame.image);
    final stream = provider.resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener((info, synchronousCall) {
      final w = info.image.width;
      final h = info.image.height;
      info.dispose();
      if (w <= 0 || h <= 0) return;
      final ratio = w / h;
      if (_decodedRatio != null && (_decodedRatio! - ratio).abs() < 0.001) {
        return;
      }
      if (_resolving || synchronousCall) {
        _decodedRatio = ratio;
      } else if (mounted) {
        setState(() => _decodedRatio = ratio);
      }
    }, onError: (_, _) {});
    _stream = stream;
    _listener = listener;
    _resolving = true;
    try {
      stream.addListener(listener);
    } finally {
      _resolving = false;
    }
  }

  void _unlisten() {
    if (_stream != null && _listener != null) {
      _stream!.removeListener(_listener!);
    }
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _unlisten();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: GestureDetector(
      onTap: widget.onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.zoomIn,
        child: AspectRatio(
          key: const Key('style-stage-aspect'),
          aspectRatio: _decodedRatio ?? _fallbackRatio,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              boxShadow: widget.boxShadow,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: widget.imageWidget,
            ),
          ),
        ),
      ),
    ),
  );
}
