/// How far along a task is (UX_FLOWS §4): study minutes tracked against the
/// estimate, and milestones counted on their own. The two never mix. Pure Dart.
final class TaskProgress {
  const TaskProgress({
    required this.trackedMinutes,
    required this.estimatedMinutes,
    this.milestonesDone = 0,
    this.milestonesTotal = 0,
  });

  /// Minutes on completed and skipped sessions.
  final int trackedMinutes;
  final int estimatedMinutes;
  final int milestonesDone;
  final int milestonesTotal;

  /// Tracked / estimate for a progress bar: 0 to 1, never more. A zero (or
  /// invalid) estimate and a negative tracked total both show as 0.
  double get fraction {
    if (estimatedMinutes <= 0 || trackedMinutes <= 0) return 0;
    final ratio = trackedMinutes / estimatedMinutes;
    return ratio > 1 ? 1 : ratio;
  }

  /// Whole percent of the estimate tracked; above 100 when the student studied
  /// more than estimated. 0 when there is no estimate.
  int get percent => estimatedMinutes <= 0 || trackedMinutes <= 0
      ? 0
      : (trackedMinutes * 100 / estimatedMinutes).round();

  /// More time tracked than estimated.
  bool get isOverEstimate =>
      estimatedMinutes > 0 && trackedMinutes > estimatedMinutes;

  bool get hasTrackedTime => trackedMinutes > 0;
  bool get hasMilestones => milestonesTotal > 0;

  /// Every milestone is checked (false when there are none).
  bool get milestonesComplete =>
      milestonesTotal > 0 && milestonesDone >= milestonesTotal;
}
