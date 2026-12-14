import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/utils/localization_extension.dart';
import '../../data/models/orbit_style.dart';
import '../../data/services/work_library_service.dart';

OrbitActions orbitActions(
  BuildContext context,
  WorkLibraryService Function() library,
) {
  const key = 'orbit.style';
  final l = context.l10n;
  void report(String message) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  return (
    read: () => OrbitStyle.saved(library().preference(key)),
    save: (style) => library().setPreference(key, style.preference),
    loadFile: () async {
      try {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['json'],
        );
        final path = result?.files.single.path;
        if (path == null) return null;
        return OrbitStyle.decode(await File(path).readAsString());
      } on FormatException {
        report(l.gwSkinInvalid);
      } on FileSystemException {
        report(l.gwSkinInvalid);
      } on PlatformException {
        report(l.gwSkinInvalid);
      }
      return null;
    },
    saveFile: (style) async {
      try {
        final path = await FilePicker.platform.saveFile(
          fileName: 'star.orbit.json',
          type: FileType.custom,
          allowedExtensions: ['json'],
        );
        if (path != null) {
          await File(path).writeAsString(style.encode(), flush: true);
        }
      } on FileSystemException {
        report(l.gwSkinWrite);
      } on PlatformException {
        report(l.gwSkinWrite);
      }
    },
  );
}
