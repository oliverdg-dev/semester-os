import 'dart:math' as math;

import 'package:semester_scheduler/semester_scheduler.dart'
    show begunDayMinutes;

import '../../../core/domain/statuses.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/time/zone_converter.dart';
import '../../sessions/domain/session_day.dart';
import '../../sessions/domain/session_timing.dart';
import '../../sessions/domain/study_session.dart';

// What the Plan layouts need to place sessions on days (RESPONSIVE_DESIGN §2):
// the week a day belongs to, the part of a session that falls on one day, the
// lanes of overlapping sessions and the missed history. Pure Dart: the zone
// comes in as an argument, so a time-zone change or a DST day is a test input.

/// The first day of the week that holds [date], when weeks start on
/// [weekStartDay] (ISO: 1 = Monday ... 7 = Sunday, the Planning defaults
/// setting).
CivilDate weekStartOf(CivilDate date, int weekStartDay) =>
    date.addDays(-((date.weekday - weekStartDay) % 7));

/// [count] consecutive days from [first].
List<CivilDate> daysFrom(CivilDate first, int count) => [
  for (var i = 0; i < count; i++) first.addDays(i),
];

/// The part of one session that falls on one local day (the session sits
/// where [sessionDay] files it: at its real start when it began, else its
/// planned one).
///
/// [startMinute] is the wall-clock minute the part starts at (what a clock on
/// the wall shows, so columns line up whatever the day's length); [minutes] is
/// the real time of the part, so a block's height is the time really spent
/// (a DST day has 23 or 25 hours). A session that crosses midnight has one
/// part on each day, joined by [continuesFromPrevious] and [continuesToNext].
final class DaySlice {
  const DaySlice({
    required this.session,
    required this.date,
    required this.startMinute,
    required this.minutes,
    required this.continuesFromPrevious,
    required this.continuesToNext,
  });

  final StudySession session;
  final CivilDate date;
  final int startMinute;
  final int minutes;
  final bool continuesFromPrevious;
  final bool continuesToNext;
}

/// Every part of [sessions] (any status) that falls on [date] in [zone], by
/// start, then longest first, then id. The day runs from its local midnight to
/// the next one, found through [zone], so the bounds hold on a DST day and
/// after a time-zone change.
List<DaySlice> daySlices(
  Iterable<StudySession> sessions,
  CivilDate date,
  ZoneConverter zone,
) {
  const msPerMinute = Duration.millisecondsPerMinute;
  final dayStart = zone.toInstant(CivilDateTime(date, 0));
  final dayEnd = zone.toInstant(CivilDateTime(date.addDays(1), 0));
  final out = <DaySlice>[];
  for (final s in sessions) {
    final span = sessionSpan(s);
    final start = span.start.millisecondsSinceEpoch;
    final end = span.end.millisecondsSinceEpoch;
    if (end <= dayStart || start >= dayEnd) continue;
    final from = math.max(start, dayStart);
    final to = math.min(end, dayEnd);
    out.add(
      DaySlice(
        session: s,
        date: date,
        startMinute: zone.fromInstant(from).minuteOfDay,
        minutes: math.max(1, ((to - from) / msPerMinute).round()),
        continuesFromPrevious: start < dayStart,
        continuesToNext: end > dayEnd,
      ),
    );
  }
  return out..sort((a, b) {
    final byStart = a.startMinute.compareTo(b.startMinute);
    if (byStart != 0) return byStart;
    final byLength = b.minutes.compareTo(a.minutes);
    return byLength != 0 ? byLength : a.session.id.compareTo(b.session.id);
  });
}

/// The last day the Plan draws [session]'s block on.
CivilDate _lastBlockDay(StudySession session, ZoneConverter zone) =>
    zone.fromInstant(sessionSpan(session).end.millisecondsSinceEpoch - 1).date;

