import 'dart:io';

import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:path/path.dart' as p;

import '../../../core/constants/storage_keys.dart';
import '../../../core/settings/studio_settings_backups.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/app_support_directory.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../data/models/precise_ref/precise_ref_library_entry.dart';
import '../../../data/models/vibe/vibe_library_entry.dart';
import '../../../data/repositories/gallery_folder_repository.dart';
import '../../../data/services/installation_profile_import.dart';
import '../../../data/services/precise_ref_library_storage_service.dart';
import '../../../data/services/vibe_library_storage_service.dart';
import '../../../data/providers/account_manager_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../providers/image_save_settings_provider.dart';
import '../../providers/gallery_category_provider.dart';
import '../../providers/precise_ref_library_provider.dart';
import '../../providers/vibe_library_provider.dart';
import '../../ui/settings/settings_dialog_kit.dart';
import '../../ui/settings/settings_kit.dart';
import 'settings_backups.dart';
import 'settings_dialogs.dart';
import 'settings_edits.dart';
import 'settings_inventory.dart';

const String installationImportUndoKey = 'settings_last_installation_import_v1';
const String _settingsLastImportKey = 'settings_last_import_v2';
const DeepCollectionEquality _deepEqual = DeepCollectionEquality();
const List<String> _installationFolderKeys = [
  StorageKeys.imageSavePath,
  StorageKeys.gallerySourcePaths,
  StorageKeys.galleryCategoryBasePath,
  StorageKeys.vibeLibrarySavePath,
  StorageKeys.preciseRefLibrarySavePath,
];

class _FolderSlot {
  const _FolderSlot({required this.exists, required this.value});

  final bool exists;
  final Object? value;
}

Object? _cloneValue(Object? value) {
  if (value is List) {
    return value.map(_cloneValue).toList();
  }
  if (value is Map) {
    return {
      for (final entry in value.entries) entry.key: _cloneValue(entry.value),
    };
  }
  return value;
}

void _invalidateFolderProviders(ProviderContainer ref) {
  ref.invalidate(imageSaveSettingsNotifierProvider);
  ref.invalidate(galleryCategoryNotifierProvider);
  GalleryFolderRepository.instance.notifyRootsChanged();
  ref.invalidate(settingsFoldersProvider);
  ref.invalidate(settingsGallerySourcesProvider);
}

Future<void> _reloadLibraryProviders(
  ProviderContainer ref, {
  required bool reloadRefs,
  required bool reloadVibes,
}) async {
  if (reloadRefs && ref.exists(preciseRefLibraryNotifierProvider)) {
    await ref.read(preciseRefLibraryNotifierProvider.notifier).reload();
  }
  if (reloadVibes && ref.exists(vibeLibraryNotifierProvider)) {
    await ref.read(vibeLibraryNotifierProvider.notifier).reload();
  }
}

Future<void> _restoreFolderSlots(
  Box<dynamic> box,
  Map<String, _FolderSlot> slots,
) async {
  final toPut = <String, Object?>{};
  final toDelete = <String>[];
  for (final entry in slots.entries) {
    if (entry.value.exists) {
      toPut[entry.key] = _cloneValue(entry.value.value);
    } else {
      toDelete.add(entry.key);
    }
  }
  if (toPut.isNotEmpty) {
    await box.putAll(toPut);
  }
  if (toDelete.isNotEmpty) {
    await box.deleteAll(toDelete);
  }
}

Future<void> clearInstallationImportUndo(LocalStorageService storage) async {
  await storage.deleteSetting(installationImportUndoKey);
}

