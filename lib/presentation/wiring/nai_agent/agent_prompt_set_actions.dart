import 'dart:io';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/constants/model_spec.dart';
import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/nai_agent/generation_validation.dart';
import '../../../core/network/nai_api_endpoint_service.dart';
import '../../../data/models/character/character_prompt.dart';
import '../../../data/models/image/image_params.dart'
    show ImageParams, ImageGenerationAction;
import '../../../data/providers/auth_provider.dart';
import '../../providers/character_prompt_provider.dart';
import '../../../core/nai_agent/generation_tools.dart';
import '../../../core/nai_agent/prompt_set_tools.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/services/nai_agent/agent_workspace_files.dart';
import '../../../data/services/nai_agent/agent_workspace_store.dart';
import '../../providers/generation/image_workflow_controller.dart';
import '../../providers/image_generation_provider.dart';
import '../../providers/krita/bridge_draft_snapshot.dart';
import '../../providers/krita/bridge_draft_writer.dart';
import '../../providers/nai_agent/nai_agent_generation_binding.dart';
import '../../providers/prompt_block_library_provider.dart';
import '../../providers/subscription_provider.dart';
import 'agent_diff_undo.dart';
import 'agent_thread_mapper.dart';

export '../../providers/nai_agent/nai_agent_generation_binding.dart'
    show agentPromptSetBusyProvider;

class AgentPromptSetImport {
  const AgentPromptSetImport(
    this.index,
    this.restores, {
    this.cardId,
    this.beforeVersion = '',
    this.contentVersion = '',
  });
  final String? cardId;
  final int index;
  final List<AgentDiffRestore> restores;
  final String beforeVersion;
  final String contentVersion;
  String get version => restores.first.version;

  AgentPromptSetImport rebindVersion(String nextVersion) =>
      AgentPromptSetImport(
        index,
        [
          for (final r in restores)
            AgentDiffRestore(
              id: r.id,
              version: nextVersion,
              backup: r.backup,
              field: r.field,
              characterId: r.characterId,
              characterIndex: r.characterIndex,
              params: r.params,
            ),
        ],
        cardId: cardId,
        beforeVersion: beforeVersion,
        contentVersion: contentVersion,
      );
}

class AgentPromptSetImportRecord {
  const AgentPromptSetImportRecord(this.key, this.entry);
  final String key;
  final AgentPromptSetImport entry;
}

class AgentPromptSetImportsState {
  const AgentPromptSetImportsState({
    this.latestByKey = const {},
    this.chain = const [],
  });

  final Map<String, AgentPromptSetImport> latestByKey;
  final List<AgentPromptSetImportRecord> chain;

  AgentPromptSetImport? latestFor(String key) => latestByKey[key];

  bool canUndo(String key, String? currentDraftVersion) {
    if (currentDraftVersion == null || currentDraftVersion.isEmpty) {
      return false;
    }
    if (chain.isEmpty) return false;
    final top = chain.last;
    return top.key == key && top.entry.version == currentDraftVersion;
  }

  Set<String> activeVersionsForPrefix(String prefix) => {
    for (final record in chain)
      if (record.key.startsWith(prefix) && record.entry.version.isNotEmpty)
        record.entry.version,
  };
}

