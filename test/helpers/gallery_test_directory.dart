import 'dart:io';

Future<void> deleteGalleryTestDirectory(Directory tempDir) async {
  // SQLite FFI may still be closing an evicted connection on Windows.
  for (var attempt = 0; ; attempt++) {
    try {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
      break;
    } on FileSystemException catch (e) {
      if (!Platform.isWindows || e.osError?.errorCode != 32 || attempt >= 9) {
        rethrow;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}
