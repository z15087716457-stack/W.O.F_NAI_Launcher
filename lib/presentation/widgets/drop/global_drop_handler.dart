import 'package:nai_launcher/core/utils/primary_activator.dart';
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nai_launcher/core/utils/localization_extension.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:path/path.dart' as p;
import 'package:super_clipboard/super_clipboard.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../../../core/enums/precise_ref_type.dart';
import '../../../core/utils/app_logger.dart';
import '../../../data/models/gallery/nai_image_metadata.dart';
import '../../../data/models/metadata/metadata_import_options.dart';
import '../../../data/services/image_metadata_service.dart';
import '../../../core/utils/vibe_file_parser.dart';
import '../../../data/models/vibe/vibe_library_entry.dart';
import '../../../data/models/vibe/vibe_reference.dart';
import '../../../data/services/vibe_library_storage_service.dart';
import '../../../data/services/vibe_metadata_service.dart';
import '../../../core/constants/model_spec.dart';
import '../../providers/krita/bridge_draft_snapshot.dart';
import '../../ui/gen/gen_contract.dart';
import '../../wiring/generation_backend.dart';
import '../../wiring/generation_reference_imports.dart';
import '../../providers/image_generation_provider.dart';
import '../../providers/precise_ref_library_provider.dart';
import '../../providers/vibe_library_provider.dart';
import '../../router/app_router.dart';
import '../../ui/kit/ui_image_drop_overlay.dart';
import '../../utils/dropped_file_reader.dart';
import '../../utils/internal_drag_protocol.dart' as internal_drag;
import '../../utils/metadata_import_coordinator.dart';
import '../../utils/precise_ref_library_import_helper.dart';
import '../../ui/kit/ui_colors.dart';
import '../../ui/kit/ui_studio_dialog.dart';
import '../../ui/kit/ui_text.dart';
import '../common/app_toast.dart';
import 'image_destination_dialog.dart';
import 'prompt_block_drop_handler.dart';

Future<void> appendDroppedCharacterReference({
  required GenerationParamsNotifier notifier,
  required Uint8List image,
}) {
  // addPreciseReferenceFromImage stages the original bytes before its first
  // await, then replaces them after Director Reference normalization finishes.
  unawaited(
    notifier.addPreciseReferenceFromImage(
      image,
      type: PreciseRefType.characterAndStyle,
      strength: 1.0,
      fidelity: 1.0,
    ),
  );
  return Future<void>.value();
}

Future<NaiImageMetadata?> detectImportableDroppedImageMetadata(
  String fileName,
  Uint8List bytes,
) async {
  try {
    final metadata = await ImageMetadataService().getMetadataFromBytes(bytes);
    if (metadata != null && metadata.hasData) {
      AppLogger.i(
        'Detected NovelAI metadata in dropped image: $fileName',
        'DropHandler',
      );
      return metadata;
    }
  } catch (e) {
    AppLogger.d('Failed to detect NovelAI metadata: $e', 'DropHandler');
  }
  return null;
}

bool isGalleryInternalDragLocalData(Object? localData) {
  return internal_drag.isGalleryInternalDragLocalData(localData);
}

class _PasteImageIntent extends Intent {
  const _PasteImageIntent();
}

/// 全局拖拽处理器
///
/// 包装整个生成界面，监听拖拽事件
/// 当用户拖拽图片到界面任意位置时，弹出选择对话框
class GlobalDropHandler extends ConsumerStatefulWidget {
  /// A nested surface owns its drop policy, including areas that reject drops.
  static const excludedRegion = #excludeGlobalImageDrop;
  final Widget child;

  const GlobalDropHandler({
    super.key,
    required this.child,
    this.enabled = true,
  });
  final bool enabled;

  @override
  ConsumerState<GlobalDropHandler> createState() => _GlobalDropHandlerState();
}

class _GlobalDropHandlerState extends ConsumerState<GlobalDropHandler> {
  final _dropOverlay = OverlayPortalController();
  bool _isDragging = false;
  bool _isProcessing = false;
  bool _isReadingClipboard = false;