class AgentPromptSetImportsNotifier
    extends Notifier<AgentPromptSetImportsState> {
  static const int _maxChainDepth = 32;
  static const int _maxLatestEntries = 32;

  @override
  AgentPromptSetImportsState build() => const AgentPromptSetImportsState();

  AgentPromptSetImport? latestFor(String key) => state.latestFor(key);

  void recordImport(String key, AgentPromptSetImport entry) {
    final nextChain =
        state.chain.isNotEmpty &&
            entry.beforeVersion.isNotEmpty &&
            state.chain.last.entry.version == entry.beforeVersion
        ? [...state.chain, AgentPromptSetImportRecord(key, entry)]
        : [AgentPromptSetImportRecord(key, entry)];
    if (nextChain.length > _maxChainDepth) {
      nextChain.removeRange(0, nextChain.length - _maxChainDepth);
    }
    final latest = Map<String, AgentPromptSetImport>.of(state.latestByKey)
      ..remove(key);
    latest[key] = entry;
    if (latest.length > _maxLatestEntries) {
      final chainKeys = {for (final record in nextChain) record.key};
      final evictable = latest.keys
          .where((k) => !chainKeys.contains(k))
          .toList();
      for (final oldKey in evictable) {
        if (latest.length <= _maxLatestEntries) break;
        latest.remove(oldKey);
      }
      while (latest.length > _maxLatestEntries) {
        latest.remove(latest.keys.first);
      }
    }
    state = AgentPromptSetImportsState(
      latestByKey: Map.unmodifiable(latest),
      chain: List.unmodifiable(nextChain),
    );
  }

  void undoComplete(
    String key, {
    required String newDraftVersion,
    required String newContentVersion,
  }) {
    if (state.chain.isEmpty || state.chain.last.key != key) {
      final latest = Map<String, AgentPromptSetImport>.of(state.latestByKey)
        ..remove(key);
      state = AgentPromptSetImportsState(
        latestByKey: Map.unmodifiable(latest),
        chain: state.chain,
      );
      return;
    }
    final popped = state.chain.last;
    final remaining = state.chain.sublist(0, state.chain.length - 1);
    final latest = Map<String, AgentPromptSetImport>.of(state.latestByKey);
    if (remaining.isNotEmpty) {
      final previous = remaining.last;
      if (popped.entry.beforeVersion.isNotEmpty &&
          previous.entry.version == popped.entry.beforeVersion &&
          previous.entry.contentVersion.isNotEmpty &&
          previous.entry.contentVersion == newContentVersion) {
        final rebound = previous.entry.rebindVersion(newDraftVersion);
        remaining[remaining.length - 1] = AgentPromptSetImportRecord(
          previous.key,
          rebound,
        );
        latest[previous.key] = rebound;
      }
    }
    final priorForKey = remaining.where((r) => r.key == key).lastOrNull;
    if (priorForKey != null) {
      latest[key] = priorForKey.entry;
    } else {
      latest.remove(key);
    }
    state = AgentPromptSetImportsState(
      latestByKey: Map.unmodifiable(latest),
      chain: List.unmodifiable(remaining),
    );
  }

  void rollbackComplete(
    String key, {
    required String restoredDraftVersion,
    required String restoredContentVersion,
  }) => undoComplete(
    key,
    newDraftVersion: restoredDraftVersion,
    newContentVersion: restoredContentVersion,
  );
}

/// Container-scoped prompt-set import undo state and reversible chain.
/// Survives widget unmount/remount (e.g. StyleLabWiring route switches) and
/// preserves LIFO undo across cards without ever overwriting intervening edits.
final agentPromptSetImportsProvider =
    NotifierProvider<AgentPromptSetImportsNotifier, AgentPromptSetImportsState>(
      AgentPromptSetImportsNotifier.new,
    );

final agentPromptSetActionsProvider = Provider(
  (ref) => AgentPromptSetActions(ref),
);

/// Shared guarded draft path. The UI never writes providers directly.
class AgentPromptSetActions {
  AgentPromptSetActions(this.ref);
  final Ref ref;

