import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Import for locale-aware string comparison

import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/localization_extension.dart';
import '../../../../core/utils/vibe_file_parser.dart';
import '../../../../core/utils/vibe_performance_diagnostics.dart';
import '../../../../data/models/vibe/vibe_library_entry.dart';
import '../../../../data/models/vibe/vibe_reference.dart';
import '../../../../data/services/vibe_file_storage_service.dart';
import '../../../../data/services/vibe_library_storage_service.dart';
import '../../../providers/image_generation_provider.dart';
import '../../../providers/vibe_library_provider.dart';
import '../../../widgets/common/app_toast.dart';
import '../../../widgets/common/editable_double_field.dart';
import '../../../ui/kit/ui_colors.dart';
import '../../../ui/kit/ui_studio_controls.dart';
import '../../../ui/kit/ui_studio_dialog.dart';
import '../../../ui/kit/ui_text.dart';
import '../../../ui/refs/refs_contract.dart';
import '../../../wiring/refs_generation_target.dart';
import '../../../wiring/refs_picker_wiring.dart';
import '../../../wiring/refs_platform.dart';

/// Vibe 导入处理器
///
/// 封装 Vibe 文件导入相关逻辑，包括：
/// - 从文件系统选择并导入 Vibe 文件
/// - 即时编码处理
/// - 保存到 Vibe 库
/// - 从 Vibe 库导入
class VibeImportHandler {
  VibeImportHandler({required this.ref, required this.context});

  final WidgetRef ref;
  final BuildContext context;

  static const String _tag = 'VibeImportHandler';

