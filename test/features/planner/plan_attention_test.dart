import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/database/app_database.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/errors/error_log.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/core/time/clock_provider.dart';
import 'package:semester_os/core/time/recompute_service.dart';
import 'package:semester_os/core/time/zone_converter.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/planner/application/plan_attention.dart';
import 'package:semester_os/features/planner/application/plan_providers.dart';
import 'package:semester_os/features/planner/data/attention_store.dart';
import 'package:semester_os/features/planner/domain/plan_attention.dart';
import 'package:semester_os/features/sessions/application/session_providers.dart';
import 'package:semester_os/features/sessions/application/session_service.dart';
import 'package:semester_os/features/sessions/data/study_session_repository.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_os/features/tasks/application/task_providers.dart';
import 'package:semester_os/features/tasks/data/task_repository.dart';
import 'package:semester_os/features/tasks/domain/task.dart';
import 'package:semester_scheduler/semester_scheduler.dart'
    show TaskPriority, TaskType;

import '../../support/plan_harness.dart';

const _day = '2026-10-14';

/// One [listAll] can be held after it has read, or made to fail.
class _ScriptedSessions extends StudySessionRepository {
  _ScriptedSessions(super.db, {required super.clock});

  Completer<void>? hold;
  Object? failure;

  @override
  Future<List<StudySession>> listAll() async {
    final held = hold;
    final error = failure;
    hold = null;
    failure = null;
    if (error != null) throw error;
    final rows = await super.listAll();
    if (held != null) await held.future;
    return rows;
  }
}

/// The task list stream never delivers: tasks have not loaded yet.
class _SilentTasks extends TaskRepository {
  _SilentTasks(super.db, {required super.clock});

  @override
  Stream<List<TaskListItem>> watchAll() => const Stream.empty();
}