Future<DateTime?> installationImportLastAt(
  StudioSettingsBackups service,
) async {
  final storage = service.preferences.storage;
  final raw = storage.getSetting<Object?>(installationImportUndoKey);
  if (raw is! Map) {
    return service.lastImportAt();
  }
  final pairedBackup = raw['pairedBackup'] as String?;
  final lastImport = storage.getSetting<Object?>(_settingsLastImportKey);
  final activeBackup = lastImport is Map
      ? lastImport['backup'] as String?
      : null;
  // A newer standalone preference import supersedes an older installation record.
  if (pairedBackup == null && activeBackup != null) {
    return service.lastImportAt();
  }
  if (pairedBackup != null && activeBackup != pairedBackup) {
    return service.lastImportAt();
  }
  if (pairedBackup != null && await service.lastImportAt() == null) {
    return null;
  }
  if (!Hive.isBoxOpen(StorageKeys.settingsBox)) {
    return null;
  }
  final box = Hive.box(StorageKeys.settingsBox);
  final paths = raw['paths'];
  if (paths is Map) {
    for (final entry in paths.entries) {
      final key = entry.key;
      final record = entry.value;
      if (key is! String || record is! Map) return null;
      if (!box.containsKey(key) ||
          !_deepEqual.equals(box.get(key), record['after'])) {
        return null;
      }
    }
  }
  return DateTime.tryParse(raw['at'] as String? ?? '');
}

Future<void> undoInstallationImport(
  SettingsBackupActions backup,
  StudioSettingsBackups service,
) async {
  final storage = service.preferences.storage;
  final raw = storage.getSetting<Object?>(installationImportUndoKey);
  if (raw is! Map) {
    await service.undoImport();
    backup.refresh();
    return;
  }
  final pairedBackup = raw['pairedBackup'] as String?;
  final lastImport = storage.getSetting<Object?>(_settingsLastImportKey);
  final activeBackup = lastImport is Map
      ? lastImport['backup'] as String?
      : null;
  if ((pairedBackup == null && activeBackup != null) ||
      (pairedBackup != null && activeBackup != pairedBackup)) {
    await storage.deleteSetting(installationImportUndoKey);
    await service.undoImport();
    backup.refresh();
    return;
  }

  if (!Hive.isBoxOpen(StorageKeys.settingsBox)) {
    throw StateError('Settings box is not open');
  }
  final box = Hive.box(StorageKeys.settingsBox);
  final rawPaths = raw['paths'];
  final restoreSlots = <String, _FolderSlot>{};
  final currentSlots = <String, _FolderSlot>{};
  if (rawPaths is Map) {
    for (final entry in rawPaths.entries) {
      final key = entry.key;
      final record = entry.value;
      if (key is! String || record is! Map) {
        throw StateError('Invalid installation undo record');
      }
      if (!box.containsKey(key) ||
          !_deepEqual.equals(box.get(key), record['after'])) {
        throw StateError('Imported settings have since changed');
      }
      restoreSlots[key] = _FolderSlot(
        exists: record['beforeExists'] == true,
        value: _cloneValue(record['before']),
      );
      currentSlots[key] = _FolderSlot(
        exists: box.containsKey(key),
        value: _cloneValue(box.get(key)),
      );
    }
  }
  final linkedRefIds = raw['linkedRefIds'] is List
      ? (raw['linkedRefIds'] as List).whereType<String>().toList()
      : const <String>[];
  final syncedVibeIds = raw['syncedVibeIds'] is List
      ? (raw['syncedVibeIds'] as List).whereType<String>().toList()
      : const <String>[];

  if (pairedBackup != null && await service.lastImportAt() == null) {
    throw StateError('Imported settings have since changed');
  }

  final refStorage = backup.ref.read(preciseRefLibraryStorageServiceProvider);
  final vibeStorage = backup.ref.read(vibeLibraryStorageServiceProvider);
  final savedRefEntries = linkedRefIds.isEmpty
      ? const <String, PreciseRefLibraryEntry>{}
      : await InstallationProfile.readReferenceEntriesByIds(
          refStorage,
          linkedRefIds,
        );
  final savedVibeEntries = syncedVibeIds.isEmpty
      ? const <String, VibeLibraryEntry>{}
      : await vibeStorage.getEntriesByIds(syncedVibeIds);

  var attemptedRestorePaths = false;
  var attemptedUnlinkRefs = false;
  var attemptedUnlinkVibes = false;
  var undidService = false;

  try {
    if (restoreSlots.isNotEmpty) {
      attemptedRestorePaths = true;
      await _restoreFolderSlots(box, restoreSlots);
    }
    if (linkedRefIds.isNotEmpty) {
      attemptedUnlinkRefs = true;
      await InstallationProfile.unlinkReferenceEntries(
        refStorage,
        linkedRefIds,
      );
    }
    if (syncedVibeIds.isNotEmpty) {
      attemptedUnlinkVibes = true;
      await vibeStorage.unlinkEntryMetadata(syncedVibeIds);
    }
    // Consume preference/shortcut undo LAST so any failure in paths/refs/vibes
    // keeps settings_last_import_v2 and installationImportUndoKey intact for retry.
    if (pairedBackup != null) {
      await service.undoImport();
      undidService = true;
    }
    await storage.deleteSetting(installationImportUndoKey);
  } catch (_) {
    if (!undidService) {
      if (attemptedUnlinkVibes && savedVibeEntries.isNotEmpty) {
        try {
          await vibeStorage.restoreEntryMetadata(savedVibeEntries);
        } catch (rollbackError, stackTrace) {
          AppLogger.e(
            'Failed to roll back unlinked vibe metadata',
            rollbackError,
            stackTrace,
            'Settings',
          );
        }
      }
      if (attemptedUnlinkRefs && savedRefEntries.isNotEmpty) {
        try {
          await InstallationProfile.relinkReferenceEntries(
            refStorage,
            savedRefEntries,
          );
        } catch (rollbackError, stackTrace) {
          AppLogger.e(
            'Failed to roll back unlinked reference metadata',
            rollbackError,
            stackTrace,
            'Settings',
          );
        }
      }
      if (attemptedRestorePaths && currentSlots.isNotEmpty) {
        try {
          await _restoreFolderSlots(box, currentSlots);
        } catch (rollbackError, stackTrace) {
          AppLogger.e(
            'Failed to roll back folder undo state',
            rollbackError,
            stackTrace,
            'Settings',
          );
        }
      }
    }
    if (attemptedRestorePaths) {
      _invalidateFolderProviders(backup.ref);
    }
    if (attemptedRestorePaths || attemptedUnlinkRefs || attemptedUnlinkVibes) {
      await _reloadLibraryProviders(
        backup.ref,
        reloadRefs:
            restoreSlots.containsKey(StorageKeys.preciseRefLibrarySavePath) ||
            attemptedUnlinkRefs,
        reloadVibes:
            restoreSlots.containsKey(StorageKeys.vibeLibrarySavePath) ||
            attemptedUnlinkVibes,
      );
    }
    backup.refresh();
    rethrow;
  }

  if (restoreSlots.isNotEmpty) {
    _invalidateFolderProviders(backup.ref);
  }
  if (restoreSlots.isNotEmpty ||
      linkedRefIds.isNotEmpty ||
      syncedVibeIds.isNotEmpty) {
    await _reloadLibraryProviders(
      backup.ref,
      reloadRefs:
          restoreSlots.containsKey(StorageKeys.preciseRefLibrarySavePath) ||
          linkedRefIds.isNotEmpty,
      reloadVibes:
          restoreSlots.containsKey(StorageKeys.vibeLibrarySavePath) ||
          syncedVibeIds.isNotEmpty,
    );
  }
  backup.refresh();
}

