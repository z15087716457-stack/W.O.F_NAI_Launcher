import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/nai_agent/studio_tools.dart';
import '../../../core/nai_agent/studio_operations.dart';
import '../../../core/nai_agent/studio_result.dart';
import '../../../core/services/prompt_token_counter_service.dart';
import '../../../data/providers/auth_provider.dart';
import '../../../core/nai_agent/vision_access.dart';
import '../../../core/nai_agent/generation_tools.dart';
import '../../../core/nai_agent/prompt_set_tools.dart';
import '../../../core/rag/rag_settings.dart';
import '../../../data/models/image/image_params.dart';
import '../image_generation_provider.dart';
import '../generation/preview_selection_provider.dart';
import '../krita/bridge_draft_snapshot.dart';
import '../krita/bridge_draft_writer.dart';
import '../../router/app_router.dart';
import 'nai_agent_knowledge_tools.dart';
import 'nai_agent_snapshot_binding.dart';
import 'nai_agent_block_binding.dart';
import 'nai_agent_generation_binding.dart';
import 'nai_agent_source_generation_binding.dart';
import 'nai_agent_image_tool_binding.dart';
import 'nai_agent_gallery_binding.dart';
import 'nai_agent_online_gallery.dart';
import 'nai_agent_search_binding.dart';
import 'nai_agent_reference_binding.dart';
import 'nai_agent_reference_library_binding.dart';
import 'nai_agent_settings_binding.dart';
import 'nai_agent_wiki_images.dart';
import '../prompt_block_library_provider.dart';
import '../rag_provider.dart';

/// Explicit dependencies supplied by the workspace/session owner (stage C/D).
typedef NaiAgentStudioFactory =
    NaiAgentStudioTools Function(
      Directory workspace,
      Directory data,
      bool allowsImages, {
      NaiAgentVisionAccess visionAccess,
      NaiAgentConversationOwner? owner,
    });

