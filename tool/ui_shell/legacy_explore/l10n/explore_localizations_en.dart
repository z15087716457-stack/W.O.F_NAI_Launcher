// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'explore_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class ExploreLocalizationsEn extends ExploreLocalizations {
  ExploreLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get styleExplore_discardChangesConfirm => 'Continue and discard';

  @override
  String get styleExplore_runBusy => 'Generation busy, try again later';

  @override
  String styleExplore_adoptBlockSaved(String name) {
    return 'Saved as block “$name”';
  }

  @override
  String get styleExplore_adoptBlockEmpty =>
      'The selected candidates have no artist strings or positive prompts to save';

  @override
  String get styleExplore_appliedToEditor => 'Applied to editor';

  @override
  String get explore_back => 'Style explore';

  @override
  String get explore_close => 'Close';

  @override
  String get explore_cancel => 'Cancel';

  @override
  String get explore_done => 'Done';

  @override
  String get explore_more => 'More';

  @override
  String get explore_rename => 'Rename';

  @override
  String get explore_remove => 'Remove';

  @override
  String get explore_copy => 'Copy';

  @override
  String get explore_undo => 'Undo';

  @override
  String get explore_expand => 'Expand';

  @override
  String get explore_expandAll => 'Show all';

  @override
  String get explore_collapse => 'Collapse';

  @override
  String get explore_previous => 'Previous';

  @override
  String get explore_next => 'Next';

  @override
  String explore_today(Object time) {
    return 'Today $time';
  }

  @override
  String explore_yesterday(Object time) {
    return 'Yesterday $time';
  }

  @override
  String explore_monthDay(Object month, Object day, Object time) {
    return '$month/$day $time';
  }

  @override
  String explore_fullDate(Object year, Object month, Object day) {
    return '$year/$month/$day';
  }

  @override
  String get explore_sectionToday => 'Today';

  @override
  String get explore_thisWeek => 'This week';

  @override
  String get explore_earlier => 'Earlier';

  @override
  String get explore_variables => 'Random variables';

  @override
  String get explore_variablesHint => 'Re-roll per image';

  @override
  String get explore_variablesInfo =>
      'Enabled sequential and random blocks follow their own draw rules. Results from blocks marked as genetic targets are combined into a parent prompt for breeding.';

  @override
  String get explore_variablesEmpty =>
      'No random blocks in the prompt yet. Insert one from the block library (e.g. an artist pool) and every image draws again.';

  @override
  String get explore_openBlockLibrary => 'Open block library';

  @override
  String get explore_variableMissing => 'Block deleted';

  @override
  String explore_poolSize(Object count) {
    return '$count in pool';
  }

  @override
  String get explore_evolutionTarget => 'Genetic target';

  @override
  String get explore_draw => 'Draw 1 candidate';

  @override
  String get explore_stopGenerating => 'Stop';

  @override
  String get explore_busy => 'Generating';

  @override
  String get explore_insufficient => 'Not enough Anlas';

  @override
  String explore_count(Object count) {
    return '$count images';
  }

  @override
  String explore_favoritesCount(Object count) {
    return '$count favorites';
  }

  @override
  String explore_linesCount(Object count) {
    return '$count lines';
  }

  @override
  String explore_progressChildren(
    Object line,
    Object gen,
    Object done,
    Object total,
  ) {
    return '$line G$gen · $done / $total';
  }

  @override
  String explore_paused(Object where) {
    return 'Paused · $where';
  }

  @override
  String get explore_sizeSmall => 'Small cards';

  @override
  String get explore_sizeLarge => 'Large cards';

  @override
  String get explore_inspector => 'Inspector';

  @override
  String get explore_hideInspector => 'Hide';

  @override
  String get explore_tabCandidates => 'Candidates';

  @override
  String get explore_tabEvolution => 'Evolution';

  @override
  String get explore_filterAll => 'All';

  @override
  String get explore_filterFavorites => 'Favorites';

  @override
  String get explore_filterUngrouped => 'Ungrouped';

  @override
  String get explore_addGroup => 'Group';

  @override
  String get explore_deleteGroup => 'Delete group (members become ungrouped)';

  @override
  String get explore_newLine => 'New line';

  @override
  String get explore_deleteLine => 'Delete line';

  @override
  String get explore_evoHelp => 'How it works';

  @override
  String get explore_evoHelpBody =>
      '1. Pick favorite candidates to start an evolution line as Gen 1 parents.\n2. Switch Explore / Balanced / Refine to diverge or converge; click genes on the left to pin or exclude them.\n3. Check winning children or elite parents to breed the next generation; expand any earlier generation anytime to supplement more children or pull picks forward.';

  @override
  String get explore_select => 'Select';

  @override
  String get explore_selectAll => 'Select all';

  @override
  String get explore_selectDone => 'Done';

  @override
  String get explore_selectExit => 'Exit selection  Esc';

  @override
  String get explore_selectHint => 'Click cards to select';

  @override
  String explore_selectedN(Object count) {
    return '$count selected';
  }

  @override
  String get explore_sortNewest => 'Newest first. Click for oldest first.';

  @override
  String get explore_sortOldest => 'Oldest first. Click for newest first.';

  @override
  String explore_generatingShort(Object done, Object total) {
    return 'Generating $done / $total';
  }

  @override
  String get explore_filterEmpty => 'No candidates match this filter';

  @override
  String get explore_showAll => 'Show all';

  @override
  String explore_queued(Object number) {
    return 'Queued #$number';
  }

  @override
  String explore_generatingN(Object number) {
    return 'Generating #$number';
  }

  @override
  String get explore_failed => 'Failed';

  @override
  String get explore_failedHover => 'Hover for the reason';

  @override
  String get explore_noArtists => 'No artists drawn';

  @override
  String get explore_parentTip => 'Already a parent in an evolution line';

  @override
  String get explore_favorite => 'Favorite';

  @override
  String get explore_favorited => 'Favorited';

  @override
  String get explore_unfavorite => 'Unfavorite';

  @override
  String get explore_addToEvolution => 'Add to evolution';

  @override
  String get explore_startEvolution => 'Start evolution';

  @override
  String get explore_saveBlock => 'Save as block';

  @override
  String get explore_applyToEditor => 'Apply to editor';

  @override
  String get explore_copyArtists => 'Copy artists';

  @override
  String get explore_openLarge => 'Open large';

  @override
  String get explore_group => 'Group';

  @override
  String get explore_groups => 'Groups';

  @override
  String get explore_groupsHint => 'Press 1–9 to group';

  @override
  String get explore_ungroup => 'Ungroup';

  @override
  String get explore_delete => 'Delete';

  @override
  String explore_deleteN(Object count) {
    return 'Delete $count';
  }

  @override
  String get explore_deleteThis => 'Delete this image';

  @override
  String explore_deleted(Object count) {
    return 'Deleted $count';
  }

  @override
  String get explore_inspectorEmpty =>
      'Click a candidate to see which artists it drew';

  @override
  String explore_childN(Object number) {
    return 'Offspring #$number';
  }

  @override
  String explore_genOp(Object gen, Object op) {
    return 'G$gen · $op';
  }

  @override
  String get explore_drawn => 'Drawn for this image';

  @override
  String get explore_drawEmpty =>
      'Nothing drawn this time (the pool has empty entries)';

  @override
  String get explore_origin => 'How it was made';

  @override
  String get explore_seed => 'Seed';

  @override
  String get explore_elapsed => 'Time';

  @override
  String get explore_params => 'Params';

  @override
  String get explore_sampler => 'Sampler';

  @override
  String get explore_model => 'Model';

  @override
  String explore_steps(Object count) {
    return '$count steps';
  }

  @override
  String get explore_fullPrompt => 'Full prompt';

  @override
  String get explore_negative => 'Negative';

  @override
  String get explore_failReason => 'Reason';

  @override
  String get explore_retryFailed => 'Retry failed candidates';

  @override
  String get explore_waitHint => 'Artists show up here once it is generated';

  @override
  String explore_mergedArtists(Object count) {
    return 'Combined artists · $count';
  }

  @override
  String get explore_multiHint =>
      'Save as block merges these artists into one block; in evolution each image becomes a parent.';

  @override
  String get explore_evoEmptyTitle => 'No evolution lines yet';

  @override
  String get explore_evoEmptyBody =>
      'Pick a few candidates you like and press \"Start evolution\" to breed new artist mixes from the good ones.';

  @override
  String get explore_evoGoPick => 'Pick from candidates';

  @override
  String explore_gen(Object number) {
    return 'G$number';
  }

  @override
  String get explore_current => 'Current';

  @override
  String explore_genFirst(Object picked, Object children) {
    return 'Started from $picked candidates · $children offspring';
  }

  @override
  String explore_genFrom(
    Object parents,
    Object children,
    Object from,
    Object picked,
  ) {
    return '$parents parents → $children offspring · $picked picked from G$from';
  }

  @override
  String explore_generateChildren(Object count) {
    return 'Generate $count offspring';
  }

  @override
  String explore_children(Object count) {
    return 'Offspring · $count';
  }

  @override
  String explore_pickedN(Object count) {
    return '$count picked';
  }

  @override
  String get explore_breedHint =>
      'Check children (or left parents) to keep; the rest are eliminated';

  @override
  String explore_breed(Object count, Object next) {
    return 'Breed G$next from $count';
  }

  @override
  String get explore_noChildren =>
      'No children yet · Choose a mode and click Generate';

  @override
  String get explore_opMutation => 'Mutation';

  @override
  String get explore_opCrossover => 'Crossover';

  @override
  String get explore_opInjection => 'Injection';

  @override
  String get explore_searchRuns => 'Search explorations';

  @override
  String get explore_newRun => 'New exploration';

  @override
  String get explore_newRunHint =>
      'Starts with the current prompt and settings; rename any time';

  @override
  String explore_runRunning(Object done, Object total) {
    return 'Generating $done/$total';
  }

  @override
  String explore_runPaused(Object done, Object total) {
    return 'Paused $done/$total';
  }

  @override
  String explore_runFailed(Object count) {
    return '$count failed';
  }

  @override
  String get explore_noRunMatch => 'No matching explorations';

  @override
  String get explore_runMenuHint =>
      'Auto-named from random blocks + date · hover a row and use ⋯ to rename or delete';

  @override
  String get explore_deleteRun => 'Delete exploration';

  @override
  String explore_deleteRunTitle(Object name) {
    return 'Delete \"$name\"?';
  }

  @override
  String explore_deleteRunBody(Object count) {
    return 'Its $count candidates and all evolution lines will be deleted. This cannot be undone. Gallery images are not affected.';
  }

  @override
  String explore_deleteLineTitle(Object name) {
    return 'Delete line \"$name\"?';
  }

  @override
  String explore_deleteLineBody(Object count) {
    return 'Its $count offspring will be deleted. This cannot be undone. Candidates are not affected.';
  }

  @override
  String get explore_onboardingTitle => 'Explore styles with random blocks';

  @override
  String get explore_onboardingBody =>
      'Every image draws again from your artist pool — keep the mixes you like and let them evolve.';

  @override
  String get explore_step1 => 'Add a random block';

  @override
  String get explore_step1Body =>
      'Insert a random block from the library into the prompt, e.g. an artist pool.';

  @override
  String get explore_step2 => 'Draw a candidate';

  @override
  String get explore_step2Body =>
      'Click “Draw 1 candidate” to add a new image at the top.';

  @override
  String get explore_step3 => 'Keep, evolve, save';

  @override
  String get explore_step3Body =>
      'Favorite what you like, evolve it, and save the mixes you love as blocks.';

  @override
  String explore_detected(Object count) {
    return '$count detected';
  }

  @override
  String get explore_noVariables => 'No random blocks yet';

  @override
  String get explore_openPrevious => 'Open a previous exploration';

  @override
  String explore_evoTitle(Object count) {
    return 'Start evolution with $count candidates';
  }

  @override
  String explore_evoJoinTitle(Object count, Object line, Object gen) {
    return 'Add $count to \"$line\" G$gen';
  }

  @override
  String get explore_evoStep1 => 'Parents';

  @override
  String get explore_evoStep1Body =>
      'Each candidate\'s artist string is a parent';

  @override
  String get explore_evoStep2 => 'Offspring';

  @override
  String get explore_evoStep2Body => 'Crossover, mutation, new artists';

  @override
  String get explore_evoStep3 => 'Pick';

  @override
  String get explore_evoStep3Body => 'Tick favorites to breed the next one';

  @override
  String get explore_evoNewLine => 'New line';

  @override
  String explore_evoJoin(Object line, Object gen) {
    return 'Join \"$line\" G$gen';
  }

  @override
  String get explore_lineName => 'Line name';

  @override
  String explore_lineDefault(Object number) {
    return 'Line $number';
  }

  @override
  String explore_evoParents(Object count) {
    return 'Generation 1 parents · $count';
  }

  @override
  String explore_evoAddParents(Object count) {
    return 'Parents to add · $count';
  }

  @override
  String get explore_addCustom => 'Add a custom artist string';

  @override
  String get explore_customHint =>
      'e.g. 0.8::artist:ciloranko::, artist:rella (Enter to add)';

  @override
  String get explore_targetBefore => 'Genetic targets:';

  @override
  String get explore_targetAfter =>
      'combine their draws into the parent prompt';

  @override
  String get explore_noTarget =>
      'No genetic targets yet. Enable genetics on a sequential or random block.';

  @override
  String get explore_createOnly => 'Create only';

  @override
  String get explore_joinOnly => 'Add only';

  @override
  String explore_createGenerate(Object count) {
    return 'Create & generate $count';
  }

  @override
  String get explore_saveBlockTitle => 'Save as prompt block';

  @override
  String get explore_untitled => 'Untitled';

  @override
  String explore_blockFromOne(Object number) {
    return 'From candidate #$number';
  }

  @override
  String explore_blockFromMany(Object count) {
    return 'From $count candidates, merged and deduplicated';
  }

  @override
  String explore_blockNameMany(Object run, Object count) {
    return '$run · Picks $count';
  }

  @override
  String get explore_blockContent => 'Content';

  @override
  String get explore_blockArtists => 'Drawn artists only';

  @override
  String get explore_blockFull => 'Full positive prompt';

  @override
  String get explore_blockFullSingle =>
      'Full prompt is available for a single candidate';

  @override
  String get explore_blockRemoveHint => 'Click × to drop artists';

  @override
  String explore_blockKept(Object kept, Object total) {
    return 'Keeping $kept / $total';
  }

  @override
  String get explore_blockName => 'Name';

  @override
  String get explore_blockColor => 'Color';

  @override
  String get explore_blockFolder => 'Folder';

  @override
  String get explore_blockRoot => 'Block library (root)';

  @override
  String get explore_blockFooter =>
      'Drag it into the prompt from the block library afterwards';

  @override
  String get explore_keySpace => 'Space';

  @override
  String explore_parentsCount(Object count) {
    return 'Parents · $count';
  }

  @override
  String explore_genRetained(Object count) {
    return 'kept $count parent(s)';
  }

  @override
  String explore_generateFirstChildren(Object count) {
    return 'Generate $count children';
  }

  @override
  String get explore_modeExplore => 'Explore';

  @override
  String get explore_modeExploreTip =>
      'High crossover & pool swap-in with wider weight shifts — best for early discovery';

  @override
  String get explore_modeBalanced => 'Balanced';

  @override
  String get explore_modeBalancedTip =>
      'Keeps artist count steady while balancing crossover, tuning, and light swap-ins';

  @override
  String get explore_modeRefine => 'Refine';

  @override
  String get explore_modeRefineTip =>
      'No new artists or deletions — fine-tunes weights only to lock in your style';

  @override
  String get explore_undoGeneration => 'Undo gen';

  @override
  String get explore_undoGenerationTip =>
      'Remove this empty generation and return to the previous one';

  @override
  String get explore_retainParentTip =>
      'Check to carry this parent along into the next generation';

  @override
  String get explore_addParentInline => 'Add custom parent';

  @override
  String get explore_genesTitle => 'Genes';

  @override
  String get explore_genesHint => 'Click to pin / exclude';

  @override
  String explore_geneNormalTip(Object count, Object total) {
    return 'In $count/$total parents · Click to pin (always keep)';
  }

  @override
  String get explore_genePinnedTip =>
      'Pinned: always kept in next children · Click to exclude instead';

  @override
  String get explore_geneExcludedTip =>
      'Excluded: dropped from children and pool · Click to restore';

  @override
  String get explore_pickNextGen => 'Pick for next gen';

  @override
  String get explore_pickedNextGen => 'Picked for next gen';

  @override
  String get explore_enableTarget => 'Enable genetic target';

  @override
  String get explore_disableTarget => 'Disable genetic target';

  @override
  String explore_enableTargetQuick(Object name) {
    return 'Enable $name';
  }

  @override
  String get explore_removedAtoms => 'Removed';

  @override
  String get promptBlockLibrary_title => 'Prompt Blocks';

  @override
  String explore_supplementChildren(int count) {
    return 'Generate $count more';
  }

  @override
  String explore_promoteToCurrent(int gen) {
    return 'Add to G$gen parents';
  }

  @override
  String explore_pickedWithHistory(int total, int history) {
    return '$total picked ($history earlier)';
  }

  @override
  String explore_genCrossAdded(int count) {
    return '$count from earlier gens';
  }

  @override
  String explore_genParentsKids(int parents, int children) {
    return '$parents parents → $children offspring';
  }
}
