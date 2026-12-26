import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:nai_launcher/core/utils/app_support_directory.dart';

typedef ShareImagePrepareFunction =
    Future<SanitizedShareImage> Function(
      Uint8List bytes, {
      required String fileName,
      required bool stripMetadata,
    });
typedef ShareImageWriteTempFileFunction =
    Future<File> Function(SanitizedShareImage image);
typedef ShareImageWritePreparedFileFunction =
    Future<File> Function(String cacheKey, SanitizedShareImage image);

class SanitizedShareImage {
  const SanitizedShareImage({
    required this.bytes,
    required this.fileName,
    required this.mimeType,
  });

  final Uint8List bytes;
  final String fileName;
  final String mimeType;
}

class ImageSanitizeException implements Exception {
  const ImageSanitizeException(this.message);

  final String message;

  @override
  String toString() => 'ImageSanitizeException: $message';
}

/// Tracks temporary share files that may still be read by an active OS drag
/// session or drop target so cache disposal never deletes them prematurely.
class ShareTempFileLeaseRegistry {
  ShareTempFileLeaseRegistry({
    this.completedGracePeriod = const Duration(seconds: 30),
  });

  static final ShareTempFileLeaseRegistry instance =
      ShareTempFileLeaseRegistry();

  Duration completedGracePeriod;

  final Map<String, _TrackedTempFile> _entries = {};

  ShareTempFileLease acquire(File file, {bool deleteOnRelease = false}) {
    final key = _pathKey(file.path);
    final entry = _entries.putIfAbsent(key, () => _TrackedTempFile(file));
    entry.file = file;
    entry.activeLeases++;
    if (deleteOnRelease) {
      entry.pendingDelete = true;
    }
    // A new drag must not cancel the previous recipient’s read window.
    return ShareTempFileLease._(this, key);
  }

  /// Deletes [file] immediately if no active drag session or post-drop grace
  /// window holds it; otherwise marks it for deletion once safe.
  Future<void> requestDelete(File file) async {
    final key = _pathKey(file.path);
    final entry = _entries[key];
    if (entry == null) {
      await _deleteFileQuietly(file);
      return;
    }
    entry.pendingDelete = true;
    if (entry.activeLeases == 0 && entry.graceTimer == null) {
      _entries.remove(key);
      await _deleteFileQuietly(entry.file);
    }
  }

  bool isHeld(String filePath) {
    final entry = _entries[_pathKey(filePath)];
    if (entry == null) return false;
    return entry.activeLeases > 0 || entry.graceTimer != null;
  }

  @visibleForTesting
  int activeLeaseCount(String filePath) =>
      _entries[_pathKey(filePath)]?.activeLeases ?? 0;

  @visibleForTesting
  bool hasPendingGraceTimer(String filePath) =>
      _entries[_pathKey(filePath)]?.graceTimer != null;

  @visibleForTesting
  Future<void> flushCompletedForTest() async {
    final ready = <File>[];
    final toRemove = <String>[];
    for (final mapEntry in _entries.entries) {
      final entry = mapEntry.value;
      if (entry.activeLeases == 0) {
        entry.graceTimer?.cancel();
        entry.graceTimer = null;
        if (entry.pendingDelete) {
          ready.add(entry.file);
        }
        toRemove.add(mapEntry.key);
      }
    }
    for (final key in toRemove) {
      _entries.remove(key);
    }
    for (final file in ready) {
      await _deleteFileQuietly(file);
    }
  }

  Future<void> _release(
    String key, {
    required bool immediately,
    Duration? gracePeriod,
  }) async {
    final entry = _entries[key];
    if (entry == null) return;
    entry.activeLeases--;
    Future<void> finishIfIdle() async {
      if (!identical(_entries[key], entry) ||
          entry.activeLeases > 0 ||
          entry.graceTimer != null) {
        return;
      }
      _entries.remove(key);
      if (entry.pendingDelete) {
        await _deleteFileQuietly(entry.file);
      }
    }

    final delay = gracePeriod ?? completedGracePeriod;
    if (!immediately && delay > Duration.zero) {
      entry.graceTimer?.cancel();
      entry.graceTimer = Timer(delay, () {
        entry.graceTimer = null;
        unawaited(finishIfIdle());
      });
    } else {
      await finishIfIdle();
    }
  }

