import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';
import 'support/format.dart';

// Monday 2026-10-12, 08:00 Manila (UTC+8).
final _now = manilaMs(10, 12, 8);
final _weekdays = weekly([1, 2, 3, 4, 5], 9 * 60, 17 * 60);

const _manySessions = SchedulerConfig(maxSessionsPerTaskPerDay: 10);

ScheduleResult _plan({
  int? now,
  List<PlanTask>? tasks,
  List<ExistingSession> sessions = const [],
  List<AvailabilityWindow>? availability,
  List<AvailabilityException> exceptions = const [],
  int limit = 600,
  int breakMinutes = 10,
  SchedulerConfig config = const SchedulerConfig(),
  ZoneConverter? zone,
}) => plan(
  input(
    now: now ?? _now,
    zone: zone,
    tasks: tasks ?? [task('a', effort: 600)],
    sessions: sessions,
    availability: availability ?? _weekdays,
    exceptions: exceptions,
    settings: defaultSettings(dailyLimit: limit, breakMinutes: breakMinutes),
    config: config,
  ),
);

ExistingSession _pin(
  String key, {
  int hour = 12,
  int minute = 0,
  int minutes = 60,
  int day = 12,
  String taskKey = 'a',
  bool adHoc = false,
}) => session(
  key,
  taskKey,
  start: manilaMs(10, day, hour, minute),
  minutes: minutes,
  pinned: true,
  adHoc: adHoc,
);

List<PinnedConflict> _conflicts(ScheduleResult r) =>
    r.warnings.whereType<PinnedConflict>().toList();

PinnedConflict _c(String key, PinnedConflictKind kind) =>
    PinnedConflict(key, kind);

