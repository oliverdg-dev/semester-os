import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../../../core/time/civil_format.dart';
import '../../../core/time/civil_time.dart';
import '../domain/estimate_calibration.dart';
import '../domain/insights_figures.dart';

/// The words of the Insights screen (UX_FLOWS §9). Calm and neutral: no
/// praise, no blame.
abstract final class InsightsCopy {
  static const title = 'Insights';
  static const emptyHeadline =
      'Insights appear after your first studied session';
  static const emptyMessage = 'Start a session and come back here.';
  static const goToToday = 'Go to Today';

  static const lastSevenHeader = 'Last 7 days';
  static const finishedOnly = 'Studied time counts finished sessions.';
  static const planned = 'Planned';
  static const studied = 'Studied';
  static const dailyValues = 'Daily values';

  static const workloadHeader = 'Work ahead by subject';

  /// The one name for work no session covers, as on the Plan (UX_FLOWS §6).
  static const unplanned = 'Not planned yet';
  static const noSubject = 'No subject';
  static const noWork = 'No work is waiting.';

  static const deadlinesHeader = 'Deadlines by week';
  static const overdue = 'Overdue';
  static const noDeadlines = 'No open deadlines.';

  static const estimatesHeader = 'Estimated and studied time';
  static const noEstimates = 'No finished task has tracked time yet.';

  static const unscheduledHeader = unplanned;
  static const allPlanned = 'All open work is planned.';
  static const checking = 'Checking your study time.';
  static const unknownCapacity =
      'Whether all the work fits your study time is unknown right now.';
  static const fits = 'Your open work fits in your study time.';
  static const openPlan = 'Open Plan';

  static const keepEstimates = 'Tasks you already have keep their estimate.';
  static const notNow = 'Not now';
  static const stale = 'Your tasks changed, so nothing was saved.';
  static const suggestionsFailed = 'Estimate suggestions could not load.';
  static const retry = 'Retry';

  /// Every duration on this screen: a number never parts from its unit at the
  /// end of a line.
  static String minutes(int value) =>
      formatMinutes(value).replaceAll(' ', '\u00a0');

  static String _count(int n, String one) => n == 1 ? '1 $one' : '$n ${one}s';

  static String typePlural(TaskType type) => switch (type) {
    TaskType.assignment => 'Assignments',
    TaskType.project => 'Projects',
    TaskType.quiz => 'Quizzes',
    TaskType.exam => 'Exams',
    TaskType.reading => 'Readings',
    TaskType.other => 'Other tasks',
  };

  static String suggestion(CalibrationSuggestion s) =>
      'Your last ${s.qualifyingCount} '
      '${_typeNoun(s.type, s.qualifyingCount)} took '
      '${s.tookLonger ? 'longer' : 'less time'} than estimated. '
      'Start new ones at ${minutes(s.suggestedMinutes)}?';

  static String current(CalibrationSuggestion s) =>
      'New ones start at ${minutes(s.currentMinutes)} now. '
      '$keepEstimates';

  static String use(int value) => 'Use ${minutes(value)}';

  static String applied(CalibrationSuggestion s) =>
      '${typePlural(s.type)} you add now start at '
      '${minutes(s.suggestedMinutes)}.';

  static String dismissed(TaskType type) =>
      '${typePlural(type)}: asking again after 3 more are finished.';

  /// The last seven days in words, here and in the weekly review. [headed]: it
  /// stands under a "Last 7 days" heading, so it does not repeat the span.
  static String lastSevenSummary(LastSevenDays week, {bool headed = false}) {
    final planned = week.plannedMinutes, studied = week.studiedMinutes;
    final span = headed ? '' : ' in the last 7 days';
    final said = headed
        ? '${minutes(studied)} studied'
        : 'You studied ${minutes(studied)}';
    if (planned == 0) {
      return studied == 0
          ? 'Nothing was planned or studied$span.'
          : '$said$span. Nothing was planned.';
    }
    if (studied == 0) {
      return 'Nothing was studied$span. ${minutes(planned)} was planned.';
    }
    // "9 h of 4 h" reads as a mistake.
    if (studied > planned) {
      return '$said$span. ${minutes(planned)} was planned.';
    }
    return '$said of ${minutes(planned)} planned$span.';
  }

