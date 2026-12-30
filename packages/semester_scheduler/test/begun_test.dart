import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:semester_scheduler/src/busy.dart';
import 'package:semester_scheduler/src/effort.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

// Running, paused and set-aside sessions (SCHEDULING_ALGORITHM §2 "Begun
// sessions") and studied time toward the day's limit (§4).

/// Tue 13 Oct 2026 12:00 in Manila.
final _now = utcMs(2026, 10, 13, 4);
const _minute = 60000;

/// A 60 minute begun session ending [endsIn] minutes (and [ms]) after now.
ExistingSession _begun(
  SessionStatus status, {
  required int endsIn,
  int ms = 0,
  int studied = 10,
}) {
  final start = _now + endsIn * _minute + ms - 60 * _minute;
  return session(
    'b',
    'a',
    start: start,
    status: status,
    pinned: true,
    startedAt: start,
    accumulatedSeconds: studied * 60,
  );
}

/// The app's remaining effort of a 120 minute task with [studied] studied.
int _effort(ExistingSession s, {int studied = 10}) => effortToSchedule(
  task: task('a', effort: 120 - studied),
  sessions: [s],
  nowUtcMs: _now,
  horizonStart: date(2026, 10, 13),
  horizonEnd: date(2026, 10, 20),
  zone: sendableManila,
);

BusyTime _busy(List<ExistingSession> sessions, {int? now, ZoneConverter? z}) =>
    collectBusyTime(
      sessions: sessions,
      nowUtcMs: now ?? _now,
      horizonStart: date(2026, 1, 1),
      horizonEnd: date(2027, 12, 31),
      zone: z ?? sendableManila,
    );

Map<String, int> _days(ExistingSession s, {int? now, ZoneConverter? zone}) => {
  for (final e in _busy([s], now: now, z: zone).countedMinutes.entries)
    '${e.key.month}-${e.key.day}': e.value,
};

