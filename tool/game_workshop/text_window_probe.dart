// Runs the actual Windows title bar, text rail and routed Flutter pages with
// the same local sample providers as the widget tests. No account bootstrap.
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nai_launcher/core/utils/studio_sandbox.dart';
import 'package:nai_launcher/data/services/gallery/unified_gallery_service.dart';
import 'package:nai_launcher/data/services/text_studio_storage_service.dart';
import 'package:nai_launcher/data/services/work_library_service.dart';
import 'package:nai_launcher/data/services/writing_studio_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/text_studio/text_studio_provider.dart';
import 'package:nai_launcher/presentation/providers/work_library_provider.dart';
import 'package:nai_launcher/presentation/themes/presets/geist_theme.dart';
import 'package:nai_launcher/presentation/ui/creation_statistics/creation_view.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_contract.dart';
import 'package:nai_launcher/presentation/ui/nav/nav_rail.dart';
import 'package:nai_launcher/presentation/widgets/navigation/integrated_title_bar.dart';
import 'package:nai_launcher/presentation/wiring/nai_agent/game_designer_wiring.dart';
import 'package:nai_launcher/presentation/wiring/text_navigation.dart';
import 'package:window_manager/window_manager.dart';

import '../../test/fixtures/offline_text_window.dart';
import '../../test/helpers/fake_local_gallery_service.dart';
import 'probe_window.dart' as probe;

Element _key(String key) => probe.find((w) => w.key == Key(key)).single;
int _pointer = 100;
Future<void> _press(Element item) async {
  probe.tap(item, _pointer++);
  await probe.paint();
}

String _box(Rect rect) =>
    '[${rect.left.round()},${rect.top.round()} – ${rect.right.round()},${rect.bottom.round()}]';

List<String> get _captions {
  final l = AppLocalizations.of(probe.surface.currentContext!)!;
  return [l.titleBar_minimize, l.titleBar_maximize, l.titleBar_close];
}

Rect _checkCaption(String page) {
  final view = probe.binding.platformDispatcher.implicitView!;
  final size = view.physicalSize / view.devicePixelRatio;
  final controls = probe.rect(_key('window-caption-controls'));
  const width = IntegratedTitleBarShell.buttonWidth;
  for (final (i, label) in _captions.indexed) {
    final button = probe.rect(
      probe.find((w) => w is Semantics && w.properties.label == label).last,
    );
    final offset = (button.right - (size.width - (2 - i) * width)).abs();
    if (offset > 1 ||
        (button.width - width).abs() > 1 ||
        button.top < 0 ||
        button.center.dy != controls.center.dy ||
        button.right > size.width) {
      throw StateError(
        '$label in $page misaligned. ${_box(button)} on ${size.width} × ${size.height}',
      );
    }
  }
  probe.report(
    '$page  ${size.width} × ${size.height}, DPR ${view.devicePixelRatio}, caption ${_box(controls)}',
  );
  return controls;
}

Future<void> _hoverCaption(Rect controls) async {
  const m = PointerDeviceKind.mouse;

  probe.binding.handlePointerEvent(
    const PointerAddedEvent(kind: m, device: 55),
  );
  for (final (index, label) in _captions.indexed) {
    final point = controls.center.translate(
      (index - 1) * IntegratedTitleBarShell.buttonWidth,
      0,
    );
    probe.binding.handlePointerEvent(
      PointerHoverEvent(kind: m, device: 55, position: point),
    );
    await Future<void>.delayed(const Duration(milliseconds: 510));
    await probe.binding.endOfFrame;
    final tip = probe.rect(
      probe.find((w) => w is Text && w.data == label).last,
    );
    if (tip.right > controls.right ||
        tip.left < controls.left ||
        tip.top < controls.bottom) {
      throw StateError(
        '$label at ${_box(tip)} crosses the caption ${_box(controls)}',
      );
    }
    probe.report('$label tooltip ${_box(tip)}');
    await probe.record('window-caption-$index');
  }
  probe.binding.handlePointerEvent(
    const PointerRemovedEvent(kind: m, device: 55),
  );
  await probe.paint();
}

