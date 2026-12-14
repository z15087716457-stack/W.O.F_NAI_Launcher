import 'dart:typed_data';
import 'package:flutter/widgets.dart';

import '../../../data/models/game_project.dart';

typedef TrialTask = ({Future<ProgramState> result, VoidCallback cancel});

class TrialDesk {
  const TrialDesk({
    required this.all,
    required this.load,
    required this.save,
    required this.updates,
    required this.capture,
    required this.reports,
    required this.inspect,
    required this.run,
    required this.contact,
  });
  final List<TrialIndex> Function(String) all;
  final GameTrial? Function(String, String) load;
  final ValueChanged<GameTrial> save;
  final Stream<GameTrial> updates;
  final Future<String> Function(Uint8List) capture;
  final List<ProgramState> Function(String) reports;
  final ProgramState Function(GameProject) inspect;
  final TrialTask Function(GameProject, ProgramState) run;
  final void Function(GameTrial, bool) contact;
}
