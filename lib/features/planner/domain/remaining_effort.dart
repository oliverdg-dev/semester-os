import 'dart:math' as math;

import '../../../core/domain/statuses.dart';
import '../../sessions/domain/study_session.dart';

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
/// was not studied. Planned sessions subtract nothing here: the engine's
/// effort-to-schedule step handles them.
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
        break;
    }
  }
  return math.max(0, estimatedMinutes - done);
}

/// Seconds studied in [session] at [nowUtcMs] (ARCHITECTURE §7): earlier
/// segments plus the running one, never negative.
int elapsedSeconds(StudySession session, int nowUtcMs) {
  final segment = session.segmentStartedAt;
  final running = segment == null
      ? 0
      : math.max(0, nowUtcMs - segment.millisecondsSinceEpoch) ~/ 1000;
  return session.accumulatedSeconds + running;
}
