import 'dart:math' as math;

import '../../../core/domain/statuses.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/zone_converter.dart';
import '../../availability/domain/availability.dart';
import '../../planner/domain/plan_days.dart';
import '../domain/session_timing.dart';
import '../domain/study_session.dart';

/// What is wrong, or worth a warning, about putting a session at a given time
/// (UX_FLOWS §6 "Session detail", SEM-SESSION-003/004). Overlap and
/// outside-study-times block; the daily limit only warns.
final class PlacementCheck {
  const PlacementCheck({
    this.overlapping,
    this.outsideStudyTimes = false,
    this.insideBusyTime = false,
    this.overDailyLimit = false,
    this.worstDayMinutes = 0,
  });

  /// The other session the time overlaps, or null. With several, the one that
  /// holds its time first ([blockedInterval] start, then end, then id).
  final StudySession? overlapping;

  /// Not wholly inside the enabled study times of the date(s) it touches.
  final bool outsideStudyTimes;

  /// Overlaps a one-off busy time.
  final bool insideBusyTime;

  /// The busiest touched day would pass the daily limit (a warning only).
  final bool overDailyLimit;

  /// Study minutes counted on the busiest touched day, the new time included.
  final int worstDayMinutes;

  /// Refused with SEM-SESSION-003.
  bool get blockedByOverlap => overlapping != null;

  /// Refused with SEM-SESSION-004 (outside study times or inside a busy time).
  bool get blockedByStudyTimes => outsideStudyTimes || insideBusyTime;
}

/// Checks `[startUtcMs, endUtcMs)` for [session] against everything else.
///
/// - Overlap: every other session in [others] (the caller passes live rows
///   only). A completed or skipped session blocks the time it really ran
///   (`startedAt` to `endedAt`) when both are known, like the engine
///   (SCHEDULING_ALGORITHM §4); every other one blocks its planned time.
///   Touching is not overlapping.
/// - Study times: wholly inside the union of the enabled windows of every
///   civil date the session touches (windows that touch, such as one ending
///   at midnight and one starting at midnight, count as one) and clear of
///   every busy time. An ad-hoc ("Study now") session is exempt from the
///   study-times rule only; busy times are never exempt from this check.
/// - Daily limit: for each touched day, the studied minutes of completed,
///   skipped and lapsed paused or parked sessions (as [dayLoadMinutes]), the
///   planned interval of other running, paused, pinned and ad-hoc ones, plus
///   the new time; more than
///   [dailyLimitMinutes] warns. Unpinned planned sessions are left out: the next
///   plan replaces them. Days are civil days of [zone], so a daylight-saving
///   day counts its real length.
PlacementCheck checkPlacement({
  required StudySession session,
  required int startUtcMs,
  required int endUtcMs,
  required Iterable<StudySession> others,
  required List<StudyWindow> windows,
  required List<BusyTime> busyTimes,
  required int dailyLimitMinutes,
  required ZoneConverter zone,
  required int nowUtcMs,
}) {
  final rest = [
    for (final o in others)
      if (o.id != session.id) o,
  ];

  final hits =
      [
        for (final o in rest)
          if (blockedInterval(o) case (final s, final e)
              when e > s && s < endUtcMs && e > startUtcMs)
            (s, e, o),
      ]..sort((a, b) {
        final byStart = a.$1.compareTo(b.$1);
        if (byStart != 0) return byStart;
        final byEnd = a.$2.compareTo(b.$2);
        return byEnd != 0 ? byEnd : a.$3.id.compareTo(b.$3.id);
      });
  final overlapping = hits.isEmpty ? null : hits.first.$3;

  final days = _daysTouched(startUtcMs, endUtcMs, zone);

  var outside = false;
  if (!session.isAdHoc) {
    final covered = _mergedWindows(days, windows, zone);
    outside = !covered.any((w) => w.$1 <= startUtcMs && w.$2 >= endUtcMs);
  }

  var inBusy = false;
  for (final b in busyTimes) {
    if (!days.contains(b.date)) continue;
    final s = zone.toInstant(CivilDateTime(b.date, b.startMinute));
    final e = _instantOfMinute(b.date, b.endMinute, zone);
    if (s < endUtcMs && e > startUtcMs) inBusy = true;
  }

  var worst = 0;
  for (final day in days) {
    final dayStart = zone.toInstant(CivilDateTime(day, 0));
    final dayEnd = zone.toInstant(CivilDateTime(day.addDays(1), 0));
    var ms = _overlap(startUtcMs, endUtcMs, dayStart, dayEnd);
    for (final o in rest) {
      if (!_countsTowardLimit(o)) continue;
      if (_countsStudiedOnly(o, nowUtcMs)) {
        ms +=
            dayLoadMinutes([o], day, zone, nowUtcMs: nowUtcMs) *
            Duration.millisecondsPerMinute;
      } else {
        final (s, e) = _plannedInterval(o);
        ms += _overlap(s, e, dayStart, dayEnd);
      }
    }
    worst = math.max(worst, ms ~/ Duration.millisecondsPerMinute);
  }

  return PlacementCheck(
    overlapping: overlapping,
    outsideStudyTimes: outside,
    insideBusyTime: inBusy,
    overDailyLimit: isOverDailyLimit(worst, dailyLimitMinutes),
    worstDayMinutes: worst,
  );
}

