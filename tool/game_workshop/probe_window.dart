// A sandboxed Windows runner. All pointer events stay inside this Flutter view.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:window_manager/window_manager.dart';

final surface = GlobalKey();
WidgetsBinding get binding => WidgetsBinding.instance;
final out = Directory(Platform.environment['NAI_STUDIO_SANDBOX']!);

void report(Object s) => File(
  '${out.path}/result.log',
).writeAsStringSync('$s\n', mode: FileMode.append, flush: true);

Iterable<Element> find(bool Function(Widget w) matches) {
  final found = <Element>[];
  void walk(Element e) {
    if (matches(e.widget)) found.add(e);
    e.visitChildren(walk);
  }

  walk(surface.currentContext! as Element);
  return found;
}

Rect rect(Element e) {
  final box = e.renderObject! as RenderBox;
  return MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
}

void tap(Element element, int pointer) {
  final p = rect(element).center;
  binding.handlePointerEvent(PointerDownEvent(pointer: pointer, position: p));
  binding.handlePointerEvent(PointerUpEvent(pointer: pointer, position: p));
}

Future<void> paint() async {
  await binding.endOfFrame;
  await Future<void>.delayed(const Duration(milliseconds: 380));
  await binding.endOfFrame;
}

Future<void> record(String name) async {
  final canvas =
      surface.currentContext!.findRenderObject() as RenderRepaintBoundary;
  final image = await canvas.toImage();
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  await File('${out.path}/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  image.dispose();
}

void runHidden(Future<void> Function() run) {
  void fail(Object error, StackTrace? stack) {
    report('$error\n$stack');
    exit(1);
  }

  FlutterError.onError = (info) => fail(info.exception, info.stack);
  Timer(
    const Duration(seconds: 90),
    () => fail('Timed out', StackTrace.current),
  );

  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    await windowManager.ensureInitialized();
    if (await windowManager.isVisible()) {
      throw StateError('Expected a hidden probe');
    }

    await run();
    report('PASS');
    exit(0);
  }, fail);
}
