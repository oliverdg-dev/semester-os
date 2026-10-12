import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/zone_converter.dart';

import '../../support/fake_zones.dart';

/// UTC epoch milliseconds for a UTC wall time.
int utcMs(int y, int mo, int d, [int h = 0, int mi = 0]) =>
    DateTime.utc(y, mo, d, h, mi).millisecondsSinceEpoch;

CivilDateTime civil(int y, int mo, int d, int h, int mi) =>
    CivilDateTime(CivilDate(y, mo, d), h * 60 + mi);

void main() {
  group('travel: Manila to New York', () {
    // What the database stores for "due 20 October, end of day".
    const storedDate = '2026-10-20';
    const storedMinute = 1439;

    CivilDateTime storedDeadline() =>
        CivilDateTime(CivilDate.parse(storedDate), storedMinute);

    test('a 23:59 deadline stays 23:59 local after the zone change', () {
      final inManila = manila().toInstant(storedDeadline());
      expect(inManila, utcMs(2026, 10, 20, 15, 59), reason: '23:59 at UTC+8');

      // The student lands in New York. The stored values are unchanged, so the
      // deadline now falls on 23:59 New York time (EDT, UTC-4).
      final ny = newYork();
      final inNewYork = ny.toInstant(storedDeadline());
      expect(inNewYork, utcMs(2026, 10, 21, 3, 59));
      expect(ny.fromInstant(inNewYork), civil(2026, 10, 20, 23, 59));
      expect(ny.fromInstant(inNewYork).minuteOfDay, 1439);
    });

    test('an instant stored in Manila would have moved, which is why the '
        'deadline is stored as civil values', () {
      final instantFromManila = manila().toInstant(storedDeadline());
      // Read in New York the same instant is 11:59, not 23:59.
      expect(
        newYork().fromInstant(instantFromManila),
        civil(2026, 10, 20, 11, 59),
      );
      expect(newYork().fromInstant(instantFromManila), isNot(storedDeadline()));
    });

    test('the same holds travelling the other way', () {
      final inNewYork = newYork().toInstant(storedDeadline());
      final inManila = manila().toInstant(storedDeadline());
      expect(manila().fromInstant(inManila), storedDeadline());
      expect(
        inNewYork - inManila,
        12 * 3600 * 1000,
        reason: '12 h apart (EDT)',
      );
    });

    test(
      'a deadline after New York falls back keeps 23:59 on the new offset',
      () {
        final deadline = civil(2026, 11, 3, 23, 59);
        final instant = newYork().toInstant(deadline);
        expect(instant, utcMs(2026, 11, 4, 4, 59), reason: 'EST is UTC-5');
        expect(newYork().fromInstant(instant), deadline);
      },
    );

    test('Manila never changes offset', () {
      for (final month in [1, 4, 7, 10]) {
        final c = civil(2026, month, 15, 23, 59);
        expect(manila().toInstant(c), utcMs(2026, month, 15, 15, 59));
      }
    });
  });

  group('DST rules (America/New_York)', () {
    final ny = newYork();

    test(
      'a time in the spring-forward gap moves to the first valid minute',
      () {
        // 2026-03-08: 02:00 EST jumps to 03:00 EDT.
        final instant = ny.toInstant(civil(2026, 3, 8, 2, 30));
        expect(instant, utcMs(2026, 3, 8, 7, 0));
        expect(ny.fromInstant(instant), civil(2026, 3, 8, 3, 0));
      },
    );

    test('every minute of the gap maps to 03:00, its edges do not', () {
      for (final minute in [0, 1, 59]) {
        expect(
          ny.fromInstant(ny.toInstant(civil(2026, 3, 8, 2, minute))),
          civil(2026, 3, 8, 3, 0),
          reason: '02:${minute.toString().padLeft(2, '0')}',
        );
      }
      expect(
        ny.fromInstant(ny.toInstant(civil(2026, 3, 8, 1, 59))),
        civil(2026, 3, 8, 1, 59),
        reason: 'just before the gap is untouched',
      );
      expect(
        ny.fromInstant(ny.toInstant(civil(2026, 3, 8, 3, 0))),
        civil(2026, 3, 8, 3, 0),
        reason: 'just after the gap is untouched',
      );
    });

    test('an ambiguous time on fall-back uses the earlier occurrence', () {
      // 2026-11-01: 02:00 EDT falls back to 01:00 EST, so 01:30 happens twice.
      final instant = ny.toInstant(civil(2026, 11, 1, 1, 30));
      expect(instant, utcMs(2026, 11, 1, 5, 30), reason: 'EDT (UTC-4)');
      expect(ny.fromInstant(instant), civil(2026, 11, 1, 1, 30));
      final later = utcMs(2026, 11, 1, 6, 30);
      expect(ny.fromInstant(later), civil(2026, 11, 1, 1, 30), reason: 'EST');
      expect(instant, lessThan(later));
    });

    test('times next to the overlap are unambiguous', () {
      expect(
        ny.toInstant(civil(2026, 11, 1, 0, 59)),
        utcMs(2026, 11, 1, 4, 59),
      );
      expect(ny.toInstant(civil(2026, 11, 1, 2, 0)), utcMs(2026, 11, 1, 7, 0));
    });

    test('durations are real elapsed time across the transitions', () {
      final springStart = ny.toInstant(civil(2026, 3, 8, 0, 0));
      final springEnd = ny.toInstant(civil(2026, 3, 9, 0, 0));
      expect(springEnd - springStart, 23 * 3600 * 1000, reason: '23-hour day');
      final fallStart = ny.toInstant(civil(2026, 11, 1, 0, 0));
      final fallEnd = ny.toInstant(civil(2026, 11, 2, 0, 0));
      expect(fallEnd - fallStart, 25 * 3600 * 1000, reason: '25-hour day');
    });

    test('midnight and the last minute convert on both DST days', () {
      expect(ny.toInstant(civil(2026, 3, 8, 23, 59)), utcMs(2026, 3, 9, 3, 59));
      expect(
        ny.toInstant(civil(2026, 11, 1, 23, 59)),
        utcMs(2026, 11, 2, 4, 59),
      );
    });
  });

  group('DST rules in other zones', () {
    test('London: gap 01:30 on 2026-03-29 moves to 02:00 BST', () {
      final z = london();
      final instant = z.toInstant(civil(2026, 3, 29, 1, 30));
      expect(instant, utcMs(2026, 3, 29, 1, 0));
      expect(z.fromInstant(instant), civil(2026, 3, 29, 2, 0));
    });

    test('London: 01:30 on 2026-10-25 is the earlier (BST) occurrence', () {
      final z = london();
      expect(
        z.toInstant(civil(2026, 10, 25, 1, 30)),
        utcMs(2026, 10, 25, 0, 30),
      );
    });

    test(
      'Sydney (southern hemisphere): gap 02:30 on 2026-10-04 moves to 03:00',
      () {
        final z = sydney();
        final instant = z.toInstant(civil(2026, 10, 4, 2, 30));
        expect(z.fromInstant(instant), civil(2026, 10, 4, 3, 0));
        expect(instant, utcMs(2026, 10, 3, 16, 0));
      },
    );

    test('Sydney: 02:30 on 2026-04-05 is the earlier (AEDT) occurrence', () {
      final z = sydney();
      final instant = z.toInstant(civil(2026, 4, 5, 2, 30));
      expect(instant, utcMs(2026, 4, 4, 15, 30), reason: 'AEDT is UTC+11');
    });

    test(
      'a half-hour gap (Lord Howe style, +10:30 to +11:00) moves forward',
      () {
        // Transition at 2026-10-03T15:30Z: 02:00 local (+10:30) becomes 02:30.
        final switchAt = utcMs(2026, 10, 3, 15, 30);
        final z = OffsetZoneConverter(
          (ms) => ms >= switchAt
              ? const Duration(hours: 11)
              : const Duration(hours: 10, minutes: 30),
        );
        final instant = z.toInstant(civil(2026, 10, 4, 2, 15));
        expect(instant, switchAt);
        expect(z.fromInstant(instant), civil(2026, 10, 4, 2, 30));
      },
    );
  });

  group('year boundaries and leap day', () {
    test('New Year: 23:59 on Dec 31 and 00:00 on Jan 1 round-trip', () {
      for (final zone in [manila(), newYork(), london(), sydney()]) {
        for (final c in [
          civil(2026, 12, 31, 23, 59),
          civil(2027, 1, 1, 0, 0),
        ]) {
          expect(zone.fromInstant(zone.toInstant(c)), c, reason: '$c');
        }
      }
    });

    test('an instant just before UTC midnight is next day in Manila', () {
      expect(
        manila().fromInstant(utcMs(2026, 12, 31, 16, 0)),
        civil(2027, 1, 1, 0, 0),
      );
    });

    test('leap day converts and an earlier zone shows the previous date', () {
      final c = civil(2028, 2, 29, 23, 59);
      final instant = manila().toInstant(c);
      expect(instant, utcMs(2028, 2, 29, 15, 59));
      expect(manila().fromInstant(instant), c);
      expect(newYork().fromInstant(instant), civil(2028, 2, 29, 10, 59));
    });

    test('minute bounds 0 and 1439 convert', () {
      final first = civil(2026, 10, 20, 0, 0);
      final last = civil(2026, 10, 20, 23, 59);
      expect(manila().toInstant(first), utcMs(2026, 10, 19, 16, 0));
      expect(manila().toInstant(last), utcMs(2026, 10, 20, 15, 59));
      expect(manila().fromInstant(manila().toInstant(first)), first);
    });

    test('fromInstant drops seconds', () {
      expect(
        manila().fromInstant(utcMs(2026, 10, 20, 15, 59) + 59999),
        civil(2026, 10, 20, 23, 59),
      );
    });

    test('negative offsets near midnight pick the right date', () {
      final z = fixedOffset(const Duration(hours: -11));
      expect(
        z.fromInstant(utcMs(2026, 10, 20, 10, 59)),
        civil(2026, 10, 19, 23, 59),
      );
      expect(
        z.toInstant(civil(2026, 10, 19, 23, 59)),
        utcMs(2026, 10, 20, 10, 59),
      );
    });
  });

  group('LocalZoneConverter', () {
    // The host zone is unknown, so these only assert zone-independent facts.
    test('noon in mid-July round-trips (no DST edge anywhere on Earth)', () {
      final z = LocalZoneConverter();
      final c = civil(2026, 7, 15, 12, 0);
      expect(z.fromInstant(z.toInstant(c)), c);
    });

    test('agrees with DateTime.toUtc for an unambiguous local time', () {
      final z = LocalZoneConverter();
      final c = civil(2026, 7, 15, 12, 0);
      expect(
        z.toInstant(c),
        DateTime(2026, 7, 15, 12).toUtc().millisecondsSinceEpoch,
      );
    });

    test('offsetAt matches the OS offset', () {
      final z = LocalZoneConverter();
      final ms = utcMs(2026, 7, 15, 12);
      expect(
        z.offsetAt(ms),
        DateTime.fromMillisecondsSinceEpoch(ms).timeZoneOffset,
      );
    });
  });
}
