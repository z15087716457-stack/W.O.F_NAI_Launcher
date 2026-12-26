import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:path_provider_windows/path_provider_windows.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

/// Called before any preferences or credentials open, using the prepared root.
void initializeApplicationStorage(Directory directory) {
  if (Platform.isWindows) {
    PathProviderPlatform.instance = _ApplicationDataPaths(directory);
  }
  SharedPreferencesStorePlatform.instance = _FilePreferencesStore(
    File(p.join(directory.path, 'shared_preferences.json')),
  );
}

class _ApplicationDataPaths extends PathProviderWindows {
  _ApplicationDataPaths(this.directory);
  final Directory directory;

  @override
  Future<String?> getApplicationSupportPath() async => directory.path;
}

class _FilePreferencesStore extends SharedPreferencesStorePlatform {
  _FilePreferencesStore(this.file);
  final File file;
  Future<void> _pending = Future.value();
  int _writeSeq = 0;

  Future<T> _serialize<T>(Future<T> Function() action) {
    final operation = _pending.then((_) => action());
    _pending = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return operation;
  }

  bool _isTransientWindowsRenameLock(FileSystemException e) {
    if (!Platform.isWindows) return false;
    final code = e.osError?.errorCode;
    return code == 5 || code == 32;
  }

  Future<void> _renameWithRetry(File source, String targetPath) async {
    const delaysMs = [15, 30, 60, 120, 240];
    for (var attempt = 0; ; attempt++) {
      try {
        await source.rename(targetPath);
        return;
      } on FileSystemException catch (e) {
        if (!_isTransientWindowsRenameLock(e) || attempt >= delaysMs.length) {
          rethrow;
        }
        await Future<void>.delayed(Duration(milliseconds: delaysMs[attempt]));
      }
    }
  }

  Future<void> _writeAtomic(Map<String, Object> values) async {
    await file.parent.create(recursive: true);
    final temp = File(
      '${file.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.${++_writeSeq}.tmp',
    );
    try {
      await temp.writeAsString(jsonEncode(values), flush: true);
      await _renameWithRetry(temp, file.path);
    } catch (_) {
      try {
        if (await temp.exists()) {
          await temp.delete();
        }
      } catch (_) {}
      rethrow;
    }
  }

  bool _isValidFlutterPreferenceValue(Object value) {
    if (value is bool || value is int || value is double || value is String) {
      return true;
    }
    if (value is List) {
      return value.every((item) => item is String);
    }
    return false;
  }

  Future<void> _quarantineCorruptFile(Map<String, Object> recovered) async {
    final stamp = DateTime.now().toUtc().microsecondsSinceEpoch;
    var backup = File('${file.path}.corrupt-$stamp.bak');
    var suffix = 1;
    while (await backup.exists()) {
      backup = File('${file.path}.corrupt-$stamp-$suffix.bak');
      suffix++;
    }
    try {
      await _renameWithRetry(file, backup.path);
    } on FileSystemException {
      final bytes = await file.readAsBytes();
      await backup.writeAsBytes(bytes, flush: true);
    }
    await _writeAtomic(recovered);
  }

  Future<Map<String, Object>> _readOrRecover() async {
    if (!await file.exists()) {
      return {};
    }
    try {
      final bytes = await file.readAsBytes();
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) {
        throw const FormatException('Preferences root is not a JSON object');
      }
      final values = <String, Object>{};
      var invalid = false;
      for (final entry in decoded.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is! String ||
            value == null ||
            key.startsWith('flutter.') &&
                !_isValidFlutterPreferenceValue(value)) {
          invalid = true;
          continue;
        }
        values[key] = value;
      }
      // A single malformed setting must not reset valid opt-outs or other keys.
      if (invalid) await _quarantineCorruptFile(values);
      return values;
    } on FormatException {
      await _quarantineCorruptFile({});
      return {};
    }
  }

  Future<bool> _change(void Function(Map<String, Object>) change) =>
      _serialize(() async {
        final values = await _readOrRecover();
        change(values);
        await _writeAtomic(values);
        return true;
      });

  @override
  Future<Map<String, Object>> getAll() => _serialize(() async {
    final values = await _readOrRecover();
    values.removeWhere((key, _) => !key.startsWith('flutter.'));
    return values;
  });

  @override
  Future<bool> remove(String key) => _change((values) => values.remove(key));
  @override
  Future<bool> setValue(String valueType, String key, Object value) =>
      _change((values) => values[key] = value);
  @override
  Future<bool> clear() => _change(
    (values) => values.removeWhere((key, _) => key.startsWith('flutter.')),
  );
}
