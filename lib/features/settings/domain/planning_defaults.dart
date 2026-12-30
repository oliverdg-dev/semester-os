import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../../../core/config/app_limits.dart';
import '../../../core/domain/validation.dart';

/// The planning defaults of Settings (UX_FLOWS §1, ARCHITECTURE §5): the
/// estimate a new task of each type starts with, the day the week starts on,
/// and what counts as a significant difference between an estimate and what was
/// studied. Plain Dart; ranges come from [AppLimits].
final class PlanningDefaults {
  const PlanningDefaults({
    required this.estimates,
    required this.weekStartDay,
    required this.significantDiffPct,
    required this.significantDiffMinutes,
  });

  /// Factory values, the same as the `settings` column defaults.
  static const standard = PlanningDefaults(
    estimates: {
      TaskType.assignment: 120,
      TaskType.project: 360,
      TaskType.quiz: 90,
      TaskType.exam: 240,
      TaskType.reading: 60,
      TaskType.other: 60,
    },
    weekStartDay: DateTime.monday,
    significantDiffPct: 25,
    significantDiffMinutes: 30,
  );

  /// Default estimate in minutes for every [TaskType].
  final Map<TaskType, int> estimates;

  /// ISO weekday the week starts on: 1 = Monday ... 7 = Sunday.
  final int weekStartDay;

  /// A re-estimate counts as significant from this percentage (together with
  /// [significantDiffMinutes]) of the estimate.
  final int significantDiffPct;
  final int significantDiffMinutes;

  /// Stable field names a form maps to its inputs.
  static const weekStartDayField = 'weekStartDay';
  static const significantDiffPctField = 'significantDiffPct';
  static const significantDiffMinutesField = 'significantDiffMinutes';

  /// `defaultEstimateAssignment`, `defaultEstimateExam`...
  static String estimateField(TaskType type) =>
      'defaultEstimate${type.name[0].toUpperCase()}${type.name.substring(1)}';

  int estimateFor(TaskType type) => estimates[type]!;

  PlanningDefaults copyWith({
    Map<TaskType, int>? estimates,
    int? weekStartDay,
    int? significantDiffPct,
    int? significantDiffMinutes,
  }) => PlanningDefaults(
    estimates: estimates ?? this.estimates,
    weekStartDay: weekStartDay ?? this.weekStartDay,
    significantDiffPct: significantDiffPct ?? this.significantDiffPct,
    significantDiffMinutes:
        significantDiffMinutes ?? this.significantDiffMinutes,
  );

  /// Every value outside its range (empty list when it can be saved).
  List<FieldIssue> validate() => [
    for (final type in TaskType.values)
      if (!_inRange(
        estimates[type],
        AppLimits.defaultEstimateMinMinutes,
        AppLimits.defaultEstimateMaxMinutes,
      ))
        FieldIssue(
          estimateField(type),
          IssueKind.outOfRange,
          limit: AppLimits.defaultEstimateMaxMinutes,
        ),
    if (!_inRange(weekStartDay, DateTime.monday, DateTime.sunday))
      const FieldIssue(
        weekStartDayField,
        IssueKind.outOfRange,
        limit: DateTime.sunday,
      ),
    if (!_inRange(
      significantDiffPct,
      AppLimits.significantDiffPctMin,
      AppLimits.significantDiffPctMax,
    ))
      const FieldIssue(
        significantDiffPctField,
        IssueKind.outOfRange,
        limit: AppLimits.significantDiffPctMax,
      ),
    if (!_inRange(
      significantDiffMinutes,
      AppLimits.significantDiffMinutesMin,
      AppLimits.significantDiffMinutesMax,
    ))
      const FieldIssue(
        significantDiffMinutesField,
        IssueKind.outOfRange,
        limit: AppLimits.significantDiffMinutesMax,
      ),
  ];

  static bool _inRange(int? value, int min, int max) =>
      value != null && value >= min && value <= max;

  @override
  bool operator ==(Object other) =>
      other is PlanningDefaults &&
      other.weekStartDay == weekStartDay &&
      other.significantDiffPct == significantDiffPct &&
      other.significantDiffMinutes == significantDiffMinutes &&
      TaskType.values.every((t) => other.estimates[t] == estimates[t]);

  @override
  int get hashCode => Object.hash(
    weekStartDay,
    significantDiffPct,
    significantDiffMinutes,
    Object.hashAll([for (final t in TaskType.values) estimates[t]]),
  );

  @override
  String toString() =>
      'PlanningDefaults($estimates, week $weekStartDay, '
      '$significantDiffPct %, $significantDiffMinutes min)';
}