  Future<void> _handlePasteShortcut(VoidCallback? fallbackTextPaste) async {
    if (!widget.enabled || _isReadingClipboard || _isProcessing) {
      fallbackTextPaste?.call();
      return;
    }

    _isReadingClipboard = true;
    try {
      final pastedFile = await _safeReadClipboardFile();
      if (!mounted || !widget.enabled || pastedFile == null) {
        fallbackTextPaste?.call();
        return;
      }

      _showProcessingIndicator();
      try {
        await _processDroppedFile(pastedFile.fileName, pastedFile.bytes);
      } finally {
        _hideProcessingIndicator();
      }
    } finally {
      _isReadingClipboard = false;
    }
  }

  Future<DroppedFileData?> _safeReadClipboardFile() async {
    try {
      return await _readClipboardFile();
    } catch (e) {
      AppLogger.d(
        'Failed to inspect clipboard for pasted image: $e',
        'ClipboardPaste',
      );
      return null;
    }
  }

  Future<DroppedFileData?> _readClipboardFile() async {
    final clipboard = SystemClipboard.instance;
    if (clipboard == null) {
      return null;
    }

    final clipboardReader = await clipboard.read();
    for (final item in clipboardReader.items) {
      final fileData = await DroppedFileReader.read(
        item,
        allowVibeFiles: true,
        allowRemoteImages: false,
        logTag: 'ClipboardPaste',
      );
      if (fileData != null) {
        return fileData;
      }
    }
    return null;
  }

  VoidCallback? _createTextPasteFallback(BuildContext? focusedContext) {
    if (focusedContext == null) {
      return null;
    }
    return () {
      if (!focusedContext.mounted) {
        return;
      }
      Actions.maybeInvoke(
        focusedContext,
        const PasteTextIntent(SelectionChangedCause.keyboard),
      );
    };
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(
      controller: _dropOverlay,
      overlayLocation: OverlayChildLocation.rootOverlay,
      overlayChildBuilder: (_) => UiImageDropOverlay(processing: _isProcessing),
      child: Shortcuts(
        shortcuts: !widget.enabled
            ? const <ShortcutActivator, Intent>{}
            : const <ShortcutActivator, Intent>{
                PrimaryActivator(LogicalKeyboardKey.keyV): _PasteImageIntent(),
                SingleActivator(LogicalKeyboardKey.keyV, meta: true):
                    _PasteImageIntent(),
              },
        child: Actions(
          actions: <Type, Action<Intent>>{
            _PasteImageIntent: CallbackAction<_PasteImageIntent>(
              onInvoke: (intent) {
                final fallbackTextPaste = _createTextPasteFallback(
                  FocusManager.instance.primaryFocus?.context,
                );
                unawaited(_handlePasteShortcut(fallbackTextPaste));
                return null;
              },
            ),
          },
          child: DropRegion(
            formats: Formats.standardFormats,
            hitTestBehavior: HitTestBehavior.opaque,
            onDropOver: (event) {
              if (!widget.enabled || _isProcessing || _isReadingClipboard) {
                if (_isDragging) _setDragging(false);
                return DropOperation.none;
              }
              final hit = HitTestResult();
              GestureBinding.instance.hitTestInView(
                hit,
                event.position.global,
                View.of(context).viewId,
              );
              if (hit.path.any(
                (e) =>
                    e.target is RenderMetaData &&
                    (e.target as RenderMetaData).metaData ==
                        GlobalDropHandler.excludedRegion,
              )) {
                if (_isDragging) _setDragging(false);
                return DropOperation.none;
              }
              // Gallery drags have category-specific targets. History drags must
              // continue through the global image destination flow.
              final isGalleryInternalDrag = event.session.items.any(
                (item) => isGalleryInternalDragLocalData(item.localData),
              );

              if (isGalleryInternalDrag) {
                return DropOperation.none;
              }

              // 检查是否包含文件
              if (event.session.allowedOperations.contains(
                DropOperation.copy,
              )) {
                if (!_isDragging) {
                  _setDragging(true);
                }
                return DropOperation.copy;
              }
              return DropOperation.none;
            },
            onDropLeave: (event) {
              if (_isDragging) {
                _setDragging(false);
              }
            },
            onDropEnded: (_) {
              if (_isDragging) _setDragging(false);
            },
            onPerformDrop: (event) async {
              _setDragging(false);
              // 重要：不要等待 _handleDrop 完成，让拖放回调立即返回
              // 否则 Windows 拖放系统会卡死，导致资源管理器无响应
              unawaited(_handleDrop(event));
              return;
            },
            child: widget.child,
          ),
        ),
      ),
    );
  }

