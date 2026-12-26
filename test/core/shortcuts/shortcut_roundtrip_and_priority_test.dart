import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/shortcuts/default_shortcuts.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_config.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_manager.dart';
import 'package:nai_launcher/presentation/providers/shortcuts_provider.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_dialog.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_popover.dart';
import 'package:nai_launcher/presentation/widgets/navigation/retained_branch_viewport.dart';
import 'package:nai_launcher/presentation/widgets/shortcuts/shortcut_aware_widget.dart';
import 'package:nai_launcher/presentation/wiring/settings/settings_shortcuts.dart';

class _TestShortcutConfig extends ShortcutConfigNotifier {
  ShortcutConfig _config = ShortcutConfig.createDefault();
  @override
  Future<ShortcutConfig> build() async => _config;
  @override
  Future<void> updateBinding(ShortcutBinding binding) async {
    _config = _config.updateBinding(binding);
    state = AsyncData(_config);
  }
}

void main() {
  group('D10: shortcut recording/parsing roundtrip', () {
    test('comma, arrow and symbol aliases parse and serialize consistently', () {
      for (final (raw, expectedLogical) in [
        ('Ctrl+,', 'ctrl+comma'),
        ('Ctrl+←', 'ctrl+arrowleft'),
        ('Ctrl+→', 'ctrl+arrowright'),
        ('Ctrl+↑', 'ctrl+arrowup'),
        ('Ctrl+↓', 'ctrl+arrowdown'),
        ('Ctrl+.', 'ctrl+period'),
        ('Ctrl+/', 'ctrl+slash'),
        ('Ctrl+;', 'ctrl+semicolon'),
        ("Ctrl+'", 'ctrl+quote'),
        ('Ctrl+[', 'ctrl+bracketleft'),
        ('Ctrl+]', 'ctrl+bracketright'),
        (r'Ctrl+\', 'ctrl+backslash'),
        ('Ctrl+`', 'ctrl+backquote'),
        ('Ctrl+K', 'ctrl+k'),
      ]) {
        final parsed = ShortcutParser.parse(raw);
        expect(parsed, isNotNull, reason: 'Failed to parse $raw');
        expect(ShortcutParser.serialize(parsed!), expectedLogical);
        expect(
          ShortcutParser.parse(ShortcutParser.serialize(parsed)),
          isNotNull,
        );
      }

      // Logical key reverse lookup produces the exact canonical string.
      expect(
        AppShortcutManager.shortcutKeyFromLogicalKey(
          LogicalKeyboardKey.comma,
        )?.logicalKey,
        'comma',
      );
      expect(
        AppShortcutManager.shortcutKeyFromLogicalKey(
          LogicalKeyboardKey.arrowLeft,
        )?.logicalKey,
        'arrowleft',
      );
      expect(
        AppShortcutManager.shortcutKeyFromLogicalKey(
          LogicalKeyboardKey.keyK,
        )?.logicalKey,
        'k',
      );
      // Unsupported key must not silently serialize into an unparseable string.
      expect(
        AppShortcutManager.shortcutKeyFromLogicalKey(
          LogicalKeyboardKey.capsLock,
        ),
        isNull,
      );
    });

    test('findConflicts detects Ctrl+, vs ctrl+comma identically', () {
      final config = ShortcutConfig.createDefault();
      final conflicts = config.findConflicts(
        'Ctrl+,',
        context: ShortcutContext.global,
      );
      expect(conflicts, contains(ShortcutIds.navigateToSettings));
    });

    testWidgets(
      'SettingsShortcutActions.record canonicalizes symbol/arrow keys and rejects unsupported keys',
      (tester) async {
        late WidgetRef capturedRef;
        late BuildContext capturedContext;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              shortcutConfigNotifierProvider.overrideWith(
                _TestShortcutConfig.new,
              ),
            ],
            child: MaterialApp(
              home: Consumer(
                builder: (context, ref, _) {
                  capturedRef = ref;
                  capturedContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final actions = SettingsShortcutActions(capturedContext, capturedRef);
        await actions.record(ShortcutIds.openResourceWindow, ['Ctrl', ',']);
        var cfg = await capturedRef.read(shortcutConfigNotifierProvider.future);
        expect(
          cfg.getEffectiveShortcut(ShortcutIds.openResourceWindow),
          'ctrl+comma',
        );

        await actions.record(ShortcutIds.openResourceWindow, ['Ctrl', '←']);
        cfg = await capturedRef.read(shortcutConfigNotifierProvider.future);
        expect(
          cfg.getEffectiveShortcut(ShortcutIds.openResourceWindow),
          'ctrl+arrowleft',
        );

        await expectLater(
          () => actions.record(ShortcutIds.openResourceWindow, [
            'Ctrl',
            'unsupported_key',
          ]),
          throwsA(isA<FormatException>()),
        );
        cfg = await capturedRef.read(shortcutConfigNotifierProvider.future);
        expect(
          cfg.getEffectiveShortcut(ShortcutIds.openResourceWindow),
          'ctrl+arrowleft',
        );
      },
    );
  });

  group('D06: IME composing and UiPopover Esc priority', () {
    testWidgets(
      'ShortcutAwareWidget ignores Esc and Ctrl+Enter during IME composing',
      (tester) async {
        var cancelled = 0;
        var generated = 0;
        final controller = TextEditingController(text: 'ni');
        final focus = FocusNode();
        addTearDown(() {
          controller.dispose();
          focus.dispose();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              shortcutConfigNotifierProvider.overrideWith(
                _TestShortcutConfig.new,
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: ShortcutAwareWidget(
                  contextType: ShortcutContext.generation,
                  shortcuts: {
                    ShortcutIds.cancelGeneration: () => cancelled++,
                    ShortcutIds.generateImage: () => generated++,
                  },
                  child: TextField(controller: controller, focusNode: focus),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        focus.requestFocus();
        await tester.pump();
        controller.value = const TextEditingValue(
          text: 'ni',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 0, end: 2),
        );
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();

        expect(cancelled, 0);
        expect(generated, 0);

        // Control: once composing clears, Esc fires cancelGeneration normally.
        controller.value = const TextEditingValue(
          text: 'ni',
          selection: TextSelection.collapsed(offset: 2),
        );
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(cancelled, 1);
      },
    );

    testWidgets(
      'UiPopover captures Esc before outer cancelGeneration when editor focused',
      (tester) async {
        var cancelled = 0;
        var dismissed = 0;
        UiPopoverAnchor? anchor;
        final focus = FocusNode();
        addTearDown(focus.dispose);

        late StateSetter setHostState;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              shortcutConfigNotifierProvider.overrideWith(
                _TestShortcutConfig.new,
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: ShortcutAwareWidget(
                  contextType: ShortcutContext.generation,
                  shortcuts: {ShortcutIds.cancelGeneration: () => cancelled++},
                  child: StatefulBuilder(
                    builder: (context, setState) {
                      setHostState = setState;
                      return UiPopover(
                        anchor: anchor,
                        onDismiss: () {
                          dismissed++;
                          setState(() => anchor = null);
                        },
                        builder: (_) => const SizedBox(
                          width: 120,
                          height: 60,
                          child: Text('menu'),
                        ),
                        child: TextField(focusNode: focus),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        focus.requestFocus();
        await tester.pump();
        expect(focus.hasPrimaryFocus, isTrue);

        setHostState(() => anchor = const UiPopoverAnchor(Offset(40, 40)));
        await tester.pumpAndSettle();

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        expect(dismissed, 1);
        expect(anchor, isNull);
        expect(cancelled, 0);
        expect(focus.hasFocus, isTrue);
      },
    );

    testWidgets(
      'UiPopover lets Esc reach IME composing input inside popover before dismissing',
      (tester) async {
        var cancelled = 0;
        var dismissed = 0;
        final searchController = TextEditingController(text: 'ni');
        final searchFocus = FocusNode();
        addTearDown(() {
          searchController.dispose();
          searchFocus.dispose();
        });
        UiPopoverAnchor? anchor = const UiPopoverAnchor(Offset(40, 40));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              shortcutConfigNotifierProvider.overrideWith(
                _TestShortcutConfig.new,
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: ShortcutAwareWidget(
                  contextType: ShortcutContext.generation,
                  shortcuts: {ShortcutIds.cancelGeneration: () => cancelled++},
                  child: StatefulBuilder(
                    builder: (context, setState) {
                      return UiPopover(
                        anchor: anchor,
                        onDismiss: () {
                          dismissed++;
                          setState(() => anchor = null);
                        },
                        builder: (_) => SizedBox(
                          width: 160,
                          height: 60,
                          child: TextField(
                            controller: searchController,
                            focusNode: searchFocus,
                            autofocus: true,
                          ),
                        ),
                        child: const SizedBox(width: 80, height: 40),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        searchFocus.requestFocus();
        await tester.pump();
        searchController.value = const TextEditingValue(
          text: 'ni',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 0, end: 2),
        );
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();

        expect(dismissed, 0);
        expect(cancelled, 0);
        expect(anchor, isNotNull);

        searchController.value = const TextEditingValue(
          text: 'ni',
          selection: TextSelection.collapsed(offset: 2),
        );
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        expect(dismissed, 1);
        expect(cancelled, 0);
      },
    );
  });

  group(
    'D07: cross-branch navigation dismisses RetainedBranchViewport overlays',
    () {
      testWidgets(
        'deactivating branch hides and dismisses both UiPopover and UiModal',
        (tester) async {
          var active = true;
          var popoverDismissed = 0;
          var modalDismissed = 0;
          var underlyingTaps = 0;
          UiPopoverAnchor? anchor = const UiPopoverAnchor(Offset(20, 20));
          WidgetBuilder? dialog = (_) => const Text('modal-content');
          late StateSetter setOuter;

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    setOuter = setState;
                    return Stack(
                      children: [
                        RetainedBranchViewport(
                          active: active,
                          child: UiModal(
                            dialog: dialog,
                            onDismiss: () {
                              modalDismissed++;
                              setState(() => dialog = null);
                            },
                            child: UiPopover(
                              anchor: anchor,
                              onDismiss: () {
                                popoverDismissed++;
                                setState(() => anchor = null);
                              },
                              builder: (_) => const Text('popover-content'),
                              child: const SizedBox(width: 200, height: 200),
                            ),
                          ),
                        ),
                        if (!active)
                          Center(
                            child: ElevatedButton(
                              onPressed: () => underlyingTaps++,
                              child: const Text('target-page-button'),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('popover-content'), findsOneWidget);
          expect(find.text('modal-content'), findsOneWidget);

          // Simulate shortcut branch switch (no tap on barrier).
          setOuter(() => active = false);
          await tester.pumpAndSettle();

          expect(find.text('popover-content'), findsNothing);
          expect(find.text('modal-content'), findsNothing);
          expect(popoverDismissed, 1);
          expect(modalDismissed, 1);

          await tester.tap(find.text('target-page-button'));
          expect(underlyingTaps, 1);
        },
      );
    },
  );
}
