import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:image/image.dart' as img;

import '../../core/utils/localization_extension.dart';
import '../../data/models/work_library.dart';
import '../../data/services/gallery/gallery_filter_service.dart';
import '../../data/services/gallery/unified_gallery_service.dart';
import '../ui/kit/ui_preview_image.dart';
import '../ui/kit/ui_studio_dialog.dart';
import '../ui/work_library/artwork_picker.dart';
import 'lazy_bytes_image.dart';

Future<String?> _file() async {
  final result = await FilePicker.platform.pickFiles(type: FileType.image);
  return result?.files.single.path;
}

Future<Uint8List?> pickLibraryImage(BuildContext context) => _copy(
  pickArtworkPath(context, context.l10n.gwMediaAssets, contain: true),
  null,
);
Future<Uint8List?> pickJacketImage(BuildContext context, LibraryArt slot) {
  final l = context.l10n;
  final title = switch (slot) {
    LibraryArt.cover => l.wlCovers,
    LibraryArt.logo => l.wlLogo,
    LibraryArt.banner => l.wlBanner,
  };
  return _copy(
    pickArtworkPath(
      context,
      title,
      aspectRatio: slot == LibraryArt.cover ? .75 : 1.55,
      contain: slot == LibraryArt.logo,
    ),
    slot,
  );
}

Future<String?> pickArtworkPath(
  BuildContext context,
  String title, {
  double aspectRatio = 1,
  bool contain = false,
}) => showStudioDialog<String>(
  context: context,
  builder: (_) => Consumer(
    builder: (_, ref, _) {
      final service = ref.watch(galleryServiceProvider);
      return ArtworkPicker(
        key: ObjectKey(service),
        title: title,
        aspectRatio: aspectRatio,
        contain: contain,
        openFile: _file,
        load: !service.isInitialized && service is! ErrorGalleryService
            ? null
            : (query, favorites, start, count) async {
                final page = await service.queryRecords(
                  FilterCriteria(
                    searchQuery: query,
                    showFavoritesOnly: favorites,
                  ),
                  offset: start,
                  limit: count,
                );
                return (
                  total: page.totalCount,
                  items: [
                    for (final row in page.records)
                      (
                        name: p.basename(row.path),
                        path: row.path,
                        preview: PreviewImageProvider(
                          LazyBytesImage.file(File(row.path)),
                          262,
                          262,
                        ),
                      ),
                  ],
                );
              },
      );
    },
  ),
);

/// Store a bounded local copy. The source path stays outside the game.
Future<Uint8List?> _copy(Future<String?> source, LibraryArt? slot) async {
  final path = await source;
  if (path == null) return null;
  return compute(_prepare, (path: path, slot: slot));
}

Uint8List _prepare(({String path, LibraryArt? slot}) input) {
  final decoded = img.decodeImage(File(input.path).readAsBytesSync());
  if (decoded == null) throw const FormatException('Image');
  var image = img.bakeOrientation(decoded);
  final (maxWidth, maxHeight) = switch (input.slot) {
    LibraryArt.cover => (800, 1200),
    LibraryArt.logo => (960, 480),
    LibraryArt.banner => (1600, 900),
    null => (1920, 1440),
  };
  if (image.width > maxWidth || image.height > maxHeight) {
    final wide = image.width * maxHeight >= image.height * maxWidth;
    image = img.copyResize(
      image,
      width: wide ? maxWidth : null,
      height: wide ? null : maxHeight,
      interpolation: img.Interpolation.average,
    );
  }
  if (input.slot == LibraryArt.logo) return img.encodePng(image);
  return img.encodeJpg(image, quality: 92);
}
