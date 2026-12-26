import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:super_clipboard/super_clipboard.dart' show DataReader;
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../../core/services/desktop_app_shutdown_service.dart';
import '../../core/utils/app_logger.dart';
import '../../core/utils/app_support_directory.dart';
import '../../core/utils/image_save_utils.dart';
import '../../core/utils/localization_extension.dart';
import '../../core/utils/nai_resolution_adapter.dart';
import '../../data/models/image/image_params.dart';
import '../../data/models/style_explore/style_book.dart';
import '../../data/models/user/user_subscription.dart';
import '../../data/providers/auth_provider.dart';
import '../../data/repositories/gallery_folder_repository.dart';
import '../../data/services/gallery/gallery_file_changes.dart';
import '../../data/services/style_book_store.dart';
import '../providers/cost_estimate_provider.dart';
import '../providers/generation/image_workflow_controller.dart';
import '../providers/generation/local_upscale_provider.dart';
import '../providers/image_generation_provider.dart';
import '../providers/krita/krita_bridge_notifier.dart';
import '../providers/local_gallery_provider.dart';
import '../providers/nai_agent/nai_agent_window_controller.dart';
import '../providers/opus_battery_provider.dart';
import '../providers/prompt_block_library_provider.dart';
import '../providers/settings_navigation_provider.dart';
import '../providers/subscription_provider.dart';
import '../router/app_router.dart';
import '../screens/generation/services/generation_save_service.dart';
import '../ui/gen/gen_header.dart';
import '../ui/kit/ui_colors.dart';
import '../ui/kit/ui_controls.dart';
import '../ui/kit/ui_text.dart';
import '../ui/style_lab/style_lab_page.dart';
import '../utils/asset_protection_guard.dart';
import '../utils/dropped_file_reader.dart';
import '../widgets/common/app_toast.dart';
import '../widgets/common/image_detail/image_detail_data.dart';
import '../widgets/navigation/integrated_title_bar.dart';
import 'blocks_dock_wiring.dart';
import 'generation_backend.dart';
import 'generation_data_wiring.dart';
import 'nai_agent_generation_host.dart';
import 'style_explore_platform.dart';

final styleBookStoreProvider = FutureProvider<StyleBookStore>(
  (ref) async =>
      StyleBookStore(Directory(await getUserAssetPath('style_preferences'))),
);

final styleLabProvider = ChangeNotifierProvider<StyleLabSession>((ref) {
  final session = StyleLabSession(ref)..load();
  final unregister = DesktopAppShutdownService.registerCleanup(
    session.flush,
    name: 'Style Lab preferences',
  );
  ref.onDispose(unregister);
  return session;
});

/// Read the whole saved positive body without creating or rolling a prompt instance.
LabBlock? styleLabBlockById(PromptBlockLibraryState? library, String id) {
  final block = library?.blockById(id);
  if (block == null || block.isArchived) return null;
  return (
    id: block.id,
    title: block.displayTitle,
    content: block.content,
    preview: block.thumbnail,
  );
}

int _quote(ImageParams request, UserSubscription? subscription) =>
    generationRequestCost(
      request,
      const ImageWorkflowState(),
      subscription,
      1,
      batchCountOverride: 1,
    );

class _StyleQuota extends ConsumerWidget {
  const _StyleQuota(this.scene, this.openRight);
  final StyleScene scene;
  final bool openRight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Estimation needs no sampled artists and must never advance learning.
    final request = scene.request();
    final sub = ref.watch(
      subscriptionNotifierProvider.select((s) => s.subscription),
    );
    return GenQuotaCapsule(
      openRight: openRight,
      fillColor: context.ui.labBox,
      quota: ref.watch(
        generationQuotaProvider(request.modelSpec.opusUsageLimit),
      ),
      cost: _quote(request, sub),
      steps: request.steps,
      onRefresh: () =>
          ref.read(subscriptionNotifierProvider.notifier).refreshBalance(),
      onSettings: () {
        ref.read(settingsGenerationOpenRequestProvider.notifier).state++;
        context.go('${AppRoutes.settings}?section=generation');
      },
      onDismissLowNotice: () =>
          ref.read(opusLowBatteryNoticeProvider.notifier).state = null,
    );
  }
}

