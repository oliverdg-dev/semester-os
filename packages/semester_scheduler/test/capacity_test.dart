import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';
import 'support/format.dart';

// Monday 2026-10-12, 08:00 Manila. Default horizon 12..18 Oct, capped at
// 12 Oct + 55 days = 6 Dec.
final _now = manilaMs(10, 12, 8);
final _today = date(2026, 10, 12);

/// One hour a weekday: capacity is easy to count (60 minutes per weekday).
final _oneHour = weekly([1, 2, 3, 4, 5], 9 * 60, 10 * 60);

ScheduleResult _plan({
  List<PlanTask> tasks = const [],
  List<ExistingSession> sessions = const [],
  List<AvailabilityWindow>? availability,
  List<AvailabilityException> exceptions = const [],
  int limit = 600,
  SchedulerConfig config = const SchedulerConfig(),
  CivilDate? horizonStart,
  CivilDate? horizonEnd,
}) => plan(
  input(
    now: _now,
    tasks: tasks,
    sessions: sessions,
    availability: availability ?? _oneHour,
    exceptions: exceptions,
    settings: defaultSettings(dailyLimit: limit),
    config: config,
    horizonStart: horizonStart,
    horizonEnd: horizonEnd,
  ),
);

CivilDateTime _end(CivilDate d) => CivilDateTime.endOfDay(d);

