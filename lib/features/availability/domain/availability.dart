import '../../../core/config/app_limits.dart';
import '../../../core/domain/validation.dart';
import '../../../core/time/civil_time.dart';

// Study times (weekly windows) and busy times (one-off exceptions), UX_FLOWS
// §5. Both are civil values: a weekday or date plus minutes of the day, so
// they keep their local meaning when the phone changes time zone
// (ARCHITECTURE §6). The scheduler package has its own `AvailabilityWindow` and
// `AvailabilityException`; these are the app's stored entities, named after
// what the student sees, so the two never clash.

/// A start and an end, in minutes since midnight (the end up to 1440).
typedef MinuteRange = ({int startMinute, int endMinute});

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

/// Whether two days hold the same study times (start, end and on/off), in any
/// order.
bool sameDayTimes(Iterable<StudyWindow> a, Iterable<StudyWindow> b) {
  String key(StudyWindow w) => '${w.startMinute}-${w.endMinute}-${w.isEnabled}';
  final left = a.map(key).toList()..sort();
  final right = b.map(key).toList()..sort();
  return left.length == right.length &&
      [for (var i = 0; i < left.length; i++) left[i] == right[i]]
          .every((x) => x);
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

  List<FieldIssue> validate() {
    final minutes = _minuteIssues(startMinute, endMinute);
    return [
      if (dayOfWeek < DateTime.monday || dayOfWeek > DateTime.sunday)
        const FieldIssue(
          dayOfWeekField,
          IssueKind.outOfRange,
          limit: DateTime.sunday,
        ),
      ...minutes,
      if (minutes.isEmpty &&
          endMinute - startMinute < AppLimits.studyWindowMinMinutes)
        const FieldIssue(
          endMinuteField,
          IssueKind.tooShort,
          limit: AppLimits.studyWindowMinMinutes,
        ),
    ];
  }

  /// What the other windows of the day refuse: a full day, or an overlap.
  /// Touching ranges (18:00-19:00 then 19:00-20:00) do not overlap. [others]
  /// may hold every live window; [exceptId] is the window being edited.
  List<FieldIssue> conflictsWith(
    Iterable<StudyWindow> others, {
    String? exceptId,
  }) {
    final day = [
      for (final w in others)
        if (w.dayOfWeek == dayOfWeek && w.id != exceptId) w,
    ];
    return [
      if (day.length >= AppLimits.studyWindowsPerDayMax)
        const FieldIssue(
          dayOfWeekField,
          IssueKind.tooMany,
          limit: AppLimits.studyWindowsPerDayMax,
        ),
      if (day.any(
        (w) => startMinute < w.endMinute && w.startMinute < endMinute,
      ))
        const FieldIssue(endMinuteField, IssueKind.overlaps),
    ];
  }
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
