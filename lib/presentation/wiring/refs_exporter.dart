import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../../core/utils/file_name_sanitizer.dart';
import '../../core/utils/novelai_vibe_codec.dart';
import '../../core/utils/vibe_export_utils.dart';
import '../../core/utils/vibe_file_parser.dart';
import '../../core/utils/localization_extension.dart';
import '../../data/models/vibe/vibe_library_entry.dart';
import '../../data/services/vibe_file_storage_service.dart';
import '../ui/refs/refs_contract.dart';
import 'refs_mapping.dart';

class RefsExportFile {
  const RefsExportFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

class RefsExporter {
  const RefsExporter._();

  static Future<List<ParsedVibeItem>> _detailedVibes(
    VibeLibraryEntry entry, {
    required String model,
  }) async {
    final filePath = entry.filePath;
    if (filePath != null && filePath.isNotEmpty) {
      final detailed = await VibeFileStorageService().loadDetailedVibesFromFile(
        filePath,
        preferredModel: model,
      );
      if (detailed.isNotEmpty) {
        if (!entry.isBundle) {
          final first = detailed.first;
          final base = entry.toVibeReference();
          return [
            ParsedVibeItem(
              vibe: first.vibe.copyWith(
                displayName: entry.displayName,
                rawImageData: first.vibe.rawImageData ?? base.rawImageData,
                thumbnail:
                    first.vibe.thumbnail ?? base.thumbnail ?? entry.thumbnail,
                strength: base.strength,
                infoExtracted: base.infoExtracted,
              ),
              encodings: first.encodings,
            ),
          ];
        }
        return detailed;
      }
      if (entry.isBundle) {
        throw StateError(currentL10n.vibeLibrary_bundleReadFailed);
      }
    }
    final fallback = entry.isBundle
        ? refsBundleVibes(entry)
        : [entry.toVibeReference()];
    return [for (final vibe in fallback) ParsedVibeItem(vibe: vibe)];
  }

  static Map<String, dynamic> _mergedEncodingsForItem(
    ParsedVibeItem item, {
    required String fallbackModel,
  }) {
    final single = NovelAiVibeCodec.buildSingleMap(
      item.vibe,
      fallbackModel: fallbackModel,
      includeThumbnail: false,
      preservedEncodings: item.encodings,
    );
    return NovelAiVibeCodec.cloneEncodingsMap(single['encodings']);
  }