  ImageParams _projectedCardParams(Map<String, dynamic> settings) {
    // Start from stored Full settings. Turbo's fixed 14 steps belong to the
    // request, never to the draft inherited by a card that changes models.
    final controller = ref.read(imageWorkflowControllerProvider.notifier);
    final current = controller.isolatedDraftParams;
    final draftWorkflow = controller.isolatedDraftWorkflow;
    final model = settings['model'] as String? ?? current.model;
    final samplers = Samplers.samplersForModel(
      ImageModels.baseModelForTurboModel(model) ?? model,
    );
    final draft = current.copyWith(
      model: model,
      sampler:
          settings['sampler'] ??
          (samplers.contains(current.sampler)
              ? current.sampler
              : Samplers.kEulerAncestral),
      scale: (settings['cfg_scale'] as num?)?.toDouble() ?? current.scale,
      cfgRescale:
          (settings['cfg_rescale'] as num?)?.toDouble() ?? current.cfgRescale,
      noiseSchedule: settings['noise_schedule'] ?? current.noiseSchedule,
      ucPreset: settings['uc_preset'] ?? current.ucPreset,
      width: settings['width'] ?? current.width,
      height: settings['height'] ?? current.height,
      steps: settings['steps'] ?? current.steps,
      smea: settings['smea'] ?? current.smea,
      smeaDyn: settings['smea_dyn'] ?? current.smeaDyn,
      smeaAuto: settings['smea_auto'] ?? current.smeaAuto,
      nSamples: 1,
    );
    final effective = projectGenerationRequest(
      controller.draftParamsForGeneration(draft),
      draftWorkflow,
      enabled: ref.read(generationImg2ImgEnabledProvider),
    );
    validateAgentRequest(effective);
    return effective;
  }

  int estimateCard(Map<String, dynamic> settings) {
    final effective = _projectedCardParams(settings);
    return readBridgeBilling(ref, effective)['estimated_anlas'] as int;
  }

  /// Validates account, busy state, source requirements, quote stability, and
  /// balance (including network refresh when cached balance is insufficient)
  /// BEFORE importing a card onto the shared workbench draft.
  Future<void> preflightGenerate({
    required Map<String, dynamic> settings,
    required int expectedEstimate,
    required String? expectedAccountId,
    required String expectedEndpoint,
    required String expectedDraftVersion,
    required void Function() check,
    String? ownerKey,
  }) async {
    String currentEndpoint() =>
        jsonEncode(ref.read(naiApiEndpointServiceProvider).current.toJson());

    ({Map<String, dynamic> billing, String? blocked}) evaluate() {
      check();
      final effective = _projectedCardParams(settings);
      if (effective.action != ImageGenerationAction.generate &&
              effective.sourceImage == null ||
          effective.action == ImageGenerationAction.infill &&
              effective.maskImage == null) {
        throw const NaiAgentToolError(
          'source_missing',
          'This image action requires a source image and, for infill, a mask',
        );
      }
      final billing = readBridgeBilling(ref, effective);
      final auth = ref.read(authNotifierProvider);
      if (auth.accountId != expectedAccountId ||
          currentEndpoint() != expectedEndpoint ||
          ref.read(bridgeDraftVersionProvider) != expectedDraftVersion ||
          billing['estimated_anlas'] != expectedEstimate) {
        throw const NaiAgentToolError(
          'quote_changed',
          'Review the refreshed card before generating',
        );
      }
      String? blocked;
      if (!auth.isAuthenticated || auth.accountId == null) {
        blocked = 'account_unavailable';
      } else if (billing['balance_anlas'] == null) {
        blocked = 'balance_unavailable';
      } else if ((billing['estimated_anlas'] as int) < 0) {
        blocked = 'invalid_price';
      } else if ((billing['balance_anlas'] as int) <
          (billing['estimated_anlas'] as int)) {
        blocked = 'insufficient_balance';
      } else if (naiAgentGenerationBusy(ref, excludePromptSetKey: ownerKey)) {
        blocked = 'busy';
      }
      return (billing: billing, blocked: blocked);
    }

    var result = evaluate();
    if (result.blocked == 'insufficient_balance') {
      await refreshBalanceBeforeBlocking(ref);
      result = evaluate();
    }
    if (result.blocked != null) {
      throw NaiAgentToolError(
        result.blocked!,
        'Generation is not ready: ${result.blocked}',
      );
    }
  }

