import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../domain/plan_days.dart' show isOverDailyLimit;
import '../domain/proposal_view.dart';

/// The words of the Plan screen and the proposal review (UX_FLOWS §6, §13;
/// warning labels from DESIGN_SYSTEM §8). Calm, no guilt, no exclamation marks.
abstract final class PlanCopy {
  static const title = 'Plan';
  static const updatePlan = 'Update plan';
  static const generatePlan = 'Generate plan';
  static const noPlanHeadline = 'No plan yet';
  static const noPlanMessage =
      'Add a deadline and your study times, then generate a plan.';

  /// The same state with study times already set.
  static const noPlanNeedsTaskMessage = 'Add a deadline, then generate a plan.';

  /// The same state with an open task (study times exist, or it would read
  /// "When can you study?").
  static const noPlanReadyMessage = 'Your work has no sessions planned.';
  static const noStudyTimesHeadline = 'When can you study?';
  static const noStudyTimesMessage = 'Your plan needs at least one study time.';
  static const setStudyTimes = 'Set study times';
  static const addStudyTime = 'Add study time';
  static const upcomingHeader = 'Upcoming sessions';

  /// Over the large-text agenda when it also lists sessions already done.
  static const sessionsHeader = 'Sessions';
  static const nothingPlannedDay = 'Nothing planned for this day.';
  static const nothingPlannedRange = 'Nothing planned in these days.';
  static const todayButton = 'Today';
  static const todayMarker = 'Today';
  static const missedHeader = 'Missed';
  static const trayHeader = firstPlanTitle;
  static const trayEmpty = 'Nothing is waiting.';
  static const dayStripLabel = 'Days';

  /// "Missed · 3 sessions".
  static String missedTitle(int n) => '$missedHeader · ${count(n, 'session')}';

  /// "Chem lab report, 1 h 30 m not planned, Chemistry".
  static String trayLabel(String title, int minutes, String? subject) =>
      [title, spokenDurations(notPlanned(minutes)), ?subject].join(', ');

  /// "1 h 30 m not planned".
  static String notPlanned(int minutes) =>
      '${formatMinutes(minutes)} not planned';

  /// "Mon 12 Oct to Sun 18 Oct" (DESIGN_SYSTEM §3: dates join with "to").
  static String rangeTitle(CivilDate first, CivilDate last) =>
      '${formatCivilDate(first)} to ${formatCivilDate(last)}';

  /// "1 h 40 m of study", beside the heading of the day chosen in the strip.
  /// The figure counts what was studied and what is still planned, so it says
  /// neither.
  static String study(int minutes) => '${formatMinutes(minutes)} of study';

  /// "4 h 30 m of study, over your 4 h limit".
  static String overLimit(int minutes, int limit) =>
      '${study(minutes)}, over your ${formatMinutes(limit)} limit';

  /// The visible cue under a grid day header that is over the limit.
  static const overLimitShort = 'Over limit';

  /// Under a day whose only study is a session that began the day before.
  static const carriedOver =
      'A session from the day before runs into this day.';

  /// A day's load in words, and that it is over the limit.
  static String load(int minutes, int limit) => isOverDailyLimit(minutes, limit)
      ? overLimit(minutes, limit)
      : study(minutes);

  static String previous(int days) =>
      days == 7 ? 'Previous week' : 'Previous $days days';
  static String next(int days) => days == 7 ? 'Next week' : 'Next $days days';

  /// One chip of the day strip, read whole: "Tue 13 Oct, today, 2 sessions,
  /// 2 h of study".
  static String dayChipLabel({
    required CivilDate date,
    required bool isToday,
    required int sessions,
    required int plannedMinutes,
    required int dailyLimitMinutes,
  }) => [
    formatCivilDate(date),
    if (isToday) 'today',
    if (sessions == 0 && plannedMinutes == 0)
      'nothing planned'
    else ...[
      if (sessions > 0) count(sessions, 'session'),
      spokenDurations(load(plannedMinutes, dailyLimitMinutes)),
    ],
  ].join(', ');