  static String _pathKey(String path) =>
      Platform.isWindows ? p.normalize(path).toLowerCase() : p.normalize(path);

  static Future<void> _deleteFileQuietly(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Ignore cleanup failures in temp directory.
    }
  }
}

class ShareTempFileLease {
  ShareTempFileLease._(this._registry, this._key);

  final ShareTempFileLeaseRegistry _registry;
  final String _key;
  bool _released = false;

  Future<void> release({
    bool immediately = false,
    Duration? gracePeriod,
  }) async {
    if (_released) return;
    _released = true;
    await _registry._release(
      _key,
      immediately: immediately,
      gracePeriod: gracePeriod,
    );
  }
}

class _TrackedTempFile {
  _TrackedTempFile(this.file);

  File file;
  int activeLeases = 0;
  bool pendingDelete = false;
  Timer? graceTimer;
}

class ShareImageTransferCache {
  ShareImageTransferCache({
    required this.imageBytes,
    required this.fileName,
    this.sourceFilePath,
    ShareImagePrepareFunction? prepareImage,
    ShareImageWriteTempFileFunction? writeTempFile,
    ShareTempFileLeaseRegistry? leaseRegistry,
  }) : _prepareImage =
           prepareImage ?? ImageShareSanitizer.prepareForCopyOrDragInBackground,
       _writeTempFile = writeTempFile ?? ImageShareSanitizer.writeTempShareFile,
       _leaseRegistry = leaseRegistry ?? ShareTempFileLeaseRegistry.instance;

  final Uint8List imageBytes;
  final String fileName;
  final String? sourceFilePath;
  final ShareImagePrepareFunction _prepareImage;
  final ShareImageWriteTempFileFunction _writeTempFile;
  final ShareTempFileLeaseRegistry _leaseRegistry;

  final Map<bool, Future<SanitizedShareImage>> _preparedImages = {};
  final Map<bool, Future<File>> _pendingFiles = {};
  final Map<bool, File> _temporaryFiles = {};
  bool _disposed = false;

  bool get isDisposed => _disposed;

  Future<SanitizedShareImage> prepareImage({required bool stripMetadata}) {
    if (_disposed) {
      return Future<SanitizedShareImage>.error(
        StateError('ShareImageTransferCache has been disposed'),
      );
    }

    final existing = _preparedImages[stripMetadata];
    if (existing != null) {
      return existing;
    }

    late final Future<SanitizedShareImage> future;
    future = () async {
      try {
        final result = await Future.sync(
          () => _prepareImage(
            imageBytes,
            fileName: fileName,
            stripMetadata: stripMetadata,
          ),
        );
        if (_disposed) {
          throw StateError('ShareImageTransferCache has been disposed');
        }
        return result;
      } catch (_) {
        if (identical(_preparedImages[stripMetadata], future)) {
          _preparedImages.remove(stripMetadata);
        }
        rethrow;
      }
    }();
    _preparedImages[stripMetadata] = future;
    return future;
  }

  Future<File> prepareFile({required bool stripMetadata}) async {
    final result = await _prepareFileInternal(
      stripMetadata: stripMetadata,
      acquireLease: false,
      deleteOnRelease: false,
    );
    return result.file;
  }

  /// Prepares the transfer file and atomically acquires a [ShareTempFileLease]
  /// when returning a cache-owned temporary file, preventing a concurrent
  /// [dispose] between `prepareFile` completion and lease registration from
  /// deleting the file prematurely. Returns a `null` lease when reusing the
  /// original [sourceFilePath].
  Future<({File file, ShareTempFileLease? lease})> prepareFileWithLease({
    required bool stripMetadata,
    bool deleteOnRelease = false,
  }) {
    return _prepareFileInternal(
      stripMetadata: stripMetadata,
      acquireLease: true,
      deleteOnRelease: deleteOnRelease,
    );
  }