  Map<String, dynamic> merged(Map<String, dynamic> set, int index) {
    final item = (set['items'] as List)[index] as Map;
    final shared = set['shared'] as Map?;
    if (shared == null) {
      return {
        'prompt': item['main'] ?? '',
        'negative_prompt': item['negative'] ?? '',
        'characters': (item['characters'] as List? ?? const []).cast<String>(),
      };
    }
    final chars = (shared['characters'] as List? ?? []).cast<String>();
    final additions = (item['characters'] as List? ?? []).cast<String>();
    return {
      'prompt': mergeAgentPrompt(
        shared['main'] as String? ?? '',
        item['main'] as String? ?? '',
      ),
      'negative_prompt': mergeAgentPrompt(
        shared['negative'] as String? ?? '',
        '',
      ),
      'characters': [
        for (var j = 0; j < chars.length; j++)
          mergeAgentPrompt(chars[j], j < additions.length ? additions[j] : ''),
      ],
    };
  }

  Future<AgentPromptSetImport?> importItem(
    AgentWorkspace workspace,
    Map<String, dynamic> set,
    int index,
    void Function(String) toast, {
    void Function()? check,
    bool includeSettings = false,
    String? ownerKey,
    String? expectedDraftVersion,
  }) async {
    void guard() {
      check?.call();
      if (naiAgentGenerationBusy(ref, excludePromptSetKey: ownerKey)) {
        throw const NaiAgentToolError(
          'busy',
          'Generation is active; draft was not changed',
        );
      }
    }

    guard();
    final beforeVersion = ref.read(bridgeDraftVersionProvider);
    if (expectedDraftVersion != null &&
        expectedDraftVersion.isNotEmpty &&
        beforeVersion != expectedDraftVersion) {
      return null;
    }
    // A temporary upscale owns its displayed image size. Undo must recover
    // the sidebar size that was used for the card estimate.
    final before = readBridgeDraft(
      ref,
      imageOverride: ref
          .read(imageWorkflowControllerProvider.notifier)
          .isolatedDraftParams,
    );
    final originalCharacters = ref.read(characterPromptNotifierProvider);
    CharacterPromptConfig? nextCharacters;
    final patch = merged(set, index);
    final prompts = patch.remove('characters') as List<String>;
    final item = (set['items'] as List)[index] as Map;
    final independent = set['shared'] == null;
    if (includeSettings && item['generation'] != null) {
      patch.addAll(Map<String, dynamic>.from(item['generation']));
    }
    final model = ModelSpecs.of(
      patch['model'] as String? ??
          ref.read(generationParamsNotifierProvider).model,
    );
    final allowed = model.characterPrompts ? model.maxCharacters : 0;
    final positions = effectiveAgentPromptSetPositions(
      set['shared'] as Map? ?? item,
      item,
    );
    // V4/V4.5 accept coordinates too; freeformCharacterPosition is V5-only.
    final importPositions =
        model.isV4OrLater && positions.take(allowed).any((p) => p != null);
    if (prompts.isNotEmpty && allowed == 0) {
      toast(currentL10n.ag_psNoCharacters);
    } else if (prompts.length > allowed) {
      toast(currentL10n.ag_psTooManyCharacters(allowed));
    }
    if (independent) {
      final custom =
          model.isV4OrLater && (item['use_coords'] as bool? ?? importPositions);
      final negatives = item['character_negatives'] as List? ?? const [];
      patch['use_coords'] = custom;
      patch['characters'] = [
        for (final (j, prompt) in prompts.take(allowed).indexed)
          {
            'prompt': prompt,
            'uc': negatives.elementAtOrNull(j) ?? '',
            if (custom && positions[j] != null) ...{
              'x': positions[j]!.x,
              'y': positions[j]!.y,
            },
          },
      ];
    } else if (prompts.isNotEmpty && allowed > 0) {
      final chars = agentMaps(
        before.fields['characters'],
      ).map((c) => Map<String, dynamic>.of(c)).toList();
      for (var j = 0; j < prompts.length && j < allowed; j++) {
        if (j >= chars.length) {
          chars.add({'id': const Uuid().v4(), 'prompt': '', 'uc': ''});
        }
        chars[j]['prompt'] = prompts[j];
      }
      patch['characters'] = chars;
      nextCharacters = originalCharacters.copyWith(
        globalAiChoice: importPositions
            ? false
            : originalCharacters.globalAiChoice,
        characters: [
          for (var j = 0; j < chars.length; j++)
            _importCharacter(
              j < originalCharacters.characters.length
                  ? originalCharacters.characters[j]
                  : CharacterPrompt(id: chars[j]['id'] as String),
              j < prompts.length && j < allowed
                  ? prompts[j]
                  : originalCharacters.characters[j].prompt,
              importPositions && j < allowed && j < positions.length
                  ? positions[j]
                  : null,
              custom: importPositions,
            ),
        ],
      );
      if (importPositions) {
        patch['use_coords'] = true;
        nextCharacters = nextCharacters.normalizeCustomPositions();
        // Carry normalization into generation params too, not only the UI.
        for (var j = 0; j < chars.length; j++) {
          final position = nextCharacters.characters[j].customPosition;
          if (position != null) {
            chars[j]['x'] = position.column;
            chars[j]['y'] = position.row;
          }
        }
      }
    }
    validateAgentPatch(patch, current: before.fields);
    final ok = await guardedAgentUndo(
      expected: beforeVersion,
      version: () {
        guard();
        return ref.read(bridgeDraftVersionProvider);
      },
      backup: () async {
        await backupBridgeDraft(workspace.agentDirectory, before);
      },
      apply: () {
        final applied = ref.read(bridgeDraftWriterProvider)(patch);
        if (applied.contains('width') || applied.contains('height')) {
          ref
              .read(imageWorkflowControllerProvider.notifier)
              .markDraftSizeOverridden(
                width: applied.contains('width'),
                height: applied.contains('height'),
              );
        }
        if (nextCharacters case final config?) {
          ref
              .read(characterPromptNotifierProvider.notifier)
              .restoreAgentSnapshot(config);
        }
      },
    );
    if (!ok) return null;
    final version = ref.read(bridgeDraftVersionProvider);
    final contentVersion = ref
        .read(bridgeDraftBaseSnapshotProvider)
        .acknowledgementVersion;
    final backup =
        jsonDecode(jsonEncode(before.toJson())) as Map<String, dynamic>;
    final params = {
      ...patch.keys.where(promptCardGenerationKeys.contains),
      if (patch.containsKey('model')) 'sampler',
    };
    return AgentPromptSetImport(
      index,
      [
        if (params.isNotEmpty)
          AgentDiffRestore(
            id: 'prompt-set/${set['set_id']}/params',
            version: version,
            backup: backup,
            field: 'params',
            params: params.toList(),
          ),
        for (final field in patch.keys.where((key) => !params.contains(key)))
          AgentDiffRestore(
            id: 'prompt-set/${set['set_id']}/$field',
            version: version,
            backup: backup,
            field: field,
          ),
      ],
      cardId: item['card_id'] as String?,
      beforeVersion: beforeVersion,
      contentVersion: contentVersion,
    );
  }