Future<void> _run() async {
  initializeSandboxStorage(root: probe.out.path);
  await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
  await windowManager.setSize(const Size(1600, 950));
  final library = WorkLibraryService(Directory('${probe.out.path}/library'));
  final writing = WritingStudioService(
    dataRoot: Directory('${probe.out.path}/writing'),
  );
  final storage = TextStudioStorageService(
    rootDirProvider: () async => probe.out,
  );
  final providers = ProviderContainer(
    overrides: [
      ...offlineTextServices(library, storage, writing),
      galleryServiceProvider.overrideWith(
        () => FakeGalleryServiceNotifier(FakeLocalGalleryService([])),
      ),
    ],
  );
  final books = await sampleBooks(library, writing);
  await prepareTextWindow(providers, books.$1);
  final draft = library.drafts().firstWhere((p) => p.title == '十三楼怪谈');
  providers.read(gameProjectIdProvider.notifier).state = draft.id;
  final dark = ValueNotifier(true);
  runApp(
    UncontrolledProviderScope(
      container: providers,
      child: ValueListenableBuilder(
        valueListenable: dark,
        builder: (_, value, _) => MaterialApp(
          theme: value ? GeistTheme.dark : GeistTheme.light,
          debugShowCheckedModeBanner: false,
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RepaintBoundary(
            key: probe.surface,
            child: Scaffold(body: offlineTextWindow()),
          ),
        ),
      ),
    ),
  );
  await probe.paint();

  for (final narrow in [false, true]) {
    if (narrow) {
      dark.value = false;
      await windowManager.setSize(const Size(800, 680));
      await probe.paint();
    }
    for (final page in NavTextPage.destinations) {
      await _press(_key('main-nav-text-${page.name}'));
      final selected = providers.read(textStudioSubPageProvider);
      final rail = probe.find((w) => w is NavRail).single.widget as NavRail;
      if (selected != textDestination(page) ||
          rail.data.workspace?.textPage != page) {
        throw StateError('Expected $page, found $selected');
      }
      if (page == NavTextPage.statistics) {
        final stats =
            probe.find((w) => w is CreationView).single.widget as CreationView;
        if (stats.data.books.length != 8 || stats.data.forks.length != 1) {
          throw StateError('Wrong statistics');
        }
      }
      final path = 'window-${page.name}${narrow ? "-small" : ""}';
      final controls = _checkCaption(path);
      await probe.record(path);
      if (page == NavTextPage.writing && narrow) await _hoverCaption(controls);
      if (page == NavTextPage.workshop && !narrow) {
        await providers.read(gameDesignerControllerProvider(draft.id)).ready;
        await _press(probe.find((w) => w is Text && w.data == '剧情与结局').first);
        await _press(probe.find((w) => w is Text && w.data == '设计师').first);
        final area = probe.rect(
          probe.find((w) => w is InteractiveViewer).single,
        );
        for (final scene in draft.scenes) {
          final card = probe.rect(_key('scene-${scene.id}'));
          if (!area.contains(card.topLeft) ||
              !area.contains(card.bottomRight)) {
            throw StateError(
              '${scene.name} ${_box(card)} outside graph ${_box(area)}',
            );
          }
        }
        final edge = probe.rect(
          probe.find((w) => w is Text && w.data == '再等一分钟').single,
        );
        probe.report('Five scenes inside ${_box(area)}. 再等一分钟 ${_box(edge)}');
        if (edge.width < 54) throw StateError('Connector too small');
        _checkCaption('window-graph');
        await probe.record('window-graph');
      }
    }
  }
  if (await windowManager.isVisible()) {
    throw StateError('Unexpected visible window');
  }
  runApp(const SizedBox.shrink());
  await probe.paint();
  providers.dispose();
  library.close();
}

void main() => probe.runHidden(_run);
