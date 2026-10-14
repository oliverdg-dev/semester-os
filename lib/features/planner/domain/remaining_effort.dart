import 'dart:math' as math;

import '../../../core/domain/statuses.dart';
import '../../sessions/domain/session_timing.dart';
import '../../sessions/domain/study_session.dart';

export '../../sessions/domain/session_timing.dart' show elapsedSeconds;

/// Effort the student still owes a task (SCHEDULING_ALGORITHM §2):
///
/// `max(0, estimated - actual minutes of its completed and skipped sessions
///  - elapsed minutes of its active or paused session)`
///
/// [sessions] are the task's live sessions. A completed or skipped session
/// without recorded minutes counts as 0 (the Complete and Skip sheets always
/// record a value). Elapsed time is `accumulatedSeconds` plus the running
/// segment up to [nowUtcMs] (never negative, so a clock moved back cannot add
/// effort), rounded down to whole minutes so the plan never credits time that
/// was not studied. Planned sessions subtract nothing here (the engine's
/// effort-to-schedule step handles them), except the minutes already studied in
/// a parked one.
int remainingEffortMinutes({
  required int estimatedMinutes,
  required Iterable<StudySession> sessions,
  required int nowUtcMs,
}) {
  var done = 0;
  for (final s in sessions) {
    switch (s.status) {
      case SessionStatus.completed || SessionStatus.skipped:
        done += s.actualMinutes ?? 0;
      case SessionStatus.active || SessionStatus.paused:
        done += elapsedSeconds(s, nowUtcMs) ~/ 60;
      case SessionStatus.planned:
        // A planned session subtracts nothing unless it was parked (studied
        // in part, then switched away from): that time was really studied.
        if (s.isParked) done += s.accumulatedSeconds ~/ 60;
    }
  }
  return math.max(0, estimatedMinutes - done);
}