void main() {
  group('isSignificantDifference', () {
    bool sig(int planned, int actual, {int pct = 25, int min = 30}) =>
        isSignificantDifference(
          plannedMinutes: planned,
          actualMinutes: actual,
          pct: pct,
          minutes: min,
        );

    test('percentage boundary 24 / 25 percent (30 minutes fixed)', () {
      expect(sig(120, 90), isTrue, reason: '30 of 120 is exactly 25 %');
      expect(sig(121, 91), isFalse, reason: '30 of 121 is 24.79 %');
      expect(sig(200, 150), isTrue, reason: '50 of 200 is exactly 25 %');
      expect(sig(200, 151), isFalse, reason: '49 of 200 is 24.5 %');
      expect(sig(125, 95), isFalse, reason: '30 of 125 is 24 %');
      expect(sig(120, 150), isTrue, reason: 'over by 25 %: also counts');
      expect(sig(121, 151), isFalse, reason: 'over by 24.79 %');
    });

    test('minutes boundary 29 / 30 (percentage satisfied)', () {
      expect(sig(100, 70), isTrue, reason: '30 minutes, 30 %');
      expect(sig(100, 71), isFalse, reason: '29 minutes, 29 %');
      expect(sig(100, 130), isTrue);
      expect(sig(100, 129), isFalse);
      expect(sig(60, 30), isTrue, reason: '30 minutes, 50 %');
      expect(sig(60, 31), isFalse, reason: '29 minutes, 48 %');
    });

    test('both conditions are required, not either', () {
      // 5 % of 1000 is 50 and 30 minutes is satisfied, but 25 % is not.
      expect(sig(1000, 970), isFalse);
      // 90 % of 40 is 36 minutes, which satisfies both.
      expect(sig(40, 4), isTrue);
      // 100 % of 20 but only 20 minutes: below the minutes bound.
      expect(sig(20, 0), isFalse);
    });

    test('follows the Settings values (5-100 %, 5-240 minutes)', () {
      expect(sig(100, 95, pct: 5, min: 5), isTrue);
      expect(sig(100, 96, pct: 5, min: 5), isFalse);
      expect(sig(100, 0, pct: 100, min: 240), isFalse);
      expect(sig(300, 0, pct: 100, min: 240), isTrue);
      expect(sig(240, 0, pct: 100, min: 240), isTrue);
    });

    test('equal minutes are never significant', () {
      expect(sig(60, 60), isFalse);
      expect(sig(60, 60, pct: 5, min: 5), isFalse);
    });

    test('a zero plan counts any difference that reaches the minimum', () {
      expect(sig(0, 30), isTrue);
      expect(sig(0, 29), isFalse);
    });
  });

  group('taskChanges (pure)', () {
    Task task({
      String id = 't',
      String title = 'Essay',
      TaskType type = TaskType.assignment,
      String date = '2026-10-20',
      int estimate = 120,
      TaskPriority priority = TaskPriority.medium,
      int? weight,
      TaskStatus status = TaskStatus.incomplete,
      String? subject,
      String? description,
    }) => Task(
      id: id,
      subjectId: subject,
      title: title,
      description: description,
      type: type,
      deadline: CivilDateTime(CivilDate.parse(date), 1439),
      estimatedMinutes: estimate,
      priority: priority,
      gradeWeightPct: weight,
      status: status,
      completedAt: status == TaskStatus.completed ? DateTime.utc(2026) : null,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

    List<AttentionKind> kinds(Task before, Task after) => [
      for (final r in taskChanges({before.id: before}, [after])) r.kind,
    ];

    test('an identical task, a title, description, subject or In progress change raise nothing', () {
      final base = task();
      expect(kinds(base, task()), isEmpty);
      expect(kinds(base, task(title: 'Essay v2')), isEmpty);
      expect(kinds(base, task(description: 'x')), isEmpty);
      expect(kinds(base, task(subject: 's1')), isEmpty);
      expect(kinds(base, task(status: TaskStatus.inProgress)), isEmpty);
    });

    test('each scheduler-relevant edit is one taskEdited', () {
      final base = task();
      expect(kinds(base, task(estimate: 90)), [AttentionKind.taskEdited]);
      expect(kinds(base, task(priority: TaskPriority.high)), [
        AttentionKind.taskEdited,
      ]);
      expect(kinds(base, task(type: TaskType.exam)), [
        AttentionKind.taskEdited,
      ]);
      expect(kinds(base, task(weight: 10)), [AttentionKind.taskEdited]);
    });

    test('deadline, completed, reopened, created, deleted', () {
      final base = task();
      expect(kinds(base, task(date: '2026-10-19')), [
        AttentionKind.deadlineChanged,
      ]);
      expect(kinds(base, task(status: TaskStatus.completed)), [
        AttentionKind.taskCompleted,
      ]);
      expect(kinds(task(status: TaskStatus.completed), task()), [
        AttentionKind.taskEdited,
      ], reason: 'reopening adds effort back');
      expect(
        [
          for (final r in taskChanges({}, [base])) r.kind,
        ],
        [AttentionKind.taskCreated],
      );
      expect(
        [
          for (final r in taskChanges({base.id: base}, const [])) r.kind,
        ],
        [AttentionKind.taskDeleted],
      );
    });

    test('a deadline and an estimate in one edit raise both, once each', () {
      expect(kinds(task(), task(date: '2026-10-25', estimate: 200)), [
        AttentionKind.deadlineChanged,
        AttentionKind.taskEdited,
      ]);
    });
  });

  group('the banner state', () {
    late PlanHarness h;
    late ProviderContainer container;
    late List<PlanAttention> states;

    /// Lets Drift's streams deliver (in-memory databases answer on the event
    /// loop).
    Future<void> settle() => pumpEventQueue(times: 80);

    Future<void> open({
      TaskRepository? tasks,
      StudySessionRepository? sessions,
      ErrorLog? log,
    }) async {
      container = ProviderContainer(
        overrides: [
          if (sessions != null)
            studySessionRepositoryProvider.overrideWithValue(sessions),
          if (log != null) errorLogProvider.overrideWithValue(log),
          if (tasks != null) taskRepositoryProvider.overrideWithValue(tasks),
          appDatabaseProvider.overrideWithValue(h.db),
          clockProvider.overrideWithValue(h.clock),
          zoneConverterProvider.overrideWithValue(h.zone),
        ],
      );
      addTearDown(container.dispose);
      states = [];
      container.listen(planAttentionProvider, (_, next) => states.add(next));
      container.read(planAttentionProvider);
      await settle();
    }

    PlanAttention state() => container.read(planAttentionProvider);

    List<AttentionKind> kinds() => [for (final r in state().reasons) r.kind];

    TaskInput inputOf(
      Task t, {
      String? title,
      int? estimate,
      TaskPriority? priority,
      TaskType? type,
      CivilDateTime? deadline,
      int? gradeWeight,
      String? subjectId,
      String? description,
    }) => TaskInput(
      title: title ?? t.title,
      type: type ?? t.type,
      deadline: deadline ?? t.deadline,
      estimatedMinutes: estimate ?? t.estimatedMinutes,
      subjectId: subjectId ?? t.subjectId,
      description: description ?? t.description,
      priority: priority ?? t.priority,
      gradeWeightPct: gradeWeight ?? t.gradeWeightPct,
    );

    late Task task;

    setUp(() async {
      h = PlanHarness(now: '2026-10-14 02:00'); // 10:00 Manila
      task = await h.addTask('Essay', estimate: 600);
      await h.addDailyWindow(9 * 60, 21 * 60);
      await h.availability.addBusyTime(
        BusyTimeInput(
          date: CivilDate.parse('2026-10-16'),
          startMinute: 600,
          endMinute: 660,
        ),
      );
      // As after an Accept: nothing outstanding.
      await clearAttention(h.db);
      await open();
    });

    test(
      'starts empty: what already exists is the baseline, not a trigger',
      () {
        expect(state().needsAttention, isFalse);
        expect(states, isEmpty);
      },
    );

    group('task triggers', () {
      test('creating a task raises taskCreated once', () async {
        final t = await h.addTask('Quiz', type: TaskType.quiz);
        await settle();
        expect(state().reasons, [
          AttentionReason(AttentionKind.taskCreated, t.id),
        ]);
        expect(states, hasLength(1), reason: 'one change, one new state');
      });

      test(
        'editing a task in a field the scheduler reads raises taskEdited',
        () async {
          final cases = <String, Future<Task> Function()>{
            'estimate': () =>
                h.tasks.update(task.id, inputOf(task, estimate: 300)),
            'priority': () => h.tasks.update(
              task.id,
              inputOf(task, priority: TaskPriority.high),
            ),
            'type': () =>
                h.tasks.update(task.id, inputOf(task, type: TaskType.exam)),
            'grade weight': () =>
                h.tasks.update(task.id, inputOf(task, gradeWeight: 20)),
          };
          for (final entry in cases.entries) {
            container.read(planAttentionProvider.notifier).clear();
            states.clear();
            await entry.value();
            await settle();
            expect(kinds(), [AttentionKind.taskEdited], reason: entry.key);
            expect(states, hasLength(1), reason: entry.key);
            // Back to the original so the next case changes one field only.
            await h.tasks.update(task.id, inputOf(task));
            await settle();
          }
        },
      );

      test('a title, description or subject change is not a trigger', () async {
        final subject = await h.subjects.create(
          const SubjectInput(name: 'Math', colorIndex: 0),
        );
        await h.tasks.update(task.id, inputOf(task, title: 'Essay, final'));
        await h.tasks.update(task.id, inputOf(task, description: 'Chapter 4'));
        await h.tasks.update(task.id, inputOf(task, subjectId: subject.id));
        await settle();
        expect(state().needsAttention, isFalse);
        expect(states, isEmpty);
      });

      test(
        'moving the deadline raises deadlineChanged (and not taskEdited)',
        () async {
          await h.tasks.update(
            task.id,
            inputOf(
              task,
              deadline: CivilDateTime(CivilDate.parse('2026-10-17'), 1439),
            ),
          );
          await settle();
          expect(kinds(), [AttentionKind.deadlineChanged]);
          expect(states, hasLength(1));
        },
      );

      test('completing raises taskCompleted, reopening taskEdited', () async {
        await h.tasks.complete(task.id);
        await settle();
        expect(kinds(), [AttentionKind.taskCompleted]);
        await h.tasks.reopen(task.id);
        await settle();
        expect(kinds(), [
          AttentionKind.taskCompleted,
          AttentionKind.taskEdited,
        ]);
      });

      test(
        'deleting raises taskDeleted; Undo brings the task back as taskCreated',
        () async {
          final undo = await h.tasks.delete(task.id);
          await settle();
          expect(kinds(), [AttentionKind.taskDeleted]);
          await undo.undo();
          await settle();
          expect(kinds(), [
            AttentionKind.taskDeleted,
            AttentionKind.taskCreated,
          ]);
        },
      );

      test('the same trigger twice before Accept is one reason', () async {
        await h.tasks.update(task.id, inputOf(task, estimate: 100));
        await settle();
        final first = states.length;
        await h.tasks.update(
          task.id,
          inputOf(task, estimate: 100, priority: TaskPriority.high),
        );
        await settle();
        expect(kinds(), [AttentionKind.taskEdited]);
        expect(states, hasLength(first), reason: 'no new state for a repeat');
      });
    });

    group('study times and busy times', () {
      // They matter to a plan that exists: a session still ahead.
      setUp(() async {
        await h.addSession(task.id, '2026-10-15', 11, 0);
        await settle();
      });

      test(
        'adding, editing and removing a study time raise availabilityChanged',
        () async {
          final w = await h.availability.addWindow(
            const StudyWindowInput(
              dayOfWeek: 1,
              startMinute: 60,
              endMinute: 120,
            ),
          );
          await settle();
          expect(kinds(), [AttentionKind.availabilityChanged]);
          expect(states, hasLength(1));

          container.read(planAttentionProvider.notifier).clear();
          await h.availability.updateWindow(
            w.id,
            const StudyWindowInput(
              dayOfWeek: 1,
              startMinute: 60,
              endMinute: 180,
            ),
          );
          await settle();
          expect(kinds(), [AttentionKind.availabilityChanged]);

          container.read(planAttentionProvider.notifier).clear();
          await h.availability.updateWindow(
            w.id,
            const StudyWindowInput(
              dayOfWeek: 1,
              startMinute: 60,
              endMinute: 180,
              isEnabled: false,
            ),
          );
          await settle();
          expect(kinds(), [AttentionKind.availabilityChanged]);

          container.read(planAttentionProvider.notifier).clear();
          await h.availability.deleteWindow(w.id);
          await settle();
          expect(kinds(), [AttentionKind.availabilityChanged]);
        },
      );

      test(
        'busy times: add, edit, remove each raise busyTimeChanged',
        () async {
          final b = await h.availability.addBusyTime(
            BusyTimeInput(
              date: CivilDate.parse('2026-10-18'),
              startMinute: 600,
              endMinute: 660,
            ),
          );
          await settle();
          expect(kinds(), [AttentionKind.busyTimeChanged]);
          container.read(planAttentionProvider.notifier).clear();
          await h.availability.updateBusyTime(
            b.id,
            BusyTimeInput(
              date: CivilDate.parse('2026-10-18'),
              startMinute: 600,
              endMinute: 720,
            ),
          );
          await settle();
          expect(kinds(), [AttentionKind.busyTimeChanged]);
          container.read(planAttentionProvider.notifier).clear();
          await h.availability.deleteBusyTime(b.id);
          await settle();
          expect(kinds(), [AttentionKind.busyTimeChanged]);
        },
      );

      test('a study time change does not raise the busy-time reason and vice versa', () async {
        await h.availability.addWindow(
          const StudyWindowInput(dayOfWeek: 2, startMinute: 60, endMinute: 120),
        );
        await settle();
        expect(kinds(), [AttentionKind.availabilityChanged]);
      });
    });

    group('what must not raise it', () {
      test('theme, notification and planning-default changes', () async {
        await h.db.customUpdate(
          "UPDATE settings SET theme_mode = 'dark', "
          'notifications_enabled = 1, show_task_names_in_notifications = 0',
          updates: {h.db.settings},
        );
        final defaults = await h.settings.planningDefaults();
        await h.settings.savePlanningDefaults(
          defaults.copyWith(significantDiffPct: 40, weekStartDay: 7),
        );
        await settle();
        expect(state().needsAttention, isFalse);
        expect(states, isEmpty);
      });

      test('starting, pausing, resuming and completing a session', () async {
        final s = await h.addSession(task.id, _day, 11, 0);
        h.setLocalNow(_day, 11);
        await h.sessions.start(s.id);
        await settle();
        h.advance(const Duration(minutes: 10));
        await h.sessions.pause(s.id);
        await h.sessions.resume(s.id);
        h.advance(const Duration(minutes: 50));
        await h.sessions.complete(s.id);
        await settle();
        expect(
          state().needsAttention,
          isFalse,
          reason: 'status In progress and tracked time are not triggers',
        );
      });

      test('pinning, unpinning and moving a session', () async {
        final s = await h.addSession(task.id, _day, 11, 0);
        await h.sessions.setPinned(s.id, true);
        await h.sessions.setPinned(s.id, false);
        await h.sessions.updateTime(
          s.id,
          start: h.instant(_day, 12),
          end: h.instant(_day, 13),
        );
        await settle();
        expect(state().needsAttention, isFalse);
      });
    });

    group('session triggers through the session service', () {
      Future<SessionService> service() async =>
          container.read(sessionServiceProvider);

      test('skip raises sessionSkipped once and shows the banner', () async {
        final s = await h.addSession(task.id, _day, 11, 0);
        await settle();
        await (await service()).skip(s.id);
        await settle();
        expect(kinds(), [AttentionKind.sessionSkipped]);
        expect(state().needsAttention, isTrue);
      });

      test(
        'skipping changes no session except the skipped one (no auto plan)',
        () async {
          final s = await h.addSession(task.id, _day, 11, 0);
          final keep = await h.addSession(task.id, _day, 14, 0);
          final before = [
            for (final x in await h.sessions.listAll())
              (x.id, x.plannedStart, x.plannedEnd),
          ];
          await (await service()).skip(s.id);
          await settle();
          final after = [
            for (final x in await h.sessions.listAll())
              (x.id, x.plannedStart, x.plannedEnd),
          ];
          expect(after, before, reason: 'only a status changed');
          expect(
            (await h.sessions.find(keep.id))!.status,
            SessionStatus.planned,
          );
        },
      );

      test(
        'a far-off completion raises effortDifference, a close one nothing',
        () async {
          final close = await h.addSession(task.id, _day, 11, 0);
          h.setLocalNow(_day, 11);
          final svc = await service();
          await svc.start(close.id);
          h.advance(const Duration(minutes: 55));
          await svc.complete(close.id);
          await settle();
          expect(state().needsAttention, isFalse);

          final far = await h.addSession(task.id, _day, 14, 0);
          h.setLocalNow(_day, 14);
          await svc.start(far.id);
          h.advance(const Duration(minutes: 15));
          await svc.complete(far.id);
          await settle();
          expect(kinds(), [AttentionKind.effortDifference]);
        },
      );

      test('Study now over a planned session raises studyNow', () async {
        await h.addSession(task.id, _day, 9, 30, minutes: 90);
        final out = await (await service()).studyNow(task.id);
        expect(out, isA<SessionStarted>());
        await settle();
        expect(kinds(), [AttentionKind.studyNow]);
      });
    });

    group('missed sessions', () {
      PlanAttentionNotifier notifier() =>
          container.read(planAttentionProvider.notifier);

      test(
        'derived from the clock: not at -1 minute, raised once at +1 minute',
        () async {
          await h.addSession(task.id, _day, 9, 0); // ends 10:00
          // Rebuild the notifier at 10:00 so 09:00-10:00 is "ahead".
          h.setLocalNow(_day, 9, 59);
          container.invalidate(planAttentionProvider);
          container.read(planAttentionProvider);
          await settle();
          await notifier().evaluateMissed();
          expect(
            state().needsAttention,
            isFalse,
            reason: 'one minute before the end',
          );

          h.setLocalNow(_day, 10, 1);
          await notifier().evaluateMissed();
          expect(kinds(), [AttentionKind.sessionMissed]);

          await notifier().evaluateMissed();
          h.setLocalNow(_day, 10, 30);
          await notifier().evaluateMissed();
          expect(
            state().reasons,
            hasLength(1),
            reason: 'raised once per session',
          );
        },
      );

      test(
        'a session that slipped by while the app was closed raises it at start',
        () async {
          await h.addSession(task.id, _day, 7, 0); // ended 08:00, now is 10:00
          container.dispose();
          await open();
          expect(kinds(), [AttentionKind.sessionMissed]);
        },
      );

      test('a recompute (resume, date change, tick) evaluates it', () async {
        await h.addSession(task.id, _day, 9, 0); // ends 10:00
        h.setLocalNow(_day, 9, 30);
        container.invalidate(planAttentionProvider);
        container.read(planAttentionProvider);
        await settle();
        h.setLocalNow(_day, 10, 30);
        container.read(recomputeServiceProvider).check(resumed: true);
        await settle();
        expect(kinds(), [AttentionKind.sessionMissed]);
      });

      test(
        'started, completed, skipped and parked sessions are not missed',
        () async {
          final a = await h.addSession(task.id, _day, 9, 0);
          final b = await h.addSession(task.id, _day, 9, 0);
          h.setLocalNow(_day, 9, 5);
          container.invalidate(planAttentionProvider);
          container.read(planAttentionProvider);
          await settle();
          await h.sessions.start(a.id);
          await h.sessions.skip(b.id);
          await settle();
          container.read(planAttentionProvider.notifier).clear();
          states.clear();
          h.setLocalNow(_day, 12);
          await notifier().evaluateMissed();
          expect(state().needsAttention, isFalse);
        },
      );
    });

    group('missed sessions of completed tasks', () {
      PlanAttentionNotifier notifier() =>
          container.read(planAttentionProvider.notifier);

      Future<bool> missStored() async =>
          (await readAttention(h.db))
              .any((r) => r.kind == AttentionKind.sessionMissed);

      /// 09:00 to 10:00; now is 10:00 (not yet missed).
      Future<String> session() async {
        final s = await h.addSession(task.id, _day, 9, 0);
        await settle();
        return s.id;
      }

      Iterable<AttentionReason> missed() =>
          state().reasons.where((r) => r.kind == AttentionKind.sessionMissed);

      test('an open task raises it', () async {
        final id = await session();
        h.setLocalNow(_day, 10, 1);
        await notifier().evaluateMissed();
        await settle();
        expect(missed(), [AttentionReason(AttentionKind.sessionMissed, id)]);
        expect(await missStored(), isTrue);
      });

      test('a completed task raises nothing and stores nothing, also after '
          'a restart', () async {
        await session();
        await h.tasks.complete(task.id);
        await settle();
        h.setLocalNow(_day, 10, 1);
        await notifier().evaluateMissed();
        await settle();
        expect(missed(), isEmpty);
        expect(await missStored(), isFalse);

        container.dispose();
        await open();
        expect(missed(), isEmpty);
        expect(await missStored(), isFalse);
      });

      test('reopened before the end passes: raised', () async {
        await session();
        await h.tasks.complete(task.id);
        await h.tasks.reopen(task.id);
        await settle();
        h.setLocalNow(_day, 10, 1);
        await notifier().evaluateMissed();
        expect(missed(), hasLength(1));
      });

      test('reopened after the end passed: raised at once, and the same '
          'after a restart', () async {
        await session();
        await h.tasks.complete(task.id);
        await settle();
        h.setLocalNow(_day, 10, 1);
        await notifier().evaluateMissed();
        await h.tasks.reopen(task.id);
        await settle();
        expect(missed(), hasLength(1));
        final before = state().reasons.toSet();

        container.dispose();
        await open();
        expect(state().reasons.toSet(), before);
      });

      for (final done in [false, true]) {
        test('tasks not loaded yet: ${done ? 'a completed' : 'an open'} task '
            'is judged from the database', () async {
          await session();
          if (done) await h.tasks.complete(task.id);
          await settle();
          h.setLocalNow(_day, 10, 1);
          container.dispose();
          await open(tasks: _SilentTasks(h.db, clock: h.clock));
          await notifier().evaluateMissed();
          expect(missed(), hasLength(done ? 0 : 1));
        });
      }
    });

    group('an evaluation that is interrupted', () {
      Future<_ScriptedSessions> scripted({ErrorLog? log}) async {
        await h.addSession(task.id, _day, 9, 0); // ends 10:00, now 10:00
        final sessions = _ScriptedSessions(h.db, clock: h.clock);
        container.dispose();
        await open(sessions: sessions, log: log);
        h.setLocalNow(_day, 10, 1);
        return sessions;
      }

      Future<bool> missRaisedOrStored() async => [
        ...state().reasons,
        ...await readAttention(h.db),
      ].any((r) => r.kind == AttentionKind.sessionMissed);

      test('an Accept that completes while it reads drops it: nothing stale '
          'is raised or stored', () async {
        final sessions = await scripted();
        final hold = sessions.hold = Completer<void>();
        final stale = container
            .read(planAttentionProvider.notifier)
            .evaluateMissed();
        await settle();
        // The Accept mark is later than the evaluation's "now", so only the
        // epoch can tell that what was read is out of date.
        h.advance(const Duration(minutes: 1));
        final plan = container.read(planServiceProvider);
        await plan.accept(await plan.generate());
        await settle();
        hold.complete();
        await stale;
        await settle();
        expect(await missRaisedOrStored(), isFalse);
      });

      test('a read that fails is logged, raises nothing, and the next one '
          'works', () async {
        final log = ErrorLog();
        final sessions = await scripted(log: log);
        final notifier = container.read(planAttentionProvider.notifier);
        sessions.failure = const DatabaseWriteFailure();
        await notifier.evaluateMissed();
        await settle();
        expect(log.entries.map((e) => e.code), [
          const DatabaseWriteFailure().code,
        ]);
        expect(await missRaisedOrStored(), isFalse);

        await notifier.evaluateMissed();
        await settle();
        expect(kinds(), [AttentionKind.sessionMissed]);
        expect(log.entries, hasLength(1));
      });
    });

    group('Accept clears it', () {
      test('accepting a plan hides the banner; rejecting does not', () async {
        await h.tasks.update(task.id, inputOf(task, estimate: 100));
        await settle();
        expect(state().needsAttention, isTrue);

        final plan = container.read(planServiceProvider);
        final proposal = await plan.generate();
        // Not accepted: still raised ("Not now" / Reject writes nothing).
        expect(state().needsAttention, isTrue);

        await plan.accept(proposal);
        await settle();
        expect(state().needsAttention, isFalse);

        // A new change raises it again.
        await h.tasks.update(task.id, inputOf(task, estimate: 90));
        await settle();
        expect(kinds(), [AttentionKind.taskEdited]);
      });

      test(
        'the sessions a plan Accept writes are not triggers themselves',
        () async {
          final plan = container.read(planServiceProvider);
          final proposal = await plan.generate();
          await plan.accept(proposal);
          await settle();
          expect(state().needsAttention, isFalse);
          expect(await h.sessions.listAll(), isNotEmpty);
        },
      );
    });

    test(
      'raising after the container is gone does nothing and does not throw',
      () async {
        final notifier = container.read(planAttentionProvider.notifier);
        container.dispose();
        expect(notifier.raise(AttentionKind.taskCreated, 'x'), isFalse);
      },
    );

    test('raise reports whether the reason was new', () {
      final n = container.read(planAttentionProvider.notifier);
      expect(n.raise(AttentionKind.sessionSkipped, 's1'), isTrue);
      expect(n.raise(AttentionKind.sessionSkipped, 's1'), isFalse);
      expect(n.raise(AttentionKind.sessionSkipped, 's2'), isTrue);
      expect(state().reasons, hasLength(2));
      expect(state().has(AttentionKind.sessionSkipped), isTrue);
      expect(state().has(AttentionKind.studyNow), isFalse);
    });
  });
}
