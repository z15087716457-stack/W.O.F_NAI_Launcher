import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/utils/app_logger.dart';
import '../../data/datasources/remote/nai_user_info_api_service.dart';
import '../../data/models/user/user_subscription.dart';
import '../../data/services/anlas_statistics_service.dart';
import '../../data/providers/account_manager_provider.dart';
import '../../data/providers/auth_provider.dart';
import 'opus_battery_provider.dart';

part 'subscription_provider.g.dart';

/// 订阅状态 Notifier
///
/// 管理用户订阅信息和 Anlas 余额
@riverpod
class SubscriptionNotifier extends _$SubscriptionNotifier {
  AuthState? _previousAuthState;
  SubscriptionState? _lastKnownState;
  bool _hasInitiallyLoaded = false;
  Timer? _refreshTimer;
  Future<void>? _inflightFetch;
  Future<bool>? _inflightBalanceRefresh;
  bool _balanceRefreshQueued = false;
  Timer? _postBillingRefreshTimer;
  int _pendingPostBillingSignals = 0;
  int _lastDeliveredBillingSignals = 0;
  int _unchangedRefreshesSinceSignal = 0;
  static const int _maxUnchangedRefreshesBeforeExpiry = 2;

  /// Number of post-billing refresh requests coalesced into the latest balance
  /// update. Reset once read by [AnlasBalanceWatcher].
  int consumeCoalescedBillingSignals() {
    final count = _lastDeliveredBillingSignals;
    _lastDeliveredBillingSignals = 0;
    _unchangedRefreshesSinceSignal = 0;
    return count;
  }

  /// Accumulates pending post-billing signals across unchanged responses so
  /// delayed server deductions keep their merged attribution, expiring stale
  /// signals after [_maxUnchangedRefreshesBeforeExpiry] consecutive unchanged
  /// refreshes with no new signals or on a balance refill.
  void _commitBillingSignalsForBalance(int? nextBalance) {
    final previousBalance = _lastKnownState?.balance;
    final incoming = _pendingPostBillingSignals;
    _pendingPostBillingSignals = 0;
    if (incoming > 0) {
      _lastDeliveredBillingSignals += incoming;
      _unchangedRefreshesSinceSignal = 0;
      return;
    }
    if (previousBalance != null &&
        nextBalance != null &&
        nextBalance > previousBalance) {
      _lastDeliveredBillingSignals = 0;
      _unchangedRefreshesSinceSignal = 0;
      return;
    }
    if (previousBalance != null &&
        nextBalance != null &&
        nextBalance == previousBalance &&
        _lastDeliveredBillingSignals > 0) {
      _unchangedRefreshesSinceSignal++;
      if (_unchangedRefreshesSinceSignal >=
          _maxUnchangedRefreshesBeforeExpiry) {
        _lastDeliveredBillingSignals = 0;
        _unchangedRefreshesSinceSignal = 0;
      }
    }
  }

  // Paid actions refresh separately. Idle refresh covers changes outside Studio.
  static const Duration _refreshInterval = Duration(minutes: 2);
  static const Duration _initialFetchTimeout = Duration(seconds: 6);
  static const Duration postBillingRefreshDelay = Duration(milliseconds: 500);