/// The last day [session]'s minutes can reach: its block's, or the day a
/// completed one really ended when that is earlier.
CivilDate _lastStudyDay(StudySession session, ZoneConverter zone) {
  final ended = session.endedAt;
  final finished =
      session.status == SessionStatus.completed ||
      session.status == SessionStatus.skipped;
  if (!finished || ended == null || !ended.isBefore(sessionSpan(session).end)) {
    return _lastBlockDay(session, zone);
  }
  final start = sessionSpan(session).start.millisecondsSinceEpoch;
  return zone
      .fromInstant(math.max(start, ended.millisecondsSinceEpoch - 1))
      .date;
}

/// Minutes of study [date] carries: each session on the days the Plan draws its
/// block ([sessionSpan]), split at midnight in real minutes.
///
/// A completed or skipped session counts what was studied
/// ([StudySession.actualMinutes]), an unstarted one its planned length, and a
/// running, paused or parked one what [begunDayMinutes] says: its planned
/// length (or more, when more was studied) while it still covers work, only the
/// studied minutes after. All run on from the start, so a pause (however long)
/// adds nothing. They reach the next day only as far as the block does, and a
/// finished one never past the day it really ended: whatever is left stays on
/// that last day. Missed ones count nothing.
///
/// A time edit (`checkPlacement`) counts finished and lapsed ones by this, and
/// the scheduler, in its own copy, counts the same
/// (SCHEDULING_ALGORITHM §4).
int dayLoadMinutes(
  Iterable<StudySession> sessions,
  CivilDate date,
  ZoneConverter zone, {
  required int nowUtcMs,
}) {
  const msPerMinute = Duration.millisecondsPerMinute;
  final dayStart = zone.toInstant(CivilDateTime(date, 0));
  final dayEnd = zone.toInstant(CivilDateTime(date.addDays(1), 0));
  var total = 0;
  for (final s in sessions) {
    if (isMissed(s, nowUtcMs)) continue;
    final last = _lastStudyDay(s, zone);
    if (date.isAfter(last)) continue;
    final minutes = switch (s.status) {
      SessionStatus.completed => s.actualMinutes ?? s.plannedMinutes,
      SessionStatus.skipped => s.actualMinutes ?? 0,
      SessionStatus.planned when !s.hasBegun => s.plannedMinutes,
      _ => begunDayMinutes(
        stillCovers: stillCovers(s, nowUtcMs),
        plannedMinutes: s.plannedMinutes,
        studiedSeconds: elapsedSeconds(s, nowUtcMs),
      ),
    };
    final start = sessionSpan(s).start.millisecondsSinceEpoch;
    int before(int instant) =>
        ((instant - start) ~/ msPerMinute).clamp(0, minutes);
    total += (date == last ? minutes : before(dayEnd)) - before(dayStart);
  }
  return total;
}

/// The days from [from] on that are over the limit, in order.
List<CivilDate> overLimitDays(
  Iterable<StudySession> sessions,
  CivilDate from,
  ZoneConverter zone, {
  required int nowUtcMs,
  required int dailyLimitMinutes,
}) {
  final recent = [
    for (final s in sessions)
      if (!_lastBlockDay(s, zone).isBefore(from)) s,
  ];
  // Only the days a block covers can carry minutes. Walking every day up to the
  // last one would stall on a session dated far ahead (a clock set wrong).
  final days = <CivilDate>{};
  for (final s in recent) {
    final last = _lastBlockDay(s, zone);
    var d = sessionDay(s, zone);
    if (d.isBefore(from)) d = from;
    for (; !d.isAfter(last); d = d.addDays(1)) {
      days.add(d);
    }
  }
  return [
    for (final d in days.toList()..sort())
      if (isOverDailyLimit(
        dayLoadMinutes(recent, d, zone, nowUtcMs: nowUtcMs),
        dailyLimitMinutes,
      ))
        d,
  ];
}

