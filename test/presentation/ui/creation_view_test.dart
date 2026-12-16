import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/creation_statistics.dart';
import 'package:nai_launcher/data/models/writing_studio/writing_studio_models.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/creation_statistics/creation_view.dart';
import 'package:nai_launcher/presentation/ui/kit/ui_studio_dialog.dart';

import '../../helpers/studio_capture_fonts.dart';

// Visual QA only. The app never reads the prototype fixture.
CreationStatistics _prototype(File file) {
  final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final books = data['books'] as List, games = data['games'] as List;
  final chapters = List.generate(books.length, (_) => <WritingChapterInfo>[]);
  final events = <Activity>[], usage = <Usage>[], forks = <Branch>[];
  int share(int total, int count, int i) =>
      total ~/ count + (i < total % count ? 1 : 0);
  for (final d in data['days'] as List) {
    final date = DateTime.parse(d['date']);
    for (final c in d['chs']) {
      final i = c['k'] as int;
      chapters[i].add(
        WritingChapterInfo(
          relativePath: 'book$i',
          fileName: 'title',
          number: c['number'],
          displayTitle: 'title',
          wordCount: c['words'],
          indexed: c['indexed'],
        ),
      );
      events.add((
        at: date.add(Duration(hours: c['h'])),
        id: 'w$i',
        words: c['words'] as int,
        kind: ActivityKind.writing,
      ));
    }
    for (final a in d['advs']) {
      final id = 'g${a['k']}';
      for (var j = 0; j < a['turns']; j++) {
        events.add((
          at: date.add(Duration(hours: a['h'])),
          id: id,
          words: share(a['words'], a['turns'], j),
          kind: ActivityKind.reply,
        ));
      }
      if (a['name'] != null) {
        forks.add((
          at: date,
          name: a['name'] as String,
          parent: id,
          story: 'fork${forks.length}',
        ));
      }
    }
    for (final row in d['logs']) {
      final calls = row['calls'] as int;

      for (var j = 0; j < calls; j++) {
        usage.add((
          at: date,
          id: '${row['r'] == 2 ? 'g' : 'w'}${row['k']}',
          role: Creator.values[row['r']],
          model: data['models'][row['model']] as String,
          input: share(row['input'], calls, j),
          output: share(row['output'], calls, j),
          cache: share(row['cache'], calls, j),
          latency: (row['sec'] * 1000 / calls).round() as int,
        ));
      }
    }
  }
  return CreationStatistics(
    books: [
      for (final (i, b) in books.indexed)
        (
          id: 'w$i',
          name: b[0] as String,
          chapters: chapters[i],
          continuationWords: 0,
        ),
    ],
    adventures: [
      for (final (i, g) in games.indexed) (id: 'g$i', name: g[0] as String),
    ],
    activity: events,
    usage: usage,
    forks: forks,
    started: {for (var i = 0; i < books.length; i++) 'w$i': DateTime(2026)},
  );
}

CreationStatistics sample(DateTime now) {
  final start = DateTime(now.year);
  final dates = [
    for (var d = start; !d.isAfter(now); d = d.add(const Duration(days: 1))) d,
  ];
  const names = ['奈落', '伊奥斯', '泊舟', '忘忧夜市'];
  const stories = ['灰烬之海', '冬夜来信', '山的另一面', '北境之旅'];
  return CreationStatistics(
    books: [
      for (final (i, name) in names.indexed)
        (
          id: 'w$i',
          name: name,
          continuationWords: 0,
          chapters: [
            for (var j = 1; j <= [80, 50, 45, 11][i]; j++)
              WritingChapterInfo(
                relativePath: '正文/$name/$j.md',
                fileName: '$j.md',
                number: j,
                displayTitle: '$name $j',
                wordCount: 2200 + (j * 3893) % 5900,
                indexed: j % 6 != 0,
              ),
          ],
        ),
    ],
    adventures: [
      for (final (i, name) in stories.indexed) (id: 'a$i', name: name),
    ],
    started: {for (var i = 0; i < names.length; i++) 'w$i': start},
    undated: const {'a1': 3},
    activity: [
      for (final (i, d) in dates.indexed) ...[
        if (i % 5 != 0 && i % 7 != 0)
          (
            at: d.add(Duration(hours: (i * i + 13) % 24)),
            id: 'w${i % 4}',
            words: 200 + (i * i * 343) % 5100,
            kind: ActivityKind.writing,
          ),
        if (i % 4 != 1)
          for (var j = 0; j < i % 11; j++)
            (
              at: d.add(Duration(hours: (i + j * j) % 24)),
              id: 'a${i % 4}',
              words: j % 4 == 2 ? 0 : 385,
              kind: j % 4 == 2 ? ActivityKind.action : ActivityKind.reply,
            ),
      ],
    ],
    usage: [
      for (final (i, d) in dates.indexed)
        (
          at: d,
          id: Creator.values[i % Creator.values.length].game ? 'a0' : 'w0',
          role: Creator.values[i % Creator.values.length],
          model: ['DeepSeek V4 Pro', 'DeepSeek V4.1 Flash', 'GPT'][i % 3],
          input: 19520,
          cache: 12000,
          output: 3898,
          latency: 896 + i,
        ),
    ],
    forks: [
      for (var i = 1; i < 4; i++)
        (at: now, name: stories[i], parent: 'a0', story: 'a$i'),
    ],
  );
}

