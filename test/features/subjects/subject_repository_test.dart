import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/domain/validation.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';

import '../../fixtures/seed_semester.dart';
import '../../support/builders.dart';
import '../../support/repo_harness.dart';

SubjectInput subjectInput(String name, {String? code, int color = 0}) =>
    SubjectInput(name: name, courseCode: code, colorIndex: color);

Matcher invalid(String field, IssueKind kind, {int? limit}) => throwsA(
  isA<InvalidInputFailure>().having(
    (f) => f.issues,
    'issues',
    contains(FieldIssue(field, kind, limit: limit)),
  ),
);

void main() {
  group('create and edit', () {
    test(
      'create stores trimmed text, the clock and the generated id',
      () async {
        final h = RepoHarness();
        final s = await h.subjects.create(
          subjectInput('  Calculus II  ', code: ' MATH 201 ', color: 3),
        );
        expect(s.id, '00000000-0000-4000-8000-000000000001');
        expect(s.name, 'Calculus II');
        expect(s.courseCode, 'MATH 201');
        expect(s.colorIndex, 3);
        expect(s.createdAt, h.now);
        expect(s.updatedAt, h.now);
        expect(await h.subjects.find(s.id), isNotNull);
      },
    );

    test('a blank course code is stored as no course code', () async {
      final h = RepoHarness();
      final s = await h.subjects.create(subjectInput('Art', code: '   '));
      expect(s.courseCode, isNull);
    });

    test('name length: 100 characters saves, 101 is refused', () async {
      final h = RepoHarness();
      await h.subjects.create(subjectInput('a' * 100));
      await expectLater(
        h.subjects.create(subjectInput('a' * 101)),
        invalid('name', IssueKind.tooLong, limit: 100),
      );
      expect(await liveCount(h.db, 'subjects'), 1);
    });

    test('name length counts characters, not UTF-16 units', () async {
      final h = RepoHarness();
      // 100 emoji are 200 UTF-16 units but 100 characters, as SQLite counts.
      final s = await h.subjects.create(subjectInput('😀' * 100));
      expect(s.name.runes.length, 100);
      await expectLater(
        h.subjects.create(subjectInput('😀' * 101)),
        invalid('name', IssueKind.tooLong, limit: 100),
      );
    });

    test('an empty or blank name is refused', () async {
      final h = RepoHarness();
      for (final name in ['', '   ', '\n\t']) {
        await expectLater(
          h.subjects.create(subjectInput(name)),
          invalid('name', IssueKind.required),
        );
      }
      expect(await liveCount(h.db, 'subjects'), 0);
    });

    test('course code length: 20 saves, 21 is refused', () async {
      final h = RepoHarness();
      await h.subjects.create(subjectInput('A', code: 'c' * 20));
      await expectLater(
        h.subjects.create(subjectInput('B', code: 'c' * 21)),
        invalid('courseCode', IssueKind.tooLong, limit: 20),
      );
    });

    test('color index 0 and 9 save; -1 and 10 are refused', () async {
      final h = RepoHarness();
      await h.subjects.create(subjectInput('A', color: 0));
      await h.subjects.create(subjectInput('B', color: 9));
      for (final bad in [-1, 10]) {
        await expectLater(
          h.subjects.create(subjectInput('C', color: bad)),
          invalid('colorIndex', IssueKind.outOfRange, limit: 9),
        );
      }
      expect(await liveCount(h.db, 'subjects'), 2);
    });

    test('every problem is reported together', () async {
      final h = RepoHarness();
      await expectLater(
        h.subjects.create(subjectInput('', code: 'c' * 21, color: 12)),
        throwsA(
          isA<InvalidInputFailure>().having(
            (f) => f.issues.map((i) => i.field).toSet(),
            'fields',
            {'name', 'courseCode', 'colorIndex'},
          ),
        ),
      );
    });

    test('update changes the fields and updatedAt, not createdAt', () async {
      final h = RepoHarness();
      final created = await h.subjects.create(subjectInput('Old', code: 'X 1'));
      h.advance(const Duration(minutes: 5));
      final updated = await h.subjects.update(
        created.id,
        subjectInput('New', color: 7),
      );
      expect(updated.name, 'New');
      expect(updated.courseCode, isNull);
      expect(updated.colorIndex, 7);
      expect(updated.createdAt, created.createdAt);
      expect(updated.updatedAt, h.now);
    });

    test('update validates the same limits', () async {
      final h = RepoHarness();
      final s = await h.subjects.create(subjectInput('Keep'));
      await expectLater(
        h.subjects.update(s.id, subjectInput('a' * 101)),
        invalid('name', IssueKind.tooLong, limit: 100),
      );
      expect((await h.subjects.find(s.id))!.name, 'Keep');
    });

    test('update of an unknown or deleted subject is NotFound', () async {
      final h = RepoHarness();
      await expectLater(
        h.subjects.update('nope', subjectInput('X')),
        throwsA(isA<NotFoundFailure>()),
      );
      final s = await h.subjects.create(subjectInput('Gone'));
      await h.subjects.delete(s.id);
      await expectLater(
        h.subjects.update(s.id, subjectInput('Back')),
        throwsA(isA<NotFoundFailure>()),
      );
    });

    test('nextColorIndex gives each new subject an unused color', () {
      expect(nextColorIndex([]), 0);
      expect(nextColorIndex([0, 1, 3]), 2);
      expect(nextColorIndex(List.generate(10, (i) => i)), 0);
      final all = List.generate(10, (i) => i);
      expect(nextColorIndex([...all, 0, 1]), 2, reason: 'least used wins');
      expect(nextColorIndex([...all, 5]), 0, reason: 'ties go to the lowest');
      expect(nextColorIndex([42, -1]), 0, reason: 'stray values are ignored');
    });
  });

  group('summaries: counts and next deadline', () {
    test('the seed semester matches its literal numbers', () async {
      final h = RepoHarness();
      await SeedSemester.load(h.db);
      final list = await h.subjects.summaries();
      expect(list.map((s) => s.subject.name), [
        'Academic Writing',
        'Calculus II',
        'Intro to Psychology',
        'Software Engineering',
      ]);
      for (final s in list) {
        final name = s.subject.name;
        expect(s.taskCount, SeedFacts.tasksBySubject[name], reason: name);
        expect(s.openTaskCount, SeedFacts.openBySubject[name], reason: name);
        final next = s.nextDeadline!;
        expect(
          '${next.date} ${next.minuteOfDay}',
          SeedFacts.nextDeadlineBySubject[name],
          reason: name,
        );
      }
    });

    test('a subject with no tasks has zero counts and no deadline', () async {
      final h = RepoHarness();
      await h.subjects.create(subjectInput('Empty'));
      final s = (await h.subjects.summaries()).single;
      expect((s.taskCount, s.openTaskCount, s.nextDeadline), (0, 0, null));
    });

    test('the next deadline ignores completed tasks', () async {
      final h = RepoHarness();
      final subject = await h.subjects.create(subjectInput('S'));
      final early = await h.tasks.create(
        taskInput('early', subjectId: subject.id, date: '2026-10-14'),
      );
      await h.tasks.create(
        taskInput('late', subjectId: subject.id, date: '2026-10-20'),
      );
      var s = (await h.subjects.summaries()).single;
      expect(s.nextDeadline!.date.toIso(), '2026-10-14');

      await h.tasks.complete(early.id);
      s = (await h.subjects.summaries()).single;
      expect(s.nextDeadline!.date.toIso(), '2026-10-20');
      expect((s.taskCount, s.openTaskCount), (2, 1));
    });

    test(
      'the next deadline ignores deleted tasks; Undo brings it back',
      () async {
        final h = RepoHarness();
        final subject = await h.subjects.create(subjectInput('S'));
        final early = await h.tasks.create(
          taskInput('early', subjectId: subject.id, date: '2026-10-14'),
        );
        await h.tasks.create(
          taskInput('late', subjectId: subject.id, date: '2026-10-20'),
        );
        final token = await h.tasks.delete(early.id);
        var s = (await h.subjects.summaries()).single;
        expect(s.nextDeadline!.date.toIso(), '2026-10-20');
        expect(s.taskCount, 1);

        await token.undo();
        s = (await h.subjects.summaries()).single;
        expect(s.nextDeadline!.date.toIso(), '2026-10-14');
        expect(s.taskCount, 2);
      },
    );

    test('only completed tasks: counted, but no next deadline', () async {
      final h = RepoHarness();
      final subject = await h.subjects.create(subjectInput('S'));
      final t = await h.tasks.create(taskInput('t', subjectId: subject.id));
      await h.tasks.complete(t.id);
      final s = (await h.subjects.summaries()).single;
      expect((s.taskCount, s.openTaskCount, s.nextDeadline), (1, 0, null));
    });

    test(
      'ties: the same date picks the earlier minute; equal deadlines agree',
      () async {
        final h = RepoHarness();
        final subject = await h.subjects.create(subjectInput('S'));
        await h.tasks.create(
          taskInput('evening', subjectId: subject.id, date: '2026-10-14'),
        );
        await h.tasks.create(
          taskInput(
            'morning',
            subjectId: subject.id,
            date: '2026-10-14',
            minute: 540,
          ),
        );
        await h.tasks.create(
          taskInput(
            'also morning',
            subjectId: subject.id,
            date: '2026-10-14',
            minute: 540,
          ),
        );
        final s = (await h.subjects.summaries()).single;
        expect(s.nextDeadline!.date.toIso(), '2026-10-14');
        expect(s.nextDeadline!.minuteOfDay, 540);
        expect(s.openTaskCount, 3);
      },
    );

    test('an overdue open task is the next deadline', () async {
      final h = RepoHarness();
      final subject = await h.subjects.create(subjectInput('S'));
      await h.tasks.create(
        taskInput('overdue', subjectId: subject.id, date: '2026-09-01'),
      );
      await h.tasks.create(
        taskInput('later', subjectId: subject.id, date: '2026-10-20'),
      );
      final s = (await h.subjects.summaries()).single;
      expect(s.nextDeadline!.date.toIso(), '2026-09-01');
    });

    test('names sort case-insensitively', () async {
      final h = RepoHarness();
      for (final n in ['beta', 'Alpha', 'carbon']) {
        await h.subjects.create(subjectInput(n));
      }
      expect((await h.subjects.summaries()).map((s) => s.subject.name), [
        'Alpha',
        'beta',
        'carbon',
      ]);
    });

    test('watchSummaries re-emits when a task changes', () async {
      final h = RepoHarness();
      final subject = await h.subjects.create(subjectInput('S'));
      final t = await h.tasks.create(taskInput('t', subjectId: subject.id));
      final emissions = <int>[];
      final sub = h.subjects.watchSummaries().listen(
        (list) => emissions.add(list.single.openTaskCount),
      );
      addTearDown(sub.cancel);
      await pumpEventQueue();
      await h.tasks.complete(t.id);
      await pumpEventQueue();
      expect(emissions, [1, 0]);
    });
  });

  group('delete a subject', () {
    test(
      'a subject with no tasks has taskCount 0 and deletes cleanly',
      () async {
        final h = RepoHarness();
        final s = await h.subjects.create(subjectInput('Empty'));
        expect(await h.subjects.taskCount(s.id), 0);
        final before = await dumpData(h.db);
        final token = await h.subjects.delete(s.id);
        expect(await h.subjects.find(s.id), isNull);
        expect(await h.subjects.summaries(), isEmpty);
        expect(await token.undo(), isTrue);
        expect(await h.subjects.find(s.id), isNotNull);
        expect(await dumpData(h.db), before);
      },
    );

    test('taskCount counts completed tasks but not deleted ones', () async {
      final h = RepoHarness();
      final s = await h.subjects.create(subjectInput('S'));
      final a = await h.tasks.create(taskInput('a', subjectId: s.id));
      final b = await h.tasks.create(taskInput('b', subjectId: s.id));
      await h.tasks.create(taskInput('c', subjectId: s.id));
      await h.tasks.complete(a.id);
      expect(await h.subjects.taskCount(s.id), 3);
      await h.tasks.delete(b.id);
      expect(await h.subjects.taskCount(s.id), 2);
    });

    test(
      'keep: tasks lose the subject and stay; Undo restores the links',
      () async {
        final h = RepoHarness();
        await SeedSemester.load(h.db);
        final before = await dumpData(h.db);
        final calcTasks = [
          SeedSemester.problemSet5,
          SeedSemester.midterm,
          SeedSemester.problemSet4,
        ];

        h.advance(const Duration(minutes: 3));
        final token = await h.subjects.delete(SeedSemester.calculus);

        expect(await h.subjects.find(SeedSemester.calculus), isNull);
        for (final id in calcTasks) {
          final t = await h.tasks.find(id);
          expect(t, isNotNull, reason: 'task kept');
          expect(t!.subjectId, isNull, reason: 'unlinked');
        }
        expect(await liveCount(h.db, 'tasks'), SeedFacts.liveTasks);

        expect(await token.undo(), isTrue);
        for (final id in calcTasks) {
          expect((await h.tasks.find(id))!.subjectId, SeedSemester.calculus);
        }
        expect(await dumpData(h.db), before);
      },
    );

    test('keep is the default', () async {
      final h = RepoHarness();
      final s = await h.subjects.create(subjectInput('S'));
      final t = await h.tasks.create(taskInput('t', subjectId: s.id));
      await h.subjects.delete(s.id);
      expect((await h.tasks.find(t.id))!.subjectId, isNull);
    });

    test('keep: Undo restores only links that are still empty', () async {
      final h = RepoHarness();
      final a = await h.subjects.create(subjectInput('A'));
      final b = await h.subjects.create(subjectInput('B'));
      final moved = await h.tasks.create(taskInput('moved', subjectId: a.id));
      final stays = await h.tasks.create(taskInput('stays', subjectId: a.id));
      final token = await h.subjects.delete(a.id);
      await h.tasks.update(moved.id, taskInput('moved', subjectId: b.id));

      await token.undo();
      expect((await h.tasks.find(moved.id))!.subjectId, b.id);
      expect((await h.tasks.find(stays.id))!.subjectId, a.id);
    });

    test(
      'keep: a task deleted earlier stays deleted and linked to nothing new',
      () async {
        final h = RepoHarness();
        await SeedSemester.load(h.db);
        final before = await dumpData(h.db);
        // The seed's deleted "Old lab report" belongs to Psychology.
        final token = await h.subjects.delete(SeedSemester.psychology);
        expect(
          await deletedAtOf(h.db, 'tasks', SeedSemester.oldLabReport),
          isNotNull,
        );
        await token.undo();
        expect(
          await deletedAtOf(h.db, 'tasks', SeedSemester.oldLabReport),
          isNotNull,
        );
        expect(await dumpData(h.db), before);
      },
    );

    test('delete tasks too: tasks, milestones and sessions all go; Undo '
        'restores every one', () async {
      final h = RepoHarness();
      await SeedSemester.load(h.db);
      final before = await dumpData(h.db);

      h.advance(const Duration(minutes: 3));
      final token = await h.subjects.delete(
        SeedSemester.software,
        tasks: SubjectTasksFate.deleteToo,
      );

      expect(await h.tasks.find(SeedSemester.teamProject), isNull);
      expect(await h.tasks.find(SeedSemester.designDoc), isNull);
      expect(await h.tasks.find(SeedSemester.reviewQuiz), isNull);
      expect(await liveCount(h.db, 'tasks'), 9);
      expect(
        await liveCount(h.db, 'milestones'),
        0,
        reason: 'the only live milestones belonged to the team project',
      );

      expect(await token.undo(), isTrue);
      expect(await liveCount(h.db, 'tasks'), SeedFacts.liveTasks);
      expect(await liveCount(h.db, 'milestones'), SeedFacts.liveMilestones);
      expect(await dumpData(h.db), before);
    });

    test(
      'delete tasks too: its sessions disappear and Undo restores them',
      () async {
        final h = RepoHarness();
        await SeedSemester.load(h.db);
        final before = await dumpData(h.db);
        final token = await h.subjects.delete(
          SeedSemester.calculus,
          tasks: SubjectTasksFate.deleteToo,
        );
        // Calculus owned the three completed sessions of Problem set 4 and
        // Problem set 5 and midterm planned ones: 5 of the seed's 7.
        expect(await liveCount(h.db, 'study_sessions'), 2);
        await token.undo();
        expect(await liveCount(h.db, 'study_sessions'), SeedFacts.liveSessions);
        expect(await dumpData(h.db), before);
      },
    );

    test('delete tasks too is refused while a task has a live session; '
        'nothing changes', () async {
      final h = RepoHarness();
      await SeedSemester.load(h.db);
      await h.insertSession(
        'live-1',
        SeedSemester.midterm,
        status: SessionStatus.paused,
      );
      final before = await dumpData(h.db);
      await expectLater(
        h.subjects.delete(
          SeedSemester.calculus,
          tasks: SubjectTasksFate.deleteToo,
        ),
        throwsA(
          isA<TaskHasLiveSessionFailure>().having(
            (f) => f.code,
            'code',
            'SEM-SESSION-002',
          ),
        ),
      );
      expect(await dumpData(h.db), before);
      expect(await h.subjects.find(SeedSemester.calculus), isNotNull);
    });

    test('keep is allowed while a task has a live session', () async {
      final h = RepoHarness();
      await SeedSemester.load(h.db);
      await h.insertSession(
        'live-1',
        SeedSemester.midterm,
        status: SessionStatus.active,
      );
      await h.subjects.delete(SeedSemester.calculus);
      expect((await h.tasks.find(SeedSemester.midterm))!.subjectId, isNull);
    });

    test(
      'deleting an unknown or already deleted subject is NotFound',
      () async {
        final h = RepoHarness();
        await expectLater(
          h.subjects.delete('missing'),
          throwsA(isA<NotFoundFailure>()),
        );
        final s = await h.subjects.create(subjectInput('S'));
        await h.subjects.delete(s.id);
        await expectLater(
          h.subjects.delete(s.id),
          throwsA(isA<NotFoundFailure>()),
        );
      },
    );

    test('Undo twice restores once; the second call changes nothing', () async {
      final h = RepoHarness();
      final s = await h.subjects.create(subjectInput('S'));
      final t = await h.tasks.create(taskInput('t', subjectId: s.id));
      final token = await h.subjects.delete(s.id);
      expect(await token.undo(), isTrue);
      // The subject is deleted again (a new token), then the stale first
      // token is used a second time: it must not bring the subject back.
      await h.subjects.delete(s.id);
      expect(await token.undo(), isFalse);
      expect(await h.subjects.find(s.id), isNull);
      expect((await h.tasks.find(t.id))!.subjectId, isNull);
    });

    test('an expired token does nothing', () async {
      final h = RepoHarness();
      final s = await h.subjects.create(subjectInput('S'));
      final token = await h.subjects.delete(s.id);
      token.expire();
      expect(await token.undo(), isFalse);
      expect(await h.subjects.find(s.id), isNull);
    });

    test('a task deleted before its subject comes back without the subject '
        'when that subject is still deleted', () async {
      final h = RepoHarness();
      final s = await h.subjects.create(subjectInput('S'));
      final t = await h.tasks.create(taskInput('t', subjectId: s.id));
      final taskToken = await h.tasks.delete(t.id);
      await h.subjects.delete(s.id);

      await taskToken.undo();
      final restored = await h.tasks.find(t.id);
      expect(restored, isNotNull);
      expect(restored!.subjectId, isNull);
    });

    test('a task cannot be saved against a deleted subject', () async {
      final h = RepoHarness();
      final s = await h.subjects.create(subjectInput('S'));
      await h.subjects.delete(s.id);
      await expectLater(
        h.tasks.create(taskInput('t', subjectId: s.id)),
        throwsA(isA<NotFoundFailure>()),
      );
    });

    test('Undo after a live session started elsewhere keeps one live session', () async {
      final h = RepoHarness();
      await SeedSemester.load(h.db);
      final token = await h.subjects.delete(
        SeedSemester.calculus,
        tasks: SubjectTasksFate.deleteToo,
      );
      await h.insertSession(
        'live-elsewhere',
        SeedSemester.teamProject,
        status: SessionStatus.active,
      );
      await token.undo();
      final live = await h.db
          .customSelect(
            'SELECT COUNT(*) AS n FROM study_sessions WHERE deleted_at IS NULL '
            "AND status IN ('active', 'paused')",
          )
          .getSingle();
      expect(live.read<int>('n'), 1);
    });

    test('delete bumps DataVersion (a scheduler input changed)', () async {
      final h = RepoHarness();
      final s = await h.subjects.create(subjectInput('S'));
      await h.tasks.create(taskInput('t', subjectId: s.id));
      Future<int> version() async =>
          (await h.db
                  .customSelect('SELECT value FROM data_version')
                  .getSingle())
              .read<int>('value');
      final before = await version();
      await h.subjects.delete(s.id, tasks: SubjectTasksFate.deleteToo);
      expect(await version(), greaterThan(before));
    });
  });
}
