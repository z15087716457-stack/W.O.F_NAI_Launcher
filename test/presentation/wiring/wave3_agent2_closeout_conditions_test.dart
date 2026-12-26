import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/shortcuts/default_shortcuts.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_config.dart';
import 'package:nai_launcher/core/tag_expansion/prompt_tag_dictionary.dart';
import 'package:nai_launcher/presentation/providers/shortcuts_provider.dart';
import 'package:nai_launcher/presentation/utils/text_editing_projection.dart';
import 'package:nai_launcher/presentation/widgets/prompt/nai_syntax_controller.dart';
import 'package:nai_launcher/presentation/widgets/prompt/unified/inline_prompt_readings.dart';
import 'package:nai_launcher/presentation/widgets/shortcuts/shortcut_aware_widget.dart';

class _MutableShortcutConfig extends ShortcutConfigNotifier {
  _MutableShortcutConfig(this._config);
  ShortcutConfig _config;

  @override
  Future<ShortcutConfig> build() async => _config;

  void replace(ShortcutConfig next) {
    _config = next;
    state = AsyncData(next);
  }
}

class _LifecycleProbe extends StatefulWidget {
  const _LifecycleProbe({
    required this.onInit,
    required this.onDispose,
    required this.child,
  });

  final VoidCallback onInit;
  final VoidCallback onDispose;
  final Widget child;

  @override
  State<_LifecycleProbe> createState() => _LifecycleProbeState();
}

