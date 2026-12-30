import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../../../core/time/civil_time.dart';

/// What quick add had entered when the student chose "More options", so the
/// full form opens with it (nothing typed is lost).
final class TaskDraft {
  const TaskDraft({
    required this.title,
    required this.type,
    this.date,
    this.minuteOfDay,
  });

  final String title;
  final TaskType type;

  /// The chosen deadline date, or null when none was chosen yet.
  final CivilDate? date;

  /// The chosen time of day, or null for a date-only deadline (end of day).
  final int? minuteOfDay;
}
