import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nai_launcher/core/utils/localization_extension.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';

import '../../data/services/bulk_operation_service.dart';
import '../providers/bulk_operation_provider.dart';
import '../ui/kit/ui_colors.dart';
import '../ui/kit/ui_studio_dialog.dart';
import '../ui/kit/ui_text.dart';

/// Bulk operation progress dialog
///
/// Displays progress for long-running bulk operations with:
/// - Progress bar showing completion percentage
/// - Current item being processed
/// - Operation status and statistics
/// - Cancel button (when operation is cancellable)
///
/// 批量操作进度对话框
///
/// 显示长时间运行的批量操作的进度，包括：
/// - 显示完成百分比的进度条
/// - 当前正在处理的项目
/// - 操作状态和统计信息
/// - 取消按钮（当操作可取消时）
class BulkProgressDialog extends ConsumerStatefulWidget {
  /// Create bulk progress dialog
  const BulkProgressDialog({super.key});

  /// Show bulk progress dialog
  ///
  /// Returns true if operation completed successfully,
  /// false if cancelled or failed
  static Future<bool?> show(BuildContext context) {
    return showStudioDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const BulkProgressDialog(),
    );
  }

  @override
  ConsumerState<BulkProgressDialog> createState() => _BulkProgressDialogState();
}

class _BulkProgressDialogState extends ConsumerState<BulkProgressDialog> {
  var _cancelling = false;
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    // Watch bulk operation state
    final operationState = ref.watch(bulkOperationNotifierProvider);
    final state = operationState;

