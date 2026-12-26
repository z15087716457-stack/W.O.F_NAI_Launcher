import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';

import '../../core/constants/api_constants.dart';
import '../../core/enums/quality_tag_preset.dart';
import '../../data/models/character/character_prompt.dart' as char;

import '../../data/models/gallery/nai_image_metadata.dart';
import '../../data/models/metadata/metadata_import_options.dart';
import '../../l10n/app_localizations.dart';
import '../providers/character_prompt_provider.dart';
import '../providers/image_generation_provider.dart';
import '../ui/kit/ui_studio_dialog.dart';
import 'metadata_import_applier.dart';
import 'prompt_preset_import_utils.dart';

class MetadataImportCoordinator {
  const MetadataImportCoordinator._();

  static Future<int> apply({
    required ProviderReader read,
    required NaiImageMetadata metadata,
    required MetadataImportOptions options,
    required AppLocalizations l10n,
  }) async {
    final characterPrompts = metadata.characterPrompts;

    if (options.importCharacterPrompts && characterPrompts.isNotEmpty) {
      read(characterPromptNotifierProvider.notifier).clearAllCharacters();
    }

    final currentModel = read(generationParamsNotifierProvider).model;
    var appliedCount = MetadataImportApplier.applyPromptAndGenerationParams(
      metadata: metadata,
      options: options,
      currentModel: currentModel,
      target: _buildTarget(read),
    );

    if (options.importCharacterPrompts && characterPrompts.isNotEmpty) {
      _applyCharacterPrompts(read, metadata);
      appliedCount++;
    }

    appliedCount += _applyReferenceParams(read, metadata, options);

    return appliedCount;
  }

