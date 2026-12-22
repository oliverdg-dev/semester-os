import 'dart:math' as math;

import '../../../core/domain/statuses.dart';
import '../../sessions/domain/session_timing.dart';
import '../../sessions/domain/study_session.dart';
import '../../tasks/domain/task.dart';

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

/// Minutes of one task's [sessions] that still cover its effort at [nowUtcMs]
/// (UX_FLOWS §3, the overdue banner and the Plan tray): a running or paused
/// session covers its planned minutes minus the whole minutes already studied
/// (never below 0); a parked one covers the same while its planned end is after
/// now, and nothing from that minute on (as `effortToSchedule` in the
/// scheduler counts it); an unstarted planned one covers its length until it
/// is missed (strictly after its end); completed and skipped ones cover
/// nothing.
int plannedCoverMinutes(Iterable<StudySession> sessions, int nowUtcMs) {
  var planned = 0;
  for (final s in sessions) {
    final left = math.max(
      0,
      s.plannedMinutes - elapsedSeconds(s, nowUtcMs) ~/ 60,
    );
    switch (s.status) {
      case SessionStatus.active || SessionStatus.paused:
        planned += left;
      case SessionStatus.planned:
        final end = s.plannedEnd.millisecondsSinceEpoch;
        if (s.isParked ? end > nowUtcMs : end >= nowUtcMs) {
          planned += left;
        }
      case SessionStatus.completed || SessionStatus.skipped:
        break;
    }
  }
  return planned;
}

/// Effort of a task that nobody has planned: remaining effort
/// ([remainingEffortMinutes]) above [plannedCoverMinutes], never below 0.
/// [sessions] are the task's own. The overdue banner and the Plan tray both
/// ask this one question.
int uncoveredMinutes({
  required int estimatedMinutes,
  required Iterable<StudySession> sessions,
  required int nowUtcMs,
}) => math.max(
  0,
  remainingEffortMinutes(
        estimatedMinutes: estimatedMinutes,
        sessions: sessions,
        nowUtcMs: nowUtcMs,
      ) -
      plannedCoverMinutes(sessions, nowUtcMs),
);

/// An open task with [minutes] of effort no session covers.
final class UnscheduledWork {
  const UnscheduledWork(this.task, this.minutes);

  final Task task;
  final int minutes;
}

/// The Plan tray: open tasks in [tasks] (their given order is kept) whose
/// [uncoveredMinutes] is above zero. A completed task is never listed; a
/// session of a task not in [tasks] (deleted) is ignored.
List<UnscheduledWork> unscheduledWork(
  Iterable<Task> tasks,
  Iterable<StudySession> sessions, {
  required int nowUtcMs,
}) {
  final byTask = <String, List<StudySession>>{};
  for (final s in sessions) {
    (byTask[s.taskId] ??= []).add(s);
  }
  return [
    for (final t in tasks)
      if (!t.isCompleted)
        if (uncoveredMinutes(
              estimatedMinutes: t.estimatedMinutes,
              sessions: byTask[t.id] ?? const [],
              nowUtcMs: nowUtcMs,
            )
            case final m when m > 0)
          UnscheduledWork(t, m),
  ];
}
