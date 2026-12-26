import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'auth_mode_provider.g.dart';

/// 登录模式枚举
enum AuthMode {
  /// 邮箱+密码登录
  credentials,

  /// Token登录
  token,

  /// 第三方 NAI-compatible API 登录
  thirdParty,
}

/// 登录模式状态模型
class AuthModeState {
  final AuthMode currentMode;
  final bool obscurePassword;
  final bool autoLogin;

  const AuthModeState({
    this.currentMode = AuthMode.token,
    this.obscurePassword = true,
    this.autoLogin = true,
  });

  AuthModeState copyWith({
    AuthMode? currentMode,
    bool? obscurePassword,
    bool? autoLogin,
  }) {
    return AuthModeState(
      currentMode: currentMode ?? this.currentMode,
      obscurePassword: obscurePassword ?? this.obscurePassword,
      autoLogin: autoLogin ?? this.autoLogin,
    );
  }
}

/// 登录模式状态管理 Notifier
@riverpod
class AuthModeNotifier extends _$AuthModeNotifier {
  static const String _kAutoLoginKey = 'auto_login';
  bool _disposed = false;
  int _autoLoginRevision = 0;
  int _inFlightWrites = 0;

  @override
  AuthModeState build() {
    _disposed = false;
    _autoLoginRevision = 0;
    _inFlightWrites = 0;
    ref.onDispose(() => _disposed = true);
    _loadAutoLoginState();
    return const AuthModeState();
  }

  Future<void> _loadAutoLoginState() async {
    if (_inFlightWrites > 0) return;
    final revision = _autoLoginRevision;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_disposed || _inFlightWrites > 0 || revision != _autoLoginRevision) {
        return;
      }
      final autoLogin = prefs.getBool(_kAutoLoginKey) ?? true;
      state = state.copyWith(autoLogin: autoLogin);
    } catch (_) {
      // 偏好读取异常时保持当前内存值，等待用户显式修改或存储恢复
    }
  }

  /// 切换登录模式
  void switchMode(AuthMode mode) {
    state = state.copyWith(currentMode: mode);
  }

  /// 切换密码可见性
  void togglePasswordVisibility() {
    state = state.copyWith(obscurePassword: !state.obscurePassword);
  }

  /// 切换自动登录状态
  Future<void> toggleAutoLogin() async {
    await setAutoLogin(!state.autoLogin);
  }

  Future<void> setAutoLogin(bool enabled) async {
    final previous = state.autoLogin;
    final revision = ++_autoLoginRevision;
    _inFlightWrites++;
    state = state.copyWith(autoLogin: enabled);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kAutoLoginKey, enabled);
    } catch (_) {
      if (!_disposed && revision == _autoLoginRevision) {
        state = state.copyWith(autoLogin: previous);
      }
      rethrow;
    } finally {
      _inFlightWrites--;
    }
  }

  /// 重置状态
  void reset() {
    state = AuthModeState(autoLogin: state.autoLogin);
    if (_inFlightWrites == 0) {
      _loadAutoLoginState();
    }
  }
}

/// 当前登录模式 Provider
@riverpod
AuthMode authMode(Ref ref) {
  return ref.watch(authModeNotifierProvider).currentMode;
}

/// 密码是否隐藏 Provider
@riverpod
bool obscurePassword(Ref ref) {
  return ref.watch(authModeNotifierProvider).obscurePassword;
}

/// 自动登录状态 Provider
@riverpod
bool autoLogin(Ref ref) {
  return ref.watch(authModeNotifierProvider).autoLogin;
}
