import 'dart:math' as math;

import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../../../core/domain/statuses.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/zone_converter.dart';
import '../../dashboard/domain/today_summary.dart' show nextWakeUtcMs;
import '../../planner/domain/plan_days.dart' show daysFrom, weekStartOf;
import '../../planner/domain/remaining_effort.dart';
import '../../sessions/domain/session_day.dart';
import '../../sessions/domain/study_session.dart';
import '../../subjects/domain/subject.dart';
import '../../tasks/domain/task.dart';

// The figures behind Insights and the weekly review (UX_FLOWS §8-9,
// ARCHITECTURE "Insights"). Pure Dart over live rows only: the repositories
// never hand out deleted ones.

/// One local day of the planned-against-studied figures.
final class DayMinutes {
  const DayMinutes(this.date, {required this.planned, required this.studied});

  final CivilDate date;
  final int planned;
  final int studied;
}

/// Seven days, today last.
final class LastSevenDays {
  const LastSevenDays(this.days);

  final List<DayMinutes> days;

  int get plannedMinutes => days.fold(0, (sum, d) => sum + d.planned);
  int get studiedMinutes => days.fold(0, (sum, d) => sum + d.studied);
}

/// Minutes recorded on a finished session, and on a parked or paused one of a
/// completed task ([done]): nothing will finish it, and the study happened. 0 otherwise.
int _recordedMinutes(StudySession s, Set<String> done) =>
    s.status == SessionStatus.completed || s.status == SessionStatus.skipped
    ? s.actualMinutes ?? 0
    : (s.isParked || s.status == SessionStatus.paused) &&
          done.contains(s.taskId)
    ? s.accumulatedSeconds ~/ 60
    : 0;

/// Whether any session ever recorded study time: charts show only then.
bool hasStudied(
  Iterable<StudySession> sessions, {
  Set<String> done = const {},
}) => sessions.any((s) => _recordedMinutes(s, done) > 0);

/// The next instant a figure can change by the passing of time alone: what
/// wakes Today and the Plan, and the start of a pinned session (one of a
/// completed task counts as planned from then on).
int nextFiguresChangeUtcMs(
  Iterable<StudySession> sessions, {
  required int nowUtcMs,
  required ZoneConverter zone,
}) {
  var next = nextWakeUtcMs(sessions, nowUtcMs: nowUtcMs, zone: zone);
  for (final s in sessions) {
    final start = s.plannedStart.millisecondsSinceEpoch;
    if (s.isPinned && start >= nowUtcMs) next = math.min(next, start + 1);
  }
  return next;
}

/// Planned and studied minutes for today-6..today.
///
/// Studied: recorded minutes of completed and skipped sessions (and of parked
/// and paused ones of completed tasks), on
/// [sessionDay] (the day it really started, else the planned one). Planned:
/// planned minutes on the day of `plannedStart`, whatever became of the
/// session, except "Study now" sessions and pinned sessions still ahead of a
/// completed task.
LastSevenDays lastSevenDays(
  Iterable<Task> tasks,
  Iterable<StudySession> sessions, {
  required CivilDate today,
  required int nowUtcMs,
  required ZoneConverter zone,
}) {
  final done = {
    for (final t in tasks)
      if (t.isCompleted) t.id,
  };
  final planned = <CivilDate, int>{};
  final studied = <CivilDate, int>{};
  for (final s in sessions) {
    final day = sessionDay(s, zone);
    studied[day] = (studied[day] ?? 0) + _recordedMinutes(s, done);
    final start = s.plannedStart.millisecondsSinceEpoch;
    if (s.isAdHoc ||
        (s.isPinned && start >= nowUtcMs && done.contains(s.taskId))) {
      continue;
    }
    final plannedDay = zone.fromInstant(start).date;
    planned[plannedDay] = (planned[plannedDay] ?? 0) + s.plannedMinutes;
  }
  return LastSevenDays([
    for (final date in daysFrom(today.addDays(-6), 7))
      DayMinutes(
        date,
        planned: planned[date] ?? 0,
        studied: studied[date] ?? 0,
      ),
  ]);
}

/// One subject's work ahead ([subject] null: tasks with no subject).
final class SubjectWorkload {
  const SubjectWorkload(
    this.subject, {
    required this.scheduledMinutes,
    required this.unplannedMinutes,
  });

  final Subject? subject;

