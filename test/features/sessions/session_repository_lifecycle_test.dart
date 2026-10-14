import 'package:flutter_test/flutter_test.dart';
import 'package:semester_os/core/config/app_limits.dart';
import 'package:semester_os/core/domain/statuses.dart';
import 'package:semester_os/core/domain/validation.dart';
import 'package:semester_os/core/errors/failure.dart';
import 'package:semester_os/features/sessions/domain/study_session.dart';

import '../../support/plan_harness.dart';

void main() {
  late PlanHarness h;
  late String task;

  setUp(() async {
    h = PlanHarness(now: '2026-10-14 02:00');
    task = (await h.addTask('Essay', estimate: 600)).id;
  });

  group('live()', () {
    test(
      'null with nothing running, the session while active or paused',
      () async {
        expect(await h.sessions.live(), isNull);
        final s = await h.addSession(task, '2026-10-14', 10, 0);
        expect(await h.sessions.live(), isNull, reason: 'planned is not live');
        await h.sessions.start(s.id);
        expect((await h.sessions.live())!.status, SessionStatus.active);
        await h.sessions.pause(s.id);
        expect((await h.sessions.live())!.status, SessionStatus.paused);
        await h.sessions.complete(s.id);
        expect(await h.sessions.live(), isNull);
      },
    );

    test('hides a live row whose task or session is deleted', () async {
      final s = await h.addSession(task, '2026-10-14', 10, 0);
      await h.sessions.start(s.id);
      await h.db.customStatement('UPDATE tasks SET deleted_at = 5');
      expect(await h.sessions.live(), isNull);
      await h.db.customStatement('UPDATE tasks SET deleted_at = NULL');
      expect(await h.sessions.live(), isNotNull);
      await h.db.customStatement('UPDATE study_sessions SET deleted_at = 5');
      expect(await h.sessions.live(), isNull);
    });

    test('watchLive emits the change as it happens', () async {
      final s = await h.addSession(task, '2026-10-14', 10, 0);
      final seen = <SessionStatus?>[];
      final sub = h.sessions.watchLive().listen((x) => seen.add(x?.status));
      addTearDown(sub.cancel);
      await pumpEventQueue();
      await h.sessions.start(s.id);
      await pumpEventQueue();
      await h.sessions.pause(s.id);
      await pumpEventQueue();
      await h.sessions.skip(s.id);
      await pumpEventQueue();
      expect(seen, [null, SessionStatus.active, SessionStatus.paused, null]);
    });
  });

  group('writes validate before touching the database', () {
    test('minutes out of range are SEM-DATA-001 naming the field', () async {
      final s = await h.addSession(task, '2026-10-14', 10, 0);
      await h.sessions.start(s.id);
      final before = await fullDump(h.db);
      for (final bad in [-1, AppLimits.actualMinutesMax + 1]) {
        await expectLater(
          h.sessions.complete(s.id, actualMinutes: bad),
          throwsA(
            isA<InvalidInputFailure>().having(
              (f) => f.issues.single.field,
              'field',
              NewStudySession.actualMinutesField,
            ),
          ),
        );
      }
      expect(await fullDump(h.db), before);
    });

    test(
      'a switch with a bad finished-minutes value changes nothing',
      () async {
        final a = await h.addSession(task, '2026-10-14', 10, 0);
        final b = await h.addSession(task, '2026-10-14', 12, 0);
        await h.sessions.start(a.id);
        final before = await fullDump(h.db);
        await expectLater(
          h.sessions.start(b.id, switchMode: null, finishedMinutes: -5),
          throwsA(isA<InvalidInputFailure>()),
        );
        expect(await fullDump(h.db), before);
      },
    );

    test(
      'updateTime needs an end after the start and a planned session',
      () async {
        final s = await h.addSession(task, '2026-10-14', 10, 0);
        final start = h.instant('2026-10-14', 12);
        await expectLater(
          h.sessions.updateTime(s.id, start: start, end: start),
          throwsA(
            isA<InvalidInputFailure>().having(
              (f) => f.issues.single,
              'issue',
              const FieldIssue(
                NewStudySession.plannedEndField,
                IssueKind.outOfRange,
              ),
            ),
          ),
        );
        await h.sessions.start(s.id);
        await expectLater(
          h.sessions.updateTime(
            s.id,
            start: start,
            end: start.add(const Duration(hours: 1)),
          ),
          throwsA(isA<SessionTransitionFailure>()),
        );
      },
    );
  });

  test(
    'every lifecycle write bumps DataVersion, so an open proposal goes stale',
    () async {
      final s = await h.addSession(task, '2026-10-14', 10, 0);
      var version = await dataVersionOf(h.db);
      for (final step in <Future<Object?> Function()>[
        () => h.sessions.start(s.id),
        () => h.sessions.pause(s.id),
        () => h.sessions.resume(s.id),
        () => h.sessions.complete(s.id),
      ]) {
        await step();
        final next = await dataVersionOf(h.db);
        expect(next, greaterThan(version));
        version = next;
      }
    },
  );

  test('start and the task status change are one transaction', () async {
    final s = await h.addSession(task, '2026-10-14', 10, 0);
    // After the session row is written, a trigger deletes its task, so the
    // In progress step that follows fails. The session write must roll back.
    await h.db.customStatement(
      'CREATE TEMP TRIGGER fail_after_start AFTER UPDATE ON study_sessions '
      'BEGIN UPDATE tasks SET deleted_at = 5 WHERE id = NEW.task_id; END',
    );
    final before = await fullDump(h.db);
    await expectLater(h.sessions.start(s.id), throwsA(isA<NotFoundFailure>()));
    await h.db.customStatement('DROP TRIGGER fail_after_start');
    expect(await fullDump(h.db), before);
    expect((await h.sessions.find(s.id))!.status, SessionStatus.planned);
    expect((await h.sessions.live()), isNull);
  });
}