  Future<void> _handleDrop(PerformDropEvent event) async {
    if (!mounted || !widget.enabled || _isProcessing || _isReadingClipboard) {
      return;
    }
    // 显示处理中提示
    _showProcessingIndicator();

    try {
      // Start every native read while OLE still owns the drop, then keep only
      // independent futures. Dialogs and imports must not retain the session.
      final pending = [
        for (final item in List.of(event.session.items))
          Future<DroppedFileData?>.sync(() {
            final internal = internal_drag.resolveInternalHistoryDropPayload(
              item.localData,
              ref.read(imageGenerationNotifierProvider),
            );
            if (internal != null) return internal;
            final reader = item.dataReader;
            return reader == null
                ? null
                : DroppedFileReader.capture(
                    reader,
                    allowVibeFiles: true,
                    logTag: 'DropHandler',
                  );
          }).onError((error, stack) {
            AppLogger.w(
              'Failed to capture dropped item: $error',
              'DropHandler',
            );
            return null;
          }),
      ];
      var handledAny = false;
      for (final read in pending) {
        final fileData = await read;
        if (!mounted) return;
        if (fileData != null) {
          handledAny = true;
          await _processDroppedFile(fileData.fileName, fileData.bytes);
        }
      }
      if (!handledAny && mounted) {
        _showError(context.l10n.toast_unreadableDroppedImageSource);
      }
    } finally {
      // 关闭处理中提示
      _hideProcessingIndicator();
    }
  }

  void _setDragging(bool dragging) {
    setState(() => _isDragging = dragging);
    _syncDropOverlay();
  }

  void _syncDropOverlay() {
    if (_isDragging || _isProcessing) {
      _dropOverlay.show();
    } else {
      _dropOverlay.hide();
    }
  }

  /// 显示处理中指示器
  void _showProcessingIndicator() {
    if (!mounted) return;
    setState(() => _isProcessing = true);
    _syncDropOverlay();
  }

  /// 隐藏处理中指示器
  void _hideProcessingIndicator() {
    if (!mounted) return;
    setState(() => _isProcessing = false);
    _syncDropOverlay();
  }

  static const Set<String> _plainImageExtensions = {
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
    '.gif',
    '.bmp',
  };

  static bool _isPlainImageFile(String fileName) {
    final lower = fileName.toLowerCase();
    return _plainImageExtensions.any(lower.endsWith);
  }

