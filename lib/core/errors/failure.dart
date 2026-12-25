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
      "Couldn't finish. Your files are still on this device.";
}

/// The data could not be brought to this version: no backup could be made
/// first, or the upgrade failed and rolled back. The old file is untouched.
final class DatabaseUpgradeFailure extends Failure {
  const DatabaseUpgradeFailure({this.diskFull = false});

  /// The device ran out of storage: the one cause the student can act on.
  final bool diskFull;
  @override
  String get code => 'SEM-DB-006';
  @override
  String get userMessage =>
      "Couldn't update your data. It is safe and unchanged.";
}

/// A repository refused a value (empty or too long text, a number out of
/// range). Forms validate first and show these inline; this is the last line
/// of defence, so nothing invalid reaches SQLite.
final class InvalidInputFailure extends Failure {
  const InvalidInputFailure(this.issues, {this.message});

  /// Every refused field, so a form can mark all of them at once.
  final List<FieldIssue> issues;

  /// Words for a refusal that has no form to mark (an Undo), instead of the
  /// general sentence.
  final String? message;
  @override
  String get code => 'SEM-DATA-001';
  @override
  String get userMessage => message ?? "Some of what you entered isn't valid.";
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

/// Starting a session was refused because another session is active or paused
/// (the `one_live_session` index allows one). The session service answers a
/// start with a structured "switch needed" result first; this is what the
/// repository throws when a start still gets through.
final class LiveSessionExistsFailure extends Failure {
  const LiveSessionExistsFailure({this.liveSessionId});

  /// The session that is already live, when known.
  final String? liveSessionId;
  @override
  String get code => 'SEM-SESSION-001';
  @override
  String get userMessage =>
      "You're already studying another task. Pause it or finish it first.";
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

/// Edit time was refused because the new time overlaps another session.
final class SessionOverlapFailure extends Failure {
  const SessionOverlapFailure({this.otherSessionId});

  /// The first session it overlaps.
  final String? otherSessionId;
  @override
  String get code => 'SEM-SESSION-003';
  @override
  String get userMessage => 'That overlaps another session.';
}

/// Edit time was refused because the new time is outside the study times or
/// inside a busy time.
final class SessionOutsideStudyTimesFailure extends Failure {
  const SessionOutsideStudyTimesFailure();
  @override
  String get code => 'SEM-SESSION-004';
  @override
  String get userMessage => "That's outside your study times.";
}

/// A session was asked to do something its state does not allow (complete a
/// finished session, resume a running one). Screens only offer legal actions,
/// so this means a stale screen; it reloads.
final class SessionTransitionFailure extends Failure {
  const SessionTransitionFailure();
  @override
  String get code => 'SEM-SESSION-005';
  @override
  String get userMessage => "That session can't do that right now.";
}

/// The platform refused to schedule or cancel reminders.
final class ReminderScheduleFailure extends Failure {
  const ReminderScheduleFailure();
  @override
  String get code => 'SEM-NOTIF-002';
  @override
  String get userMessage => "Some reminders couldn't be scheduled.";
}

/// The file is over 10 MB.
final class BackupTooLargeFailure extends Failure {
  const BackupTooLargeFailure();
  @override
  String get code => 'SEM-BACKUP-001';
  @override
  String get userMessage => 'This file is too large to be a SemesterOS backup.';
}

/// Not JSON, or no usable `schemaVersion`.
final class BackupNotBackupFailure extends Failure {
  const BackupNotBackupFailure();
  @override
  String get code => 'SEM-BACKUP-002';
  @override
  String get userMessage => "This file isn't a SemesterOS backup.";
}

/// Broken JSON, or a part of the file is not what it should be.
final class BackupDamagedFailure extends Failure {
  const BackupDamagedFailure();
  @override
  String get code => 'SEM-BACKUP-003';
  @override
  String get userMessage => 'This backup file is damaged.';
}

/// A task names a subject that is not in the file.
final class BackupSubjectLinkFailure extends Failure {
  const BackupSubjectLinkFailure();
  @override
  String get code => 'SEM-BACKUP-005';
  @override
  String get userMessage =>
      'This backup has a task linked to a missing subject.';
}

/// A session names a task that is not in the file.
final class BackupSessionLinkFailure extends Failure {
  const BackupSessionLinkFailure();
  @override
  String get code => 'SEM-BACKUP-006';
  @override
  String get userMessage =>
      'This backup has a session linked to a missing task.';
}

/// A milestone names a task that is not in the file.
final class BackupMilestoneLinkFailure extends Failure {
  const BackupMilestoneLinkFailure();
  @override
  String get code => 'SEM-BACKUP-007';
  @override
  String get userMessage =>
      'This backup has a milestone linked to a missing task.';
}

/// Two rows of one table share an id.
final class BackupDuplicateFailure extends Failure {
  const BackupDuplicateFailure();
  @override
  String get code => 'SEM-BACKUP-008';
  @override
  String get userMessage => 'This backup contains duplicate records.';
}

/// A study or busy time does not end after it starts, or study times of a day
/// overlap or are more than six.
final class BackupStudyTimeFailure extends Failure {
  const BackupStudyTimeFailure();
  @override
  String get code => 'SEM-BACKUP-009';
  @override
  String get userMessage => 'This backup has an invalid study time.';
}

/// Two or more sessions are active or paused.
final class BackupLiveSessionsFailure extends Failure {
  const BackupLiveSessionsFailure();
  @override
  String get code => 'SEM-BACKUP-011';
  @override
  String get userMessage =>
      'This backup has more than one session in progress.';
}

/// A text is longer than the app allows.
final class BackupTooLongFailure extends Failure {
  const BackupTooLongFailure();
  @override
  String get code => 'SEM-BACKUP-012';
  @override
  String get userMessage => "This backup has a field that's too long.";
}

/// A wrong type, a null or missing value, an unknown choice, an impossible
/// date or a number out of range.
final class BackupValueFailure extends Failure {
  const BackupValueFailure();
  @override
  String get code => 'SEM-BACKUP-013';
  @override
  String get userMessage => 'This backup has an unknown value.';
}

/// The write of an import failed and was rolled back.
final class BackupRestoreFailure extends Failure {
  const BackupRestoreFailure();
  @override
  String get code => 'SEM-BACKUP-014';
  @override
  String get userMessage => "Couldn't restore. Your current data is unchanged.";
}

/// The open dialog failed, or the picked file could not be copied or read.
final class BackupOpenFailure extends Failure {
  const BackupOpenFailure();
  @override
  String get code => 'SEM-BACKUP-015';
  @override
  String get userMessage => "Couldn't open that file.";
}

/// The app's own export did not pass validation (a bug).
final class BackupExportFailure extends Failure {
  const BackupExportFailure();
  @override
  String get code => 'SEM-BACKUP-020';
  @override
  String get userMessage => "Backup couldn't be created.";
}

/// The save dialog or the file write failed.
final class BackupSaveFailure extends Failure {
  const BackupSaveFailure();
  @override
  String get code => 'SEM-BACKUP-021';
  @override
  String get userMessage => "Couldn't save the file.";
}

/// The file was written in a newer backup format.
final class BackupNewerFailure extends Failure {
  const BackupNewerFailure(this.format);

  /// The file's `schemaVersion`, a number and nothing else from the file.
  final int format;
  @override
  String get code => 'SEM-BACKUP-004';
  @override
  String get userMessage =>
      'This backup is from a newer SemesterOS (format $format). '
      'Update the app, then try again.';
}
