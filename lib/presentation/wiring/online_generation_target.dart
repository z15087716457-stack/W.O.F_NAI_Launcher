import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:nai_launcher/core/utils/app_support_directory.dart';

import '../../core/services/character_conversion_service.dart';
import '../../core/utils/localization_extension.dart';
import '../../data/models/character/character_prompt.dart';
import '../../data/models/codex_atlas/codex_atlas_models.dart';
import '../../data/models/gallery/nai_image_metadata.dart';
import '../../data/models/metadata/metadata_import_options.dart';
import '../../data/models/online_gallery/gallery_item.dart';
import '../providers/character_prompt_provider.dart';
import '../providers/image_generation_provider.dart';
import '../providers/krita/bridge_draft_snapshot.dart';
import '../providers/pending_prompt_provider.dart';
import '../ui/online/online_contract.dart';
import '../utils/metadata_import_coordinator.dart';

final onlineDraftBackupProvider = Provider<OnlineDraftBackup>(
  (ref) => const OnlineDraftBackup(),
);
final onlineGenerationTargetProvider = Provider<OnlineGenerationTarget>(
  (ref) => OnlineGenerationTarget(ref, ref.read(onlineDraftBackupProvider)),
);

class OnlineDraftBackup {
  const OnlineDraftBackup();

  Future<void> save(String snapshot) async {
    final support = await getApplicationSupportDirectory();
    final directory = Directory(p.join(support.path, 'draft-backups'));
    await directory.create(recursive: true);
    await File(
      p.join(
        directory.path,
        'before-online-${DateTime.now().microsecondsSinceEpoch}.json',
      ),
    ).writeAsString(snapshot, flush: true);
  }
}

class OnlineGenerationSnapshot {
  const OnlineGenerationSnapshot(this.version, this.pending, this.json);
  final String version;
  final String pending;
  final String json;
}

class OnlineGenerationTarget {
  const OnlineGenerationTarget(this.ref, this.backup);
  final Ref ref;
  final OnlineDraftBackup backup;

  Map<String, Object?> _pending() {
    final pending = ref.read(pendingPromptNotifierProvider);
    return {
      'prompt': pending.prompt,
      'negativePrompt': pending.negativePrompt,
      'clearOnConsume': pending.clearOnConsume,
      'targetType': pending.targetType?.name,
    };
  }

  OnlineGenerationSnapshot capture() => OnlineGenerationSnapshot(
    ref.read(bridgeDraftVersionProvider),
    jsonEncode(_pending()),
    jsonEncode({
      ...readBridgeDraft(ref).toJson(),
      'generation': ref.read(generationParamsNotifierProvider).toJson(),
      'pending': _pending(),
    }),
  );

  void _check(OnlineGenerationSnapshot snapshot, bool Function() alive) {
    if (!alive() ||
        snapshot.version != ref.read(bridgeDraftVersionProvider) ||
        snapshot.pending != jsonEncode(_pending())) {
      throw StateError(currentL10n.bridge_conflict);
    }
    if (ref.read(imageGenerationNotifierProvider).isGenerating) {
      throw StateError(currentL10n.networkError_conflict);
    }
  }

  Future<void> apply(
    GalleryDetail detail,
    OnlineSendMode mode, {
    int mediaIndex = 0,
    required OnlineGenerationSnapshot snapshot,
    required bool Function() alive,
  }) async {
    final media = detail.media.elementAtOrNull(mediaIndex);
    final prompt = detail.promptForMedia(mediaIndex) ?? '';
    final negative = media?.negativePrompt ?? '';
    final metadata = media?.naiMetadata;
    if (mode == OnlineSendMode.withParams && metadata == null) {
      throw StateError(currentL10n.onlineGallery_noTagInfo);
    }
    if (prompt.isEmpty && metadata == null) {
      throw StateError(currentL10n.onlineGallery_noTagInfo);
    }
    _check(snapshot, alive);
    await backup.save(snapshot.json);
    _check(snapshot, alive);
    final params = ref.read(generationParamsNotifierProvider.notifier);
    if (mode == OnlineSendMode.withParams) {
      ref.read(pendingPromptNotifierProvider.notifier).clear();
      await MetadataImportCoordinator.applyOfficialSelection(
        read: ref.read,
        metadata: metadata!,
        selection: const OfficialMetadataImportSelection(
          importPrompt: true,
          importNegativePrompt: true,
          importGenerationParams: true,
          importSeed: true,
          importCharacters: true,
        ),
      );
    } else if (mode == OnlineSendMode.append) {
      final currentPrompt = ref.read(generationParamsNotifierProvider).prompt;
      final currentNegative = ref
          .read(generationParamsNotifierProvider)
          .negativePrompt;
      final mergedPrompt = _appendPromptText(currentPrompt, prompt);
      final mergedNegative = negative.trim().isNotEmpty
          ? _appendPromptText(currentNegative, negative)
          : currentNegative;
      params.updatePromptImmediately(mergedPrompt);
      if (mergedNegative != currentNegative) {
        params.updateNegativePromptImmediately(mergedNegative);
      }
      ref
          .read(pendingPromptNotifierProvider.notifier)
          .set(prompt: mergedPrompt, negativePrompt: mergedNegative);
    } else {
      if (mode == OnlineSendMode.replace) {
        ref.read(characterPromptNotifierProvider.notifier).clearAllCharacters();
      }
      params.updatePromptImmediately(prompt);
      params.updateNegativePromptImmediately(negative);
      ref
          .read(pendingPromptNotifierProvider.notifier)
          .set(prompt: prompt, negativePrompt: negative);
    }
    if (mode != OnlineSendMode.promptOnly && mode != OnlineSendMode.append) {
      final converted = CharacterConversionService().convert(
        ref.read(characterPromptNotifierProvider),
        resolveAliases: false,
      );
      params.clearCharacters();
      for (final character in converted.characters) {
        params.addCharacter(character);
      }
      params.updateUseCoords(converted.useCoords);
    }
  }

