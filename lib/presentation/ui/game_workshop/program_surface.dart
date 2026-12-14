import 'package:flutter/widgets.dart';

import '../../../data/models/game_project.dart';

typedef TrialPage = ({
  ProgramState view,
  void Function(List<({String id, Rect rect})>) targets,
  bool Function(ProgramState, ProgramState, ProgramChange?) act,
});

typedef ProgramSurface =
    Widget Function({
      required String script,
      required ProgramState settings,
      required ProgramState state,
      required bool Function(ProgramChange) commit,
      Future<String?> Function()? chooseArtwork,
      TrialPage? trial,
    });
