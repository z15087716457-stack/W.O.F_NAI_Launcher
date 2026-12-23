part of 'pill_document.dart';

/// UTF-16 body start in the original marker-bearing text. [gap] counts the
/// separator immediately before it. Splitting never normalizes that text.
class PromptSection {
  const PromptSection({
    required this.id,
    required this.title,
    required this.offset,
    this.gap = 0,
    this.enabled = true,
    this.collapsed = false,
  });

  final String id, title;
  final int offset, gap;
  final bool enabled, collapsed;
  int get boundary => offset - gap;

  PromptSection copyWith({
    int? offset,
    int? gap,
    String? title,
    bool? enabled,
    bool? collapsed,
  }) => PromptSection(
    id: id,
    title: title ?? this.title,
    offset: offset ?? this.offset,
    gap: gap ?? this.gap,
    enabled: enabled ?? this.enabled,
    collapsed: collapsed ?? this.collapsed,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'offset': offset,
    if (gap > 0) 'gap': gap,
    if (!enabled) 'enabled': false,
    if (collapsed) 'collapsed': true,
  };

  static final _separator = RegExp(r'[,，\s]');
  static bool _safe(String text, int pos) =>
      pos >= 0 &&
      pos <= text.length &&
      (pos == 0 ||
          pos == text.length ||
          (text.codeUnitAt(pos) & 0xfc00) != 0xdc00);

  static List<PromptSection> decode(Object? json, String text) {
    if (json is! List) return const [];
    final ids = <String>{};
    final items = <PromptSection>[];
    for (final raw in json) {
      if (raw is! Map) continue;
      final id = raw['id'],
          title = raw['title'],
          offset = raw['offset'],
          gap = raw['gap'] ?? 0;
      if (id is! String ||
          id.isEmpty ||
          title is! String ||
          title.trim().isEmpty ||
          offset is! int ||
          !_safe(text, offset) ||
          gap is! int ||
          gap < 0 ||
          offset - gap < (items.lastOrNull?.offset ?? 0) ||
          text
              .substring(offset - gap, offset)
              .replaceAll(_separator, '')
              .isNotEmpty ||
          !ids.add(id)) {
        continue;
      }
      items.add(
        PromptSection(
          id: id,
          title: title,
          offset: offset,
          gap: gap,
          enabled: raw['enabled'] != false,
          collapsed: raw['collapsed'] == true,
        ),
      );
    }
    return List.unmodifiable(items);
  }

