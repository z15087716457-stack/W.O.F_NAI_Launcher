import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ui/nav/nav_contract.dart';

/// The mounted desktop rail owns the only routes that an external task can open.
final studioNavigationProvider = Provider((_) => StudioNavigation());

class StudioNavigation {
  String? current;
  final pages = <String, void Function()>{};

  void attach(NavViewData data, NavActions actions) {
    final workspace = data.workspace!;
    current =
        data.current == NavPage.settings ||
            workspace.mode == NavWorkspaceMode.image
        ? 'image.${data.current.name}'
        : 'text.${workspace.textPage.name}';
    for (final page in NavPage.values) {
      pages['image.${page.name}'] = () => actions.onOpenPage(page);
    }
    for (final page in NavTextPage.destinations) {
      pages['text.${page.name}'] = () => actions.onOpenTextPage!(page);
    }
  }

  void detach() {
    pages.clear();
    current = null;
  }
}