  Future<({File file, ShareTempFileLease? lease})> _prepareFileInternal({
    required bool stripMetadata,
    required bool acquireLease,
    required bool deleteOnRelease,
  }) async {
    if (_disposed) {
      throw StateError('ShareImageTransferCache has been disposed');
    }

    final sourceFile = _resolveSourceFile(stripMetadata: stripMetadata);
    if (sourceFile != null) {
      return (file: sourceFile, lease: null);
    }

    final cachedFile = _temporaryFiles[stripMetadata];
    if (cachedFile != null) {
      if (await cachedFile.exists()) {
        if (_disposed) {
          throw StateError('ShareImageTransferCache has been disposed');
        }
        if (identical(_temporaryFiles[stripMetadata], cachedFile)) {
          final lease = acquireLease
              ? _leaseRegistry.acquire(
                  cachedFile,
                  deleteOnRelease: deleteOnRelease,
                )
              : null;
          return (file: cachedFile, lease: lease);
        }
      } else if (identical(_temporaryFiles[stripMetadata], cachedFile)) {
        _temporaryFiles.remove(stripMetadata);
      }
    }

    final existingPending = _pendingFiles[stripMetadata];
    if (existingPending != null) {
      final file = await existingPending;
      if (_disposed) {
        throw StateError('ShareImageTransferCache has been disposed');
      }
      if (await file.exists()) {
        if (_disposed) {
          throw StateError('ShareImageTransferCache has been disposed');
        }
        if (identical(_temporaryFiles[stripMetadata], file)) {
          final lease = acquireLease
              ? _leaseRegistry.acquire(file, deleteOnRelease: deleteOnRelease)
              : null;
          return (file: file, lease: lease);
        }
      } else if (identical(_temporaryFiles[stripMetadata], file)) {
        _temporaryFiles.remove(stripMetadata);
      }
      return _prepareFileInternal(
        stripMetadata: stripMetadata,
        acquireLease: acquireLease,
        deleteOnRelease: deleteOnRelease,
      );
    }

    ShareTempFileLease? acquiredLease;
    late final Future<File> future;
    future = () async {
      File? createdFile;
      try {
        final prepared = await prepareImage(stripMetadata: stripMetadata);
        if (_disposed) {
          throw StateError('ShareImageTransferCache has been disposed');
        }
        createdFile = await _writeTempFile(prepared);
        final source = sourceFilePath?.trim();
        if (source != null &&
            source.isNotEmpty &&
            ShareTempFileLeaseRegistry._pathKey(p.absolute(source)) ==
                ShareTempFileLeaseRegistry._pathKey(
                  createdFile.absolute.path,
                )) {
          throw StateError('Temporary writer returned the source image');
        }
        if (_disposed) {
          await _leaseRegistry.requestDelete(createdFile);
          throw StateError('ShareImageTransferCache has been disposed');
        }
        final previous = _temporaryFiles[stripMetadata];
        _temporaryFiles[stripMetadata] = createdFile;
        if (acquireLease) {
          // Acquire synchronously before any further await (including deleting
          // [previous] or returning to the caller) so a concurrent dispose()
          // cannot delete [createdFile] before the drag session binds it.
          acquiredLease = _leaseRegistry.acquire(
            createdFile,
            deleteOnRelease: deleteOnRelease,
          );
        }
        if (previous != null && previous.path != createdFile.path) {
          await _leaseRegistry.requestDelete(previous);
        }
        return createdFile;
      } finally {
        if (identical(_pendingFiles[stripMetadata], future)) {
          _pendingFiles.remove(stripMetadata);
        }
      }
    }();
    _pendingFiles[stripMetadata] = future;
    final file = await future;
    return (file: file, lease: acquiredLease);
  }

