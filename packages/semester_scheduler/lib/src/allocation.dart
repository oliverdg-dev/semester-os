import 'busy.dart';
import 'capacity.dart';
import 'civil_time.dart';
import 'horizon.dart';
import 'inputs.dart';
import 'outputs.dart';
import 'scheduler_config.dart';
import 'scoring.dart';
import 'slots.dart';
import 'task_kind.dart';
import 'zone_converter.dart';

/// What the allocation stage produced.
final class Allocation {
  Allocation({
    required Iterable<ProposedSession> sessions,
    required this.leftoverMinutes,
    required this.limitBoundDates,
  }) : sessions = List.unmodifiable(sessions);

  /// Proposed sessions in chronological order.
  final List<ProposedSession> sessions;

  /// Effort still unplaced per task key (only tasks with something left).
  final Map<String, int> leftoverMinutes;

  /// Horizon days on which the daily limit, not the free time, stopped the
  /// allocation: less than `minSessionMinutes` of the limit is left and free
  /// slot time remains unused.
  final Set<CivilDate> limitBoundDates;
}

/// The length of the next session of a task, or null when none fits
/// (SCHEDULING_ALGORITHM §5, "Allocation").
///
/// - [effort] is what the task still needs, [maxLen] the most the slot, the
///   day budget and the deadline allow;
/// - a session is at least `min(minSession, effort)` long: a task whose whole
///   effort is below the minimum still gets one short session;
/// - the length is `min(preferred, effort, maxLen)`;
/// - a split must not leave a remainder below [minSession]: when it would, the
///   session absorbs the remainder if everything fits (it may then exceed the
///   preferred length by less than [minSession]), otherwise it is shortened so
///   the remainder is exactly [minSession]; if that leaves less than
///   [minSession] for this session, no length fits here.
int? sessionLength({
  required int effort,
  required int maxLen,
  required int preferred,
  required int minSession,
}) {
  if (effort < 1) return null;
  final minLen = effort < minSession ? effort : minSession;
  if (maxLen < minLen) return null;
  var len = preferred < effort ? preferred : effort;
  if (len > maxLen) len = maxLen;
  if (len < minLen) len = minLen;
  final rest = effort - len;
  if (rest > 0 && rest < minSession) {
    if (effort <= maxLen) return effort;
    final shortened = effort - minSession;
    return shortened >= minSession ? shortened : null;
  }
  return len;
}

/// The days an exam may be studied on (SCHEDULING_ALGORITHM §5, rule 8).
final class ExamWindow {
  const ExamWindow(this.nominalStart, this.start);

  /// `deadlineDate - examRevisionDays`.
  final CivilDate nominalStart;

  /// The first day exam sessions may use: [nominalStart], or earlier when the
  /// window had to be extended day by day to hold the effort.
  final CivilDate start;
}

/// The window of an exam that is not overdue and still has effort, else null.
ExamWindow? examWindowFor({
  required TaskWork work,
  required int examRevisionDays,
  required TermCapacity term,
  required CivilDate firstDay,
}) {
  final task = work.task;
  if (task.type != TaskType.exam || work.isOverdue) return null;
  final deadlineDate = task.deadline.date;
  final nominal = deadlineDate.addDays(-examRevisionDays);
  var start = nominal;
  var capacity = term.between(
    start,
    deadlineDate,
    untilUtcMs: work.deadlineUtcMs,
  );
  final last = term.lastDate;
  while (capacity < work.effortToSchedule && start.isAfter(firstDay)) {
    if (last == null) {
      // No free time anywhere: the window reaches back to the first day.
      start = firstDay;
      break;
    }
    // Days after the last free slot add nothing; skip them instead of walking
    // back one by one from a far-future exam.
    final skipTo = last.addDays(1);
    if (start.isAfter(skipTo)) {
      start = skipTo;
      continue;
    }
    start = start.addDays(-1);
    capacity += term.minutesOn(start);
  }
  return ExamWindow(nominal, start);
}

class _State {
  _State(this.work, this.window) : remaining = work.effortToSchedule;

  final TaskWork work;
  final ExamWindow? window;
  int remaining;

  PlanTask get task => work.task;
}

class _Placed {
  _Placed(this.taskKey, this.start, this.end, this.reasons, this.fits);

  final String taskKey;
  final int start;
  final int end;
  final List<SessionReason> reasons;

  /// Whether the "fits before deadline" reason closes the list.
  final bool fits;
}

