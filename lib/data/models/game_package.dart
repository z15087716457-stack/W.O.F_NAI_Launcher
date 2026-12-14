import 'dart:typed_data';
import 'game_project.dart';

/// One playable edition. Contains no running session or project resources.
class GamePackage {
  GamePackage(this.game, this.edition, this.bytes, this.images, this.audio);
  final GameProject game;
  final int edition;
  final Uint8List bytes;
  final Map<String, Uint8List> images, audio;
  Uint8List? get cover =>
      images[game.jacket['banner']] ?? images[game.jacket['cover']];
}

enum GameImport { fresh, upgrade, installed, older, conflict, author }

enum PackageIssue implements Exception {
  invalid,
  version,
  incomplete,
  changed,
  platform,
  read,
  write,
}