(int, int) _plannedInterval(StudySession s) => (
  s.plannedStart.millisecondsSinceEpoch,
  s.plannedEnd.millisecondsSinceEpoch,
);

(int, int) _realInterval(StudySession s) =>
    (s.startedAt!.millisecondsSinceEpoch, s.endedAt!.millisecondsSinceEpoch);

bool _finishedWithRealTimes(StudySession s) =>
    (s.status == SessionStatus.completed ||
        s.status == SessionStatus.skipped) &&
    s.startedAt != null &&
    s.endedAt != null;

/// The time [s] holds against another session, as UTC epoch milliseconds. A
/// parked session holds its planned slot, wherever it is drawn.
(int, int) blockedInterval(StudySession s) =>
    _finishedWithRealTimes(s) ? _realInterval(s) : _plannedInterval(s);

/// Finished ones, and paused or parked ones past their end, count what was
/// studied, not their planned time.
bool _countsStudiedOnly(StudySession s, int nowUtcMs) => switch (s.status) {
  SessionStatus.completed || SessionStatus.skipped => true,
  _ => (s.isLive || s.isParked) && !stillCovers(s, nowUtcMs),
};

bool _countsTowardLimit(StudySession s) =>
    s.status != SessionStatus.planned || !s.planMayReplace;

int _overlap(int s1, int e1, int s2, int e2) =>
    math.max(0, math.min(e1, e2) - math.max(s1, s2));

/// Civil dates of [zone] the half-open interval touches.
Set<CivilDate> _daysTouched(int startUtcMs, int endUtcMs, ZoneConverter zone) {
  final first = zone.fromInstant(startUtcMs).date;
  final last = zone.fromInstant(math.max(startUtcMs, endUtcMs - 1)).date;
  final days = <CivilDate>{};
  for (var d = first; !d.isAfter(last); d = d.addDays(1)) {
    days.add(d);
  }
  return days;
}

/// A window or busy time may end at 1440 (the next midnight).
int _instantOfMinute(CivilDate date, int minute, ZoneConverter zone) =>
    minute >= 1440
    ? zone.toInstant(CivilDateTime(date.addDays(1), 0))
    : zone.toInstant(CivilDateTime(date, minute));

/// The enabled windows of [days] as instants, with touching ones merged.
List<(int, int)> _mergedWindows(
  Set<CivilDate> days,
  List<StudyWindow> windows,
  ZoneConverter zone,
) {
  final spans = <(int, int)>[];
  for (final day in days) {
    for (final w in windows) {
      if (!w.isEnabled || w.dayOfWeek != day.weekday) continue;
      spans.add((
        zone.toInstant(CivilDateTime(day, w.startMinute)),
        _instantOfMinute(day, w.endMinute, zone),
      ));
    }
  }
  spans.sort((a, b) => a.$1.compareTo(b.$1));
  final merged = <(int, int)>[];
  for (final span in spans) {
    if (merged.isNotEmpty && span.$1 <= merged.last.$2) {
      final last = merged.removeLast();
      merged.add((last.$1, math.max(last.$2, span.$2)));
    } else {
      merged.add(span);
    }
  }
  return merged;
}
