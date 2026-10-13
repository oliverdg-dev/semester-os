import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/config/app_limits.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/domain/validation.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/tasks/domain/milestone.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_os/features/tasks/domain/weekly_repeat.dart';

import '../../support/builders.dart';
import '../../support/fake_zones.dart';
import '../../support/repo_harness.dart';

CivilDateTime at(String date, [int minute = 540]) =>
    CivilDateTime(CivilDate.parse(date), minute);

WeeklyRepeat until(String date) => WeeklyRepeat(until: CivilDate.parse(date));

/// The date [weeks] weeks after [date] (inclusive end for [weeks] + 1 tasks).
String plusWeeks(String date, int weeks) =>
    CivilDate.parse(date).addDays(7 * weeks).toIso();

Future<List<Map<String, Object?>>> taskRows(RepoHarness h) async => [
  for (final r
      in await h.db
          .customSelect(
            'SELECT * FROM tasks WHERE deleted_at IS NULL '
            'ORDER BY deadline_date',
          )
          .get())
    r.data,
];

void main() {
  group('WeeklyRepeat counts and validates', () {
    final first = at('2026-10-12');

    test('count: the first task plus one per full 7 days', () {
      expect(until('2026-10-12').count(first), 1, reason: 'same day');
      expect(until('2026-10-18').count(first), 1, reason: '6 days later');
      expect(until('2026-10-19').count(first), 2, reason: '7 days later');
      expect(until('2026-12-14').count(first), 10);
      expect(until('2026-10-11').count(first), 0, reason: 'before the first');
      expect(until('2020-01-01').count(first), 0);
    });

    test('26 tasks are valid, 27 are refused with the limit', () {
      expect(until(plusWeeks('2026-10-12', 25)).count(first), 26);
      expect(until(plusWeeks('2026-10-12', 25)).validate(first), isEmpty);
      expect(until(plusWeeks('2026-10-12', 26)).count(first), 27);
      expect(until(plusWeeks('2026-10-12', 26)).validate(first), [
        const FieldIssue(
          WeeklyRepeat.untilField,
          IssueKind.outOfRange,
          limit: AppLimits.weeklyRepeatMax,
        ),
      ]);
      expect(AppLimits.weeklyRepeatMax, 26);
    });

    test('an end before the first deadline is invalid', () {
      expect(until('2026-10-11').validate(first), [
        const FieldIssue(WeeklyRepeat.untilField, IssueKind.invalid),
      ]);
      expect(until('2026-10-12').validate(first), isEmpty);
    });

    test('deadlines keep the minute of day and step 7 calendar days', () {
      final list = until('2026-12-14').deadlines(first);
      expect(list, hasLength(10));
      expect(list.first, first);
      expect(list.last, at('2026-12-14'));
      expect({for (final d in list) d.minuteOfDay}, {540});
      for (var i = 1; i < list.length; i++) {
        expect(list[i].date, list[i - 1].date.addDays(7));
        expect(list[i].date.weekday, DateTime.monday);
      }
    });

    test('month, year and leap-day boundaries', () {
      final leap = until('2028-03-14').deadlines(at('2028-02-22'));
      expect(
        [for (final d in leap) d.date.toIso()],
        ['2028-02-22', '2028-02-29', '2028-03-07', '2028-03-14'],
      );
      final year = until('2027-01-11').deadlines(at('2026-12-28', 1439));
      expect(
        [for (final d in year) d.date.toIso()],
        ['2026-12-28', '2027-01-04', '2027-01-11'],
      );
    });
  });

  group('creating a repeat', () {
    test(
      'one occurrence (end within the first week) creates one task',
      () async {
        final h = RepoHarness();
        final made = await h.tasks.createRepeating(
          taskInput('Lab', minute: 540),
          until('2026-10-25'),
        );
        expect(made, hasLength(1));
        expect(made.single.deadline.toString(), '2026-10-20T09:00');
      },
    );

    test('10 weekly tasks across the US and EU fall-back keep 09:00', () async {
      final h = RepoHarness();
      // Monday 19 Oct 2026 .. Monday 21 Dec 2026: crosses the EU change
      // (25 Oct) and the US change (1 Nov).
      final made = await h.tasks.createRepeating(
        taskInput('Reading log', date: '2026-10-19', minute: 540),
        until('2026-12-21'),
      );
      expect(made, hasLength(10));
      final rows = await taskRows(h);
      expect(rows, hasLength(10));
      expect(
        [for (final r in rows) r['deadline_date']],
        [for (var i = 0; i < 10; i++) plusWeeks('2026-10-19', i)],
      );
      expect({for (final r in rows) r['deadline_minute']}, {540});
      expect({for (final r in rows) r['title']}, {'Reading log'});
      expect({for (final r in rows) r['id']}, hasLength(10));
      expect({for (final r in rows) r['status']}, {'incomplete'});
      expect({for (final r in rows) r['estimated_minutes']}, {120});
    });

    for (final (name, zone, change) in [
      ('America/New_York', newYork(), '2026-11-01'),
      ('Europe/London', london(), '2026-10-25'),
    ]) {
      test('$name: every deadline is 09:00 on the wall clock across '
          'the autumn change ($change)', () async {
        final h = RepoHarness();
        final made = await h.tasks.createRepeating(
          taskInput('Weekly', date: '2026-10-19', minute: 540),
          until('2026-12-21'),
        );
        final instants = [for (final t in made) zone.toInstant(t.deadline)];
        for (var i = 0; i < made.length; i++) {
          expect(
            zone.fromInstant(instants[i]),
            made[i].deadline,
            reason: 'task $i reads ${made[i].deadline} on the wall clock',
          );
        }
        // Between two deadlines either side of the change the instants are 7
        // days plus one hour apart (the extra hour of the fall-back), and
        // 7 days exactly everywhere else.
        const week = Duration(days: 7);
        final gaps = {
          for (var i = 1; i < instants.length; i++)
            Duration(milliseconds: instants[i] - instants[i - 1]),
        };
        expect(gaps, {week, week + const Duration(hours: 1)});
        expect(
          made
              .where((t) => t.deadline.date.toIso().compareTo(change) > 0)
              .length,
          lessThan(made.length),
          reason: 'the repeat really straddles $change',
        );
      });

      test('$name: across the spring change the instants are 7 days minus '
          'an hour apart, the local time stays', () async {
        final h = RepoHarness();
        // 1 Mar 2027 .. 3 May 2027 crosses the US (14 Mar) and EU (28 Mar).
        final made = await h.tasks.createRepeating(
          taskInput('Spring', date: '2027-03-01', minute: 540),
          until('2027-05-03'),
        );
        expect(made, hasLength(10));
        final instants = [for (final t in made) zone.toInstant(t.deadline)];
        for (var i = 0; i < made.length; i++) {
          expect(zone.fromInstant(instants[i]), made[i].deadline);
        }
        const week = Duration(days: 7);
        expect(
          {
            for (var i = 1; i < instants.length; i++)
              Duration(milliseconds: instants[i] - instants[i - 1]),
          },
          {week, week - const Duration(hours: 1)},
        );
      });
    }

    test('a time that does not exist one week stays as entered; only the '
        'instant moves forward', () async {
      final h = RepoHarness();
      // 02:30 on Sunday 7 Mar 2027 exists; on 14 Mar (US spring forward) it
      // does not.
      final made = await h.tasks.createRepeating(
        taskInput('Night', date: '2027-03-07', minute: 150),
        until('2027-03-21'),
      );
      expect([for (final t in made) t.deadline.minuteOfDay], [150, 150, 150]);
      final zone = newYork();
      final gap = made[1].deadline;
      expect(gap.date.toIso(), '2027-03-14');
      expect(
        zone.fromInstant(zone.toInstant(gap)).minuteOfDay,
        180,
        reason: '02:30 does not exist: converted to 03:00',
      );
      expect(
        zone.fromInstant(zone.toInstant(made[0].deadline)).minuteOfDay,
        150,
      );
      expect(
        zone.fromInstant(zone.toInstant(made[2].deadline)).minuteOfDay,
        150,
      );
    });

    test('a date-only repeat stays end of day (23:59)', () async {
      final h = RepoHarness();
      final made = await h.tasks.createRepeating(
        taskInput('Journal', date: '2026-10-19', minute: 1439),
        until('2026-11-02'),
      );
      expect(
        [for (final t in made) t.deadline.minuteOfDay],
        [1439, 1439, 1439],
      );
    });

    test('26 tasks are created', () async {
      final h = RepoHarness();
      final made = await h.tasks.createRepeating(
        taskInput('Weekly'),
        until(plusWeeks('2026-10-20', 25)),
      );
      expect(made, hasLength(26));
      expect(await taskRows(h), hasLength(26));
    });

    test('27 is refused with the limit and nothing is written', () async {
      final h = RepoHarness();
      await expectLater(
        h.tasks.createRepeating(
          taskInput('Weekly'),
          until(plusWeeks('2026-10-20', 26)),
        ),
        throwsA(
          isA<InvalidInputFailure>().having(
            (f) => f.issues,
            'issues',
            contains(
              const FieldIssue(
                WeeklyRepeat.untilField,
                IssueKind.outOfRange,
                limit: 26,
              ),
            ),
          ),
        ),
      );
      expect(await taskRows(h), isEmpty);
    });

    test('an end before the first deadline is refused', () async {
      final h = RepoHarness();
      await expectLater(
        h.tasks.createRepeating(taskInput('Weekly'), until('2026-10-19')),
        throwsA(isA<InvalidInputFailure>()),
      );
      expect(await taskRows(h), isEmpty);
    });

    test(
      'an invalid task is refused together with its repeat problems',
      () async {
        final h = RepoHarness();
        await expectLater(
          h.tasks.createRepeating(
            taskInput('   '),
            until(plusWeeks('2026-10-20', 40)),
          ),
          throwsA(
            isA<InvalidInputFailure>().having(
              (f) => [for (final i in f.issues) i.field],
              'fields',
              [TaskInput.titleField, WeeklyRepeat.untilField],
            ),
          ),
        );
      },
    );

    test('all tasks are created in one transaction: a failure on the 5th '
        'leaves none', () async {
      final h = RepoHarness();
      await h.db.customStatement(
        'CREATE TRIGGER fifth BEFORE INSERT ON tasks '
        'WHEN (SELECT COUNT(*) FROM tasks) >= 4 '
        "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
      );
      await expectLater(
        h.tasks.createRepeating(taskInput('Weekly'), until('2026-12-15')),
        throwsA(isA<DatabaseWriteFailure>()),
      );
      expect(await taskRows(h), isEmpty);
    });

    test('a missing subject refuses the whole repeat', () async {
      final h = RepoHarness();
      await expectLater(
        h.tasks.createRepeating(
          taskInput('Weekly', subjectId: 'gone'),
          until('2026-11-03'),
        ),
        throwsA(isA<NotFoundFailure>()),
      );
      expect(await taskRows(h), isEmpty);
    });

    test('the tasks are independent: completing or deleting one leaves '
        'the others', () async {
      final h = RepoHarness();
      final made = await h.tasks.createRepeating(
        taskInput('Weekly'),
        until('2026-11-10'),
      );
      await h.tasks.complete(made[0].id);
      await h.tasks.delete(made[1].id);
      final rows = await taskRows(h);
      expect(made, hasLength(4));
      expect(rows, hasLength(3));
      expect({for (final r in rows) r['status']}, {'completed', 'incomplete'});
      final other = made[2];
      await h.tasks.update(other.id, taskInput('Renamed', date: '2026-11-10'));
      expect((await h.tasks.find(made[0].id))!.title, 'Weekly');
      expect((await h.tasks.find(other.id))!.status, TaskStatus.incomplete);
    });

    test(
      'milestones are copied: the first task as entered, the rest unchecked',
      () async {
        final h = RepoHarness();
        final input = TaskInput(
          title: 'Essay',
          type: taskInput('x').type,
          deadline: at('2026-10-20'),
          estimatedMinutes: 120,
          milestones: const [
            MilestoneInput(title: 'Outline', isCompleted: true),
            MilestoneInput(title: 'Draft'),
          ],
        );
        final made = await h.tasks.createRepeating(input, until('2026-11-03'));
        expect(made, hasLength(3));
        for (var i = 0; i < made.length; i++) {
          final detail = (await h.tasks.findDetail(made[i].id))!;
          expect(
            [for (final m in detail.milestones) m.title],
            ['Outline', 'Draft'],
          );
          expect(
            [for (final m in detail.milestones) m.isCompleted],
            i == 0 ? [true, false] : [false, false],
            reason: 'task $i',
          );
        }
        final milestoneIds = await h.db
            .customSelect('SELECT DISTINCT id FROM milestones')
            .get();
        expect(milestoneIds, hasLength(6), reason: 'each task owns its rows');
      },
    );
  });
}