  CharacterPrompt _importCharacter(
    CharacterPrompt original,
    String prompt,
    AgentPromptSetPosition? position, {
    required bool custom,
  }) => position == null
      ? original.copyWith(
          prompt: prompt,
          positionMode: custom && original.customPosition != null
              ? CharacterPositionMode.custom
              : original.positionMode,
        )
      : original.copyWith(
          prompt: prompt,
          positionMode: CharacterPositionMode.custom,
          customPosition: CharacterPosition(
            mode: CharacterPositionMode.custom,
            column: position.x,
            row: position.y,
          ),
        );

  Future<void> saveBlock(Map<String, dynamic> set, {int? index}) async {
    final atoms = [
      if (index != null)
        merged(set, index)['prompt'] as String
      else
        for (var i = 0; i < (set['items'] as List).length; i++)
          merged(set, i)['prompt'] as String,
    ];
    await ref.read(promptBlockLibraryNotifierProvider.future);
    await ref
        .read(promptBlockLibraryNotifierProvider.notifier)
        .createBlock(
          title:
              (index == null ? set['title'] : set['items'][index]['title'])
                  as String,
          content: atoms.join(', '),
          atoms: atoms,
          folderId: null,
        );
  }

  String copyText(Map<String, dynamic> set, int index) {
    final item = (set['items'] as List)[index] as Map;
    final value = merged(set, index);
    final chars = value['characters'] as List<String>;
    final positions = effectiveAgentPromptSetPositions(
      set['shared'] as Map? ?? item,
      item,
    );
    String coordinates(int j) {
      final p = item['use_coords'] == false ? null : positions[j];
      return p == null
          ? ''
          : ' @ (${p.x.toStringAsFixed(2)}, ${p.y.toStringAsFixed(2)})';
    }

    final negatives = item['character_negatives'] as List? ?? const [];
    String character(int j) {
      return [
        '[character ${j + 1}] ${chars[j]}${coordinates(j)}',
        if (negatives.elementAtOrNull(j) case final String uc
            when uc.isNotEmpty)
          '[character ${j + 1} negative] $uc',
      ].join('\n');
    }

    return '# ${index + 1}. ${(set['items'] as List)[index]['title']}\n${value['prompt']}\n${[for (var j = 0; j < chars.length; j++) character(j)].join('\n')}\n[negative] ${value['negative_prompt']}';
  }