void main() {
  group('capacity summary', () {
    test('counts free minutes up to the latest deadline', () {
      // Mon 12 .. Fri 16 = 5 x 60.
      final result = _plan(
        tasks: [task('a', effort: 120, deadline: civil(2026, 10, 16, 23, 59))],
      );
      expect(result.capacity.availableMinutes, 300);
      expect(result.capacity.requiredMinutes, 120);
      expect(result.capacity.shortfallMinutes, 0);
    });

    test('the daily limit caps the capacity of a day', () {
      final result = _plan(
        limit: 30,
        availability: weekly([1, 2, 3, 4, 5], 9 * 60, 17 * 60),
        tasks: [task('a', effort: 60, deadline: civil(2026, 10, 13, 23, 59))],
      );
      expect(result.capacity.availableMinutes, 60); // 2 days x 30
    });

    test('exceptions and existing sessions take capacity away', () {
      final base = _plan(
        tasks: [task('a', effort: 60, deadline: civil(2026, 10, 14, 23, 59))],
      );
      expect(base.capacity.availableMinutes, 180);
      final withException = _plan(
        tasks: [task('a', effort: 60, deadline: civil(2026, 10, 14, 23, 59))],
        exceptions: [
          AvailabilityException(
            date: _today,
            startMinute: 9 * 60,
            endMinute: 10 * 60,
          ),
        ],
      );
      expect(withException.capacity.availableMinutes, 120);
      final withPinned = _plan(
        tasks: [
          task('a', effort: 60, deadline: civil(2026, 10, 14, 23, 59)),
          task('b', effort: 0),
        ],
        sessions: [session('p', 'b', start: manilaMs(10, 13, 9), pinned: true)],
      );
      expect(withPinned.capacity.availableMinutes, 120);
    });

    test('a deadline inside a day counts only the free time before it', () {
      final result = _plan(
        availability: weekly([1], 9 * 60, 17 * 60),
        tasks: [task('a', effort: 60, deadline: civil(2026, 10, 12, 11, 30))],
      );
      expect(result.capacity.availableMinutes, 150);
    });

    test('with nothing to schedule the summary covers the horizon', () {
      final result = _plan();
      expect(result.capacity.requiredMinutes, 0);
      expect(result.capacity.availableMinutes, 300); // Mon-Fri of the horizon
    });
  });

  group('termOverload', () {
    test('more effort than free time before the deadlines', () {
      final result = _plan(
        tasks: [task('a', effort: 600, deadline: civil(2026, 10, 16, 23, 59))],
      );
      expect(result.capacity.availableMinutes, 300);
      expect(result.capacity.requiredMinutes, 600);
      expect(result.warnings, contains(const TermOverload(300)));
      expect(placedMinutes(result, 'a'), 300);
      expect(unscheduledMinutes(result, 'a'), 300);
      expect(result.warnings, contains(const DeadlineAtRisk('a', 300)));
    });

    test('exactly as much effort as time is not an overload', () {
      final result = _plan(
        tasks: [task('a', effort: 300, deadline: civil(2026, 10, 16, 23, 59))],
      );
      expect(result.warnings.whereType<TermOverload>(), isEmpty);
      expect(result.unscheduled, isEmpty);
    });

    test('one minute more is an overload of one minute', () {
      final result = _plan(
        tasks: [task('a', effort: 301, deadline: civil(2026, 10, 16, 23, 59))],
      );
      expect(result.warnings, contains(const TermOverload(1)));
    });

    test('the check looks past the 8-week planning cap', () {
      // Due 100 days out: the horizon stops at day 55, the term does not.
      final deadline = civil(2027, 1, 20, 23, 59);
      final fits = _plan(tasks: [task('a', effort: 600, deadline: deadline)]);
      expect(fits.horizonEnd, _today.addDays(55));
      // 100 days x 5/7 weekdays x 60 minutes is well over 600.
      expect(fits.capacity.availableMinutes, greaterThan(4000));
      expect(fits.warnings.whereType<TermOverload>(), isEmpty);

      final over = _plan(
        tasks: [task('a', effort: 9000, deadline: deadline)],
        config: const SchedulerConfig(maxSessionsPerTaskPerDay: 10),
      );
      final shortfall = 9000 - over.capacity.availableMinutes;
      expect(shortfall, greaterThan(0));
      expect(over.warnings, contains(TermOverload(shortfall)));
      // The deadline is after the horizon, so there is no deadlineAtRisk but
      // the leftover is notEnoughTime, not "planned later".
      expect(over.warnings.whereType<DeadlineAtRisk>(), isEmpty);
      expect(over.unscheduled.single.reason, UnscheduledReason.notEnoughTime);
    });

    test('overdue effort is counted too', () {
      final result = _plan(
        tasks: [
          task('late', effort: 500, deadline: civil(2026, 10, 9, 12)),
          task('a', effort: 0, deadline: civil(2026, 10, 16, 23, 59)),
        ],
      );
      // The horizon is Mon 12 - Sun 18: five hours.
      expect(result.capacity.requiredMinutes, 500);
      expect(result.capacity.availableMinutes, 300);
      expect(result.warnings, contains(const TermOverload(200)));
    });

    test('with no availability the whole requirement is the shortfall', () {
      final result = _plan(
        availability: const [],
        tasks: [task('a', effort: 90)],
      );
      expect(result.warnings, contains(const TermOverload(90)));
    });
  });

  group('unscheduled reasons', () {
    test('beyondPlanningWindow when the term has room', () {
      final result = _plan(
        tasks: [task('a', effort: 8000, deadline: civil(2027, 6, 1, 23, 59))],
        config: const SchedulerConfig(maxSessionsPerTaskPerDay: 10),
        limit: 60,
      );
      final item = result.unscheduled.single;
      expect(item.reason, UnscheduledReason.beyondPlanningWindow);
      expect(item.plannedLaterFrom, _today.addDays(56));
      expect(item.minutes, 8000 - placedMinutes(result, 'a'));
    });

    test('notEnoughTime when the deadline is inside the horizon', () {
      final result = _plan(
        tasks: [task('a', effort: 400, deadline: civil(2026, 10, 14, 23, 59))],
      );
      expect(result.unscheduled.single.reason, UnscheduledReason.notEnoughTime);
      expect(result.unscheduled.single.plannedLaterFrom, isNull);
    });

    test('notEnoughTime, not planned later, when the term cannot hold the '
        'task either', () {
      // Due on day 60: capacity to then is about 43 weekdays x 60 minutes.
      final deadline = civil(2026, 12, 11, 23, 59);
      final result = _plan(
        tasks: [
          task('a', effort: 4000, deadline: deadline),
          task('b', effort: 60, deadline: civil(2027, 6, 1, 23, 59)),
        ],
        config: const SchedulerConfig(maxSessionsPerTaskPerDay: 10),
      );
      final byTask = {for (final u in result.unscheduled) u.taskKey: u};
      expect(byTask['a']!.reason, UnscheduledReason.notEnoughTime);
      // The later task is fine on its own, but a's effort comes first in the
      // earliest-deadline order, which it fits behind.
      expect(result.warnings.whereType<TermOverload>(), isEmpty);
    });

    test('noAvailability beats the other reasons', () {
      final result = _plan(
        availability: const [],
        tasks: [
          task('near', effort: 60, deadline: civil(2026, 10, 14)),
          task('far', effort: 60, deadline: civil(2027, 6, 1)),
        ],
      );
      expect(
        result.unscheduled.map((u) => u.reason),
        everyElement(UnscheduledReason.noAvailability),
      );
    });

    test('every minute is placed, covered by an existing session, or '
        'unscheduled', () {
      final result = _plan(
        tasks: [
          task('a', effort: 500, deadline: civil(2026, 10, 15, 23, 59)),
          task('b', effort: 90, deadline: civil(2026, 10, 14, 23, 59)),
        ],
        sessions: [session('p', 'a', start: manilaMs(10, 14, 9), pinned: true)],
      );
      expect(
        placedMinutes(result, 'a') + unscheduledMinutes(result, 'a') + 60,
        500,
      );
      expect(placedMinutes(result, 'b') + unscheduledMinutes(result, 'b'), 90);
    });

    test('unscheduled entries follow the priority order', () {
      final result = _plan(
        availability: const [],
        tasks: [
          task(
            'low',
            priority: TaskPriority.low,
            deadline: civil(2026, 10, 20),
          ),
          task(
            'high',
            priority: TaskPriority.high,
            deadline: civil(2026, 10, 20),
          ),
        ],
      );
      expect(result.unscheduled.map((u) => u.taskKey), ['high', 'low']);
    });
  });

  group('deadlineAtRisk', () {
    test('reports the minutes that do not fit, soonest deadline first', () {
      final result = _plan(
        tasks: [
          task('later', effort: 240, deadline: civil(2026, 10, 15, 23, 59)),
          task('sooner', effort: 180, deadline: civil(2026, 10, 13, 23, 59)),
        ],
      );
      final risks = result.warnings.whereType<DeadlineAtRisk>().toList();
      expect(risks.map((r) => r.taskKey), ['sooner', 'later']);
      expect(risks.map((r) => r.minutesShort), [
        unscheduledMinutes(result, 'sooner'),
        unscheduledMinutes(result, 'later'),
      ]);
      expect(risks.first.minutesShort, 60); // 120 of 180 fit in two days
    });

    test('is absent when everything fits', () {
      final result = _plan(
        tasks: [task('a', effort: 120, deadline: civil(2026, 10, 14, 23, 59))],
      );
      expect(result.warnings.whereType<DeadlineAtRisk>(), isEmpty);
    });

    test('a deadline on the last horizon day counts as inside it', () {
      final result = _plan(
        tasks: [task('a', effort: 600, deadline: _end(date(2026, 10, 18)))],
      );
      expect(result.warnings.whereType<DeadlineAtRisk>(), hasLength(1));
    });

    test('a deadline the day after the horizon is not at risk but planned '
        'later', () {
      final result = _plan(
        horizonStart: _today,
        horizonEnd: date(2026, 10, 16),
        tasks: [task('a', effort: 400, deadline: _end(date(2026, 10, 23)))],
      );
      expect(result.warnings.whereType<DeadlineAtRisk>(), isEmpty);
      expect(
        result.unscheduled.single.reason,
        UnscheduledReason.beyondPlanningWindow,
      );
    });
  });

  group('overloadedDay', () {
    test('the day closest to the deadline on which the limit bound is '
        'reported with the effort left', () {
      final result = _plan(
        limit: 60,
        availability: weekly([1, 2, 3, 4], 9 * 60, 17 * 60),
        tasks: [task('a', effort: 400, deadline: _end(date(2026, 10, 15)))],
      );
      // Mon-Thu are 60 minutes each: 160 minutes are left on Thursday.
      expect(result.warnings.whereType<OverloadedDay>().toList(), [
        OverloadedDay(date(2026, 10, 15), 160),
      ]);
    });

    test('a deadline day without free time hands the warning to the day '
        'before it, within the look-ahead', () {
      final result = _plan(
        limit: 60,
        availability: weekly([1, 2, 3], 9 * 60, 17 * 60),
        tasks: [task('a', effort: 400, deadline: _end(date(2026, 10, 15)))],
      );
      expect(result.warnings.whereType<OverloadedDay>().toList(), [
        OverloadedDay(date(2026, 10, 14), 220),
      ]);
    });

    test('beyond the look-ahead no day is blamed', () {
      final config = const SchedulerConfig(overloadLookaheadDays: 0);
      final result = _plan(
        limit: 60,
        config: config,
        availability: weekly([1, 2, 3], 9 * 60, 17 * 60),
        tasks: [task('a', effort: 400, deadline: _end(date(2026, 10, 15)))],
      );
      expect(result.warnings.whereType<OverloadedDay>(), isEmpty);
    });

    test('a task is blamed on one day only', () {
      final result = _plan(
        limit: 60,
        availability: weekly([1, 2, 3, 4], 9 * 60, 17 * 60),
        tasks: [
          task('a', effort: 400, deadline: _end(date(2026, 10, 15))),
          task('b', effort: 100, deadline: _end(date(2026, 10, 14))),
        ],
      );
      final total = result.warnings.whereType<OverloadedDay>().fold<int>(
        0,
        (sum, w) => sum + w.minutesOver,
      );
      final left =
          unscheduledMinutes(result, 'a') + unscheduledMinutes(result, 'b');
      expect(total, left);
    });

    test('overdue tasks never blame a day', () {
      final result = _plan(
        limit: 60,
        tasks: [task('late', effort: 6000, deadline: civil(2026, 10, 9, 12))],
      );
      expect(result.warnings.whereType<OverloadedDay>(), isEmpty);
    });
  });

  group('planning far ahead stays bounded', () {
    test('a deadline in the year 9999 is handled quickly', () {
      final watch = Stopwatch()..start();
      final result = _plan(
        tasks: [
          task('a', effort: 120, deadline: civil(9999, 12, 31, 23, 59)),
          task(
            'exam',
            type: TaskType.exam,
            effort: 120,
            deadline: civil(9999, 12, 31, 23, 59),
          ),
        ],
      );
      watch.stop();
      expect(watch.elapsedMilliseconds, lessThan(2000));
      expect(result.horizonEnd, _today.addDays(55));
      expect(placedMinutes(result, 'a'), 120);
      expect(result.warnings.whereType<TermOverload>(), isEmpty);
    });

    test('the term capacity cap is configurable', () {
      final deadline = civil(2027, 10, 12, 23, 59);
      final wide = _plan(tasks: [task('a', effort: 60, deadline: deadline)]);
      final narrow = _plan(
        tasks: [task('a', effort: 60, deadline: deadline)],
        config: const SchedulerConfig(termCapacityCapDays: 20),
      );
      expect(
        narrow.capacity.availableMinutes,
        lessThan(wide.capacity.availableMinutes),
      );
      expect(narrow.capacity.availableMinutes, 15 * 60);
    });
  });
}
