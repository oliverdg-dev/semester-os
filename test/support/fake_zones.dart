import 'package:semester_os/core/time/zone_converter.dart';

/// Explicit time-zone rules for tests, so nothing depends on the host zone
/// (ARCHITECTURE §6). Rules cover the years 2020-2040 by calendar formula.

const _hour = 3600 * 1000;
const _day = 24 * _hour;

int _utc(int year, int month, int day, [int hour = 0]) =>
    DateTime.utc(year, month, day, hour).millisecondsSinceEpoch;

/// Day of month of the [n]th (1-based) Sunday of [month].
int _nthSunday(int year, int month, int n) {
  final first = DateTime.utc(year, month).weekday; // 7 = Sunday
  final firstSunday = 1 + (DateTime.sunday - first) % 7;
  return firstSunday + 7 * (n - 1);
}

int _lastSunday(int year, int month) {
  final last = DateTime.utc(year, month + 1, 0);
  return last.day - last.weekday % 7;
}

OffsetZoneConverter _zone(Duration Function(int utcMs) offset) =>
    OffsetZoneConverter(offset);

/// Asia/Manila: UTC+8, no daylight saving.
OffsetZoneConverter manila() => _zone((_) => const Duration(hours: 8));

/// A fixed UTC offset.
OffsetZoneConverter fixedOffset(Duration offset) => _zone((_) => offset);

/// America/New_York: EST (-5) / EDT (-4). Daylight time runs from the second
/// Sunday of March 02:00 local to the first Sunday of November 02:00 local.
OffsetZoneConverter newYork() => _zone((utcMs) {
  final year = DateTime.fromMillisecondsSinceEpoch(utcMs, isUtc: true).year;
  final start = _utc(year, 3, _nthSunday(year, 3, 2), 7); // 02:00 EST
  final end = _utc(year, 11, _nthSunday(year, 11, 1), 6); // 02:00 EDT
  return utcMs >= start && utcMs < end
      ? const Duration(hours: -4)
      : const Duration(hours: -5);
});

/// Europe/London: GMT / BST (+1). Daylight time runs from the last Sunday of
/// March 01:00 UTC to the last Sunday of October 01:00 UTC.
OffsetZoneConverter london() => _zone((utcMs) {
  final year = DateTime.fromMillisecondsSinceEpoch(utcMs, isUtc: true).year;
  final start = _utc(year, 3, _lastSunday(year, 3), 1);
  final end = _utc(year, 10, _lastSunday(year, 10), 1);
  return utcMs >= start && utcMs < end
      ? const Duration(hours: 1)
      : Duration.zero;
});

/// Australia/Sydney (southern hemisphere): AEST (+10) / AEDT (+11). Daylight
/// time runs from the first Sunday of October 02:00 local to the first Sunday
/// of April 03:00 local, so it spans the new year.
OffsetZoneConverter sydney() => _zone((utcMs) {
  final year = DateTime.fromMillisecondsSinceEpoch(utcMs, isUtc: true).year;
  final end = _utc(year, 4, _nthSunday(year, 4, 1), 16) - _day; // 03:00 AEDT
  final start =
      _utc(year, 10, _nthSunday(year, 10, 1), 16) - _day; // 02:00 AEST
  return utcMs < end || utcMs >= start
      ? const Duration(hours: 11)
      : const Duration(hours: 10);
});
