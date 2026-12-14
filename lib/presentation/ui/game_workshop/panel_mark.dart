import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/game_project.dart';
import '../kit/ui_glyph.dart';

extension PanelMarkView on PanelMark {
  String get glyph => switch (this) {
    PanelMark.panel => UiGlyphs.panel,
    PanelMark.device => 'M6 3h12v18H6zM9 7h6M11 18h2',
    PanelMark.box => UiGlyphs.box,
    PanelMark.journal => UiGlyphs.book,
    PanelMark.map => UiGlyphs.globe,
    PanelMark.clock => UiGlyphs.clock,
    PanelMark.actor => UiGlyphs.user,
  };
  String title(BuildContext context) {
    final l = context.l10n;
    return switch (this) {
      PanelMark.panel => l.gwPanel,
      PanelMark.device => l.gwMarkDevice,
      PanelMark.box => l.gwMarkBox,
      PanelMark.journal => l.gwMarkJournal,
      PanelMark.map => l.gwMarkMap,
      PanelMark.clock => l.gwMarkClock,
      PanelMark.actor => l.gwMarkActor,
    };
  }
}
