import '../domain/validation.dart';

/// Coded failures shown to the user. Every subclass must have a row in
/// docs/ERRORS.md; test/core/errors_catalogue_test.dart enforces it.
sealed class Failure implements Exception {
  const Failure();

  /// Stable code `SEM-<AREA>-<NNN>`; never reused.
  String get code;

  /// Plain-language message for the user (no technical detail).
  String get userMessage;

  @override
  String toString() => '$runtimeType($code)';
}

/// Unexpected exception caught by a global handler.
final class UnexpectedFailure extends Failure {
  const UnexpectedFailure();
  @override
  String get code => 'SEM-APP-001';
  @override
  String get userMessage => 'Something went wrong on this screen.';
}

/// `PRAGMA quick_check` failed or the file is not a SQLite database.
final class DatabaseCorruptFailure extends Failure {
  const DatabaseCorruptFailure();
  @override
  String get code => 'SEM-DB-001';
  @override
  String get userMessage => "SemesterOS couldn't open your data safely.";
}

/// The database was written by a newer app version.
final class DatabaseTooNewFailure extends Failure {
  const DatabaseTooNewFailure({required this.found, required this.supported});
  final int found;
  final int supported;
  @override
  String get code => 'SEM-DB-002';
  @override
  String get userMessage =>
      'This data was made by a newer version of SemesterOS.';
}

/// A write failed and was rolled back.
final class DatabaseWriteFailure extends Failure {
  const DatabaseWriteFailure();
  @override
  String get code => 'SEM-DB-003';
  @override
  String get userMessage => "Couldn't save. Nothing was changed.";
}

/// Corruption detected after the database was opened.
final class DatabaseRuntimeCorruptFailure extends Failure {
  const DatabaseRuntimeCorruptFailure();
  @override
  String get code => 'SEM-DB-004';
  @override
  String get userMessage => "SemesterOS couldn't read your data safely.";
}

/// "Restore from a backup" or "Start fresh" could not finish. No file was
/// deleted.
final class DatabaseRecoveryFailure extends Failure {
  const DatabaseRecoveryFailure();
  @override
  String get code => 'SEM-DB-005';
  @override
  String get userMessage =>
      "Couldn't finish. Your files are still on this phone.";
}

/// A repository refused a value (empty or too long text, a number out of
/// range). Forms validate first and show these inline; this is the last line
/// of defence, so nothing invalid reaches SQLite.
final class InvalidInputFailure extends Failure {
  const InvalidInputFailure(this.issues);

  /// Every refused field, so a form can mark all of them at once.
  final List<FieldIssue> issues;
  @override
  String get code => 'SEM-DATA-001';
  @override
  String get userMessage => "Some of what you entered isn't valid.";
}

/// The subject, task or other row being edited or deleted no longer exists
/// (it was deleted meanwhile).
final class NotFoundFailure extends Failure {
  const NotFoundFailure();
  @override
  String get code => 'SEM-DATA-002';
  @override
  String get userMessage => 'That item no longer exists.';
}

/// Deleting a task (or a subject together with its tasks) was refused because
/// a task has a session in progress.
final class TaskHasLiveSessionFailure extends Failure {
  const TaskHasLiveSessionFailure();
  @override
  String get code => 'SEM-SESSION-002';
  @override
  String get userMessage => 'Finish or skip the current session first.';
}

/// Accept was refused because something the proposal was built from changed
/// since it was generated (DataVersion differs). Nothing was written.
final class PlanChangedFailure extends Failure {
  const PlanChangedFailure();
  @override
  String get code => 'SEM-PLAN-001';
  @override
  String get userMessage => 'Your plan changed. Regenerate?';
}

/// Accept was refused because time passed the start of a proposed session or
/// of a planned session the proposal would replace. Nothing was written.
final class PlanTimePassedFailure extends Failure {
  const PlanTimePassedFailure();
  @override
  String get code => 'SEM-PLAN-002';
  @override
  String get userMessage => 'Your plan changed. Regenerate?';
}

/// The scheduler (or building its input) threw: a bug, not a user mistake.
final class PlanGenerationFailure extends Failure {
  const PlanGenerationFailure();
  @override
  String get code => 'SEM-PLAN-003';
  @override
  String get userMessage => "Couldn't build a plan. Nothing was changed.";
}
