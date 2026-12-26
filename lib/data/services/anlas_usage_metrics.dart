import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/services/desktop_app_shutdown_service.dart';
import '../providers/auth_provider.dart';

/// Detail telemetry starts with this schema. Old daily totals cannot be
/// reconstructed into hours or individual balance deductions.
class AnlasUsageMetrics {
  const AnlasUsageMetrics({
    this.day = '',
    this.hourly = const [],
    this.warnings = 0,
    this.maxDeduction = 0,
    this.exhaustedConfirms = 0,
    this.billedCount = 0,
    this.estimatedDrops = 0,
    this.maxEstimatedDrop = 0,
    this.mergedDrops = 0,
  });
  final String day;
  final List<int> hourly;
  final int warnings, maxDeduction;

  /// V5 电池耗尽后转扣 Anlas 的确认弹窗次数（旧数据没有这一项，按 0 读）。
  final int exhaustedConfirms;

  /// 今日已确认的单次按 Anlas 计费事件数（旧数据没有这一项，按 0 读）。
  final int billedCount;

  /// 今日经余额差值推断的扣费观测次数（可能包含合并的多次扣费）。
  final int estimatedDrops;

  /// 今日余额差值观测中的最大单次降幅（不代表单一请求价格）。
  final int maxEstimatedDrop;

  /// 今日明确合并了多次刷新的余额差值观测次数。
  final int mergedDrops;

  static String dateKey(DateTime time) =>
      '${time.year}-${time.month.toString().padLeft(2, '0')}-${time.day.toString().padLeft(2, '0')}';
  AnlasUsageMetrics at(DateTime time) =>
      dateKey(time) == day ? this : AnlasUsageMetrics(day: dateKey(time));
  AnlasUsageMetrics record(
    DateTime time, {
    int cost = 0,
    bool warning = false,
    bool exhausted = false,
    int? billed,
    bool estimated = false,
    bool merged = false,
  }) {
    final current = at(time);
    final hours = List<int>.from(
      current.hourly.isEmpty ? List.filled(24, 0) : current.hourly,
    );
    hours[time.hour] += cost;
    final billedDelta = estimated
        ? (billed ?? 0)
        : (billed ?? (cost > 0 ? 1 : 0));
    final isEstimatedDrop = estimated && cost > 0;
    return AnlasUsageMetrics(
      day: current.day,
      hourly: hours,
      warnings: current.warnings + (warning ? 1 : 0),
      maxDeduction: !estimated && cost > current.maxDeduction
          ? cost
          : current.maxDeduction,
      exhaustedConfirms: current.exhaustedConfirms + (exhausted ? 1 : 0),
      billedCount: current.billedCount + (billedDelta > 0 ? billedDelta : 0),
      estimatedDrops: current.estimatedDrops + (isEstimatedDrop ? 1 : 0),
      maxEstimatedDrop: isEstimatedDrop && cost > current.maxEstimatedDrop
          ? cost
          : current.maxEstimatedDrop,
      mergedDrops: current.mergedDrops + (isEstimatedDrop && merged ? 1 : 0),
    );
  }

  Map<String, Object> toJson() => {
    'version': 1,
    'day': day,
    'hourly': hourly,
    'warnings': warnings,
    'maxDeduction': maxDeduction,
    'exhausted': exhaustedConfirms,
    'billed': billedCount,
    'estimatedDrops': estimatedDrops,
    'maxEstimatedDrop': maxEstimatedDrop,
    'mergedDrops': mergedDrops,
  };
  static AnlasUsageMetrics decode(String raw) {
    final data = jsonDecode(raw);
    if (data is! Map ||
        data['version'] != 1 ||
        data['day'] is! String ||
        data['hourly'] is! List ||
        (data['hourly'] as List).length != 24 ||
        (data['hourly'] as List).any((x) => x is! int || x < 0) ||
        data['warnings'] is! int ||
        data['warnings'] < 0 ||
        data['maxDeduction'] is! int ||
        data['maxDeduction'] < 0 ||
        (data['exhausted'] != null &&
            (data['exhausted'] is! int || data['exhausted'] < 0)) ||
        (data['billed'] != null &&
            (data['billed'] is! int || data['billed'] < 0)) ||
        (data['estimatedDrops'] != null &&
            (data['estimatedDrops'] is! int || data['estimatedDrops'] < 0)) ||
        (data['maxEstimatedDrop'] != null &&
            (data['maxEstimatedDrop'] is! int ||
                data['maxEstimatedDrop'] < 0)) ||
        (data['mergedDrops'] != null &&
            (data['mergedDrops'] is! int || data['mergedDrops'] < 0))) {
      throw const FormatException('Invalid usage metrics');
    }
    return AnlasUsageMetrics(
      day: data['day'],
      hourly: (data['hourly'] as List).cast<int>(),
      warnings: data['warnings'],
      maxDeduction: data['maxDeduction'],
      exhaustedConfirms: data['exhausted'] ?? 0,
      billedCount: data['billed'] ?? 0,
      estimatedDrops: data['estimatedDrops'] ?? 0,
      maxEstimatedDrop: data['maxEstimatedDrop'] ?? 0,
      mergedDrops: data['mergedDrops'] ?? 0,
    );
  }
}

