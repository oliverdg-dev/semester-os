import 'allocation.dart';
import 'busy.dart';
import 'capacity.dart';
import 'civil_time.dart';
import 'horizon.dart';
import 'inputs.dart';
import 'outputs.dart';
import 'scheduler_config.dart';
import 'scoring.dart';
import 'zone_converter.dart';

/// The last civil date the whole-term check and the slot expansion must reach
/// and the instant the term ends (SCHEDULING_ALGORITHM §6).
///
/// The term ends at the latest deadline of a task that still has effort. When
/// an overdue task has effort (no deadline of its own) or no task has any, the
/// term reaches at least the end of the horizon. It never reaches further than
/// `today + termCapacityCapDays` unless the horizon itself does.
({CivilDate date, int utcMs}) termEnd({
  required List<TaskWork> work,
  required Horizon horizon,
  required SchedulerConfig config,
  required ZoneConverter zone,
  required CivilDate today,
}) {
  TaskWork? latest;
  var needsHorizon = false;
  for (final w in work) {
    if (w.effortToSchedule < 1) continue;
    if (w.isOverdue) {
      needsHorizon = true;
    } else if (latest == null || w.deadlineUtcMs > latest.deadlineUtcMs) {
      latest = w;
    }
  }
  final cap = today.addDays(config.termCapacityCapDays);
  int endOfDay(CivilDate date) => instantOfMinute(zone, date, minutesPerDay);

  ({CivilDate date, int utcMs})? latestEnd;
  if (latest != null) {
    latestEnd = latest.task.deadline.date.isAfter(cap)
        ? (date: cap, utcMs: endOfDay(cap))
        : (date: latest.task.deadline.date, utcMs: latest.deadlineUtcMs);
  }
  final horizonEnd = (date: horizon.end, utcMs: endOfDay(horizon.end));
  if (latestEnd == null) return horizonEnd;
  if (!needsHorizon) return latestEnd;
  return horizonEnd.utcMs > latestEnd.utcMs ? horizonEnd : latestEnd;
}

/// What the capacity stage reports after allocation.
final class CapacityReport {
  CapacityReport({
    required this.summary,
    required Iterable<UnscheduledItem> unscheduled,
    required Iterable<PlanWarning> warnings,
  }) : unscheduled = List.unmodifiable(unscheduled),
       warnings = List.unmodifiable(warnings);

  final CapacitySummary summary;
  final List<UnscheduledItem> unscheduled;

  /// `OverloadedDay`, `DeadlineAtRisk` and `TermOverload`, in that order.
  final List<PlanWarning> warnings;
}

/// Stage 6: whole-term capacity, the unscheduled list and the capacity
/// warnings (SCHEDULING_ALGORITHM §6).
///
/// [order] is the task keys in priority order; the unscheduled list follows it.
CapacityReport buildCapacityReport({
  required SchedulerInput input,
  required Horizon horizon,
  required List<TaskWork> work,
  required List<String> order,
  required TermCapacity term,
  required Allocation allocation,
  required BusyTime busy,
  required ({CivilDate date, int utcMs}) end,
  required CivilDate today,
}) {
  final workByKey = {for (final w in work) w.task.key: w};

  var required = 0;
  for (final w in work) {
    required += w.effortToSchedule;
  }
  final available = term.until(end.date, end.utcMs);
  final summary = CapacitySummary(
    availableMinutes: available,
    requiredMinutes: required,
  );

  final hasAvailability = input.availability.any(
    (w) => w.enabled && w.endMinute > w.startMinute,
  );

  // Unscheduled entries, in priority order.
  final unscheduled = <UnscheduledItem>[];
  final leftover = allocation.leftoverMinutes;
  for (final key in order) {
    final minutes = leftover[key];
    if (minutes == null) continue;
    final w = workByKey[key]!;
    final UnscheduledReason reason;
    CivilDate? laterFrom;
    if (!hasAvailability) {
      reason = UnscheduledReason.noAvailability;
    } else if (!w.isOverdue &&
        w.task.deadline.date.isAfter(horizon.end) &&
        _fitsWholeTerm(w, work, term)) {
      reason = UnscheduledReason.beyondPlanningWindow;
      laterFrom = horizon.end.addDays(1);
    } else {
      reason = UnscheduledReason.notEnoughTime;
    }
    unscheduled.add(
      UnscheduledItem(
        taskKey: key,
        minutes: minutes,
        reason: reason,
        plannedLaterFrom: laterFrom,
      ),
    );
  }

  final warnings = <PlanWarning>[
    ..._overloadedDays(
      input: input,
      horizon: horizon,
      work: workByKey,
      allocation: allocation,
      busy: busy,
      today: today,
    ),
    ..._deadlineAtRisk(workByKey, leftover, horizon),
    if (summary.shortfallMinutes > 0) TermOverload(summary.shortfallMinutes),
  ];
  return CapacityReport(
    summary: summary,
    unscheduled: unscheduled,
    warnings: warnings,
  );
}

