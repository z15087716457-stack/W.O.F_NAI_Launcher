import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

class CreatorPlan {
  const CreatorPlan({this.count = 20, this.delay = 30, this.spread = 5});
  final int count, delay, spread;

  bool get valid =>
      count >= 1 &&
      count <= 999 &&
      delay >= 1 &&
      delay <= 999 &&
      spread >= 0 &&
      spread < delay;
  int sample(Random random) => delay - spread + random.nextInt(2 * spread + 1);
}

/// The user paused before dispatch. Failures after dispatch are never silent.
class CreatorPausedBeforeSend implements Exception {
  const CreatorPausedBeforeSend();
}

class CreatorSaveFailure implements Exception {
  const CreatorSaveFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract interface class CreatorSession {
  Future<void> next(bool Function() active);
  void close();
}

/// One in-flight frame, followed by one interruptible countdown. No timer
/// ever queues work while a request or a gallery write is in progress.
class CreatorSequenceController extends ChangeNotifier {
  CreatorSequenceController({Random? random}) : _random = random ?? Random();
  final Random _random;
  CreatorPlan plan = const CreatorPlan();
  CreatorSession? _session;
  Timer? _clock;
  bool paused = false, submitting = false;
  int done = 0, seconds = 0;
  String? error;
  bool retrySave = false;
  bool get running => _session != null;

  void start(CreatorPlan settings, CreatorSession session) {
    if (running || !settings.valid) throw StateError('Invalid sequence');
    plan = settings;
    _session = session;
    done = 0;
    seconds = 0;
    paused = false;
    error = null;
    unawaited(_submit(session));
  }

  Future<void> _submit(CreatorSession session) async {
    if (submitting || paused || session != _session) return;
    submitting = true;
    notifyListeners();
    try {
      await session.next(() => _session == session && !paused);
    } catch (e) {
      if (_session != session) return;
      retrySave = e is CreatorSaveFailure;
      if (e is! CreatorPausedBeforeSend) {
        error = e is StateError ? e.message : e.toString();
      }
      paused = true;
      submitting = false;
      notifyListeners();
      return;
    }
    if (_session != session) return;
    submitting = false;
    retrySave = false;
    done++;
    if (done >= plan.count) {
      stop();
      return;
    }
    seconds = plan.sample(_random);
    if (!paused) _wait(session);
    notifyListeners();
  }

  void _wait(CreatorSession session) {
    _clock?.cancel();
    _clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (session != _session || paused) {
        timer.cancel();
        return;
      }
      seconds--;
      if (seconds <= 0) {
        timer.cancel();
        unawaited(_submit(session));
      } else {
        notifyListeners();
      }
    });
  }

  void togglePause() {
    final session = _session;
    if (session == null) return;
    paused = !paused;
    _clock?.cancel();
    if (!paused) {
      error = null;
      if (!submitting && seconds == 0) {
        unawaited(_submit(session));
        return;
      }
      if (!submitting) _wait(session);
    }
    notifyListeners();
  }

  void _end({bool disposing = false}) {
    _clock?.cancel();
    final session = _session;
    _session = null;
    paused = false;
    submitting = false;
    seconds = 0;
    error = null;
    retrySave = false;
    if (session == null) return;
    // A widget may be unmounting. Detach the timer and invalidate any pending
    // preflight immediately, then cancel the owned run outside Flutter's build.
    if (disposing) {
      scheduleMicrotask(session.close);
    } else {
      session.close();
    }
  }

  void stop() {
    _end();
    notifyListeners();
  }

  @override
  void dispose() {
    _end(disposing: true);
    super.dispose();
  }
}
