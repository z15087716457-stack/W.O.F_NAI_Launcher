import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/desktop_app_shutdown_service.dart';

/// 一次订阅刷新时读到的 V5 电池（Opus 免费额度）状态。
class OpusBatterySample {
  const OpusBatterySample({
    required this.at,
    required this.regular,
    required this.reserve,
    this.exhausted = false,
    this.secondsPerPercent = 0,
  });

  final DateTime at;

  /// 常规余量（%），耗尽时记 0。
  final double regular;

  /// 已激活备用余量（%）。
  final double reserve;
  final bool exhausted;
  final int secondsPerPercent;

  bool sameLevel(OpusBatterySample other) =>
      (regular - other.regular).abs() < .05 &&
      (reserve - other.reserve).abs() < .05 &&
      exhausted == other.exhausted;

  List<Object> toJson() => [
    at.millisecondsSinceEpoch,
    _round(regular),
    _round(reserve),
    exhausted ? 1 : 0,
    secondsPerPercent,
  ];

  static double _round(double v) => (v * 100).round() / 100;

  static OpusBatterySample? fromJson(Object? raw) {
    if (raw is! List || raw.length < 5) return null;
    final [at, regular, reserve, exhausted, seconds, ...] = raw;
    if (at is! int || regular is! num || reserve is! num) return null;
    if (exhausted is! int || seconds is! int) return null;
    if (!regular.isFinite || !reserve.isFinite) return null;
    return OpusBatterySample(
      at: DateTime.fromMillisecondsSinceEpoch(at),
      regular: math.max(0, regular.toDouble()),
      reserve: math.max(0, reserve.toDouble()),
      exhausted: exhausted == 1,
      secondsPerPercent: math.max(0, seconds),
    );
  }
}

/// 一段时间里的电池进出（估算）。
class OpusBatteryUsage {
  const OpusBatteryUsage({this.used = 0, this.recharged = 0});

  /// 消耗的百分比（常规 + 备用）。
  final double used;

  /// 常规回充的百分比。
  final double recharged;
}

/// 按相邻两次采样估算 [from, to) 内的消耗与回充。
///
/// 两次采样之间常规按 `secondsPerPercent` 匀速回充（到 100% 封顶），
/// 所以消耗 = 应回充量 − 实际变化；备用不回充，下降多少就用了多少。
OpusBatteryUsage opusBatteryUsage(
  List<OpusBatterySample> samples,
  DateTime from,
  DateTime to,
) {
  var used = 0.0, recharged = 0.0;
  for (var i = 1; i < samples.length; i++) {
    final a = samples[i - 1], b = samples[i];
    // Never attribute intervals that straddle the window boundary into [from, to).
    if (a.at.isBefore(from) || b.at.isAfter(to)) continue;
    final seconds = b.at.difference(a.at).inSeconds;
    if (seconds <= 0) continue;
    final capacity = math.max(0.0, 100 - a.regular);
    final expected = a.secondsPerPercent > 0
        ? math.min(seconds / a.secondsPerPercent, capacity)
        : 0.0;
    final delta = b.regular - a.regular;
    final usedRegular = math.max(0.0, expected - delta);
    used += usedRegular + math.max(0.0, a.reserve - b.reserve);
    recharged += math.max(0.0, delta + usedRegular);
  }
  return OpusBatteryUsage(used: used, recharged: recharged);
}

final opusBatteryHistoryProvider =
    AsyncNotifierProvider<
      OpusBatteryHistoryStore,
      Map<String, List<OpusBatterySample>>
    >(OpusBatteryHistoryStore.new);

/// 本机电池采样，按账号分开存（`SharedPreferences`），最多保留 [keepDays] 天。
///
/// 每次订阅刷新记一笔；余量没变时 [idleGap] 内不重复记，避免两分钟一次的轮询把记录撑满。
class OpusBatteryHistoryStore
    extends AsyncNotifier<Map<String, List<OpusBatterySample>>> {
  static const storageKey = 'opus_battery_history_v1';
  static const keepDays = 35;
  static const maxSamples = 6000;
  static const idleGap = Duration(minutes: 30);
  static const minGap = Duration(seconds: 50);

  late SharedPreferences _preferences;
  Future<void> _pending = Future.value();
  bool _disposed = false;

  @override
  Future<Map<String, List<OpusBatterySample>>> build() async {
    _disposed = false;
    final unregister = DesktopAppShutdownService.registerCleanup(
      () => _pending.catchError((Object _) {}),
      name: 'Opus battery history',
    );
    ref.onDispose(() {
      _disposed = true;
      unregister();
    });
    _preferences = await SharedPreferences.getInstance();
    try {
      return decode(_preferences.getString(storageKey));
    } catch (_) {
      return const {};
    }
  }

  static Map<String, List<OpusBatterySample>> decode(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    final data = jsonDecode(raw);
    if (data is! Map || data['version'] != 1 || data['accounts'] is! Map) {
      return const {};
    }
    return {
      for (final entry in (data['accounts'] as Map).entries)
        if (entry.key is String && entry.value is List)
          entry.key as String: List.unmodifiable(
            (entry.value as List)
                .map(OpusBatterySample.fromJson)
                .whereType<OpusBatterySample>(),
          ),
    };
  }

  static String encode(Map<String, List<OpusBatterySample>> accounts) =>
      jsonEncode({
        'version': 1,
        'accounts': {
          for (final entry in accounts.entries)
            entry.key: [for (final s in entry.value) s.toJson()],
        },
      });

  Future<void> record(String accountId, OpusBatterySample sample) {
    final next = _pending.catchError((Object _) {}).then((_) async {
      final current = state.valueOrNull ?? await future;
      if (_disposed) return;
      final list = [...?current[accountId]];
      final last = list.isEmpty ? null : list.last;
      if (last != null) {
        final gap = sample.at.difference(last.at);
        if (gap.isNegative) return;
        if (sample.sameLevel(last) && gap < idleGap) return;
        // Measure minGap against the previous anchor sample so continuous
        // fast sessions (e.g. every 30s) never collapse to a single sample.
        if (list.length >= 2 &&
            sample.at.difference(list[list.length - 2].at) < minGap &&
            last.exhausted == sample.exhausted) {
          list.removeLast();
        }
      }
      list.add(sample);
      final cutoff = sample.at.subtract(const Duration(days: keepDays));
      list.removeWhere((s) => s.at.isBefore(cutoff));
      if (list.length > maxSamples) {
        list.removeRange(0, list.length - maxSamples);
      }
      final updated = <String, List<OpusBatterySample>>{
        ...current,
        accountId: List.unmodifiable(list),
      };
      await _preferences.setString(storageKey, encode(updated));
      if (!_disposed) state = AsyncData(Map.unmodifiable(updated));
    });
    _pending = next;
    return next;
  }
}