  /// 从文件系统选择并导入 Vibe 文件
  ///
  /// 支持格式：png, jpg, jpeg, webp, naiv4vibe, naiv4vibebundle
  /// 对于原始图片，会显示编码确认对话框
  Future<void> importFromFiles() async {
    final span = VibePerformanceDiagnostics.start(
      'importHandler.importFromFiles',
    );
    var pickedFiles = 0;
    var parsedFiles = 0;
    var parsedVibes = 0;
    var addedVibes = 0;
    var encodedFiles = 0;
    var autoSavedFiles = 0;
    try {
      // 使用 withData: false 提高文件选择器打开速度
      // 通过路径异步读取文件内容，避免阻塞 UI
      // lockParentWindow: true 在 Windows 上可提高对话框打开性能
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: [
          'png',
          'jpg',
          'jpeg',
          'webp',
          'naiv4vibe',
          'naiv4vibebundle',
        ],
        allowMultiple: true,
        withData: false,
        lockParentWindow: true,
      );

      if (result != null && result.files.isNotEmpty) {
        pickedFiles = result.files.length;
        final notifier = ref.read(generationParamsNotifierProvider.notifier);

        final model = ref.read(generationParamsNotifierProvider).model;

        for (final file in result.files) {
          Uint8List? bytes;
          final String fileName = file.name;

          // 优先使用已加载的字节（如果有），否则通过路径读取
          if (file.bytes != null) {
            bytes = file.bytes;
          } else if (file.path != null) {
            bytes = await File(file.path!).readAsBytes();
          }

          if (bytes != null) {
            try {
              final detailed = await VibeFileParser.parseFileDetailed(
                fileName,
                bytes,
                preferredModel: model,
              );
              var vibes = [for (final item in detailed) item.vibe];
              final preservedEncodings = [
                for (final item in detailed) item.encodings,
              ];
              parsedFiles++;
              parsedVibes += vibes.length;

              // 检查是否需要编码
              final needsEncoding = vibes.any(
                (v) => v.sourceType == VibeSourceType.rawImage,
              );

              // 如果需要编码，显示确认对话框
              var encodeNow = false;
              var autoSaveToLibrary = false;
              if (needsEncoding && context.mounted) {
                final dialogResult = await _showEncodingConfirmDialog(fileName);

                if (dialogResult == null || !dialogResult.$1) {
                  continue; // 用户取消，跳过此文件
                }
                encodeNow = dialogResult.$2;
                autoSaveToLibrary = dialogResult.$3;

                // 如果需要提前编码
                if (encodeNow && context.mounted) {
                  final encodedVibes = await _encodeVibesNow(vibes);
                  if (!context.mounted) continue;
                  if (encodedVibes != null) {
                    vibes = encodedVibes;
                    encodedFiles++;
                    // 编码成功后自动保存到库
                    if (autoSaveToLibrary && context.mounted) {
                      await _saveEncodedVibesToLibrary(
                        encodedVibes,
                        fileName,
                        preservedEncodings: preservedEncodings,
                      );
                      autoSavedFiles++;
                    }
                  } else {
                    // 编码失败，询问是否继续添加未编码的
                    final continueAnyway = await _showEncodingFailedDialog();
                    if (continueAnyway != true) {
                      continue; // 跳过此文件
                    }
                  }
                }
              }

              notifier.addVibeReferences(vibes);
              addedVibes += vibes.length;
            } catch (e) {
              if (context.mounted) {
                AppLogger.e('Failed to parse file: $fileName', e, null, _tag);
                AppToast.error(
                  context,
                  context.l10n.vibe_import_fileParseFailed,
                );
              }
            }
          }
        }
        // 保存生成状态
        await notifier.saveGenerationState();
      }
    } catch (e) {
      AppLogger.e('File selection failed', e, null, _tag);
      if (context.mounted) {
        AppToast.error(context, context.l10n.vibe_import_fileSelectionFailed);
      }
    } finally {
      span.finish(
        details: {
          'pickedFiles': pickedFiles,
          'parsedFiles': parsedFiles,
          'parsedVibes': parsedVibes,
          'addedVibes': addedVibes,
          'encodedFiles': encodedFiles,
          'autoSavedFiles': autoSavedFiles,
        },
      );
    }
  }

  /// 导入已经由拖拽读取到的单个 Vibe/图片文件。
  ///
  /// 用于局部 DropRegion，保留与“从文件添加”一致的解析和编码确认行为。
  Future<int> importDroppedFile({
    required String fileName,
    required Uint8List bytes,
  }) async {
    final span = VibePerformanceDiagnostics.start(
      'importHandler.importDroppedFile',
      details: {'fileName': fileName},
    );
    var parsedVibes = 0;
    var addedVibes = 0;
    var encoded = false;
    try {
      final notifier = ref.read(generationParamsNotifierProvider.notifier);
      final model = ref.read(generationParamsNotifierProvider).model;
      final detailed = await VibeFileParser.parseFileDetailed(
        fileName,
        bytes,
        preferredModel: model,
      );
      var vibes = [for (final item in detailed) item.vibe];
      final preservedEncodings = [for (final item in detailed) item.encodings];
      parsedVibes = vibes.length;

      final needsEncoding = vibes.any(
        (v) => v.sourceType == VibeSourceType.rawImage,
      );

      if (needsEncoding && context.mounted) {
        final dialogResult = await _showEncodingConfirmDialog(fileName);
        if (dialogResult == null || !dialogResult.$1) {
          return 0;
        }

        final encodeNow = dialogResult.$2;
        final autoSaveToLibrary = dialogResult.$3;
        if (encodeNow && context.mounted) {
          final encodedVibes = await _encodeVibesNow(vibes);
          if (!context.mounted) {
            return 0;
          }

          if (encodedVibes != null) {
            vibes = encodedVibes;
            encoded = true;
            if (autoSaveToLibrary && context.mounted) {
              await _saveEncodedVibesToLibrary(
                encodedVibes,
                fileName,
                preservedEncodings: preservedEncodings,
              );
            }
          } else {
            final continueAnyway = await _showEncodingFailedDialog();
            if (continueAnyway != true) {
              return 0;
            }
          }
        }
      }

      final beforeCount = ref
          .read(generationParamsNotifierProvider)
          .vibeReferencesV4
          .length;
      notifier.addVibeReferences(vibes);
      await notifier.saveGenerationState();

      final afterCount = ref
          .read(generationParamsNotifierProvider)
          .vibeReferencesV4
          .length;
      if (afterCount > beforeCount) {
        addedVibes = afterCount - beforeCount;
      }
      return addedVibes;
    } catch (e) {
      AppLogger.e('Failed to parse dropped file: $fileName', e, null, _tag);
      if (context.mounted) {
        AppToast.error(context, context.l10n.vibe_import_fileParseFailed);
      }
      return 0;
    } finally {
      span.finish(
        details: {
          'parsedVibes': parsedVibes,
          'addedVibes': addedVibes,
          'encoded': encoded,
        },
      );
    }
  }

  /// 显示编码确认对话框
  Future<(bool confirmed, bool encode, bool autoSave)?>
  _showEncodingConfirmDialog(String fileName) async {
    final l10n = context.l10n;
    return showStudioDialog<(bool confirmed, bool encode, bool autoSave)>(
      context: context,
      builder: (context) {
        var encodeChecked = true;
        var autoSaveChecked = true;
        return StatefulBuilder(
          builder: (context, setState) {
            final c = context.ui;
            final confirmButtonText = encodeChecked
                ? l10n.vibe_import_encodeNow
                : l10n.vibe_addImageOnly;

            return StudioDialogFrame(
              width: 440,
              title: l10n.vibe_import_noEncodingData,
              subtitle: fileName,
              icon: Icons.auto_awesome_outlined,
              onClose: () => Navigator.of(context).pop((false, false, false)),
              body: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.vibe_import_encodingCost,
                    style: UiText.sans(
                      12.5,
                      weight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l10n.vibe_import_confirmCost,
                    style: UiText.sans(12, color: c.muted, height: 1.45),
                  ),
                  const SizedBox(height: 14),
                  StudioCheckRow(
                    value: encodeChecked,
                    dense: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 5,
                    ),
                    title: l10n.vibe_import_encodeNow,
                    onChanged: (value) {
                      setState(() {
                        encodeChecked = value;
                        if (!encodeChecked) {
                          autoSaveChecked = false;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 4),
                  StudioCheckRow(
                    value: autoSaveChecked,
                    dense: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 5,
                    ),
                    title: l10n.vibe_import_autoSave,
                    onChanged: encodeChecked
                        ? (value) {
                            setState(() {
                              autoSaveChecked = value;
                            });
                          }
                        : null,
                  ),
                ],
              ),
              actions: [
                StudioDialogBtn(
                  label: context.l10n.common_cancel,
                  onPressed: () =>
                      Navigator.of(context).pop((false, false, false)),
                ),
                StudioDialogBtn(
                  label: confirmButtonText,
                  tone: StudioDialogBtnTone.primary,
                  onPressed: () => Navigator.of(
                    context,
                  ).pop((true, encodeChecked, autoSaveChecked)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// 显示编码失败对话框
  Future<bool?> _showEncodingFailedDialog() async {
    final l10n = context.l10n;
    return showStudioDialog<bool>(
      context: context,
      builder: (context) => StudioDialogFrame(
        width: 410,
        title: l10n.vibe_import_encodingFailed,
        icon: Icons.warning_amber_rounded,
        warning: true,
        showHeaderDivider: false,
        onClose: () => Navigator.of(context).pop(false),
        body: Text(
          l10n.vibe_import_encodingFailedMessage,
          style: UiText.sans(13, color: context.ui.muted, height: 1.5),
        ),
        actions: [
          StudioDialogBtn(
            label: l10n.common_cancel,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          StudioDialogBtn(
            label: l10n.common_continue,
            tone: StudioDialogBtnTone.primary,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
  }

  /// 立即编码 Vibes（调用 API）
  Future<List<VibeReference>?> _encodeVibesNow(
    List<VibeReference> vibes,
  ) async {
    final span = VibePerformanceDiagnostics.start(
      'importHandler.encodeVibesNow',
      details: {
        'inputVibes': vibes.length,
        'rawImageVibes': vibes
            .where(
              (v) =>
                  v.sourceType == VibeSourceType.rawImage &&
                  v.rawImageData != null,
            )
            .length,
      },
    );
    var encodedCount = 0;
    var returnedCount = 0;
    final notifier = ref.read(generationParamsNotifierProvider.notifier);
    final params = ref.read(generationParamsNotifierProvider);
    final model = params.model;

    // 显示编码进度对话框，使用 rootNavigator 确保正确关闭
    final dialogCompleter = Completer<void>();
    BuildContext? dialogContext;

    unawaited(
      showStudioDialog<void>(
        context: context,
        barrierDismissible: false,
        useRootNavigator: true,
        builder: (ctx) {
          dialogContext = ctx;
          dialogCompleter.complete();
          return StudioDialogFrame(
            width: 340,
            title: context.l10n.vibe_import_encodingInProgress,
            showCloseButton: false,
            showHeaderDivider: false,
            body: Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: ctx.ui.ink,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    context.l10n.vibe_import_encodingInProgress,
                    style: UiText.sans(13, color: ctx.ui.muted),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    // 等待对话框显示完成
    await dialogCompleter.future;

    void closeDialog() {
      if (dialogContext != null && dialogContext!.mounted) {
        Navigator.of(dialogContext!).pop();
      }
    }

    try {
      final encodedVibes = <VibeReference>[];
      for (final vibe in vibes) {
        if (vibe.sourceType == VibeSourceType.rawImage &&
            vibe.rawImageData != null) {
          // 添加 30 秒超时保护，防止 API 无限卡住
          final encoding = await notifier
              .encodeVibeWithCache(
                vibe.rawImageData!,
                model: model,
                informationExtracted: vibe.infoExtracted,
                vibeName: vibe.displayName,
              )
              .timeout(
                const Duration(seconds: 30),
                onTimeout: () {
                  AppLogger.w(
                    'Vibe encoding timeout: ${vibe.displayName}',
                    _tag,
                  );
                  return null;
                },
              );

          if (encoding != null) {
            encodedVibes.add(
              buildEncodedImportVibe(vibe, encoding, model: model),
            );
            encodedCount++;
          } else {
            // 编码失败，保留原始 vibe
            encodedVibes.add(vibe);
          }
        } else {
          // 不需要编码或已有编码
          encodedVibes.add(vibe);
        }
      }

      closeDialog();

      // 检查是否全部编码成功
      final allEncoded = encodedVibes.every(
        (v) =>
            v.sourceType != VibeSourceType.rawImage ||
            v.vibeEncoding.isNotEmpty,
      );
      returnedCount = encodedVibes.length;

      if (allEncoded) {
        if (context.mounted) {
          AppToast.success(context, context.l10n.vibe_import_encodingComplete);
        }
        return encodedVibes;
      } else {
        if (context.mounted) {
          AppToast.warning(context, context.l10n.vibe_import_partialFailed);
        }
        return encodedVibes;
      }
    } on TimeoutException catch (e) {
      AppLogger.e('Vibe encoding timeout', e, null, _tag);
      closeDialog();
      if (context.mounted) {
        AppToast.error(context, context.l10n.vibe_import_timeout);
      }
      return null;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to encode vibes', e, stackTrace, _tag);
      closeDialog();
      return null;
    } finally {
      span.finish(
        details: {'encoded': encodedCount, 'returnedVibes': returnedCount},
      );
    }
  }

  /// 保存已编码的 Vibes 到库
  ///
  /// 会检查库中是否已存在相同的 vibe，如果存在则只更新使用记录
  Future<void> _saveEncodedVibesToLibrary(
    List<VibeReference> vibes,
    String baseName, {
    List<Map<String, dynamic>?>? preservedEncodings,
  }) async {
    final span = VibePerformanceDiagnostics.start(
      'importHandler.saveEncodedVibesToLibrary',
      details: {'vibes': vibes.length},
    );
    final storageService = ref.read(vibeLibraryStorageServiceProvider);
    var savedCount = 0;
    var reusedCount = 0;

    try {
      for (var i = 0; i < vibes.length; i++) {
        final vibe = vibes[i];
        final preserved =
            preservedEncodings != null && i < preservedEncodings.length
            ? preservedEncodings[i]
            : null;
        // 检查是否已存在相同的 vibe
        final existingEntry = await _findExistingEntry(storageService, vibe);

        AppLogger.d(
          'Saving Vibe: name=${vibe.displayName}, encoding=${vibe.vibeEncoding.substring(0, vibe.vibeEncoding.length > 20 ? 20 : vibe.vibeEncoding.length)}..., existing=${existingEntry?.id ?? "null"}',
          _tag,
        );

        if (existingEntry != null) {
          // 已存在：更新使用记录
          await storageService.incrementUsedCount(existingEntry.id);
          reusedCount++;
          AppLogger.d(
            'Vibe already exists, updating usage: ${existingEntry.id}',
            _tag,
          );
        } else {
          // 不存在：创建新条目
          final entry = VibeLibraryEntry.fromVibeReference(
            name: vibes.length == 1
                ? baseName
                : '$baseName - ${vibe.displayName}',
            vibeData: vibe,
          );
          await storageService.saveEntry(entry, preservedEncodings: preserved);
          savedCount++;
          AppLogger.i('New Vibe saved: ${entry.id}, name=${entry.name}', _tag);
        }
      }

      if (context.mounted) {
        final message = _buildSaveMessage(savedCount, reusedCount);
        AppToast.success(context, message);
        // 通知 Vibe 库刷新
        ref.read(vibeLibraryNotifierProvider.notifier).reload();
      }
    } catch (e, stackTrace) {
      AppLogger.e(
        'Failed to save encoded vibes to library',
        e,
        stackTrace,
        _tag,
      );
      if (context.mounted) {
        AppToast.error(context, context.l10n.vibe_saveToLibrary_saveFailed);
      }
    } finally {
      span.finish(details: {'saved': savedCount, 'reused': reusedCount});
    }
  }

  /// 在库中查找已存在的相同 vibe 条目
  ///
  /// 基于 vibeEncoding 或缩略图哈希进行匹配
  /// 返回匹配的条目，如果没有找到返回 null
  Future<VibeLibraryEntry?> _findExistingEntry(
    VibeLibraryStorageService storageService,
    VibeReference vibe,
  ) async {
    return storageService.findMatchingEntry(vibe);
  }

  /// 从库导入 Vibes
  ///
  /// 显示选择器对话框，支持替换或追加模式
  Future<void> importFromLibrary() async {
    final platform = ref.read(refsPlatformProvider);
    final target = ref.read(refsGenerationTargetProvider);
    final result = await RefsPickerWiring.show(context, kind: RefsKind.vibe);
    if (result == null || !context.mounted) return;
    try {
      final sent = await target.addVibes(
        result.keys,
        replace: result.replace,
        alive: () => context.mounted,
      );
      if (context.mounted) {
        platform.sent(context, sent.count, truncated: sent.truncated);
      }
    } catch (error) {
      if (context.mounted) platform.error(context, error);
    }
  }

  /// 从 bundle 提取 vibes 并添加到生成参数
  ///
  /// 返回实际添加的数量
  Future<int> extractAndAddBundleVibes(VibeLibraryEntry entry) async {
    return _addBundleVibesToGeneration(
      entry: entry,
      maxCount: 16,
      showToast: false,
    );
  }

  /// 添加 bundle vibes 到生成参数
  Future<int> _addBundleVibesToGeneration({
    required VibeLibraryEntry entry,
    required int maxCount,
    required bool showToast,
  }) async {
    final span = VibePerformanceDiagnostics.start(
      'importHandler.addBundleVibesToGeneration',
      details: {
        'entryId': entry.id,
        'bundledVibes': entry.bundledVibeCount,
        'maxCount': maxCount,
        'showToast': showToast,
      },
    );
    final notifier = ref.read(generationParamsNotifierProvider.notifier);
    final currentCount = ref
        .read(generationParamsNotifierProvider)
        .vibeReferencesV4
        .length;
    final availableSlots = maxCount - currentCount;
    var extractedCount = 0;

    try {
      if (availableSlots <= 0 || entry.filePath == null) return 0;

      final fileStorage = VibeFileStorageService();
      final model = ref.read(generationParamsNotifierProvider).model;
      final extractLimit = entry.bundledVibeCount
          .clamp(0, availableSlots)
          .toInt();
      final extractedVibes = await fileStorage.extractVibesFromBundle(
        entry.filePath!,
        limit: extractLimit,
        preferredModel: model,
      );

      if (extractedVibes.isNotEmpty) {
        // 设置 bundle 来源
        final vibesWithSource = extractedVibes
            .map((vibe) => vibe.copyWith(bundleSource: entry.displayName))
            .toList();
        notifier.addVibeReferences(vibesWithSource, recordUsage: false);

        if (showToast && context.mounted) {
          AppToast.success(
            context,
            context.l10n.vibe_addedCount(extractedVibes.length),
          );
        }
      }
      extractedCount = extractedVibes.length;

      return extractedVibes.length;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to extract vibes from bundle', e, stackTrace, _tag);
      return 0;
    } finally {
      span.finish(
        details: {
          'availableSlots': availableSlots,
          'extracted': extractedCount,
        },
      );
    }
  }

  /// 保存 Vibes 到库
  ///
  /// 显示保存对话框，允许用户设置名称和参数
  Future<void> saveToLibrary(List<VibeReference> vibes) async {
    if (vibes.isEmpty) return;

    final l10n = context.l10n;

    // 检查是否有未编码的原始图片
    final unencodedVibes = vibes.where((v) => v.vibeEncoding.isEmpty).toList();

    if (unencodedVibes.isNotEmpty) {
      AppToast.warning(
        context,
        l10n.vibe_saveToLibrary_saving(unencodedVibes.length),
      );
      return;
    }

    // 使用第一个 vibe 的默认值
    final storageService = ref.read(vibeLibraryStorageServiceProvider);
    final overwriteCandidate = await storageService.findOverwriteCandidate(
      vibes,
    );
    if (!context.mounted) {
      return;
    }

    final result = await showVibeLibrarySaveDialog(
      context,
      vibes,
      overwriteCandidate: overwriteCandidate,
    );

    if (result != null && context.mounted) {
      final name = result.name;
      final strength = result.strength;
      final infoExtracted = result.infoExtracted;
      final overwriteOriginal = result.overwriteOriginal;

      try {
        final generationParams = ref.read(generationParamsNotifierProvider);
        final paramsNotifier = ref.read(
          generationParamsNotifierProvider.notifier,
        );

        final preparedVibes = <VibeReference>[];
        for (final vibe in vibes) {
          final preparedVibe = await paramsNotifier
              .prepareVibeForLibraryParamSave(
                vibe,
                strength: strength,
                infoExtracted: infoExtracted,
                model: generationParams.model,
              );
          if (preparedVibe == null) {
            throw StateError(l10n.vibe_import_reencodeFailed(vibe.displayName));
          }
          preparedVibes.add(preparedVibe.normalizedForLibraryStorage());
        }

        await storageService.savePreparedVibes(
          name: name,
          vibes: preparedVibes,
          overwrite: overwriteOriginal ? overwriteCandidate : null,
        );
        if (context.mounted) {
          AppToast.success(
            context,
            l10n.vibe_saveToLibrary_saved(preparedVibes.length),
          );
          // 通知 Vibe 库刷新
          ref.read(vibeLibraryNotifierProvider.notifier).reload();
        }
      } catch (e, stackTrace) {
        AppLogger.e('Failed to save to library', e, stackTrace, _tag);
        if (context.mounted) {
          AppToast.error(context, context.l10n.vibe_saveToLibrary_saveFailed);
        }
      }
    }
  }

  /// 构建保存消息
  String _buildSaveMessage(int savedCount, int reusedCount) {
    final l10n = context.l10n;
    if (savedCount > 0 && reusedCount > 0) {
      return l10n.vibe_saveToLibrary_mixed(savedCount, reusedCount);
    } else if (savedCount > 0) {
      return l10n.vibe_saveToLibrary_saved(savedCount);
    } else {
      return l10n.vibe_saveToLibrary_reused(reusedCount);
    }
  }
}

Future<SaveVibeToLibraryResult?> showVibeLibrarySaveDialog(
  BuildContext context,
  List<VibeReference> vibes, {
  VibeLibraryEntry? overwriteCandidate,
}) {
  final firstVibe = vibes.first;
  final showInfoExtractedControl = shouldShowInfoExtractedForLibrarySave(vibes);
  return showDialog<SaveVibeToLibraryResult?>(
    context: context,
    builder: (dialogContext) => _SaveVibeToLibraryDialog(
      vibeCount: vibes.length,
      initialName: vibes.length == 1 ? firstVibe.displayName : '',
      initialStrength: firstVibe.strength,
      initialInfoExtracted: firstVibe.infoExtracted,
      showInfoExtractedControl: showInfoExtractedControl,
      overwriteCandidateName: overwriteCandidate?.displayName,
    ),
  );
}

class SaveVibeToLibraryResult {
  const SaveVibeToLibraryResult({
    required this.name,
    required this.strength,
    required this.infoExtracted,
    required this.overwriteOriginal,
  });

  final String name;
  final double strength;
  final double infoExtracted;
  final bool overwriteOriginal;
}

class _SaveVibeToLibraryDialog extends StatefulWidget {
  const _SaveVibeToLibraryDialog({
    required this.vibeCount,
    required this.initialName,
    required this.initialStrength,
    required this.initialInfoExtracted,
    required this.showInfoExtractedControl,
    this.overwriteCandidateName,
  });

  final int vibeCount;
  final String initialName;
  final double initialStrength;
  final double initialInfoExtracted;
  final bool showInfoExtractedControl;
  final String? overwriteCandidateName;

  @override
  State<_SaveVibeToLibraryDialog> createState() =>
      _SaveVibeToLibraryDialogState();
}

class _SaveVibeToLibraryDialogState extends State<_SaveVibeToLibraryDialog> {
  late final TextEditingController _nameController;
  late double _strengthValue;
  late double _infoExtractedValue;
  var _overwriteOriginal = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _strengthValue = widget.initialStrength;
    _infoExtractedValue = widget.initialInfoExtracted;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmedName = _nameController.text.trim();
    if (trimmedName.isEmpty) {
      return;
    }
    Navigator.of(context).pop(
      SaveVibeToLibraryResult(
        name: trimmedName,
        strength: _strengthValue,
        infoExtracted: _infoExtractedValue,
        overwriteOriginal: _overwriteOriginal,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final overwriteCandidateName = widget.overwriteCandidateName;
    return StudioDialogFrame(
      width: 440,
      title: l10n.vibe_saveToLibrary_title,
      subtitle: l10n.vibe_saveToLibrary_savingCount(widget.vibeCount),
      body: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            StudioField(
              label: l10n.vibe_saveToLibrary_nameLabel,
              child: StudioTextField(
                controller: _nameController,
                hint: l10n.vibe_saveToLibrary_nameHint,
                autofocus: true,
              ),
            ),
            _buildVibeDialogSlider(
              context,
              label: l10n.vibe_saveToLibrary_strength,
              value: _strengthValue,
              min: VibeReference.minSliderStrength,
              max: VibeReference.maxSliderStrength,
              unboundedInput: true,
              onChanged: (value) => setState(() => _strengthValue = value),
            ),
            if (widget.showInfoExtractedControl)
              _buildVibeDialogSlider(
                context,
                label: l10n.vibe_saveToLibrary_infoExtracted,
                value: _infoExtractedValue,
                min: VibeReference.minInfoExtracted,
                max: VibeReference.maxInfoExtracted,
                onChanged: (value) =>
                    setState(() => _infoExtractedValue = value),
              ),
            if (overwriteCandidateName != null)
              StudioCheckRow(
                value: _overwriteOriginal,
                bordered: true,
                dense: true,
                title: l10n.vibe_import_overwriteOriginalParams,
                subtitle: l10n.vibe_import_overwriteOriginalParamsHint(
                  overwriteCandidateName,
                ),
                onChanged: (value) =>
                    setState(() => _overwriteOriginal = value),
              ),
          ],
        ),
      ),
      actions: [
        StudioDialogBtn(
          label: l10n.common_cancel,
          onPressed: () => Navigator.of(context).pop(null),
        ),
        StudioDialogBtn(
          label: l10n.common_save,
          tone: StudioDialogBtnTone.primary,
          onPressed: _submit,
        ),
      ],
    );
  }
}

/// 构建保存对话框中的滑条
Widget _buildVibeDialogSlider(
  BuildContext context, {
  required String label,
  required double value,
  required double min,
  required double max,
  required ValueChanged<double> onChanged,
  bool unboundedInput = false,
}) {
  final sliderValue = value.clamp(min, max).toDouble();

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
          EditableDoubleField(
            value: value,
            min: unboundedInput ? null : min,
            max: unboundedInput ? null : max,
            decimals: 2,
            width: 64,
            onChanged: onChanged,
            textStyle: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
      Slider(
        value: sliderValue,
        min: min,
        max: max,
        divisions: 99,
        onChanged: onChanged,
      ),
    ],
  );
}

VibeLibraryEntry? findOriginalLibraryEntryForOverwrite(
  List<VibeReference> vibes,
  List<VibeLibraryEntry> entries,
) {
  if (vibes.length != 1) {
    return null;
  }

  final vibe = vibes.single;
  return entries.firstWhereOrNull((entry) => matchesOriginalVibe(entry, vibe));
}

bool shouldShowInfoExtractedForLibrarySave(List<VibeReference> vibes) {
  if (vibes.isEmpty) {
    return false;
  }
  return vibes.every((vibe) => vibe.canReencodeFromRawSource);
}

VibeReference buildEncodedImportVibe(
  VibeReference vibe,
  String encoding, {
  String? model,
}) {
  return vibe.withEncodedVibe(encoding, model: model);
}
