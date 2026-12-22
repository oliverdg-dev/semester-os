import 'dart:math' as math;

import '../../../core/time/civil_time.dart';
import '../../../core/time/zone_converter.dart';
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
    // A session that began is drawn from when it began (the day Today and the
    // agenda file it under, [sessionDay]); one that did not, as planned.
    final start = (s.startedAt ?? s.plannedStart).millisecondsSinceEpoch;
    final end = start + s.plannedEnd.difference(s.plannedStart).inMilliseconds;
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
