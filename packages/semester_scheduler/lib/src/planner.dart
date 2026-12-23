import 'allocation.dart';
import 'busy.dart';
import 'capacity.dart';
import 'effort.dart';
import 'horizon.dart';
import 'inputs.dart';
import 'outputs.dart';
import 'report.dart';
import 'scoring.dart';
import 'session_warnings.dart';
import 'slots.dart';
import 'zone_converter.dart';

/// Plans study sessions (SCHEDULING_ALGORITHM §1). Pure and deterministic: the
/// same [input] always gives an equal [ScheduleResult], in the same order. It
/// reads no clock and generates no ids.
///
/// The pipeline runs in stages, each a small function that can be tested alone:
///
/// 1. horizon: [resolveHorizon] (defaults, cap, explicit override);
/// 2. slots: [expandFreeSlots] (availability minus exceptions, civil to
///    instants with DST rules, nothing before now rounded up) over the horizon
///    and on to the end of the term, then [subtractBusy] (existing sessions
///    from [collectBusyTime], padded by the break);
/// 3. effort: [effortToSchedule] per task (pinned and out-of-horizon planned
///    sessions subtracted);
/// 4. score: [rankTasks] (urgency, priority, importance, pressure, tie-breaks);
/// 5. allocate: [allocate], the greedy day-by-day placement (daily limit,
///    splitting, exam revision window);
/// 6. report: [buildCapacityReport] (whole-term capacity, unscheduled reasons,
///    `deadlineAtRisk`, `overloadedDay`, `termOverload`) and [sessionWarnings]
///    (pinned conflicts, completed tasks, sessions after the deadline).
ScheduleResult plan(SchedulerInput input) {
  final zone = input.zone;
  final config = input.config;
  final settings = input.settings;

  // Stage 1: horizon.
  final horizon = resolveHorizon(
    zone: zone,
    nowUtcMs: input.nowUtcMs,
    tasks: input.tasks,
    sessions: input.sessions,
    config: config,
    explicitStart: input.horizonStart,
    explicitEnd: input.horizonEnd,
  );
  final earliestStart = roundUpToMinutes(
    input.nowUtcMs,
    config.startRoundingMinutes,
  );
  final today = zone.fromInstant(input.nowUtcMs).date;

  // Stage 3 (before slots, which need the term end): effort to schedule.
  final work = <TaskWork>[];
  for (final task in input.tasks) {
    final deadline = zone.toInstant(task.deadline);
    work.add(
      TaskWork(
        task: task,
        effortToSchedule: effortToSchedule(
          task: task,
          sessions: input.sessions,
          nowUtcMs: input.nowUtcMs,
          horizonStart: horizon.start,
          horizonEnd: horizon.end,
          zone: zone,
        ),
        deadlineUtcMs: deadline,
        isOverdue: deadline < input.nowUtcMs,
      ),
    );
  }

  // Stage 2: free slots over the horizon and on to the end of the term, with
  // existing sessions cut out.
  final end = termEnd(
    work: work,
    horizon: horizon,
    config: config,
    zone: zone,
    today: today,
  );
  final slotsEnd = end.date.isAfter(horizon.end) ? end.date : horizon.end;
  final rawSlots = expandFreeSlots(
    zone: zone,
    from: horizon.start,
    to: slotsEnd,
    availability: input.availability,
    exceptions: input.exceptions,
    notBeforeUtcMs: earliestStart,
  );
  final busy = collectBusyTime(
    sessions: input.sessions,
    nowUtcMs: input.nowUtcMs,
    horizonStart: horizon.start,
    horizonEnd: horizon.end,
    zone: zone,
  );
  final slots = subtractBusy(
    rawSlots,
    paddedUnion(busy.blocks, settings.breakMinutes * msPerMinute),
  );
  final term = TermCapacity(
    slots: slots,
    countedMinutes: busy.countedMinutes,
    dailyLimitMinutes: settings.dailyLimitMinutes,
  );

  // Stage 4: score and order (ranked for the first planned day).
  final firstDay = today.isAfter(horizon.start) ? today : horizon.start;
  final ranked = rankTasks(
    work: work.where((w) => w.effortToSchedule > 0),
    day: firstDay,
    slots: slots,
    config: config,
    zone: zone,
  );

  // Stage 5: allocation.
  final allocation = allocate(
    input: input,
    horizon: horizon,
    work: work,
    slots: slots,
    busy: busy,
    term: term,
  );

  // Stage 6: capacity, unscheduled reasons and warnings.
  final report = buildCapacityReport(
    input: input,
    horizon: horizon,
    work: work,
    order: [for (final r in ranked) r.work.task.key],
    term: term,
    allocation: allocation,
    busy: busy,
    end: end,
    today: today,
  );

  final warnings = <PlanWarning>[
    for (final w in _overdueOrder(work)) TaskOverdue(w.task.key),
    ...sessionWarnings(input: input, busy: busy, work: work),
    ...report.warnings,
  ];

  return ScheduleResult(
    horizonStart: horizon.start,
    horizonEnd: horizon.end,
    earliestStartUtcMs: earliestStart,
    sessions: allocation.sessions,
    unscheduled: report.unscheduled,
    warnings: warnings,
    capacity: report.summary,
  );
}

/// Overdue tasks, earliest deadline first, then `createdAt`, then key.
List<TaskWork> _overdueOrder(List<TaskWork> work) {
  final overdue = work.where((w) => w.isOverdue).toList()
    ..sort((a, b) {
      final byDeadline = a.deadlineUtcMs.compareTo(b.deadlineUtcMs);
      if (byDeadline != 0) return byDeadline;
      final byCreated = a.task.createdAtUtcMs.compareTo(b.task.createdAtUtcMs);
      return byCreated != 0 ? byCreated : a.task.key.compareTo(b.task.key);
    });
  return overdue;
}
