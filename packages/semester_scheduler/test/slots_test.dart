import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:semester_scheduler/src/slots.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

const _sunday = 7;

int _h(int hour, [int minute = 0]) => hour * 60 + minute;

List<FreeSlot> _expand(
  ZoneConverter zone,
  CivilDate day,
  List<AvailabilityWindow> windows, {
  List<AvailabilityException> exceptions = const [],
  CivilDate? to,
  int? notBefore,
}) => expandFreeSlots(
  zone: zone,
  from: day,
  to: to ?? day,
  availability: windows,
  exceptions: exceptions,
  notBeforeUtcMs: notBefore,
);

AvailabilityWindow _window(
  int day,
  int start,
  int end, {
  bool enabled = true,
}) => AvailabilityWindow(
  dayOfWeek: day,
  startMinute: start,
  endMinute: end,
  enabled: enabled,
);

AvailabilityException _busy(CivilDate d, int start, int end) =>
    AvailabilityException(date: d, startMinute: start, endMinute: end);

/// (start, end) of the slots as UTC instants, for compact expectations.
List<(int, int)> _spans(List<FreeSlot> slots) => [
  for (final s in slots) (s.startUtcMs, s.endUtcMs),
];

void main() {
  group('ordinary days', () {
    final zone = manila();
    final monday = date(2026, 10, 12);

    test('a weekly window becomes one slot with real instants', () {
      final slots = _expand(zone, monday, [_window(1, _h(9), _h(12))]);
      expect(_spans(slots), [(utcMs(2026, 10, 12, 1), utcMs(2026, 10, 12, 4))]);
      expect(slots.single.minutes, 180);
      expect(slots.single.date, monday);
    });

    test('only enabled windows for that weekday count', () {
      final slots = _expand(zone, monday, [
        _window(1, _h(9), _h(10)),
        _window(1, _h(14), _h(15), enabled: false),
        _window(2, _h(9), _h(10)),
      ]);
      expect(slots, hasLength(1));
      expect(slots.single.minutes, 60);
    });

    test('a horizon walks every date and returns slots in order', () {
      final slots = _expand(zone, monday, [
        _window(1, _h(9), _h(10)),
        _window(3, _h(9), _h(10)),
      ], to: date(2026, 10, 25));
      expect(
        [for (final s in slots) s.date],
        [
          date(2026, 10, 12),
          date(2026, 10, 14),
          date(2026, 10, 19),
          date(2026, 10, 21),
        ],
      );
      expect([
        for (final s in slots) s.startUtcMs,
      ], [for (final s in slots) s.startUtcMs]..sort());
    });

    test('a horizon whose end precedes its start has no slots', () {
      expect(
        _expand(zone, monday, [_window(1, 0, 600)], to: date(2026, 10, 11)),
        isEmpty,
      );
    });

    test('no availability gives no slots', () {
      expect(_expand(zone, monday, const []), isEmpty);
    });

    test('overlapping and touching windows merge into one slot', () {
      final slots = _expand(zone, monday, [
        _window(1, _h(9), _h(12)),
        _window(1, _h(11), _h(13)),
        _window(1, _h(13), _h(14)),
        _window(1, _h(16), _h(17)),
      ]);
      expect([for (final s in slots) s.minutes], [300, 60]);
    });

    test('a zero-length window yields no slot', () {
      expect(_expand(zone, monday, [_window(1, _h(9), _h(9))]), isEmpty);
    });

    test('a full-day window runs to the next midnight', () {
      final slots = _expand(zone, monday, [_window(1, 0, 1440)]);
      expect(slots.single.minutes, 24 * 60);
      expect(
        slots.single.endUtcMs,
        utcMs(2026, 10, 12, 16),
      ); // 00:00 Tue Manila
    });

    test('a one-minute window survives', () {
      final slots = _expand(zone, monday, [_window(1, _h(9), _h(9, 1))]);
      expect(slots.single.minutes, 1);
    });
  });

  group('exceptions', () {
    final zone = manila();
    final monday = date(2026, 10, 12);
    final window = [_window(1, _h(9), _h(17))];

    test('split a window in two', () {
      final slots = _expand(
        zone,
        monday,
        window,
        exceptions: [_busy(monday, _h(12), _h(13))],
      );
      expect([for (final s in slots) s.minutes], [180, 240]);
      expect(slots.first.endUtcMs + 60 * 60000, slots.last.startUtcMs);
    });

    test('covering the whole window leaves nothing', () {
      final slots = _expand(
        zone,
        monday,
        window,
        exceptions: [_busy(monday, _h(8), _h(18))],
      );
      expect(slots, isEmpty);
    });

    test('covering exactly the window leaves nothing', () {
      expect(
        _expand(
          zone,
          monday,
          window,
          exceptions: [_busy(monday, _h(9), _h(17))],
        ),
        isEmpty,
      );
    });

    test('touching the window edges removes nothing', () {
      final slots = _expand(
        zone,
        monday,
        window,
        exceptions: [
          _busy(monday, _h(8), _h(9)),
          _busy(monday, _h(17), _h(18)),
        ],
      );
      expect([for (final s in slots) s.minutes], [480]);
    });

    test('trimming the start or the end shortens the slot', () {
      expect(
        _expand(
          zone,
          monday,
          window,
          exceptions: [_busy(monday, _h(8), _h(10))],
        ).single.minutes,
        420,
      );
      expect(
        _expand(
          zone,
          monday,
          window,
          exceptions: [_busy(monday, _h(16), _h(20))],
        ).single.minutes,
        420,
      );
    });

    test('several exceptions, some overlapping, are all subtracted', () {
      final slots = _expand(
        zone,
        monday,
        window,
        exceptions: [
          _busy(monday, _h(10), _h(11)),
          _busy(monday, _h(10, 30), _h(12)),
          _busy(monday, _h(15), _h(16)),
        ],
      );
      expect([for (final s in slots) s.minutes], [60, 180, 60]);
    });

    test('a zero-length exception removes nothing', () {
      final slots = _expand(
        zone,
        monday,
        window,
        exceptions: [_busy(monday, _h(12), _h(12))],
      );
      expect(slots.single.minutes, 480);
    });

    test('an exception on another date does not apply', () {
      final slots = _expand(
        zone,
        monday,
        window,
        exceptions: [_busy(date(2026, 10, 13), _h(9), _h(17))],
      );
      expect(slots.single.minutes, 480);
    });

    test('an exception applies only to its own date across a horizon', () {
      final slots = _expand(
        zone,
        monday,
        window,
        to: date(2026, 10, 19),
        exceptions: [_busy(monday, _h(9), _h(17))],
      );
      expect([for (final s in slots) s.date], [date(2026, 10, 19)]);
    });
  });

  group('not before now', () {
    final zone = manila();
    final monday = date(2026, 10, 12);
    final window = [_window(1, _h(9), _h(17))]; // 01:00Z-09:00Z

    test('a slot wholly in the past is dropped', () {
      expect(
        _expand(zone, monday, window, notBefore: utcMs(2026, 10, 12, 10)),
        isEmpty,
      );
    });

    test('a slot straddling now is cut at now', () {
      final slots = _expand(
        zone,
        monday,
        window,
        notBefore: utcMs(2026, 10, 12, 4), // 12:00 Manila
      );
      expect(_spans(slots), [(utcMs(2026, 10, 12, 4), utcMs(2026, 10, 12, 9))]);
    });

    test('a slot ending exactly at now is dropped', () {
      expect(
        _expand(zone, monday, window, notBefore: utcMs(2026, 10, 12, 9)),
        isEmpty,
      );
    });

    test('now exactly at the slot start keeps it whole', () {
      final slots = _expand(
        zone,
        monday,
        window,
        notBefore: utcMs(2026, 10, 12, 1),
      );
      expect(slots.single.minutes, 480);
    });

    test('now before the slot leaves it unchanged', () {
      final slots = _expand(
        zone,
        monday,
        window,
        notBefore: utcMs(2026, 10, 11),
      );
      expect(slots.single.minutes, 480);
    });
  });

  group('spring forward', () {
    final ny = newYork();
    final ldn = london();

    test('New York: a window across the gap is an hour shorter', () {
      // 01:00-05:00 civil is 4 h, but 02:00-03:00 does not exist.
      final slots = _expand(ny, date(2026, 3, 8), [
        _window(_sunday, _h(1), _h(5)),
      ]);
      expect(slots.single.minutes, 3 * 60);
      expect(slots.single.startUtcMs, utcMs(2026, 3, 8, 6)); // 01:00 EST
      expect(slots.single.endUtcMs, utcMs(2026, 3, 8, 9)); // 05:00 EDT
    });

    test('New York: a window wholly inside the gap collapses to nothing', () {
      expect(
        _expand(ny, date(2026, 3, 8), [_window(_sunday, _h(2, 15), _h(2, 45))]),
        isEmpty,
      );
    });

    test(
      'New York: a window starting in the gap starts at the first valid minute',
      () {
        final slots = _expand(ny, date(2026, 3, 8), [
          _window(_sunday, _h(2, 30), _h(3, 30)),
        ]);
        expect(_spans(slots), [
          (utcMs(2026, 3, 8, 7), utcMs(2026, 3, 8, 7, 30)),
        ]);
      },
    );

    test('New York: a window ending in the gap ends at the jump', () {
      final slots = _expand(ny, date(2026, 3, 8), [
        _window(_sunday, _h(1, 30), _h(2, 30)),
      ]);
      expect(_spans(slots), [(utcMs(2026, 3, 8, 6, 30), utcMs(2026, 3, 8, 7))]);
      expect(slots.single.minutes, 30);
    });

    test('New York: the whole day is 23 hours', () {
      final slots = _expand(ny, date(2026, 3, 8), [_window(_sunday, 0, 1440)]);
      expect(slots.single.minutes, 23 * 60);
    });

    test('New York: an exception inside the gap changes nothing', () {
      final slots = _expand(
        ny,
        date(2026, 3, 8),
        [_window(_sunday, _h(1), _h(5))],
        exceptions: [_busy(date(2026, 3, 8), _h(2, 10), _h(2, 50))],
      );
      expect(slots.fold<int>(0, (sum, s) => sum + s.minutes), 3 * 60);
    });

    test('London: a window across the gap and the whole day', () {
      final day = date(2026, 3, 29);
      final across = _expand(ldn, day, [_window(_sunday, _h(0, 30), _h(3))]);
      expect(across.single.minutes, 90); // 00:30 GMT to 03:00 BST = 02:00Z
      expect(
        _expand(ldn, day, [_window(_sunday, 0, 1440)]).single.minutes,
        23 * 60,
      );
      expect(
        _expand(ldn, day, [_window(_sunday, _h(1, 10), _h(1, 50))]),
        isEmpty,
      );
    });
  });

  group('fall back', () {
    final ny = newYork();
    final ldn = london();

    test('New York: a window across the overlap is an hour longer', () {
      final slots = _expand(ny, date(2026, 11, 1), [
        _window(_sunday, _h(0), _h(3)),
      ]);
      expect(slots.single.minutes, 4 * 60);
      expect(slots.single.startUtcMs, utcMs(2026, 11, 1, 4)); // 00:00 EDT
      expect(slots.single.endUtcMs, utcMs(2026, 11, 1, 8)); // 03:00 EST
    });

    test(
      'New York: a window inside the overlap uses the earlier occurrence',
      () {
        final slots = _expand(ny, date(2026, 11, 1), [
          _window(_sunday, _h(1, 30), _h(1, 45)),
        ]);
        expect(_spans(slots), [
          (utcMs(2026, 11, 1, 5, 30), utcMs(2026, 11, 1, 5, 45)),
        ]);
      },
    );

    test('New York: the whole day is 25 hours', () {
      final slots = _expand(ny, date(2026, 11, 1), [_window(_sunday, 0, 1440)]);
      expect(slots.single.minutes, 25 * 60);
    });

    test(
      'New York: an exception inside the overlap also covers the repeat',
      () {
        // 01:30-02:00 civil converts start to EDT and end to EST, so the busy
        // time is 01:30 EDT to 02:00 EST: the repeated hour is busy too.
        final slots = _expand(
          ny,
          date(2026, 11, 1),
          [_window(_sunday, _h(0), _h(3))],
          exceptions: [_busy(date(2026, 11, 1), _h(1, 30), _h(2))],
        );
        expect(_spans(slots), [
          (utcMs(2026, 11, 1, 4), utcMs(2026, 11, 1, 5, 30)),
          (utcMs(2026, 11, 1, 7), utcMs(2026, 11, 1, 8)),
        ]);
      },
    );

    test('London: a window across the overlap, and the whole day', () {
      final day = date(2026, 10, 25);
      expect(
        _expand(ldn, day, [_window(_sunday, _h(0), _h(3))]).single.minutes,
        4 * 60,
      );
      expect(
        _expand(ldn, day, [_window(_sunday, 0, 1440)]).single.minutes,
        25 * 60,
      );
      final inside = _expand(ldn, day, [
        _window(_sunday, _h(1, 15), _h(1, 45)),
      ]);
      expect(_spans(inside), [
        (utcMs(2026, 10, 25, 0, 15), utcMs(2026, 10, 25, 0, 45)),
      ]);
    });

    test('a slot cut at now inside the repeated hour keeps real minutes', () {
      // Now is the second 01:30 (EST); the window ends at 03:00 EST.
      final slots = _expand(ny, date(2026, 11, 1), [
        _window(_sunday, _h(0), _h(3)),
      ], notBefore: utcMs(2026, 11, 1, 6, 30));
      expect(slots.single.minutes, 90);
    });
  });

  group('range helpers', () {
    test('mergeRanges sorts, merges overlaps and touches, drops empties', () {
      expect(
        mergeRanges([
          (start: 60, end: 120),
          (start: 0, end: 30),
          (start: 30, end: 45),
          (start: 100, end: 100),
          (start: 110, end: 200),
        ]),
        [(start: 0, end: 45), (start: 60, end: 200)],
      );
    });

    test('subtractRanges handles an exception spanning two windows', () {
      expect(
        subtractRanges(
          [(start: 0, end: 60), (start: 120, end: 180)],
          [(start: 30, end: 150)],
        ),
        [(start: 0, end: 30), (start: 150, end: 180)],
      );
    });

    test('freeMinutesBetween counts only the overlap', () {
      final slots = [
        FreeSlot(date: date(2026, 1, 1), startUtcMs: 0, endUtcMs: 60 * 60000),
        FreeSlot(
          date: date(2026, 1, 1),
          startUtcMs: 120 * 60000,
          endUtcMs: 180 * 60000,
        ),
      ];
      expect(freeMinutesBetween(slots, 0, 180 * 60000), 120);
      expect(freeMinutesBetween(slots, 30 * 60000, 150 * 60000), 60);
      expect(freeMinutesBetween(slots, 60 * 60000, 120 * 60000), 0);
      expect(freeMinutesBetween(slots, 90 * 60000, 90 * 60000), 0);
    });
  });
}
