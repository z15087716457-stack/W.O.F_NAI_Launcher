import 'package:flutter/foundation.dart';

import 'text_pixel_icons_data.dart';

/// 剧本 / GM 可自定义的交互盒浮层尺寸预设（也支持自定义宽/高/列数覆写）。
enum TextActionDeckSize {
  sm(width: 324, maxHeight: 256, columns: 1),
  md(width: 384, maxHeight: 308, columns: 1),
  lg(width: 480, maxHeight: 356, columns: 1),
  xl(width: 564, maxHeight: 400, columns: 2);

  const TextActionDeckSize({
    required this.width,
    required this.maxHeight,
    required this.columns,
  });

  final double width;
  final double maxHeight;
  final int columns;

  static TextActionDeckSize fromName(String? raw) =>
      switch ((raw ?? '').trim().toLowerCase()) {
        'sm' || 'small' || 'compact' => TextActionDeckSize.sm,
        'lg' || 'large' || 'wide' => TextActionDeckSize.lg,
        'xl' || 'xlarge' || 'grid' => TextActionDeckSize.xl,
        _ => TextActionDeckSize.md,
      };
}

/// 玩家交互盒内的单条可交互要素（物品、商品、升级、能力、色彩、记忆、概念等形态不限）。
@immutable
class TextActionItem {
  const TextActionItem({
    required this.id,
    required this.name,
    this.hint = '',
    this.icon = 'spark',
    this.tone = 'accent',
    this.meta = '',
    this.verb = '',
    this.enabled = true,
    this.discardable = false,
  });

  final String id;
  final String name;
  final String hint;
  final String icon;
  final String tone;
  final String meta;
  final String verb;
  final bool enabled;
  final bool discardable;

  String get effectiveIcon => resolveTextPixelIconKey(icon, fallback: 'spark');

  TextActionItem copyWith({
    String? id,
    String? name,
    String? hint,
    String? icon,
    String? tone,
    String? meta,
    String? verb,
    bool? enabled,
    bool? discardable,
  }) => TextActionItem(
    id: id ?? this.id,
    name: name ?? this.name,
    hint: hint ?? this.hint,
    icon: icon ?? this.icon,
    tone: tone ?? this.tone,
    meta: meta ?? this.meta,
    verb: verb ?? this.verb,
    enabled: enabled ?? this.enabled,
    discardable: discardable ?? this.discardable,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (hint.trim().isNotEmpty) 'hint': hint.trim(),
    if (icon.trim().isNotEmpty) 'icon': icon.trim(),
    if (tone.trim().isNotEmpty && tone != 'accent') 'tone': tone.trim(),
    if (meta.trim().isNotEmpty) 'meta': meta.trim(),
    if (verb.trim().isNotEmpty) 'verb': verb.trim(),
    if (!enabled) 'enabled': false,
    if (discardable) 'discardable': true,
  };

  factory TextActionItem.fromJson(Map<String, dynamic> json) => TextActionItem(
    id: (json['id'] as String? ?? '').trim(),
    name: (json['name'] as String? ?? '').trim(),
    hint: (json['hint'] as String? ?? '').trim(),
    icon: resolveTextPixelIconKey(json['icon'] as String?, fallback: 'spark'),
    tone: _normalizeDeckTone(json['tone'] as String?),
    meta: (json['meta'] as String? ?? '').trim(),
    verb: (json['verb'] as String? ?? '').trim(),
    enabled: json['enabled'] != false,
    discardable: json['discardable'] == true,
  );
}

/// 玩家交互盒的单个子栏目（单栏时自动隐去顶部 Tab，多栏时展示横向可滚 Tab）。
@immutable
class TextActionTab {
  const TextActionTab({
    required this.id,
    required this.title,
    this.icon = 'backpack',
    this.tone = '',
    this.capacity,
    this.items = const [],
  });

  final String id;
  final String title;
  final String icon;
  final String tone;

  /// 可选容量上限（`null` 表示不限；超过上限时进入红载状态诱导玩家丢弃整理）。
  final int? capacity;
  final List<TextActionItem> items;

  String get effectiveIcon =>
      resolveTextPixelIconKey(icon, fallback: 'backpack');

  bool get isOverCapacity => capacity != null && items.length > capacity!;

  int get overflowCount =>
      capacity == null ? 0 : (items.length - capacity!).clamp(0, 9999);

  TextActionTab copyWith({
    String? id,
    String? title,
    String? icon,
    String? tone,
    int? capacity,
    bool clearCapacity = false,
    List<TextActionItem>? items,
  }) => TextActionTab(
    id: id ?? this.id,
    title: title ?? this.title,
    icon: icon ?? this.icon,
    tone: tone ?? this.tone,
    capacity: clearCapacity ? null : (capacity ?? this.capacity),
    items: items ?? this.items,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    if (icon.trim().isNotEmpty) 'icon': icon.trim(),
    if (tone.trim().isNotEmpty) 'tone': tone.trim(),
    if (capacity != null) 'capacity': capacity,
    if (items.isNotEmpty) 'items': items.map((e) => e.toJson()).toList(),
  };

