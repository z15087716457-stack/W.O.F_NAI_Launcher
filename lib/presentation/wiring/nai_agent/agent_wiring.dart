import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:super_clipboard/super_clipboard.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/nai_api_endpoint_service.dart';
import '../../../core/nai_agent/agent_block_text.dart';
import '../../../core/nai_agent/agent_tool.dart';
import '../../../core/nai_agent/attachment_image.dart';
import '../../../core/nai_agent/attachment_manifest.dart';
import '../../../core/nai_agent/block_tools.dart';

import '../../../data/services/nai_agent/agent_workspace_store.dart' as store;
import '../../../core/utils/file_explorer_utils.dart';
import '../../../core/utils/file_name_sanitizer.dart';
import '../../../core/utils/localization_extension.dart';
import '../../prompt_assistant/models/prompt_assistant_models.dart';
import '../../prompt_assistant/models/prompt_task_definitions.dart';
import '../../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../../../data/providers/auth_provider.dart';
import '../../providers/director_tools_notifier.dart';
import '../../providers/generation/cloud_upscale_provider.dart';
import '../../providers/generation/image_workflow_controller.dart';
import '../../providers/generation/local_upscale_provider.dart';
import '../../providers/generation/preview_selection_provider.dart';
import '../../providers/image_generation_provider.dart';
import '../../providers/krita/bridge_draft_snapshot.dart';
import '../../providers/nai_agent/nai_agent_generation_approvals.dart';
import '../../providers/nai_agent/nai_agent_image_approvals.dart';
import '../../providers/nai_agent/nai_agent_model_provider.dart';
import '../../providers/tips_provider.dart';
import '../../providers/nai_agent/nai_agent_chatgpt_provider.dart';
import '../../providers/nai_agent/nai_agent_questions.dart';
import '../../providers/nai_agent/nai_agent_quick_messages.dart';
import '../../providers/nai_agent/nai_agent_skills_provider.dart';
import '../../providers/nai_agent/nai_agent_commands_provider.dart';
import '../../providers/nai_agent/nai_agent_window_controller.dart';
import '../../providers/nai_agent/nai_agent_workspace_controller.dart';
import '../../providers/nai_agent/nai_agent_workspace_provider.dart';
import '../../providers/pill_workspace_provider.dart';
import '../../providers/prompt_block_library_provider.dart';
import '../../providers/style_explore/explore_run_provider.dart';
import '../../providers/subscription_provider.dart';
import '../../router/app_router.dart';
import '../../ui/agent/agent_contract.dart';
import '../../ui/agent/agent_panel.dart';
import '../../ui/agent/agent_pages.dart';
import '../../ui/settings/settings_dialog_kit.dart';
import '../../utils/dropped_file_reader.dart';
import '../../utils/nai_agent_file_link.dart';
import '../../utils/nai_agent_image_reader.dart';
import '../../widgets/common/app_toast.dart';
import '../../widgets/common/draggable_memory_image.dart';
import '../../widgets/common/precise_reference_type_dialog.dart';
import '../../widgets/drop/image_destination_dialog.dart';
import '../../widgets/drop/global_drop_handler.dart';
import '../../widgets/nai_agent/nai_agent_image_input.dart';
import '../blocks_preferences.dart';
import '../image_viewer_generation_target.dart';
import 'agent_context.dart';
import 'agent_diff_undo.dart';
import 'agent_settings_undo.dart';
import 'agent_gallery_undo.dart';
import 'agent_image_info.dart';
import 'agent_image_actions.dart';
import 'agent_quick.dart';
import 'agent_pending_mapper.dart';
import 'agent_resources.dart';
import 'agent_thread_mapper.dart';
import 'agent_toggle_wiring.dart';
import 'agent_history_mapper.dart';
import '../../../core/nai_agent/prompt_set_tools.dart';
import 'agent_prompt_set_actions.dart';
import 'agent_prompt_set_mapper.dart';

/// The only provider-aware adapter for the sidebar. The controller and Dart
/// paid gates retain ownership; AgentPanel receives read-only projections.
final _agentMentionThumbs = Expando<ImageProvider>();

ImageProvider _agentMentionThumb(Uint8List bytes) => bytes.isEmpty
    ? MemoryImage(bytes)
    : _agentMentionThumbs[bytes] ??= ResizeImage(
        MemoryImage(bytes),
        width: 256,
        height: 256,
        policy: ResizeImagePolicy.fit,
      );

class AgentWiring extends ConsumerStatefulWidget {
  const AgentWiring({super.key});
  @override
  ConsumerState<AgentWiring> createState() => _AgentWiringState();
}

