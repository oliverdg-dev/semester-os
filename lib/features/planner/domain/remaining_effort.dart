import 'dart:math' as math;

import 'package:semester_scheduler/semester_scheduler.dart'
    show begunCoverMinutes;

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
/// (UX_FLOWS §3, the overdue banner and the Plan tray): a running, paused or
/// parked one covers what the scheduler counts ([begunCoverMinutes]); an
/// unstarted planned one covers its length until it is missed (strictly after
/// its end); completed and skipped ones cover nothing.
int plannedCoverMinutes(Iterable<StudySession> sessions, int nowUtcMs) {
  var planned = 0;
  for (final s in sessions) {
    final end = s.plannedEnd.millisecondsSinceEpoch;
    switch (s.status) {
      case SessionStatus.planned when !s.isParked:
        if (end >= nowUtcMs) planned += s.plannedMinutes;
      case SessionStatus.active ||
          SessionStatus.paused ||
          SessionStatus.planned:
        planned += begunCoverMinutes(
          stillCovers: stillCovers(s, nowUtcMs),
          plannedMinutes: s.plannedMinutes,
          studiedSeconds: elapsedSeconds(s, nowUtcMs),
        );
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

/// When [s], paused or parked past its planned end, stopped covering work: at
/// that end, or when it was paused if it was still running then. A begun
/// session's `updatedAt` is when its clock last stopped; one later than
/// [nowUtcMs] was written with a wrong clock and says nothing.
int stoppedCoveringAtUtcMs(StudySession s, int nowUtcMs) {
  final end = s.plannedEnd.millisecondsSinceEpoch;
  final stopped = s.updatedAt.millisecondsSinceEpoch;
  return stopped > nowUtcMs ? end : math.max(end, stopped);
}

/// Parked or paused sessions of [openTasks] whose planned end has passed with
/// planned minutes unstudied, while their task has work nobody has planned:
/// each raises "Your plan needs attention" once (ARCHITECTURE §9).
List<StudySession> lapsedWithWorkLeft(
  Iterable<Task> openTasks,
  Iterable<StudySession> sessions, {
  required int nowUtcMs,
}) {
  final lapsed = [
    for (final s in sessions)
      if ((s.isParked || s.status == SessionStatus.paused) &&
          s.plannedEnd.millisecondsSinceEpoch < nowUtcMs &&
          s.plannedMinutes > elapsedSeconds(s, nowUtcMs) ~/ 60)
        s,
  ];
  if (lapsed.isEmpty) return const [];
  final uncovered = {
    for (final w in unscheduledWork(openTasks, sessions, nowUtcMs: nowUtcMs))
      w.task.id,
  };
  return [
    for (final s in lapsed)
      if (uncovered.contains(s.taskId)) s,
  ];
}
