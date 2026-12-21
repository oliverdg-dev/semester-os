import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_limits.dart';
import '../../../core/domain/undo_token.dart';
import '../../../core/domain/validation.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/widgets/undo_snackbar.dart';
import '../domain/availability.dart';

/// Copy of the study-times editor and its two forms (UX_FLOWS §5).
abstract final class StudyTimesCopy {
  static const title = 'Study times';
  static const settingsSubtitle = 'When you can study each week';
  static const weeklyHeader = 'Every week';
  static const weeklyFooter =
      'SemesterOS plans sessions inside these times. Changing them asks '
      'you to update your plan.';

  static const dayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  /// "Monday" for an ISO weekday (1 to 7).
  static String dayName(int isoDay) => dayNames[isoDay - 1];

  static const add = 'Add';
  static String addLabel(int day) => 'Add study time, ${dayName(day)}';

  /// "Monday, 18:00 to 21:00, edit": what a screen reader says for a chip.
  static String chipLabel(StudyWindow w) =>
      '${dayName(w.dayOfWeek)}, ${formatMinuteOfDay(w.startMinute)} to '
      '${formatMinuteOfDay(w.endMinute)}, edit';

  // Copy to weekdays.
  static const copy = 'Copy to weekdays';
  static const copyFooter = "Copies one day's times onto Monday to Friday.";
  static const copyFrom = 'Copy which day?';
  static const replace = 'Replace';
  static const replaceTitle = 'Replace study times?';
  static String replaceMessage(List<int> days, int from) =>
      '${_list(days)} already ${days.length == 1 ? 'has' : 'have'} '
      'different study times. Copying ${dayName(from)} replaces them. '
      'You can undo this.';
  static const nothingToCopy =
      'Add study times to a day first, then copy them.';
  static String alreadyMatch(int day) =>
      'Weekdays already match ${dayName(day)}.';
  static String copied(int day) => 'Copied ${dayName(day)} to weekdays';

  static String _list(List<int> days) {
    final names = [for (final d in days) dayName(d)];
    return names.length == 1
        ? names.single
        : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
  }

  // Busy times.
  static const busyHeader = 'One-off busy times';
  static const busyFooter =
      'A busy time removes study time on one date: an appointment, a trip.';
  static const addBusy = 'Add busy time';

  /// "Fri 16 Oct", with the year once it is not this year's ("Fri 1 Jan 2027").
  static String busyDate(CivilDate date, CivilDate today) =>
      date.year == today.year
      ? formatCivilDate(date)
      : '${formatCivilDate(date)} ${date.year}';

  // Forms.
  static const addTitle = 'Add study time';
  static const editTitle = 'Edit study time';
  static const addBusyTitle = 'Add busy time';
  static const editBusyTitle = 'Edit busy time';
  static const save = 'Save';
  static const start = 'Start';
  static const end = 'End';
  static const date = 'Date';
  static const note = 'Note (optional)';
  static const deleteStudyTime = 'Delete study time';
  static const deleteBusyTime = 'Delete busy time';
  static const deleteStudyTimeTitle = 'Delete study time?';
  static const deleteBusyTimeTitle = 'Delete busy time?';
  static const deleteConfirm = 'Delete';
  static String deleteMessage(String what) => '$what. You can undo this.';
  static const endHelper =
      'Ends the same day. Choose 00:00 to end at midnight.';

  static const added = 'Study time added';
  static const saved = 'Study time saved';
  static const busyAdded = 'Busy time added';
  static const busySaved = 'Busy time saved';

  static const endAfterStart = 'End time must be after the start time.';
  static String tooShort(int minutes) => 'Use at least $minutes minutes.';
  static String overlaps(int day) =>
      'This overlaps another study time on ${dayName(day)}.';
  static String tooMany(int day, int max) =>
      '${dayName(day)} already has $max study times. Remove one first.';
  static String noteTooLong(int max) => 'Use $max characters or fewer.';

  /// The message for each refusal, by the field it belongs to (null when the
  /// form has no place for it).
  static String? issueMessage(FieldIssue issue, {required int day}) =>
      switch (issue) {
        FieldIssue(
          field: StudyWindowInput.endMinuteField,
          kind: IssueKind.outOfRange,
        ) ||
        FieldIssue(
          field: StudyWindowInput.startMinuteField,
          kind: IssueKind.outOfRange,
        ) => endAfterStart,
        FieldIssue(
          field: StudyWindowInput.endMinuteField,
          kind: IssueKind.tooShort,
        ) =>
          tooShort(issue.limit ?? AppLimits.studyWindowMinMinutes),
        FieldIssue(
          field: StudyWindowInput.endMinuteField,
          kind: IssueKind.overlaps,
        ) =>
          overlaps(day),
        FieldIssue(
          field: StudyWindowInput.dayOfWeekField,
          kind: IssueKind.tooMany,
        ) =>
          tooMany(day, issue.limit ?? AppLimits.studyWindowsPerDayMax),
        FieldIssue(field: BusyTimeInput.noteField, kind: IssueKind.tooLong) =>
          noteTooLong(issue.limit ?? AppLimits.exceptionNoteMax),
        _ => null,
      };
}

/// What a form hands back when it closes: the confirmation to show on the
/// editor and, after a delete, the Undo.
final class FormOutcome {
  const FormOutcome(this.message, {this.undo});

  final String message;
  final UndoToken? undo;

  void show(BuildContext context, WidgetRef ref) => undo == null
      ? showConfirmationSnackBar(context, message)
      : showUndoSnackBar(context, ref, message: message, token: undo!);
}
