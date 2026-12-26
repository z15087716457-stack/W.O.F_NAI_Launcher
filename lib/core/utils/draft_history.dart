import 'dart:async';

import 'package:flutter/widgets.dart';

/// Immediate snapshot history. Only consecutive user edits share a 500 ms
/// group; programmatic replacements and undo/redo always close that group.
class DraftHistory<T> {
  DraftHistory(T initial, {bool Function(T, T)? sameContent, int? initialCaret})
    : _values = [initial],
      _transactionIds = [null],
      _carets = [initialCaret],
      _sameContent = sameContent ?? ((a, b) => a == b);

  final List<T> _values;
  final List<String?> _transactionIds;
  final List<int?> _carets;
  final bool Function(T, T) _sameContent;
  int _index = 0;
  bool _groupOpen = false;
  Timer? _groupTimer;

  bool get canUndo => _index > 0;
  bool get canRedo => _index + 1 < _values.length;

  /// Shared transaction id of the current entry (null for standalone edits).
  String? get currentTransactionId => _transactionIds[_index];

  /// Shared transaction id of the next redo entry, if any.
  String? get nextRedoTransactionId =>
      canRedo ? _transactionIds[_index + 1] : null;

  /// Recorded caret offset associated with the current entry, if any.
  int? get currentCaret => _carets[_index];

  /// Updates caret metadata on the current snapshot without creating a step.
  void setCurrentCaret(int? caret) => _carets[_index] = caret;

  /// Background annotations belong to this snapshot, not a new user action.
  void updateCurrent(T value) => _values[_index] = value;

  void record(
    T value, {
    bool merge = false,
    String? transactionId,
    int? caret,
  }) {
    final allowMerge =
        merge && transactionId == null && _transactionIds[_index] == null;
    if (!allowMerge) closeGroup();
    if (_sameContent(value, _values[_index])) {
      _values[_index] = value;
      if (caret != null) _carets[_index] = caret;
      return;
    }
    _values.removeRange(_index + 1, _values.length);
    _transactionIds.removeRange(_index + 1, _transactionIds.length);
    _carets.removeRange(_index + 1, _carets.length);
    if (allowMerge && _groupOpen && _index > 0) {
      _values[_index] = value;
      _carets[_index] = caret;
    } else {
      _values.add(value);
      _transactionIds.add(transactionId);
      _carets.add(caret);
      _index++;
    }
    if (allowMerge) {
      _groupOpen = true;
      _groupTimer?.cancel();
      _groupTimer = Timer(const Duration(milliseconds: 500), closeGroup);
    }
  }

  void closeGroup() {
    _groupTimer?.cancel();
    _groupOpen = false;
  }

  T? undo() {
    closeGroup();
    return canUndo ? _values[--_index] : null;
  }

  T? redo() {
    closeGroup();
    return canRedo ? _values[++_index] : null;
  }

  void dispose() => closeGroup();
}

/// Controller adapter used by the translation draft fields. Selection-only
/// changes update the current snapshot; incomplete IME composition is not saved.
class TextDraftHistory {
  TextDraftHistory(this.controller)
    : _history = DraftHistory(
        controller.value,
        sameContent: (a, b) => a.text == b.text,
      ) {
    controller.addListener(_record);
  }

  final TextEditingController controller;
  final DraftHistory<TextEditingValue> _history;
  bool _applying = false;

  void _record() {
    if (_applying ||
        !controller.value.composing.isCollapsed &&
            controller.value.composing.isValid) {
      return;
    }
    _history.record(
      controller.value.copyWith(composing: TextRange.empty),
      merge: true,
    );
  }

  void replace(TextEditingValue value) {
    _history.closeGroup();
    controller.value = value;
    _history.closeGroup();
  }

  void undo() => _restore(_history.undo());
  void redo() => _restore(_history.redo());

  void _restore(TextEditingValue? value) {
    if (value == null) return;
    _applying = true;
    try {
      controller.value = value.copyWith(
        selection: value.selection.isValid
            ? value.selection
            : TextSelection.collapsed(offset: value.text.length),
      );
    } finally {
      _applying = false;
    }
  }

  void dispose() {
    _history.dispose();
    controller.removeListener(_record);
  }
}
