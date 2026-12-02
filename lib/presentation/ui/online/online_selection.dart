import 'dart:math' as math;

Iterable<String> onlineSelectionRange(
  Iterable<String> visibleKeys,
  String? anchor,
  String key,
) {
  final keys = visibleKeys.toList(growable: false);
  final start = keys.indexWhere((visibleKey) => visibleKey == anchor);
  if (start < 0) return [key];
  final end = keys.indexOf(key);
  return keys.getRange(math.min(start, end), math.max(start, end) + 1);
}
