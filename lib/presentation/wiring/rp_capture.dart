import 'package:flutter/material.dart';
import '../../data/models/text_studio/text_studio_models.dart';
import '../../data/services/rp_simulation.dart';
import '../ui/text_studio/text_studio_contract.dart';
import '../ui/text_studio/text_studio_view.dart';
import '../ui/text_studio/text_studio_widgets.dart';
import '../ui/text_studio/text_studio_deck_ui.dart';
import '../ui/nav/nav_contract.dart';
import '../ui/work_library/rp_start.dart';
import '../../core/utils/localization_extension.dart';
import '../../data/models/rp_project.dart';
import 'rp_journal.dart';

/// A captured frame must not dispatch commands to a real player or controller.
Never _frozen([Object? first, Object? second, Object? third]) =>
    throw UnsupportedError('Read-only capture');
final _readOnly = TextStudioActions(
  onSelectStory: _frozen,
  onCreateStory: ({required mode, required title, required opening, engine}) =>
      _frozen(),
  onCreateFromScenario: (template, {engine}) => _frozen(),
  onDeleteStory: _frozen,
  onRenameStory: _frozen,
  onToggleStoryMode: _frozen,
  onSelectModel: _frozen,
  onUpdateMemory: _frozen,
  onUpdateAuthorsNote: _frozen,
  onUpdateGenreTags: ({genre, tags}) => _frozen(),
  onUpdateAdventureNotes: _frozen,
  onUpdateParams: _frozen,
  onUpdateReadingPrefs: _frozen,
  onSetComposerMode: _frozen,
  onCycleComposerMode: _frozen,
  onSubmitGenerate: _frozen,
  onStopGeneration: _frozen,
  onRetryLast: _frozen,
  onUndoLast: _frozen,
  onRewindToBlock: _frozen,
  onCycleBranch: _frozen,
  onEditBlock: _frozen,
  onAttachImageToBlock: _frozen,
  onToggleIllusCollapsed: _frozen,
  onRemoveIllus: _frozen,
  onSendBlockToImageStudio: _frozen,
  onAddLorebook:
      ({required name, required keys, required content, storyId, groupId}) =>
          _frozen(),
  onUpdateLorebook: _frozen,
  onToggleLorebook: _frozen,
  onDeleteLorebook: _frozen,
  onImportStory: _frozen,
  onExportStory: _frozen,
  onImportLorebook: _frozen,
  onExportLorebook: _frozen,
  onDismissError: _frozen,
);
Widget rpCaptureFrame(
  BuildContext context,
  String surface,
  RpProject source,
  RpSimulation sim,
  TextStoryBoardCard? panel,
  ImageProvider Function(String) image,
  Size size,
) {
  final story = sim.session.story;
  final progress = rpStrings(sim.report['progress']).toSet();
  const prefs = TextReadingPrefs();
  final deck = story.actionDeck;
  final l = context.l10n;
  const model = TextModelOption(
    modelId: 'preview',
    displayName: 'GM',
    badge: '',
    subtitle: '',
    isOfficialNai: false,
  );
  final view = switch (surface) {
    'player' => TextStudioView(
      data: TextStudioViewData(
        subPage: NavTextPage.stories,
        workbenchScope: TextStudioWorkbenchScope.adventureOnly,
        stories: [story],
        activeStory: story,
        lorebooks: sim.session.lore,
        availableModels: const [model],
        activeModel: model,
        contextAssembly: null,
        readingPrefs: prefs.newSession(story),
        composerMode: TextComposerMode.doAction,
        scenarios: const [],
        visualStageLive: story.stageState.visualStage,
        visualImageResolver: (_, file) => image(file),
      ),
      actions: _readOnly,
    ),
    'panel' => SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: rpPanelFrame(panel!),
    ),
    'deck' =>
      deck == null
          ? Center(child: Text(l.rpwNothing))
          : Center(
              child: SingleChildScrollView(
                child: TextActionDeckPopoverCard(
                  deck: deck,
                  width: (size.width - 24).clamp(280, 490),
                  maxListHeight: size.height * .65,
                  stagedActions: const [],
                  pendingDiscards: const [],
                  onToggleStageItem: _frozen,
                  onDiscardItem: _frozen,
                ),
              ),
            ),
    'openings' => rpOpeningFrame(context, source, [
      for (final i in source.openings.asMap().keys)
        if (source.unlocked(i, progress)) i,
    ], image),
    'collection' => rpCollectionFrame(
      context,
      source,
      progress,
      image,
      prefs,
      _frozen,
      _frozen,
    ),
    'goals' || 'ending' => rpJournalFrame(context, story),
    _ => throw const FormatException(
      'surface: expected player, openings, deck, goals, ending, collection or stage',
    ),
  };
  return IgnorePointer(child: view);
}