Future<StyleProposal> _plan(
  List<StyleBlock> blocks,
  List<StyleSignal> signals,
  StyleMode mode,
  int cursor,
  int librarySeed,
) => Isolate.run(
  () => StylePlanner.propose(
    blocks,
    signals,
    mode,
    cursor,
    librarySeed: librarySeed,
  ),
);

/// The shell releases inactive pages. Keep a pending request and any
/// temporary preferences alive without retaining a BuildContext.
class StyleLabSession extends ChangeNotifier {
  StyleLabSession(this.ref);
  final Ref ref;
  StyleBook? book;
  late StyleBookStore _store;
  final savedIds = <String>{};
  bool loading = false, busy = false, failedSave = false;
  bool _closed = false, _cancelled = false, _submitted = false;
  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }

  void _notify() {
    if (!_closed) notifyListeners();
  }

  Future<void> flush() async {
    if (book != null) await _store.flush();
  }

  Future<void> load() async {
    if (loading || book != null) return;
    loading = true;
    try {
      _store = await ref.read(styleBookStoreProvider.future);
      await _store.beginSession();
      book = await _store.load(currentL10n.styleLabDefault);
    } catch (e, s) {
      AppLogger.e('Cannot load style preferences', e, s, 'StyleLab');
    } finally {
      loading = false;
      _notify();
    }
  }

  Future<void> save() async {
    if (_closed || book == null) return;
    _notify();
    try {
      await _store.save(book!);
      if (failedSave) {
        failedSave = false;
        _notify();
      }
    } catch (e, s) {
      failedSave = true;
      _notify();
      AppLogger.e('Cannot save style preferences', e, s, 'StyleLab');
    }
  }

  void markSaved(String imageId) {
    if (savedIds.add(imageId)) _notify();
  }

  bool get blocked =>
      ref.read(imageGenerationNotifierProvider).isGenerating ||
      ref.read(styleGenerationProvider).isGenerating ||
      (ref.exists(kritaBridgeNotifierProvider) &&
          ref.read(kritaBridgeNotifierProvider).isBridgeGenerating) ||
      ref.read(imageWorkflowControllerProvider).isToolRunning ||
      ref.read(localUpscaleTaskProvider).running ||
      ref.read(generationEncodingReferencesProvider).isNotEmpty;

  void cancel() {
    if (!busy || _closed || _cancelled) return;
    _cancelled = true;
    if (_submitted && ref.read(styleGenerationProvider).isGenerating) {
      ref.read(styleGenerationProvider.notifier).cancel();
    }
  }

  Future<String?> generate(Future<bool> Function(int, String) confirm) async {
    final data = book;
    if (data == null || busy || !data.active.ready || blocked) return null;
    busy = true;
    _cancelled = false;
    _notify();
    final lib = data.active;
    final original = data.scene;
    final stamp = lib.clock;
    try {
      final accountIsCurrent = ref
          .read(generationBackendProvider)
          .captureAccount();
      bool valid() =>
          !_closed &&
          !_cancelled &&
          lib == data.active &&
          stamp == lib.clock &&
          original == data.scene &&
          accountIsCurrent();
      final proposal = await _plan(
        lib.blocks,
        lib.learningHistory,
        lib.mode,
        lib.randomState,
        lib.seed,
      );
      if (!valid()) return null;
      final request = original.request(proposal.signal);
      int quote() =>
          _quote(request, ref.read(subscriptionNotifierProvider).subscription);
      final cost = quote();
      if (!await confirm(cost, request.model) || _closed || _cancelled) {
        return null;
      }
      if (!valid() || blocked || cost != quote()) {
        return currentL10n.bridge_conflict;
      }
      ImageParams? resolved;
      _submitted = true;
      final result = await ref
          .read(styleGenerationProvider.notifier)
          .generateStyleSnapshot(
            request,
            onPrepared: (snapshot) => resolved = snapshot,
          );
      _submitted = false;
      if (!valid()) return null;
      final actual = resolved;
      if (result == null || result.imageBytes.isEmpty || actual == null) {
        return ref.read(styleGenerationProvider).errorMessage ??
            currentL10n.styleLabError;
      }
      if (actual.vibeReferencesV4.isNotEmpty &&
          !listEquals(request.vibeReferencesV4, actual.vibeReferencesV4)) {
        data.scene = original.withParams(
          original.params.copyWith(vibeReferencesV4: actual.vibeReferencesV4),
        );
      }
      lib.present(
        proposal,
        data.scene,
        StyleImage.memory(result.imageBytes),
        result.seed,
        actual.prompt,
      );
      unawaited(save());
      return null;
    } catch (e, s) {
      AppLogger.e('Style request failed', e, s, 'StyleLab');
      return _cancelled || _closed ? null : currentL10n.styleLabError;
    } finally {
      busy = _submitted = false;
      _notify();
    }
  }
}

