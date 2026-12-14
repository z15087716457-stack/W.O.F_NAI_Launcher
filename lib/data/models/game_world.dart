import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'text_studio/text_studio_models.dart';

/// Shared books are pinned in the draft. Each refresh replaces only the
/// selected source, so edits to a shelf never change an edition or a save.
class GameWorld {
  GameWorld({
    Iterable<TextLorebookEntry> entries = const [],
    Iterable<String> categories = LorebookCategories.defaultCategories,
    Map<String, String> icons = const {},
    Map<String, String> books = const {},
    Map<String, String> profiles = const {},
    Iterable<String> excluded = const [],
    this.actorCategory = '角色',
    this.player,
    this.budget = 0,
    this.depth = 6,
    this.recursive = true,
  }) : entries = entries.toList(),
       categories = [...categories],
       icons = {...icons},
       books = {...books},
       profiles = {...profiles},
       excluded = {...excluded};

  final List<TextLorebookEntry> entries;
  final List<String> categories;
  final Map<String, String> icons, books, profiles;
  final Set<String> excluded;
  String actorCategory;
  String? player;
  int budget, depth;
  bool recursive;

  bool isActor(TextLorebookEntry entry) =>
      (actorCategory.isNotEmpty && entry.category == actorCategory) ||
      entry.profile.isNotEmpty ||
      profiles.containsKey(entry.id) ||
      entry.id == player;

  TextLorebookEntry? get protagonist =>
      entries.where((e) => e.id == player && enabled(e)).firstOrNull;

  bool enabled(TextLorebookEntry entry) =>
      entry.enabled && !excluded.contains(entry.id);

  void toggle(TextLorebookEntry entry) {
    if (entry.groupId == null) {
      put(entry.copyWith(enabled: !entry.enabled));
    } else if (!excluded.remove(entry.id)) {
      excluded.add(entry.id);
    }
  }

  void put(TextLorebookEntry entry) {
    final index = entries.indexWhere((e) => e.id == entry.id);
    if (index == -1) {
      entries.add(entry);
    } else {
      entries[index] = entry;
    }
    if (entry.category.isNotEmpty && !categories.contains(entry.category)) {
      categories.add(entry.category);
    }
  }

  void remove(Set<String> ids) {
    entries.removeWhere((e) => ids.contains(e.id));
    excluded.removeAll(ids);
    profiles.removeWhere((id, _) => ids.contains(id));
    if (ids.contains(player)) player = null;
  }

  void unmount(String id) {
    books.remove(id);
    remove({
      for (final e in entries)
        if (e.groupId == id) e.id,
    });
  }

  Iterable<TextLorebookEntry> inBook(String id) =>
      entries.where((e) => e.groupId == id);

  /// Count rows affected, including removals, before adopting a new revision.
  List<String> differences(String book, Iterable<TextLorebookEntry> fresh) {
    final before = {for (final e in inBook(book)) e.id: e};
    final changed = <String>[];
    for (final e in fresh) {
      final old = before.remove(e.id);
      if (jsonEncode(old) != jsonEncode(e)) changed.add(e.name);
    }
    return [...changed, for (final e in before.values) e.name];
  }

  void mount(TextLorebookGroup group, List<TextLorebookEntry> rows) {
    final scope = inBook(group.id).map((e) => e.id).toSet();
    final incoming = {for (final e in rows) e.id};
    remove(scope.difference(incoming));
    // An entry can move between shelf books while the draft still pins
    // its previous book. Follow that ID once, keeping local overrides.
    entries.removeWhere((e) => incoming.contains(e.id));
    books[group.id] = group.name;
    entries.addAll(rows);
    for (final e in group.lorebookCategoryIcons.entries) {
      icons.putIfAbsent(e.key, () => e.value);
    }
  }

  TextLorebookEntry localCopy(TextLorebookEntry original) {
    final result = original.copyWith(
      id: const Uuid().v4(),
      clearGroupId: true,
      clearStoryId: true,
    );
    if (original.groupId != null) excluded.add(original.id);
    if (player == original.id) player = result.id;
    put(result);
    return result;
  }

  void recategorize({
    required List<String> names,
    required Map<String, String> symbols,
    required Map<String, String> renamed,
    required Set<String> deleted,
  }) {
    String category(String s) => deleted.contains(s) ? '' : renamed[s] ?? s;
    actorCategory = category(actorCategory);
    categories
      ..clear()
      ..addAll(names);
    icons
      ..clear()
      ..addAll(symbols);
    for (final (i, e) in entries.indexed) {
      if (e.groupId == null && e.category != category(e.category)) {
        entries[i] = e.copyWith(category: category(e.category));
      }
    }
  }

  Iterable<TextLorebookEntry> get resolved sync* {
    for (final e in entries) {
      yield e.copyWith(
        enabled: enabled(e),
        clearStoryId: true,
        clearGroupId: true,
      );
    }
  }

  List<String> get labels => LorebookCategories.effectiveCategories(
    defined: categories,
    entries: entries,
  );

  String exportBook(String title) =>
      const JsonEncoder.withIndent('  ').convert({
        'lorebookVersion': 6,
        if (title.trim().isNotEmpty) 'name': title.trim(),
        'categories': labels,
        if (icons.isNotEmpty) 'categoryIcons': icons,
        if (actorCategory != '角色') 'actorCategory': actorCategory,
        'entries': [
          for (final e in resolved) e.copyWith(clearIllustration: true),
        ],
      });

  Map<String, dynamic> encode({required bool draft}) => {
    'entries': (draft ? entries : resolved).toList(),
    'categories': draft ? categories : labels,
    if (icons.isNotEmpty) 'icons': icons,
    if (draft) ...{
      if (books.isNotEmpty) 'books': books,
      if (profiles.isNotEmpty) 'profiles': profiles,
      if (excluded.isNotEmpty) 'excluded': excluded.toList(),
    },
    if (actorCategory != '角色') 'actorCategory': actorCategory,
    if (player != null) 'player': player,
    if (budget != 0) 'budget': budget,
    if (depth != 6) 'depth': depth,
    if (!recursive) 'recursive': false,
  };

  factory GameWorld.decode(Map<String, dynamic> data) {
    final entries = [
      for (final e in data['entries'] ?? []) TextLorebookEntry.fromJson(e),
    ];
    final ids = <String>{};
    for (final e in entries) {
      if (e.id.trim().isEmpty ||
          !ids.add(e.id) ||
          e.name.trim().isEmpty ||
          e.storyId != null) {
        throw const FormatException('Invalid world entry');
      }
    }
    final books = Map<String, String>.from(data['books'] ?? {});
    if (entries.any(
          (e) => e.groupId != null && !books.containsKey(e.groupId),
        ) ||
        data['player'] != null && !ids.contains(data['player'])) {
      throw const FormatException('Missing world reference');
    }
    return GameWorld(
      entries: entries,
      categories: List<String>.from(
        data['categories'] ?? LorebookCategories.defaultCategories,
      ),
      icons: Map<String, String>.from(data['icons'] ?? {}),
      books: books,
      profiles: Map<String, String>.from(data['profiles'] ?? {}),
      excluded: List<String>.from(data['excluded'] ?? []),
      actorCategory: data['actorCategory'] ?? '角色',
      player: data['player'],
      budget: ((data['budget'] as int?) ?? 0).clamp(0, 65536),
      depth: ((data['depth'] as int?) ?? 6).clamp(1, 30),
      recursive: data['recursive'] ?? true,
    );
  }
}
