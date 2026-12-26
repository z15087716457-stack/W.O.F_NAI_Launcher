import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/autocomplete/completion_models.dart';
import 'package:nai_launcher/core/autocomplete/prompt_autocomplete_controller.dart';

const _baseCandidates = [
  CompletionCandidate(
    canonicalTag: 'blue_eyes',
    category: TagCategory.general,
    postCount: 100,
    matchKind: CompletionMatchKind.englishPrefix,
    sources: {CompletionSourceKind.base},
  ),
];

const _relatedCandidates = [
  CompletionCandidate(
    canonicalTag: 'long_hair',
    category: TagCategory.general,
    postCount: 80,
    matchKind: CompletionMatchKind.related,
    sources: {CompletionSourceKind.cooccurrence},
  ),
];

TextEditingValue _editing(String text, [int? caret]) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: caret ?? text.length),
);

void main() {
  testWidgets(
    'C07: accepting related suggestion during debounce replaces latest token without leftover tail',
    (tester) async {
      final delayed = Completer<List<CompletionCandidate>>();
      var searchCalls = 0;
      final controller = PromptAutocompleteController(
        enabled: true,
        debounce: const Duration(milliseconds: 120),
        search: (_) {
          searchCalls++;
          if (searchCalls == 1) return Future.value(_baseCandidates);
          return delayed.future;
        },
        relatedSearch: (_, {required locale, required existingTags}) async =>
            _relatedCandidates,
      );
      addTearDown(controller.dispose);

      // Step 1: type "blu" and let popup open.
      controller.update(_editing('blu'), locale: 'en');
      await tester.pump(const Duration(milliseconds: 130));
      expect(controller.value.visible, isTrue);

      // Step 2: type trailing "u" while debounce timer is still pending.
      controller.update(_editing('bluu'), locale: 'en');
      await tester.pump(const Duration(milliseconds: 20));
      expect(controller.value.visible, isTrue);

      // Step 3: open related suggestions and accept first related item.
      await controller.openRelated(0);
      await tester.pump();
      final result = controller.acceptRelated(0, false);

      expect(result, isNotNull);
      expect(result!.text, isNot(contains('blue eyesu')));
      expect(result.text, 'blue eyes, long hair');

      // Resolving the stale search later must not overwrite/reopen the popup.
      delayed.complete(_baseCandidates);
      await tester.pump();
    },
  );

  testWidgets(
    'C07: backspacing shorter than stale query range dismisses cleanly without RangeError',
    (tester) async {
      final delayed = Completer<List<CompletionCandidate>>();
      var calls = 0;
      final controller = PromptAutocompleteController(
        enabled: true,
        debounce: const Duration(milliseconds: 120),
        search: (_) {
          calls++;
          if (calls == 1) return Future.value(_baseCandidates);
          return delayed.future;
        },
        relatedSearch: (_, {required locale, required existingTags}) async =>
            _relatedCandidates,
      );
      addTearDown(controller.dispose);

      controller.update(_editing('blu'), locale: 'en');
      await tester.pump(const Duration(milliseconds: 130));
      expect(controller.value.visible, isTrue);

      await controller.openRelated(0);
      await tester.pump();

      // Simulate backspace erasing past the token start.
      controller.synchronize(_editing(''));
      final result = controller.acceptRelated(0, false);
      expect(result, isNull);
      expect(controller.value.visible, isFalse);

      // Direct accept when editing value is shorter than stale query range.
      controller.update(_editing('blu'), locale: 'en');
      await tester.pump(const Duration(milliseconds: 130));
      controller.update(_editing('b'), locale: 'en');
      expect(() => controller.accept(), returnsNormally);

      if (!delayed.isCompleted) delayed.complete(const []);
    },
  );

  testWidgets(
    'C07: openRelated ignores stale async completion after text cleared',
    (tester) async {
      final relatedGate = Completer<List<CompletionCandidate>>();
      final controller = PromptAutocompleteController(
        enabled: true,
        debounce: const Duration(milliseconds: 10),
        search: (_) async => _baseCandidates,
        relatedSearch: (_, {required locale, required existingTags}) =>
            relatedGate.future,
      );
      addTearDown(controller.dispose);

      controller.update(_editing('blu'), locale: 'en');
      await tester.pump(const Duration(milliseconds: 20));
      final future = controller.openRelated(0);
      // Caret moves before start before async related result arrives.
      controller.synchronize(_editing(''));
      relatedGate.complete(_relatedCandidates);
      await future;

      expect(controller.value.related, isEmpty);
      expect(controller.value.relatedFor, isNull);
    },
  );

  testWidgets(
    'C07: handleKeyEvent arrowRight + enter accepts related tag without leftover tail',
    (tester) async {
      final delayed = Completer<List<CompletionCandidate>>();
      var calls = 0;
      final controller = PromptAutocompleteController(
        enabled: true,
        debounce: const Duration(milliseconds: 120),
        search: (_) {
          calls++;
          return calls == 1 ? Future.value(_baseCandidates) : delayed.future;
        },
        relatedSearch: (_, {required locale, required existingTags}) async =>
            _relatedCandidates,
      );
      addTearDown(controller.dispose);

      controller.update(_editing('blu'), locale: 'en');
      await tester.pump(const Duration(milliseconds: 130));
      controller.update(_editing('bluu'), locale: 'en');

      TextEditingValue? accepted;
      expect(
        controller.handleKeyEvent(
          const KeyDownEvent(
            physicalKey: PhysicalKeyboardKey.arrowRight,
            logicalKey: LogicalKeyboardKey.arrowRight,
            timeStamp: Duration.zero,
          ),
          onAccept: (value) => accepted = value,
        ),
        isTrue,
      );
      await tester.pump();
      expect(
        controller.handleKeyEvent(
          const KeyDownEvent(
            physicalKey: PhysicalKeyboardKey.enter,
            logicalKey: LogicalKeyboardKey.enter,
            timeStamp: Duration.zero,
          ),
          onAccept: (value) => accepted = value,
          autoInsertComma: false,
        ),
        isTrue,
      );
      expect(accepted, isNotNull);
      expect(accepted!.text, 'blue eyes, long hair');
      expect(accepted!.text, isNot(contains('blue eyesu')));
      if (!delayed.isCompleted) delayed.complete(const []);
    },
  );
}
