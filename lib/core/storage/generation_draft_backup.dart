import 'dart:async';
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
///
/// All read, write, prune, and clear operations coordinate on a per-directory
/// OS lock file stored outside the backup directory, and background Isolate
/// helpers additionally serialize per directory within the current process.
class GenerationDraftBackup {
  static const directoryName = 'draft-backups';
  static const _mediaDirectoryName = 'media';
  static const _lockDirectoryName = 'wof_nai_draft_backup_locks';
  static const _format = 'generation-draft-v2';
  static const defaultMaxSnapshots = 50;
  static const defaultMaxAge = Duration(days: 7);
  static const _staleTmpAge = Duration(hours: 1);
  static const _lockOpenMaxAttempts = 200;
  static const _lockRetryDelay = Duration(milliseconds: 5);

  static final _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');
  static final _timestampSuffixPattern = RegExp(r'-(\d{13,19})\.json$');
  static int _txNonce = 0;

  static int _nextTxNonce() => ++_txNonce;

  static String _canonicalDirectoryKey(Directory directory) {
    var current = p.normalize(p.absolute(directory.path));
    final trailing = <String>[];
    while (true) {
      if (FileSystemEntity.typeSync(current) != FileSystemEntityType.notFound) {
        try {
          current = Directory(current).resolveSymbolicLinksSync();
        } on FileSystemException {
          // Fall back to normalized absolute path if symlink resolution fails.
        }
        break;
      }
      final parent = p.dirname(current);
      if (parent == current) break;
      trailing.add(p.basename(current));
      current = parent;
    }
    final resolved = trailing.isEmpty
        ? current
        : p.joinAll(<String>[current, ...trailing.reversed]);
    final normalized = p.normalize(resolved);
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }

  static File _lockFileForKey(String canonicalKey) {
    final digest = sha256.convert(utf8.encode(canonicalKey)).toString();
    final lockDir = Directory(
      p.join(Directory.systemTemp.path, _lockDirectoryName),
    );
    if (!lockDir.existsSync()) {
      try {
        lockDir.createSync(recursive: true);
      } on FileSystemException {
        if (!lockDir.existsSync()) rethrow;
      }
    }
    return File(p.join(lockDir.path, '$digest.lock'));
  }

  static RandomAccessFile _openLockFileSync(File lockFile) {
    FileSystemException? lastError;
    for (var attempt = 0; attempt < _lockOpenMaxAttempts; attempt++) {
      try {
        return lockFile.openSync(mode: FileMode.append);
      } on FileSystemException catch (error) {
        lastError = error;
        if (attempt + 1 < _lockOpenMaxAttempts) {
          sleep(_lockRetryDelay);
        }
      }
    }
    throw lastError!;
  }

  static T _withDirectoryLock<T>(
    Directory directory, {
    required bool exclusive,
    required T Function() action,
  }) {
    final key = _canonicalDirectoryKey(directory);
    final lockFile = _lockFileForKey(key);
    final handle = _openLockFileSync(lockFile);
    try {
      handle.lockSync(
        exclusive ? FileLock.blockingExclusive : FileLock.blockingShared,
      );
      try {
        return action();
      } finally {
        try {
          handle.unlockSync();
        } on FileSystemException {
          // Closing the handle also releases the OS lock.
        }
      }
    } finally {
      handle.closeSync();
    }
  }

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

