import 'package:semester_scheduler/semester_scheduler.dart'
    as sched
    show SchedulerSettings;

import '../../../core/config/app_limits.dart';
import '../../../core/domain/validation.dart';

/// The four user settings that feed the scheduling engine (SCHEDULING_ALGORITHM
/// §7, "User settings that feed the engine"): they are columns of the single
/// `settings` row, and changing one bumps DataVersion. Ranges come from
/// [AppLimits].
final class SchedulingSettings {
  const SchedulingSettings({
    required this.preferredSessionMinutes,
    required this.breakMinutes,
    required this.dailyLimitMinutes,
    required this.examRevisionDays,
  });

  /// Factory values, the same as the `settings` column defaults
  /// (ARCHITECTURE §5).
  static const standard = SchedulingSettings(
    preferredSessionMinutes: 50,
    breakMinutes: 10,
    dailyLimitMinutes: 240,
    examRevisionDays: 7,
  );

  static const preferredSessionField = 'preferredSessionMinutes';
  static const breakField = 'breakMinutes';
  static const dailyLimitField = 'dailyLimitMinutes';
  static const examRevisionDaysField = 'examRevisionDays';

  final int preferredSessionMinutes;
  final int breakMinutes;
  final int dailyLimitMinutes;
  final int examRevisionDays;

  SchedulingSettings copyWith({
    int? preferredSessionMinutes,
    int? breakMinutes,
    int? dailyLimitMinutes,
    int? examRevisionDays,
  }) => SchedulingSettings(
    preferredSessionMinutes:
        preferredSessionMinutes ?? this.preferredSessionMinutes,
    breakMinutes: breakMinutes ?? this.breakMinutes,
    dailyLimitMinutes: dailyLimitMinutes ?? this.dailyLimitMinutes,
    examRevisionDays: examRevisionDays ?? this.examRevisionDays,
  );

  /// Every value outside its range (empty list when it can be saved).
  List<FieldIssue> validate() => [
    if (!_in(
      preferredSessionMinutes,
      AppLimits.sessionMinMinutes,
      AppLimits.sessionMaxMinutes,
    ))
      const FieldIssue(
        preferredSessionField,
        IssueKind.outOfRange,
        limit: AppLimits.sessionMaxMinutes,
      ),
    if (!_in(breakMinutes, 0, AppLimits.breakMaxMinutes))
      const FieldIssue(
        breakField,
        IssueKind.outOfRange,
        limit: AppLimits.breakMaxMinutes,
      ),
    if (!_in(
      dailyLimitMinutes,
      AppLimits.dailyLimitMinMinutes,
      AppLimits.dailyLimitMaxMinutes,
    ))
      const FieldIssue(
        dailyLimitField,
        IssueKind.outOfRange,
        limit: AppLimits.dailyLimitMaxMinutes,
      ),
    if (!_in(examRevisionDays, 0, AppLimits.examRevisionMaxDays))
      const FieldIssue(
        examRevisionDaysField,
        IssueKind.outOfRange,
        limit: AppLimits.examRevisionMaxDays,
      ),
  ];

  static bool _in(int value, int min, int max) => value >= min && value <= max;

  /// What the engine reads.
  sched.SchedulerSettings toEngine() => sched.SchedulerSettings(
    preferredSessionMinutes: preferredSessionMinutes,
    breakMinutes: breakMinutes,
    dailyLimitMinutes: dailyLimitMinutes,
    examRevisionDays: examRevisionDays,
  );

  @override
  bool operator ==(Object other) =>
      other is SchedulingSettings &&
      other.preferredSessionMinutes == preferredSessionMinutes &&
      other.breakMinutes == breakMinutes &&
      other.dailyLimitMinutes == dailyLimitMinutes &&
      other.examRevisionDays == examRevisionDays;

  @override
  int get hashCode => Object.hash(
    preferredSessionMinutes,
    breakMinutes,
    dailyLimitMinutes,
    examRevisionDays,
  );

  @override
  String toString() =>
      'SchedulingSettings(session $preferredSessionMinutes, '
      'break $breakMinutes, daily $dailyLimitMinutes, '
      'exam days $examRevisionDays)';
}
