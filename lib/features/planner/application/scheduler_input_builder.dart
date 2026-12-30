import 'dart:math' as math;

import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../../core/domain/statuses.dart' as app;
import '../../../core/time/civil_time.dart';
import '../../sessions/domain/study_session.dart';
import '../domain/plan_snapshot.dart';
import '../domain/remaining_effort.dart';

/// Turns a [PlanSnapshot] into engine input (ARCHITECTURE §9). Pure: no
/// database, no clock, no zone of its own, so it is tested without any of them.
///
/// - Tasks: every task that is not completed; the id is the engine key, and
///   the remaining effort is computed here from the task's sessions
///   ([remainingEffortMinutes]).
/// - Sessions: every live session of a live task, completed tasks included
///   (their completed and skipped sessions still block time, and a pinned
///   session of a completed task is reported as a conflict). Each field is
///   mapped as stored, including `startedAt` / `endedAt`, which the engine uses
///   as the real busy interval of a completed or skipped session. One
///   defensive repair: `endedAt` earlier than `startedAt` (a clock moved
///   back) is raised to `startedAt`, because the engine rejects such a
///   session and one odd row must not stop all planning. A begun planned
///   session is passed as pinned, whatever the row says, so the engine plans
///   around it and, until its end, counts its remaining minutes as covered.
/// - Study windows and busy times map one to one (civil minutes).
///
/// The snapshot holds live rows only, so deleted rows never get here. [horizonStart]
/// and [horizonEnd] stay null for the default horizon (SCHEDULING_ALGORITHM
/// §3).
sched.SchedulerInput buildSchedulerInput(
  PlanSnapshot snapshot, {
  required int nowUtcMs,
  required sched.ZoneConverter zone,
  required sched.SchedulerConfig config,
  CivilDate? horizonStart,
  CivilDate? horizonEnd,
}) {
  final sessionsByTask = <String, List<StudySession>>{};
  for (final s in snapshot.sessions) {
    (sessionsByTask[s.taskId] ??= []).add(s);
  }

  return sched.SchedulerInput(
    nowUtcMs: nowUtcMs,
    zone: zone,
    horizonStart: horizonStart == null ? null : _date(horizonStart),
    horizonEnd: horizonEnd == null ? null : _date(horizonEnd),
    tasks: [
      for (final t in snapshot.tasks)
        if (!t.isCompleted)
          sched.PlanTask(
            key: t.id,
            type: t.type,
            priority: t.priority,
            gradeWeightPct: t.gradeWeightPct,
            deadline: sched.CivilDateTime(
              _date(t.deadline.date),
              t.deadline.minuteOfDay,
            ),
            remainingEffortMinutes: remainingEffortMinutes(
              estimatedMinutes: t.estimatedMinutes,
              sessions: sessionsByTask[t.id] ?? const [],
              nowUtcMs: nowUtcMs,
            ),
            createdAtUtcMs: t.createdAt.millisecondsSinceEpoch,
          ),
    ],
    sessions: [for (final s in snapshot.sessions) _session(s)],
    availability: [
      for (final w in snapshot.windows)
        sched.AvailabilityWindow(
          dayOfWeek: w.dayOfWeek,
          startMinute: w.startMinute,
          endMinute: w.endMinute,
          enabled: w.isEnabled,
        ),
    ],
    exceptions: [
      for (final b in snapshot.busyTimes)
        sched.AvailabilityException(
          date: _date(b.date),
          startMinute: b.startMinute,
          endMinute: b.endMinute,
        ),
    ],
    settings: snapshot.settings.toEngine(),
    config: config,
  );
}

sched.CivilDate _date(CivilDate d) => sched.CivilDate(d.year, d.month, d.day);

sched.ExistingSession _session(StudySession s) {
  final started = s.startedAt?.millisecondsSinceEpoch;
  final ended = s.endedAt?.millisecondsSinceEpoch;
  return sched.ExistingSession(
    key: s.id,
    taskKey: s.taskId,
    plannedStartUtcMs: s.plannedStart.millisecondsSinceEpoch,
    plannedEndUtcMs: s.plannedEnd.millisecondsSinceEpoch,
    status: _status(s.status),
    // A begun session never moves, pinned or not (planMayReplace).
    isPinned: s.isPinned || s.isParked,
    isAdHoc: s.isAdHoc,
    segmentStartedAtUtcMs: s.segmentStartedAt?.millisecondsSinceEpoch,
    accumulatedSeconds: s.accumulatedSeconds,
    startedAtUtcMs: started,
    endedAtUtcMs: started != null && ended != null
        ? math.max(started, ended)
        : ended,
    studiedMinutes: s.actualMinutes,
  );
}

sched.SessionStatus _status(app.SessionStatus status) => switch (status) {
  app.SessionStatus.planned => sched.SessionStatus.planned,
  app.SessionStatus.active => sched.SessionStatus.active,
  app.SessionStatus.paused => sched.SessionStatus.paused,
  app.SessionStatus.completed => sched.SessionStatus.completed,
  app.SessionStatus.skipped => sched.SessionStatus.skipped,
};