  static Map<String, dynamic> _cloneDraftForRewrite(
    Map<String, dynamic> draft,
  ) {
    final copy = Map<String, dynamic>.of(draft);
    final vibes = draft['vibes'];
    if (vibes is List) {
      copy['vibes'] = [
        for (final item in vibes)
          item is Map<String, dynamic> ? Map<String, dynamic>.of(item) : item,
      ];
    }
    final precise = draft['precise'];
    if (precise is List) {
      copy['precise'] = [
        for (final item in precise)
          item is Map<String, dynamic> ? Map<String, dynamic>.of(item) : item,
      ];
    }
    final workflow = draft['workflow'];
    if (workflow is Map<String, dynamic>) {
      copy['workflow'] = Map<String, dynamic>.of(workflow);
    }
    return copy;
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

  static bool _isValidMediaBlob(
    File file,
    String expectedDigest,
    int expectedLength,
  ) {
    try {
      if (file.lengthSync() != expectedLength) return false;
      final existingBytes = file.readAsBytesSync();
      return sha256.convert(existingBytes).toString() == expectedDigest;
    } on FileSystemException {
      return false;
    }
  }

  static int _uniqueStamp(Directory directory, String prefix, DateTime clock) {
    var stamp = clock.microsecondsSinceEpoch;
    while (FileSystemEntity.typeSync(
          p.join(directory.path, '$prefix-$stamp.json'),
          followLinks: false,
        ) !=
        FileSystemEntityType.notFound) {
      stamp++;
    }
    return stamp;
  }

  static void _tryDeleteFile(File file) {
    try {
      if (file.existsSync()) {
        file.deleteSync();
      }
    } on FileSystemException {
      // Best-effort cleanup during rollback.
    }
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
    return _withDirectoryLock(
      directory,
      exclusive: true,
      action: () => _writeLocked(
        directory,
        draft,
        prefix: prefix,
        maxSnapshots: maxSnapshots,
        maxAge: maxAge,
        clock: clock,
      ),
    );
  }

  static File _writeLocked(
    Directory directory,
    Map<String, dynamic> draft, {
    required String prefix,
    required int? maxSnapshots,
    required Duration? maxAge,
    required DateTime clock,
  }) {
    final objects = Directory(p.join(directory.path, _mediaDirectoryName));
    objects.createSync(recursive: true);
    final stamp = _uniqueStamp(directory, prefix, clock);
    final txToken = '$stamp.$pid.${_nextTxNonce()}';
    final rewrittenDraft = _cloneDraftForRewrite(draft);

    final stagedMedia =
        <String, ({File tmpFile, File targetFile, bool existedBefore})>{};
    final committedNewMedia = <File>[];
    final manifest = File(p.join(directory.path, '$prefix-$stamp.json'));
    final manifestTmp = File('${manifest.path}.$txToken.tmp');
    final pendingTmpFiles = <File>[manifestTmp];
    var committed = false;

    late final File written;
    try {
      for (final (map, key) in _media(rewrittenDraft)) {
        final bytes = _extractMediaBytes(key, map[key]);
        if (bytes == null) continue;
        final digest = sha256.convert(bytes).toString();
        map[key] = digest;
        if (stagedMedia.containsKey(digest)) continue;
        final targetFile = File(p.join(objects.path, digest));
        final existedBefore = targetFile.existsSync();
        if (existedBefore &&
            _isValidMediaBlob(targetFile, digest, bytes.length)) {
          continue;
        }
        final tmpFile = File('${targetFile.path}.$txToken.tmp');
        pendingTmpFiles.add(tmpFile);
        tmpFile.writeAsBytesSync(bytes, flush: true);
        stagedMedia[digest] = (
          tmpFile: tmpFile,
          targetFile: targetFile,
          existedBefore: existedBefore,
        );
      }

      manifestTmp.writeAsStringSync(
        jsonEncode({'format': _format, 'draft': rewrittenDraft}),
        flush: true,
      );

      for (final entry in stagedMedia.values) {
        entry.tmpFile.renameSync(entry.targetFile.path);
        if (!entry.existedBefore) {
          committedNewMedia.add(entry.targetFile);
        }
      }
      written = manifestTmp.renameSync(manifest.path);
      committed = true;
    } catch (_) {
      if (!committed) {
        for (final tmpFile in pendingTmpFiles) {
          _tryDeleteFile(tmpFile);
        }
        if (committedNewMedia.isNotEmpty) {
          final referenced = _collectReferencedDigestsFromDirectory(directory);
          for (final file in committedNewMedia) {
            final digest = p.basename(file.path);
            if (referenced != null && !referenced.contains(digest)) {
              _tryDeleteFile(file);
            }
          }
        }
      }
      rethrow;
    }

    if (maxSnapshots != null || maxAge != null) {
      _pruneLocked(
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
    Map<String, dynamic>? extractableDraft;
    try {
      final decoded = jsonDecode(snapshot);
      if (decoded is Map<String, dynamic> &&
          !decoded.containsKey('format') &&
          _hasExtractableMedia(decoded)) {
        extractableDraft = decoded;
      }
    } on FormatException {
      // Non-JSON payloads fall through to atomic raw text persistence.
    }

    return _withDirectoryLock(
      directory,
      exclusive: true,
      action: () {
        if (extractableDraft != null) {
          return _writeLocked(
            directory,
            extractableDraft,
            prefix: prefix,
            maxSnapshots: maxSnapshots,
            maxAge: maxAge,
            clock: clock,
          );
        }
        directory.createSync(recursive: true);
        final stamp = _uniqueStamp(directory, prefix, clock);
        final txToken = '$stamp.$pid.${_nextTxNonce()}';
        final file = File(p.join(directory.path, '$prefix-$stamp.json'));
        final pending = File('${file.path}.$txToken.tmp');
        late final File written;
        try {
          pending.writeAsStringSync(snapshot, flush: true);
          written = pending.renameSync(file.path);
        } catch (_) {
          _tryDeleteFile(pending);
          rethrow;
        }
        if (maxSnapshots != null || maxAge != null) {
          _pruneLocked(
            directory,
            maxSnapshots: maxSnapshots,
            maxAge: maxAge,
            now: clock,
            keepPaths: {written.path},
          );
        }
        return written;
      },
    );
  }

  /// Expands either version into the original self-contained JSON structure.
  static Map<String, dynamic> read(File file) {
    return _withDirectoryLock(
      file.parent,
      exclusive: false,
      action: () => _readLocked(file),
    );
  }

  static Map<String, dynamic> _readLocked(File file) {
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

  /// Returns the set of media digests referenced by [manifests], or `null` if
  /// any manifest cannot be read or parsed (in which case callers must skip
  /// deleting media blobs to avoid losing referenced data).
  static Set<String>? _collectReferencedDigests(Iterable<File> manifests) {
    final referenced = <String>{};
    for (final manifest in manifests) {
      try {
        final decoded = jsonDecode(manifest.readAsStringSync());
        if (decoded is Map<String, dynamic> && decoded['format'] == _format) {
          final draft = decoded['draft'];
          if (draft is! Map<String, dynamic>) return null;
          for (final (map, key) in _media(draft)) {
            final digest = map[key];
            if (digest is String && _sha256Pattern.hasMatch(digest)) {
              referenced.add(digest);
            }
          }
        }
      } catch (_) {
        return null;
      }
    }
    return referenced;
  }

  static Set<String>? _collectReferencedDigestsFromDirectory(
    Directory directory,
  ) {
    if (!directory.existsSync()) return const <String>{};
    try {
      final manifests = directory
          .listSync(followLinks: false)
          .whereType<File>()
          .where((file) => p.basename(file.path).endsWith('.json'));
      return _collectReferencedDigests(manifests);
    } on FileSystemException {
      return null;
    }
  }

  /// Prunes old snapshots beyond [maxSnapshots] or [maxAge] and deletes
  /// unreferenced files inside `media/`.
  static DraftBackupCleanResult prune(
    Directory directory, {
    int? maxSnapshots = defaultMaxSnapshots,
    Duration? maxAge = defaultMaxAge,
    DateTime? now,
    Set<String> keepPaths = const {},
  }) {
    return _withDirectoryLock(
      directory,
      exclusive: true,
      action: () => _pruneLocked(
        directory,
        maxSnapshots: maxSnapshots,
        maxAge: maxAge,
        now: now,
        keepPaths: keepPaths,
      ),
    );
  }

  static DraftBackupCleanResult _pruneLocked(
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
    var hasActiveTmp = false;

    final entries = <({File file, FileStat stat, int orderUs})>[];
    final List<FileSystemEntity> listed;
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
        } else {
          hasActiveTmp = true;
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

    entries.sort((a, b) {
      final byOrder = b.orderUs.compareTo(a.orderUs);
      if (byOrder != 0) return byOrder;
      final byModified = b.stat.modified.compareTo(a.stat.modified);
      if (byModified != 0) return byModified;
      return b.file.path.compareTo(a.file.path);
    });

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
      List<FileSystemEntity> blobs;
      try {
        blobs = mediaDir.listSync(followLinks: false);
      } on FileSystemException {
        blobs = const [];
      }

      final candidateBlobs = <({File file, String name, int size})>[];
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
          } else {
            hasActiveTmp = true;
          }
          continue;
        }
        if (_sha256Pattern.hasMatch(name)) {
          candidateBlobs.add((file: entity, name: name, size: stat.size));
        }
      }

      if (!hasActiveTmp && candidateBlobs.isNotEmpty) {
        final referenced = _collectReferencedDigests(kept);
        if (referenced != null) {
          for (final blob in candidateBlobs) {
            if (!referenced.contains(blob.name)) {
              try {
                blob.file.deleteSync();
                deletedMedia++;
                freedBytes += blob.size;
              } on FileSystemException {
                // Ignore locked media blobs.
              }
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
    return _withDirectoryLock(
      directory,
      exclusive: true,
      action: () => _clearLocked(directory),
    );
  }

  static DraftBackupCleanResult _clearLocked(Directory directory) {
    if (!directory.existsSync()) return const DraftBackupCleanResult();
    var deletedSnapshots = 0;
    var deletedMedia = 0;
    var freedBytes = 0;
    final retainedManifests = <File>[];
    var hasLockedTmp = false;

    final List<FileSystemEntity> listed;
    try {
      listed = directory.listSync(followLinks: false);
    } on FileSystemException {
      return const DraftBackupCleanResult();
    }

    Directory? mediaDir;
    for (final entity in listed) {
      if (entity is File) {
        final name = p.basename(entity.path);
        if (!name.endsWith('.json') && !name.endsWith('.tmp')) continue;
        final size = _safeSize(entity);
        try {
          entity.deleteSync();
          deletedSnapshots++;
          freedBytes += size;
        } on FileSystemException {
          final name = p.basename(entity.path);
          if (name.endsWith('.json')) {
            retainedManifests.add(entity);
          } else if (name.endsWith('.tmp')) {
            hasLockedTmp = true;
          }
        }
      } else if (entity is Directory &&
          p.basename(entity.path) == _mediaDirectoryName) {
        mediaDir = entity;
      }
    }

    if (mediaDir != null) {
      List<FileSystemEntity> blobs;
      try {
        blobs = mediaDir.listSync(followLinks: false);
      } on FileSystemException {
        blobs = const [];
      }
      final Set<String>? protectedDigests = hasLockedTmp
          ? null
          : retainedManifests.isEmpty
          ? const <String>{}
          : _collectReferencedDigests(retainedManifests);
      for (final blob in blobs) {
        if (blob is! File) continue;
        final name = p.basename(blob.path);
        if (!name.endsWith('.tmp')) {
          if (!_sha256Pattern.hasMatch(name) ||
              protectedDigests == null ||
              protectedDigests.contains(name)) {
            continue;
          }
        }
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
        if (mediaDir.listSync(followLinks: false).isEmpty) {
          mediaDir.deleteSync();
        }
      } on FileSystemException {
        // Non-empty or locked directory can stay.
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

final Map<String, Future<void>> _inProcessDirectoryQueues =
    <String, Future<void>>{};

Future<T> _enqueueDirectoryTask<T>(
  String directoryPath,
  Future<T> Function() task,
) {
  // Resolve symlinks only inside the worker holding the filesystem lock.
  final path = p.normalize(p.absolute(directoryPath));
  final key = Platform.isWindows ? path.toLowerCase() : path;
  final previous = _inProcessDirectoryQueues[key] ?? Future<void>.value();
  final done = Completer<void>();
  final tail = done.future;
  _inProcessDirectoryQueues[key] = tail;

  Future<T> run() async {
    try {
      await previous;
      return await task();
    } finally {
      if (!done.isCompleted) {
        done.complete();
      }
      if (identical(_inProcessDirectoryQueues[key], tail)) {
        _inProcessDirectoryQueues.remove(key);
      }
    }
  }

  return run();
}

/// Top-level Isolate trampolines (never capture `this` inside closures).
Future<String> writeDraftBackupInBackground(
  String directoryPath,
  Map<String, dynamic> snapshot, {
  String prefix = 'before-generation',
}) => _enqueueDirectoryTask(
  directoryPath,
  () => Isolate.run(
    () => GenerationDraftBackup.write(
      Directory(directoryPath),
      snapshot,
      prefix: prefix,
    ).path,
  ),
);

Future<String> writeDraftBackupTextInBackground(
  String directoryPath, {
  required String prefix,
  required String snapshot,
}) => _enqueueDirectoryTask(
  directoryPath,
  () => Isolate.run(
    () => GenerationDraftBackup.writeJsonText(
      Directory(directoryPath),
      prefix: prefix,
      snapshot: snapshot,
    ).path,
  ),
);

Future<DraftBackupCleanResult> clearDraftBackupsInBackground(
  String directoryPath,
) => _enqueueDirectoryTask(
  directoryPath,
  () =>
      Isolate.run(() => GenerationDraftBackup.clear(Directory(directoryPath))),
);
