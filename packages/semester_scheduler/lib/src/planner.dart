import 'effort.dart';
import 'horizon.dart';
import 'inputs.dart';
import 'outputs.dart';
import 'scoring.dart';
import 'slots.dart';

/// Plans study sessions (SCHEDULING_ALGORITHM §1). Pure and deterministic: the
/// same [input] always gives an equal [ScheduleResult], in the same order. It
/// reads no clock and generates no ids.
///
/// The pipeline runs in stages, each a small function that can be tested alone:
///
/// 1. horizon: [resolveHorizon] (defaults, cap, explicit override);
/// 2. slots: [expandFreeSlots] (availability minus exceptions, civil to
///    instants with DST rules, nothing before now rounded up);
/// 3. effort: [effortToSchedule] per task (pinned and out-of-horizon planned
///    sessions subtracted);
/// 4. score: [rankTasks] (urgency, priority, importance, pressure, tie-breaks);
/// 5. allocate: [allocate], **placeholder**. Phase 3 batch 2 replaces it with
///    the greedy day-by-day allocation (busy-time subtraction with break
///    padding, daily limit, splitting, exam revision window, pinned sessions
///    and their conflicts). Until then it proposes nothing and reports every
///    minute as unscheduled;
/// 6. capacity: [summarizeCapacity], **placeholder**. Batch 2 makes it the
///    whole-term check without the horizon cap and adds `termOverload`,
///    `deadlineAtRisk` and `overloadedDay`. Until then it compares free minutes
///    inside the horizon with required effort and adds no warning.
ScheduleResult plan(SchedulerInput input) {
  final zone = input.zone;
  final config = input.config;

  // Stage 1: horizon.
  final horizon = resolveHorizon(
    zone: zone,
    nowUtcMs: input.nowUtcMs,
    tasks: input.tasks,
    config: config,
    explicitStart: input.horizonStart,
    explicitEnd: input.horizonEnd,
  );
  final earliestStart = roundUpToMinutes(
    input.nowUtcMs,
    config.startRoundingMinutes,
  );

  // Stage 2: free slots.
  final slots = expandFreeSlots(
    zone: zone,
    from: horizon.start,
    to: horizon.end,
    availability: input.availability,
    exceptions: input.exceptions,
    notBeforeUtcMs: earliestStart,
  );

  // Stage 3: effort to schedule.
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

  // Stage 4: score and order (ranked for the first planned day).
  final today = zone.fromInstant(input.nowUtcMs).date;
  final firstDay = today.isAfter(horizon.start) ? today : horizon.start;
  final ranked = rankTasks(
    work: work.where((w) => w.effortToSchedule > 0),
    day: firstDay,
    slots: slots,
    config: config,
    zone: zone,
  );

  // Stage 5: allocation (placeholder).
  final allocation = allocate(ranked: ranked, slots: slots, input: input);

  // Stage 6: capacity (placeholder).
  final capacity = summarizeCapacity(slots: slots, work: work);

  final warnings = <PlanWarning>[
    for (final w in _overdueOrder(work)) TaskOverdue(w.task.key),
  ];

  return ScheduleResult(
    horizonStart: horizon.start,
    horizonEnd: horizon.end,
    earliestStartUtcMs: earliestStart,
    sessions: allocation.sessions,
    unscheduled: allocation.unscheduled,
    warnings: warnings,
    capacity: capacity,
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

/// What the allocation stage produced.
final class Allocation {
  const Allocation({required this.sessions, required this.unscheduled});

  final List<ProposedSession> sessions;
  final List<UnscheduledItem> unscheduled;
}

/// Stage 5. PLACEHOLDER: places nothing. Every task's effort is reported
/// unscheduled, in priority order, as `noAvailability` when the horizon has no
/// free slot at all and `notEnoughTime` otherwise. Replaced in Phase 3 batch 2.
Allocation allocate({
  required List<RankedTask> ranked,
  required List<FreeSlot> slots,
  required SchedulerInput input,
}) {
  final reason = slots.isEmpty
      ? UnscheduledReason.noAvailability
      : UnscheduledReason.notEnoughTime;
  return Allocation(
    sessions: const [],
    unscheduled: [
      for (final r in ranked)
        UnscheduledItem(
          taskKey: r.work.task.key,
          minutes: r.work.effortToSchedule,
          reason: reason,
        ),
    ],
  );
}

/// Stage 6. PLACEHOLDER: free minutes inside the horizon versus the effort
/// still to place. Replaced in Phase 3 batch 2 by the whole-term check.
CapacitySummary summarizeCapacity({
  required List<FreeSlot> slots,
  required List<TaskWork> work,
}) {
  var available = 0;
  for (final s in slots) {
    available += s.minutes;
  }
  var required = 0;
  for (final w in work) {
    required += w.effortToSchedule;
  }
  return CapacitySummary(
    availableMinutes: available,
    requiredMinutes: required,
  );
}
