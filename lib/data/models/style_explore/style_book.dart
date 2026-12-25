import 'dart:math';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/enums/quality_tag_preset.dart';
import '../../../core/style_explore/style_planner.dart';
import '../image/image_params.dart';

export '../../../core/style_explore/style_planner.dart';

const styleModels = {
  ImageModels.animeDiffusionV5Full: 'V5 Full',
  ImageModels.animeDiffusionV5Curated: 'V5 Curated',
  ImageModels.animeDiffusionV45Full: 'V4.5 Full',
  ImageModels.animeDiffusionV45Curated: 'V4.5 Curated',
  ImageModels.animeDiffusionV4Full: 'V4 Full',
  ImageModels.animeDiffusionV4Curated: 'V4 Curated',
  ImageModels.animeDiffusionV3: 'V3',
  ImageModels.furryDiffusionV3: 'Furry V3',
  ImageModels.furryDiffusion: 'Furry',
};

String styleModelName(String id) =>
    ImageModels.isTurboModel(id) ? 'V5 Turbo' : styleModels[id] ?? id;

class StyleScene {
  const StyleScene([
    this.params = const ImageParams(model: ImageModels.animeDiffusionV5Full),
    this.hidden = const {},
    this.names = const [],
    this.sourceEnabled = true,
  ]);
  final ImageParams params;
  final Set<int> hidden;
  final List<String> names;
  final bool sourceEnabled;
  String get summary =>
      '${styleModelName(params.model)} · ${params.width} × ${params.height}';

  StyleScene withParams(ImageParams value) =>
      StyleScene(value, hidden, names, sourceEnabled);

  String recipe(StyleSignal signal) => [
    signal.tokens(true),
    signal.tokens(false),
  ].where((s) => s.isNotEmpty).join(params.isV5Model ? '\n' : ', ');

  /// Project model capabilities at request time, keeping suspended prompts
  /// and references intact when switching models in the editor.
  ImageParams request([StyleSignal? signal]) {
    final p = params.withCompatiblePreciseReferenceModel;
    final spec = p.modelSpec;
    final prompt = [
      p.prompt.trim(),
      if (signal != null) recipe(signal),
    ].where((s) => s.isNotEmpty).join(p.isV5Model ? '\n' : ', ');
    final uc = UcPresets.effectiveTypeForModel(
      p.model,
      UcPresets.getPresetTypeFromInt(p.ucPreset, model: p.model),
    );
    final precise = p.effectivePreciseReferencesForRequest;
    final img = sourceEnabled && p.sourceImage != null;
    final samplers = Samplers.samplersForModel(p.model);
    final quality = p.effectiveQualityTagPreset;
    final chars = <CharacterPrompt>[];
    for (final (i, c) in p.characters.take(spec.maxCharacters).indexed) {
      if (hidden.contains(i) || c.prompt.trim().isEmpty) continue;
      final x = c.positionX ?? 0.5, y = c.positionY ?? 0.5;
      final free = spec.freeformCharacterPosition;
      final col = (x * 5).floor().clamp(0, 4),
          row = (y * 5).floor().clamp(0, 4);
      chars.add(
        c.copyWith(
          position: !p.useCoords || free
              ? null
              : '${String.fromCharCode(65 + col)}${row + 1}',
          positionX: !p.useCoords
              ? null
              : free
              ? x
              : (col + 0.5) / 5,
          positionY: !p.useCoords
              ? null
              : free
              ? y
              : (row + 0.5) / 5,
        ),
      );
    }
    return p
        .copyWith(
          prompt: prompt,
          nSamples: 1,
          characters: chars,
          useCoords: p.useCoords && chars.isNotEmpty,
          ucPreset: UcPresets.toApiValue(uc),
          qualityTagPreset: !p.isV5Model && quality == QualityTagPreset.light
              ? QualityTagPreset.standard
              : quality,
          sampler: samplers.contains(p.sampler) ? p.sampler : samplers.first,
          furryMode: spec.v4Prompts && p.furryMode,
          transparentBackground: spec.transparency && p.transparentBackground,
          varietyPlus: spec.varietyPlus && p.varietyPlus,
          smeaAuto: spec.autoSmea && p.smeaAuto,
          smea: spec.smea && p.smea,
          smeaDyn: spec.smeaDyn && p.smeaDyn,
          decrisp: p.isV3Model && p.decrisp,
          action: img
              ? ImageGenerationAction.img2img
              : ImageGenerationAction.generate,
          sourceImage: img ? p.sourceImage : null,
          preciseReferences: [
            for (final r in precise)
              r.copyWith(
                strength: r.strength.clamp(
                  0.0,
                  spec.characterReferenceStrengthMax,
                ),
              ),
          ],
          vibeReferencesV4: spec.vibetransfer && precise.isEmpty
              ? p.vibeReferencesV4
              : const [],
        )
        .constrainedForModel;
  }
}

