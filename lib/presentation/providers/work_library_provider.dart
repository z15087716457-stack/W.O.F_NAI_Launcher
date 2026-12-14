import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../data/services/work_library_service.dart';
import 'writing_studio/writing_studio_provider.dart';

final gameProjectIdProvider = StateProvider<String?>((ref) => null);

final workLibraryProvider = Provider<WorkLibraryService>((ref) {
  final root = ref.watch(writingStudioServiceProvider).registryFile.parent;
  final library = WorkLibraryService(Directory(p.join(root.path, 'library')));
  ref.onDispose(library.close);
  return library;
});