final naiAgentStudioFactoryProvider = Provider<NaiAgentStudioFactory>((ref) {
  var alive = true;
  final externalPages = <(String, String, String?), StudioResultPages>{};
  ref.onDispose(() => alive = false);
  return (
    workspace,
    data,
    allowsImages, {
    visionAccess = const NaiAgentVisionAccess(),
    owner,
  }) {
    NaiAgentImage? image(String id) {
      if (id.startsWith('online:')) return null;
      if (id.startsWith('draft:')) {
        final params = ref.read(generationParamsNotifierProvider);
        final match = RegExp(r'^draft:(vibe|precise):(\d+)$').firstMatch(id);
        final index = match == null ? null : int.tryParse(match[2]!);
        final bytes = switch (id) {
          'draft:source' => params.sourceImage,
          'draft:mask' => params.maskImage,
          _
              when match?[1] == 'vibe' &&
                  index != null &&
                  index < params.vibeReferencesV4.length =>
            params.vibeReferencesV4[index].rawImageData ??
                params.vibeReferencesV4[index].thumbnail,
          _
              when match?[1] == 'precise' &&
                  index != null &&
                  index < params.preciseReferences.length =>
            params.preciseReferences[index].image,
          _ => null,
        };
        return bytes == null ? null : NaiAgentImage(id: id, bytes: bytes);
      }
      final state = ref.read(imageGenerationNotifierProvider);
      final images = [...state.mergedPanelImages, ...state.displayImages];
      final actualId = id == 'selected'
          ? ref.read(generationPreviewSelectionProvider)
          : id;
      final selected = images
          .where((image) => image.id == actualId)
          .firstOrNull;
      return selected == null
          ? null
          : NaiAgentImage(
              id: selected.id,
              bytes: selected.bytes,
              metadata: selected.metadata?.toJson(),
            );
    }

    bool busy() => naiAgentGenerationBusy(ref);
    final snapshots = bindNaiAgentSnapshots(ref, workspace, busy, () => alive);
    late final NaiAgentStudioTools studio;
    final blocks = bindNaiAgentBlocks(
      ref,
      workspace,
      busy,
      () => alive,
      loadImage: (params, token) => studio.loadImage(params, token),
    );
    final settings = bindNaiAgentSettings(ref, workspace, () => alive);
    final online = NaiAgentOnlineGallery(ref, workspace, () => alive);
    final wikiImages = NaiAgentWikiImages(ref, () => alive);
    final gallery = NaiAgentGalleryBinding(
      ref,
      () => alive,
      workspace: workspace,
      isBusy: busy,
      owner: owner,
    );
    final search = NaiAgentSearchBinding(
      ref,
      workspace,
      (params, token) => studio.loadImage(params, token),
      () => alive,
    );
    final references = NaiAgentReferenceBinding(
      ref,
      workspace,
      (params, token) => studio.loadImage(params, token),
      busy,
      () => alive,
    );
    final referenceLibrary = NaiAgentReferenceLibraryBinding(
      ref,
      workspace,
      references,
      (params, token) => studio.loadImage(params, token),
      busy,
      () => alive,
    );
    final generation = owner == null
        ? null
        : bindNaiAgentGeneration(ref, workspace, owner, busy, () => alive);
    final imageTools = NaiAgentImageToolBinding(
      ref,
      workspace,
      (params, token) => studio.loadImage(params, token),
      busy,
      () => alive,
      owner: owner,
    );
    final sourceGeneration = owner == null
        ? null
        : NaiAgentSourceGenerationBinding(
            ref,
            workspace,
            owner,
            (params, token) => studio.loadImage(params, token),
            busy,
            () => alive,
          );
    final localPages = StudioResultPages();
    studio = NaiAgentStudioTools(
      operations: owner == null
          ? null
          : StudioOperations(
              data,
              owner.workspaceId,
              owner.chatId,
              account: () => ref.exists(authNotifierProvider)
                  ? ref.read(authNotifierProvider).accountId
                  : null,
            ),
      pageStore: (token) {
        if (!token.external || owner == null) return localPages;
        final key = (owner.workspaceId, owner.chatId, token.accessScope);
        if (!externalPages.containsKey(key) && externalPages.length >= 16) {
          externalPages.remove(externalPages.keys.first);
        }
        return externalPages.putIfAbsent(key, StudioResultPages.new);
      },
      workspaceDirectory: workspace,
      allowsImages: allowsImages,
      visionAccess: visionAccess,
      isAlive: () => alive,
      legacyImageChannel: imageTools.legacyChannel,
      referenceState: references.summary,
      domainTools: {
        'prompt_set': NaiAgentPromptSets(data, chatId: owner?.chatId).execute,
        'settings_read': settings.read,
        'settings_update': settings.update,
        'image_local': imageTools.local,
        'image_cloud': imageTools.cloud,
        if (sourceGeneration != null)
          'image_generate': sourceGeneration.execute,
        'gallery_query': gallery.query,
        'online_gallery': online.execute,
        'studio_search': search.search,
        'gallery_manage': gallery.manage,
        'gallery_collections': gallery.manage,
        'gallery_files': gallery.manage,
        'reference_manage': references.execute,
        'reference_library': referenceLibrary.execute,
        if (generation != null) ...{
          'generation_prepare': (params, token) async {
            await ref.read(promptBlockLibraryNotifierProvider.future);
            return generation.prepare(params, token);
          },
          'generation_run': generation.run,
          'generation_cancel': generation.cancel,
        },
        'block_query': blocks.query,
        'block_manage': blocks.manage,
        'block_library': blocks.manage,
        'block_organize': blocks.manage,
        'snapshot': (params, cancellation) async {
          if (params['action'] == 'save' || params['action'] == 'load') {
            await ref.read(promptBlockLibraryNotifierProvider.future);
            cancellation.check();
          }
          return snapshots.execute(params, cancellation);
        },
        for (final entry in naiAgentKnowledgeTools(
          ref,
          images: wikiImages,
        ).entries)
          entry.key: (params, cancellation) =>
              entry.value(entry.key, params, cancellation),
      },
      readDraft: () => readBridgeDraft(ref),
      readSummary: (draft) {
        // Context reads must not create the controller: its build starts RAG.
        final settings = ref.exists(ragSettingsProvider)
            ? ref.read(ragSettingsProvider)
            : null;
        final rag = ref.exists(ragControllerProvider)
            ? ref.read(ragControllerProvider)
            : null;
        final gpuBusy =
            rag != null && ref.read(ragControllerProvider.notifier).isGpuBusy;
        final searchStatus = <String, String>{};
        final searchIndexErrors = <String, String>{};
        for (final source in const [
          RagSource.gallery,
          RagSource.tags,
          RagSource.wiki,
          RagSource.blocks,
        ]) {
          if (settings == null) {
            searchStatus[source.name] = 'unknown';
          } else if (!settings.enabled) {
            searchStatus[source.name] = 'disabled';
          } else if (rag == null) {
            searchStatus[source.name] = 'unknown';
          } else {
            final status = rag.forSource(source);
            if (status.indexError case final error?) {
              searchIndexErrors[source.name] = error;
            }
            searchStatus[source.name] = switch (status) {
              _
                  when gpuBusy ||
                      status.suspended ||
                      status.error == 'resource_busy' =>
                'busy',
              _ when rag.initializing => 'unknown',
              _
                  when status.error != null &&
                      (status.indexed == 0 ||
                          status.error != status.indexError) =>
                'error',
              _ when !status.hasIndexStatus => 'unknown',
              _ when status.indexed == 0 =>
                status.busy ? 'busy' : 'not_indexed',
              _
                  when status.partial ||
                      status.busy ||
                      !status.complete ||
                      status.indexError != null =>
                'partial',
              _ => 'ready',
            };
          }
        }
        final state = ref.read(imageGenerationNotifierProvider);
        final imageParams = ref.read(generationParamsNotifierProvider);
        final selected = image('selected');
        return {
          'search': searchStatus,
          if (searchIndexErrors.isNotEmpty)
            'search_index_errors': searchIndexErrors,
          'search_hint': [
            'Use tag_query for known English names/aliases (contains=true for name fragments); '
                'optionally use tag_related for complementary tags or variants when exploring '
                'visual details. Use a few specific seeds in tags, limit 1–50, and pass '
                'existing prompt tags in exclude. Skip it when the idea is already clear.',
            if (searchStatus.containsValue('ready') ||
                searchStatus.containsValue('partial'))
              'Use studio_search only in ready/partial sources: source=tags for descriptions, '
                  'unknown tag names or unresolved literal lookup; other sources for '
                  'natural-language or similarity lookup. Partial covers indexed items only.',
          ].join(' '),
          'page': ref.exists(appRouterProvider)
              ? ref
                    .read(appRouterProvider)
                    .routeInformationProvider
                    .value
                    .uri
                    .path
              : null,
          'generation': {
            'active': state.isGenerating,
            'status': state.status.name,
            'native_generation_id': state.generationRunId,
            'owned_run_id': generation?.activeId,
            'owned_source_run_id': sourceGeneration?.activeId,
            'progress': state.progress,
            'current_image': state.currentImage,
            'total_images': state.totalImages,
          },
          'selection_scope': 'generation_canvas',
          'selected_image': selected == null ? null : {'image_id': selected.id},
          'draft_summary': {
            for (final field in [
              'model',
              'width',
              'height',
              'steps',
              'sampler',
            ])
              field: draft.fields[field],
            'prompt_length': (draft.fields['prompt'] as String).length,
            'negative_prompt_length':
                (draft.fields['negative_prompt'] as String).length,
            'character_count': (draft.fields['characters'] as List).length,
          },
          'model_constraints': {
            ...imageParams.modelSpec.requestConstraints,
            'editor_character_slots': imageParams.modelSpec.maxCharacters,
            'local_prompt_token_budget':
                PromptTokenCounterService.tokenLimitForModel(imageParams.model),
            if (!imageParams.modelSpec.customNegativePrompt)
              'custom_negative_ignored': true,
          },
        };
      },
      isGenerating: busy,
      backupDraft: (draft) => backupBridgeDraft(data, draft),
      writeDraft: ref.read(bridgeDraftWriterProvider),
      readImage: image,
      loadImageById: (id, token, {preview = false}) => id.startsWith('online:')
          ? online.loadImage(id, token, preview: preview)
          : id.startsWith('wiki:')
          ? wikiImages.load(id, token)
          : id.startsWith('reference:')
          ? referenceLibrary.loadLibraryImage(id, token)
          : gallery.loadImage(id, token),
    );
    return studio;
  };
});
