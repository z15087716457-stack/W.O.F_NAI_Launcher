part of 'vibe_library_storage_service.dart';

bool matchesOriginalVibe(VibeLibraryEntry entry, VibeReference vibe) {
  if (entry.isBundle || entry.displayName != vibe.displayName) return false;
  return (vibe.vibeEncoding.isNotEmpty &&
          entry.vibeEncoding == vibe.vibeEncoding) ||
      (vibe.rawImageData?.isNotEmpty == true &&
          listEquals(entry.rawImageData, vibe.rawImageData));
}

extension VibeWorkbenchSave on VibeLibraryStorageService {
  static final _workbenchLock = Lock();

  /// Only the explicit parameter checkbox authorizes changing an existing
  /// item. Name collisions (including bundle names) always create copies.
  Future<void> savePreparedVibes({
    required String name,
    required List<VibeReference> vibes,
    VibeLibraryEntry? overwrite,
  }) => _workbenchLock.synchronized(() async {
    if (vibes.isEmpty) throw ArgumentError.value(vibes, 'vibes');
    if (overwrite != null) {
      final current = await getEntryRecord(overwrite.id);
      if (current == null || current.isBundle || current != overwrite) {
        throw StateError('The chosen Vibe changed while the dialog was open');
      }
      final vibe = vibes.single;
      final updated = await saveEntryParams(
        current.id,
        strength: vibe.strength,
        infoExtracted: vibe.infoExtracted,
        persistedVibeData: vibe.copyWith(
          thumbnail: vibe.thumbnail ?? current.vibeThumbnail,
          rawImageData: vibe.rawImageData ?? current.rawImageData,
          encodingModel: vibe.encodingModel ?? current.encodingModel,
        ),
      );
      if (updated == null) throw StateError('The chosen Vibe no longer exists');
      return;
    }

    final reserved = <String>{};
    await _forEachStoredEntryLazily((entry) async {
      reserved.add(entry.name.trim().toLowerCase());
    });
    final plan = <VibeLibraryEntry>[];
    for (final vibe in vibes) {
      final label = vibe.displayName.trim();
      final base = FileNameSanitizer.sanitize(
        vibes.length == 1 ? name : '$name - ${label.isEmpty ? 'vibe' : label}',
        fallback: 'vibe',
        maxLength: 120,
      );
      var target = base;
      for (var i = 2; !reserved.add(target.toLowerCase()); i++) {
        final suffix = ' ($i)';
        final prefix = FileNameSanitizer.sanitize(
          base,
          fallback: 'vibe',
          maxLength: 120 - suffix.length,
        );
        target = '$prefix$suffix';
      }
      plan.add(
        VibeLibraryEntry.fromVibeReference(name: target, vibeData: vibe),
      );
    }

    final created = <VibeLibraryEntry>[];
    try {
      for (final entry in plan) {
        // Hive stores DateTime with millisecond precision. A rollback must
        // compare against the exact persisted record, including its timestamp.
        final normalized = entry.normalizedForLibraryStorage().copyWith(
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            entry.createdAt.millisecondsSinceEpoch,
          ),
        );
        final saved = await _saveEntryFile(normalized);
        created.add(saved);
        await _putStoredEntry(saved);
        await _upsertDisplayEntryIfReady(saved);
      }
    } catch (_) {
      for (final entry in created.reversed) {
        try {
          final current = await getEntryRecord(entry.id);
          if (current == null) {
            await _fileStorage.deleteVibeFile(entry.filePath!);
          } else if (current == entry) {
            await deleteEntry(entry.id);
          }
        } catch (error, stack) {
          AppLogger.e(
            'Failed to roll back newly created Vibe',
            error,
            stack,
            VibeLibraryStorageService._tag,
          );
        }
      }
      rethrow;
    }
  });
}
