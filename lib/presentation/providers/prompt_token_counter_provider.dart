import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/api_constants.dart';
import '../../core/constants/model_spec.dart';
import '../../core/enums/quality_tag_preset.dart';
import '../../core/services/prompt_token_counter_service.dart';
import '../../core/utils/prompt_preset_resolution.dart';
import '../../core/utils/prompt_semantics_utils.dart';
import '../../data/models/character/character_prompt.dart' as ui_character;
import '../../data/models/prompt/prompt_preset_mode.dart';
import '../../data/services/alias_resolver_service.dart';
import 'character_prompt_provider.dart';
import 'generation/generation_params_notifier.dart';
import 'prompt_block_library_provider.dart';
import 'quality_preset_provider.dart';
import 'uc_preset_provider.dart';

enum PromptTokenCountTarget { positive, negative }

/// Debounce delay applied to subsequent token count recalculations while typing.
/// Initial loads execute immediately so first paint has zero artificial delay.
final promptTokenDebounceDurationProvider = Provider<Duration>(
  (_) => const Duration(milliseconds: 180),
);

final _promptTokenWarmKeysProvider = Provider<Set<Object>>((_) => <Object>{});

Future<bool> _awaitTokenDebounce(Ref ref, Object key) async {
  final warmKeys = ref.read(_promptTokenWarmKeysProvider);
  final firstLoad = warmKeys.add(key);
  if (firstLoad) return true;
  final delay = ref.read(promptTokenDebounceDurationProvider);
  if (delay <= Duration.zero) return true;
  var cancelled = false;
  final completer = Completer<void>();
  final timer = Timer(delay, () {
    if (!completer.isCompleted) completer.complete();
  });
  ref.onDispose(() {
    cancelled = true;
    timer.cancel();
    if (!completer.isCompleted) completer.complete();
  });
  await completer.future;
  return !cancelled;
}

/// Per-character contribution. The main usage provider remains the shared total.
final characterPromptTokenUsageProvider = FutureProvider.autoDispose
    .family<PromptTokenUsage?, ({String characterId, bool negative})>((
      ref,
      target,
    ) async {
      final text = ref.watch(
        characterPromptNotifierProvider.select((config) {
          for (final character in config.characters) {
            if (character.id == target.characterId) {
              return target.negative
                  ? character.negativePrompt
                  : character.prompt;
            }
          }
          return null;
        }),
      );
      if (text == null) return null;
      final model = ref.watch(
        generationParamsNotifierProvider.select((p) => p.model),
      );
      ref.watch(promptBlockLibraryNotifierProvider);
      if (!await _awaitTokenDebounce(ref, target)) return null;
      final resolver = ref.read(aliasResolverServiceProvider.notifier);
      final resolved = resolver.resolveAliases(text);
      final service = await ref.watch(promptTokenCounterServiceProvider.future);
      return service.countUsageFromTexts(
        model: model,
        mainText: resolved,
        applyWebAdjustment: false,
      );
    });

class PromptTokenCountPayload {
  const PromptTokenCountPayload({
    required this.mainText,
    this.extraTexts = const [],
    this.breakdown = const [],
  });

  final String mainText;
  final List<String> extraTexts;
  final List<PromptTokenCountBreakdownGroup> breakdown;

  static const _equality = DeepCollectionEquality();

  @override
  bool operator ==(Object other) =>
      other is PromptTokenCountPayload &&
      mainText == other.mainText &&
      _equality.equals(extraTexts, other.extraTexts) &&
      _equality.equals(
        [
          for (final group in breakdown) [group.label, group.texts],
        ],
        [
          for (final group in other.breakdown) [group.label, group.texts],
        ],
      );
  @override
  int get hashCode => Object.hash(
    mainText,
    _equality.hash(extraTexts),
    _equality.hash([
      for (final group in breakdown) [group.label, group.texts],
    ]),
  );
}

class PromptTokenCountBreakdownGroup {
  const PromptTokenCountBreakdownGroup({
    required this.label,
    required this.texts,
  });

  final String label;
  final List<String> texts;
}

final promptTokenCounterServiceProvider =
    FutureProvider<PromptTokenCounterService>((ref) async {
      return PromptTokenCounterService.createDefault();
    });