  /// Whole-document actions (block insertion, unwrap and external edits).
  /// Local typing supplies explicit boundaries, including coincident empty ones.
  static List<PromptSection> rebase(
    List<PromptSection> items,
    String before,
    String after,
  ) {
    if (items.isEmpty || before == after) return items;
    var start = 0, end = before.length, tail = after.length;
    while (start < end && start < tail && before[start] == after[start]) {
      start++;
    }
    while (end > start && tail > start && before[end - 1] == after[tail - 1]) {
      end--;
      tail--;
    }
    int remap(int index) {
      final pos = index <= start
          ? index
          : index >= end
          ? index + tail - end
          : start;
      return _safe(after, pos) ? pos : pos - 1;
    }

    return [
      for (final item in items)
        item.copyWith(
          offset: remap(item.offset),
          gap:
              item.boundary >= end && item.offset > start ||
                  item.offset <= start
              ? item.gap
              : 0,
        ),
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is PromptSection &&
      id == other.id &&
      title == other.title &&
      offset == other.offset &&
      gap == other.gap &&
      enabled == other.enabled &&
      collapsed == other.collapsed;
  @override
  int get hashCode => Object.hash(id, title, offset, gap, enabled, collapsed);
}

class PromptSectionBody {
  const PromptSectionBody(this.header, this.text, this.separator);
  final PromptSection? header;
  final String text, separator;
  int get start => header?.offset ?? 0;
  String get id => header?.id ?? '';
  int get end => start + text.length;

  List<PromptReading> readingsIn(PillDocument doc, {int at = 0}) => [
    for (final r in doc.readings)
      if (r.start >= start && r.end <= end)
        PromptReading(
          start: r.start - start + at,
          end: r.end - start + at,
          source: r.source,
          translation: r.translation,
          languageCode: r.languageCode,
          needsReview: r.needsReview,
          perSegment: r.perSegment,
        ),
  ];
}

extension PromptSections on PillDocument {
  List<PromptSectionBody> get bodies => [
    if (sections.isEmpty || sections.first.boundary > 0)
      PromptSectionBody(
        null,
        text.substring(0, sections.firstOrNull?.boundary),
        '',
      ),
    for (var i = 0; i < sections.length; i++) _body(i),
  ];

  PromptSectionBody _body(int i) {
    final s = sections[i];
    return PromptSectionBody(
      s,
      text.substring(
        s.offset,
        i + 1 < sections.length ? sections[i + 1].boundary : null,
      ),
      text.substring(s.boundary, s.offset),
    );
  }

  PromptSectionBody? body(String id) {
    if (id.isEmpty) {
      return sections.isNotEmpty && sections.first.boundary == 0
          ? null
          : PromptSectionBody(
              null,
              text.substring(0, sections.firstOrNull?.boundary),
              '',
            );
    }
    final i = sections.indexWhere((s) => s.id == id);
    return i < 0 ? null : _body(i);
  }

  String get enabledText {
    if (sections.every((s) => s.enabled)) return text;
    final out = StringBuffer();
    for (final part in bodies) {
      if (part.header?.enabled == false || part.text.isEmpty) continue;
      if (out.isNotEmpty) out.write(_join(out, part.separator, part.text));
      out.write(part.text);
    }
    return out.toString();
  }

  /// Use the same lexer as translation. Quoted literals, nested groups,
  /// XML and numeric emphasis cannot be split even if they contain commas.
  Iterable<int> get sectionBreaks sync* {
    var depth = 0;
    for (final token in NaiPromptSyntax.scan(text)) {
      if (token.kind == NaiPromptTokenKind.prefix) {
        depth++;
        continue;
      }
      if (token.kind == NaiPromptTokenKind.closure && depth > 0) {
        depth--;
        continue;
      }
      if (depth != 0) continue;
      if (token.kind == NaiPromptTokenKind.comma) yield token.end;
      if (token.kind == NaiPromptTokenKind.text) {
        for (var i = token.start; i < token.end; i++) {
          if (text[i] == '\n') yield i + 1;
        }
      }
    }
  }

  bool canSplit(int pos) {
    if (!PromptSection._safe(text, pos)) return false;
    if (pos == 0 || pos == text.length) return true;
    if (sections.any((s) => pos > s.boundary && pos < s.offset)) return false;
    var depth = 0;
    for (final token in NaiPromptSyntax.scan(text)) {
      if (token.start >= pos) break;
      if (token.end > pos && token.kind != NaiPromptTokenKind.text) {
        return false;
      }
      if (token.kind == NaiPromptTokenKind.prefix) depth++;
      if (token.kind == NaiPromptTokenKind.closure && depth > 0) depth--;
    }
    return depth == 0;
  }

  PillDocument addSection(int pos, String title, {int? index}) {
    if (!canSplit(pos) || title.trim().isEmpty) {
      throw const FormatException('Invalid section boundary or title');
    }
    final i = index ?? sections.takeWhile((s) => s.offset <= pos).length;
    final lo = i == 0 ? 0 : sections[i - 1].offset;
    final hi = i == sections.length ? text.length : sections[i].boundary;
    if (pos < lo || pos > hi) throw const FormatException('Section order');
    var left = pos, right = pos;
    while (left > lo && PromptSection._separator.hasMatch(text[left - 1])) {
      left--;
    }
    while (right < hi && PromptSection._separator.hasMatch(text[right])) {
      right++;
    }
    final item = PromptSection(
      id: const Uuid().v4(),
      title: title.trim(),
      offset: right,
      gap: right - left,
      enabled: i == 0 || sections[i - 1].enabled,
    );
    return copyWith(sections: [...sections]..insert(i, item));
  }

  PillDocument changeSection(PromptSection section) => copyWith(
    sections: [for (final s in sections) s.id == section.id ? section : s],
  );

  bool canRemoveSection(String? id) {
    if (id == null) return sections.every((s) => s.enabled);
    final i = sections.indexWhere((s) => s.id == id);
    return i >= 0 && sections[i].enabled == (i == 0 || sections[i - 1].enabled);
  }

  PillDocument removeSection(String? id) {
    if (!canRemoveSection(id)) throw const FormatException('Disabled section');
    return copyWith(
      sections: [
        for (final s in sections)
          if (id != null && s.id != id) s,
      ],
    );
  }

  String _join(StringBuffer out, String gap, String next) {
    if (gap.isNotEmpty) return gap;
    if (out.isEmpty ||
        next.isEmpty ||
        PromptSection._separator.hasMatch(next[0]) ||
        PromptSection._separator.hasMatch(
          out.toString().substring(out.length - 1),
        )) {
      return '';
    }
    return ', ';
  }

  PillDocument editBody(String id, String value) {
    final old = body(id);
    if (old == null || old.text == value) return this;
    final items = bodies;
    final i = items.indexWhere((s) => s.id == id);
    items[i] = PromptSectionBody(old.header, value, old.separator);
    return _assemble(items, edited: i);
  }

  PillDocument moveSection(String id, int to) {
    final from = sections.indexWhere((s) => s.id == id);
    if (from < 0 || to < 0 || to >= sections.length || from == to) return this;
    final items = bodies;
    final base = items.length - sections.length;
    items.insert(base + to, items.removeAt(base + from));
    return _assemble(items);
  }

  PillDocument _assemble(List<PromptSectionBody> items, {int? edited}) {
    final out = StringBuffer();
    final headers = <PromptSection>[];
    final annotations = <PromptReading>[];
    var pendingGap = '';
    var needsSeparator = false;
    final filling =
        edited != null && body(items[edited].id)?.text.isEmpty == true;
    for (var i = 0; i < items.length; i++) {
      final part = items[i];
      final header = part.header;
      var gap = part.separator;
      if (edited == null && i == 0) gap = '';
      if (part.text.isEmpty && (edited == null || i == edited)) {
        pendingGap = gap;
        gap = '';
        needsSeparator = true;
      } else if (part.text.isEmpty && filling && i > edited) {
        needsSeparator = true;
      } else if (part.text.isNotEmpty) {
        final touching =
            edited == null || i == edited || i == edited + 1 || needsSeparator;
        if (out.isEmpty && touching) {
          gap = '';
        } else if (touching && (edited == null || needsSeparator || filling)) {
          gap = _join(out, gap.isEmpty ? pendingGap : gap, part.text);
        }
        pendingGap = '';
        needsSeparator = false;
      }
      out.write(gap);
      if (header != null) {
        headers.add(header.copyWith(offset: out.length, gap: gap.length));
      }
      if (edited == null) {
        annotations.addAll(part.readingsIn(this, at: out.length));
      }
      out.write(part.text);
    }
    return copyWith(
      text: out.toString(),
      sections: headers,
      readings: edited == null ? annotations : null,
    );
  }
}