/// Stage 5: greedy day-by-day allocation (SCHEDULING_ALGORITHM §5).
///
/// [slots] are the free slots of the whole term after busy time (see
/// [subtractBusy]); only those on dates inside [horizon] are used.
Allocation allocate({
  required SchedulerInput input,
  required Horizon horizon,
  required List<TaskWork> work,
  required List<FreeSlot> slots,
  required BusyTime busy,
  required TermCapacity term,
}) {
  final zone = input.zone;
  final config = input.config;
  final settings = input.settings;
  final breakMs = settings.breakMinutes * msPerMinute;
  final today = zone.fromInstant(input.nowUtcMs).date;
  final firstDay = today.isAfter(horizon.start) ? today : horizon.start;

  final states = <_State>[
    for (final w in work)
      if (w.effortToSchedule > 0)
        _State(
          w,
          examWindowFor(
            work: w,
            examRevisionDays: settings.examRevisionDays,
            term: term,
            firstDay: firstDay,
          ),
        ),
  ];

  final byDate = <CivilDate, List<FreeSlot>>{};
  for (final s in slots) {
    if (s.date.isBefore(horizon.start) || s.date.isAfter(horizon.end)) continue;
    (byDate[s.date] ??= []).add(s);
  }
  final dates = byDate.keys.toList()..sort();

  final placed = <_Placed>[];
  final limitBound = <CivilDate>{};
  var nextAllowed = 0; // earliest start that keeps the break after a session

  for (final date in dates) {
    var budget = settings.dailyLimitMinutes - (busy.countedMinutes[date] ?? 0);
    if (budget < 1) {
      limitBound.add(date);
      continue;
    }
    final dayStart = instantOfMinute(zone, date, 0);
    final ranked = rankTasks(
      work: [
        for (final s in states)
          if (s.remaining > 0 &&
              (s.work.isOverdue || s.work.deadlineUtcMs > dayStart))
            TaskWork(
              task: s.task,
              effortToSchedule: s.remaining,
              deadlineUtcMs: s.work.deadlineUtcMs,
              isOverdue: s.work.isOverdue,
            ),
      ],
      day: date,
      slots: slots,
      config: config,
      zone: zone,
    );
    final stateByKey = {for (final s in states) s.task.key: s};
    final order = [for (final r in ranked) stateByKey[r.work.task.key]!];
    final sessionsToday = Map<String, int>.of(
      busy.sessionsByTaskByDay[date] ?? const {},
    );

    var unused = 0;
    for (final slot in byDate[date]!) {
      var cursor = roundUpToMinutes(
        slot.startUtcMs > nextAllowed ? slot.startUtcMs : nextAllowed,
        1,
      );
      final slotEnd = floorToMinute(slot.endUtcMs);
      while (budget >= 1) {
        final slotRemaining = (slotEnd - cursor) ~/ msPerMinute;
        if (slotRemaining < 1) break;

        _State? chosen;
        var chosenIndex = 0;
        var length = 0;
        for (var i = 0; i < order.length; i++) {
          final s = order[i];
          if (s.remaining < 1) continue;
          if ((sessionsToday[s.task.key] ?? 0) >=
              config.maxSessionsPerTaskPerDay) {
            continue;
          }
          final window = s.window;
          if (window != null && date.isBefore(window.start)) continue;
          var maxLen = slotRemaining < budget ? slotRemaining : budget;
          if (!s.work.isOverdue) {
            final untilDeadline =
                (floorToMinute(s.work.deadlineUtcMs) - cursor) ~/ msPerMinute;
            if (untilDeadline < maxLen) maxLen = untilDeadline;
          }
          final len = sessionLength(
            effort: s.remaining,
            maxLen: maxLen,
            preferred: settings.preferredSessionMinutes,
            minSession: config.minSessionMinutes,
          );
          if (len == null) continue;
          chosen = s;
          chosenIndex = i;
          length = len;
          break;
        }
        if (chosen == null) break;

        final end = cursor + length * msPerMinute;
        placed.add(
          _Placed(
            chosen.task.key,
            cursor,
            end,
            _baseReasons(
              state: chosen,
              date: date,
              isTop: chosenIndex == 0 && order.length > 1,
              config: config,
            ),
            !chosen.work.isOverdue,
          ),
        );
        chosen.remaining -= length;
        budget -= length;
        sessionsToday[chosen.task.key] =
            (sessionsToday[chosen.task.key] ?? 0) + 1;
        cursor = end + breakMs;
        nextAllowed = cursor;
      }
      if (slotEnd > cursor) unused += (slotEnd - cursor) ~/ msPerMinute;
    }
    if (budget < config.minSessionMinutes && unused > 0) {
      limitBound.add(date);
    }
  }

  return Allocation(
    sessions: _finish(placed),
    leftoverMinutes: {
      for (final s in states)
        if (s.remaining > 0) s.task.key: s.remaining,
    },
    limitBoundDates: limitBound,
  );
}

/// Reason codes of one session before the split numbering is known, in the
/// order "Why here?" shows them.
List<SessionReason> _baseReasons({
  required _State state,
  required CivilDate date,
  required bool isTop,
  required SchedulerConfig config,
}) {
  final reasons = <SessionReason>[];
  final task = state.task;
  if (state.work.isOverdue) return [const OverdueReason()];

  final window = state.window;
  if (window != null) {
    if (date.isBefore(window.nominalStart)) {
      reasons.add(const RevisionWindowExtendedReason());
    }
    reasons.add(ExamRevisionWindowReason(task.deadline.date.daysSince(date)));
  }
  final daysLeft = task.deadline.date.daysSince(date);
  if (daysLeft <= config.deadlineSoonDays) {
    reasons.add(DeadlineSoonReason(daysLeft < 0 ? 0 : daysLeft));
  }
  if (task.priority == TaskPriority.high) {
    reasons.add(const HighPriorityReason());
  }
  final importance = importanceOf(task, config);
  if (importance >= config.highImportanceThreshold) {
    reasons.add(HighImportanceReason(importance));
  }
  if (isTop) reasons.add(const HighestScoreReason());
  return reasons;
}

/// Adds the split numbering (`part` of `total` per task, by start time) and the
/// closing "fits before the deadline" reason, and builds the sessions.
List<ProposedSession> _finish(List<_Placed> placed) {
  final totals = <String, int>{};
  for (final p in placed) {
    totals[p.taskKey] = (totals[p.taskKey] ?? 0) + 1;
  }
  final parts = <String, int>{};
  final sessions = <ProposedSession>[];
  for (final p in placed) {
    final part = (parts[p.taskKey] ?? 0) + 1;
    parts[p.taskKey] = part;
    final total = totals[p.taskKey]!;
    sessions.add(
      ProposedSession(
        taskKey: p.taskKey,
        startUtcMs: p.start,
        endUtcMs: p.end,
        reasons: [
          ...p.reasons,
          if (total > 1) SplitLargeTaskReason(part, total),
          if (p.fits) const FitsBeforeDeadlineReason(),
        ],
      ),
    );
  }
  return sessions;
}
