import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../tag_expansion/local_tag_expansion_service.dart';
import 'completion_models.dart';
import 'prompt_token_parser.dart';

typedef PromptAutocompleteSearch =
    Future<List<CompletionCandidate>> Function(CompletionQuery query);
typedef PromptAutocompleteRelatedSearch =
    Future<List<CompletionCandidate>> Function(
      String sourceTag, {
      required String locale,
      required Set<String> existingTags,
    });
typedef PromptAutocompleteRelatedFor = ({int index, String canonicalTag});

@immutable
class PromptAutocompleteState {
  const PromptAutocompleteState({
    this.query,
    this.candidates = const [],
    this.selectedIndex = 0,
    this.loading = false,
    this.error,
    this.relatedFor,
    this.related = const [],
    this.relatedLoading = false,
    this.relatedSelected = 0,
    this.relatedAdded = const {},
    this.relatedError,
  });
  final CompletionQuery? query;
  final List<CompletionCandidate> candidates;
  final int selectedIndex;
  final bool loading;
  final Object? error;
  final PromptAutocompleteRelatedFor? relatedFor;
  final List<CompletionCandidate> related;
  final bool relatedLoading;
  final int relatedSelected;
  final Set<String> relatedAdded;
  final Object? relatedError;
  bool get visible => candidates.isNotEmpty;
  bool get spellingSelected =>
      visible &&
      relatedFor == null &&
      candidates[selectedIndex].matchKind == CompletionMatchKind.spelling;
  int get anchorTextOffset => query?.replacementRange.start ?? 0;

  /// Tags available to the popup. The UI reports only viewport-visible rows to
  /// AutoTagTranslationController.observe(surface: ..., tag: ..., visible: ...)
  /// and removes that surface on dismissal. This never starts translations.
  List<String> get visibleTags => List.unmodifiable({
    ...candidates.map((c) => c.canonicalTag),
    ...related.map((c) => c.canonicalTag),
  });

  PromptAutocompleteState copyWith({
    CompletionQuery? query,
    int? selectedIndex,
    PromptAutocompleteRelatedFor? relatedFor,
    List<CompletionCandidate>? related,
    bool? relatedLoading,
    int? relatedSelected,
    Set<String>? relatedAdded,
    Object? relatedError,
    bool clearRelated = false,
  }) => PromptAutocompleteState(
    query: query ?? this.query,
    candidates: candidates,
    selectedIndex: selectedIndex ?? this.selectedIndex,
    loading: loading,
    error: error,
    relatedFor: clearRelated ? null : relatedFor ?? this.relatedFor,
    related: clearRelated ? const [] : related ?? this.related,
    relatedLoading: clearRelated
        ? false
        : relatedLoading ?? this.relatedLoading,
    relatedSelected: clearRelated ? 0 : relatedSelected ?? this.relatedSelected,
    relatedAdded: clearRelated ? const {} : relatedAdded ?? this.relatedAdded,
    relatedError: clearRelated ? null : relatedError ?? this.relatedError,
  );
}

