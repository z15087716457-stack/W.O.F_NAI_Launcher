import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/krita/bridge_draft_guard.dart';
import '../../../data/models/prompt_block/pill_document.dart';
import '../../../data/models/character/character_prompt.dart';
import '../../providers/character_prompt_provider.dart';
import '../../providers/krita/bridge_draft_snapshot.dart';
import '../../providers/krita/bridge_draft_writer.dart';
import '../../providers/pill_workspace_provider.dart';
import '../../providers/quality_preset_provider.dart';
import '../../providers/uc_preset_provider.dart';
import 'agent_thread_mapper.dart';

/// Checks both sides of the asynchronous backup; no await is allowed between
/// the second check and the synchronous writer.
Future<bool> guardedAgentUndo({
  required String expected,
  required String Function() version,
  required Future<void> Function() backup,
  required void Function() apply,
}) async {
  if (expected.isEmpty || version() != expected) return false;
  await backup();
  if (version() != expected) return false;
  apply();
  return true;
}

final agentDiffUndoProvider = Provider((ref) => AgentDiffUndo(ref));

CharacterPromptConfig _parseCharacterConfig(Map<String, dynamic> raw) {
  final entries = raw['characters'];
  if (entries is! List) return CharacterPromptConfig.fromJson(raw);
  return CharacterPromptConfig(
    globalAiChoice: raw['globalAiChoice'] as bool? ?? true,
    characters: [
      for (final item in entries)
        if (item is CharacterPrompt)
          item
        else if (item is Map)
          _parseCharacterPrompt(Map<String, dynamic>.from(item))
        else
          throw FormatException(
            'Unexpected character entry type: ${item.runtimeType}',
          ),
    ],
  );
}

CharacterPrompt _parseCharacterPrompt(Map<String, dynamic> raw) {
  final customPosition = raw['customPosition'];
  if (customPosition is CharacterPosition) {
    return CharacterPrompt.fromJson({
      ...raw,
      'customPosition': customPosition.toJson(),
    });
  }
  return CharacterPrompt.fromJson(raw);
}

/// One restore folded into a patch plus the pill documents it brings back.
class _Plan {
  final patch = <String, dynamic>{};
  final documents = <String, PillDocument>{};
  final restoredCharacters = <String, CharacterPrompt>{};
  CharacterPromptConfig? characters;
  String? customQualityId, customUcId;
  UcPresetType? ucPresetType;
}

class AgentDiffUndo {
  AgentDiffUndo(this.ref);
  final Ref ref;

  Future<bool> restore(AgentDiffRestore diff, Directory directory) =>
      restoreAll([diff], directory);

  /// Capture the inverse from the same snapshot we back up for this write.
  /// Only the changed lane is retained, never a UI reconstruction of the diff.
  Future<AgentDiffRestore?> swapPrompt(
    AgentDiffRestore diff,
    Directory directory,
  ) async {
    if (diff.field != 'prompt' &&
        diff.field != 'negative_prompt' &&
        diff.characterId == null) {
      return null;
    }
    AgentDiffRestore? inverse;
    final ok = await restoreAll(
      [diff],
      directory,
      onApplied: (before, version) {
        final key = diff.characterId == null ? diff.field : 'characters';
        inverse = AgentDiffRestore(
          id: diff.id,
          field: diff.field,
          characterId: diff.characterId,
          characterIndex: diff.characterIndex,
          version: version,
          backup: {
            'fields': {key: before.fields[key]},
            'documents': {key: before.documents[key]},
          },
        );
      },
    );
    return ok ? inverse : null;
  }