  @override
  SubscriptionState build() {
    ref.keepAlive();

    // Watch authentication state changes
    final authState = ref.watch(authNotifierProvider);
    final previousAuthState = _previousAuthState;
    final loggedIn =
        authState.isAuthenticated &&
        previousAuthState != null &&
        !previousAuthState.isAuthenticated;
    final switchedAccount =
        authState.isAuthenticated &&
        previousAuthState?.isAuthenticated == true &&
        authState.accountId != previousAuthState?.accountId;
    final loggedOut =
        !authState.isAuthenticated &&
        previousAuthState?.isAuthenticated == true;

    if (switchedAccount || loggedOut) {
      // 旧请求无法取消，但会被 session 校验丢弃。切换账号时解除去重，
      // 让新账号无需等待旧请求结束即可立即拉取自己的余额。
      _inflightFetch = null;
      _inflightBalanceRefresh = null;
      _balanceRefreshQueued = false;
      _lastKnownState = null;
      _hasInitiallyLoaded = false;
      _lastDeliveredBillingSignals = 0;
      _unchangedRefreshesSinceSignal = 0;
      _stopAutoRefresh();
      _cancelPostBillingRefresh();
    }

    final hydratedState = _hydrateFromAuthState(authState);

    // React to authentication state changes
    if (loggedIn || switchedAccount) {
      // Login succeeded - use the subscription info already fetched during
      // token validation, then refresh in the background if needed.
      if (hydratedState == null) {
        Future.microtask(() => unawaited(fetchSubscription()));
      }
    } else if (previousAuthState == null &&
        authState.isAuthenticated &&
        !_hasInitiallyLoaded) {
      // First build and already authenticated - fetch subscription
      // 使用 _hasInitiallyLoaded 标记避免重复加载（预热阶段可能已加载）
      if (hydratedState == null) {
        Future.microtask(() => unawaited(fetchSubscription()));
      }
    }

    // Store current auth state for next comparison
    _previousAuthState = authState;

    // Cleanup on dispose
    ref.onDispose(() {
      _stopAutoRefresh();
      _cancelPostBillingRefresh();
    });

    if (hydratedState != null) {
      _lastKnownState = hydratedState;
      return hydratedState;
    }
    if (authState.isAuthenticated && _lastKnownState?.isLoaded == true) {
      _startAutoRefresh();
    }
    return _lastKnownState ?? const SubscriptionState.initial();
  }

  void _updateState(SubscriptionState nextState) {
    _lastKnownState = nextState;
    state = nextState;
  }

  SubscriptionState? _hydrateFromAuthState(AuthState authState) {
    if (!authState.isAuthenticated ||
        authState.subscriptionInfo == null ||
        _hasInitiallyLoaded) {
      return null;
    }

    try {
      final subscription = UserSubscription.fromJson(
        authState.subscriptionInfo!,
      );
      _hasInitiallyLoaded = true;
      _startAutoRefresh();

      final accountId = authState.accountId;
      if (accountId != null) {
        unawaited(
          ref
              .read(accountManagerNotifierProvider.notifier)
              .updateSubscriptionExpiry(accountId, subscription.expiresAt),
        );
      }

      return SubscriptionState.loaded(subscription);
    } catch (e) {
      AppLogger.w(
        'Failed to hydrate subscription from auth state: $e',
        'Subscription',
      );
      return null;
    }
  }

  /// 启动自动刷新定时器
  void _startAutoRefresh() {
    _scheduleNextRefresh(_refreshInterval);
  }

  /// 停止自动刷新定时器
  void _stopAutoRefresh() {
    if (_refreshTimer != null) {
      AppLogger.d('Stopping auto refresh timer', 'Subscription');
      _refreshTimer?.cancel();
      _refreshTimer = null;
    }
  }

  void _scheduleNextRefresh(Duration delay) {
    _refreshTimer?.cancel();
    AppLogger.d(
      'Scheduling next subscription refresh in ${delay.inSeconds}s',
      'Subscription',
    );
    _refreshTimer = Timer(delay, () {
      unawaited(_runRefreshCycle());
    });
  }

  Future<void> _runRefreshCycle() async {
    final session = ref.read(authNotifierProvider);
    if (!session.isAuthenticated) return;
    if (state.isLoaded) {
      await refreshBalance();
    } else {
      await fetchSubscription();
    }
    if (_isCurrentAuthSession(session)) _startAutoRefresh();
  }

  /// 获取订阅信息
  Future<void> fetchSubscription() async {
    final refresh = _inflightBalanceRefresh;
    if (refresh != null) {
      await refresh;
      return;
    }
    if (_inflightFetch != null) {
      return _inflightFetch;
    }

    final fetchFuture = _doFetchSubscription();
    _inflightFetch = fetchFuture;
    try {
      await fetchFuture;
    } finally {
      if (identical(_inflightFetch, fetchFuture)) {
        _inflightFetch = null;
      }
    }
  }