/// Local-only, focus-free completion. The owner supplies current editing values
/// and applies the values returned by accept/acceptRelated; this never edits a draft.
class PromptAutocompleteController
    extends ValueNotifier<PromptAutocompleteState> {
  static const int defaultLimit = 80;

  PromptAutocompleteController({
    required PromptAutocompleteSearch search,
    PromptAutocompleteRelatedSearch? relatedSearch,
    this.debounce = const Duration(milliseconds: 120),
    this.limit = defaultLimit,
    bool enabled = false,
  }) : _search = search,
       _relatedSearch = relatedSearch,
       _enabled = enabled,
       super(const PromptAutocompleteState());

  factory PromptAutocompleteController.local({
    required LocalTagExpansionService service,
    bool enabled = false,
  }) => PromptAutocompleteController(
    enabled: enabled,
    search: (query) => service.search(
      query.token,
      locale: query.locale,
      existingTags: query.existingTags,
      limit: query.limit,
      suggestSpelling: true,
    ),
    relatedSearch: (sourceTag, {required locale, required existingTags}) =>
        service.related(
          sourceTag,
          locale: locale,
          existingTags: existingTags,
          limit: defaultLimit,
        ),
  );

  final PromptAutocompleteSearch _search;
  final PromptAutocompleteRelatedSearch? _relatedSearch;
  final Duration debounce;
  final int limit;
  bool _enabled;
  bool _disposed = false;
  int _revision = 0;
  int _relatedRevision = 0;
  int? _relatedInsertionOffset;
  Timer? _timer;
  TextEditingValue? _editing;
  int? _inputStart;
  int _suppressedEdits = 0;

  bool get enabled => _enabled;
  set enabled(bool enabled) {
    if (_enabled == enabled) return;
    _enabled = enabled;
    dismiss();
  }

  /// Mirror external text/selection writes without treating them as typing.
  void synchronize(TextEditingValue editing) {
    if (_editing == editing) return;
    final previous = _editing;
    _editing = editing;
    // IME composition boundary events (e.g. WM_IME_STARTCOMPOSITION moving
    // composing from (-1,-1) to (cursor,cursor)) or selection affinity changes
    // keep the same text and collapsed caret offset; preserve both the active
    // typing span and any open popup.
    if (previous != null &&
        previous.text == editing.text &&
        previous.selection.isValid &&
        editing.selection.isValid &&
        previous.selection.isCollapsed &&
        editing.selection.isCollapsed &&
        previous.selection.extentOffset == editing.selection.extentOffset) {
      return;
    }
    dismiss();
  }

  /// Clipboard commands still use native editing, history and input formatting.
  Future<void> runWithoutCompletion(Future<void> Function() edit) async {
    _suppressedEdits++;
    dismiss();
    try {
      await edit();
    } finally {
      _suppressedEdits--;
    }
  }

  /// Called only by the native edit formatter, before its controller is mirrored.
  void update(TextEditingValue editing, {required String locale}) {
    final previous = _editing ?? const TextEditingValue();
    final inputStart = _inputStart;
    _editing = editing;
    if (!_enabled ||
        _suppressedEdits > 0 ||
        !editing.selection.isValid ||
        !editing.selection.isCollapsed) {
      dismiss();
      return;
    }
    final committed =
        !previous.composing.isCollapsed && editing.composing.isCollapsed;
    if (previous.text == editing.text && !committed) return;
    final oldCursor = previous.selection.isValid ? previous.selection.start : 0;
    final cursor = editing.selection.extentOffset;
    var changedStart = 0;
    while (changedStart < oldCursor &&
        changedStart < cursor &&
        previous.text.codeUnitAt(changedStart) ==
            editing.text.codeUnitAt(changedStart)) {
      changedStart++;
    }
    final start =
        inputStart != null && changedStart >= inputStart && cursor >= inputStart
        ? inputStart
        : changedStart;
    if (cursor <= start) {
      dismiss();
      return;
    }
    _inputStart = start;
    if (editing.composing.isValid && !editing.composing.isCollapsed) {
      // Keep any open popup steady while composing the next word in this span,
      // without searching uncommitted preedit text.
      _cancelPendingSearch();
      if (value.relatedFor != null) closeRelated();
      return;
    }
    final query = PromptTokenParser.parse(
      text: editing.text,
      cursorPosition: editing.selection.extentOffset,
      limit: limit,
      locale: locale,
      inputRange: TextReplacementRange(start: start, end: cursor),
    );
    // A completed weight may still contain a typo. Offer corrections only
    // immediately after its closing marker, keeping other delimiters quiet.
    final afterToken = cursor > query.replacementRange.end;
    if (query.kind != CompletionQueryKind.tag ||
        query.token.runes.length < (query.isChinese ? 1 : 2) ||
        query.cursorPosition < query.replacementRange.start ||
        (afterToken &&
            editing.text.substring(query.replacementRange.end, cursor) !=
                '::')) {
      _hidePopup();
      return;
    }
    _cancelPendingSearch();
    if (value.relatedFor != null) closeRelated();
    final revision = _revision;
    _timer = Timer(debounce, () async {
      if (value.visible) {
        value = PromptAutocompleteState(
          query: value.query,
          candidates: value.candidates,
          selectedIndex: value.selectedIndex,
          loading: true,
        );
      } else {
        value = PromptAutocompleteState(query: query, loading: true);
      }
      try {
        final candidates = await _search(query);
        if (_disposed || revision != _revision) return;
        value = PromptAutocompleteState(
          query: query,
          candidates: List.unmodifiable(
            afterToken
                ? candidates.where(
                    (item) => item.matchKind == CompletionMatchKind.spelling,
                  )
                : candidates,
          ),
        );
      } catch (error) {
        if (_disposed || revision != _revision) return;
        value = PromptAutocompleteState(query: query, error: error);
      }
    });
  }

  /// Re-validates and recomputes the active query against current [editing].
  /// Returns null when the caret moved out of the original token or text is
  /// stale/out of bounds, preventing stale replacements and RangeErrors.
  CompletionQuery? _resolveCurrentQuery(
    CompletionQuery query,
    TextEditingValue editing, {
    bool allowSelectionDriftWhenUnchanged = false,
  }) {
    if (!editing.selection.isValid || !editing.selection.isCollapsed) {
      return null;
    }
    final cursor = editing.selection.extentOffset;
    final start = query.replacementRange.start;
    if (editing.text == query.fullText &&
        (allowSelectionDriftWhenUnchanged || cursor == query.cursorPosition) &&
        start >= 0 &&
        query.replacementRange.end <= editing.text.length) {
      return query;
    }
    if (start < 0 ||
        start > editing.text.length ||
        cursor < start ||
        cursor > editing.text.length) {
      return null;
    }
    final reparsed = PromptTokenParser.parse(
      text: editing.text,
      cursorPosition: cursor,
      limit: limit,
      locale: query.locale,
      inputRange: TextReplacementRange(start: start, end: cursor),
    );
    if (reparsed.kind != CompletionQueryKind.tag ||
        reparsed.token.isEmpty ||
        reparsed.replacementRange.start < 0 ||
        reparsed.replacementRange.end > editing.text.length) {
      return null;
    }
    return reparsed;
  }

  TextEditingValue? accept([int? index, bool autoInsertComma = true]) {
    final state = value;
    final editing = _editing;
    final selected = index ?? state.selectedIndex;
    if (!state.visible ||
        editing == null ||
        state.query == null ||
        selected < 0 ||
        selected >= state.candidates.length) {
      return null;
    }
    final query = _resolveCurrentQuery(
      state.query!,
      editing,
      allowSelectionDriftWhenUnchanged: true,
    );
    if (query == null) {
      dismiss();
      return null;
    }
    final result = PromptTokenParser.apply(
      text: editing.text,
      query: query,
      canonicalTag: state.candidates[selected].canonicalTag,
      autoInsertComma: autoInsertComma,
    );
    dismiss();
    return _editing = _editingValue(result);
  }

  Future<void> openRelated(int index) async {
    final state = value;
    final search = _relatedSearch;
    final editing = _editing;
    if (!state.visible ||
        editing == null ||
        state.query == null ||
        index < 0 ||
        index >= state.candidates.length ||
        search == null) {
      return;
    }
    final currentQuery = _resolveCurrentQuery(state.query!, editing);
    if (currentQuery == null) {
      dismiss();
      return;
    }
    // Opening related commits the active query range so a pending debounce
    // timer cannot leave stale replacement offsets behind.
    _cancelPendingSearch();
    closeRelated();
    final revision = _relatedRevision;
    final source = state.candidates[index].canonicalTag;
    value = value.copyWith(
      query: currentQuery,
      relatedFor: (index: index, canonicalTag: source),
      relatedLoading: true,
    );
    try {
      final related = await search(
        source,
        locale: currentQuery.locale,
        existingTags: {...currentQuery.existingTags, source},
      );
      if (_disposed || revision != _relatedRevision) return;
      final latestEditing = _editing;
      if (latestEditing == null ||
          _resolveCurrentQuery(currentQuery, latestEditing) == null) {
        dismiss();
        return;
      }
      value = value.copyWith(
        query: currentQuery,
        related: List.unmodifiable(related),
        relatedLoading: false,
        relatedAdded: Set.unmodifiable(
          related
              .where(
                (c) => PromptTokenParser.containsTag(
                  latestEditing.text,
                  c.canonicalTag,
                ),
              )
              .map((c) => c.canonicalTag),
        ),
      );
    } catch (error) {
      if (_disposed || revision != _relatedRevision) return;
      value = value.copyWith(relatedLoading: false, relatedError: error);
    }
  }

  void closeRelated() {
    _relatedRevision++;
    _relatedInsertionOffset = null;
    if (!_disposed && value.relatedFor != null) {
      value = value.copyWith(clearRelated: true);
    }
  }

  /// Completes the source once, then appends tags at a stable insertion point.
  /// A null return means no text change (including an already-present tag).
  TextEditingValue? acceptRelated(int index, [bool autoInsertComma = true]) {
    final state = value;
    final source = state.relatedFor;
    final editing = _editing;
    if (source == null ||
        editing == null ||
        state.query == null ||
        index < 0 ||
        index >= state.related.length) {
      return null;
    }
    final tag = state.related[index].canonicalTag;
    if (state.relatedAdded.contains(tag) ||
        PromptTokenParser.containsTag(editing.text, tag)) {
      return null;
    }

    final offset = _relatedInsertionOffset;
    final ({String text, int cursorPosition}) result;
    final int anchorStart;
    if (offset == null) {
      final query = _resolveCurrentQuery(state.query!, editing);
      if (query == null) {
        dismiss();
        return null;
      }
      anchorStart = query.replacementRange.start;
      final completed = PromptTokenParser.apply(
        text: editing.text,
        query: query,
        canonicalTag: source.canonicalTag,
        autoInsertComma: false,
      );
      final caret = anchorStart.clamp(0, completed.text.length);
      result = PromptTokenParser.insertAtCaret(
        text: completed.text,
        cursorPosition: caret,
        canonicalTag: tag,
        autoInsertComma: autoInsertComma,
      );
    } else {
      if (offset < 0 || offset > editing.text.length) {
        dismiss();
        return null;
      }
      anchorStart = state.query!.replacementRange.start.clamp(
        0,
        editing.text.length,
      );
      result = PromptTokenParser.apply(
        text: editing.text,
        query: state.query!.copyWith(
          relatedTag: source.canonicalTag,
          replacementRange: TextReplacementRange(start: offset, end: offset),
        ),
        canonicalTag: tag,
        autoInsertComma: autoInsertComma,
      );
    }
    _relatedInsertionOffset = result.cursorPosition;
    _editing = _editingValue(result);
    final nextCaret = anchorStart.clamp(0, result.text.length);
    value = state.copyWith(
      query: PromptTokenParser.parse(
        text: result.text,
        cursorPosition: nextCaret,
        limit: limit,
        locale: state.query!.locale,
      ),
      relatedAdded: Set.unmodifiable({...state.relatedAdded, tag}),
      relatedSelected: index,
    );
    return _editing;
  }

  static TextEditingValue _editingValue(
    ({String text, int cursorPosition}) result,
  ) => TextEditingValue(
    text: result.text,
    selection: TextSelection.collapsed(offset: result.cursorPosition),
  );

  void move(int delta) {
    if (!value.visible) return;
    if (value.relatedFor != null) {
      if (value.related.isEmpty) return;
      value = value.copyWith(
        relatedSelected: (value.relatedSelected + delta) % value.related.length,
      );
    } else {
      value = value.copyWith(
        selectedIndex: (value.selectedIndex + delta) % value.candidates.length,
      );
    }
  }

  void _cancelPendingSearch() {
    _revision++;
    _timer?.cancel();
    _timer = null;
  }

  void _hidePopup() {
    _cancelPendingSearch();
    _relatedRevision++;
    _relatedInsertionOffset = null;
    if (!_disposed &&
        (value.visible ||
            value.loading ||
            value.error != null ||
            value.query != null ||
            value.relatedFor != null)) {
      value = const PromptAutocompleteState();
    }
  }

  void dismiss() {
    _inputStart = null;
    _hidePopup();
  }

  /// Returns false when hidden, preserving normal editor shortcuts/newlines.
  bool handleKeyEvent(
    KeyEvent event, {
    required ValueChanged<TextEditingValue> onAccept,
    bool autoInsertComma = true,
  }) {
    if (!value.visible ||
        (event is! KeyDownEvent && event is! KeyRepeatEvent) ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isAltPressed ||
        HardwareKeyboard.instance.isShiftPressed) {
      return false;
    }
    final key = event.logicalKey;
    // NumLock 关时小键盘 8/2/4/6 是方向键（`character == null`）；开着时照常输入数字。
    bool arrow(LogicalKeyboardKey a, LogicalKeyboardKey pad) =>
        key == a || (key == pad && event.character == null);
    final up = arrow(LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.numpad8);
    final down = arrow(
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.numpad2,
    );
    final left = arrow(
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.numpad4,
    );
    final right = arrow(
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.numpad6,
    );
    if (up || down) {
      move(up ? -1 : 1);
    } else if (right) {
      // → 打开当前候选的关联标签（用户 10-28：方向键右开、左关）；已开着就吞掉，不挪光标。
      if (value.relatedFor == null) {
        unawaited(openRelated(value.selectedIndex));
      }
    } else if (left) {
      // ← 只在关联栏开着时关闭它；否则交还编辑器移动光标。
      if (value.relatedFor == null) return false;
      closeRelated();
    } else if (key == LogicalKeyboardKey.escape) {
      if (value.relatedFor != null) {
        closeRelated();
      } else {
        _hidePopup();
      }
    } else if (key == LogicalKeyboardKey.tab ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (key != LogicalKeyboardKey.tab && value.spellingSelected) {
        dismiss();
        return false;
      }
      final result = value.relatedFor != null
          ? acceptRelated(value.relatedSelected, autoInsertComma)
          : accept(null, autoInsertComma);
      if (result != null) onAccept(result);
    } else {
      return false;
    }
    return true;
  }

  @override
  void dispose() {
    dismiss();
    _disposed = true;
    super.dispose();
  }
}
