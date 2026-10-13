import 'busy.dart';
import 'civil_time.dart';
import 'inputs.dart';
import 'outputs.dart';
import 'scoring.dart';
import 'slots.dart';
import 'zone_converter.dart';

/// Warnings about sessions that already exist (SCHEDULING_ALGORITHM §5,
/// "Pinned sessions", and §6): pinned conflicts, sessions of completed tasks
/// and sessions that now end after their task's deadline.
///
/// Only planned sessions that start at or after [nowUtcMs] are judged; a
/// session already past its start is missed history, not a plan. Existing
/// sessions are never changed: a conflict is reported and the session stays.
///
/// - A pinned session of a task that is no longer in the input (completed)
///   gives `PinnedConflict(taskAlreadyComplete)` and nothing else; an unpinned
///   one gives `TaskAlreadyComplete`.
/// - A pinned session gives one `PinnedConflict` per kind that applies:
///   `outsideAvailability` (not wholly inside the enabled weekly windows;
///   ad-hoc sessions are exempt), `overlapsBusyTime` (overlaps an exception or
///   another session's busy interval, including another pinned session),
///   `overDailyLimit` (it is pushed past the daily limit by the day's earlier
///   study, in start order) and `afterDeadline` (it ends after the deadline).
///   Spacing closer than the break is not a conflict.
/// - An unpinned session ending after its task's deadline gives
///   `SessionAfterDeadline`. An overdue task has no deadline to break, so it
///   never gives `afterDeadline` or `SessionAfterDeadline`.
///
/// The list is ordered by session start, then key, then kind.
List<PlanWarning> sessionWarnings({
  required SchedulerInput input,
  required BusyTime busy,
  required List<TaskWork> work,
}) {
  final zone = input.zone;
  final now = input.nowUtcMs;
  final workByKey = {for (final w in work) w.task.key: w};

  final windowsByDay = <int, List<MinuteRange>>{};
  for (final w in input.availability) {
    if (!w.enabled || w.endMinute <= w.startMinute) continue;
    (windowsByDay[w.dayOfWeek] ??= []).add((
      start: w.startMinute,
      end: w.endMinute,
    ));
  }
  for (final day in windowsByDay.keys.toList()) {
    windowsByDay[day] = mergeRanges(windowsByDay[day]!);
  }

  final exceptions = <BusyInterval>[
    for (final e in input.exceptions)
      if (e.endMinute > e.startMinute)
        BusyInterval(
          startUtcMs: instantOfMinute(zone, e.date, e.startMinute),
          endUtcMs: instantOfMinute(zone, e.date, e.endMinute),
        ),
  ];

  final overLimit = <String>{};
  final running = <CivilDate, int>{};
  for (final c in busy.counted) {
    final total = (running[c.date] ?? 0) + c.minutes;
    running[c.date] = total;
    if (c.isPinned && total > input.settings.dailyLimitMinutes) {
      overLimit.add(c.sessionKey);
    }
  }

  final found = <({int start, String key, int order, PlanWarning warning})>[];
  void add(ExistingSession s, int order, PlanWarning warning) => found.add((
    start: s.plannedStartUtcMs,
    key: s.key,
    order: order,
    warning: warning,
  ));

  for (final s in input.sessions) {
    if (s.status != SessionStatus.planned || s.plannedStartUtcMs < now) {
      continue;
    }
    final task = workByKey[s.taskKey];
    if (!s.isPinned) {
      if (task == null) {
        add(s, 0, TaskAlreadyComplete(s.key));
      } else if (!task.isOverdue && s.plannedEndUtcMs > task.deadlineUtcMs) {
        add(s, 0, SessionAfterDeadline(s.key));
      }
      continue;
    }

    void conflict(PinnedConflictKind kind) =>
        add(s, kind.index, PinnedConflict(s.key, kind));
    if (task == null) {
      conflict(PinnedConflictKind.taskAlreadyComplete);
      continue;
    }
    if (!s.isAdHoc &&
        !_insideAvailability(
          zone,
          windowsByDay,
          s.plannedStartUtcMs,
          s.plannedEndUtcMs,
        )) {
      conflict(PinnedConflictKind.outsideAvailability);
    }
    if (_overlapsOthers(s, busy.blocks, exceptions)) {
      conflict(PinnedConflictKind.overlapsBusyTime);
    }
    if (overLimit.contains(s.key)) conflict(PinnedConflictKind.overDailyLimit);
    if (!task.isOverdue && s.plannedEndUtcMs > task.deadlineUtcMs) {
      conflict(PinnedConflictKind.afterDeadline);
    }
  }

  found.sort((a, b) {
    final byStart = a.start.compareTo(b.start);
    if (byStart != 0) return byStart;
    final byKey = a.key.compareTo(b.key);
    return byKey != 0 ? byKey : a.order.compareTo(b.order);
  });
  return [for (final f in found) f.warning];
}

bool _overlapsOthers(
  ExistingSession s,
  List<BusyInterval> blocks,
  List<BusyInterval> exceptions,
) {
  final start = s.plannedStartUtcMs;
  final end = s.plannedEndUtcMs;
  if (end <= start) return false;
  bool hits(BusyInterval b) =>
      b.ownerKey != s.key && b.startUtcMs < end && b.endUtcMs > start;
  return blocks.any(hits) || exceptions.any(hits);
}

/// Whether `[start, end]` lies wholly inside the enabled weekly windows of the
/// dates it touches (windows that touch across midnight form one range).
bool _insideAvailability(
  ZoneConverter zone,
  Map<int, List<MinuteRange>> windowsByDay,
  int start,
  int end,
) {
  final first = zone.fromInstant(start).date;
  final last = zone.fromInstant(end > start ? end - 1 : end).date;
  final ranges = <({int start, int end})>[];
  for (var date = first; !date.isAfter(last); date = date.addDays(1)) {
    for (final w in windowsByDay[date.weekday] ?? const <MinuteRange>[]) {
      final from = instantOfMinute(zone, date, w.start);
      final to = instantOfMinute(zone, date, w.end);
      if (to > from) ranges.add((start: from, end: to));
    }
  }
  if (end <= start) {
    return ranges.any((r) => r.start <= start && r.end >= start);
  }
  ranges.sort((a, b) => a.start.compareTo(b.start));
  var coveredUpTo = start;
  for (final r in ranges) {
    if (r.start > coveredUpTo) break;
    if (r.end > coveredUpTo) coveredUpTo = r.end;
    if (coveredUpTo >= end) return true;
  }
  return false;
}
