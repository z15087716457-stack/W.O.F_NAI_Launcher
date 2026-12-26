import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;

import '../../core/constants/api_constants.dart';
import '../../core/constants/model_spec.dart';
import '../../core/services/anlas_calculator.dart';
import '../../core/enums/precise_ref_type.dart';
import '../../core/utils/novelai_vibe_codec.dart';
import '../../data/models/precise_ref/precise_ref_library_entry.dart';
import '../../data/models/vibe/vibe_library_category.dart';
import '../../data/models/vibe/vibe_library_entry.dart';
import '../../data/models/vibe/vibe_reference.dart';
import '../../data/services/vibe_file_storage_service.dart';
import '../ui/refs/refs_contract.dart';

String refsBytesFingerprint(Uint8List bytes) =>
    sha256.convert(bytes).toString();

VibeReference safeVibeReferenceFromEntry(VibeLibraryEntry entry) {
  final safeIndex =
      VibeSourceType.values.elementAtOrNull(entry.sourceTypeIndex)?.index ??
      VibeSourceType.rawImage.index;
  final normalized = safeIndex == entry.sourceTypeIndex
      ? entry
      : entry.copyWith(sourceTypeIndex: safeIndex);
  return normalized.toVibeReference();
}

String refsVibeFingerprint(VibeReference vibe) => vibe.canReencodeFromRawSource
    ? 'raw:${refsBytesFingerprint(vibe.rawImageData!)}'
    : 'encoded:${sha256.convert(utf8.encode(vibe.vibeEncoding))}';

class RefsVibeStatus {
  const RefsVibeStatus({
    required this.hasRaw,
    required this.encodings,
    required this.fingerprints,
    this.previews = const [],
  });
  final List<Uint8List> previews;
  final bool hasRaw;
  final List<({bool encoded, bool hasRaw, String? model, Set<String> models})>
  encodings;
  final Set<String> fingerprints;

  factory RefsVibeStatus.fromEntry(VibeLibraryEntry entry) {
    final filePath = entry.filePath;
    final fileEncodings = filePath != null && filePath.isNotEmpty
        ? VibeFileStorageService.readFileEncodingsSync(filePath)
        : const <Map<String, dynamic>?>[];
    return RefsVibeStatus.fromVibes(
      entry.isBundle
          ? refsBundleVibes(entry)
          : [safeVibeReferenceFromEntry(entry)],
      preservedEncodings: fileEncodings,
    );
  }

  factory RefsVibeStatus.fromVibes(
    List<VibeReference> vibes, {
    List<Map<String, dynamic>?>? preservedEncodings,
  }) {
    final encodings =
        <({bool encoded, bool hasRaw, String? model, Set<String> models})>[];
    for (var i = 0; i < vibes.length; i++) {
      final v = vibes[i];
      final preserved =
          preservedEncodings != null && i < preservedEncodings.length
          ? preservedEncodings[i]
          : null;
      final models = <String>{
        ...NovelAiVibeCodec.extractEncodedModels(preserved),
        if (v.hasVibeEncoding && v.encodingModel != null)
          NovelAiVibeCodec.normalizeModelOrNull(v.encodingModel) ??
              v.encodingModel!,
      };
      encodings.add((
        encoded: v.hasVibeEncoding || models.isNotEmpty,
        hasRaw: v.canReencodeFromRawSource,
        model: v.encodingModel,
        models: models,
      ));
    }
    return RefsVibeStatus(
      hasRaw: vibes.any((v) => v.canReencodeFromRawSource),
      previews: vibes
          .take(3)
          .map((v) => v.thumbnail)
          .whereType<Uint8List>()
          .where((bytes) => bytes.length <= 256 * 1024)
          .toList(),
      encodings: encodings,
      fingerprints: {
        for (final v in vibes)
          if (v.hasVibeEncoding || v.canReencodeFromRawSource)
            refsVibeFingerprint(v),
        if (preservedEncodings != null)
          for (final map in preservedEncodings)
            for (final encoding in NovelAiVibeCodec.allEncodings(map))
              'encoded:${sha256.convert(utf8.encode(encoding))}',
      },
    );
  }

  RefsEncoding encoding(String model) {
    if (!ModelSpecs.of(model).vibetransfer) return RefsEncoding.ready;
    if (encodings.isEmpty) return RefsEncoding.unusable;
    final normalizedModel =
        NovelAiVibeCodec.normalizeModelOrNull(model) ?? model;
    final states = [
      for (final e in encodings)
        !e.encoded
            ? (e.hasRaw ? RefsEncoding.encodeOnUse : RefsEncoding.unusable)
            : e.models.contains(normalizedModel) || e.model == model
            ? RefsEncoding.ready
            : e.models.isEmpty && e.model == null
            ? RefsEncoding.unknown
            : e.hasRaw
            ? RefsEncoding.reencode
            : RefsEncoding.unusable,
    ];
    for (final state in [
      RefsEncoding.unusable,
      RefsEncoding.reencode,
      RefsEncoding.encodeOnUse,
      RefsEncoding.unknown,
    ]) {
      if (states.contains(state)) return state;
    }
    return RefsEncoding.ready;
  }

