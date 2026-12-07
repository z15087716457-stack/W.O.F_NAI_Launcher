import 'dart:math' as math;

import '../../data/models/user/user_subscription.dart';
import '../ui/kit/ui_battery.dart';

/// 订阅响应里的 Opus 用量 → 界面电池。
UiBattery uiBatteryFromUsage(OpusUsage usage) => UiBattery(
  regular: usage.regularPercent,
  reserve: usage.reservePercent,
  exhausted: usage.isNegative,
  secondsPerPercent: math.max(0, usage.timeUntilNextPercent),
  debt: usage.isNegative && usage.percent.isFinite ? usage.percent.abs() : 0,
);

/// 服务端只给 Opus 账号下发用量；没有用量就没有电池。
UiBattery? uiBatteryOf(UserSubscription? subscription) {
  final usage = subscription?.usage;
  return usage == null ? null : uiBatteryFromUsage(usage);
}

/// 订阅赠送 Anlas 的下次重置日：订阅到期 / 续期时间。
DateTime? subscriptionRenewsAt(UserSubscription? subscription) {
  final expires = subscription?.expiresAt;
  return expires == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(expires * 1000);
}