class _AgentWiringState extends ConsumerState<AgentWiring>
    with WidgetsBindingObserver {
  late final _resources = AgentResources(
    _resourceChanged,
    onRulesChanged: _rulesChanged,
  );
  late final _mapper = AgentThreadMapper(_resources);
  final _readingTargets = <AgentChatRuntime>{};
  var _revision = 0;
  AgentThreadMapping? _mapping;
  List<Map<String, dynamic>>? _historyIndexSource;
  (String, Locale)? _historyIndexContext;
  List<AgentHistoryEntry> _historyIndex = const [];
  List<AgentTurn>? _historyTurnsSource;
  (int, Locale)? _historyTurnsContext;
  List<AgentHistoryEntry> _historyEntries = const [];
  Object? _blockMentionsLib;
  List<String>? _blockMentionsRecent;
  List<AgentMention> _blockMentions = const [];
  final _recentImages = <String, AgentImage>{};

  String _promptKey(AgentChatRuntime r, String id) =>
      '${r.workspace.id}/${r.chat.id}/$id';

  Future<bool> _promptAction(
    AgentChatRuntime r,
    String id,
    int index,
    AgentPromptSetAction action, [
    String? cardId,
    AgentPromptSet? displayed,
  ]) async {
    final key = _promptKey(r, id);
    final service = ref.read(agentPromptSetActionsProvider);
    final busyNotifier = ref.read(agentPromptSetBusyProvider.notifier);
    final importsNotifier = ref.read(agentPromptSetImportsProvider.notifier);
    void toast(String text) {
      if (mounted) AppToast.info(context, text);
    }

    if (action == AgentPromptSetAction.undo) {
      if (busyNotifier.state.isNotEmpty) return false;
      final entry = importsNotifier.latestFor(key);
      if (entry == null ||
          !service.ref
              .read(agentPromptSetImportsProvider)
              .canUndo(key, service.ref.read(bridgeDraftVersionProvider))) {
        return false;
      }
      // Lock the shared workbench via draftBusy only; never show the
      // generating placeholder (busyIndex) during an undo.
      busyNotifier.state = {...busyNotifier.state, key: ''};
      try {
        final ok = await service.ref
            .read(agentDiffUndoProvider)
            .restoreAll(entry.restores, r.workspace.agentDirectory);
        if (ok) {
          importsNotifier.undoComplete(
            key,
            newDraftVersion: service.ref.read(bridgeDraftVersionProvider),
            newContentVersion: service.ref
                .read(bridgeDraftBaseSnapshotProvider)
                .acknowledgementVersion,
          );
          if (mounted) setState(() => _revision++);
        }
        return ok;
      } finally {
        try {
          final next = Map<String, String>.of(busyNotifier.state)..remove(key);
          busyNotifier.state = next;
        } catch (_) {
          // ProviderContainer already disposed during teardown.
        }
        if (mounted) setState(() => _revision++);
      }
    }

    final generating = action == AgentPromptSetAction.generate;
    final mutating =
        action == AgentPromptSetAction.import ||
        action == AgentPromptSetAction.importWithParams ||
        generating;
    if (mutating) {
      if (busyNotifier.state.isNotEmpty) return false;
      // Reserve the shared workbench lock synchronously before any async IO so
      // two prompt-set cards (or duplicate clicks) can never interleave.
      // Only `generate` sets a non-empty cardId for `busyIndex`; imports lock
      // solely via `draftBusy` (empty string maps to `busyIndex == null`).
      busyNotifier.state = {
        ...busyNotifier.state,
        key: generating ? (cardId ?? '') : '',
      };
    } else if (busyNotifier.state.containsKey(key)) {
      return false;
    }

    try {
      // Snapshot the draft version and billing target BEFORE the first async
      // `set.read(id)` and inside try/finally so setup errors never leak busy.
      final draftVersionBefore = mutating
          ? service.ref.read(bridgeDraftVersionProvider)
          : '';
      final account = generating
          ? service.ref.read(authNotifierProvider).accountId
          : null;
      String endpoint() => jsonEncode(
        service.ref.read(naiApiEndpointServiceProvider).current.toJson(),
      );
      final target = generating ? endpoint() : '';
      final shownPrice = displayed?.items
          .elementAtOrNull(index)
          ?.estimatedAnlas;
      Future<bool> refreshCard() async {
        if (mounted) await _resources.reloadPromptSet(r.workspace, id);
        if (mounted) setState(() => _revision++);
        return true;
      }

      final set = await NaiAgentPromptSets(r.workspace.agentDirectory).read(id);
      if (set != null && cardId != null && cardId.isNotEmpty) {
        index = (set['items'] as List).indexWhere(
          (item) => item['card_id'] == cardId,
        );
      }
      if (!mounted ||
          !identical(controller.selected, r) ||
          set == null ||
          index < 0 ||
          index >= (set['items'] as List).length) {
        return false;
      }
      final settings =
          (set['items'][index]['generation'] as Map?)
              ?.cast<String, dynamic>() ??
          const <String, dynamic>{};
      int? estimate;
      if (generating) {
        try {
          estimate = service.estimateCard(settings);
        } on NaiAgentToolError {
          estimate = null;
        }
        if (estimate == null || estimate < 0) {
          toast(context.l10n.ag_gateChanged);
          return await refreshCard();
        }
        if (account != service.ref.read(authNotifierProvider).accountId ||
            target != endpoint() ||
            displayed != null &&
                (displayed.revision != set['revision'] ||
                    shownPrice != estimate)) {
          return await refreshCard();
        }
      }
      switch (action) {
        case AgentPromptSetAction.import:
        case AgentPromptSetAction.importWithParams:
        case AgentPromptSetAction.generate:
          final token = NaiAgentCancellation();
          final generation = generating
              ? service.ref.read(
                  agentPromptSetGenerationProvider((
                    r.workspace.directory.path,
                    r.workspace.id,
                    r.chat.id,
                  )),
                )
              : null;
          final blockLibraryFuture = generating
              ? service.ref.read(promptBlockLibraryNotifierProvider.future)
              : null;
          if (generating) {
            final resolvedCardId =
                set['items'][index]['card_id'] as String? ?? '';
            if (busyNotifier.state[key] != resolvedCardId) {
              busyNotifier.state = {...busyNotifier.state, key: resolvedCardId};
            }
          }
          try {
            if (generating) {
              await service.preflightGenerate(
                settings: settings,
                expectedEstimate: estimate!,
                expectedAccountId: account,
                expectedEndpoint: target,
                expectedDraftVersion: draftVersionBefore,
                check: token.check,
                ownerKey: key,
              );
              if (!mounted || !identical(controller.selected, r)) {
                return false;
              }
            }
            final imported = await service.importItem(
              r.workspace,
              set,
              index,
              toast,
              includeSettings: action != AgentPromptSetAction.import,
              check: token.check,
              ownerKey: key,
              expectedDraftVersion: draftVersionBefore,
            );
            if (imported == null) return false;
            importsNotifier.recordImport(key, imported);
            if (mounted) setState(() => _revision++);
            if (generation != null) {
              var admitted = false;
              token.recordProgress = (_) {
                admitted = true;
                return Future<void>.value();
              };
              final Map<String, dynamic> response;
              try {
                token.check();
                await blockLibraryFuture;
                response = await generation.requestUserGeneration(
                  token,
                  expected: (
                    estimate: estimate!,
                    accountId: account,
                    endpoint: target,
                    draftVersion: imported.version,
                  ),
                );
              } catch (_) {
                // Pre-admission failure: atomically roll back the just-imported
                // draft ONLY if start() has not admitted a generation and no
                // newer edit has changed the draft version. Use container-scoped
                // service.ref so widget unmount mid-flight never skips rollback.
                if (!admitted) {
                  try {
                    if (service.ref.read(bridgeDraftVersionProvider) ==
                        imported.version) {
                      final rolledBack = await service.ref
                          .read(agentDiffUndoProvider)
                          .restoreAll(
                            imported.restores,
                            r.workspace.agentDirectory,
                          );
                      if (rolledBack) {
                        importsNotifier.rollbackComplete(
                          key,
                          restoredDraftVersion: service.ref.read(
                            bridgeDraftVersionProvider,
                          ),
                          restoredContentVersion: service.ref
                              .read(bridgeDraftBaseSnapshotProvider)
                              .acknowledgementVersion,
                        );
                      }
                    }
                  } catch (_) {
                    // Ignore rollback errors if container was disposed.
                  }
                }
                rethrow;
              }
              if (agentMap(response['details'])['status'] == 'cancelled' &&
                  mounted) {
                toast(context.l10n.ag_cancel);
              }
              await recordAgentPromptSetImages(
                workspace: r.workspace,
                setId: id,
                index: index,
                cardId: set['items'][index]['card_id'] as String?,
                result: agentMap(response['details']),
                check: token.check,
              );
              if (mounted) {
                await _resources.reloadPromptSet(r.workspace, id);
              }
            }
            return true;
          } on NaiAgentToolError catch (error) {
            if (generating && error.code == 'quote_changed') {
              return await refreshCard();
            }
            if (mounted) AppToast.error(context, error.message);
            return true; // Already presented the native generation error.
          }
        case AgentPromptSetAction.saveBlock:
          await service.saveBlock(set, index: index);
          if (!mounted) return true;
          toast(
            context.l10n.ag_psSavedBlock(
              set['items'][index]['title'] as String,
              1,
            ),
          );
          return true;
        case AgentPromptSetAction.copyItem:
        case AgentPromptSetAction.copyAll:
          await service.copy(
            set,
            action == AgentPromptSetAction.copyItem ? index : null,
          );
          if (mounted) toast(context.l10n.ag_copied);
          return true;
        case AgentPromptSetAction.undo:
          return false;
      }
    } finally {
      if (mutating) {
        try {
          final next = Map<String, String>.of(busyNotifier.state)..remove(key);
          busyNotifier.state = next;
        } catch (_) {
          // ProviderContainer already disposed during teardown.
        }
        if (mounted) setState(() => _revision++);
      }
    }
  }

  void _resourceChanged() {
    if (mounted) setState(() => _revision++);
  }

  void _rulesChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    ref.read(tipJournalProvider).visit(TipSurface.agent);
    WidgetsBinding.instance.addObserver(this);
    final controller = ref.read(naiAgentControllerProvider);
    unawaited(
      controller.ready.then((_) async {
        if (mounted) await controller.loadHistory();
      }),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final workspace =
          controller.selected?.workspace ?? controller.selectedWorkspace;
      if (workspace != null) _resources.refreshRules(workspace);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resources.dispose();
    super.dispose();
  }

  NaiAgentWorkspaceController get controller =>
      ref.read(naiAgentControllerProvider);

  Future<bool> _run(Future<dynamic> Function() action) async {
    final result = await action();
    return result is bool ? result : true;
  }

  void _background(Future<void> Function() action) {
    unawaited(
      Future<void>.sync(action).catchError((Object _) {
        if (mounted) AppToast.error(context, context.l10n.naiAgent_error);
      }),
    );
  }

  Future<bool> _import(
    AgentChatRuntime target,
    List<Future<DroppedFileData?> Function()> sources,
  ) async {
    final report = await importAgentImageSources(controller, target, sources);
    if (mounted && identical(controller.selected, target)) {
      presentAgentImageImport(context, report);
    }
    return true; // Detailed partial-failure feedback is already presented above.
  }

  Future<bool> _pick() async {
    final target = controller.selected;
    if (target == null) return false;
    await controller.importImages(target, () async {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'],
        allowMultiple: true,
      );
      if (result == null) return;
      await _import(target, [
        for (final file in result.files)
          () async {
            if (file.path != null) return readAgentImageFile(file.path!);
            if (file.bytes == null) {
              throw const AgentImageInputException('unreadable');
            }
            return DroppedFileData(fileName: file.name, bytes: file.bytes!);
          },
      ]);
    });
    return true;
  }

  Future<String?> _paste() async {
    final target = controller.selected;
    if (target == null || !_readingTargets.add(target)) return null;
    try {
      return await controller.importImages(target, () async {
        var readers = <DataReader>[];
        try {
          readers = await ref.read(naiAgentClipboardReadersProvider)();
        } catch (_) {
          // Native clipboard failure must not swallow ordinary text.
        }
        controller.checkImageImportTarget(target);
        final fileReaders = readers.where((r) => r.canProvide(Formats.fileUri));
        final paths = <String>{};
        for (final reader in fileReaders) {
          paths.add((await readAgentFileUri(reader)).toFilePath());
        }
        controller.checkImageImportTarget(target);
        final textPaths = paths
            .where((path) => !isAgentImagePath(path))
            .toList();
        // A file list may also advertise a synthesized bitmap. Import the files
        // only, just as a single reader prefers its URI over its bitmap.
        final report = await importAgentImageSources(controller, target, [
          if (paths.isNotEmpty)
            for (final path in paths.where(isAgentImagePath))
              () => readAgentImageFile(path)
          else
            for (final reader in readers.where(
              (reader) =>
                  agentImageReadFormats.any(reader.canProvide) ||
                  reader.rawReader != null,
            ))
              () => readAgentImage(reader, clipboard: true),
        ]);
        if (textPaths.isNotEmpty) {
          if (!mounted || !identical(controller.selected, target)) return null;
          presentAgentImageImport(context, report);
          return textPaths.join('\n');
        }
        if (report.added > 0 || report.failures.isNotEmpty) {
          if (mounted && identical(controller.selected, target)) {
            presentAgentImageImport(context, report);
          }
          return null;
        }
        final data = await Clipboard.getData(Clipboard.kTextPlain);
        controller.checkImageImportTarget(target);
        if (!mounted || !identical(controller.selected, target)) return null;
        return data?.text;
      });
    } catch (error) {
      if (mounted &&
          (error is! AgentImageInputException || error.code != 'closed')) {
        presentAgentImageImport(
          context,
          AgentImageImportReport()..failures.add('unreadable'),
        );
      }
      return null;
    } finally {
      _readingTargets.remove(target);
    }
  }

  GeneratedImage? _selectedImage() {
    if (!ref.exists(imageGenerationNotifierProvider)) return null;
    final state = ref.read(imageGenerationNotifierProvider);
    final id = ref.read(generationPreviewSelectionProvider);
    return _agentSelectedImage(state, id);
  }

  Future<bool> _attachCanvas() async {
    final target = controller.selected, image = _selectedImage();
    if (target == null || image == null || !image.canDrag) return false;
    return _import(target, [
      () async => DroppedFileData(
        fileName: 'canvas_${image.id}.png',
        bytes: image.bytes,
      ),
    ]);
  }

  Future<bool> _attachImage(String id) async {
    final target = controller.selected;
    if (target == null) return false;
    final image = _mapping?.images[id] ?? _recentImages[id];
    if (image?.image is! MemoryImage &&
        image?.image is! FileImage &&
        _historyBytes(image?.historyId ?? id) == null) {
      return false;
    }
    return _import(target, [
      () async {
        final bytes = await agentImageBytes(
          image,
          historyBytes: _historyBytes,
          fallbackHistoryId: id,
        );
        return bytes == null
            ? null
            : DroppedFileData(fileName: 'agent-image.png', bytes: bytes);
      },
    ]);
  }

  Uint8List? _historyBytes(String id) {
    if (!ref.exists(imageGenerationNotifierProvider)) return null;
    final image = ref.read(imageGenerationNotifierProvider).findImageById(id);
    return image?.canDrag == true ? image!.bytes : null;
  }

  Future<bool> _imageAction(String id, AgentImageAction action) =>
      AgentImageActions(
        read: ref.read,
        alive: () => mounted,
        historyBytes: _historyBytes,
        capture: () => ref
            .read(imageViewerGenerationTargetProvider)
            .capture(alive: () => mounted),
        chooseReferenceType: () => PreciseReferenceTypeDialog.show(context),
        chooseImportSelection: (bytes, metadata, fileName) async {
          final result = await ImageDestinationDialog.show(
            context,
            imageBytes: bytes,
            fileName: fileName,
            metadata: metadata,
          );
          return result?.destination == ImageDestination.extractMetadata
              ? result?.selection
              : null;
        },
      ).perform(_mapping?.images[id] ?? _recentImages[id], action);

  Future<bool> _slashAction(String name) async {
    if (name == 'export') return _export();
    if (name == 'copy') {
      final runtime = ref.read(naiAgentControllerProvider).selected;
      final message = runtime?.messages
          .where((m) => m['role'] == 'assistant')
          .lastOrNull;
      if (message == null) return false;
      final text = agentMaps(message['content'])
          .where((p) => p['type'] == 'text')
          .map((p) => p['text'] as String)
          .join('');
      if (text.isEmpty) return false;
      await Clipboard.setData(ClipboardData(text: text));
      return true;
    }
    return false;
  }

  Future<bool> _export() async {
    final runtime = controller.selected;
    if (runtime == null) return false;
    final bytes = await controller.exportSession(runtime);
    if (!mounted) return false;
    final target = await FilePicker.platform.saveFile(
      dialogTitle: context.l10n.ag_menuExport,
      fileName:
          '${FileNameSanitizer.sanitize(runtime.chat.title, maxLength: 80)}.jsonl',
      type: FileType.custom,
      allowedExtensions: const ['jsonl'],
    );
    if (target != null) await File(target).writeAsBytes(bytes, flush: true);
    return true;
  }

  void _settings({
    bool models = false,
    AgentMemoryTarget? memory,
    String? anchor,
  }) {
    anchor ??= switch (memory) {
      AgentMemoryTarget.global => 'agentInstructions',
      AgentMemoryTarget.chatPrefix => null,
      AgentMemoryTarget.workspace => 'agentProjectRules',
      AgentMemoryTarget.skills => 'agentSkills',
      AgentMemoryTarget.quick => 'agentQuick',
      null => null,
    };
    context.go(
      Uri(
        path: AppRoutes.settings,
        queryParameters: {
          'section': models ? 'models' : 'agent',
          if (anchor != null) 'anchor': anchor,
        },
      ).toString(),
    );
  }

  void _openLink(String url) {
    final runtime = controller.selected;
    final uri = Uri.tryParse(url);
    if (runtime == null || uri == null) return;
    _background(() async {
      if (uri.scheme == 'http' || uri.scheme == 'https') {
        await launchUrl(uri);
      } else {
        final file = await resolveAgentFileLink(
          runtime.workspace.directory,
          uri,
        );
        if (file != null) await launchUrl(file);
      }
    });
  }

  /// Observe exactly the dependencies used by existing quote check closures.
  /// Never initialize services just because a standalone sidebar was mounted.
  void _watchQuoteInputs() {
    if (ref.exists(authNotifierProvider)) ref.watch(authNotifierProvider);
    if (ref.exists(subscriptionNotifierProvider)) {
      ref.watch(subscriptionNotifierProvider);
    }
    if (ref.exists(generationParamsNotifierProvider)) {
      ref.watch(generationParamsNotifierProvider);
      ref.watch(bridgeDraftVersionProvider);
    }
    if (ref.exists(imageGenerationNotifierProvider)) {
      ref.watch(imageGenerationNotifierProvider);
    }
    if (ref.exists(pillWorkspaceRevisionProvider)) {
      ref.watch(pillWorkspaceRevisionProvider);
    }
    if (ref.exists(promptBlockLibraryNotifierProvider)) {
      ref.watch(promptBlockLibraryNotifierProvider);
    }
    if (ref.exists(imageWorkflowControllerProvider)) {
      ref.watch(imageWorkflowControllerProvider);
    }
    if (ref.exists(generationImg2ImgEnabledProvider)) {
      ref.watch(generationImg2ImgEnabledProvider);
    }
    if (ref.exists(exploreRunListNotifierProvider)) {
      ref.watch(exploreRunListNotifierProvider);
    }
    if (ref.exists(directorToolsNotifierProvider)) {
      ref.watch(directorToolsNotifierProvider);
    }
    if (ref.exists(cloudUpscaleTaskProvider)) {
      ref.watch(cloudUpscaleTaskProvider);
    }
    if (ref.exists(localUpscaleTaskProvider)) {
      ref.watch(localUpscaleTaskProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(naiAgentControllerProvider), r = c.selected;
    final l = context.l10n;
    final promptBusy = ref.watch(agentPromptSetBusyProvider);
    final promptImports = ref.watch(agentPromptSetImportsProvider);
    final anyPromptBusy = promptBusy.isNotEmpty;
    final hasDraft = ref.exists(generationParamsNotifierProvider);
    late final pricingParams = ref.watch(
      generationRequestParamsProvider.select(
        (p) => p.copyWith(
          prompt: '',
          negativePrompt: '',
          advancedOptionsExpanded: false,
        ),
      ),
    );
    // The unit price and per-card overrides use the same draft projection,
    // including when a card repairs an invalid value in the current draft.
    int? previewPrice(Map<String, dynamic> settings) {
      try {
        final price = ref
            .read(agentPromptSetActionsProvider)
            .estimateCard(settings);
        return price < 0 ? null : price;
      } on NaiAgentToolError {
        return null;
      }
    }

    int? readPromptPrice() {
      if (ref.exists(authNotifierProvider)) ref.watch(authNotifierProvider);
      if (ref.exists(subscriptionNotifierProvider)) {
        ref.watch(subscriptionNotifierProvider);
      }
      return previewPrice(const {});
    }

    late final promptPrice = readPromptPrice();
    final questions = ref.watch(naiAgentQuestionsProvider);
    final generations = ref.watch(naiAgentGenerationApprovalsProvider);
    final imageApprovals = ref.watch(naiAgentImageApprovalsProvider);
    ref.listen(naiAgentControllerProvider, (_, _) => _revision++);
    ref.listen(naiAgentQuestionsProvider, (_, _) => _revision++);
    ref.listen(naiAgentGenerationApprovalsProvider, (_, _) => _revision++);
    ref.listen(naiAgentImageApprovalsProvider, (_, _) => _revision++);
    final config = ref.watch(promptAssistantConfigProvider);
    final chatGpt = ref.watch(naiAgentChatGptProvider);
    final generationGates = r == null
        ? const <AgentGenerationApproval>[]
        : generations.forChat(r.chat.id);
    final imageGates = r == null
        ? const <AgentImageApproval>[]
        : imageApprovals.forChat(r.chat.id);
    if (generationGates.isNotEmpty || imageGates.isNotEmpty) {
      _watchQuoteInputs();
    }
    final pending = <AgentPending>[
      if (r != null)
        for (final q in questions.forChat(r.chat.id)) agentQuestionData(q),
      for (final g in generationGates) agentGenerationGate(g, l),
      for (final g in imageGates) agentImageGate(g, l),
    ];
    final provider = config.providers
        .where((p) => p.enabled && p.id == c.settings.providerId)
        .firstOrNull;
    final model = config.models
        .where(
          (m) =>
              m.providerId == provider?.id &&
              m.name == c.settings.modelId &&
              !m.isPlaceholder &&
              m.supportsTools != false,
        )
        .firstOrNull;
    final chatGptModel = c.settings.providerId == chatGptAgentProviderId
        ? chatGpt.models.where((m) => m.id == c.settings.modelId).firstOrNull
        : null;
    final efforts =
        chatGptModel?.efforts ??
        (provider == null || model == null
            ? <String>[]
            : naiAgentReasoningEfforts(provider, model));
    final localCommand = NaiAgentWorkspaceController.isBuiltinSlashCommand(
      r?.composer.text ?? '',
    );
    final blocked = model == null && chatGptModel == null && !localCommand
        ? AgentSendBlock.noModel
        : r?.starting == true
        ? AgentSendBlock.starting
        : (r?.importingImages ?? 0) > 0
        ? AgentSendBlock.importing
        : null;
    final version = hasDraft ? ref.read(bridgeDraftVersionProvider) : null;
    final mentions = <AgentMention>[];
    _resources.galleryLoader = r == null
        ? null
        : (id) async =>
              (await ref
                      .read(
                        agentGalleryBindingProvider((
                          r.workspace.directory.path,
                          r.workspace.id,
                          r.chat.id,
                        )),
                      )
                      .loadImage(id, NaiAgentCancellation()))
                  ?.bytes;
    final mapping = r == null
        ? null
        : _mapper.map(
            r,
            draftVersion: version,
            waitingUser: pending.isNotEmpty,
            preferences: ref.watch(agentPreferencesProvider),
            promptSetView: (value, images) {
              final params = pricingParams;
              // A Full card can inherit a hidden step count while Turbo is active.
              ref.watch(
                generationParamsNotifierProvider.select((p) => p.steps),
              );
              final id = value['set_id'] as String;
              final key = _promptKey(r, id);
              final imported = promptImports.latestFor(key);
              int? cardIndex(String? cardId) {
                if (cardId == null || cardId.isEmpty) return null;
                final found = (value['items'] as List).indexWhere(
                  (item) => item['card_id'] == cardId,
                );
                return found >= 0 ? found : null;
              }

              final cardParams =
                  hasDraft && ref.exists(imageWorkflowControllerProvider)
                  ? ref
                        .read(imageWorkflowControllerProvider.notifier)
                        .isolatedDraftParams
                  : params;
              return agentPromptSetData(
                value,
                r.workspace,
                _resources,
                images,
                unitAnlas: promptPrice,
                estimateCard: previewPrice,
                aspect: cardParams.height > 0
                    ? cardParams.width / cardParams.height
                    : null,
                importedIndex: cardIndex(imported?.cardId) ?? imported?.index,
                canUndoImport:
                    promptImports.canUndo(key, version) && !anyPromptBusy,
                busyIndex: cardIndex(promptBusy[key]),
                draftBusy: anyPromptBusy,
              );
            },
          );
    _mapping = mapping;
    if (hasDraft && r != null) {
      final prefix = _promptKey(r, '');
      final undoVersions = {
        for (final diff in mapping!.diffs.values)
          if (diff.version.isNotEmpty && !_mapper.undone.contains(diff.id))
            diff.version,
        if (_mapper.promptInverse case final inverse?
            when mapping.diffs.containsKey(inverse.id))
          inverse.version,
        ...promptImports.activeVersionsForPrefix(prefix),
      };
      // Only an actual change in undo availability affects existing cards.
      if (undoVersions.isNotEmpty) {
        ref.watch(
          bridgeDraftVersionProvider.select(
            (current) => undoVersions.contains(current) ? current : null,
          ),
        );
      }
    }
    final recent = <String, AgentImage>{};
    for (final image
        in mapping?.shelf.groups.firstOrNull?.images ?? <AgentImage>[]) {
      recent[image.historyId ?? image.id] = image;
    }
    if (ref.exists(imageGenerationNotifierProvider)) {
      ref.watch(
        imageGenerationNotifierProvider.select(
          (state) => (state.currentImages, state.history, state.displayImages),
        ),
      );
      ref.watch(generationPreviewSelectionProvider);
      final state = ref.read(imageGenerationNotifierProvider);
      for (final image in state.mergedPanelImages) {
        if (recent.length >= 8) break;
        if (!image.canDrag) continue;
        recent.putIfAbsent(
          image.id,
          () => AgentImage(
            id: image.id,
            image: _agentMentionThumb(image.bytes),
            historyId: image.id,
            path: image.filePath == null || image.filePath!.isEmpty
                ? null
                : p.normalize(p.absolute(image.filePath!)),
            width: image.width,
            height: image.height,
          ),
        );
      }
    }
    _recentImages
      ..clear()
      ..addEntries(recent.values.take(8).map((i) => MapEntry(i.id, i)));
    for (final image in recent.values.take(8)) {
      mentions.add(
        AgentMention(
          id: image.id,
          kind: AgentMentionKind.image,
          label: image.label ?? image.historyId ?? image.id,
          detail: image.width == null ? null : '${image.width}×${image.height}',
          image: image.image,
        ),
      );
    }
    if (ref.exists(promptBlockLibraryNotifierProvider)) {
      final blockLib = ref
          .watch(promptBlockLibraryNotifierProvider)
          .valueOrNull;
      final recentIds =
          ref.watch(blocksPreferencesProvider).valueOrNull?.recentIds ??
          const <String>[];
      if (!identical(blockLib, _blockMentionsLib) ||
          !identical(recentIds, _blockMentionsRecent)) {
        _blockMentionsLib = blockLib;
        _blockMentionsRecent = recentIds;
        _blockMentions = agentBlockMentions(blockLib, recentIds: recentIds);
      }
      mentions.addAll(_blockMentions);
    }
    final skills = r == null
        ? null
        : ref.watch(naiAgentSkillsProvider(r.workspace.id)).valueOrNull;
    final templates = r == null
        ? <Map<String, dynamic>>[]
        : r.client != null
        ? r.commands
        : ref.watch(naiAgentCommandsProvider(r.workspace.id)).valueOrNull ?? [];
    final active =
        skills?.skills
            .where(
              (s) =>
                  s.enabled &&
                  s.state == 'active' &&
                  !c.settings.isSkillDisabled(
                    s.key,
                    r?.workspace.id ?? c.selectedWorkspace?.id,
                  ),
            )
            .toList() ??
        [];
    // 与设置页一致：内置 Skill 置顶，其余保持宿主给的顺序。
    final skillOptions = [
      ...active.where((s) => s.builtin),
      ...active.where((s) => !s.builtin),
    ];
    AgentChatInfo chatInfo(store.AgentChat chat) {
      final runtime = c.heldRuntimes
          .where((r) => r.chat.id == chat.id)
          .firstOrNull;
      final waiting =
          questions.forChat(chat.id).isNotEmpty ||
          generations.forChat(chat.id).isNotEmpty ||
          imageApprovals.forChat(chat.id).isNotEmpty;
      return AgentChatInfo(
        externalClient: chat.externalClient,
        id: chat.id,
        title: chat.title.trim().isEmpty ? c.initialChatName : chat.title,
        createdAt: chat.createdAt.toLocal(),
        lastActivityAt: chat.lastActivityAt?.toLocal(),
        canExport: !chat.isDraft && chat.sessionFile != null,
        state: waiting
            ? AgentChatState.waitingUser
            : runtime != null && (runtime.running || runtime.starting)
            ? AgentChatState.running
            : AgentChatState.idle,
      );
    }

    final workspace = c.selectedWorkspace;
    final tokenStats = agentMap(r?.stats['tokens']);
    final unreadExternal = c.latestUnreadExternal;
    final locale = Localizations.localeOf(context);
    final indexSource = r?.historyIndex;
    final indexContext = (r?.chat.id ?? '', locale);
    if (!identical(indexSource, _historyIndexSource) ||
        indexContext != _historyIndexContext) {
      _historyIndexSource = indexSource;
      _historyIndexContext = indexContext;
      _historyIndex = indexSource == null
          ? const []
          : agentHistoryIndexEntries(indexContext.$1, indexSource);
    }
    final turns = mapping?.turns ?? const <AgentTurn>[];
    final historyTurnsContext = (r?.displayHistoryUserOffset ?? 0, locale);
    if (!identical(turns, _historyTurnsSource) ||
        historyTurnsContext != _historyTurnsContext) {
      _historyTurnsSource = turns;
      _historyTurnsContext = historyTurnsContext;
      _historyEntries = agentHistoryEntries(
        turns,
        userOffset: historyTurnsContext.$1,
      );
    }
    final data = AgentViewData(
      externalConnected: r?.external?.connected ?? false,
      externalNotice: unreadExternal?.chat.externalClient,
      now: DateTime.now(),
      workspace: AgentWorkspaceInfo(
        id: workspace?.id ?? '',
        name: workspace?.name ?? c.initialWorkspaceName,
      ),
      chat: r == null
          ? AgentChatInfo(
              id: '',
              title: c.initialChatName,
              createdAt: DateTime.now(),
            )
          : chatInfo(r.chat),
      workspaces: [
        for (final w in c.workspaces)
          AgentWorkspaceInfo(id: w.id, name: w.name),
      ],
      chats: c.chats.map(chatInfo).toList(),
      localAction: AgentLocalAction.values
          .where((a) => a.name == r?.localAction)
          .firstOrNull,
      localActionRevision: r?.localActionRevision ?? 0,
      composer: AgentComposerData(
        suggestion: r?.composer.text.isEmpty == true ? r?.suggestion : null,
        text: r?.composer.text ?? '',
        attachments: [
          if (r != null)
            for (final a in r.composer.attachments)
              AgentAttachment(
                id: a.id,
                name: a.name,
                image: _resources.attachment(c.store, r.workspace, a),
                width: a.width,
                height: a.height,
                metadata: agentImageInfo(a.metadata),
              ),
        ],
        queue: [
          if (r != null)
            for (final q in r.composer.pending)
              AgentQueued(
                id: q['queueId'] as String,
                text: q['text'] as String? ?? '',
                kind: q['recovered'] == true
                    ? AgentQueueKind.recovered
                    : q['behavior'] == 'steer'
                    ? AgentQueueKind.steer
                    : AgentQueueKind.queued,
              ),
        ],
        pending: pending,
        blocked: blocked,
        canSend:
            blocked == null &&
            r != null &&
            !r.compacting &&
            (r.composer.text.trim().isNotEmpty ||
                r.composer.attachments.isNotEmpty),
        importing: r?.pendingImageCount ?? 0,
        canAttachCanvas: _selectedImage()?.canDrag == true,
        enterSends: c.settings.enterToSend,
      ),
      thread: turns,
      history: _historyEntries,
      historyIndex: _historyIndex,
      historyVersion: r?.historyVersion,
      loadingHistoryIndex: r?.loadingHistoryIndex ?? false,
      detachedHistory: r?.detachedHistory ?? false,
      hasEarlierHistory: r?.displayHistoryCursor != null,
      loadingEarlierHistory: r?.loadingEarlierHistory ?? false,
      shelf: mapping?.shelf ?? const AgentShelfData(),
      memory: AgentMemoryData(
        globalInstructions: c.settings.globalInstructions,
        chatPrefix: r?.chat.systemPromptPrefix ?? '',
        projectRules: r == null ? '' : _resources.rules(r.workspace),
        activeSkills: active.map((s) => s.name).toList(),
      ),
      usage: AgentUsageData(
        tokens: agentInt(r?.context['tokens']),
        window: r?.context['windowKnown'] == false
            ? null
            : agentInt(r?.context['contextWindow']),
        input: agentInt(tokenStats['input']),
        output: agentInt(tokenStats['output']),
        cacheRead: agentInt(tokenStats['cacheRead']),
        cacheWrite: agentInt(tokenStats['cacheWrite']),
        total: agentInt(tokenStats['total']),
        userMessages: agentInt(r?.stats['userMessages']),
        assistantMessages: agentInt(r?.stats['assistantMessages']),
        toolCalls: agentInt(r?.stats['toolCalls']),
        anlas: r?.historyCursor == null && r?.detachedHistory != true
            ? mapping?.estimatedAnlas
            : null,
        cacheWarming: AgentCacheWarmingData.fromJson(r?.cacheWarming ?? {}),
      ),
      models: [
        for (final p in config.providers.where((p) => p.enabled))
          for (final m in config.models.where(
            (m) =>
                m.providerId == p.id &&
                !m.isPlaceholder &&
                m.supportsTools != false,
          ))
            AgentModelOption(
              providerId: p.id,
              modelId: m.name,
              label: m.displayName.isEmpty ? m.name : m.displayName,
              provider: p.name,
              selected:
                  c.settings.providerId == p.id && c.settings.modelId == m.name,
              logoAsset: providerUsesMark(p) ? null : p.preset?.logoAsset,
              mark: providerUsesMark(p)
                  ? p.name.characters.take(2).toString().toUpperCase()
                  : null,
            ),
        for (final m in chatGpt.models)
          AgentModelOption(
            providerId: chatGptAgentProviderId,
            modelId: m.id,
            label: m.name,
            provider: chatGptAgentProviderName,
            selected: m == chatGptModel,
            logoAsset: 'openai',
            chatGptUsageUrl: chatGptAgentUsageUrl,
          ),
      ],
      thinking: AgentThinkingData(
        options: [for (final e in efforts) (e, reasoningEffortLabel(l, e))],
        selected: efforts.contains(c.settings.reasoningEffort)
            ? c.settings.reasoningEffort
            : model?.reasoningEffort,
        followsModel: !efforts.contains(c.settings.reasoningEffort),
      ),
      permission:
          AgentPermissionMode.values
              .where((m) => m.name == c.settings.permissionMode)
              .firstOrNull ??
          AgentPermissionMode.auto,
      bypassWarned: c.settings.bypassWarned,
      mentions: mentions,
      skills: [
        for (final s in skillOptions)
          AgentSkillOption(name: s.name, description: s.displayDescription(l)),
      ],
      slashCommands: [
        for (final s in skillOptions)
          AgentSlashCommand(
            kind: AgentSlashCommandKind.skill,
            name: s.name,
            description: s.displayDescription(l),
          ),
        for (final t in templates)
          AgentSlashCommand(
            kind: AgentSlashCommandKind.template,
            name: t['name'] as String,
            description: t['description'] as String,
            argumentHint: t['argumentHint'] as String?,
            source: t['source'] as String?,
          ),
        AgentSlashCommand(
          kind: AgentSlashCommandKind.builtin,
          name: 'new',
          description: l.ag_commandNew,
        ),
        AgentSlashCommand(
          kind: AgentSlashCommandKind.builtin,
          name: 'compact',
          description: l.ag_commandCompact,
          argumentHint: l.ag_commandCompactArgs,
        ),
        AgentSlashCommand(
          kind: AgentSlashCommandKind.builtin,
          name: 'model',
          description: l.ag_commandModel,
        ),
        AgentSlashCommand(
          kind: AgentSlashCommandKind.builtin,
          name: 'thinking',
          description: l.ag_commandThinking,
        ),
        AgentSlashCommand(
          kind: AgentSlashCommandKind.builtin,
          name: 'history',
          description: l.ag_commandHistory,
        ),
        AgentSlashCommand(
          kind: AgentSlashCommandKind.builtin,
          name: 'rename',
          description: l.ag_commandRename,
          argumentHint: l.ag_commandRenameArgs,
        ),
        AgentSlashCommand(
          kind: AgentSlashCommandKind.builtin,
          name: 'copy',
          description: l.ag_commandCopy,
        ),
        AgentSlashCommand(
          kind: AgentSlashCommandKind.builtin,
          name: 'export',
          description: l.ag_commandExport,
        ),
      ],
      status: r?.compacting == true
          ? AgentRunStatus.compacting
          : r?.starting == true
          ? AgentRunStatus.starting
          : pending.isNotEmpty
          ? AgentRunStatus.waitingUser
          : r?.waitingForSlot == true
          ? AgentRunStatus.waitingSlot
          : r?.running == true
          ? AgentRunStatus.working
          : AgentRunStatus.idle,
      retryProgress: r?.retryProgress,
      error:
          r?.error ??
          (r?.composer.interrupted == true ? l.naiAgent_interrupted : null),
      notices: [
        if (r != null) ...[
          if (r.visionNotice != null) r.visionNotice!,
          ...r.extensionNotices,
          ...r.extensionStatus.values,
          ...r.extensionWidgets.values.expand((v) => v),
        ],
      ],
      initError: c.initializationError,
      loading: r == null && !c.initialized,
      revision: _revision + (r?.uiRevision ?? 0),
      quick: agentQuickItems(
        context.l10n,
        ref.watch(naiAgentQuickMessagesProvider).items,
      ),
    );
    final actions = AgentActions(
      onDisconnectExternal: () => _run(c.disconnectExternal),
      onViewExternal: unreadExternal == null
          ? null
          : () => _run(() async {
              await c.showExternal(unreadExternal);
              await ref.read(naiAgentWindowControllerProvider).open();
            }),
      onPromptSetAction: (id, index, action, [cardId, displayed]) async =>
          r != null &&
          await _promptAction(r, id, index, action, cardId, displayed),
      onClose: () =>
          _background(ref.read(naiAgentWindowControllerProvider).close),
      onNewChat: () => _run(c.createChat),
      onSelectChat: (id) => _run(() => c.selectChat(id)),
      onRenameChat: (id, title) => _run(() => c.renameChat(id, title)),
      onDeleteChat: (id) async {
        try {
          return 'chat:${await c.deleteChat(id)}';
        } catch (_) {
          return null;
        }
      },
      onDeleteWorkspace: (id) async {
        try {
          return 'workspace:${await c.deleteWorkspace(id)}';
        } catch (_) {
          return null;
        }
      },
      onUndoDelete: (token) async {
        final separator = token.indexOf(':');
        if (separator <= 0 || separator == token.length - 1) return false;
        final id = token.substring(separator + 1);
        try {
          switch (token.substring(0, separator)) {
            case 'chat':
              await c.undoDeleteChat(id);
            case 'workspace':
              await c.undoDeleteWorkspace(id);
            default:
              return false;
          }
          return true;
        } catch (_) {
          return false;
        }
      },
      onSearchChats: (query) async {
        try {
          return [
            for (final hit in await c.searchChats(query))
              AgentChatHit(
                chatId: hit.chatId,
                title: hit.title.trim().isNotEmpty
                    ? hit.title
                    : c.chats
                              .where((chat) => chat.id == hit.chatId)
                              .map(chatInfo)
                              .firstOrNull
                              ?.title ??
                          c.initialChatName,
                snippet: hit.snippet,
              ),
          ];
        } catch (_) {
          return const <AgentChatHit>[];
        }
      },
      onSelectWorkspace: (id) => _run(() => c.selectWorkspace(id)),
      onCreateWorkspace: (name) => _run(() => c.createWorkspace(name)),
      onRenameWorkspace: (id, name) => _run(() => c.renameWorkspace(id, name)),
      onOpenWorkspaceFolder: () {
        if (r != null) {
          _background(
            () => FileExplorerUtils.openDirectory(r.workspace.directory.path),
          );
        }
      },
      onCompact: () => _run(() => c.compact()),
      onLoadEarlierHistory: r == null
          ? null
          : () => _run(() => c.loadEarlierHistory(r)),
      onLoadHistoryIndex: r == null
          ? null
          : () => _run(() => c.loadHistoryIndex(r)),
      onOpenHistoryEntry: r == null
          ? null
          : (entryId) => c.openHistoryEntry(r, entryId),
      onHistoryFollowChanged: r == null
          ? null
          : (following) => c.setHistoryFollowing(r, following),
      onExport: _export,
      onOpenSettings: _settings,
      onOpenSettingAt: (section, anchor) => context.go(
        Uri(
          path: AppRoutes.settings,
          queryParameters: {'section': section, 'anchor': anchor},
        ).toString(),
      ),
      onSelectSlashCommand: (command) async {
        if (command.executesOnSelect) {
          return _run(
            () => c.sendSlashCommand(
              '/${command.name}',
              clearComposer: true,
              onAction: _slashAction,
            ),
          );
        }
        return _run(() => c.saveComposer(command.insertion));
      },
      onAcceptSuggestion: () => _run(c.acceptSuggestion),
      onComposerChanged: (text) =>
          _background(() => c.updateComposerDraft(text)),
      onSend: ({required steer}) async {
        if (!data.composer.canSend) return false;
        final text = c.selected?.composer.text ?? '';
        if (NaiAgentWorkspaceController.isBuiltinSlashCommand(text)) {
          return await c.sendSlashCommand(text, onAction: _slashAction) ??
              false;
        }
        return _run(() => c.send(steer: steer));
      },
      onStop: () => _run(c.stop),
      onRetryNow: r == null ? null : (id) => _run(() => c.retryNow(r, id)),
      onPickImages: _pick,
      onAttachCanvas: _attachCanvas,
      onAttachImage: _attachImage,
      onImageAction: _imageAction,
      onPaste: _paste,
      onRemoveAttachment: (id) => _run(() => c.removeAttachment(id)),
      onEditQueued: (id, text) => _run(() => c.editQueue(id, text: text)),
      onSteerQueued: (id) => _run(() => c.editQueue(id, steer: true)),
      onWithdrawQueued: (id) => _run(() => c.editQueue(id, remove: true)),
      onRestoreQueued: (id) => _run(() => c.restorePending(id)),
      onResendFrom: (entryId, text, keep) async {
        if (r == null ||
            !identical(c.selected, r) ||
            r.running ||
            r.starting ||
            r.pendingSends > 0) {
          return false;
        }
        final indexes = agentUserImagePartIndexes(r, entryId, keep);
        if (indexes == null) return false;
        return _run(
          () => c.resendFrom(entryId, text, keepImagePartIndexes: indexes),
        );
      },
      onRegenerate: () async {
        final user = mapping?.turns.lastOrNull?.user;
        final id = user?.entryId;
        if (id == null ||
            r == null ||
            !identical(c.selected, r) ||
            r.running ||
            r.starting ||
            r.pendingSends > 0) {
          return false;
        }
        final message = r.userMessageForEntry(id);
        if (message == null) return false;
        return _run(
          () => c.resendFrom(
            id,
            stripAgentAttachmentManifest(agentMessageText(message)),
            keepImagePartIndexes: [
              for (final (pi, part) in agentMaps(message['content']).indexed)
                if (part['type'] == 'image') pi,
            ],
          ),
        );
      },
      onRetryError: () async {
        if (r == null ||
            !identical(c.selected, r) ||
            r.running ||
            r.starting ||
            r.pendingSends > 0) {
          return false;
        }
        return _run(c.retryFromBreakpoint);
      },
      onAnswer: questions.answer,
      onCancelAsk: questions.cancel,
      onApprove: (id, option) {
        final q = r == null
            ? null
            : questions.forChat(r.chat.id).where((q) => q.id == id).firstOrNull;
        if (q != null && q.questions.isNotEmpty) {
          questions.answer(id, {q.questions.first.id: option});
        }
      },
      onCancelApproval: questions.cancel,
      onDecideGate: (id, {required confirm}) {
        if (r == null) return;
        if (generations.forChat(r.chat.id).any((g) => g.id == id)) {
          generations.decide(id, generate: confirm);
        } else if (imageApprovals.forChat(r.chat.id).any((g) => g.id == id)) {
          imageApprovals.decide(id, run: confirm);
        }
      },
      onUndoDiff: (id) async {
        if (r == null || _mapper.undone.contains(id)) return false;
        final settings = mapping?.settings[id];
        final gallery = mapping?.gallery[id];
        final diff = mapping?.diffs[id];
        if (diff != null &&
            (diff.field == 'prompt' ||
                diff.field == 'negative_prompt' ||
                diff.characterId != null)) {
          final inverse = await ref
              .read(agentDiffUndoProvider)
              .swapPrompt(diff, r.workspace.agentDirectory);
          if (inverse == null) return false;
          _mapper.promptInverse = inverse;
          _mapper.undone.add(id);
          if (mounted) setState(() => _revision++);
          return true;
        }
        final ok = settings != null
            ? await ref
                  .read(agentSettingsUndoProvider(r.workspace.directory.path))
                  .restore(settings)
            : gallery != null
            ? await AgentGalleryUndo(
                ref.read(
                  agentGalleryBindingProvider((
                    r.workspace.directory.path,
                    r.workspace.id,
                    r.chat.id,
                  )),
                ),
              ).restore(gallery)
            : diff != null &&
                  await ref
                      .read(agentDiffUndoProvider)
                      .restore(diff, r.workspace.agentDirectory);
        if (ok) {
          _mapper.undone.add(id);
          if (mounted) setState(() => _revision++);
        }
        return ok;
      },
      onRedoDiff: (id) async {
        final diff = _mapper.promptInverse;
        if (r == null ||
            diff == null ||
            diff.id != id ||
            !_mapper.undone.contains(id) ||
            !identical(mapping?.diffs[id], diff)) {
          return false;
        }
        final inverse = await ref
            .read(agentDiffUndoProvider)
            .swapPrompt(diff, r.workspace.agentDirectory);
        if (inverse == null) return false;
        _mapper.promptInverse = inverse;
        _mapper.undone.remove(id);
        if (mounted) setState(() => _revision++);
        return true;
      },
      onUndoDiffs: (ids) async {
        // Group undo is atomic only within one draft version. Settings/gallery
        // cards each own one restore; do not silently ignore foreign ids.
        final active = ids
            .where((id) => !_mapper.undone.contains(id))
            .toSet()
            .toList();
        if (active.length == 1 && r != null) {
          final id = active.single;
          final settings = mapping?.settings[id];
          final gallery = mapping?.gallery[id];
          if (settings != null || gallery != null) {
            final ok = settings != null
                ? await ref
                      .read(
                        agentSettingsUndoProvider(r.workspace.directory.path),
                      )
                      .restore(settings)
                : await AgentGalleryUndo(
                    ref.read(
                      agentGalleryBindingProvider((
                        r.workspace.directory.path,
                        r.workspace.id,
                        r.chat.id,
                      )),
                    ),
                  ).restore(gallery!);
            if (ok) {
              _mapper.undone.add(id);
              if (mounted) setState(() => _revision++);
            }
            return ok;
          }
        }
        if (active.any((id) => mapping?.diffs[id] == null)) return false;
        final list = [
          for (final id in ids)
            if (!_mapper.undone.contains(id)) ?mapping?.diffs[id],
        ];
        if (list.isEmpty || r == null) return false;
        final ok = await ref
            .read(agentDiffUndoProvider)
            .restoreAll(list, r.workspace.agentDirectory);
        if (ok) {
          _mapper.undone.addAll(list.map((d) => d.id));
          if (mounted) setState(() => _revision++);
        }
        return ok;
      },
      onRevealImage: (id) {
        final history = (mapping?.images[id] ?? _recentImages[id])?.historyId;
        if (history != null) {
          ref.read(generationPreviewSelectionProvider.notifier).select(history);
        }
      },
      onOpenFile: (id) {
        final path = mapping?.files[id];
        if (path != null) _openLink(path);
      },
      onOpenLink: _openLink,
      onSelectModel: (provider, model) => _run(
        () => c.updateSettings({'providerId': provider, 'modelId': model}),
      ),
      onOpenModelSettings: () => _settings(models: true),
      onThinking: (effort) => _run(
        () => c.setReasoningEffort(
          effort,
          providerId: c.settings.providerId,
          modelId: c.settings.modelId,
        ),
      ),
      onPermission: (mode) =>
          _run(() => c.updateSettings({'permissionMode': mode.name})),
      onSilenceBypass: () async {
        try {
          await c.updateSettings({'bypassWarned': true});
          return true;
        } catch (_) {
          return false;
        }
      },
      onRefreshUsage: () async {
        if (r != null) await c.refreshUsage(r);
      },
      onDismissNotices: () {
        if (r != null) c.dismissExtensionNotices(r);
      },
      onRetryInit: () => _background(() async {
        c.initializationError = null;
        try {
          await c.initialize();
        } catch (error) {
          c.initializationFailed(error);
        }
      }),
      onEditMemory: (target) {
        if (target != AgentMemoryTarget.chatPrefix) {
          _settings(memory: target);
          return;
        }
        final edited = r?.chat;
        if (edited == null) return;
        _background(() async {
          final text = await showSettingsDialog<String>(
            context,
            (_) => SettingsTextDialog(
              title: l.ag_memoryChatPrefix,
              subtitle: l.ag_memoryChatPrefixHint,
              initial: edited.systemPromptPrefix,
              maxLines: 12,
            ),
          );
          if (text != null) await c.setChatPromptPrefix(edited, text);
        });
      },
    );
    return MetaData(
      metaData: GlobalDropHandler.excludedRegion,
      behavior: HitTestBehavior.opaque,
      child: AgentPanel(
        // Deleting the selected chat changes chats without closing the picker.
        key: ValueKey(data.workspace.id),
        data: data,
        actions: actions,
        slots: AgentSlots(
          headerMark: const AgentStatusMarkWiring(),
          readBlock: (id) {
            final block = ref
                .read(promptBlockLibraryNotifierProvider)
                .valueOrNull
                ?.blockById(id);
            return block == null
                ? null
                : AgentBlockReference(block, naiAgentBlockVersion(block));
          },
          draftCard: hasDraft ? const _AgentDraftCardWiring() : null,
          draftMentions: hasDraft
              ? (builder) => Consumer(
                  builder: (context, ref, _) => builder(
                    agentDraftMentions(
                      ref.watch(agentDraftProvider),
                      context.l10n,
                    ),
                  ),
                )
              : null,
          readDraftMentions: hasDraft
              ? () => agentDraftMentions(ref.read(agentDraftProvider), l)
              : null,
          dropTarget: (_, hover, child) => r == null
              ? child
              : NaiAgentDropTarget(
                  controller: c,
                  runtime: r,
                  onHighlight: hover,
                  child: child,
                ),
          imageDrag: (_, image, child) {
            if (!ref.read(naiAgentNativeDragEnabledProvider)) return child;
            final provider = image.image;
            return provider is! MemoryImage
                ? child
                : DraggableMemoryImage(
                    imageBytes: provider.bytes,
                    imageId: image.historyId,
                    fileName: 'agent-image.png',
                    feedbackPixelWidth: image.width,
                    feedbackPixelHeight: image.height,
                    child: child,
                  );
          },
        ),
      ),
    );
  }
}

class _AgentDraftCardWiring extends ConsumerWidget {
  const _AgentDraftCardWiring();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(agentDraftProvider);
    final params = ref.watch(generationParamsNotifierProvider);
    GeneratedImage? selected;
    if (ref.exists(imageGenerationNotifierProvider)) {
      final state = ref.watch(imageGenerationNotifierProvider);
      final id = ref.watch(generationPreviewSelectionProvider);
      selected = _agentSelectedImage(state, id);
    }
    return AgentDraftCard(
      draft: agentDraftSummary(
        snapshot,
        params,
        selected == null ? null : MemoryImage(selected.bytes),
      ),
    );
  }
}

GeneratedImage? _agentSelectedImage(ImageGenerationState state, String? id) =>
    id == null ? state.mergedPanelImages.firstOrNull : state.findImageById(id);