  /// Apply a compact, website-style metadata selection.
  static Future<int> applyOfficialSelection({
    required ProviderReader read,
    required NaiImageMetadata metadata,
    required OfficialMetadataImportSelection selection,
  }) async {
    final notifier = read(generationParamsNotifierProvider.notifier);
    final currentModel = read(generationParamsNotifierProvider).model;
    final importGenerationParams = selection.importGenerationParams;
    final recordedQualityPreset = MetadataImportApplier.recordedQualityPreset(
      metadata,
    );
    final recordedUcPreset = MetadataImportApplier.recordedUcPreset(metadata);
    final importQualityPreset =
        importGenerationParams && recordedQualityPreset != null;
    final importUcPreset = importGenerationParams && recordedUcPreset != null;
    final generationOptions = MetadataImportOptions(
      importPrompt: false,
      importNegativePrompt: false,
      importQualityTags: false,
      importCharacterPrompts: false,
      importVibeReferences: false,
      importPreciseReferences: false,
      importSeed: selection.importSeed && metadata.seed != null,
      importSteps: importGenerationParams && metadata.steps != null,
      importScale: importGenerationParams && metadata.scale != null,
      importSize:
          importGenerationParams &&
          metadata.width != null &&
          metadata.height != null,
      importSampler: importGenerationParams && metadata.sampler != null,
      importModel:
          importGenerationParams &&
          MetadataImportApplier.resolveImportableModel(metadata) != null,
      importSmea: importGenerationParams && metadata.smea != null,
      importSmeaDyn: importGenerationParams && metadata.smeaDyn != null,
      importVarietyPlus: importGenerationParams && metadata.varietyPlus != null,
      importNoiseSchedule:
          importGenerationParams && metadata.noiseSchedule != null,
      importCfgRescale: importGenerationParams && metadata.cfgRescale != null,
      // Presets need the complete prompt/UC import decision below. Applying
      // their old scalar fields here would leave missing fields unchanged.
      importQualityToggle: false,
      importUcPreset: false,
    );

    var appliedCount = MetadataImportApplier.applyPromptAndGenerationParams(
      metadata: metadata,
      options: generationOptions,
      currentModel: currentModel,
      target: _buildTarget(read),
    );

    if (importGenerationParams) {
      final targetModel =
          MetadataImportApplier.resolveImportableModel(metadata) ??
          currentModel;
      notifier.updateModelMode(
        MetadataImportApplier.recordedFurryMode(metadata),
      );
      notifier.updateTransparentBackground(
        MetadataImportApplier.recordedTransparentBackground(metadata),
      );
      notifier.updateUpscaledEnhance(
        MetadataImportApplier.recordedUpscaledEnhance(metadata),
      );
      notifier.updateEnhanceWorkflow(false);
      notifier.updateDecrisp(false);
      if (metadata.smea == null) notifier.updateSmea(false);
      if (metadata.smeaDyn == null) notifier.updateSmeaDyn(false);
      if (metadata.varietyPlus == null) notifier.updateVarietyPlus(false);
      if (metadata.cfgRescale == null) notifier.updateCfgRescale(0.0);
      if (metadata.noiseSchedule == null) {
        notifier.updateNoiseSchedule(
          MetadataImportApplier.defaultNoiseScheduleForModel(targetModel),
        );
      }
    }

    // A missing preset field means no automatic preset on import. Keep the
    // effective text exactly as recorded, even if it resembles official tags.
    if (selection.importPrompt) {
      final importedPrompt = MetadataImportApplier.resolveImportedPrompt(
        metadata,
        importQualityPreset: importQualityPreset,
        currentModel: currentModel,
      );
      notifier.updatePrompt(importedPrompt);
      if (importedPrompt.isNotEmpty) appliedCount++;
    }
    if (selection.importNegativePrompt) {
      final importedNegativePrompt =
          MetadataImportApplier.resolveImportedNegativePrompt(
            metadata,
            importUcPreset: importUcPreset,
            currentModel: currentModel,
          );
      notifier.updateNegativePrompt(importedNegativePrompt);
      if (importedNegativePrompt.isNotEmpty) appliedCount++;
    }

    // Importing either the text or its settings replaces the corresponding
    // preset state. Unknown state is resolved to None, never to the user's
    // currently active preset, which could duplicate the imported text.
    if (selection.importPrompt || importGenerationParams) {
      notifier.updateQualityPreset(
        importQualityPreset ? recordedQualityPreset : QualityTagPreset.none,
      );
      if (importQualityPreset) appliedCount++;
    }
    if (selection.importNegativePrompt || importGenerationParams) {
      notifier.updateUcPreset(
        UcPresets.toApiValue(
          importUcPreset ? recordedUcPreset : UcPresetType.none,
        ),
      );
      if (importUcPreset) appliedCount++;
    }

    if (selection.importCharacters) {
      final importedCharacters = _buildCharacterPrompts(metadata);
      final characterNotifier = read(characterPromptNotifierProvider.notifier);
      if (selection.characterMode == OfficialCharacterImportMode.replace) {
        characterNotifier.replaceAll(importedCharacters);
        _applyImportedCharacterCoordinates(
          read,
          characterNotifier,
          metadata,
          importedCharacters,
        );
        appliedCount++;
      } else if (importedCharacters.isNotEmpty) {
        characterNotifier.appendAll(importedCharacters);
        appliedCount++;
      }
    }

    final vibeNotifier = notifier;
    if (selection.importVibeReferences) {
      vibeNotifier.setVibeReferences(metadata.vibeReferences);
      if (metadata.vibeReferences.isNotEmpty) appliedCount++;
    }

    if (selection.importPreciseReferences) {
      final preciseReferences = metadata.preciseReferences;
      vibeNotifier.clearPreciseReferences();
      for (final reference in preciseReferences) {
        vibeNotifier.addPreciseReference(
          reference.image,
          type: reference.type,
          strength: reference.strength,
          fidelity: reference.fidelity,
          preferSameOutfit: reference.preferSameOutfit,
        );
      }
      if (preciseReferences.isNotEmpty) appliedCount++;
    }

    return appliedCount;
  }

  /// Apply the complete metadata snapshot using website replacement semantics.
  static Future<int> applyOfficialFullReplacement({
    required ProviderReader read,
    required NaiImageMetadata metadata,
  }) {
    return applyOfficialSelection(
      read: read,
      metadata: metadata,
      selection: const OfficialMetadataImportSelection(
        importPrompt: true,
        importNegativePrompt: true,
        importGenerationParams: true,
        importSeed: true,
        importCharacters: true,
        characterMode: OfficialCharacterImportMode.replace,
        importVibeReferences: true,
        importPreciseReferences: true,
      ),
    );
  }

