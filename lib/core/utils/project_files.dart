import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

bool validProjectName(String name) =>
    name.isNotEmpty &&
    !name.startsWith('.') &&
    !name.endsWith('.') &&
    !RegExp(
      r'[<>:"/\\|?*\x00-\x1f]|^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)',
      caseSensitive: false,
    ).hasMatch(name);

File uniqueProjectFile(Directory parent, String name) {
  var path = p.join(parent.path, name);
  for (
    var n = 2;
    FileSystemEntity.typeSync(path, followLinks: false) !=
        FileSystemEntityType.notFound;
    n++
  ) {
    path = p.join(
      parent.path,
      '${p.basenameWithoutExtension(name)} ($n)${p.extension(name)}',
    );
  }
  return File(path);
}

bool isProjectText(String path) => const {
  '.md',
  '.txt',
  '.markdown',
  '.json',
  '.lorebook',
  '.csv',
  '.tsv',
  '.yaml',
  '.yml',
  '.html',
  '.css',
  '.js',
  '.xml',
  '.ini',
  '.log',
  '.toml',
  '.svg',
}.contains(p.extension(path).toLowerCase());
bool isProjectImage(String path) => const {
  '.jpg',
  '.jpeg',
  '.png',
  '.webp',
  '.gif',
  '.bmp',
  '.avif',
}.contains(p.extension(path).toLowerCase());

List<FileSystemEntity> projectChildren(Directory directory) {
  if (!directory.existsSync()) return [];
  final entries = directory.listSync(followLinks: false).where((e) {
    final name = p.basename(e.path).toLowerCase();
    return e is! Link &&
        !name.startsWith('.') &&
        !const {
          'node_modules',
          '__pycache__',
          'thumbs.db',
          'desktop.ini',
        }.contains(name);
  }).toList();
  entries.sort(
    (a, b) => (a is Directory) == (b is Directory)
        ? a.path.toLowerCase().compareTo(b.path.toLowerCase())
        : a is Directory
        ? -1
        : 1,
  );
  return entries;
}

/// Manual order belongs to the project, outside the directory shared with
/// the designer. New files follow the known entries in normal disk order.
class ProjectFileOrder {
  ProjectFileOrder(this.root)
    : _index = File(p.join(root.parent.path, 'project-files-order.json')) {
    if (!_index.existsSync()) return;
    try {
      final data = jsonDecode(_index.readAsStringSync());
      if (data is Map<String, dynamic>) {
        for (final entry in data.entries) {
          if (entry.value case final List items) {
            _folders[entry.key] = items.whereType<String>().toList();
          }
        }
      }
    } on FormatException {
      // A damaged ordering preference must not hide any project files.
    }
  }
  final Directory root;
  final File _index;
  final _folders = <String, List<String>>{};
  String _key(Directory dir) => p.relative(dir.path, from: root.path);

  List<FileSystemEntity> children(Directory dir) {
    final disk = projectChildren(dir);
    final names = _folders[_key(dir)];
    if (names == null) return disk;
    final entries = {for (final item in disk) p.basename(item.path): item};
    return [
      for (final name in names)
        if (entries.remove(name) case final item?) item,
      ...entries.values,
    ];
  }

  /// Reordering siblings only updates the index. A rename keeps its slot,
  /// and moving a folder carries its children's order with it.
  FileSystemEntity place(
    FileSystemEntity item,
    Directory dir,
    String name, {
    String? anchor,
    bool after = false,
    bool trash = false,
  }) {
    final target = p.normalize(p.join(dir.path, name));
    final original = p.normalize(item.path);
    final same = p.equals(dir.path, item.parent.path);
    final siblings = children(
      item.parent,
    ).map((f) => p.basename(f.path)).toList();
    final oldIndex = siblings.indexOf(p.basename(original));
    if (oldIndex < 0) {
      throw FileSystemException('Missing project entry', original);
    }
    siblings.removeAt(oldIndex);
    final dest = same
        ? siblings
        : children(dir).map((f) => p.basename(f.path)).toList();
    final slot = anchor == null ? -1 : dest.indexOf(anchor);
    final index = slot < 0
        ? (same && original != target ? oldIndex : dest.length)
        : slot + (after ? 1 : 0);
    if (original != target) {
      if (!validProjectName(name) ||
          p.isWithin(original, dir.path) ||
          p.equals(original, dir.path) ||
          FileSystemEntity.typeSync(target, followLinks: false) !=
              FileSystemEntityType.notFound) {
        throw FileSystemException('Invalid project destination', target);
      }
      item = item.renameSync(target);
      if (item is Directory) {
        final before = p.relative(original, from: root.path), next = _key(item);
        for (final key
            in _folders.keys
                .where((k) => k == before || p.isWithin(before, k))
                .toList()) {
          final order = _folders.remove(key)!;
          if (!trash) _folders[next + key.substring(before.length)] = order;
        }
      }
    }
    _folders[_key(Directory(p.dirname(original)))] = siblings;
    if (!trash) {
      dest.insert(index, name);
      _folders[_key(dir)] = dest;
    }
    _index.writeAsStringSync(jsonEncode(_folders), flush: true);
    return item;
  }
}