/// Format concise, language-neutral reference migration counts using existing
/// localized section label until dedicated ARB keys are added.
String formatReferenceMigrationSummary(
  AppLocalizations l10n,
  PreciseRefMigrationReport report, {
  bool preview = false,
}) {
  final primaryCount = preview
      ? report.recoverable.length
      : report.linkedIds.length;
  final parts = <String>[
    preview
        ? l10n.set_importRefsPreview(primaryCount)
        : l10n.set_importRefsLinked(primaryCount),
    if (report.alreadyLinked.isNotEmpty)
      l10n.set_importRefsAlreadyLinked(report.alreadyLinked.length),
    if (report.needsRelocation.isNotEmpty)
      l10n.set_importRefsMissing(report.needsRelocation.length),
    if (report.skipped.isNotEmpty)
      l10n.set_importRefsSkipped(report.skipped.length),
  ];
  final reasonCounts = <String, int>{};
  for (final reason in report.failures.values) {
    final label = switch (reason) {
      'duplicate' => l10n.set_importRefsDuplicate,
      'unmanaged_file' => l10n.set_importRefsUnmanaged,
      'outside_known_folders' => l10n.set_importRefsOutside,
      'existing_broken_link' => l10n.set_importRefsBroken,
      'missing_file' => l10n.set_importRefsAbsent,
      _ => l10n.common_error,
    };
    reasonCounts[label] = (reasonCounts[label] ?? 0) + 1;
  }
  final details = reasonCounts.isEmpty
      ? ''
      : ' (${reasonCounts.entries.map((e) => '${e.key} × ${e.value}').join(', ')})';
  return '${l10n.set_stPrPath} · ${parts.join(' · ')}$details';
}

