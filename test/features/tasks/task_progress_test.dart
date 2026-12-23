import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/config/app_limits.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/domain/validation.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/tasks/data/task_repository.dart';
import 'package:semester_os/features/tasks/domain/milestone.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_os/features/tasks/domain/task_progress.dart';
import 'package:semester_scheduler/semester_scheduler.dart' show TaskType;

import '../../support/builders.dart';
import '../../support/repo_harness.dart';

TaskProgress progress(
  int tracked,
  int estimate, [
  int done = 0,
  int total = 0,
]) => TaskProgress(
  trackedMinutes: tracked,
  estimatedMinutes: estimate,
  milestonesDone: done,
  milestonesTotal: total,
);

TaskInput withMilestones(
  List<MilestoneInput> milestones, {
  String title = 'Essay',
}) => TaskInput(
  title: title,
  type: TaskType.assignment,
  deadline: CivilDateTime.endOfDay(CivilDate.parse('2026-10-20')),
  estimatedMinutes: 120,
  milestones: milestones,
);

Future<List<Map<String, Object?>>> milestoneRows(RepoHarness h) async => [
  for (final r
      in await h.db
          .customSelect(
            'SELECT * FROM milestones ORDER BY created_at, sort_order',
          )
          .get())
    r.data,
];

/// What a session start does to the task, with the row read back.
Future<Task> _started(RepoHarness h, String id) async {
  await markTaskInProgress(h.db, id, h.now.millisecondsSinceEpoch);
  return (await h.tasks.find(id))!;
}

/// [task] as an edit form would save it with [milestones] as the checklist.
TaskInput _withChecklist(Task task, List<MilestoneInput> milestones) =>
    TaskInput(
      title: task.title,
      type: task.type,
      deadline: task.deadline,
      estimatedMinutes: task.estimatedMinutes,
      milestones: milestones,
    );