  /// "Mon 12 Oct: 45 m studied, 1 h planned".
  static String day(DayMinutes d) =>
      '${formatCivilDate(d.date)}: ${minutes(d.studied)} studied, '
      '${minutes(d.planned)} planned';

  /// The largest single figure of the week, planned or studied.
  static String mostInDay(int value) =>
      'The most planned or studied in one day was ${minutes(value)}.';

  static String subjectName(SubjectWorkload w) => w.subject?.name ?? noSubject;

  /// [work] is in [workloadBySubject] order: largest first. [spoken] writes
  /// the duration out for a screen reader, never a subject's name.
  static String workloadSummary(
    List<SubjectWorkload> work, {
    bool spoken = false,
  }) {
    if (work.isEmpty) return noWork;
    final top = work.first;
    final written = minutes(top.totalMinutes);
    final time = spoken ? spokenDurations(written) : written;
    final name = top.subject?.name ?? 'Work with no subject';
    if (work.length == 1) {
      return top.subject == null
          ? '$time of work ahead, with no subject.'
          : '$name has $time of work ahead.';
    }
    final tied = work.where((w) => w.totalMinutes == top.totalMinutes).length;
    if (tied > 1) {
      return '$tied subjects share the most work ahead, $time each.';
    }
    return '$name has the most work ahead: $time.';
  }

  /// The parts that have time, "Planned 2 h" and "Not planned yet 15 m".
  static List<String> _parts(SubjectWorkload w) => [
    if (w.scheduledMinutes > 0) '$planned ${minutes(w.scheduledMinutes)}',
    if (w.unplannedMinutes > 0) '$unplanned ${minutes(w.unplannedMinutes)}',
  ];

  static String subjectValues(SubjectWorkload w) => _parts(w).join(' · ');

  static String subjectLabel(SubjectWorkload w) => [
    subjectName(w),
    spokenDurations('${minutes(w.totalMinutes)} ahead'),
    for (final part in _parts(w)) spokenDurations(part.toLowerCase()),
  ].join(', ');

  /// "Mon 12 Oct", with the year when it is not [today]'s.
  static String date(CivilDate date, CivilDate today) => date.year == today.year
      ? formatCivilDate(date)
      : '${formatCivilDate(date)} ${date.year}';

  static String week(DeadlineWeek w, CivilDate today) =>
      'Week of ${date(w.firstDay, today)}';

  static String deadlines(int n) => _count(n, 'deadline');

  static String overdueTasks(int n) => _count(n, 'task');

  static String overdueSentence(int n) =>
      n == 1 ? '1 task is overdue.' : '$n tasks are overdue.';

  static String deadlineSummary(DeadlineConcentration d, CivilDate today) {
    final late = d.overdue.isEmpty ? null : overdueSentence(d.overdue.length);
    if (d.weeks.isEmpty) {
      return late == null ? noDeadlines : 'No upcoming deadlines. $late';
    }
    return [_upcoming(d, today), ?late].join(' ');
  }

  static String _upcoming(DeadlineConcentration d, CivilDate today) {
    final busiest = d.busiest;
    if (d.weeks.length == 1) {
      final only = d.weeks.single;
      return '${deadlines(only.count)} in the week of '
          '${date(only.firstDay, today)}.';
    }
    if (busiest != null) {
      return 'Busiest: the week of ${date(busiest.firstDay, today)}, with '
          '${deadlines(busiest.count)}.';
    }
    final most = d.mostInOneWeek;
    return most == 1
        ? 'No week has more than 1 deadline.'
        : 'The busiest weeks have ${deadlines(most)} each.';
  }

  static String _typeNoun(TaskType type, int n) => switch (type) {
    TaskType.quiz => n == 1 ? 'quiz' : 'quizzes',
    TaskType.other => n == 1 ? 'other task' : 'other tasks',
    _ => n == 1 ? type.name : '${type.name}s',
  };