  String? get encodedFor {
    final shortNames = <String>{
      for (final e in encodings)
        if (e.models.isNotEmpty)
          for (final model in e.models) refsShortModel(model)
        else if (e.model != null)
          refsShortModel(e.model!),
    }.toList()..sort();
    return shortNames.isEmpty ? null : shortNames.join(' / ');
  }
}

String refsShortModel(String model) => ImageModels.isV45Model(model)
    ? 'V4.5'
    : switch (ModelSpecs.of(model).family) {
        ModelFamily.v5 => 'V5',
        ModelFamily.v4 => 'V4',
        _ => 'V3',
      };

RefsCosts refsCosts() => RefsCosts(
  maxVibes: AnlasCalculator.maximumVibeReferences,
  freeVibes: AnlasCalculator.freeVibeReferences,
  extraPerVibe: AnlasCalculator.extraVibeCost,
  encode: AnlasCalculator.vibeEncodingCost,
  precise: AnlasCalculator.preciseReferenceCost,
);

RefsModel refsModel(String model) {
  final spec = ModelSpecs.of(model);
  return RefsModel(
    name: ImageModels.modelDisplayNames[model] ?? model,
    shortName: refsShortModel(model),
    vibeUsable: spec.vibetransfer,
    preciseUsable: spec.characterReferences,
    switchTarget: !spec.vibetransfer || !spec.characterReferences
        ? ImageModels.modelDisplayNames[ImageModels.animeDiffusionV45Full]
        : null,
  );
}

RefsPreciseType refsPreciseType(PreciseRefType value) => switch (value) {
  PreciseRefType.character => RefsPreciseType.character,
  PreciseRefType.style => RefsPreciseType.style,
  PreciseRefType.characterAndStyle => RefsPreciseType.both,
  PreciseRefType.outfit => RefsPreciseType.outfit,
};

PreciseRefType preciseRefType(RefsPreciseType value) => switch (value) {
  RefsPreciseType.character => PreciseRefType.character,
  RefsPreciseType.style => PreciseRefType.style,
  RefsPreciseType.both => PreciseRefType.characterAndStyle,
  RefsPreciseType.outfit => PreciseRefType.outfit,
};

RefsEntry mapVibeEntry(
  VibeLibraryEntry entry, {
  required String model,
  RefsVibeStatus? status,
  ImageProvider? thumb,
  bool inGeneration = false,
}) => RefsEntry(
  key: entry.id,
  name: entry.displayName,
  thumb: thumb,
  favorite: entry.isFavorite,
  inGeneration: inGeneration,
  strength: entry.strength,
  infoExtracted: entry.infoExtracted,
  source:
      RefsVibeSource.values.elementAtOrNull(entry.sourceTypeIndex) ??
      RefsVibeSource.rawImage,
  encoding: status?.encoding(model) ?? RefsEncoding.unknown,
  encodedFor: status?.encodedFor,
  hasRaw: status?.hasRaw,
  bundleCount: entry.bundledVibeCount,
  bundleThumbs: [
    for (final bytes in status?.previews.skip(1) ?? <Uint8List>[])
      ResizeImage(MemoryImage(bytes), width: 240),
  ],
  categoryId: entry.categoryId,
  tags: entry.tags,
  usedCount: entry.usedCount,
  lastUsed: entry.lastUsedAt,
  createdAt: entry.createdAt,
  fileName: entry.filePath == null ? null : p.basename(entry.filePath!),
);

RefsEntry mapPreciseEntry(
  PreciseRefLibraryEntry entry, {
  ImageProvider? thumb,
  bool inGeneration = false,
  Size? imageSize,
}) => RefsEntry(
  key: entry.id,
  name: entry.name,
  thumb: thumb,
  favorite: entry.isFavorite,
  inGeneration: inGeneration,
  strength: entry.strength,
  fidelity: entry.fidelity,
  type: refsPreciseType(entry.type),
  preferSameOutfit: entry.preferSameOutfit,
  hasRaw: true,
  usedCount: entry.usedCount,
  lastUsed: entry.lastUsedAt,
  createdAt: entry.createdAt,
  fileName: p.basename(entry.imagePath),
  imageSize: imageSize,
  imageFormat: p.extension(entry.imagePath).replaceFirst('.', '').toUpperCase(),
);

