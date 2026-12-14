import 'dart:convert';

enum OrbitDirection { down, up, right, left }

/// A presentation preference. No route identifiers, dialogue or media.
class OrbitStyle {
  const OrbitStyle({
    this.direction = OrbitDirection.right,
    this.rgb = 0xd5ae73,
  });
  final OrbitDirection direction;
  final int rgb;
  int get preference => rgb * 4 + direction.index;
  factory OrbitStyle.saved(int? value) => value == null
      ? const OrbitStyle()
      : OrbitStyle(
          direction: OrbitDirection.values[value % 4],
          rgb: value ~/ 4,
        );
  String encode() => jsonEncode({
    'format': 'wof-orbit-1',
    'direction': direction.name,
    'rgb': rgb,
  });
  factory OrbitStyle.decode(String text) {
    if (jsonDecode(text) case {
      'format': 'wof-orbit-1',
      'direction': final String name,
      'rgb': final int color,
    }) {
      final d = OrbitDirection.values.where((v) => v.name == name).firstOrNull;
      if (d != null && color >= 0 && color <= 0xffffff) {
        return OrbitStyle(direction: d, rgb: color);
      }
    }
    throw const FormatException('Orbit style');
  }
}

typedef OrbitActions = ({
  OrbitStyle Function() read,
  void Function(OrbitStyle value) save,
  Future<OrbitStyle?> Function() loadFile,
  Future<void> Function(OrbitStyle value) saveFile,
});
