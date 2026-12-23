import 'package:semester_scheduler/semester_scheduler.dart'
    as sched
    show
        DeadlineAtRisk,
        OverloadedDay,
        PinnedConflict,
        PlanWarning,
        SessionAfterDeadline,
        SessionReason,
        TaskAlreadyComplete,
        TermOverload,
        UnscheduledItem,
        UnscheduledReason;

import '../../../core/time/civil_time.dart';
import '../../../core/time/zone_converter.dart';
import 'proposal.dart';

/// How a session in the review differs from what is planned now (UX_FLOWS §6).
/// Always shown as a word and an icon, never by color alone.
enum ChangeKind { added, moved, removed, unchanged }

/// One session row of the review, in the phone's local wall time.
final class ReviewItem {
  const ReviewItem({
    required this.kind,
    required this.taskId,
    required this.start,
    required this.end,
    required this.minutes,
    this.reasons = const [],
    this.movedFrom,
    this.previousMinutes,
    this.sameStart = false,
  });

  final ChangeKind kind;
  final String taskId;
  final CivilDateTime start;

  /// The end as a wall time; a session that ends at midnight ends on the next
  /// date at 00:00.
  final CivilDateTime end;

  /// Real elapsed minutes (a daylight-saving day counts what actually passed).
  final int minutes;

  /// Why the engine put it here (empty for a removed session).
  final List<sched.SessionReason> reasons;

  /// Where a moved session was.
  final CivilDateTime? movedFrom;

  /// How long a moved session was.
  final int? previousMinutes;

  /// A moved session that starts at the instant it did: only its length
  /// changed. Not the wall time, which a fall-back night has twice.
  final bool sameStart;
}

/// The sessions of one calendar week, from [start] to [end] (inclusive).
final class ReviewWeek {
  const ReviewWeek({
    required this.start,
    required this.end,
    required this.items,
  });

  final CivilDate start;
  final CivilDate end;

  /// Added, moved, unchanged and removed sessions in time order.
  final List<ReviewItem> items;

  /// Sessions the plan will have this week (removed ones do not count).
  int get sessionCount =>
      items.where((i) => i.kind != ChangeKind.removed).length;

  int get removedCount => items.length - sessionCount;
}

/// What the review screen shows, derived from a [Proposal]: week groups,
/// counts and the warnings split into "Doesn't fit" and "Conflicts". Pure.
final class ProposalView {
  const ProposalView({
    required this.weeks,
    required this.sessionCount,
    required this.weekSpan,
    required this.added,
    required this.moved,
    required this.resized,
    required this.removed,
    required this.unchanged,
    required this.doesntFit,
    required this.plannedLater,
    required this.capacityWarnings,
    required this.conflicts,
    required this.atRiskCount,
  });

  final List<ReviewWeek> weeks;

  /// Proposed sessions (added, moved and unchanged).
  final int sessionCount;

  /// Calendar weeks from the first proposed session to the last, inclusive.
  final int weekSpan;
  final int added;

  /// Moved to another time, and only given another length.
  final int moved;
  final int resized;
  final int removed;
  final int unchanged;

  /// Work that could not be placed: not enough time, or no study times.
  final List<sched.UnscheduledItem> doesntFit;

  /// Work that a later plan covers (past the planning window).
  final List<sched.UnscheduledItem> plannedLater;

  /// Term and day overloads: more work than time.
  final List<sched.PlanWarning> capacityWarnings;

  /// Existing sessions that now break a rule.
  final List<sched.PlanWarning> conflicts;

  /// Deadlines the plan cannot meet.
  final int atRiskCount;

  /// True when accepting would change nothing and there is nothing to show.
  bool get hasNothing =>
      sessionCount == 0 &&
      removed == 0 &&
      doesntFit.isEmpty &&
      plannedLater.isEmpty &&
      capacityWarnings.isEmpty &&
      conflicts.isEmpty;

  /// Whether Accept would write something.
  bool get canAccept => sessionCount > 0 || removed > 0;
}

/// The first day of the week that contains [date], for a week that starts on
/// ISO weekday [weekStartDay] (1 = Monday ... 7 = Sunday).
CivilDate weekStartOf(CivilDate date, int weekStartDay) =>
    date.addDays(-((date.weekday - weekStartDay) % 7));

