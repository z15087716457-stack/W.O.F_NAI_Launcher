import '../../data/models/image/image_params.dart';
import '../constants/api_constants.dart';
import '../krita/bridge_draft_guard.dart';
import '../utils/nai_resolution_adapter.dart';
import 'agent_tool.dart';

/// Validate edited fields and their dependencies so that an unrelated
/// legacy value cannot prevent the user from repairing a draft.
void validateAgentPatch(
  Map<String, dynamic> changes, {
  Map<String, dynamic> current = const {},
}) {
  Never reject(String field, String message) =>
      throw NaiAgentToolError('invalid_patch', message, {'field': field});

  if (changes.containsKey('n_samples') && changes['n_samples'] != 1) {
    reject(
      'n_samples',
      'n_samples is fixed at 1. Use generation_prepare(images_per_request: N) for multiple images in one request.',
    );
  }
  try {
    validateBridgePatch(changes);
  } on FormatException catch (error) {
    throw NaiAgentToolError('invalid_patch', error.message);
  }
  final model = changes['model'] ?? current['model'];
  if (changes.containsKey('model') && !ImageModels.allModels.contains(model)) {
    reject('model', 'Use a supported Studio model ID.');
  }
  if (changes['sampler'] case final String sampler) {
    final supported = model is String
        ? Samplers.samplersForModel(
            ImageModels.baseModelForTurboModel(model) ?? model,
          )
        : Samplers.allSamplers;
    if (!supported.contains(sampler)) {
      reject('sampler', 'Unsupported sampler for this model.');
    }
  }
  if (changes['noise_schedule'] case final String schedule
      when !NoiseSchedules.all.contains(schedule)) {
    reject('noise_schedule', 'Unsupported noise schedule.');
  }
  if (changes['steps'] case final num n when n > 50) {
    reject('steps', 'Use 1 to 50 steps.');
  }
  if (changes['seed'] case final num n when n < -1 || n > 4294967295) {
    reject('seed', 'Use -1 for random or a seed from 0 to 4294967295.');
  }
  if (changes['cfg_scale'] case final num n when n < 0 || n > 10) {
    reject('cfg_scale', 'Use a CFG scale from 0 to 10.');
  }
  if (changes['cfg_rescale'] case final num n when n < 0 || n > 1) {
    reject('cfg_rescale', 'Use a CFG rescale from 0 to 1.');
  }
  if (changes['uc_preset'] case final num n
      when !UcPresetType.values.map(UcPresets.toApiValue).contains(n)) {
    reject('uc_preset', 'Unsupported UC preset.');
  }
  if (changes.containsKey('width') || changes.containsKey('height')) {
    final width = (changes['width'] ?? current['width']) as num?;
    final height = (changes['height'] ?? current['height']) as num?;
    if (!NaiResolutionAdapter.isOfficialImportCompatible(
      width?.toInt() ?? 64,
      height?.toInt() ?? 64,
    )) {
      reject(
        changes.containsKey('width') ? 'width' : 'height',
        'Use multiples of 64 up to ${NaiResolutionAdapter.officialMaxPixels} pixels in total.',
      );
    }
  }
}

// The native writer accepts projections, not marker-bearing documents. It
// preserves an equivalent projection but rebuilds any changed lane as plain
// text, even when the caller retained marker characters. Reject such writes
// before backup rather than silently discarding instance metadata.
void validatePillPatch(
  BridgeDraftSnapshot draft,
  Map<String, dynamic> changes,
) {
  void lane(Object? raw, Object? value, Object? projection, String scope) {
    if (raw is Map &&
        ((raw['instances'] is Map && (raw['instances'] as Map).isNotEmpty) ||
            (raw['sections'] is List &&
                (raw['sections'] as List).isNotEmpty)) &&
        value != projection) {
      throw NaiAgentToolError(
        'pill_conflict',
        'This change would discard instances or sections in $scope; use block_manage',
      );
    }
  }

  for (final key in ['prompt', 'negative_prompt']) {
    if (changes.containsKey(key)) {
      lane(draft.documents[key], changes[key], draft.fields[key], key);
    }
  }
  if (!changes.containsKey('characters') &&
      changes['clear_characters'] != true) {
    return;
  }
  final characters = draft.documents['characters'];
  if (characters is! Map || characters['lanes'] is! Map) return;
  final old = draft.fields['characters'] as List? ?? [];
  final next = changes.containsKey('characters')
      ? changes['characters'] as List
      : const [];
  for (var index = 0; index < old.length; index++) {
    final previous = old[index] as Map;
    final id = previous['id'];
    // The native writer creates a new identity when no ID is supplied.
    Map? replacement;
    for (var i = 0; i < next.length; i++) {
      final candidate = next[i] as Map;
      if (candidate['id'] == id) {
        replacement = candidate;
        break;
      }
    }
    final documents = (characters['lanes'] as Map)[id];
    if (documents is! Map) continue;
    lane(
      documents['positive'],
      replacement?['prompt'],
      previous['prompt'],
      'char:$id:pos',
    );
    lane(
      documents['negative'],
      replacement == null ? null : replacement['uc'] ?? '',
      previous['uc'] ?? '',
      'char:$id:neg',
    );
  }
}

/// The request uses the effective crop. Max Enhance accepts source dimensions
/// for server-side scaling, including sources that are off the regular grid.
void validateAgentRequest(ImageParams params) {
  final size = params.effectiveInpaintRequestSize;
  validateAgentPatch({
    'model': ImageModels.resolveBaseModel(params.model),
    if (!params.usesMaxEnhance) ...{'width': size.width, 'height': size.height},
    'steps': params.effectiveSteps,
    'cfg_scale': params.scale,
    'cfg_rescale': params.effectiveCfgRescale,
    'sampler': params.effectiveSampler,
    'noise_schedule': params.noiseSchedule,
    'uc_preset': params.ucPreset,
    'seed': params.seed,
  });
}