  Future<void> _processDroppedFile(String fileName, Uint8List bytes) async {
    if (!mounted) return;

    // 检查是否为支持的文件类型
    if (!VibeFileParser.isSupportedFile(fileName)) {
      _showError(context.l10n.drop_unsupportedFormat);
      return;
    }

    // 检测当前是否为 Prompt 块库页面
    final currentPath = GoRouter.of(
      context,
    ).routeInformationProvider.value.uri.path;
    final isPromptBlockLibraryPage =
        currentPath == AppRoutes.promptBlockLibrary;

    // 如果是块库页面，使用块库专属拖拽处理
    if (isPromptBlockLibraryPage) {
      if (!_isPlainImageFile(fileName)) {
        _showError(context.l10n.drop_unsupportedFormat);
        return;
      }
      // The editor owns subsequent drops while the library import awaits Save.
      _dropOverlay.hide();
      await PromptBlockDropHandler.handle(
        context: context,
        ref: ref,
        fileName: fileName,
        bytes: bytes,
      );
      return;
    }

    // 如果是精准参考库页面，普通图片直接入库（服务 Ctrl+V 粘贴，
    // 同时兜底拖拽被外层接住的情况）；.naiv4vibe 等仍走通用对话框
    final isPreciseRefLibraryPage = currentPath == AppRoutes.preciseRefLibrary;
    if (isPreciseRefLibraryPage && _isPlainImageFile(fileName)) {
      await saveBytesToPreciseRefLibrary(
        ref,
        context,
        bytes,
        suggestedName: p.basenameWithoutExtension(fileName),
        // 正处于某个类型分类下时，粘贴入库跟随该分类
        type: ref.read(preciseRefLibraryNotifierProvider).typeFilter,
      );
      return;
    }

    // The destination picker may stay open while another window edits the
    // draft. Do not turn the old drop into an import on top of the new draft.
    final backend = ref.read(generationBackendProvider);
    final sameAccount = backend.captureAccount();
    final version = ref.read(bridgeDraftVersionProvider);
    final preferredModel = ref.read(generationParamsNotifierProvider).model;
    bool stillCurrent() =>
        mounted &&
        widget.enabled &&
        sameAccount() &&
        ref.read(bridgeDraftVersionProvider) == version;

    final l10n = context.l10n;
    final detectedMetadata = await detectImportableDroppedImageMetadata(
      fileName,
      bytes,
    );

    if (!mounted) return;

    // 检测是否包含 Vibe 元数据（仅 PNG）
    final detectedVibe = await _detectVibeMetadata(
      fileName,
      bytes,
      preferredModel: preferredModel,
    );

    // 检测是否为 bundle（多个 vibes），同时保留完整多模型编码映射
    final detectedVibeItems = await _detectAllVibesInPng(
      fileName,
      bytes,
      preferredModel: preferredModel,
    );

    if (!mounted) return;

    // 显示目标选择对话框
    final destination = await ImageDestinationDialog.show(
      context,
      imageBytes: bytes,
      fileName: fileName,
      metadata: detectedMetadata,
      detectedVibe: detectedVibe,
      isBundle: detectedVibeItems.length > 1,
    );

    if (destination == null || !mounted) return;

    if (destination.destination == ImageDestination.saveToVibeLibrary) {
      await _handleSaveToVibeLibrary(detectedVibeItems, l10n);
      return;
    }
    if (backend.busy) {
      _showError(l10n.bridge_busy);
      return;
    }
    if (!stillCurrent()) {
      _showError(l10n.bridge_conflict);
      return;
    }
    try {
      await _handleDestination(
        destination.destination,
        fileName,
        bytes,
        detectedVibe,
        detectedMetadata,
        l10n,
        destination.selection,
        stillCurrent,
      );
    } catch (error, stack) {
      if (!mounted) return;
      final reason = error is StateError ? error.message : null;
      if (reason == l10n.bridge_conflict ||
          reason == l10n.toast_styleReferenceLimit(16)) {
        _showError(reason!);
      } else if (backend.busy || reason == l10n.kritaBridge_busyGenerating) {
        _showError(l10n.bridge_busy);
      } else {
        AppLogger.e('Draft import failed', error, stack, 'DropHandler');
        _showError(l10n.vibe_import_importFailed);
      }
    }
  }

  Future<VibeReference?> _detectVibeMetadata(
    String fileName,
    Uint8List bytes, {
    String? preferredModel,
  }) async {
    if (!fileName.toLowerCase().endsWith('.png')) return null;

    try {
      final vibeService = VibeMetadataService();
      final vibe = await vibeService.extractVibeFromImage(
        bytes,
        preferredModel: preferredModel,
      );
      if (vibe != null) {
        AppLogger.i(
          'Detected pre-encoded Vibe in dropped image: ${vibe.displayName}',
          'DropHandler',
        );
      }
      return vibe;
    } catch (e) {
      AppLogger.d('Failed to detect Vibe metadata: $e', 'DropHandler');
      return null;
    }
  }