Future<void> importInstallation(SettingsBackupActions backup) async {
  final context = backup.context;
  final ref = backup.ref;
  final path = await FilePicker.platform.getDirectoryPath();
  if (path == null || !context.mounted) return;
  final current = await getApplicationSupportDirectory();
  final docs = await getApplicationDocumentsDirectory();
  final profile = await InstallationProfile.inspect(
    Directory(path),
    current,
    legacyGallery: Directory(p.join(docs.path, 'NAI_Launcher', 'images')),
    legacyReferences: Directory(
      p.join(docs.path, 'NAI_Launcher', 'precise_refs'),
    ),
  );
  if (!context.mounted) return;
  if (profile == null) {
    return settingsNotice(
      context,
      context.l10n.set_importInstallation,
      context.l10n.set_importInstallationInvalid,
    );
  }
  final service = await backup.ready();
  final expected = service.capture();
  final box = Hive.box(StorageKeys.settingsBox);
  final before = {
    for (final key in _installationFolderKeys)
      key: _FolderSlot(
        exists: box.containsKey(key),
        value: _cloneValue(box.get(key)),
      ),
  };
  if (!context.mounted) return;
  PreciseRefMigrationReport? referencePreview;
  final refPreviewStorage = ref.read(preciseRefLibraryStorageServiceProvider);
  Future<PreciseRefMigrationReport> inspectPreview(
    Map<String, String> currentReplacements,
  ) {
    final mappedTarget = currentReplacements.isEmpty
        ? profile.folders[ProfileFolder.references]?.firstOrNull
        : (() {
            final primary =
                profile.folders[ProfileFolder.references]?.firstOrNull;
            if (primary == null) return null;
            return currentReplacements[primary] ?? primary;
          })();
    return profile.inspectReferences(
      refPreviewStorage,
      mappedTarget,
      replacements: currentReplacements,
    );
  }

  try {
    referencePreview = await inspectPreview(const {});
  } catch (_) {
    // Keep corrupt reference index handling inside the post-preview
    // validation step so existing transactional guarantees remain intact.
  }
  if (!context.mounted) return;
  final replacements = await showSettingsDialog<Map<String, String>>(
    context,
    (_) => InstallationImportPreview(
      profile: profile,
      chooseDirectory: () => FilePicker.platform.getDirectoryPath(),
      referencePreview: referencePreview,
      onReplacementsChanged: inspectPreview,
    ),
  );
  if (replacements == null || !context.mounted) return;
  final paths = await profile.folderSettings(replacements);
  final credentials = await profile.readAccountCredentials();
  final refTarget = paths[StorageKeys.preciseRefLibrarySavePath] as String?;
  // 无论是否映射 refTarget，都预校验旧参考索引 Hive，防止损坏索引被静默吞掉。
  final preloadedRefEntries = await profile.readReferenceEntries();
  if (!context.mounted) return;
  ({int added, int withoutToken})? result;
  PreciseRefMigrationReport? referenceReport;
  var vibeSyncFailed = false;
  await ref.read(settingsEditsProvider.notifier).transaction(() async {
    if (paths.keys.any((key) {
      final prior = before[key]!;
      return prior.exists != box.containsKey(key) ||
          !_deepEqual.equals(prior.value, box.get(key));
    })) {
      return;
    }
    final changes = StudioSettingsSnapshot(
      {
        for (final entry in profile.settings.preferences.entries)
          if (expected.preferences[entry.key] != entry.value)
            entry.key: entry.value,
      },
      expected.shortcuts == profile.settings.shortcuts
          ? null
          : profile.settings.shortcuts,
    );
    final storage = service.preferences.storage;
    final previousLastImport = _cloneValue(
      storage.getSetting<Object?>(_settingsLastImportKey),
    );
    final previousInstallUndo = _cloneValue(
      storage.getSetting<Object?>(installationImportUndoKey),
    );
    final refStorage = ref.read(preciseRefLibraryStorageServiceProvider);
    final vibeStorage = ref.read(vibeLibraryStorageServiceProvider);
    final shouldLinkRefs = refTarget != null && preloadedRefEntries != null;
    final shouldSyncVibes = paths.containsKey(StorageKeys.vibeLibrarySavePath);
    // Roll back only IDs committed by this import. Comparing whole-library
    // snapshots would also capture concurrent imports in another window.
    var appliedSettings = false;
    String? pairedBackupId;
    ({
      int added,
      int withoutToken,
      Map<String, String> addedAccountEmails,
      Map<String, String> writtenTokens,
      Map<String, String> writtenAccessKeys,
      String? previousDefaultAccountId,
    })?
    accountReceipt;
    final appliedPathSlots = <String, _FolderSlot>{};
    var attemptedLinkRefs = false;
    var attemptedVibeSync = false;
    var linkedRefIds = const <String>[];
    final syncedVibeIds = <String>[];
    var wroteUndoState = false;

    try {
      if (changes.preferences.isNotEmpty || changes.shortcuts != null) {
        await service.apply(changes, expected: expected);
        appliedSettings = true;
        final recorded = storage.getSetting<Object?>(_settingsLastImportKey);
        if (recorded is Map) {
          pairedBackupId = recorded['backup'] as String?;
        }
      }

      accountReceipt = await ref
          .read(accountManagerNotifierProvider.notifier)
          .importMissingAccountsWithReceipt(profile.accounts, credentials);

      if (paths.isNotEmpty) {
        for (final key in paths.keys) {
          appliedPathSlots[key] = before[key]!;
        }
        await box.putAll(paths);
        _invalidateFolderProviders(ref);
        if (shouldLinkRefs) {
          attemptedLinkRefs = true;
          referenceReport = await profile.linkReferencesWithReport(
            refStorage,
            refTarget,
            preloadedEntries: preloadedRefEntries,
            replacements: replacements,
          );
          linkedRefIds = referenceReport!.linkedIds;
          if (ref.exists(preciseRefLibraryNotifierProvider)) {
            await ref.read(preciseRefLibraryNotifierProvider.notifier).reload();
          }
        }
        if (shouldSyncVibes) {
          attemptedVibeSync = true;
          final sync = await vibeStorage.syncWithFileSystem(
            removeMissingEntries: false,
            onEntryAdded: syncedVibeIds.add,
          );
          vibeSyncFailed = sync.failedCount > 0;
          if (ref.exists(vibeLibraryNotifierProvider)) {
            await ref.read(vibeLibraryNotifierProvider.notifier).reload();
          }
        }
      }

      final changedPaths = <String, Map<String, Object?>>{
        for (final entry in paths.entries)
          if (!appliedPathSlots[entry.key]!.exists ||
              !_deepEqual.equals(
                appliedPathSlots[entry.key]!.value,
                entry.value,
              ))
            entry.key: {
              'beforeExists': appliedPathSlots[entry.key]!.exists,
              'before': _cloneValue(appliedPathSlots[entry.key]!.value),
              'after': _cloneValue(entry.value),
            },
      };

      if (changedPaths.isNotEmpty ||
          linkedRefIds.isNotEmpty ||
          syncedVibeIds.isNotEmpty) {
        wroteUndoState = true;
        if (!appliedSettings) {
          await storage.deleteSetting(_settingsLastImportKey);
        }
        await storage.setSetting(installationImportUndoKey, {
          'at': DateTime.now().toUtc().toIso8601String(),
          'pairedBackup': pairedBackupId,
          'paths': changedPaths,
          'linkedRefIds': linkedRefIds,
          'syncedVibeIds': syncedVibeIds,
        });
      } else if (appliedSettings) {
        wroteUndoState = true;
        await storage.deleteSetting(installationImportUndoKey);
      }

      result = (
        added: accountReceipt.added,
        withoutToken: accountReceipt.withoutToken,
      );
      backup.refresh();
    } catch (_) {
      if (attemptedVibeSync) {
        try {
          if (syncedVibeIds.isNotEmpty) {
            await vibeStorage.unlinkEntryMetadata(syncedVibeIds);
          }
        } catch (rollbackError, stackTrace) {
          AppLogger.e(
            'Failed to roll back synced vibe metadata',
            rollbackError,
            stackTrace,
            'Settings',
          );
        }
      }
      if (attemptedLinkRefs) {
        try {
          if (linkedRefIds.isNotEmpty) {
            await InstallationProfile.unlinkReferenceEntries(
              refStorage,
              linkedRefIds,
            );
          }
        } catch (rollbackError, stackTrace) {
          AppLogger.e(
            'Failed to roll back linked reference entries',
            rollbackError,
            stackTrace,
            'Settings',
          );
        }
      }
      if (appliedPathSlots.isNotEmpty) {
        try {
          await _restoreFolderSlots(box, appliedPathSlots);
          _invalidateFolderProviders(ref);
          await _reloadLibraryProviders(
            ref,
            reloadRefs:
                appliedPathSlots.containsKey(
                  StorageKeys.preciseRefLibrarySavePath,
                ) ||
                attemptedLinkRefs,
            reloadVibes:
                appliedPathSlots.containsKey(StorageKeys.vibeLibrarySavePath) ||
                attemptedVibeSync,
          );
        } catch (rollbackError, stackTrace) {
          AppLogger.e(
            'Failed to roll back imported folder paths',
            rollbackError,
            stackTrace,
            'Settings',
          );
        }
      }
      if (accountReceipt != null &&
          accountReceipt.addedAccountEmails.isNotEmpty) {
        try {
          await ref
              .read(accountManagerNotifierProvider.notifier)
              .rollbackImportedAccounts(
                addedAccountEmails: accountReceipt.addedAccountEmails,
                writtenTokens: accountReceipt.writtenTokens,
                writtenAccessKeys: accountReceipt.writtenAccessKeys,
                previousDefaultAccountId:
                    accountReceipt.previousDefaultAccountId,
              );
        } catch (rollbackError, stackTrace) {
          AppLogger.e(
            'Failed to roll back imported accounts',
            rollbackError,
            stackTrace,
            'Settings',
          );
        }
      }
      if (appliedSettings) {
        try {
          await service.undoImport();
        } catch (rollbackError, stackTrace) {
          AppLogger.e(
            'Failed to roll back imported preferences',
            rollbackError,
            stackTrace,
            'Settings',
          );
        }
      }
      if (appliedSettings || wroteUndoState) {
        try {
          if (previousLastImport != null) {
            await storage.setSetting(
              _settingsLastImportKey,
              previousLastImport,
            );
          } else {
            await storage.deleteSetting(_settingsLastImportKey);
          }
          if (previousInstallUndo != null) {
            await storage.setSetting(
              installationImportUndoKey,
              previousInstallUndo,
            );
          } else {
            await storage.deleteSetting(installationImportUndoKey);
          }
        } catch (rollbackError, stackTrace) {
          AppLogger.e(
            'Failed to restore previous import undo metadata',
            rollbackError,
            stackTrace,
            'Settings',
          );
        }
      }
      backup.refresh();
      rethrow;
    }
  });
  if (context.mounted) {
    final imported = result;
    await settingsNotice(
      context,
      context.l10n.set_importInstallation,
      imported == null
          ? context.l10n.set_importInstallationChanged
          : [
              context.l10n.set_importInstallationDone(
                imported.added,
                imported.withoutToken,
              ),
              if (vibeSyncFailed)
                '${context.l10n.set_stVibes} · ${context.l10n.vibe_import_importFailed}',
              if (referenceReport != null &&
                  (referenceReport!.linkedIds.isNotEmpty ||
                      referenceReport!.alreadyLinked.isNotEmpty ||
                      referenceReport!.needsRelocation.isNotEmpty ||
                      referenceReport!.skipped.isNotEmpty))
                formatReferenceMigrationSummary(context.l10n, referenceReport!),
            ].join('\n'),
    );
  }
}

