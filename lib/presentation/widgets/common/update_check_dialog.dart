import 'package:nai_launcher/presentation/themes/studio_typography.dart';
import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';

import '../../../core/utils/byte_format.dart';
import '../../../core/constants/app_version.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../core/utils/release_notes.dart';
import '../../../data/models/version/version_info.dart';
import '../../providers/update_provider.dart';
import '../../providers/image_generation_provider.dart';
import '../../providers/style_explore/explore_run_runner.dart';
import '../../providers/nav_activity_provider.dart';
import '../../providers/nai_agent/nai_agent_workspace_provider.dart';
import '../../ui/kit/ui_colors.dart';
import '../../ui/kit/ui_studio_dialog.dart';
import '../../ui/kit/ui_text.dart';
import 'app_toast.dart';

/// 安装前等待生成、探索、放大／批量任务及所有已创建的 Agent 会话。
/// 关闭的 Agent 不因打开更新详情而初始化。
final updateTaskBusyProvider = Provider.autoDispose<bool>((ref) {
  final generation = ref.watch(
    imageGenerationNotifierProvider.select((s) => s.isGenerating),
  );
  final explore = ref.watch(
    exploreRunRunnerProvider.select((s) => s.isRunning),
  );
  final background = ref.watch(
    navActivityProvider.select((s) => s.tasks.any((task) => !task.finished)),
  );
  final agent =
      ref.exists(naiAgentControllerProvider) &&
      ref.watch(
        naiAgentControllerProvider.select(
          (c) => c.heldRuntimes.any(
            (r) =>
                r.running ||
                r.starting ||
                r.waitingForSlot ||
                r.compacting ||
                r.pendingSends > 0,
          ),
        ),
      );
  return generation || explore || background || agent;
});

