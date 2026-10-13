import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:semester_scheduler/src/allocation.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';
import 'support/format.dart';

// Monday 2026-10-12, 08:00 Manila (UTC+8). The default horizon is 12..18 Oct.
final _now = manilaMs(10, 12, 8);
final _weekdays = weekly([1, 2, 3, 4, 5], 9 * 60, 17 * 60);

/// A config that lets one task take as many sessions a day as the slots hold.
const _manySessions = SchedulerConfig(maxSessionsPerTaskPerDay: 10);

SchedulerSettings _settings({
  int preferred = 60,
  int breakMinutes = 10,
  int limit = 600,
  int revisionDays = 7,
}) => defaultSettings(
  preferred: preferred,
  breakMinutes: breakMinutes,
  dailyLimit: limit,
  examRevisionDays: revisionDays,
);

ScheduleResult _plan({
  int? now,
  List<PlanTask> tasks = const [],
  List<ExistingSession> sessions = const [],
  List<AvailabilityWindow>? availability,
  List<AvailabilityException> exceptions = const [],
  SchedulerSettings? settings,
  SchedulerConfig config = const SchedulerConfig(),
  CivilDate? horizonStart,
  CivilDate? horizonEnd,
  ZoneConverter? zone,
}) => plan(
  input(
    now: now ?? _now,
    zone: zone,
    tasks: tasks,
    sessions: sessions,
    availability: availability ?? _weekdays,
    exceptions: exceptions,
    settings: settings ?? _settings(),
    config: config,
    horizonStart: horizonStart,
    horizonEnd: horizonEnd,
  ),
);