  /// 法典图鉴专用发送入口：支持「追加到当前正向 / 替换并同步角色框 / 仅替换提示词 / 复用原图参数」。
  Future<void> applyCodex({
    required String prompt,
    String negative = '',
    List<CodexCharacterPrompt> characters = const [],
    NaiImageMetadata? metadata,
    required OnlineSendMode mode,
    required OnlineGenerationSnapshot snapshot,
    required bool Function() alive,
  }) async {
    final cleanPrompt = prompt.trim();
    final cleanNegative = negative.trim();
    if (mode == OnlineSendMode.withParams && metadata == null) {
      throw StateError(currentL10n.onlineGallery_noTagInfo);
    }
    if (cleanPrompt.isEmpty && cleanNegative.isEmpty && metadata == null) {
      throw StateError(currentL10n.onlineGallery_noTagInfo);
    }
    _check(snapshot, alive);
    await backup.save(snapshot.json);
    _check(snapshot, alive);
    final params = ref.read(generationParamsNotifierProvider.notifier);
    final current = ref.read(generationParamsNotifierProvider);

    if (mode == OnlineSendMode.withParams) {
      ref.read(pendingPromptNotifierProvider.notifier).clear();
      await MetadataImportCoordinator.applyOfficialSelection(
        read: ref.read,
        metadata: metadata!,
        selection: const OfficialMetadataImportSelection(
          importPrompt: true,
          importNegativePrompt: true,
          importGenerationParams: true,
          importSeed: true,
          importCharacters: true,
        ),
      );
      final converted = CharacterConversionService().convert(
        ref.read(characterPromptNotifierProvider),
        resolveAliases: false,
      );
      params.clearCharacters();
      for (final character in converted.characters) {
        params.addCharacter(character);
      }
      params.updateUseCoords(converted.useCoords);
      return;
    }

    if (mode == OnlineSendMode.append) {
      final mergedPrompt = cleanPrompt.isEmpty
          ? current.prompt
          : _appendPromptText(current.prompt, cleanPrompt);
      final mergedNegative = cleanNegative.isEmpty
          ? current.negativePrompt
          : _appendPromptText(current.negativePrompt, cleanNegative);
      params.updatePromptImmediately(mergedPrompt);
      if (mergedNegative != current.negativePrompt) {
        params.updateNegativePromptImmediately(mergedNegative);
      }
      ref
          .read(pendingPromptNotifierProvider.notifier)
          .set(prompt: mergedPrompt, negativePrompt: mergedNegative);
      return;
    }

    final nextPrompt = cleanPrompt.isNotEmpty ? cleanPrompt : current.prompt;
    final nextNegative =
        cleanNegative.isNotEmpty ? cleanNegative : current.negativePrompt;

    if (mode == OnlineSendMode.replace) {
      if (characters.isNotEmpty) {
        ref
            .read(characterPromptNotifierProvider.notifier)
            .replaceAll([
              for (final ch in characters)
                CharacterPrompt.create(
                  name: ch.label,
                  prompt: ch.prompt,
                  negativePrompt: ch.negative,
                ),
            ]);
      } else {
        ref.read(characterPromptNotifierProvider.notifier).clearAllCharacters();
      }
    }
    params.updatePromptImmediately(nextPrompt);
    params.updateNegativePromptImmediately(nextNegative);
    ref
        .read(pendingPromptNotifierProvider.notifier)
        .set(prompt: nextPrompt, negativePrompt: nextNegative);

    if (mode == OnlineSendMode.replace) {
      final converted = CharacterConversionService().convert(
        ref.read(characterPromptNotifierProvider),
        resolveAliases: false,
      );
      params.clearCharacters();
      for (final character in converted.characters) {
        params.addCharacter(character);
      }
      params.updateUseCoords(converted.useCoords);
    }
  }

  static String _appendPromptText(String existing, String addition) {
    final left = existing.trim();
    final right = addition.trim();
    if (left.isEmpty) return right;
    if (right.isEmpty) return left;
    final trimmedLeft = left.replaceFirst(RegExp(r'[,\s]+$'), '');
    final trimmedRight = right.replaceFirst(RegExp(r'^[,\s]+'), '');
    if (trimmedLeft.isEmpty) return trimmedRight;
    if (trimmedRight.isEmpty) return trimmedLeft;
    return '$trimmedLeft, $trimmedRight';
  }
}