  /// Restores several cards of the same change in a single guarded write.
  /// Every card must still match the current draft version; otherwise nothing
  /// is written.
  Future<bool> restoreAll(
    List<AgentDiffRestore> diffs,
    Directory directory, {
    void Function(BridgeDraftSnapshot before, String version)? onApplied,
  }) async {
    if (diffs.isEmpty) return false;
    final version = diffs.first.version;
    if (version.isEmpty ||
        diffs.any((d) => d.version != version) ||
        ref.read(bridgeDraftVersionProvider) != version) {
      return false;
    }
    final plan = _Plan();
    // Character edits build on one working copy so several lanes combine.
    List<Map<String, dynamic>>? characters;
    final removedCharacterIds = <String>{};
    for (final diff in diffs) {
      final fields = agentMap(diff.backup['fields']);
      final docs = agentMap(diff.backup['documents']);
      if (diff.field == 'characters') {
        final config = agentMap(agentMap(docs['characters'])['config']);
        if (config.isNotEmpty) {
          plan.characters = _parseCharacterConfig(config);
        }
        plan.patch['characters'] = agentMaps(fields['characters']);
        for (final lane in agentMap(
          agentMap(docs['characters'])['lanes'],
        ).entries) {
          for (final side in ['positive', 'negative']) {
            final document = agentMap(agentMap(lane.value)[side]);
            if (document.isNotEmpty) {
              plan.documents[side == 'positive'
                  ? PillScopes.charPos(lane.key)
                  : PillScopes.charNeg(lane.key)] = PillDocument.fromJson(
                document,
              );
            }
          }
        }
        continue;
      }
      if (diff.field == 'use_coords') {
        if (fields['use_coords'] is! bool) return false;
        plan.patch['use_coords'] = fields['use_coords'];
        continue;
      }
      if (diff.field == 'params') {
        if (diff.params.isEmpty) return false;
        for (final key in diff.params) {
          if (!fields.containsKey(key)) return false;
          plan.patch[key] = fields[key];
          if (key == 'quality_preset' || key == 'uc_preset') {
            final preset = agentMap(docs[key]);
            final id = agentMap(preset['selected'])['id'] as String?;
            if (key == 'quality_preset' && preset['mode'] == 'custom') {
              plan.customQualityId = id;
            }
            if (key == 'uc_preset') {
              plan.customUcId = id;
              final rawType = preset['type'];
              if (id != null && rawType is String) {
                plan.ucPresetType = UcPresetType.values
                    .where((t) => t.name == rawType)
                    .firstOrNull;
              }
            }
          }
        }
        continue;
      }
      if (diff.characterId == null) {
        if (diff.field != 'prompt' && diff.field != 'negative_prompt') {
          return false;
        }
        if (fields[diff.field] is! String) return false;
        plan.patch[diff.field] = fields[diff.field];
        final document = agentMap(docs[diff.field]);
        // Parse before backup/check so malformed history cannot partially write.
        if (document.isNotEmpty) {
          plan.documents[diff.field == 'prompt'
              ? PillScopes.main
              : PillScopes.negative] = PillDocument.fromJson(
            document,
          );
        }
        continue;
      }
      characters ??= agentMaps(readBridgeDraft(ref).fields['characters']);
      final current = characters;
      final oldChars = agentMaps(fields['characters']);
      final oldIndex = oldChars.indexWhere((c) => c['id'] == diff.characterId);
      final old = oldIndex >= 0 ? oldChars[oldIndex] : null;
      final key = diff.field.split('/').last;
      final index = current.indexWhere((c) => c['id'] == diff.characterId);
      if (old == null) {
        if (removedCharacterIds.contains(diff.characterId)) {
          continue;
        }
        if (index < 0) return false;
        current.removeAt(index);
        removedCharacterIds.add(diff.characterId!);
        plan.patch['characters'] = current;
        continue;
      }
      final lane = agentMap(
        agentMap(agentMap(docs['characters'])['lanes'])[diff.characterId],
      );
      if (index < 0) {
        final oldOrder = {
          for (final (i, c) in oldChars.indexed)
            if (c['id'] is String) c['id'] as String: i,
        };
        final anchor = current.indexWhere((c) {
          final order = oldOrder[c['id']];
          return order != null && order > oldIndex;
        });
        final int insertAt;
        if (anchor >= 0) {
          insertAt = anchor;
        } else {
          final prev = current.lastIndexWhere((c) {
            final order = oldOrder[c['id']];
            return order != null && order < oldIndex;
          });
          insertAt = prev >= 0
              ? prev + 1
              : (diff.characterIndex ?? current.length).clamp(
                  0,
                  current.length,
                );
        }
        current.insert(insertAt, Map<String, dynamic>.of(old));
        final configMap = agentMap(agentMap(docs['characters'])['config']);
        if (configMap.isNotEmpty) {
          final saved = _parseCharacterConfig(
            configMap,
          ).characters.where((c) => c.id == diff.characterId).firstOrNull;
          if (saved != null) {
            plan.restoredCharacters[diff.characterId!] = saved;
          }
        }
        for (final side in ['positive', 'negative']) {
          final document = agentMap(lane[side]);
          if (document.isNotEmpty) {
            plan.documents[side == 'positive'
                    ? PillScopes.charPos(diff.characterId!)
                    : PillScopes.charNeg(diff.characterId!)] =
                PillDocument.fromJson(document);
          }
        }
      } else {
        current[index] = {...current[index], key: old[key] ?? ''};
        final document = agentMap(
          lane[key == 'prompt' ? 'positive' : 'negative'],
        );
        if (document.isNotEmpty) {
          plan.documents[key == 'prompt'
              ? PillScopes.charPos(diff.characterId!)
              : PillScopes.charNeg(diff.characterId!)] = PillDocument.fromJson(
            document,
          );
        }
      }
      plan.patch['characters'] = current;
    }
    late final BridgeDraftSnapshot before;
    return guardedAgentUndo(
      expected: version,
      version: () => ref.read(bridgeDraftVersionProvider),
      backup: () async {
        before = readBridgeDraft(ref);
        await backupBridgeDraft(directory, before);
      },
      apply: () {
        ref.read(bridgeDraftWriterProvider)(plan.patch);
        if (plan.customQualityId case final id?) {
          ref.read(qualityPresetNotifierProvider.notifier).setCustomEntry(id);
        }
        if (plan.customUcId case final id?) {
          final ucNotifier = ref.read(ucPresetNotifierProvider.notifier);
          if (plan.ucPresetType case final presetType?) {
            ucNotifier.setPresetType(presetType);
          }
          ucNotifier.setCustomEntry(id);
        }
        if (plan.characters case final config?) {
          ref
              .read(characterPromptNotifierProvider.notifier)
              .restoreAgentSnapshot(config);
        } else if (plan.restoredCharacters.isNotEmpty) {
          final currentConfig = ref.read(characterPromptNotifierProvider);
          ref
              .read(characterPromptNotifierProvider.notifier)
              .restoreAgentSnapshot(
                currentConfig.copyWith(
                  characters: [
                    for (final c in currentConfig.characters)
                      plan.restoredCharacters[c.id]?.copyWith(
                            prompt: c.prompt,
                            negativePrompt: c.negativePrompt,
                          ) ??
                          c,
                  ],
                ),
              );
        }
        for (final MapEntry(:key, :value) in plan.documents.entries) {
          ref.read(pillWorkspaceProvider(key).notifier).restoreDocument(value);
        }
        // Capture the post-write version in the same synchronous section.
        onApplied?.call(before, ref.read(bridgeDraftVersionProvider));
      },
    );
  }
}