  static Future<List<RefsExportFile>> build(
    List<VibeLibraryEntry> entries,
    RefsExportPlan plan, {
    required String model,
  }) async {
    if (entries.isEmpty) {
      throw StateError(currentL10n.vibeExport_nothingToExport);
    }
    final files = <RefsExportFile>[];
    final names = <String>{};
    String unique(String name, String extension) {
      final base = FileNameSanitizer.sanitize(
        name,
        fallback: 'vibe',
        maxLength: 80,
      );
      var result = '$base.$extension';
      for (var i = 2; !names.add(result.toLowerCase()); i++) {
        result = '$base ($i).$extension';
      }
      return result;
    }

    RefsExportFile jsonFile(String name, String extension, Object json) =>
        RefsExportFile(
          unique(name, extension),
          Uint8List.fromList(
            utf8.encode(const JsonEncoder.withIndent('  ').convert(json)),
          ),
        );
    if (plan.format == RefsExportFormat.bundle) {
      final items = <ParsedVibeItem>[];
      for (final entry in entries) {
        items.addAll(await _detailedVibes(entry, model: model));
      }
      files.add(
        jsonFile(
          entries.length == 1 ? entries.single.name : 'vibe-bundle',
          'naiv4vibebundle',
          NovelAiVibeCodec.buildBundleMap(
            [for (final item in items) item.vibe],
            fallbackModel: model,
            includeThumbnails: plan.thumbnails,
            preservedEncodings: [for (final item in items) item.encodings],
          ),
        ),
      );
    } else {
      for (final entry in entries) {
        final items = await _detailedVibes(entry, model: model);
        final vibes = [for (final item in items) item.vibe];
        final preservedEncodings = [for (final item in items) item.encodings];
        switch (plan.format) {
          case RefsExportFormat.vibeFile:
            Map<String, dynamic>? original;
            final filePath = entry.filePath;
            if (filePath != null && filePath.isNotEmpty) {
              final ext = p.extension(filePath).toLowerCase();
              if (ext == '.naiv4vibe' || ext == '.naiv4vibebundle') {
                final sourceFile = File(filePath);
                if (await sourceFile.exists()) {
                  try {
                    final decoded = jsonDecode(await sourceFile.readAsString());
                    if (decoded is Map<String, dynamic>) original = decoded;
                  } catch (_) {
                    original = null;
                  }
                }
              }
            }
            final json =
                original ??
                (entry.isBundle
                    ? NovelAiVibeCodec.buildBundleMap(
                        vibes,
                        fallbackModel: model,
                        includeThumbnails: plan.thumbnails,
                        preservedEncodings: preservedEncodings,
                      )
                    : NovelAiVibeCodec.buildSingleMap(
                        vibes.single,
                        name: entry.name,
                        fallbackModel: model,
                        includeThumbnail: plan.thumbnails,
                        preservedEncodings: preservedEncodings.firstOrNull,
                      ));
            if (!entry.isBundle && entry.name.trim().isNotEmpty) {
              json['name'] = entry.name;
            }
            if (!entry.isBundle &&
                plan.thumbnails &&
                entry.thumbnail != null &&
                entry.thumbnail!.isNotEmpty) {
              json['thumbnail'] = NovelAiVibeCodec.imageDataUri(
                entry.thumbnail!,
              );
            }
            if (!plan.thumbnails) {
              json.remove('thumbnail');
              final children = json['vibes'];
              if (children is List) {
                for (final child in children.whereType<Map>()) {
                  child.remove('thumbnail');
                }
              }
            }
            files.add(
              jsonFile(
                entry.name,
                entry.isBundle ? 'naiv4vibebundle' : 'naiv4vibe',
                json,
              ),
            );
          case RefsExportFormat.png:
            final carrier = VibeExportUtils.selectCarrierCandidate(
              entry,
              vibes: vibes,
            );
            if (carrier == null) {
              throw StateError(
                '${currentL10n.preciseRefLib_imageMissing} (${entry.displayName})',
              );
            }
            final configured = plan.thumbnails
                ? vibes
                : [
                    for (final v in vibes)
                      v.hasVibeEncoding || v.canReencodeFromRawSource
                          ? v.copyWith(thumbnail: null)
                          : v,
                  ];
            files.add(
              RefsExportFile(
                unique(entry.name, 'png'),
                await VibeExportUtils.buildEmbeddedPngBytes(
                  vibes: configured,
                  carrierImageBytes: carrier.bytes,
                  defaultModel: model,
                  preservedEncodings: preservedEncodings,
                ),
              ),
            );
          case RefsExportFormat.encoded:
            if (items.any(
              (item) =>
                  !item.vibe.hasVibeEncoding &&
                  NovelAiVibeCodec.allEncodings(item.encodings).isEmpty,
            )) {
              throw StateError(currentL10n.vibeExport_nothingToExport);
            }
            files.add(
              jsonFile(entry.name, 'json', {
                'vibes': [
                  for (final item in items)
                    {
                      'name': item.vibe.displayName,
                      'encoding': item.vibe.vibeEncoding,
                      'model': item.vibe.encodingModel,
                      'strength': item.vibe.strength,
                      'information_extracted': item.vibe.infoExtracted,
                      'encodings': _mergedEncodingsForItem(
                        item,
                        fallbackModel: model,
                      ),
                    },
                ],
              }),
            );
          case RefsExportFormat.bundle:
            break;
        }
      }
    }
    if (!plan.zip) return files;
    final archive = Archive();
    for (final file in files) {
      archive.addFile(ArchiveFile(file.name, file.bytes.length, file.bytes));
    }
    final zip = ZipEncoder().encode(archive);
    if (zip == null) throw StateError(currentL10n.vibeExport_nothingToExport);
    return [RefsExportFile('vibe-export.zip', Uint8List.fromList(zip))];
  }

  static Future<List<String>> export(
    List<VibeLibraryEntry> entries,
    RefsExportPlan plan, {
    required String model,
  }) async {
    if (plan.folder.trim().isEmpty) {
      throw ArgumentError(currentL10n.vibeExport_nothingToExport);
    }
    final files = await build(entries, plan, model: model);
    final directory = Directory(plan.folder);
    await directory.create(recursive: true);
    final paths = <String>[];
    for (final output in files) {
      final baseName = p.basenameWithoutExtension(output.name);
      final extension = p.extension(output.name);
      File? created;
      String? chosenPath;
      for (var i = 1; ; i++) {
        final candidateName = i == 1 ? output.name : '$baseName ($i)$extension';
        final candidatePath = p.join(directory.path, candidateName);
        final existingType = await FileSystemEntity.type(
          candidatePath,
          followLinks: false,
        );
        if (existingType != FileSystemEntityType.notFound) continue;
        final candidate = File(candidatePath);
        try {
          // 原子独占创建，避免并发导出覆盖同名文件，也避开同名目录冲突。
          await candidate.create(exclusive: true);
          created = candidate;
          chosenPath = candidatePath;
          break;
        } on FileSystemException {
          final afterType = await FileSystemEntity.type(
            candidatePath,
            followLinks: false,
          );
          if (afterType != FileSystemEntityType.notFound) continue;
          rethrow;
        }
      }
      try {
        await created.writeAsBytes(output.bytes, flush: true);
      } catch (_) {
        try {
          if (await created.exists()) await created.delete();
        } catch (_) {}
        rethrow;
      }
      paths.add(chosenPath);
    }
    return paths;
  }
}
