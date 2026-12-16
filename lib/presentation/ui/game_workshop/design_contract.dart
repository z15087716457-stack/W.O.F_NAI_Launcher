import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart' show ValueListenable;

import '../../../data/models/game_project.dart';

typedef WorkshopSample = ({
  String name,
  String genre,
  String preview,
  Future<GameProject> Function() open,
});

typedef DesignModel = ({
  String provider,
  String id,
  String providerName,
  String name,
  int? window,
  Map<String, String> efforts,
  String? effort,
});
typedef DesignSetup = ({List<DesignModel> models, DesignModel? selected});
typedef DesignRequest = ({
  String idea,
  List<GameDocument> docs,
  DesignModel? model,
  String? effort,
  bool delegated,
  bool spoilerFree,
});

enum DesignSurface { start, workbench, art, play }

class WorkshopDesigner {
  const WorkshopDesigner({
    required this.attach,
    required this.sidebar,
    required this.models,
    required this.team,
    required this.configure,
    required this.create,
    required this.references,
    required this.latest,
    required this.undo,
    required this.examples,
    required this.templates,
    required this.saveTemplate,
    required this.removeTemplate,
    required this.baseTokens,
  });
  final ({ValueListenable<GameMeter> meter, ValueChanged<GameGrant?> authorize})
  Function(String)
  team;
  final int baseTokens;
  final List<WorkshopSample> examples;
  final List<GamePanelTemplate> Function() templates;
  final ValueChanged<GamePanelTemplate> saveTemplate;
  final ValueChanged<String> removeTemplate;
  final void Function(DraftBinding?) attach;
  final Widget Function(String, VoidCallback, DesignSurface, bool) sidebar;
  final Future<DesignSetup> Function() models;
  final VoidCallback configure;
  final Future<void> Function(String, DesignRequest) create;
  final Future<List<GameDocument>> Function() references;
  final GameRevision? Function(String) latest;
  final GameProject? Function(String, int) undo;
}

class WorkshopStorage {
  const WorkshopStorage({
    required this.files,
    required this.recycle,
    required this.restore,
    required this.recycled,
    required this.reveal,
    required this.pick,
    required this.split,
    required this.setSplit,
    required this.pageOrder,
    required this.setPageOrder,
  });
  final Directory Function(GameProject) files;
  final bool Function(GameProject) recycle;
  final GameProject? Function(String) restore;
  final List<GameProject> Function() recycled;
  final ValueChanged<FileSystemEntity> reveal;
  final Future<List<File>> Function() pick;
  final double split;
  final ValueChanged<double> setSplit;
  final List<String> Function(Directory) pageOrder;
  final void Function(Directory, List<String>) setPageOrder;
}