  /// Minutes left on planned sessions that have not ended.
  final int scheduledMinutes;

  /// Minutes of open tasks that no session covers.
  final int unplannedMinutes;

  int get totalMinutes => scheduledMinutes + unplannedMinutes;
}

/// Work ahead per subject: largest total first, then name (no subject after
/// named ones), then id. Subjects with nothing ahead are left out.
///
/// Scheduled: what a planned session of an open task still covers
/// ([plannedCoverMinutes], the rule that decides what is unplanned), so one
/// that should have started but has not ended counts, a missed one does not
/// and a parked one counts what is left of it. A running or paused session is
/// in neither figure (it covers its task, so it is not unplanned either).
List<SubjectWorkload> workloadBySubject(
  List<TaskListItem> items,
  Iterable<StudySession> sessions, {
  required int nowUtcMs,
}) {
  final open = {
    for (final i in items)
      if (!i.task.isCompleted) i.task.id: i.subject,
  };
  final subjects = <String?, Subject?>{};
  final scheduled = <String?, int>{};
  final unplanned = <String?, int>{};
  void add(Map<String?, int> into, Subject? subject, int minutes) {
    subjects[subject?.id] = subject;
    into[subject?.id] = (into[subject?.id] ?? 0) + minutes;
  }

  for (final s in sessions) {
    if (s.status == SessionStatus.planned && open.containsKey(s.taskId)) {
      add(scheduled, open[s.taskId], plannedCoverMinutes([s], nowUtcMs));
    }
  }
  for (final work in unscheduledWork(
    [for (final i in items) i.task],
    sessions,
    nowUtcMs: nowUtcMs,
  )) {
    add(unplanned, open[work.task.id], work.minutes);
  }

  return [
    for (final entry in subjects.entries)
      SubjectWorkload(
        entry.value,
        scheduledMinutes: scheduled[entry.key] ?? 0,
        unplannedMinutes: unplanned[entry.key] ?? 0,
      ),
  ].where((w) => w.totalMinutes > 0).toList()..sort(_byWorkload);
}

int _byWorkload(SubjectWorkload a, SubjectWorkload b) {
  var order = b.totalMinutes.compareTo(a.totalMinutes);
  if (order != 0) return order;
  final left = a.subject, right = b.subject;
  if (left == null) return right == null ? 0 : 1;
  if (right == null) return -1;
  order = left.name.toLowerCase().compareTo(right.name.toLowerCase());
  return order != 0 ? order : left.id.compareTo(right.id);
}

/// Open deadlines of one week.
final class DeadlineWeek {
  const DeadlineWeek(this.firstDay, this.tasks);

  final CivilDate firstDay;
  final List<Task> tasks;

  int get count => tasks.length;
}

/// Open tasks by the week of their deadline, overdue ones apart.
final class DeadlineConcentration {
  const DeadlineConcentration({required this.weeks, required this.overdue});

  /// In date order; only weeks that have a deadline.
  final List<DeadlineWeek> weeks;

  /// Open tasks whose deadline date is before today.
  final List<Task> overdue;

  /// The most deadlines any week has, 0 with no week.
  int get mostInOneWeek => weeks.fold(0, (m, w) => math.max(m, w.count));

  /// The week with more deadlines than every other one, or null. The overdue
  /// group never competes.
  DeadlineWeek? get busiest {
    final most = mostInOneWeek;
    final top = weeks.where((w) => w.count == most);
    return top.length == 1 ? top.first : null;
  }
}

int _byDeadline(Task a, Task b) {
  final order = a.deadline.compareTo(b.deadline);
  return order != 0 ? order : a.id.compareTo(b.id);
}

DeadlineConcentration deadlineConcentration(
  Iterable<Task> tasks, {
  required CivilDate today,
  required int weekStartDay,
}) {
  final open = [
    for (final t in tasks)
      if (!t.isCompleted) t,
  ]..sort(_byDeadline);
  final weeks = <CivilDate, List<Task>>{};
  final overdue = <Task>[];
  for (final t in open) {
    if (t.isOverdueOn(today)) {
      overdue.add(t);
    } else {
      (weeks[weekStartOf(t.deadline.date, weekStartDay)] ??= []).add(t);
    }
  }
  return DeadlineConcentration(
    weeks: [for (final e in weeks.entries) DeadlineWeek(e.key, e.value)],
    overdue: overdue,
  );
}

