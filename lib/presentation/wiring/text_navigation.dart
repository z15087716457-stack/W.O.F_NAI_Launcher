import '../providers/text_studio/text_studio_provider.dart';
import '../ui/nav/nav_contract.dart';

/// Playing a saved adventure keeps the game library highlighted.
/// Clicking its rail icon always takes the player back to the shelves.
NavTextPage textNavigationTarget(TextStudioSubPage page) => switch (page) {
  TextStudioSubPage.novels => NavTextPage.novels,
  TextStudioSubPage.games || TextStudioSubPage.stories => NavTextPage.stories,
  TextStudioSubPage.workshop => NavTextPage.workshop,
  TextStudioSubPage.writing => NavTextPage.writing,
  TextStudioSubPage.characters => NavTextPage.characters,
  TextStudioSubPage.lorebook => NavTextPage.lorebook,
  TextStudioSubPage.presets => NavTextPage.presets,
  TextStudioSubPage.statistics => NavTextPage.statistics,
};

NavTextPage textRailTarget(TextStudioSubPage page) =>
    page == TextStudioSubPage.presets
    ? NavTextPage.lorebook
    : textNavigationTarget(page);

TextStudioSubPage textDestination(NavTextPage page) => switch (page) {
  NavTextPage.workshop => TextStudioSubPage.workshop,
  NavTextPage.writing => TextStudioSubPage.writing,
  NavTextPage.stories => TextStudioSubPage.games,
  NavTextPage.novels => TextStudioSubPage.novels,
  NavTextPage.characters => TextStudioSubPage.characters,
  NavTextPage.lorebook => TextStudioSubPage.lorebook,
  NavTextPage.presets => TextStudioSubPage.presets,
  NavTextPage.statistics => TextStudioSubPage.statistics,
};
