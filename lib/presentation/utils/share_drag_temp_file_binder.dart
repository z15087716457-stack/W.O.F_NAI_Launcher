import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../../core/utils/image_share_sanitizer.dart';

bool isShareDragOperationCancelled(DropOperation operation) =>
    operation == DropOperation.none ||
    operation == DropOperation.forbidden ||
    operation == DropOperation.userCancelled;

bool isShareDragSessionCancelled(DragSession session) {
  try {
    final op = session.dragCompleted.value;
    return op != null && isShareDragOperationCancelled(op);
  } catch (_) {
    return false;
  }
}

/// Binds a temporary share file (never an original gallery/user file) to a
/// [DragSession] lifecycle independently of the originating widget's mounted
/// state.
///
/// - While the drag is active (`dragCompleted == null`), the file is held and
///   will not be deleted even if the originating card/widget disposes.
/// - When the drag is cancelled (`none`/`forbidden`/`userCancelled`), the lease
///   releases immediately so orphaned temp files are deleted right away.
/// - When the drag finishes with a drop (`copy`/`move`/`link`), the lease
///   enters a grace period so OS/external drop targets can finish reading it
///   before deletion.
void bindShareTempFileToDragSession({
  required File file,
  required DragSession session,
  required bool deleteOnFinish,
  ShareTempFileLeaseRegistry? registry,
}) {
  final targetRegistry = registry ?? ShareTempFileLeaseRegistry.instance;
  final lease = targetRegistry.acquire(file, deleteOnRelease: deleteOnFinish);

  void finish(DropOperation op) {
    lease.release(immediately: isShareDragOperationCancelled(op));
  }

  try {
    final completed = session.dragCompleted;
    final current = completed.value;
    if (current != null) {
      finish(current);
      return;
    }

    late VoidCallback listener;
    listener = () {
      final op = completed.value;
      if (op == null) return;
      completed.removeListener(listener);
      finish(op);
    };
    completed.addListener(listener);
  } catch (_) {
    // Test doubles that omit ValueListenable fall back to the completed grace
    // window instead of deleting prematurely.
    lease.release(immediately: false);
  }
}
