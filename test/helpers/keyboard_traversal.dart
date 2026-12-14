import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> activateByKeyboard(WidgetTester tester, String key) async {
  final element = tester.element(find.byKey(Key(key)));
  for (var step = 0; step < 70; step++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    var found = false;
    FocusManager.instance.primaryFocus?.context?.visitAncestorElements((
      ancestor,
    ) {
      found = ancestor == element;
      return !found;
    });
    if (found) {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      return;
    }
  }
  fail('Tab did not reach $key');
}
