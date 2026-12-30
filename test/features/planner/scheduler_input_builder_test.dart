import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/domain/statuses.dart' as app;
import 'package:semester_os/core/time/civil_time.dart';
import 'package:semester_os/features/availability/domain/availability.dart';
import 'package:semester_os/features/planner/application/scheduler_input_builder.dart';
import 'package:semester_os/features/planner/domain/scheduling_settings.dart';
import 'package:semester_os/features/subjects/domain/subject.dart';
import 'package:semester_scheduler/semester_scheduler.dart' as sched;

import '../../support/plan_harness.dart';

void main() {
  late PlanHarness h;
  setUp(() => h = PlanHarness());

  Future<sched.SchedulerInput> build({
    CivilDate? horizonStart,
    CivilDate? horizonEnd,
    sched.SchedulerConfig config = const sched.SchedulerConfig(),
  }) async => buildSchedulerInput(
    await h.plans.snapshot(),
    nowUtcMs: h.now.millisecondsSinceEpoch,
    zone: sched.OffsetZoneConverter(h.zone.offsetAt),
    config: config,
    horizonStart: horizonStart,
    horizonEnd: horizonEnd,
  );

  group('excludes what must not reach the engine', () {
    test('deleted tasks, completed tasks and their effort', () async {
      final live = await h.addTask('Live');
      final done = await h.addTask('Done');
      final gone = await h.addTask('Gone');
      await h.tasks.complete(done.id);
      await h.tasks.delete(gone.id);

      final input = await build();
      expect([for (final t in input.tasks) t.key], [live.id]);
    });

    test('deleted sessions, and every session of a deleted task', () async {
      final a = await h.addTask('A');
      final b = await h.addTask('B');
      final keep = await h.addSession(a.id, '2026-10-14', 9, 0);
      await h.addSession(b.id, '2026-10-14', 11, 0);
      await h.db.customUpdate(
        'UPDATE study_sessions SET deleted_at = 9 WHERE id = ?',
        variables: [Variable.withString(keep.id)],
        updates: {h.db.studySessions},
      );
      final stillLive = await h.addSession(a.id, '2026-10-14', 14, 0);
      await h.tasks.delete(b.id);

      final input = await build();
      expect([for (final s in input.sessions) s.key], [stillLive.id]);
    });

    test('deleted study times and busy times', () async {
      final w1 = await h.availability.addWindow(
        const StudyWindowInput(dayOfWeek: 1, startMinute: 540, endMinute: 600),
      );
      await h.availability.addWindow(
        const StudyWindowInput(dayOfWeek: 2, startMinute: 540, endMinute: 600),
      );
      final b1 = await h.availability.addBusyTime(
        BusyTimeInput(
          date: CivilDate.parse('2026-10-14'),
          startMinute: 600,
          endMinute: 660,
        ),
      );
      await h.availability.addBusyTime(
        BusyTimeInput(
          date: CivilDate.parse('2026-10-15'),
          startMinute: 600,
          endMinute: 660,
        ),
      );
      await h.availability.deleteWindow(w1.id);
      await h.availability.deleteBusyTime(b1.id);

      final input = await build();
      expect([for (final w in input.availability) w.dayOfWeek], [2]);
      expect(
        [for (final e in input.exceptions) e.date.toString()],
        ['2026-10-15'],
      );
    });

    test(
      'a deleted subject takes its deleted tasks with it, keeps unlinked ones',
      () async {
        final subjectA = await h.subjects.create(
          const SubjectInput(name: 'A', colorIndex: 0),
        );
        final subjectB = await h.subjects.create(
          const SubjectInput(name: 'B', colorIndex: 1),
        );
        final inA = await h.addTask('In A', subjectId: subjectA.id);
        final inB = await h.addTask('In B', subjectId: subjectB.id);
        final free = await h.addTask('Free');
        await h.subjects.delete(subjectA.id, tasks: SubjectTasksFate.deleteToo);
        await h.subjects.delete(subjectB.id, tasks: SubjectTasksFate.keep);

        final keys = [for (final t in (await build()).tasks) t.key];
        expect(keys, isNot(contains(inA.id)));
        expect(keys, containsAll([inB.id, free.id]));
        expect(keys, hasLength(2));
      },
    );

    test(
      'a live session row of a deleted task (stray) is not passed',
      () async {
        final gone = await h.addTask('Gone');
        final keep = await h.addTask('Keep');
        await h.addSession(gone.id, '2026-10-14', 9, 0, pinned: true);
        final kept = await h.addSession(keep.id, '2026-10-14', 11, 0);
        await h.db.customUpdate(
          'UPDATE tasks SET deleted_at = 1 WHERE id = ?',
          variables: [Variable.withString(gone.id)],
          updates: {h.db.tasks},
        );
        final input = await build();
        expect([for (final t in input.tasks) t.key], [keep.id]);
        expect([for (final s in input.sessions) s.key], [kept.id]);
      },
    );

    test(
      'a task deleted with its sessions leaves no session in the input',
      () async {
        final t = await h.addTask('T');
        await h.addSession(t.id, '2026-10-14', 9, 0);
        await h.addSession(t.id, '2026-10-14', 11, 0, pinned: true);
        await h.tasks.delete(t.id);
        final input = await build();
        expect(input.tasks, isEmpty);
        expect(input.sessions, isEmpty);
      },
    );
  });

  group('includes every kind of session as input', () {
    test(
      'pinned, ad-hoc, completed, skipped, active and paused sessions',
      () async {
        final t = await h.addTask('T', estimate: 600);
        final planned = await h.addSession(t.id, '2026-10-14', 8, 0);
        final pinned = await h.addSession(
          t.id,
          '2026-10-14',
          10,
          0,
          pinned: true,
        );
        final adHoc = await h.addSession(
          t.id,
          '2026-10-14',
          12,
          0,
          adHoc: true,
        );
        final completed = await h.addSession(
          t.id,
          '2026-10-13',
          8,
          0,
          status: app.SessionStatus.completed,
          startedAt: h.instant('2026-10-13', 8, 5),
          endedAt: h.instant('2026-10-13', 8, 50),
          actualMinutes: 45,
        );
        final skipped = await h.addSession(
          t.id,
          '2026-10-13',
          9,
          0,
          status: app.SessionStatus.skipped,
          actualMinutes: 0,
        );
        final active = await h.addSession(
          t.id,
          '2026-10-13',
          14,
          0,
          status: app.SessionStatus.active,
          startedAt: h.instant('2026-10-13', 14, 2),
          segmentStartedAt: h.instant('2026-10-13', 14, 2),
          accumulatedSeconds: 300,
        );

        final input = await build();
        final byKey = {for (final s in input.sessions) s.key: s};
        expect(byKey, hasLength(6));

        expect(byKey[planned.id]!.status, sched.SessionStatus.planned);
        expect(byKey[planned.id]!.isPinned, isFalse);
        expect(byKey[pinned.id]!.isPinned, isTrue);
        expect(byKey[adHoc.id]!.isAdHoc, isTrue);

        final c = byKey[completed.id]!;
        expect(c.status, sched.SessionStatus.completed);
        expect(c.startedAtUtcMs, h.ms('2026-10-13', 8, 5));
        expect(c.endedAtUtcMs, h.ms('2026-10-13', 8, 50));
        expect(c.plannedStartUtcMs, h.ms('2026-10-13', 8));
        expect(c.plannedEndUtcMs, h.ms('2026-10-13', 9));

        expect(byKey[skipped.id]!.status, sched.SessionStatus.skipped);
        expect(byKey[skipped.id]!.startedAtUtcMs, isNull);
        expect(byKey[skipped.id]!.endedAtUtcMs, isNull);

        final a = byKey[active.id]!;
        expect(a.status, sched.SessionStatus.active);
        expect(a.segmentStartedAtUtcMs, h.ms('2026-10-13', 14, 2));
        expect(a.accumulatedSeconds, 300);
        expect(a.startedAtUtcMs, h.ms('2026-10-13', 14, 2));
      },
    );

    test('a paused session maps with no running segment', () async {
      final t = await h.addTask('T');
      final paused = await h.addSession(
        t.id,
        '2026-10-13',
        14,
        0,
        status: app.SessionStatus.paused,
        startedAt: h.instant('2026-10-13', 14, 2),
        accumulatedSeconds: 900,
      );
      final s = (await build()).sessions.single;
      expect(s.key, paused.id);
      expect(s.status, sched.SessionStatus.paused);
      expect(s.segmentStartedAtUtcMs, isNull);
      expect(s.accumulatedSeconds, 900);
    });

    test(
      'sessions of a completed task are passed (they still block time)',
      () async {
        final t = await h.addTask('T');
        final pinned = await h.addSession(
          t.id,
          '2026-10-14',
          9,
          0,
          pinned: true,
        );
        final done = await h.addSession(
          t.id,
          '2026-10-13',
          9,
          0,
          status: app.SessionStatus.completed,
          actualMinutes: 60,
        );
        await h.tasks.complete(t.id);

        final input = await build();
        expect(input.tasks, isEmpty);
        expect({for (final s in input.sessions) s.key}, {pinned.id, done.id});
      },
    );

    test('an end time before the start time is raised to the start', () async {
      final t = await h.addTask('T');
      // The clock was moved back: endedAt is 10 minutes before startedAt.
      // NewStudySession refuses that, so write the row directly, as an old
      // build or a restored file could have.
      await h.db.customStatement(
        'INSERT INTO study_sessions (id, task_id, planned_start, planned_end, '
        'status, started_at, ended_at, actual_minutes, created_at, updated_at) '
        "VALUES ('odd', '${t.id}', ${h.ms('2026-10-13', 9)}, "
        "${h.ms('2026-10-13', 10)}, 'completed', ${h.ms('2026-10-13', 9, 30)}, "
        '${h.ms('2026-10-13', 9, 20)}, 0, 1, 1)',
      );
      final s = (await build()).sessions.single;
      expect(s.startedAtUtcMs, h.ms('2026-10-13', 9, 30));
      expect(s.endedAtUtcMs, h.ms('2026-10-13', 9, 30));
    });
  });

  group('maps the other fields faithfully', () {
    test('task fields, civil deadline and createdAt', () async {
      final t = await h.addTask(
        'Exam',
        type: sched.TaskType.exam,
        date: '2026-10-25',
        minute: 14 * 60 + 30,
        estimate: 240,
        priority: sched.TaskPriority.high,
        gradeWeight: 35,
      );
      final p = (await build()).tasks.single;
      expect(p.key, t.id);
      expect(p.type, sched.TaskType.exam);
      expect(p.priority, sched.TaskPriority.high);
      expect(p.gradeWeightPct, 35);
      expect(
        p.deadline,
        sched.CivilDateTime(sched.CivilDate(2026, 10, 25), 870),
      );
      expect(p.remainingEffortMinutes, 240);
      expect(p.createdAtUtcMs, h.now.millisecondsSinceEpoch);
    });

    test(
      'a date-only deadline is 23:59 and a missing grade weight stays null',
      () async {
        await h.addTask('Essay');
        final p = (await build()).tasks.single;
        expect(p.deadline.minuteOfDay, 1439);
        expect(p.gradeWeightPct, isNull);
      },
    );

    test('remaining effort subtracts tracked and elapsed minutes', () async {
      final t = await h.addTask('T', estimate: 180);
      await h.addSession(
        t.id,
        '2026-10-12',
        9,
        0,
        status: app.SessionStatus.completed,
        actualMinutes: 50,
      );
      await h.addSession(
        t.id,
        '2026-10-12',
        11,
        0,
        status: app.SessionStatus.skipped,
        actualMinutes: 10,
      );
      await h.addSession(
        t.id,
        '2026-10-13',
        14,
        0,
        status: app.SessionStatus.active,
        segmentStartedAt: h.now.subtract(const Duration(minutes: 20)),
        accumulatedSeconds: 600,
      );
      // now: 20 min running + 10 min earlier = 30 min elapsed.
      expect((await build()).tasks.single.remainingEffortMinutes, 90);
    });

    test(
      'windows (disabled kept, to-midnight kept) and busy times map one to one',
      () async {
        await h.availability.addWindow(
          const StudyWindowInput(
            dayOfWeek: 3,
            startMinute: 1200,
            endMinute: 1440,
            isEnabled: false,
          ),
        );
        await h.availability.addBusyTime(
          BusyTimeInput(
            date: CivilDate.parse('2026-12-31'),
            startMinute: 0,
            endMinute: 90,
            note: 'x',
          ),
        );
        final input = await build();
        final w = input.availability.single;
        expect(
          (w.dayOfWeek, w.startMinute, w.endMinute, w.enabled),
          (3, 1200, 1440, false),
        );
        final e = input.exceptions.single;
        expect(
          (e.date, e.startMinute, e.endMinute),
          (sched.CivilDate(2026, 12, 31), 0, 90),
        );
      },
    );

    test('settings, config and horizon are passed through', () async {
      await h.scheduling.save(
        const SchedulingSettings(
          preferredSessionMinutes: 45,
          breakMinutes: 5,
          dailyLimitMinutes: 300,
          examRevisionDays: 10,
        ),
      );
      const config = sched.SchedulerConfig(minSessionMinutes: 20);
      final input = await build(
        config: config,
        horizonStart: CivilDate.parse('2026-10-13'),
        horizonEnd: CivilDate.parse('2026-10-19'),
      );
      expect(input.settings.preferredSessionMinutes, 45);
      expect(input.settings.breakMinutes, 5);
      expect(input.settings.dailyLimitMinutes, 300);
      expect(input.settings.examRevisionDays, 10);
      expect(identical(input.config, config), isTrue);
      expect(input.horizonStart, sched.CivilDate(2026, 10, 13));
      expect(input.horizonEnd, sched.CivilDate(2026, 10, 19));
      expect(input.nowUtcMs, h.now.millisecondsSinceEpoch);
    });

    test('no horizon given means the engine default (null)', () async {
      final input = await build();
      expect(input.horizonStart, isNull);
      expect(input.horizonEnd, isNull);
    });

    test('an empty database builds an empty, valid input', () async {
      final input = await build();
      expect(input.tasks, isEmpty);
      expect(input.sessions, isEmpty);
      expect(input.availability, isEmpty);
      expect(input.exceptions, isEmpty);
      expect(sched.plan(input).sessions, isEmpty);
    });
  });
}
