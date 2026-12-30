import '../../../core/config/app_limits.dart';
import '../../../core/domain/validation.dart';
import '../../../core/time/civil_time.dart';

/// A course the student groups tasks under. Plain Dart.
final class Subject {
  const Subject({
    required this.id,
    required this.name,
    required this.courseCode,
    required this.colorIndex,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String? courseCode;

  /// Index into the 10-color subject palette (DESIGN_SYSTEM §2).
  final int colorIndex;
  final DateTime createdAt;
  final DateTime updatedAt;
}

/// What the student enters for a subject. Validated before it reaches the
/// database; [validate] is also what the form shows inline.
final class SubjectInput {
  const SubjectInput({
    required this.name,
    this.courseCode,
    required this.colorIndex,
  });

  static const nameField = 'name';
  static const courseCodeField = 'courseCode';
  static const colorField = 'colorIndex';

  final String name;
  final String? courseCode;
  final int colorIndex;

  /// Every problem with this input (empty list when it can be saved).
  List<FieldIssue> validate() => [
    ?requiredTextIssue(nameField, name, AppLimits.subjectNameMax),
    ?optionalTextIssue(courseCodeField, courseCode, AppLimits.courseCodeMax),
    if (colorIndex < 0 || colorIndex >= AppLimits.subjectColors)
      const FieldIssue(
        colorField,
        IssueKind.outOfRange,
        limit: AppLimits.subjectColors - 1,
      ),
  ];

  String get cleanName => name.trim();
  String? get cleanCourseCode => blankToNull(courseCode);
}

/// A subject with the numbers its list row shows.
final class SubjectSummary {
  const SubjectSummary({
    required this.subject,
    required this.taskCount,
    required this.openTaskCount,
    required this.nextDeadline,
  });

  final Subject subject;

  /// Live tasks of the subject, completed ones included.
  final int taskCount;

  /// Live tasks that are not completed.
  final int openTaskCount;

  /// Earliest deadline among the open tasks (overdue ones count, so a subject
  /// with a task past due shows it); null when nothing is open.
  final CivilDateTime? nextDeadline;
}

/// What happens to a subject's tasks when the subject is deleted
/// (UX_FLOWS §4).
enum SubjectTasksFate {
  /// "Keep its tasks without a subject" (the default).
  keep,

  /// "Delete its tasks too".
  deleteToo,
}

/// The lowest palette index no subject uses yet, so a new subject gets a
/// color of its own; once all are taken, the least used one (lowest index on
/// a tie).
int nextColorIndex(Iterable<int> used) {
  final uses = List.filled(AppLimits.subjectColors, 0);
  for (final index in used) {
    if (index >= 0 && index < AppLimits.subjectColors) uses[index]++;
  }
  var best = 0;
  for (var i = 1; i < uses.length; i++) {
    if (uses[i] < uses[best]) best = i;
  }
  return best;
}
