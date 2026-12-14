part of 'text_studio_storage_service.dart';

/// One transfer shares a budget across stage, audio and cast. The file format
/// stays unchanged. Only the transfer UI consumes the omissions.
class StoryTransferReport {
  static const _each = 12 * 1024 * 1024;
  static const _total = 40 * 1024 * 1024;
  final unavailable = <String>{};
  int _bytes = 0;

  bool _fits(int n) => n > 0 && n <= _each && _bytes + n <= _total;

  Future<Map<String, String>> _pack(
    Directory dir,
    Iterable<String> names, {
    String prefix = '',
  }) async {
    final files = <String, String>{};
    for (final name in names) {
      final key = '$prefix$name';
      final file = File(p.join(dir.path, name));
      try {
        if (_fits(await file.length())) {
          final bytes = await file.readAsBytes();
          files[key] = base64Encode(bytes);
          _bytes += bytes.length;
          continue;
        }
      } on FileSystemException {
        // A missing image does not discard the story text.
      }
      unavailable.add(key);
    }
    return files;
  }

  Future<int> _restore(
    Object? encoded,
    Future<Directory> Function() resolve, {
    Set<String>? names,
    String prefix = '',
  }) async {
    final files = encoded is Map<String, dynamic>
        ? encoded
        : const <String, dynamic>{};
    Directory? directory;
    var written = 0;
    for (final name in names ?? files.keys) {
      final key = '$prefix$name';
      final value = files[key];
      if (value is String &&
          value.isNotEmpty &&
          value.length <= (_each + 2) ~/ 3 * 4 &&
          !name.contains('..') &&
          RegExp(r'^[a-zA-Z0-9._\-]+$').hasMatch(name)) {
        try {
          final bytes = base64Decode(value);
          if (_fits(bytes.length)) {
            final dir = directory ??= await resolve();
            await File(p.join(dir.path, name)).writeAsBytes(bytes, flush: true);
            _bytes += bytes.length;
            written++;
            continue;
          }
        } on FormatException {
          // Report malformed base64 alongside missing files.
        } on FileSystemException {
          // Other media in this archive are independent.
        }
      }
      unavailable.add(key);
    }
    return written;
  }
}

Set<String> _stageFiles(TextStory story) => {
  for (final item in story.stageBackdrops)
    if (item.fileName.isNotEmpty) p.basename(item.fileName),
  for (final item in story.stageEntities)
    for (final name in item.referencedFileNames)
      if (TextPersona.parseAssetRef(name) == null) p.basename(name),
};
Set<String> _audioFiles(TextStory story) => {
  for (final item in story.customAudioEntries)
    if (item.fileName.isNotEmpty) p.basename(item.fileName),
};
Set<String> _personaFiles(TextPersona persona) =>
    persona.referencedAssetFileNames.map(p.basename).toSet();
Set<String> _castIds(TextStory story) => {
  if (story.personaId case final id? when id.isNotEmpty) id,
  ...story.mountedPersonaIds,
};
