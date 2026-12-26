import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/api_constants.dart';
import '../../core/constants/model_spec.dart';
import '../../core/enums/precise_ref_type.dart';
import '../../core/utils/localization_extension.dart';
import '../../core/utils/nai_api_utils.dart';
import '../../core/utils/nai_resolution_adapter.dart';
import '../../core/utils/vibe_file_parser.dart';
import '../../data/models/image/image_params.dart';
import '../../data/models/vibe/vibe_reference.dart';
import '../providers/generation/image_workflow_controller.dart';
import '../providers/image_generation_provider.dart';
import '../../data/providers/auth_provider.dart';
import '../ui/gen/gen_contract.dart';
import 'generation_backend.dart';
import 'generation_reference_identity.dart';

class GenerationReferenceFile {
  const GenerationReferenceFile(
    this.name,
    this.bytes, {
    this.type = PreciseRefType.character,
    this.strength = 1,
    this.fidelity = 1,
    this.preferSameOutfit,
  });
  final String name;
  final Uint8List bytes;
  final PreciseRefType type;
  final double strength;
  final double fidelity;
  final bool? preferSameOutfit;
}

final generationReferenceDecoderProvider = Provider<GenerationReferenceDecoder>(
  (ref) => const GenerationReferenceDecoder(),
);
final generationReferenceImportsProvider = Provider<GenerationReferenceImports>(
  GenerationReferenceImports.new,
);

class GenerationReferenceDecoder {
  const GenerationReferenceDecoder();

  /// Production imports keep original image bytes in the draft and warm the
  /// per-model normalization cache so V4.5 (letterbox) and V5 (97-bucket crop)
  /// never pollute each other. Custom subclasses (e.g., tests) can override
  /// [precise] to inject explicit normalization.
  bool get usesCustomPreciseNormalization =>
      runtimeType != GenerationReferenceDecoder;

  Future<List<VibeReference>> vibes(
    GenerationReferenceFile file, {
    String? preferredModel,
  }) => VibeFileParser.parseFile(
    file.name,
    file.bytes,
    preferredModel: preferredModel,
  );

  Future<Uint8List> precise(GenerationReferenceFile file) =>
      NAIApiUtils.ensurePngFormatAsync(file.bytes);
  Future<NaiImportImageInfo?> source(
    GenerationReferenceFile file,
    ImageParams params,
  ) => NaiResolutionAdapter.describeImageForImportAsync(
    file.bytes,
    currentWidth: params.width,
    currentHeight: params.height,
    isStableDiffusionFamily: [
      ImageModels.animeCurated,
      ImageModels.animeFull,
      ImageModels.furry,
    ].contains(ImageModels.resolveBaseModel(params.model)),
  );
}

final generationVibeEncoderProvider =
    Provider<Future<String?> Function(VibeReference, String)>(
      (ref) =>
          (vibe, model) => ref
              .read(generationParamsNotifierProvider.notifier)
              .encodeVibeWithCache(
                vibe.rawImageData!,
                model: model,
                informationExtracted: vibe.infoExtracted,
                vibeName: vibe.displayName,
              ),
    );

class GenerationReferenceImports {
  GenerationReferenceImports(this.ref) {
    ref.onDispose(() => _disposed = true);
  }
  final Ref ref;
  bool _disposed = false;
  int _revision = 0;
  final _tickets = <GenDropTarget, int>{};
  GenerationBackend get _backend => ref.read(generationBackendProvider);
  GenerationParamsNotifier get _params =>
      ref.read(generationParamsNotifierProvider.notifier);
  Future<void> files(
    GenDropTarget target,
    Future<List<GenerationReferenceFile>> Function() load, {
    bool Function()? alive,
    bool Function()? replaceRequested,
    void Function()? onApplied,
  }) async {
    final params = ref.read(generationParamsNotifierProvider);
    final spec = ModelSpecs.of(params.model);
    if (target == GenDropTarget.vibe && !spec.vibetransfer ||
        target == GenDropTarget.precise && !spec.characterReferences) {
      return;
    }
    final ticket = ++_revision;
    _tickets[target] = ticket;
    final write = _backend.captureDraft(
      alive: () =>
          !_disposed && _tickets[target] == ticket && alive?.call() != false,
    );
    final selected = await load();
    if (selected.isEmpty || _disposed || alive?.call() == false) return;
    final decoder = ref.read(generationReferenceDecoderProvider);
    switch (target) {
      case GenDropTarget.vibe:
        final vibes = <VibeReference>[];
        for (final file in selected) {
          vibes.addAll(await decoder.vibes(file, preferredModel: params.model));
        }
        if (params.vibeReferencesV4.length + vibes.length > 16) {
          throw StateError(currentL10n.toast_styleReferenceLimit(16));
        }
        if (vibes.isEmpty) return;
        await write(() => _params.addVibeReferences(vibes));
      case GenDropTarget.precise:
        final replace = replaceRequested?.call() == true;
        final existing = replace ? 0 : params.preciseReferences.length;
        if (existing + selected.length > ModelSpec.maxPreciseReferences) {
          throw StateError(
            currentL10n.gen_preciseLimit(ModelSpec.maxPreciseReferences),
          );
        }
        await write(() {
          if (replace) {
            _params.clearPreciseReferences();
          }
          for (final file in selected) {
            unawaited(
              _params.addPreciseReferenceFromImage(
                file.bytes,
                type: file.type,
                strength: file.strength,
                fidelity: file.fidelity,
                preferSameOutfit: file.preferSameOutfit,
                normalize: decoder.usesCustomPreciseNormalization
                    ? (_) => decoder.precise(file)
                    : null,
              ),
            );
          }
          onApplied?.call();
        });
      case GenDropTarget.img2img:
        final file = selected.first;
        final info = await decoder.source(file, params);
        if (info == null) throw FormatException(currentL10n.vibeParseFailed);
        await write(() {
          final workflow = ref.read(imageWorkflowControllerProvider.notifier);
          workflow.closeTemporaryTool();
          workflow.enterBaseMode(clearMask: true);
          workflow.replaceSourceImage(
            file.bytes,
            sourceWidth: info.width,
            sourceHeight: info.height,
            autoAdapt: false,
          );
          workflow.setPanelExpanded(true);
          ref.read(generationImg2ImgEnabledProvider.notifier).set(true);
          onApplied?.call();
        });
    }
  }

