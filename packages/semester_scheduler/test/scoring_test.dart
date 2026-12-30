import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:semester_scheduler/src/scoring.dart';
import 'package:semester_scheduler/src/slots.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

const _config = SchedulerConfig();

TaskScore _score(
  PlanTask t, {
  int daysLeft = 1,
  int effort = 60,
  int free = 120,
  SchedulerConfig config = _config,
}) => scoreTask(
  config: config,
  task: t,
  daysLeft: daysLeft,
  effortToSchedule: effort,
  freeMinutes: free,
);

TaskWork _work(PlanTask t, {int effort = 60, bool overdue = false}) => TaskWork(
  task: t,
  effortToSchedule: effort,
  deadlineUtcMs: sendableManila.toInstant(t.deadline),
  isOverdue: overdue,
);

final _day = date(2026, 10, 13);

List<String> _order(
  List<PlanTask> tasks, {
  List<FreeSlot> slots = const [],
  SchedulerConfig config = _config,
  int effort = 60,
}) => [
  for (final r in rankTasks(
    work: [for (final t in tasks) _work(t, effort: effort)],
    day: _day,
    slots: slots,
    config: config,
    zone: sendableManila,
  ))
    r.work.task.key,
];

void main() {
  group('score components', () {
    test('urgency is 1 / (1 + daysLeft)', () {
      final t = task('a');
      expect(_score(t, daysLeft: 0).urgency, 1.0);
      expect(_score(t, daysLeft: 1).urgency, 0.5);
      expect(_score(t, daysLeft: 3).urgency, 0.25);
      expect(_score(t, daysLeft: 9).urgency, closeTo(0.1, 1e-12));
    });

    test('a past deadline counts as zero days left', () {
      expect(_score(task('a'), daysLeft: -4).urgency, 1.0);
    });

    test('priority comes from the configured values', () {
      expect(_score(task('a', priority: TaskPriority.low)).priority, 0.25);
      expect(_score(task('a', priority: TaskPriority.medium)).priority, 0.5);
      expect(_score(task('a', priority: TaskPriority.high)).priority, 1.0);
    });

    test(
      'importance falls back to the task type when no grade weight is set',
      () {
        const expected = {
          TaskType.exam: 0.8,
          TaskType.project: 0.6,
          TaskType.quiz: 0.4,
          TaskType.assignment: 0.4,
          TaskType.reading: 0.2,
          TaskType.other: 0.2,
        };
        for (final entry in expected.entries) {
          expect(
            _score(task('a', type: entry.key)).importance,
            entry.value,
            reason: entry.key.name,
          );
        }
      },
    );

    test('importance uses the grade weight / 100 when set', () {
      expect(
        _score(task('a', type: TaskType.exam, gradeWeightPct: 35)).importance,
        0.35,
      );
    });

    test('a 0 % grade weight is zero importance, not "unset"', () {
      final s = _score(task('a', type: TaskType.exam, gradeWeightPct: 0));
      expect(s.importance, 0.0);
    });

    test('a 100 % grade weight is full importance', () {
      final s = _score(task('a', type: TaskType.reading, gradeWeightPct: 100));
      expect(s.importance, 1.0);
    });

    test('pressure is effort over free time, clamped to 0..1', () {
      final t = task('a');
      expect(_score(t, effort: 60, free: 120).pressure, 0.5);
      expect(_score(t, effort: 120, free: 120).pressure, 1.0);
      expect(_score(t, effort: 500, free: 120).pressure, 1.0);
      expect(_score(t, effort: 0, free: 120).pressure, 0.0);
    });

    test('pressure with no free time is full when effort remains', () {
      expect(_score(task('a'), effort: 30, free: 0).pressure, 1.0);
      expect(_score(task('a'), effort: 0, free: 0).pressure, 0.0);
    });

    test('the score is the weighted sum of the four parts', () {
      // due tomorrow (0.5), high (1.0), exam without weight (0.8), pressure 0.5
      final s = _score(
        task('a', type: TaskType.exam, priority: TaskPriority.high),
      );
      expect(
        s.value,
        closeTo(0.4 * 0.5 + 0.2 * 1.0 + 0.15 * 0.8 + 0.25 * 0.5, 1e-12),
      );
      expect(s.value, closeTo(0.645, 1e-12));
    });

    test(
      'grade weight set versus unset changes the score by the importance gap',
      () {
        final unset = _score(task('a', type: TaskType.exam));
        final set50 = _score(
          task('a', type: TaskType.exam, gradeWeightPct: 50),
        );
        expect(unset.value - set50.value, closeTo(0.15 * (0.8 - 0.5), 1e-12));
      },
    );

    test('with default weights a maximal task scores 1.0', () {
      final s = _score(
        task('a', priority: TaskPriority.high, gradeWeightPct: 100),
        daysLeft: 0,
        effort: 100,
        free: 10,
      );
      expect(s.value, closeTo(1.0, 1e-12));
    });

    test('custom weights are used', () {
      const onlyPriority = SchedulerConfig(
        weights: ScoringWeights(
          urgency: 0,
          priority: 1,
          importance: 0,
          pressure: 0,
        ),
      );
      expect(
        _score(
          task('a', priority: TaskPriority.low),
          config: onlyPriority,
        ).value,
        0.25,
      );
      expect(
        _score(
          task('a', priority: TaskPriority.high),
          config: onlyPriority,
        ).value,
        1.0,
      );
    });

    test('a configuration missing a priority is reported, not guessed', () {
      const broken = SchedulerConfig(priorityValues: {TaskPriority.low: 0.1});
      expect(
        () => _score(task('a', priority: TaskPriority.high), config: broken),
        throwsStateError,
      );
    });
  });

  group('ordering', () {
    test(
      'two tasks differing only by grade weight: the heavier goes first',
      () {
        final light = task('a-light', gradeWeightPct: 10);
        final heavy = task('b-heavy', gradeWeightPct: 60);
        expect(_order([light, heavy]), ['b-heavy', 'a-light']);
        expect(_order([heavy, light]), ['b-heavy', 'a-light']);
      },
    );

    test('a task with a grade weight beats one without when the weight exceeds the type default', () {
      final weighted = task('weighted', gradeWeightPct: 90); // 0.9 vs 0.4
      final unweighted = task('plain');
      expect(_order([unweighted, weighted]), ['weighted', 'plain']);
    });

    test('a 0 % weight ranks below the same task with no weight', () {
      final zero = task('zero', gradeWeightPct: 0);
      final unset = task('unset');
      expect(_order([zero, unset]), ['unset', 'zero']);
    });

    test('higher priority goes first, all else equal', () {
      final high = task('z-high', priority: TaskPriority.high);
      final low = task('a-low', priority: TaskPriority.low);
      expect(_order([low, high]), ['z-high', 'a-low']);
    });

    test('an earlier deadline goes first, all else equal', () {
      final soon = task('z-soon', deadline: civil(2026, 10, 14, 23, 59));
      final later = task('a-later', deadline: civil(2026, 10, 25, 23, 59));
      expect(_order([later, soon]), ['z-soon', 'a-later']);
    });

    test('greater pressure goes first, all else equal', () {
      final slots = [
        FreeSlot(
          date: _day,
          startUtcMs: utcMs(2026, 10, 13, 1),
          endUtcMs: utcMs(2026, 10, 13, 4), // 180 free minutes
        ),
      ];
      final tasks = [task('a'), task('b')];
      final work = [_work(tasks[0], effort: 30), _work(tasks[1], effort: 150)];
      final ranked = rankTasks(
        work: work,
        day: _day,
        slots: slots,
        config: _config,
        zone: sendableManila,
      );
      expect([for (final r in ranked) r.work.task.key], ['b', 'a']);
      expect(ranked.first.score.pressure, closeTo(150 / 180, 1e-12));
    });

    test('free time is counted from the day start to the deadline', () {
      // Two days of 120 free minutes; a deadline at the end of day one only
      // sees the first.
      final slots = [
        FreeSlot(
          date: _day,
          startUtcMs: utcMs(2026, 10, 13, 1),
          endUtcMs: utcMs(2026, 10, 13, 3),
        ),
        FreeSlot(
          date: _day.addDays(1),
          startUtcMs: utcMs(2026, 10, 14, 1),
          endUtcMs: utcMs(2026, 10, 14, 3),
        ),
      ];
      final t = task('a', deadline: civil(2026, 10, 13, 23, 59));
      final ranked = rankTasks(
        work: [_work(t, effort: 60)],
        day: _day,
        slots: slots,
        config: _config,
        zone: sendableManila,
      );
      expect(ranked.single.score.pressure, 0.5);
    });

    test('equal everything: order is by key, whatever the input order', () {
      final tasks = [task('c'), task('a'), task('b')];
      expect(_order(tasks), ['a', 'b', 'c']);
      expect(_order(tasks.reversed.toList()), ['a', 'b', 'c']);
      expect(_order([tasks[1], tasks[2], tasks[0]]), ['a', 'b', 'c']);
    });

    test('equal score and deadline: the earlier createdAt goes first', () {
      final tasks = [
        task('a', createdAtUtcMs: 300),
        task('b', createdAtUtcMs: 100),
        task('c', createdAtUtcMs: 200),
      ];
      expect(_order(tasks), ['b', 'c', 'a']);
    });

    test(
      'equal score: the earlier deadline instant goes first, then createdAt',
      () {
        // Same civil date (same urgency), different minute.
        final tasks = [
          task('a', deadline: civil(2026, 10, 20, 18), createdAtUtcMs: 1),
          task('b', deadline: civil(2026, 10, 20, 9), createdAtUtcMs: 2),
        ];
        expect(_order(tasks), ['b', 'a']);
      },
    );

    test('key order is lexicographic, not numeric', () {
      expect(_order([task('10'), task('9'), task('2')]), ['10', '2', '9']);
    });

    test(
      'an overdue task goes before any non-overdue one, whatever the score',
      () {
        final overdueLow = task(
          'overdue',
          priority: TaskPriority.low,
          type: TaskType.other,
          deadline: civil(2026, 10, 1, 9),
        );
        final urgentHigh = task(
          'urgent',
          priority: TaskPriority.high,
          type: TaskType.exam,
          gradeWeightPct: 100,
          deadline: civil(2026, 10, 13, 23, 59),
        );
        final ranked = rankTasks(
          work: [_work(urgentHigh), _work(overdueLow, overdue: true)],
          day: _day,
          slots: const [],
          config: _config,
          zone: sendableManila,
        );
        expect(
          [for (final r in ranked) r.work.task.key],
          ['overdue', 'urgent'],
        );
      },
    );

    test('overdue tasks are ordered among themselves by score', () {
      final a = task(
        'a',
        priority: TaskPriority.low,
        deadline: civil(2026, 10, 1, 9),
      );
      final b = task(
        'b',
        priority: TaskPriority.high,
        deadline: civil(2026, 10, 1, 9),
      );
      final ranked = rankTasks(
        work: [_work(a, overdue: true), _work(b, overdue: true)],
        day: _day,
        slots: const [],
        config: _config,
        zone: sendableManila,
      );
      expect([for (final r in ranked) r.work.task.key], ['b', 'a']);
    });

    test(
      'scores that differ only by floating-point noise tie-break normally',
      () {
        TaskScore noisy(double value) => TaskScore(
          urgency: 0,
          priority: 0,
          importance: 0,
          pressure: 0,
          value: value,
        );
        final early = task('z-early', deadline: civil(2026, 10, 14, 9));
        final late = task('a-late', deadline: civil(2026, 10, 20, 9));
        final first = RankedTask(_work(late), noisy(0.5));
        final second = RankedTask(_work(early), noisy(0.5 + 1e-13));
        // Not decided by the 1e-13 difference: the earlier deadline wins.
        expect(compareRanked(first, second), greaterThan(0));
        expect(compareRanked(second, first), lessThan(0));
      },
    );

    test('compareRanked is antisymmetric and consistent over a mixed set', () {
      final tasks = [
        for (var i = 0; i < 12; i++)
          task(
            'k${i % 5}-$i',
            priority: TaskPriority.values[i % 3],
            gradeWeightPct: i.isEven ? i * 7 : null,
            deadline: civil(2026, 10, 14 + i % 4, 12),
            createdAtUtcMs: i % 3,
          ),
      ];
      final ranked = rankTasks(
        work: [for (final t in tasks) _work(t)],
        day: _day,
        slots: const [],
        config: _config,
        zone: sendableManila,
      );
      for (var i = 0; i < ranked.length; i++) {
        for (var j = 0; j < ranked.length; j++) {
          final ab = compareRanked(ranked[i], ranked[j]);
          final ba = compareRanked(ranked[j], ranked[i]);
          expect(ab.sign, -ba.sign);
          if (i < j) expect(ab, lessThanOrEqualTo(0));
        }
      }
    });
  });
}
