import 'dart:typed_data';

import 'writing_studio/writing_studio_models.dart';

/// The root book can coexist with sub-books even after a folder is converted to
/// a series. The active tab and display labels never identify an edition.
typedef BookSource = ({String project, String node});

typedef LibrarySave = ({String id, int edition, int number});

extension PublicationSource on WritingWorkspaceSnapshot {
  WritingFreeNode? get bookNode {
    if (bodyDirectory == '正文') return null;
    return writingTreeNodes(freeNodes)
        .where((n) => n.isBook && (n.bookKey ?? n.label) == activeWorld)
        .singleOrNull;
  }

  BookSource? get source {
    if (missingRoot || workspaceWide) return null;
    if (bodyDirectory == '正文') return (project: project.id, node: '');
    final node = bookNode;
    if (node == null || node.id.isEmpty) return null;
    return (project: project.id, node: node.id);
  }

  String? worldForSource(BookSource key) {
    if (missingRoot || project.id != key.project) return null;
    if (key.node.isEmpty) return rootBook;
    final book = writingTreeNodes(
      freeNodes,
    ).where((node) => node.isBook && node.id == key.node).singleOrNull;
    return book?.bookKey ?? book?.label;
  }

  String get publicationTitle => bookNode?.label ?? activeWorld;
}

enum LibraryArt { cover, banner, logo }

typedef JacketArt = ({Uint8List? cover, Uint8List? logo, bool overlay});

enum WorkKind { book, adventure }

/// Presentation stays local to the library. Changing these fields never
/// renames the source, republishes text or rewrites a running edition.
typedef WorkImprint = ({
  int? print,
  String author,
  String subtitle,
  String synopsis,
});
const emptyImprint = (print: null, author: '', subtitle: '', synopsis: '');

class LibraryWork {
  const LibraryWork({
    required this.id,
    required this.kind,
    required this.source,
    required this.title,
    required this.listed,
    required this.edition,
    required this.words,
    required this.count,
    required this.favorite,
    required this.group,
    required this.lastUsed,
    this.imprint = emptyImprint,
    this.accession = 1,
    this.opened,
  });

  final String id, title, group;
  bool get stageRp => kind == WorkKind.adventure && source.node == 'rp';
  bool get importedGame =>
      kind == WorkKind.adventure && source.node == 'package';
  final BookSource source;
  final WorkKind kind;
  final bool listed, favorite;
  final int edition, words, count, lastUsed, accession;
  final WorkImprint imprint;
  final int? opened;
}

typedef ReadingPlace = ({String chapter, double offset});

class ReadingChapter {
  const ReadingChapter(this.id, this.title, this.words, this.bookmark);
  final String id, title;
  final int words;
  final double? bookmark;
}

class ReadingEdition {
  const ReadingEdition(
    this.work,
    this.chapters,
    this.position, {
    required this.needsLocation,
  });
  final LibraryWork work;
  final List<ReadingChapter> chapters;
  final ReadingPlace? position;
  final bool needsLocation;
}
