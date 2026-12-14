// Windows profile entry point. Uses a hidden, sandboxed runner and synthetic
// pointer events in this Flutter view. No launcher bootstrap, Pi or OS input.
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/game_workshop/orbit_map.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_lib_controls.dart';
import 'package:nai_launcher/presentation/ui/text_studio/text_worldline_dialog.dart';
import 'package:window_manager/window_manager.dart';

import '../../test/fixtures/ash_sea.dart';
import 'probe_window.dart' as probe;

Future<void> _measure(
  String name,
  void Function(double t, int frame) move,
) async {
  final timings = <ui.FrameTiming>[];
  void collect(List<ui.FrameTiming> batch) => timings.addAll(batch);
  probe.binding.addTimingsCallback(collect);
  final done = Completer<void>();
  var frame = 0;
  final start = developer.Timeline.now;
  final ticker = Ticker((elapsed) {
    final t = elapsed.inMicroseconds / 1000000;
    if (t >= 4) {
      done.complete();
      return;
    }
    move(t, frame++);
  })..start();
  await done.future;
  ticker.dispose();
  final stop = developer.Timeline.now;
  await Future<void>.delayed(const Duration(milliseconds: 1200));
  probe.binding.removeTimingsCallback(collect);
  final visible = timings.where((row) {
    final stamp = row.timestampInMicroseconds(ui.FramePhase.vsyncStart);
    return stamp >= start && stamp <= stop;
  });
  final rows = [
    for (final f in visible)
      {
        'build': f.buildDuration.inMicroseconds,
        'raster': f.rasterDuration.inMicroseconds,
        'span': f.totalSpan.inMicroseconds,
      },
  ];
  if (rows.isEmpty) {
    throw StateError('$name received no frame timings for $frame ticks');
  }
  await File('${probe.out.path}/$name.json').writeAsString(jsonEncode(rows));
  final parts = <String>[];
  for (final key in ['build', 'raster', 'span']) {
    final values = [for (final row in rows) row[key]!]..sort();
    String percentile(double f) =>
        (values[((values.length - 1) * f).round()] / 1000).toStringAsFixed(2);
    parts.add(
      '$key ms p50=${percentile(.50)} p95=${percentile(.95)} max=${percentile(1)}',
    );
  }
  probe.report(
    '$name ${rows.length} frames, $frame ticks, ${parts.join(', ')}',
  );
}

Future<void> _run() async {
  await windowManager.setSize(const Size(1440, 900));
  final story = ashSeaWithForks();
  final light = ValueNotifier(false);
  final view = probe.binding.platformDispatcher.implicitView!;
  String size() =>
      '${view.physicalSize.width / view.devicePixelRatio} × ${view.physicalSize.height / view.devicePixelRatio}';
  final clock = Stopwatch()..start();
  runApp(
    ValueListenableBuilder(
      valueListenable: light,
      builder: (context, value, child) => MaterialApp(
        theme: value ? GeistTheme.light : GeistTheme.dark,
        debugShowCheckedModeBanner: false,
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: RepaintBoundary(
          key: probe.surface,
          child: Scaffold(
            body: Center(
              child: TextWorldlineDialog(
                story: story,
                onMark: (_, _) => throw StateError('Unexpected save'),
                onRename: (_, _) => throw StateError('Unexpected rename'),
                resume: (_) => throw StateError('Unexpected playback'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await probe.binding.endOfFrame;
  probe.report(
    '1000 turns, 4 forks, logical size ${size()}, DPR ${view.devicePixelRatio}, first framework frame ${clock.elapsedMilliseconds} ms',
  );
  await probe.paint();
  await probe.record('folded');
  final l = AppLocalizations.of(probe.surface.currentContext!)!;
  probe.tap(
    probe.find((w) => w is UiBtn && w.tooltip == l.gwUnfold).single,
    11,
  );
  await probe.paint();
  if (probe.find((w) => w is UiBtn && w.tooltip == l.gwFolds).isEmpty) {
    throw StateError('Tap did not unfold the chart');
  }
  await probe.record('expanded');
  final chart = probe.rect(probe.find((w) => w is OrbitMap<String>).single);
  final start = chart.center + const Offset(0, 70);
  Rect head() => probe.rect(
    probe.find((w) => w.key == const ValueKey('orbit-node-a1000')).single,
  );
  final origin = head();
  var last = start;
  probe.binding.handlePointerEvent(
    PointerDownEvent(pointer: 12, position: start),
  );
  void drag(Offset dest) {
    probe.binding.handlePointerEvent(
      PointerMoveEvent(pointer: 12, position: dest, delta: dest - last),
    );
    last = dest;
  }

  drag(start + const Offset(34, 0));
  await probe.paint();
  await _measure(
    'drag',
    (t, i) => drag(start + Offset(325 * math.sin(3 * t), 35 * math.sin(5 * t))),
  );
  probe.binding.handlePointerEvent(PointerUpEvent(pointer: 12, position: last));
  await probe.paint();
  final moved = head();
  if ((origin.center - moved.center).distance < 2) {
    throw StateError('Chart remained still after pan');
  }
  probe.report(
    'Head moved ${(origin.center - moved.center).distance.toStringAsFixed(1)} px',
  );
  await _measure('wheel', (t, i) {
    probe.binding.handlePointerEvent(
      PointerScrollEvent(
        position: start,
        scrollDelta: Offset(0, (t * 2).floor().isEven ? 15 : -15),
      ),
    );
  });
  await probe.paint();
  await probe.record('zoom');
  light.value = true;
  await windowManager.setSize(const Size(770, 680));
  await probe.paint();
  probe.report('Light theme, resized client ${size()}');
  await probe.record('narrow');
  if (view.physicalSize.width / view.devicePixelRatio > 800) {
    throw StateError('Resize not received');
  }
  final small = probe.rect(probe.find((w) => w is OrbitMap<String>).single);
  final selected = head();
  if (selected.left < small.left ||
      selected.right > small.right ||
      selected.top < small.top ||
      selected.bottom > small.bottom) {
    throw StateError('Selected node clipped after resize');
  }
  probe.report(
    'Current node inside chart, left clearance ${(selected.left - small.left).round()} px, right ${(small.right - selected.right).round()} px',
  );
}

void main() => probe.runHidden(_run);