enum StyleCover { first, custom, off }

/// Generated media is kept in memory for temporary libraries. The store
/// replaces the bytes with a portable, managed file after a successful write.
class StyleImage {
  StyleImage.memory(this.bytes) : id = const Uuid().v4();
  StyleImage.file(this.id, this.path);
  final String id;
  String? path;
  Uint8List? bytes;
}

class StyleFrame {
  StyleFrame(this.signal, this.scene, this.image, this.seed, this.prompt);
  final StyleSignal signal;
  final StyleScene scene;
  final StyleImage image;
  final int seed;
  final String prompt;
  bool get liked => signal.vote == StyleVote.like;
}

class StyleLibrary {
  StyleLibrary(this.name, {this.temporary = false, String? id, int? seed})
    : id = id ?? const Uuid().v4(),
      seed = seed ?? Random.secure().nextInt(1 << 32);
  final String id;
  String name;
  final int seed;
  final bool temporary;
  final blocks = <StyleBlock>[];

  /// Only results from the current launcher process appear on the stage.
  final history = <StyleFrame>[];
  // Earlier signals are replayed in display order. A retained frame shares
  // its signal with the log, so backfilled votes never add a second exposure.
  final pastSignals = <StyleSignal>[];
  final retained = <int, StyleFrame>{};
  List<StyleSignal> get learningHistory => [
    ...pastSignals,
    for (final frame in history) frame.signal,
  ];
  int get _exposures => pastSignals.length + history.length;
  int clock = 0;
  int? cursor;
  StyleMode mode = StyleMode.auto;
  bool favoritesOnly = false;
  String? firstId;
  StyleCover cover = StyleCover.first;
  StyleImage? background;
  double coverY = 0;
  StyleFrame? get current => history.lastOrNull;
  bool get ready => blocks.any((b) => b.artists && b.names.isNotEmpty);
  List<StyleFrame> get liked =>
      retained.values.followedBy(history).where((f) => f.liked).toList()
        ..sort((a, b) => b.signal.liked.compareTo(a.signal.liked));
  int size(bool artists) => blocks
      .where((b) => b.artists == artists)
      .expand((b) => b.names)
      .map(StyleBlock.key)
      .toSet()
      .length;
  String? get firstPreview =>
      blocks.where((b) => b.id == firstId).firstOrNull?.preview;
  int get randomState =>
      cursor ??
      StylePlanner.initialState((seed + _exposures * 1151) & 0xffffffff);

  void add(StyleBlock block) {
    if (block.names.isEmpty || blocks.any((b) => b.id == block.id)) return;
    if (blocks.isEmpty) firstId = block.id;
    blocks.add(block);
    cursor = null;
  }

  void remove(StyleBlock b) {
    blocks.remove(b);
    if (blocks.isEmpty || firstId == b.id) firstId = null;
    cursor = null;
  }

  void rate(StyleFrame frame, StyleVote vote) {
    if (!history.contains(frame) && !retained.containsValue(frame)) return;
    frame.signal.rate(vote, ++clock);
    if (frame != current) cursor = null;
  }

  void present(
    StyleProposal proposal,
    StyleScene scene,
    StyleImage image,
    int actualSeed,
    String prompt,
  ) {
    cursor = proposal.randomState;
    proposal.signal.shown = ++clock;
    history.add(StyleFrame(proposal.signal, scene, image, actualSeed, prompt));
  }
}

class StyleBook {
  StyleBook(this.libraries, this.active, {this.scene = const StyleScene()});
  factory StyleBook.empty(String name) {
    final library = StyleLibrary(name);
    return StyleBook([library], library);
  }
  final List<StyleLibrary> libraries;
  StyleLibrary active;
  StyleScene scene;
  void create(String name, {bool temporary = false, bool copy = false}) {
    final lib = StyleLibrary(name, temporary: temporary);
    if (copy) {
      for (final block in active.blocks) {
        lib.add(StyleBlock.fromJson(block.toJson()));
      }
    }
    libraries.add(lib);
    active = lib;
  }
}