  Future<void> copy(Map<String, dynamic> set, int? index) => Clipboard.setData(
    ClipboardData(
      text: index == null
          ? [
              for (var i = 0; i < (set['items'] as List).length; i++)
                copyText(set, i),
            ].join('\n\n')
          : copyText(set, index),
    ),
  );
}

/// Separate binding for idle UI actions, still owned by the current chat.
/// Approval has no dependency on a running Pi turn, and stays alive across
/// sidebar/route rebuilds so in-flight card generations finish and persist.
final agentPromptSetGenerationProvider =
    Provider.family<NaiAgentGenerationTools, (String, String, String)>((
      ref,
      key,
    ) {
      var alive = true;
      ref.onDispose(() => alive = false);
      return bindNaiAgentGeneration(
        ref,
        Directory(key.$1),
        NaiAgentConversationOwner(key.$2, key.$3),
        () => naiAgentGenerationBusy(ref, includePromptSetBusy: false),
        () => alive,
        isolateTemporaryTool: true,
        completed: (result, produced) async {
          if (result['status'] != 'completed') return result;
          final records = <Map<String, dynamic>>[];
          for (final image in produced) {
            final path = await AgentWorkspaceFiles(Directory(key.$1)).export(
              'prompt-set.png',
              image.bytes,
              () {
                if (!alive) {
                  throw const NaiAgentToolError(
                    'closed',
                    'Conversation closed',
                  );
                }
              },
            );
            records.add({
              'image_id': image.id,
              'path': path,
              'width': image.width,
              'height': image.height,
            });
          }
          return {...result, 'images': records};
        },
      );
    });

Future<void> recordAgentPromptSetImages({
  required AgentWorkspace workspace,
  required String setId,
  required int index,
  String? cardId,
  required Map<String, dynamic> result,
  required void Function() check,
}) async {
  if (result['status'] != 'completed') {
    if (result['status'] == 'cancelled') return;
    throw NaiAgentToolError(
      'generation_failed',
      result['error'] as String? ?? currentL10n.naiAgent_error,
    );
  }
  final images = <Map<String, dynamic>>[];
  for (final image in agentMaps(result['images'])) {
    final path = image['path'];
    if (path is! String || path.isEmpty) continue;
    check();
    // Native paths may live outside the workspace. Persist a workspace-owned
    // byte copy so previews remain safe and survive history/cache eviction.
    // The UI generation binding exported these through the workspace guard.
    await AgentWorkspaceFiles(workspace.directory).read(path);
    final relative = path;
    images.add({
      if (image['image_id'] != null) 'image_id': image['image_id'],
      'path': relative,
      if (image['width'] != null) 'width': image['width'],
      if (image['height'] != null) 'height': image['height'],
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }
  check();
  if (images.isNotEmpty) {
    await NaiAgentPromptSets(
      workspace.agentDirectory,
    ).appendImages(setId, index, images, cardId: cardId);
  }
}
