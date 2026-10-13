import 'dart:isolate';

import 'package:semester_scheduler/semester_scheduler.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';
import 'support/format.dart';

final _now = utcMs(2026, 10, 13, 4); // Tuesday 12:00 Manila

SchedulerInput _busyInput() => input(
  now: _now,
  tasks: [
    task('a', effort: 120, type: TaskType.exam, gradeWeightPct: 30),
    task('b', effort: 45, priority: TaskPriority.high),
    task('c', effort: 90, deadline: civil(2026, 10, 1, 9)),
  ],
  sessions: [session('s1', 'a', start: utcMs(2026, 10, 15, 2), pinned: true)],
  availability: weekly([1, 2, 3, 4, 5], 9 * 60, 17 * 60),
  exceptions: [
    AvailabilityException(
      date: date(2026, 10, 14),
      startMinute: 12 * 60,
      endMinute: 13 * 60,
    ),
  ],
);

/// Exhaustive switches fail to compile when a case is added without being
/// handled here, so callers of the sealed hierarchies stay complete.
String _warningName(PlanWarning w) => switch (w) {
  TaskOverdue() => 'overdue',
  DeadlineAtRisk() => 'deadlineAtRisk',
  OverloadedDay() => 'overloadedDay',
  PinnedConflict() => 'pinnedConflict',
  SessionAfterDeadline() => 'sessionAfterDeadline',
  TaskAlreadyComplete() => 'taskAlreadyComplete',
  TermOverload() => 'termOverload',
};

String _reasonName(SessionReason r) => switch (r) {
  HighestScoreReason() => 'highestScore',
  OverdueReason() => 'overdue',
  DeadlineSoonReason() => 'deadlineSoon',
  HighPriorityReason() => 'highPriority',
  HighImportanceReason() => 'highImportance',
  ExamRevisionWindowReason() => 'examRevisionWindow',
  RevisionWindowExtendedReason() => 'revisionWindowExtended',
  FitsBeforeDeadlineReason() => 'fitsBeforeDeadline',
  SplitLargeTaskReason() => 'splitLargeTask',
};

