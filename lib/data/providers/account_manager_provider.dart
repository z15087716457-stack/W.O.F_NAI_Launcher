import 'dart:async';
import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/constants/storage_keys.dart';
import '../../core/network/nai_api_endpoint.dart';
import '../../core/storage/secure_storage_service.dart';
import '../models/auth/saved_account.dart';
import '../models/auth/saved_account_directory.dart';

part 'account_manager_provider.g.dart';

/// 账号管理状态
class AccountManagerState {
  final List<SavedAccount> accounts;
  final Map<String, NaiApiEndpointConfig> accountApiEndpoints;
  final bool isLoading;
  final String? error;

  const AccountManagerState({
    this.accounts = const [],
    this.accountApiEndpoints = const {},
    this.isLoading = false,
    this.error,
  });

  AccountManagerState copyWith({
    List<SavedAccount>? accounts,
    Map<String, NaiApiEndpointConfig>? accountApiEndpoints,
    bool? isLoading,
    String? error,
  }) {
    return AccountManagerState(
      accounts: accounts ?? this.accounts,
      accountApiEndpoints: accountApiEndpoints ?? this.accountApiEndpoints,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

/// 账号管理器
@Riverpod(keepAlive: true)
class AccountManagerNotifier extends _$AccountManagerNotifier {
  Box? _box;
  Future<void> _loading = Future.value();
  Future<void> _mutations = Future.value();
  bool _disposed = false;

  @override
  AccountManagerState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    _loading = _loadAccounts();
    return const AccountManagerState(isLoading: true);
  }

  /// 获取 SecureStorageService
  SecureStorageService get _secureStorage =>
      ref.read(secureStorageServiceProvider);

  /// 加载账号列表
  Future<void> _loadAccounts() async {
    try {
      _box = await Hive.openBox(SavedAccountDirectory.boxName);
      final directory = SavedAccountDirectory.read(_box!);

      if (_disposed) return;
      state = AccountManagerState(
        accounts: directory.accounts,
        accountApiEndpoints: directory.endpoints,
        isLoading: false,
      );
    } catch (e) {
      if (!_disposed) {
        state = AccountManagerState(isLoading: false, error: e.toString());
      }
    }
  }

  /// 保存账号列表
  Future<void> _saveAccounts(List<SavedAccount> accounts) async {
    final json = jsonEncode(accounts.map((e) => e.toJson()).toList());
    await _box?.put(SavedAccountDirectory.accountsKey, json);
  }

  /// 保存账号 API 端点配置
  Future<void> _saveAccountApiEndpoints(
    Map<String, NaiApiEndpointConfig> endpoints,
  ) async {
    final json = jsonEncode(
      endpoints.map((accountId, endpoint) {
        return MapEntry(accountId, endpoint.toJson());
      }),
    );
    await _box?.put(SavedAccountDirectory.endpointsKey, json);
  }

  /// Keep existing accounts and the active session. Publish new records only
  /// after their credentials and API destinations are available.
  Future<({int added, int withoutToken})> importMissingAccounts(
    SavedAccountDirectory source,
    Map<String, String> credentials,
  ) async {
    final receipt = await importMissingAccountsWithReceipt(source, credentials);
    return (added: receipt.added, withoutToken: receipt.withoutToken);
  }

  /// Import missing accounts inside [_mutate] (after [_loading] completes) and
  /// return an exact receipt of newly added account identities and newly
  /// written credentials so a failed outer transaction only rolls back records
  /// created by this call whose identity and credential values are unchanged.
  Future<
    ({
      int added,
      int withoutToken,
      Map<String, String> addedAccountEmails,
      Map<String, String> writtenTokens,
      Map<String, String> writtenAccessKeys,
      String? previousDefaultAccountId,
    })
  >
  importMissingAccountsWithReceipt(
    SavedAccountDirectory source,
    Map<String, String> credentials,
  ) => _mutate(() async {
    final accounts = [...state.accounts];
    final endpoints = {...state.accountApiEndpoints};
    final previousDefaultAccountId = state.accounts
        .where((a) => a.isDefault)
        .firstOrNull
        ?.id;
    final preferred = source.accounts.where((a) => a.isDefault).firstOrNull;
    final addedAccountEmails = <String, String>{};
    final writtenTokens = <String, String>{};
    final writtenAccessKeys = <String, String>{};
    var added = 0;
    var withoutToken = 0;
    try {
      for (final account in source.accounts) {
        if (accounts.any(
          (a) => a.id == account.id || a.email == account.email,
        )) {
          continue;
        }
        final token =
            credentials['${StorageKeys.accountTokenPrefix}${account.id}'];
        final accessKey =
            credentials['${StorageKeys.accountAccessKeyPrefix}${account.id}'];
        if (token == null) {
          withoutToken++;
        } else {
          await _saveAccountToken(account.id, token);
          writtenTokens[account.id] = token;
        }
        if (accessKey != null) {
          await _secureStorage.saveAccountAccessKey(account.id, accessKey);
          writtenAccessKeys[account.id] = accessKey;
        }
        final endpoint = source.endpoints[account.id];
        if (endpoint != null) endpoints[account.id] = endpoint;
        accounts.add(
          account.copyWith(
            isDefault:
                state.accounts.isEmpty &&
                (preferred == null
                    ? accounts.isEmpty
                    : preferred.id == account.id),
          ),
        );
        addedAccountEmails[account.id] = account.email;
        added++;
      }
      if (added > 0) {
        await _box!.putAll({
          SavedAccountDirectory.accountsKey: jsonEncode(accounts),
          SavedAccountDirectory.endpointsKey: jsonEncode(endpoints),
        });
        state = state.copyWith(
          accounts: accounts,
          accountApiEndpoints: endpoints,
        );
      }
      return (
        added: added,
        withoutToken: withoutToken,
        addedAccountEmails: addedAccountEmails,
        writtenTokens: writtenTokens,
        writtenAccessKeys: writtenAccessKeys,
        previousDefaultAccountId: previousDefaultAccountId,
      );
    } catch (_) {
      for (final entry in writtenTokens.entries) {
        try {
          if (await _secureStorage.getAccountToken(entry.key) == entry.value) {
            await _deleteAccountToken(entry.key);
          }
        } catch (_) {}
      }
      for (final entry in writtenAccessKeys.entries) {
        try {
          if (await _secureStorage.getAccountAccessKey(entry.key) ==
              entry.value) {
            await _secureStorage.deleteAccountAccessKey(entry.key);
          }
        } catch (_) {}
      }
      rethrow;
    }
  });

  /// Roll back ONLY accounts and credentials proven to have been created by a
  /// failed [importMissingAccountsWithReceipt] call whose identity still
  /// matches the imported record, operating on the loaded [state] so
  /// previously existing accounts and credentials are never touched.
  Future<void> rollbackImportedAccounts({
    required Map<String, String> addedAccountEmails,
    required Map<String, String> writtenTokens,
    required Map<String, String> writtenAccessKeys,
    String? previousDefaultAccountId,
  }) => _mutate(() async {
    if (addedAccountEmails.isEmpty) return;

    final unchangedIds = <String>{
      for (final account in state.accounts)
        if (addedAccountEmails[account.id] == account.email) account.id,
    };
    if (unchangedIds.isEmpty) return;

    for (final accountId in unchangedIds) {
      final writtenToken = writtenTokens[accountId];
      if (writtenToken != null &&
          await _secureStorage.getAccountToken(accountId) == writtenToken) {
        await _deleteAccountToken(accountId);
      }
      final writtenAccessKey = writtenAccessKeys[accountId];
      if (writtenAccessKey != null &&
          await _secureStorage.getAccountAccessKey(accountId) ==
              writtenAccessKey) {
        await _secureStorage.deleteAccountAccessKey(accountId);
      }
    }

    var remaining = state.accounts
        .where((a) => !unchangedIds.contains(a.id))
        .toList();
    final endpoints = Map<String, NaiApiEndpointConfig>.of(
      state.accountApiEndpoints,
    )..removeWhere((id, _) => unchangedIds.contains(id));

    if (remaining.isNotEmpty && !remaining.any((a) => a.isDefault)) {
      final targetDefault =
          previousDefaultAccountId != null &&
              remaining.any((a) => a.id == previousDefaultAccountId)
          ? previousDefaultAccountId
          : remaining.first.id;
      remaining = remaining
          .map((a) => a.copyWith(isDefault: a.id == targetDefault))
          .toList();
    }

    await _box!.putAll({
      SavedAccountDirectory.accountsKey: jsonEncode(
        remaining.map((e) => e.toJson()).toList(),
      ),
      SavedAccountDirectory.endpointsKey: jsonEncode(
        endpoints.map((id, endpoint) => MapEntry(id, endpoint.toJson())),
      ),
    });
    state = state.copyWith(accounts: remaining, accountApiEndpoints: endpoints);
  });

  /// 获取账号 Token
  Future<String?> getAccountToken(String accountId) async {
    return _secureStorage.getAccountToken(accountId);
  }

  /// 保存账号 Token
  Future<void> _saveAccountToken(String accountId, String token) async {
    await _secureStorage.saveAccountToken(accountId, token);
  }

  /// 删除账号 Token
  Future<void> _deleteAccountToken(String accountId) async {
    await _secureStorage.deleteAccountToken(accountId);
  }

  /// 获取账号 API 端点配置；未配置时使用 NovelAI 官方端点。
  NaiApiEndpointConfig getAccountApiEndpoint(String accountId) {
    return state.accountApiEndpoints[accountId] ??
        NaiApiEndpointConfig.official;
  }

  /// 判断账号是否使用第三方 API 端点。
  bool hasCustomApiEndpoint(String accountId) {
    return getAccountApiEndpoint(accountId).isThirdParty;
  }

  /// 添加账号
  ///
  /// [identifier] 账号标识符（用于内部存储）
  /// [token] API Token
  /// [nickname] 昵称（必填，用于显示和生成默认头像）
  /// [setAsDefault] 是否设为默认账号
  /// [accountType] 账号类型（Token 或 Credentials）
  Future<SavedAccount> addAccount({
    required String identifier,
    required String token,
    required String nickname,
    bool setAsDefault = false,
    AccountType accountType = AccountType.token,
    NaiApiEndpointConfig apiEndpoint = NaiApiEndpointConfig.official,
  }) => _mutate(() async {
    // 检查是否已存在相同标识符的账号
    final existingIndex = state.accounts.indexWhere(
      (a) => a.email == identifier,
    );
    if (existingIndex >= 0) {
      // 更新已有账号
      final existing = state.accounts[existingIndex];
      await _saveAccountToken(existing.id, token);

      final updated = existing.copyWith(
        nickname: nickname,
        accountType: accountType,
        lastUsedAt: DateTime.now(),
      );

      final newAccounts = List<SavedAccount>.from(state.accounts);
      newAccounts[existingIndex] = updated;

      if (setAsDefault) {
        // 取消其他默认
        for (int i = 0; i < newAccounts.length; i++) {
          if (i == existingIndex) {
            newAccounts[i] = newAccounts[i].copyWith(isDefault: true);
          } else {
            newAccounts[i] = newAccounts[i].copyWith(isDefault: false);
          }
        }
      }

      final endpoints = Map<String, NaiApiEndpointConfig>.from(
        state.accountApiEndpoints,
      );
      if (apiEndpoint.isOfficial) {
        endpoints.remove(existing.id);
      } else {
        endpoints[existing.id] = apiEndpoint;
      }
      await _saveAccounts(newAccounts);
      await _saveAccountApiEndpoints(endpoints);
      state = state.copyWith(
        accounts: newAccounts,
        accountApiEndpoints: endpoints,
      );
      return newAccounts[existingIndex];
    }

    // 创建新账号
    final newAccount = SavedAccount.create(
      email: identifier,
      nickname: nickname,
      isDefault: setAsDefault || state.accounts.isEmpty,
      accountType: accountType,
    );

    // 保存 Token
    await _saveAccountToken(newAccount.id, token);

    final endpoints = Map<String, NaiApiEndpointConfig>.from(
      state.accountApiEndpoints,
    );
    if (apiEndpoint.isThirdParty) {
      endpoints[newAccount.id] = apiEndpoint;
    }

    // 更新账号列表
    var newAccounts = [...state.accounts, newAccount];

    // 如果设为默认，取消其他默认
    if (setAsDefault && newAccounts.length > 1) {
      newAccounts = newAccounts.map((a) {
        if (a.id == newAccount.id) return a;
        return a.copyWith(isDefault: false);
      }).toList();
    }

    await _saveAccounts(newAccounts);
    await _saveAccountApiEndpoints(endpoints);
    state = state.copyWith(
      accounts: newAccounts,
      accountApiEndpoints: endpoints,
    );
    return newAccount;
  });

  /// 删除账号
  Future<void> removeAccount(String accountId) => _mutate(() async {
    // 删除 Token
    await _deleteAccountToken(accountId);
    // 删除 accessKey（用于 token 刷新）
    await _secureStorage.deleteAccountAccessKey(accountId);
    final endpoints = Map<String, NaiApiEndpointConfig>.from(
      state.accountApiEndpoints,
    )..remove(accountId);

    // 更新账号列表
    final newAccounts = state.accounts.where((a) => a.id != accountId).toList();

    // 如果删除的是默认账号，设置第一个为默认
    if (newAccounts.isNotEmpty) {
      final hasDefault = newAccounts.any((a) => a.isDefault);
      if (!hasDefault) {
        newAccounts[0] = newAccounts[0].copyWith(isDefault: true);
      }
    }

    await _saveAccounts(newAccounts);
    await _saveAccountApiEndpoints(endpoints);
    state = state.copyWith(
      accounts: newAccounts,
      accountApiEndpoints: endpoints,
    );
  });

  /// 资料只提交用户本次编辑的字段，其他字段在执行时取最新值。
  Future<void> updateNickname(String accountId, String nickname) =>
      _updateAccount(
        accountId,
        (account) => account.copyWith(nickname: nickname),
      );

  Future<void> updateAvatar(String accountId, String? avatarPath) =>
      _updateAccount(
        accountId,
        (account) => account.copyWith(avatarPath: avatarPath),
      );

  Future<void> _updateAccount(
    String accountId,
    SavedAccount Function(SavedAccount current) transform,
  ) => _mutate(() async {
    final index = state.accounts.indexWhere(
      (account) => account.id == accountId,
    );
    if (index < 0) return;
    final accounts = List<SavedAccount>.of(state.accounts);
    accounts[index] = transform(accounts[index]);
    await _saveAccounts(accounts);
    state = state.copyWith(accounts: accounts);
  });

  /// 设置默认账号
  Future<void> setDefaultAccount(String accountId) async {
    await setDefaultAccountId(accountId);
  }

  Future<void> setDefaultAccountId(String? accountId) => _mutate(() async {
    if (accountId != null && !state.accounts.any((a) => a.id == accountId)) {
      throw ArgumentError.value(accountId, 'accountId');
    }
    final newAccounts = state.accounts.map((a) {
      return a.copyWith(isDefault: a.id == accountId);
    }).toList();

    await _saveAccounts(newAccounts);
    state = state.copyWith(accounts: newAccounts);
  });

  /// 更新最后使用时间
  Future<void> updateLastUsed(String accountId) => _mutate(() async {
    final newAccounts = state.accounts.map((a) {
      if (a.id == accountId) {
        return a.copyWith(lastUsedAt: DateTime.now());
      }
      return a;
    }).toList();

    await _saveAccounts(newAccounts);
    state = state.copyWith(accounts: newAccounts);
  });

  /// 更新账号订阅到期时间（Unix 时间戳秒）
  ///
  /// 若账号不存在或到期时间未发生变化，则直接返回（幂等防抖，避免频繁写盘）。
  Future<void> updateSubscriptionExpiry(String accountId, int? expiresAt) =>
      _mutate(() async {
        final index = state.accounts.indexWhere((a) => a.id == accountId);
        if (index < 0) return;

        final current = state.accounts[index];
        if (current.subscriptionExpiresAt == expiresAt) {
          return;
        }

        final updated = current.copyWith(subscriptionExpiresAt: expiresAt);
        final newAccounts = List<SavedAccount>.from(state.accounts);
        newAccounts[index] = updated;

        await _saveAccounts(newAccounts);
        state = state.copyWith(accounts: newAccounts);
      });

  /// 根据邮箱查找账号
  SavedAccount? findByEmail(String email) {
    return state.accounts.where((a) => a.email == email).firstOrNull;
  }

  /// 更新账号的 Token（用于 token 刷新后更新）
  Future<void> updateAccountToken(String accountId, String newToken) =>
      _mutate(() async {
        if (!state.accounts.any((account) => account.id == accountId)) {
          throw StateError('Account no longer exists');
        }
        await _saveAccountToken(accountId, newToken);
      });

  Future<T> _mutate<T>(Future<T> Function() operation) async {
    final previous = _mutations;
    final finished = Completer<void>();
    _mutations = finished.future;
    try {
      await previous;
      await _loading;
      if (_disposed) throw StateError('Account manager disposed');
      if (state.error != null) throw StateError(state.error!);
      return await operation();
    } finally {
      finished.complete();
    }
  }

  /// 按最后使用时间排序的账号列表（最近使用的在前）
  List<SavedAccount> get sortedAccounts {
    final accounts = List<SavedAccount>.from(state.accounts);
    accounts.sort((a, b) {
      // 按最后使用时间排序，最新的在前
      final aTime = a.lastUsedAt ?? a.createdAt;
      final bTime = b.lastUsedAt ?? b.createdAt;
      return bTime.compareTo(aTime);
    });
    return accounts;
  }

  /// 使用用户指定的默认账号；尚未指定时回退到最近使用的账号。
  SavedAccount? get defaultAccount {
    if (state.accounts.isEmpty) return null;
    final chosen = state.accounts
        .where((account) => account.isDefault)
        .firstOrNull;
    if (chosen != null) return chosen;

    // 按最后使用时间排序，返回最近使用的账号
    final sorted = List<SavedAccount>.from(state.accounts);
    sorted.sort((a, b) {
      final aTime = a.lastUsedAt ?? a.createdAt;
      final bTime = b.lastUsedAt ?? b.createdAt;
      return bTime.compareTo(aTime); // 降序，最新的在前
    });
    return sorted.first;
  }
}