  /// Whether [file] is a temporary file owned by this cache (never an original
  /// user source file).
  bool ownsTemporaryFile(File file) {
    final targetKey = ShareTempFileLeaseRegistry._pathKey(file.path);
    return _temporaryFiles.values.any(
      (owned) => ShareTempFileLeaseRegistry._pathKey(owned.path) == targetKey,
    );
  }

  void warmUp({required bool stripMetadata}) {
    if (_disposed) return;
    prepareFile(stripMetadata: stripMetadata).ignore();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final files = _temporaryFiles.values.toList();
    _temporaryFiles.clear();
    _pendingFiles.clear();
    _preparedImages.clear();
    for (final file in files) {
      await _leaseRegistry.requestDelete(file);
    }
  }

  File? _resolveSourceFile({required bool stripMetadata}) {
    if (stripMetadata) return null;
    final normalizedSourceFilePath = sourceFilePath?.trim();
    if (normalizedSourceFilePath == null || normalizedSourceFilePath.isEmpty) {
      return null;
    }
    final sourceFile = File(normalizedSourceFilePath);
    if (!sourceFile.existsSync()) {
      return null;
    }
    return sourceFile;
  }
}

enum ShareImagePreparationStatus { notQueued, preparing, ready, failed }

class ShareImagePreparationSnapshot {
  const ShareImagePreparationSnapshot({
    required this.imageId,
    required this.stripMetadata,
    required this.status,
    this.file,
    this.error,
  });

  final String imageId;
  final bool stripMetadata;
  final ShareImagePreparationStatus status;
  final File? file;
  final Object? error;

  bool get isReady => status == ShareImagePreparationStatus.ready;
}

class ShareImagePreparationService extends ChangeNotifier {
  ShareImagePreparationService({
    ShareImagePrepareFunction? prepareImage,
    ShareImageWritePreparedFileFunction? writePreparedFile,
    this.maxConcurrentPreparations = 1,
  }) : _prepareImage = prepareImage ?? _defaultPrepareImage,
       _writePreparedFile =
           writePreparedFile ?? ImageShareSanitizer.writeCachedShareFile;

  static final ShareImagePreparationService instance =
      ShareImagePreparationService();

  final ShareImagePrepareFunction _prepareImage;
  final ShareImageWritePreparedFileFunction _writePreparedFile;
  final int maxConcurrentPreparations;

  final Map<String, _SharePreparedImageEntry> _entries = {};
  final Queue<_SharePreparationRequest> _queue =
      Queue<_SharePreparationRequest>();
  final Map<String, List<Completer<File?>>> _readyWaiters = {};
  int _activePreparations = 0;

  ShareImagePreparationSnapshot snapshotFor(
    String imageId, {
    required bool stripMetadata,
  }) {
    final variant = _entries[imageId]?.variants[stripMetadata];
    if (variant == null) {
      return ShareImagePreparationSnapshot(
        imageId: imageId,
        stripMetadata: stripMetadata,
        status: ShareImagePreparationStatus.notQueued,
      );
    }

    return ShareImagePreparationSnapshot(
      imageId: imageId,
      stripMetadata: stripMetadata,
      status: variant.status,
      file: variant.file,
      error: variant.error,
    );
  }

  File? readyFileFor(String imageId, {required bool stripMetadata}) {
    final snapshot = snapshotFor(imageId, stripMetadata: stripMetadata);
    if (!snapshot.isReady) {
      return null;
    }
    return snapshot.file;
  }

