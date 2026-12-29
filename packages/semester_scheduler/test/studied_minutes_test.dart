import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:semester_scheduler/src/busy.dart';
import 'package:semester_scheduler/src/zone_converter.dart'
    show instantOfMinute;
import 'package:test/test.dart';

import 'support/fixtures.dart';
import 'support/format.dart';

// A completed session counts its studied minutes toward the day, not the time
// it was left open or paused (SCHEDULING_ALGORITHM §4).

/// A completed session started at [start], [planned] minutes long on the plan,
/// finished [open] minutes after it started (null: no real times).
ExistingSession _done({
  required int start,
  int planned = 60,
  int? open = 60,
  int? studied,
  bool pinned = false,
  String key = 'done',
}) => session(
  key,
  'a',
  start: start,
  minutes: planned,
  status: SessionStatus.completed,
  pinned: pinned,
  startedAt: open == null ? null : start,
  endedAt: open == null ? null : start + open * 60000,
  studied: studied,
);

BusyTime _busy(List<ExistingSession> sessions, {ZoneConverter? zone}) =>
    collectBusyTime(
      sessions: sessions,
      nowUtcMs: manilaMs(12, 31, 0),
      horizonStart: date(2026, 1, 1),
      horizonEnd: date(2027, 12, 31),
      zone: zone ?? sendableManila,
    );

/// Counted minutes by 'MM-dd'.
Map<String, int> _days(ExistingSession s, {ZoneConverter? zone}) => {
  for (final e in _busy([s], zone: zone).countedMinutes.entries)
    '${e.key.month}-${e.key.day}': e.value,
};

