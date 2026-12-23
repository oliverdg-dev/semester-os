import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:semester_scheduler/src/horizon.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

const _config = SchedulerConfig();

// Tuesday 2026-10-13 12:00 in Manila (UTC+8) = 04:00Z.
final _now = utcMs(2026, 10, 13, 4);
final _today = date(2026, 10, 13);

Horizon _horizon(
  List<PlanTask> tasks, {
  ZoneConverter? zone,
  int? now,
  CivilDate? start,
  CivilDate? end,
  SchedulerConfig config = _config,
  List<ExistingSession> sessions = const [],
}) => resolveHorizon(
  zone: zone ?? sendableManila,
  nowUtcMs: now ?? _now,
  tasks: tasks,
  sessions: sessions,
  config: config,
  explicitStart: start,
  explicitEnd: end,
);

PlanTask _due(String key, CivilDate d) =>
    task(key, deadline: CivilDateTime.endOfDay(d));

void main() {
  group('upcoming sessions a plan may replace keep the horizon open', () {
    ExistingSession at(
      int days, {
      bool pinned = false,
      bool adHoc = false,
      SessionStatus status = SessionStatus.planned,
    }) => session(
      's$days',
      'a',
      start: utcMs(2026, 10, 13 + days, 10),
      pinned: pinned,
      adHoc: adHoc,
      status: status,
    );

    test('the latest one sets the end', () {
      final h = _horizon(const [], sessions: [at(12), at(9)]);
      expect(h.end, _today.addDays(12));
    });

    test('pinned, ad-hoc, finished and past ones do not', () {
      final h = _horizon(
        const [],
        sessions: [
          at(12, pinned: true),
          at(13, adHoc: true),
          at(14, status: SessionStatus.completed),
          at(-1),
        ],
      );
      expect(h.end, _today.addDays(6));
    });

    test('a session on today + 55 is reached, one on today + 56 capped', () {
      expect(_horizon(const [], sessions: [at(54)]).end, _today.addDays(54));
      expect(_horizon(const [], sessions: [at(55)]).end, _today.addDays(55));
      expect(_horizon(const [], sessions: [at(56)]).end, _today.addDays(55));
    });

    test('the cap still holds, and an explicit end wins', () {
      expect(_horizon(const [], sessions: [at(90)]).end, _today.addDays(55));
      expect(
        _horizon(const [], sessions: [at(12)], end: _today.addDays(6)).end,
        _today.addDays(6),
      );
    });
  });

  group('default horizon', () {
    test('with no tasks it is today through today + 6', () {
      final h = _horizon(const []);
      expect(h.start, _today);
      expect(h.end, _today.addDays(6));
      expect(h.days, 7);
    });

    test('a deadline inside the first week still gives today + 6', () {
      expect(_horizon([_due('a', _today.addDays(3))]).end, _today.addDays(6));
    });

    test('a deadline today gives today + 6', () {
      expect(_horizon([_due('a', _today)]).end, _today.addDays(6));
    });

    test('a later deadline extends the horizon to the latest deadline', () {
      final h = _horizon([
        _due('a', _today.addDays(10)),
        _due('b', _today.addDays(30)),
        _due('c', _today.addDays(2)),
      ]);
      expect(h.end, _today.addDays(30));
    });

    test('a deadline exactly on the cap is kept', () {
      expect(_horizon([_due('a', _today.addDays(55))]).end, _today.addDays(55));
    });

    test('a deadline beyond the 55-day cap is capped', () {
      expect(_horizon([_due('a', _today.addDays(56))]).end, _today.addDays(55));
      expect(
        _horizon([_due('a', _today.addDays(400))]).end,
        _today.addDays(55),
      );
    });

    test('the cap comes from the configuration', () {
      final h = _horizon([
        _due('a', _today.addDays(100)),
      ], config: const SchedulerConfig(defaultHorizonCapDays: 20));
      expect(h.end, _today.addDays(20));
    });

    test('all-overdue tasks give today + 6, not a horizon in the past', () {
      final h = _horizon([
        _due('a', _today.addDays(-3)),
        _due('b', _today.addDays(-30)),
      ]);
      expect(h.start, _today);
      expect(h.end, _today.addDays(6));
    });

    test('an overdue task does not shorten a horizon set by a later one', () {
      final h = _horizon([
        _due('a', _today.addDays(-3)),
        _due('b', _today.addDays(12)),
      ]);
      expect(h.end, _today.addDays(12));
    });

    test('today is the civil date in the given zone', () {
      // 2026-10-13 17:00Z is 01:00 on the 14th in Manila, 13:00 on the 13th in
      // New York.
      final now = utcMs(2026, 10, 13, 17);
      expect(_horizon(const [], now: now).start, date(2026, 10, 14));
      expect(_horizon(const [], now: now, zone: newYork()).start, _today);
    });

    test('month and year boundaries are handled', () {
      final now = utcMs(2026, 12, 28, 4);
      final h = _horizon(const [], now: now);
      expect(h.end, date(2027, 1, 3));
    });
  });

  group('explicit horizon', () {
    test('plan this week is honored as given', () {
      final h = _horizon(
        [_due('a', _today.addDays(40))],
        start: _today,
        end: _today.addDays(6),
      );
      expect(h.start, _today);
      expect(h.end, _today.addDays(6));
    });

    test('an explicit end beyond the cap is not capped', () {
      final h = _horizon(const [], end: _today.addDays(80));
      expect(h.end, _today.addDays(80));
    });

    test('an explicit start replaces today', () {
      final h = _horizon(const [], start: _today.addDays(7));
      expect(h.start, _today.addDays(7));
      expect(h.end, _today.addDays(7)); // default end is before: one day
    });

    test('an explicit one-day horizon is one day', () {
      final h = _horizon(const [], start: _today, end: _today);
      expect(h.days, 1);
    });
  });

  group('rounding now up', () {
    int m(int hour, int minute, [int second = 0, int ms = 0]) =>
        utcMs(2026, 10, 13, hour, minute) + second * 1000 + ms;

    test('11:57 becomes 12:00', () {
      expect(roundUpToMinutes(m(11, 57), 5), m(12, 0));
    });

    test('exactly 12:00 stays put', () {
      expect(roundUpToMinutes(m(12, 0), 5), m(12, 0));
    });

    test('a value already on a multiple of 5 stays put', () {
      expect(roundUpToMinutes(m(12, 35), 5), m(12, 35));
    });

    test('12:00 plus a millisecond or a second goes to 12:05', () {
      expect(roundUpToMinutes(m(12, 0, 0, 1), 5), m(12, 5));
      expect(roundUpToMinutes(m(12, 0, 20), 5), m(12, 5));
    });

    test('11:59:59.999 becomes 12:00; 12:01 becomes 12:05', () {
      expect(roundUpToMinutes(m(11, 59, 59, 999), 5), m(12, 0));
      expect(roundUpToMinutes(m(12, 1), 5), m(12, 5));
    });

    test('rounding crosses the hour and the day', () {
      expect(roundUpToMinutes(m(23, 58), 5), utcMs(2026, 10, 14));
    });

    test('the step comes from the configuration', () {
      expect(roundUpToMinutes(m(11, 57), 15), m(12, 0));
      expect(roundUpToMinutes(m(12, 1), 15), m(12, 15));
      expect(roundUpToMinutes(m(12, 1), 1), m(12, 1));
    });
  });

  group('no session before now (through plan)', () {
    // Window 09:00-17:00 Manila on the 13th; one-day horizon so capacity is
    // exactly the free time left today (the daily limit is lifted so that only
    // the slots decide).
    SchedulerInput at(int now) => input(
      now: now,
      settings: defaultSettings(dailyLimit: 24 * 60),
      availability: weekly([2], 9 * 60, 17 * 60),
      horizonStart: _today,
      horizonEnd: _today,
    );
    int manilaNow(int hour, int minute, [int second = 0]) =>
        utcMs(2026, 10, 13, hour - 8, minute) + second * 1000;

    test('now 11:57 starts planning at 12:00', () {
      final result = plan(at(manilaNow(11, 57)));
      expect(result.earliestStartUtcMs, manilaNow(12, 0));
      expect(result.capacity.availableMinutes, 5 * 60);
    });

    test('now exactly 12:00 starts at 12:00', () {
      final result = plan(at(manilaNow(12, 0)));
      expect(result.earliestStartUtcMs, manilaNow(12, 0));
      expect(result.capacity.availableMinutes, 5 * 60);
    });

    test('now 12:00:20 starts at 12:05', () {
      final result = plan(at(manilaNow(12, 0, 20)));
      expect(result.earliestStartUtcMs, manilaNow(12, 5));
      expect(result.capacity.availableMinutes, 5 * 60 - 5);
    });

    test('now before the window leaves the whole window', () {
      expect(plan(at(manilaNow(7, 1))).capacity.availableMinutes, 8 * 60);
    });

    test('now exactly at the window start leaves the whole window', () {
      expect(plan(at(manilaNow(9, 0))).capacity.availableMinutes, 8 * 60);
    });

    test('now after the window leaves nothing', () {
      expect(plan(at(manilaNow(17, 0))).capacity.availableMinutes, 0);
      expect(plan(at(manilaNow(16, 58))).capacity.availableMinutes, 0);
      expect(plan(at(manilaNow(20, 0))).capacity.availableMinutes, 0);
    });

    test('the horizon start before today never creates past slots', () {
      final result = plan(
        input(
          now: manilaNow(12, 0),
          settings: defaultSettings(dailyLimit: 24 * 60),
          availability: weekly([1, 2], 9 * 60, 17 * 60),
          horizonStart: _today.addDays(-1),
          horizonEnd: _today,
        ),
      );
      expect(result.capacity.availableMinutes, 5 * 60);
    });
  });

  group('all overdue (through plan)', () {
    test('plans today through today + 6 and flags every task as overdue', () {
      final result = plan(
        input(
          now: _now,
          tasks: [
            task('late-2', deadline: civil(2026, 10, 10, 12), effort: 60),
            task('late-1', deadline: civil(2026, 10, 12, 9), effort: 90),
            task('late-3', deadline: civil(2026, 10, 12, 9), effort: 30),
          ],
          availability: weekly([1, 2, 3, 4, 5], 9 * 60, 17 * 60),
        ),
      );
      expect(result.horizonStart, _today);
      expect(result.horizonEnd, _today.addDays(6));
      expect(result.warnings.whereType<TaskOverdue>(), [
        const TaskOverdue('late-2'),
        const TaskOverdue('late-1'),
        const TaskOverdue('late-3'),
      ]);
      expect(result.capacity.requiredMinutes, 180);
      // Overdue work is placed in the earliest free slots, so all of it fits.
      expect(result.unscheduled, isEmpty);
      expect(
        result.sessions.fold<int>(
          0,
          (sum, s) => sum + (s.endUtcMs - s.startUtcMs) ~/ 60000,
        ),
        180,
      );
    });

    test('a deadline later today is not overdue; one minute ago is', () {
      final result = plan(
        input(
          now: _now,
          tasks: [
            task('later', deadline: civil(2026, 10, 13, 12, 1)),
            task('now', deadline: civil(2026, 10, 13, 12, 0)),
            task('past', deadline: civil(2026, 10, 13, 11, 59)),
          ],
          availability: weekly([2], 9 * 60, 17 * 60),
        ),
      );
      // Deadline exactly now is not before now: not overdue.
      expect(result.warnings.whereType<TaskOverdue>(), [
        const TaskOverdue('past'),
      ]);
    });

    test('with no tasks the horizon is today through today + 6', () {
      final result = plan(input(now: _now));
      expect(result.horizonStart, _today);
      expect(result.horizonEnd, _today.addDays(6));
      expect(result.sessions, isEmpty);
      expect(result.unscheduled, isEmpty);
      expect(result.warnings, isEmpty);
      expect(result.capacity.requiredMinutes, 0);
    });
  });
}