  /// "16:00 to 17:00", or "23:00 to 01:00 the next day" for a session that
  /// crosses midnight.
  static String spokenRange(CivilDateTime start, CivilDateTime end) {
    final to = clock(end.minuteOfDay);
    if (end.date == start.date) return '${clock(start.minuteOfDay)} to $to';
    final day = end.date == start.date.addDays(1)
        ? 'the next day'
        : formatCivilDate(end.date);
    return '${clock(start.minuteOfDay)} to $to $day';
  }

  /// One session, read whole: title, date, time, subject, pinned, status.
  static String sessionLabel({
    required String title,
    required CivilDateTime start,
    required CivilDateTime end,
    required String status,
    String? subject,
    bool isPinned = false,
  }) => [
    title,
    formatCivilDate(start.date),
    spokenRange(start, end),
    ?subject,
    if (isPinned) pinned.toLowerCase(),
    status.toLowerCase(),
  ].join(', ');

  /// "18:00–19:00", with ", next day" when it ends on the following date;
  /// "14:00 to Fri 16 Oct, 15:00" when it ends later than that.
  static String sessionRange(CivilDateTime start, CivilDateTime end) {
    if (end.date == start.date) return range(start, end);
    if (end.date == start.date.addDays(1)) {
      return '${range(start, end)}, next day';
    }
    return '${clock(start.minuteOfDay)} to ${formatCivilDate(end.date)}, '
        '${clock(end.minuteOfDay)}';
  }

  static const attentionTitle = 'Your plan needs attention';
  static const attentionMessage =
      'Your sessions stay where they are until you accept a new plan.';

  /// The banner while no plan exists (UX_FLOWS §6); its action is "Generate
  /// plan", as on the Plan tab.
  static const firstPlanTitle = 'Not planned yet';

  /// The page beside an open review, while nothing is accepted yet.
  static const reviewOpenHeadline = 'Plan under review';
  static const reviewOpenMessage = 'Nothing changes until you accept it.';

  static const firstPlanMessage =
      'Make a plan to fit your work into your study times.';

  static const reviewTitle = 'Review plan';
  static const accept = 'Accept';
  static const reject = 'Reject';
  static const notNow = 'Not now';
  static const close = 'Close';
  static const whyHere = 'Why here?';
  static const regenerate = 'Regenerate';
  static const retry = 'Retry';
  static const unpin = 'Unpin';
  static const planUpdated = 'Plan updated';
  static const doesntFitHeader = "Doesn't fit";
  static const plannedLaterHeader = 'Planned later';
  static const conflictsHeader = 'Conflicts';
  static const nothingToSchedule = 'Nothing to schedule';
  static const nothingToScheduleMessage =
      'You have no open work to plan right now. Add a task with a deadline '
      'and update the plan again.';
  static const noStudyTimesWork =
      'Add study times, then update the plan again.';
  static const pinned = 'Pinned';
  static const unknownTask = 'A deleted task';

  /// The app's date for one of the engine's.
  static CivilDate civil(sched.CivilDate d) =>
      CivilDate(d.year, d.month, d.day);

  /// "1 session" / "24 sessions".
  static String count(int n, String one, [String? many]) =>
      n == 1 ? '1 $one' : '$n ${many ?? '${one}s'}';

  /// "24 sessions over 3 weeks · 2 tasks don't fit · 1 deadline at risk".
  static String summary(ProposalView view) {
    final parts = [
      if (view.sessionCount == 0)
        nothingToSchedule
      else
        '${count(view.sessionCount, 'session')} over '
            '${count(view.weekSpan, 'week')}',
      if (view.doesntFit.isNotEmpty)
        view.doesntFit.length == 1
            ? "1 task doesn't fit"
            : "${view.doesntFit.length} tasks don't fit",
      if (view.atRiskCount > 0)
        '${count(view.atRiskCount, 'deadline')} at risk',
    ];
    return parts.join(' · ');
  }

