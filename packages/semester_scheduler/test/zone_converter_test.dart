import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:test/test.dart';
import 'package:timezone/timezone.dart' as tz;

import 'support/fixtures.dart';

const _minute = 60000;

/// Minutes between two instants.
int _minutesBetween(int from, int to) => (to - from) ~/ _minute;

void main() {
  // Every expectation below is a literal UTC instant, so the tests do not
  // depend on the host zone (they run under TZ=UTC, TZ=Asia/Manila and
  // TZ=America/New_York).
  group('America/New_York', () {
    final zone = newYork();

    test('spring forward 2026-03-08: 02:00-02:59 does not exist', () {
      // EST until 07:00Z, EDT after.
      expect(
        zone.toInstant(civil(2026, 3, 8, 1, 59)),
        utcMs(2026, 3, 8, 6, 59),
      );
      expect(zone.toInstant(civil(2026, 3, 8, 3)), utcMs(2026, 3, 8, 7));
      expect(zone.toInstant(civil(2026, 3, 8, 3, 1)), utcMs(2026, 3, 8, 7, 1));
    });

    test(
      'a nonexistent local time moves forward to the first valid minute',
      () {
        final firstValid = utcMs(2026, 3, 8, 7); // 03:00 EDT
        expect(zone.toInstant(civil(2026, 3, 8, 2)), firstValid);
        expect(zone.toInstant(civil(2026, 3, 8, 2, 30)), firstValid);
        expect(zone.toInstant(civil(2026, 3, 8, 2, 59)), firstValid);
      },
    );

    test(
      'fall back 2026-11-01: an ambiguous local time is the earlier one',
      () {
        // EDT until 06:00Z, EST after; 01:00-01:59 happens twice.
        expect(
          zone.toInstant(civil(2026, 11, 1, 0, 59)),
          utcMs(2026, 11, 1, 4, 59),
        );
        expect(
          zone.toInstant(civil(2026, 11, 1, 1)),
          utcMs(2026, 11, 1, 5),
        ); // EDT
        expect(
          zone.toInstant(civil(2026, 11, 1, 1, 30)),
          utcMs(2026, 11, 1, 5, 30),
        );
        expect(
          zone.toInstant(civil(2026, 11, 1, 1, 59)),
          utcMs(2026, 11, 1, 5, 59),
        );
        expect(
          zone.toInstant(civil(2026, 11, 1, 2)),
          utcMs(2026, 11, 1, 7),
        ); // EST
      },
    );

    test('both occurrences of an ambiguous minute show the same wall time', () {
      expect(
        zone.fromInstant(utcMs(2026, 11, 1, 5, 30)),
        civil(2026, 11, 1, 1, 30),
      );
      expect(
        zone.fromInstant(utcMs(2026, 11, 1, 6, 30)),
        civil(2026, 11, 1, 1, 30),
      );
    });

    test('the spring-forward day is 23 real hours, the fall-back day 25', () {
      int length(CivilDate d) => _minutesBetween(
        zone.toInstant(CivilDateTime(d, 0)),
        zone.toInstant(CivilDateTime(d.addDays(1), 0)),
      );
      expect(length(date(2026, 3, 8)), 23 * 60);
      expect(length(date(2026, 11, 1)), 25 * 60);
      expect(length(date(2026, 3, 7)), 24 * 60);
      expect(length(date(2026, 11, 2)), 24 * 60);
    });

    test('a duration across the gap is real elapsed time', () {
      // 01:30 EST to 03:30 EDT is 60 real minutes, not 120 civil minutes.
      final a = zone.toInstant(civil(2026, 3, 8, 1, 30));
      final b = zone.toInstant(civil(2026, 3, 8, 3, 30));
      expect(_minutesBetween(a, b), 60);
    });

    test('a duration across the overlap is real elapsed time', () {
      // 00:30 EDT to 03:30 EST is 4 real hours.
      final a = zone.toInstant(civil(2026, 11, 1, 0, 30));
      final b = zone.toInstant(civil(2026, 11, 1, 3, 30));
      expect(_minutesBetween(a, b), 4 * 60);
    });

    test('offsetAt reports the offset in effect', () {
      expect(
        zone.offsetAt(utcMs(2026, 3, 8, 6, 59)),
        const Duration(hours: -5),
      );
      expect(zone.offsetAt(utcMs(2026, 3, 8, 7)), const Duration(hours: -4));
      expect(
        zone.offsetAt(utcMs(2026, 11, 1, 5, 59)),
        const Duration(hours: -4),
      );
      expect(zone.offsetAt(utcMs(2026, 11, 1, 6)), const Duration(hours: -5));
    });
  });

  group('Europe/London', () {
    final zone = london();

    test('spring forward 2026-03-29: 01:00-01:59 does not exist', () {
      // GMT until 01:00Z, BST after.
      expect(
        zone.toInstant(civil(2026, 3, 29, 0, 59)),
        utcMs(2026, 3, 29, 0, 59),
      );
      final firstValid = utcMs(2026, 3, 29, 1); // 02:00 BST
      expect(zone.toInstant(civil(2026, 3, 29, 1)), firstValid);
      expect(zone.toInstant(civil(2026, 3, 29, 1, 30)), firstValid);
      expect(zone.toInstant(civil(2026, 3, 29, 1, 59)), firstValid);
      expect(zone.toInstant(civil(2026, 3, 29, 2)), firstValid);
      expect(
        zone.toInstant(civil(2026, 3, 29, 2, 1)),
        utcMs(2026, 3, 29, 1, 1),
      );
    });

    test(
      'fall back 2026-10-25: an ambiguous local time is the earlier one',
      () {
        // BST until 01:00Z, GMT after; 01:00-01:59 happens twice.
        expect(
          zone.toInstant(civil(2026, 10, 25, 0, 59)),
          utcMs(2026, 10, 24, 23, 59),
        );
        expect(
          zone.toInstant(civil(2026, 10, 25, 1)),
          utcMs(2026, 10, 25),
        ); // BST
        expect(
          zone.toInstant(civil(2026, 10, 25, 1, 30)),
          utcMs(2026, 10, 25, 0, 30),
        );
        expect(
          zone.toInstant(civil(2026, 10, 25, 2)),
          utcMs(2026, 10, 25, 2),
        ); // GMT
      },
    );

    test('the spring-forward day is 23 real hours, the fall-back day 25', () {
      int length(CivilDate d) => _minutesBetween(
        zone.toInstant(CivilDateTime(d, 0)),
        zone.toInstant(CivilDateTime(d.addDays(1), 0)),
      );
      expect(length(date(2026, 3, 29)), 23 * 60);
      expect(length(date(2026, 10, 25)), 25 * 60);
      expect(length(date(2026, 3, 28)), 24 * 60);
    });

    test('a duration across the gap and the overlap is real elapsed time', () {
      expect(
        _minutesBetween(
          zone.toInstant(civil(2026, 3, 29, 0, 30)),
          zone.toInstant(civil(2026, 3, 29, 2, 30)),
        ),
        60,
      );
      expect(
        _minutesBetween(
          zone.toInstant(civil(2026, 10, 25, 0, 30)),
          zone.toInstant(civil(2026, 10, 25, 2, 30)),
        ),
        3 * 60,
      );
    });
  });

  group('Asia/Manila (no DST)', () {
    final zone = manila();

    test('is a constant UTC+8 and every day is 24 hours', () {
      expect(zone.toInstant(civil(2026, 10, 13, 9)), utcMs(2026, 10, 13, 1));
      expect(zone.toInstant(civil(2026, 10, 13)), utcMs(2026, 10, 12, 16));
      expect(zone.fromInstant(utcMs(2026, 10, 13, 16)), civil(2026, 10, 14));
      expect(
        _minutesBetween(
          zone.toInstant(civil(2026, 3, 8)),
          zone.toInstant(civil(2026, 3, 9)),
        ),
        24 * 60,
      );
    });
  });

  group('instants round-trip through every minute around each transition', () {
    // Brute force, independent of toInstant: list the wall time of every
    // minute in a three-day window, then derive what toInstant must answer.
    void sweep(
      String name,
      ZoneConverter zone,
      CivilDate transitionDay, {
      required bool springForward,
    }) {
      test('$name $transitionDay', () {
        final from = zone.toInstant(
          CivilDateTime(transitionDay.addDays(-1), 0),
        );
        final to = zone.toInstant(CivilDateTime(transitionDay.addDays(2), 0));
        final byCivil = <CivilDateTime, List<int>>{};
        final walls = <int, CivilDateTime>{};
        for (var i = from; i < to; i += _minute) {
          final wall = zone.fromInstant(i);
          walls[i] = wall;
          (byCivil[wall] ??= []).add(i);
        }

        var gaps = 0;
        var overlaps = 0;
        for (var d = -1; d <= 1; d++) {
          final day = transitionDay.addDays(d);
          for (var m = 0; m < 1440; m++) {
            final c = CivilDateTime(day, m);
            final got = zone.toInstant(c);
            final candidates = byCivil[c];
            if (candidates != null) {
              expect(got, candidates.first, reason: '$c earliest occurrence');
              if (candidates.length > 1) overlaps++;
            } else {
              gaps++;
              // The first valid minute after the gap.
              final next = byCivil.entries
                  .where((e) => e.key.compareTo(c) > 0)
                  .map((e) => e.key)
                  .reduce((a, b) => a.compareTo(b) < 0 ? a : b);
              expect(got, byCivil[next]!.first, reason: '$c moves forward');
              expect(zone.fromInstant(got), next);
            }
          }
        }
        // One hour is missing in spring and one hour repeats in autumn.
        expect(gaps, springForward ? 60 : 0);
        expect(overlaps, springForward ? 0 : 60);
      });
    }

    sweep('New York spring', newYork(), date(2026, 3, 8), springForward: true);
    sweep('New York fall', newYork(), date(2026, 11, 1), springForward: false);
    sweep('London spring', london(), date(2026, 3, 29), springForward: true);
    sweep('London fall', london(), date(2026, 10, 25), springForward: false);

    test('matches package:timezone wherever a local time is unambiguous', () {
      final zone = newYork(); // also initializes the timezone database
      final location = tz.getLocation('America/New_York');
      for (var m = 0; m < 1440 * 3; m += 7) {
        final day = date(2026, 3, 7).addDays(m ~/ 1440);
        final c = CivilDateTime(day, m % 1440);
        final expected = tz.TZDateTime(
          location,
          day.year,
          day.month,
          day.day,
          c.minuteOfDay ~/ 60,
          c.minuteOfDay % 60,
        );
        // Skip the gap, where package:timezone and the spec differ on purpose.
        final inGap =
            day == date(2026, 3, 8) &&
            c.minuteOfDay >= 120 &&
            c.minuteOfDay < 180;
        if (inGap) continue;
        expect(
          zone.toInstant(c),
          expected.millisecondsSinceEpoch,
          reason: '$c',
        );
      }
    });
  });
}