// Resolve shared quality/UC guards before selecting a lane. Some presets depend
// on both prompts; only an unchanged resolved payload may skip tokenization.
final promptTokenPayloadProvider =
    Provider.family<PromptTokenCountPayload, PromptTokenCountTarget>((
      ref,
      target,
    ) {
      final promptState = ref.watch(
        generationParamsNotifierProvider.select(
          (params) => (
            prompt: params.prompt,
            negativePrompt: params.negativePrompt,
            model: params.model,
            transparentBackground: params.transparentBackground,
          ),
        ),
      );
      final characterConfig = ref.watch(characterPromptNotifierProvider);
      final qualityPresetState = ref.watch(qualityPresetNotifierProvider);
      final ucPresetState = ref.watch(ucPresetNotifierProvider);
      final currentQualityEntry = ref.watch(currentQualityEntryProvider);
      final currentUcEntry = ref.watch(currentUcEntryProvider);
      // 块库异步加载完成后重建，让别名展开计入 token 统计。
      ref.watch(promptBlockLibraryNotifierProvider);
      final aliasResolver = ref.read(aliasResolverServiceProvider.notifier);
      final qualityContent = switch (qualityPresetState.mode) {
        PromptPresetMode.naiDefault => QualityTags.getQualityTags(
          promptState.model,
        ),
        PromptPresetMode.naiLight => QualityTags.getQualityTags(
          promptState.model,
          preset: QualityTagPreset.light,
        ),
        PromptPresetMode.custom => currentQualityEntry?.content,
        PromptPresetMode.none => null,
      };
      final ucPresetContent = ucPresetState.isCustom
          ? currentUcEntry?.content
          : UcPresets.getPresetContent(
              promptState.model,
              ucPresetState.presetType,
            );

      return buildPromptTokenCountPayload(
        target: target,
        prompt: promptState.prompt,
        negativePrompt: promptState.negativePrompt,
        model: promptState.model,
        qualityToggle: qualityPresetState.usesNativePreset,
        qualityTagPreset: qualityPresetState.nativePreset,
        transparentBackground: promptState.transparentBackground,
        ucPreset: UcPresets.toApiValue(ucPresetState.presetType),
        qualityMode: qualityPresetState.mode,
        qualityContent: qualityContent,
        ucPresetType: ucPresetState.presetType,
        ucPresetContent: ucPresetContent,
        useCustomUcPreset: ucPresetState.isCustom,
        characters: characterConfig.characters,
        resolveAliases: aliasResolver.resolveAliases,
      );
    });

final promptTokenUsageProvider =
    FutureProvider.family<PromptTokenUsage?, PromptTokenCountTarget>((
      ref,
      target,
    ) async {
      final payload = ref.watch(
        promptTokenPayloadProvider(target).select((value) => value),
      );
      final model = ref.watch(
        generationParamsNotifierProvider.select((p) => p.model),
      );
      final service = await ref.watch(promptTokenCounterServiceProvider.future);
      final breakdown = <PromptTokenBreakdownEntry>[];
      for (final group in payload.breakdown) {
        final tokens = await service.countTokensForTexts(group.texts);
        if (tokens <= 0) {
          continue;
        }
        breakdown.add(
          PromptTokenBreakdownEntry(label: group.label, tokens: tokens),
        );
      }
      if (breakdown.isNotEmpty) {
        breakdown.add(
          const PromptTokenBreakdownEntry(label: '网页端校准', tokens: 1),
        );
      }

      return service.countUsageFromTexts(
        model: model,
        mainText: payload.mainText,
        extraTexts: payload.extraTexts,
        breakdown: breakdown,
      );
    });

/// Auto-disposing debounced view of [promptTokenUsageProvider] for live editor UI.
/// First load runs immediately; subsequent typing edits coalesce behind
/// [promptTokenDebounceDurationProvider] and cancel cleanly on widget unmount.
final debouncedPromptTokenUsageProvider = FutureProvider.autoDispose
    .family<PromptTokenUsage?, PromptTokenCountTarget>((ref, target) async {
      ref.watch(promptTokenPayloadProvider(target));
      ref.watch(generationParamsNotifierProvider.select((p) => p.model));
      if (!await _awaitTokenDebounce(ref, target)) return null;
      return ref.watch(promptTokenUsageProvider(target).future);
    });

