import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:semester_scheduler/src/effort.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';
import 'support/format.dart' hide manilaMs;

// Now is 2026-10-13 12:00 in Manila (UTC+8) = 04:00Z. The default horizon is
// 2026-10-13 .. 2026-10-19.
final _now = utcMs(2026, 10, 13, 4);
final _horizonStart = date(2026, 10, 13);
final _horizonEnd = date(2026, 10, 19);

/// Manila wall time to UTC ms (Manila is UTC+8).
int _manila(int month, int day, int hour, [int minute = 0]) =>
    utcMs(2026, month, day, hour - 8, minute);

int _effort(
  PlanTask t,
  List<ExistingSession> sessions, {
  int? now,
  CivilDate? start,
  CivilDate? end,
}) => effortToSchedule(
  task: t,
  sessions: sessions,
  nowUtcMs: now ?? _now,
  horizonStart: start ?? _horizonStart,
  horizonEnd: end ?? _horizonEnd,
  zone: sendableManila,
);

void main() {
  final t = task('a', effort: 300);

  group('effortToSchedule', () {
    test('with no sessions it is the remaining effort', () {
      expect(_effort(t, const []), 300);
    });

    test('a pinned session ahead of now is subtracted', () {
      final s = session('p', 'a', start: _manila(10, 14, 9), pinned: true);
      expect(_effort(t, [s]), 240);
    });

    test('a pinned session beyond the horizon is subtracted too', () {
      final s = session('p', 'a', start: _manila(11, 20, 9), pinned: true);
      expect(_effort(t, [s]), 240);
    });

    test('a pinned session starting exactly now is subtracted', () {
      final s = session('p', 'a', start: _now, pinned: true);
      expect(_effort(t, [s]), 240);
    });

    test('a missed pinned session (started before now) is not subtracted', () {
      final missed = session('p', 'a', start: _now - 1, pinned: true);
      expect(_effort(t, [missed]), 300);
      final yesterday = session(
        'q',
        'a',
        start: _manila(10, 12, 9),
        pinned: true,
      );
      expect(_effort(t, [yesterday]), 300);
    });

    test(
      'an unpinned session inside the horizon is replaced, not subtracted',
      () {
        final s = session('u', 'a', start: _manila(10, 15, 9));
        expect(_effort(t, [s]), 300);
      },
    );

    test('an unpinned session after the horizon is subtracted', () {
      final s = session('u', 'a', start: _manila(10, 21, 9));
      expect(_effort(t, [s]), 240);
    });

    test('an unpinned session before a later horizon start is subtracted', () {
      // A run for next week: this week's still-future session stays as it is.
      final s = session('u', 'a', start: _manila(10, 15, 9));
      expect(
        _effort(t, [s], start: date(2026, 10, 20), end: date(2026, 10, 26)),
        240,
      );
    });

    test('an unpinned session in the past is missed work, not subtracted', () {
      final s = session('u', 'a', start: _manila(10, 13, 9)); // 09:00 < 12:00
      expect(_effort(t, [s]), 300);
      final lastWeek = session('v', 'a', start: _manila(10, 5, 9));
      expect(_effort(t, [lastWeek]), 300);
    });

    test('the horizon boundary follows the civil date in the zone', () {
      // 23:59 Manila on the last day is inside; 00:00 the next day is outside.
      final inside = session('i', 'a', start: _manila(10, 19, 23, 59));
      final outside = session('o', 'a', start: _manila(10, 20, 0));
      expect(_effort(t, [inside]), 300);
      expect(_effort(t, [outside]), 240);
      // The first day: now is 12:00 on it, so check the horizon's last edge only.
    });

    test('only planned sessions count', () {
      for (final status in [
        SessionStatus.active,
        SessionStatus.paused,
        SessionStatus.completed,
        SessionStatus.skipped,
      ]) {
        final s = session(
          'x',
          'a',
          start: _manila(10, 25, 9),
          status: status,
          pinned: true,
        );
        expect(_effort(t, [s]), 300, reason: status.name);
      }
    });

    test('sessions of other tasks are ignored', () {
      final s = session('p', 'b', start: _manila(10, 14, 9), pinned: true);
      expect(_effort(t, [s]), 300);
    });

    test('several sessions add up', () {
      final sessions = [
        session('p1', 'a', start: _manila(10, 14, 9), pinned: true),
        session(
          'p2',
          'a',
          start: _manila(10, 15, 9),
          pinned: true,
          minutes: 30,
        ),
        session('u1', 'a', start: _manila(11, 2, 9), minutes: 45),
        session('u2', 'a', start: _manila(10, 16, 9)), // inside: replaced
      ];
      expect(_effort(t, sessions), 300 - 60 - 30 - 45);
    });

    // A parked session: pinned, 60 minutes, 10 of them studied. The app has
    // already taken the 10 out of remainingEffort.
    ExistingSession parked(
      String key, {
      required int start,
      int accumulatedSeconds = 600,
      int? startedAt,
    }) => session(
      key,
      'a',
      start: start,
      pinned: true,
      accumulatedSeconds: accumulatedSeconds,
      startedAt: startedAt,
    );
    const minute = 60000;

    test('a begun session ahead covers the minutes not yet studied', () {
      expect(_effort(t, [parked('p', start: _manila(10, 14, 9))]), 250);
      expect(_effort(t, [parked('p', start: _now)]), 250);
    });

    test('a begun session in progress covers the same, not less for the time '
        'that passed', () {
      expect(_effort(t, [parked('p', start: _now - 45 * minute)]), 250);
    });

    test('a begun session covers nothing once it has ended', () {
      for (final (end, left) in [
        (_now - minute, 300),
        (_now, 300),
        (_now + minute, 250),
      ]) {
        final s = parked('p', start: end - 60 * minute);
        expect(_effort(t, [s]), left, reason: 'ends ${end - _now} ms from now');
      }
    });

    test('started with nothing studied follows the same end rule', () {
      final ahead = parked(
        'p',
        start: _manila(10, 14, 9),
        accumulatedSeconds: 0,
        startedAt: _now,
      );
      expect(_effort(t, [ahead]), 240);
      final ended = parked(
        'q',
        start: _manila(10, 1, 9),
        accumulatedSeconds: 0,
        startedAt: _manila(10, 1, 9),
      );
      expect(_effort(t, [ended]), 300);
    });

    test('several parked sessions: only those with time ahead count', () {
      final sessions = [
        parked('old1', start: _manila(10, 12, 9)),
        parked('old2', start: _manila(10, 12, 10)),
        parked('next1', start: _manila(10, 14, 9)),
        parked('next2', start: _manila(10, 15, 9)),
      ];
      expect(_effort(t, sessions), 300 - 50 - 50);
    });

    test('studied beyond the planned length covers nothing, never a negative '
        'amount', () {
      final over = parked(
        'o',
        start: _manila(10, 14, 9),
        accumulatedSeconds: 7200,
      );
      expect(_effort(t, [over]), 300);
    });

    test('completed sessions beside parked ones are not subtracted again', () {
      final sessions = [
        session(
          'c',
          'a',
          start: _manila(10, 14, 11),
          status: SessionStatus.completed,
        ),
        parked('old', start: _manila(10, 12, 9)),
        parked('next', start: _manila(10, 14, 9)),
      ];
      expect(_effort(t, sessions), 250);
    });

    test('effort exactly consumed leaves zero', () {
      final sessions = [
        session(
          'p1',
          'a',
          start: _manila(10, 14, 9),
          pinned: true,
          minutes: 200,
        ),
        session(
          'p2',
          'a',
          start: _manila(10, 15, 9),
          pinned: true,
          minutes: 100,
        ),
      ];
      expect(_effort(t, sessions), 0);
    });

    test('effort over-consumed is never negative', () {
      final sessions = [
        session(
          'p1',
          'a',
          start: _manila(10, 14, 9),
          pinned: true,
          minutes: 400,
        ),
        session('u1', 'a', start: _manila(11, 2, 9), minutes: 60),
      ];
      expect(_effort(t, sessions), 0);
    });

    test('a task with nothing remaining has nothing to schedule', () {
      expect(_effort(task('a', effort: 0), const []), 0);
    });

    test('a zero-length pinned session subtracts nothing', () {
      final s = session(
        'p',
        'a',
        start: _manila(10, 14, 9),
        pinned: true,
        minutes: 0,
      );
      expect(_effort(t, [s]), 300);
    });

    test('a sub-minute remainder in a session is not counted as a minute', () {
      final s = ExistingSession(
        key: 'p',
        taskKey: 'a',
        plannedStartUtcMs: _manila(10, 14, 9),
        plannedEndUtcMs: _manila(10, 14, 10) + 59999,
        status: SessionStatus.planned,
        isPinned: true,
      );
      expect(_effort(t, [s]), 240);
    });
  });

  group('effort through plan()', () {
    test('a one-week run over an existing 8-week plan schedules only the '
        'unallocated minutes', () {
      // A 960-minute task, fully planned: two 60-minute sessions a week for 8
      // weeks starting 2026-10-13. One of them (week 3) is pinned.
      final big = task(
        'big',
        effort: 960,
        deadline: civil(2026, 12, 8, 23, 59),
      );
      final sessions = <ExistingSession>[];
      for (var week = 0; week < 8; week++) {
        for (final dayOffset in [0, 3]) {
          final day = date(2026, 10, 14).addDays(week * 7 + dayOffset);
          sessions.add(
            session(
              'w$week-$dayOffset',
              'big',
              start: _manila(day.month, day.day, 18),
              pinned: week == 2 && dayOffset == 0,
            ),
          );
        }
      }
      expect(sessions, hasLength(16));

      // Plan this week: today..today+6.
      final result = plan(
        input(
          now: _now,
          tasks: [big],
          sessions: sessions,
          availability: weekly([1, 2, 3, 4, 5, 6, 7], 9 * 60, 17 * 60),
          horizonStart: _horizonStart,
          horizonEnd: _horizonEnd,
        ),
      );

      // Week 0 (inside the horizon, 2 sessions, 120 min) is replaced; weeks
      // 1..7 (14 sessions, 840 min incl. the pinned one) are already planned.
      expect(result.capacity.requiredMinutes, 960 - 840);
      expect(result.horizonEnd, _horizonEnd);

      // Exactly the 120 unallocated minutes are proposed (two sessions today,
      // the per-day maximum), nothing is left unscheduled, and nothing starts
      // before now or outside the one-week horizon.
      expect(plannedText(result), [
        'big 10-13 12:00-13:00',
        'big 10-13 13:10-14:10',
      ]);
      expect(placedMinutes(result, 'big'), 120);
      expect(result.unscheduled, isEmpty);
      expect(unscheduledMinutes(result, 'big'), 0);
      for (final s in result.sessions) {
        expect(s.startUtcMs, greaterThanOrEqualTo(result.earliestStartUtcMs));
        expect(s.endUtcMs, lessThan(_manila(10, 20, 0)));
      }
    });

    test('a pinned session missed earlier today is not subtracted', () {
      final result = plan(
        input(
          now: _now,
          tasks: [task('a', effort: 120)],
          sessions: [
            session(
              'm',
              'a',
              start: _manila(10, 13, 9),
              pinned: true,
            ), // missed
            session('f', 'a', start: _manila(10, 14, 9), pinned: true), // ahead
          ],
          availability: weekly([1, 2, 3, 4, 5, 6, 7], 9 * 60, 17 * 60),
        ),
      );
      expect(result.capacity.requiredMinutes, 60);
    });

    test('a task already covered by pinned sessions asks for nothing', () {
      final result = plan(
        input(
          now: _now,
          tasks: [task('a', effort: 60)],
          sessions: [
            session(
              'f',
              'a',
              start: _manila(10, 14, 9),
              pinned: true,
              minutes: 90,
            ),
          ],
          availability: weekly([1, 2, 3, 4, 5, 6, 7], 9 * 60, 17 * 60),
        ),
      );
      expect(result.capacity.requiredMinutes, 0);
      expect(result.unscheduled, isEmpty);
    });

    test('sessions of tasks not in the input (completed) change nothing', () {
      final result = plan(
        input(
          now: _now,
          tasks: [task('a', effort: 60)],
          sessions: [
            session('f', 'done', start: _manila(10, 14, 9), pinned: true),
          ],
          availability: weekly([1], 9 * 60, 17 * 60),
        ),
      );
      expect(result.capacity.requiredMinutes, 60);
    });
  });
}