class InstallationImportPreview extends StatefulWidget {
  const InstallationImportPreview({
    super.key,
    required this.profile,
    required this.chooseDirectory,
    this.referencePreview,
    this.onReplacementsChanged,
  });
  final InstallationProfile profile;
  final Future<String?> Function() chooseDirectory;
  final PreciseRefMigrationReport? referencePreview;
  final Future<PreciseRefMigrationReport> Function(
    Map<String, String> replacements,
  )?
  onReplacementsChanged;
  @override
  State<InstallationImportPreview> createState() =>
      _InstallationImportPreviewState();
}

class _InstallationImportPreviewState extends State<InstallationImportPreview> {
  final replacements = <String, String>{};
  late PreciseRefMigrationReport? _referencePreview = widget.referencePreview;
  int _previewRevision = 0;

  Future<void> _refreshReferencePreview() async {
    final callback = widget.onReplacementsChanged;
    if (callback == null) return;
    final revision = ++_previewRevision;
    try {
      final updated = await callback(Map<String, String>.from(replacements));
      if (mounted && revision == _previewRevision) {
        setState(() => _referencePreview = updated);
      }
    } catch (_) {
      // Keep prior preview; corrupt index validation runs in the import step.
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final profile = widget.profile;
    final labels = {
      ProfileFolder.images: l.set_stSavePath,
      ProfileFolder.gallery: l.set_stRoots,
      ProfileFolder.categories: l.set_importCategoryBase,
      ProfileFolder.vibes: l.set_stVibePath,
      ProfileFolder.references: l.set_stPrPath,
    };
    final roles = <String, List<String>>{};
    for (final entry in profile.folders.entries) {
      for (final path in entry.value) {
        roles.putIfAbsent(path, () => []).add(labels[entry.key]!);
      }
    }
    return SettingsDialogFrame(
      title: l.set_importInstallation,
      width: 560,
      subtitle: Text(
        l.set_importInstallationPreview(
          profile.accounts.accounts.length,
          profile.settings.preferences.length,
        ),
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(profile.root.path),
            if (profile.settings.shortcuts != null) Text(l.set_pageShortcuts),
            if (profile.hasGalleryList &&
                profile.folders[ProfileFolder.gallery]!.isEmpty)
              Text(l.set_importEmptyGallery),
            if (_referencePreview case final report?
                when report.recoverable.isNotEmpty ||
                    report.alreadyLinked.isNotEmpty ||
                    report.needsRelocation.isNotEmpty ||
                    report.skipped.isNotEmpty)
              Text(
                formatReferenceMigrationSummary(l, report, preview: true),
                key: const Key('import-refs-report'),
              ),
            for (final entry in roles.entries)
              SettingsRow(
                title: entry.value.join(' · '),
                subtitle: [
                  replacements[entry.key] ?? entry.key,
                  if (profile.missing.contains(entry.key) &&
                      !replacements.containsKey(entry.key))
                    l.set_importMissingFolder,
                ].join('\n'),
                control: profile.missing.contains(entry.key)
                    ? SettingsBtn(
                        label: l.set_choose,
                        small: true,
                        onTap: () async {
                          final path = await widget.chooseDirectory();
                          if (mounted && path != null) {
                            setState(() => replacements[entry.key] = path);
                            await _refreshReferencePreview();
                          }
                        },
                      )
                    : null,
              ),
          ],
        ),
      ),
      actions: [
        SettingsBtn(
          label: l.common_cancel,
          onTap: () => Navigator.pop(context),
        ),
        SettingsBtn(
          label: l.set_importIt,
          tone: SettingsBtnTone.primary,
          onTap: () => Navigator.pop(context, replacements),
        ),
      ],
    );
  }
}