  void enqueue({
    required String imageId,
    required Uint8List imageBytes,
    required String fileName,
    required bool stripMetadata,
    String? sourceFilePath,
  }) {
    final entry = _entries.putIfAbsent(
      imageId,
      () => _SharePreparedImageEntry(imageId),
    );
    final variant = entry.variants.putIfAbsent(
      stripMetadata,
      _SharePreparedVariant.new,
    );

    if (variant.status == ShareImagePreparationStatus.ready ||
        variant.status == ShareImagePreparationStatus.preparing) {
      return;
    }

    variant
      ..status = ShareImagePreparationStatus.preparing
      ..error = null
      ..file = null
      ..ownsFile = false;

    _queue.add(
      _SharePreparationRequest(
        imageId: imageId,
        imageBytes: imageBytes,
        fileName: fileName,
        sourceFilePath: sourceFilePath,
        stripMetadata: stripMetadata,
      ),
    );
    notifyListeners();
    _pumpQueue();
  }

  Future<File?> waitUntilReady(String imageId, {required bool stripMetadata}) {
    final readyFile = readyFileFor(imageId, stripMetadata: stripMetadata);
    if (readyFile != null) {
      return Future<File?>.value(readyFile);
    }

    final snapshot = snapshotFor(imageId, stripMetadata: stripMetadata);
    if (snapshot.status == ShareImagePreparationStatus.failed ||
        snapshot.status == ShareImagePreparationStatus.notQueued) {
      return Future<File?>.value(null);
    }

    final completer = Completer<File?>();
    _readyWaiters
        .putIfAbsent(_variantKey(imageId, stripMetadata), () => [])
        .add(completer);
    return completer.future;
  }

  Future<void> retainHistoryImageIds(Set<String> retainedImageIds) async {
    final removedIds = _entries.keys
        .where((id) => !retainedImageIds.contains(id))
        .toList();
    if (removedIds.isEmpty) {
      return;
    }

    for (final imageId in removedIds) {
      await _removeImage(imageId);
    }
    notifyListeners();
  }

  Future<void> clearAll() async {
    final imageIds = _entries.keys.toList();
    for (final imageId in imageIds) {
      await _removeImage(imageId);
    }
    _queue.clear();
    notifyListeners();
  }

  void _pumpQueue() {
    while (_activePreparations < maxConcurrentPreparations &&
        _queue.isNotEmpty) {
      final request = _queue.removeFirst();
      final variant =
          _entries[request.imageId]?.variants[request.stripMetadata];
      if (variant == null ||
          variant.status != ShareImagePreparationStatus.preparing) {
        continue;
      }

      _activePreparations++;
      unawaited(_runRequest(request));
    }
  }

  Future<void> _runRequest(_SharePreparationRequest request) async {
    _PreparedShareFile? prepared;
    try {
      prepared = await _prepareRequest(request);
      final variant =
          _entries[request.imageId]?.variants[request.stripMetadata];
      if (variant == null) {
        if (prepared.ownsFile) {
          await _deleteFileIfExists(prepared.file);
        }
        _completeWaiters(request.imageId, request.stripMetadata, null);
        return;
      }

      variant
        ..status = ShareImagePreparationStatus.ready
        ..file = prepared.file
        ..ownsFile = prepared.ownsFile
        ..error = null;
      _completeWaiters(request.imageId, request.stripMetadata, prepared.file);
    } catch (error) {
      final variant =
          _entries[request.imageId]?.variants[request.stripMetadata];
      if (variant != null) {
        variant
          ..status = ShareImagePreparationStatus.failed
          ..file = null
          ..ownsFile = false
          ..error = error;
      }
      _completeWaiters(request.imageId, request.stripMetadata, null);
    } finally {
      _activePreparations--;
      notifyListeners();
      _pumpQueue();
    }
  }

  Future<_PreparedShareFile> _prepareRequest(
    _SharePreparationRequest request,
  ) async {
    final sourceFilePath = request.sourceFilePath?.trim();
    if (!request.stripMetadata &&
        sourceFilePath != null &&
        sourceFilePath.isNotEmpty) {
      final sourceFile = File(sourceFilePath);
      if (await sourceFile.exists()) {
        return _PreparedShareFile(file: sourceFile, ownsFile: false);
      }
    }

    final prepared = await _prepareImage(
      request.imageBytes,
      fileName: request.fileName,
      stripMetadata: request.stripMetadata,
    );
    final file = await _writePreparedFile(_cacheKeyFor(request), prepared);
    return _PreparedShareFile(file: file, ownsFile: true);
  }