void main() {
  final dest = Platform.environment['CREATION_PREVIEW'];
  testWidgets('三视图、窄屏、明暗与年度藏书票使用同一套统计数据', (tester) async {
    tester.view.physicalSize = const Size(1440, 1780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    if (dest != null) {
      await tester.runAsync(() async {
        await loadStudioCaptureFonts();
        for (final e in {
          'Noto Serif SC': 'NotoSerifSC.ttf',
          'Cormorant Garamond': 'CormorantGaramond.ttf',
        }.entries) {
          await (FontLoader(
            e.key,
          )..addFont(rootBundle.load('assets/fonts/${e.value}'))).load();
        }
      });
    }
    const screen = Key('screen');
    final sampleFile = File('$dest/sample.json');
    final today = DateTime(2026, 12, 12);
    final data = dest != null && sampleFile.existsSync()
        ? _prototype(sampleFile)
        : sample(today);

    String? saved;
    late List<int> exported;
    Widget studio(String lang) => MaterialApp(
      locale: Locale(lang),
      theme: GeistTheme.dark,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (_, child) => RepaintBoundary(key: screen, child: child),
      home: Scaffold(
        body: CreationView(
          data: data,
          today: today,
          onRefresh: () {},
          onExport: (name, bytes) async {
            exported = bytes;
            saved = name;
          },
        ),
      ),
    );
    Future<void> capture(String name) async {
      if (dest == null) return;
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(screen),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$dest/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    await tester.pumpWidget(studio('zh'));
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(CreationView));
    await tester.runAsync(() async {
      await Future.wait([
        for (final i in [0, 2, 5])
          precacheImage(AssetImage('assets/images/writing_ridge_$i.png'), ctx),
      ]);
    });
    for (final tab in CreationTab.values) {
      await tester.tap(find.byKey(Key('creation-${tab.name}')));
      await tester.pumpAndSettle();
      expect(find.text('创作日历'), findsOneWidget);
      expect(
        find.text(tab == CreationTab.adventure ? '冒险日均' : '写作日均'),
        findsOneWidget,
      );
      if (tab == CreationTab.overview) {
        expect(find.textContaining(RegExp(r'^\d+ 条分支$')), findsWidgets);
      }
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('导出每日数据'));
      await tester.pump();
      expect(saved, endsWith('-${tab.name}.csv'));
      expect(exported.take(3), [239, 187, 191]);
      final rows = const LineSplitter().convert(utf8.decode(exported));
      expect(rows, hasLength(347));
      expect(rows.first, startsWith('date,added_words,turns,'));
      expect(rows[1], startsWith('2026-01-01,'));
      expect(rows.last, startsWith('2026-12-12,'));
      final values = rows.skip(1).map((row) => row.split(','));
      int total(int col) =>
          values.fold(0, (n, row) => n + (int.tryParse(row[col]) ?? 0));
      final activity = data.activity;
      final words = activity
          .where((a) => !a.adventure)
          .fold(0, (n, a) => n + a.words);
      final turns = activity.where((a) => a.adventure);
      expect(total(1), tab == CreationTab.adventure ? 0 : words);
      expect(total(2), tab == CreationTab.writing ? 0 : turns.length);
      expect(
        total(3),
        tab == CreationTab.writing ? 0 : turns.fold(0, (n, a) => n + a.words),
      );
      expect(total(4), tab == CreationTab.writing ? 0 : data.forks.length);
      expect(total(2), total(10) + total(11));
      if (dest != null) {
        await tester.runAsync(
          () => File('$dest/${tab.name}.csv').writeAsBytes(exported),
        );
      }
      await capture(tab.name);
      if (tab == CreationTab.overview) {
        final grid = tester.getRect(find.byKey(const Key('creation-calendar')));
        await tester.tapAt(
          grid.topLeft + Offset(31, 24 + (grid.height - 24) / 2),
        );
        await tester.pumpAndSettle();
        expect(find.text('2026-01-01'), findsOneWidget);
        await capture('date');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        final title = find.text('伊奥斯');
        await tester.ensureVisible(title);
        await tester.pumpAndSettle();
        await tester.tap(title);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('导出每日数据'));
        await tester.pump();
        final daily = const LineSplitter()
            .convert(utf8.decode(exported))
            .skip(1);
        final bookWords = daily
            .map((row) => int.parse(row.split(',')[1]))
            .fold(0, (n, x) => n + x);
        expect(
          bookWords,
          activity.where((a) => a.id == 'w1').fold(0, (n, a) => n + a.words),
        );
        await capture('scope');
      }
    }

    await tester.tap(find.byTooltip('切换明暗'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(580, 780);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final width in [385.0, 540.0, 740.0, 945.0, 1050.0, 1240.0]) {
      tester.view.physicalSize = Size(width, 880);
      for (final tab in CreationTab.values) {
        await tester.tap(find.byKey(Key('creation-${tab.name}')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (width == 385) await capture('${tab.name}-385');
      }
    }
    final l = AppLocalizations.of(tester.element(find.byType(CreationView)))!;
    await tester.tap(find.byTooltip(l.csPlate));
    final dialog = find.byType(StudioDialogFrame);
    final paper = find.descendant(of: dialog, matching: find.byType(RawImage));
    final save = find.textContaining('1440 × 1920');
    final themes = [l.csGold, l.csPaper, l.csBlue];
    for (final (i, size) in const [
      Size(1440, 960),
      Size(620, 720),
      Size(385, 600),
    ].indexed) {
      final scale = i == 1 ? 1.25 : 1.0;
      tester.view.devicePixelRatio = scale;
      tester.view.physicalSize = size * scale;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      for (final name in themes) {
        expect(find.text(name).hitTestable(), findsOneWidget);
      }
      await tester.tap(find.text(themes[i]));
      await tester.pump();
      for (var n = 0; n < 150; n++) {
        if (paper.evaluate().isNotEmpty &&
            tester.widget<RawImage>(paper).image != null) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 16)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(tester.widget<RawImage>(paper).image, isNotNull);
      final rect = tester.getRect(paper);
      expect(rect.width / rect.height, closeTo(.75, .001));
      expect(
        rect.bottom,
        lessThan(tester.getTopLeft(find.text(themes.first)).dy),
      );
      expect(
        tester.getBottomLeft(find.text(themes.last)).dy,
        lessThan(tester.getTopLeft(save).dy),
      );
      await tester.pumpAndSettle();
      await capture('preview-$i');
      await tester.tap(save);
      await tester.pump();
      expect(saved, endsWith('-${themes[i]}.png'));
      final header = ByteData.sublistView(exported as Uint8List);
      expect(header.getUint32(16), 1440);
      expect(header.getUint32(20), 1920);
      if (dest != null) {
        await tester.runAsync(
          () => File(
            '$dest/${i == 0 ? 'bookplate' : 'poster$i'}.png',
          ).writeAsBytes(exported),
        );
      }
    }
    tester.view.physicalSize = const Size(510, 390);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(themes.last));
    await tester.pumpAndSettle();
    expect(find.text(themes.last).hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    tester.platformDispatcher.textScaleFactorTestValue = 1.2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(studio('en'));
    for (final w in [385.0, 540.0, 850.0, 1024.0, 1145.0, 1440.0]) {
      tester.view.physicalSize = Size(w, 820);
      await tester.pumpAndSettle();
      for (final tab in CreationTab.values) {
        final tabButton = find.byKey(Key('creation-${tab.name}'));
        expect(
          tabButton.hitTestable(),
          findsOneWidget,
          reason: 'en $w ${tab.name}',
        );
        await tester.tap(tabButton);
        await tester.pumpAndSettle();
        final label = find.descendant(
          of: tabButton,
          matching: find.byType(Text),
        );
        expect(
          tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
          isFalse,
        );
        expect(tester.takeException(), isNull, reason: 'en $w ${tab.name}');
        if (w == 385 || w == 850) await capture('en-${tab.name}-${w.round()}');
      }
    }
  });
}
