import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../../../core/config/app_limits.dart';
import '../../settings/domain/planning_defaults.dart';
import '../../tasks/domain/task.dart';

// Estimate calibration (E2, UX_FLOWS §9). Pure Dart.

/// Qualifying tasks a type needs before anything is suggested, and the new
/// ones a dismissed suggestion needs before it comes back.
const int calibrationMinTasks = 3;

/// The stored row of one type (`estimate_calibration`).
final class CalibrationState {
  const CalibrationState({this.lastAppliedAtMs, this.dismissedAtCount});

  final int? lastAppliedAtMs;
  final int? dismissedAtCount;
}

/// "Use [suggestedMinutes] for new [type] tasks?"
final class CalibrationSuggestion {
  const CalibrationSuggestion({
    required this.type,
    required this.currentMinutes,
    required this.suggestedMinutes,
    required this.qualifyingCount,
    required this.tookLonger,
  });

  final TaskType type;

  /// The Settings default now.
  final int currentMinutes;
  final int suggestedMinutes;
  final int qualifyingCount;

  /// The tracked total is above the estimates; else below.
  final bool tookLonger;
}

/// The suggestion for [type], or null when there is none to make.
///
/// Qualifying tasks: completed, strictly after the type's last apply, with at
/// least one tracked minute. Ratio = their tracked minutes / their estimates;
/// suggestion = current default x ratio, to the nearest 5 (halves up), within
/// the Settings range. Null below [calibrationMinTasks], while a dismissal
/// holds, and when rounding leaves the default as it is or moves it the other
/// way.
CalibrationSuggestion? calibrationSuggestion(
  TaskType type,
  Iterable<TaskListItem> items, {
  required PlanningDefaults defaults,
  CalibrationState state = const CalibrationState(),
}) {
  final applied = state.lastAppliedAtMs;
  var count = 0, tracked = 0, estimated = 0;
  for (final i in items) {
    final completedAt = i.task.completedAt;
    if (i.task.type != type ||
        !i.task.isCompleted ||
        completedAt == null ||
        i.trackedMinutes < 1 ||
        (applied != null && completedAt.millisecondsSinceEpoch <= applied)) {
      continue;
    }
    count++;
    tracked += i.trackedMinutes;
    estimated += i.task.estimatedMinutes;
  }
  final dismissed = state.dismissedAtCount;
  // As estimated: nothing to learn, only rounding would change the default.
  if (count < calibrationMinTasks ||
      tracked == estimated ||
      (dismissed != null && count < dismissed + calibrationMinTasks)) {
    return null;
  }
  final current = defaults.estimateFor(type);
  // Whole numbers: floor(current * tracked / estimated / 5 + 1/2) * 5.
  final rounded =
      (2 * current * tracked + 5 * estimated) ~/ (10 * estimated) * 5;
  final suggested = rounded.clamp(
    AppLimits.defaultEstimateMinMinutes,
    AppLimits.defaultEstimateMaxMinutes,
  );
  // Rounding must not turn "took longer" into a shorter default, or back.
  if (suggested == current || (suggested > current) != (tracked > estimated)) {
    return null;
  }
  return CalibrationSuggestion(
    type: type,
    currentMinutes: current,
    suggestedMinutes: suggested,
    qualifyingCount: count,
    tookLonger: tracked > estimated,
  );
}

/// Every suggestion to show, in the order of [TaskType].
List<CalibrationSuggestion> calibrationSuggestions(
  List<TaskListItem> items, {
  required PlanningDefaults defaults,
  required Map<TaskType, CalibrationState> states,
}) => [
  for (final type in TaskType.values)
    ?calibrationSuggestion(
      type,
      items,
      defaults: defaults,
      state: states[type] ?? const CalibrationState(),
    ),
];