void main() {
  group('effort a begun session covers', () {
    for (final status in [SessionStatus.paused, SessionStatus.planned]) {
      group(status.name, () {
        for (final (name, endsIn, ms, left) in [
          ('a minute before its end', 1, 0, 60),
          ('a millisecond before its end', 0, 1, 60),
          ('at its end', 0, 0, 110),
          ('a minute after its end', -1, 0, 110),
        ]) {
          test(name, () {
            expect(_effort(_begun(status, endsIn: endsIn, ms: ms)), left);
          });
        }
      });
    }

    test('a running one covers the rest of its plan, past its end too', () {
      for (final endsIn in [30, 0, -1, -300]) {
        expect(
          _effort(_begun(SessionStatus.active, endsIn: endsIn)),
          60,
          reason: '$endsIn',
        );
      }
    });

    test('the running segment counts as studied', () {
      final s = session(
        'r',
        'a',
        start: _now - 25 * _minute,
        status: SessionStatus.active,
        segmentStartedAt: _now - 25 * _minute,
      );
      // 95 left of the task, 35 of them still in this session.
      expect(_effort(s, studied: 25), 60);
    });

    test('nothing studied, and studied past the plan', () {
      for (final status in [SessionStatus.active, SessionStatus.paused]) {
        expect(_effort(_begun(status, endsIn: 30, studied: 0), studied: 0), 60);
        expect(
          _effort(_begun(status, endsIn: 30, studied: 90), studied: 90),
          30,
          reason: 'never a negative cover',
        );
      }
    });

    test('plan() does not place the running session\'s work again', () {
      final result = plan(
        input(
          now: _now,
          tasks: [task('a', effort: 110)],
          sessions: [_begun(SessionStatus.active, endsIn: 50)],
          availability: weekly([1, 2, 3, 4, 5, 6, 7], 18 * 60, 21 * 60),
        ),
      );
      expect(
        result.sessions.fold(
          0,
          (sum, s) => sum + (s.endUtcMs - s.startUtcMs) ~/ _minute,
        ),
        60,
      );
      expect(result.unscheduled, isEmpty);
    });

    test('a paused one past its end holds no time', () {
      final busy = _busy([_begun(SessionStatus.paused, endsIn: -30)]);
      expect(busy.blocks.single.endUtcMs, _now - 30 * _minute);
    });
  });

  group('minutes a begun session counts on its day', () {
    for (final status in [SessionStatus.planned, SessionStatus.paused]) {
      test('${status.name}: planned while it covers, studied after', () {
        expect(_days(_begun(status, endsIn: 1)), {'10-13': 60});
        expect(_days(_begun(status, endsIn: 0)), {'10-13': 10});
        expect(_days(_begun(status, endsIn: -1)), {'10-13': 10});
        expect(_days(_begun(status, endsIn: -1, studied: 0)), isEmpty);
        expect(_days(_begun(status, endsIn: -1, studied: 90)), {'10-13': 90});
        expect(_days(_begun(status, endsIn: 30, studied: 90)), {'10-13': 90});
      });
    }

    test('skipped with studied time counts it, like completed', () {
      for (final status in [SessionStatus.skipped, SessionStatus.completed]) {
        final s = session(
          's',
          'a',
          start: _now - 120 * _minute,
          status: status,
          studied: 45,
        );
        expect(_days(s), {'10-13': 45}, reason: status.name);
      }
    });

    test('exactly at the limit is fine, one minute over is not', () {
      List<OverloadedDay> over(int studied) => plan(
        input(
          now: _now,
          sessions: [
            session(
              's',
              'a',
              start: _now - 180 * _minute,
              minutes: 180,
              status: SessionStatus.skipped,
              studied: studied,
            ),
          ],
          settings: defaultSettings(dailyLimit: 60),
        ),
      ).warnings.whereType<OverloadedDay>().toList();
      expect(over(60), isEmpty);
      expect(over(61).single.minutesOver, 1);
    });

    test('a skipped session leaves less room under the limit', () {
      final result = plan(
        input(
          now: _now,
          tasks: [task('a', effort: 600)],
          sessions: [
            session(
              's',
              'a',
              start: _now - 180 * _minute,
              minutes: 180,
              status: SessionStatus.skipped,
              studied: 90,
            ),
          ],
          availability: weekly([2], 18 * 60, 23 * 60),
          settings: defaultSettings(dailyLimit: 120),
          horizonEnd: date(2026, 10, 13),
        ),
      );
      expect(
        result.sessions.single.endUtcMs - result.sessions.single.startUtcMs,
        30 * _minute,
      );
    });

    // 23:30 local to 00:00 is 30 real minutes on both DST weekends; the rest
    // of the studied time falls on the next day.
    for (final (name, zoneName, start, days) in [
      (
        'across midnight',
        'Asia/Manila',
        civil(2026, 10, 13, 23, 30),
        {'10-13': 30, '10-14': 60},
      ),
      (
        'on the night clocks fall back',
        'America/New_York',
        civil(2026, 10, 31, 23, 30),
        {'10-31': 30, '11-1': 60},
      ),
      (
        'on the night clocks spring forward',
        'America/New_York',
        civil(2026, 3, 7, 23, 30),
        {'3-7': 30, '3-8': 60},
      ),
    ]) {
      test(name, () {
        final zone = tzZone(zoneName);
        final from = zone.toInstant(start);
        for (final status in [SessionStatus.skipped, SessionStatus.planned]) {
          final s = session(
            's',
            'a',
            start: from,
            minutes: 240,
            status: status,
            pinned: true,
            startedAt: from,
            accumulatedSeconds: 90 * 60,
            studied: status == SessionStatus.skipped ? 90 : null,
          );
          expect(
            _days(s, now: from + 300 * _minute, zone: zone),
            days,
            reason: status.name,
          );
        }
      });
    }

    test('a session that began before a DST change covers real minutes', () {
      final zone = tzZone('America/New_York');
      final start = zone.toInstant(civil(2026, 11, 1, 0, 30));
      // Three real hours later the wall clock reads 02:30.
      final now = start + 60 * _minute;
      final s = session(
        'p',
        'a',
        start: start,
        minutes: 180,
        status: SessionStatus.paused,
        startedAt: start,
        accumulatedSeconds: 3600,
      );
      expect(
        effortToSchedule(
          task: task('a', effort: 300),
          sessions: [s],
          nowUtcMs: now,
          horizonStart: date(2026, 11, 1),
          horizonEnd: date(2026, 11, 7),
          zone: zone,
        ),
        180,
      );
    });
  });
}