/// Release notes and update actions share one dialog throughout the download.
class UpdateCheckDialog extends ConsumerWidget {
  const UpdateCheckDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updateStateProvider);

    final canClose = state.status != UpdateStatus.installing;
    final ready = state.hasDownloadedUpdate;
    final busy = ready && ref.watch(updateTaskBusyProvider);
    final isError = state.status == UpdateStatus.error;
    final headerIcon = switch (state.status) {
      UpdateStatus.available => Icons.download_rounded,
      UpdateStatus.downloading => Icons.downloading_rounded,
      UpdateStatus.downloaded => Icons.check_circle_outline_rounded,
      UpdateStatus.installing => Icons.system_update_alt_rounded,
      UpdateStatus.upToDate => Icons.verified_outlined,
      UpdateStatus.error => Icons.error_outline_rounded,
      _ => Icons.update_rounded,
    };

    return PopScope(
      canPop: canClose,
      child: StudioDialogFrame(
        width: 520,
        title: _getTitle(context, state),
        subtitle: state.versionInfo?.publishedAt != null
            ? state.versionInfo!.publishedAt!.split('T').first
            : null,
        icon: headerIcon,
        danger: isError,
        showCloseButton: canClose,
        closeTooltip: context.l10n.common_close,
        onClose: canClose ? () => Navigator.of(context).pop() : null,
        body: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (state.versionInfo != null &&
                  state.status != UpdateStatus.available) ...[
                _buildUpdateAvailableContent(context, state.versionInfo!),
                const SizedBox(height: 14),
              ],
              _buildContent(context, ref, state),
              if (busy)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    context.l10n.updateWaitForTask,
                    style: UiText.sans(12, color: context.ui.muted),
                  ),
                ),
            ],
          ),
        ),
        actions: _buildActions(context, ref, state),
      ),
    );
  }

  /// 获取弹窗标题
  String _getTitle(BuildContext context, UpdateState state) {
    return switch (state.status) {
      UpdateStatus.checking => context.l10n.updateChecking,
      UpdateStatus.available => context.l10n.updateAvailable,
      UpdateStatus.downloading => context.l10n.updateDownloading,
      UpdateStatus.downloaded => context.l10n.updateDownloaded,
      UpdateStatus.installing => context.l10n.updateInstalling,
      UpdateStatus.upToDate => context.l10n.updateUpToDate,
      UpdateStatus.error =>
        state.downloadedUpdate != null
            ? context.l10n.updateInstallFailed
            : state.versionInfo != null
            ? context.l10n.updateDownloadFailed
            : context.l10n.updateError,
      UpdateStatus.idle => context.l10n.set_abUnchecked,
      UpdateStatus.skipped => context.l10n.set_abSkipped,
    };
  }

  /// 构建弹窗内容
  Widget _buildContent(BuildContext context, WidgetRef ref, UpdateState state) {
    return switch (state.status) {
      UpdateStatus.checking => _buildLoadingContent(context),
      UpdateStatus.available => _buildUpdateAvailableContent(
        context,
        state.versionInfo!,
      ),
      UpdateStatus.downloading => _buildDownloadContent(context, state),
      UpdateStatus.downloaded => _buildDownloadedContent(context, state),
      UpdateStatus.installing => _buildInstallingContent(context),
      UpdateStatus.upToDate => _buildUpToDateContent(context),
      UpdateStatus.error => _buildErrorContent(context, state.errorMessage),
      UpdateStatus.idle || UpdateStatus.skipped => SizedBox(
        height: 120,
        child: Center(child: Text(_getTitle(context, state))),
      ),
    };
  }

  /// 构建加载状态内容
  Widget _buildLoadingContent(BuildContext context) {
    return const SizedBox(
      height: 120,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [CircularProgressIndicator(), SizedBox(height: 16)],
        ),
      ),
    );
  }

  /// 构建有可用更新内容
  Widget _buildUpdateAvailableContent(
    BuildContext context,
    VersionInfo versionInfo,
  ) {
    final c = context.ui;
    final currentDisp = AppVersion.formatDisplayVersion(
      versionInfo.currentVersion ?? '',
    );
    final latestDisp = AppVersion.formatDisplayVersion(versionInfo.version);
    final currentTag =
        currentDisp.endsWith(' Preview') ? currentDisp : 'v$currentDisp';
    final latestTag =
        latestDisp.endsWith(' Preview') ? latestDisp : 'v$latestDisp';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // 版本对照条（Geist 风格）
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: c.dark ? const Color(0xFF121212) : c.raised,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: c.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.currentVersion,
                      style: UiText.sans(11, color: c.faint),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      currentTag,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.mono(12.5, color: c.muted),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 15,
                  color: c.faint,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.latestVersion,
                      style: UiText.sans(11, color: c.faint),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      latestTag,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.mono(
                        12.5,
                        weight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        // 更新日志
        if (updateNotesMarkdown(versionInfo.releaseNotes).isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            context.l10n.releaseNotes,
            style: UiText.sans(12, weight: FontWeight.w600, color: c.ink),
          ),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 240),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.dark ? const Color(0xFF121212) : c.raised,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: c.border),
            ),
            child: SingleChildScrollView(
              child: _buildReleaseNotes(context, versionInfo),
            ),
          ),
        ],
      ],
    );
  }

  /// 构建下载进度内容
  Widget _buildDownloadContent(BuildContext context, UpdateState state) {
    final progress = state.downloadProgress.clamp(0.0, 1.0);
    final percent = (progress * 100).round();
    final theme = Theme.of(context);

    return SizedBox(
      height: 140,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            LinearProgressIndicator(value: progress == 0 ? null : progress),
            const SizedBox(height: 16),
            Text(context.l10n.updateDownloadingProgress(percent)),
            if (state.totalBytes > 0) ...[
              const SizedBox(height: 6),
              Text(
                context.l10n.updateDownloadSizeSpeed(
                  formatBytes(state.downloadedBytes),
                  formatBytes(state.totalBytes),
                  formatBytesPerSecond(state.downloadSpeedBytesPerSecond),
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 构建下载完成、等待安装确认的内容
  Widget _buildDownloadedContent(BuildContext context, UpdateState state) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.check_circle_outline,
            size: 48,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 14),
          Text(
            state.downloadedUpdate?.asset.requiresManualReplace == true
                ? context.l10n.updateMacReplaceHint
                : context.l10n.updateDownloadedHint(
                    state.versionInfo?.version ?? '',
                  ),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  /// 构建安装器启动内容
  Widget _buildInstallingContent(BuildContext context) {
    return SizedBox(
      height: 120,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(context.l10n.updateInstallingHint),
          ],
        ),
      ),
    );
  }

  /// 构建发布说明内容
  ///
  /// 只渲染更新内容章节，保留其中的 GitHub Flavored Markdown 格式。
  Widget _buildReleaseNotes(BuildContext context, VersionInfo versionInfo) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final versionTag = versionInfo.version.startsWith('v')
        ? versionInfo.version
        : 'v${versionInfo.version}';
    final rawContentBase = Uri.parse(
      'https://raw.githubusercontent.com/z15087716457-stack/'
      'W.O.F_NAI_Launcher/$versionTag/',
    );

    return MarkdownBody(
      data: updateNotesMarkdown(versionInfo.releaseNotes),
      selectable: true,
      extensionSet: md.ExtensionSet.gitHubWeb,
      imageDirectory: rawContentBase.toString(),
      styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
        p: theme.textTheme.bodyMedium?.copyWith(height: 1.55),
        a: theme.textTheme.bodyMedium?.copyWith(
          color: colorScheme.primary,
          decoration: TextDecoration.underline,
          decorationColor: colorScheme.primary.withValues(alpha: 0.55),
        ),
        h1: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          height: 1.35,
        ),
        h2: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
          height: 1.4,
        ),
        h3: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
          height: 1.4,
        ),
        h1Padding: const EdgeInsets.only(top: 10, bottom: 6),
        h2Padding: const EdgeInsets.only(top: 9, bottom: 5),
        h3Padding: const EdgeInsets.only(top: 7, bottom: 4),
        blockSpacing: 10,
        listIndent: 22,
        code: theme.textTheme.bodySmall?.copyWith(
          fontFamily: StudioTypography.mono,
          fontFamilyFallback: StudioTypography.fallback,
          color: colorScheme.onSurface,
          backgroundColor: colorScheme.surfaceContainerHighest,
        ),
        codeblockPadding: const EdgeInsets.all(12),
        codeblockDecoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: colorScheme.outlineVariant),
        ),
        blockquotePadding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
        blockquoteDecoration: BoxDecoration(
          color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(6),
          border: Border(
            left: BorderSide(color: colorScheme.primary, width: 3),
          ),
        ),
        tableHead: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
        tableBody: theme.textTheme.bodyMedium,
        tableBorder: TableBorder.all(color: colorScheme.outlineVariant),
        tableCellsPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 7,
        ),
        tableScrollbarThumbVisibility: true,
        horizontalRuleDecoration: BoxDecoration(
          border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
        ),
      ),
      onTapLink: (text, href, title) async {
        if (href == null || href.isEmpty || href.startsWith('#')) return;
        final uri = _resolveReleaseUri(href, versionTag);
        if (uri != null && await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } else if (context.mounted) {
          AppToast.error(context, context.l10n.cannotOpenUrl);
        }
      },
    );
  }

  Uri? _resolveReleaseUri(String href, String versionTag) {
    final uri = Uri.tryParse(href);
    if (uri == null) return null;
    if (uri.hasScheme) {
      return const {'http', 'https', 'mailto'}.contains(uri.scheme)
          ? uri
          : null;
    }
    return Uri.parse(
      'https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/blob/'
      '$versionTag/',
    ).resolveUri(uri);
  }

  /// 构建已是最新内容
  Widget _buildUpToDateContent(BuildContext context) {
    final theme = Theme.of(context);

    return SizedBox(
      height: 120,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.check_circle_outline,
              size: 48,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              context.l10n.updateUpToDate,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 构建错误内容
  Widget _buildErrorContent(BuildContext context, String? errorMessage) {
    final theme = Theme.of(context);

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 120),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 48, color: theme.colorScheme.error),
            const SizedBox(height: 16),
            Text(
              errorMessage ?? context.l10n.updateError,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.error,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  /// 构建按钮操作
  List<Widget> _buildActions(
    BuildContext context,
    WidgetRef ref,
    UpdateState state,
  ) {
    return switch (state.status) {
      UpdateStatus.checking => [
        StudioDialogBtn(
          label: context.l10n.common_cancel,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
      UpdateStatus.available => [
        StudioDialogBtn(
          label: context.l10n.updateLater,
          onPressed: () => Navigator.of(context).pop(),
        ),
        StudioDialogBtn(
          tone: StudioDialogBtnTone.primary,
          label: state.versionInfo?.supportsInAppInstall == true
              ? context.l10n.updateDownload
              : context.l10n.goToDownload,
          onPressed: () async {
            final versionInfo = state.versionInfo;
            if (versionInfo?.supportsInAppInstall == true) {
              await ref.read(updateStateProvider.notifier).downloadUpdate();
              return;
            }
            await _openDownloadUrl(context, versionInfo);
            if (context.mounted) {
              Navigator.of(context).pop();
            }
          },
        ),
      ],
      UpdateStatus.downloading => [
        StudioDialogBtn(
          label: context.l10n.common_cancel,
          onPressed: () {
            ref.read(updateStateProvider.notifier).cancelDownload();
            AppToast.info(context, context.l10n.updateDownloadCancelled);
          },
        ),
        StudioDialogBtn(
          tone: StudioDialogBtnTone.primary,
          label: context.l10n.updateDownloadInBackground,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
      UpdateStatus.downloaded => [
        StudioDialogBtn(
          label: context.l10n.updateInstallLater,
          onPressed: () => Navigator.of(context).pop(),
        ),
        StudioDialogBtn(
          tone: StudioDialogBtnTone.primary,
          label: state.downloadedUpdate?.asset.requiresManualReplace == true
              ? context.l10n.updateMacReveal
              : context.l10n.updateInstallAndRestart,
          onPressed: ref.watch(updateTaskBusyProvider)
              ? null
              : () => _install(ref),
        ),
      ],
      UpdateStatus.installing => const [],
      UpdateStatus.upToDate => [
        StudioDialogBtn(
          tone: StudioDialogBtnTone.primary,
          label: context.l10n.common_ok,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
      UpdateStatus.error => [
        StudioDialogBtn(
          label: context.l10n.common_close,
          onPressed: () => Navigator.of(context).pop(),
        ),
        StudioDialogBtn(
          tone: StudioDialogBtnTone.ghost,
          label: context.l10n.gen_copyDetail,
          onPressed: () async {
            await Clipboard.setData(
              ClipboardData(
                text:
                    state.errorDetails ??
                    state.errorMessage ??
                    context.l10n.updateError,
              ),
            );
            if (context.mounted) {
              AppToast.success(context, context.l10n.common_copied);
            }
          },
        ),
        if (state.versionInfo != null)
          StudioDialogBtn(
            label: context.l10n.goToDownload,
            onPressed: () => _openDownloadUrl(context, state.versionInfo),
          ),
        StudioDialogBtn(
          tone: StudioDialogBtnTone.primary,
          label: context.l10n.common_retry,
          onPressed:
              state.hasDownloadedUpdate && ref.watch(updateTaskBusyProvider)
              ? null
              : () {
                  final notifier = ref.read(updateStateProvider.notifier);
                  if (state.downloadedUpdate != null) {
                    _install(ref);
                  } else if (state.versionInfo != null &&
                      state.versionInfo!.supportsInAppInstall) {
                    notifier.downloadUpdate();
                  } else {
                    notifier.checkForUpdates(manual: true);
                  }
                },
        ),
      ],
      UpdateStatus.idle || UpdateStatus.skipped => [
        StudioDialogBtn(
          label: context.l10n.common_cancel,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    };
  }

  Future<void> _install(WidgetRef ref) async {
    // Recheck at the click boundary; a task may have started since the render.
    if (ref.read(updateTaskBusyProvider)) return;
    await ref.read(updateStateProvider.notifier).installDownloadedUpdate();
  }

  Future<void> _openDownloadUrl(
    BuildContext context,
    VersionInfo? versionInfo,
  ) async {
    final url = versionInfo?.htmlUrl ?? versionInfo?.downloadUrl;
    if (url == null) return;

    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (context.mounted) {
      AppToast.error(context, context.l10n.cannotOpenUrl);
    }
  }

  /// 显示更新检查弹窗
  static Future<void> show(BuildContext context) {
    return showStudioDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const UpdateCheckDialog(),
    );
  }
}