List<RefsEntry> filterRefsEntries(List<RefsEntry> entries, RefsFilter filter) {
  final query = filter.query.trim().toLowerCase();
  final result = entries.where((e) {
    if (query.isNotEmpty &&
        !e.name.toLowerCase().contains(query) &&
        !e.tags.any((tag) => tag.toLowerCase().contains(query))) {
      return false;
    }
    if (filter.categoryId != null &&
        (e.categoryId ?? '') != filter.categoryId) {
      return false;
    }
    if (filter.source != null && e.source != filter.source) return false;
    if (filter.type != null && e.type != filter.type) return false;
    final view = switch (filter.view) {
      RefsView.all => true,
      RefsView.favorites => e.favorite,
      RefsView.recent => e.lastUsed != null,
      RefsView.inGeneration => e.inGeneration,
    };
    final quick = switch (filter.quick) {
      RefsQuick.all => true,
      RefsQuick.favorites => e.favorite,
      RefsQuick.hasRaw => e.hasRaw == true,
      RefsQuick.needsEncoding =>
        e.encoding == RefsEncoding.encodeOnUse ||
            e.encoding == RefsEncoding.reencode,
      RefsQuick.bundles => e.isBundle,
      RefsQuick.unused => e.usedCount == 0,
    };
    return view && quick;
  }).toList();
  result.sort((a, b) {
    if (filter.sort == RefsSort.lastUsed) {
      if (a.lastUsed == null && b.lastUsed != null) return 1;
      if (b.lastUsed == null && a.lastUsed != null) return -1;
    }
    final order = switch (filter.sort) {
      RefsSort.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      RefsSort.usedCount => a.usedCount.compareTo(b.usedCount),
      RefsSort.createdAt => (a.createdAt ?? DateTime(0)).compareTo(
        b.createdAt ?? DateTime(0),
      ),
      RefsSort.lastUsed => (a.lastUsed ?? DateTime(0)).compareTo(
        b.lastUsed ?? DateTime(0),
      ),
    };
    return order == 0
        ? a.key.compareTo(b.key)
        : filter.descending
        ? -order
        : order;
  });
  return result;
}

RefsCounts refsCounts(List<RefsEntry> entries) => RefsCounts(
  all: entries.length,
  favorites: entries.where((e) => e.favorite).length,
  inGeneration: entries.where((e) => e.inGeneration).length,
  uncategorized: entries.where((e) => e.categoryId == null).length,
  needsEncoding: entries
      .where(
        (e) =>
            e.encoding == RefsEncoding.encodeOnUse ||
            e.encoding == RefsEncoding.reencode,
      )
      .length,
  sources: {
    for (final source in RefsVibeSource.values)
      source: entries.where((e) => e.source == source).length,
  },
  types: {
    for (final type in RefsPreciseType.values)
      type: entries.where((e) => e.type == type).length,
  },
);

List<RefsCategory> refsCategories(
  List<VibeLibraryCategory> categories,
  List<RefsEntry> entries,
) {
  final result = <RefsCategory>[];
  final seen = <String>{};
  void visit(VibeLibraryCategory category) {
    if (!seen.add(category.id)) return;
    result.add(
      RefsCategory(
        id: category.id,
        name: category.name,
        parentId: category.parentId,
        count: entries.where((e) => e.categoryId == category.id).length,
      ),
    );
    final children = categories.where((c) => c.parentId == category.id).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    for (final child in children) {
      visit(child);
    }
  }

  final roots = categories.where((c) => c.parentId == null).toList()
    ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  for (final root in roots) {
    visit(root);
  }
  for (final category in categories) {
    visit(category);
  }
  return result;
}

List<VibeReference> refsBundleVibes(VibeLibraryEntry entry) => [
  for (var i = 0; i < entry.bundledVibeCount; i++)
    VibeReference(
      displayName: entry.bundledVibeNames![i],
      vibeEncoding: i < (entry.bundledVibeEncodings?.length ?? 0)
          ? entry.bundledVibeEncodings![i]
          : '',
      thumbnail: i < (entry.bundledVibePreviews?.length ?? 0)
          ? entry.bundledVibePreviews![i]
          : null,
      strength: i < (entry.bundledVibeStrengths?.length ?? 0)
          ? entry.bundledVibeStrengths![i]
          : entry.strength,
      infoExtracted: i < (entry.bundledVibeInfoExtracted?.length ?? 0)
          ? entry.bundledVibeInfoExtracted![i]
          : entry.infoExtracted,
      encodingModel: i < (entry.bundledVibeEncodingModels?.length ?? 0)
          ? entry.bundledVibeEncodingModels![i]
          : entry.encodingModel,
      sourceType: VibeSourceType.naiv4vibebundle,
      bundleSource: entry.displayName,
    ),
];

VibeReference refsVibeOverride(VibeReference vibe, RefsSendOverride? value) {
  if (value == null) return vibe;
  final info = VibeReference.sanitizeInfoExtracted(value.infoExtracted);
  final invalidate =
      info != vibe.infoExtracted && vibe.canReencodeFromRawSource;
  return vibe.copyWith(
    strength: VibeReference.sanitizeStrength(value.strength),
    infoExtracted: info,
    vibeEncoding: invalidate ? '' : vibe.vibeEncoding,
    encodingModel: invalidate ? null : vibe.encodingModel,
  );
}
