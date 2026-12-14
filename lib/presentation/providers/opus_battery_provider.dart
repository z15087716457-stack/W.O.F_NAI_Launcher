import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/user/user_subscription.dart';
import '../../data/services/opus_battery_history.dart';
import '../../data/providers/auth_provider.dart';
import 'share_image_settings_provider.dart';
import 'subscription_provider.dart';

/// 最近一次收到订阅响应的时间（额度卡“x 秒前更新”）。
final subscriptionUpdatedAtProvider = StateProvider<DateTime?>((ref) => null);

/// 低电量提醒：正在显示时为触发的阈值（%），没有提醒为 null。
final opusLowBatteryNoticeProvider = StateProvider<int?>((ref) => null);

/// 本次会话里已确认“电池耗尽后按 Anlas 生成”的账号。
final opusExhaustedConfirmedProvider = StateProvider<Set<String>>(
  (ref) => const {},
);

/// 跟着订阅刷新：记更新时间、记本机电池采样、常规电池跌破阈值时提醒一次。
///
/// 只读既有订阅响应，不额外请求；写其他 provider 一律放进微任务，避免在构建期间改状态。
final opusBatteryWatcherProvider = Provider<void>((ref) {
  String? lastAccount;
  double? lastRegular;
  ref.listen<SubscriptionState>(subscriptionNotifierProvider, (previous, next) {
    final subscription = next.subscription;
    if (subscription == null || identical(previous, next)) return;
    final now = DateTime.now();
    final account = ref.read(authNotifierProvider).accountId;
    final usage = subscription.usage;
    if (account != lastAccount) {
      lastAccount = account;
      lastRegular = null;
    }
    final previousRegular = lastRegular;
    lastRegular = usage?.regularPercent;
    scheduleMicrotask(() {
      // 采样和提醒只是附加信息，存储不可用或容器已释放时不影响订阅刷新本身。
      try {
        ref.read(subscriptionUpdatedAtProvider.notifier).state = now;
        if (usage == null || account == null) return;
        unawaited(
          ref
              .read(opusBatteryHistoryProvider.notifier)
              .record(account, opusBatterySample(usage, now))
              .catchError((Object _) {}),
        );
        final settings = ref.read(shareImageSettingsProvider);
        final threshold = settings.lowOpusBatteryThreshold;
        if (settings.warnLowOpusBattery &&
            previousRegular != null &&
            previousRegular >= threshold &&
            usage.regularPercent < threshold &&
            !usage.isNegative) {
          ref.read(opusLowBatteryNoticeProvider.notifier).state = threshold;
        }
      } catch (_) {}
    });
  }, fireImmediately: true);
});

OpusBatterySample opusBatterySample(OpusUsage usage, DateTime at) =>
    OpusBatterySample(
      at: at,
      regular: usage.regularPercent,
      reserve: usage.reservePercent,
      exhausted: usage.isNegative,
      secondsPerPercent: usage.timeUntilNextPercent,
    );