  /// 检测 PNG 中所有 Vibe 数据及多模型编码映射（支持 Bundle）
  Future<List<ParsedVibeItem>> _detectAllVibesInPng(
    String fileName,
    Uint8List bytes, {
    String? preferredModel,
  }) async {
    if (!fileName.toLowerCase().endsWith('.png')) return const [];

    try {
      final vibeService = VibeMetadataService();
      final items = await vibeService.extractAllVibesDetailedFromImage(
        bytes,
        preferredModel: preferredModel,
      );
      if (items.isNotEmpty) {
        AppLogger.i(
          'Detected ${items.length} Vibes in dropped image: ${items.map((item) => item.vibe.displayName).join(", ")}',
          'DropHandler',
        );
      }
      return items;
    } catch (e) {
      AppLogger.d('Failed to detect all Vibes: $e', 'DropHandler');
      return const [];
    }
  }

  Future<void> _handleDestination(
    ImageDestination destination,
    String fileName,
    Uint8List bytes,
    VibeReference? detectedVibe,
    NaiImageMetadata? metadata,
    AppLocalizations l10n,
    OfficialMetadataImportSelection? selection,
    bool Function() stillCurrent,
  ) async {
    final params = ref.read(generationParamsNotifierProvider);
    final imports = ref.read(generationReferenceImportsProvider);
    final spec = ModelSpecs.of(params.model);
    final backend = ref.read(generationBackendProvider);
    switch (destination) {
      case ImageDestination.img2img:
        await imports.files(
          GenDropTarget.img2img,
          () async => [GenerationReferenceFile(fileName, bytes)],
          alive: stillCurrent,
          onApplied: () => AppToast.success(context, l10n.drop_addedToImg2Img),
        );
      case ImageDestination.vibeTransfer:
      case ImageDestination.vibeTransferReuse:
      case ImageDestination.vibeTransferRaw:
        if (!spec.vibetransfer) {
          _showError(l10n.resourceWindow_errorUnsupported);
          return;
        }
        final reuse = destination == ImageDestination.vibeTransferReuse;
        final raw = destination == ImageDestination.vibeTransferRaw;
        final previous = params.vibeReferencesV4.length;
        var added = 0;
        await imports.vibes(
          () async {
            final values = reuse && detectedVibe != null
                ? [detectedVibe]
                : await VibeFileParser.parseFile(
                    fileName,
                    bytes,
                    preferredModel: params.model,
                  );
            added = values.length;
            if (added == 0) throw FormatException(l10n.vibeParseFailed);
            return [
              for (final vibe in values)
                if (raw && vibe.vibeEncoding.isNotEmpty)
                  vibe.copyWith(
                    vibeEncoding: '',
                    rawImageData: bytes,
                    sourceType: VibeSourceType.rawImage,
                  )
                else
                  vibe,
            ];
          },
          alive: stillCurrent,
          onApplied: () => AppToast.success(
            context,
            reuse
                ? previous > 0
                      ? l10n.toast_appendedPreencodedVibe
                      : l10n.toast_addedPreencodedVibe
                : _buildVibeMessage(previous, added, l10n),
          ),
        );
      case ImageDestination.characterReference:
        if (!spec.characterReferences) {
          _showError(l10n.resourceWindow_errorUnsupported);
          return;
        }
        if (params.preciseReferences.length >= ModelSpec.maxPreciseReferences) {
          _showError(l10n.gen_preciseLimit(ModelSpec.maxPreciseReferences));
          return;
        }
        await backend.captureDraft(alive: stillCurrent)(() {
          unawaited(
            appendDroppedCharacterReference(
              notifier: ref.read(generationParamsNotifierProvider.notifier),
              image: bytes,
            ),
          );
          AppToast.success(context, l10n.drop_addedToCharacterRef);
        });
      case ImageDestination.extractMetadata:
        if (metadata == null || !metadata.hasData || selection == null) {
          _showError(l10n.metadataImport_noDataFound);
          return;
        }
        late Future<int> applied;
        await backend.captureDraft(alive: stillCurrent)(() {
          applied = MetadataImportCoordinator.applyOfficialSelection(
            read: ref.read,
            metadata: metadata,
            selection: selection,
          );
        });
        final count = await applied;
        if (mounted) {
          AppToast.success(context, l10n.metadataImport_appliedCount(count));
        }
      case ImageDestination.saveToVibeLibrary:
        // Library-only writes are handled before checking the generation lock.
        return;
    }
  }

