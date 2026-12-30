import 'package:intl/intl.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show TaskPriority, TaskType;

import '../../../core/config/app_limits.dart';
import '../../../core/domain/validation.dart';
import '../../../core/time/civil_time.dart';
import '../domain/milestone.dart';
import '../domain/task.dart';
import '../domain/weekly_repeat.dart';
import 'widgets/deadline_fields.dart';

/// Copy and validation messages of the task form and quick add (UX_FLOWS §4).
abstract final class TaskFormCopy {
  static const newTitle = 'New task';
  static const editTitle = 'Edit task';
  static const save = 'Save';
  static const cancel = 'Cancel';
  static const titleLabel = 'Title';
  static const typeLabel = 'Type';
  static const subjectLabel = 'Subject';
  static const noSubject = 'No subject';
  static const priorityLabel = 'Priority';
  static const estimateLabel = 'Estimate';
  static const minutesUnit = 'min';
  static const minutesSpoken = 'minutes';
  static const gradeWeightLabel = 'Grade weight (optional)';
  static const percentUnit = '%';
  static const percentSpoken = 'percent';
  static const moreDetailsLabel = 'More details';
  static const descriptionLabel = 'Description (optional)';
  static const milestonesLabel = 'Milestones';
  static const addMilestone = 'Add milestone';
  static const progressLabel = 'Progress';
  static const repeatLabel = 'Repeat weekly';
  static const repeatUntilLabel = 'Repeat until';
  static const repeatUntilPlaceholder = 'Choose an end date';
  static const saved = 'Task saved';

  static String milestoneLabel(int index) => 'Milestone ${index + 1}';

  // Validation messages, shown under the field with an icon.
  static const titleRequired = 'Enter a title.';
  static String titleTooLong(int max) => 'Use $max characters or fewer.';
  static const deadlineRequired = DeadlineCopy.dateRequired;
  static String estimateInvalid() =>
      'Enter minutes from ${AppLimits.estimateMinMinutes} to '
      '${AppLimits.estimateMaxMinutes}.';
  static String gradeWeightInvalid() =>
      'Enter a whole number from 0 to ${AppLimits.gradeWeightMaxPct}.';
  static String descriptionTooLong(int max) => 'Use $max characters or fewer.';
  static const milestoneRequired = 'Enter a title or remove this milestone.';
  static String milestoneTooLong(int max) => 'Use $max characters or fewer.';
  static const repeatUntilRequired = 'Choose an end date.';
  static const repeatBeforeFirst =
      'Choose a date on or after the first deadline.';
  static String repeatTooMany(int max) =>
      'A weekly repeat creates at most $max tasks. Choose an earlier end date.';

  static String typeName(TaskType type) => switch (type) {
    TaskType.assignment => 'Assignment',
    TaskType.project => 'Project',
    TaskType.quiz => 'Quiz',
    TaskType.exam => 'Exam',
    TaskType.reading => 'Reading',
    TaskType.other => 'Other',
  };

  static String priorityName(TaskPriority priority) => switch (priority) {
    TaskPriority.low => 'Low',
    TaskPriority.medium => 'Medium',
    TaskPriority.high => 'High',
  };

  /// After a save that created tasks, the question and its action.
  static const scheduleQuestion = 'Schedule it now?';
  static const schedule = 'Schedule';

  /// "Task added." / "10 tasks added." after a save.
  static String added(int count) =>
      count == 1 ? 'Task added.' : '$count tasks added.';

  /// Live preview of a weekly repeat: "Creates 10 tasks, Mondays 09:00, until
  /// Dec 15". A date-only deadline reads "Mondays, end of day".
  static String repeatPreview({
    required CivilDateTime first,
    required CivilDate until,
    required int count,
  }) {
    final day =
        '${DateFormat('EEEE').format(DateTime(first.date.year, first.date.month, first.date.day))}s';
    final time = first.minuteOfDay == AppLimits.endOfDayMinute
        ? ', end of day'
        : ' ${DeadlineCopy.clock(first.minuteOfDay)}';
    final end = DateFormat('MMM d')
        .format(DateTime(until.year, until.month, until.day));
    final tasks = count == 1 ? '1 task' : '$count tasks';
    return 'Creates $tasks, $day$time, until $end';
  }

  /// Message for one refused field, or null when the field is not one the
  /// forms show.
  static String? issueMessage(FieldIssue issue) {
    if (issue.field.startsWith(MilestoneInput.fieldPrefix)) {
      return issue.kind == IssueKind.required
          ? milestoneRequired
          : milestoneTooLong(issue.limit ?? AppLimits.milestoneTitleMax);
    }
    return switch ((issue.field, issue.kind)) {
      (TaskInput.titleField, IssueKind.required) => titleRequired,
      (TaskInput.titleField, IssueKind.tooLong) => titleTooLong(
        issue.limit ?? AppLimits.taskTitleMax,
      ),
      (TaskInput.descriptionField, IssueKind.tooLong) => descriptionTooLong(
        issue.limit ?? AppLimits.taskDescriptionMax,
      ),
      (TaskInput.estimateField, _) => estimateInvalid(),
      (TaskInput.gradeWeightField, _) => gradeWeightInvalid(),
      (WeeklyRepeat.untilField, IssueKind.outOfRange) => repeatTooMany(
        issue.limit ?? AppLimits.weeklyRepeatMax,
      ),
      (WeeklyRepeat.untilField, _) => repeatBeforeFirst,
      _ => null,
    };
  }
}
