part of 'work_library_service.dart';

extension WorkshopFiles on WorkLibraryService {
  // Private navigation preferences never enter a draft, playable package or
  // the shared project file tree.
  File _pageOrderFile(Directory root) =>
      File(p.join(root.parent.path, 'project-page-order.json'));

  List<String> pageOrder(Directory root) {
    final file = _pageOrderFile(root);
    if (!file.existsSync()) return [];
    try {
      final order = jsonDecode(file.readAsStringSync());
      if (order is List) return order.whereType<String>().toSet().toList();
    } on FormatException {
      // A damaged preference should leave all pages in their natural order.
    }
    return [];
  }

  void setPageOrder(Directory root, List<String> order) =>
      _pageOrderFile(root).writeAsStringSync(jsonEncode(order));

  // Chat state stays under workspaces/. Only files/ is shared with the tree.
  Directory projectFiles(GameProject project) {
    final id = project.id;
    if (!validProjectName(id)) {
      throw const FormatException('Invalid project directory');
    }
    final root = Directory(p.join(designerDirectory(id).path, 'files'))
      ..createSync(recursive: true);
    for (final doc in project.documents) {
      // Preserve the original attachment for art references and design undo.
      // Each snapshot is copied once, even if the user later moves the file.
      final key = 'files.$id.${sha256.convert(utf8.encode(jsonEncode(doc)))}';
      if (preference(key) != null) continue;
      var name = p
          .basename(doc.path)
          .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
          .trim();
      if (!validProjectName(name)) name = 'document';
      if (doc.art case final asset?) {
        final original = artwork(asset);
        if (!original.existsSync()) continue;
        if (!isProjectImage(name)) name += '.jpg';
        final copy = uniqueProjectFile(root, name);
        original.copySync(copy.path);
        if (doc.text.isNotEmpty) {
          uniqueProjectFile(
            root,
            '${p.basename(copy.path)}.md',
          ).writeAsStringSync(doc.text);
        }
      } else {
        if (!isProjectText(name)) name += '.md';
        uniqueProjectFile(root, name).writeAsStringSync(doc.text);
      }
      setPreference(key, 1);
    }
    return root;
  }
}