class _LifecycleProbeState extends State<_LifecycleProbe> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('#77: retainDisplayEdit rejects non-1:1 placeholder deletions', () {
    testWidgets(
      'deleting trailing placeholder or interior word joiner with valid collapsed composing refreshes safely without RangeError',
      (tester) async {
        final source = NaiSyntaxController(text: 'silver hair');
        final view = ReadingEditingController(source);
        const dictionary = PromptTagDictionary({'silver_hair': '银发'});
        addTearDown(() {
          view.dispose();
          source.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  view.configure(
                    context,
                    const [],
                    const TextStyle(fontSize: 14, height: 1.5),
                    400,
                    true,
                    localDictionary: dictionary,
                  );
                  return TextField(controller: view);
                },
              ),
            ),
          ),
        );
        await tester.pump();

        expect(
          view.text.endsWith(ReadingEditingController.placeholder),
          isTrue,
        );
        final tail = view.text.length;
        final displayBefore = view.text;

        // Place valid collapsed composing range at the tail after placeholder.
        view.value = TextEditingValue(
          text: displayBefore,
          selection: TextSelection.collapsed(offset: tail),
          composing: TextRange(start: tail, end: tail),
        );
        await tester.pump();

        // Delete trailing placeholder \uFFFC: previously threw RangeError in
        // retainDisplayEdit._displaySlice while source stayed stale.
        view.value = TextEditingValue(
          text: displayBefore.substring(0, tail - 1),
          selection: TextSelection.collapsed(offset: tail - 1),
          composing: TextRange(start: tail - 1, end: tail - 1),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(source.text, 'silver hai');
        expect(view.projection.source, 'silver hai');
        expect(view.value.text, view.projection.text);
        expect(
          view.value.selection.extentOffset,
          lessThanOrEqualTo(view.text.length),
        );

        // Interior word joiner (\u2060) deletion under valid collapsed composing.
        // Deleting the last source grapheme made the previous dictionary
        // match disappear. Start the second edit on a complete annotation.
        source.value = const TextEditingValue(
          text: 'silver hair',
          selection: TextSelection.collapsed(offset: 10),
        );
        await tester.pump();
        final joinerIndex = view.text.indexOf('\u2060');
        expect(joinerIndex, greaterThan(0));
        final beforeJoiner = view.text;
        view.value = TextEditingValue(
          text: beforeJoiner,
          selection: TextSelection.collapsed(offset: joinerIndex + 1),
          composing: TextRange(start: joinerIndex + 1, end: joinerIndex + 1),
        );
        await tester.pump();

        view.value = TextEditingValue(
          text: beforeJoiner.replaceRange(joinerIndex, joinerIndex + 1, ''),
          selection: TextSelection.collapsed(offset: joinerIndex),
          composing: TextRange(start: joinerIndex, end: joinerIndex),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(source.text, view.projection.source);
        expect(view.value.text, view.projection.text);
      },
    );

    test(
      'retainDisplayEdit retains display buffer for 1:1 IME insertion and returns null on placeholder deletion',
      () {
        const display = 's\u2060i\uFFFC';
        final projection = EditingTextProjection('si', const [
          EditingProjectionPart(start: 0, end: 1, text: 's'),
          EditingProjectionPart(start: 1, end: 1, text: '\u2060'),
          EditingProjectionPart(start: 1, end: 2, text: 'i'),
          EditingProjectionPart(
            start: 2,
            end: 2,
            text: '\uFFFC',
            annotation: 0,
          ),
        ]);
        const before = TextEditingValue(
          text: display,
          selection: TextSelection.collapsed(offset: 4),
          composing: TextRange(start: 4, end: 4),
        );
        const afterDeletePlaceholder = TextEditingValue(
          text: 's\u2060i',
          selection: TextSelection.collapsed(offset: 3),
          composing: TextRange(start: 3, end: 3),
        );
        expect(
          projection.retainDisplayEdit(before, afterDeletePlaceholder, 's'),
          isNull,
        );

        const beforeInsert = TextEditingValue(
          text: display,
          selection: TextSelection.collapsed(offset: 1),
          composing: TextRange(start: 1, end: 1),
        );
        const afterInsert = TextEditingValue(
          text: 'sa\u2060i\uFFFC',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 1, end: 2),
        );
        final retained = projection.retainDisplayEdit(
          beforeInsert,
          afterInsert,
          'sai',
        );
        expect(retained, isNotNull);
        expect(retained!.text, 'sa\u2060i\uFFFC');
        expect(retained.source, 'sai');
      },
    );
  });

  group('#114: ShortcutAwareWidget keeps subtree mounted across shortcut edits', () {
    testWidgets(
      'toggling enableShortcuts, clearing bindings, and rebinding preserve child lifecycle, focus, draft, and undo router',
      (tester) async {
        final baseConfig = ShortcutConfig.createDefault().setCustomShortcut(
          ShortcutIds.toggleTheme,
          'ctrl+k',
        );
        final notifier = _MutableShortcutConfig(baseConfig);
        final textController = TextEditingController(text: 'draft_alpha');
        final focusNode = FocusNode();
        var initCount = 0;
        var disposeCount = 0;
        var callbackTag = 'first';
        final invoked = <String>[];

        addTearDown(() {
          textController.dispose();
          focusNode.dispose();
        });

        final container = ProviderContainer(
          overrides: [
            shortcutConfigNotifierProvider.overrideWith(() => notifier),
          ],
        );
        addTearDown(container.dispose);

        Widget buildApp() => UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: ShortcutAwareWidget(
                contextType: ShortcutContext.global,
                shortcuts: {
                  ShortcutIds.toggleTheme: () => invoked.add(callbackTag),
                },
                child: _LifecycleProbe(
                  onInit: () => initCount++,
                  onDispose: () => disposeCount++,
                  child: TextField(
                    controller: textController,
                    focusNode: focusNode,
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        focusNode.requestFocus();
        await tester.pump();
        final initialUndoElement = tester.element(
          find.byType(UndoHistory<TextEditingValue>),
        );
        expect(initCount, 1);
        expect(disposeCount, 0);
        expect(focusNode.hasPrimaryFocus, isTrue);

        // Ctrl+K triggers before rebind; Ctrl+J does not.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(invoked, ['first']);

        // Disable shortcuts: child must stay mounted with focus, text & undo router.
        notifier.replace(baseConfig.copyWith(enableShortcuts: false));
        await tester.pumpAndSettle();
        expect(initCount, 1);
        expect(disposeCount, 0);
        expect(focusNode.hasPrimaryFocus, isTrue);
        expect(textController.text, 'draft_alpha');
        expect(
          identical(
            tester.element(find.byType(UndoHistory<TextEditingValue>)),
            initialUndoElement,
          ),
          isTrue,
        );

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(invoked, ['first']);

        // Re-enable and rebind Ctrl+K -> Ctrl+J while updating parent closure.
        callbackTag = 'second';
        notifier.replace(
          baseConfig
              .copyWith(enableShortcuts: true)
              .setCustomShortcut(ShortcutIds.toggleTheme, 'ctrl+j'),
        );
        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        expect(initCount, 1);
        expect(disposeCount, 0);
        expect(focusNode.hasPrimaryFocus, isTrue);
        expect(textController.text, 'draft_alpha');
        expect(
          identical(
            tester.element(find.byType(UndoHistory<TextEditingValue>)),
            initialUndoElement,
          ),
          isTrue,
        );

        // Old binding no longer triggers; new binding invokes updated closure.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(invoked, ['first']);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(invoked, ['first', 'second']);

        // Active IME composing still blocks the rebound outer shortcut (D06).
        textController.value = const TextEditingValue(
          text: 'draft_alpha',
          selection: TextSelection.collapsed(offset: 11),
          composing: TextRange(start: 6, end: 11),
        );
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(invoked, ['first', 'second']);

        // Clear shortcut binding completely: child still remains mounted.
        notifier.replace(
          baseConfig
              .copyWith(enableShortcuts: true)
              .setEnabled(ShortcutIds.toggleTheme, false),
        );
        await tester.pumpAndSettle();
        expect(initCount, 1);
        expect(disposeCount, 0);
        expect(focusNode.hasPrimaryFocus, isTrue);
      },
    );
  });
}