  Future<void> _removeImage(String imageId) async {
    final entry = _entries.remove(imageId);
    if (entry == null) {
      return;
    }

    for (final mapEntry in entry.variants.entries) {
      final stripMetadata = mapEntry.key;
      final variant = mapEntry.value;
      if (variant.ownsFile && variant.file != null) {
        await _deleteFileIfExists(variant.file!);
      }
      _completeWaiters(imageId, stripMetadata, null);
    }
  }

  void _completeWaiters(String imageId, bool stripMetadata, File? file) {
    final waiters = _readyWaiters.remove(_variantKey(imageId, stripMetadata));
    if (waiters == null) {
      return;
    }

    for (final waiter in waiters) {
      if (!waiter.isCompleted) {
        waiter.complete(file);
      }
    }
  }

  static Future<void> _deleteFileIfExists(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Temporary file cleanup must not break history state updates.
    }
  }

  static Future<SanitizedShareImage> _defaultPrepareImage(
    Uint8List bytes, {
    required String fileName,
    required bool stripMetadata,
  }) {
    if (stripMetadata) {
      return ImageShareSanitizer.prepareForCopyOrDragInBackground(
        bytes,
        fileName: fileName,
        stripMetadata: true,
      );
    }

    return ImageShareSanitizer.prepareForCopyOrDrag(
      bytes,
      fileName: fileName,
      stripMetadata: false,
    );
  }

  static String _variantKey(String imageId, bool stripMetadata) {
    return '$imageId|${stripMetadata ? 'strip' : 'raw'}';
  }

  static String _cacheKeyFor(_SharePreparationRequest request) {
    final safeImageId = request.imageId.replaceAll(
      RegExp(r'[^A-Za-z0-9_.-]+'),
      '_',
    );
    return '${safeImageId}_${request.stripMetadata ? 'strip' : 'raw'}';
  }
}

class _SharePreparedImageEntry {
  _SharePreparedImageEntry(this.imageId);

  final String imageId;
  final Map<bool, _SharePreparedVariant> variants = {};
}

class _SharePreparedVariant {
  ShareImagePreparationStatus status = ShareImagePreparationStatus.notQueued;
  File? file;
  bool ownsFile = false;
  Object? error;
}

class _SharePreparationRequest {
  const _SharePreparationRequest({
    required this.imageId,
    required this.imageBytes,
    required this.fileName,
    required this.stripMetadata,
    this.sourceFilePath,
  });

  final String imageId;
  final Uint8List imageBytes;
  final String fileName;
  final String? sourceFilePath;
  final bool stripMetadata;
}

class _PreparedShareFile {
  const _PreparedShareFile({required this.file, required this.ownsFile});

  final File file;
  final bool ownsFile;
}

class ImageShareSanitizer {
  ImageShareSanitizer._();

  static const Set<String> _clipboardFriendlyExtensions = {
    '.png',
    '.jpg',
    '.jpeg',
    '.bmp',
    '.gif',
    '.webp',
  };

  static Future<SanitizedShareImage> sanitizeForShare(
    Uint8List bytes, {
    required String fileName,
  }) async {
    final normalizedName = _normalizeShareFileName(fileName);
    final sanitizedName = p.basenameWithoutExtension(normalizedName).isEmpty
        ? 'shared.png'
        : p.setExtension(normalizedName, '.png');
    if (_looksLikePng(bytes)) {
      return SanitizedShareImage(
        bytes: _sanitizePng(bytes),
        fileName: sanitizedName,
        mimeType: 'image/png',
      );
    }

    final img.Image? decoded;
    try {
      decoded = img.decodeImage(bytes);
    } on Object {
      throw const ImageSanitizeException('Image bytes could not be decoded');
    }
    if (decoded == null) {
      throw const ImageSanitizeException('Image bytes could not be decoded');
    }

    return SanitizedShareImage(
      bytes: Uint8List.fromList(img.encodePng(_clearStealthAlphaLsb(decoded))),
      fileName: sanitizedName,
      mimeType: 'image/png',
    );
  }

