import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Keep unknown generation options. Sorting maps must never reorder prompts,
/// characters, coordinates or reference images.
Object? _canonical(Object? value) {
  if (value is Map<String, dynamic>) {
    return {
      for (final key in value.keys.toList()..sort())
        key: _canonical(value[key]),
    };
  }
  if (value is List) return value.map(_canonical).toList();
  return value;
}

bool _present(Object? v) =>
    v != null && v != false && v != '' && (v is! List || v.isNotEmpty);
final _encoded = RegExp(
  r'^(?:data:image/[a-zA-Z0-9.+-]+;base64,)?[A-Za-z0-9+/_=-]{32,}$',
);
bool _image(Object? v) => v is String && _encoded.hasMatch(v);
bool _images(Object? v) => v is List && v.isNotEmpty && v.every(_image);

/// Null means insufficient evidence, never a common bucket for unknown images.
String? galleryRecipeKey(Map<String, Object?> row) {
  final raw = row['raw_json'];
  if (row['has_metadata'] != 1 || raw is! String || raw.isEmpty) return null;
  try {
    final root = jsonDecode(raw);
    if (root is! Map<String, dynamic>) return null;
    final nested =
        root['Comment'] ??
        root['comment'] ??
        (root.containsKey('prompt') ? null : root['params']);
    final data = nested is String ? jsonDecode(nested) : nested ?? root;
    if (data is! Map<String, dynamic>) return null;
    final model = row['model'] ?? data['model'] ?? data['model_name'];
    if (model is! String ||
        model.trim().isEmpty ||
        model.toLowerCase() == 'unknown' ||
        data['prompt'] is! String ||
        (data['prompt'] as String).trim().isEmpty ||
        data['uc'] is! String ||
        data['sampler'] is! String ||
        !_present(data['sampler']) ||
        data['scale'] is! num ||
        [
          'width',
          'height',
          'steps',
        ].any((k) => data[k] is! int || (data[k] as int) <= 0)) {
      return null;
    }
    // Official PNGs mark masked edits as NativeInfillingRequest / infill,
    // and may only carry the strength/seed inside a nested img2img object.
    final request = '${data['request_type']} ${data['action']}'.toLowerCase();
    final masked =
        request.contains('inpaint') ||
        request.contains('infill') ||
        _present(data['mask']);
    final needsSource =
        masked ||
        row['is_img2img'] == 1 ||
        _present(data['image']) ||
        _present(data['img2img']) ||
        data['strength'] != null ||
        request.contains('img2img');
    if (needsSource && !_image(data['image'])) return null;
    if (masked && !_image(data['mask'])) return null;
    if ((row['has_vibe'] == 1 ||
            data.keys.any(
              (k) => k.startsWith('reference_') && _present(data[k]),
            )) &&
        !_images(data['reference_image_multiple']) &&
        !_image(data['reference_image'])) {
      return null;
    }
    if ((data['use_precise_ref'] == true ||
            data.keys.any(
              (k) => k.startsWith('director_reference_') && _present(data[k]),
            )) &&
        !_images(data['director_reference_images'])) {
      return null;
    }

    // Explicitly keep extra_noise_seed, which is an independently configured
    // input. Ignore per-output signatures and storage attributes only.
    final params = {...data}
      ..removeWhere(
        (key, _) => const {
          'seed',
          'signed_hash',
          'generation_time',
          'timestamp',
          'file_path',
          'file_name',
          'created_at',
          'modified_at',
        }.contains(key),
      );
    final recipe = {
      'parameters': params,
      'model': model,
      'source': row['source'] ?? root['Source'] ?? root['source'],
      for (final key in const [
        'prompt',
        'negative_prompt',
        'sampler',
        'steps',
        'cfg_scale',
        'width',
        'height',
        'smea',
        'smea_dyn',
        'noise_schedule',
        'cfg_rescale',
        'uc_preset',
        'quality_toggle',
        'is_img2img',
        'strength',
        'noise',
        'actual_width',
        'actual_height',
      ])
        if (row[key] != null) key: row[key],
    };
    return 'a:${sha256.convert(utf8.encode(jsonEncode(_canonical(recipe))))}';
  } on FormatException {
    return null;
  } on JsonUnsupportedObjectError {
    return null;
  }
}

List<String?> galleryRecipeBatch(List<Map<String, Object?>> rows) =>
    rows.map(galleryRecipeKey).toList();