/// Builds save detail metadata for a Style Lab frame from its effective request,
/// reusing [ImageSaveUtils.metadataFromImageParams] so pure-pixel images preserve
/// characters, coordinates, references, presets and model options.
GeneratedImageDetailData buildStyleLabSaveDetail(
  StyleFrame frame,
  Uint8List bytes,
) {
  final req = frame.scene.request(frame.signal);
  final prompt = frame.prompt.isNotEmpty ? frame.prompt : req.prompt;
  return GeneratedImageDetailData(
    imageBytes: bytes,
    id: frame.image.id,
    metadata: ImageSaveUtils.metadataFromImageParams(
      params: req,
      actualSeed: frame.seed,
      promptOverride: prompt,
      includePreciseReferenceImages: true,
    ),
  );
}

class StyleLabWiring extends ConsumerStatefulWidget {
  const StyleLabWiring({super.key});
  @override
  ConsumerState<StyleLabWiring> createState() => _StyleLabWiringState();
}

class _StyleLabWiringState extends ConsumerState<StyleLabWiring> {
  late final StateController<({bool fullscreen, bool captionOverStage})> chrome;
  late final StateController<Object?> owner;
  final token = Object();
  @override
  void initState() {
    super.initState();
    chrome = ref.read(styleExploreWindowProvider.notifier);
    owner = ref.read(styleExploreWindowOwnerProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        owner.state = token;
        chrome.state = (fullscreen: false, captionOverStage: false);
      }
    });
  }

  @override
  void dispose() {
    scheduleMicrotask(() {
      if (chrome.mounted && owner.mounted && owner.state == token) {
        owner.state = null;
        chrome.state = (fullscreen: false, captionOverStage: false);
      }
    });
    super.dispose();
  }

  Future<bool> _save(StyleFrame frame) async {
    try {
      final bytes =
          frame.image.bytes ??
          (frame.image.path != null
              ? await File(frame.image.path!).readAsBytes()
              : null);
      if (bytes == null || bytes.isEmpty) {
        if (mounted) {
          AppToast.error(context, context.l10n.styleLabError);
        }
        return false;
      }
      final saveDirPath = await GalleryFolderRepository.instance.getRootPath();
      if (saveDirPath == null) return false;
      final detail = buildStyleLabSaveDetail(frame, bytes);
      final path = await GenerationSaveService.saveToDirectory(
        detail,
        rootPath: saveDirPath,
      );
      if (!mounted) return true;
      await ref
          .read(localGalleryNotifierProvider.notifier)
          .applyFileChanges(GalleryFileChanges()..files.add(path));
      ref.read(styleLabProvider).markSaved(frame.image.id);
      if (mounted) {
        AppToast.success(context, context.l10n.image_imageSaved(saveDirPath));
      }
      return true;
    } catch (e, s) {
      AppLogger.e('Style save failed', e, s, 'StyleLab');
      if (mounted) {
        AppToast.error(context, context.l10n.image_saveFailed(e.toString()));
      }
      return false;
    }
  }

  Future<void> _generate() async {
    final error = await ref.read(styleLabProvider).generate((
      cost,
      model,
    ) async {
      if (!mounted || !TickerMode.valuesOf(context).enabled) return false;
      final allowed = await AssetProtectionGuard.confirmHighAnlasCost(
        context: context,
        ref: ref,
        cost: cost,
        model: model,
      );
      return allowed && mounted && TickerMode.valuesOf(context).enabled;
    });
    if (mounted && error != null) AppToast.error(context, error);
  }

  void _invalid() {
    if (mounted) AppToast.warning(context, context.l10n.styleLabInvalid);
  }

  Uint8List? _image(Uint8List? bytes) {
    if (bytes != null && NaiResolutionAdapter.readImageSize(bytes) != null) {
      return bytes;
    }
    _invalid();
    return null;
  }

  Future<Uint8List?> _pick() async {
    try {
      final files = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: true,
      );
      if (files == null) return null;
      return _image(files.files.single.bytes);
    } catch (_) {
      _invalid();
      return null;
    }
  }

  Future<T?> _read<T extends Object>(DataReader reader, ValueFormat<T> format) {
    final result = Completer<T?>();
    reader.getValue(format, result.complete, onError: result.completeError);
    return result.future.timeout(DroppedFileReader.readTimeout);
  }

  Widget _drop(
    Widget child, {
    ValueChanged<String>? text,
    ValueChanged<Uint8List>? image,
  }) {
    final formats = <DataFormat>[
      Formats.fileUri,
      if (text != null) Formats.plainText,
      if (image != null) ...[Formats.png, Formats.jpeg, Formats.webp],
    ];
    return DropRegion(
      formats: formats,
      hitTestBehavior: HitTestBehavior.opaque,
      onDropOver: (event) =>
          event.session.allowedOperations.contains(DropOperation.copy) &&
              event.session.items.any((item) => formats.any(item.canProvide))
          ? DropOperation.copy
          : DropOperation.none,
      onPerformDrop: (event) async {
        final reader = event.session.items.firstOrNull?.dataReader;
        if (reader == null) return;
        try {
          if (image != null) {
            final data = await DroppedFileReader.capture(
              reader,
              allowRemoteImages: false,
            );
            final bytes = _image(data?.bytes);
            if (mounted && bytes != null) image(bytes);
          } else if (text != null) {
            String? value;
            if (reader.canProvide(Formats.fileUri)) {
              final uri = await _read(reader, Formats.fileUri);
              if (uri == null ||
                  uri.scheme != 'file' ||
                  !uri.path.toLowerCase().endsWith('.txt')) {
                return _invalid();
              }
              value = await File.fromUri(uri).readAsString();
            } else {
              value = await _read(reader, Formats.plainText);
            }
            if (mounted && value != null) text(value);
          }
        } catch (_) {
          _invalid();
        }
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(styleLabProvider);
    final data = session.book;
    final fullscreen = ref.watch(styleExploreWindowProvider).fullscreen;
    final expanded =
        NaiAgentIntegrationScope.activeOf(context) &&
        (ref.watch(
              naiAgentWindowControllerProvider.select(
                (s) => s.presentationExpanded,
              ),
            ) ??
            false);
    final blocked =
        !ref.watch(authNotifierProvider.select((s) => s.isAuthenticated)) ||
        ref.watch(
          kritaBridgeNotifierProvider.select((s) => s.isBridgeGenerating),
        ) ||
        ref.watch(
          imageGenerationNotifierProvider.select((s) => s.isGenerating),
        ) ||
        ref.watch(
          imageWorkflowControllerProvider.select((s) => s.isToolRunning),
        ) ||
        ref.watch(localUpscaleTaskProvider.select((s) => s.running)) ||
        ref.watch(
          generationEncodingReferencesProvider.select((s) => s.isNotEmpty),
        );
    final progress = ref.watch(
      styleGenerationProvider.select((s) => s.isGenerating ? s.progress : 0.0),
    );
    return Material(
      type: MaterialType.transparency,
      child: WindowChromePage(
        captionHeight: expanded ? null : 61,
        hideCaptions: fullscreen,
        child: NaiAgentGenerationHost(
          minimumPageWidth: 650,
          child: data == null
              ? Center(
                  child: session.loading
                      ? const UiSpinner()
                      : UiPressable(
                          onTap: session.load,
                          builder: (ctx, over) => Text(
                            '${ctx.l10n.styleLabLoadError}  ${ctx.l10n.common_retry}',
                            style: UiText.sans(14, color: ctx.ui.ink),
                          ),
                        ),
                )
              : StyleLabPage(
                  book: data,
                  quota: ({required openRight}) =>
                      _StyleQuota(data.scene, openRight),
                  changed: session.save,
                  generate: _generate,
                  cancel: session.cancel,
                  pick: _pick,
                  drop: _drop,
                  save: _save,
                  savedIds: session.savedIds,
                  busy: session.busy,
                  blocked: blocked,
                  progress: progress,
                  error: session.failedSave
                      ? context.l10n.styleLabSaveError
                      : null,
                  retrySave: session.save,
                  blockPicker: (selection) =>
                      BlocksDockWiring(selection: selection),
                  readBlock: (id) => styleLabBlockById(
                    ref.read(promptBlockLibraryNotifierProvider).valueOrNull,
                    id,
                  ),
                ),
        ),
      ),
    );
  }
}