final anlasUsageMetricsProvider =
    AsyncNotifierProvider<AnlasUsageMetricsStore, AnlasUsageMetrics>(
      AnlasUsageMetricsStore.new,
    );

class AnlasUsageMetricsStore extends AsyncNotifier<AnlasUsageMetrics> {
  static const storageKey = 'anlas_usage_metrics_v1';
  static const accountsStorageKey = 'anlas_usage_metrics_by_account_v1';
  late SharedPreferences _preferences;
  Future<void> _pending = Future.value();
  bool _disposed = false;
  String? _activeAccountId;
  AnlasUsageMetrics _legacy = const AnlasUsageMetrics();
  final Map<String, AnlasUsageMetrics> _byAccount = {};

  AnlasUsageMetrics metricsFor(String? accountId) {
    if (accountId != null && accountId.isNotEmpty) {
      return _byAccount[accountId] ?? const AnlasUsageMetrics();
    }
    return _legacy;
  }

  void _switchAccount(String? accountId) {
    final normalized = (accountId == null || accountId.isEmpty)
        ? null
        : accountId;
    if (_activeAccountId == normalized) return;
    _activeAccountId = normalized;
    if (!_disposed && state.hasValue) {
      state = AsyncData(metricsFor(_activeAccountId));
    }
  }

  @override
  Future<AnlasUsageMetrics> build() async {
    _disposed = false;
    _byAccount.clear();
    _legacy = const AnlasUsageMetrics();
    final unregister = DesktopAppShutdownService.registerCleanup(
      () => _pending.catchError((Object _) {}),
      name: 'Usage metrics',
    );
    ref.onDispose(() {
      _disposed = true;
      unregister();
    });
    if (ref.exists(authNotifierProvider)) {
      final initial = ref.read(authNotifierProvider).accountId;
      _activeAccountId = (initial == null || initial.isEmpty) ? null : initial;
      ref.listen(
        authNotifierProvider.select((s) => s.accountId),
        (_, next) => _switchAccount(next),
      );
    } else {
      _activeAccountId = null;
    }
    _preferences = await SharedPreferences.getInstance();
    try {
      final rawLegacy = _preferences.getString(storageKey);
      if (rawLegacy != null && rawLegacy.isNotEmpty) {
        _legacy = AnlasUsageMetrics.decode(rawLegacy);
      }
    } catch (_) {
      _legacy = const AnlasUsageMetrics();
    }
    try {
      final rawAccounts = _preferences.getString(accountsStorageKey);
      if (rawAccounts != null && rawAccounts.isNotEmpty) {
        final decoded = jsonDecode(rawAccounts);
        if (decoded is Map &&
            decoded['version'] == 1 &&
            decoded['accounts'] is Map) {
          for (final entry in (decoded['accounts'] as Map).entries) {
            if (entry.key is! String || entry.value is! Map) continue;
            try {
              _byAccount[entry.key as String] = AnlasUsageMetrics.decode(
                jsonEncode(entry.value),
              );
            } catch (_) {}
          }
        }
      }
    } catch (_) {
      _byAccount.clear();
    }
    return metricsFor(_activeAccountId);
  }

  Future<void> record({
    int cost = 0,
    bool warning = false,
    bool exhausted = false,
    int? billed,
    DateTime? at,
    String? accountId,
    bool estimated = false,
    bool merged = false,
  }) {
    if (cost < 0) throw ArgumentError.value(cost);
    final time = at ?? DateTime.now();
    // Capture account scope synchronously so queued writes never bleed after a switch.
    final resolvedAccount =
        accountId ??
        (ref.exists(authNotifierProvider)
            ? ref.read(authNotifierProvider).accountId
            : _activeAccountId);
    final normalizedAccount =
        (resolvedAccount == null || resolvedAccount.isEmpty)
        ? null
        : resolvedAccount;
    final next = _pending.catchError((Object _) {}).then((_) async {
      await future;
      if (_disposed) return;
      // Late historical balance updates must not replace today's detail rows.
      if (AnlasUsageMetrics.dateKey(time) !=
          AnlasUsageMetrics.dateKey(DateTime.now())) {
        return;
      }
      final current = metricsFor(normalizedAccount);
      final updated = current.record(
        time,
        cost: cost,
        warning: warning,
        exhausted: exhausted,
        billed: billed,
        estimated: estimated,
        merged: merged,
      );
      if (normalizedAccount != null) {
        final nextMap = Map<String, AnlasUsageMetrics>.from(_byAccount)
          ..[normalizedAccount] = updated;
        final payload = jsonEncode({
          'version': 1,
          'accounts': {
            for (final entry in nextMap.entries)
              entry.key: entry.value.toJson(),
          },
        });
        if (!await _preferences.setString(accountsStorageKey, payload)) {
          throw StateError('Usage metrics could not be saved');
        }
        _byAccount[normalizedAccount] = updated;
      } else {
        if (!await _preferences.setString(
          storageKey,
          jsonEncode(updated.toJson()),
        )) {
          throw StateError('Usage metrics could not be saved');
        }
        _legacy = updated;
      }
      if (!_disposed && normalizedAccount == _activeAccountId) {
        state = AsyncData(updated);
      }
    });
    _pending = next;
    return next;
  }
}
