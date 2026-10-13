import 'dart:io';

import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:test/test.dart';

import 'support/doc_table.dart';
import 'support/fixtures.dart';
import 'support/format.dart';
import 'support/generator.dart';
import 'support/invariants.dart';

/// One group per item of SCHEDULING_ALGORITHM §11 ("Required tests"). The
/// last test compares the names registered here with the items in the
/// document, so adding an item to §11 without a test (or the reverse) fails.
/// The groups hold the headline scenario of each item; the edge cases are in
/// allocation_test, pinned_test, capacity_test, effort_test, horizon_test,
/// slots_test, zone_converter_test and the property sweep.

final _registered = <String>[];

void covers(String name, void Function() body) {
  _registered.add(name);
  group(name, body);
}

// Monday 2026-10-12, 08:00 Manila (UTC+8).
final _now = manilaMs(10, 12, 8);
final _weekdays = weekly([1, 2, 3, 4, 5], 9 * 60, 17 * 60);

ScheduleResult _plan({
  int? now,
  List<PlanTask> tasks = const [],
  List<ExistingSession> sessions = const [],
  List<AvailabilityWindow>? availability,
  List<AvailabilityException> exceptions = const [],
  int limit = 600,
  int preferred = 60,
  int breakMinutes = 10,
  SchedulerConfig config = const SchedulerConfig(),
  ZoneConverter? zone,
  CivilDate? horizonStart,
  CivilDate? horizonEnd,
}) => plan(
  input(
    now: now ?? _now,
    zone: zone,
    tasks: tasks,
    sessions: sessions,
    availability: availability ?? _weekdays,
    exceptions: exceptions,
    settings: defaultSettings(
      dailyLimit: limit,
      preferred: preferred,
      breakMinutes: breakMinutes,
    ),
    config: config,
    horizonStart: horizonStart,
    horizonEnd: horizonEnd,
  ),
);