  /// The type whose totals differ most from its estimates; on a tie, the
  /// first in the fixed type order [estimates] come in. Several tasks are
  /// said to differ together, never each.
  static String estimateFinding(List<TypeEstimate> estimates) {
    if (estimates.isEmpty) return noEstimates;
    var top = estimates.first;
    for (final e in estimates.skip(1)) {
      if (e.differenceMinutes.abs() > top.differenceMinutes.abs()) top = e;
    }
    final difference = top.differenceMinutes;
    final several = top.count > 1;
    if (difference == 0 && estimates.length > 1) {
      return 'Studied time matched the estimated total for every type.';
    }
    final who =
        '${top.count} finished ${_typeNoun(top.type, top.count)}'
        '${several ? ' together' : ''}';
    if (difference == 0) {
      return '$who matched ${several ? 'their total' : 'its'} estimate.';
    }
    return '$who took ${minutes(difference.abs())} '
        '${difference > 0 ? 'longer' : 'shorter'} than estimated.';
  }

  static List<String> _estimateParts(TypeEstimate e) {
    final difference = e.differenceMinutes;
    return [
      _count(e.count, 'task'),
      'estimated ${minutes(e.estimatedMinutes)}',
      'studied ${minutes(e.trackedMinutes)}',
      difference == 0
          ? 'matched'
          : '${minutes(difference.abs())} '
                '${difference > 0 ? 'longer' : 'shorter'}',
    ];
  }

  static String estimate(TypeEstimate e) => _estimateParts(e).join(' · ');

  static String estimateLabel(TypeEstimate e) =>
      spokenDurations([typePlural(e.type), ..._estimateParts(e)].join(', '));

  static String unscheduled(int tasks, int value) => tasks == 0
      ? allPlanned
      : '${_count(tasks, 'task')} ${tasks == 1 ? 'has' : 'have'} '
            '${minutes(value)} of work not planned yet.';

  static String shortfall(int value) => value == 0
      ? fits
      : 'About ${minutes(roundedUp(value))} of work is beyond your study time.';

  /// An "about" figure: rounded up, so it is never zero and never less than
  /// the real shortfall. To 5 minutes under an hour, to a quarter of an hour
  /// under 10 hours, then to the whole hour (UX_FLOWS §9).
  static int roundedUp(int value) {
    final step = value < 60
        ? 5
        : value < 600
        ? 15
        : 60;
    return (value + step - 1) ~/ step * step;
  }
}

/// The words of the weekly review and of its card on Today (UX_FLOWS §8).
abstract final class ReviewCopy {
  static const title = 'Weekly review';
  static const comingUpHeader = 'Coming up';
  static const planThisWeek = 'Plan this week';
  static const quietHeadline = 'A quiet week';
  static const quietMessage =
      'Nothing was planned or studied in the last 7 days.';
  static const open = 'Open review';
  static const dismiss = 'Dismiss';
  static const dismissed =
      'Weekly review hidden for this week. You can open it from Plan.';

  static bool isQuiet(LastSevenDays week) =>
      week.plannedMinutes == 0 && week.studiedMinutes == 0;

  /// "2 deadlines in the next 7 days.", on the page and on the card.
  static String due(int n) =>
      '${InsightsCopy.deadlines(n)} in the next 7 days.';

  /// The days "Plan this week" plans, today to today + 6, with the year on a
  /// day that is not in [today]'s.
  static String planDates(CivilDate today) =>
      'Plans ${InsightsCopy.date(today, today)} to '
      '${InsightsCopy.date(today.addDays(6), today)}.';

  /// The card's one sentence. In a week with no time on record the deadlines
  /// are what there is to say.
  static String card(WeeklyReview review) {
    final count = review.comingUp.length;
    if (isQuiet(review.lastSevenDays) && count > 0) {
      return due(count);
    }
    return InsightsCopy.lastSevenSummary(review.lastSevenDays);
  }
}
