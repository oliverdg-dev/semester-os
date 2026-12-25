import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/dev/dev_tools.dart';
import 'package:semester_os/core/time/zone_converter.dart';

import '../../support/fake_zones.dart';

/// Lord Howe: +10:30, +11 from the first Sunday of October 02:00 to the first
/// Sunday of April 02:00 (2026 and 2027 instants written out).
OffsetZoneConverter _lordHowe() => OffsetZoneConverter((utcMs) {
  bool before(int y, int mo, int d, int h, int mi) =>
      utcMs < DateTime.utc(y, mo, d, h, mi).millisecondsSinceEpoch;
  final summer =
      before(2026, 4, 4, 15, 0) ||
      (!before(2026, 10, 3, 15, 30) && before(2027, 4, 3, 15, 0));
  return summer
      ? const Duration(hours: 11)
      : const Duration(hours: 10, minutes: 30);
});

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  group('devClockOffset', () {
    // Manila is UTC+8: local 2026-10-18 (a Sunday) 20:00 is 12:00 UTC.
    DateTime manilaSunday(int hour, int minute, [int s = 0, int ms = 0]) =>
        DateTime.utc(2026, 10, 18, hour - 8, minute, s, ms);
    Duration sunday(DateTime now, ZoneConverter zone) =>
        devClockOffset(DevClock.sunday, now, zone);

    test('Sunday 20:00: before it is today, from it on is next week', () {
      expect(
        sunday(manilaSunday(19, 59), manila()),
        const Duration(minutes: 1),
      );
      expect(
        sunday(manilaSunday(19, 59, 59, 999), manila()),
        const Duration(milliseconds: 1),
      );
      expect(sunday(manilaSunday(20, 0), manila()), const Duration(days: 7));
      expect(
        sunday(manilaSunday(20, 1), manila()),
        const Duration(days: 7) - const Duration(minutes: 1),
      );
    });

    test('Sunday 20:00 from a weekday, across the year end', () {
      // Thursday 31 December 2026 23:00 in Manila; Sunday is 3 January 2027.
      final now = DateTime.utc(2026, 12, 31, 15);
      expect(now.add(sunday(now, manila())), DateTime.utc(2027, 1, 3, 12));
      expect(
        now.add(devClockOffset(DevClock.oneDay, now, manila())),
        DateTime.utc(2027, 1, 1, 15),
      );
    });

    test('off is no offset; +1 and +3 days keep the seconds', () {
      final now = DateTime.utc(2026, 10, 12, 1, 0, 42, 7);
      expect(devClockOffset(DevClock.off, now, manila()), Duration.zero);
      expect(
        devClockOffset(DevClock.oneDay, now, manila()),
        const Duration(days: 1),
      );
      expect(
        devClockOffset(DevClock.threeDays, now, manila()),
        const Duration(days: 3),
      );
    });

    test('New York: the same wall time, 23 or 25 hours across a change', () {
      // Saturday 7 March 2026 09:00 EST; clocks go forward that night.
      final spring = DateTime.utc(2026, 3, 7, 14);
      expect(
        devClockOffset(DevClock.oneDay, spring, newYork()),
        const Duration(hours: 23),
      );
      expect(
        devClockOffset(DevClock.threeDays, spring, newYork()),
        const Duration(hours: 71),
      );
      // Sunday 8 March 20:00 EDT is 00:00 UTC on the 9th.
      expect(spring.add(sunday(spring, newYork())), DateTime.utc(2026, 3, 9));
      // Saturday 31 October 09:00 EDT; clocks go back that night.
      expect(
        devClockOffset(
          DevClock.oneDay,
          DateTime.utc(2026, 10, 31, 13),
          newYork(),
        ),
        const Duration(hours: 25),
      );
    });

    test('New York: a time the gap skips moves past it', () {
      // 02:30 EST on 7 March: 02:30 does not exist on the 8th, so 03:00 EDT.
      final now = DateTime.utc(2026, 3, 7, 7, 30);
      expect(
        now.add(devClockOffset(DevClock.oneDay, now, newYork())),
        DateTime.utc(2026, 3, 8, 7),
      );
    });

    test('Lord Howe: half an hour either way', () {
      // Saturday 3 October 2026 09:00 (+10:30).
      expect(
        devClockOffset(
          DevClock.oneDay,
          DateTime.utc(2026, 10, 2, 22, 30),
          _lordHowe(),
        ),
        const Duration(hours: 23, minutes: 30),
      );
      // Saturday 4 April 2026 09:00 (+11).
      final april = DateTime.utc(2026, 4, 3, 22);
      expect(
        devClockOffset(DevClock.oneDay, april, _lordHowe()),
        const Duration(hours: 24, minutes: 30),
      );
      // Sunday 5 April 20:00 (+10:30).
      expect(
        april.add(sunday(april, _lordHowe())),
        DateTime.utc(2026, 4, 5, 9, 30),
      );
    });
  });

  test('hasUserData: each table counts, deleted rows too', () async {
    for (final sql in [
      'INSERT INTO subjects (id, name, color_index, created_at, updated_at, '
          "deleted_at) VALUES ('s', 'S', 0, 1, 1, 2)",
      'INSERT INTO tasks (id, title, type, deadline_date, deadline_minute, '
          'estimated_minutes, created_at, updated_at) VALUES '
          "('t', 'T', 'other', '2026-10-20', 0, 30, 1, 1)",
      'INSERT INTO availability (id, day_of_week, start_minute, end_minute, '
          "created_at, updated_at) VALUES ('w', 1, 60, 120, 1, 1)",
      'INSERT INTO availability_exceptions (id, date, start_minute, '
          'end_minute, created_at, updated_at) VALUES '
          "('e', '2026-10-20', 60, 120, 1, 1)",
    ]) {
      final db = AppDatabase.memory();
      addTearDown(db.close);
      expect(await hasUserData(db), isFalse);
      await db.customStatement(sql);
      expect(await hasUserData(db), isTrue, reason: sql);
    }
  });
}