/// Estimated against tracked time of one type's completed tasks.
final class TypeEstimate {
  const TypeEstimate(
    this.type, {
    required this.count,
    required this.estimatedMinutes,
    required this.trackedMinutes,
  });

  final TaskType type;
  final int count;
  final int estimatedMinutes;
  final int trackedMinutes;

  /// Studied beyond the estimate; negative when it took less.
  int get differenceMinutes => trackedMinutes - estimatedMinutes;
}

/// Completed tasks with at least one tracked minute, per type (in the order of
/// [TaskType]; a type with none is left out).
List<TypeEstimate> estimateVsActual(Iterable<TaskListItem> items) => [
  for (final type in TaskType.values)
    if ([
          for (final i in items)
            if (i.task.type == type &&
                i.task.isCompleted &&
                i.trackedMinutes > 0)
              i,
        ]
        case final done when done.isNotEmpty)
      TypeEstimate(
        type,
        count: done.length,
        estimatedMinutes: done.fold(
          0,
          (sum, i) => sum + i.task.estimatedMinutes,
        ),
        trackedMinutes: done.fold(0, (sum, i) => sum + i.trackedMinutes),
      ),
];

/// Everything Insights shows from the stored rows. The capacity figure comes
/// from the engine and is asked for on its own.
final class InsightsFigures {
  const InsightsFigures({
    required this.hasStudied,
    required this.lastSevenDays,
    required this.workload,
    required this.deadlines,
    required this.estimates,
    required this.unscheduled,
  });

  final bool hasStudied;
  final LastSevenDays lastSevenDays;
  final List<SubjectWorkload> workload;
  final DeadlineConcentration deadlines;
  final List<TypeEstimate> estimates;

  /// The same list as the Plan tray ([unscheduledWork]).
  final List<UnscheduledWork> unscheduled;

  int get unscheduledMinutes =>
      unscheduled.fold(0, (sum, w) => sum + w.minutes);
}

InsightsFigures insightsFigures(
  List<TaskListItem> items,
  List<StudySession> sessions, {
  required CivilDate today,
  required int nowUtcMs,
  required ZoneConverter zone,
  required int weekStartDay,
}) {
  final tasks = [for (final i in items) i.task];
  return InsightsFigures(
    hasStudied: hasStudied(
      sessions,
      done: {
        for (final i in items)
          if (i.task.isCompleted) i.task.id,
      },
    ),
    lastSevenDays: lastSevenDays(
      tasks,
      sessions,
      today: today,
      nowUtcMs: nowUtcMs,
      zone: zone,
    ),
    workload: workloadBySubject(items, sessions, nowUtcMs: nowUtcMs),
    deadlines: deadlineConcentration(
      tasks,
      today: today,
      weekStartDay: weekStartDay,
    ),
    estimates: estimateVsActual(items),
    unscheduled: unscheduledWork(tasks, sessions, nowUtcMs: nowUtcMs),
  );
}

/// The weekly review (UX_FLOWS §8).
final class WeeklyReview {
  const WeeklyReview({
    required this.lastSevenDays,
    required this.comingUp,
    required this.overdue,
    required this.isWeekStart,
  });

  final LastSevenDays lastSevenDays;

  /// Open tasks due today..today+6, by deadline. One due earlier today is
  /// still here: overdue starts the next day, as on Today and Tasks.
  final List<Task> comingUp;

  /// Open tasks due before today.
  final List<Task> overdue;

  /// Today is the first day of the week: Today shows the review card.
  final bool isWeekStart;
}

WeeklyReview weeklyReview(
  Iterable<Task> tasks,
  Iterable<StudySession> sessions, {
  required CivilDate today,
  required int nowUtcMs,
  required ZoneConverter zone,
  required int weekStartDay,
}) {
  final open = [
    for (final t in tasks)
      if (!t.isCompleted) t,
  ]..sort(_byDeadline);
  final last = today.addDays(6);
  return WeeklyReview(
    lastSevenDays: lastSevenDays(
      tasks,
      sessions,
      today: today,
      nowUtcMs: nowUtcMs,
      zone: zone,
    ),
    comingUp: [
      for (final t in open)
        if (!t.isOverdueOn(today) && !t.deadline.date.isAfter(last)) t,
    ],
    overdue: [
      for (final t in open)
        if (t.isOverdueOn(today)) t,
    ],
    isWeekStart: today.weekday == weekStartDay,
  );
}