PromptTokenCountPayload buildPromptTokenCountPayload({
  required PromptTokenCountTarget target,
  required String prompt,
  required String negativePrompt,
  required String model,
  required bool qualityToggle,
  QualityTagPreset qualityTagPreset = QualityTagPreset.standard,
  required int ucPreset,
  bool transparentBackground = false,
  PromptPresetMode? qualityMode,
  String? qualityContent,
  UcPresetType? ucPresetType,
  String? ucPresetContent,
  bool useCustomUcPreset = false,
  required List<ui_character.CharacterPrompt> characters,
  required String Function(String text) resolveAliases,
}) {
  return switch (target) {
    PromptTokenCountTarget.positive => _buildPositiveTokenCountPayload(
      prompt: prompt,
      negativePrompt: negativePrompt,
      model: model,
      qualityToggle: qualityToggle,
      qualityTagPreset: qualityTagPreset,
      ucPreset: ucPreset,
      transparentBackground: transparentBackground,
      qualityMode: qualityMode,
      qualityContent: qualityContent,
      ucPresetType: ucPresetType,
      ucPresetContent: ucPresetContent,
      useCustomUcPreset: useCustomUcPreset,
      characters: characters,
      resolveAliases: resolveAliases,
    ),
    PromptTokenCountTarget.negative => _buildNegativeTokenCountPayload(
      prompt: prompt,
      negativePrompt: negativePrompt,
      model: model,
      qualityToggle: qualityToggle,
      qualityTagPreset: qualityTagPreset,
      ucPreset: ucPreset,
      transparentBackground: transparentBackground,
      qualityMode: qualityMode,
      qualityContent: qualityContent,
      ucPresetType: ucPresetType,
      ucPresetContent: ucPresetContent,
      useCustomUcPreset: useCustomUcPreset,
      characters: characters,
      resolveAliases: resolveAliases,
    ),
  };
}

PromptTokenCountPayload _buildPositiveTokenCountPayload({
  required String prompt,
  required String negativePrompt,
  required String model,
  required bool qualityToggle,
  required QualityTagPreset qualityTagPreset,
  required int ucPreset,
  bool transparentBackground = false,
  required PromptPresetMode? qualityMode,
  required String? qualityContent,
  required UcPresetType? ucPresetType,
  required String? ucPresetContent,
  required bool useCustomUcPreset,
  required List<ui_character.CharacterPrompt> characters,
  required String Function(String text) resolveAliases,
}) {
  final resolvedPrompt = resolveAliases(prompt).trim();
  final resolvedNegativePrompt = resolveAliases(negativePrompt).trim();
  final resolvedQualityMode =
      qualityMode ??
      _qualityModeFromLegacyFields(qualityToggle, qualityTagPreset);
  final resolvedUcPresetType =
      ucPresetType ?? UcPresets.getPresetTypeFromInt(ucPreset, model: model);
  final resolvedQualityContent =
      qualityContent ?? _qualityPresetContent(model, resolvedQualityMode);
  final resolvedUcPresetContent =
      ucPresetContent ??
      UcPresets.getPresetContent(model, resolvedUcPresetType);
  final presetResolution = resolvePromptPresetSettings(
    model: model,
    prompt: resolvedPrompt,
    negativePrompt: resolvedNegativePrompt,
    qualityMode: resolvedQualityMode,
    qualityContent: resolvedQualityContent,
    ucPresetType: resolvedUcPresetType,
    ucPresetContent: resolvedUcPresetContent,
    useCustomUcPreset: useCustomUcPreset,
  );
  final promptSemantics = buildPromptSemanticsSnapshot(
    prompt: presetResolution.prompt,
    negativePrompt: presetResolution.negativePrompt,
    model: model,
    qualityToggle: presetResolution.qualityToggle,
    qualityTagPreset: presetResolution.qualityTagPreset,
    ucPreset: presetResolution.ucPreset,
    transparentBackground: transparentBackground,
  );

  final extraTexts = characters
      .where((character) => character.enabled)
      .map((character) {
        final resolvedCharacterPrompt = resolveAliases(character.prompt).trim();
        if (resolvedCharacterPrompt.isEmpty) {
          return null;
        }
        return resolvedCharacterPrompt;
      })
      .whereType<String>()
      .where((text) => text.isNotEmpty)
      .toList(growable: false);
  final qualityTags = _qualityPresetContent(
    model,
    resolvedQualityMode,
    resolvedQualityContent,
  );

  return PromptTokenCountPayload(
    mainText: promptSemantics.effectivePrompt,
    extraTexts: extraTexts,
    breakdown: [
      PromptTokenCountBreakdownGroup(label: '提示词', texts: [resolvedPrompt]),
      PromptTokenCountBreakdownGroup(label: '质量预设', texts: [qualityTags]),
      PromptTokenCountBreakdownGroup(label: '角色', texts: extraTexts),
    ],
  );
}

