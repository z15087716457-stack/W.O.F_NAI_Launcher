import 'dart:convert';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/utils/app_logger.dart';
import '../providers/auth_provider.dart';
import 'anlas_usage_metrics.dart';

part 'anlas_statistics_service.g.dart';

/// 每日Anlas消耗统计
class DailyAnlasStat {
  final DateTime date;
  final int cost;

  const DailyAnlasStat({required this.date, required this.cost});

  Map<String, dynamic> toJson() => {
    'date': date.toIso8601String(),
    'cost': cost,
  };

  factory DailyAnlasStat.fromJson(Map<String, dynamic> json) => DailyAnlasStat(
    date: DateTime.parse(json['date'] as String),
    cost: json['cost'] as int,
  );
}

/// Anlas统计服务 - 记录和管理点数消耗数据
@Riverpod(keepAlive: true)
class AnlasStatisticsService extends _$AnlasStatisticsService {
  static const String _storageKey = 'anlas_daily_stats';
  static const String _accountsStorageKey = 'anlas_daily_stats_by_account_v1';
  static const int _maxDays = 90; // 保留90天数据

  late SharedPreferences _prefs;
  // _dailyStats strictly stores legacy/unscoped entries (accountId == null)
  // and never merges into named account buckets in _accountDailyStats.
  final Map<String, int> _dailyStats = {};
  final Map<String, Map<String, int>> _accountDailyStats = {};
  Future<void> _saveQueue = Future.value();
  int _activeRecords = 0;
  bool _disposed = false;