void main() {
  group('sessionLength', () {
    int? len(int effort, int maxLen, {int preferred = 60, int min = 15}) =>
        sessionLength(
          effort: effort,
          maxLen: maxLen,
          preferred: preferred,
          minSession: min,
        );

    test('uses the preferred length when there is room', () {
      expect(len(300, 480), 60);
    });

    test('is limited by the effort, the slot, the budget and the deadline', () {
      expect(len(40, 480), 40);
      expect(len(300, 45), 45);
    });

    test('a task smaller than the minimum gets one short session', () {
      expect(len(10, 480), 10);
      expect(len(1, 480), 1);
      expect(len(14, 480), 14);
      expect(len(15, 480), 15);
    });

    test('a fragment below the minimum is not placed', () {
      expect(len(300, 14), isNull);
      expect(len(300, 0), isNull);
      expect(len(0, 480), isNull);
      // The whole of a short task must fit, not a part of it.
      expect(len(10, 9), isNull);
    });

    test('a remainder below the minimum is absorbed when everything fits', () {
      expect(len(70, 480), 70);
      expect(len(74, 480), 74);
      expect(len(75, 480), 60); // remainder exactly the minimum is fine
    });

    test('a remainder below the minimum shortens the session when it cannot '
        'be absorbed', () {
      expect(len(60, 50), 45); // 45 now, 15 later
      expect(len(70, 65), 55);
    });

    test('no length fits when it would leave a fragment either way', () {
      expect(len(20, 18), isNull);
      expect(len(29, 20), isNull);
    });

    test('a preferred length below the minimum is raised to it', () {
      expect(len(300, 480, preferred: 10), 15);
    });
  });

  group('availability, exceptions and breaks', () {
    test('a task that fits in one window gets one session at its start', () {
      final result = _plan(tasks: [task('a', effort: 60)]);
      expect(plannedText(result), ['a 10-12 09:00-10:00']);
      expect(result.sessions.single.reasons, [
        const FitsBeforeDeadlineReason(),
      ]);
      expect(result.unscheduled, isEmpty);
    });

    test('no tasks give no sessions', () {
      final result = _plan();
      expect(result.sessions, isEmpty);
      expect(result.unscheduled, isEmpty);
      expect(result.warnings, isEmpty);
    });

    test('an exception splits a window and sessions stay out of it', () {
      final result = _plan(
        tasks: [task('a', effort: 300)],
        config: _manySessions,
        exceptions: [
          AvailabilityException(
            date: date(2026, 10, 12),
            startMinute: 11 * 60,
            endMinute: 12 * 60,
          ),
        ],
      );
      expect(plannedText(result), [
        'a 10-12 09:00-10:00',
        'a 10-12 10:10-11:00', // cut by the exception at 11:00
        'a 10-12 12:00-13:00', // the exception ends at 12:00
        'a 10-12 13:10-14:10',
        'a 10-12 14:20-15:30', // 70 minutes: the 10 left over is absorbed
      ]);
    });

    test(
      'an exception covering the whole window moves work to the next day',
      () {
        final result = _plan(
          tasks: [task('a', effort: 60)],
          exceptions: [
            AvailabilityException(
              date: date(2026, 10, 12),
              startMinute: 9 * 60,
              endMinute: 17 * 60,
            ),
          ],
        );
        expect(plannedText(result), ['a 10-13 09:00-10:00']);
      },
    );

    test('an exception that only touches the window edge removes nothing', () {
      final result = _plan(
        tasks: [task('a', effort: 60)],
        exceptions: [
          AvailabilityException(
            date: date(2026, 10, 12),
            startMinute: 8 * 60,
            endMinute: 9 * 60,
          ),
        ],
      );
      expect(plannedText(result), ['a 10-12 09:00-10:00']);
    });

    test('the break carries across two windows that are closer than the '
        'break', () {
      final result = _plan(
        tasks: [task('a', effort: 110)],
        availability: [
          AvailabilityWindow(dayOfWeek: 1, startMinute: 540, endMinute: 600),
          AvailabilityWindow(dayOfWeek: 1, startMinute: 605, endMinute: 660),
        ],
      );
      // 09:00-10:00, then the second window opens at 10:05 but the break holds
      // the next session back to 10:10; 10:10-11:00 is the remaining 50.
      expect(plannedText(result), [
        'a 10-12 09:00-10:00',
        'a 10-12 10:10-11:00',
      ]);
    });

    test('windows exactly one break apart both start on the dot', () {
      final result = _plan(
        tasks: [task('a', effort: 120)],
        availability: [
          AvailabilityWindow(dayOfWeek: 1, startMinute: 540, endMinute: 600),
          AvailabilityWindow(dayOfWeek: 1, startMinute: 610, endMinute: 670),
        ],
      );
      expect(plannedText(result), [
        'a 10-12 09:00-10:00',
        'a 10-12 10:10-11:10',
      ]);
    });

    test('touching windows merge into one slot and breaks apply inside it', () {
      final result = _plan(
        tasks: [task('a', effort: 180)],
        config: _manySessions,
        availability: [
          AvailabilityWindow(dayOfWeek: 1, startMinute: 540, endMinute: 720),
          AvailabilityWindow(dayOfWeek: 1, startMinute: 720, endMinute: 900),
        ],
      );
      expect(plannedText(result), [
        'a 10-12 09:00-10:00',
        'a 10-12 10:10-11:10',
        'a 10-12 11:20-12:20', // runs across the old window boundary
      ]);
    });

    test('a zero break puts sessions back to back', () {
      final result = _plan(
        tasks: [task('a', effort: 180)],
        config: _manySessions,
        settings: _settings(breakMinutes: 0),
      );
      expect(plannedText(result), [
        'a 10-12 09:00-10:00',
        'a 10-12 10:00-11:00',
        'a 10-12 11:00-12:00',
      ]);
    });

    test(
      'a session ending at the window end leaves the next day untouched',
      () {
        final result = _plan(
          tasks: [task('a', effort: 120)],
          availability: weekly([1, 2], 9 * 60, 10 * 60),
        );
        expect(plannedText(result), [
          'a 10-12 09:00-10:00',
          'a 10-13 09:00-10:00',
        ]);
      },
    );

    test('a window ending at midnight is usable up to 24:00', () {
      final result = _plan(
        tasks: [task('a', effort: 110, deadline: civil(2026, 10, 14, 23, 59))],
        availability: weekly([1], 22 * 60, 24 * 60),
      );
      expect(plannedText(result), [
        'a 10-12 22:00-23:00',
        'a 10-12 23:10-10-13 00:00',
      ]);
    });
  });

  group('now', () {
    test('no session starts before now rounded up (generate at 15:00)', () {
      final result = _plan(
        now: manilaMs(10, 12, 15),
        tasks: [task('a', effort: 180)],
        config: _manySessions,
      );
      expect(result.earliestStartUtcMs, manilaMs(10, 12, 15));
      expect(plannedText(result).first, 'a 10-12 15:00-16:00');
      for (final s in result.sessions) {
        expect(s.startUtcMs, greaterThanOrEqualTo(result.earliestStartUtcMs));
      }
    });

    test('now 15:02 starts at 15:05', () {
      final result = _plan(
        now: manilaMs(10, 12, 15, 2),
        tasks: [task('a', effort: 30)],
      );
      expect(plannedText(result), ['a 10-12 15:05-15:35']);
    });

    test('after the last window today everything moves to tomorrow', () {
      final result = _plan(
        now: manilaMs(10, 12, 18),
        tasks: [task('a', effort: 60)],
      );
      expect(plannedText(result), ['a 10-13 09:00-10:00']);
    });

    test('now inside a window cuts the slot and keeps the rest', () {
      final result = _plan(
        now: manilaMs(10, 12, 16, 30),
        tasks: [task('a', effort: 120)],
        config: _manySessions,
      );
      // 16:30-17:00 is 30 minutes; the other 90 move to tomorrow.
      expect(plannedText(result), [
        'a 10-12 16:30-17:00',
        'a 10-13 09:00-10:00',
        'a 10-13 10:10-10:40',
      ]);
    });
  });

  group('daily limit', () {
    test('a limit exactly reached stops the day', () {
      final result = _plan(
        tasks: [task('a', effort: 300)],
        config: _manySessions,
        settings: _settings(limit: 120),
      );
      expect(plannedText(result), [
        'a 10-12 09:00-10:00',
        'a 10-12 10:10-11:10',
        'a 10-13 09:00-10:00',
        'a 10-13 10:10-11:10',
        'a 10-14 09:00-10:00',
      ]);
    });

    test('a limit that is not a multiple of the session length shortens the '
        'last session', () {
      final result = _plan(
        tasks: [task('a', effort: 240)],
        config: _manySessions,
        settings: _settings(limit: 100),
      );
      expect(plannedText(result).take(2), [
        'a 10-12 09:00-10:00',
        'a 10-12 10:10-10:50', // 40 minutes left of the 100
      ]);
    });

    test('a limit remainder below the minimum session is left unused', () {
      final result = _plan(
        tasks: [task('a', effort: 240)],
        config: _manySessions,
        settings: _settings(limit: 70),
      );
      expect(plannedText(result).take(2), [
        'a 10-12 09:00-10:00', // 10 minutes of the limit remain: too little
        'a 10-13 09:00-10:00',
      ]);
    });

    test('a smaller limit than the preferred session shortens the session', () {
      final result = _plan(
        tasks: [task('a', effort: 60)],
        settings: _settings(limit: 30),
      );
      // 30 minutes today, the other 30 tomorrow.
      expect(plannedText(result), [
        'a 10-12 09:00-09:30',
        'a 10-13 09:00-09:30',
      ]);
    });
  });

  group('splitting', () {
    List<String> day(int effort, {SchedulerSettings? settings}) => plannedText(
      _plan(
        tasks: [task('a', effort: effort)],
        config: _manySessions,
        settings: settings,
      ),
    );

    test('a task shorter than the minimum gets one short session', () {
      expect(day(10), ['a 10-12 09:00-09:10']);
      expect(day(1), ['a 10-12 09:00-09:01']);
      expect(day(14), ['a 10-12 09:00-09:14']);
      expect(day(15), ['a 10-12 09:00-09:15']);
    });

    test('a task of exactly the preferred length is one session', () {
      expect(day(60), ['a 10-12 09:00-10:00']);
    });

    test(
      'a remainder below the minimum is folded into the previous session',
      () {
        expect(day(70), ['a 10-12 09:00-10:10']);
        expect(day(74), ['a 10-12 09:00-10:14']);
      },
    );

    test('a remainder of exactly the minimum is its own session', () {
      expect(day(75), ['a 10-12 09:00-10:00', 'a 10-12 10:10-10:25']);
    });

    test('chunks of the preferred length, then the last one absorbs a small '
        'rest', () {
      expect(day(125), ['a 10-12 09:00-10:00', 'a 10-12 10:10-11:15']);
      expect(day(180), [
        'a 10-12 09:00-10:00',
        'a 10-12 10:10-11:10',
        'a 10-12 11:20-12:20',
      ]);
    });

    test('splits carry numbered reasons in order', () {
      final result = _plan(
        tasks: [task('a', effort: 180)],
        config: _manySessions,
      );
      final parts = [
        for (final s in result.sessions)
          s.reasons.whereType<SplitLargeTaskReason>().single,
      ];
      expect(parts, [
        const SplitLargeTaskReason(1, 3),
        const SplitLargeTaskReason(2, 3),
        const SplitLargeTaskReason(3, 3),
      ]);
    });

    test('a slot too short for the whole task shortens it so that the rest '
        'is still a valid session, and the rest follows later', () {
      final result = _plan(
        tasks: [task('a', effort: 60)],
        availability: [
          AvailabilityWindow(dayOfWeek: 1, startMinute: 540, endMinute: 590),
        ],
      );
      expect(plannedText(result), [
        'a 10-12 09:00-09:45',
        'a 10-19 09:00-09:15',
      ]);
      expect(result.unscheduled, isEmpty);
    });

    test('a different preferred length changes the chunks', () {
      expect(day(180, settings: _settings(preferred: 90)), [
        'a 10-12 09:00-10:30',
        'a 10-12 10:40-12:10',
      ]);
    });

    test('a task with zero effort schedules nothing', () {
      final result = _plan(tasks: [task('a', effort: 0)]);
      expect(result.sessions, isEmpty);
      expect(result.unscheduled, isEmpty);
    });
  });

  group('max sessions per task per day', () {
    Map<String, int> perDay(ScheduleResult r, String key) {
      final days = <String, int>{};
      for (final s in r.sessions.where((s) => s.taskKey == key)) {
        final d = stamp(sendableManila, s.startUtcMs).substring(0, 5);
        days[d] = (days[d] ?? 0) + 1;
      }
      return days;
    }

    test('the default is two a day, the rest spills to the next day', () {
      final result = _plan(tasks: [task('a', effort: 600)]);
      expect(perDay(result, 'a'), {
        '10-12': 2,
        '10-13': 2,
        '10-14': 2,
        '10-15': 2,
        '10-16': 2,
      });
      expect(placedMinutes(result, 'a'), 600);
    });

    test('one a day when configured', () {
      final result = _plan(
        tasks: [task('a', effort: 180)],
        config: const SchedulerConfig(maxSessionsPerTaskPerDay: 1),
      );
      expect(plannedText(result), [
        'a 10-12 09:00-10:00',
        'a 10-13 09:00-10:00',
        'a 10-14 09:00-10:00',
      ]);
    });

    test('a second task fills the day after the first reached its limit', () {
      final result = _plan(
        tasks: [
          task('a', effort: 600, priority: TaskPriority.high),
          task('b', effort: 600),
        ],
      );
      expect(plannedText(result).take(4), [
        'a 10-12 09:00-10:00',
        'a 10-12 10:10-11:10',
        'b 10-12 11:20-12:20',
        'b 10-12 12:30-13:30',
      ]);
    });

    test('existing sessions of the task that day count toward the limit', () {
      final result = _plan(
        tasks: [task('a', effort: 240)],
        sessions: [session('p', 'a', start: manilaMs(10, 12, 9), pinned: true)],
      );
      // Pinned 09:00-10:00 is one of today's two sessions; one more today.
      expect(plannedText(result).take(2), [
        'a 10-12 10:10-11:10',
        'a 10-13 09:00-10:00',
      ]);
    });
  });

  group('deadlines', () {
    test('a deadline at 00:00 excludes that whole day', () {
      final result = _plan(
        tasks: [task('a', effort: 600, deadline: civil(2026, 10, 14, 0, 0))],
        config: _manySessions,
        settings: _settings(limit: 480),
      );
      for (final s in result.sessions) {
        expect(
          stamp(sendableManila, s.endUtcMs).compareTo('10-14 00:00'),
          lessThanOrEqualTo(0),
        );
      }
      // Monday and Tuesday are the only days that count: 2 x 8 h - breaks.
      expect(placedMinutes(result, 'a'), 600);
      expect(plannedText(result).last.startsWith('a 10-13'), isTrue);
    });

    test('a deadline at 00:00 with too much effort reports the shortfall', () {
      final result = _plan(
        tasks: [task('a', effort: 2000, deadline: civil(2026, 10, 14, 0, 0))],
        config: _manySessions,
        settings: _settings(limit: 480),
      );
      expect(
        result.sessions.last.endUtcMs,
        lessThanOrEqualTo(manilaMs(10, 14, 0)),
      );
      expect(result.warnings, contains(isA<DeadlineAtRisk>()));
    });

    test('a deadline at 23:59 allows a session ending at 23:59', () {
      final result = _plan(
        tasks: [task('a', effort: 109, deadline: civil(2026, 10, 12, 23, 59))],
        availability: weekly([1], 22 * 60, 24 * 60),
      );
      expect(plannedText(result), [
        'a 10-12 22:00-23:00',
        'a 10-12 23:10-23:59',
      ]);
      expect(minutesOf(result.sessions.last), 49);
      expect(result.unscheduled, isEmpty);
    });

    test('a deadline at 23:59 never lets a session reach 24:00', () {
      final result = _plan(
        tasks: [task('a', effort: 120, deadline: civil(2026, 10, 12, 23, 59))],
        availability: weekly([1], 22 * 60, 24 * 60),
      );
      // 49 minutes fit after the break; leaving 11 would be a fragment, so the
      // session is shortened to 45 and the last 15 minutes do not fit.
      expect(plannedText(result), [
        'a 10-12 22:00-23:00',
        'a 10-12 23:10-23:55',
      ]);
      expect(unscheduledMinutes(result, 'a'), 15);
    });

    test('a deadline inside a slot cuts the last session there', () {
      final result = _plan(
        tasks: [task('a', effort: 100, deadline: civil(2026, 10, 12, 10, 30))],
      );
      expect(plannedText(result), [
        'a 10-12 09:00-10:00',
        'a 10-12 10:10-10:30',
      ]);
      expect(unscheduledMinutes(result, 'a'), 20);
      expect(
        result.warnings.whereType<DeadlineAtRisk>().single,
        const DeadlineAtRisk('a', 20),
      );
    });

    test('a deadline exactly at a slot end uses the whole slot', () {
      final result = _plan(
        tasks: [task('a', effort: 60, deadline: civil(2026, 10, 12, 10, 0))],
        availability: weekly([1], 9 * 60, 10 * 60),
      );
      expect(plannedText(result), ['a 10-12 09:00-10:00']);
      expect(result.warnings.whereType<DeadlineAtRisk>(), isEmpty);
    });

    test('a deadline before the first slot places nothing and flags risk', () {
      final result = _plan(
        tasks: [task('a', effort: 60, deadline: civil(2026, 10, 12, 8, 59))],
      );
      expect(result.sessions, isEmpty);
      expect(result.unscheduled.single.reason, UnscheduledReason.notEnoughTime);
      expect(
        result.warnings.whereType<DeadlineAtRisk>().single.minutesShort,
        60,
      );
    });

    test(
      'a deadline exactly now is not overdue and nothing fits before it',
      () {
        final result = _plan(
          tasks: [task('a', effort: 60, deadline: civil(2026, 10, 12, 8, 0))],
        );
        expect(result.warnings.whereType<TaskOverdue>(), isEmpty);
        expect(result.sessions, isEmpty);
        expect(result.warnings.whereType<DeadlineAtRisk>(), hasLength(1));
      },
    );

    test('an earlier deadline is served before a later one', () {
      final result = _plan(
        tasks: [
          task('later', effort: 60, deadline: civil(2026, 10, 16, 23, 59)),
          task('sooner', effort: 60, deadline: civil(2026, 10, 12, 12, 0)),
        ],
      );
      expect(plannedText(result).first, 'sooner 10-12 09:00-10:00');
    });

    test('two tasks competing for the last slot before their deadline', () {
      final result = _plan(
        tasks: [
          task('a', effort: 60, deadline: civil(2026, 10, 12, 10, 0)),
          task('b', effort: 60, deadline: civil(2026, 10, 12, 10, 0)),
        ],
        availability: weekly([1], 9 * 60, 17 * 60),
      );
      // Same deadline and equal scores: the earlier createdAt, then the key,
      // decides. Only 60 minutes fit.
      expect(plannedText(result), ['a 10-12 09:00-10:00']);
      expect(result.unscheduled.single.taskKey, 'b');
      expect(result.warnings.whereType<DeadlineAtRisk>().single.taskKey, 'b');
    });
  });

  group('exam revision window', () {
    // Availability 09:00-10:00 Mon-Fri and a 60 minute daily limit: each
    // weekday offers exactly one session. The exam is due Fri 23 Oct.
    final oneHourDays = weekly([1, 2, 3, 4, 5], 9 * 60, 10 * 60);
    final due = civil(2026, 10, 23, 23, 59);
    ScheduleResult exam(int effort, {int revisionDays = 2, int? now}) => _plan(
      now: now,
      tasks: [task('exam', type: TaskType.exam, effort: effort, deadline: due)],
      availability: oneHourDays,
      settings: _settings(limit: 60, revisionDays: revisionDays),
      horizonStart: date(2026, 10, 12),
      horizonEnd: date(2026, 10, 25),
    );

    test(
      'sessions stay inside the revision window when it holds the effort',
      () {
        final result = exam(180); // window Wed 21 - Fri 23 = 3 x 60
        expect(plannedText(result), [
          'exam 10-21 09:00-10:00',
          'exam 10-22 09:00-10:00',
          'exam 10-23 09:00-10:00',
        ]);
        final reasons = [
          for (final s in result.sessions)
            s.reasons.whereType<ExamRevisionWindowReason>().single.daysBefore,
        ];
        expect(reasons, [2, 1, 0]);
        for (final s in result.sessions) {
          expect(
            s.reasons,
            isNot(contains(const RevisionWindowExtendedReason())),
          );
        }
        expect(result.unscheduled, isEmpty);
      },
    );

    test('a window that just does not fit is extended one day', () {
      final result = exam(240); // 4 x 60 needs Tue 20 as well
      expect(plannedText(result).first, 'exam 10-20 09:00-10:00');
      expect(result.sessions, hasLength(4));
      expect(
        result.sessions.first.reasons.first,
        const RevisionWindowExtendedReason(),
      );
      expect(
        result.sessions.first.reasons[1],
        const ExamRevisionWindowReason(3),
      );
      // The nominal window days are not marked extended.
      expect(
        result.sessions.last.reasons,
        isNot(contains(const RevisionWindowExtendedReason())),
      );
    });

    test('the window is extended day by day until the effort fits', () {
      final result = exam(250); // 250 > 4 x 60: Mon 19 too (5 x 60 = 300)
      expect(plannedText(result).first, 'exam 10-19 09:00-10:00');
      expect(result.sessions, hasLength(5));
      expect(placedMinutes(result, 'exam'), 250);
    });

    test(
      'a window that cannot hold the effort even from today is impossible',
      () {
        final result = exam(700); // only 10 weekdays x 60 = 600 before the exam
        expect(placedMinutes(result, 'exam'), 600);
        expect(plannedText(result).first, 'exam 10-12 09:00-10:00');
        expect(unscheduledMinutes(result, 'exam'), 100);
        expect(
          result.unscheduled.single.reason,
          UnscheduledReason.notEnoughTime,
        );
        expect(result.warnings, contains(const DeadlineAtRisk('exam', 100)));
      },
    );

    test('with no revision days the window is the exam day alone', () {
      final result = exam(60, revisionDays: 0);
      expect(plannedText(result), ['exam 10-23 09:00-10:00']);
    });

    test('a non-exam task with the same deadline starts at once', () {
      final result = _plan(
        tasks: [task('hw', effort: 60, deadline: due)],
        availability: oneHourDays,
        settings: _settings(limit: 60, revisionDays: 2),
      );
      expect(plannedText(result), ['hw 10-12 09:00-10:00']);
    });

    test('an exam shares days with other tasks without leaving its window', () {
      final result = _plan(
        tasks: [
          task('exam', type: TaskType.exam, effort: 60, deadline: due),
          task('hw', effort: 120, deadline: due),
        ],
        availability: weekly([1, 2, 3, 4, 5], 9 * 60, 11 * 60),
        settings: _settings(limit: 120, revisionDays: 1),
      );
      final exams = result.sessions.where((s) => s.taskKey == 'exam');
      for (final s in exams) {
        expect(stamp(sendableManila, s.startUtcMs).startsWith('10-2'), isTrue);
        expect(
          stamp(sendableManila, s.startUtcMs).compareTo('10-22'),
          greaterThanOrEqualTo(0),
        );
      }
      expect(placedMinutes(result, 'exam'), 60);
    });

    test('an overdue exam ignores its window', () {
      final result = _plan(
        tasks: [
          task(
            'exam',
            type: TaskType.exam,
            effort: 60,
            deadline: civil(2026, 10, 10, 12),
          ),
        ],
      );
      expect(plannedText(result), ['exam 10-12 09:00-10:00']);
      expect(result.sessions.single.reasons, [const OverdueReason()]);
    });

    test('an exam 12 weeks out is planned later, not scheduled now', () {
      final result = _plan(
        tasks: [
          task(
            'exam',
            type: TaskType.exam,
            effort: 240,
            deadline: civil(2027, 1, 4, 23, 59),
          ),
        ],
      );
      expect(result.sessions, isEmpty);
      final item = result.unscheduled.single;
      expect(item.reason, UnscheduledReason.beyondPlanningWindow);
      expect(item.minutes, 240);
      expect(item.plannedLaterFrom, result.horizonEnd.addDays(1));
      expect(result.warnings.whereType<DeadlineAtRisk>(), isEmpty);
      expect(result.warnings.whereType<TermOverload>(), isEmpty);
    });
  });

  group('busy time from existing sessions', () {
    test('a pinned session is kept clear with a break on both sides', () {
      final result = _plan(
        tasks: [task('a', effort: 300)],
        config: _manySessions,
        sessions: [
          session('p', 'other', start: manilaMs(10, 12, 12), pinned: true),
        ],
      );
      // Pinned 12:00-13:00: the free time is 09:00-11:50 and 13:10-17:00.
      expect(plannedText(result), [
        'a 10-12 09:00-10:00',
        'a 10-12 10:10-11:10',
        'a 10-12 11:20-11:50',
        'a 10-12 13:10-14:10',
        'a 10-12 14:20-15:20',
        'a 10-12 15:30-16:00',
      ]);
    });

    test('an active session blocks until its planned end plus the break', () {
      final now = manilaMs(10, 12, 12);
      final result = _plan(
        now: now,
        tasks: [task('a', effort: 60)],
        sessions: [
          session(
            'act',
            'other',
            start: manilaMs(10, 12, 11, 30),
            minutes: 60,
            status: SessionStatus.active,
            segmentStartedAt: manilaMs(10, 12, 11, 30),
          ),
        ],
      );
      // Planned 11:30-12:30, running since 11:30: busy until 12:30, +10 break.
      expect(plannedText(result), ['a 10-12 12:40-13:40']);
    });

    test('an active session that overran blocks from now with a break', () {
      final now = manilaMs(10, 12, 13);
      final result = _plan(
        now: now,
        tasks: [task('a', effort: 60)],
        sessions: [
          session(
            'act',
            'other',
            start: manilaMs(10, 12, 11, 30),
            minutes: 60,
            status: SessionStatus.active,
            segmentStartedAt: manilaMs(10, 12, 11, 30),
          ),
        ],
      );
      // 90 minutes elapsed of 60 planned: the end is now (13:00); +10 break.
      expect(plannedText(result), ['a 10-12 13:10-14:10']);
    });

    test('a paused session blocks the time it still needs', () {
      final now = manilaMs(10, 12, 12);
      final result = _plan(
        now: now,
        tasks: [task('a', effort: 60)],
        sessions: [
          session(
            'p',
            'other',
            start: manilaMs(10, 12, 11),
            minutes: 120,
            status: SessionStatus.paused,
            accumulatedSeconds: 30 * 60,
          ),
        ],
      );
      // Planned 11:00-13:00; only 30 of 120 minutes done, so it needs 90 more
      // minutes from now: busy until 13:30, +10 break.
      expect(plannedText(result), ['a 10-12 13:40-14:40']);
    });

    test(
      'a completed session blocks its real interval, not the planned one',
      () {
        final result = _plan(
          now: manilaMs(10, 12, 10),
          tasks: [task('a', effort: 60)],
          sessions: [
            // Planned for tomorrow 09:00, done today 09:30-10:00.
            session(
              'done',
              'other',
              start: manilaMs(10, 13, 9),
              status: SessionStatus.completed,
              startedAt: manilaMs(10, 12, 9, 30),
              endedAt: manilaMs(10, 12, 10),
            ),
          ],
        );
        // Real interval ends at 10:00, so the break holds the plan to 10:10.
        expect(plannedText(result), ['a 10-12 10:10-11:10']);
      },
    );

    test(
      'a completed session without real times blocks its planned interval',
      () {
        final result = _plan(
          tasks: [task('a', effort: 60)],
          sessions: [
            session(
              'done',
              'other',
              start: manilaMs(10, 12, 9),
              status: SessionStatus.completed,
            ),
          ],
        );
        expect(plannedText(result), ['a 10-12 10:10-11:10']);
      },
    );

    test('a skipped session blocks its slot too', () {
      final result = _plan(
        tasks: [task('a', effort: 60)],
        sessions: [
          session(
            'skip',
            'other',
            start: manilaMs(10, 12, 9),
            status: SessionStatus.skipped,
          ),
        ],
      );
      expect(plannedText(result), ['a 10-12 10:10-11:10']);
    });

    test('a skipped session does not count toward the daily limit, a '
        'completed one does', () {
      List<String> run(SessionStatus status) => plannedText(
        _plan(
          tasks: [task('a', effort: 60)],
          settings: _settings(limit: 60),
          sessions: [
            session('s', 'other', start: manilaMs(10, 12, 9), status: status),
          ],
        ),
      );
      expect(run(SessionStatus.skipped), ['a 10-12 10:10-11:10']);
      expect(run(SessionStatus.completed), ['a 10-13 09:00-10:00']);
    });

    test('an ad-hoc session is busy time and counts toward the limit', () {
      final result = _plan(
        tasks: [task('a', effort: 60)],
        settings: _settings(limit: 90),
        sessions: [
          session('adhoc', 'other', start: manilaMs(10, 12, 9), adHoc: true),
        ],
      );
      // 60 of the 90 minutes are taken: a 30 minute session fits after the
      // break, the other 30 minutes move to tomorrow.
      expect(plannedText(result), [
        'a 10-12 10:10-10:40',
        'a 10-13 09:00-09:30',
      ]);
    });

    test('an unpinned planned session inside the horizon is replaced, not '
        'avoided', () {
      final result = _plan(
        tasks: [task('a', effort: 60)],
        sessions: [session('old', 'a', start: manilaMs(10, 12, 9))],
      );
      expect(plannedText(result), ['a 10-12 09:00-10:00']);
    });

    test('an unpinned planned session outside the horizon is kept clear', () {
      final result = _plan(
        tasks: [task('a', effort: 180)],
        config: _manySessions,
        horizonStart: date(2026, 10, 12),
        horizonEnd: date(2026, 10, 12),
        sessions: [session('later', 'a', start: manilaMs(10, 13, 9))],
      );
      // The 13th session (60 min) is already planned later and subtracted
      // from the effort: 120 minutes remain to place on the 12th.
      expect(plannedText(result), [
        'a 10-12 09:00-10:00',
        'a 10-12 10:10-11:10',
      ]);
    });

    test('a past unpinned session is missed work and blocks nothing', () {
      final result = _plan(
        now: manilaMs(10, 12, 12),
        tasks: [task('a', effort: 60)],
        sessions: [session('missed', 'a', start: manilaMs(10, 12, 9))],
      );
      expect(plannedText(result), ['a 10-12 12:00-13:00']);
    });
  });

  group('no time at all', () {
    test('zero availability reports noAvailability for every task', () {
      final result = _plan(
        tasks: [task('a', effort: 60), task('b', effort: 90)],
        availability: const [],
      );
      expect(result.sessions, isEmpty);
      expect(result.unscheduled.map((u) => u.reason), [
        UnscheduledReason.noAvailability,
        UnscheduledReason.noAvailability,
      ]);
      expect(result.capacity.availableMinutes, 0);
      expect(result.capacity.requiredMinutes, 150);
      expect(result.warnings, contains(const TermOverload(150)));
    });

    test('only disabled windows count as no availability', () {
      final result = _plan(
        tasks: [task('a', effort: 60)],
        availability: [
          AvailabilityWindow(
            dayOfWeek: 1,
            startMinute: 540,
            endMinute: 1020,
            enabled: false,
          ),
        ],
      );
      expect(
        result.unscheduled.single.reason,
        UnscheduledReason.noAvailability,
      );
    });

    test('availability swallowed by exceptions is notEnoughTime, not '
        'noAvailability', () {
      final result = _plan(
        tasks: [task('a', effort: 60, deadline: civil(2026, 10, 13, 17))],
        exceptions: [
          for (final d in [12, 13])
            AvailabilityException(
              date: date(2026, 10, d),
              startMinute: 0,
              endMinute: 1440,
            ),
        ],
      );
      expect(result.unscheduled.single.reason, UnscheduledReason.notEnoughTime);
    });

    test('a task already fully covered is not unscheduled even with no '
        'availability', () {
      final result = _plan(
        tasks: [task('a', effort: 60)],
        availability: const [],
        sessions: [session('p', 'a', start: manilaMs(10, 13, 9), pinned: true)],
      );
      expect(result.unscheduled, isEmpty);
    });
  });

  group('overdue tasks', () {
    test('overdue tasks go first, ignore their deadline and say why', () {
      final result = _plan(
        tasks: [
          task('fresh', effort: 60, priority: TaskPriority.high),
          task('late', effort: 60, deadline: civil(2026, 10, 9, 12)),
        ],
      );
      expect(plannedText(result), [
        'late 10-12 09:00-10:00',
        'fresh 10-12 10:10-11:10',
      ]);
      expect(result.sessions.first.reasons, [const OverdueReason()]);
      expect(result.warnings.whereType<TaskOverdue>().single.taskKey, 'late');
      expect(result.warnings.whereType<DeadlineAtRisk>(), isEmpty);
    });

    test('all tasks overdue still get the earliest free slots', () {
      final result = _plan(
        tasks: [
          task('a', effort: 60, deadline: civil(2026, 10, 9, 12)),
          task('b', effort: 60, deadline: civil(2026, 10, 8, 12)),
          task('c', effort: 60, deadline: civil(2026, 10, 8, 12)),
        ],
      );
      // Earliest deadline first; b and c tie on deadline, createdAt, so key.
      expect(plannedText(result), [
        'b 10-12 09:00-10:00',
        'c 10-12 10:10-11:10',
        'a 10-12 11:20-12:20',
      ]);
      expect(result.warnings.whereType<TaskOverdue>().map((w) => w.taskKey), [
        'b',
        'c',
        'a',
      ]);
    });

    test('overdue effort that does not fit the horizon is notEnoughTime', () {
      final result = _plan(
        tasks: [task('a', effort: 6000, deadline: civil(2026, 10, 9, 12))],
        config: _manySessions,
        settings: _settings(limit: 120),
      );
      expect(result.unscheduled.single.reason, UnscheduledReason.notEnoughTime);
      expect(result.warnings.whereType<DeadlineAtRisk>(), isEmpty);
    });
  });

  group('the horizon', () {
    test('sessions stay inside an explicit horizon', () {
      final result = _plan(
        tasks: [task('a', effort: 600)],
        horizonStart: date(2026, 10, 12),
        horizonEnd: date(2026, 10, 13),
      );
      expect(placedMinutes(result, 'a'), 240);
      expect(
        result.sessions.every(
          (s) => stamp(sendableManila, s.endUtcMs).compareTo('10-14') < 0,
        ),
        isTrue,
      );
      expect(result.unscheduled.single.minutes, 360);
    });

    test('a task due in 8 months: only the first 8 weeks are planned and '
        'the rest is planned later', () {
      final result = _plan(
        tasks: [task('big', effort: 6000, deadline: civil(2027, 6, 1))],
        settings: _settings(limit: 60),
      );
      // 56 days x at most 60 minutes, minus weekends (no availability).
      final placed = placedMinutes(result, 'big');
      expect(placed, greaterThan(0));
      expect(result.horizonEnd, date(2026, 10, 12).addDays(55));
      final item = result.unscheduled.single;
      expect(item.minutes, 6000 - placed);
      expect(item.reason, UnscheduledReason.beyondPlanningWindow);
      expect(item.plannedLaterFrom, date(2026, 10, 12).addDays(56));
      expect(result.warnings.whereType<TermOverload>(), isEmpty);
    });
  });

  group('reason codes ("Why here?")', () {
    // One short task on Monday 12 Oct unless a test says otherwise, so the
    // first session's reason list is the whole story.
    List<SessionReason> firstReasons(
      List<PlanTask> tasks, {
      SchedulerConfig config = const SchedulerConfig(),
      String key = 'a',
    }) => _plan(
      tasks: tasks,
      config: config,
    ).sessions.firstWhere((s) => s.taskKey == key).reasons;

    PlanTask t({
      String key = 'a',
      CivilDateTime? deadline,
      TaskPriority priority = TaskPriority.medium,
      TaskType type = TaskType.assignment,
      int? weight,
      int effort = 30,
    }) => task(
      key,
      deadline: deadline ?? civil(2026, 10, 20, 23, 59),
      priority: priority,
      type: type,
      gradeWeightPct: weight,
      effort: effort,
    );

    test('a plain task far from its deadline has only fitsBeforeDeadline', () {
      expect(firstReasons([t()]), [const FitsBeforeDeadlineReason()]);
    });

    group('deadlineSoon', () {
      test('carries the days left on the session day', () {
        expect(firstReasons([t(deadline: civil(2026, 10, 12, 23, 59))]), [
          const DeadlineSoonReason(0),
          const FitsBeforeDeadlineReason(),
        ]);
        expect(firstReasons([t(deadline: civil(2026, 10, 13, 23, 59))]), [
          const DeadlineSoonReason(1),
          const FitsBeforeDeadlineReason(),
        ]);
        expect(firstReasons([t(deadline: civil(2026, 10, 14, 23, 59))]), [
          const DeadlineSoonReason(2),
          const FitsBeforeDeadlineReason(),
        ]);
      });

      test('a deadline 3 days out is not soon', () {
        expect(firstReasons([t(deadline: civil(2026, 10, 15, 23, 59))]), [
          const FitsBeforeDeadlineReason(),
        ]);
      });

      test(
        'daysLeft is counted from the day of the session, not from today',
        () {
          // Monday has no availability, so the session lands on Tuesday 13 Oct:
          // one day before a Wednesday deadline.
          final result = _plan(
            tasks: [t(deadline: civil(2026, 10, 14, 23, 59))],
            availability: weekly([2], 9 * 60, 17 * 60),
          );
          expect(
            result.sessions.single.reasons.first,
            const DeadlineSoonReason(1),
          );
        },
      );

      test('deadlineSoonDays in the configuration moves the boundary', () {
        const none = SchedulerConfig(deadlineSoonDays: 0);
        const wide = SchedulerConfig(deadlineSoonDays: 5);
        expect(
          firstReasons([
            t(deadline: civil(2026, 10, 13, 23, 59)),
          ], config: none),
          [const FitsBeforeDeadlineReason()],
        );
        expect(
          firstReasons([
            t(deadline: civil(2026, 10, 12, 23, 59)),
          ], config: none),
          [const DeadlineSoonReason(0), const FitsBeforeDeadlineReason()],
        );
        expect(
          firstReasons([
            t(deadline: civil(2026, 10, 17, 23, 59)),
          ], config: wide),
          [const DeadlineSoonReason(5), const FitsBeforeDeadlineReason()],
        );
        expect(
          firstReasons([
            t(deadline: civil(2026, 10, 18, 23, 59)),
          ], config: wide),
          [const FitsBeforeDeadlineReason()],
        );
      });
    });

    group('highPriority', () {
      test('only a high-priority task has it', () {
        expect(firstReasons([t(priority: TaskPriority.high)]), [
          const HighPriorityReason(),
          const FitsBeforeDeadlineReason(),
        ]);
        expect(firstReasons([t(priority: TaskPriority.medium)]), [
          const FitsBeforeDeadlineReason(),
        ]);
        expect(firstReasons([t(priority: TaskPriority.low)]), [
          const FitsBeforeDeadlineReason(),
        ]);
      });
    });

    group('highImportance', () {
      test('a grade weight of exactly 60 % is at the threshold and counts', () {
        expect(firstReasons([t(weight: 60)]), [
          const HighImportanceReason(0.6),
          const FitsBeforeDeadlineReason(),
        ]);
      });

      test('59 % is below the threshold', () {
        expect(firstReasons([t(weight: 59)]), [
          const FitsBeforeDeadlineReason(),
        ]);
      });

      test('a set weight overrides a high type default', () {
        expect(firstReasons([t(type: TaskType.project, weight: 10)]), [
          const FitsBeforeDeadlineReason(),
        ]);
        expect(firstReasons([t(type: TaskType.reading, weight: 100)]), [
          const HighImportanceReason(1.0),
          const FitsBeforeDeadlineReason(),
        ]);
      });

      test('the type default counts when no weight is set (project 0.6)', () {
        expect(firstReasons([t(type: TaskType.project)]), [
          const HighImportanceReason(0.6),
          const FitsBeforeDeadlineReason(),
        ]);
        expect(firstReasons([t(type: TaskType.quiz)]), [
          const FitsBeforeDeadlineReason(),
        ]);
      });

      test('an exam is important, after its revision window code', () {
        expect(firstReasons([t(type: TaskType.exam)]), [
          const ExamRevisionWindowReason(7),
          const HighImportanceReason(0.8),
          const FitsBeforeDeadlineReason(),
        ]);
      });

      test(
        'highImportanceThreshold in the configuration moves the boundary',
        () {
          const low = SchedulerConfig(highImportanceThreshold: 0.4);
          const high = SchedulerConfig(highImportanceThreshold: 0.9);
          // Assignment default importance is 0.4: at the threshold it counts.
          expect(firstReasons([t()], config: low), [
            const HighImportanceReason(0.4),
            const FitsBeforeDeadlineReason(),
          ]);
          // An exam (0.8) no longer qualifies.
          expect(firstReasons([t(type: TaskType.exam)], config: high), [
            const ExamRevisionWindowReason(7),
            const FitsBeforeDeadlineReason(),
          ]);
        },
      );
    });

    group('highestScore', () {
      test('the first-ranked of two competing tasks has it, the other not', () {
        final tasks = [t(key: 'a', priority: TaskPriority.high), t(key: 'b')];
        final result = _plan(tasks: tasks);
        expect(result.sessions.map((s) => s.taskKey), ['a', 'b']);
        expect(result.sessions[0].reasons, [
          const HighPriorityReason(),
          const HighestScoreReason(),
          const FitsBeforeDeadlineReason(),
        ]);
        expect(result.sessions[1].reasons, [const FitsBeforeDeadlineReason()]);
      });

      test('a lone task never has it', () {
        expect(
          firstReasons([t(priority: TaskPriority.high)]),
          isNot(contains(const HighestScoreReason())),
        );
      });

      test('a task alone on a later day loses it once its rival is done', () {
        // 'a' needs two days (one session a day), 'b' one session: on day two
        // only 'a' competes.
        final result = _plan(
          tasks: [
            t(key: 'a', priority: TaskPriority.high, effort: 120),
            t(key: 'b'),
          ],
          config: const SchedulerConfig(maxSessionsPerTaskPerDay: 1),
        );
        final aSessions = result.sessions.where((s) => s.taskKey == 'a');
        expect(aSessions.first.reasons, contains(const HighestScoreReason()));
        expect(
          aSessions.last.reasons,
          isNot(contains(const HighestScoreReason())),
        );
      });
    });

    group('full order', () {
      test('deadlineSoon, highPriority, highImportance, highestScore, split, '
          'fitsBeforeDeadline', () {
        final result = _plan(
          tasks: [
            t(
              key: 'a',
              type: TaskType.project,
              priority: TaskPriority.high,
              effort: 120,
              deadline: civil(2026, 10, 13, 23, 59),
            ),
            t(key: 'z', priority: TaskPriority.low),
          ],
        );
        final a = result.sessions.where((s) => s.taskKey == 'a').toList();
        expect(a, hasLength(2));
        expect(a[0].reasons, [
          const DeadlineSoonReason(1),
          const HighPriorityReason(),
          const HighImportanceReason(0.6),
          const HighestScoreReason(),
          const SplitLargeTaskReason(1, 2),
          const FitsBeforeDeadlineReason(),
        ]);
        expect(a[1].reasons, [
          const DeadlineSoonReason(1),
          const HighPriorityReason(),
          const HighImportanceReason(0.6),
          const HighestScoreReason(),
          const SplitLargeTaskReason(2, 2),
          const FitsBeforeDeadlineReason(),
        ]);
      });

      test('an exam in its window puts the revision code first', () {
        final result = _plan(
          tasks: [
            t(
              key: 'e',
              type: TaskType.exam,
              priority: TaskPriority.high,
              deadline: civil(2026, 10, 14, 23, 59),
            ),
            t(key: 'z', priority: TaskPriority.low),
          ],
        );
        expect(result.sessions.first.reasons, [
          const ExamRevisionWindowReason(2),
          const DeadlineSoonReason(2),
          const HighPriorityReason(),
          const HighImportanceReason(0.8),
          const HighestScoreReason(),
          const FitsBeforeDeadlineReason(),
        ]);
      });

      test('an overdue task has only overdue (and its split numbering)', () {
        final result = _plan(
          tasks: [
            t(
              key: 'late',
              type: TaskType.project,
              priority: TaskPriority.high,
              deadline: civil(2026, 10, 9, 12),
            ),
            t(
              key: 'late2',
              type: TaskType.project,
              priority: TaskPriority.high,
              effort: 120,
              deadline: civil(2026, 10, 10, 12),
            ),
          ],
        );
        final late = result.sessions.where((s) => s.taskKey == 'late');
        expect(late.single.reasons, [const OverdueReason()]);
        final late2 = result.sessions
            .where((s) => s.taskKey == 'late2')
            .toList();
        expect(late2.map((s) => s.reasons), [
          [const OverdueReason(), const SplitLargeTaskReason(1, 2)],
          [const OverdueReason(), const SplitLargeTaskReason(2, 2)],
        ]);
      });
    });
  });

  group('daylight saving time', () {
    test('a spring-forward day has 3 real hours between 01:00 and 05:00', () {
      final ny = newYork();
      // Friday 6 March 2026 12:00 New York = 17:00Z.
      final result = plan(
        input(
          now: utcMs(2026, 3, 6, 17),
          zone: ny,
          tasks: [task('a', effort: 600, deadline: civil(2026, 3, 8, 23, 59))],
          availability: [
            AvailabilityWindow(dayOfWeek: 7, startMinute: 60, endMinute: 300),
          ],
          settings: _settings(),
          config: _manySessions,
        ),
      );
      final sunday = result.sessions;
      // 06:00Z-09:00Z: sessions of 60, 60, 30 real minutes with 10 breaks.
      expect(sunday.map(minutesOf), [60, 60, 40]);
      expect(sunday.first.startUtcMs, utcMs(2026, 3, 8, 6));
      expect(sunday.last.endUtcMs, utcMs(2026, 3, 8, 9));
      expect(plannedText(result, ny).first, 'a 03-08 01:00-03:00');
      // Nothing lands in the 02:00-03:00 local hour that does not exist.
      for (final s in sunday) {
        final startLocal = ny.fromInstant(s.startUtcMs).minuteOfDay;
        expect(startLocal >= 120 && startLocal < 180, isFalse);
      }
    });

    test('a fall-back day has 4 real hours between 00:00 and 03:00', () {
      final ny = newYork();
      // Friday 30 October 2026 12:00 New York (EDT) = 16:00Z.
      final result = plan(
        input(
          now: utcMs(2026, 10, 30, 16),
          zone: ny,
          tasks: [task('a', effort: 600, deadline: civil(2026, 11, 1, 23, 59))],
          availability: [
            AvailabilityWindow(dayOfWeek: 7, startMinute: 0, endMinute: 180),
          ],
          settings: _settings(),
          config: _manySessions,
        ),
      );
      // 04:00Z-08:00Z = 240 real minutes: 60+10+60+10+60+10+30.
      expect(result.sessions.map(minutesOf), [60, 60, 60, 30]);
      expect(result.sessions.first.startUtcMs, utcMs(2026, 11, 1, 4));
      expect(result.sessions.last.endUtcMs, utcMs(2026, 11, 1, 8, 0));
    });

    test('a pinned session on a DST day keeps its break in real minutes', () {
      final ny = newYork();
      // Pinned 03:00-04:00 EDT (07:00Z-08:00Z) on the spring-forward day.
      final result = plan(
        input(
          now: utcMs(2026, 3, 6, 17),
          zone: ny,
          tasks: [task('a', effort: 600, deadline: civil(2026, 3, 8, 23, 59))],
          sessions: [
            session('p', 'x', start: utcMs(2026, 3, 8, 7), pinned: true),
          ],
          availability: [
            AvailabilityWindow(dayOfWeek: 7, startMinute: 60, endMinute: 300),
          ],
          settings: _settings(),
          config: _manySessions,
        ),
      );
      // Free: 06:00Z-06:50Z (before the pin's break) and 08:10Z-09:00Z.
      expect(
        [for (final s in result.sessions) (s.startUtcMs, s.endUtcMs)],
        [
          (utcMs(2026, 3, 8, 6), utcMs(2026, 3, 8, 6, 50)),
          (utcMs(2026, 3, 8, 8, 10), utcMs(2026, 3, 8, 9)),
        ],
      );
    });
  });
}