  /// "3 added · 1 moved · 2 removed · 4 unchanged", or null when the plan
  /// is the first one or nothing changes.
  static String? changes(ProposalView view) {
    final parts = [
      if (view.added > 0) '${view.added} added',
      if (view.moved > 0) '${view.moved} moved',
      if (view.resized > 0) '${view.resized} changed length',
      if (view.removed > 0) '${view.removed} removed',
      if (view.unchanged > 0) '${view.unchanged} unchanged',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// "Added", "Moved", "Length changed", "Removed" for a session that differs
  /// from the plan now.
  static String? changeLabel(ReviewItem item) => switch (item.kind) {
    ChangeKind.added => 'Added',
    ChangeKind.moved => item.sameStart ? 'Length changed' : 'Moved',
    ChangeKind.removed => 'Removed',
    ChangeKind.unchanged => null,
  };

  /// "18:00" for a minute of the day.
  static String clock(int minuteOfDay) =>
      '${(minuteOfDay ~/ 60).toString().padLeft(2, '0')}:'
      '${(minuteOfDay % 60).toString().padLeft(2, '0')}';

  /// "18:00–19:00".
  static String range(CivilDateTime start, CivilDateTime end) =>
      formatMinuteRange(start.minuteOfDay, end.minuteOfDay);

  /// "Tue 13 Oct, 18:00–19:00 · 1 h".
  static String when(ReviewItem item) =>
      '${formatCivilDate(item.start.date)}, ${range(item.start, item.end)}'
      ' · ${formatMinutes(item.minutes)}';

  /// The slot of a session that has already begun, on a conflict row.
  static String plannedFor(String when) => 'Planned for $when';

  /// What a changed session was: "Was 20 m" when only the length changed,
  /// "Moved from Mon 12 Oct, 18:00" when the start did, with ", was 20 m" when
  /// both did. Null for a session that did not move.
  static String? before(ReviewItem item) {
    final from = item.movedFrom;
    if (from == null) return null;
    final length = item.previousMinutes;
    final was = length == null || length == item.minutes
        ? null
        : formatMinutes(length);
    if (item.sameStart) return was == null ? null : 'Was $was';
    final moved =
        'Moved from ${formatCivilDate(from.date)}, '
        '${clock(from.minuteOfDay)}';
    return was == null ? moved : '$moved, was $was';
  }

  /// The heading of a week group: "This week · 9 sessions", "Next week",
  /// "Mon 26 Oct to Sun 1 Nov". A week in another year than [today] (or that
  /// spans two years) carries its years.
  static String weekLabel(ReviewWeek week, CivilDate today, int weekStartDay) {
    final thisWeek = weekStartOf(today, weekStartDay);
    if (week.start == thisWeek) return 'This week';
    if (week.start == thisWeek.addDays(7)) return 'Next week';
    final years =
        week.start.year != week.end.year || week.start.year != today.year;
    String day(CivilDate d) =>
        years ? '${formatCivilDate(d)} ${d.year}' : formatCivilDate(d);
    return '${day(week.start)} to ${day(week.end)}';
  }

  /// "This week · 9 sessions", "Next week · 2 removed".
  static String weekHeader(ReviewWeek week, CivilDate today, int weekStartDay) {
    final label = weekLabel(week, today, weekStartDay);
    final sessions = week.sessionCount;
    if (sessions == 0) return '$label · ${week.removedCount} removed';
    return '$label · ${count(sessions, 'session')}';
  }

  /// "Due in 2 days · High priority": the first two reasons of the engine.
  /// [dueToday]: the task's due day is not over yet, so it is not called
  /// overdue.
  static String why(
    List<sched.SessionReason> reasons, {
    bool dueToday = false,
  }) {
    final lines = [
      for (final r in reasons.take(2))
        dueToday && r is sched.OverdueReason
            ? 'Past its deadline, so it goes first'
            : _reason(r),
    ];
    return lines.isEmpty ? 'Fits your study times' : lines.join(' · ');
  }

  static String _reason(sched.SessionReason reason) => switch (reason) {
    sched.HighestScoreReason() => 'Most urgent for this time',
    sched.OverdueReason() => 'Overdue, so it goes first',
    sched.DeadlineSoonReason(:final daysLeft) =>
      daysLeft <= 0
          ? 'Due today'
          : daysLeft == 1
          ? 'Due tomorrow'
          : 'Due in $daysLeft days',
    sched.HighPriorityReason() => 'High priority',
    sched.HighImportanceReason() => 'Counts for a lot',
    sched.ExamRevisionWindowReason(:final daysBefore) =>
      daysBefore == 0
          ? 'Exam day'
          : daysBefore == 1
          ? 'Revision, 1 day before the exam'
          : 'Revision, $daysBefore days before the exam',
    sched.RevisionWindowExtendedReason() => 'Revision starts earlier to fit',
    sched.FitsBeforeDeadlineReason() => 'Fits before the deadline',
    sched.SplitLargeTaskReason(:final part, :final total) =>
      'Part $part of $total',
  };

  /// Label of a "Doesn't fit" or "Planned later" row.
  static String unscheduledLabel(
    sched.UnscheduledItem item,
  ) => switch (item.reason) {
    sched.UnscheduledReason.notEnoughTime => "Doesn't fit before its deadline",
    sched.UnscheduledReason.noAvailability => 'No study times set',
    sched.UnscheduledReason.beyondPlanningWindow =>
      item.plannedLaterFrom == null
          ? 'Planned later'
          : 'Planned later (from ${formatCivilDate(civil(item.plannedLaterFrom!))})',
  };

  /// The line under it: how much is missing, and until when.
  static String unscheduledDetail(
    sched.UnscheduledItem item, {
    CivilDate? deadline,
  }) => switch (item.reason) {
    sched.UnscheduledReason.notEnoughTime =>
      deadline == null
          ? 'About ${formatMinutes(item.minutes)} short'
          : 'About ${formatMinutes(item.minutes)} short before '
                '${formatCivilDate(deadline)}',
    sched.UnscheduledReason.noAvailability =>
      '${formatMinutes(item.minutes)} to place. $noStudyTimesWork',
    sched.UnscheduledReason.beyondPlanningWindow =>
      '${formatMinutes(item.minutes)} still to plan',
  };

  /// Label of a capacity row that belongs to no task.
  static String capacityLabel(
    sched.PlanWarning warning, {
    CivilDate? termEnd,
  }) => switch (warning) {
    sched.TermOverload(:final minutesShort) =>
      'About ${formatMinutes(minutesShort)} of work is beyond your study time'
          '${termEnd == null ? '' : ' before ${formatCivilDate(termEnd)}'}',
    sched.OverloadedDay(:final minutesOver) =>
      'About ${formatMinutes(minutesOver)} over your daily limit',
    _ => '',
  };

  /// Label of a conflict row.
  static String conflictLabel(sched.PlanWarning warning) => switch (warning) {
    sched.PinnedConflict(:final kind) => switch (kind) {
      sched.PinnedConflictKind.outsideAvailability =>
        'Outside your study times',
      sched.PinnedConflictKind.overlapsBusyTime => 'During a busy time',
      sched.PinnedConflictKind.overDailyLimit => 'Over your daily limit',
      sched.PinnedConflictKind.afterDeadline => 'After the deadline',
      sched.PinnedConflictKind.taskAlreadyComplete => 'Task already complete',
    },
    sched.SessionAfterDeadline() => 'After the deadline',
    sched.TaskAlreadyComplete() => 'Task already complete',
    _ => '',
  };

  /// The engine reports two sessions on one time as a busy time. When a session
  /// set aside with "Pause and switch" is one of them, the row says that.
  static const parkedOverlaps = 'Set aside, and it overlaps another session';
  static String parkedHolds(String task) =>
      '$task was set aside and still holds this time';
}