    // Auto-close when operation completes successfully
    if (state.isCompleted && !state.isOperationInProgress) {
      // Close dialog after a short delay to show completion
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Navigator.of(context).pop(true);
        }
      });
    }

    // Get operation type title
    final operationTitle = _getOperationTitle(state.currentOperation, l10n);

    // Get operation icon
    final operationIcon = _getOperationIcon(state.currentOperation);

    final c = context.ui;
    return StudioDialogFrame(
      width: 456,
      title: operationTitle,
      icon: operationIcon,
      danger: state.hasError,
      showCloseButton: !state.isOperationInProgress,
      closeTooltip: l10n.common_close,
      onClose: state.isOperationInProgress
          ? null
          : () => Navigator.of(context).pop(false),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.isOperationInProgress) ...[
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        state.totalItems > 0
                            ? l10n.bulkProgress_progress(
                                state.currentProgress,
                                state.totalItems,
                              )
                            : l10n.common_loading,
                        style: UiText.sans(
                          13,
                          weight: FontWeight.w500,
                          color: c.ink,
                        ),
                      ),
                      if (state.currentItem != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          state.currentItem!,
                          style: UiText.sans(11.5, color: c.muted),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                Text(
                  '${state.progressPercentage.toStringAsFixed(0)}%',
                  style: UiText.mono(13.5, weight: FontWeight.w600, color: c.ink),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: state.totalItems > 0
                    ? state.currentProgress / state.totalItems
                    : null,
                minHeight: 6,
                color: c.ink,
                backgroundColor: c.control,
              ),
            ),
          ],
          if (state.isCompleted && !state.isOperationInProgress) ...[
            Row(
              children: [
                Icon(Icons.check_circle_outline, color: c.ok, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _getCompletionMessage(state, l10n),
                    style: UiText.sans(13, color: c.ink),
                  ),
                ),
              ],
            ),
            if (state.lastResult != null) ...[
              const SizedBox(height: 12),
              _buildResultStats(context, state.lastResult!),
            ],
          ],
          if (state.hasError) ...[
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: c.error.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.error.withValues(alpha: .32)),
              ),
              child: Row(
                children: [
                  Icon(Icons.error_outline, color: c.error, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      state.error?.localized(l10n) ?? l10n.common_error,
                      style: UiText.sans(12, color: c.error),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
      actions: [
        if (state.isOperationInProgress)
          StudioDialogBtn(
            label: l10n.common_cancel,
            onPressed: _cancelling ? null : () => _handleCancel(context),
          )
        else if (state.hasError || state.isCompleted)
          StudioDialogBtn(
            label: l10n.common_close,
            tone: StudioDialogBtnTone.primary,
            onPressed: () => Navigator.of(context).pop(state.isCompleted),
          ),
      ],
    );
  }

  /// Build result statistics widget
  Widget _buildResultStats(BuildContext context, BulkOperationResult result) {
    final theme = Theme.of(context);
    final l10n = context.l10n;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Success count
              Icon(
                Icons.check_circle,
                color: theme.colorScheme.primary,
                size: 16,
              ),
              const SizedBox(width: 6),
              Text(
                l10n.bulkProgress_success(result.success),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 16),
              // Failed count
              if (result.failed > 0) ...[
                Icon(Icons.error, color: theme.colorScheme.error, size: 16),
                const SizedBox(width: 6),
                Text(
                  l10n.bulkProgress_failed(result.failed),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
          // Errors list (if any)
          if (result.errors.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              l10n.bulkProgress_errors,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
            const SizedBox(height: 4),
            ...result.errors
                .take(3)
                .map(
                  (error) => Padding(
                    padding: const EdgeInsets.only(left: 8, bottom: 2),
                    child: Text(
                      '• $error',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
            if (result.errors.length > 3)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  l10n.bulkProgress_moreErrors(result.errors.length - 3),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  /// Get operation type title
  String _getOperationTitle(
    BulkOperationType? operation,
    AppLocalizations l10n,
  ) {
    switch (operation) {
      case BulkOperationType.delete:
        return l10n.bulkProgress_title_delete;
      case BulkOperationType.export:
        return l10n.bulkProgress_title_export;
      case BulkOperationType.metadataEdit:
        return l10n.bulkProgress_title_metadataEdit;
      case BulkOperationType.addToCollection:
        return l10n.bulkProgress_title_addToCollection;
      case BulkOperationType.removeFromCollection:
        return l10n.bulkProgress_title_removeFromCollection;
      case BulkOperationType.toggleFavorite:
        return l10n.bulkProgress_title_toggleFavorite;
      case null:
        return l10n.bulkProgress_title_default;
    }
  }

  /// Get operation icon
  IconData _getOperationIcon(BulkOperationType? operation) {
    switch (operation) {
      case BulkOperationType.delete:
        return Icons.delete_outline;
      case BulkOperationType.export:
        return Icons.download_outlined;
      case BulkOperationType.metadataEdit:
        return Icons.edit_outlined;
      case BulkOperationType.addToCollection:
        return Icons.playlist_add_check;
      case BulkOperationType.removeFromCollection:
        return Icons.playlist_remove;
      case BulkOperationType.toggleFavorite:
        return Icons.favorite_border;
      case null:
        return Icons.settings_outlined;
    }
  }

  /// Get completion message
  String _getCompletionMessage(
    BulkOperationState state,
    AppLocalizations l10n,
  ) {
    if (state.lastResult != null) {
      final result = state.lastResult!;
      if (result.failed > 0) {
        return l10n.bulkProgress_completedWithErrors(
          result.success,
          result.failed,
        );
      } else {
        return l10n.bulkProgress_completed(result.success);
      }
    }
    return l10n.bulkProgress_completed(0);
  }

  /// Handle cancel operation
  Future<void> _handleCancel(BuildContext context) async {
    if (_cancelling) return;
    if (ref.read(bulkOperationNotifierProvider).currentOperation ==
        BulkOperationType.metadataEdit) {
      setState(() => _cancelling = true);
      await ref
          .read(bulkOperationNotifierProvider.notifier)
          .cancelMetadataEdit();
      if (!context.mounted) return;
    }
    Navigator.of(context).pop(false);
  }
}
