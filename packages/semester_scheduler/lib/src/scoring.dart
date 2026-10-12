import 'civil_time.dart';
import 'inputs.dart';
import 'scheduler_config.dart';
import 'slots.dart';
import 'value_equality.dart';
import 'zone_converter.dart';

/// A task with the numbers the pipeline derived for it: the effort left to
/// place and its deadline as an instant.
final class TaskWork with ValueEquality {
  const TaskWork({
    required this.task,
    required this.effortToSchedule,
    required this.deadlineUtcMs,
    required this.isOverdue,
  });

  final PlanTask task;
  final int effortToSchedule;
  final int deadlineUtcMs;

  /// The deadline instant is before now.
  final bool isOverdue;

  @override
  List<Object?> get props => [task, effortToSchedule, deadlineUtcMs, isOverdue];
}

/// The score of one task on one civil day, with its parts
/// (SCHEDULING_ALGORITHM §5).
final class TaskScore with ValueEquality {
  const TaskScore({
    required this.urgency,
    required this.priority,
    required this.importance,
    required this.pressure,
    required this.value,
  });

  /// `1 / (1 + daysLeft)`, in (0, 1].
  final double urgency;

  /// The configured value of the task's priority.
  final double priority;

  /// Grade weight / 100 when set, else the task type's default.
  final double importance;

  /// Effort over free time until the deadline, clamped to 0..1.
  final double pressure;

  /// The weighted sum.
  final double value;

  /// [value] on a 1e-9 grid. Comparisons use this so floating-point noise
  /// cannot decide an order that should fall through to the tie-breaks, and so
  /// the ordering stays transitive.
  int get rankKey => (value * 1e9).round();

  @override
  List<Object?> get props => [urgency, priority, importance, pressure, value];
}

/// A task importance in 0..1: `gradeWeightPct / 100` when set (0 % really is
/// 0, not "unset"), otherwise the type default.
double importanceOf(PlanTask task, SchedulerConfig config) {
  final pct = task.gradeWeightPct;
  return pct != null ? pct / 100 : config.typeImportanceValue(task.type);
}

/// Scores [task] for a day with [daysLeft] civil days to the deadline (never
/// negative), [effortToSchedule] minutes left to place and [freeMinutes] of
/// free time between that day and the deadline.
TaskScore scoreTask({
  required SchedulerConfig config,
  required PlanTask task,
  required int daysLeft,
  required int effortToSchedule,
  required int freeMinutes,
}) {
  final urgency = 1 / (1 + (daysLeft < 0 ? 0 : daysLeft));
  final priority = config.priorityValue(task.priority);
  final importance = importanceOf(task, config);
  final denominator = freeMinutes < 1 ? 1 : freeMinutes;
  final pressure = (effortToSchedule / denominator).clamp(0.0, 1.0);
  final w = config.weights;
  return TaskScore(
    urgency: urgency,
    priority: priority,
    importance: importance,
    pressure: pressure,
    value:
        w.urgency * urgency +
        w.priority * priority +
        w.importance * importance +
        w.pressure * pressure,
  );
}

/// A task with its score for one day.
final class RankedTask with ValueEquality {
  const RankedTask(this.work, this.score);

  final TaskWork work;
  final TaskScore score;

  @override
  List<Object?> get props => [work, score];
}

/// Total order of SCHEDULING_ALGORITHM §5: overdue first, then higher score,
/// then earlier deadline, earlier `createdAt`, and finally the key
/// (lexicographic), so equal tasks always come out in the same order.
int compareRanked(RankedTask a, RankedTask b) {
  if (a.work.isOverdue != b.work.isOverdue) return a.work.isOverdue ? -1 : 1;
  final byScore = b.score.rankKey.compareTo(a.score.rankKey);
  if (byScore != 0) return byScore;
  final byDeadline = a.work.deadlineUtcMs.compareTo(b.work.deadlineUtcMs);
  if (byDeadline != 0) return byDeadline;
  final byCreated = a.work.task.createdAtUtcMs.compareTo(
    b.work.task.createdAtUtcMs,
  );
  if (byCreated != 0) return byCreated;
  return a.work.task.key.compareTo(b.work.task.key);
}

/// Scores every task in [work] for civil day [day] and returns them in
/// priority order. Free minutes are counted from the start of [day] (or the
/// first slot, whichever is later) to the task's deadline.
List<RankedTask> rankTasks({
  required Iterable<TaskWork> work,
  required CivilDate day,
  required List<FreeSlot> slots,
  required SchedulerConfig config,
  required ZoneConverter zone,
}) {
  final dayStart = instantOfMinute(zone, day, 0);
  final ranked = <RankedTask>[];
  for (final w in work) {
    final daysLeft = w.task.deadline.date.daysSince(day);
    final free = freeMinutesBetween(slots, dayStart, w.deadlineUtcMs);
    ranked.add(
      RankedTask(
        w,
        scoreTask(
          config: config,
          task: w.task,
          daysLeft: daysLeft,
          effortToSchedule: w.effortToSchedule,
          freeMinutes: free,
        ),
      ),
    );
  }
  ranked.sort(compareRanked);
  return ranked;
}
