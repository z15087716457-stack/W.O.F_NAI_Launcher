import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// Summary of files and bytes removed during draft-backup maintenance or clearing.
class DraftBackupCleanResult {
  const DraftBackupCleanResult({
    this.deletedSnapshots = 0,
    this.deletedMedia = 0,
    this.freedBytes = 0,
  });

  final int deletedSnapshots;
  final int deletedMedia;
  final int freedBytes;

  int get totalDeleted => deletedSnapshots + deletedMedia;
}

/// A v2 manifest retains the original draft shape; only the listed media fields
/// refer to sibling content-addressed files. Legacy JSON remains standalone.
///
/// Writes automatically enforce bounded retention ([defaultMaxSnapshots] and
/// [defaultMaxAge]) and garbage-collect unreferenced blobs under `media/`.
class GenerationDraftBackup {
  static const directoryName = 'draft-backups';
  static const _mediaDirectoryName = 'media';
  static const _format = 'generation-draft-v2';
  static const defaultMaxSnapshots = 50;
  static const defaultMaxAge = Duration(days: 7);
  static const _staleTmpAge = Duration(hours: 1);

  static final _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');
  static final _timestampSuffixPattern = RegExp(r'-(\d{13,19})\.json$');

  static Iterable<(Map<String, dynamic>, String)> _media(
    Map<String, dynamic> draft,
  ) sync* {
    if (draft.containsKey('sourceImage')) yield (draft, 'sourceImage');
    if (draft.containsKey('maskImage')) yield (draft, 'maskImage');
    final vibes = draft['vibes'];
    if (vibes is List) {
      for (final vibe in vibes.whereType<Map<String, dynamic>>()) {
        for (final key in ['rawImageData', 'thumbnail', 'vibeEncoding']) {
          if (vibe.containsKey(key)) yield (vibe, key);
        }
      }
    }
    final precise = draft['precise'];
    if (precise is List) {
      for (final ref in precise.whereType<Map<String, dynamic>>()) {
        if (ref.containsKey('image')) yield (ref, 'image');
      }
    }
    final workflow = draft['workflow'];
    if (workflow is Map<String, dynamic> &&
        workflow.containsKey('temporaryEnhanceSource')) {
      yield (workflow, 'temporaryEnhanceSource');
    }
  }

  static Uint8List? _extractMediaBytes(String key, Object? value) {
    if (value == null) return null;
    if (key == 'vibeEncoding') {
      if (value is String && value.isNotEmpty) {
        return Uint8List.fromList(utf8.encode(value));
      }
      return null;
    }
    if (value is Uint8List) return value;
    if (value is String) {
      if (value.isEmpty) return Uint8List(0);
      try {
        final decoded = base64Decode(value);
        // Require round-trip exact match so plain marker strings are never
        // mistaken for base64 image payloads.
        if (base64Encode(decoded) == value) return decoded;
      } on FormatException {
        return null;
      }
    }
    return null;
  }

  static bool _hasExtractableMedia(Map<String, dynamic> draft) {
    for (final (map, key) in _media(draft)) {
      if (_extractMediaBytes(key, map[key]) != null) return true;
    }
    return false;
  }

  static int _uniqueStamp(Directory directory, String prefix, DateTime clock) {
    var stamp = clock.microsecondsSinceEpoch;
    while (File(p.join(directory.path, '$prefix-$stamp.json')).existsSync()) {
      stamp++;
    }
    return stamp;
  }

