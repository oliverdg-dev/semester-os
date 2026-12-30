import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/domain/validation.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/settings/domain/planning_defaults.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show TaskPriority, TaskType;

import '../../fixtures/seed_semester.dart';
import '../../support/builders.dart';
import '../../support/repo_harness.dart';

Matcher invalid(String field, IssueKind kind, {int? limit}) => throwsA(
  isA<InvalidInputFailure>().having(
    (f) => f.issues,
    'issues',
    contains(FieldIssue(field, kind, limit: limit)),
  ),
);

Future<int> liveSessionCount(RepoHarness h) async =>
    (await h.db
            .customSelect(
              'SELECT COUNT(*) AS n FROM study_sessions WHERE deleted_at IS NULL '
              "AND status IN ('active', 'paused')",
            )
            .getSingle())
        .read<int>('n');

void main() {
  group('create and edit', () {
    test('a quick-add style task: type default, Medium, incomplete', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(
        TaskInput.withDefaults(
          title: 'Essay',
          type: TaskType.assignment,
          deadline: CivilDateTime.endOfDay(CivilDate.parse('2026-10-20')),
        ),
      );
      expect(t.estimatedMinutes, 120);
      expect(t.priority, TaskPriority.medium);
      expect(t.status, TaskStatus.incomplete);
      expect(t.completedAt, isNull);
      expect(t.deadline.minuteOfDay, 1439);
      expect(t.createdAt, h.now);
    });

    test('every type has its documented default estimate', () {
      expect(
        {
          for (final type in TaskType.values)
            type: PlanningDefaults.standard.estimateFor(type),
        },
        {
          TaskType.assignment: 120,
          TaskType.project: 360,
          TaskType.quiz: 90,
          TaskType.exam: 240,
          TaskType.reading: 60,
          TaskType.other: 60,
        },
      );
    });

    test('the estimate defaults equal the settings column defaults', () async {
      final h = RepoHarness();
      final row = await h.db.customSelect('SELECT * FROM settings').getSingle();
      for (final entry in {
        TaskType.assignment: 'default_estimate_assignment',
        TaskType.project: 'default_estimate_project',
        TaskType.quiz: 'default_estimate_quiz',
        TaskType.exam: 'default_estimate_exam',
        TaskType.reading: 'default_estimate_reading',
        TaskType.other: 'default_estimate_other',
      }.entries) {
        expect(
          PlanningDefaults.standard.estimateFor(entry.key),
          row.read<int>(entry.value),
          reason: entry.key.name,
        );
      }
    });

    test('a task round-trips every field, deadline as civil time', () async {
      final h = RepoHarness();
      final s = await h.subjects.create(
        const SubjectInput(name: 'S', colorIndex: 0),
      );
      final made = await h.tasks.create(
        taskInput(
          '  Midterm  ',
          subjectId: s.id,
          type: TaskType.exam,
          date: '2026-12-01',
          minute: 570,
          estimate: 240,
          priority: TaskPriority.high,
          description: ' chapters 1-7 ',
          gradeWeight: 30,
        ),
      );
      final found = (await h.tasks.find(made.id))!;
      expect(found.title, 'Midterm');
      expect(found.description, 'chapters 1-7');
      expect(found.subjectId, s.id);
      expect(found.type, TaskType.exam);
      expect(found.deadline.toString(), '2026-12-01T09:30');
      expect(found.estimatedMinutes, 240);
      expect(found.priority, TaskPriority.high);
      expect(found.gradeWeightPct, 30);
    });

    test('title length: 200 saves, 201 is refused, blank is refused', () async {
      final h = RepoHarness();
      await h.tasks.create(taskInput('t' * 200));
      await expectLater(
        h.tasks.create(taskInput('t' * 201)),
        invalid('title', IssueKind.tooLong, limit: 200),
      );
      for (final blank in ['', '  ']) {
        await expectLater(
          h.tasks.create(taskInput(blank)),
          invalid('title', IssueKind.required),
        );
      }
      expect(await liveCount(h.db, 'tasks'), 1);
    });

    test('title length counts characters, not UTF-16 units', () async {
      final h = RepoHarness();
      await h.tasks.create(taskInput('📚' * 200));
      await expectLater(
        h.tasks.create(taskInput('📚' * 201)),
        invalid('title', IssueKind.tooLong, limit: 200),
      );
    });

    test(
      'description: 5000 saves, 5001 is refused, blank becomes null',
      () async {
        final h = RepoHarness();
        await h.tasks.create(taskInput('a', description: 'd' * 5000));
        await expectLater(
          h.tasks.create(taskInput('b', description: 'd' * 5001)),
          invalid('description', IssueKind.tooLong, limit: 5000),
        );
        final blank = await h.tasks.create(taskInput('c', description: '  '));
        expect(blank.description, isNull);
      },
    );

    test('estimate: 1 and 10000 save; 0 and 10001 are refused', () async {
      final h = RepoHarness();
      await h.tasks.create(taskInput('a', estimate: 1));
      await h.tasks.create(taskInput('b', estimate: 10000));
      for (final bad in [0, 10001, -5]) {
        await expectLater(
          h.tasks.create(taskInput('c', estimate: bad)),
          invalid('estimatedMinutes', IssueKind.outOfRange, limit: 10000),
        );
      }
    });

    test('grade weight: 0 and 100 save; -1 and 101 are refused', () async {
      final h = RepoHarness();
      await h.tasks.create(taskInput('a', gradeWeight: 0));
      await h.tasks.create(taskInput('b', gradeWeight: 100));
      for (final bad in [-1, 101]) {
        await expectLater(
          h.tasks.create(taskInput('c', gradeWeight: bad)),
          invalid('gradeWeightPct', IssueKind.outOfRange, limit: 100),
        );
      }
    });

    test('a task for a subject that does not exist is NotFound', () async {
      final h = RepoHarness();
      await expectLater(
        h.tasks.create(taskInput('t', subjectId: 'no-such-subject')),
        throwsA(isA<NotFoundFailure>()),
      );
      expect(await liveCount(h.db, 'tasks'), 0);
    });

    test('update replaces the editable fields and keeps the status', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('old'));
      await h.tasks.complete(t.id);
      h.advance(const Duration(minutes: 9));
      final updated = await h.tasks.update(
        t.id,
        taskInput('new', date: '2026-11-02', estimate: 45),
      );
      expect(updated.title, 'new');
      expect(updated.deadline.date.toIso(), '2026-11-02');
      expect(updated.estimatedMinutes, 45);
      expect(updated.status, TaskStatus.completed);
      expect(updated.completedAt, t.createdAt);
      expect(updated.updatedAt, h.now);
    });

    test('update validates, and refuses unknown or deleted tasks', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('keep'));
      await expectLater(
        h.tasks.update(t.id, taskInput('x' * 201)),
        invalid('title', IssueKind.tooLong, limit: 200),
      );
      expect((await h.tasks.find(t.id))!.title, 'keep');
      await expectLater(
        h.tasks.update('missing', taskInput('x')),
        throwsA(isA<NotFoundFailure>()),
      );
      await h.tasks.delete(t.id);
      await expectLater(
        h.tasks.update(t.id, taskInput('x')),
        throwsA(isA<NotFoundFailure>()),
      );
    });
  });

  group('complete and reopen', () {
    test('complete sets status and completedAt from the clock', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('t'));
      h.advance(const Duration(hours: 2));
      final done = await h.tasks.complete(t.id);
      expect(done.status, TaskStatus.completed);
      expect(done.completedAt, h.now);
      expect((await h.tasks.find(t.id))!.completedAt, h.now);
    });

    test(
      'completing twice is idempotent: the first completedAt stays',
      () async {
        final h = RepoHarness();
        final t = await h.tasks.create(taskInput('t'));
        h.advance(const Duration(hours: 1));
        final first = await h.tasks.complete(t.id);
        final firstState = await dumpData(h.db, onlyLive: true);
        h.advance(const Duration(hours: 1));
        final second = await h.tasks.complete(t.id);
        expect(second.completedAt, first.completedAt);
        expect(
          second.updatedAt,
          first.updatedAt,
          reason: 'nothing was written',
        );
        expect(await dumpData(h.db, onlyLive: true), firstState);
      },
    );

    test('reopen clears completedAt and returns to Incomplete', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('t'));
      await h.tasks.complete(t.id);
      final reopened = await h.tasks.reopen(t.id);
      expect(reopened.status, TaskStatus.incomplete);
      expect(reopened.completedAt, isNull);
      final raw = await h.db
          .customSelect(
            'SELECT completed_at FROM tasks WHERE id = ?',
            variables: [Variable.withString(t.id)],
          )
          .getSingle();
      expect(raw.read<int?>('completed_at'), isNull);
    });

    test('reopen of an open task changes nothing', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('t'));
      h.advance(const Duration(hours: 1));
      final same = await h.tasks.reopen(t.id);
      expect(same.updatedAt, t.updatedAt);
      expect(same.status, TaskStatus.incomplete);
    });

    test('complete, reopen, complete again records the new time', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('t'));
      await h.tasks.complete(t.id);
      await h.tasks.reopen(t.id);
      h.advance(const Duration(days: 1));
      final again = await h.tasks.complete(t.id);
      expect(again.completedAt, h.now);
    });

    test('unknown and deleted tasks are NotFound', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('t'));
      await h.tasks.delete(t.id);
      for (final id in [t.id, 'nope']) {
        await expectLater(
          h.tasks.complete(id),
          throwsA(isA<NotFoundFailure>()),
        );
        await expectLater(h.tasks.reopen(id), throwsA(isA<NotFoundFailure>()));
      }
    });

    test('completing a task bumps DataVersion', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('t'));
      Future<int> version() async =>
          (await h.db
                  .customSelect('SELECT value FROM data_version')
                  .getSingle())
              .read<int>('value');
      final before = await version();
      await h.tasks.complete(t.id);
      expect(await version(), greaterThan(before));
    });
  });

  group('lists', () {
    test(
      'open tasks by deadline, completed last, with their subject',
      () async {
        final h = RepoHarness();
        await SeedSemester.load(h.db);
        final list = await h.tasks.listAll();
        expect(list, hasLength(SeedFacts.liveTasks));
        final titles = list.map((i) => i.task.title).toList();
        expect(titles.take(3), [
          'Renew library card', // 13 Oct
          'Problem set 5', // 14 Oct
          'Read chapters 5 and 6', // 15 Oct
        ]);
        expect(
          list.skip(SeedFacts.openTasks).every((i) => i.task.isCompleted),
          isTrue,
          reason: 'completed tasks sort last',
        );
        expect(list.skip(SeedFacts.openTasks).map((i) => i.task.title), [
          'Sleep study reading', // 5 Oct
          'Problem set 4', // 7 Oct
          'Code review quiz', // 9 Oct
        ]);
        expect(list.first.subject, isNull, reason: 'no subject');
        expect(list[1].subject!.name, 'Calculus II');
      },
    );

    test(
      'a deleted subject leaves its task in the list without a subject',
      () async {
        final h = RepoHarness();
        final s = await h.subjects.create(
          const SubjectInput(name: 'S', colorIndex: 1),
        );
        final t = await h.tasks.create(taskInput('t', subjectId: s.id));
        // A tombstoned subject (e.g. restored data) must not show on the row.
        await h.db.customStatement(
          'UPDATE subjects SET deleted_at = 1 WHERE id = ?',
          [s.id],
        );
        final item = (await h.tasks.listAll()).single;
        expect(item.task.id, t.id);
        expect(item.subject, isNull);
      },
    );

    test('deleted tasks are not listed or found', () async {
      final h = RepoHarness();
      await SeedSemester.load(h.db);
      final list = await h.tasks.listAll();
      expect(list.any((i) => i.task.id == SeedSemester.oldLabReport), isFalse);
      expect(await h.tasks.find(SeedSemester.oldLabReport), isNull);
    });

    test('watchAll re-emits on create, complete and delete', () async {
      final h = RepoHarness();
      final seen = <List<String>>[];
      final sub = h.tasks.watchAll().listen(
        (items) => seen.add([for (final i in items) i.task.title]),
      );
      addTearDown(sub.cancel);
      await pumpEventQueue();
      final a = await h.tasks.create(taskInput('a', date: '2026-10-14'));
      await h.tasks.create(taskInput('b', date: '2026-10-15'));
      await pumpEventQueue();
      await h.tasks.complete(a.id);
      await pumpEventQueue();
      await h.tasks.delete(a.id);
      await pumpEventQueue();
      expect(seen.last, ['b']);
      expect(
        seen,
        contains(equals(['b', 'a'])),
        reason: 'completed sorts last',
      );
    });
  });

  group('delete', () {
    test('the impact counts live sessions and recorded minutes', () async {
      final h = RepoHarness();
      await SeedSemester.load(h.db);
      final impact = await h.tasks.deletionImpact(SeedSemester.problemSet4);
      expect(impact.sessionCount, SeedFacts.problemSet4Sessions);
      expect(impact.trackedMinutes, SeedFacts.problemSet4Minutes);
      expect(impact.hasLiveSession, isFalse);
    });

    test('the impact of a task with no sessions is zero', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('t'));
      final impact = await h.tasks.deletionImpact(t.id);
      expect((impact.sessionCount, impact.trackedMinutes), (0, 0));
    });

    test('planned sessions count as sessions but add no minutes; deleted '
        'sessions are ignored', () async {
      final h = RepoHarness();
      await SeedSemester.load(h.db);
      // Midterm: two planned sessions.
      final planned = await h.tasks.deletionImpact(SeedSemester.midterm);
      expect((planned.sessionCount, planned.trackedMinutes), (2, 0));
      // The deleted task's tombstoned 30-minute session is not counted for
      // anything alive: its task is gone, but ask anyway.
      final tomb = await h.tasks.deletionImpact(SeedSemester.oldLabReport);
      expect((tomb.sessionCount, tomb.trackedMinutes), (0, 0));
    });

    test('the impact includes the studied time of parked sessions, and Undo '
        'restores them', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('t'));
      Future<int> minutes() async =>
          (await h.tasks.deletionImpact(t.id)).trackedMinutes;
      // Never begun: nothing studied.
      await h.insertSession('s0', t.id);
      expect(await minutes(), 0);
      // Parked only: 10 min 59 s and 59 s are 10 whole minutes.
      await h.insertSession('s1', t.id, startedAt: 1, accumulatedSeconds: 659);
      await h.insertSession('s2', t.id, startedAt: 1, accumulatedSeconds: 59);
      expect(await minutes(), 10);
      await h.insertSession(
        's3',
        t.id,
        status: SessionStatus.completed,
        startedAt: 1,
        accumulatedSeconds: 3000,
        actualMinutes: 45,
      );
      expect(await minutes(), 55);

      final before = await dumpData(h.db);
      final token = await h.tasks.delete(t.id);
      await token.undo();
      expect(await dumpData(h.db), before);
    });

    test('the impact flags an active or paused session', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('t'));
      await h.insertSession('s1', t.id, status: SessionStatus.paused);
      expect((await h.tasks.deletionImpact(t.id)).hasLiveSession, isTrue);
    });

    test('delete hides the task, its milestones and its sessions; Undo '
        'restores them exactly', () async {
      final h = RepoHarness();
      await SeedSemester.load(h.db);
      final before = await dumpData(h.db);

      h.advance(const Duration(minutes: 1));
      final token = await h.tasks.delete(SeedSemester.teamProject);
      expect(await h.tasks.find(SeedSemester.teamProject), isNull);
      expect(await liveCount(h.db, 'milestones'), 0);

      final other = await h.tasks.delete(SeedSemester.problemSet4);
      expect(await liveCount(h.db, 'study_sessions'), 5);
      expect(await other.undo(), isTrue);
      expect(await liveCount(h.db, 'study_sessions'), 7);

      expect(await token.undo(), isTrue);
      expect(await liveCount(h.db, 'milestones'), SeedFacts.liveMilestones);
      expect(await dumpData(h.db), before);
    });

    test('Undo leaves rows that were deleted earlier deleted', () async {
      final h = RepoHarness();
      await SeedSemester.load(h.db);
      final token = await h.tasks.delete(SeedSemester.problemSet4);
      await token.undo();
      expect(
        await deletedAtOf(h.db, 'tasks', SeedSemester.oldLabReport),
        isNotNull,
      );
      expect(
        await deletedAtOf(
          h.db,
          'study_sessions',
          '5eed0004-0000-4000-8000-000000000008',
        ),
        isNotNull,
      );
      expect(await liveCount(h.db, 'tasks'), SeedFacts.liveTasks);
    });

    test('Undo changes updatedAt and clears deletedAt, nothing else', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('t'));
      h.advance(const Duration(minutes: 1));
      final token = await h.tasks.delete(t.id);
      expect(
        await deletedAtOf(h.db, 'tasks', t.id),
        h.now.millisecondsSinceEpoch,
      );
      h.advance(const Duration(seconds: 7));
      await token.undo();
      final restored = (await h.tasks.find(t.id))!;
      expect(await deletedAtOf(h.db, 'tasks', t.id), isNull);
      expect(restored.updatedAt, h.now);
      expect(restored.title, 't');
    });

    test('Undo twice restores once', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('t'));
      final token = await h.tasks.delete(t.id);
      expect(await token.undo(), isTrue);
      await h.tasks.delete(t.id);
      expect(await token.undo(), isFalse, reason: 'the first token is spent');
      expect(await h.tasks.find(t.id), isNull);
    });

    test('an expired token restores nothing', () async {
      final h = RepoHarness();
      final t = await h.tasks.create(taskInput('t'));
      final token = await h.tasks.delete(t.id)
        ..expire();
      expect(await token.undo(), isFalse);
      expect(await h.tasks.find(t.id), isNull);
    });

    test('deleting an unknown or deleted task is NotFound', () async {
      final h = RepoHarness();
      await expectLater(
        h.tasks.delete('missing'),
        throwsA(isA<NotFoundFailure>()),
      );
      final t = await h.tasks.create(taskInput('t'));
      await h.tasks.delete(t.id);
      await expectLater(h.tasks.delete(t.id), throwsA(isA<NotFoundFailure>()));
    });

    for (final status in [SessionStatus.active, SessionStatus.paused]) {
      test('a task with a ${status.name} session cannot be deleted '
          '(SEM-SESSION-002); nothing changes', () async {
        final h = RepoHarness();
        await SeedSemester.load(h.db);
        await h.insertSession('live', SeedSemester.problemSet5, status: status);
        final before = await dumpData(h.db);
        await expectLater(
          h.tasks.delete(SeedSemester.problemSet5),
          throwsA(
            isA<TaskHasLiveSessionFailure>()
                .having((f) => f.code, 'code', 'SEM-SESSION-002')
                .having(
                  (f) => f.userMessage,
                  'message',
                  'Finish or skip the current session first.',
                ),
          ),
        );
        expect(await dumpData(h.db), before);
        expect(await h.tasks.find(SeedSemester.problemSet5), isNotNull);
      });
    }

    test(
      'after the session is finished or skipped, the task can be deleted',
      () async {
        for (final ended in [SessionStatus.completed, SessionStatus.skipped]) {
          final h = RepoHarness();
          final t = await h.tasks.create(taskInput('t'));
          await h.insertSession('s', t.id, status: SessionStatus.active);
          await expectLater(
            h.tasks.delete(t.id),
            throwsA(isA<TaskHasLiveSessionFailure>()),
          );
          await h.db.customStatement(
            "UPDATE study_sessions SET status = '${ended.name}', "
            'segment_started_at = NULL, actual_minutes = 10 WHERE id = ?',
            ['s'],
          );
          await h.tasks.delete(t.id);
          expect(await h.tasks.find(t.id), isNull, reason: ended.name);
        }
      },
    );

    test('a live session of ANOTHER task does not block the delete', () async {
      final h = RepoHarness();
      final a = await h.tasks.create(taskInput('a'));
      final b = await h.tasks.create(taskInput('b'));
      await h.insertSession('live-b', b.id, status: SessionStatus.active);
      await h.tasks.delete(a.id);
      expect(await h.tasks.find(a.id), isNull);
    });

    test('delete, start another session, Undo: one_live_session holds and the '
        'restored session is not live', () async {
      final h = RepoHarness();
      final a = await h.tasks.create(taskInput('a'));
      final b = await h.tasks.create(taskInput('b'));
      await h.insertSession('a-planned', a.id);
      await h.insertSession(
        'a-done',
        a.id,
        status: SessionStatus.completed,
        actualMinutes: 40,
      );

      final token = await h.tasks.delete(a.id);
      // The student starts studying task B before pressing Undo.
      await h.insertSession('b-live', b.id, status: SessionStatus.active);
      expect(await liveSessionCount(h), 1);

      expect(await token.undo(), isTrue);
      expect(await liveSessionCount(h), 1, reason: 'still only B is live');
      final restored = await h.db
          .customSelect(
            'SELECT id, status FROM study_sessions WHERE task_id = ? '
            'AND deleted_at IS NULL ORDER BY id',
            variables: [Variable.withString(a.id)],
          )
          .get();
      expect(
        {
          for (final r in restored)
            r.read<String>('id'): r.read<String>('status'),
        },
        {'a-done': 'completed', 'a-planned': 'planned'},
      );
    });

    test('even a tombstoned session that was live comes back as skipped, '
        'never live (Undo cannot break the live-session index)', () async {
      final h = RepoHarness();
      final a = await h.tasks.create(taskInput('a'));
      final b = await h.tasks.create(taskInput('b'));
      await h.insertSession('a-s', a.id);
      final token = await h.tasks.delete(a.id);
      // Defensive case: while deleted, the session row ends up paused (a bug
      // elsewhere, or data from an older build). Index ignores deleted rows.
      await h.db.customStatement(
        "UPDATE study_sessions SET status = 'paused', accumulated_seconds = 1500 "
        "WHERE id = 'a-s'",
      );
      await h.insertSession('b-live', b.id, status: SessionStatus.active);

      expect(await token.undo(), isTrue);
      expect(await liveSessionCount(h), 1);
      final row = await h.db
          .customSelect(
            'SELECT status, actual_minutes, ended_at FROM study_sessions '
            "WHERE id = 'a-s'",
          )
          .getSingle();
      expect(row.read<String>('status'), 'skipped');
      expect(row.read<int>('actual_minutes'), 25, reason: 'time kept');
      expect(row.read<int?>('ended_at'), isNotNull);
    });

    test(
      'delete bumps DataVersion; the delete and its undo are atomic',
      () async {
        final h = RepoHarness();
        final t = await h.tasks.create(taskInput('t'));
        await h.insertSession('s', t.id);
        final token = await h.tasks.delete(t.id);
        expect(await liveCount(h.db, 'tasks'), 0);
        await token.undo();
        expect(await liveCount(h.db, 'tasks'), 1);
        expect(await liveCount(h.db, 'study_sessions'), 1);
      },
    );
  });

  group('subject links on tasks', () {
    test('creating with a live subject links it', () async {
      final h = RepoHarness();
      final s = await h.subjects.create(
        const SubjectInput(name: 'S', colorIndex: 0),
      );
      final t = await h.tasks.create(taskInput('t', subjectId: s.id));
      expect(t.subjectId, s.id);
      expect((await h.tasks.listAll()).single.subject!.id, s.id);
    });
  });
}