  factory TextActionTab.fromJson(Map<String, dynamic> json) {
    final rawCap = (json['capacity'] as num?)?.toInt();
    return TextActionTab(
      id: (json['id'] as String? ?? '').trim(),
      title: (json['title'] as String? ?? '').trim(),
      icon: resolveTextPixelIconKey(
        json['icon'] as String?,
        fallback: 'backpack',
      ),
      tone: (json['tone'] as String? ?? '').trim().isEmpty
          ? ''
          : _normalizeDeckTone(json['tone'] as String?),
      capacity: rawCap != null && rawCap > 0 ? rawCap : null,
      items: List.unmodifiable(
        ((json['items'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextActionItem.fromJson)
            .where((e) => e.id.isNotEmpty && e.name.isNotEmpty),
      ),
    );
  }
}

/// 整本故事的自定义「玩家交互盒」（1A 按需显隐：无栏目时底栏完全隐藏）。
@immutable
class TextActionDeck {
  const TextActionDeck({
    this.title = '',
    this.icon = 'backpack',
    this.tone = 'accent',
    this.size = TextActionDeckSize.md,
    this.width,
    this.maxHeight,
    this.columns,
    this.tabs = const [],
  });

  static const double minCustomWidth = 300;
  static const double maxCustomWidth = 640;
  static const double minCustomMaxHeight = 220;
  static const double maxCustomMaxHeight = 520;

  final String title;
  final String icon;
  final String tone;
  final TextActionDeckSize size;
  final double? width;
  final double? maxHeight;
  final int? columns;
  final List<TextActionTab> tabs;

  bool get isVisible => tabs.isNotEmpty;
  bool get isSingleTab => tabs.length == 1;
  bool get hasOverCapacityTab => tabs.any((t) => t.isOverCapacity);

  String get effectiveIcon =>
      resolveTextPixelIconKey(icon, fallback: 'backpack');

  String get effectiveTitle {
    final t = title.trim();
    if (t.isNotEmpty) return t;
    if (tabs.isNotEmpty && tabs.first.title.trim().isNotEmpty) {
      return tabs.first.title.trim();
    }
    return 'Deck';
  }

  double get effectiveWidth =>
      (width ?? size.width).clamp(minCustomWidth, maxCustomWidth).toDouble();

  double get effectiveMaxHeight => (maxHeight ?? size.maxHeight)
      .clamp(minCustomMaxHeight, maxCustomMaxHeight)
      .toDouble();

  int get effectiveColumns {
    final requested = columns ?? size.columns;
    if (requested >= 2 && effectiveWidth >= 460) return 2;
    return 1;
  }

  /// 生成精简 `<turn_context>` 状态摘要供 `story_gm` 每轮感知。
  String toContextSummary() {
    if (!isVisible) return '';
    final buf = StringBuffer();
    buf.writeln(
      'Deck "$effectiveTitle" (icon=$effectiveIcon, size=${size.name}):',
    );
    for (final tab in tabs) {
      final capStr = tab.capacity != null
          ? ' ${tab.items.length}/${tab.capacity}${tab.isOverCapacity ? ' OVERLOADED' : ''}'
          : '';
      buf.write('- Tab "${tab.title}" (id=${tab.id}$capStr): ');
      if (tab.items.isEmpty) {
        buf.writeln('(empty)');
        continue;
      }
      final parts = tab.items.map((item) {
        final tags = <String>[];
        if (item.verb.isNotEmpty) tags.add(item.verb);
        if (item.meta.isNotEmpty) tags.add(item.meta);
        if (!item.enabled) tags.add('locked');
        if (item.discardable) tags.add('discardable');
        final suffix = tags.isEmpty ? '' : ' [${tags.join(', ')}]';
        return '${item.name}(id=${item.id}$suffix)';
      });
      buf.writeln(parts.join('; '));
    }
    return buf.toString().trimRight();
  }

  TextActionDeck copyWith({
    String? title,
    String? icon,
    String? tone,
    TextActionDeckSize? size,
    double? width,
    bool clearWidth = false,
    double? maxHeight,
    bool clearMaxHeight = false,
    int? columns,
    bool clearColumns = false,
    List<TextActionTab>? tabs,
  }) => TextActionDeck(
    title: title ?? this.title,
    icon: icon ?? this.icon,
    tone: tone ?? this.tone,
    size: size ?? this.size,
    width: clearWidth ? null : (width ?? this.width),
    maxHeight: clearMaxHeight ? null : (maxHeight ?? this.maxHeight),
    columns: clearColumns ? null : (columns ?? this.columns),
    tabs: tabs ?? this.tabs,
  );

  Map<String, dynamic> toJson() => {
    if (title.trim().isNotEmpty) 'title': title.trim(),
    if (icon.trim().isNotEmpty) 'icon': icon.trim(),
    if (tone.trim().isNotEmpty && tone != 'accent') 'tone': tone.trim(),
    if (size != TextActionDeckSize.md) 'size': size.name,
    if (width != null) 'width': width,
    if (maxHeight != null) 'maxHeight': maxHeight,
    if (columns != null) 'columns': columns,
    'tabs': tabs.map((t) => t.toJson()).toList(),
  };

  factory TextActionDeck.fromJson(Map<String, dynamic> json) {
    final rawW = (json['width'] as num?)?.toDouble();
    final rawH = (json['maxHeight'] as num?)?.toDouble();
    final rawCols = (json['columns'] as num?)?.toInt();
    return TextActionDeck(
      title: (json['title'] as String? ?? '').trim(),
      icon: resolveTextPixelIconKey(
        json['icon'] as String?,
        fallback: 'backpack',
      ),
      tone: _normalizeDeckTone(json['tone'] as String?),
      size: TextActionDeckSize.fromName(json['size'] as String?),
      width: rawW?.clamp(minCustomWidth, maxCustomWidth).toDouble(),
      maxHeight: rawH?.clamp(minCustomMaxHeight, maxCustomMaxHeight).toDouble(),
      columns: rawCols?.clamp(1, 2),
      tabs: List.unmodifiable(
        ((json['tabs'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TextActionTab.fromJson)
            .where((t) => t.id.isNotEmpty),
      ),
    );
  }
}

/// 玩家在某回合动用/购买/施放的交互盒条目快照（持久化于玩家消息块上，历史永不丢失）。
@immutable
class TextInvokedActionRef {
  const TextInvokedActionRef({
    required this.tabId,
    required this.tabTitle,
    required this.itemId,
    required this.name,
    this.icon = 'spark',
    this.tone = 'accent',
    this.verb = '',
    this.meta = '',
  });

  final String tabId;
  final String tabTitle;
  final String itemId;
  final String name;
  final String icon;
  final String tone;
  final String verb;
  final String meta;

  String get effectiveIcon => resolveTextPixelIconKey(icon, fallback: 'spark');

  String toContextLine() {
    final prefix = verb.trim().isNotEmpty ? '${verb.trim()} ' : '';
    final suffix = meta.trim().isNotEmpty ? ' (${meta.trim()})' : '';
    return '$prefix$name$suffix [from "$tabTitle", id=$itemId]';
  }

  Map<String, dynamic> toJson() => {
    'tabId': tabId,
    'tabTitle': tabTitle,
    'itemId': itemId,
    'name': name,
    if (icon.trim().isNotEmpty) 'icon': icon.trim(),
    if (tone.trim().isNotEmpty) 'tone': tone.trim(),
    if (verb.trim().isNotEmpty) 'verb': verb.trim(),
    if (meta.trim().isNotEmpty) 'meta': meta.trim(),
  };

  factory TextInvokedActionRef.fromJson(Map<String, dynamic> json) =>
      TextInvokedActionRef(
        tabId: (json['tabId'] as String? ?? '').trim(),
        tabTitle: (json['tabTitle'] as String? ?? '').trim(),
        itemId: (json['itemId'] as String? ?? '').trim(),
        name: (json['name'] as String? ?? '').trim(),
        icon: resolveTextPixelIconKey(
          json['icon'] as String?,
          fallback: 'spark',
        ),
        tone: _normalizeDeckTone(json['tone'] as String?),
        verb: (json['verb'] as String? ?? '').trim(),
        meta: (json['meta'] as String? ?? '').trim(),
      );
}

/// 2A 延后同步丢弃记录（发送前可点 ↺ 放回原位，发送后记录在玩家消息块并送入 GM 上下文）。
@immutable
class TextDiscardedActionRef {
  const TextDiscardedActionRef({
    required this.tabId,
    required this.tabTitle,
    required this.item,
    this.originalIndex = 0,
  });

  final String tabId;
  final String tabTitle;
  final TextActionItem item;
  final int originalIndex;

  String toContextLine() =>
      'Discarded "${item.name}" (id=${item.id}) from "$tabTitle"';

  Map<String, dynamic> toJson() => {
    'tabId': tabId,
    'tabTitle': tabTitle,
    'item': item.toJson(),
    'originalIndex': originalIndex,
  };

  factory TextDiscardedActionRef.fromJson(Map<String, dynamic> json) =>
      TextDiscardedActionRef(
        tabId: (json['tabId'] as String? ?? '').trim(),
        tabTitle: (json['tabTitle'] as String? ?? '').trim(),
        item: json['item'] is Map<String, dynamic>
            ? TextActionItem.fromJson(json['item'] as Map<String, dynamic>)
            : const TextActionItem(id: '', name: ''),
        originalIndex: (json['originalIndex'] as num?)?.toInt() ?? 0,
      );
}

String _normalizeDeckTone(String? raw) {
  final s = (raw ?? '').trim();
  if (s.isEmpty) return 'accent';
  final lower = s.toLowerCase();
  const valid = {'accent', 'warn', 'danger', 'mystic', 'emerald', 'muted'};
  if (valid.contains(lower)) return lower;
  if (RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(s)) return s.toUpperCase();
  if (RegExp(r'^#[0-9A-Fa-f]{3}$').hasMatch(s)) {
    return '#${s[1]}${s[1]}${s[2]}${s[2]}${s[3]}${s[3]}'.toUpperCase();
  }
  return 'accent';
}
