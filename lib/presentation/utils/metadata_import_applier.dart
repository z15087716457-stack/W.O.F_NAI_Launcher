import 'dart:convert';

import '../../core/constants/api_constants.dart';
import '../../core/constants/model_spec.dart';
import '../../core/enums/quality_tag_preset.dart';
import '../../data/models/gallery/nai_image_metadata.dart';
import '../../data/models/metadata/metadata_import_options.dart';

class MetadataImportTarget {
  const MetadataImportTarget({
    required this.updatePrompt,
    required this.updateNegativePrompt,
    required this.updateSeed,
    required this.updateSteps,
    required this.updateScale,
    required this.updateSize,
    required this.updateSampler,
    required this.updateModel,
    required this.updateSmea,
    required this.updateSmeaDyn,
    required this.updateVarietyPlus,
    required this.updateNoiseSchedule,
    required this.updateCfgRescale,
    required this.updateQualityToggle,
    required this.updateUcPreset,
  });

  final void Function(String value) updatePrompt;
  final void Function(String value) updateNegativePrompt;
  final void Function(int value) updateSeed;
  final void Function(int value) updateSteps;
  final void Function(double value) updateScale;
  final void Function(int width, int height) updateSize;
  final void Function(String value) updateSampler;
  final void Function(String value) updateModel;
  final void Function(bool value) updateSmea;
  final void Function(bool value) updateSmeaDyn;
  final void Function(bool value) updateVarietyPlus;
  final void Function(String value) updateNoiseSchedule;
  final void Function(double value) updateCfgRescale;
  final void Function(bool value) updateQualityToggle;
  final void Function(int value) updateUcPreset;
}

class MetadataImportApplier {
  MetadataImportApplier._();

