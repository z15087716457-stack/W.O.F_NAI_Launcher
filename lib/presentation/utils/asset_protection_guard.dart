import 'dart:io';
import 'dart:async';

import 'package:nai_launcher/presentation/widgets/common/studio_material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/network/nai_api_endpoint_service.dart';
import '../../core/constants/model_spec.dart';
import '../../data/providers/auth_provider.dart';
import '../providers/cost_estimate_provider.dart';
import '../providers/opus_battery_provider.dart';
import '../providers/share_image_settings_provider.dart';
import '../providers/subscription_provider.dart';
import '../widgets/common/app_toast.dart';
import '../widgets/common/themed_confirm_dialog.dart';
import '../widgets/common/anlas_cost_dialog.dart';
import '../../core/services/anlas_calculator.dart';
import '../../core/utils/localization_extension.dart';
import '../../data/services/anlas_usage_metrics.dart';

class AssetProtectionGuard {
  const AssetProtectionGuard._();

  static ShareImageSettings settings(WidgetRef ref) =>
      ref.read(shareImageSettingsProvider);

  static bool shouldPreventOverwrite(WidgetRef ref) =>
      ref.read(shareImageSettingsProvider).effectivePreventOverwrite;

  static Future<bool> confirmExternalImageSend({
    required BuildContext context,
    required WidgetRef ref,
    required String targetName,
    int imageCount = 1,
  }) {
    if (!ref.read(shareImageSettingsProvider).effectiveWarnExternalImageSend) {
      return Future.value(true);
    }
    final l10n = context.l10n;
    return ThemedConfirmDialog.show(
      context: context,
      title: l10n.settings_confirmExternalSendTitle,
      content: l10n.settings_confirmExternalSendContent(imageCount, targetName),
      confirmText: l10n.settings_confirmExternalSend,
      cancelText: l10n.common_cancel,
      type: ThemedConfirmDialogType.warning,
      icon: Icons.cloud_upload_outlined,
    );
  }

  /// [model] 是这次生成请求用的模型；V5（受 Opus 电池限制）且电池已耗尽时，
  /// 按设置先确认一次“改按 Anlas 计费”。放大、增强等非生成请求不传。
  static Future<bool> confirmHighAnlasCost({
    required BuildContext context,
    required WidgetRef ref,
    int? cost,
    String? model,
  }) async {
    final int estimatedCost = cost ?? ref.read(estimatedCostProvider);
    if (estimatedCost == AnlasCalculator.invalidCost) {
      AppToast.warning(context, context.l10n.generation_requestCostInvalid);
      return false;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final isThirdParty = ref
        .read(naiApiEndpointServiceProvider)
        .current
        .isThirdParty;
    if (!isThirdParty && estimatedCost > 0) {
      final cached = ref.read(subscriptionNotifierProvider).balance;
      if (cached == null || cached < estimatedCost) {
        await ref.read(subscriptionNotifierProvider.notifier).refreshBalance();
        if (!context.mounted) return false;
        final balance = ref.read(subscriptionNotifierProvider).balance;
        if (balance == null || balance < estimatedCost) {
          AppToast.warning(
            context,
            balance == null
                ? context.l10n.creatorCheckBilling
                : context.l10n.api_error_402_hint,
          );
          return false;
        }
      }
    }
    final settings = ref.read(shareImageSettingsProvider);
    if (!isThirdParty &&
        model != null &&
        estimatedCost > 0 &&
        settings.confirmOpusExhausted &&
        ModelSpecs.of(model).opusUsageLimit &&
        container.exists(subscriptionNotifierProvider)) {
      final subscription = ref.read(subscriptionNotifierProvider).subscription;
      final account = ref.read(authNotifierProvider).accountId ?? '';
      if (subscription != null &&
          subscription.isOpusUsageExhausted &&
          !ref.read(opusExhaustedConfirmedProvider).contains(account)) {
        unawaited(
          ref
              .read(anlasUsageMetricsProvider.notifier)
              .record(exhausted: true)
              .catchError((Object _) {}),
        );
        final l10n = context.l10n;
        final confirmed = await ThemedConfirmDialog.show(
          context: context,
          title: l10n.battery_exhaustTitle,
          content: l10n.battery_exhaustBody(estimatedCost),
          confirmText: l10n.battery_exhaustConfirm,
          cancelText: l10n.common_cancel,
          type: ThemedConfirmDialogType.warning,
          icon: Icons.battery_alert_outlined,
        );
        if (!confirmed || !context.mounted) return false;
        final confirmedAccounts = ref.read(
          opusExhaustedConfirmedProvider.notifier,
        );
        confirmedAccounts.state = {...confirmedAccounts.state, account};
      }
    }
    if (!settings.effectiveWarnHighAnlasCost) {
      return true;
    }

    if (estimatedCost < settings.highAnlasCostThreshold) {
      return true;
    }

    unawaited(
      ref
          .read(anlasUsageMetricsProvider.notifier)
          .record(warning: true)
          .catchError((Object _) {}),
    );
    return AnlasCostDialog.show(
      context,
      cost: estimatedCost,
      threshold: settings.highAnlasCostThreshold,
      officialEstimate: isThirdParty,
    );
  }

  static Future<String> resolveNonOverwritingPath(String requestedPath) async {
    final file = File(requestedPath);
    if (!await file.exists()) {
      return requestedPath;
    }

    final directory = p.dirname(requestedPath);
    final extension = p.extension(requestedPath);
    final baseName = p.basenameWithoutExtension(requestedPath);

    var index = 1;
    while (true) {
      final candidate = p.join(directory, '$baseName ($index)$extension');
      if (!await File(candidate).exists()) {
        return candidate;
      }
      index += 1;
    }
  }
}
