import '../../../core/config/app_limits.dart';
import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../../tasks/domain/task.dart';
import '../../tasks/presentation/widgets/deadline_fields.dart'
    show DeadlineCopy;

/// Copy of the Today next-action states (UX_FLOWS §3).
abstract final class TodayCopy {
  static const noTasksHeadline = 'Add your first deadline';
  static const noOpenTasksHeadline = 'Add your next deadline';
  static const noTasksSupporting = 'SemesterOS plans the rest.';
  static const quickAdd = 'Quick add';
  static const noSessionsHeadline = 'No sessions planned yet';
  static const deadlinesHeader = 'Next deadlines';

  /// Heading when every listed task is already late: none is "next".
  static const allOverdueHeader = 'Deadlines';

  /// How many open tasks "Next deadlines" lists.
  static const deadlineCount = 5;

  /// A day-level test, the same as the Tasks row's "Overdue since": a task due
  /// today is not overdue until today is over.
  static bool isOverdue(Task task, CivilDate today) => task.isOverdueOn(today);

  /// First supporting line: the task. A late task is "Overdue", not "next".
  static String nextDeadline(Task task, CivilDate today) =>
      isOverdue(task, today)
      ? 'Overdue: ${task.title}'
      : 'Next deadline: ${task.title}';

  /// Second supporting line: "Sun 18 Oct · in 5 days", with the time when the
  /// deadline has one ("Sun 18 Oct, 09:00 · in 5 days").
  static String nextDeadlineWhen(Task task, CivilDate today) {
    final deadline = task.deadline;
    final time = deadline.minuteOfDay == AppLimits.endOfDayMinute
        ? ''
        : ', ${DeadlineCopy.clock(deadline.minuteOfDay)}';
    return '${formatCivilDate(deadline.date)}$time · '
        '${distance(deadline.date, today)}';
  }

  /// "today", "tomorrow", "in 5 days", "overdue by 2 days".
  static String distance(CivilDate date, CivilDate today) {
    final days = DateTime.utc(
      date.year,
      date.month,
      date.day,
    ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    if (days == 0) return 'today';
    if (days == 1) return 'tomorrow';
    if (days > 1) return 'in $days days';
    return days == -1 ? 'overdue by 1 day' : 'overdue by ${-days} days';
  }

  static const studyNow = 'Study now';
  static const openPlan = 'Open Plan';
  static const noStudyTimesHeadline = 'When can you study?';
  static const noStudyTimesSupporting = 'Set your study times to get a plan.';
  static const setStudyTimes = 'Set study times';
  static const slippedHeadline = 'A session slipped by';
  static const slippedSupporting = "Let's find a new time.";
  static const welcomeBackHeadline = 'A few sessions slipped by';
  static const welcomeBackSupporting = "Let's re-plan from today.";
  static const replan = 'Re-plan';
  static const allDoneHeadline = "Today's plan is done";
  static const planTomorrow = 'Plan tomorrow';

  /// The session planned after today, under "Today's plan is done".
  static String nextSession(String title, String when) => 'Next: $title, $when';

  /// The time of a session that has already begun ("Started 19:54").
  static String started(String when) => 'Started $when';

  static String studying(String task) => 'Studying $task';
  static String paused(String task) => 'Paused: $task';
  static String next(String task) => 'Next: $task';
  static String studiedToday(int minutes) =>
      '${formatMinutes(minutes)} studied today';

  static String overdueTitle(int n) =>
      n == 1 ? '1 task is overdue' : '$n tasks are overdue';
  static const overdueMessage = 'Plan time for it, or change its deadline.';
  static const planItNow = 'Plan it now';
}