  String _buildVibeMessage(
    int currentCount,
    int addedCount,
    AppLocalizations l10n,
  ) {
    if (currentCount > 0) {
      return l10n.toast_appendedStyleReferences(addedCount);
    }
    return addedCount == 1
        ? l10n.drop_addedToVibe
        : l10n.drop_addedMultipleToVibe(addedCount);
  }

  /// 保存预编码 Vibe 到库（支持 Bundle，保留多模型编码）
  Future<void> _handleSaveToVibeLibrary(
    List<ParsedVibeItem> items,
    AppLocalizations l10n,
  ) async {
    if (items.isEmpty) return;
    final vibes = [for (final item in items) item.vibe];
    final preservedEncodings = [for (final item in items) item.encodings];

    // 检查是否有有效的编码数据
    final invalidVibes = vibes.where((v) => v.vibeEncoding.isEmpty).toList();
    if (invalidVibes.isNotEmpty) {
      AppToast.warning(
        context,
        l10n.toast_vibesMissingEncoding(invalidVibes.length),
      );
      return;
    }

    final isBundle = vibes.length > 1;
    final defaultName = isBundle
        ? vibes.first.displayName
        : vibes.first.displayName;

    // 显示保存对话框
    final nameController = TextEditingController(text: defaultName);
    final result = await showStudioDialog<bool>(
      context: context,
      builder: (ctx) => StudioDialogFrame(
        width: 420,
        title: isBundle
            ? '${l10n.vibe_saveToLibrary_saveAsBundle} (${vibes.length})'
            : l10n.vibe_saveToLibrary_title,
        showHeaderDivider: false,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            if (isBundle)
              Text(
                '${l10n.vibe_saveToLibrary_saveAsBundleDescription(vibes.length)}:\n'
                '${vibes.map((v) => '• ${v.displayName}').join('\n')}',
                style: UiText.sans(12, color: ctx.ui.muted, height: 1.5),
              ),
            StudioField(
              label: l10n.vibe_saveToLibrary_nameLabel,
              child: StudioTextField(
                controller: nameController,
                hint: l10n.vibe_saveToLibrary_nameHint,
                autofocus: true,
                onSubmitted: (_) {
                  if (nameController.text.trim().isNotEmpty) {
                    Navigator.of(ctx).pop(true);
                  }
                },
              ),
            ),
          ],
        ),
        actions: [
          StudioDialogBtn(
            label: l10n.common_cancel,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          StudioDialogBtn(
            label: l10n.common_save,
            tone: StudioDialogBtnTone.primary,
            onPressed: () {
              if (nameController.text.trim().isNotEmpty) {
                Navigator.of(ctx).pop(true);
              }
            },
          ),
        ],
      ),
    );

    if (result == true && mounted) {
      try {
        final storageService = ref.read(vibeLibraryStorageServiceProvider);

        if (isBundle) {
          // 保存为 Bundle
          await storageService.saveBundleEntry(
            vibes,
            name: nameController.text.trim(),
            preservedEncodings: preservedEncodings,
          );
        } else {
          // 保存单个 Vibe
          final entry = VibeLibraryEntry.fromVibeReference(
            name: nameController.text.trim(),
            vibeData: vibes.first,
          );
          await storageService.saveEntry(
            entry,
            preservedEncodings: preservedEncodings.firstOrNull,
          );
        }

        // 刷新库
        ref.read(vibeLibraryNotifierProvider.notifier).reload();

        if (mounted) {
          AppToast.success(
            context,
            isBundle
                ? l10n.toast_savedBundle(vibes.length)
                : l10n.toast_savedToVibeLibrary,
          );
        }
      } catch (e) {
        if (mounted) {
          AppToast.error(context, context.l10n.image_saveFailed(e.toString()));
        }
      }
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    AppToast.error(context, message);
  }
}