  static File write(
    Directory directory,
    Map<String, dynamic> draft, {
    String prefix = 'before-generation',
    int? maxSnapshots = defaultMaxSnapshots,
    Duration? maxAge = defaultMaxAge,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final objects = Directory(p.join(directory.path, _mediaDirectoryName));
    objects.createSync(recursive: true);
    final stamp = _uniqueStamp(directory, prefix, clock);
    for (final (map, key) in _media(draft)) {
      final bytes = _extractMediaBytes(key, map[key]);
      if (bytes == null) continue;
      final digest = sha256.convert(bytes).toString();
      final file = File(p.join(objects.path, digest));
      if (!file.existsSync()) {
        final pending = File('${file.path}.$stamp.tmp');
        pending.writeAsBytesSync(bytes, flush: true);
        pending.renameSync(file.path);
      }
      map[key] = digest;
    }
    final manifest = File(p.join(directory.path, '$prefix-$stamp.json'));
    final pending = File('${manifest.path}.tmp');
    pending.writeAsStringSync(
      jsonEncode({'format': _format, 'draft': draft}),
      flush: true,
    );
    final written = pending.renameSync(manifest.path);
    if (maxSnapshots != null || maxAge != null) {
      prune(
        directory,
        maxSnapshots: maxSnapshots,
        maxAge: maxAge,
        now: clock,
        keepPaths: {written.path},
      );
    }
    return written;
  }

  /// Writes a pre-serialized JSON snapshot into [directory].
  ///
  /// When the JSON contains deduplicatable media payloads (e.g. base64 images
  /// from the viewer or reference targets), they are automatically stored in
  /// `media/` as a v2 manifest; otherwise the JSON is written verbatim. Always
  /// enforces bounded retention afterward.
  static File writeJsonText(
    Directory directory, {
    required String prefix,
    required String snapshot,
    int? maxSnapshots = defaultMaxSnapshots,
    Duration? maxAge = defaultMaxAge,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    try {
      final decoded = jsonDecode(snapshot);
      if (decoded is Map<String, dynamic> &&
          !decoded.containsKey('format') &&
          _hasExtractableMedia(decoded)) {
        return write(
          directory,
          decoded,
          prefix: prefix,
          maxSnapshots: maxSnapshots,
          maxAge: maxAge,
          now: clock,
        );
      }
    } on FormatException {
      // Non-JSON payloads fall through to atomic raw text persistence.
    }
    directory.createSync(recursive: true);
    final stamp = _uniqueStamp(directory, prefix, clock);
    final file = File(p.join(directory.path, '$prefix-$stamp.json'));
    final pending = File('${file.path}.tmp');
    pending.writeAsStringSync(snapshot, flush: true);
    final written = pending.renameSync(file.path);
    if (maxSnapshots != null || maxAge != null) {
      prune(
        directory,
        maxSnapshots: maxSnapshots,
        maxAge: maxAge,
        now: clock,
        keepPaths: {written.path},
      );
    }
    return written;
  }

  /// Expands either version into the original self-contained JSON structure.
  static Map<String, dynamic> read(File file) {
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    if (!json.containsKey('format')) return json;
    if (json['format'] != _format) {
      throw const FormatException('Unknown draft backup format');
    }
    final draft = json['draft'] as Map<String, dynamic>;
    for (final (map, key) in _media(draft)) {
      final digest = map[key] as String?;
      if (digest == null || digest.isEmpty) continue;
      if (!_sha256Pattern.hasMatch(digest)) {
        throw const FormatException('Invalid media reference');
      }
      final bytes = File(
        p.join(file.parent.path, _mediaDirectoryName, digest),
      ).readAsBytesSync();
      if (sha256.convert(bytes).toString() != digest) {
        throw const FormatException('Damaged backup media');
      }
      map[key] = key == 'vibeEncoding'
          ? utf8.decode(bytes)
          : base64Encode(bytes);
    }
    return draft;
  }

  static int _snapshotOrderUs(File file, FileStat stat) {
    final match = _timestampSuffixPattern.firstMatch(p.basename(file.path));
    if (match != null) {
      final parsed = int.tryParse(match.group(1)!);
      if (parsed != null) {
        // Normalize millisecond timestamps to microseconds if ever present.
        return parsed < 100000000000000 ? parsed * 1000 : parsed;
      }
    }
    return stat.modified.microsecondsSinceEpoch;
  }

  static bool _isSamePath(String a, String b) =>
      p.equals(p.normalize(p.absolute(a)), p.normalize(p.absolute(b)));

  /// Prunes old snapshots beyond [maxSnapshots] or [maxAge] and deletes
  /// unreferenced files inside `media/`.
  static DraftBackupCleanResult prune(
    Directory directory, {
    int? maxSnapshots = defaultMaxSnapshots,
    Duration? maxAge = defaultMaxAge,
    DateTime? now,
    Set<String> keepPaths = const {},
  }) {
    if (!directory.existsSync()) return const DraftBackupCleanResult();
    final clock = now ?? DateTime.now();
    final cutoff = maxAge == null ? null : clock.subtract(maxAge);
    final staleTmpCutoff = clock.subtract(_staleTmpAge);

    var deletedSnapshots = 0;
    var deletedMedia = 0;
    var freedBytes = 0;

    final entries = <({File file, FileStat stat, int orderUs})>[];
    List<FileSystemEntity> listed;
    try {
      listed = directory.listSync(followLinks: false);
    } on FileSystemException {
      return const DraftBackupCleanResult();
    }

    for (final entity in listed) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      final FileStat stat;
      try {
        stat = entity.statSync();
      } on FileSystemException {
        continue;
      }
      if (name.endsWith('.tmp')) {
        if (stat.modified.isBefore(staleTmpCutoff)) {
          try {
            entity.deleteSync();
            freedBytes += stat.size;
          } on FileSystemException {
            // Ignore locked temp files.
          }
        }
        continue;
      }
      if (!name.endsWith('.json')) continue;
      entries.add((
        file: entity,
        stat: stat,
        orderUs: _snapshotOrderUs(entity, stat),
      ));
    }

    entries.sort((a, b) => b.orderUs.compareTo(a.orderUs));

    final kept = <File>[];
    for (final entry in entries) {
      final pinned = keepPaths.any((kp) => _isSamePath(kp, entry.file.path));
      final overCount = maxSnapshots != null && kept.length >= maxSnapshots;
      final expired = cutoff != null && entry.stat.modified.isBefore(cutoff);
      if (!pinned && (overCount || expired)) {
        try {
          entry.file.deleteSync();
          deletedSnapshots++;
          freedBytes += entry.stat.size;
        } on FileSystemException {
          kept.add(entry.file);
        }
      } else {
        kept.add(entry.file);
      }
    }

    final mediaDir = Directory(p.join(directory.path, _mediaDirectoryName));
    if (mediaDir.existsSync()) {
      final referenced = <String>{};
      var gcSafe = true;
      for (final manifest in kept) {
        try {
          final decoded = jsonDecode(manifest.readAsStringSync());
          if (decoded is Map<String, dynamic> && decoded['format'] == _format) {
            final draft = decoded['draft'];
            if (draft is Map<String, dynamic>) {
              for (final (map, key) in _media(draft)) {
                final digest = map[key];
                if (digest is String && _sha256Pattern.hasMatch(digest)) {
                  referenced.add(digest);
                }
              }
            }
          }
        } catch (_) {
          // If any retained manifest cannot be parsed, skip media GC rather
          // than risking deletion of a referenced blob.
          gcSafe = false;
          break;
        }
      }
      if (gcSafe) {
        List<FileSystemEntity> blobs;
        try {
          blobs = mediaDir.listSync(followLinks: false);
        } on FileSystemException {
          blobs = const [];
        }
        for (final entity in blobs) {
          if (entity is! File) continue;
          final name = p.basename(entity.path);
          final FileStat stat;
          try {
            stat = entity.statSync();
          } on FileSystemException {
            continue;
          }
          if (name.endsWith('.tmp')) {
            if (stat.modified.isBefore(staleTmpCutoff)) {
              try {
                entity.deleteSync();
                deletedMedia++;
                freedBytes += stat.size;
              } on FileSystemException {
                // Ignore locked temp files.
              }
            }
            continue;
          }
          if (!referenced.contains(name)) {
            try {
              entity.deleteSync();
              deletedMedia++;
              freedBytes += stat.size;
            } on FileSystemException {
              // Ignore locked media blobs.
            }
          }
        }
      }
    }

    return DraftBackupCleanResult(
      deletedSnapshots: deletedSnapshots,
      deletedMedia: deletedMedia,
      freedBytes: freedBytes,
    );
  }

  /// Removes all draft backup manifests, stale temporary files, and stored
  /// media blobs inside [directory]. Safe to call when [directory] is absent.
  static DraftBackupCleanResult clear(Directory directory) {
    if (!directory.existsSync()) return const DraftBackupCleanResult();
    var deletedSnapshots = 0;
    var deletedMedia = 0;
    var freedBytes = 0;

    List<FileSystemEntity> listed;
    try {
      listed = directory.listSync(followLinks: false);
    } on FileSystemException {
      return const DraftBackupCleanResult();
    }

    for (final entity in listed) {
      if (entity is File) {
        final size = _safeSize(entity);
        try {
          entity.deleteSync();
          deletedSnapshots++;
          freedBytes += size;
        } on FileSystemException {
          // Skip files currently locked by another operation.
        }
      } else if (entity is Directory &&
          p.basename(entity.path) == _mediaDirectoryName) {
        List<FileSystemEntity> blobs;
        try {
          blobs = entity.listSync(followLinks: false);
        } on FileSystemException {
          blobs = const [];
        }
        for (final blob in blobs) {
          if (blob is! File) continue;
          final size = _safeSize(blob);
          try {
            blob.deleteSync();
            deletedMedia++;
            freedBytes += size;
          } on FileSystemException {
            // Skip locked media files.
          }
        }
        try {
          if (entity.listSync(followLinks: false).isEmpty) {
            entity.deleteSync();
          }
        } on FileSystemException {
          // Non-empty or locked directory can stay.
        }
      }
    }

    return DraftBackupCleanResult(
      deletedSnapshots: deletedSnapshots,
      deletedMedia: deletedMedia,
      freedBytes: freedBytes,
    );
  }

  static int _safeSize(File file) {
    try {
      return file.lengthSync();
    } on FileSystemException {
      return 0;
    }
  }
}

/// Top-level Isolate trampolines (never capture `this` inside closures).
Future<String> writeDraftBackupInBackground(
  String directoryPath,
  Map<String, dynamic> snapshot, {
  String prefix = 'before-generation',
}) => Isolate.run(
  () => GenerationDraftBackup.write(
    Directory(directoryPath),
    snapshot,
    prefix: prefix,
  ).path,
);

Future<String> writeDraftBackupTextInBackground(
  String directoryPath, {
  required String prefix,
  required String snapshot,
}) => Isolate.run(
  () => GenerationDraftBackup.writeJsonText(
    Directory(directoryPath),
    prefix: prefix,
    snapshot: snapshot,
  ).path,
);

Future<DraftBackupCleanResult> clearDraftBackupsInBackground(
  String directoryPath,
) => Isolate.run(() => GenerationDraftBackup.clear(Directory(directoryPath)));