void main() {
  // ---- Brief list ----

  covers('no tasks', () {
    test('an empty plan with the default horizon', () {
      final result = _plan();
      expect(result.sessions, isEmpty);
      expect(result.unscheduled, isEmpty);
      expect(result.warnings, isEmpty);
      expect(result.horizonStart, date(2026, 10, 12));
      expect(result.horizonEnd, date(2026, 10, 18));
    });
  });

  covers('no available time', () {
    test('no windows, or windows swallowed by exceptions', () {
      final none = _plan(tasks: [task('a')], availability: const []);
      expect(none.sessions, isEmpty);
      expect(none.unscheduled.single.reason, UnscheduledReason.noAvailability);

      final swallowed = _plan(
        tasks: [task('a', deadline: civil(2026, 10, 12, 23, 59))],
        exceptions: [
          AvailabilityException(
            date: date(2026, 10, 12),
            startMinute: 0,
            endMinute: 1440,
          ),
        ],
      );
      expect(swallowed.sessions, isEmpty);
      expect(
        swallowed.unscheduled.single.reason,
        UnscheduledReason.notEnoughTime,
      );
    });
  });

  covers('overdue tasks', () {
    test('overdue first, flagged, earliest deadline first', () {
      final result = _plan(
        tasks: [
          task('new', effort: 30),
          task('old', effort: 30, deadline: civil(2026, 10, 5, 12)),
          task('older', effort: 30, deadline: civil(2026, 10, 1, 12)),
        ],
      );
      expect(plannedText(result).map((s) => s.split(' ').first), [
        'older',
        'old',
        'new',
      ]);
      expect(result.warnings.whereType<TaskOverdue>().map((w) => w.taskKey), [
        'older',
        'old',
      ]);
    });
  });

  covers('equal priorities (tie-break order)', () {
    test('earlier createdAt first, then key', () {
      final result = _plan(
        tasks: [
          task('b', effort: 30, createdAtUtcMs: 2),
          task('c', effort: 30, createdAtUtcMs: 1),
          task('a', effort: 30, createdAtUtcMs: 2),
        ],
      );
      expect(plannedText(result).map((s) => s.split(' ').first), [
        'c',
        'a',
        'b',
      ]);
    });
  });

  covers('long tasks (splitting)', () {
    test('a 300 minute task becomes preferred-length chunks over days', () {
      final result = _plan(tasks: [task('a', effort: 300)]);
      expect(result.sessions.map(minutesOf), [60, 60, 60, 60, 60]);
      expect(placedMinutes(result, 'a'), 300);
      // At most two sessions a day: 2 + 2 + 1.
      expect(plannedText(result).map((s) => s.substring(2, 7)).toSet(), {
        '10-12',
        '10-13',
        '10-14',
      });
    });
  });

  covers('insufficient weekly capacity', () {
    test('more effort than a week holds', () {
      final result = _plan(
        availability: weekly([1, 2, 3, 4, 5], 9 * 60, 10 * 60),
        tasks: [task('a', effort: 600, deadline: civil(2026, 10, 16, 23, 59))],
      );
      expect(placedMinutes(result, 'a'), 300);
      expect(unscheduledMinutes(result, 'a'), 300);
      expect(result.warnings, contains(const DeadlineAtRisk('a', 300)));
      expect(result.warnings, contains(const TermOverload(300)));
    });
  });

  covers('existing completed sessions', () {
    test('a completed session is busy time and counts toward the day', () {
      final result = _plan(
        limit: 60,
        tasks: [task('a', effort: 60)],
        sessions: [
          session(
            'done',
            'a',
            start: manilaMs(10, 12, 9),
            status: SessionStatus.completed,
          ),
        ],
      );
      expect(plannedText(result), ['a 10-13 09:00-10:00']);
    });
  });

  covers('exam revision windows', () {
    test('exam sessions stay in the window before the exam', () {
      final result = _plan(
        limit: 60,
        availability: weekly([1, 2, 3, 4, 5], 9 * 60, 10 * 60),
        tasks: [
          task(
            'exam',
            type: TaskType.exam,
            effort: 120,
            deadline: civil(2026, 10, 23, 23, 59),
          ),
        ],
      );
      // Default 7 revision days: window 16-23 Oct; Fri 16 is the first day.
      expect(plannedText(result), [
        'exam 10-16 09:00-10:00',
        'exam 10-19 09:00-10:00',
      ]);
    });
  });

  covers('deadline collisions', () {
    test('two tasks due together share the time before the deadline', () {
      final result = _plan(
        tasks: [
          task('a', effort: 60, deadline: civil(2026, 10, 12, 11, 20)),
          task('b', effort: 60, deadline: civil(2026, 10, 12, 11, 20)),
        ],
      );
      // 09:00-10:00 and 10:10-11:10 both end before 11:20.
      expect(plannedText(result), [
        'a 10-12 09:00-10:00',
        'b 10-12 10:10-11:10',
      ]);
      expect(result.unscheduled, isEmpty);

      final tight = _plan(
        tasks: [
          task('a', effort: 60, deadline: civil(2026, 10, 12, 10, 30)),
          task('b', effort: 60, deadline: civil(2026, 10, 12, 10, 30)),
        ],
      );
      expect(placedMinutes(tight, 'a') + placedMinutes(tight, 'b'), 80);
      expect(tight.warnings.whereType<DeadlineAtRisk>(), hasLength(1));
    });
  });

  covers('day and week boundaries', () {
    test('a window to midnight Sunday and one from midnight Monday', () {
      final result = _plan(
        now: manilaMs(10, 18, 8),
        tasks: [task('a', effort: 90, deadline: civil(2026, 10, 20, 23, 59))],
        availability: [
          AvailabilityWindow(dayOfWeek: 7, startMinute: 1380, endMinute: 1440),
          AvailabilityWindow(dayOfWeek: 1, startMinute: 0, endMinute: 60),
        ],
      );
      // The break carries across midnight: Monday starts at 00:10.
      expect(plannedText(result), [
        'a 10-18 23:00-10-19 00:00',
        'a 10-19 00:10-00:40',
      ]);
    });
  });

  covers('DST transitions (both directions, two zones)', () {
    // (zone, name, date, window start/end minutes, real minutes in the window)
    final cases = <(String, ZoneConverter, CivilDate, int, int, int)>[
      ('New York spring', newYork(), date(2026, 3, 8), 60, 300, 180),
      ('New York fall', newYork(), date(2026, 11, 1), 0, 180, 240),
      ('London spring', london(), date(2026, 3, 29), 0, 180, 120),
      ('London fall', london(), date(2026, 10, 25), 0, 180, 240),
    ];
    for (final (name, zone, day, from, to, real) in cases) {
      test('$name: the window has $real real minutes', () {
        final dayBefore = day.addDays(-1);
        final result = _plan(
          zone: zone,
          now: zone.toInstant(CivilDateTime(dayBefore, 12 * 60)),
          limit: 24 * 60,
          breakMinutes: 0,
          config: const SchedulerConfig(maxSessionsPerTaskPerDay: 20),
          availability: [
            AvailabilityWindow(
              dayOfWeek: day.weekday,
              startMinute: from,
              endMinute: to,
            ),
          ],
          tasks: [
            task('a', effort: 2000, deadline: CivilDateTime(day, 23 * 60 + 59)),
          ],
        );
        expect(placedMinutes(result, 'a'), real);
        expect(
          result.sessions.first.startUtcMs,
          zone.toInstant(CivilDateTime(day, from)),
        );
        expect(
          result.sessions.last.endUtcMs,
          zone.toInstant(CivilDateTime(day, to)),
        );
      });
    }
  });

  covers('skipped sessions', () {
    test('a skipped session blocks its slot but is not study time', () {
      final result = _plan(
        limit: 60,
        tasks: [task('a', effort: 60)],
        sessions: [
          session(
            'skip',
            'a',
            start: manilaMs(10, 12, 9),
            status: SessionStatus.skipped,
          ),
        ],
      );
      expect(plannedText(result), ['a 10-12 10:10-11:10']);
    });
  });

  covers('changed availability', () {
    test('the plan follows the new windows and flags pinned sessions left '
        'outside them', () {
      final tasks = [task('a', effort: 60)];
      final pinned = session(
        'p',
        'a',
        start: manilaMs(10, 13, 9),
        pinned: true,
      );
      final before = _plan(tasks: [task('a', effort: 120)]);
      expect(plannedText(before), [
        'a 10-12 09:00-10:00',
        'a 10-12 10:10-11:10',
      ]);
      final after = _plan(
        tasks: [task('a', effort: 120)],
        availability: weekly([2, 3], 13 * 60, 15 * 60),
      );
      expect(plannedText(after).first, 'a 10-13 13:00-14:00');
      final conflict = _plan(
        tasks: tasks,
        sessions: [pinned],
        availability: weekly([2], 13 * 60, 15 * 60),
      );
      expect(
        conflict.warnings.whereType<PinnedConflict>().single,
        const PinnedConflict('p', PinnedConflictKind.outsideAvailability),
      );
    });
  });

  covers('repeated identical generation (byte-equal outputs, no ids)', () {
    test('two runs print the same bytes and a session has no id field', () {
      SchedulerInput build() => input(
        now: _now,
        tasks: [task('a', effort: 200), task('b', effort: 90)],
        availability: _weekdays,
      );
      final a = plan(build());
      final b = plan(build());
      expect(b.toString(), a.toString());
      expect(b, a);
      expect(b.hashCode, a.hashCode);
      // A proposed session is task, start, end and reasons: nothing else.
      expect(a.sessions.first.props, hasLength(4));
    });
  });

  covers('no overlaps', () {
    test('no two proposed sessions overlap, across generated scenarios', () {
      for (var seed = 0; seed < 150; seed++) {
        final data = randomInput(seed);
        final result = plan(data);
        for (var i = 1; i < result.sessions.length; i++) {
          expect(
            result.sessions[i].startUtcMs,
            greaterThanOrEqualTo(result.sessions[i - 1].endUtcMs),
            reason: 'seed $seed',
          );
        }
        expectValidPlan(data, result, 'seed $seed');
      }
    });
  });

  covers('no scheduling of completed tasks', () {
    test('a task that is not in the input is never proposed', () {
      final result = _plan(
        tasks: [task('open', effort: 60)],
        sessions: [
          session('s', 'finished', start: manilaMs(10, 13, 9), pinned: true),
        ],
      );
      expect(result.sessions.every((s) => s.taskKey == 'open'), isTrue);
      expect(
        result.sessions.map((s) => s.taskKey),
        isNot(contains('finished')),
      );
    });

    test('a task with nothing left gets no session', () {
      final result = _plan(tasks: [task('open', effort: 0)]);
      expect(result.sessions, isEmpty);
    });
  });

  // ---- Added by review ----

  covers(
    'pinned preservation, overlap and break spacing around pinned, daily-limit '
    'accounting with pinned, pinned conflict cases (availability changed, '
    'limit lowered, deadline moved before it)',
    () {
      ExistingSession pin(String key, int hour, {int minutes = 60}) => session(
        key,
        'x',
        start: manilaMs(10, 12, hour),
        minutes: minutes,
        pinned: true,
      );
      List<PinnedConflict> conflicts(ScheduleResult r) =>
          r.warnings.whereType<PinnedConflict>().toList();

      test('preservation, overlap and break spacing', () {
        final result = _plan(
          tasks: [task('a', effort: 300), task('x', effort: 0)],
          config: const SchedulerConfig(maxSessionsPerTaskPerDay: 10),
          sessions: [pin('p', 12)],
        );
        for (final s in result.sessions) {
          final nearPin =
              s.startUtcMs < manilaMs(10, 12, 13, 10) &&
              s.endUtcMs > manilaMs(10, 12, 11, 50);
          expect(nearPin, isFalse, reason: fmt(s));
        }
        expect(result.sessions.first.startUtcMs, manilaMs(10, 12, 9));
      });

      test('daily-limit accounting', () {
        final result = _plan(
          limit: 120,
          tasks: [task('a', effort: 300), task('x', effort: 0)],
          sessions: [pin('p', 9)],
        );
        expect(plannedText(result).where((s) => s.contains('10-12')), [
          'a 10-12 10:10-11:10',
        ]);
      });

      test('availability changed, limit lowered, deadline moved before it', () {
        expect(
          conflicts(_plan(tasks: [task('x')], sessions: [pin('p', 18)]))
              .single
              .kind,
          PinnedConflictKind.outsideAvailability,
        );
        expect(
          conflicts(
            _plan(
              limit: 60,
              tasks: [task('x')],
              sessions: [pin('p1', 9), pin('p2', 11)],
            ),
          ).single,
          const PinnedConflict('p2', PinnedConflictKind.overDailyLimit),
        );
        expect(
          conflicts(
            _plan(
              tasks: [task('x', deadline: civil(2026, 10, 12, 11))],
              sessions: [pin('p', 12)],
            ),
          ).single.kind,
          PinnedConflictKind.afterDeadline,
        );
      });
    },
  );

  covers('exceptions splitting a window, covering a day, overlapping a pinned '
      'session', () {
    AvailabilityException busy(int d, int from, int to) =>
        AvailabilityException(
          date: date(2026, 10, d),
          startMinute: from,
          endMinute: to,
        );
    test('splitting a window', () {
      final result = _plan(
        tasks: [task('a', effort: 120)],
        exceptions: [busy(12, 10 * 60, 11 * 60)],
      );
      expect(plannedText(result), [
        'a 10-12 09:00-10:00',
        'a 10-12 11:00-12:00',
      ]);
    });
    test('covering a day', () {
      final result = _plan(
        tasks: [task('a', effort: 60)],
        exceptions: [busy(12, 0, 1440)],
      );
      expect(plannedText(result), ['a 10-13 09:00-10:00']);
    });
    test('overlapping a pinned session', () {
      final result = _plan(
        tasks: [task('a', effort: 60)],
        exceptions: [busy(12, 11 * 60, 13 * 60)],
        sessions: [
          session('p', 'a', start: manilaMs(10, 12, 12), pinned: true),
        ],
      );
      expect(
        result.warnings.whereType<PinnedConflict>().single,
        const PinnedConflict('p', PinnedConflictKind.overlapsBusyTime),
      );
    });
  });

  covers(
    'one-week run over an 8-week plan schedules only unallocated minutes',
    () {
      test('the 8-week plan leaves only its first week to place', () {
        final sessions = [
          for (var week = 0; week < 8; week++)
            session(
              'w$week',
              'big',
              start: manilaMs(10, 14, 10) + week * 7 * 24 * 3600 * 1000,
            ),
        ];
        final result = _plan(
          now: manilaMs(10, 12, 8),
          horizonStart: date(2026, 10, 12),
          horizonEnd: date(2026, 10, 18),
          tasks: [task('big', effort: 480, deadline: civil(2026, 12, 20))],
          sessions: sessions,
        );
        // Week 0 is inside the horizon and replaced; 7 x 60 are kept.
        expect(placedMinutes(result, 'big'), 480 - 7 * 60);
        expect(result.unscheduled, isEmpty);
      });
    },
  );

  covers('no session before now (generate at 15:00)', () {
    test('the first session starts at 15:00 or later', () {
      final result = _plan(
        now: manilaMs(10, 12, 15),
        tasks: [task('a', effort: 120)],
      );
      expect(result.sessions.first.startUtcMs, manilaMs(10, 12, 15));
      expect(
        result.sessions.every((s) => s.startUtcMs >= result.earliestStartUtcMs),
        isTrue,
      );
    });
  });

  covers('all-overdue horizon', () {
    test('every task overdue: still planned from today', () {
      final result = _plan(
        tasks: [
          task('a', effort: 60, deadline: civil(2026, 10, 1)),
          task('b', effort: 60, deadline: civil(2026, 10, 2)),
        ],
      );
      expect(result.horizonStart, date(2026, 10, 12));
      expect(result.horizonEnd, date(2026, 10, 18));
      expect(placedMinutes(result, 'a') + placedMinutes(result, 'b'), 120);
    });
  });

  covers('8-week cap', () {
    test('a far deadline ends the horizon 55 days out', () {
      final result = _plan(
        tasks: [task('a', effort: 60, deadline: civil(2027, 3, 1))],
      );
      expect(result.horizonEnd, date(2026, 10, 12).addDays(55));
    });
  });

  covers('both unscheduled reasons', () {
    test('notEnoughTime inside the horizon and planned later beyond it', () {
      final result = _plan(
        limit: 60,
        availability: weekly([1], 9 * 60, 10 * 60),
        tasks: [
          task('near', effort: 600, deadline: civil(2026, 10, 14, 23, 59)),
          task('far', effort: 1500, deadline: civil(2027, 8, 1)),
        ],
        config: const SchedulerConfig(maxSessionsPerTaskPerDay: 10),
      );
      final byTask = {for (final u in result.unscheduled) u.taskKey: u};
      expect(byTask['near']!.reason, UnscheduledReason.notEnoughTime);
      expect(byTask['far']!.reason, UnscheduledReason.beyondPlanningWindow);
    });
  });

  covers('exam 12 weeks out labeled planned later', () {
    test('no sessions yet, labeled planned later from the day after the '
        'horizon', () {
      final result = _plan(
        tasks: [
          task(
            'exam',
            type: TaskType.exam,
            effort: 300,
            deadline: civil(2027, 1, 4, 23, 59),
          ),
        ],
      );
      expect(result.sessions, isEmpty);
      expect(
        result.unscheduled.single.reason,
        UnscheduledReason.beyondPlanningWindow,
      );
      expect(result.unscheduled.single.plannedLaterFrom, date(2026, 12, 7));
    });
  });

  covers('over-full term reports `termOverload`', () {
    test('required beyond what the term holds', () {
      final result = _plan(
        availability: weekly([1], 9 * 60, 10 * 60),
        tasks: [task('a', effort: 240, deadline: civil(2026, 10, 26, 23, 59))],
      );
      // Mondays 12 and 19 and 26: 3 x 60 = 180.
      expect(result.capacity.availableMinutes, 180);
      expect(result.warnings, contains(const TermOverload(60)));
    });
  });

  covers('grade weight set/unset', () {
    test('a set weight outranks the type default, an unset one uses it', () {
      // Same type, priority and deadline; only the weight differs. The task
      // with the weight set to 100 % goes before the one with no weight (the
      // assignment default is 40 %).
      final weighted = _plan(
        tasks: [
          task('plain', effort: 30),
          task('weighted', effort: 30, gradeWeightPct: 100),
        ],
      );
      expect(plannedText(weighted).first, startsWith('weighted'));
      // A 0 % weight is a real weight, below the default.
      final zero = _plan(
        tasks: [
          task('plain', effort: 30),
          task('zero', effort: 30, gradeWeightPct: 0),
        ],
      );
      expect(plannedText(zero).first, startsWith('plain'));
    });
  });

  covers('missed pinned session not subtracted', () {
    test('a pinned session before now leaves the effort in place', () {
      final result = _plan(
        now: manilaMs(10, 12, 12),
        tasks: [task('a', effort: 60)],
        sessions: [
          session('missed', 'a', start: manilaMs(10, 12, 9), pinned: true),
        ],
      );
      expect(placedMinutes(result, 'a'), 60);
    });
  });

  covers('deadline moved earlier flags sessions after deadline', () {
    test('the existing sessions past the new deadline are flagged', () {
      final result = _plan(
        tasks: [task('a', effort: 120, deadline: civil(2026, 10, 13, 12))],
        sessions: [
          session('ok', 'a', start: manilaMs(10, 13, 9)),
          session('late', 'a', start: manilaMs(10, 15, 9)),
        ],
      );
      expect(
        result.warnings.whereType<SessionAfterDeadline>().single,
        const SessionAfterDeadline('late'),
      );
    });
  });

  covers('active session interval treated as busy', () {
    test('nothing is placed over a running session or within its break', () {
      final result = _plan(
        now: manilaMs(10, 12, 12),
        tasks: [task('a', effort: 60)],
        sessions: [
          session(
            'act',
            'x',
            start: manilaMs(10, 12, 11, 30),
            status: SessionStatus.active,
            segmentStartedAt: manilaMs(10, 12, 11, 30),
          ),
        ],
      );
      expect(plannedText(result), ['a 10-12 12:40-13:40']);
    });
  });

  covers('benchmark', () {
    test('the benchmark test exists and is tagged', () {
      final source = File('test/benchmark_test.dart').readAsStringSync();
      expect(source, contains("@Tags(['benchmark'])"));
      expect(source, contains('lessThan(500)'));
    });
  });

  covers('config defaults match this document', () {
    test('the integer defaults equal the section 7 table', () {
      final documented = documentedConfigDefaults();
      const config = SchedulerConfig();
      expect(
        config.minSessionMinutes,
        int.parse(documented['minSessionMinutes']!),
      );
      expect(
        config.maxSessionsPerTaskPerDay,
        int.parse(documented['maxSessionsPerTaskPerDay']!),
      );
      expect(
        config.defaultHorizonCapDays,
        int.parse(documented['defaultHorizonCapDays']!),
      );
    });
  });

  test('every item of SCHEDULING_ALGORITHM §11 has a group in this file', () {
    final doc = File('../../docs/SCHEDULING_ALGORITHM.md').readAsStringSync();
    final section = doc.split('## 11. Required tests').last;
    final items = <String>[];
    for (final prefix in ['Brief list:', 'Added by review:']) {
      final line = section.split('\n').firstWhere((l) => l.startsWith(prefix));
      for (final part in line.substring(prefix.length).split(';')) {
        final item = part.trim().replaceAll(RegExp(r'\.$'), '');
        if (item.isNotEmpty) items.add(item);
      }
    }
    expect(_registered, items);
  });
}