void main() {
  group('plan', () {
    test('identical input gives equal results, in the same order', () {
      final first = plan(_busyInput());
      final second = plan(_busyInput());
      expect(second, first);
      expect(second.hashCode, first.hashCode);
      expect(second.toString(), first.toString());
    });

    test('the result does not depend on the order of the input lists', () {
      final base = _busyInput();
      final shuffled = SchedulerInput(
        nowUtcMs: base.nowUtcMs,
        zone: base.zone,
        tasks: base.tasks.reversed,
        sessions: base.sessions,
        availability: base.availability.reversed,
        exceptions: base.exceptions,
        settings: base.settings,
      );
      expect(plan(shuffled), plan(base));
    });

    test('runs inside Isolate.run and returns an equal result', () async {
      final data = _busyInput();
      final local = plan(data);
      final remote = await Isolate.run(() => plan(data));
      expect(remote, local);
    });

    test('the result carries the caller keys and no ids of its own', () {
      final result = plan(_busyInput());
      final keys = {'a', 'b', 'c'};
      for (final u in result.unscheduled) {
        expect(keys, contains(u.taskKey));
      }
      for (final s in result.sessions) {
        expect(keys, contains(s.taskKey));
      }
    });

    test('the busy scenario is planned in priority order around the pinned '
        'session, with nothing left over', () {
      final result = plan(_busyInput());
      // 'c' is overdue (first), then 'b' (high priority), then the exam 'a',
      // of which 60 of 120 minutes are already pinned for Thursday 10:00.
      expect(plannedText(result), [
        'c 10-13 12:00-13:00',
        'c 10-13 13:10-13:40',
        'b 10-13 13:50-14:35',
        'a 10-13 14:45-15:45',
      ]);
      expect(result.sessions.first.reasons, [
        const OverdueReason(),
        const SplitLargeTaskReason(1, 2),
      ]);
      expect(result.unscheduled, isEmpty);
      expect(result.capacity.requiredMinutes, 195);
      expect(result.sessions.fold<int>(0, (sum, s) => sum + minutesOf(s)), 195);
      for (final s in result.sessions) {
        expect(s.startUtcMs, greaterThanOrEqualTo(result.earliestStartUtcMs));
      }
    });

    test(
      'with no availability every task is unscheduled as noAvailability',
      () {
        final result = plan(input(now: _now, tasks: [task('a'), task('b')]));
        expect(result.capacity.availableMinutes, 0);
        expect(
          result.unscheduled.map((u) => u.reason),
          everyElement(UnscheduledReason.noAvailability),
        );
      },
    );

    test('a task covered by existing sessions has no unscheduled entry', () {
      final result = plan(
        input(
          now: _now,
          tasks: [task('a', effort: 60)],
          sessions: [
            session('p', 'a', start: utcMs(2026, 10, 15, 2), pinned: true),
          ],
          availability: weekly([1, 2, 3, 4, 5], 9 * 60, 17 * 60),
        ),
      );
      expect(result.unscheduled, isEmpty);
    });
  });

  group('sealed output hierarchies', () {
    test('every warning and reason code has a name', () {
      final warnings = <PlanWarning>[
        const TaskOverdue('a'),
        const DeadlineAtRisk('a', 30),
        OverloadedDay(date(2026, 10, 13), 20),
        const PinnedConflict('s', PinnedConflictKind.outsideAvailability),
        const SessionAfterDeadline('s'),
        const TaskAlreadyComplete('s'),
        const TermOverload(90),
      ];
      expect(warnings.map(_warningName).toSet(), hasLength(warnings.length));
      const reasons = <SessionReason>[
        HighestScoreReason(),
        OverdueReason(),
        DeadlineSoonReason(2),
        HighPriorityReason(),
        HighImportanceReason(0.8),
        ExamRevisionWindowReason(3),
        RevisionWindowExtendedReason(),
        FitsBeforeDeadlineReason(),
        SplitLargeTaskReason(1, 3),
      ];
      expect(reasons.map(_reasonName).toSet(), hasLength(reasons.length));
    });

    test('reason codes and warnings compare by value', () {
      expect(const DeadlineSoonReason(2), const DeadlineSoonReason(2));
      expect(const DeadlineSoonReason(2), isNot(const DeadlineSoonReason(3)));
      expect(
        const SplitLargeTaskReason(1, 3),
        const SplitLargeTaskReason(1, 3),
      );
      expect(
        const HighestScoreReason(),
        isNot(const FitsBeforeDeadlineReason()),
      );
      expect(const TermOverload(5), const TermOverload(5));
      expect(
        const PinnedConflict('s', PinnedConflictKind.overDailyLimit),
        isNot(const PinnedConflict('s', PinnedConflictKind.afterDeadline)),
      );
    });

    test('capacity shortfall is never negative', () {
      expect(
        const CapacitySummary(
          availableMinutes: 100,
          requiredMinutes: 150,
        ).shortfallMinutes,
        50,
      );
      expect(
        const CapacitySummary(
          availableMinutes: 150,
          requiredMinutes: 100,
        ).shortfallMinutes,
        0,
      );
    });

    test('a proposed session keeps its reasons in order and unmodifiable', () {
      final s = ProposedSession(
        taskKey: 'a',
        startUtcMs: 1,
        endUtcMs: 2,
        reasons: [const OverdueReason(), const HighestScoreReason()],
      );
      expect(s.reasons, [const OverdueReason(), const HighestScoreReason()]);
      expect(
        () => s.reasons.add(const HighPriorityReason()),
        throwsUnsupportedError,
      );
    });
  });

  group('input validation', () {
    test('duplicate task keys are rejected', () {
      expect(
        () => input(now: _now, tasks: [task('a'), task('a')]),
        throwsArgumentError,
      );
    });

    test('duplicate session keys are rejected', () {
      expect(
        () => input(
          now: _now,
          tasks: [task('a')],
          sessions: [
            session('s', 'a', start: 1000),
            session('s', 'a', start: 2000),
          ],
        ),
        throwsArgumentError,
      );
    });

    test('a horizon ending before it starts is rejected', () {
      expect(
        () => input(
          now: _now,
          horizonStart: date(2026, 10, 14),
          horizonEnd: date(2026, 10, 13),
        ),
        throwsArgumentError,
      );
    });

    test(
      'a task with an out-of-range grade weight or negative effort is rejected',
      () {
        expect(() => task('a', gradeWeightPct: 101), throwsArgumentError);
        expect(() => task('a', gradeWeightPct: -1), throwsArgumentError);
        expect(() => task('a', effort: -1), throwsArgumentError);
        expect(() => task(''), throwsArgumentError);
        expect(task('a', gradeWeightPct: 0).gradeWeightPct, 0);
        expect(task('a', gradeWeightPct: 100).gradeWeightPct, 100);
      },
    );

    test('bad availability windows and sessions are rejected', () {
      expect(
        () => AvailabilityWindow(dayOfWeek: 0, startMinute: 0, endMinute: 60),
        throwsArgumentError,
      );
      expect(
        () => AvailabilityWindow(dayOfWeek: 8, startMinute: 0, endMinute: 60),
        throwsArgumentError,
      );
      expect(
        () =>
            AvailabilityWindow(dayOfWeek: 1, startMinute: 600, endMinute: 599),
        throwsArgumentError,
      );
      expect(
        () => AvailabilityWindow(dayOfWeek: 1, startMinute: 0, endMinute: 1441),
        throwsArgumentError,
      );
      expect(
        AvailabilityWindow(
          dayOfWeek: 1,
          startMinute: 0,
          endMinute: 1440,
        ).endMinute,
        1440,
      );
      expect(
        () => ExistingSession(
          key: 's',
          taskKey: 'a',
          plannedStartUtcMs: 2,
          plannedEndUtcMs: 1,
          status: SessionStatus.planned,
        ),
        throwsArgumentError,
      );
    });

    test('bad settings are rejected', () {
      expect(
        () => SchedulerSettings(
          preferredSessionMinutes: 0,
          breakMinutes: 10,
          dailyLimitMinutes: 240,
          examRevisionDays: 7,
        ),
        throwsArgumentError,
      );
      expect(
        () => SchedulerSettings(
          preferredSessionMinutes: 60,
          breakMinutes: -1,
          dailyLimitMinutes: 240,
          examRevisionDays: 7,
        ),
        throwsArgumentError,
      );
    });

    test('the input copies its collections', () {
      final tasks = [task('a')];
      final data = input(now: _now, tasks: tasks);
      tasks.add(task('b'));
      expect(data.tasks, hasLength(1));
      expect(() => data.tasks.add(task('c')), throwsUnsupportedError);
    });
  });
}
