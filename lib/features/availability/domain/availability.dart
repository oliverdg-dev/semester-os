import '../../../core/config/app_limits.dart';
import '../../../core/domain/validation.dart';
import '../../../core/time/civil_time.dart';

// Study times (weekly windows) and busy times (one-off exceptions), UX_FLOWS
// §5. Both are civil values: a weekday or date plus minutes of the day, so
// they keep their local meaning when the phone changes time zone
// (ARCHITECTURE §6). The scheduler package has its own `AvailabilityWindow` and
// `AvailabilityException`; these are the app's stored entities, named after
// what the student sees, so the two never clash.

/// A weekly study window: "Mondays 18:00-21:00".
final class StudyWindow {
  const StudyWindow({
    required this.id,
    required this.dayOfWeek,
    required this.startMinute,
    required this.endMinute,
    required this.isEnabled,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;

  /// ISO weekday: 1 = Monday ... 7 = Sunday.
  final int dayOfWeek;
  final int startMinute;

  /// Minutes since midnight, up to 1440 (the next midnight).
  final int endMinute;
  final bool isEnabled;
  final DateTime createdAt;
  final DateTime updatedAt;

  int get lengthMinutes => endMinute - startMinute;
}

/// What the student enters for a study window.
final class StudyWindowInput {
  const StudyWindowInput({
    required this.dayOfWeek,
    required this.startMinute,
    required this.endMinute,
    this.isEnabled = true,
  });

  static const dayOfWeekField = 'dayOfWeek';
  static const startMinuteField = 'startMinute';
  static const endMinuteField = 'endMinute';

  final int dayOfWeek;
  final int startMinute;
  final int endMinute;
  final bool isEnabled;

  List<FieldIssue> validate() => [
    if (dayOfWeek < DateTime.monday || dayOfWeek > DateTime.sunday)
      const FieldIssue(
        dayOfWeekField,
        IssueKind.outOfRange,
        limit: DateTime.sunday,
      ),
    ..._minuteIssues(startMinute, endMinute),
  ];
}

/// A one-off busy time on a date that removes study time ("dentist 14:00-15:30").
final class BusyTime {
  const BusyTime({
    required this.id,
    required this.date,
    required this.startMinute,
    required this.endMinute,
    required this.note,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final CivilDate date;
  final int startMinute;
  final int endMinute;
  final String? note;
  final DateTime createdAt;
  final DateTime updatedAt;
}

/// What the student enters for a busy time.
final class BusyTimeInput {
  const BusyTimeInput({
    required this.date,
    required this.startMinute,
    required this.endMinute,
    this.note,
  });

  static const startMinuteField = 'startMinute';
  static const endMinuteField = 'endMinute';
  static const noteField = 'note';

  final CivilDate date;
  final int startMinute;
  final int endMinute;
  final String? note;

  List<FieldIssue> validate() => [
    ..._minuteIssues(startMinute, endMinute),
    ?optionalTextIssue(noteField, note, AppLimits.exceptionNoteMax),
  ];

  String? get cleanNote => blankToNull(note);
}

/// A window needs `0 <= start <= 1439` and `start < end <= 1440` (the schema's
/// CHECK constraints).
List<FieldIssue> _minuteIssues(int startMinute, int endMinute) => [
  if (startMinute < 0 || startMinute > AppLimits.lastMinuteOfDay)
    const FieldIssue(
      StudyWindowInput.startMinuteField,
      IssueKind.outOfRange,
      limit: AppLimits.lastMinuteOfDay,
    ),
  if (endMinute > AppLimits.minutesPerDay || endMinute <= startMinute)
    const FieldIssue(
      StudyWindowInput.endMinuteField,
      IssueKind.outOfRange,
      limit: AppLimits.minutesPerDay,
    ),
];