  Future<void> vibes(
    Future<List<VibeReference>> Function() load, {
    bool replace = false,
    bool appendOnly = false,
    bool Function()? alive,
    bool Function()? replaceRequested,
    void Function()? onApplied,
  }) async {
    final params = ref.read(generationParamsNotifierProvider);
    if (!ModelSpecs.of(params.model).vibetransfer) return;
    final ticket = ++_revision;
    _tickets[GenDropTarget.vibe] = ticket;
    final write = _backend.captureDraft(
      alive: () =>
          !_disposed &&
          _tickets[GenDropTarget.vibe] == ticket &&
          alive?.call() != false,
    );
    final values = await load();
    if (values.isEmpty || _disposed || alive?.call() == false) return;
    final replaceNow = replaceRequested?.call() ?? replace;
    if ((replaceNow ? 0 : params.vibeReferencesV4.length) + values.length >
        16) {
      throw StateError(currentL10n.toast_styleReferenceLimit(16));
    }
    await write(() {
      if (replaceNow || appendOnly) {
        _params.setVibeReferences([
          if (!replaceNow) ...params.vibeReferencesV4,
          ...values,
        ]);
      } else {
        _params.addVibeReferences(values);
      }
      onApplied?.call();
    });
  }

  Future<void> encode(
    String id, {
    required Future<bool> Function(int cost) confirm,
    bool Function()? alive,
  }) async {
    if (_disposed ||
        _backend.busy ||
        ref.read(generationEncodingReferencesProvider).contains(id)) {
      return;
    }
    final params = ref.read(generationParamsNotifierProvider);
    if (!ModelSpecs.of(params.model).vibetransfer) return;
    final ids = ref.read(generationReferenceIdentityProvider)..sync(params);
    final index = ids.vibeIndex(id);
    if (index < 0) throw StateError(currentL10n.bridge_conflict);
    final vibe = params.vibeReferencesV4[index];
    if (!vibe.canReencodeFromRawSource ||
        !vibe.needsEncodingForModel(params.model)) {
      return;
    }
    final model = params.model;
    final rawBytes = vibe.rawImageData!;
    final infoExtracted = vibe.infoExtracted;
    final previousEncoding = vibe.vibeEncoding;
    final accountSnapshot = ref.read(authNotifierProvider);
    final accountAlive = _backend.captureAccount();
    final commit = _backend.captureDraft(
      alive: () => !_disposed && alive?.call() != false,
    );
    final cached = _params.getCachedVibeEncoding(
      rawBytes,
      model: model,
      informationExtracted: infoExtracted,
    );
    ref
        .read(generationEncodingReferencesProvider.notifier)
        .update((values) => {...values, id});
    try {
      if (cached == null && !await confirm(2)) return;
      late Future<String?> result;
      await commit(() {
        result = cached == null
            ? ref.read(generationVibeEncoderProvider)(vibe, model)
            : Future.value(cached);
      });
      final encoding = await result;
      if (encoding == null || encoding.isEmpty) {
        throw StateError(currentL10n.vibeParseFailed);
      }
      // 无关文本编辑（如修改提示词）不应作废已完成的编码结果；
      // 回填时仅核对账号、模型、槽位身份、原图字节和提取量，合并到最新草稿。
      await _backend.mutate(
        () {
          final liveParams = ref.read(generationParamsNotifierProvider);
          final liveAuth = ref.read(authNotifierProvider);
          if (!accountAlive() ||
              liveAuth.accountId != accountSnapshot.accountId ||
              liveAuth.status != accountSnapshot.status ||
              liveParams.model != model) {
            throw StateError(currentL10n.bridge_conflict);
          }
          final identity = ref.read(generationReferenceIdentityProvider)
            ..sync(liveParams);
          final current = identity.vibeIndex(id);
          if (current < 0) throw StateError(currentL10n.bridge_conflict);
          final liveVibe = liveParams.vibeReferencesV4[current];
          if (!liveVibe.canReencodeFromRawSource ||
              !listEquals(liveVibe.rawImageData, rawBytes) ||
              liveVibe.infoExtracted != infoExtracted ||
              liveVibe.vibeEncoding != previousEncoding) {
            throw StateError(currentL10n.bridge_conflict);
          }
          _params.updateVibeReference(current, vibeEncoding: encoding);
        },
        nextRequest: true,
        alive: () => !_disposed && alive?.call() != false && accountAlive(),
      );
    } finally {
      if (!_disposed) {
        ref
            .read(generationEncodingReferencesProvider.notifier)
            .update((values) => Set.of(values)..remove(id));
      }
    }
  }
}