  @override
  Future<AnlasStatisticsService> build() async {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
    });
    _prefs = await SharedPreferences.getInstance();
    await _loadStats();
    return this;
  }

  /// 加载统计数据
  Future<void> _loadStats() async {
    try {
      final jsonStr = _prefs.getString(_storageKey);
      if (jsonStr != null) {
        final List<dynamic> jsonList = jsonDecode(jsonStr);
        _dailyStats.clear();
        for (final item in jsonList) {
          final stat = DailyAnlasStat.fromJson(item as Map<String, dynamic>);
          final key = _dateToKey(stat.date);
          _dailyStats[key] = stat.cost;
        }
        AppLogger.d(
          'Loaded ${_dailyStats.length} days of Anlas stats',
          'AnlasStats',
        );
      }
      final accountsJsonStr = _prefs.getString(_accountsStorageKey);
      if (accountsJsonStr != null && accountsJsonStr.isNotEmpty) {
        final decoded = jsonDecode(accountsJsonStr);
        if (decoded is Map &&
            decoded['version'] == 1 &&
            decoded['accounts'] is Map) {
          _accountDailyStats.clear();
          for (final entry in (decoded['accounts'] as Map).entries) {
            if (entry.key is! String || entry.value is! List) continue;
            final bucket = <String, int>{};
            for (final item in entry.value as List) {
              if (item is! Map) continue;
              final stat = DailyAnlasStat.fromJson(
                Map<String, dynamic>.from(item),
              );
              bucket[_dateToKey(stat.date)] = stat.cost;
            }
            if (bucket.isNotEmpty) {
              _accountDailyStats[entry.key as String] = bucket;
            }
          }
        }
      }
    } catch (e) {
      AppLogger.e('Failed to load Anlas stats: $e', 'AnlasStats');
    }
  }

  /// 保存统计数据（串行化写盘，避免并发记录相互覆盖）
  Future<void> _saveStats() {
    final write = _saveQueue.catchError((Object _) {}).then((_) async {
      try {
        // 清理过期数据并编码当前最新内存快照
        _cleanOldData();

        final stats = _dailyStats.entries.map((e) {
          return DailyAnlasStat(
            date: _keyToDate(e.key),
            cost: e.value,
          ).toJson();
        }).toList();

        await _prefs.setString(_storageKey, jsonEncode(stats));
        await _prefs.setString(
          _accountsStorageKey,
          jsonEncode({
            'version': 1,
            'accounts': {
              for (final entry in _accountDailyStats.entries)
                entry.key: [
                  for (final item in entry.value.entries)
                    DailyAnlasStat(
                      date: _keyToDate(item.key),
                      cost: item.value,
                    ).toJson(),
                ],
            },
          }),
        );
      } catch (e) {
        AppLogger.e('Failed to save Anlas stats: $e', 'AnlasStats');
      }
    });
    _saveQueue = write;
    return write;
  }

  /// 清理过期数据
  void _cleanOldData() {
    final cutoff = DateTime.now().subtract(const Duration(days: _maxDays));
    final cutoffKey = _dateToKey(cutoff);
    _dailyStats.removeWhere((key, _) => key.compareTo(cutoffKey) < 0);
    _accountDailyStats.removeWhere((_, bucket) {
      bucket.removeWhere((key, _) => key.compareTo(cutoffKey) < 0);
      return bucket.isEmpty;
    });
  }

  String? _activeAccountId() {
    if (!ref.exists(authNotifierProvider)) return null;
    final id = ref.read(authNotifierProvider).accountId;
    return (id == null || id.isEmpty) ? null : id;
  }

  Map<String, int> _bucketFor(String? accountId) {
    if (accountId != null && accountId.isNotEmpty) {
      return _accountDailyStats[accountId] ?? const {};
    }
    return _dailyStats;
  }

  /// 记录Anlas消耗
  Future<void> recordCost(
    int cost, {
    DateTime? date,
    String? accountId,
    bool estimated = false,
    bool merged = false,
  }) async {
    if (cost <= 0) return;

    final resolvedAccount = accountId ?? _activeAccountId();
    final targetDate = date ?? DateTime.now();
    final key = _dateToKey(targetDate);
    _activeRecords++;
    try {
      if (resolvedAccount != null && resolvedAccount.isNotEmpty) {
        final bucket = _accountDailyStats.putIfAbsent(
          resolvedAccount,
          () => {},
        );
        bucket[key] = (bucket[key] ?? 0) + cost;
      } else {
        _dailyStats[key] = (_dailyStats[key] ?? 0) + cost;
      }

      await _saveStats();
      try {
        await ref
            .read(anlasUsageMetricsProvider.notifier)
            .record(
              cost: cost,
              at: targetDate,
              accountId: resolvedAccount,
              estimated: estimated,
              merged: merged,
            );
      } catch (_) {
        // Detail telemetry never blocks billing history or generation.
      }
      AppLogger.d(
        'Recorded $cost Anlas on $key, total: ${_bucketFor(resolvedAccount)[key]}',
        'AnlasStats',
      );
    } finally {
      _activeRecords--;
      // 仅在全部并发写入完成后触发刷新，避免旧快照重载覆盖未落盘变更。
      if (!_disposed && _activeRecords == 0) {
        ref.invalidateSelf();
      }
    }
  }

  /// 获取指定天数的每日统计
  List<DailyAnlasStat> getDailyStats({int days = 14, String? accountId}) {
    final bucket = _bucketFor(accountId ?? _activeAccountId());
    final result = <DailyAnlasStat>[];
    final now = DateTime.now();

    for (int i = days - 1; i >= 0; i--) {
      final date = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(Duration(days: i));
      final key = _dateToKey(date);
      result.add(DailyAnlasStat(date: date, cost: bucket[key] ?? 0));
    }

    return result;
  }

  /// 获取总消耗
  int get totalCost => totalCostFor(_activeAccountId());

  int totalCostFor(String? accountId) {
    return _bucketFor(accountId).values.fold(0, (sum, cost) => sum + cost);
  }

  /// 获取指定日期范围内的消耗
  int getCostInRange(DateTime start, DateTime end, {String? accountId}) {
    final bucket = _bucketFor(accountId ?? _activeAccountId());
    int total = 0;
    for (final entry in bucket.entries) {
      final date = _keyToDate(entry.key);
      if (!date.isBefore(start) && !date.isAfter(end)) {
        total += entry.value;
      }
    }
    return total;
  }

  /// 获取今日消耗
  int get todayCost => todayCostFor(_activeAccountId());

  int todayCostFor(String? accountId) {
    final key = _dateToKey(DateTime.now());
    return _bucketFor(accountId)[key] ?? 0;
  }

  /// 日期转换为key
  String _dateToKey(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  /// key转换为日期
  DateTime _keyToDate(String key) {
    final parts = key.split('-');
    return DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }
}