void main() {
  group('the session left open overnight', () {
    // Tue 22 Dec 19:54 to Wed 23 Dec 17:54 Manila, 50 minutes studied.
    final left = _done(
      start: manilaMs(12, 22, 19, 54),
      open: 22 * 60,
      studied: 50,
    );
    final result = plan(
      input(
        now: manilaMs(12, 23, 17, 54),
        tasks: [task('a', effort: 60, deadline: civil(2026, 12, 23, 23, 59))],
        sessions: [left],
        availability: weekly([3], 18 * 60, 21 * 60),
        settings: defaultSettings(),
      ),
    );

    test('does not overload Wednesday and leaves its evening free', () {
      expect(result.warnings.whereType<OverloadedDay>(), isEmpty);
      // 17:54 end plus the 10 minute break.
      expect(
        [for (final s in result.sessions) fmt(s)],
        ['a 12-23 18:04-19:04'],
      );
    });

    test('counts 50 minutes on Tuesday and nothing on Wednesday', () {
      expect(_days(left), {'12-22': 50});
    });
  });

  final ten = manilaMs(10, 12, 10);

  group('what is counted', () {
    for (final (name, open, studied, expected) in [
      ('50 studied with a 90 minute pause', 140, 50, 50),
      ('more than the 30 minute interval', 30, 120, 120),
      ('exactly the interval', 60, 60, 60),
      ('null falls back to planned minutes', 140, null, 60),
    ]) {
      test(name, () {
        expect(_days(_done(start: ten, open: open, studied: studied)), {
          '10-12': expected,
        });
      });
    }

    test('0 counts nothing, but still blocks and counts as a session', () {
      final busy = _busy([_done(start: ten, open: 45, studied: 0)]);
      expect(busy.countedMinutes, isEmpty);
      expect(busy.counted, isEmpty);
      expect(busy.sessionsByTaskByDay, {
        date(2026, 10, 12): {'a': 1},
      });
      expect(busy.blocks.single.endUtcMs, ten + 45 * 60000);
    });

    test('the slot stays blocked with its break when 0 was studied', () {
      final result = plan(
        input(
          now: manilaMs(10, 12, 9),
          tasks: [task('a', effort: 60)],
          sessions: [_done(start: ten, open: 45, studied: 0)],
          availability: weekly([1], 10 * 60, 17 * 60),
        ),
      );
      expect(fmt(result.sessions.first), 'a 10-12 10:55-11:55');
    });

    test('no real times: planned start, studied minutes', () {
      expect(_days(_done(start: ten, open: null, studied: 25)), {'10-12': 25});
    });

    test('an empty interval (end raised to a later start) still counts', () {
      final busy = _busy([_done(start: ten, open: 0, studied: 30)]);
      expect(busy.countedMinutes, {date(2026, 10, 12): 30});
      expect(busy.blocks, isEmpty);
      expect(busy.sessionsByTaskByDay, isEmpty);
    });

    test('an end before the start is refused', () {
      expect(() => _done(start: ten, open: -1), throwsArgumentError);
    });

    test('skipped counts what was studied, nothing when none was recorded', () {
      ExistingSession skipped(int? studied) => session(
        's',
        'a',
        start: ten,
        status: SessionStatus.skipped,
        studied: studied,
      );
      expect(_busy([skipped(null)]).countedMinutes, isEmpty);
      expect(_busy([skipped(0)]).countedMinutes, isEmpty);
      expect(_busy([skipped(40)]).countedMinutes.values, [40]);
    });

    test(
      'negative studied minutes are refused, and it is part of equality',
      () {
        expect(() => _done(start: ten, studied: -1), throwsArgumentError);
        expect(_done(start: ten, studied: 0), _done(start: ten, studied: 0));
        expect(
          _done(start: ten, studied: 1),
          isNot(_done(start: ten, studied: 2)),
        );
        expect(_done(start: ten, studied: 0), isNot(_done(start: ten)));
      },
    );
  });

  group('across midnight', () {
    // 23:30, planned 60 minutes: the block ends 00:30.
    final late = manilaMs(10, 12, 23, 30);
    for (final (name, open, studied, expected) in [
      ('split at midnight', 60, 60, {'10-12': 30, '10-13': 30}),
      ('the rest stays on the last day', 60, 200, {'10-12': 30, '10-13': 170}),
      ('short study stays before midnight', 70, 20, {'10-12': 20}),
      ('ended before midnight', 20, 120, {'10-12': 120}),
      ('ended exactly at midnight', 30, 45, {'10-12': 45}),
      ('left open for days', 3000, 90, {'10-12': 30, '10-13': 60}),
    ]) {
      test(name, () {
        expect(
          _days(_done(start: late, open: open, studied: studied)),
          expected,
        );
      });
    }

    test('an interval over three days', () {
      // 30 planned hours from 12 Oct 22:00, ended 14 Oct 04:00.
      final s = _done(
        start: manilaMs(10, 12, 22),
        planned: 30 * 60,
        open: 30 * 60,
        studied: 30 * 60,
      );
      expect(_days(s), {'10-12': 120, '10-13': 1440, '10-14': 240});
    });
  });

  group('time zones', () {
    int local(ZoneConverter zone, int month, int day, int hour, int minute) =>
        instantOfMinute(zone, date(2027, month, day), hour * 60 + minute);

    for (final (name, month, day, planned, expected) in [
      // New York: 14 Mar 2027 has 23 hours, 7 Nov 2027 has 25.
      ('spring forward', 3, 13, 1440, {'3-13': 30, '3-14': 1380, '3-15': 30}),
      ('fall back', 11, 6, 1560, {'11-6': 30, '11-7': 1500, '11-8': 30}),
    ]) {
      test('$name (west of UTC)', () {
        final zone = newYork();
        final s = _done(
          start: local(zone, month, day, 23, 30),
          planned: planned,
          open: planned,
          studied: planned,
        );
        expect(_days(s, zone: zone), expected);
      });
    }

    test('the same instants split differently east and west of UTC', () {
      // 15:30 UTC: 23:30 in Manila, 11:30 in New York.
      final s = _done(start: utcMs(2026, 10, 12, 15, 30), studied: 60);
      expect(_days(s), {'10-12': 30, '10-13': 30});
      expect(_days(s, zone: newYork()), {'10-12': 60});
    });
  });

  group('daily limit', () {
    ScheduleResult run(List<ExistingSession> sessions) => plan(
      input(
        now: manilaMs(10, 12, 12),
        tasks: [task('a', effort: 0)],
        sessions: sessions,
      ),
    );

    test('exactly at it is not over, one minute more is', () {
      final at = run([_done(start: manilaMs(10, 12, 1), studied: 240)]);
      expect(at.warnings.whereType<OverloadedDay>(), isEmpty);
      final over = run([_done(start: manilaMs(10, 12, 1), studied: 241)]);
      expect(over.warnings.whereType<OverloadedDay>(), [
        OverloadedDay(date(2026, 10, 12), 1),
      ]);
    });

    test('a pinned session is over it only by the studied total', () {
      final pinned = session(
        'p',
        'a',
        start: manilaMs(10, 12, 18),
        pinned: true,
      );
      List<PinnedConflict> conflicts(int studied) =>
          run([
                _done(start: manilaMs(10, 12, 1), open: 600, studied: studied),
                pinned,
              ]).warnings
              .whereType<PinnedConflict>()
              .where((c) => c.kind == PinnedConflictKind.overDailyLimit)
              .toList();
      expect(conflicts(180), isEmpty);
      expect(conflicts(181), [
        PinnedConflict('p', PinnedConflictKind.overDailyLimit),
      ]);
    });
  });
}
