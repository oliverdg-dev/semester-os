import 'civil_time.dart';
import 'value_equality.dart';

/// Why a session was placed where it was ("Why here?"). Structured codes with
/// parameters only: the app renders every user-facing word
/// (SCHEDULING_ALGORITHM §5, "Reason codes").
sealed class SessionReason with ValueEquality {
  const SessionReason();
}

/// The task had the highest score among the candidates.
final class HighestScoreReason extends SessionReason {
  const HighestScoreReason();
  @override
  List<Object?> get props => const [];
}

/// The task is past its deadline and is scheduled first.
final class OverdueReason extends SessionReason {
  const OverdueReason();
  @override
  List<Object?> get props => const [];
}

/// The deadline is [daysLeft] civil days away.
final class DeadlineSoonReason extends SessionReason {
  const DeadlineSoonReason(this.daysLeft);
  final int daysLeft;
  @override
  List<Object?> get props => [daysLeft];
}

final class HighPriorityReason extends SessionReason {
  const HighPriorityReason();
  @override
  List<Object?> get props => const [];
}

/// The task is important; [importance] is 0..1 (grade weight or type default).
final class HighImportanceReason extends SessionReason {
  const HighImportanceReason(this.importance);
  final double importance;
  @override
  List<Object?> get props => [importance];
}

/// An exam session inside its revision window, [daysBefore] days before it.
final class ExamRevisionWindowReason extends SessionReason {
  const ExamRevisionWindowReason(this.daysBefore);
  final int daysBefore;
  @override
  List<Object?> get props => [daysBefore];
}

/// The revision window was extended earlier to fit the effort.
final class RevisionWindowExtendedReason extends SessionReason {
  const RevisionWindowExtendedReason();
  @override
  List<Object?> get props => const [];
}

final class FitsBeforeDeadlineReason extends SessionReason {
  const FitsBeforeDeadlineReason();
  @override
  List<Object?> get props => const [];
}

/// Part [part] of [total] of a task split into several sessions.
final class SplitLargeTaskReason extends SessionReason {
  const SplitLargeTaskReason(this.part, this.total);
  final int part;
  final int total;
  @override
  List<Object?> get props => [part, total];
}

/// A session the engine proposes. It has no id: the app assigns one when the
/// proposal is accepted (ARCHITECTURE §9).
final class ProposedSession with ValueEquality {
  ProposedSession({
    required this.taskKey,
    required this.startUtcMs,
    required this.endUtcMs,
    required Iterable<SessionReason> reasons,
  }) : reasons = List.unmodifiable(reasons);

  final String taskKey;
  final int startUtcMs;
  final int endUtcMs;

  /// Ordered; the "Why here?" line renders the first two.
  final List<SessionReason> reasons;

  @override
  List<Object?> get props => [taskKey, startUtcMs, endUtcMs, reasons];
}

/// Why effort could not be placed (SCHEDULING_ALGORITHM §6).
enum UnscheduledReason {
  /// The deadline is after the planning window but the whole term has room.
  beyondPlanningWindow,

  /// Not enough free time before the deadline.
  notEnoughTime,

  /// The student has no availability at all.
  noAvailability,
}

/// Effort of a task that no proposed or existing session covers.
final class UnscheduledItem with ValueEquality {
  const UnscheduledItem({
    required this.taskKey,
    required this.minutes,
    required this.reason,
    this.plannedLaterFrom,
  });

  final String taskKey;
  final int minutes;
  final UnscheduledReason reason;

  /// For [UnscheduledReason.beyondPlanningWindow]: the first date a later plan
  /// covers (the day after the horizon).
  final CivilDate? plannedLaterFrom;

  @override
  List<Object?> get props => [taskKey, minutes, reason, plannedLaterFrom];
}

/// What is wrong with an existing pinned session (E10).
enum PinnedConflictKind {
  outsideAvailability,
  overlapsBusyTime,
  overDailyLimit,
  afterDeadline,
  taskAlreadyComplete,
}

/// A problem the app shows next to the proposal. Structured, no text.
sealed class PlanWarning with ValueEquality {
  const PlanWarning();
}

/// The task's deadline instant is before now.
final class TaskOverdue extends PlanWarning {
  const TaskOverdue(this.taskKey);
  final String taskKey;
  @override
  List<Object?> get props => [taskKey];
}

final class DeadlineAtRisk extends PlanWarning {
  const DeadlineAtRisk(this.taskKey, this.minutesShort);
  final String taskKey;
  final int minutesShort;
  @override
  List<Object?> get props => [taskKey, minutesShort];
}

final class OverloadedDay extends PlanWarning {
  const OverloadedDay(this.date, this.minutesOver);
  final CivilDate date;
  final int minutesOver;
  @override
  List<Object?> get props => [date, minutesOver];
}

/// An existing pinned session ([sessionKey]) that now breaks a rule. It stays.
final class PinnedConflict extends PlanWarning {
  const PinnedConflict(this.sessionKey, this.kind);
  final String sessionKey;
  final PinnedConflictKind kind;
  @override
  List<Object?> get props => [sessionKey, kind];
}

/// An existing session now ends after its task's deadline.
final class SessionAfterDeadline extends PlanWarning {
  const SessionAfterDeadline(this.sessionKey);
  final String sessionKey;
  @override
  List<Object?> get props => [sessionKey];
}

/// An existing session belongs to a task that is already complete.
final class TaskAlreadyComplete extends PlanWarning {
  const TaskAlreadyComplete(this.sessionKey);
  final String sessionKey;
  @override
  List<Object?> get props => [sessionKey];
}

/// The whole term does not have enough free time for all required effort.
final class TermOverload extends PlanWarning {
  const TermOverload(this.minutesShort);
  final int minutesShort;
  @override
  List<Object?> get props => [minutesShort];
}

/// Available minutes versus required minutes (SCHEDULING_ALGORITHM §6).
final class CapacitySummary with ValueEquality {
  const CapacitySummary({
    required this.availableMinutes,
    required this.requiredMinutes,
  });

  final int availableMinutes;

  /// Sum of effort-to-schedule over all tasks.
  final int requiredMinutes;

  /// Minutes missing, never negative.
  int get shortfallMinutes => requiredMinutes > availableMinutes
      ? requiredMinutes - availableMinutes
      : 0;

  @override
  List<Object?> get props => [availableMinutes, requiredMinutes];
}

/// What `plan()` returns: proposed sessions (no ids), everything that did not
/// fit, warnings, and capacity. Equal inputs give equal results, in order.
final class ScheduleResult with ValueEquality {
  ScheduleResult({
    required this.horizonStart,
    required this.horizonEnd,
    required this.earliestStartUtcMs,
    required Iterable<ProposedSession> sessions,
    required Iterable<UnscheduledItem> unscheduled,
    required Iterable<PlanWarning> warnings,
    required this.capacity,
  }) : sessions = List.unmodifiable(sessions),
       unscheduled = List.unmodifiable(unscheduled),
       warnings = List.unmodifiable(warnings);

  /// The horizon actually planned (inclusive civil dates).
  final CivilDate horizonStart;
  final CivilDate horizonEnd;

  /// Now rounded up; no proposed session starts before it.
  final int earliestStartUtcMs;

  final List<ProposedSession> sessions;
  final List<UnscheduledItem> unscheduled;
  final List<PlanWarning> warnings;
  final CapacitySummary capacity;

  @override
  List<Object?> get props => [
    horizonStart,
    horizonEnd,
    earliestStartUtcMs,
    sessions,
    unscheduled,
    warnings,
    capacity,
  ];
}