  Future<void> _doFetchSubscription() async {
    final authSession = ref.read(authNotifierProvider);
    if (!authSession.isAuthenticated) return;

    // 避免重复加载
    if (state.isLoading) return;

    // 如果已经加载过且不是错误状态，跳过（使用缓存）
    if (_hasInitiallyLoaded && !state.isError) {
      AppLogger.i('Subscription already loaded, skipping', 'Subscription');
      return;
    }

    // 首次拉取保持 initial，避免 UI 进入阻塞式 loading 体验
    if (_hasInitiallyLoaded) {
      _updateState(const SubscriptionState.loading());
    }

    try {
      final apiService = ref.read(naiUserInfoApiServiceProvider);
      final data = await apiService.getUserSubscription(
        receiveTimeout: _initialFetchTimeout,
      );
      if (!_isCurrentAuthSession(authSession)) return;

      final subscription = UserSubscription.fromJson(data);
      _commitBillingSignalsForBalance(subscription.anlasBalance);
      _updateState(SubscriptionState.loaded(subscription));
      _hasInitiallyLoaded = true;
      _startAutoRefresh();

      final accountId = authSession.accountId;
      if (accountId != null) {
        unawaited(
          ref
              .read(accountManagerNotifierProvider.notifier)
              .updateSubscriptionExpiry(accountId, subscription.expiresAt),
        );
      }

      AppLogger.i(
        'Subscription loaded: ${subscription.tierName}, '
            'Anlas: ${subscription.anlasBalance}',
        'Subscription',
      );
    } catch (e) {
      if (!_isCurrentAuthSession(authSession)) return;
      AppLogger.e('Failed to fetch subscription: $e', 'Subscription');

      // 首次加载失败时不进入 error 态，避免 UI 因网络抖动出现卡顿感
      if (_hasInitiallyLoaded) {
        _updateState(SubscriptionState.error(e.toString()));
      } else {
        _updateState(const SubscriptionState.initial());
      }

      // 检查是否是网络连接错误，如果是则不标记为已加载，允许后续重试
      final errorStr = e.toString().toLowerCase();
      final isNetworkError =
          errorStr.contains('timeout') ||
          errorStr.contains('connection') ||
          errorStr.contains('network') ||
          errorStr.contains('socket') ||
          errorStr.contains('failed host lookup');

      if (!isNetworkError) {
        // 非网络错误（如认证失败），标记为已尝试加载
        _hasInitiallyLoaded = true;
      } else {
        // 网络错误，不标记为已加载，允许在网络恢复后重试
        AppLogger.w('Network error detected, allowing retry', 'Subscription');
        _startAutoRefresh();
      }
    }
  }

  /// 重置加载状态（用于强制刷新）
  void resetLoadState() {
    _hasInitiallyLoaded = false;
  }

  /// 在可能产生 Anlas 扣费的请求结束后刷新余额。
  ///
  /// 延迟窗口与 NovelAI 网页端保持一致，并合并短时间内连续完成的编码、生成
  /// 等请求，避免在服务端余额尚未落库时读到旧值。
  void schedulePostBillingRefresh({Duration delay = postBillingRefreshDelay}) {
    if (!ref.read(authNotifierProvider).isAuthenticated) {
      return;
    }

    _pendingPostBillingSignals++;
    _postBillingRefreshTimer?.cancel();
    _postBillingRefreshTimer = Timer(delay, () {
      _postBillingRefreshTimer = null;
      unawaited(_refreshBalance(afterBilling: true));
    });
  }

  void _cancelPostBillingRefresh() {
    _postBillingRefreshTimer?.cancel();
    _postBillingRefreshTimer = null;
    _pendingPostBillingSignals = 0;
  }

  /// Join an existing refresh. A completed paid action may need a newer read.
  Future<bool> refreshBalance() => _refreshBalance();

  Future<bool> _refreshBalance({bool afterBilling = false}) {
    final session = ref.read(authNotifierProvider);
    if (!session.isAuthenticated) return Future.value(false);
    final initialFetch = _inflightFetch;
    if (initialFetch != null) {
      return initialFetch.then((_) {
        if (!_isCurrentAuthSession(session)) return false;
        return afterBilling
            ? _refreshBalance(afterBilling: true)
            : state.isLoaded;
      });
    }

    final inflightRefresh = _inflightBalanceRefresh;
    if (inflightRefresh != null) {
      if (afterBilling) _balanceRefreshQueued = true;
      return inflightRefresh;
    }

    late final Future<bool> trackedRefresh;
    trackedRefresh = _drainBalanceRefreshQueue(session).whenComplete(() {
      if (identical(_inflightBalanceRefresh, trackedRefresh)) {
        _inflightBalanceRefresh = null;
      }
    });
    _inflightBalanceRefresh = trackedRefresh;
    return trackedRefresh;
  }

