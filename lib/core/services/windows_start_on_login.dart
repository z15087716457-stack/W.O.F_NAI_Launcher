import 'dart:io';

import 'package:win32_registry/win32_registry.dart';

import '../utils/studio_sandbox.dart';

class WindowsStartOnLogin {
  static const argument = '--startup-to-tray';
  static const _key = r'Software\Microsoft\Windows\CurrentVersion\Run';
  static const _name = 'WofNaiStudio';

  static bool get supported =>
      Platform.isWindows && studioSandboxRoot() == null;

  static String get _command => '"${Platform.resolvedExecutable}" $argument';

  static bool get enabled {
    if (!supported) return false;
    final user = Registry.openPath(RegistryHive.currentUser);
    try {
      return user.getValue(_name, path: _key)?.data == _command;
    } finally {
      user.close();
    }
  }

  static void setEnabled(bool value) {
    if (!supported) throw UnsupportedError('Windows startup is unavailable');
    final command = _command;
    if (value && command.length > 260) {
      throw StateError('Windows startup command exceeds 260 characters');
    }
    if (!value && !enabled) return;
    final user = Registry.currentUser;
    try {
      final key = user.createKey(_key);
      try {
        if (value) {
          key.createValue(
            RegistryValue(_name, RegistryValueType.string, command),
          );
        } else {
          key.deleteValue(_name);
        }
      } finally {
        key.close();
      }
    } finally {
      user.close();
    }
  }
}