  static Map<String, dynamic>? _extractCommentMap(NaiImageMetadata metadata) {
    final raw = metadata.rawJson;
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final nested =
          decoded['Comment'] ?? decoded['comment'] ?? decoded['params'];
      if (nested is String && nested.isNotEmpty) {
        final comment = jsonDecode(nested);
        if (comment is Map) return Map<String, dynamic>.from(comment);
      } else if (nested is Map) {
        return Map<String, dynamic>.from(nested);
      }
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      return null;
    }
  }

  /// Reads explicit Furry mode markers from raw metadata; missing defaults to false.
  static bool recordedFurryMode(NaiImageMetadata metadata) {
    final comment = _extractCommentMap(metadata);
    if (comment == null) return false;
    final explicit = comment['furry_mode'] ?? comment['furryMode'];
    if (explicit is bool) return explicit;
    if (explicit is int) return explicit == 1;
    if (explicit is String) {
      final lower = explicit.toLowerCase();
      if (lower == 'true' || lower == '1') return true;
      if (lower == 'false' || lower == '0') return false;
    }
    final v4Prompt = comment['v4_prompt'];
    if (v4Prompt is Map) {
      final caption = v4Prompt['caption'];
      if (caption is Map) {
        final base = caption['base_caption'];
        if (base is String &&
            base.trimLeft().toLowerCase().startsWith('fur dataset,')) {
          return true;
        }
      }
    }
    return false;
  }

  /// Reads explicit V5 transparent background hint; missing defaults to false.
  static bool recordedTransparentBackground(NaiImageMetadata metadata) {
    final comment = _extractCommentMap(metadata);
    if (comment == null) return false;
    final raw = comment['tag_hint_transparent_background'];
    if (raw is bool) return raw;
    if (raw is int) return raw == 1;
    if (raw is String) {
      final lower = raw.toLowerCase();
      if (lower == 'true' || lower == '1') return true;
      if (lower == 'false' || lower == '0') return false;
    }
    return false;
  }

  static bool recordedUpscaledEnhance(NaiImageMetadata metadata) {
    final comment = _extractCommentMap(metadata);
    if (comment == null) return false;
    final raw = comment['upscaled_enhance'];
    if (raw is bool) return raw;
    if (raw is int) return raw == 1;
    if (raw is String) {
      final lower = raw.toLowerCase();
      return lower == 'true' || lower == '1';
    }
    return false;
  }

  /// Model default noise schedule when metadata omits `noise_schedule`.
  static String defaultNoiseScheduleForModel(String model) =>
      ModelSpecs.of(model).isV4OrLater ? 'karras' : 'native';

  /// Only recorded fields can restore a preset. Matching words in the prompt
  /// are not evidence that the user selected one in the source application.
  static QualityTagPreset? recordedQualityPreset(NaiImageMetadata metadata) {
    if (metadata.qualityTagHint != null) {
      return QualityTagPreset.fromTagHintValue(metadata.qualityTagHint);
    }
    final toggle = metadata.qualityToggle;
    return toggle == null
        ? null
        : toggle
        ? QualityTagPreset.standard
        : QualityTagPreset.none;
  }

  static UcPresetType? recordedUcPreset(NaiImageMetadata metadata) {
    if (metadata.ucPresetTagHint != null) {
      return _supportedUcPreset(metadata, switch (metadata.ucPresetTagHint) {
        0 => UcPresetType.none,
        2 => UcPresetType.heavy,
        3 => UcPresetType.light,
        4 => UcPresetType.humanFocus,
        5 => UcPresetType.furryFocus,
        _ => null,
      });
    }
    final rawPreset = metadata.ucPreset;
    if (rawPreset == null) return null;
    final model = resolveImportableModel(metadata);
    if (model == ImageModels.furryDiffusion) {
      return _supportedUcPreset(metadata, switch (rawPreset) {
        UCPresets.lowQuality ||
        UcPresets.lowQualityApiValue => UcPresetType.lowQuality,
        UCPresets.badAnatomy ||
        UcPresets.badAnatomyApiValue => UcPresetType.badAnatomy,
        UcPresets.noneApiValue => UcPresetType.none,
        _ => null,
      });
    }
    return _supportedUcPreset(metadata, switch (rawPreset) {
      UcPresets.heavyApiValue => UcPresetType.heavy,
      UcPresets.lightApiValue => UcPresetType.light,
      UcPresets.humanFocusApiValue => UcPresetType.humanFocus,
      UcPresets.noneApiValue => UcPresetType.none,
      UCPresets.furryFocus => UcPresetType.furryFocus,
      _ => null,
    });
  }

  static UcPresetType? _supportedUcPreset(
    NaiImageMetadata metadata,
    UcPresetType? preset,
  ) {
    if (preset == null) return null;
    final model = resolveImportableModel(metadata);
    return model == null
        ? preset
        : UcPresets.effectiveTypeForModel(model, preset);
  }

  /// When a recorded preset is restored, move its generated suffix out of
  /// the editor so the request builder adds it exactly once. Without a
  /// recorded preset, the complete prompt is left untouched.
  static String resolveImportedPrompt(
    NaiImageMetadata metadata, {
    required bool importQualityPreset,
    required String currentModel,
  }) {
    var prompt = metadata.prompt;
    if (recordedFurryMode(metadata) &&
        prompt.trimLeft().toLowerCase().startsWith('fur dataset,')) {
      final trimmedLeft = prompt.trimLeft();
      prompt = trimmedLeft.substring('fur dataset,'.length).trimLeft();
    }
    final preset = recordedQualityPreset(metadata);
    if (!importQualityPreset ||
        preset == null ||
        preset == QualityTagPreset.none) {
      return prompt;
    }
    final model = resolveImportableModel(metadata) ?? currentModel;
    final suffix = QualityTags.getQualityTags(model, preset: preset);
    if (suffix == null || suffix.isEmpty) return prompt;

    final trimmed = prompt.trimRight();
    if (ImageModels.resolveBaseModel(model) == ImageModels.furryDiffusion) {
      if (trimmed == suffix) return '';
      final prefix = '$suffix, ';
      return trimmed.startsWith(prefix)
          ? trimmed.substring(prefix.length)
          : prompt;
    }
    if (trimmed == suffix) return '';
    if (!trimmed.endsWith(suffix)) return prompt;
    final beforeSuffix = trimmed.substring(0, trimmed.length - suffix.length);
    final beforeSeparator = beforeSuffix.trimRight();
    if (!beforeSeparator.endsWith(',')) return prompt;
    return beforeSeparator.substring(0, beforeSeparator.length - 1).trimRight();
  }

  static int applyPromptAndGenerationParams({
    required NaiImageMetadata metadata,
    required MetadataImportOptions options,
    required String currentModel,
    required MetadataImportTarget target,
  }) {
    var count = 0;

    if (options.importPrompt && metadata.prompt.isNotEmpty) {
      target.updatePrompt(metadata.prompt);
      count++;
    }

    if (options.importNegativePrompt &&
        (metadata.negativePrompt.isNotEmpty ||
            (options.importUcPreset && metadata.ucPreset != null))) {
      target.updateNegativePrompt(
        resolveImportedNegativePrompt(
          metadata,
          importUcPreset: options.importUcPreset,
          currentModel: currentModel,
        ),
      );
      count++;
    }

    count += _applyValue<int>(
      options.importSeed,
      metadata.seed,
      target.updateSeed,
    );
    count += _applyValue<int>(
      options.importSteps,
      metadata.steps,
      target.updateSteps,
    );
    count += _applyValue<double>(
      options.importScale,
      metadata.scale,
      target.updateScale,
    );

    if (options.importSize &&
        metadata.width != null &&
        metadata.height != null) {
      target.updateSize(metadata.width!, metadata.height!);
      count++;
    }

    count += _applyValue<String>(
      options.importSampler,
      metadata.sampler,
      target.updateSampler,
    );
    count += _applyValue<String>(
      options.importModel,
      resolveImportableModel(metadata),
      target.updateModel,
    );
    count += _applyValue<bool>(
      options.importSmea,
      metadata.smea,
      target.updateSmea,
    );
    count += _applyValue<bool>(
      options.importSmeaDyn,
      metadata.smeaDyn,
      target.updateSmeaDyn,
    );
    count += _applyValue<bool>(
      options.importVarietyPlus,
      metadata.varietyPlus,
      target.updateVarietyPlus,
    );
    count += _applyValue<String>(
      options.importNoiseSchedule,
      metadata.noiseSchedule,
      target.updateNoiseSchedule,
    );
    count += _applyValue<double>(
      options.importCfgRescale,
      metadata.cfgRescale,
      target.updateCfgRescale,
    );
    count += _applyValue<bool>(
      options.importQualityToggle,
      metadata.qualityToggle,
      target.updateQualityToggle,
    );
    final recordedUc = recordedUcPreset(metadata);
    count += _applyValue<int>(
      options.importUcPreset,
      recordedUc == null ? null : UcPresets.toApiValue(recordedUc),
      target.updateUcPreset,
    );

    return count;
  }

  static String resolveImportedNegativePrompt(
    NaiImageMetadata metadata, {
    required bool importUcPreset,
    required String currentModel,
  }) {
    final baseNegative = metadata.displayNegativePrompt;
    final preset = recordedUcPreset(metadata);
    if (!importUcPreset || preset == null || preset == UcPresetType.none) {
      return baseNegative;
    }

    final model = resolveImportableModel(metadata) ?? currentModel;
    final stripped = UcPresets.stripPreset(baseNegative, model, preset);
    return stripped == baseNegative.trim() ? baseNegative : stripped;
  }

  static String? toImportableModelId(String? model) {
    if (model == null || model.isEmpty) return null;
    final base = ImageModels.resolveBaseModel(model);
    return ImageModels.allModels.contains(base) ? base : null;
  }

  static String? resolveImportableModel(NaiImageMetadata metadata) {
    return toImportableModelId(metadata.sourceModel) ??
        toImportableModelId(metadata.model);
  }

  static int _applyValue<T>(
    bool shouldImport,
    T? value,
    void Function(T value) update,
  ) {
    if (!shouldImport || value == null) {
      return 0;
    }
    update(value);
    return 1;
  }
}