PromptTokenCountPayload _buildNegativeTokenCountPayload({
  required String prompt,
  required String negativePrompt,
  required String model,
  required bool qualityToggle,
  required QualityTagPreset qualityTagPreset,
  required int ucPreset,
  bool transparentBackground = false,
  required PromptPresetMode? qualityMode,
  required String? qualityContent,
  required UcPresetType? ucPresetType,
  required String? ucPresetContent,
  required bool useCustomUcPreset,
  required List<ui_character.CharacterPrompt> characters,
  required String Function(String text) resolveAliases,
}) {
  if (!ModelSpecs.of(model).customNegativePrompt) {
    negativePrompt = '';
    ucPreset = 0;
    ucPresetType = UcPresetType.heavy;
    ucPresetContent = UcPresets.getPresetContent(model, UcPresetType.heavy);
    useCustomUcPreset = false;
    characters = const [];
  }
  final resolvedPrompt = resolveAliases(prompt).trim();
  final resolvedNegativePrompt = resolveAliases(negativePrompt).trim();
  final resolvedQualityMode =
      qualityMode ??
      _qualityModeFromLegacyFields(qualityToggle, qualityTagPreset);
  final resolvedUcPresetType =
      ucPresetType ?? UcPresets.getPresetTypeFromInt(ucPreset, model: model);
  final resolvedQualityContent =
      qualityContent ?? _qualityPresetContent(model, resolvedQualityMode);
  final resolvedUcPresetContent =
      ucPresetContent ??
      (useCustomUcPreset
          ? ''
          : UcPresets.getPresetContent(model, resolvedUcPresetType));
  final presetResolution = resolvePromptPresetSettings(
    model: model,
    prompt: resolvedPrompt,
    negativePrompt: resolvedNegativePrompt,
    qualityMode: resolvedQualityMode,
    qualityContent: resolvedQualityContent,
    ucPresetType: resolvedUcPresetType,
    ucPresetContent: resolvedUcPresetContent,
    useCustomUcPreset: useCustomUcPreset,
  );
  final promptSemantics = buildPromptSemanticsSnapshot(
    prompt: presetResolution.prompt,
    negativePrompt: presetResolution.negativePrompt,
    model: model,
    qualityToggle: presetResolution.qualityToggle,
    qualityTagPreset: presetResolution.qualityTagPreset,
    ucPreset: presetResolution.ucPreset,
    transparentBackground: transparentBackground,
  );

  final extraTexts = characters
      .where((character) => character.enabled)
      .map((character) => resolveAliases(character.negativePrompt).trim())
      .where((text) => text.isNotEmpty)
      .toList(growable: false);

  return PromptTokenCountPayload(
    mainText: promptSemantics.effectiveNegativePrompt,
    extraTexts: extraTexts,
    breakdown: [
      PromptTokenCountBreakdownGroup(
        label: '负面提示词',
        texts: [resolvedNegativePrompt],
      ),
      PromptTokenCountBreakdownGroup(
        label: '负面预设',
        texts: [
          UcPresets.filterForPositivePrompt(
            resolvedUcPresetContent.trim(),
            presetResolution.prompt,
          ),
        ],
      ),
      PromptTokenCountBreakdownGroup(label: '角色负面', texts: extraTexts),
    ],
  );
}

PromptPresetMode _qualityModeFromLegacyFields(
  bool qualityToggle,
  QualityTagPreset qualityTagPreset,
) {
  if (!qualityToggle || qualityTagPreset == QualityTagPreset.none) {
    return PromptPresetMode.none;
  }
  return qualityTagPreset == QualityTagPreset.light
      ? PromptPresetMode.naiLight
      : PromptPresetMode.naiDefault;
}

String _qualityPresetContent(
  String model,
  PromptPresetMode qualityMode, [
  String? qualityContent,
]) {
  return switch (qualityMode) {
    PromptPresetMode.none => '',
    PromptPresetMode.naiDefault =>
      qualityContent?.trim().isNotEmpty == true
          ? qualityContent!.trim()
          : (QualityTags.getQualityTags(model)?.trim() ?? ''),
    PromptPresetMode.naiLight =>
      qualityContent?.trim().isNotEmpty == true
          ? qualityContent!.trim()
          : (QualityTags.getQualityTags(
                  model,
                  preset: QualityTagPreset.light,
                )?.trim() ??
                ''),
    PromptPresetMode.custom => qualityContent?.trim() ?? '',
  };
}
