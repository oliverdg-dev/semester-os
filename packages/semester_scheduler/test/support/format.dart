import 'package:semester_scheduler/semester_scheduler.dart';

import 'fixtures.dart';

/// `10-12 09:00` for an instant, in [zone].
String stamp(ZoneConverter zone, int utcMs) {
  final c = zone.fromInstant(utcMs);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(c.date.month)}-${two(c.date.day)} '
      '${two(c.minuteOfDay ~/ 60)}:${two(c.minuteOfDay % 60)}';
}

/// `a 10-12 09:00-10:00`: task key, date, start and end wall time in [zone].
/// An end on another date than the start shows its own date.
String fmt(ProposedSession s, [ZoneConverter? zone]) {
  final z = zone ?? sendableManila;
  final start = stamp(z, s.startUtcMs);
  final end = stamp(z, s.endUtcMs);
  final shortEnd = start.substring(0, 5) == end.substring(0, 5)
      ? end.substring(6)
      : end;
  return '${s.taskKey} $start-$shortEnd';
}

/// Every proposed session as text, in order.
List<String> plannedText(ScheduleResult result, [ZoneConverter? zone]) => [
  for (final s in result.sessions) fmt(s, zone),
];

/// UTC ms of a Manila (UTC+8) wall time on [month]/[day] 2026.
int manilaMs(int month, int day, int hour, [int minute = 0]) =>
    utcMs(2026, month, day, hour - 8, minute);

/// Real minutes of a proposed session.
int minutesOf(ProposedSession s) => (s.endUtcMs - s.startUtcMs) ~/ 60000;

/// Proposed minutes of [taskKey].
int placedMinutes(ScheduleResult result, String taskKey) => result.sessions
    .where((s) => s.taskKey == taskKey)
    .fold<int>(0, (sum, s) => sum + minutesOf(s));

/// Unscheduled minutes of [taskKey].
int unscheduledMinutes(ScheduleResult result, String taskKey) => result
    .unscheduled
    .where((u) => u.taskKey == taskKey)
    .fold<int>(0, (sum, u) => sum + u.minutes);