/// Builds the review of [proposal]. Times are read through [zone] (the zone the
/// plan was made in), so a week that crosses a daylight-saving change keeps
/// the wall times the student will see.
ProposalView buildProposalView(
  Proposal proposal, {
  required ZoneConverter zone,
  required int weekStartDay,
}) {
  CivilDateTime local(int ms) => zone.fromInstant(ms);
  int minutes(int start, int end) =>
      (end - start) ~/ Duration.millisecondsPerMinute;

  final items = <ReviewItem>[
    for (final a in proposal.diff.added)
      ReviewItem(
        kind: ChangeKind.added,
        taskId: a.proposed.taskKey,
        start: local(a.proposed.startUtcMs),
        end: local(a.proposed.endUtcMs),
        minutes: minutes(a.proposed.startUtcMs, a.proposed.endUtcMs),
        reasons: a.proposed.reasons,
      ),
    for (final m in proposal.diff.moved)
      ReviewItem(
        kind: ChangeKind.moved,
        taskId: m.after.taskKey,
        start: local(m.after.startUtcMs),
        end: local(m.after.endUtcMs),
        minutes: minutes(m.after.startUtcMs, m.after.endUtcMs),
        reasons: m.after.reasons,
        movedFrom: local(m.before.startUtcMs),
        sameStart: m.before.startUtcMs == m.after.startUtcMs,
        previousMinutes: minutes(m.before.startUtcMs, m.before.endUtcMs),
      ),
    for (final u in proposal.diff.unchanged)
      ReviewItem(
        kind: ChangeKind.unchanged,
        taskId: u.after.taskKey,
        start: local(u.after.startUtcMs),
        end: local(u.after.endUtcMs),
        minutes: minutes(u.after.startUtcMs, u.after.endUtcMs),
        reasons: u.after.reasons,
      ),
    for (final r in proposal.diff.removed)
      ReviewItem(
        kind: ChangeKind.removed,
        taskId: r.before.taskId,
        start: local(r.before.startUtcMs),
        end: local(r.before.endUtcMs),
        minutes: minutes(r.before.startUtcMs, r.before.endUtcMs),
      ),
  ]..sort(_byTime);

  final byWeek = <CivilDate, List<ReviewItem>>{};
  for (final item in items) {
    (byWeek[weekStartOf(item.start.date, weekStartDay)] ??= []).add(item);
  }
  final starts = byWeek.keys.toList()..sort();
  final weeks = [
    for (final s in starts)
      ReviewWeek(start: s, end: s.addDays(6), items: byWeek[s]!),
  ];

  final resized = items.where((i) => i.sameStart).length;
  final proposed = [
    for (final i in items)
      if (i.kind != ChangeKind.removed) i,
  ];
  var span = 0;
  if (proposed.isNotEmpty) {
    final first = weekStartOf(proposed.first.start.date, weekStartDay);
    final last = weekStartOf(proposed.last.start.date, weekStartDay);
    span = _daysBetween(first, last) ~/ 7 + 1;
  }

  final result = proposal.result;
  return ProposalView(
    weeks: weeks,
    sessionCount: proposed.length,
    weekSpan: span,
    added: proposal.diff.added.length,
    moved: proposal.diff.moved.length - resized,
    resized: resized,
    removed: proposal.diff.removed.length,
    unchanged: proposal.diff.unchanged.length,
    doesntFit: [
      for (final u in result.unscheduled)
        if (u.reason != sched.UnscheduledReason.beyondPlanningWindow) u,
    ],
    plannedLater: [
      for (final u in result.unscheduled)
        if (u.reason == sched.UnscheduledReason.beyondPlanningWindow) u,
    ],
    capacityWarnings: [
      for (final w in result.warnings)
        if (w is sched.TermOverload || w is sched.OverloadedDay) w,
    ],
    conflicts: [
      for (final w in result.warnings)
        if (w is sched.PinnedConflict ||
            w is sched.SessionAfterDeadline ||
            w is sched.TaskAlreadyComplete)
          w,
    ],
    atRiskCount: result.warnings.whereType<sched.DeadlineAtRisk>().length,
  );
}

int _daysBetween(CivilDate a, CivilDate b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

int _byTime(ReviewItem a, ReviewItem b) {
  final byStart = a.start.compareTo(b.start);
  if (byStart != 0) return byStart;
  final byKind = a.kind.index.compareTo(b.kind.index);
  return byKind != 0 ? byKind : a.taskId.compareTo(b.taskId);
}
