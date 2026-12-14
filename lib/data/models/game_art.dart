part of 'game_project.dart';

/// Jobs live outside the playable edition. Only a chosen image reaches a
/// scene, a jacket slot or the project's private reference collection.
enum ArtRole {
  cover,
  banner,
  logo,
  backdrop,
  portrait,
  expression,
  style,
  resource;

  bool get jacket => index <= logo.index;
  bool get staged => this == backdrop || this == portrait || this == expression;
  bool get transparent =>
      this == portrait || this == expression || this == logo;
}

class GameArtBrief {
  GameArtBrief({
    required this.project,
    required this.name,
    required this.role,
    required this.width,
    required this.height,
    this.target = '',
    this.note = '',
    String? id,
    this.selected,
    List<String>? candidates,
    List<String>? references,
    List<String>? deliveries,
  }) : id = id ?? const Uuid().v4(),
       candidates = candidates ?? [],
       references = references ?? [],
       deliveries = deliveries ?? [] {
    if (name.trim().isEmpty ||
        width < 1 ||
        height < 1 ||
        role.staged && target.isEmpty) {
      throw const FormatException('Missing title, dimensions or scene');
    }
  }
  final String id, project, target;
  String name, note;
  final ArtRole role;
  int width, height;
  final List<String> candidates, references, deliveries;
  String? selected;
  String? get delivered => deliveries.lastOrNull;
  String get ratio =>
      '${width ~/ width.gcd(height)}∶${height ~/ width.gcd(height)}';
  bool get ready => selected != null && selected != delivered;
  void offer(String image) {
    if (!candidates.contains(image)) candidates.add(image);
    selected = image;
  }

  void toggleReference(String image) {
    if (!references.remove(image)) references.add(image);
  }

  void retract(String image) {
    if (deliveries.contains(image)) return;
    candidates.remove(image);
    if (selected == image) selected = delivered ?? candidates.lastOrNull;
  }

  GameScene? scene(GameProject p) =>
      p.pages.where((s) => s.id == target).firstOrNull;
  String? installed(GameProject p) => switch (role) {
    ArtRole.backdrop => scene(p)?.art,
    ArtRole.portrait => scene(p)?.portrait,
    ArtRole.expression => scene(p)?.expression,
    ArtRole.style ||
    ArtRole.resource => p.documents.where((e) => e.id == id).firstOrNull?.art,
    _ => p.jacket[role.name],
  };

  /// Only a delivery can be installed. Changing a portrait never carries
  /// the old expression onto an unrelated canvas.
  bool install(GameProject p) {
    if (p.id != project || delivered == null) return false;
    final image = delivered!;
    final page = scene(p);
    if (role.staged && page == null) return false;
    switch (role) {
      case ArtRole.backdrop:
        page!.art = image;
      case ArtRole.portrait:
        if (page!.portrait != image) page.expression = null;
        page.portrait = image;
      case ArtRole.expression:
        page!.expression = image;
      case ArtRole.resource || ArtRole.style:
        final d = p.documents.where((e) => e.id == id).firstOrNull;
        if (d == null) {
          p.documents.add(GameDocument(id, name, art: image));
        } else {
          d.art = image;
        }
      default:
        p.jacket[role.name] = image;
    }
    return true;
  }

  ProgramState get brief => {
    'id': id,
    'name': name,
    'role': role.name,
    'width': width,
    'height': height,
    if (target.isNotEmpty) 'target': target,
    if (note.isNotEmpty) 'note': note,
    if (references.isNotEmpty) 'references': references,
    if (delivered != null) 'delivered': delivered,
  };
  ProgramState toJson() => {
    ...brief,
    'project': project,
    'candidates': candidates,
    'selected': selected,
    'deliveries': deliveries,
  };
  factory GameArtBrief.fromJson(ProgramState data) => GameArtBrief(
    id: data['id'],
    project: data['project'],
    name: data['name'],
    target: data['target'] ?? '',
    role: ArtRole.values.byName(data['role']),
    note: data['note'] ?? '',
    width: data['width'],
    height: data['height'],
    selected: data['selected'],
    candidates: List<String>.from(data['candidates'] ?? []),
    references: List<String>.from(data['references'] ?? []),
    deliveries: List<String>.from(data['deliveries'] ?? []),
  );
}