/// Whether everything due no later than [w] (plus every overdue task) fits in
/// the term's capacity up to [w]'s deadline: the earliest-deadline-first
/// feasibility check, so a task due after the planning window is only "planned
/// later" when it really can be.
bool _fitsWholeTerm(TaskWork w, List<TaskWork> work, TermCapacity term) {
  var demand = 0;
  for (final other in work) {
    if (other.effortToSchedule < 1) continue;
    if (other.isOverdue || other.deadlineUtcMs <= w.deadlineUtcMs) {
      demand += other.effortToSchedule;
    }
  }
  return demand <= term.until(w.task.deadline.date, w.deadlineUtcMs);
}

List<PlanWarning> _deadlineAtRisk(
  Map<String, TaskWork> work,
  Map<String, int> leftover,
  Horizon horizon,
) {
  final risky = [
    for (final entry in leftover.entries)
      if (!work[entry.key]!.isOverdue &&
          !work[entry.key]!.task.deadline.date.isAfter(horizon.end))
        work[entry.key]!,
  ]..sort(_byDeadline);
  return [
    for (final w in risky) DeadlineAtRisk(w.task.key, leftover[w.task.key]!),
  ];
}

int _byDeadline(TaskWork a, TaskWork b) {
  final byDeadline = a.deadlineUtcMs.compareTo(b.deadlineUtcMs);
  if (byDeadline != 0) return byDeadline;
  final byCreated = a.task.createdAtUtcMs.compareTo(b.task.createdAtUtcMs);
  return byCreated != 0 ? byCreated : a.task.key.compareTo(b.task.key);
}

/// `OverloadedDay` for each civil day (today onward) where
/// - existing study (completed, active, pinned, ad-hoc) already exceeds the
///   daily limit, by that excess; and/or
/// - the daily limit stopped the allocation while a task due within
///   `overloadLookaheadDays` still has effort left: that effort is added to
///   the day closest to the task's deadline on which this happened (so one
///   task is never counted on several days).
List<PlanWarning> _overloadedDays({
  required SchedulerInput input,
  required Horizon horizon,
  required Map<String, TaskWork> work,
  required Allocation allocation,
  required BusyTime busy,
  required CivilDate today,
}) {
  final limit = input.settings.dailyLimitMinutes;
  final over = <CivilDate, int>{};
  for (final entry in busy.countedMinutes.entries) {
    if (entry.key.isBefore(today)) continue;
    final excess = entry.value - limit;
    if (excess > 0) over[entry.key] = excess;
  }
  final full = allocation.limitBoundDates;
  for (final entry in allocation.leftoverMinutes.entries) {
    final w = work[entry.key]!;
    if (w.isOverdue) continue;
    final deadlineDate = w.task.deadline.date;
    if (deadlineDate.isAfter(horizon.end)) continue;
    for (var back = 0; back <= input.config.overloadLookaheadDays; back++) {
      final day = deadlineDate.addDays(-back);
      if (full.contains(day)) {
        over[day] = (over[day] ?? 0) + entry.value;
        break;
      }
    }
  }
  final days = over.keys.toList()..sort();
  return [for (final d in days) OverloadedDay(d, over[d]!)];
}