  static Future<SanitizedShareImage> prepareForCopyOrDrag(
    Uint8List bytes, {
    required String fileName,
    required bool stripMetadata,
  }) async {
    final normalizedFileName = _normalizeShareFileName(fileName);
    final extension = p.extension(normalizedFileName).toLowerCase();
    if (stripMetadata) {
      return sanitizeForShare(bytes, fileName: normalizedFileName);
    }

    if (!_clipboardFriendlyExtensions.contains(extension)) {
      if (_looksLikePng(bytes)) {
        final pngName = p.basenameWithoutExtension(normalizedFileName).isEmpty
            ? 'shared.png'
            : p.setExtension(normalizedFileName, '.png');
        return SanitizedShareImage(
          bytes: bytes,
          fileName: pngName,
          mimeType: 'image/png',
        );
      }
      return _normalizeWithoutProtection(bytes, fileName: normalizedFileName);
    }

    return SanitizedShareImage(
      bytes: bytes,
      fileName: normalizedFileName,
      mimeType: _mimeTypeForExtension(extension),
    );
  }

  static Future<SanitizedShareImage> prepareForCopyOrDragInBackground(
    Uint8List bytes, {
    required String fileName,
    required bool stripMetadata,
  }) async {
    if (!stripMetadata) {
      return prepareForCopyOrDrag(
        bytes,
        fileName: fileName,
        stripMetadata: false,
      );
    }

    final transferableBytes = TransferableTypedData.fromList([bytes]);
    return Isolate.run(() {
      final materializedBytes = transferableBytes.materialize().asUint8List();
      return prepareForCopyOrDrag(
        materializedBytes,
        fileName: fileName,
        stripMetadata: true,
      );
    });
  }

  static int _tempFileSequence = 0;

  static Future<File> writeTempShareFile(SanitizedShareImage image) async {
    final tempDir = await getTemporaryDirectory();
    final shareDir = Directory(p.join(tempDir.path, 'nai_launcher_share'));
    if (!await shareDir.exists()) {
      await shareDir.create(recursive: true);
    }

    final sequence = ++_tempFileSequence;
    final fileName =
        'share_${DateTime.now().microsecondsSinceEpoch}_${pid}_${sequence}_${p.basename(image.fileName)}';
    final file = File(p.join(shareDir.path, fileName));
    await file.create(exclusive: true);
    try {
      return await file.writeAsBytes(image.bytes, flush: true);
    } catch (_) {
      await ShareTempFileLeaseRegistry._deleteFileQuietly(file);
      rethrow;
    }
  }

  /// Removes stale temporary files under `<temp>/nai_launcher_share` that are
  /// not actively held by [leaseRegistry]. Never touches original gallery files.
  static Future<int> cleanupStaleShareTempFiles({
    Duration? olderThan,
    ShareTempFileLeaseRegistry? leaseRegistry,
  }) async {
    final registry = leaseRegistry ?? ShareTempFileLeaseRegistry.instance;
    final tempDir = await getTemporaryDirectory();
    final shareDir = Directory(p.join(tempDir.path, 'nai_launcher_share'));
    if (!await shareDir.exists()) {
      return 0;
    }

    final cutoff = olderThan == null
        ? null
        : DateTime.now().subtract(olderThan);
    final ownedName = RegExp(r'^share_[0-9]{16,}_[0-9]+_[0-9]+_');
    var deleted = 0;
    await for (final entity in shareDir.list(followLinks: false)) {
      if (entity is! File) continue;
      if (!ownedName.hasMatch(p.basename(entity.path))) continue;
      if (registry.isHeld(entity.path)) continue;
      if (cutoff != null) {
        try {
          final stat = await entity.stat();
          if (stat.modified.isAfter(cutoff)) continue;
        } catch (_) {
          continue;
        }
      }
      try {
        if (registry.isHeld(entity.path)) continue;
        await entity.delete();
        deleted++;
      } catch (_) {
        // Ignore files still held by external processes.
      }
    }
    return deleted;
  }