  static Future<void> showAppliedDialog({
    required BuildContext context,
    required NaiImageMetadata metadata,
    required MetadataImportOptions options,
    required AppLocalizations l10n,
    required String currentModel,
  }) {
    final items = _buildMetadataItems(metadata, options, l10n, currentModel);

    return showStudioDialog<void>(
      context: context,
      builder: (context) => StudioDialogFrame(
        width: 440,
        title: l10n.metadataImport_appliedTitle,
        subtitle: l10n.metadataImport_appliedDescription,
        icon: Icons.check_circle_outline_rounded,
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: items,
          ),
        ),
        actions: [
          StudioDialogBtn(
            label: l10n.common_confirm,
            tone: StudioDialogBtnTone.primary,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  static List<char.CharacterPrompt> _buildCharacterPrompts(
    NaiImageMetadata metadata,
  ) {
    final characters = <char.CharacterPrompt>[];
    final negativePrompts = metadata.characterNegativePrompts;
    final characterInfos = metadata.characterInfos;
    final characterCount =
        metadata.characterPrompts.length > characterInfos.length
        ? metadata.characterPrompts.length
        : characterInfos.length;

    for (var i = 0; i < characterCount; i++) {
      final info = i < characterInfos.length ? characterInfos[i] : null;
      final prompt = i < metadata.characterPrompts.length
          ? metadata.characterPrompts[i]
          : info?.prompt ?? '';
      final negativePrompt =
          info?.negativePrompt ??
          (i < negativePrompts.length ? negativePrompts[i] : '');
      final centerX = info?.centerX;
      final centerY = info?.centerY;
      final hasCenter =
          centerX != null &&
          centerY != null &&
          centerX.isFinite &&
          centerY.isFinite;

      characters.add(
        char.CharacterPrompt.create(
          gender: _inferGenderFromPrompt(prompt),
          prompt: prompt,
          negativePrompt: negativePrompt,
          positionMode: hasCenter
              ? char.CharacterPositionMode.custom
              : char.CharacterPositionMode.aiChoice,
          customPosition: hasCenter
              ? char.CharacterPosition(
                  mode: char.CharacterPositionMode.custom,
                  row: centerY.clamp(0.0, 1.0),
                  column: centerX.clamp(0.0, 1.0),
                )
              : null,
        ),
      );
    }

    return characters;
  }

  static void _applyCharacterPrompts(
    ProviderReader read,
    NaiImageMetadata metadata,
  ) {
    final notifier = read(characterPromptNotifierProvider.notifier);
    final characters = _buildCharacterPrompts(metadata);
    notifier.replaceAll(characters);
    _applyImportedCharacterCoordinates(read, notifier, metadata, characters);
  }

  static void _applyImportedCharacterCoordinates(
    ProviderReader read,
    CharacterPromptNotifier notifier,
    NaiImageMetadata metadata,
    List<char.CharacterPrompt> characters,
  ) {
    final hasImportedCenters = characters.any(
      (character) => character.customPosition != null,
    );
    final useCoords = metadata.characterUseCoords ?? hasImportedCenters;
    notifier.setGlobalAiChoice(!useCoords);
    read(generationParamsNotifierProvider.notifier).updateUseCoords(useCoords);
  }

  static char.CharacterGender _inferGenderFromPrompt(String prompt) {
    final lowerPrompt = prompt.toLowerCase();
    if (lowerPrompt.contains('1girl') ||
        lowerPrompt.contains('girl,') ||
        lowerPrompt.startsWith('girl')) {
      return char.CharacterGender.female;
    }
    if (lowerPrompt.contains('1boy') ||
        lowerPrompt.contains('boy,') ||
        lowerPrompt.startsWith('boy')) {
      return char.CharacterGender.male;
    }
    return char.CharacterGender.other;
  }

  static MetadataImportTarget _buildTarget(ProviderReader read) {
    final notifier = read(generationParamsNotifierProvider.notifier);
    return MetadataImportTarget(
      updatePrompt: notifier.updatePrompt,
      updateNegativePrompt: notifier.updateNegativePrompt,
      updateSeed: notifier.updateSeed,
      updateSteps: notifier.updateSteps,
      updateScale: notifier.updateScale,
      updateSize: notifier.updateSize,
      updateSampler: notifier.updateSampler,
      updateModel: notifier.updateModel,
      updateSmea: notifier.updateSmea,
      updateSmeaDyn: notifier.updateSmeaDyn,
      updateVarietyPlus: notifier.updateVarietyPlus,
      updateNoiseSchedule: notifier.updateNoiseSchedule,
      updateCfgRescale: notifier.updateCfgRescale,
      updateQualityToggle: (value) {
        notifier.updateQualityToggle(value);
        applyImportedQualityToggle(read, value);
      },
      updateUcPreset: (value) {
        notifier.updateUcPreset(value);
        applyImportedUcPreset(read, value);
      },
    );
  }

  static int _applyReferenceParams(
    ProviderReader read,
    NaiImageMetadata metadata,
    MetadataImportOptions options,
  ) {
    final notifier = read(generationParamsNotifierProvider.notifier);
    var count = 0;

    if (options.importVibeReferences && metadata.vibeReferences.isNotEmpty) {
      final selectedVibes = metadata.vibeReferences
          .asMap()
          .entries
          .where((entry) => options.selectedVibeIndices.contains(entry.key))
          .map((entry) => entry.value)
          .toList();
      if (selectedVibes.isNotEmpty) {
        notifier.clearVibeReferences();
        notifier.addVibeReferences(selectedVibes, recordUsage: false);
        count++;
      }
    }

    final preciseReferences = metadata.preciseReferences;
    if (options.importPreciseReferences && preciseReferences.isNotEmpty) {
      final selectedReferences = preciseReferences
          .asMap()
          .entries
          .where(
            (entry) =>
                options.selectedPreciseReferenceIndices.contains(entry.key),
          )
          .map((entry) => entry.value)
          .toList();
      if (selectedReferences.isNotEmpty) {
        notifier.clearPreciseReferences();
        for (final reference in selectedReferences) {
          notifier.addPreciseReference(
            reference.image,
            type: reference.type,
            strength: reference.strength,
            fidelity: reference.fidelity,
            preferSameOutfit: reference.preferSameOutfit,
          );
        }
        count++;
      }
    }

    return count;
  }

  static List<Widget> _buildMetadataItems(
    NaiImageMetadata metadata,
    MetadataImportOptions options,
    AppLocalizations l10n,
    String currentModel,
  ) {
    final items = <Widget>[];
    final negativePrompt = MetadataImportApplier.resolveImportedNegativePrompt(
      metadata,
      importUcPreset: options.importUcPreset,
      currentModel: currentModel,
    );
    final importableModel = MetadataImportApplier.resolveImportableModel(
      metadata,
    );

    final itemConfigs = <(bool, String, String?, int)>[
      (
        options.importPrompt && metadata.prompt.isNotEmpty,
        l10n.metadataImport_prompt,
        metadata.prompt,
        3,
      ),
      (
        options.importNegativePrompt && negativePrompt.isNotEmpty,
        l10n.metadataImport_negativePrompt,
        negativePrompt,
        2,
      ),
      (
        options.importCharacterPrompts && metadata.characterPrompts.isNotEmpty,
        l10n.metadataImport_characterPrompts,
        '${metadata.characterPrompts.length} '
            '${l10n.metadataImport_charactersCount}',
        1,
      ),
      (
        options.importVibeReferences && metadata.vibeReferences.isNotEmpty,
        l10n.vibe_title,
        l10n.metadataImport_countUnit(metadata.vibeReferences.length),
        1,
      ),
      (
        options.importPreciseReferences &&
            metadata.preciseReferences.isNotEmpty,
        l10n.preciseRef_title,
        l10n.metadataImport_countUnit(metadata.preciseReferences.length),
        1,
      ),
      (
        options.importSeed && metadata.seed != null,
        l10n.metadataImport_seed,
        metadata.seed?.toString(),
        1,
      ),
      (
        options.importSteps && metadata.steps != null,
        l10n.metadataImport_steps,
        metadata.steps?.toString(),
        1,
      ),
      (
        options.importScale && metadata.scale != null,
        l10n.metadataImport_scale,
        metadata.scale?.toString(),
        1,
      ),
      (
        options.importSize && metadata.width != null && metadata.height != null,
        l10n.metadataImport_size,
        '${metadata.width} x ${metadata.height}',
        1,
      ),
      (
        options.importSampler && metadata.sampler != null,
        l10n.metadataImport_sampler,
        metadata.displaySampler,
        1,
      ),
      (
        options.importModel && importableModel != null,
        l10n.metadataImport_model,
        importableModel,
        1,
      ),
      (
        options.importSmea && metadata.smea != null,
        l10n.metadataImport_smea,
        metadata.smea?.toString(),
        1,
      ),
      (
        options.importSmeaDyn && metadata.smeaDyn != null,
        l10n.metadataImport_smeaDyn,
        metadata.smeaDyn?.toString(),
        1,
      ),
      (
        options.importVarietyPlus && metadata.varietyPlus != null,
        'Variety+',
        metadata.varietyPlus?.toString(),
        1,
      ),
      (
        options.importNoiseSchedule && metadata.noiseSchedule != null,
        l10n.metadataImport_noiseSchedule,
        metadata.noiseSchedule?.toString(),
        1,
      ),
      (
        options.importCfgRescale && metadata.cfgRescale != null,
        l10n.metadataImport_cfgRescale,
        metadata.cfgRescale?.toString(),
        1,
      ),
      (
        options.importQualityToggle && metadata.qualityToggle != null,
        l10n.metadataImport_qualityToggle,
        metadata.qualityToggle?.toString(),
        1,
      ),
      (
        options.importUcPreset && metadata.ucPreset != null,
        l10n.metadataImport_ucPreset,
        metadata.ucPreset?.toString(),
        1,
      ),
    ];

    for (final (shouldShow, label, value, maxLines) in itemConfigs) {
      if (shouldShow && value != null) {
        items.add(_buildAppliedItem(label, value, maxLines: maxLines));
      }
    }

    return items;
  }

  static Widget _buildAppliedItem(
    String label,
    String value, {
    int maxLines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
            child: Text(
              '$label:',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: maxLines,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
