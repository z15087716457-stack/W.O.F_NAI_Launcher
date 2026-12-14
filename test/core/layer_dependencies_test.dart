import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('core and data stay independent of the presentation layer', () {
    final imports = RegExp(r'''(?:import|export)\s+['"][^'"]*[/]presentation/''');
    final violations = [
      for (final root in ['lib/core', 'lib/data'])
        for (final file in Directory(root).listSync(recursive: true))
          if (file is File && file.path.endsWith('.dart') && imports.hasMatch(file.readAsStringSync()))
            file.path,
    ];
    expect(violations, isEmpty);
  });
}