  static Future<File> writeCachedShareFile(
    String cacheKey,
    SanitizedShareImage image,
  ) async {
    final tempDir = await getTemporaryDirectory();
    final shareDir = Directory(
      p.join(tempDir.path, 'nai_launcher_share_cache'),
    );
    if (!await shareDir.exists()) {
      await shareDir.create(recursive: true);
    }

    final safeKey = cacheKey.replaceAll(RegExp(r'[^A-Za-z0-9_.-]+'), '_');
    final extension = p.extension(image.fileName).isEmpty
        ? '.png'
        : p.extension(image.fileName).toLowerCase();
    final target = File(p.join(shareDir.path, '$safeKey$extension'));
    final temporary = File('${target.path}.tmp');

    await temporary.writeAsBytes(image.bytes);
    if (await target.exists()) {
      await target.delete();
    }
    return temporary.rename(target.path);
  }

  static Uint8List _sanitizePng(Uint8List bytes) {
    if (!_looksLikePng(bytes)) {
      throw const ImageSanitizeException('PNG signature is missing');
    }

    final img.Image? decoded;
    try {
      decoded = img.decodePng(bytes);
    } on Object {
      throw const ImageSanitizeException('PNG bytes could not be decoded');
    }
    if (decoded == null) {
      throw const ImageSanitizeException('PNG bytes could not be decoded');
    }
    return Uint8List.fromList(img.encodePng(_clearStealthAlphaLsb(decoded)));
  }

  static Future<SanitizedShareImage> _normalizeWithoutProtection(
    Uint8List bytes, {
    required String fileName,
  }) async {
    img.Image? decoded;
    try {
      decoded = img.decodeImage(bytes);
    } on Object {
      decoded = null;
    }
    if (decoded == null) {
      return SanitizedShareImage(
        bytes: bytes,
        fileName: p.setExtension(p.basename(fileName), '.png'),
        mimeType: 'image/png',
      );
    }
    return SanitizedShareImage(
      bytes: Uint8List.fromList(img.encodePng(decoded)),
      fileName: p.setExtension(p.basename(fileName), '.png'),
      mimeType: 'image/png',
    );
  }

  static String _normalizeShareFileName(String fileName) {
    final normalized = p.basename(fileName);
    if (normalized.isEmpty) {
      return 'shared.png';
    }
    return normalized;
  }

  static String _mimeTypeForExtension(String extension) {
    return switch (extension) {
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.bmp' => 'image/bmp',
      '.gif' => 'image/gif',
      '.webp' => 'image/webp',
      _ => 'image/png',
    };
  }

  static bool _looksLikePng(Uint8List bytes) {
    const signature = <int>[137, 80, 78, 71, 13, 10, 26, 10];
    if (bytes.length < signature.length) {
      return false;
    }
    for (var i = 0; i < signature.length; i++) {
      if (bytes[i] != signature[i]) {
        return false;
      }
    }
    return true;
  }

  static img.Image _clearStealthAlphaLsb(img.Image image) {
    _clearFrameStealthAlphaLsb(image);
    for (final frame in image.frames) {
      _clearFrameStealthAlphaLsb(frame);
    }
    return image;
  }

  static void _clearFrameStealthAlphaLsb(img.Image frame) {
    frame.textData = null;
    frame.iccProfile = null;
    for (var x = 0; x < frame.width; x++) {
      for (var y = 0; y < frame.height; y++) {
        final pixel = frame.getPixel(x, y);
        frame.setPixelRgba(
          x,
          y,
          pixel.r.toInt(),
          pixel.g.toInt(),
          pixel.b.toInt(),
          pixel.a.toInt() & 0xFE,
        );
      }
    }
  }
}