  Future<bool> _drainBalanceRefreshQueue(AuthState session) async {
    var latestRefreshSucceeded = false;
    do {
      _balanceRefreshQueued = false;
      latestRefreshSucceeded = await _refreshBalanceOnce();
    } while (_balanceRefreshQueued && _isCurrentAuthSession(session));
    return latestRefreshSucceeded;
  }

  Future<bool> _refreshBalanceOnce() async {
    // 保持当前状态，静默刷新
    final authSession = ref.read(authNotifierProvider);
    if (!authSession.isAuthenticated) return false;

    try {
      final apiService = ref.read(naiUserInfoApiServiceProvider);
      final data = await apiService.getUserSubscription(
        receiveTimeout: _initialFetchTimeout,
      );
      if (!_isCurrentAuthSession(authSession)) return false;

      final subscription = UserSubscription.fromJson(data);
      _commitBillingSignalsForBalance(subscription.anlasBalance);
      _updateState(SubscriptionState.loaded(subscription));

      final accountId = authSession.accountId;
      if (accountId != null) {
        unawaited(
          ref
              .read(accountManagerNotifierProvider.notifier)
              .updateSubscriptionExpiry(accountId, subscription.expiresAt),
        );
      }

      return true;
    } catch (e) {
      AppLogger.w('Failed to refresh balance: $e', 'Subscription');
      // 刷新失败不更新状态，保持上次数据
      return false;
    }
  }

  bool _isCurrentAuthSession(AuthState expected) {
    final current = ref.read(authNotifierProvider);
    if (!current.isAuthenticated) return false;
    if (identical(current, expected)) return true;

    final expectedAccountId = expected.accountId;
    return expectedAccountId != null && current.accountId == expectedAccountId;
  }
}

/// Refresh once before rejecting a known low balance at an Agent entry point.
Future<void> refreshBalanceBeforeBlocking(Ref ref) async {
  await ref.read(subscriptionNotifierProvider.notifier).refreshBalance();
}

/// 便捷的余额 Provider
@riverpod
int? anlasBalance(Ref ref) {
  final subscriptionState = ref.watch(subscriptionNotifierProvider);
  return subscriptionState.balance;
}

/// 余额变化监听器 - 自动记录点数消耗
/// 监听余额减少，自动记录到统计数据
@Riverpod(keepAlive: true)
class AnlasBalanceWatcher extends _$AnlasBalanceWatcher {
  int? _lastBalance;
  String? _lastAccountId;

  @override
  void build() {
    ref.watch(opusBatteryWatcherProvider);
    final account = ref.watch(
      authNotifierProvider.select((state) => state.accountId),
    );
    if (account != _lastAccountId) {
      _lastBalance = null;
      _lastAccountId = account;
    }
    final currentBalance = ref.watch(anlasBalanceProvider);

    // 检测余额减少
    if (_lastBalance != null && currentBalance != null) {
      final cost = _lastBalance! - currentBalance;
      if (cost > 0 && ref.read(authNotifierProvider).isAuthenticated) {
        final coalesced = ref
            .read(subscriptionNotifierProvider.notifier)
            .consumeCoalescedBillingSignals();
        final capturedAccount = account;
        // 延迟一点记录，避免刷新时的瞬时状态；捕获当时账号并标明为差值估算。
        Future.microtask(
          () => _recordCost(
            cost,
            accountId: capturedAccount,
            merged: coalesced > 1,
          ),
        );
      } else if (cost < 0) {
        ref
            .read(subscriptionNotifierProvider.notifier)
            .consumeCoalescedBillingSignals();
      }
    }

    _lastBalance = currentBalance;
  }

  Future<void> _recordCost(
    int cost, {
    required String? accountId,
    required bool merged,
  }) async {
    try {
      final anlasService = await ref.read(
        anlasStatisticsServiceProvider.future,
      );
      await anlasService.recordCost(
        cost,
        accountId: accountId,
        estimated: true,
        merged: merged,
      );
      AppLogger.i('Auto-recorded Anlas cost: $cost', 'AnlasBalanceWatcher');
    } catch (e) {
      AppLogger.e(
        'Failed to auto-record Anlas cost: $e',
        'AnlasBalanceWatcher',
      );
    }
  }
}

/// 便捷的 Opus 状态 Provider
@riverpod
bool isOpusSubscription(Ref ref) {
  final subscriptionState = ref.watch(subscriptionNotifierProvider);
  return subscriptionState.isOpus;
}
