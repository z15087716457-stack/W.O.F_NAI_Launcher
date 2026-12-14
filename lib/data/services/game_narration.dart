import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'package:ffi/ffi.dart';
import 'package:synchronized/synchronized.dart';

import 'work_library_service.dart';

typedef _Record = Int32 Function(Pointer<Utf16>, Pointer<Utf16>);

bool _record(String line, String path) {
  final host = DynamicLibrary.executable();
  if (!host.providesSymbol('StudioRecordNarration')) return false;
  final speak = host
      .lookupFunction<_Record, int Function(Pointer<Utf16>, Pointer<Utf16>)>(
        'StudioRecordNarration',
      );
  return using(
    (arena) =>
        speak(
          line.toNativeUtf16(allocator: arena),
          path.toNativeUtf16(allocator: arena),
        ) ==
        1,
  );
}

typedef RecordLine = Future<bool> Function(String text, String output);

/// A recording only becomes reusable after successful synthesis. Failed
/// attempts and partial recordings are never mistaken for finished dialogue.
class GameNarration {
  GameNarration(this.library, {RecordLine? record})
    : record = record ?? _system;
  final WorkLibraryService library;
  final RecordLine record;
  final _lock = Lock();
  static Future<bool> _system(String line, String path) async =>
      Platform.isWindows && await Isolate.run(() => _record(line, path));

  Future<File?> render(String line) => _lock.synchronized(() async {
    if (line.trim().isEmpty) return null;
    final file = library.speechCache(line);
    if (await file.exists()) return file;
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.part');
    final ok = await record(line, temporary.path);
    if (!ok || !await temporary.exists() || await temporary.length() <= 44) {
      if (await temporary.exists()) await temporary.delete();
      return null;
    }
    return temporary.rename(file.path);
  });
}