/// The one rule for "over the daily limit", as the scheduler's: more than the
/// limit; exactly at it is not over.
bool isOverDailyLimit(int minutes, int dailyLimitMinutes) =>
    minutes > dailyLimitMinutes;

/// A [DaySlice] with its lane among the slices it overlaps.
final class LanedSlice {
  const LanedSlice(this.slice, this.lane, this.lanes);

  final DaySlice slice;

  /// 0-based lane, left to right.
  final int lane;

  /// How many lanes the overlapping group has: the block takes 1/[lanes] of
  /// the column.
  final int lanes;
}

/// Puts slices that overlap side by side. Two slices overlap when their
/// displayed spans do: a block is drawn at least [minVisibleMinutes] long (so
/// a 15 minute session stays a tap target), which can make a short session
/// collide with the next one. Groups of overlapping slices share lanes; a
/// slice that touches nobody takes the whole column. [slices] come from
/// [daySlices] (sorted).
List<LanedSlice> assignLanes(
  List<DaySlice> slices, {
  required int minVisibleMinutes,
}) {
  int shown(DaySlice s) => math.max(s.minutes, minVisibleMinutes);
  final out = <LanedSlice>[];
  var group = <(DaySlice, int)>[];
  var laneEnds = <int>[];
  var groupEnd = 0;

  void flush() {
    for (final (s, lane) in group) {
      out.add(LanedSlice(s, lane, laneEnds.length));
    }
    group = [];
    laneEnds = [];
  }

  for (final s in slices) {
    if (group.isNotEmpty && s.startMinute >= groupEnd) flush();
    var lane = laneEnds.indexWhere((end) => end <= s.startMinute);
    if (lane < 0) {
      lane = laneEnds.length;
      laneEnds.add(0);
    }
    laneEnds[lane] = s.startMinute + shown(s);
    groupEnd = math.max(groupEnd, laneEnds[lane]);
    group.add((s, lane));
  }
  flush();
  return out;
}

/// The widest group of overlapping slices of a day (1 when none overlap, 1 on
/// an empty day): the column gets that many lane widths, so a lane is never
/// narrower than a lane of a day without overlaps.
int maxLanes(List<LanedSlice> slices) =>
    slices.fold(1, (m, s) => math.max(m, s.lanes));

/// The hours a time grid shows, whole hours from 0 to 24. It starts at the hour
/// of the earliest slice (22:00 at the latest, so two hours show; 08:00 with no
/// slice), so the first session is in view without scrolling the page's header
/// away. It ends at 20:00 or six hours after the start, whichever is later,
/// widened to hold every slice (as drawn, [minVisibleMinutes] at least), and
/// never past 24:00.
({int startHour, int endHour}) gridHourRange(
  Iterable<DaySlice> slices, {
  required int minVisibleMinutes,
  int defaultStartHour = 8,
  int defaultEndHour = 20,
}) {
  var first = 24;
  var end = defaultEndHour;
  for (final s in slices) {
    first = math.min(first, s.startMinute ~/ 60);
    final last = s.startMinute + math.max(s.minutes, minVisibleMinutes);
    end = math.max(end, (last + 59) ~/ 60);
  }
  final start = first == 24 ? defaultStartHour : math.min(first, 22);
  return (startHour: start, endHour: math.min(24, math.max(end, start + 6)));
}

/// The missed history (UX_FLOWS §3, "Welcome back"): every session of an open
/// task that is [isMissed] at [nowUtcMs], most recent first. A parked session
/// is never in it (it reads as paused, with its studied time), and neither is
/// a completed or skipped one. It is the same test Today uses; Today's
/// "slipped" counts only the ones not yet answered by an accepted plan.
List<StudySession> missedHistory(
  Iterable<StudySession> sessions,
  int nowUtcMs, {
  required Set<String> openTaskIds,
}) => [
  for (final s in missedSessions(sessions, nowUtcMs))
    if (openTaskIds.contains(s.taskId)) s,
].reversed.toList();