void main() {
  group('TaskProgress: tracked minutes against the estimate', () {
    test('no sessions: 0 %, nothing tracked', () {
      final p = progress(0, 120);
      expect(p.fraction, 0);
      expect(p.percent, 0);
      expect(p.hasTrackedTime, isFalse);
    });

    test('half way, exactly done, and over 100 %', () {
      expect(progress(60, 120).fraction, 0.5);
      expect(progress(60, 120).percent, 50);
      final done = progress(120, 120);
      expect((done.fraction, done.percent), (1.0, 100));
      final over = progress(180, 120);
      expect(over.fraction, 1.0, reason: 'the bar never passes full');
      expect(over.percent, 150, reason: 'the number tells the truth');
    });

    test('a zero or invalid estimate never divides by zero', () {
      for (final estimate in [0, -5]) {
        final p = progress(45, estimate);
        expect(p.fraction, 0);
        expect(p.percent, 0);
        expect(p.fraction.isNaN, isFalse);
      }
    });

    test('negative tracked minutes read as none', () {
      expect(progress(-10, 120).fraction, 0);
      expect(progress(-10, 120).percent, 0);
    });

    test('percent rounds to the nearest whole number', () {
      expect(progress(1, 3).percent, 33);
      expect(progress(2, 3).percent, 67);
    });

    test('milestones are counted separately and never move the bar', () {
      final p = progress(0, 120, 2, 5);
      expect(p.fraction, 0);
      expect((p.milestonesDone, p.milestonesTotal), (2, 5));
      expect(p.hasMilestones, isTrue);
      expect(p.milestonesComplete, isFalse);
      final all = progress(30, 120, 5, 5);
      expect(all.milestonesComplete, isTrue);
      expect(all.fraction, 0.25, reason: 'checked steps do not add minutes');
    });

    test('no milestones: nothing to show and never "complete"', () {
      final p = progress(30, 120);
      expect(p.hasMilestones, isFalse);
      expect(p.milestonesComplete, isFalse);
    });
  });

  group('status after a session starts', () {
    test('the first start moves Incomplete to In progress', () {
      expect(
        statusAfterSessionStart(TaskStatus.incomplete),
        TaskStatus.inProgress,
      );
    });

    test('later starts and a Completed task do not change', () {
      expect(
        statusAfterSessionStart(TaskStatus.inProgress),
        TaskStatus.inProgress,
      );
      expect(
        statusAfterSessionStart(TaskStatus.completed),
        TaskStatus.completed,
      );
    });
  });

  group('markTaskInProgress (a session start calls this)', () {
    test(
      'the first session start sets In progress and leaves the rest',
      () async {
        final h = RepoHarness();
        final t = await h.tasks.create(taskInput('Essay'));
        expect(t.status, TaskStatus.incomplete);
        h.advance(const Duration(minutes: 5));
        final started = await _started(h, t.id);
        expect(started.status, TaskStatus.inProgress);
        expect(started.completedAt, isNull);
        expect(started.title, 'Essay');
        expect(started.updatedAt, h.now);
      },
    );

    test('a second start changes nothing, not even updatedAt', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('Essay'));
      final first = await _started(h, t.id);
      h.advance(const Duration(minutes: 5));
      final second = await _started(h, t.id);
      expect(second.status, TaskStatus.inProgress);
      expect(second.updatedAt, first.updatedAt);
    });

    test('a completed task stays completed with its completedAt', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('Essay'));
      final done = await h.tasks.complete(t.id);
      h.advance(const Duration(minutes: 5));
      final after = await _started(h, t.id);
      expect(after.status, TaskStatus.completed);
      expect(after.completedAt, done.completedAt);
    });

    test('a deleted or unknown task is SEM-DATA-002', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('Essay'));
      await h.tasks.delete(t.id);
      await expectLater(_started(h, t.id), throwsA(isA<NotFoundFailure>()));
      await expectLater(_started(h, 'nope'), throwsA(isA<NotFoundFailure>()));
    });

    test('completing an in-progress task and reopening it returns it to Incomplete', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('Essay'));
      await _started(h, t.id);
      expect((await h.tasks.complete(t.id)).status, TaskStatus.completed);
      expect((await h.tasks.reopen(t.id)).status, TaskStatus.incomplete);
    });
  });

  group('progress numbers from the database', () {
    test('tracked minutes count completed and skipped sessions only', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('Essay', estimate: 120));
      await h.insertSession(
        'a',
        t.id,
        status: SessionStatus.completed,
        actualMinutes: 50,
      );
      await h.insertSession(
        'b',
        t.id,
        status: SessionStatus.skipped,
        actualMinutes: 10,
      );
      await h.insertSession('c', t.id, status: SessionStatus.planned);
      await h.insertSession(
        'd',
        t.id,
        status: SessionStatus.completed,
        actualMinutes: 25,
      );
      await h.db.customStatement(
        "UPDATE study_sessions SET deleted_at = 9 WHERE id = 'd'",
      );
      final item = (await h.tasks.listAll()).single;
      expect(
        item.trackedMinutes,
        60,
        reason: '50 + 10; planned and deleted excluded',
      );
      expect(item.progress.percent, 50);
      final detail = (await h.tasks.findDetail(t.id))!;
      expect(detail.trackedMinutes, 60);
      expect(detail.progress.fraction, 0.5);
    });

    test('a task with no sessions has zero tracked minutes', () async {
      final h = RepoHarness();
      await h.tasks.create(taskInput('Essay'));
      final item = (await h.tasks.listAll()).single;
      expect(item.trackedMinutes, 0);
      expect(item.progress.hasTrackedTime, isFalse);
    });

    test('over the estimate shows above 100 %', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('Essay', estimate: 60));
      await h.insertSession(
        'a',
        t.id,
        status: SessionStatus.completed,
        actualMinutes: 90,
      );
      final item = (await h.tasks.listAll()).single;
      expect(item.progress.percent, 150);
      expect(item.progress.fraction, 1.0);
    });

    test('milestones are counted per task and exclude deleted ones', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(
        withMilestones(const [
          MilestoneInput(title: 'a', isCompleted: true),
          MilestoneInput(title: 'b', isCompleted: true),
          MilestoneInput(title: 'c'),
          MilestoneInput(title: 'd'),
          MilestoneInput(title: 'e'),
        ]),
      );
      final other = await h.tasks.create(
        withMilestones(const [], title: 'Other'),
      );
      var items = {for (final i in await h.tasks.listAll()) i.task.id: i};
      expect(
        (items[t.id]!.milestonesDone, items[t.id]!.milestonesTotal),
        (2, 5),
      );
      expect(items[other.id]!.milestonesTotal, 0);
      await h.db.customStatement(
        "UPDATE milestones SET deleted_at = 9 WHERE title IN ('a', 'e')",
      );
      items = {for (final i in await h.tasks.listAll()) i.task.id: i};
      expect(
        (items[t.id]!.milestonesDone, items[t.id]!.milestonesTotal),
        (1, 3),
      );
    });

    test('milestones and tracked minutes stay separate numbers', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(
        withMilestones(const [
          MilestoneInput(title: 'a', isCompleted: true),
          MilestoneInput(title: 'b', isCompleted: true),
        ]),
      );
      final item = (await h.tasks.listAll()).single;
      expect(item.task.id, t.id);
      expect(
        item.progress.percent,
        0,
        reason: 'checked milestones add no minutes',
      );
      expect(item.progress.milestonesComplete, isTrue);
    });
  });

  group('milestones in the repository', () {
    test('create stores them in order with sortOrder 0..n', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(
        withMilestones(const [
          MilestoneInput(title: '  Outline '),
          MilestoneInput(title: 'Draft', isCompleted: true),
          MilestoneInput(title: 'Polish'),
        ]),
      );
      final detail = (await h.tasks.findDetail(t.id))!;
      expect(
        [for (final m in detail.milestones) m.title],
        ['Outline', 'Draft', 'Polish'],
      );
      expect([for (final m in detail.milestones) m.sortOrder], [0, 1, 2]);
      expect(
        [for (final m in detail.milestones) m.isCompleted],
        [false, true, false],
      );
      expect({for (final m in detail.milestones) m.taskId}, {t.id});
    });

    test(
      'an empty or too-long milestone title is refused and nothing saved',
      () async {
        final h = RepoHarness();
        for (final (title, kind) in [
          ('', IssueKind.required),
          ('   ', IssueKind.required),
          ('m' * (AppLimits.milestoneTitleMax + 1), IssueKind.tooLong),
        ]) {
          await expectLater(
            h.tasks.create(
              withMilestones([
                const MilestoneInput(title: 'fine'),
                MilestoneInput(title: title),
              ]),
            ),
            throwsA(
              isA<InvalidInputFailure>().having(
                (f) => f.issues.map((i) => (i.field, i.kind)).toList(),
                'issues',
                [(MilestoneInput.field(1), kind)],
              ),
            ),
          );
        }
        expect(await h.tasks.listAll(), isEmpty);
        expect(await milestoneRows(h), isEmpty);
      },
    );

    test('a 200-character title is accepted', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(
        withMilestones([
          MilestoneInput(title: 'm' * AppLimits.milestoneTitleMax),
        ]),
      );
      expect((await h.tasks.findDetail(t.id))!.milestones, hasLength(1));
    });

    test('update renames, checks, reorders, adds and removes', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(
        withMilestones(const [
          MilestoneInput(title: 'one'),
          MilestoneInput(title: 'two'),
          MilestoneInput(title: 'three'),
        ]),
      );
      final before = (await h.tasks.findDetail(t.id))!.milestones;
      final [one, two, three] = before;
      h.advance(const Duration(minutes: 1));
      await h.tasks.update(
        t.id,
        _withChecklist(t, [
          MilestoneInput(id: three.id, title: 'three!', isCompleted: true),
          MilestoneInput(id: one.id, title: 'one'),
          const MilestoneInput(title: 'four'),
        ]),
      );
      final after = (await h.tasks.findDetail(t.id))!.milestones;
      expect([for (final m in after) m.title], ['three!', 'one', 'four']);
      expect([for (final m in after) m.sortOrder], [0, 1, 2]);
      expect([for (final m in after) m.isCompleted], [true, false, false]);
      expect(after[0].id, three.id, reason: 'kept rows keep their ids');
      expect(after[1].id, one.id);
      final gone = await h.db
          .customSelect(
            'SELECT deleted_at FROM milestones WHERE id = ?',
            variables: [Variable.withString(two.id)],
          )
          .getSingle();
      expect(gone.read<int?>('deleted_at'), isNotNull, reason: 'soft deleted');
    });

    test('an unchanged checklist keeps ids and order', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(
        withMilestones(const [
          MilestoneInput(title: 'a'),
          MilestoneInput(title: 'b'),
        ]),
      );
      final before = (await h.tasks.findDetail(t.id))!;
      await h.tasks.update(
        t.id,
        TaskInput.fromTask(t, milestones: before.milestones),
      );
      final after = (await h.tasks.findDetail(t.id))!;
      expect(
        [for (final m in after.milestones) m.id],
        [for (final m in before.milestones) m.id],
      );
    });

    test(
      'an id from another task is a stale form: SEM-DATA-002 and no change',
      () async {
        final h = RepoHarness();
        final a = await h.tasks.create(
          withMilestones(const [MilestoneInput(title: 'a1')], title: 'A'),
        );
        final b = await h.tasks.create(
          withMilestones(const [MilestoneInput(title: 'b1')], title: 'B'),
        );
        final a1 = (await h.tasks.findDetail(a.id))!.milestones.single;
        await expectLater(
          h.tasks.update(
            b.id,
            _withChecklist(b, [MilestoneInput(id: a1.id, title: 'stolen')]),
          ),
          throwsA(isA<NotFoundFailure>()),
        );
        expect((await h.tasks.findDetail(a.id))!.milestones.single.title, 'a1');
        expect((await h.tasks.findDetail(b.id))!.milestones.single.title, 'b1');
      },
    );

    test('removing every milestone empties the checklist', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(
        withMilestones(const [MilestoneInput(title: 'a')]),
      );
      await h.tasks.update(t.id, TaskInput.fromTask(t));
      expect((await h.tasks.findDetail(t.id))!.milestones, isEmpty);
    });

    test('deleting a task and undoing brings its milestones back', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(
        withMilestones(const [
          MilestoneInput(title: 'a'),
          MilestoneInput(title: 'b'),
        ]),
      );
      final token = await h.tasks.delete(t.id);
      expect(await h.tasks.findDetail(t.id), isNull);
      await token.undo();
      expect((await h.tasks.findDetail(t.id))!.milestones, hasLength(2));
    });
  });
}