void main() {
  group('pinned sessions are never moved, deleted or overlapped', () {
    test('proposals avoid a pinned session and keep a break on both sides', () {
      final pin = _pin('p');
      final result = _plan(
        config: _manySessions,
        sessions: [pin],
        tasks: [task('a', effort: 600), task('x', effort: 0)],
      );
      expect(result.sessions, isNotEmpty);
      for (final s in result.sessions) {
        final overlaps =
            s.startUtcMs < pin.plannedEndUtcMs &&
            s.endUtcMs > pin.plannedStartUtcMs;
        expect(overlaps, isFalse, reason: fmt(s));
        // At least the break (10 minutes) away from the pinned interval.
        final gapBefore = pin.plannedStartUtcMs - s.endUtcMs;
        final gapAfter = s.startUtcMs - pin.plannedEndUtcMs;
        final nearest = [
          if (s.endUtcMs <= pin.plannedStartUtcMs) gapBefore,
          if (s.startUtcMs >= pin.plannedEndUtcMs) gapAfter,
        ].reduce((a, b) => a < b ? a : b);
        expect(nearest, greaterThanOrEqualTo(10 * 60000), reason: fmt(s));
      }
    });

    test('the free time around a pinned session is cut exactly', () {
      final result = _plan(
        config: _manySessions,
        sessions: [_pin('p', hour: 12, taskKey: 'other')],
        tasks: [task('a', effort: 300), task('other', effort: 0)],
      );
      expect(plannedText(result), [
        'a 10-12 09:00-10:00',
        'a 10-12 10:10-11:10',
        'a 10-12 11:20-11:50',
        'a 10-12 13:10-14:10',
        'a 10-12 14:20-15:20',
        'a 10-12 15:30-16:00',
      ]);
    });

    test('a pinned session is never part of the proposal', () {
      final result = _plan(
        sessions: [_pin('p')],
        tasks: [task('a', effort: 120)],
      );
      // 60 of the 120 minutes are pinned: only 60 are proposed.
      expect(placedMinutes(result, 'a'), 60);
      expect(
        result.sessions.where(
          (s) => s.startUtcMs == manilaMs(10, 12, 12) && minutesOf(s) == 60,
        ),
        isEmpty,
      );
    });

    test('pinned sessions of other tasks are busy time too', () {
      final result = _plan(
        sessions: [_pin('p', hour: 9, taskKey: 'other')],
        tasks: [task('a', effort: 60), task('other', effort: 0)],
      );
      expect(plannedText(result), ['a 10-12 10:10-11:10']);
    });

    test(
      'pinned sessions on the same day close together are all kept clear',
      () {
        final result = _plan(
          sessions: [
            _pin('p1', hour: 9, taskKey: 'other'),
            _pin('p2', hour: 10, minute: 20, taskKey: 'other'),
          ],
          tasks: [task('a', effort: 60), task('other', effort: 0)],
        );
        // Free time starts 11:30 (10:20-11:20 plus break), earlier gaps vanish.
        expect(plannedText(result), ['a 10-12 11:30-12:30']);
      },
    );

    test('a zero break lets proposals touch a pinned session', () {
      final result = _plan(
        breakMinutes: 0,
        sessions: [_pin('p', hour: 9, taskKey: 'other')],
        tasks: [task('a', effort: 60), task('other', effort: 0)],
      );
      expect(plannedText(result), ['a 10-12 10:00-11:00']);
    });
  });

  group('pinned sessions count against the daily limit', () {
    test('minutes pinned today leave less for generated sessions', () {
      final result = _plan(
        limit: 120,
        config: _manySessions,
        sessions: [_pin('p', hour: 9, taskKey: 'other')],
        tasks: [task('a', effort: 300), task('other', effort: 0)],
      );
      // 60 of today's 120 are pinned: one 60 minute session today.
      final today = plannedText(result).where((t) => t.contains('10-12'));
      expect(today, ['a 10-12 10:10-11:10']);
    });

    test('a limit exactly used up by pinned sessions leaves the day empty '
        'and reports no overload', () {
      final result = _plan(
        limit: 120,
        sessions: [
          _pin('p1', hour: 9, taskKey: 'other'),
          _pin('p2', hour: 11, taskKey: 'other'),
        ],
        tasks: [task('a', effort: 60), task('other', effort: 0)],
      );
      expect(plannedText(result), ['a 10-13 09:00-10:00']);
      expect(result.warnings.whereType<OverloadedDay>(), isEmpty);
      expect(_conflicts(result), isEmpty);
    });

    test('pinned sessions beyond the limit give an overloaded day and a '
        'conflict on the session that crosses it', () {
      final result = _plan(
        limit: 120,
        sessions: [
          _pin('p1', hour: 9, minutes: 100, taskKey: 'other'),
          _pin('p2', hour: 12, minutes: 50, taskKey: 'other'),
        ],
        tasks: [task('a', effort: 60), task('other', effort: 0)],
      );
      expect(
        result.warnings.whereType<OverloadedDay>().single,
        OverloadedDay(date(2026, 10, 12), 30),
      );
      expect(_conflicts(result), [_c('p2', PinnedConflictKind.overDailyLimit)]);
      expect(plannedText(result), ['a 10-13 09:00-10:00']);
    });

    test(
      'an ad-hoc pinned session over the limit is an overloaded day too',
      () {
        final result = _plan(
          limit: 60,
          sessions: [
            _pin('adhoc', hour: 9, minutes: 90, adHoc: true, taskKey: 'other'),
          ],
          tasks: [task('a', effort: 60), task('other', effort: 0)],
        );
        expect(
          result.warnings.whereType<OverloadedDay>().single,
          OverloadedDay(date(2026, 10, 12), 30),
        );
      },
    );

    test('completed study today counts toward the day alongside pinned '
        'sessions', () {
      final result = _plan(
        now: manilaMs(10, 12, 12),
        limit: 120,
        sessions: [
          session(
            'done',
            'other',
            start: manilaMs(10, 12, 9),
            minutes: 90,
            status: SessionStatus.completed,
          ),
          _pin('p', hour: 14, minutes: 60, taskKey: 'other'),
        ],
        tasks: [task('a', effort: 60), task('other', effort: 0)],
      );
      expect(
        result.warnings.whereType<OverloadedDay>().single,
        OverloadedDay(date(2026, 10, 12), 30),
      );
      expect(_conflicts(result), [_c('p', PinnedConflictKind.overDailyLimit)]);
    });

    test('a pinned session on a later day is counted on that day only', () {
      final result = _plan(
        limit: 60,
        sessions: [_pin('p', day: 13, hour: 9, minutes: 60, taskKey: 'other')],
        tasks: [task('a', effort: 120), task('other', effort: 0)],
      );
      expect(plannedText(result).first, 'a 10-12 09:00-10:00');
      // Tuesday's 60 are all pinned, so the rest waits for Wednesday.
      expect(plannedText(result).last, 'a 10-14 09:00-10:00');
    });

    test('the limit cutting the allocation while a task due tomorrow still '
        'has effort gives an overloaded day', () {
      final result = _plan(
        limit: 60,
        tasks: [task('a', effort: 180, deadline: civil(2026, 10, 13, 23, 59))],
      );
      // 60 on Monday, 60 on Tuesday; 60 minutes cannot be placed. Tuesday is
      // the day closest to the deadline on which the limit was reached.
      expect(
        result.warnings.whereType<OverloadedDay>().single,
        OverloadedDay(date(2026, 10, 13), 60),
      );
      expect(
        result.warnings.whereType<DeadlineAtRisk>().single.minutesShort,
        60,
      );
    });

    test('a day that is full only for lack of free time is not overloaded', () {
      final result = _plan(
        limit: 600,
        availability: weekly([1, 2], 9 * 60, 10 * 60),
        tasks: [task('a', effort: 600, deadline: civil(2026, 10, 13, 23, 59))],
      );
      expect(result.warnings.whereType<OverloadedDay>(), isEmpty);
      expect(result.warnings.whereType<DeadlineAtRisk>(), hasLength(1));
    });
  });

  group('pinned conflicts', () {
    group('outsideAvailability', () {
      test('availability changed so the session is now outside', () {
        final result = _plan(sessions: [_pin('p', hour: 17, minute: 30)]);
        expect(_conflicts(result), [
          _c('p', PinnedConflictKind.outsideAvailability),
        ]);
      });

      test('partly outside counts', () {
        expect(_conflicts(_plan(sessions: [_pin('p', hour: 16, minute: 30)])), [
          _c('p', PinnedConflictKind.outsideAvailability),
        ]);
        expect(_conflicts(_plan(sessions: [_pin('p', hour: 8, minute: 30)])), [
          _c('p', PinnedConflictKind.outsideAvailability),
        ]);
      });

      test('exactly at the window edges is fine', () {
        expect(_conflicts(_plan(sessions: [_pin('p', hour: 9)])), isEmpty);
        expect(_conflicts(_plan(sessions: [_pin('p', hour: 16)])), isEmpty);
        expect(
          _conflicts(_plan(sessions: [_pin('p', hour: 9, minutes: 480)])),
          isEmpty,
        );
      });

      test('one minute over the window end is a conflict', () {
        expect(
          _conflicts(_plan(sessions: [_pin('p', hour: 16, minutes: 61)])),
          [_c('p', PinnedConflictKind.outsideAvailability)],
        );
      });

      test('a session across two touching windows is inside', () {
        final result = _plan(
          availability: [
            AvailabilityWindow(dayOfWeek: 1, startMinute: 540, endMinute: 720),
            AvailabilityWindow(dayOfWeek: 1, startMinute: 720, endMinute: 900),
          ],
          sessions: [_pin('p', hour: 11, minute: 30)],
        );
        expect(_conflicts(result), isEmpty);
      });

      test('a session across a gap between windows is outside', () {
        final result = _plan(
          availability: [
            AvailabilityWindow(dayOfWeek: 1, startMinute: 540, endMinute: 720),
            AvailabilityWindow(dayOfWeek: 1, startMinute: 725, endMinute: 900),
          ],
          sessions: [_pin('p', hour: 11, minute: 30)],
        );
        expect(_conflicts(result), [
          _c('p', PinnedConflictKind.outsideAvailability),
        ]);
      });

      test('a day with no availability, or a disabled window, is outside', () {
        expect(_conflicts(_plan(sessions: [_pin('p', day: 17, hour: 10)])), [
          _c('p', PinnedConflictKind.outsideAvailability),
        ]);
        final result = _plan(
          availability: [
            AvailabilityWindow(
              dayOfWeek: 1,
              startMinute: 540,
              endMinute: 1020,
              enabled: false,
            ),
          ],
          sessions: [_pin('p', hour: 10)],
        );
        expect(_conflicts(result), [
          _c('p', PinnedConflictKind.outsideAvailability),
        ]);
      });

      test('an ad-hoc session is exempt', () {
        final result = _plan(sessions: [_pin('p', hour: 19, adHoc: true)]);
        expect(_conflicts(result), isEmpty);
      });

      test(
        'a session across midnight is inside only when the windows touch',
        () {
          List<AvailabilityWindow> windows({required int secondStart}) => [
            AvailabilityWindow(
              dayOfWeek: 1,
              startMinute: 1200,
              endMinute: 1440,
            ),
            AvailabilityWindow(
              dayOfWeek: 2,
              startMinute: secondStart,
              endMinute: 120,
            ),
          ];
          final across = _pin('p', hour: 23, minute: 30);
          expect(
            _conflicts(
              _plan(availability: windows(secondStart: 0), sessions: [across]),
            ),
            isEmpty,
          );
          expect(
            _conflicts(
              _plan(availability: windows(secondStart: 30), sessions: [across]),
            ),
            [_c('p', PinnedConflictKind.outsideAvailability)],
          );
        },
      );
    });

    group('overlapsBusyTime', () {
      AvailabilityException busy(int fromHour, int toHour) =>
          AvailabilityException(
            date: date(2026, 10, 12),
            startMinute: fromHour * 60,
            endMinute: toHour * 60,
          );

      test('inside an exception', () {
        final result = _plan(
          exceptions: [busy(11, 13)],
          sessions: [_pin('p', hour: 12)],
        );
        expect(_conflicts(result), [
          _c('p', PinnedConflictKind.overlapsBusyTime),
        ]);
      });

      test('partly inside an exception', () {
        final result = _plan(
          exceptions: [busy(13, 14)],
          sessions: [_pin('p', hour: 12, minute: 30)],
        );
        expect(_conflicts(result), [
          _c('p', PinnedConflictKind.overlapsBusyTime),
        ]);
      });

      test('touching an exception edge is not an overlap', () {
        final result = _plan(
          exceptions: [busy(13, 14)],
          sessions: [_pin('p', hour: 12)],
        );
        expect(_conflicts(result), isEmpty);
      });

      test('two overlapping pinned sessions are both reported', () {
        final result = _plan(
          sessions: [_pin('p1', hour: 12), _pin('p2', hour: 12, minute: 30)],
        );
        expect(_conflicts(result), [
          _c('p1', PinnedConflictKind.overlapsBusyTime),
          _c('p2', PinnedConflictKind.overlapsBusyTime),
        ]);
      });

      test('back-to-back pinned sessions do not conflict (the break is only '
          'kept for generated sessions)', () {
        final result = _plan(
          sessions: [_pin('p1', hour: 12), _pin('p2', hour: 13)],
        );
        expect(_conflicts(result), isEmpty);
      });

      test('overlapping an ad-hoc, a skipped or a completed session', () {
        for (final status in [SessionStatus.skipped, SessionStatus.completed]) {
          final result = _plan(
            sessions: [
              _pin('p', hour: 12),
              session(
                'other-${status.name}',
                'a',
                start: manilaMs(10, 12, 12, 30),
                status: status,
              ),
            ],
          );
          expect(_conflicts(result), [
            _c('p', PinnedConflictKind.overlapsBusyTime),
          ], reason: status.name);
        }
        final adHoc = _plan(
          sessions: [
            _pin('p', hour: 12),
            _pin('adhoc', hour: 12, minute: 30, adHoc: true),
          ],
        );
        expect(_conflicts(adHoc).map((c) => c.sessionKey), ['p', 'adhoc']);
        expect(
          _conflicts(adHoc)
              .every((c) => c.kind == PinnedConflictKind.overlapsBusyTime),
          isTrue,
        );
      });

      test('an ad-hoc session is not exempt from overlap', () {
        final result = _plan(
          exceptions: [busy(11, 13)],
          sessions: [_pin('p', hour: 12, adHoc: true)],
        );
        expect(_conflicts(result), [
          _c('p', PinnedConflictKind.overlapsBusyTime),
        ]);
      });

      test('an unpinned planned session in the horizon is replaced, so it '
          'is no conflict', () {
        final result = _plan(
          sessions: [
            _pin('p', hour: 12),
            session('u', 'a', start: manilaMs(10, 12, 12, 30)),
          ],
        );
        expect(_conflicts(result), isEmpty);
      });

      test('a session is never reported as overlapping itself', () {
        expect(_conflicts(_plan(sessions: [_pin('p')])), isEmpty);
      });
    });

    group('overDailyLimit', () {
      test('the limit lowered below what is pinned', () {
        final result = _plan(
          limit: 60,
          sessions: [_pin('p1', hour: 9), _pin('p2', hour: 11)],
        );
        expect(_conflicts(result), [
          _c('p2', PinnedConflictKind.overDailyLimit),
        ]);
      });

      test('exactly at the limit is not a conflict', () {
        final result = _plan(
          limit: 120,
          sessions: [_pin('p1', hour: 9), _pin('p2', hour: 11)],
        );
        expect(_conflicts(result), isEmpty);
      });
    });

    group('afterDeadline', () {
      PlanTask due(int hour, [int minute = 0]) =>
          task('a', effort: 600, deadline: civil(2026, 10, 12, hour, minute));

      test('the deadline moved before a pinned session', () {
        final result = _plan(tasks: [due(11)], sessions: [_pin('p', hour: 12)]);
        expect(_conflicts(result), [_c('p', PinnedConflictKind.afterDeadline)]);
      });

      test('ending after the deadline by a minute is a conflict, ending '
          'exactly at it is not', () {
        expect(
          _conflicts(
            _plan(tasks: [due(12, 59)], sessions: [_pin('p', hour: 12)]),
          ),
          [_c('p', PinnedConflictKind.afterDeadline)],
        );
        expect(
          _conflicts(_plan(tasks: [due(13)], sessions: [_pin('p', hour: 12)])),
          isEmpty,
        );
      });

      test('an overdue task has no deadline to break', () {
        final result = _plan(
          tasks: [task('a', effort: 120, deadline: civil(2026, 10, 9, 12))],
          sessions: [_pin('p', hour: 12)],
        );
        expect(_conflicts(result), isEmpty);
      });
    });

    group('taskAlreadyComplete', () {
      test('a pinned session of a task that is not in the input', () {
        final result = _plan(
          tasks: [task('a', effort: 60)],
          sessions: [_pin('p', hour: 19, taskKey: 'done')],
        );
        // Only this conflict: the session is outside availability as well, but
        // removing the session resolves both.
        expect(_conflicts(result), [
          _c('p', PinnedConflictKind.taskAlreadyComplete),
        ]);
      });

      test('an unpinned session of such a task is TaskAlreadyComplete', () {
        final result = _plan(
          tasks: [task('a', effort: 60)],
          sessions: [session('u', 'done', start: manilaMs(10, 13, 9))],
        );
        expect(
          result.warnings.whereType<TaskAlreadyComplete>().single,
          const TaskAlreadyComplete('u'),
        );
        expect(_conflicts(result), isEmpty);
      });

      test('a session in the past, completed, or active of a finished task '
          'raises nothing', () {
        final result = _plan(
          now: manilaMs(10, 12, 12),
          tasks: [task('a', effort: 60)],
          sessions: [
            session('missed', 'done', start: manilaMs(10, 12, 9)),
            session(
              'finished',
              'done',
              start: manilaMs(10, 12, 9),
              status: SessionStatus.completed,
            ),
          ],
        );
        expect(result.warnings.whereType<TaskAlreadyComplete>(), isEmpty);
      });
    });

    test('several kinds on one session are all reported, in kind order', () {
      final result = _plan(
        limit: 30,
        tasks: [task('a', effort: 60, deadline: civil(2026, 10, 12, 18))],
        exceptions: [
          AvailabilityException(
            date: date(2026, 10, 12),
            startMinute: 17 * 60 + 30,
            endMinute: 18 * 60,
          ),
        ],
        sessions: [_pin('p', hour: 17, minute: 30)],
      );
      expect(_conflicts(result).map((c) => c.kind), [
        PinnedConflictKind.outsideAvailability,
        PinnedConflictKind.overlapsBusyTime,
        PinnedConflictKind.overDailyLimit,
        PinnedConflictKind.afterDeadline,
      ]);
    });

    test('a pinned session already past its start is history, not a '
        'conflict', () {
      final result = _plan(
        now: manilaMs(10, 12, 12),
        sessions: [
          _pin('p', hour: 19),
          _pin('q', hour: 11, taskKey: 'done'),
        ],
      );
      // 'p' is in the future and outside availability; 'q' started before now.
      expect(_conflicts(result), [
        _c('p', PinnedConflictKind.outsideAvailability),
      ]);
    });

    test('conflicts come in start order, then key', () {
      final result = _plan(
        sessions: [
          _pin('z', day: 13, hour: 19),
          _pin('b', hour: 20),
          _pin('a', hour: 19),
        ],
      );
      expect(_conflicts(result).map((c) => c.sessionKey), ['a', 'b', 'z']);
    });

    test('conflicts never change the proposal: the pinned session stays, '
        'effort is subtracted and work is planned around it', () {
      final result = _plan(
        tasks: [task('a', effort: 120)],
        sessions: [_pin('p', hour: 19)],
      );
      expect(_conflicts(result), hasLength(1));
      expect(placedMinutes(result, 'a'), 60);
    });
  });

  group('unpinned sessions after the deadline', () {
    test(
      'a deadline moved earlier flags the sessions that now end after it',
      () {
        final result = _plan(
          tasks: [task('a', effort: 600, deadline: civil(2026, 10, 14, 12))],
          sessions: [
            session('ok', 'a', start: manilaMs(10, 13, 9)),
            session('late', 'a', start: manilaMs(10, 14, 11, 30)),
            session('later', 'a', start: manilaMs(10, 16, 9)),
          ],
        );
        expect(
          result.warnings.whereType<SessionAfterDeadline>().map(
            (w) => w.sessionKey,
          ),
          ['late', 'later'],
        );
      },
    );

    test('ending exactly at the deadline is fine', () {
      final result = _plan(
        tasks: [task('a', effort: 600, deadline: civil(2026, 10, 14, 12))],
        sessions: [session('edge', 'a', start: manilaMs(10, 14, 11))],
      );
      expect(result.warnings.whereType<SessionAfterDeadline>(), isEmpty);
    });

    test('a session already past, completed or skipped is not flagged', () {
      final result = _plan(
        now: manilaMs(10, 14, 8),
        tasks: [task('a', effort: 600, deadline: civil(2026, 10, 14, 10))],
        sessions: [
          session('missed', 'a', start: manilaMs(10, 14, 7)),
          session(
            'done',
            'a',
            start: manilaMs(10, 14, 11),
            status: SessionStatus.completed,
          ),
        ],
      );
      expect(result.warnings.whereType<SessionAfterDeadline>(), isEmpty);
    });

    test('an overdue task is not flagged (it is planned as catch-up)', () {
      final result = _plan(
        tasks: [task('a', effort: 600, deadline: civil(2026, 10, 9, 12))],
        sessions: [session('catch', 'a', start: manilaMs(10, 13, 9))],
      );
      expect(result.warnings.whereType<SessionAfterDeadline>(), isEmpty);
    });

    test('a session after the deadline is replaced in the proposal, which '
        'plans only before the deadline', () {
      final result = _plan(
        tasks: [task('a', effort: 120, deadline: civil(2026, 10, 12, 12))],
        sessions: [session('late', 'a', start: manilaMs(10, 13, 9))],
      );
      expect(plannedText(result), [
        'a 10-12 09:00-10:00',
        'a 10-12 10:10-11:10',
      ]);
      expect(
        result.warnings.whereType<SessionAfterDeadline>().single.sessionKey,
        'late',
      );
    });
  });

  group('daylight saving time', () {
    test('a pinned session inside a DST-shortened window is inside', () {
      final ny = newYork();
      // Spring forward Sunday 8 March 2026: 01:00 EST = 06:00Z. A window
      // 01:00-05:00 is 3 real hours (06:00Z-09:00Z).
      ExistingSession pin(int startUtc, int minutes) =>
          session('p', 'a', start: startUtc, minutes: minutes, pinned: true);
      List<PinnedConflict> run(ExistingSession s) => _conflicts(
        plan(
          input(
            now: utcMs(2026, 3, 6, 17),
            zone: ny,
            tasks: [task('a', effort: 600, deadline: civil(2026, 3, 9))],
            availability: [
              AvailabilityWindow(dayOfWeek: 7, startMinute: 60, endMinute: 300),
            ],
            sessions: [s],
          ),
        ),
      );
      // 06:30Z-07:30Z = 01:30 EST to 03:30 EDT: inside.
      expect(run(pin(utcMs(2026, 3, 8, 6, 30), 60)), isEmpty);
      // The last real hour of the window, 08:00Z-09:00Z (04:00-05:00 EDT).
      expect(run(pin(utcMs(2026, 3, 8, 8), 60)), isEmpty);
      // 08:30Z-09:30Z runs half an hour past the window's end (05:00 EDT).
      expect(run(pin(utcMs(2026, 3, 8, 8, 30), 60)), [
        _c('p', PinnedConflictKind.outsideAvailability),
      ]);
    });
  });
}
